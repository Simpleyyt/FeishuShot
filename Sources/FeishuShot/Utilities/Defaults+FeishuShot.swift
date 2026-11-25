import Foundation

extension Defaults {
    static var feishuPolicy: FeishuPolicy {
        get { FeishuPolicy(rawValue: defaults.string(forKey: "feishuPolicy") ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "feishuPolicy") }
    }

    /// Anonymous survival statistics (install id, version, OS, language, Feishu running state). On by default, can be turned off.
    static var telemetryEnabled: Bool {
        get { defaults.object(forKey: "telemetryEnabled") == nil ? true : defaults.bool(forKey: "telemetryEnabled") }
        set { defaults.set(newValue, forKey: "telemetryEnabled") }
    }

    static var welcomeGuideCompleted: Bool {
        get { defaults.bool(forKey: "welcomeGuideCompleted") }
        set { defaults.set(newValue, forKey: "welcomeGuideCompleted") }
    }

    /// Random id created on first launch; not derived from hardware, account or any file.
    static var installID: String {
        if let id = defaults.string(forKey: "installID") { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: "installID")
        return id
    }

    static var installDate: Date {
        if let date = defaults.object(forKey: "installDate") as? Date { return date }
        let date = Date()
        defaults.set(date, forKey: "installDate")
        return date
    }
}
