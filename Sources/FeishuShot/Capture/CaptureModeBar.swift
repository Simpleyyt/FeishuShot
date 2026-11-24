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

private final class ModeTabButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class CaptureModeBar: NSView {
    private let buttons: [NSButton]
    var onModeChanged: ((CaptureMode) -> Void)?

    init(in bounds: NSRect) {
        buttons = CaptureMode.allCases.map { ModeTabButton(title: $0.title, target: nil, action: nil) }
        let font = NSFont.systemFont(ofSize: 18, weight: .medium)
        let widths = CaptureMode.allCases.map {
            max(60, ceil(($0.title as NSString).size(withAttributes: [.font: font]).width) + 24)
        }
        let gap: CGFloat = 14
        let width = 42 + widths.reduce(0, +) + CGFloat(widths.count - 1) * gap + 12
        super.init(frame: NSRect(x: floor(bounds.midX - width / 2), y: bounds.maxY - 53, width: width, height: 49))
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor

        let grip = ToolbarDragHandle(frame: NSRect(x: 11, y: 15, width: 18, height: 18))
        var dragOrigin = frame.origin
        grip.onDragStart = { [weak self] in
            if let self { dragOrigin = self.frame.origin }
        }
        grip.onDrag = { [weak self] delta in
            guard let self, let host = self.superview else { return }
            self.frame = EditorToolbarPlacement.draggedToolbarRect(
                NSRect(origin: dragOrigin, size: self.frame.size).offsetBy(dx: delta.width, dy: delta.height),
                in: host.bounds
            )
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
