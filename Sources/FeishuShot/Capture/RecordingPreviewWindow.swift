import AppKit
import AVKit

struct RecordingRange {
    let start: Double
    let end: Double

    var timeRange: CMTimeRange {
        CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                    end: CMTime(seconds: end, preferredTimescale: 600))
    }
}

func recordingClock(_ seconds: Double) -> String {
    let total = seconds.isFinite ? max(0, Int(seconds)) : 0
    return String(format: "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
}

@MainActor
final class RecordingPreviewWindow: NSWindowController, NSWindowDelegate {
    enum Destination { case download, clipboard }

    struct Output {
        let destination: Destination
        let range: RecordingRange
    }

    private let player: AVPlayer
    private let duration: Double
    private let timeline: RecordingTimeline
    private let label = NSTextField(labelWithString: "")
    private let play = NSButton()
    private var observer: Any?
    private var completion: ((Output?) -> Void)?

    static func present(movie: URL, duration: Double, screen: NSScreen, range: RecordingRange?) async -> Output? {
        let preview = RecordingPreviewWindow(movie: movie, duration: duration, screen: screen, range: range)
        return await withCheckedContinuation { continuation in
            preview.completion = { [preview] output in
                preview.completion = nil
                continuation.resume(returning: output)
            }
            preview.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            preview.window?.orderFrontRegardless()
            preview.window?.makeKeyAndOrderFront(nil)
        }
    }

    private init(movie: URL, duration: Double, screen: NSScreen, range: RecordingRange?) {
        player = AVPlayer(url: movie)
        self.duration = duration
        let width = min(640, screen.visibleFrame.width)
        let videoHeight = min(484, max(162, screen.visibleFrame.height - 98))
        timeline = RecordingTimeline(frame: NSRect(x: 1, y: 40, width: width - 2, height: 26),
                                     duration: duration, range: range)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: videoHeight + 98),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: window)
        window.isReleasedWhenClosed = false
        window.title = Localizer.string("captureRecordingPreview")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 450, height: 260)
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .white
        window.delegate = self
        window.center()
        guard let content = window.contentView else { return }
        let titleBar = RecordingTitleBar(frame: NSRect(x: 0, y: videoHeight + 66, width: width, height: 32))
        titleBar.autoresizingMask = [.width, .minYMargin]
        let title = NSTextField(labelWithString: window.title)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = NSColor(srgbRed: 100 / 255, green: 100 / 255, blue: 100 / 255, alpha: 1)
        title.frame = NSRect(x: 82, y: 6, width: width - 100, height: 18)
        title.autoresizingMask = [.width]
        titleBar.addSubview(title)
        content.addSubview(titleBar)

        let video = AVPlayerView(frame: NSRect(x: 1, y: 66, width: width - 2, height: videoHeight))
        video.autoresizingMask = [.width, .height]
        video.controlsStyle = .none
        video.showsFullScreenToggleButton = false
        video.player = player
        content.addSubview(video)
        timeline.onSeek = { [weak self] time in self?.seek(to: time) }
        timeline.autoresizingMask = [.width]
        content.addSubview(timeline)
        play.frame = NSRect(x: 12, y: 5, width: 26, height: 30)
        play.isBordered = false
        play.target = self
        play.action = #selector(togglePlaying)
        content.addSubview(play)
        setPlaying(false)

        label.frame = NSRect(x: 50, y: 10, width: 250, height: 20)
        label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        label.textColor = captureSecondaryText
        content.addSubview(label)
        let copyWidth = makeOutputButton(title: Localizer.string("captureRecordingCopy"), trailing: 11,
                                         action: #selector(copyRecording), in: content)
        _ = makeOutputButton(title: Localizer.string("captureRecordingDownload"), trailing: 21 + copyWidth,
                             action: #selector(download), in: content)
        seek(to: timeline.range.start)
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.updatePlayback(seconds: time.seconds) }
        }
    }

    required init?(coder: NSCoder) { nil }

    private func makeOutputButton(title: String, trailing: CGFloat, action: Selector, in content: NSView) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12)
        let width = max(48, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 16)
        let button = NSButton(title: title, target: self, action: action)
        button.frame = NSRect(x: content.bounds.width - trailing - width, y: 5, width: width, height: 30)
        button.isBordered = false
        button.autoresizingMask = [.minXMargin]
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.layer?.backgroundColor = captureButtonBlue.cgColor
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font, .foregroundColor: NSColor.white,
        ])
        content.addSubview(button)
        return width
    }

    private func updatePlayback(seconds: Double) {
        guard seconds.isFinite else { return }
        if player.rate > 0, seconds >= timeline.range.end {
            player.pause()
            setPlaying(false)
        }
        timeline.playhead = seconds
        label.stringValue = "\(recordingClock(seconds)) / \(recordingClock(duration))"
    }

    private func seek(to seconds: Double) {
        player.pause()
        setPlaying(false)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        updatePlayback(seconds: seconds)
    }

    private func setPlaying(_ playing: Bool) {
        play.image = FeishuVectorIcon.retinaImage(
            playing ? "recordPause" : "recordPlay", size: 20, color: toolbarIconGray
        )
        play.setAccessibilityLabel(playing ? Localizer.string("recordingPause") : Localizer.string("captureRecordingPlay"))
    }

    @objc private func togglePlaying() {
        if player.rate != 0 {
            player.pause()
            setPlaying(false)
        } else {
            let seconds = player.currentTime().seconds
            if !seconds.isFinite || seconds < timeline.range.start || seconds >= timeline.range.end - 0.03 {
                seek(to: timeline.range.start)
            }
            player.play()
            setPlaying(true)
        }
    }

    @objc private func download() { finish(Output(destination: .download, range: timeline.range)) }
    @objc private func copyRecording() { finish(Output(destination: .clipboard, range: timeline.range)) }

    func windowWillClose(_ notification: Notification) {
        player.pause()
        if let observer { player.removeTimeObserver(observer); self.observer = nil }
        let callback = completion
        completion = nil
        callback?(nil)
    }

    private func finish(_ output: Output) {
        let callback = completion
        completion = nil
        window?.close()
        callback?(output)
    }
}

