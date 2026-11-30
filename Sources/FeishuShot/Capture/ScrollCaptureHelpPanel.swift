import AppKit

final class ScrollCaptureHelpPanel: NSPanel {
    private static let preferredSize = NSSize(width: 640, height: 480)

    init(in available: NSRect, onBack: @escaping () -> Void) {
        let area = available.insetBy(dx: 8, dy: 8)
        let size = NSSize(width: min(Self.preferredSize.width, area.width),
                          height: min(Self.preferredSize.height, area.height))
        let frame = NSRect(x: floor(area.midX - size.width / 2),
                           y: floor(area.midY - size.height / 2),
                           width: size.width, height: size.height)
        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        title = Localizer.string("captureScrollGuideTitle")
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        appearance = NSAppearance(named: .aqua)
        contentViewController = ScrollCaptureHelpController(size: size, onBack: onBack)
    }

    override var canBecomeKey: Bool { true }
}

final class ScrollCaptureHelpController: NSViewController {
    private let size: NSSize
    private let onBack: () -> Void

    init(size: NSSize, onBack: @escaping () -> Void) {
        self.size = size
        self.onBack = onBack
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.white.cgColor
        content.layer?.cornerRadius = 12
        content.layer?.masksToBounds = true

        let scroll = NSScrollView(frame: content.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = makeGuide()
        content.addSubview(scroll)
        view = content
    }

    private func makeGuide() -> NSView {
        let margin: CGFloat = min(20, floor(size.width / 12))
        let width = size.width - 2 * margin
        let illustrationWidth = min(584, width)
        let resources = Bundle.main.url(forResource: "FeishuShot_FeishuShot", withExtension: "bundle")
            .flatMap(Bundle.init(url:)) ?? Bundle.module
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 60
        stack.edgeInsets = NSEdgeInsets(top: 60, left: margin, bottom: 28, right: margin)

        func label(_ key: String, font: NSFont, color: NSColor, width: CGFloat) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: Localizer.string(key))
            label.font = font
            label.textColor = color
            label.alignment = .center
            label.preferredMaxLayoutWidth = width
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.widthAnchor.constraint(equalToConstant: width).isActive = true
            return label
        }

        for (topic, imageName, detailInset): (String, String, CGFloat) in [
            ("Region", "region", 140), ("Scroll", "scroll", 140), ("Finish", "finish", 30),
        ] {
            let heading = label("captureScrollGuide\(topic)Title", font: .systemFont(ofSize: 20, weight: .semibold),
                                color: toolbarIconGray, width: width)
            let detail = label("captureScrollGuide\(topic)Detail", font: .systemFont(ofSize: 14),
                               color: captureSecondaryText,
                               width: max(illustrationWidth * 0.7, illustrationWidth - detailInset))
            let text = NSStackView(views: [heading, detail])
            text.orientation = .vertical
            text.alignment = .centerX
            text.spacing = 8

            let image = NSImageView()
            if let url = resources.url(forResource: imageName, withExtension: "png", subdirectory: "ScrollCaptureHelp") {
                image.image = NSImage(contentsOf: url)
            }
            image.imageScaling = .scaleProportionallyUpOrDown
            image.widthAnchor.constraint(equalToConstant: illustrationWidth).isActive = true
            image.heightAnchor.constraint(equalToConstant: illustrationWidth * 200 / 584).isActive = true

            let section = NSStackView(views: [text, image])
            section.orientation = .vertical
            section.alignment = .centerX
            section.spacing = 24
            stack.addArrangedSubview(section)
        }

        let back = CaptureModeButton(title: Localizer.string("captureScrollGuideBack"),
                                     target: self, action: #selector(goBack))
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let buttonWidth = min(width, ceil((back.title as NSString).size(withAttributes: [.font: font]).width) + 32)
        back.widthAnchor.constraint(equalToConstant: buttonWidth).isActive = true
        back.heightAnchor.constraint(equalToConstant: 32).isActive = true
        back.isBordered = false
        back.wantsLayer = true
        back.layer?.cornerRadius = 6
        back.layer?.backgroundColor = captureButtonBlue.cgColor
        back.attributedTitle = NSAttributedString(string: back.title, attributes: [
            .font: font, .foregroundColor: NSColor.white,
        ])
        stack.addArrangedSubview(back)

        let height = ceil(stack.fittingSize.height)
        let document = ScrollCaptureHelpDocument(frame: NSRect(x: 0, y: 0, width: size.width, height: height))
        stack.frame = document.bounds
        document.addSubview(stack)
        return document
    }

    @objc private func goBack() { onBack() }
}

private final class ScrollCaptureHelpDocument: NSView {
    override var isFlipped: Bool { true }
}
