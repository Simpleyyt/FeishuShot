import AppKit
import AVFoundation

struct CaptureRecordingOptions {
    enum Format {
        case mp4, gif
    }

    var format: Format
    var capturesAudio: Bool
    var capturesMicrophone: Bool
    var showsCamera: Bool
    var highlightsCursor: Bool
    var showsClickEffects: Bool
}

final class CaptureModeButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

let captureSecondaryText = NSColor(srgbRed: 100 / 255, green: 106 / 255, blue: 115 / 255, alpha: 1)
private let captureMutedIcon = NSColor(srgbRed: 143 / 255, green: 149 / 255, blue: 158 / 255, alpha: 1)
private let captureDisabledIcon = NSColor(srgbRed: 187 / 255, green: 191 / 255, blue: 196 / 255, alpha: 1)
let captureButtonBlue = NSColor(srgbRed: 20 / 255, green: 86 / 255, blue: 240 / 255, alpha: 1)

private func recordingFont(ofSize size: CGFloat, light: Bool = false) -> NSFont {
    let family: String
    switch Defaults.language {
    case .zh: family = "PingFangSC"
    case .zhTW: family = "PingFangTC"
    default: return .systemFont(ofSize: size)
    }
    let weight = light ? "Light" : "Regular"
    return NSFont(name: "\(family)-\(weight)", size: size) ?? .systemFont(ofSize: size)
}


final class CaptureScrollControls: NSView {
    private let onStart: () -> Void
    private let startButton: NSButton
    private let helpButton: NSButton
    private var help: ScrollCaptureHelpPanel?

    init(onStart: @escaping () -> Void) {
        self.onStart = onStart
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        startButton = Self.makeButton(title: Localizer.string("captureScrollStart"), font: font)
        helpButton = Self.makeButton(title: Localizer.string("captureScrollHelp"), font: font,
                                     icon: FeishuVectorIcon.toolbarImage("longScreenshotHelp", size: 18))
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: 44))
        startButton.target = self
        startButton.action = #selector(start)
        helpButton.target = self
        helpButton.action = #selector(showHelp)
        addSubview(startButton)
        addSubview(helpButton)
    }

    required init?(coder: NSCoder) { nil }

    func place(near selection: NSRect, in available: NSRect) {
        let startWidth = startButton.frame.width
        let helpWidth = helpButton.frame.width
        let gap: CGFloat = 12
        let height = startButton.frame.height
        let minimumWidth = startWidth + gap + helpWidth
        let keepsStartCentered = selection.width >= startWidth + 2 * (helpWidth + gap)
        let preferredWidth = keepsStartCentered ? (selection.width + startWidth) / 2 : minimumWidth
        let width = max(minimumWidth, min(preferredWidth, available.width))
        let preferredX = selection.midX - (keepsStartCentered ? startWidth : width) / 2
        let below = selection.minY - height - gap
        let above = selection.maxY + gap
        let spaceBelow = selection.minY - available.minY
        let spaceAbove = available.maxY - selection.maxY
        let preferredY = below >= available.minY || spaceBelow >= spaceAbove ? below : above
        frame = NSRect(
            x: min(max(preferredX, available.minX), max(available.minX, available.maxX - width)),
            y: min(max(preferredY, available.minY), max(available.minY, available.maxY - height)),
            width: width, height: height
        )
        helpButton.frame.origin.x = width - helpWidth
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { dismissHelp(restoreFocus: false) }
        super.viewWillMove(toWindow: newWindow)
    }

    var isShowingHelp: Bool { help != nil }

    func isHelpWindow(_ window: NSWindow?) -> Bool {
        guard let help else { return false }
        return window === help
    }

    @discardableResult
    func dismissHelp(restoreFocus: Bool = true) -> Bool {
        guard let help else { return false }
        self.help = nil
        startButton.isEnabled = true
        startButton.needsDisplay = true
        let parent = help.parent
        parent?.removeChildWindow(help)
        help.close()
        if restoreFocus, parent?.isVisible == true {
            parent?.makeKey()
        }
        return true
    }

    private static func makeButton(title: String, font: NSFont, icon: NSImage? = nil) -> NSButton {
        let button = CenteredScrollActionButton(title: title, target: nil, action: nil)
        let textWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let iconWidth = icon.map { $0.size.width + 6 } ?? 0
        let width = max(icon == nil ? 0 : 80, textWidth + iconWidth + 24)
        button.frame = NSRect(x: 0, y: 0, width: width, height: 44)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 8
        button.layer?.backgroundColor = NSColor.white.cgColor
        button.font = font
        button.image = icon
        return button
    }

    @objc private func start() {
        dismissHelp()
        onStart()
    }

    @objc private func showHelp() {
        guard help == nil, let parent = window else { return }
        let dialog = ScrollCaptureHelpPanel(in: parent.frame) { [weak self] in self?.dismissHelp() }
        help = dialog
        startButton.isEnabled = false
        startButton.needsDisplay = true
        parent.addChildWindow(dialog, ordered: .above)
        dialog.makeKeyAndOrderFront(nil)
        NSCursor.arrow.set()
    }
}

