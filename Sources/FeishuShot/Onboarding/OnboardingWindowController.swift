import AppKit

/// A first-run guide that links to macOS settings without issuing a capture request.
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private static let width: CGFloat = 560
    private static let inset: CGFloat = 24
    private static let cardWidth = width - 2 * inset
    private static let rowTextWidth = cardWidth - 2 * 16 - 38 - 12

    private let status = NSTextField(labelWithString: "")
    private let permissionNote = NSTextField(wrappingLabelWithString: "")
    private let primary = NSButton()
    private let later = NSButton()
    private lazy var restart = NSButton(title: L10n.screenRecordingRestart, target: self,
                                       action: #selector(restartAfterPermissionChange))
    private var permissionTimer: Timer?
    private var lastPermission: Bool?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 380),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self
        configureWrapped(permissionNote, width: Self.rowTextWidth)
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        if window?.isVisible != true {
            buildContent()
            window?.center()
        }
        refreshPermission()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.refreshPermission()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if AppPermissions.screenRecordingGranted {
            Defaults.welcomeGuideCompleted = true
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshPermission()
    }

    private func buildContent() {
        guard let window else { return }
        window.title = L10n.appName
        window.backgroundColor = .windowBackgroundColor

        let image = NSImageView(image: NSApp.applicationIconImage)
        image.imageScaling = .scaleProportionallyUpOrDown
        image.widthAnchor.constraint(equalToConstant: 72).isActive = true
        image.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let title = label(L10n.wxWelcomeTitle, size: 24, weight: .semibold)
        let introduction = wrapping(L10n.welcomeGuideIntro, width: Self.cardWidth - 88)
        let hero = NSStackView(views: [image, vertical([title, introduction], spacing: 6)])
        hero.spacing = 16
        hero.alignment = .centerY

        status.font = .systemFont(ofSize: 11, weight: .medium)
        let access = row("rectangle.inset.filled", title: L10n.screenRecordingPermission, details: [status, permissionNote])
        let shortcut = HotkeyManager.currentDisplayString()
        let shortcutNote = shortcut.map(L10n.welcomeGuideShortcut) ?? L10n.welcomeGuideMenu
        let capture = row("camera.viewfinder", title: L10n.takeScreenshot,
                          details: [wrapping(shortcutNote, width: Self.rowTextWidth)])
        let coexistence = row("pause.circle", title: L10n.pauseCaptureWhenFeishuRuns,
                              details: [wrapping(L10n.welcomeGuideFeishu, width: Self.rowTextWidth)])
        let rows = vertical([access, separator(), capture, separator(), coexistence], spacing: 0)
        for item in rows.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        }
        let card = borderedCard(rows)

        primary.bezelStyle = .rounded
        primary.controlSize = .large
        primary.keyEquivalent = "\r"
        primary.target = self
        primary.action = #selector(primaryClicked)
        later.title = L10n.wxLaterButton
        later.bezelStyle = .rounded
        later.controlSize = .large
        later.keyEquivalent = "\u{1b}"
        later.target = self
        later.action = #selector(closeGuide)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        restart.title = L10n.screenRecordingRestart
        restart.bezelStyle = .rounded
        restart.controlSize = .large
        let footer = NSStackView(views: [spacer, later, restart, primary])
        footer.alignment = .centerY
        footer.spacing = 10

        let page = vertical([hero, card, footer], spacing: 20)
        page.edgeInsets = NSEdgeInsets(top: 24, left: Self.inset, bottom: 22, right: Self.inset)
        for item in [hero, card, footer] {
            item.widthAnchor.constraint(equalToConstant: Self.cardWidth).isActive = true
        }
        window.contentView = page
        lastPermission = nil
        refreshPermission()
    }

    private func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func separator() -> NSBox {
        let divider = NSBox()
        divider.boxType = .separator
        return divider
    }

    private func borderedCard(_ content: NSView) -> NSView {
        let container = NSView()
        let background = NSBox()
        background.boxType = .custom
        background.titlePosition = .noTitle
        background.fillColor = .controlBackgroundColor
        background.borderColor = .separatorColor
        background.borderWidth = 1
        background.cornerRadius = 14
        for view in [background, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        return container
    }

    private func row(_ symbol: String, title: String, details: [NSTextField]) -> NSStackView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium))
        icon.contentTintColor = .controlAccentColor
        icon.widthAnchor.constraint(equalToConstant: 38).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 29).isActive = true
        let labels = vertical([label(title, size: 14, weight: .semibold)] + details, spacing: 5)
        let row = NSStackView(views: [icon, labels])
        row.spacing = 12
        row.alignment = .top
        row.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 18, right: 16)
        return row
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }

    private func wrapping(_ text: String, width: CGFloat) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        configureWrapped(field, width: width)
        return field
    }

    private func configureWrapped(_ field: NSTextField, width: CGFloat) {
        field.font = .systemFont(ofSize: 13)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = width
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func refreshPermission() {
        let granted = AppPermissions.screenRecordingGranted
        guard granted != lastPermission else { return }
        lastPermission = granted
        if granted { AppPermissions.closeScreenRecordingGuide() }
        status.stringValue = granted ? L10n.wxPermissionStatusGranted : L10n.wxPermissionStatusMissing
        status.textColor = granted ? .systemGreen : .secondaryLabelColor
        permissionNote.stringValue = granted ? L10n.welcomeGuidePermissionReady : L10n.welcomeGuidePermission
        primary.title = granted ? L10n.wxStartButton : L10n.wxOpenSystemSettings
        later.isHidden = granted
        restart.isHidden = granted

        if let page = window?.contentView {
            page.layoutSubtreeIfNeeded()
            window?.setContentSize(NSSize(width: Self.width, height: ceil(page.fittingSize.height)))
        }
    }

    @objc private func primaryClicked() {
        if AppPermissions.screenRecordingGranted {
            close()
        } else {
            AppPermissions.openScreenRecordingSettings()
        }
    }

    @objc private func restartAfterPermissionChange() {
        AppPermissions.restartAfterScreenRecordingChange()
    }

    @objc private func closeGuide() { close() }
}
