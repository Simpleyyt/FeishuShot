import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    var onMenuBarToggle: ((Bool) -> Void)?

    private static let windowWidth: CGFloat = 570
    private static let pageInset: CGFloat = 24
    private static let groupInset: CGFloat = 14
    private static let policies: [FeishuPolicy] = [.auto, .alwaysUs]

    private let recorder = ShortcutRecorderView()
    private let ownerLabel = NSTextField(labelWithString: "")
    private let policyPopup = NSPopUpButton()
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton()
    private let launchAtLoginSwitch = NSSwitch()
    private let menuBarSwitch = NSSwitch()
    private let languagePopup = NSPopUpButton()
    private var refreshTimer: Timer?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildContent()
        refreshAll()

        NotificationCenter.default.addObserver(forName: .feishuStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refreshFeishuSection()
        }
        NotificationCenter.default.addObserver(forName: .hotkeyDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.refreshFeishuSection()
        }
        NotificationCenter.default.addObserver(forName: .languageDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.buildContent()
            self?.refreshAll()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showAsSettings() {
        refreshAll()
        if window?.isVisible != true { window?.center() }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshPermission()
            FeishuMonitor.shared.refresh()
        }
    }

    func windowWillClose(_ notification: Notification) {
        recorder.cancelRecording()
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - Layout

    private func buildContent() {
        window?.title = L10n.wxSettingsWindowTitle
        window?.backgroundColor = .windowBackgroundColor

        ownerLabel.font = .systemFont(ofSize: 11)
        ownerLabel.textColor = .secondaryLabelColor
        policyPopup.removeAllItems()
        policyPopup.addItems(withTitles: [L10n.wxOwnerFeishu, L10n.appName])
        policyPopup.target = self
        policyPopup.action = #selector(policyChanged(_:))
        policyPopup.setAccessibilityLabel(L10n.wxSectionFeishu)
        permissionLabel.font = .systemFont(ofSize: 11)

        permissionButton.title = L10n.wxOpenSystemSettings
        permissionButton.bezelStyle = .rounded
        permissionButton.target = self
        permissionButton.action = #selector(openPermissionSettings)

        launchAtLoginSwitch.target = self
        launchAtLoginSwitch.action = #selector(launchAtLoginChanged)
        launchAtLoginSwitch.setAccessibilityLabel(L10n.launchAtLogin)
        menuBarSwitch.target = self
        menuBarSwitch.action = #selector(menuBarChanged)
        menuBarSwitch.setAccessibilityLabel(L10n.showMenuBarIcon)

        languagePopup.removeAllItems()
        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        languagePopup.setAccessibilityLabel(L10n.languageHeader)

        let page = verticalStack(spacing: 18)
        page.edgeInsets = NSEdgeInsets(top: 20, left: Self.pageInset, bottom: 18, right: Self.pageInset)
        page.addArrangedSubview(section(L10n.takeScreenshot, rows: [
            row(L10n.wxSectionShortcut, control: recorder),
            row(L10n.wxSectionFeishu, detail: ownerLabel, control: policyPopup),
        ]))
        page.addArrangedSubview(section(L10n.wxSectionGeneral, rows: [
            row(L10n.launchAtLogin, control: launchAtLoginSwitch),
            row(L10n.showMenuBarIcon, control: menuBarSwitch),
            row(L10n.languageHeader, control: languagePopup),
        ]))
        page.addArrangedSubview(section(L10n.permissionsHeader, rows: [
            row(L10n.screenRecordingPermission, detail: permissionLabel, control: permissionButton),
        ]))
        page.addArrangedSubview(footer())

        // Set a natural size for the card layout, with scrolling on short displays.
        let contentHeight = ceil(page.fittingSize.height)
        page.frame = NSRect(x: 0, y: 0, width: Self.windowWidth, height: contentHeight)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = page
        window?.contentView = scroll
        let screenHeight = (window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 650
        let height = min(contentHeight, max(160, screenHeight - 64))
        window?.setContentSize(NSSize(width: Self.windowWidth, height: height))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, contentHeight - scroll.contentView.bounds.height)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private static var cardWidth: CGFloat { windowWidth - 2 * pageInset }

    private func verticalStack(spacing: CGFloat) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func section(_ title: String, rows: [NSView]) -> NSView {
        let group = verticalStack(spacing: 6)
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        group.addArrangedSubview(heading)

        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let background = NSBox()
        background.boxType = .custom
        background.titlePosition = .noTitle
        background.fillColor = .controlBackgroundColor
        background.borderColor = .separatorColor
        background.borderWidth = 1
        background.cornerRadius = 10
        background.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(background)

        let content = verticalStack(spacing: 0)
        content.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index != 0 {
                let rule = NSBox()
                rule.boxType = .separator
                content.addArrangedSubview(rule)
                rule.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
            }
            content.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        card.addSubview(content)
        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalToConstant: Self.cardWidth),
            background.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            background.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            background.topAnchor.constraint(equalTo: card.topAnchor),
            background.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.groupInset),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Self.groupInset),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 2),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -2),
        ])
        group.addArrangedSubview(card)
        return group
    }

    private func row(_ title: String, detail: NSTextField? = nil, control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        let labels = verticalStack(spacing: 3)
        labels.addArrangedSubview(label)
        if let detail { labels.addArrangedSubview(detail) }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = NSStackView(views: [labels, spacer, control])
        row.alignment = .centerY
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 7, left: 0, bottom: 7, right: 0)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        return row
    }

    private func footer() -> NSView {
        let credit = NSButton(title: "Based on wxShot", target: self, action: #selector(openCredit))
        credit.isBordered = false
        credit.font = .systemFont(ofSize: 11)
        credit.contentTintColor = .secondaryLabelColor
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let versionLabel = NSTextField(labelWithString: version.map { "v\($0)" } ?? "")
        versionLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        versionLabel.textColor = .secondaryLabelColor
        let row = NSStackView(views: [credit, NSView(), versionLabel])
        row.alignment = .centerY
        row.widthAnchor.constraint(equalToConstant: Self.cardWidth).isActive = true
        return row
    }

    // MARK: - State and actions

    private func refreshAll() {
        refreshFeishuSection()
        refreshPermission()
        launchAtLoginSwitch.state = LaunchAtLogin.isEnabled ? .on : .off
        menuBarSwitch.state = Defaults.showMenuBar ? .on : .off
        if let index = AppLanguage.allCases.firstIndex(of: Defaults.language) {
            languagePopup.selectItem(at: index)
        }
    }

    private func refreshFeishuSection() {
        if let index = Self.policies.firstIndex(of: Defaults.feishuPolicy) {
            policyPopup.selectItem(at: index)
        }
        let owner = FeishuMonitor.shared.shouldOwnShortcut() ? L10n.appName : L10n.wxOwnerFeishu
        ownerLabel.stringValue = L10n.wxShortcutOwner(owner)
    }

    private func refreshPermission() {
        let granted = AppPermissions.screenRecordingGranted
        permissionLabel.stringValue = granted ? L10n.wxPermissionStatusGranted : L10n.wxPermissionStatusMissing
        permissionLabel.textColor = granted ? .secondaryLabelColor : .systemOrange
        permissionButton.isHidden = granted
    }

    @objc private func policyChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard Self.policies.indices.contains(index) else { return }
        Defaults.feishuPolicy = Self.policies[index]
        NotificationCenter.default.post(name: .hotkeyDidChange, object: nil)
    }

    @objc private func openPermissionSettings() {
        OnboardingWindowController.shared.show()
    }

    @objc private func launchAtLoginChanged() {
        if !LaunchAtLogin.setEnabled(launchAtLoginSwitch.state == .on) {
            launchAtLoginSwitch.state = LaunchAtLogin.isEnabled ? .on : .off
        }
    }

    @objc private func menuBarChanged() {
        Defaults.showMenuBar = menuBarSwitch.state == .on
        onMenuBarToggle?(Defaults.showMenuBar)
    }

    @objc private func languageChanged() {
        let index = languagePopup.indexOfSelectedItem
        guard AppLanguage.allCases.indices.contains(index) else { return }
        Defaults.language = AppLanguage.allCases[index]
    }

    @objc private func openCredit() {
        guard let url = URL(string: "https://github.com/ntfstool/wxShot") else { return }
        NSWorkspace.shared.open(url)
    }
}