final class CenteredScrollActionButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        let text = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 14),
            .foregroundColor: isEnabled ? toolbarIconGray : captureDisabledIcon,
        ])
        let iconSize = image?.size ?? .zero
        let leading = image == nil ? 0 : iconSize.width + 6
        let x = floor(bounds.midX - (leading + text.size().width) / 2)
        image?.draw(in: NSRect(x: x, y: bounds.midY - iconSize.height / 2,
                               width: iconSize.width, height: iconSize.height))
        text.draw(at: NSPoint(x: x + leading, y: floor(bounds.midY - text.size().height / 2)))
    }
}

final class CaptureRecordingControls: NSView {
    private let mp4 = RecordingFormatButton(title: "MP4")
    private let gif = RecordingFormatButton(title: "GIF")
    private let audio = RecordingDeviceButton()
    private let microphone = RecordingDeviceButton()
    private let camera = RecordingDeviceButton()
    private let micExists = AVCaptureDevice.default(for: .audio) != nil
    private let cameraExists = AVCaptureDevice.default(for: .video) != nil
    private let micWarning = RecordingDeviceBadge()
    private let cameraWarning = RecordingDeviceBadge()
    private let cursor = RecordingDeviceButton()
    private let dropdown = ToolButton(
        frame: .zero, symbolName: "", normalColor: captureSecondaryText, selectedColor: captureSecondaryText,
        iconImage: FeishuVectorIcon.toolbarImage("iconDownBoldScreenshotOutlined", size: 8)
    )
    private var showClicks = false
    private let onStart: (CaptureRecordingOptions) -> Void

