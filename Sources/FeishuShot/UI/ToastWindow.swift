import AppKit

class ToastWindow: NSPanel {
    private static var current: ToastWindow?

    static var captureExcludedWindowNumbers: [CGWindowID] {
        if Thread.isMainThread {
            return captureExcludedWindowNumbersOnMain()
        }
        return DispatchQueue.main.sync {
            captureExcludedWindowNumbersOnMain()
        }
    }

    /// Shows a transient toast. When `topAnchor` is set (a point in screen
    /// coordinates), the toast hangs just below that point with its horizontal
    /// center aligned to it — used to pin the hint to the top-center of a
    /// selection. When `centerAnchor` is set, the toast is centered on that
    /// point — used to place the hint in the middle of a selection. Otherwise
    /// the toast is centered on `screen`.
    static func show(
        message: String,
        on screen: NSScreen? = nil,
        topAnchor: NSPoint? = nil,
        centerAnchor: NSPoint? = nil,
        duration: TimeInterval = 1.5
    ) {
        present(ToastContentView(message: message), on: screen, topAnchor: topAnchor,
                centerAnchor: centerAnchor, duration: duration)
    }

    static func showClipboardSuccess(on screen: NSScreen? = nil) {
        let view = ToastContentView(message: L10n.copiedToClipboard, style: .clipboardSuccess)
        let center = (screen ?? NSScreen.main).map {
            clipboardSuccessCenter(in: $0.frame, toastHeight: view.bounds.height)
        }
        present(view, on: screen, topAnchor: nil, centerAnchor: center, duration: 1.5)
    }

    static func clipboardSuccessCenter(in screenFrame: NSRect, toastHeight: CGFloat) -> NSPoint {
        let topInset: CGFloat = 95
        return NSPoint(x: screenFrame.midX, y: screenFrame.maxY - topInset - toastHeight / 2)
    }

    private static func present(
        _ view: NSView, on screen: NSScreen?, topAnchor: NSPoint?, centerAnchor: NSPoint?, duration: TimeInterval
    ) {
        current?.orderOut(nil)

        let toast = ToastWindow(content: view)
        current = toast

        if let anchor = topAnchor {
            let x = anchor.x - toast.frame.width / 2
            let y = anchor.y - toast.frame.height - 12
            toast.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let anchor = centerAnchor {
            let x = anchor.x - toast.frame.width / 2
            let y = anchor.y - toast.frame.height / 2
            toast.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let screen = screen ?? NSScreen.main {
            let x = screen.frame.midX - toast.frame.width / 2
            let y = screen.frame.midY - toast.frame.height / 2
            toast.setFrameOrigin(NSPoint(x: x, y: y))
        }

        toast.alphaValue = 0
        toast.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            toast.animator().alphaValue = 1.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                toast.animator().alphaValue = 0.0
            }, completionHandler: {
                toast.orderOut(nil)
                if current === toast { current = nil }
            })
        }
    }

    /// Immediately hides any visible toast. Safe to call when none is showing.
    static func dismiss() {
        _ = dismissForCaptureIfNeeded()
    }

    @discardableResult
    static func dismissForCaptureIfNeeded() -> Bool {
        if Thread.isMainThread {
            return dismissForCaptureIfNeededOnMain()
        }
        return DispatchQueue.main.sync {
            dismissForCaptureIfNeededOnMain()
        }
    }

    private static func captureExcludedWindowNumbersOnMain() -> [CGWindowID] {
        guard let window = current, window.isVisible else { return [] }
        let windowNumber = window.windowNumber
        guard windowNumber > 0 else { return [] }
        return [CGWindowID(windowNumber)]
    }

    private static func dismissForCaptureIfNeededOnMain() -> Bool {
        guard let window = current, window.isVisible else {
            current = nil
            return false
        }
        window.orderOut(nil)
        current = nil
        return true
    }

    private init(content: NSView) {
        super.init(
            contentRect: content.bounds,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver + 3
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        sharingType = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        contentView = content
    }
}

final class ToastContentView: NSView {
    enum Style {
        case standard
        case clipboardSuccess
    }

    private let message: String
    private let style: Style
    private let font: NSFont
    private static let successBackground = NSColor(srgbRed: 224 / 255, green: 249 / 255, blue: 222 / 255, alpha: 1)
    private static let successBorder = NSColor(srgbRed: 62 / 255, green: 141 / 255, blue: 65 / 255, alpha: 1)
    private static let successBadge = NSColor(srgbRed: 47 / 255, green: 162 / 255, blue: 72 / 255, alpha: 1)
    private static let successText = NSColor(srgbRed: 31 / 255, green: 35 / 255, blue: 41 / 255, alpha: 1)

    init(message: String, style: Style = .standard) {
        self.message = message
        self.style = style
        let success = style == .clipboardSuccess
        let font = NSFont.systemFont(ofSize: success ? 14 : 12, weight: success ? .semibold : .medium)
        self.font = font
        let textWidth = ceil(message.size(withAttributes: [.font: font]).width)
        let size = NSSize(width: textWidth + (success ? 68 : 24), height: success ? 56 : 32)
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let success = style == .clipboardSuccess
        let inset: CGFloat = success ? 0.5 : 1
        let radius: CGFloat = success ? 6 : 8
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
        (success ? Self.successBackground : AdaptiveChrome.floatingBackground).setFill()
        path.fill()

        (success ? Self.successBorder : AdaptiveChrome.border).setStroke()
        path.lineWidth = success ? 0.75 : 0.5
        path.stroke()

        if success {
            drawSuccessBadge()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: success ? Self.successText : NSColor.labelColor,
            .font: font
        ]
        let size = message.size(withAttributes: attrs)
        let textOrigin = NSPoint(
            x: success ? 45 : (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2
        )
        message.draw(at: textOrigin, withAttributes: attrs)
    }

    private func drawSuccessBadge() {
        let diameter: CGFloat = 15
        let badge = NSRect(x: 21, y: (bounds.height - diameter) / 2, width: diameter, height: diameter)
        Self.successBadge.setFill()
        NSBezierPath(ovalIn: badge).fill()

        let check = NSBezierPath()
        check.move(to: NSPoint(x: badge.midX - 2.8, y: badge.midY))
        check.line(to: NSPoint(x: badge.midX - 0.8, y: badge.midY - 2))
        check.line(to: NSPoint(x: badge.midX + 3.1, y: badge.midY + 1.9))
        check.lineWidth = 1.4
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.white.setStroke()
        check.stroke()
    }
}
