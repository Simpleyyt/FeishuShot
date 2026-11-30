import AppKit
import AVFoundation
import PermissionFlow

enum AppPermissions {
    static var accessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    /// The system prompt is only requested from the automatic scrolling control.
    static func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static var screenRecordingGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static let screenRecordingRestartArgument = "--after-screen-recording-restart"

    @MainActor private static var permissionGuide: PermissionFlowController?
    @MainActor private static var isRestarting = false

    @MainActor static func openScreenRecordingSettings() {
        openSettings(.screenRecording)
    }

    @MainActor static func openAccessibilitySettings() {
        openSettings(.accessibility)
    }

    @MainActor private static func openSettings(_ pane: PermissionFlowPane) {
        let guide = permissionGuide ?? PermissionFlowController(
            configuration: PermissionFlowConfiguration(requiredAppURLs: [Bundle.main.bundleURL])
        )
        permissionGuide = guide
        guide.setLocaleIdentifier(Defaults.language.lprojName)
        guide.authorize(pane: pane)
    }

    @MainActor static func restartAfterScreenRecordingChange() {
        guard !isRestarting else { return }
        isRestarting = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [screenRecordingRestartArgument]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { application, error in
            let newPID = application?.processIdentifier
            let failure = error?.localizedDescription
            DispatchQueue.main.async {
                guard failure == nil, let newPID, newPID != ProcessInfo.processInfo.processIdentifier else {
                    isRestarting = false
                    let alert = NSAlert()
                    alert.messageText = L10n.screenRecordingRestartFailed
                    alert.informativeText = failure ?? ""
                    NSApp.activate(ignoringOtherApps: true)
                    alert.runModal()
                    return
                }
                closeScreenRecordingGuide()
                NSApp.terminate(nil)
            }
        }
    }

    @MainActor static func closeScreenRecordingGuide() {
        closeGuide(for: .screenRecording)
    }

    @MainActor static func closeAccessibilityGuide() {
        closeGuide(for: .accessibility)
    }

    @MainActor private static func closeGuide(for pane: PermissionFlowPane) {
        guard let guide = permissionGuide, guide.currentPane == pane else { return }
        guide.closePanel()
        permissionGuide = nil
    }

    /// Optional permission. Synchronous, non-prompting check.
    static var microphoneGranted: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    /// True once the user explicitly denied access (macOS then ignores
    /// re-prompts, so we deep-link to System Settings instead).
    static var microphoneDenied: Bool {
        AVAudioApplication.shared.recordPermission == .denied
    }

    /// Async-prompt for mic permission; completion on the main actor. macOS
    /// shows the prompt once — later calls just report the current state.
    static func requestMicrophonePermission(completion: @escaping @MainActor (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { granted in
            Task { @MainActor in
                completion(granted)
            }
        }
    }
}
