import AppKit
import Carbon

/// Shows a capture shortcut and lets the user change it.
/// While recording, the global hotkey is suspended so the key press is not swallowed.
final class ShortcutRecorderView: NSStackView {
    private let field = NSTextField(labelWithString: "")
    private let fieldBox = NSView()
    private let setButton = NSButton()
    private let restoreButton = NSButton()
    private var monitor: Any?
    private let slot: HotkeyManager.HotkeySlot
    private let defaultShortcut: (keyCode: UInt32, modifiers: UInt32)

    init(slot: HotkeyManager.HotkeySlot, defaultShortcut: (keyCode: UInt32, modifiers: UInt32)) {
        self.slot = slot
        self.defaultShortcut = defaultShortcut
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 10
        alignment = .centerY

        field.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        field.alignment = .center
        field.translatesAutoresizingMaskIntoConstraints = false
        fieldBox.wantsLayer = true
        fieldBox.layer?.cornerRadius = 6
        fieldBox.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        fieldBox.translatesAutoresizingMaskIntoConstraints = false
        fieldBox.addSubview(field)
        NSLayoutConstraint.activate([
            fieldBox.widthAnchor.constraint(equalToConstant: 96),
            fieldBox.heightAnchor.constraint(equalToConstant: 28),
            field.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor),
            field.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: -4),
        ])

        setButton.bezelStyle = .rounded
        setButton.target = self
        setButton.action = #selector(setClicked)
        setButton.setAccessibilityIdentifier("feishushot.changeShortcut.\(slot)")
        restoreButton.title = L10n.shortcutRestore
        restoreButton.bezelStyle = .rounded
        restoreButton.target = self
        restoreButton.action = #selector(restoreClicked)
        restoreButton.setAccessibilityIdentifier("feishushot.resetShortcut.\(slot)")

        [fieldBox, setButton, restoreButton].forEach(addArrangedSubview)
        refresh()
        NotificationCenter.default.addObserver(forName: .languageDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.restoreButton.title = L10n.shortcutRestore
            self?.refresh()
        }
        NotificationCenter.default.addObserver(forName: .hotkeyDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func cancelRecording() {
        guard monitor != nil else { return }
        stopRecording()
    }

    private func refresh() {
        guard monitor == nil else { return }
        setButton.title = L10n.shortcutSet
        let current = ShortcutStore.current(for: slot)
        field.stringValue = current.map {
            HotkeyManager.modifierString($0.modifiers) + HotkeyManager.keyString($0.keyCode)
        } ?? "—"
        field.toolTip = current == nil && slot == .screenRecording ? L10n.shortcutConflictScreenshot : nil
        restoreButton.isHidden = !ShortcutStore.hasCustom(slot)
        setButton.isEnabled = !HotkeyManager.shared.isRecording
        restoreButton.isEnabled = setButton.isEnabled
    }

    @objc private func setClicked() {
        if monitor != nil {
            stopRecording()
            return
        }
        guard !HotkeyManager.shared.isRecording else { return }
        setButton.title = L10n.shortcutCancel
        field.stringValue = L10n.shortcutWaiting
        restoreButton.isHidden = true

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let pressed = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == UInt16(kVK_Escape) && pressed.isEmpty {
                self.stopRecording()
                return nil
            }
            let modifiers = HotkeyManager.carbonModifiers(from: event.modifierFlags)
            let keyCode = UInt32(event.keyCode)
            if modifiers == 0 && !HotkeyManager.isFunctionKey(keyCode) {
                self.stopRecording()
                self.alert(L10n.shortcutNeedsModifierTitle, L10n.shortcutNeedsModifier)
                return nil
            }
            if let conflict = self.conflict(keyCode: keyCode, modifiers: modifiers) {
                self.stopRecording()
                self.alert(L10n.shortcutConflictTitle, conflict)
                return nil
            }
            ShortcutStore.store(keyCode: keyCode, modifiers: modifiers, for: self.slot)
            self.stopRecording()
            return nil
        }
        HotkeyManager.shared.beginRecording()
    }

    @objc private func restoreClicked() {
        if let conflict = conflict(keyCode: defaultShortcut.keyCode, modifiers: defaultShortcut.modifiers) {
            alert(L10n.shortcutConflictTitle, conflict)
            return
        }
        ShortcutStore.clear(slot)
    }

    private func conflict(keyCode: UInt32, modifiers: UInt32) -> String? {
        HotkeyManager.shared.hotkeyConflictMessage(forKeyCode: keyCode, modifiers: modifiers, assigningTo: slot)
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotkeyManager.shared.endRecording()
        refresh()
    }

    private func alert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
