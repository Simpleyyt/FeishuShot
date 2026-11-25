import AppKit

/// The floating choice lists used by capture tools. They stay above the
/// full-screen selection and close independently of the capture session.
final class CaptureChoiceList: NSView {
    struct Choice {
        let title: String
        var isChecked = false
        var isEnabled = true
        var action: (() -> Void)?
    }

    private static weak var current: CaptureChoiceList?
    private var mouseMonitor: Any?
    private var onDismiss: (() -> Void)?

    @discardableResult
    static func dismissCurrent() -> Bool {
        guard let current else { return false }
        current.close()
        return true
    }

    static func show(_ choices: [Choice], anchoredTo anchor: NSRect,
                     in host: NSView, prefersAbove: Bool, width: CGFloat, checkboxes: Bool = false,
                     heading: String? = nil, toggleRegion: NSRect? = nil, onDismiss: (() -> Void)? = nil) {
        if dismissCurrent() { onDismiss?(); return }
        let padding: CGFloat = checkboxes || heading != nil ? 4 : 6
        let rowHeight: CGFloat = heading == nil ? 37 : 38
        let firstChoiceY: CGFloat = heading == nil ? 0 : rowHeight
        let documentHeight = CGFloat(choices.count) * rowHeight + firstChoiceY
        let edge: CGFloat = 6
        let maxHeight = min(heading == nil ? 286 : 480, host.bounds.height - 2 * edge)
        let height = min(maxHeight, documentHeight + 2 * padding)
        guard height > 0 else { onDismiss?(); return }
        let above = anchor.maxY + edge
        let below = anchor.minY - height - edge
        let fitsAbove = above + height < host.bounds.maxY - edge
        let fitsBelow = below > host.bounds.minY + edge
        let proposedY = (prefersAbove && fitsAbove) || !fitsBelow ? above : below
        let list = CaptureChoiceList(frame: NSRect(
            x: max(host.bounds.minX + edge, min(anchor.maxX - width, host.bounds.maxX - width - edge)),
            y: max(host.bounds.minY + edge, min(proposedY, host.bounds.maxY - height - edge)),
            width: width, height: height
        ))
        list.appearance = NSAppearance(named: .aqua)
        list.wantsLayer = true
        list.layer?.cornerRadius = 8
        list.layer?.borderColor = NSColor(white: 0.82, alpha: 1).cgColor
        list.layer?.borderWidth = 0.5
        list.layer?.backgroundColor = NSColor.white.cgColor
        list.layer?.shadowColor = NSColor.black.cgColor
        list.layer?.shadowOpacity = 0.14
        list.layer?.shadowRadius = 8
        list.layer?.shadowOffset = CGSize(width: 0, height: -3)

        let scroll = NSScrollView(frame: list.bounds.insetBy(dx: 1, dy: padding))
        let document = FlippedChoiceView(frame: NSRect(x: 0, y: 0, width: scroll.contentSize.width,
                                                       height: documentHeight))
        scroll.hasVerticalScroller = document.frame.height > scroll.frame.height
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = document
        if let heading {
            let label = NSTextField(labelWithString: heading)
            label.font = .systemFont(ofSize: 14)
            label.textColor = NSColor(srgbRed: 143 / 255, green: 149 / 255, blue: 158 / 255, alpha: 1)
            label.sizeToFit()
            label.frame.origin = CGPoint(x: 9, y: floor((rowHeight - label.frame.height) / 2))
            document.addSubview(label)
        }
        for (index, choice) in choices.enumerated() {
            let row = ChoiceRow(choice: choice, checkboxes: checkboxes, onPress: { [weak list] in
                if checkboxes {
                    choice.action?()
                } else {
                    list?.close()
                    if let action = choice.action { DispatchQueue.main.async(execute: action) }
                }
            })
            row.frame = NSRect(x: 5, y: firstChoiceY + CGFloat(index) * rowHeight, width: document.bounds.width - 10, height: rowHeight)
            document.addSubview(row)
        }
        list.addSubview(scroll)
        host.addSubview(list, positioned: .above, relativeTo: nil)
        current = list
        list.onDismiss = onDismiss
        if heading != nil { scroll.flashScrollers() }
        list.mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak list] event in
            guard let list else { return event }
            if let toggleRegion, event.type == .leftMouseDown, event.window === list.window,
               let host = list.superview, toggleRegion.contains(host.convert(event.locationInWindow, from: nil)) {
                return event
            }
            if event.window !== list.window || !list.bounds.contains(list.convert(event.locationInWindow, from: nil)) {
                list.close()
            }
            return event
        }
    }

    private func close() {
        if Self.current === self { Self.current = nil }
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        removeFromSuperview()
        notifyDismissal()
    }

    private func notifyDismissal() {
        let notify = onDismiss
        onDismiss = nil
        notify?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            if Self.current === self { Self.current = nil }
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
            notifyDismissal()
        }
    }
}

private final class FlippedChoiceView: NSView {
    override var isFlipped: Bool { true }
}

private final class ChoiceRow: NSButton {
    private let onPress: () -> Void
    private var choice: CaptureChoiceList.Choice
    private let checkboxes: Bool
    private var hovering = false
    private var tracking: NSTrackingArea?

    init(choice: CaptureChoiceList.Choice, checkboxes: Bool, onPress: @escaping () -> Void) {
        self.choice = choice
        self.checkboxes = checkboxes
        self.onPress = onPress
        super.init(frame: .zero)
        isBordered = false
        isEnabled = choice.isEnabled
        setAccessibilityLabel(choice.title)
        if checkboxes { setAccessibilityRole(.checkBox); setAccessibilityValue(NSNumber(value: choice.isChecked)) }
        target = self
        action = #selector(selected)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .inVisibleRect, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if hovering && isEnabled {
            NSColor(white: 0.94, alpha: 1).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        let ink = isEnabled ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.17, alpha: 1) : .disabledControlTextColor
        if checkboxes {
            let rect = NSRect(x: 10, y: bounds.midY - 8, width: 16, height: 16)
            let box = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
            if choice.isChecked {
                captureButtonBlue.setFill()
                box.fill()
                FeishuVectorIcon.image("tickWhite", size: 12, color: .white).draw(in: rect.insetBy(dx: 2, dy: 2))
            } else {
                NSColor(white: 0.58, alpha: 1).setStroke()
                box.stroke()
            }
        } else if choice.isChecked {
            FeishuVectorIcon.image("tickBlack", size: 12, color: captureButtonBlue, respectsEmbeddedColors: false)
                .draw(in: NSRect(x: bounds.maxX - 17, y: bounds.midY - 6, width: 12, height: 12))
        }
        let title = NSAttributedString(string: choice.title, attributes: [
            .font: NSFont.systemFont(ofSize: checkboxes ? 13 : 14), .foregroundColor: ink,
        ])
        title.draw(at: CGPoint(x: checkboxes ? 35 : 6.5, y: floor(bounds.midY - title.size().height / 2)))
    }

    @objc private func selected() {
        if checkboxes {
            choice.isChecked.toggle()
            setAccessibilityValue(NSNumber(value: choice.isChecked))
            needsDisplay = true
        }
        onPress()
    }
}
