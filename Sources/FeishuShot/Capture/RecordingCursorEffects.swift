import AppKit
import CoreImage

private let cursorHighlightRadius: CGFloat = 16
private let cursorHighlightColor = CGColor(srgbRed: 0.96, green: 0.76, blue: 0.18, alpha: 0.32)

/// A click-through preview. The recording filter excludes FeishuShot windows,
/// so the writer draws the same highlight into the captured frames separately.
final class RecordingCursorHighlight {
    private let region: NSRect
    private let panel: NSPanel
    private var timer: Timer?

    init(region: NSRect) {
        self.region = region
        let diameter = 2 * cursorHighlightRadius
        let frame = NSRect(x: 0, y: 0, width: diameter, height: diameter)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let circle = NSView(frame: frame)
        circle.wantsLayer = true
        circle.layer?.cornerRadius = cursorHighlightRadius
        circle.layer?.backgroundColor = cursorHighlightColor
        panel.contentView = circle
    }

    func start() {
        guard timer == nil else { return }
        updatePosition()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.updatePosition()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel.orderOut(nil)
    }

    private func updatePosition() {
        let point = NSEvent.mouseLocation
        guard region.contains(point) else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let origin = NSPoint(x: point.x - cursorHighlightRadius, y: point.y - cursorHighlightRadius)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

/// Composites mouse marks into the video. ScreenCaptureKit supplies the cursor itself.
final class RecordingCursorEffects: @unchecked Sendable {
    private let region: CGRect
    private let highlight: Bool
    private let clicks: Bool
    private let lock = NSLock()
    private var lastClick: (point: CGPoint, time: TimeInterval)?
    private var monitor: Any?

    init(region: CGRect, highlight: Bool, clicks: Bool) {
        self.region = region
        self.highlight = highlight
        self.clicks = clicks
    }

    func start() {
        guard clicks else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, let point = event.cgEvent?.location, self.region.contains(point) else { return }
            self.lock.lock()
            self.lastClick = (point, ProcessInfo.processInfo.systemUptime)
            self.lock.unlock()
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    func composite(over image: CIImage) -> CIImage {
        var result = image
        let scale = CGFloat(image.extent.width / region.width)
        if highlight, let point = CGEvent(source: nil)?.location, region.contains(point),
           let halo = gradient(at: imagePoint(point, in: image.extent),
                               inner: (cursorHighlightRadius - 1) * scale, outer: cursorHighlightRadius * scale,
                               inside: CIColor(cgColor: cursorHighlightColor), outside: .clear) {
            result = halo.cropped(to: image.extent).composited(over: result)
        }
        lock.lock()
        let click = lastClick
        lock.unlock()
        if let click {
            let age = ProcessInfo.processInfo.systemUptime - click.time
            if (0..<0.45).contains(age) {
                let center = imagePoint(click.point, in: image.extent)
                let radius = (8 + CGFloat(age / 0.45) * 16) * scale
                let color = CIColor(red: 0.13, green: 0.44, blue: 1, alpha: 0.8 * (1 - age / 0.45))
                if let outer = gradient(at: center, inner: radius - scale, outer: radius, inside: color, outside: .clear),
                   let hole = gradient(at: center, inner: radius - 3 * scale, outer: radius - 2 * scale,
                                       inside: CIColor(red: 0, green: 0, blue: 0, alpha: 1), outside: .clear) {
                    let ring = outer.applyingFilter("CISourceOutCompositing", parameters: [kCIInputBackgroundImageKey: hole])
                    result = ring.cropped(to: image.extent).composited(over: result)
                }
            }
        }
        return result
    }

    private func imagePoint(_ point: CGPoint, in extent: CGRect) -> CGPoint {
        CGPoint(x: (point.x - region.minX) / region.width * extent.width,
                y: (region.maxY - point.y) / region.height * extent.height)
    }

    private func gradient(at point: CGPoint, inner: CGFloat, outer: CGFloat, inside: CIColor, outside: CIColor) -> CIImage? {
        CIFilter(name: "CIRadialGradient", parameters: [
            kCIInputCenterKey: CIVector(cgPoint: point), "inputRadius0": inner, "inputRadius1": outer,
            "inputColor0": inside, "inputColor1": outside,
        ])?.outputImage
    }
}