    init(onStart: @escaping (CaptureRecordingOptions) -> Void) {
        self.onStart = onStart
        super.init(frame: NSRect(x: 0, y: 0, width: 292, height: 161))
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 245 / 255, green: 246 / 255, blue: 247 / 255, alpha: 1).cgColor
        layer?.cornerRadius = 9
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(srgbRed: 208 / 255, green: 210 / 255, blue: 214 / 255, alpha: 1).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.15
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -8)
        layer?.masksToBounds = false
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 9, cornerHeight: 9, transform: nil)

        let header = NSView(frame: NSRect(x: 0, y: 102.5, width: bounds.width, height: 58.5))
        header.wantsLayer = true
        header.layer?.backgroundColor = NSColor.white.cgColor
        header.layer?.cornerRadius = 9
        header.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        let start = RecordingStartButton(title: Localizer.string("captureRecordingStart"), target: self, action: #selector(startRecording))
        start.frame = NSRect(x: 16, y: 10, width: 260, height: 35)
        start.isBordered = false
        start.wantsLayer = true
        start.layer?.backgroundColor = captureButtonBlue.cgColor
        start.layer?.cornerRadius = 6
        start.attributedTitle = NSAttributedString(string: start.title, attributes: [
            .font: recordingFont(ofSize: 14), .foregroundColor: NSColor.white,
        ])
        header.addSubview(start)
        addSubview(header)

        let label = NSTextField(labelWithString: Localizer.string("captureRecordingFormat"))
        label.font = recordingFont(ofSize: 12, light: true)
        label.textColor = captureSecondaryText
        label.frame = NSRect(x: 22, y: 64.5, width: 68, height: 19)
        addSubview(label)
        for (index, button) in [mp4, gif].enumerated() {
            button.frame = NSRect(x: 96 + 74 * CGFloat(index), y: 62.5, width: 65, height: 24)
            button.target = self
            button.action = #selector(selectFormat(_:))
            addSubview(button)
        }
        let usesGIF = UserDefaults.standard.string(forKey: "captureRecordingFormat") == "gif"
        mp4.state = usesGIF ? .off : .on
        gif.state = usesGIF ? .on : .off

        configure(audio, title: Localizer.string("captureRecordingAudio"), x: 13)
        configure(microphone, title: L10n.microphonePermission, x: 83)
        configure(camera, title: Localizer.string("captureRecordingCamera"), x: 150)
        installWarning(micWarning)
        installWarning(cameraWarning)
        configure(cursor, title: Localizer.string("captureCursorSettings"), x: 223)
        cursor.state = UserDefaults.standard.bool(forKey: "captureRecordingCursorHighlight") ? .on : .off
        showClicks = UserDefaults.standard.bool(forKey: "captureRecordingClickEffects")
        cursor.action = #selector(cursorOptionsChanged)
        dropdown.selectionBackgroundColor = NSColor.black.withAlphaComponent(0.08)
        dropdown.target = self
        dropdown.action = #selector(showCursorOptions(_:))
        setCursorMenuOpen(false)
        dropdown.setAccessibilityLabel(Localizer.string("captureCursorSettings"))
        addSubview(dropdown)
        updateIcons()
    }

    override var wantsDefaultClipping: Bool { false }

    required init?(coder: NSCoder) { nil }

    private func configure(_ button: RecordingDeviceButton, title: String, x: CGFloat) {
        button.frame = NSRect(x: x, y: 14, width: 62, height: 43)
        button.setButtonType(.toggle)
        button.isBordered = false
        button.title = title
        button.setAccessibilityLabel(title)
        button.target = self
        button.action = #selector(updateIcons)
        addSubview(button)
    }

    private func installWarning(_ badge: NSImageView) {
        badge.image = FeishuVectorIcon.image(
            "recordWarningFilled", size: 12, color: NSColor(srgbRed: 1, green: 0.55, blue: 0, alpha: 1)
        )
        addSubview(badge)
    }

    @objc private func selectFormat(_ selected: NSButton) {
        mp4.state = selected === mp4 ? .on : .off
        gif.state = selected === gif ? .on : .off
        UserDefaults.standard.set(gif.state == .on ? "gif" : "mp4", forKey: "captureRecordingFormat")
        mp4.needsDisplay = true
        gif.needsDisplay = true
        updateIcons()
    }

    @objc private func updateIcons() {
        let useAudio = mp4.state == .on
        audio.isHidden = !useAudio
        microphone.isHidden = !useAudio
        camera.frame.origin.x = useAudio ? 153.5 : 51
        camera.iconOffsetX = useAudio ? -0.5 : -1
        camera.captionOffsetX = useAudio ? -0.5 : -1
        let cursorCenter: CGFloat = useAudio ? 254 : 217
        let cursorWidth: CGFloat = useAudio ? 62 : 134
        cursor.frame.origin.x = cursorCenter - cursorWidth / 2
        cursor.frame.size.width = cursorWidth
        let dropdownOffset: CGFloat = 7.5 + (useAudio ? 1 : 0)
        dropdown.frame = NSRect(x: cursor.frame.midX + dropdownOffset, y: 31.5, width: 17, height: 18)
        micWarning.frame = NSRect(x: microphone.frame.midX + 2, y: 32.5, width: 12, height: 12)
        cameraWarning.frame = NSRect(x: camera.frame.midX + camera.iconOffsetX + 2, y: 32.5, width: 12, height: 12)

        if #available(macOS 15.0, *) {
            microphone.isEnabled = useAudio && micExists
        } else {
            microphone.isEnabled = false
        }
        camera.isEnabled = cameraExists
        let micRestricted = !micExists || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
        let cameraRestricted = !cameraExists || AVCaptureDevice.authorizationStatus(for: .video) != .authorized
        micWarning.isHidden = !useAudio || !micRestricted
        cameraWarning.isHidden = !cameraRestricted
        microphone.toolTip = micExists ? nil : Localizer.string("captureRecordingMicUnavailable")
        camera.toolTip = cameraExists ? nil : Localizer.string("captureRecordingCameraUnavailable")

        refresh(audio, live: "recordSpeaker", muted: "recordSpeakerOff")
        refresh(microphone, live: "recordMicrophone", muted: "recordMicrophoneOff", restricted: micRestricted)
        refresh(camera, live: "recordCamera", muted: "recordCameraOff", restricted: cameraRestricted)
        let cursorActive = cursor.state == .on || showClicks
        cursor.image = FeishuVectorIcon.retinaImage(cursorActive ? "recordMouse" : "recordMouseOff", size: 20,
                                              color: cursorActive ? captureSecondaryText : captureMutedIcon)
        cursor.needsDisplay = true
    }

    private func refresh(_ button: RecordingDeviceButton, live: String, muted: String, restricted: Bool = false) {
        let active = button.isEnabled && button.state == .on && !restricted
        let color = restricted ? captureDisabledIcon : (active ? captureSecondaryText : captureMutedIcon)
        button.image = FeishuVectorIcon.retinaImage(active || restricted ? live : muted, size: 20, color: color)
        button.needsDisplay = true
    }

    private func setCursorMenuOpen(_ open: Bool) {
        dropdown.flipsIconVertically = open
        dropdown.isSelected = open
        cursor.showsMenuBackground = open
    }

    @objc private func showCursorOptions(_ sender: NSButton) {
        guard let host = superview, !CaptureChoiceList.dismissCurrent() else { return }
        let choices = [
            CaptureChoiceList.Choice(title: Localizer.string("captureCursorHighlight"), isChecked: cursor.state == .on) {
                [weak self] in self?.toggleHighlight()
            },
            CaptureChoiceList.Choice(title: Localizer.string("captureCursorClicks"), isChecked: showClicks) {
                [weak self] in self?.toggleClicks()
            },
        ]
        let width: CGFloat = 134
        let left = cursor.frame.midX - (gif.state == .on ? 61 : 28)
        let anchor = convert(NSRect(x: left, y: sender.frame.minY + 5.5, width: width, height: sender.frame.height), to: host)
        setCursorMenuOpen(true)
        CaptureChoiceList.show(choices, anchoredTo: anchor, in: host, prefersAbove: false, width: width,
                               checkboxes: true, toggleRegion: convert(sender.frame, to: host)) { [weak self] in
            self?.setCursorMenuOpen(false)
        }
    }

    @objc private func toggleHighlight() {
        cursor.state = cursor.state == .on ? .off : .on
        cursorOptionsChanged()
    }

    @objc private func toggleClicks() {
        showClicks.toggle()
        cursorOptionsChanged()
    }

    @objc private func cursorOptionsChanged() {
        UserDefaults.standard.set(cursor.state == .on, forKey: "captureRecordingCursorHighlight")
        UserDefaults.standard.set(showClicks, forKey: "captureRecordingClickEffects")
        updateIcons()
    }

    @objc private func startRecording() {
        let isGIF = gif.state == .on
        onStart(CaptureRecordingOptions(
            format: isGIF ? .gif : .mp4,
            capturesAudio: !isGIF && audio.state == .on,
            capturesMicrophone: !isGIF && microphone.isEnabled && microphone.state == .on,
            showsCamera: camera.isEnabled && camera.state == .on,
            highlightsCursor: cursor.state == .on,
            showsClickEffects: showClicks
        ))
    }
}