@MainActor
private final class RecordingTitleBar: NSView {
    private static let shade = NSGradient(colorsAndLocations:
        (.white, 0),
        (.white, 0.5),
        (NSColor(white: 0.98, alpha: 1), 0.79),
        (NSColor(white: 0.95, alpha: 1), 1)
    )

    override func draw(_ dirtyRect: NSRect) {
        Self.shade?.draw(in: bounds, angle: -90)
        NSColor(white: 0.78, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}

@MainActor
private final class RecordingTimeline: NSView {
    private enum Drag { case start, end, playhead }

    private static let topShadow = NSGradient(colorsAndLocations:
        (.black.withAlphaComponent(0.20), 0.0),
        (.black.withAlphaComponent(0.04), 0.5),
        (.black.withAlphaComponent(0), 0.85)
    )
    private let duration: Double
    private var drag = Drag.playhead
    private(set) var range: RecordingRange
    var playhead: Double = 0 { didSet { needsDisplay = true } }
    var onSeek: ((Double) -> Void)?

    init(frame: NSRect, duration: Double, range: RecordingRange?) {
        self.duration = duration
        self.range = range ?? RecordingRange(start: 0, end: duration)
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let left = x(at: range.start)
        let right = x(at: range.end)
        NSColor(srgbRed: 31 / 255, green: 35 / 255, blue: 41 / 255, alpha: 1).setFill()
        bounds.fill()
        NSColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 0.7).setFill()
        NSRect(x: 0, y: 0, width: left, height: bounds.height).fill()
        NSRect(x: right, y: 0, width: bounds.maxX - right, height: bounds.height).fill()
        feishuBlue.setFill()
        for center in [left, right] {
            let rect = NSRect(x: center - 5.5, y: 0, width: 11, height: bounds.height)
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
        }
        NSColor.black.withAlphaComponent(0.32).setFill()
        for center in [left, right] {
            NSRect(x: center - 2, y: 5, width: 1, height: bounds.height - 10).fill()
            NSRect(x: center + 1, y: 5, width: 1, height: bounds.height - 10).fill()
        }
        NSColor(srgbRed: 64 / 255, green: 190 / 255, blue: 242 / 255, alpha: 1).setFill()
        let markerX = min(max(x(at: playhead) - 1.5, 11), bounds.width - 14)
        let marker = NSRect(x: markerX, y: 2, width: 3, height: bounds.height - 4)
        NSBezierPath(roundedRect: marker, xRadius: 1, yRadius: 1).fill()
        Self.topShadow?.draw(in: bounds, angle: -90)
    }

    private func x(at seconds: Double) -> CGFloat {
        6 + (bounds.width - 12) * CGFloat(min(duration, max(0, seconds)) / duration)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let left = abs(point.x - x(at: range.start))
        let right = abs(point.x - x(at: range.end))
        drag = min(left, right) > 9 ? .playhead : (left <= right ? .start : .end)
        update(at: point.x)
    }

    override func mouseDragged(with event: NSEvent) { update(at: convert(event.locationInWindow, from: nil).x) }

    private func update(at x: CGFloat) {
        let proposed = duration * Double(min(1, max(0, (x - 6) / (bounds.width - 12))))
        let minimum = min(0.15, duration)
        switch drag {
        case .start:
            range = RecordingRange(start: max(0, min(proposed, range.end - minimum)), end: range.end)
            onSeek?(range.start)
        case .end:
            range = RecordingRange(start: range.start, end: min(duration, max(proposed, range.start + minimum)))
            onSeek?(range.end)
        case .playhead:
            onSeek?(min(range.end, max(range.start, proposed)))
        }
        needsDisplay = true
    }
}
