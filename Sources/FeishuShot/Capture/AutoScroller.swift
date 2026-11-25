import AppKit
import ApplicationServices

/// Drives a constant-speed automatic scroll over a screen region by posting
/// synthetic scroll-wheel events, so long-screenshot capture no longer needs
/// the user to scroll by hand. Uniform steps mean evenly-spaced frames, which
/// the stitcher can align far more reliably than uneven manual scrolling.
///
/// Wheel events run at a fixed cadence independent of frame processing.
/// When several consecutive captures show no new content, scrolling stops.
final class AutoScroller {
    /// What a single capture step revealed, reported back by the caller.
    enum StepResult {
        /// The step revealed fresh content — keep scrolling.
        case progressed
        /// No new content this step (duplicate / tiny delta).
        case stalled
        /// Capturing must stop now (e.g. the frame budget is exhausted).
        case finished
    }

    /// Auto-scroll posts events into other apps, which requires the process to
    /// be trusted for Accessibility. Without it, posting silently no-ops.
    static var isPermitted: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private let location: CGPoint           // global CG coords (top-left origin)
    private let blockingRect: CGRect        // global CG coords; manual input here is dropped
    private let controlRect: CGRect?
    private let stepPixels: Int
    private let settleDelay: TimeInterval
    private let stepInterval: TimeInterval = 0.15
    private let stallThreshold: Int
    private let queue = DispatchQueue(label: "feishushot.auto-scroll", qos: .userInitiated)
    private let eventSource = CGEventSource(stateID: .hidSystemState)
    private let onKeyPressed: (() -> Void)?

    /// Stamped onto FeishuShot's synthetic scroll events so the input-blocking
    /// tap can tell them apart from the user's real trackpad / wheel input
    /// and let only FeishuShot's own events through.
    private static let syntheticTag: Int64 = 0x6361_7063_0001  // "capc" + marker

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let lock = NSLock()
    private var cancelledFlag = false