private final class RecordingStartButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        context?.translateBy(x: 0, y: isFlipped ? -0.5 : 0.5)
        super.draw(dirtyRect)
        context?.restoreGState()
    }
}

private final class RecordingDeviceButton: NSButton {
    var showsMenuBackground = false { didSet { needsDisplay = true } }
    var iconOffsetX: CGFloat = 0
    var captionOffsetX: CGFloat = 0

    override var isFlipped: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if showsMenuBackground || isHighlighted {
            NSColor.black.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        image?.draw(in: NSRect(x: bounds.midX - 10 + iconOffsetX, y: 17.5, width: 20, height: 20))
        let label = NSAttributedString(string: title, attributes: [
            .font: recordingFont(ofSize: 10, light: true), .foregroundColor: captureMutedIcon,
        ])
        let textX = ((bounds.midX - label.size().width / 2) * 2).rounded() / 2
        label.draw(at: NSPoint(x: textX + captionOffsetX, y: 1.5))
    }
}

private final class RecordingFormatButton: NSButton {
    private static let selectedRadio = FeishuVectorIcon.retinaImage(
        "iconRadioButtonSelect", size: 16, color: captureButtonBlue, multisampled: true
    )
    private static let unselectedRadio = FeishuVectorIcon.retinaImage(
        "iconRadioButtonUnselect", size: 16, color: captureMutedIcon
    )

