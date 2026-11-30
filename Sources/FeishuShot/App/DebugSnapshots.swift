#if DEBUG
import AppKit

/// `FEISHUSHOT_SNAPSHOT=<dir> [FEISHUSHOT_LANG=zh|en|…] .build/debug/FeishuShot` renders real windows and the real toolbar to PNG
/// (no Screen Recording permission needed) for the website, then quits.
enum DebugSnapshots {
    static func runIfRequested() -> Bool {
        guard let dir = ProcessInfo.processInfo.environment["FEISHUSHOT_SNAPSHOT"] else { return false }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        if let raw = ProcessInfo.processInfo.environment["FEISHUSHOT_LANG"], let lang = AppLanguage(rawValue: raw) {
            Defaults.language = lang
        }
        let tag = Defaults.language.lprojName
        DispatchQueue.main.async {
            let settings = SettingsWindowController.shared
            settings.window?.orderFrontRegardless()
            if let view = settings.window?.contentView {
                write(view, to: out.appendingPathComponent("settings-\(tag).png"))
            }
            writeScrollCaptureHelp(to: out)
            let copied = ToastContentView(message: L10n.copiedToClipboard, style: .clipboardSuccess)
            write(copied, to: out.appendingPathComponent("clipboard-success.png"))
            for dark in [false, true] {
                write(toolbarScene(dark: dark), to: out.appendingPathComponent("toolbar-\(dark ? "dark" : "light").png"))
            }
            for (name, tool, mode) in [
                ("rectangle", ToolbarItemID.rectangle, CompactAnnotationOptions.Mode.stroke(width: EditorStyleDefaults.standardLineSizes[0])),
                ("text", .text, .font(size: 12)),
                ("label", .label, .font(size: 12)),
                ("watermark", .watermark, .watermark(WatermarkAnnotation())),
            ] {
                let options = CompactAnnotationOptions(mode: mode, color: EditorStyleDefaults.paletteColors[0])
                write(toolbarScene(dark: false, options: (tool, options)), to: out.appendingPathComponent("options-\(name).png"))
            }
            let mosaic = MosaicSubToolbar(
                style: .pixelate, blockSize: 10, blurRadius: 12,
                usesBrush: true, brushWidth: EditorStyleDefaults.mosaicBrushSizes[0]
            )
            write(toolbarScene(dark: false, options: (.mosaic, mosaic)), to: out.appendingPathComponent("options-mosaic.png"))
            let spotlight = SpotlightSubToolbar(
                frame: NSRect(x: 0, y: 0, width: SpotlightSubToolbar.preferredWidth, height: SpotlightSubToolbar.preferredHeight),
                shape: .roundedRectangle, opacity: 0.5
            )
            write(toolbarScene(dark: false, options: (.spotlight, spotlight)), to: out.appendingPathComponent("options-spotlight.png"))
            let lens = MagnifierLensPanelWindow()
            if let cg = lensTestImage() {
                lens.update(snapshot: cg, screenFrame: NSRect(x: 0, y: 0, width: 400, height: 300),
                            mouseLocation: NSPoint(x: 200, y: 150), format: .hex)
            }
            if let view = lens.contentView { write(view, to: out.appendingPathComponent("lens.png")) }
            if let sample = NSImage(contentsOfFile: out.appendingPathComponent("../ocr-sample.png").path) {
                TextRecognitionPanel.present(image: sample, anchorRect: NSRect(x: 200, y: 300, width: 400, height: 200), screen: NSScreen.main!)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    if let v = TextRecognitionPanel.debugContent { write(v, to: out.appendingPathComponent("ocr.png")) }
                    NSApp.terminate(nil)
                }
                return
            }
            NSApp.terminate(nil)
        }
        return true
    }

    private static func writeScrollCaptureHelp(to directory: URL) {
        let panel = ScrollCaptureHelpPanel(in: NSRect(x: 0, y: 0, width: 1024, height: 768)) {}
        guard let view = panel.contentView,
              let scroll = view.subviews.first(where: { $0 is NSScrollView }) as? NSScrollView,
              let document = scroll.documentView else { return }

        let windowChrome = view.superview ?? view
        write(windowChrome, to: directory.appendingPathComponent("scroll-help-top.png"))
        let bottom = max(0, document.bounds.height - scroll.contentSize.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
        scroll.reflectScrolledClipView(scroll.contentView)
        write(windowChrome, to: directory.appendingPathComponent("scroll-help-bottom.png"))
    }

    private static func toolbarScene(dark: Bool, options: (ToolbarItemID, NSView & PointedEditorOptions)? = nil) -> NSView {
        let size = NSSize(width: 1000, height: 420)
        let scene = NSView(frame: NSRect(origin: .zero, size: size))
        scene.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        scene.wantsLayer = true
        scene.layer?.backgroundColor = (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).cgColor

        let selection = NSView(frame: NSRect(x: 350, y: 135, width: 530, height: 220))
        selection.wantsLayer = true
        selection.layer?.backgroundColor = (dark ? NSColor(white: 0.2, alpha: 1) : NSColor.white).cgColor
        selection.layer?.borderColor = feishuBlue.cgColor
        selection.layer?.borderWidth = 1
        scene.addSubview(selection)

        let toolbar = ToolbarView(items: ToolbarLayout.default.primary, orientation: .horizontal)
        toolbar.frame = EditorToolbarPlacement.primaryToolbarRect(
            referenceRect: selection.frame, in: scene.bounds, size: toolbar.preferredSize, topSafeInset: 0
        )
        toolbar.setUndoEnabled(false)
        scene.addSubview(toolbar)
        if let (id, options) = options, let button = toolbar.frame(for: id) {
            let tool = id.editTool ?? .none
            toolbar.updateSelection(tool: tool)
            let placement = EditorToolbarPlacement.optionsHorizontalPlacement(
                for: tool, buttonMidX: toolbar.frame.minX + button.midX,
                toolbarFrame: toolbar.frame, width: options.frame.width
            )
            let proposedX = min(max(8, placement.centerX - options.frame.width / 2), scene.bounds.maxX - options.frame.width - 8)
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let x = (proposedX * scale).rounded() / scale
            options.frame.origin = NSPoint(x: x, y: toolbar.frame.minY - options.frame.height - 5)
            options.pointAt(x: placement.pointerX - x, pointsDown: false)
            scene.addSubview(options)
        }
        return scene
    }

    private static func lensTestImage() -> CGImage? {
        let image = NSImage(size: NSSize(width: 400, height: 300), flipped: false) { rect in
            NSColor(white: 0.985, alpha: 1).setFill(); rect.fill()
            NSColor.darkGray.setFill(); NSRect(x: 150, y: 100, width: 60, height: 60).fill()
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func write(_ view: NSView, to url: URL) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