    private var cancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelledFlag
    }

    /// - Parameters:
    ///   - centerPoint: where to aim the scroll events, in global CG coords.
    ///   - blockingRect: the capture region (global CG coords); the user's own
    ///     mouse input over this region is dropped while auto-scroll runs.
    ///   - controlRect: the stop button in global CG coordinates. It stays clickable during scrolling.
    ///   - stepPixels: how far to scroll per step (also the overlap hint).
    ///   - settleDelay: delay between the first wheel event and the first capture.
    ///   - stallThreshold: consecutive no-progress steps that mean "page end".
    init(
        centerPoint: CGPoint,
        blockingRect: CGRect,
        controlRect: CGRect?,
        stepPixels: Int,
        settleDelay: TimeInterval = 0.03,
        stallThreshold: Int = 4,
        onKeyPressed: (() -> Void)? = nil
    ) {
        self.location = centerPoint
        self.blockingRect = blockingRect
        self.controlRect = controlRect
        self.stepPixels = max(20, stepPixels)
        self.settleDelay = settleDelay
        self.stallThreshold = stallThreshold
        self.onKeyPressed = onKeyPressed
    }

    /// Begins the scroll loop on a background queue.
    /// - Parameters:
    ///   - captureStep: invoked off the main thread to sample the content and report progress.
    ///   - onFinished: invoked on the main queue once the page has bottomed
    ///     out (not called if `stop()` cancels the loop first).
    func start(
        captureStep: @escaping () -> StepResult,
        onFinished: @escaping () -> Void
    ) {
        // The run starts from a floating control. Move the pointer into
        // the captured content so WindowServer routes pixel scrolls there.
        CGWarpMouseCursorPosition(location)
        CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved,
                mouseCursorPosition: location, mouseButton: .left)?.post(tap: .cghidEventTap)
        installInputBlocker()
        queue.async { [weak self] in
            self?.runLoop(captureStep: captureStep, onFinished: onFinished)
        }
    }

    /// Cancels the loop. The loop exits at its next checkpoint (within roughly
    /// `settleDelay`); `onFinished` will not fire afterwards.
    func stop() {
        lock.lock()
        cancelledFlag = true
        lock.unlock()
        removeInputBlockerOnMain()
    }

    private func runLoop(
        captureStep: @escaping () -> StepResult,
        onFinished: @escaping () -> Void
    ) {
        let wheel = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "feishushot.auto-scroll-wheel",
                                                                         qos: .userInitiated))
        let initialDelay: TimeInterval = 0.08
        wheel.schedule(deadline: .now() + initialDelay, repeating: stepInterval, leeway: .milliseconds(2))
        wheel.setEventHandler { [weak self] in
            guard let self, !self.cancelled else { return }
            self.postScrollStep()
        }
        wheel.resume()
        defer { wheel.cancel() }

        var stallCount = 0
        Thread.sleep(forTimeInterval: initialDelay + settleDelay)
        while !cancelled {
            let stepStarted = ProcessInfo.processInfo.systemUptime
            switch captureStep() {
            case .progressed:
                stallCount = 0
            case .stalled:
                stallCount += 1
            case .finished:
                stallCount = stallThreshold
            }

            if stallCount >= stallThreshold {
                if !cancelled {
                    DispatchQueue.main.async { onFinished() }
                }
                return
            }

            let remaining = stepInterval - (ProcessInfo.processInfo.systemUptime - stepStarted)
            if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
        }
    }

    private func postScrollStep() {
        // Negative wheel1 scrolls the page content downward, revealing content
        // further down — the direction long-screenshot stitching expects.
        guard let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 1,
            wheel1: Int32(-stepPixels),
            wheel2: 0,
            wheel3: 0
        ) else {
            return
        }

        // Stamp the event so the input-blocking tap recognises it as FeishuShot's
        // own scroll and lets it through (untagged scroll over the region is
        // the user's, and gets dropped).
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
        event.location = location
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Manual Input Blocking

    /// Installs a session-level event tap that drops the user's own mouse
    /// events while the pointer is inside the capture region, so manual
    /// scrolling or clicking can't disturb the page mid-capture. Any key press
    /// finishes the capture and is swallowed so it does not affect the page.
    /// FeishuShot's own synthetic scroll carries `syntheticTag` and is always let
    /// through.
    private func installInputBlocker() {
        let types: [CGEventType] = [
            .keyDown,
            .scrollWheel,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let scroller = Unmanaged<AutoScroller>.fromOpaque(refcon).takeUnretainedValue()
                return scroller.handleTappedEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            // No tap (shouldn't happen — Accessibility is already granted).
            // Auto-scroll still works; the user just isn't blocked.
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
    }

    /// Decides each tapped event's fate. Runs on the main run loop.
    private func handleTappedEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passthrough = Unmanaged.passUnretained(event)

        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return passthrough

        case .scrollWheel:
            // FeishuShot's synthetic auto-scroll is tagged — it must pass, or the
            // page never moves. Untagged scroll over the region is the user's.
            if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticTag {
                return passthrough
            }
            return blockingRect.contains(event.location) ? nil : passthrough

        case .keyDown:
            lock.lock()
            let wasCancelled = cancelledFlag
            cancelledFlag = true
            lock.unlock()

            if !wasCancelled {
                let onKeyPressed = onKeyPressed
                DispatchQueue.main.async {
                    onKeyPressed?()
                }
            }
            return nil

        case .leftMouseDown, .leftMouseUp, .leftMouseDragged:
            if controlRect?.contains(event.location) == true { return passthrough }
            return blockingRect.contains(event.location) ? nil : passthrough
        default:
            return blockingRect.contains(event.location) ? nil : passthrough
        }
    }

    private func removeInputBlockerOnMain() {
        if Thread.isMainThread {
            removeInputBlocker()
        } else {
            DispatchQueue.main.sync { [weak self] in
                self?.removeInputBlocker()
            }
        }
    }

    private func removeInputBlocker() {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CFMachPortInvalidate(eventTap)
        }
        eventTap = nil
        runLoopSource = nil
    }

    deinit {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
    }
}
