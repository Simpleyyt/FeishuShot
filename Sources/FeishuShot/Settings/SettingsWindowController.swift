import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    var onMenuBarToggle: ((Bool) -> Void)?

    private static let windowWidth: CGFloat = 586
    private static let pageInset: CGFloat = 24
    private static let groupInset: CGFloat = 14

    private let screenshotRecorder = ShortcutRecorderView(slot: .screenshot, defaultShortcut: HotkeyManager.defaultHotkey)
    private let screenRecordingRecorder = ShortcutRecorderView(
        slot: .screenRecording, defaultShortcut: HotkeyManager.defaultScreenRecordingHotkey
    )
    private let ownerLabel = NSTextField(labelWithString: "")
    private let pauseForFeishuSwitch = NSSwitch()
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton()
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton()
    private lazy var permissionRestartButton = NSButton(title: L10n.screenRecordingRestart, target: self,
                                                         action: #selector(restartAfterPermissionChange))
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
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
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
        screenshotRecorder.cancelRecording()
        screenRecordingRecorder.cancelRecording()
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - Layout

    private func buildContent() {
        window?.title = L10n.wxSettingsWindowTitle
        window?.backgroundColor = .windowBackgroundColor

        ownerLabel.font = .systemFont(ofSize: 11)
        ownerLabel.textColor = .secondaryLabelColor
        pauseForFeishuSwitch.target = self
        pauseForFeishuSwitch.action = #selector(pauseForFeishuChanged)
        pauseForFeishuSwitch.setAccessibilityLabel(L10n.pauseCaptureWhenFeishuRuns)
        permissionLabel.font = .systemFont(ofSize: 11)

        permissionButton.title = L10n.wxOpenSystemSettings
        permissionButton.bezelStyle = .rounded
        permissionButton.target = self
        permissionButton.action = #selector(openPermissionSettings)
        permissionRestartButton.title = L10n.screenRecordingRestart
        permissionRestartButton.bezelStyle = .rounded
        let permissionControls = NSStackView(views: [permissionRestartButton, permissionButton])
        permissionControls.spacing = 8

        accessibilityStatus.font = .systemFont(ofSize: 11)
        accessibilityButton.title = L10n.wxOpenSystemSettings
        accessibilityButton.bezelStyle = .rounded
        accessibilityButton.target = self
        accessibilityButton.action = #selector(openAccessibilitySettings)
        accessibilityButton.setAccessibilityLabel("\(L10n.wxOpenSystemSettings): \(L10n.accessibilityPermission)")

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

        let page = verticalStack(spacing: 20)
        page.edgeInsets = NSEdgeInsets(top: 12, left: Self.pageInset, bottom: 20, right: Self.pageInset)
        page.addArrangedSubview(header())
        page.addArrangedSubview(section(L10n.takeScreenshot, symbol: "camera.viewfinder", rows: [
            row(L10n.wxSectionShortcut, control: screenshotRecorder),
            row(CaptureMode.recording.title, control: screenRecordingRecorder),
            row(L10n.pauseCaptureWhenFeishuRuns, detail: ownerLabel, control: pauseForFeishuSwitch),
        ]))
        page.addArrangedSubview(section(L10n.wxSectionGeneral, symbol: "gearshape", rows: [
            row(L10n.launchAtLogin, control: launchAtLoginSwitch),
            row(L10n.showMenuBarIcon, control: menuBarSwitch),
            row(L10n.languageHeader, control: languagePopup),
        ]))
        page.addArrangedSubview(section(L10n.settingsTabPermissions, symbol: "lock.shield", rows: [
            row(L10n.screenRecordingPermission, detail: permissionLabel, control: permissionControls),
            row(L10n.accessibilityPermission, detail: accessibilityStatus, control: accessibilityButton),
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

    private func header() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 53).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 53).isActive = true
        let title = NSTextField(labelWithString: L10n.wxSettingsWindowTitle)
        title.font = .systemFont(ofSize: 23, weight: .semibold)
        let header = NSStackView(views: [icon, title])
        header.alignment = .centerY
        header.spacing = 10
        return header
    }

    private func section(_ title: String, symbol: String, rows: [NSView]) -> NSView {
        let group = verticalStack(spacing: 8)
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        icon.contentTintColor = .controlAccentColor
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        let sectionHeader = NSStackView(views: [icon, heading])
        sectionHeader.alignment = .centerY
        sectionHeader.spacing = 6
        group.addArrangedSubview(sectionHeader)

        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let background = NSBox()
        background.boxType = .custom
        background.titlePosition = .noTitle
        background.fillColor = .controlBackgroundColor
        background.borderColor = .separatorColor
        background.borderWidth = 1
        background.cornerRadius = 12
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
        label.font = .systemFont(ofSize: 13, weight: .medium)
        let labels = verticalStack(spacing: 3)
        labels.addArrangedSubview(label)
        if let detail { labels.addArrangedSubview(detail) }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = NSStackView(views: [labels, spacer, control])
        row.alignment = .centerY
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 9, left: 0, bottom: 9, right: 0)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        return row
    }

    private func footer() -> NSView {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let versionLabel = NSTextField(labelWithString: version.map { "v\($0)" } ?? "")
        versionLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        versionLabel.textColor = .secondaryLabelColor
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [spacer, versionLabel])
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
        pauseForFeishuSwitch.state = Defaults.feishuPolicy.pausesWhenFeishuRuns ? .on : .off
        let owner = FeishuMonitor.shared.shouldOwnShortcut() ? L10n.appName : L10n.wxOwnerFeishu
        ownerLabel.stringValue = L10n.wxShortcutOwner(owner)
    }

    private func refreshPermission() {
        let granted = AppPermissions.screenRecordingGranted
        if granted { AppPermissions.closeScreenRecordingGuide() }
        permissionLabel.stringValue = granted ? L10n.wxPermissionStatusGranted : L10n.wxPermissionStatusMissing
        permissionLabel.textColor = granted ? .secondaryLabelColor : .systemOrange
        permissionButton.isHidden = granted
        permissionRestartButton.isHidden = granted

        let accessibilityGranted = AppPermissions.accessibilityGranted
        if accessibilityGranted { AppPermissions.closeAccessibilityGuide() }
        let status = accessibilityGranted ? L10n.permissionGranted : L10n.permissionNotGranted
        accessibilityStatus.stringValue = "\(L10n.scrollCaptureAutoScroll) · \(status)"
        accessibilityStatus.textColor = accessibilityGranted ? .secondaryLabelColor : .systemOrange
        accessibilityButton.isHidden = accessibilityGranted
    }

    @objc private func pauseForFeishuChanged() {
        Defaults.feishuPolicy = pauseForFeishuSwitch.state == .on ? .yieldWhenRunning : .alwaysUs
        NotificationCenter.default.post(name: .hotkeyDidChange, object: nil)
    }

    @objc private func openPermissionSettings() {
        AppPermissions.openScreenRecordingSettings()
    }

    @objc private func openAccessibilitySettings() {
        AppPermissions.openAccessibilitySettings()
    }

    @objc private func restartAfterPermissionChange() {
        AppPermissions.restartAfterScreenRecordingChange()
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
}
