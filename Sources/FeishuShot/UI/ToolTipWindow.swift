import AppKit

/// Single-instance hover tooltip used by the editor toolbar
/// Draws the screenshot editor's dark tooltip and pointer.
final class ToolTipWindow: NSPanel {
    private static var current: ToolTipWindow?
    private static var pendingWorkItem: DispatchWorkItem?

    /// `anchor` is the screen-space rect of the hovered control. The tip
    /// pops above it, horizontally centered.
    static func show(text: String, anchor: NSRect, delay: TimeInterval = 0.35) {
        cancelPending()
        let work = DispatchWorkItem {
            present(text: text, anchor: anchor)
        }
        pendingWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    static func hide() {
        cancelPending()
        current?.orderOut(nil)
        current = nil
    }

    private static func cancelPending() {
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
    }

    private static func present(text: String, anchor: NSRect) {
        current?.orderOut(nil)

        let tip = ToolTipWindow(text: text)
        current = tip

        let x = anchor.midX - tip.frame.width / 2
        let y = anchor.maxY
        tip.setFrameOrigin(NSPoint(x: x, y: y))

        tip.alphaValue = 0
        tip.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            tip.animator().alphaValue = 1.0
        }
    }

    private init(text: String) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12)
        ]
        let textSize = text.size(withAttributes: attrs)
        let size = NSSize(
            width: ceil(textSize.width) + 24,
            height: 48
        )

        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver + 4
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        contentView = ToolTipContentView(frame: NSRect(origin: .zero, size: size), text: text)
    }
}

private final class ToolTipContentView: NSView {
    private let text: String

    init(frame: NSRect, text: String) {
        self.text = text
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let pointerHeight: CGFloat = 4
        let body = NSRect(x: bounds.minX, y: bounds.minY + pointerHeight,
                          width: bounds.width, height: bounds.height - pointerHeight)
        let path = NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4)
        path.move(to: NSPoint(x: bounds.midX - 5, y: body.minY + 1))
        path.line(to: NSPoint(x: bounds.midX, y: bounds.minY))
        path.line(to: NSPoint(x: bounds.midX + 5, y: body.minY + 1))
        path.close()
        NSColor(srgbRed: 30 / 255, green: 34 / 255, blue: 40 / 255, alpha: 0.948).setFill()
        path.fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 12)
        ]
        let size = text.size(withAttributes: attrs)
        let textRect = NSRect(
            x: (bounds.width - size.width) / 2,
            y: body.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        text.draw(in: textRect, withAttributes: attrs)
    }
}
