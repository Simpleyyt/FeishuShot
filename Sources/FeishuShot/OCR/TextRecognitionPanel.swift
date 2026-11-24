import AppKit

/// Cmd+C / Cmd+A inside an LSUIElement app: there is no main menu, so route them through the responder chain.
final class PanelTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "c": return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        case "a": return NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
        default: return super.performKeyEquivalent(with: event)
        }
    }
}

/// Hosts the same recognition controls for the standalone extraction action.
final class TextRecognitionPanel: NSPanel {
    private static var current: TextRecognitionPanel?
    private let controls = CaptureTextControls()
    private let anchorRect: NSRect
    private let visibleFrame: NSRect
    private var clickMonitor: Any?
    private var keyMonitor: Any?

    #if DEBUG
    static var debugContent: NSView? { current?.contentView }
    #endif

    static func present(image: NSImage, anchorRect: NSRect, screen: NSScreen) {
        current?.close()
        let panel = TextRecognitionPanel(anchorRect: anchorRect, screen: screen)
        current = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel.controls.recognize(image)
    }

    private init(anchorRect: NSRect, screen: NSScreen) {
        self.anchorRect = anchorRect
        visibleFrame = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        super.init(contentRect: NSRect(origin: .zero, size: controls.frame.size),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        title = L10n.ocrTextHeader
        contentView?.addSubview(controls)
        controls.onLayoutChanged = { [weak self] in self?.placePanel() }
        controls.onDismiss = { [weak self] in self?.close() }
        controls.usesReturnToCopy = true
        controls.onCopy = { [weak self] in self?.close() }
        placePanel()
        installMonitors()
    }

    override var canBecomeKey: Bool { true }

    override func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor); self.clickMonitor = nil }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        controls.recognize(nil)
        if Self.current === self { Self.current = nil }
        super.close()
    }

    private func placePanel() {
        // Leave room for the result panel's pointer at either edge.
        let inset: CGFloat = 7
        let size = NSSize(width: controls.frame.width, height: controls.frame.height + 2 * inset)
        let below = anchorRect.minY - size.height - 8
        let pointsUp = below >= visibleFrame.minY
        let preferredY = pointsUp ? below : anchorRect.maxY + 8
        let origin = NSPoint(
            x: min(max(anchorRect.midX - size.width / 2, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width)),
            y: min(max(preferredY, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - size.height))
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
        controls.setFrameOrigin(NSPoint(x: 0, y: inset))
        controls.pointsAbove = pointsUp
        controls.pointerX = min(max(anchorRect.midX - origin.x, 16), size.width - 16)
    }

    private func installMonitors() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self else { return event }
            return self.controls.handleEscape(event) ? nil : event
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.frame.contains(NSEvent.mouseLocation) else { return }
            self.close()
        }
    }
}
