import AppKit

/// What FeishuShot can tell about the Feishu desktop app without any permission and without touching its data.
enum FeishuState: Equatable {
    case notRunning
    /// Running but only the small login window exists, so Feishu's own screenshot is unavailable.
    case loginScreen
    /// Running with its main window (visible or hidden), so Feishu's own screenshot is available.
    case loggedIn
}

/// How FeishuShot behaves while Feishu is running. FeishuShot always owns the shortcut when Feishu is not running.
enum FeishuPolicy: String, CaseIterable {
    /// Hand the shortcut to Feishu once it is logged in; keep it while Feishu sits on the login screen.
    case auto
    /// Always capture with FeishuShot, even while Feishu is logged in.
    case alwaysUs
    /// Hand the shortcut to Feishu whenever it is running.
    case yieldWhenRunning
}

extension Notification.Name {
    static let feishuStateDidChange = Notification.Name("feishushot.feishuStateDidChange")
}

/// Watches Feishu launching, quitting and switching windows. It uses workspace notifications only (no polling),
/// and reads window geometry from CGWindowList, which needs no Screen Recording permission.
final class FeishuMonitor {
    static let shared = FeishuMonitor()

    private static let bundleIdentifiers = ["com.bytedance.macos.feishu", "com.electron.lark"]

    private(set) var state: FeishuState = .notRunning
    private var observers: [NSObjectProtocol] = []
    private var refreshWorkItem: DispatchWorkItem?

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier,
                      Self.bundleIdentifiers.contains(id) else { return }
                self?.scheduleRefresh()
            })
        }
        refresh()
    }

    /// Feishu creates and destroys its windows a moment after launch/activation, so settle before reading.
    private func scheduleRefresh() {
        refreshWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: item)
    }

    @discardableResult
    func refresh() -> FeishuState {
        let new = Self.currentState()
        if new != state {
            state = new
            NotificationCenter.default.post(name: .feishuStateDidChange, object: nil)
        }
        return new
    }

    var isRunning: Bool { state != .notRunning }

    /// Whether FeishuShot should own the screenshot shortcut right now.
    func shouldOwnShortcut(policy: FeishuPolicy = Defaults.feishuPolicy) -> Bool {
        switch state {
        case .notRunning:
            return true
        case .loginScreen:
            return policy != .yieldWhenRunning
        case .loggedIn:
            return policy == .alwaysUs
        }
    }

    /// Feishu registers its global screenshot shortcut whenever it is running, signed in or not, so running is
    /// all that matters: FeishuShot steps aside for as long as a Feishu process exists.
    private static func currentState() -> FeishuState {
        let running = bundleIdentifiers.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        return running ? .loggedIn : .notRunning
    }
}
