import Foundation

/// FeishuShot-specific strings (see scripts/add_strings.py for the translations).
extension L10n {
    private static func w(_ key: String) -> String { Localizer.string(key) }

    static var wxSettingsWindowTitle: String { w("wxSettingsWindowTitle") }
    static var wxSectionShortcut: String { w("wxSectionShortcut") }
    static var wxShortcutDefaultNote: String { w("wxShortcutDefaultNote") }
    static var wxSectionFeishu: String { w("wxSectionFeishu") }
    static var wxPolicyAuto: String { w("wxPolicyAuto") }
    static var wxPolicyAlways: String { w("wxPolicyAlways") }
    static var wxPolicyYield: String { w("wxPolicyYield") }
    static var wxPolicyHint: String { w("wxPolicyHint") }
    static var wxFeishuStatusNotRunning: String { w("wxFeishuStatusNotRunning") }
    static var wxFeishuStatusLoginScreen: String { w("wxFeishuStatusLoginScreen") }
    static var wxFeishuStatusLoggedIn: String { w("wxFeishuStatusLoggedIn") }
    static func wxShortcutOwner(_ owner: String) -> String { String(format: w("wxShortcutOwner"), owner) }
    static var wxOwnerFeishu: String { w("wxOwnerFeishu") }
    static var wxSectionGeneral: String { w("wxSectionGeneral") }
    static var wxTelemetryToggle: String { w("wxTelemetryToggle") }
    static var wxTelemetryHint: String { w("wxTelemetryHint") }
    static var wxPermissionStatusGranted: String { w("wxPermissionStatusGranted") }
    static var wxPermissionStatusMissing: String { w("wxPermissionStatusMissing") }
    static var wxOpenSystemSettings: String { w("wxOpenSystemSettings") }
    static var welcomeGuideIntro: String { w("welcomeGuideIntro") }
    static var welcomeGuidePermission: String { w("welcomeGuidePermission") }
    static var welcomeGuidePermissionReady: String { w("welcomeGuidePermissionReady") }
    static var screenRecordingRestart: String { w("screenRecordingRestart") }
    static var screenRecordingRestartFailed: String { w("screenRecordingRestartFailed") }
    static func welcomeGuideShortcut(_ shortcut: String) -> String { String(format: w("welcomeGuideShortcut"), shortcut) }
    static var welcomeGuideMenu: String { w("welcomeGuideMenu") }
    static var pauseCaptureWhenFeishuRuns: String { w("pauseCaptureWhenFeishuRuns") }
    static var welcomeGuideFeishu: String { w("welcomeGuideFeishu") }
    static var wxWelcomeTitle: String { w("wxWelcomeTitle") }
    static var wxWelcomeBody: String { w("wxWelcomeBody") }
    static var wxStepPermission: String { w("wxStepPermission") }
    static var wxStepPermissionNote: String { w("wxStepPermissionNote") }
    static func wxStepShortcut(_ shortcut: String) -> String { String(format: w("wxStepShortcut"), shortcut) }
    static var wxStepShortcutNote: String { w("wxStepShortcutNote") }
    static var wxStartButton: String { w("wxStartButton") }
    static func wxAskOwnerTitle(_ shortcut: String) -> String { String(format: w("wxAskOwnerTitle"), shortcut) }
    static var wxAskOwnerBody: String { w("wxAskOwnerBody") }
    static var wxAskUseWxShot: String { w("wxAskUseWxShot") }
    static var wxAskUseFeishu: String { w("wxAskUseFeishu") }
    static var wxLaterButton: String { w("wxLaterButton") }
    static var wxAboutWebsite: String { w("wxAboutWebsite") }
    static var wxAboutSource: String { w("wxAboutSource") }
    static var wxStarOnGitHub: String { w("wxStarOnGitHub") }
    static var wxConfirmDiscard: String { w("wxConfirmDiscard") }
    static var wxTipSettings: String { w("wxTipSettings") }
    static var wxSectionFeedback: String { w("wxSectionFeedback") }
    static var wxFeedbackHint: String { w("wxFeedbackHint") }
    static var wxFeedbackButton: String { w("wxFeedbackButton") }
    static var wxFeedbackTitle: String { w("wxFeedbackTitle") }
    static var wxFeedbackInfo: String { w("wxFeedbackInfo") }
    static var wxFeedbackSend: String { w("wxFeedbackSend") }
    static var wxFeedbackGitHub: String { w("wxFeedbackGitHub") }
    static var wxTipShare: String { w("wxTipShare") }
    static var wxTipMore: String { w("wxTipMore") }
    static var wxTranslateHeader: String { w("wxTranslateHeader") }
    static var wxTranslating: String { w("wxTranslating") }
    static var wxTranslateUnsupported: String { w("wxTranslateUnsupported") }
    static var wxTranslateFailed: String { w("wxTranslateFailed") }
    static var wxLensCopyHint: String { w("wxLensCopyHint") }
    static var wxUpdateRequiredBody: String { w("wxUpdateRequiredBody") }
    static func wxUpdateTitle(_ v: String) -> String { String(format: w("wxUpdateTitle"), v) }
    static var wxUpdateBody: String { w("wxUpdateBody") }
    static var wxUpdateButton: String { w("wxUpdateButton") }
    static var wxScrollTooFast: String { w("wxScrollTooFast") }
    static var wxLongShotCopied: String { w("wxLongShotCopied") }
}