    init(title: String) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.toggle)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let radio = selected ? Self.selectedRadio : Self.unselectedRadio
        radio.draw(in: NSRect(x: 0, y: bounds.midY - 8, width: 16, height: 16))
        let label = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: selected ? toolbarIconGray : captureSecondaryText,
        ])
        label.draw(at: NSPoint(x: 24, y: floor(bounds.midY - label.size().height / 2)))
    }
}

private final class RecordingDeviceBadge: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class CaptureTextControls: NSView {
    private let textColor = captureSecondaryText
    private let editor = PanelTextView()
    private let scroll = NSScrollView()
    private let placeholder = NSTextField(labelWithString: L10n.ocrRecognizing)
    private let editButton = CaptureModeButton()
    private let copyButton = CaptureModeButton()
    private let doneButton = CaptureModeButton()
    private let dismissButton = CaptureModeButton()
    private var recognition: Task<Void, Never>?
    var onLayoutChanged: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onCopy: (() -> Void)?
    var usesReturnToCopy = false {
        didSet { copyButton.keyEquivalent = usesReturnToCopy ? "\r" : "" }
    }
    var pointsAbove = false { didSet { needsDisplay = true } }
    var pointerX: CGFloat = 161 { didSet { needsDisplay = true } }

    func place(near selection: NSRect, in host: NSView) {
        let available = host.bounds.insetBy(dx: 6, dy: 6)
        let placeBelow = selection.minY - available.minY >= available.maxY - selection.maxY
        let y = placeBelow ? selection.minY - frame.height - 15 : selection.maxY + 15
        frame.origin = NSPoint(
            x: min(max(selection.midX - frame.width / 2, available.minX), max(available.minX, available.maxX - frame.width)),
            y: min(max(y, available.minY), max(available.minY, available.maxY - frame.height))
        )
        pointsAbove = placeBelow
        pointerX = min(max(selection.midX - frame.minX, 16), frame.width - 16)
    }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 322, height: 126))
        appearance = NSAppearance(named: .aqua)
        let title = NSTextField(labelWithString: L10n.tipOCR)
        title.font = .systemFont(ofSize: 13)
        title.textColor = textColor
        title.frame = NSRect(x: 16, y: bounds.height - 38, width: 220, height: 20)
        title.autoresizingMask = [.minYMargin]
        addSubview(title)

        dismissButton.image = FeishuVectorIcon.image("closeSmall", size: 15, color: textColor)
        dismissButton.isBordered = false
        dismissButton.setAccessibilityLabel(L10n.tipCancel)
        dismissButton.frame = NSRect(x: 281, y: bounds.height - 39, width: 26, height: 24)
        dismissButton.autoresizingMask = [.minYMargin]
        dismissButton.target = self
        dismissButton.action = #selector(dismiss)
        addSubview(dismissButton)

        placeholder.font = .systemFont(ofSize: 14, weight: .medium)
        placeholder.textColor = textColor
        placeholder.alignment = .center
        placeholder.frame = NSRect(x: 16, y: 34, width: bounds.width - 32, height: 24)
        addSubview(placeholder)

        scroll.frame = NSRect(x: 16, y: 73, width: bounds.width - 32, height: 98)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.isHidden = true
        editor.frame = NSRect(origin: .zero, size: scroll.contentSize)
        editor.isRichText = false
        editor.isEditable = false
        editor.isSelectable = true
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.font = .systemFont(ofSize: 14.25)
        editor.textColor = textColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3.5
        editor.defaultParagraphStyle = paragraph
        editor.drawsBackground = false
        scroll.documentView = editor
        addSubview(scroll)

        configure(copyButton, title: L10n.ocrCopy, action: #selector(copyResult), rightEdge: bounds.maxX - 17)
        configure(editButton, title: Localizer.string("captureOCREdit"), action: #selector(edit),
                  rightEdge: copyButton.frame.minX - 16)
        configure(doneButton, title: Localizer.string("captureOCRDone"), action: #selector(finishEditing),
                  rightEdge: bounds.maxX - 17)
    }

    required init?(coder: NSCoder) { nil }

    deinit { recognition?.cancel() }

    override var wantsDefaultClipping: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        let y = pointsAbove ? bounds.maxY - 0.5 : 0.5
        let tip = CGPoint(x: pointerX, y: y + (pointsAbove ? 6 : -6))
        NSColor(white: 0.83, alpha: 1).setStroke()
        NSColor.white.setFill()
        path.fill()
        path.stroke()
        let pointer = NSBezierPath()
        pointer.move(to: CGPoint(x: pointerX - 8, y: y))
        pointer.line(to: tip)
        pointer.line(to: CGPoint(x: pointerX + 8, y: y))
        pointer.lineWidth = 1
        pointer.fill()
        pointer.stroke()
        NSColor.white.setStroke()
        let seam = NSBezierPath()
        seam.move(to: CGPoint(x: pointerX - 7, y: y))
        seam.line(to: CGPoint(x: pointerX + 7, y: y))
        seam.stroke()
    }

    func ownsFirstResponder(in window: NSWindow?) -> Bool {
        window?.firstResponder === editor
    }

    func handleEscape(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, !editor.hasMarkedText() else { return false }
        dismiss()
        return true
    }

    func recognize(_ image: NSImage?) {
        recognition?.cancel()
        display(text: "", loading: image != nil)
        guard let image else { return }
        recognition = Task { @MainActor [weak self] in
            let text = await OCRService.recognize(image: image)
            guard !Task.isCancelled else { return }
            self?.display(text: text, loading: false)
        }
    }

    private func display(text: String, loading: Bool) {
        let isEmpty = text.isEmpty
        editor.string = text
        setEditing(false)
        let height: CGFloat
        if isEmpty {
            height = 126
        } else if let layout = editor.layoutManager, let container = editor.textContainer {
            layout.ensureLayout(for: container)
            height = min(360, max(211, 128 + ceil(layout.usedRect(for: container).height)))
        } else {
            height = 211
        }
        if frame.height != height {
            setFrameSize(NSSize(width: frame.width, height: height))
            layoutTextArea(editing: false)
            onLayoutChanged?()
        }
        placeholder.stringValue = loading ? L10n.ocrRecognizing : L10n.ocrNoText
        placeholder.isHidden = !isEmpty
        scroll.isHidden = isEmpty
        editButton.isHidden = isEmpty
        copyButton.isHidden = isEmpty
        editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        needsDisplay = true
    }

    private func configure(_ button: NSButton, title: String, action: Selector, rightEdge: CGFloat) {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let width = max(48, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 22)
        button.frame = NSRect(x: rightEdge - width, y: 17, width: width, height: 33)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = captureButtonBlue.cgColor
        button.layer?.cornerRadius = 6
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font, .foregroundColor: NSColor.white,
        ])
        button.isHidden = true
        button.target = self
        button.action = action
        addSubview(button)
    }

    private func setEditing(_ editing: Bool) {
        editor.isEditable = editing
        scroll.layer?.borderWidth = editing ? 1 : 0
        scroll.layer?.borderColor = NSColor(white: 0.76, alpha: 1).cgColor
        layoutTextArea(editing: editing)
        editor.textContainerInset = editing ? NSSize(width: 11, height: 10) : .zero
        copyButton.isHidden = editing
        editButton.isHidden = editing
        doneButton.isHidden = !editing
    }

    private func layoutTextArea(editing: Bool) {
        scroll.frame = NSRect(x: 17, y: editing ? 73 : 68, width: bounds.width - 34,
                              height: max(0, bounds.height - (editing ? 134 : 128)))
    }

    @objc private func edit() {
        setEditing(true)
        window?.makeFirstResponder(editor)
    }

    @objc private func finishEditing() {
        setEditing(false)
        window?.makeFirstResponder(self)
    }

    @objc private func copyResult() {
        guard !editor.string.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(editor.string, forType: .string)
        if let screen = window?.screen { ToastWindow.show(message: L10n.ocrCopied, on: screen) }
        onCopy?()
    }

    @objc private func dismiss() { onDismiss?() }
}
