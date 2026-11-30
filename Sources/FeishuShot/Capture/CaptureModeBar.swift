import AppKit

enum CaptureMode: Int, CaseIterable {
    case screenshot, scroll, recording, text

    var title: String {
        switch self {
        case .screenshot: return Localizer.string("captureModeScreenshot")
        case .scroll: return L10n.tipScrollCapture
        case .recording: return Localizer.string("captureModeRecording")
        case .text: return L10n.tipOCR
        }
    }
}

final class ModeTabButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

final class CaptureModeBar: NSView {
    private let buttons: [NSButton]
    private let preferredSize: NSSize
    private static let notchGap: CGFloat = 8
    var onModeChanged: ((CaptureMode) -> Void)?

    convenience init(in bounds: NSRect, screen: NSScreen?) {
        self.init(in: bounds, notch: Self.notchFrame(on: screen, in: bounds))
    }

    init(in bounds: NSRect, notch: NSRect?) {
        buttons = CaptureMode.allCases.map { ModeTabButton(title: $0.title, target: nil, action: nil) }
        let font = NSFont.systemFont(ofSize: 18, weight: .medium)
        let widths = CaptureMode.allCases.map {
            max(60, ceil(($0.title as NSString).size(withAttributes: [.font: font]).width) + 24)
        }
        let gap: CGFloat = 14
        let width = 42 + widths.reduce(0, +) + CGFloat(widths.count - 1) * gap + 12
        let preferredSize = NSSize(width: width, height: 49)
        self.preferredSize = preferredSize
        super.init(frame: Self.initialFrame(size: preferredSize, in: bounds, notch: notch))
        setBoundsSize(preferredSize)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor

        let grip = ToolbarDragHandle(frame: NSRect(x: 11, y: 15, width: 18, height: 18))
        grip.moveCursor = SelectionView.moveSelectionCursor
        var dragOrigin = frame.origin
        grip.onDragStart = { [weak self] in
            if let self { dragOrigin = self.frame.origin }
        }
        grip.onDrag = { [weak self] delta in
            guard let self, let host = self.superview else { return }
            let proposed = NSRect(origin: dragOrigin, size: self.frame.size)
                .offsetBy(dx: delta.width, dy: delta.height)
            let clamped = EditorToolbarPlacement.draggedToolbarRect(proposed, in: host.bounds)
            self.setFrameOrigin(clamped.origin)
        }
        addSubview(grip)

        var x: CGFloat = 42
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: x, y: 8, width: widths[index], height: 33)
            button.isBordered = false
            button.font = font
            button.wantsLayer = true
            button.layer?.cornerRadius = 4
            button.tag = index
            button.target = self
            button.action = #selector(selectMode(_:))
            button.setAccessibilityIdentifier("feishushot.captureMode.\(CaptureMode.allCases[index])")
            addSubview(button)
            x += widths[index] + gap
        }
        select(.screenshot)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func place(in bounds: NSRect, screen: NSScreen?) {
        let notch = Self.notchFrame(on: screen, in: bounds)
        frame = Self.initialFrame(size: preferredSize, in: bounds, notch: notch)
        setBoundsSize(preferredSize)
    }

    static func initialFrame(size: NSSize, in bounds: NSRect, notch: NSRect?) -> NSRect {
        var frameSize = size
        if let notch {
            let sideWidth = max(notch.minX - bounds.minX, bounds.maxX - notch.maxX) - 2 * notchGap
            if sideWidth > 0, sideWidth < size.width {
                frameSize = NSSize(width: sideWidth, height: floor(size.height * sideWidth / size.width))
            }
        }
        let frame = NSRect(x: floor(bounds.midX - frameSize.width / 2),
                           y: max(bounds.minY, bounds.maxY - frameSize.height - 4),
                           width: frameSize.width, height: frameSize.height)
        return avoidingNotch(frame, in: bounds, notch: notch)
    }

    private static func avoidingNotch(_ frame: NSRect, in bounds: NSRect, notch: NSRect?) -> NSRect {
        guard let notch, frame.intersects(notch) else { return frame }
        let left = notch.minX - notchGap - frame.width
        let right = notch.maxX + notchGap
        let candidates = [left, right].filter {
            $0 >= bounds.minX + notchGap && $0 + frame.width <= bounds.maxX - notchGap
        }
        guard let x = candidates.min(by: { abs($0 - frame.minX) < abs($1 - frame.minX) }) else { return frame }
        return NSRect(origin: NSPoint(x: x, y: frame.minY), size: frame.size)
    }

    private static func notchFrame(on screen: NSScreen?, in bounds: NSRect) -> NSRect? {
        guard let screen, screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
              !left.isEmpty, !right.isEmpty, right.minX > left.maxX else { return nil }
        return NSRect(x: bounds.minX + left.maxX - screen.frame.minX,
                      y: bounds.maxY - screen.safeAreaInsets.top,
                      width: right.minX - left.maxX,
                      height: screen.safeAreaInsets.top)
    }

    func select(_ mode: CaptureMode) {
        for (index, button) in buttons.enumerated() {
            let selected = mode.rawValue == index
            button.layer?.backgroundColor = (selected ? NSColor.white : .clear).cgColor
            button.attributedTitle = NSAttributedString(string: CaptureMode.allCases[index].title, attributes: [
                .font: button.font ?? .systemFont(ofSize: 18), .foregroundColor: selected ? NSColor.black : .white,
            ])
            button.setAccessibilityValue(NSNumber(value: selected))
        }
    }

    @objc private func selectMode(_ button: NSButton) {
        guard let mode = CaptureMode(rawValue: button.tag) else { return }
        select(mode)
        onModeChanged?(mode)
    }
}
