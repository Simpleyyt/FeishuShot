import AppKit

final class ScrollCaptureHelpPanel: NSPanel {
    private static let preferredSize = NSSize(width: 640, height: 480)
    private let onBack: () -> Void

    init(in available: NSRect, onBack: @escaping () -> Void) {
        self.onBack = onBack
        let area = available.insetBy(dx: 8, dy: 8)
        let size = NSSize(width: min(Self.preferredSize.width, area.width),
                          height: min(Self.preferredSize.height, area.height))
        let frame = NSRect(x: floor(area.midX - size.width / 2),
                           y: floor(area.midY - size.height / 2),
                           width: size.width, height: size.height)
        super.init(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = Localizer.string("captureScrollGuideTitle")
        titleVisibility = .hidden
        titlebarSeparatorStyle = .line
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .aqua)
        setFrame(frame, display: false)
        contentViewController = ScrollCaptureHelpController(size: contentLayoutRect.size, onBack: onBack)
    }

    override var canBecomeKey: Bool { true }

    override func performClose(_ sender: Any?) {
        onBack()
    }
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
        let scroll = ScrollCaptureHelpScrollView(frame: content.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = false
        scroll.scrollerStyle = .legacy
        scroll.verticalScroller = ScrollCaptureHelpScroller()
        scroll.tile()
        scroll.documentView = makeGuide(width: scroll.contentSize.width)
        content.addSubview(scroll)
        view = content
    }

    private func makeGuide(width viewportWidth: CGFloat) -> NSView {
        let margin: CGFloat = min(20, floor(viewportWidth / 12))
        let width = viewportWidth - 2 * margin
        let illustrationWidth = min(584, width)
        let resources = Bundle.main.url(forResource: "FeishuShot_FeishuShot", withExtension: "bundle")
            .flatMap(Bundle.init(url:)) ?? Bundle.module
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 60
        stack.edgeInsets = NSEdgeInsets(top: 60, left: margin, bottom: 28, right: margin)

        func label(_ key: String, font: NSFont, color: NSColor, width: CGFloat,
                   lineHeight: CGFloat, baselineOffset: CGFloat) -> NSTextField {
            let value = Localizer.string(key)
            let label = NSTextField(wrappingLabelWithString: value)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
            label.attributedStringValue = NSAttributedString(string: value, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: paragraph, .baselineOffset: baselineOffset,
            ])
            label.preferredMaxLayoutWidth = width
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.widthAnchor.constraint(equalToConstant: width).isActive = true
            return label
        }

        let headingColor = NSColor(srgbRed: 31 / 255, green: 35 / 255, blue: 41 / 255, alpha: 1)
        let chineseFont = Defaults.language == .zh ? "PingFangSC" : (Defaults.language == .zhTW ? "PingFangTC" : nil)
        let headingFont = chineseFont.flatMap { NSFont(name: "\($0)-Semibold", size: 20) }
            ?? .systemFont(ofSize: 20, weight: .semibold)
        let detailFont = chineseFont.flatMap { NSFont(name: "\($0)-Regular", size: 14) } ?? .systemFont(ofSize: 14)
        for (topic, imageName, detailInset): (String, String, CGFloat) in [
            ("Region", "region", 140), ("Scroll", "scroll", 140), ("Finish", "finish", 30),
        ] {
            let heading = label("captureScrollGuide\(topic)Title", font: headingFont,
                                color: headingColor, width: width, lineHeight: 30, baselineOffset: 1)
            let detail = label("captureScrollGuide\(topic)Detail", font: detailFont,
                               color: captureSecondaryText,
                               width: max(illustrationWidth * 0.7, illustrationWidth - detailInset), lineHeight: 28, baselineOffset: 5)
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
            section.spacing = 23
            stack.addArrangedSubview(section)
        }

        let back = CaptureModeButton(title: Localizer.string("captureScrollGuideBack"),
                                     target: self, action: #selector(goBack))
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let buttonWidth = min(width, ceil((back.title as NSString).size(withAttributes: [.font: font]).width) + 24)
        back.widthAnchor.constraint(equalToConstant: buttonWidth).isActive = true
        back.heightAnchor.constraint(equalToConstant: 44).isActive = true
        back.isBordered = false
        back.wantsLayer = true
        back.layer?.cornerRadius = 6
        back.layer?.backgroundColor = captureButtonBlue.cgColor
        back.attributedTitle = NSAttributedString(string: back.title, attributes: [
            .font: font, .foregroundColor: NSColor.white,
        ])
        stack.addArrangedSubview(back)

        let height = ceil(stack.fittingSize.height)
        let document = ScrollCaptureHelpDocument(frame: NSRect(x: 0, y: 0, width: viewportWidth, height: height))
        stack.frame = document.bounds
        document.addSubview(stack)
        return document
    }

    @objc private func goBack() { onBack() }
}

private final class ScrollCaptureHelpDocument: NSView {
    override var isFlipped: Bool { true }
}

private final class ScrollCaptureHelpScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let scroller = verticalScroller else { return }
        let gutter: CGFloat = 16
        let width = max(0, bounds.width - gutter)
        if contentView.frame.width != width {
            contentView.setFrameSize(NSSize(width: width, height: contentView.frame.height))
        }
        let frame = NSRect(x: bounds.maxX - gutter, y: scroller.frame.minY, width: gutter, height: scroller.frame.height)
        if scroller.frame != frame { scroller.frame = frame }
    }
}

private final class ScrollCaptureHelpScroller: NSScroller {
    override func draw(_ dirtyRect: NSRect) {
        let trackHeight = bounds.height - 4
        guard trackHeight > 0, knobProportion > 0 else { return }
        let height = min(trackHeight, max(16, trackHeight * knobProportion))
        let offset = (trackHeight - height) * doubleValue
        let y = isFlipped ? bounds.minY + 2 + offset : bounds.maxY - 2 - offset - height
        let knob = NSRect(x: bounds.maxX - 9, y: y, width: 7, height: height)
        NSColor(srgbRed: 199 / 255, green: 200 / 255, blue: 201 / 255, alpha: 1).setFill()
        NSBezierPath(roundedRect: knob, xRadius: 3.5, yRadius: 3.5).fill()
    }
}
