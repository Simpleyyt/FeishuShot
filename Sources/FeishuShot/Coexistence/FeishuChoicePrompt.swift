import AppKit

/// Asks once which app should own the screenshot shortcut, the first time Feishu is seen signed in while the user has
/// never picked a policy. Without it, the default `.auto` silently hands ⇧⌘A back to Feishu and FeishuShot looks broken
/// (about half of installs had Feishu signed in at first launch).
enum FeishuChoicePrompt {
    private static let askedKey = "feishuChoiceAsked"
    private static var isShowing = false

    /// What the user answered, for the survival report: "feishushot", "feishu", or nil when never asked.
    static var answer: String? { Defaults.defaults.string(forKey: askedKey) }

    /// FeishuShot always yields to a running Feishu unless the user changes the policy in Settings, so nothing is
    /// asked automatically.
    static func showIfNeeded() {}

    static func present() {
        guard !isShowing else { return }
        isShowing = true
        defer { isShowing = false }
        let shortcut = HotkeyManager.currentDisplayString() ?? "⇧⌘A"
        let alert = NSAlert()
        alert.messageText = L10n.wxAskOwnerTitle(shortcut)
        alert.informativeText = L10n.wxAskOwnerBody
        alert.addButton(withTitle: L10n.wxAskUseWxShot)
        alert.addButton(withTitle: L10n.wxAskUseFeishu)
        NSApp.activate(ignoringOtherApps: true)
        let useWxShot = alert.runModal() == .alertFirstButtonReturn
        Defaults.defaults.set(useWxShot ? "feishushot" : "feishu", forKey: askedKey)
        Defaults.feishuPolicy = useWxShot ? .alwaysUs : .auto
        NotificationCenter.default.post(name: .hotkeyDidChange, object: nil)
    }
}
