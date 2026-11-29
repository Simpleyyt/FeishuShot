import AppKit

/// FeishuShot runs as a menu bar app without a Dock icon. Reopening the app also opens Settings.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?
    private var overlayController: OverlayWindowController? {
        didSet {
            #if !MAS
            if overlayController == nil { StatusBarController.presentPendingUpdatePromptIfAny() }
            #endif
        }
    }
    private var suspendedEditDraft: OverlayWindowController.SuspendedEditDraft?
    private var pendingReopenSettingsWorkItem: DispatchWorkItem?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if hasEarlierInstance {
            // LaunchServices may start the replacement while the previous
            // instance is still finishing its shutdown.
            Task { @MainActor in
                let attempts = launchedAfterPermissionChange ? 100 : 30
                for _ in 0..<attempts {
                    try? await Task.sleep(for: .milliseconds(100))
                    if !hasEarlierInstance {
                        finishLaunching()
                        return
                    }
                }
                NSApp.terminate(nil)
            }
        } else {
            finishLaunching()
        }
    }

    private var launchedAfterPermissionChange: Bool {
        CommandLine.arguments.contains(AppPermissions.screenRecordingRestartArgument)
    }

    private var hasEarlierInstance: Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let current = NSRunningApplication.current
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { other in
            guard other.processIdentifier != current.processIdentifier, !other.isTerminated else { return false }
            if let otherDate = other.launchDate, let currentDate = current.launchDate, otherDate != currentDate {
                return otherDate < currentDate
            }
            return other.processIdentifier < current.processIdentifier
        }
    }

    private func finishLaunching() {
        ImageEditLauncher.clearTempDir()
        #if !MAS
        StatusBarController.isCaptureActive = { [weak self] in self?.overlayController != nil }
        UpdateChecker.shared.checkAtLaunchIfDue()
        #endif
        if AppPermissions.screenRecordingGranted {
            OverlayWindowController.prewarmPresentationSurfaces()
            ScreenSnapshotProvider.shared.prewarm()
        }

        SettingsWindowController.shared.onMenuBarToggle = { [weak self] visible in
            self?.statusBarController?.setMenuBarVisible(visible)
        }
        statusBarController = StatusBarController(
            onTakeScreenshot: { [weak self] in self?.handleTrigger() },
            onTakeFullScreenScreenshot: { [weak self] in self?.handleFullScreenScreenshotTrigger() },
            onRecordScreen: { [weak self] in self?.handleTrigger(mode: .recording) },
            onOpenSettings: { [weak self] in self?.openSettings() }
        )
        statusBarController?.setMenuBarVisible(Defaults.showMenuBar)

        for name in [Notification.Name.hotkeyDidChange, .feishuStateDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.applyHotkeyState()
                FeishuChoicePrompt.showIfNeeded()
            }
        }
        FeishuMonitor.shared.start()
        SurvivalReporter.shared.start()
        applyHotkeyState()

        #if DEBUG
        if DebugSnapshots.runIfRequested() { return }
        if let path = ProcessInfo.processInfo.environment["FEISHUSHOT_DEBUG_EDIT_IMAGE"] {
            let url = URL(fileURLWithPath: path)
            let complete: (NSImage?) -> Void = { [weak self] image in
                self?.handleEditCompletion(image)
            }
            if let rawScale = ProcessInfo.processInfo.environment["FEISHUSHOT_DEBUG_EDIT_SCALE"],
               let scale = Double(rawScale), scale.isFinite, scale > 0,
               let data = try? Data(contentsOf: url),
               let image = NSImage.imagePreservingPixelDimensions(from: data) {
                image.size = NSSize(width: image.size.width / scale, height: image.size.height / scale)
                overlayController = ImageEditLauncher.launch(
                    generatedImage: image, source: .fullScreen, onComplete: complete
                )
            } else {
                overlayController = ImageEditLauncher.launch(sourceURL: url, source: .fullScreen, onComplete: complete)
            }
            if overlayController == nil {
                NSLog("FeishuShot could not open the debug test image at %@", path)
                NSApp.terminate(nil)
            }
            return
        }
        if ProcessInfo.processInfo.environment["FEISHUSHOT_DEBUG_ASK_WECHAT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { FeishuChoicePrompt.present() }
            return
        }
        if ProcessInfo.processInfo.environment["FEISHUSHOT_DEBUG_CAPTURE"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.handleTrigger() }
            return
        }
        #endif
        if launchedAfterPermissionChange || needsWelcomeGuide || !LaunchAtLogin.isEnabled {
            showLaunchWindow()
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        overlayController?.screenParametersDidChange()
        let displayIDs = Set(NSScreen.screens.compactMap { screen in
            screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        })
        if AppPermissions.screenRecordingGranted {
            ScreenSnapshotProvider.shared.invalidateAndPrewarm(displayIDs: displayIDs)
            OverlayWindowController.invalidateAndPrewarmPresentationSurfaces()
        }
    }

    /// Opening the app again (Launchpad, Spotlight, double-click) is the way to reach Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        scheduleSettingsOpenFromReopen()
        return false
    }

    // MARK: - Hotkeys

    /// Registers the screenshot shortcut only while FeishuShot is supposed to own it (see `FeishuMonitor.shouldOwnShortcut`).
    private func applyHotkeyState() {
        let hotkeys = HotkeyManager.shared
        guard !hotkeys.isRecording, FeishuMonitor.shared.shouldOwnShortcut() else {
            hotkeys.unregister()
            hotkeys.unregisterScreenRecording()
            return
        }

        hotkeys.register { [weak self] context in
            guard let self else {
                context.finish(.ignored)
                return
            }
            self.handleTrigger(fromShortcut: true, triggerContext: context)
        }
        hotkeys.registerScreenRecording { [weak self] context in
            guard let self else {
                context.finish(.ignored)
                return
            }
            self.handleTrigger(mode: .recording, fromShortcut: true, triggerContext: context)
        }
    }

    // MARK: - Capture

    func handleTrigger(
        mode: CaptureMode = .screenshot,
        fromShortcut: Bool = false,
        triggerContext: CaptureTriggerContext? = nil
    ) {
        let context = triggerContext ?? CaptureTriggerContext(
            source: fromShortcut ? .keyboardShortcut : .programmatic
        )
        context.mark(.handleTrigger)

        if let overlayController {
            let switched = mode == .recording && !FeishuMonitor.shared.isCapturePaused
                && overlayController.selectRecordingMode()
            context.finish(switched ? .rerouted : .ignored)
            return
        }
        guard canCaptureOrShowGuide() else {
            context.finish(.ignored)
            return
        }
        if mode == .screenshot, resumeSuspendedEditIfAvailable() {
            context.finish(.rerouted)
            return
        }
        startCapture(
            initialMode: mode,
            triggerContext: context,
            onFirstFramePresented: fromShortcut ? {
                #if !MAS
                UpdateChecker.shared.checkFromScreenshotShortcutIfDue()
                #endif
            } : nil
        )
    }

    /// Select a screen region and pin it immediately after capture.
    func handleQuickPinTrigger() {
        guard overlayController == nil, canCaptureOrShowGuide() else { return }
        startCapture(postCaptureAction: .quickPin)
    }

    func handleFullScreenScreenshotTrigger(fromShortcut: Bool = false) {
        guard overlayController == nil else { return }
        guard canCaptureOrShowGuide() else { return }

        let focusRestorer = SourceAppFocusRestorer.captureFrontmostApplication()
        let cursorPoint = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cursorPoint) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let image = ScreenCapturer.capture(rect: CGDisplayBounds(displayID), screen: screen),
              let controller = ImageEditLauncher.launch(
                generatedImage: image,
                source: .fullScreen,
                onRequestFocusReturn: { focusRestorer.restore() },
                onSuspend: { [weak self] draft in self?.handleEditSuspension(draft) },
                onComplete: { [weak self] finalImage in self?.handleEditCompletion(finalImage) }
              )
        else {
            ToastWindow.show(message: L10n.fullScreenScreenshotFailed)
            return
        }

        overlayController = controller
        applyHotkeyState()
    }

    /// Re-opens the editor for an image that was pinned (the pin toolbar's edit button).
    @discardableResult
    func handlePinnedImageEditRequest(_ image: NSImage, beforePresent: () -> Void) -> Bool {
        guard overlayController == nil else { return false }
        beforePresent()

        guard let controller = ImageEditLauncher.launch(
            generatedImage: image,
            source: .pin,
            keepsEditorAcrossSpaces: Defaults.pinAcrossSpaces,
            onSuspend: { [weak self] draft in self?.handleEditSuspension(draft) },
            onComplete: { [weak self] finalImage in self?.handleEditCompletion(finalImage) }
        ) else {
            return false
        }

        overlayController = controller
        applyHotkeyState()
        return true
    }

    func startCapture(
        postCaptureAction: OverlayWindowController.PostCaptureAction = .edit,
        initialMode: CaptureMode = .screenshot,
        triggerContext: CaptureTriggerContext? = nil,
        onFirstFramePresented: (() -> Void)? = nil
    ) {
        let context = triggerContext ?? CaptureTriggerContext(source: .programmatic)
        context.mark(.startCapture)
        guard overlayController == nil, !CaptureRecordingController.isActive else {
            context.finish(.ignored)
            return
        }
        let focusRestorer = SourceAppFocusRestorer.captureFrontmostApplication()
        overlayController = OverlayWindowController(
            postCaptureAction: postCaptureAction,
            initialMode: initialMode,
            triggerContext: context,
            onFirstFramePresented: onFirstFramePresented,
            onRequestFocusReturn: { focusRestorer.restore() },
            onSuspend: { [weak self] draft in self?.handleEditSuspension(draft) },
            onComplete: { [weak self] finalImage in self?.handleEditCompletion(finalImage) }
        )
        overlayController?.activate()
        applyHotkeyState()
    }

    private func handleEditCompletion(_ finalImage: NSImage?) {
        if let finalImage = finalImage {
            SurvivalReporter.shared.count("capture")
            let quality = Defaults.screenshotClipboardQuality
            let mouseLocation = NSEvent.mouseLocation
            let toastScreen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
            if quality.usesLossyCompression {
                ToastWindow.show(message: L10n.screenshotQualityCompressingClipboard, duration: 600)
            }
            ImageOutputEncoder.encodeClipboardAsync(image: finalImage, quality: quality) { result in
                if quality.usesLossyCompression {
                    ToastWindow.dismiss()
                }
                switch result {
                case .failure:
                    ToastWindow.show(message: L10n.screenshotCompressionFailed, duration: 3.0)
                case .success(let output):
                    if ClipboardManager.copyToClipboard(imageOutput: output) {
                        ToastWindow.showClipboardSuccess(on: toastScreen)
                    }
                }
            }
        }
        overlayController = nil
        applyHotkeyState()
    }

    private func handleEditSuspension(_ draft: OverlayWindowController.SuspendedEditDraft) {
        suspendedEditDraft = draft
        overlayController = nil
        applyHotkeyState()
        ToastWindow.show(
            message: L10n.editSuspendedToast,
            on: screen(for: draft),
            duration: 3.0
        )
    }

    private func resumeSuspendedEditIfAvailable() -> Bool {
        guard let draft = suspendedEditDraft else { return false }
        let focusRestorer = SourceAppFocusRestorer.captureFrontmostApplication()
        let controller = OverlayWindowController(
            suspendedDraft: draft,
            onRequestFocusReturn: { focusRestorer.restore() },
            onSuspend: { [weak self] draft in self?.handleEditSuspension(draft) },
            onComplete: { [weak self] finalImage in self?.handleEditCompletion(finalImage) }
        )
        suspendedEditDraft = nil
        overlayController = controller
        controller.activate()
        applyHotkeyState()
        return true
    }

    private func screen(for draft: OverlayWindowController.SuspendedEditDraft) -> NSScreen? {
        if let displayID = draft.screenDisplayID,
           let screen = NSScreen.screens.first(where: {
               ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
           }) {
            return screen
        }
        return NSScreen.screens.first(where: { $0.frame == draft.screenFrame }) ?? NSScreen.main
    }

    // MARK: - Settings

    private var needsWelcomeGuide: Bool {
        !Defaults.welcomeGuideCompleted || !AppPermissions.screenRecordingGranted
    }

    private func canCaptureOrShowGuide() -> Bool {
        guard !FeishuMonitor.shared.isCapturePaused else { return false }
        guard !AppPermissions.screenRecordingGranted else { return true }
        showLaunchWindow()
        return false
    }

    private func showLaunchWindow() {
        if needsWelcomeGuide {
            if SettingsWindowController.shared.window?.isVisible == true {
                SettingsWindowController.shared.close()
            }
            OnboardingWindowController.shared.show()
        } else {
            openSettings()
        }
    }

    private func openSettings() {
        if OnboardingWindowController.shared.window?.isVisible == true {
            OnboardingWindowController.shared.close()
        }
        SettingsWindowController.shared.showAsSettings()
    }

    private func scheduleSettingsOpenFromReopen() {
        pendingReopenSettingsWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.overlayController == nil else { return }
            self.showLaunchWindow()
        }
        pendingReopenSettingsWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: workItem)
    }
}
