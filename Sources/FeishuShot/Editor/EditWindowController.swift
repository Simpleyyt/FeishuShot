import AppKit
import Carbon
import QuartzCore
import UniformTypeIdentifiers
import Vision

enum EditorToolbarPlacement {
    private static let edgeMargin: CGFloat = 8

    static func primaryToolbarRect(
        referenceRect: NSRect,
        in bounds: NSRect,
        size: NSSize,
        topSafeInset: CGFloat,
        bottomGap: CGFloat = 17
    ) -> NSRect {
        let width = size.width
        let height = size.height
        let horizontalMargin: CGFloat = 10
        let minimumX = bounds.minX + horizontalMargin
        let maximumX = bounds.maxX - width - horizontalMargin
        let x = max(minimumX, min(maximumX, referenceRect.maxX - width - 2))

        let verticalMargin: CGFloat = 6
        let minimumY = bounds.minY + verticalMargin
        let maximumY = bounds.maxY - max(0, topSafeInset) - height - verticalMargin
        let optionsClearance: CGFloat = 55 // 50-point panel with a 5-point gap.
        let belowSelection = referenceRect.minY - height - bottomGap
        let aboveSelection = referenceRect.maxY + 19
        var y = belowSelection
        if belowSelection < minimumY + optionsClearance {
            // Reserve room below for the options panel. Tall selections can
            // still fit the toolbar inside their bottom edge.
            y = aboveSelection <= maximumY ? aboveSelection : referenceRect.minY + bottomGap
        }
        y = max(minimumY, min(maximumY, y))

        return NSRect(x: x, y: y, width: width, height: height)
    }

    static func optionsHorizontalPlacement(
        for tool: EditTool, buttonMidX: CGFloat, toolbarFrame: NSRect, width: CGFloat
    ) -> (centerX: CGFloat, pointerX: CGFloat) {
        switch tool {
        case .text:
            let x = buttonMidX + width / 2 - 28
            return (x, x)
        case .label:
            return (buttonMidX + width / 2 - 180, buttonMidX)
        case .mosaic, .spotlight, .watermark:
            return (buttonMidX, buttonMidX)
        default:
            let pointerX = buttonMidX + 3
            let centerX = max(toolbarFrame.minX + width / 2, pointerX)
            return (centerX, pointerX)
        }
    }

    static func draggedToolbarRect(_ frame: NSRect, in bounds: NSRect) -> NSRect {
        let minX = bounds.minX + edgeMargin
        let minY = bounds.minY + edgeMargin
        return NSRect(
            x: max(minX, min(frame.minX, bounds.maxX - edgeMargin - frame.width)),
            y: max(minY, min(frame.minY, bounds.maxY - edgeMargin - frame.height)),
            width: frame.width,
            height: frame.height
        )
    }

    static func sideToolbarRect(
        referenceRect: NSRect,
        in bounds: NSRect,
        size: NSSize,
        avoiding primaryFrame: NSRect? = nil
    ) -> NSRect {
        let width = size.width
        let height = size.height
        let margin = edgeMargin

        let minimumX = bounds.minX + margin
        let maximumX = bounds.maxX - width - margin
        var x = referenceRect.maxX + margin
        if x + width > bounds.maxX - margin {
            x = referenceRect.minX - width - margin
        }
        x = max(minimumX, min(maximumX, x))

        let minimumY = bounds.minY + margin
        let maximumY = bounds.maxY - height - margin
        var y = max(minimumY, min(maximumY, referenceRect.minY))

        var rect = NSRect(x: x, y: y, width: width, height: height)

        if let primary = primaryFrame, rect.intersects(primary) {
            // Try to sit fully above the primary toolbar's band; fall back
            // to below it when there isn't enough headroom.
            let above = primary.maxY + margin
            if above + height <= bounds.maxY - margin {
                y = above
            } else {
                y = max(minimumY, primary.minY - margin - height)
            }
            rect.origin.y = y
        }

        return rect
    }
}

struct FixedImageCropGeometry {
    static func adjustedSourceRect(
        _ sourceRect: NSRect,
        from oldViewport: NSRect,
        to newViewport: NSRect,
        imageBounds: NSRect
    ) -> NSRect {
        guard oldViewport.width > 0, oldViewport.height > 0,
              sourceRect.width > 0, sourceRect.height > 0,
              imageBounds.width > 0, imageBounds.height > 0
        else { return sourceRect }

        let scaleX = sourceRect.width / oldViewport.width
        let scaleY = sourceRect.height / oldViewport.height
        let proposed = NSRect(
            x: sourceRect.minX + (newViewport.minX - oldViewport.minX) * scaleX,
            y: sourceRect.minY + (newViewport.minY - oldViewport.minY) * scaleY,
            width: sourceRect.width + (newViewport.width - oldViewport.width) * scaleX,
            height: sourceRect.height + (newViewport.height - oldViewport.height) * scaleY
        ).standardized
        let clipped = proposed.intersection(imageBounds)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else {
            return sourceRect
        }
        return clipped
    }
}

enum FixedImageCropRenderer {
    static func crop(_ image: NSImage, to sourceRect: NSRect) -> NSImage? {
        let imageBounds = NSRect(origin: .zero, size: image.size)
        let clipped = sourceRect.standardized.intersection(imageBounds)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
        if clipped.equalTo(imageBounds) {
            return image
        }

        guard let cgImage = image.cgImagePreservingBacking() else { return nil }
        let scaleX = CGFloat(cgImage.width) / imageBounds.width
        let scaleY = CGFloat(cgImage.height) / imageBounds.height
        let pixelsWide = max(1, Int(round(clipped.width * scaleX)))
        let pixelsHigh = max(1, Int(round(clipped.height * scaleY)))
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
            return nil
        }
        bitmap.size = clipped.size

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        graphicsContext.imageInterpolation = .none
        image.draw(
            in: NSRect(origin: .zero, size: clipped.size),
            from: clipped,
            operation: .copy,
            fraction: 1
        )
        graphicsContext.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let result = NSImage(size: clipped.size)
        result.addRepresentation(bitmap)
        return result
    }
}

class EditWindowController {
    private var canvasView: EditCanvasView?
    private var qrDetectionGeneration = 0
    private var qrPayloads: [String] = []
    private var canvasContainerView: CanvasContainerView?
    private var canvasScrollView: EditorScrollView?
    private var selectionChromeOverlay: SelectionChromeOverlay?
    private weak var hostSelectionView: SelectionView?
    private var toolbarView: ToolbarView?
    /// Optional vertical toolbar on the left/right of the selection. Created
    /// only when the user has assigned tools to it in settings.
    private var sideToolbarView: ToolbarView?
    private var subToolbarView: NSView?
    private var captureRect: CGRect
    private var screen: NSScreen
    private var selectionRect: NSRect
    private var selectionViewRect: NSRect
    private let onComplete: (NSImage?) -> Void
    private let onRequestFocusReturn: (() -> Void)?
    private let isLiveScreenCapture: Bool
    private var activeTool: EditTool = .none

    /// True when the capture came from clicking a single window (not a free
    /// drag). Drives the rounded-corner + drop-shadow effect on the final
    /// output. Cleared by OverlayWindowController if the user resizes the
    /// selection, since the rect no longer matches the window.
    var isWindowCapture: Bool = false

    // Pre-captured screen snapshot (preserves transient menus/popups)
    private let preSnapshot: CGImage?

    /// Image-edit mode: when set, this image replaces the screen-capture
    /// pipeline as the editor's base image (no live capture, no preSnapshot
    /// crop). Also disables scroll capture, which is a screen-only concept.
    private var overrideBaseImage: NSImage?
    private var overrideBaseImageCropRect: NSRect?
    private var croppedOverrideBaseImage: NSImage?

    /// Single-window capture with the WindowServer's real alpha silhouette.
    /// Used as the base image and annotation clip mask for clicked-window
    /// captures so the final corners match the system window exactly.
    private var windowBaseImage: NSImage?
    private var windowCapturePreparation: WindowCapturePreparation?
    private var windowCaptureObserver: UUID?
    private var pendingWindowCaptureAction: ToolbarItemID?
    private var windowCaptureWaitAlert: NSAlert?

    private var isPreparingWindowCapture: Bool {
        windowCapturePreparation?.isComplete == false
    }

    var isWaitingForWindowCaptureOutput: Bool { windowCaptureWaitAlert != nil }
    private let keepsHostWindowAcrossSpaces: Bool

    // Scroll capture state
    private var scrollCapturer: ScrollCapturer?
    private var isScrollCapturing = false
    private var isScrollCaptureFinalizing = false
    private var scrollCaptureControlWindow: ScrollCaptureControlWindow?
    private var scrollAutoControlWindow: ScrollCaptureControlWindow?
    private var scrollPreviewWindow: ScrollPreviewWindow?
    /// Persistent finish hint shown inside the selection during scroll
    /// capture. Excluded from the capture so it never appears in
    /// the stitched long screenshot.
    private var scrollCaptureHintWindow: ScrollCaptureHintWindow?
    private var autoScroller: AutoScroller?
    private var manualScrollCaptureTimer: DispatchSourceTimer?
    /// Key monitor while FeishuShot is deactivated for scroll capture, so any key
    /// stops scrolling and moves on to crop mode.
    private var scrollCaptureKeyMonitor: Any?

    // Crop mode state — shown between scroll capture and the editor so the
    // user can trim any content auto-scroll over-shot.
    private var isCropping = false
    private var scrollCropView: ScrollCropView?
    private var scrollCropControlWindow: ScrollCropControlWindow?

    var blocksHistoryNavigation: Bool {
        isWaitingForWindowCaptureOutput || isScrollCaptureBusy || isCropping
    }

    private var isScrollCaptureBusy: Bool {
        isScrollCapturing || isScrollCaptureFinalizing
    }

    private var shouldShowSelectionChrome: Bool {
        Self.shouldShowSelectionChrome(
            hasPreviewImage: canvasView?.hasPreviewImage == true,
            isScrollCaptureBusy: isScrollCaptureBusy,
            isCropping: isCropping
        )
    }

    static func shouldShowSelectionChrome(
        hasPreviewImage: Bool,
        isScrollCaptureBusy: Bool,
        isCropping: Bool
    ) -> Bool {
        !hasPreviewImage && !isScrollCaptureBusy && !isCropping
    }

    private var isLiveScreenCaptureSession: Bool {
        overrideBaseImage == nil && isLiveScreenCapture
    }

    private var isScrollCaptureAllowed: Bool {
        isLiveScreenCaptureSession && !isWindowCapture
    }

    struct RestorableState {
        let canvasState: EditCanvasView.RestorableState
        let overrideBaseImageCropRect: NSRect?
        let overrideBaseImage: NSImage?
        let selectionRect: NSRect
        let selectionViewRect: NSRect
        let captureRect: CGRect
        let selectionAdjustmentBounds: NSRect?
        var windowCapturePreparation: WindowCapturePreparation? = nil
    }

    // Drawing properties
    private var currentColor: NSColor = EditorStyleDefaults.primaryColor
    private var currentLineWidth: CGFloat = EditorStyleDefaults.standardLineWidth
    private var currentNumberSize: CGFloat = EditorStyleDefaults.numberSize
    private var currentArrowStyle: ArrowStyle = .tapered
    private var currentMosaicBlockSize: CGFloat = CGFloat(Defaults.mosaicBlockSize)
    private var currentMosaicStyle: MosaicStyle = Defaults.mosaicStyle
    private var currentMosaicBlurRadius: CGFloat = CGFloat(Defaults.mosaicBlurRadius)
    private var currentFontSize: CGFloat = CGFloat(Defaults.lastTextFontSize)
    /// Font family for new text annotations. nil = the system bold default.
    private var currentFontName: String? = Defaults.textFontName
    /// Whether new text annotations get a contrast outline.
    private var currentTextStroke: Bool = Defaults.lastTextStroke
    /// Whether new text annotations render as callout bubbles with an arrow handle.
    private var currentTextCallout: Bool = Defaults.lastTextCallout
    /// Fill is chosen for this capture. Always start with an outlined shape.
    private var currentShapeFillMode: ShapeFillMode = .none
    private var currentShapeStrokeStyle: ShapeStrokeStyle = .standard
    /// Marker keeps its own color/size slot so toggling between pen and
    /// marker preserves each tool's last-used choice.
    private var currentMarkerColor: NSColor = EditorStyleDefaults.markerColor
    private var currentMarkerLineWidth: CGFloat = EditorStyleDefaults.markerLineWidth
    private var currentEmoji: String?
    private var recentEmojis: [String] = Defaults.recentEmojis
    private var emojiPopover: NSPopover?
    /// Last color sampled from the toolbar eyedropper. Persisted locally and
    /// shown as an ink-bottle control for color-capable annotation tools.
    private var pickedColorSwatch: NSColor?

    var isTextEditing: Bool {
        canvasView?.isTextEditing == true || (subToolbarView as? CompactAnnotationOptions)?.isEditingWatermark == true
    }

    func handleFontSizeMenuKeyDown(_ event: NSEvent) -> Bool {
        if event.keyCode == 53, (subToolbarView as? MosaicSubToolbar)?.dismissBrushWidths() == true { return true }
        return (subToolbarView as? CompactAnnotationOptions)?.handleFontSizeMenuKeyDown(event) == true
    }

    var canSwitchCaptureMode: Bool {
        canvasView?.canUndo != true && !isTextEditing && !isScrollCaptureBusy && !isWaitingForWindowCaptureOutput
    }

    /// True when leaving now would discard annotations, or the user is mid-stroke.
    var hasEditsAtRisk: Bool {
        canvasView?.canUndo == true || (NSEvent.pressedMouseButtons & 1) != 0
    }

    init(
        captureRect: CGRect,
        screen: NSScreen,
        selectionRect: NSRect,
        selectionViewRect: NSRect,
        hostSelectionView: SelectionView,
        preSnapshot: CGImage? = nil,
        overrideBaseImage: NSImage? = nil,
        windowBaseImage: NSImage? = nil,
        isWindowCapture: Bool = false,
        onRequestFocusReturn: (() -> Void)? = nil,
        isLiveScreenCapture: Bool = false,
        keepsHostWindowAcrossSpaces: Bool = false,
        onComplete: @escaping (NSImage?) -> Void
    ) {
        self.captureRect = captureRect
        self.screen = screen
        self.selectionRect = selectionRect
        self.selectionViewRect = selectionViewRect
        self.hostSelectionView = hostSelectionView
        self.preSnapshot = preSnapshot
        self.overrideBaseImage = overrideBaseImage
        if let overrideBaseImage {
            let imageBounds = NSRect(origin: .zero, size: overrideBaseImage.size)
            self.overrideBaseImageCropRect = imageBounds
            self.croppedOverrideBaseImage = overrideBaseImage
        } else {
            self.overrideBaseImageCropRect = nil
            self.croppedOverrideBaseImage = nil
        }
        self.windowBaseImage = windowBaseImage
        self.keepsHostWindowAcrossSpaces = keepsHostWindowAcrossSpaces
        self.isWindowCapture = isWindowCapture
        self.onRequestFocusReturn = onRequestFocusReturn
        self.isLiveScreenCapture = isLiveScreenCapture
        self.onComplete = onComplete
    }

    func attachWindowCapturePreparation(_ preparation: WindowCapturePreparation?) {
        detachWindowCapturePreparation()
        guard let preparation else { return }
        windowCapturePreparation = preparation
        windowCaptureObserver = preparation.observe { [weak self, weak preparation] image in
            guard let self, let preparation,
                  self.windowCapturePreparation === preparation else { return }
            self.applyPreparedWindowImage(image)
        }
    }

    private func detachWindowCapturePreparation() {
        if let windowCaptureObserver {
            windowCapturePreparation?.removeObserver(windowCaptureObserver)
        }
        windowCaptureObserver = nil
        windowCapturePreparation = nil
    }

    private func applyPreparedWindowImage(_ image: NSImage) {
        guard let canvasView else { return }
        // Rotation turns the frozen capture into a fixed-image document. Keep
        // its source coordinates and crop, replacing only that source's alpha.
        if overrideBaseImage != nil {
            overrideBaseImage = image
            croppedOverrideBaseImage = overrideBaseImageCropRect.flatMap {
                FixedImageCropRenderer.crop(image, to: $0)
            } ?? image
            canvasView.overrideBaseImage = effectiveOverrideBaseImage
        }
        if isWindowCapture {
            windowBaseImage = image
            canvasView.windowBaseImage = image
        }
        canvasView.needsDisplay = true
        updateQRCodeAvailability()
        // No show(), restoreState(), focus change, or undo mutation here: an
        // annotation gesture may be in progress while the worker completes.
        if let alert = windowCaptureWaitAlert {
            alert.window.sheetParent?.endSheet(alert.window, returnCode: .OK)
        }
    }

    func show() {
        guard let hostSelectionView else {
            onComplete(nil)
            requestFocusReturn()
            return
        }

        let canvasSize = canvasContentSize(for: selectionViewRect.size)
        let scrollView = EditorScrollView(frame: selectionViewRect)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = canvasSize.height > selectionViewRect.height + 0.5
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false

        let canvas = EditCanvasView(frame: NSRect(origin: .zero, size: canvasSize))
        canvas.hostSelectionView = hostSelectionView
        canvas.captureRect = captureRect
        canvas.captureScreen = screen
        canvas.preSnapshot = preSnapshot
        canvas.overrideBaseImage = effectiveOverrideBaseImage
        canvas.windowBaseImage = windowBaseImage
        canvas.autoresizingMask = []
        canvas.onAnnotationSelected = { [weak self] annotation in
            self?.handleAnnotationSelectionChanged(annotation)
        }
        canvas.onMultiSelectionChanged = { [weak self] isMultiSelecting in
            if isMultiSelecting {
                self?.selectTool(.none)
            }
        }
        canvas.onHistoryStateChanged = { [weak self] canUndo, canRedo in
            guard let self else { return }
            self.updateHistoryButtons(canUndo: canUndo, canRedo: canRedo)
            self.updateTranslationButton()
            if let toolbar = self.subToolbarView as? SpotlightSubToolbar, let opacity = self.canvasView?.spotlightOpacity {
                toolbar.setOpacity(opacity)
            }
        }
        canvas.onWatermarkRestored = { [weak self] watermark in
            (self?.subToolbarView as? CompactAnnotationOptions)?.restoreWatermark(watermark)
        }
        canvas.onImageRotationChanged = { [weak self] in
            self?.layoutRotatedImage()
        }
        canvas.onEmojiStamped = { [weak self] in
            self?.handleEmojiStamped()
        }

        let container = CanvasContainerView(canvasView: canvas)
        container.autoresizingMask = []

        scrollView.documentView = container
        scrollView.editorCanvasView = canvas
        scrollView.isInteractionEnabled = overrideBaseImage != nil

        self.canvasScrollView = scrollView
        self.canvasView = canvas
        self.canvasContainerView = container
        hostSelectionView.addSubview(scrollView)
        resetCanvasScrollPosition()

        // Sits above `scrollView` so the dashed border + handles stay
        // visible when beautify expands the canvas frame with a gradient
        // background. Only handle hits are claimed; everything else falls
        // through to the canvas / SelectionView underneath.
        let overlay = SelectionChromeOverlay(frame: hostSelectionView.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.selectionView = hostSelectionView
        hostSelectionView.addSubview(overlay)
        self.selectionChromeOverlay = overlay
        hostSelectionView.hasEditorSelectionChrome = true

        showToolbar()
        // The first editor frame includes the interactive canvas, border,
        // handles and toolbar, even while its precise silhouette is pending.
        repositionFloatingChrome()
        updateEditorInteractionState()
        updateHistoryButtons(canUndo: canvas.canUndo, canRedo: canvas.canRedo)
        bringEditorToFront()
    }

    private func showToolbar() {
        guard let hostSelectionView else { return }
        let layout = Defaults.toolbarLayout

        // Each toolbar exists only when the user has assigned tools to it.
        if !layout.primary.isEmpty {
            let tv = ToolbarView(items: layout.primary, orientation: .horizontal)
            wireToolbarCallbacks(tv)
            tv.frame = toolbarRect(in: hostSelectionView.bounds, size: tv.preferredSize)
            styleFloatingHUD(tv, opacity: 0.05, radius: 3.5, shadowOffsetY: -4)
            self.toolbarView = tv
            hostSelectionView.addSubview(tv)
        }

        if !layout.side.isEmpty {
            let sv = ToolbarView(items: layout.side, orientation: .vertical)
            wireToolbarCallbacks(sv)
            sv.frame = sideToolbarRect(
                in: hostSelectionView.bounds,
                size: sv.preferredSize,
                avoiding: toolbarView?.frame
            )
            styleFloatingHUD(sv)
            self.sideToolbarView = sv
            hostSelectionView.addSubview(sv)
        }

        updateCaptureActionAvailability()
        updateQRCodeAvailability()
    }

    /// Injects the controller's action callbacks into a toolbar. Both the
    /// primary and the side toolbar share the same wiring — a tool behaves
    /// identically regardless of which bar it was dragged to.
    private func wireToolbarCallbacks(_ tv: ToolbarView) {
        tv.onItemTriggered = { [weak self] item in
            _ = self?.performToolbarItem(item, togglesSelectedTool: true)
        }
        tv.makeContextMenu = { [weak self] in self?.additionalToolsMenu() }
        tv.onTranslationMenuRequested = { [weak self] in self?.showTranslationTargets() }
        tv.onDragBegan = { [weak self] in self?.canvasView?.commitActiveTextEditing() }
        tv.onMoved = { [weak self] in
            guard let self else { return }
            self.updateSubToolbarPosition()
            if self.toolbarView?.isManuallyPlaced == true,
               self.hostSelectionView?.selectionInteractionEnabled == true {
                self.updateEditorInteractionState()
            }
        }
    }

    @discardableResult
    private func performToolbarItem(
        _ item: ToolbarItemID,
        togglesSelectedTool: Bool
    ) -> Bool {
        if isWaitingForWindowCaptureOutput {
            if item == .close { close() }
            return true
        }
        if let tool = item.editTool {
            selectTool(togglesSelectedTool && activeTool == tool ? .none : tool)
            return true
        }

        switch item {
        case .insertImage:
            showInsertImageMenu()
        case .colorPicker:
            break
        case .undo:
            _ = canvasView?.undo()
        case .redo:
            _ = canvasView?.redo()
        case .scrollCapture:
            toggleScrollCapture()
        case .beautify:
            break
        case .rotate:
            showRotationSubToolbar()
        case .qrCode:
            showQRCodeResults()
        case .ocr:
            performOCR()
        case .screenshotTranslate:
            performTranslate()
        case .share:
            share()
        case .more:
            showMoreMenu()
        case .save:
            save()
        case .upload:
            break
        case .pin:
            pin()
        case .record:
            break
        case .close:
            close()
        case .confirm:
            confirm()
        case .settings:
            openSettings()
        case .moveToolbar:
            return false
        case .rectangle, .ellipse, .arrow, .line, .pen, .marker, .spotlight,
             .mosaic, .watermark, .eraser, .magnifier, .numbered, .label, .text, .emoji:
            return false
        }
        return true
    }

    /// Output is one explicit transaction. A sheet freezes input only after an
    /// output request, so its annotations cannot change while alpha is pending.
    /// Subsequent hotkeys cannot overwrite the original intent; Cancel resumes
    /// editing without canceling the document's background preparation.
    private func deferUntilWindowCaptureReady(_ item: ToolbarItemID) -> Bool {
        guard isPreparingWindowCapture else { return false }
        guard pendingWindowCaptureAction == nil else { return true }
        guard let hostWindow = hostSelectionView?.window else { return true }
        canvasView?.commitActiveTextEditing()
        dismissEmojiPopover()
        pendingWindowCaptureAction = item
        let alert = NSAlert()
        alert.messageText = L10n.windowCapturePreparing
        alert.addButton(withTitle: L10n.tipCancel)
        let spinner = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        spinner.style = .spinning
        spinner.startAnimation(nil)
        alert.accessoryView = spinner
        windowCaptureWaitAlert = alert
        alert.beginSheetModal(for: hostWindow) { [weak self, weak alert] response in
            guard let self, let alert, self.windowCaptureWaitAlert === alert else { return }
            let action = self.pendingWindowCaptureAction
            self.pendingWindowCaptureAction = nil
            self.windowCaptureWaitAlert = nil
            if response == .OK, let action {
                _ = self.performToolbarItem(action, togglesSelectedTool: false)
            } else {
                self.bringEditorToFront()
            }
        }
        return true
    }

    @discardableResult
    func cancelWindowCaptureOutput() -> Bool {
        guard let alert = windowCaptureWaitAlert else { return false }
        pendingWindowCaptureAction = nil
        alert.window.sheetParent?.endSheet(alert.window, returnCode: .cancel)
        return true
    }

    func handleWindowCaptureWaitKeyDown(_ event: NSEvent) -> Bool {
        guard isWaitingForWindowCaptureOutput else { return false }
        if event.keyCode == 53 { cancelWindowCaptureOutput() }
        return true
    }

    /// Primary + side toolbars currently on screen.
    private var toolbars: [ToolbarView] {
        [toolbarView, sideToolbarView].compactMap { $0 }
    }

    private func updateHistoryButtons(canUndo: Bool, canRedo: Bool) {
        toolbars.forEach {
            $0.setUndoEnabled(canUndo)
            $0.setRedoEnabled(canRedo)
        }
    }

    private func updateCaptureActionAvailability() {
        let scrollCaptureEnabled = isScrollCaptureAllowed && !isScrollCaptureBusy && canvasView?.hasPreviewImage != true
        toolbars.forEach {
            $0.setScrollCaptureEnabled(scrollCaptureEnabled)
        }
    }

    /// Frame the option sub-toolbars (color/size, text, beautify) anchor
    /// against — the primary toolbar when it exists, otherwise the side
    /// toolbar, so options still appear if the user emptied the primary bar.
    private var subToolbarAnchorFrame: NSRect? {
        toolbarView?.frame ?? sideToolbarView?.frame
    }

    func updateLayout(selectionRect: NSRect, selectionViewRect: NSRect, captureRect: CGRect) {
        if !isWindowCapture, overrideBaseImage == nil {
            detachWindowCapturePreparation()
            windowBaseImage = nil
        }
        let previousSelectionViewRect = self.selectionViewRect
        self.selectionRect = selectionRect
        self.selectionViewRect = selectionViewRect
        self.captureRect = captureRect

        if let overrideBaseImage,
           let currentCropRect = overrideBaseImageCropRect {
            let rotation = canvasView?.imageRotation ?? .none
            let transform = rotation.transform(for: overrideBaseImage.size)
            let imageBounds = NSRect(origin: .zero, size: rotation.orientedSize(overrideBaseImage.size))
            let orientedCropRect = FixedImageCropGeometry.adjustedSourceRect(
                currentCropRect.applying(transform),
                from: previousSelectionViewRect,
                to: selectionViewRect,
                imageBounds: imageBounds
            )
            let adjustedCropRect = orientedCropRect.applying(transform.inverted())
            canvasView?.preserveAnnotationImagePositions(from: currentCropRect, to: adjustedCropRect)
            overrideBaseImageCropRect = adjustedCropRect
            croppedOverrideBaseImage = FixedImageCropRenderer.crop(
                overrideBaseImage,
                to: adjustedCropRect
            ) ?? croppedOverrideBaseImage
            canvasView?.overrideBaseImage = effectiveOverrideBaseImage
            hostSelectionView?.selectionSizeLabelOverride = Self.cropSizeLabelText(
                rotation.orientedSize(adjustedCropRect.size)
            )
        }

        if !isWindowCapture {
            canvasView?.windowBaseImage = nil
        }

        let canvasSize = canvasContentSize(for: selectionViewRect.size)
        if overrideBaseImage == nil {
            canvasView?.preserveAnnotationScreenPositions(
                from: previousSelectionViewRect,
                to: selectionViewRect
            )
        }
        canvasView?.updateViewportSize(canvasSize)
        canvasContainerView?.canvasSizeDidChange()
        canvasView?.captureRect = captureRect
        canvasView?.captureScreen = screen



        canvasView?.needsDisplay = true

        // Resize the scroll view (and beautified outer when active) before
        // positioning floating chrome so toolbar anchors against the right rect.
        updateCanvasFrame()

        updateCaptureActionAvailability()
        repositionFloatingChrome()
        updateQRCodeAvailability()
    }

    private func canvasContentSize(for viewportSize: NSSize) -> NSSize {
        guard
            let image = effectiveOverrideBaseImage,
            image.size.width > 0,
            image.size.height > 0,
            viewportSize.width > 0
        else {
            return viewportSize
        }

        let rotation = canvasView?.imageRotation ?? .none
        let presentationScale = canvasView?.presentationScale ?? 1
        let scale = viewportSize.width / rotation.orientedSize(image.size).width / presentationScale
        return NSSize(
            width: image.size.width * scale,
            height: max(1, floor(image.size.height * scale))
        )
    }

    private var effectiveOverrideBaseImage: NSImage? {
        croppedOverrideBaseImage ?? overrideBaseImage
    }

    private static func cropSizeLabelText(_ size: NSSize) -> String {
        "\(max(1, Int(round(size.width)))) x \(max(1, Int(round(size.height))))"
    }

    private var didLoadWatermarkPreset = false

    private func selectTool(_ tool: EditTool) {
        // Beautify stays active — tools and beautify coexist so the user
        // can draw on top of the beautified live preview.

        if tool != .none {
            canvasView?.clearMultiSelection()
        }
        if tool == .watermark, !didLoadWatermarkPreset, let canvasView {
            didLoadWatermarkPreset = true
            if canvasView.watermark == nil {
                canvasView.setWatermark(WatermarkAnnotation(
                    text: Defaults.lastWatermarkText,
                    opacity: CGFloat(Defaults.lastWatermarkOpacity)
                ))
            }
        }
        activeTool = tool
        canvasView?.activeTool = tool
        if tool == .mosaic {
            canvasView?.mosaicBrushWidth = currentLineWidth * EditorStyleDefaults.mosaicBrushWidthScale
        }
        normalizeShapeStrokeStyle(for: tool)
        pushCurrentStyleToCanvas()
        toolbars.forEach { $0.updateSelection(tool: tool) }
        updateEditorInteractionState()

        showSubToolbar(for: tool)

        // Restore focus to the overlay window after toolbar interaction so
        // keyboard input no longer falls through to the captured app.
        bringEditorToFront()
    }

    /// Selection in the canvas changed. When an annotation gets selected we
    /// switch to its matching tool and rebuild the sub-toolbar with the
    /// annotation's own values, so the user can adjust color / size /
    /// font-size of the selected mark without entering edit mode.
    private func handleAnnotationSelectionChanged(_ annotation: Annotation?) {
        guard let annotation else { return }
        guard let tool = tool(for: annotation), tool != .none else { return }

        seedCurrentValues(from: annotation)
        pushCurrentStyleToCanvas()

        if activeTool != tool {
            // selectTool rebuilds the sub-toolbar; the seeded values flow in.
            selectTool(tool)
        } else {
            // Same tool — rebuild the sub-toolbar to refresh displayed values.
            showSubToolbar(for: tool)
        }
    }

    private func pushCurrentStyleToCanvas() {
        canvasView?.currentColor = currentColor
        canvasView?.currentLineWidth = currentLineWidth
        canvasView?.currentNumberSize = currentNumberSize
        canvasView?.currentArrowStyle = currentArrowStyle
        canvasView?.currentMosaicBlockSize = currentMosaicBlockSize
        canvasView?.currentMosaicStyle = currentMosaicStyle
        canvasView?.currentMosaicBlurRadius = currentMosaicBlurRadius
        canvasView?.currentFontSize = currentFontSize
        canvasView?.currentFontName = currentFontName
        canvasView?.currentTextStroke = currentTextStroke
        canvasView?.currentTextCallout = currentTextCallout
        canvasView?.currentShapeFillMode = currentShapeFillMode
        canvasView?.currentShapeStrokeStyle = currentShapeStrokeStyle
        canvasView?.currentEmoji = currentEmoji
        canvasView?.currentMarkerColor = currentMarkerColor
        canvasView?.currentMarkerLineWidth = currentMarkerLineWidth
    }

    private func tool(for annotation: Annotation) -> EditTool? {
        switch annotation {
        case let text as TextAnnotation: return text.isPinnedLabel ? .label : .text
        case is RectAnnotation: return .rectangle
        case is EllipseAnnotation: return .ellipse
        case is ArrowAnnotation: return .arrow
        case is LineAnnotation: return .line
        case is PenAnnotation: return .pen
        case is MarkerAnnotation: return .marker
        case is SpotlightAnnotation: return .spotlight
        case is MosaicAnnotation: return .mosaic
        case is MagnifierAnnotation: return .magnifier
        case is NumberAnnotation: return .numbered
        case is EmojiAnnotation: return .emoji
        default: return nil
        }
    }

    /// Pull color / size / font-size off the annotation into the matching
    /// "current" slot so the next sub-toolbar rebuild reflects them and
    /// any new annotation created afterward inherits the same look.
    private func seedCurrentValues(from annotation: Annotation) {
        switch annotation {
        case let t as TextAnnotation:
            currentColor = t.isPinnedLabel ? t.labelAnchorColor : t.color
            currentFontSize = t.fontSize / TextAnnotation.editorFontScale
            currentFontName = t.fontName
            currentTextStroke = t.hasStroke
            currentTextCallout = t.hasCallout
        case let p as PenAnnotation:
            currentColor = p.color
            currentLineWidth = p.lineWidth
        case let m as MarkerAnnotation:
            currentMarkerColor = m.color
            currentMarkerLineWidth = m.lineWidth
        case let spotlight as SpotlightAnnotation:
            canvasView?.currentSpotlightShape = spotlight.shape
        case let mosaic as MosaicAnnotation:
            currentMosaicBlockSize = mosaic.blockSize
            currentMosaicStyle = mosaic.style
            currentMosaicBlurRadius = mosaic.blurRadius
        case let magnifier as MagnifierAnnotation:
            currentColor = magnifier.color
            currentLineWidth = magnifier.lineWidth
        case let r as RectAnnotation:
            currentColor = r.color
            currentLineWidth = r.lineWidth
            currentShapeFillMode = r.fillMode
            currentShapeStrokeStyle = r.strokeStyle
        case let e as EllipseAnnotation:
            currentColor = e.color
            currentLineWidth = e.lineWidth
            currentShapeFillMode = e.fillMode
            currentShapeStrokeStyle = e.strokeStyle == .rounded ? .standard : e.strokeStyle
        case let a as ArrowAnnotation:
            currentColor = a.color
            currentLineWidth = a.lineWidth
            currentArrowStyle = a.style
            canvasView?.currentColor = a.color
            canvasView?.currentLineWidth = a.lineWidth
            canvasView?.currentArrowStyle = a.style
        case let l as LineAnnotation:
            currentColor = l.color
            currentLineWidth = l.lineWidth
        case let n as NumberAnnotation:
            currentColor = n.color
            currentNumberSize = n.size
        case is EmojiAnnotation:
            currentEmoji = nil
            canvasView?.currentEmoji = nil
        default:
            break
        }
    }

    private func normalizeShapeStrokeStyle(for tool: EditTool) {
        guard tool == .ellipse, currentShapeStrokeStyle == .rounded else { return }
        currentShapeStrokeStyle = .standard
    }

    private func showSubToolbar(for tool: EditTool) {
        dismissEmojiPopover()
        subToolbarView?.removeFromSuperview()
        subToolbarView = nil
        toolbars.forEach { $0.setActive(false, for: .rotate) }

        switch tool {
        case .pen, .line, .arrow, .rectangle, .ellipse:
            showCompactAnnotationOptions(.stroke(width: currentLineWidth))
        case .magnifier:
            showColorSizeSubToolbar(
                sizes: EditorStyleDefaults.standardLineSizes,
                dynamicColor: pickedColorSwatch,
                currentSize: currentLineWidth,
                onSize: { [weak self] size in
                    self?.setCurrentDrawingLineWidth(size)
                }
            )
        case .marker:
            showColorSizeSubToolbar(
                sizes: EditorStyleDefaults.markerLineSizes,
                currentColor: currentMarkerColor,
                dynamicColor: pickedColorSwatch,
                currentSize: currentMarkerLineWidth,
                sizeMaxValue: CGFloat(Defaults.markerLineWidthMax),
                onColor: { [weak self] color in
                    self?.setCurrentMarkerColor(color)
                },
                onSize: { [weak self] size in
                    self?.setCurrentMarkerLineWidth(size)
                }
            )
        case .text:
            showCompactAnnotationOptions(.font(size: currentFontSize))
        case .label:
            showCompactAnnotationOptions(.label(size: currentFontSize))
        case .emoji:
            showEmojiSubToolbar()
        case .numbered:
            showColorSizeSubToolbar(
                sizes: [CGFloat(Defaults.numberSizeDefault)],
                dynamicColor: pickedColorSwatch,
                currentSize: currentNumberSize,
                sizeMinValue: CGFloat(Defaults.numberSizeMin),
                sizeMaxValue: CGFloat(Defaults.numberSizeMax),
                onSize: { [weak self] size in
                    self?.setCurrentNumberSize(size)
                }
            )
        case .spotlight:
            showSpotlightSubToolbar()
        case .watermark:
            showCompactAnnotationOptions(.watermark(
                canvasView?.watermark ?? WatermarkAnnotation(opacity: CGFloat(Defaults.lastWatermarkOpacity))
            ))
        case .mosaic:
            showMosaicSubToolbar()
        case .eraser:
            // The eraser has no sub-toolbar — drag over annotations to delete.
            break
        default:
            break
        }
    }

    private func showColorSizeSubToolbar(
        sizes: [CGFloat],
        currentColor: NSColor? = nil,
        dynamicColor: NSColor? = nil,
        currentSize: CGFloat,
        width: CGFloat? = nil,
        sizeMinValue: CGFloat = CGFloat(Defaults.editorLineWidthMin),
        sizeMaxValue: CGFloat = CGFloat(Defaults.editorLineWidthMax),
        onColor: ((NSColor) -> Void)? = nil,
        onSize: ((CGFloat) -> Void)? = nil,
        shapeFillMode: ShapeFillMode? = nil,
        onShapeFillMode: ((ShapeFillMode) -> Void)? = nil,
        shapeStrokeStyle: ShapeStrokeStyle? = nil,
        shapeStrokePreviewShape: ShapeStrokePreviewShape = .rectangle,
        onShapeStrokeStyle: ((ShapeStrokeStyle) -> Void)? = nil,
        arrowStyle: ArrowStyle? = nil,
        onArrowStyle: ((ArrowStyle) -> Void)? = nil
    ) {
        guard let hostSelectionView, let toolbarFrame = subToolbarAnchorFrame else { return }
        let offset: CGFloat = 0
        let resolvedWidth = width ?? ColorSizeSubToolbar.preferredWidth(
            sizes: sizes,
            dynamicColor: dynamicColor,
            showsShapeFillModes: shapeFillMode != nil,
            showsArrowStyles: arrowStyle != nil,
            showsShapeStrokeStyles: shapeStrokeStyle != nil,
            shapeStrokePreviewShape: shapeStrokePreviewShape
        )
        let subRect = subToolbarRect(
            width: resolvedWidth,
            height: 36,
            toolbarFrame: toolbarFrame,
            in: hostSelectionView.bounds,
            offset: offset
        )

        let resolvedColor = currentColor ?? self.currentColor
        let view = ColorSizeSubToolbar(
            frame: subRect,
            sizes: sizes,
            currentColor: resolvedColor,
            dynamicColor: dynamicColor,
            currentSize: currentSize,
            sizeMinValue: sizeMinValue,
            sizeMaxValue: sizeMaxValue,
            shapeFillMode: shapeFillMode,
            shapeStrokeStyle: shapeStrokeStyle,
            shapeStrokePreviewShape: shapeStrokePreviewShape,
            arrowStyle: arrowStyle
        )
        view.onColorChanged = { [weak self] color in
            if let onColor {
                onColor(color)
            } else {
                self?.setCurrentDrawingColor(color)
            }
            // Push the same color onto whatever annotation is currently
            // selected. With no selection this is a no-op, so the call is
            // safe to make from every tool's color path.
            self?.canvasView?.mutateSelectedAnnotationAtomic { $0.withColor(color) }
        }
        view.onSizeBegan = { [weak self] in
            self?.canvasView?.beginSelectionAdjustment()
        }
        view.onSizeChanged = { [weak self] size in
            onSize?(size)
            self?.canvasView?.mutateSelectedAnnotationLive { $0.withLineWidth(size) }
        }
        view.onSizeEnded = { [weak self] in
            self?.canvasView?.commitSelectionAdjustment()
        }
        view.onShapeFillModeChanged = onShapeFillMode
        view.onShapeStrokeStyleChanged = onShapeStrokeStyle
        view.onArrowStyleChanged = onArrowStyle
        styleFloatingHUD(view)
        hostSelectionView.addSubview(view)
        subToolbarView = view
    }

    private func showCompactAnnotationOptions(_ mode: CompactAnnotationOptions.Mode) {
        guard let hostSelectionView else { return }
        let view = CompactAnnotationOptions(mode: mode, color: currentColor)
        view.onWatermark = { [weak self] watermark in
            Defaults.lastWatermarkText = watermark.text
            Defaults.lastWatermarkOpacity = Double(watermark.opacity)
            self?.canvasView?.setWatermark(watermark)
        }
        view.onColor = { [weak self] color in
            let ink = EditorStyleDefaults.inkColor(forSwatch: color)
            self?.setCurrentDrawingColor(ink)
            self?.canvasView?.mutateSelectedAnnotationAtomic { $0.withColor(ink) }
        }
        view.onWidth = { [weak self] width in
            self?.setCurrentDrawingLineWidth(width)
            self?.canvasView?.mutateSelectedAnnotationAtomic { $0.withLineWidth(width) }
        }
        view.onFontSize = { [weak self] size in
            guard let self else { return }
            self.currentFontSize = size
            self.canvasView?.currentFontSize = size
            Defaults.lastTextFontSize = Double(size)
            self.canvasView?.mutateSelectedAnnotationAtomic {
                $0.withFontSize(size * TextAnnotation.editorFontScale)
            }
            self.bringEditorToFront()
        }
        hostSelectionView.addSubview(view)
        subToolbarView = view
        updateSubToolbarPosition()
    }

    private func showSpotlightSubToolbar() {
        guard let hostSelectionView, let toolbarFrame = subToolbarAnchorFrame, let canvasView else { return }
        let frame = subToolbarRect(
            width: SpotlightSubToolbar.preferredWidth,
            height: SpotlightSubToolbar.preferredHeight,
            toolbarFrame: toolbarFrame,
            in: hostSelectionView.bounds,
            offset: 0
        )
        let view = SpotlightSubToolbar(frame: frame, shape: canvasView.currentSpotlightShape, opacity: canvasView.spotlightOpacity)
        view.onShapeChanged = { [weak self, weak canvasView] shape in
            canvasView?.currentSpotlightShape = shape
            Defaults.lastSpotlightShape = shape
            canvasView?.mutateSelectedAnnotationAtomic { annotation in
                guard var spotlight = annotation as? SpotlightAnnotation else { return annotation }
                spotlight.shape = shape
                return spotlight
            }
            self?.bringEditorToFront()
        }
        view.onOpacityBegan = { [weak canvasView] in canvasView?.beginSpotlightOpacityAdjustment() }
        view.onOpacityChanged = { [weak canvasView] opacity in
            canvasView?.setSpotlightOpacity(opacity)
            Defaults.lastSpotlightOpacity = Double(opacity)
        }
        view.onOpacityEnded = { [weak self, weak canvasView] in
            canvasView?.commitSelectionAdjustment()
            self?.bringEditorToFront()
        }
        hostSelectionView.addSubview(view)
        subToolbarView = view
        updateSubToolbarPosition()
    }

    private func showMosaicSubToolbar() {
        guard let hostSelectionView, let canvasView else { return }
        let view = MosaicSubToolbar(
            style: currentMosaicStyle,
            blockSize: currentMosaicBlockSize,
            blurRadius: currentMosaicBlurRadius,
            usesBrush: canvasView.mosaicUsesBrush,
            brushWidth: canvasView.mosaicBrushWidth
        )
        view.onModeChanged = { [weak canvasView] usesBrush in
            canvasView?.mosaicUsesBrush = usesBrush
            Defaults.lastMosaicUsesBrush = usesBrush
        }
        view.onBrushWidthChanged = { [weak canvasView] width in
            canvasView?.mosaicBrushWidth = width
            Defaults.lastEditorLineWidth = Double(width / EditorStyleDefaults.mosaicBrushWidthScale)
        }
        view.onAdjustmentBegan = { [weak self] in
            self?.canvasView?.beginSelectionAdjustment()
        }
        view.onSettingsChanged = { [weak self] style, blockSize, blurRadius in
            guard let self else { return }
            self.currentMosaicStyle = style
            self.currentMosaicBlockSize = blockSize
            self.currentMosaicBlurRadius = blurRadius
            self.canvasView?.currentMosaicStyle = style
            self.canvasView?.currentMosaicBlockSize = blockSize
            self.canvasView?.currentMosaicBlurRadius = blurRadius
            Defaults.mosaicStyle = style
            Defaults.mosaicBlockSize = Double(blockSize)
            Defaults.mosaicBlurRadius = Double(blurRadius)
            self.canvasView?.mutateSelectedMosaicLive(
                style: style, blockSize: blockSize, blurRadius: blurRadius
            )
        }
        view.onAdjustmentEnded = { [weak self] in
            self?.canvasView?.commitSelectionAdjustment()
            self?.bringEditorToFront()
        }
        hostSelectionView.addSubview(view)
        subToolbarView = view
        updateSubToolbarPosition()
    }

    private func showEmojiSubToolbar() {
        guard let hostSelectionView, let toolbarFrame = subToolbarAnchorFrame else { return }
        let offset: CGFloat = 0
        let width = min(
            EmojiSubToolbar.preferredVisibleWidth,
            max(EmojiSubToolbar.minimumVisibleWidth, hostSelectionView.bounds.width - 16)
        )
        let subRect = subToolbarRect(
            width: width,
            height: 42,
            toolbarFrame: toolbarFrame,
            in: hostSelectionView.bounds,
            offset: offset
        )

        let view = EmojiSubToolbar(
            frame: subRect,
            emojis: Self.recentEmojiChoices(from: recentEmojis),
            selectedEmoji: currentEmoji
        )
        view.onEmojiSelected = { [weak self, weak view] emoji in
            self?.selectEmoji(emoji, subToolbar: view, promotesToRecent: false)
        }
        view.onMoreRequested = { [weak self, weak view] anchor in
            self?.showEmojiPicker(anchoredTo: anchor, subToolbar: view)
        }
        styleFloatingHUD(view)
        hostSelectionView.addSubview(view)
        subToolbarView = view
    }

    private func selectEmoji(_ emoji: String, subToolbar: EmojiSubToolbar?, promotesToRecent: Bool) {
        currentEmoji = emoji
        canvasView?.currentEmoji = emoji
        let visibleEmojis = Self.recentEmojiChoices(from: recentEmojis)
        if promotesToRecent, !visibleEmojis.contains(emoji) {
            promoteRecentEmoji(emoji)
            subToolbar?.emojis = Self.recentEmojiChoices(from: recentEmojis)
        }
        subToolbar?.selectedEmoji = emoji
        dismissEmojiPopover()
        bringEditorToFront()
    }

    private func showEmojiPicker(anchoredTo anchor: NSView, subToolbar: EmojiSubToolbar?) {
        dismissEmojiPopover()

        let picker = EmojiPickerView(
            frame: NSRect(origin: .zero, size: EmojiPickerView.preferredSize),
            emojis: Self.emojiPickerChoices,
            selectedEmoji: currentEmoji
        )
        picker.onEmojiSelected = { [weak self, weak subToolbar] emoji in
            self?.selectEmoji(emoji, subToolbar: subToolbar, promotesToRecent: true)
        }

        let viewController = NSViewController()
        viewController.view = picker

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = EmojiPickerView.preferredSize
        popover.contentViewController = viewController
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        emojiPopover = popover
    }

    private func dismissEmojiPopover() {
        emojiPopover?.performClose(nil)
        emojiPopover = nil
    }

    private func promoteRecentEmoji(_ emoji: String) {
        var next = [emoji]
        for existing in Self.recentEmojiChoices(from: recentEmojis) where existing != emoji {
            next.append(existing)
        }
        for fallback in Self.defaultRecentEmojiChoices where !next.contains(fallback) {
            next.append(fallback)
        }
        recentEmojis = Array(next.prefix(Self.recentEmojiLimit))
        Defaults.recentEmojis = recentEmojis
    }

    private func handleEmojiStamped() {
        currentEmoji = nil
        canvasView?.currentEmoji = nil
        (subToolbarView as? EmojiSubToolbar)?.selectedEmoji = nil
        dismissEmojiPopover()
        NSCursor.arrow.set()
    }

    private func updateSubToolbarPosition() {
        guard
            let hostSelectionView,
            let subToolbarView,
            let toolbarFrame = subToolbarAnchorFrame
        else { return }

        if let options = subToolbarView as? (NSView & PointedEditorOptions),
           let id = ToolbarItemID.allCases.first(where: { $0.editTool == activeTool }),
           let toolbar = toolbars.first(where: { $0.contains(id) }),
           let button = toolbar.frame(for: id) {
            let placement = EditorToolbarPlacement.optionsHorizontalPlacement(
                for: activeTool, buttonMidX: toolbar.convert(button, to: hostSelectionView).midX,
                toolbarFrame: toolbarFrame, width: options.frame.width
            )
            var frame = subToolbarRect(
                width: options.frame.width, height: options.frame.height,
                toolbarFrame: toolbarFrame, in: hostSelectionView.bounds,
                offset: [.label, .mosaic, .spotlight, .watermark].contains(activeTool) ? 2 : 0,
                anchorX: placement.centerX
            )
            let scale = hostSelectionView.window?.backingScaleFactor ?? screen.backingScaleFactor
            frame.origin.x = (frame.minX * scale).rounded() / scale
            options.frame = frame
            options.pointAt(x: placement.pointerX - frame.minX, pointsDown: frame.minY >= toolbarFrame.maxY)
            return
        }
        let offset: CGFloat = 0
        subToolbarView.frame = subToolbarRect(
            width: subToolbarView.frame.width,
            height: subToolbarView.frame.height,
            toolbarFrame: toolbarFrame,
            in: hostSelectionView.bounds,
            offset: offset
        )
    }

    /// Reposition the main toolbar, beautify gradient row, tool color/size
    /// row, and selection chrome overlay against the current `selectionViewRect`
    /// and beautify state. Called whenever the underlying geometry changes —
    /// beautify toggles, preset/padding changes, or the user resizes the
    /// selection.
    private func repositionFloatingChrome() {
        guard let hostSelectionView else { return }
        if let toolbarView {
            toolbarView.place(
                at: toolbarRect(in: hostSelectionView.bounds, size: toolbarView.preferredSize),
                in: hostSelectionView.bounds
            )
        }
        if let sideToolbarView {
            sideToolbarView.place(
                at: sideToolbarRect(in: hostSelectionView.bounds, size: sideToolbarView.preferredSize, avoiding: toolbarView?.frame),
                in: hostSelectionView.bounds
            )
        }
        updateSubToolbarPosition()
        textControls?.place(near: selectionViewRect, in: hostSelectionView)
        updateSelectionChromePresentation()
    }

    private func updateSelectionChromePresentation() {
        let isVisible = shouldShowSelectionChrome
        selectionChromeOverlay?.isHidden = !isVisible
        selectionChromeOverlay?.update(
            rect: selectionViewRect,
            active: isVisible,
            showsResizeHandles: activeTool == .none && textControls == nil
                && canvasView?.hasScreenshotTranslation != true && toolbarView?.isManuallyPlaced != true
        )
    }

    // MARK: - Image Rotation

    private func showRotationSubToolbar() {
        guard !isScrollCaptureBusy, !isCropping,
              let hostSelectionView, let toolbarFrame = subToolbarAnchorFrame else { return }
        if subToolbarView is RotationSubToolbar {
            showSubToolbar(for: activeTool)
            return
        }
        selectTool(.none)
        let view = RotationSubToolbar(frame: subToolbarRect(
            width: 92, height: 36, toolbarFrame: toolbarFrame,
            in: hostSelectionView.bounds, offset: 0
        ))
        view.onRotate = { [weak self] clockwise in self?.rotateImage(clockwise: clockwise) }
        styleFloatingHUD(view)
        subToolbarView = view
        hostSelectionView.addSubview(view)
        toolbars.forEach { $0.setActive(true, for: .rotate) }
    }

    private func rotateImage(clockwise: Bool) {
        guard !isScrollCaptureBusy, !isCropping, let canvasView else { return }
        canvasView.commitActiveTextEditing()
        // A screen selection becomes a fixed image at the first rotation.
        // Never recapture the desktop underneath the rotated document.
        if overrideBaseImage == nil, !canvasView.hasPreviewImage {
            guard let image = canvasView.resolveBaseImageForEditing() else { return }
            overrideBaseImage = image
            overrideBaseImageCropRect = NSRect(origin: .zero, size: image.size)
            croppedOverrideBaseImage = image
            canvasView.overrideBaseImage = image
        }
        canvasView.rotateImage(clockwise: clockwise)
    }

    private func layoutRotatedImage() {
        guard let canvasView, let hostSelectionView, let hostWindow = hostSelectionView.window else { return }
        let orientedSize = canvasView.imageRotation.orientedSize(canvasView.bounds.size)
        guard orientedSize.width > 0, orientedSize.height > 0 else { return }
        let visibleRect = NSRect(
            x: screen.visibleFrame.minX - screen.frame.minX,
            y: screen.visibleFrame.minY - screen.frame.minY,
            width: screen.visibleFrame.width, height: screen.visibleFrame.height
        )
        let scale = min(1, floor(visibleRect.width * 0.70) / orientedSize.width)
        canvasView.setPresentationScale(scale)
        let displaySize = canvasView.orientedDisplaySize
        let viewportSize = NSSize(
            width: displaySize.width,
            height: min(displaySize.height, max(1, visibleRect.height - 120))
        )
        let origin = NSPoint(
            x: max(visibleRect.minX, min(selectionViewRect.midX - viewportSize.width / 2, visibleRect.maxX - viewportSize.width)),
            y: max(visibleRect.minY, min(selectionViewRect.midY - viewportSize.height / 2, visibleRect.maxY - viewportSize.height))
        )
        selectionViewRect = NSRect(origin: origin, size: viewportSize)
        selectionRect = hostWindow.convertToScreen(hostSelectionView.convert(selectionViewRect, to: nil))
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        captureRect = CGRect(x: selectionRect.minX, y: primaryHeight - selectionRect.maxY,
                             width: selectionRect.width, height: selectionRect.height)
        hostSelectionView.updateSelectionRect(selectionViewRect)
        hostSelectionView.selectionLocked = true
        if let source = overrideBaseImage, let crop = overrideBaseImageCropRect {
            let rotation = canvasView.imageRotation
            let orientedCrop = crop.applying(rotation.transform(for: source.size))
            let fullSize = rotation.orientedSize(source.size)
            let sourceScale = displaySize.width / orientedCrop.width
            hostSelectionView.selectionAdjustmentBounds = NSRect(
                x: origin.x - orientedCrop.minX * sourceScale,
                y: origin.y - orientedCrop.minY * sourceScale,
                width: fullSize.width * sourceScale,
                height: fullSize.height * sourceScale
            ).intersection(visibleRect)
        }
        if let image = canvasView.resolveBaseImageForEditing() {
            hostSelectionView.selectionSizeLabelOverride = Self.sizeLabelText(
                for: canvasView.imageRotation.orientedSize(image.size)
            )
        }
        canvasContainerView?.canvasSizeDidChange()
        updateCanvasFrame()
        updateEditorInteractionState()
        updateCaptureActionAvailability()
        repositionFloatingChrome()
    }

    // MARK: - Scroll Capture

    func startManualScrollCapture() {
        startScrollCapture()
    }

    private func toggleScrollCapture() {
        // Scroll capture only makes sense for live screen content; in
        // image-edit mode or clicked-window captures there's nothing to scroll.
        guard isScrollCaptureAllowed else { return }
        guard !isScrollCaptureFinalizing else { return }
        if canvasView?.hasPreviewImage == true { return }
        if isScrollCapturing {
            stopScrollCapture()
        } else {
            startScrollCapture()
        }
    }

    private enum ScrollResultAction {
        case crop, edit, save, copy
    }

    private func startScrollCapture() {
        guard isScrollCaptureAllowed, !isScrollCaptureBusy, canvasView?.hasPreviewImage != true else { return }

        cancelScreenshotTranslation()
        isScrollCapturing = true
        activeTool = .none
        canvasView?.activeTool = .none
        toolbars.forEach { $0.updateSelection(tool: .none) }
        dismissEmojiPopover()
        subToolbarView?.removeFromSuperview()
        subToolbarView = nil
        toolbars.forEach { $0.setScrollCaptureActive(true) }
        hostSelectionView?.scrollCaptureActive = true
        updateEditorInteractionState()
        // The first SCK capture runs synchronously on the main thread inside
        // ScrollCapturer.init, blocking the run loop on a semaphore. Without
        // forcing the view to redraw + commit here, the window backing store
        // still shows the pre-scroll-capture chrome (green dashed border and
        // corner handles), which would appear baked into the first frame and
        // get carried into the stitched output.
        hostSelectionView?.display()
        CATransaction.flush()

        // Show the persistent hint inside the selection *before* the capturer
        // takes its first (synchronous) frame, then exclude its window from the
        // capture so it never bleeds into the stitched long screenshot.
        let hintWindow = ScrollCaptureHintWindow(text: Localizer.string("captureScrollRunning"))
        hintWindow.present(in: selectionRect)
        scrollCaptureHintWindow = hintWindow
        showScrollCaptureControl()

        let capturer = ScrollCapturer(
            rect: captureRect,
            screen: screen,
            // Exclude the entire selection overlay, not just the hint. Its
            // dimming cutout can leave antialiased pixels at capture edges,
            // which become horizontal bands when frame bottoms are stitched.
            // This also protects the final asynchronous capture after the
            // selection view has returned to its ordinary drawing state.
            excludingWindowNumbers: Self.scrollCaptureExcludedWindowNumbers(
                selectionWindow: hostSelectionView?.window,
                hintWindow: hintWindow,
                additionalWindows: [scrollAutoControlWindow, scrollCaptureControlWindow].compactMap { $0 }
            )
        )
        capturer.onPreviewUpdated = { [weak self] image in
            guard let self, self.isScrollCapturing else { return }
            self.scrollCaptureHintWindow?.orderOut(nil)
            self.updateScrollPreview(image)
        }
        if let image = capturer.initialImage { updateScrollPreview(image) }
        capturer.onScrollingTooFast = { [weak self] in
            guard let self, self.isScrollCapturing else { return }
            ToastWindow.show(message: L10n.wxScrollTooFast, on: self.screen, duration: 2.0)
        }
        scrollCapturer = capturer
        installScrollCaptureKeyMonitor()
        toolbars.forEach { $0.isHidden = true }
        // The overlay stays click-through so scroll input reaches the page
        // underneath. Automatic mode drops the user's input through
        // AutoScroller's event tap; manual mode intentionally lets it pass.
        hostSelectionView?.window?.ignoresMouseEvents = true
        NSApp.deactivate()
        startManualScrollCapture(capturer: capturer)
    }

    static func scrollCaptureExcludedWindowNumbers(
        selectionWindow: NSWindow?,
        hintWindow: NSWindow,
        additionalWindows: [NSWindow] = []
    ) -> [CGWindowID] {
        ([selectionWindow, hintWindow] + additionalWindows).compactMap { window in
            guard let window, window.windowNumber > 0 else { return nil }
            return CGWindowID(window.windowNumber)
        }
    }

    /// Runs constant-speed automatic scrolling over the capture region. The
    /// cursor is left unconstrained so the user can reach the stop button;
    /// the synthetic scroll events are aimed at the region by event location.
    private func toggleAutoScroll() {
        guard isScrollCapturing, let capturer = scrollCapturer else { return }
        if autoScroller != nil {
            resumeManualScroll(capturer)
            return
        }
        guard AutoScroller.isPermitted else {
            AutoScroller.requestPermission()
            ToastWindow.show(message: L10n.autoScrollPermissionNeeded, on: screen)
            return
        }
        stopManualScrollCapture()
        capturer.commitPendingManualFrame()
        scrollCaptureHintWindow?.orderOut(nil)
        startAutoScroll(capturer: capturer)
        scrollAutoControlWindow?.setAutoScrolling(true)
    }

    private func resumeManualScroll(_ capturer: ScrollCapturer) {
        autoScroller?.stop()
        autoScroller = nil
        scrollAutoControlWindow?.setAutoScrolling(false)
        startManualScrollCapture(capturer: capturer)
    }

    private func startAutoScroll(capturer: ScrollCapturer) {
        // Scroll ~15% of the capture height per step. Smaller steps give
        // ~85% inter-frame overlap, which keeps the Vision-based
        // translational image registration well inside its reliable range
        // even on pages with repetitive content or imperfectly-detected
        // sticky elements. Larger steps caused visible content skips in
        // testing.
        let stepPoints = max(60, min(180, selectionRect.height * 0.15))
        let center = CGPoint(x: captureRect.midX, y: captureRect.midY)

        let scroller = AutoScroller(
            centerPoint: center,
            blockingRect: captureRect,
            stepPixels: Int(stepPoints),
            onKeyPressed: { [weak self] in
                guard let self, self.isScrollCapturing else { return }
                self.stopScrollCapture()
            }
        )
        autoScroller = scroller
        scroller.start(
            captureStep: {
                switch capturer.captureSynchronously(expectedShiftPoints: stepPoints) {
                case .appended: return .progressed
                case .noNewContent: return .stalled
                case .atFrameLimit: return .finished
                }
            },
            onFinished: { [weak self, weak capturer] in
                guard let self, let capturer, self.isScrollCapturing else { return }
                self.resumeManualScroll(capturer)
            }
        )
    }

    /// Samples the selected region while the user scrolls manually. Duplicate
    /// frames are ignored by `ScrollCapturer`, so steady polling gives the user
    /// a forgiving capture window without adding a second stitching path.
    private func startManualScrollCapture(capturer: ScrollCapturer) {
        let timer = DispatchSource.makeTimerSource(
            queue: DispatchQueue(label: "feishushot.manual-scroll-capture", qos: .userInitiated)
        )
        manualScrollCaptureTimer = timer
        // Capture as fast as ScreenCaptureKit allows: a fast scroll must never move further between two frames than
        // the frames overlap. The capturer verifies every frame and skips duplicates.
        timer.schedule(deadline: .now() + 0.1, repeating: 0.06, leeway: .milliseconds(10))
        timer.setEventHandler { [weak capturer] in
            capturer?.captureManualSynchronously()
        }
        timer.resume()
    }

    private func stopManualScrollCapture() {
        manualScrollCaptureTimer?.setEventHandler {}
        manualScrollCaptureTimer?.cancel()
        manualScrollCaptureTimer = nil
    }

    private func stopScrollCapture(action: ScrollResultAction = .crop) {
        guard isScrollCapturing else { return }
        isScrollCapturing = false
        isScrollCaptureFinalizing = true
        autoScroller?.stop()
        autoScroller = nil
        stopManualScrollCapture()
        removeScrollCaptureKeyMonitor()
        let finishingCapturer = scrollCapturer
        finishingCapturer?.onPreviewUpdated = nil
        scrollCapturer = nil
        scrollCaptureControlWindow?.dismiss()
        scrollCaptureControlWindow = nil
        scrollAutoControlWindow?.dismiss()
        scrollAutoControlWindow = nil
        scrollPreviewWindow?.dismiss()
        scrollPreviewWindow = nil
        scrollCaptureHintWindow?.dismiss()
        scrollCaptureHintWindow = nil
        hostSelectionView?.window?.ignoresMouseEvents = false
        hostSelectionView?.scrollCaptureActive = false
        hostSelectionView?.needsDisplay = true
        toolbars.forEach { $0.setScrollCaptureActive(false) }
        updateEditorInteractionState()
        updateCaptureActionAvailability()

        guard let finishingCapturer else {
            finishScrollCapture(stitchedImage: nil, action: action)
            return
        }
        finishingCapturer.stopAndStitch { [weak self] stitchedImage in
            self?.finishScrollCapture(stitchedImage: stitchedImage, action: action)
        }
    }

    private func finishScrollCapture(stitchedImage: NSImage?, action: ScrollResultAction) {
        guard isScrollCaptureFinalizing else { return }
        isScrollCaptureFinalizing = false

        guard let stitchedImage else {
            toolbars.forEach { $0.isHidden = false }
            updateEditorInteractionState()
            updateCaptureActionAvailability()
            bringEditorToFront()
            return
        }

        switch action {
        case .crop:
            enterCropMode(with: stitchedImage)
        case .edit:
            finishCropFallback(with: stitchedImage)
        case .save:
            finishCropFallback(with: stitchedImage)
            save(image: stitchedImage)
        case .copy:
            completeWithImage(stitchedImage)
        }
    }

    // MARK: - Crop Mode

    /// Shows the stitched long screenshot scaled to fit, with a top/bottom
    /// crop overlay. The editor stays hidden underneath until confirmed.
    private func enterCropMode(with image: NSImage) {
        guard let hostSelectionView else {
            // Defensive: no host view means the editor was already torn down.
            finishCropFallback(with: image)
            return
        }

        isCropping = true
        activeTool = .none
        canvasView?.activeTool = .none
        toolbars.forEach { $0.updateSelection(tool: .none) }
        toolbars.forEach { $0.isHidden = true }
        selectionChromeOverlay?.isHidden = true

        let cropView = ScrollCropView(frame: hostSelectionView.bounds, image: image)
        cropView.autoresizingMask = [.width, .height]
        hostSelectionView.addSubview(cropView)
        scrollCropView = cropView

        showCropControl()
        bringEditorToFront()
        ToastWindow.show(message: L10n.cropLongScreenshotHint, on: screen)
    }

    /// Skips crop mode and drops the image straight into the editor — only
    /// used when there is no host view to host the crop overlay.
    private func finishCropFallback(with image: NSImage) {
        loadScrollCaptureImageIntoEditor(image)
        toolbars.forEach { $0.isHidden = false }
        bringEditorToFront()
    }

    private func copyScrollResult() {
        guard let cropView = scrollCropView, hostSelectionView?.window?.attachedSheet == nil else { return }
        completeWithImage(cropView.croppedImage())
    }

    private func editScrollResult() {
        guard let cropView = scrollCropView else { return }
        let image = cropView.croppedImage()
        exitCropMode()
        loadScrollCaptureImageIntoEditor(image)
    }

    private func saveScrollResult() {
        guard let cropView = scrollCropView, hostSelectionView?.window?.attachedSheet == nil else { return }
        save(image: cropView.croppedImage())
    }

    private func loadScrollCaptureImageIntoEditor(_ image: NSImage) {
        canvasView?.loadPreviewImage(image)
        hostSelectionView?.selectionSizeLabelOverride = Self.sizeLabelText(for: image.size)
        canvasContainerView?.canvasSizeDidChange()
        updateCanvasScrollAvailability()
        canvasScrollView?.scrollToTop()
        updateEditorInteractionState()
        updateCaptureActionAvailability()
    }

    private static func sizeLabelText(for size: NSSize) -> String? {
        guard size.width > 0, size.height > 0 else { return nil }
        return "\(Int(size.width.rounded())) x \(Int(size.height.rounded()))"
    }

    private func exitCropMode() {
        isCropping = false
        scrollCropView?.removeFromSuperview()
        scrollCropView = nil
        scrollCropControlWindow?.dismiss()
        scrollCropControlWindow = nil
        selectionChromeOverlay?.isHidden = false
        toolbars.forEach { $0.isHidden = false }
        bringEditorToFront()
    }

    private func showCropControl() {
        let controlWindow = ScrollCropControlWindow(
            onCopy: { [weak self] in self?.copyScrollResult() },
            onEdit: { [weak self] in self?.editScrollResult() },
            onSave: { [weak self] in self?.saveScrollResult() }
        )
        controlWindow.positionAtBottom(of: screen)
        scrollCropControlWindow = controlWindow
        controlWindow.orderFrontRegardless()
    }

    private func save() {
        guard !deferUntilWindowCaptureReady(.save) else { return }
        canvasView?.commitActiveTextEditing()
        guard let finalImage = currentCompositeImage() else { return }
        save(image: finalImage)
    }

    private func save(image finalImage: NSImage) {
        let targetScreen = screen
        let focusReturn = onRequestFocusReturn
        let quality = Defaults.screenshotSaveQuality
        let chooseDestination = Defaults.askSaveLocation

        tearDown()
        onComplete(nil)

        if chooseDestination {
            let suggestedName = FilenameTemplate.imageFileName(fileExtension: quality.fileExtension)
            Self.promptForScreenshotSaveLocation(suggestedName: suggestedName) { chosen in
                guard let chosen else {
                    focusReturn?()
                    return
                }
                Self.writeScreenshot(
                    finalImage, to: chosen, quality: quality, on: targetScreen, focusReturn: focusReturn
                )
            }
        } else {
            Self.writeScreenshot(
                finalImage, to: nil, quality: quality, on: targetScreen, focusReturn: focusReturn
            )
        }
    }

    /// Write to the chosen location or create a unique file in the configured directory.
    private static func writeScreenshot(
        _ finalImage: NSImage,
        to destinationOverride: URL?,
        quality: ScreenshotImageQuality,
        on targetScreen: NSScreen,
        focusReturn: (() -> Void)?
    ) {
        if quality.usesLossyCompression {
            ToastWindow.show(message: L10n.screenshotQualityCompressingSave, on: targetScreen, duration: 600)
        }

        ImageOutputEncoder.encodeAsync(image: finalImage, quality: quality) { result in
            if quality.usesLossyCompression {
                ToastWindow.dismiss()
            }

            var shouldReturnFocus = true
            switch result {
            case .failure:
                ToastWindow.show(message: L10n.screenshotCompressionFailed, on: targetScreen, duration: 3.0)
            case .success(let output):
                do {
                    let destination: URL
                    if let destinationOverride {
                        destination = destinationOverride
                        try FileManager.default.createDirectory(
                            at: destination.deletingLastPathComponent(),
                            withIntermediateDirectories: true
                        )
                    } else {
                        let filename = FilenameTemplate.imageFileName(fileExtension: output.fileExtension)
                        destination = try SaveDestination.uniqueFile(
                            in: Defaults.screenshotSaveDirectory,
                            fileName: filename
                        )
                    }
                    try output.data.write(to: destination, options: .atomic)
                    let directoryPath = SaveDestination.displayPath(destination.deletingLastPathComponent())
                    ToastWindow.show(message: L10n.screenshotSaved(to: directoryPath), on: targetScreen)
                    if Defaults.autoRevealSavedFiles {
                        NSWorkspace.shared.activateFileViewerSelecting([destination])
                        shouldReturnFocus = false
                    }
                } catch {
                    ToastWindow.show(
                        message: L10n.screenshotSaveFailed(error.localizedDescription),
                        on: targetScreen,
                        duration: 3.5
                    )
                }
            }

            if shouldReturnFocus {
                focusReturn?()
            }
        }
    }

    private static func promptForScreenshotSaveLocation(
        suggestedName: String,
        completion: @escaping (URL?) -> Void
    ) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.directoryURL = Defaults.screenshotSaveDirectory
        panel.nameFieldStringValue = suggestedName

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else {
                completion(nil)
                return
            }
            completion(url)
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.begin(completionHandler: finish)
    }

    private func showTranslationTargets() {
        if CaptureChoiceList.dismissCurrent() { return }
        Task { @MainActor [weak self] in
            let targets = await TranslationBridge.targets()
            guard let self, let host = self.hostSelectionView,
                  host.window?.isVisible == true,
                  let anchor = self.toolbarItemFrameInHost(for: .screenshotTranslate) else { return }
            var choices = targets.map { target in
                CaptureChoiceList.Choice(title: target.title,
                                         isChecked: target.isSupported && TranslationBridge.isSelected(target.identifier),
                                         isEnabled: target.isSupported) { [weak self] in
                    TranslationBridge.selectTarget(target.identifier)
                    self?.performTranslate(replaceExisting: true)
                }
            }
            if choices.isEmpty {
                choices = [CaptureChoiceList.Choice(title: L10n.wxTranslateUnsupported, isEnabled: false)]
            }
            self.toolbars.forEach { $0.setTranslationMenuOpen(true) }
            CaptureChoiceList.show(choices, anchoredTo: anchor.offsetBy(dx: 15, dy: 0),
                                   in: host, prefersAbove: true, width: 170,
                                   heading: Localizer.string("captureTranslationHeading")) { [weak self] in
                self?.toolbars.forEach { $0.setTranslationMenuOpen(false) }
            }
        }
    }

    private var translationTask: Task<Void, Never>?
    private var releaseTranslationProvider: (() -> Void)?
    private var translationRequest: UUID?

    private func performTranslate(replaceExisting: Bool = false) {
        Task { @MainActor [weak self] in self?.beginScreenshotTranslation(replaceExisting: replaceExisting) }
    }

    @MainActor
    private func beginScreenshotTranslation(replaceExisting: Bool) {
        guard !deferUntilWindowCaptureReady(.screenshotTranslate),
              !isScrollCaptureBusy, !isCropping, let canvas = canvasView,
              let image = canvas.resolveBaseImageForEditing(),
              let host = hostSelectionView else { return }
        if !replaceExisting && (translationTask != nil || canvas.hasScreenshotTranslation) {
            cancelScreenshotTranslation()
            canvas.setScreenshotTranslation(nil)
            updateTranslationButton()
            return
        }
        cancelScreenshotTranslation()
        guard let provider = TranslationBridge.makeProvider() else {
            ToastWindow.show(message: L10n.wxTranslateUnsupported, on: screen, duration: 3)
            return
        }
        dismissOCR()
        canvas.commitActiveTextEditing()
        selectTool(.none)
        let target = TranslationBridge.targetIdentifier
        let originalSelection = selectionViewRect
        let canvasSize = canvas.bounds.size
        let request = UUID()
        translationRequest = request
        releaseTranslationProvider = {
            provider.cancel()
            provider.hostView.removeFromSuperview()
        }
        provider.hostView.frame = NSRect(x: -2, y: -2, width: 1, height: 1)
        host.addSubview(provider.hostView)
        toolbars.forEach { $0.setActive(true, for: .screenshotTranslate) }

        translationTask = Task { @MainActor [weak self, weak canvas] in
            defer {
                if self?.translationRequest == request { self?.cancelScreenshotTranslation() }
            }
            let lines = await OCRService.recognizeLines(image: image).filter { $0.text.contains(where: \.isLetter) }
            guard !Task.isCancelled, let self, let canvas else { return }
            guard !lines.isEmpty else {
                ToastWindow.show(message: L10n.ocrNoText, on: self.screen)
                return
            }
            do {
                let translations = try await provider.translate(lines: lines.map(\.text), targetIdentifier: target)
                guard !Task.isCancelled, self.canvasView === canvas,
                      self.selectionViewRect == originalSelection, canvas.bounds.size == canvasSize else { return }
                canvas.setScreenshotTranslation(ScreenshotTranslationAnnotation(
                    image: image, canvasSize: canvasSize, source: lines, translations: translations
                ))
            } catch is CancellationError {
                return
            } catch {
                ToastWindow.show(message: L10n.wxTranslateFailed, on: self.screen, duration: 4)
            }
        }
    }

    private func cancelScreenshotTranslation() {
        translationRequest = nil
        translationTask?.cancel()
        translationTask = nil
        releaseTranslationProvider?()
        releaseTranslationProvider = nil
        updateTranslationButton()
    }

    private func updateTranslationButton() {
        let active = translationRequest != nil || canvasView?.hasScreenshotTranslation == true
        toolbars.forEach { $0.setActive(active, for: .screenshotTranslate) }
        updateSelectionChromePresentation()
    }

    private var sharePickerAnchor: NSWindow?

    /// Hands the finished screenshot to the system share sheet. The capture overlay sits above every other window, so
    /// the editor is closed first and the sheet is shown from a small normal-level window at the old selection.
    private func share() {
        guard !deferUntilWindowCaptureReady(.share) else { return }
        canvasView?.commitActiveTextEditing()
        guard let finalImage = currentCompositeImage() else { return }
        let anchorRect = selectionRect
        tearDown()
        onComplete(nil)

        let anchor = NSWindow(
            contentRect: NSRect(x: anchorRect.midX, y: anchorRect.midY, width: 2, height: 2),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        anchor.isReleasedWhenClosed = false
        anchor.backgroundColor = .clear
        anchor.isOpaque = false
        anchor.hasShadow = false
        anchor.level = .floating
        anchor.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Self.sharePickerAnchor = anchor
        let picker = NSSharingServicePicker(items: [finalImage])
        let delegate = SharePickerDelegate { [weak anchor] in
            anchor?.close()
            Self.sharePickerAnchor = nil
        }
        Self.sharePickerDelegate = delegate
        picker.delegate = delegate
        if let view = anchor.contentView {
            picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        }
    }

    private static var sharePickerAnchor: NSWindow?
    private static var sharePickerDelegate: SharePickerDelegate?

    func shouldPassToolbarContextClick(_ event: NSEvent) -> Bool {
        guard let window = event.window else { return false }
        return toolbars.contains { toolbar in
            toolbar.window === window && !toolbar.isHidden
                && toolbar.bounds.contains(toolbar.convert(event.locationInWindow, from: nil))
        }
    }

    private func showMoreMenu() {
        canvasView?.commitActiveTextEditing()
        popUpToolbarMenu(additionalToolsMenu(), anchoredTo: .more)
    }

    private func additionalToolsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in ToolbarLayout.moreMenuItems where !toolbars.contains(where: { $0.frame(for: item) != nil }) {
            let entry = ClosureMenuItem(title: item.localizedTitle) { [weak self] in
                DispatchQueue.main.async { _ = self?.performToolbarItem(item, togglesSelectedTool: true) }
            }
            entry.image = ToolbarIcons.image(for: item) ?? item.iconImage(pointSize: 14)
            if item == .redo { entry.isEnabled = canvasView?.canRedo == true }
            if item == .scrollCapture {
                entry.isEnabled = isScrollCaptureAllowed && !isScrollCaptureBusy && canvasView?.hasPreviewImage != true
            }
            menu.addItem(entry)
        }
        return menu
    }

    private func updateQRCodeAvailability() {
        qrDetectionGeneration += 1
        let generation = qrDetectionGeneration
        qrPayloads = []
        toolbars.forEach { $0.setEnabled(false, for: .qrCode) }
        guard !isScrollCaptureBusy,
              let baseImage = effectiveOverrideBaseImage ?? windowBaseImage ?? preSnapshot.flatMap({
                  ScreenCapturer.crop(from: $0, captureRect: captureRect, screen: screen)
              }),
              let image = baseImage.cgImagePreservingBacking() else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.12) { [weak self] in
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            var seen = Set<String>()
            let payloads = (request.results ?? []).compactMap(\.payloadStringValue).filter { seen.insert($0).inserted }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.qrDetectionGeneration == generation else { return }
                self.qrPayloads = payloads
                self.toolbars.forEach { $0.setEnabled(!payloads.isEmpty, for: .qrCode) }
            }
        }
    }

    private func showQRCodeResults() {
        guard !qrPayloads.isEmpty else { return }
        let menu = NSMenu()
        for payload in qrPayloads {
            menu.addItem(ClosureMenuItem(title: payload) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(payload, forType: .string)
            })
        }
        popUpToolbarMenu(menu, anchoredTo: .qrCode)
    }

    private(set) var textControls: CaptureTextControls?

    private func performOCR() {
        guard !deferUntilWindowCaptureReady(.ocr), let hostSelectionView else { return }
        canvasView?.commitActiveTextEditing()
        let image = orientedBaseImageForOutput() ?? currentCompositeImage()
        selectTool(.none)
        dismissOCR()
        let result = CaptureTextControls()
        textControls = result
        result.onDismiss = { [weak self] in self?.dismissOCR() }
        result.onLayoutChanged = { [weak self, weak result] in
            guard let self, let result, let host = self.hostSelectionView else { return }
            result.place(near: self.selectionViewRect, in: host)
        }
        toolbars.forEach { $0.isHidden = true }
        updateEditorInteractionState()
        hostSelectionView.addSubview(result, positioned: .above, relativeTo: nil)
        result.place(near: selectionViewRect, in: hostSelectionView)
        result.recognize(image)
    }

    private func dismissOCR() {
        guard let result = textControls else { return }
        if result.ownsFirstResponder(in: result.window) {
            result.window?.makeFirstResponder(hostSelectionView)
        }
        result.removeFromSuperview()
        textControls = nil
        toolbars.forEach { $0.isHidden = false }
        updateEditorInteractionState()
    }

    private func pin() {
        guard !deferUntilWindowCaptureReady(.pin) else { return }
        canvasView?.commitActiveTextEditing()
        guard let finalImage = currentCompositeImage() else { return }

        PinLauncher.pin(image: finalImage, at: selectionRect.origin)

        tearDown()
        onComplete(nil) // Don't copy to clipboard for pin
    }

    private func close() {
        tearDown()
        onComplete(nil)
        requestFocusReturn()
    }

    private var settingsArmedUntil: Date?

    /// The settings window cannot sit above the capture overlay, so opening it ends the capture. With annotations on
    /// the canvas the first click only warns.
    private func openSettings() {
        if hasEditsAtRisk {
            guard let until = settingsArmedUntil, until > Date() else {
                settingsArmedUntil = Date().addingTimeInterval(2.5)
                ToastWindow.show(message: L10n.wxConfirmDiscard, on: screen, duration: 2.0)
                return
            }
        }
        tearDown()
        onComplete(nil)
        SettingsWindowController.shared.showAsSettings()
    }

    private func toolUsesPickedColorSwatch(_ tool: EditTool) -> Bool {
        switch tool {
        case .rectangle, .ellipse, .line, .arrow, .pen, .marker, .numbered, .text:
            return true
        default:
            return false
        }
    }

    private func setShapeFillMode(_ mode: ShapeFillMode) {
        currentShapeFillMode = mode
        canvasView?.currentShapeFillMode = mode
        canvasView?.mutateSelectedAnnotationAtomic { $0.withShapeFillMode(mode) }
    }

    private func setShapeStrokeStyle(_ style: ShapeStrokeStyle) {
        currentShapeStrokeStyle = style
        canvasView?.currentShapeStrokeStyle = style
        canvasView?.mutateSelectedAnnotationAtomic { $0.withShapeStrokeStyle(style) }
    }

    private func setCurrentDrawingColor(_ color: NSColor) {
        currentColor = color
        canvasView?.currentColor = color
        if let hex = Self.hex(from: color) {
            Defaults.lastEditorColorHex = hex
        }
    }

    private func setCurrentDrawingLineWidth(_ size: CGFloat) {
        currentLineWidth = size
        canvasView?.currentLineWidth = size
        Defaults.lastEditorLineWidth = Double(size)
    }

    private func setCurrentNumberSize(_ size: CGFloat) {
        let clamped = min(max(size, CGFloat(Defaults.numberSizeMin)), CGFloat(Defaults.numberSizeMax))
        currentNumberSize = clamped
        canvasView?.currentNumberSize = clamped
        Defaults.lastNumberSize = Double(clamped)
    }

    private func setCurrentMarkerColor(_ color: NSColor) {
        currentMarkerColor = color
        canvasView?.currentMarkerColor = color
        if let hex = Self.hex(from: color) {
            Defaults.lastMarkerColorHex = hex
        }
    }

    private func setCurrentMarkerLineWidth(_ size: CGFloat) {
        let clamped = min(max(size, CGFloat(Defaults.editorLineWidthMin)), CGFloat(Defaults.markerLineWidthMax))
        currentMarkerLineWidth = clamped
        canvasView?.currentMarkerLineWidth = clamped
        Defaults.lastMarkerLineWidth = Double(clamped)
    }

    private func setArrowStyle(_ style: ArrowStyle) {
        currentArrowStyle = style
        canvasView?.currentArrowStyle = style
        canvasView?.mutateSelectedAnnotationAtomic { annotation in
            guard let arrow = annotation as? ArrowAnnotation else { return annotation }
            return arrow.withStyle(style)
        }
    }

    private static func color(fromHex hex: String?) -> NSColor? {
        guard var trimmed = hex?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else {
            return nil
        }
        if trimmed.hasPrefix("#") { trimmed.removeFirst() }
        guard trimmed.count == 6, let value = UInt32(trimmed, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    private static func hex(from color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) else {
            return nil
        }
        let r = Int(round(max(0, min(1, rgb.redComponent)) * 255))
        let g = Int(round(max(0, min(1, rgb.greenComponent)) * 255))
        let b = Int(round(max(0, min(1, rgb.blueComponent)) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private func showInsertImageMenu() {
        canvasView?.commitActiveTextEditing()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(ClosureMenuItem(title: L10n.insertImageFromClipboard) { [weak self] in
            self?.insertImageFromClipboard()
        })
        menu.addItem(ClosureMenuItem(title: L10n.insertImageFromFile) { [weak self] in
            self?.insertImageFromFile()
        })
        popUpToolbarMenu(menu, anchoredTo: .insertImage)
    }

    private func insertImageFromClipboard() {
        guard let image = ClipboardImageSource.currentImage() else {
            ToastWindow.show(message: L10n.insertImageNoClipboardImage, on: screen)
            bringEditorToFront()
            return
        }
        insertImage(image)
    }

    private func insertImageFromFile() {
        canvasView?.commitActiveTextEditing()
        let panel = NSOpenPanel()
        panel.title = L10n.insertImageChooseFile
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self, panel] response in
            guard
                response == .OK,
                let url = panel.url,
                let image = Self.loadImageForInsertion(from: url)
            else {
                self?.bringEditorToFront()
                return
            }
            self?.insertImage(image)
        }

        if let hostWindow = hostSelectionView?.window {
            panel.beginSheetModal(for: hostWindow, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    private func insertImage(_ image: NSImage) {
        selectTool(.none)
        _ = canvasView?.insertImage(image)
        bringEditorToFront()
    }

    private func popUpToolbarMenu(_ menu: NSMenu, anchoredTo itemID: ToolbarItemID) {
        guard let hostSelectionView else { return }
        let anchor = toolbarItemFrameInHost(for: itemID) ?? toolbarItemFrameInHost(for: .more) ?? NSRect(
            x: hostSelectionView.bounds.midX,
            y: hostSelectionView.bounds.midY,
            width: 1,
            height: 1
        )
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: anchor.minX, y: anchor.maxY + 4),
            in: hostSelectionView
        )
        bringEditorToFront()
    }

    private func toolbarItemFrameInHost(for itemID: ToolbarItemID) -> NSRect? {
        guard let hostSelectionView else { return nil }
        for toolbar in toolbars {
            if let frame = toolbar.frame(for: itemID) {
                return toolbar.convert(frame, to: hostSelectionView)
            }
        }
        return nil
    }

    private static func loadImageForInsertion(from url: URL) -> NSImage? {
        if let data = try? Data(contentsOf: url),
           let rep = NSBitmapImageRep(data: data) {
            let pixelSize = NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
            guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }
            rep.size = pixelSize
            let image = NSImage(size: pixelSize)
            image.addRepresentation(rep)
            return image
        }
        return NSImage(contentsOf: url)
    }

    private static let recentEmojiLimit = 10

    private static let defaultRecentEmojiChoices = [
        "⭐️", "❤️", "👍", "👎", "🚀",
        "😀", "😂", "😍", "🔥", "✅",
    ]

    private static let emojiPickerChoices = [
        "😀", "😄", "😂", "🤣", "😍", "🤔", "😎", "🤯", "😱",
        "😤", "🥳", "🤡", "💩", "👻", "🤖", "👽", "😈",
        "🙈", "🙉", "🙊", "💪", "👏", "🙌", "🤝", "🫡",
        "⭐️", "❤️", "👍", "👎", "🚀", "✅", "❌", "⚠️", "❓",
        "🔥", "✨", "🎉", "💡", "📌", "🚩", "☝️",
    ]

    private static func recentEmojiChoices(from stored: [String]) -> [String] {
        var result: [String] = []
        for emoji in stored + defaultRecentEmojiChoices {
            guard !emoji.isEmpty, !result.contains(emoji) else { continue }
            result.append(emoji)
            if result.count == recentEmojiLimit { break }
        }
        return result
    }

    func confirmFromKeyboard() {
        guard !isWaitingForWindowCaptureOutput else { return }
        if isScrollCaptureFinalizing {
            return
        }
        if isScrollCapturing {
            stopScrollCapture()
            return
        }
        if isCropping {
            copyScrollResult()
            return
        }
        confirm()
    }

    @discardableResult
    func pinFromKeyboard() -> Bool {
        guard !isWaitingForWindowCaptureOutput else { return true }
        guard !isScrollCaptureBusy, !isCropping else { return false }
        pin()
        return true
    }

    /// Called by the overlay's local mouse monitor before AppKit dispatches a
    /// left click. This lets the editor preserve the selection's established
    /// double-click-to-copy gesture even while the annotation canvas owns the
    /// event.
    func handleCanvasConfirmDoubleClick(_ event: NSEvent) -> Bool {
        guard let canvasView, let hostSelectionView else { return false }

        guard !isScrollCaptureBusy,
              !isCropping,
              hostSelectionView.selectionLocked,
              hostSelectionView.selectionInteractionEnabled,
              event.window === hostSelectionView.window
        else {
            canvasView.discardPotentialConfirmDoubleClick()
            return false
        }

        let canvasPoint = canvasView.convert(event.locationInWindow, from: nil)
        guard canvasView.visibleRect.contains(canvasPoint) else {
            canvasView.discardPotentialConfirmDoubleClick()
            return false
        }

        if event.clickCount >= 2 {
            return canvasView.handlePotentialConfirmDoubleClick(
                clickCount: event.clickCount,
                at: canvasPoint
            )
        }

        guard event.clickCount == 1 else {
            canvasView.discardPotentialConfirmDoubleClick()
            return false
        }

        let hostPoint = hostSelectionView.convert(event.locationInWindow, from: nil)
        let hitView = hostSelectionView.hitTest(hostPoint)
        let isEditorSurface = hitView === hostSelectionView
            || hitView === canvasView
            || hitView?.isDescendant(of: canvasView) == true
        guard isEditorSurface else {
            canvasView.discardPotentialConfirmDoubleClick()
            return false
        }

        return canvasView.handlePotentialConfirmDoubleClick(
            clickCount: event.clickCount,
            at: canvasPoint
        )
    }

    /// Save-to-file shortcut entry point — mirrors `confirmFromKeyboard`'s phased
    /// behavior so the hotkey works regardless of which stage the editor is in.
    func saveFromKeyboard() {
        guard !isWaitingForWindowCaptureOutput else { return }
        if isScrollCaptureFinalizing {
            return
        }
        if isScrollCapturing {
            stopScrollCapture()
            return
        }
        if isCropping {
            saveScrollResult()
            return
        }
        save()
    }

    func confirmCropFromKeyboard(for event: NSEvent) -> Bool {
        guard isCropping, hostSelectionView?.window?.attachedSheet == nil else { return false }
        let blockedModifiers: NSEvent.ModifierFlags = [.command, .control, .option]
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.intersection(blockedModifiers).isEmpty else { return false }

        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            copyScrollResult()
            return true
        default:
            return false
        }
    }

    func undoFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        return canvasView?.undoFromKeyboard(for: event) ?? false
    }

    func redoFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        return canvasView?.redoFromKeyboard(for: event) ?? false
    }

    func handleAnnotationClipboardShortcutFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        return canvasView?.handleAnnotationClipboardShortcutFromKeyboard(for: event) ?? false
    }

    func nudgeSelectedAnnotationFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        return canvasView?.nudgeSelectedAnnotationFromKeyboard(for: event) ?? false
    }

    func deleteSelectedAnnotationFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        return canvasView?.deleteSelectedAnnotationFromKeyboard(for: event) ?? false
    }

    func handleEditorShortcutFromKeyboard(for event: NSEvent) -> Bool {
        guard !isScrollCaptureBusy, !isCropping else { return false }
        guard let shortcut = EditorShortcutRegistry.action(matching: event) else { return false }

        switch shortcut {
        case .select:
            selectTool(.none)
        case .shapeFill:
            return toggleShapeFillFromKeyboard()
        case .toolbar(let item):
            return performToolbarItem(item, togglesSelectedTool: false)
        }
        return true
    }

    private func toggleShapeFillFromKeyboard() -> Bool {
        guard activeTool == .rectangle || activeTool == .ellipse else { return false }
        let nextMode: ShapeFillMode
        switch currentShapeFillMode {
        case .none:
            nextMode = .opaque
        case .opaque:
            nextMode = .translucent
        case .translucent:
            nextMode = .none
        }
        setShapeFillMode(nextMode)
        showSubToolbar(for: activeTool)
        return true
    }

    private func confirm() {
        guard !deferUntilWindowCaptureReady(.confirm) else { return }
        canvasView?.commitActiveTextEditing()
        completeWithImage(currentCompositeImage())
    }

    private func completeWithImage(_ image: NSImage?) {
        tearDown()
        onComplete(image)
        requestFocusReturn()
    }

    private func requestFocusReturn() {
        onRequestFocusReturn?()
    }

    func tearDown() {
        dismissOCR()
        cancelScreenshotTranslation()
        detachWindowCapturePreparation()
        pendingWindowCaptureAction = nil
        if let alert = windowCaptureWaitAlert {
            windowCaptureWaitAlert = nil
            alert.window.sheetParent?.endSheet(alert.window, returnCode: .cancel)
        }
        isScrollCapturing = false
        isScrollCaptureFinalizing = false
        autoScroller?.stop()
        autoScroller = nil
        stopManualScrollCapture()
        removeScrollCaptureKeyMonitor()
        scrollCapturer = nil
        isCropping = false
        scrollCropView?.removeFromSuperview()
        scrollCropView = nil
        scrollCropControlWindow?.dismiss()
        scrollCropControlWindow = nil
        scrollCaptureControlWindow?.dismiss()
        scrollCaptureControlWindow = nil
        scrollAutoControlWindow?.dismiss()
        scrollAutoControlWindow = nil
        scrollPreviewWindow?.dismiss()
        scrollPreviewWindow = nil
        scrollCaptureHintWindow?.dismiss()
        scrollCaptureHintWindow = nil
        hostSelectionView?.window?.ignoresMouseEvents = false
        canvasScrollView?.removeFromSuperview()
        canvasScrollView = nil
        canvasView?.discardPotentialConfirmDoubleClick()
        canvasView = nil
        selectionChromeOverlay?.removeFromSuperview()
        selectionChromeOverlay = nil
        hostSelectionView?.hasEditorSelectionChrome = false
        hostSelectionView?.annotationToolActive = false
        hostSelectionView?.selectionInteractionEnabled = true
        hostSelectionView?.scrollCaptureActive = false
        toolbars.forEach { $0.isHidden = false; $0.removeFromSuperview() }
        toolbarView = nil
        sideToolbarView = nil
        dismissEmojiPopover()
        subToolbarView?.removeFromSuperview()
        subToolbarView = nil
    }

    private func bringEditorToFront() {
        guard let hostWindow = hostSelectionView?.window else { return }
        if keepsHostWindowAcrossSpaces {
            hostWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            hostWindow.collectionBehavior = []
        }
        NSApp.activate(ignoringOtherApps: true)
        hostWindow.makeKeyAndOrderFront(nil)
        if activeTool == .none, canvasView?.hasPreviewImage != true {
            hostWindow.makeFirstResponder(hostSelectionView)
        } else {
            hostWindow.makeFirstResponder(canvasView)
        }
    }

    func restorableState() -> RestorableState? {
        guard let canvasView else { return nil }
        return RestorableState(
            canvasState: canvasView.restorableState(),
            overrideBaseImageCropRect: overrideBaseImageCropRect,
            overrideBaseImage: overrideBaseImage,
            selectionRect: selectionRect,
            selectionViewRect: selectionViewRect,
            captureRect: captureRect,
            selectionAdjustmentBounds: hostSelectionView?.selectionAdjustmentBounds,
            windowCapturePreparation: windowCapturePreparation
        )
    }

    func restoreState(_ state: RestorableState) {
        overrideBaseImage = state.overrideBaseImage
        overrideBaseImageCropRect = state.overrideBaseImageCropRect
        croppedOverrideBaseImage = state.overrideBaseImage
        canvasView?.overrideBaseImage = state.overrideBaseImage
        selectionRect = state.selectionRect
        selectionViewRect = state.selectionViewRect
        captureRect = state.captureRect
        hostSelectionView?.updateSelectionRect(selectionViewRect)
        hostSelectionView?.selectionAdjustmentBounds = state.selectionAdjustmentBounds
        if let overrideBaseImage,
           let cropRect = state.overrideBaseImageCropRect {
            overrideBaseImageCropRect = cropRect
            croppedOverrideBaseImage = FixedImageCropRenderer.crop(
                overrideBaseImage,
                to: cropRect
            ) ?? overrideBaseImage
            canvasView?.overrideBaseImage = effectiveOverrideBaseImage
            let canvasSize = canvasContentSize(for: selectionViewRect.size)
            canvasView?.updateViewportSize(canvasSize)
            canvasContainerView?.canvasSizeDidChange()
        }
        canvasView?.restoreState(state.canvasState)
        canvasView?.captureRect = captureRect
        if let image = canvasView?.resolveBaseImageForEditing(), let rotation = canvasView?.imageRotation {
            hostSelectionView?.selectionSizeLabelOverride = Self.sizeLabelText(for: rotation.orientedSize(image.size))
        }
        canvasContainerView?.canvasSizeDidChange()
        updateCanvasFrame()
        repositionFloatingChrome()
        updateCanvasScrollAvailability()
        updateEditorInteractionState()
        updateHistoryButtons(canUndo: canvasView?.canUndo == true, canRedo: canvasView?.canRedo == true)
        attachWindowCapturePreparation(state.windowCapturePreparation)
    }

    private func currentCompositeImage() -> NSImage? {
        var fallbackBaseImage: NSImage?
        if canvasView?.hasPreviewImage == true {
            fallbackBaseImage = nil
        } else if let effectiveOverrideBaseImage {
            fallbackBaseImage = effectiveOverrideBaseImage
        } else if isWindowCapture, let windowBaseImage {
            fallbackBaseImage = windowBaseImage
        } else if let snapshot = preSnapshot {
            fallbackBaseImage = ScreenCapturer.crop(from: snapshot, captureRect: captureRect, screen: screen)
        } else {
            fallbackBaseImage = ScreenCapturer.capture(rect: captureRect, screen: screen)
        }

        if canvasView?.hasPreviewImage != true {
            fallbackBaseImage = windowShapedBaseImage(from: fallbackBaseImage)
        }

        let annotationClipMask = isWindowCapture && canvasView?.hasPreviewImage != true
            ? fallbackBaseImage
            : nil

        guard let composite = canvasView?.compositeImage(
            fallbackBaseImage: fallbackBaseImage,
            annotationClipMask: annotationClipMask
        ) else { return nil }

        // Window captures get rounded corners — and, when enabled, a
        // macOS-style drop shadow — mimicking the system's native window
        // screenshots. Skipped while beautify is active (beautify supplies its
        // own card styling) and for scroll-capture stitched results.
        guard isWindowCapture, canvasView?.hasPreviewImage != true else {
            return isLiveScreenCapture ? composite.convertedToSRGB() : composite
        }

        let rounded = windowBaseImage == nil ? WindowEffects.roundedCorners(composite) : composite
        guard Defaults.windowShadowEnabled else { return rounded }
        return WindowEffects.withShadow(rounded, size: CGFloat(Defaults.windowShadowSize))
    }

    private func orientedBaseImageForOutput() -> NSImage? {
        guard let canvasView, let image = canvasView.resolveBaseImageForEditing() else { return nil }
        return canvasView.imageRotation.render(image)
    }

    private var isCanvasTallerThanViewport: Bool {
        guard let scrollView = canvasScrollView, let documentView = scrollView.documentView else {
            return false
        }
        return documentView.frame.height > scrollView.contentView.bounds.height + 0.5
    }

    private func updateCanvasScrollAvailability() {
        guard let scrollView = canvasScrollView, let documentView = scrollView.documentView else {
            return
        }
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = documentView.frame.height > scrollView.contentView.bounds.height + 0.5
    }

    private func resetCanvasScrollPosition() {
        guard let scrollView = canvasScrollView else { return }
        updateCanvasScrollAvailability()
        if isCanvasTallerThanViewport {
            scrollView.scrollToTop()
        } else {
            scrollView.contentView.setBoundsOrigin(.zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private func updateCanvasFrame() {
        guard let canvasView, let canvasScrollView else { return }
        canvasScrollView.frame = selectionViewRect
        updateCanvasScrollAvailability()
        resetCanvasScrollPosition()
        canvasContainerView?.needsDisplay = true
        canvasView.needsDisplay = true
    }

    private func outerVisualRect(in bounds: NSRect) -> NSRect {
        _ = bounds
        return selectionViewRect
    }

    private func windowShapedBaseImage(from image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        guard isWindowCapture, canvasView?.hasPreviewImage != true else { return image }
        return windowBaseImage ?? WindowEffects.roundedCorners(image)
    }

    /// While scroll capture runs FeishuShot is deactivated, so a local key monitor
    /// would not fire. In automatic mode the event tap in `AutoScroller` is
    /// the primary path; this global monitor also covers manual mode.
    private func installScrollCaptureKeyMonitor() {
        removeScrollCaptureKeyMonitor()
        scrollCaptureKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            guard let self, self.isScrollCapturing else { return }
            self.stopScrollCapture()
        }
    }

    private func removeScrollCaptureKeyMonitor() {
        if let scrollCaptureKeyMonitor {
            NSEvent.removeMonitor(scrollCaptureKeyMonitor)
            self.scrollCaptureKeyMonitor = nil
        }
    }

    private func updateScrollPreview(_ image: NSImage) {
        guard isScrollCapturing else { return }
        if scrollPreviewWindow == nil {
            scrollPreviewWindow = ScrollPreviewWindow()
        }
        scrollPreviewWindow?.updatePreview(image, anchorRect: selectionRect, screenFrame: screen.visibleFrame)
    }

    private func showScrollCaptureControl() {
        let visible = screen.visibleFrame
        let size = NSSize(width: 166, height: 40)
        let y = selectionRect.minY - size.height - 16
        let frame = NSRect(
            x: max(visible.minX + 6, min(selectionRect.maxX - size.width - 2, visible.maxX - size.width - 6)),
            y: max(visible.minY + 6, y),
            width: size.width, height: size.height
        )
        let control = ScrollCaptureControlWindow(frame: frame, actions: [
            ("edit", Localizer.string("captureOCREdit"), { [weak self] in self?.stopScrollCapture(action: .edit) }),
            ("download", L10n.tipSave, { [weak self] in self?.stopScrollCapture(action: .save) }),
            ("closeWithColor", L10n.tipCancel, { [weak self] in self?.close() }),
            ("doneWithColor", L10n.tipConfirm, { [weak self] in self?.stopScrollCapture(action: .copy) }),
        ])
        scrollCaptureControlWindow = control
        control.orderFrontRegardless()
        let automatic = ScrollCaptureControlWindow(
            center: CGPoint(x: selectionRect.midX, y: selectionRect.minY + 28)
        ) { [weak self] in self?.toggleAutoScroll() }
        scrollAutoControlWindow = automatic
        automatic.orderFrontRegardless()
    }

    private func updateEditorInteractionState() {
        let hasPreview = canvasView?.hasPreviewImage == true
        let hasFixedImage = overrideBaseImage != nil
        let isBlocked = isScrollCaptureBusy || isCropping
        // Empty live selections belong to the crop frame until a drawing
        // tool is active. The canvas still handles existing marks itself.
        let canvasOwnsViewport = activeTool != .none || hasPreview || hasFixedImage
        hostSelectionView?.annotationToolActive = canvasOwnsViewport
        hostSelectionView?.selectionInteractionEnabled = !(isBlocked || hasPreview || textControls != nil
            || toolbarView?.isManuallyPlaced == true)
        canvasScrollView?.isInteractionEnabled = canvasOwnsViewport
        updateSelectionChromePresentation()
        hostSelectionView?.needsDisplay = true
    }

    private func toolbarRect(in bounds: NSRect, size: NSSize) -> NSRect {
        EditorToolbarPlacement.primaryToolbarRect(
            referenceRect: outerVisualRect(in: bounds),
            in: bounds,
            size: size,
            topSafeInset: screen.safeAreaInsets.top,
            bottomGap: 14
        )
    }

    /// Frame for the vertical side toolbar. Prefers the right of the
    /// selection, flips to the left when there's no room, and aligns its
    /// bottom edge with the selection.
    ///
    /// `avoiding` is the primary toolbar's frame, when it exists. The two
    /// bars are positioned independently against their own preferred
    /// anchors, so for a small selection near a screen edge the side
    /// toolbar can dip into the horizontal bar's row. When that happens we
    /// slide the side toolbar clear of the primary toolbar's band.
    private func sideToolbarRect(
        in bounds: NSRect,
        size: NSSize,
        avoiding primaryFrame: NSRect? = nil
    ) -> NSRect {
        EditorToolbarPlacement.sideToolbarRect(
            referenceRect: outerVisualRect(in: bounds),
            in: bounds,
            size: size,
            avoiding: primaryFrame
        )
    }

    private func subToolbarRect(
        width: CGFloat,
        height: CGFloat,
        toolbarFrame: NSRect,
        in bounds: NSRect,
        offset: CGFloat = 0,
        anchorX: CGFloat? = nil
    ) -> NSRect {
        let margin: CGFloat = 8
        let x = clampedX((anchorX ?? toolbarFrame.midX) - width / 2, width: width, in: bounds, margin: margin)
        let gap: CGFloat = anchorX == nil ? 4 : 5
        let belowToolbar = toolbarFrame.minY - height - gap - offset
        let aboveToolbar = toolbarFrame.maxY + gap + offset
        let maximumY = bounds.maxY - height - margin
        let prefersAbove = anchorX != nil && toolbarView?.isManuallyPlaced != true
            && toolbarFrame.minY >= outerVisualRect(in: bounds).maxY
        let proposedY = (prefersAbove && aboveToolbar <= maximumY) || belowToolbar < margin
            ? aboveToolbar : belowToolbar
        let y = max(margin, min(maximumY, proposedY))

        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func clampedX(_ proposedX: CGFloat, width: CGFloat, in bounds: NSRect, margin: CGFloat) -> CGFloat {
        max(margin, min(bounds.maxX - width - margin, proposedX))
    }

    private func styleFloatingHUD(
        _ view: NSView, opacity: Float = 0.25, radius: CGFloat = 10, shadowOffsetY: CGFloat = -2
    ) {
        view.wantsLayer = true
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = opacity
        view.layer?.shadowRadius = radius
        view.layer?.shadowOffset = CGSize(width: 0, height: shadowOffsetY)
    }
}

// MARK: - Main Toolbar View

/// Accent for selected controls and handles: Feishu's primary blue.
let accentGreen = feishuBlue

private final class SharePickerDelegate: NSObject, NSSharingServicePickerDelegate {
    private let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        // Picked services open their own windows; the anchor is no longer needed. Dismissing without a choice too.
        DispatchQueue.main.async { [onFinish] in onFinish() }
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: nil, keyEquivalent: keyEquivalent)
        target = self
        action = #selector(run)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func run() {
        handler()
    }
}

final class EditorScrollView: NSScrollView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func scrollWheel(with event: NSEvent) {
        // Screen-backed annotations must stay aligned with the frozen desktop.
        // Only a taller, self-contained image (such as a scroll capture) pans.
        guard let canvas = editorCanvasView,
              canvas.hasPreviewImage || canvas.overrideBaseImage != nil,
              let documentView,
              documentView.frame.height > contentView.bounds.height + 0.5 else { return }
        super.scrollWheel(with: event)
    }

    weak var editorCanvasView: EditCanvasView?
    /// When `true`, every viewport click is captured (drawing tools, long
    /// screenshot preview, beautify chrome). When `false` the scroll view
    /// only forwards clicks that the canvas itself claimed, so empty
    /// viewport clicks fall through to the SelectionView underneath where
    /// its resize handles live.
    var isInteractionEnabled = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        if isInteractionEnabled {
            return result
        }
        guard let canvas = editorCanvasView, let hit = result else { return nil }
        if hit === canvas || hit.isDescendant(of: canvas) {
            return hit
        }
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func scrollToTop() {
        guard let documentView else { return }
        let topOffset = max(0, documentView.frame.height - contentView.bounds.height)
        contentView.scroll(to: NSPoint(x: 0, y: topOffset))
        reflectScrolledClipView(contentView)
    }
}

/// A row (horizontal) or column (vertical) of editor buttons built from a
/// `[ToolbarItemID]`. Both the primary toolbar and the side toolbar are
/// instances of this class — only `orientation` and the item list differ.
class ToolbarView: NSView {
    enum Orientation { case horizontal, vertical }

    /// Button run geometry. `preferredSize` derives the capsule size from
    /// these so the dark background always wraps the buttons exactly.
    static let buttonSize: CGFloat = 28
    /// Feishu's toolbar icons are authored on a 20-unit canvas and shown at 20pt.
    static let iconSize: CGFloat = 20
    static let symbolPointSize: CGFloat = 15
    static let buttonSpacing: CGFloat = 12
    /// Inset along the main axis at both ends of the run.
    static let endPadding: CGFloat = 11
    static let trailingPadding: CGFloat = 27
    static let crossPadding: CGFloat = 6

    let orientation: Orientation
    private let items: [ToolbarItemID]

    private func buttonLength(for id: ToolbarItemID) -> CGFloat {
        orientation == .horizontal && id == .moveToolbar ? 18 : Self.buttonSize
    }

    private func gap(after id: ToolbarItemID) -> CGFloat {
        switch id {
        case .moveToolbar: return orientation == .horizontal ? (hasTranslationSplit ? 12 : 7) : 8
        case .screenshotTranslate where hasTranslationSplit: return Self.buttonSpacing + 14
        case .label, .scrollCapture: return Self.buttonSpacing + (items.contains(.scrollCapture) ? 14 : 0)
        case .watermark where !items.contains(.scrollCapture): return Self.buttonSpacing + 13
        default: return Self.buttonSpacing
        }
    }

    private var hasTranslationSplit: Bool {
        orientation == .horizontal && items.contains(.screenshotTranslate)
    }

    /// Main-axis start offset of every button, including the extra room for separators.
    private var offsets: [CGFloat] {
        var result: [CGFloat] = []
        var along = Self.endPadding
        for id in items {
            result.append(along)
            along += buttonLength(for: id) + gap(after: id)
        }
        return result
    }

    /// Size that fits the current items in the current orientation.
    var preferredSize: NSSize {
        let gripInset: CGFloat = orientation == .horizontal && items.dropLast().contains(.moveToolbar) ? 1 : 0
        let run = items.reduce(0) { $0 + buttonLength(for: $1) }
            + items.dropLast().reduce(0) { $0 + gap(after: $1) }
            + Self.endPadding + (hasTranslationSplit ? 13 : Self.trailingPadding) + gripInset
        let thickness = Self.buttonSize + Self.crossPadding * 2
        switch orientation {
        case .horizontal: return NSSize(width: max(run, thickness), height: thickness)
        case .vertical:   return NSSize(width: thickness, height: max(run, thickness))
        }
    }

    var onItemTriggered: ((ToolbarItemID) -> Void)?
    var onTranslationMenuRequested: (() -> Void)?
    var makeContextMenu: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        makeContextMenu?() ?? super.menu(for: event)
    }
    var onDragBegan: (() -> Void)?
    var onMoved: (() -> Void)?
    private var dragStartOrigin: NSPoint?
    private var manuallyPlacedOrigin: NSPoint?

    var isManuallyPlaced: Bool { manuallyPlacedOrigin != nil }

    func place(at automaticFrame: NSRect, in bounds: NSRect) {
        guard let manuallyPlacedOrigin else {
            frame = automaticFrame
            return
        }
        frame = EditorToolbarPlacement.draggedToolbarRect(
            NSRect(origin: manuallyPlacedOrigin, size: automaticFrame.size), in: bounds
        )
    }

    /// Button views keyed by item for selection, enablement, and positioning.
    private var buttons: [ToolbarItemID: NSView] = [:]
    private weak var translationDropdown: ToolButton?
    init(items: [ToolbarItemID], orientation: Orientation) {
        self.items = items
        self.orientation = orientation
        super.init(frame: NSRect(origin: .zero, size: .zero))
        setFrameSize(preferredSize)
        setupButtons()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateSelection(tool: EditTool) {
        for (id, view) in buttons {
            guard id.kind == .toggleTool, let btn = view as? ToolButton else { continue }
            btn.isSelected = (id.editTool == tool)
        }
    }

    /// Sets the active highlight on a stateful button (scroll capture,
    /// beautify). No-op if this toolbar doesn't hold the item.
    func setActive(_ active: Bool, for id: ToolbarItemID) {
        (buttons[id] as? ToolButton)?.isSelected = active
    }

    /// Enables/disables a button and dims it when disabled.
    func setEnabled(_ enabled: Bool, for id: ToolbarItemID) {
        guard let btn = buttons[id] as? ToolButton else { return }
        btn.isEnabled = enabled
        btn.alphaValue = enabled || btn.disabledIconColor != nil ? 1 : 0.35
    }

    /// `true` if this toolbar holds the given item.
    func contains(_ id: ToolbarItemID) -> Bool { buttons[id] != nil }

    /// Frame of an item's button in this toolbar's coordinate space.
    func frame(for id: ToolbarItemID) -> NSRect? { buttons[id]?.frame }

    // Convenience wrappers so callers don't repeat the id literals.
    func setScrollCaptureActive(_ active: Bool) { setActive(active, for: .scrollCapture) }
    func setScrollCaptureEnabled(_ enabled: Bool) { setEnabled(enabled, for: .scrollCapture) }
    func setUndoEnabled(_ enabled: Bool) { setEnabled(enabled, for: .undo) }
    func setRedoEnabled(_ enabled: Bool) { setEnabled(enabled, for: .redo) }
    var scrollCaptureButtonFrame: NSRect? { frame(for: .scrollCapture) }

    func setTranslationMenuOpen(_ open: Bool) {
        translationDropdown?.flipsIconVertically = open
        translationDropdown?.isSelected = open
        translationDropdown?.hoverTip = open ? nil : Localizer.string("captureTranslationTargets")
        if open { ToolTipWindow.hide() }
    }

    private func setupButtons() {
        let size = Self.buttonSize
        let offsets = self.offsets
        for (index, id) in items.enumerated() {
            let along = offsets[index]
            let frame: NSRect
            switch orientation {
            case .horizontal:
                frame = NSRect(x: along, y: Self.crossPadding, width: buttonLength(for: id), height: size)
            case .vertical:
                // AppKit y grows upward, so the first item sits at the top.
                let y = bounds.height - size - along
                frame = NSRect(x: Self.crossPadding, y: y, width: size, height: size)
            }
            let view = makeButton(for: id, index: index, frame: frame)
            buttons[id] = view
            addSubview(view)
            if id == .screenshotTranslate, orientation == .horizontal {
                let dropdown = ToolButton(
                    frame: NSRect(x: frame.maxX - 3, y: frame.minY + 2, width: 14, height: 24),
                    symbolName: "", normalColor: id.normalColor, selectedColor: id.normalColor,
                    iconImage: FeishuVectorIcon.toolbarImage("iconDownBoldScreenshotOutlined", size: 9)
                )
                let title = Localizer.string("captureTranslationTargets")
                dropdown.hoverTip = title
                dropdown.setAccessibilityLabel(title)
                dropdown.setAccessibilityIdentifier("feishushot.toolbar.translationTargets")
                dropdown.target = self
                dropdown.action = #selector(translationTargetsTapped)
                dropdown.selectionBackgroundColor = NSColor.black.withAlphaComponent(0.08)
                translationDropdown = dropdown
                addSubview(dropdown)
            }
        }
    }

    @objc private func translationTargetsTapped() { onTranslationMenuRequested?() }

    private func makeButton(for id: ToolbarItemID, index: Int, frame: NSRect) -> NSView {
        if id.kind == .dragHandle {
            let handle = ToolbarDragHandle(frame: frame.offsetBy(dx: hasTranslationSplit ? 1 : 0, dy: 0))
            handle.hoverTip = id.tooltip
            handle.onDragStart = { [weak self] in
                guard let self else { return }
                self.dragStartOrigin = self.frame.origin
                self.onDragBegan?()
            }
            handle.onDrag = { [weak self] delta in
                guard let self, let start = self.dragStartOrigin, let superview = self.superview else { return }
                let next = NSRect(origin: start, size: self.frame.size).offsetBy(dx: delta.width, dy: delta.height)
                self.frame = EditorToolbarPlacement.draggedToolbarRect(next, in: superview.bounds)
                self.manuallyPlacedOrigin = self.frame.origin
                self.onMoved?()
            }
            handle.onDragEnd = { [weak self] in self?.dragStartOrigin = nil }
            return handle
        }

        let btn = ToolButton(
            frame: frame,
            symbolName: id.symbolName,
            normalColor: id.normalColor,
            selectedColor: id.selectedColor,
            symbolPointSize: Self.symbolPointSize,
            iconImage: id.iconImage(pointSize: Self.symbolPointSize)
        )
        if id == .undo || id == .qrCode {
            btn.disabledIconColor = NSColor(srgbRed: 187 / 255, green: 191 / 255, blue: 196 / 255, alpha: 1)
        }
        btn.selectionBackgroundColor = NSColor(srgbRed: 219 / 255, green: 226 / 255, blue: 253 / 255, alpha: 1)
        btn.selectionHoverBackgroundColor = NSColor(srgbRed: 222 / 255, green: 226 / 255, blue: 239 / 255, alpha: 1)
        btn.hoverTip = id.kind == .toggleTool ? id.localizedTitle : id.tooltip
        btn.setAccessibilityLabel(id.tooltip)
        btn.setAccessibilityIdentifier("feishushot.toolbar.\(id.rawValue)")
        btn.target = self
        btn.action = #selector(buttonTapped(_:))
        btn.tag = index
        return btn
    }

    override func draw(_ dirtyRect: NSRect) {
        // Fixed light bar, like Feishu's (BgFloat with an 8pt radius), regardless of the system appearance.
        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        NSColor.white.setFill()
        path.fill()
        guard orientation == .horizontal, items.contains(.scrollCapture) else { return }
        NSColor(white: 0.88, alpha: 1).setFill()
        for id: ToolbarItemID in [.label, .scrollCapture] {
            guard let button = buttons[id] else { continue }
            NSRect(x: button.frame.maxX + 12.5, y: bounds.midY - 8, width: 1, height: 16).fill()
        }
    }

    @objc private func buttonTapped(_ sender: ToolButton) {
        guard sender.tag >= 0, sender.tag < items.count else { return }
        let id = items[sender.tag]
        guard id != .moveToolbar else { return }
        onItemTriggered?(id)
    }
}

// MARK: - Tool Button

class ToolButton: NSButton {
    var flipsIconVertically = false { didSet { needsDisplay = true } }
    var showsSelectionFill = true
    var selectionBackgroundColor: NSColor?
    var selectionHoverBackgroundColor: NSColor?
    var disabledIconColor: NSColor?
    var isSelected = false {
        didSet { needsDisplay = true }
    }

    /// Text shown by the dark hover tooltip. nil = no tip.
    var hoverTip: String?

    private let normalColor: NSColor
    private let selectedColor: NSColor
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    init(frame: NSRect, symbolName: String, normalColor: NSColor, selectedColor: NSColor, symbolPointSize: CGFloat = 14, iconImage: NSImage? = nil) {
        self.normalColor = normalColor
        self.selectedColor = selectedColor
        super.init(frame: frame)

        bezelStyle = .regularSquare
        isBordered = false
        setButtonType(.momentaryPushIn)

        if let iconImage {
            image = iconImage
        } else if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
            // Keep the text tool's Aa glyph independent of the system language.
            let localizedImage = symbolName == "textformat" ? img.withLocale(Locale(identifier: "en")) : img
            image = localizedImage.withSymbolConfiguration(config)
        }

        contentTintColor = normalColor
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        guard let tip = hoverTip, let window else { return }
        let frameInWindow = convert(bounds, to: nil)
        let frameOnScreen = window.convertToScreen(frameInWindow)
        ToolTipWindow.show(text: tip, anchor: frameOnScreen)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        ToolTipWindow.hide()
    }

    override func mouseDown(with event: NSEvent) {
        ToolTipWindow.hide()
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            isHovered = false
            ToolTipWindow.hide()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected && showsSelectionFill {
            contentTintColor = selectedColor
            let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
            let fill = (isHovered ? selectionHoverBackgroundColor : nil) ?? selectionBackgroundColor
            (fill ?? selectedColor.withAlphaComponent(0.12)).setFill()
            bgPath.fill()
        } else {
            contentTintColor = normalColor
            if isHovered && isEnabled {
                let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
                NSColor(srgbRed: 31 / 255, green: 35 / 255, blue: 41 / 255, alpha: 0.08).setFill()
                bgPath.fill()
            }
        }
        // NSButtonCell lays out SF Symbols using their text alignment rect,
        // which excludes some ascenders/descenders. Its rendering can clip
        // those parts on a different backing scale. Draw the full symbol in
        // points and let NSImage rasterize for the current graphics context.
        guard let image else { return }
        let enabledColor = isSelected ? selectedColor : normalColor
        let color = isEnabled ? enabledColor : disabledIconColor ?? enabledColor
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            color.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        let imageRect = NSRect(
            x: bounds.midX - image.size.width / 2,
            y: bounds.midY - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        )
        NSGraphicsContext.saveGraphicsState()
        if flipsIconVertically, let context = NSGraphicsContext.current?.cgContext {
            context.translateBy(x: 0, y: bounds.midY * 2)
            context.scaleBy(x: 1, y: -1)
        }
        tinted.draw(in: imageRect, from: .zero, operation: .sourceOver,
                    fraction: !isEnabled && disabledIconColor == nil ? 0.5 : (isHighlighted ? 0.65 : 1),
                    respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - Toolbar Drag Handle

final class ToolbarDragHandle: NSView {
    var onDragStart: (() -> Void)?
    var onDrag: ((CGSize) -> Void)?
    var onDragEnd: (() -> Void)?
    var hoverTip: String?

    private var pressStartLocation: NSPoint?
    private var dragOrigin: NSPoint?
    private var isPressed: Bool = false {
        didSet { needsDisplay = true }
    }
    private var hoverTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: NSCursor.openHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard let tip = hoverTip, let window else { return }
        let frameInWindow = convert(bounds, to: nil)
        let frameOnScreen = window.convertToScreen(frameInWindow)
        ToolTipWindow.show(text: tip, anchor: frameOnScreen)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        ToolTipWindow.hide()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ToolTipWindow.hide() }
    }

    override func mouseDown(with event: NSEvent) {
        ToolTipWindow.hide()
        pressStartLocation = event.locationInWindow
        isPressed = true
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        let point = event.locationInWindow
        if let dragOrigin {
            onDrag?(CGSize(width: point.x - dragOrigin.x, height: point.y - dragOrigin.y))
        } else if let pressed = pressStartLocation, point != pressed {
            dragOrigin = point
            onDragStart?()
        }
    }

    override func mouseUp(with event: NSEvent) {
        pressStartLocation = nil
        if dragOrigin != nil { onDragEnd?() }
        dragOrigin = nil
        isPressed = false
        NSCursor.openHand.set()
    }

    override func draw(_ dirtyRect: NSRect) {
        if isPressed {
            let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6)
            AdaptiveChrome.selectedFill.setFill()
            bg.fill()
        }

        // Feishu's six-dot grip (kScreenshotOptionBarDragIcon, 16pt), in its secondary icon grey.
        let tint = FeishuVectorIcon.image(
            "screenshotOptionBarDrag",
            color: NSColor(srgbRed: 143 / 255, green: 149 / 255, blue: 158 / 255, alpha: 1)
        )

        let drawRect = NSRect(
            x: bounds.midX - tint.size.width / 2,
            y: bounds.midY - tint.size.height / 2,
            width: tint.size.width,
            height: tint.size.height
        )
        tint.draw(in: drawRect)
    }
}

/// Persistent "press any key to finish" hint shown centered near the top of
/// the selection during auto-scroll. It is its own window so it can be
/// excluded from the ScreenCaptureKit capture — otherwise it would be baked
/// into every stitched frame of the long screenshot.
private final class ScrollCaptureHintWindow: NSPanel {
    private let label = NSTextField(labelWithString: "")
    private let horizontalPadding: CGFloat = 16
    private let verticalPadding: CGFloat = 11
    init(text: String) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver + 3
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.backgroundColor = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.17, alpha: 1).cgColor

        label.stringValue = text
        label.font = NSFont.systemFont(ofSize: 20, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        container.addSubview(label)
        contentView = container
    }

    /// Size to the text and center the hint over the selection.
    func present(in selectionRect: NSRect) {
        label.sizeToFit()
        let textSize = label.frame.size
        let width = textSize.width + horizontalPadding * 2
        let height = textSize.height + verticalPadding * 2

        contentView?.frame = NSRect(x: 0, y: 0, width: width, height: height)
        label.setFrameOrigin(NSPoint(x: horizontalPadding, y: verticalPadding))

        let origin = NSPoint(
            x: selectionRect.midX - width / 2,
            y: selectionRect.midY - height / 2
        )
        setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
        orderFrontRegardless()
    }

    func dismiss() {
        orderOut(nil)
        contentView = nil
    }
}

private final class ScrollCaptureControlWindow: NSPanel {
    private let actions: [() -> Void]
    private var autoButton: NSButton?

    init(frame: NSRect, actions: [(icon: String, title: String, run: () -> Void)]) {
        self.actions = actions.map(\.run)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configureSurface(radius: 8)
        for (index, action) in actions.enumerated() {
            let color: NSColor
            switch action.icon {
            case "closeWithColor": color = toolbarDangerRed
            case "doneWithColor": color = toolbarConfirmGreen
            default: color = NSColor(white: 0.15, alpha: 1)
            }
            let button = ToolButton(
                frame: NSRect(x: 14 + 36 * index, y: 6, width: 28, height: 28),
                symbolName: "", normalColor: color,
                selectedColor: feishuBlue, iconImage: FeishuVectorIcon.toolbarImage(action.icon, size: 20)
            )
            button.setAccessibilityLabel(action.title)
            button.hoverTip = action.title
            button.tag = index
            button.target = self
            button.action = #selector(performAction(_:))
            contentView?.addSubview(button)
        }
    }

    init(center: CGPoint, onToggle: @escaping () -> Void) {
        actions = [onToggle]
        let width: CGFloat = Localizer.string("captureScrollStopAuto").count <= 5 ? 100 : 160
        let frame = NSRect(x: center.x - width / 2, y: center.y - 16, width: width, height: 32)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configureSurface(radius: 6)
        hasShadow = false
        contentView?.layer?.borderWidth = 1
        contentView?.layer?.borderColor = NSColor(srgbRed: 0.81, green: 0.82, blue: 0.83, alpha: 1).cgColor
        let label = CenteredScrollActionButton(title: "", target: self, action: #selector(performAction(_:)))
        label.frame = contentView?.bounds ?? .zero
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.isBordered = false
        label.imagePosition = .imageLeading
        label.tag = 0
        contentView?.addSubview(label)
        autoButton = label
        setAutoScrolling(false)
    }

    private func configureSurface(radius: CGFloat) {
        level = .screenSaver + 4
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView?.appearance = NSAppearance(named: .aqua)
        contentView?.wantsLayer = true
        contentView?.layer?.cornerRadius = radius
        contentView?.layer?.backgroundColor = NSColor.white.cgColor
    }

    func setAutoScrolling(_ active: Bool) {
        autoButton?.title = active ? Localizer.string("captureScrollStopAuto") : L10n.scrollCaptureAutoScroll
        autoButton?.image = FeishuVectorIcon.image(active ? "stopAutoScroll" : "startAutoScroll", size: 14, color: toolbarIconGray)
        autoButton?.needsDisplay = true
    }

    @objc private func performAction(_ button: NSButton) {
        guard actions.indices.contains(button.tag) else { return }
        actions[button.tag]()
    }

    func dismiss() {
        orderOut(nil)
        contentView = nil
    }
}

private final class CenteredScrollActionButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let ink = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.17, alpha: 1)
        let text = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 14), .foregroundColor: ink,
        ])
        let span = 14 + 6 + text.size().width
        let x = floor(bounds.midX - span / 2)
        image?.draw(in: NSRect(x: x, y: bounds.midY - 7, width: 14, height: 14))
        text.draw(at: NSPoint(x: x + 20, y: floor(bounds.midY - text.size().height / 2)))
    }
}

private final class RotationSubToolbar: NSView {
    var onRotate: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for clockwise in [false, true] {
            let button = ToolButton(
                frame: NSRect(x: clockwise ? 54 : 10, y: 4, width: 28, height: 28),
                symbolName: clockwise ? "rotate.right" : "rotate.left",
                normalColor: .labelColor, selectedColor: accentGreen
            )
            button.hoverTip = clockwise ? L10n.tipRotateRight : L10n.tipRotateLeft
            button.setAccessibilityLabel(button.hoverTip)
            button.target = self
            button.action = clockwise ? #selector(rotateRight) : #selector(rotateLeft)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8)
        AdaptiveChrome.toolbarBackground.setFill()
        path.fill()
    }

    @objc private func rotateLeft() { onRotate?(false) }
    @objc private func rotateRight() { onRotate?(true) }
}

// MARK: - Crop Mode Control Window

/// Floating result controls shown while previewing and cropping the long screenshot.
private final class ScrollCropControlWindow: NSPanel {
    private static let windowSize = NSSize(width: 128, height: 44)

    init(onCopy: @escaping () -> Void, onEdit: @escaping () -> Void, onSave: @escaping () -> Void) {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver + 4
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        contentView = ScrollCropControlView(
            frame: NSRect(origin: .zero, size: Self.windowSize),
            onCopy: onCopy,
            onEdit: onEdit,
            onSave: onSave
        )
    }

    func positionAtBottom(of screen: NSScreen) {
        let size = frame.size
        let visible = screen.visibleFrame
        setFrameOrigin(NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + 36
        ))
    }

    func dismiss() {
        orderOut(nil)
        contentView = nil
    }
}

private final class ScrollCropControlView: NSView {
    init(frame: NSRect, onCopy: @escaping () -> Void, onEdit: @escaping () -> Void, onSave: @escaping () -> Void) {
        super.init(frame: frame)

        let actions = [
            (symbol: "square.and.pencil", label: Localizer.string("historyPanelShortcutEditImage"), color: NSColor.labelColor, perform: onEdit),
            (symbol: "arrow.down.to.line", label: L10n.tipSave, color: NSColor.labelColor, perform: onSave),
            (symbol: "checkmark", label: L10n.clipboardShortcutHeader, color: toolbarConfirmGreen, perform: onCopy),
        ]
        for (index, action) in actions.enumerated() {
            let button = ToolButton(
                frame: NSRect(x: 10 + CGFloat(index) * 36, y: 6, width: 36, height: 32),
                symbolName: action.symbol,
                normalColor: action.color,
                selectedColor: action.color
            )
            button.hoverTip = action.label
            button.setAccessibilityLabel(action.label)
            button.target = self
            button.action = #selector(buttonTapped(_:))
            button.tag = index
            addSubview(button)
        }
        handlers = actions.map { $0.perform }
    }

    private var handlers: [() -> Void] = []

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func buttonTapped(_ sender: ToolButton) {
        handlers[sender.tag]()
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8)
        AdaptiveChrome.toolbarBackground.setFill()
        path.fill()
    }
}

// MARK: - Scroll Preview Window

private final class ScrollPreviewWindow: NSPanel {
    private let imageView = NSImageView()

    init() {
        let initialRect = NSRect(x: 0, y: 0, width: 120, height: 120)
        super.init(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver + 3
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let containerRect = NSRect(origin: .zero, size: initialRect.size)
        let container = NSView(frame: containerRect)
        container.frame = containerRect
        container.autoresizingMask = [.width, .height]

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignTop
        imageView.frame = containerRect
        imageView.autoresizingMask = [.width, .height]
        container.addSubview(imageView)

        contentView = container
    }

    func updatePreview(_ image: NSImage, anchorRect: NSRect, screenFrame: NSRect) {
        let gap: CGFloat = 12
        let preferredWidth = min(324, floor(anchorRect.width * 0.585))
        let right = screenFrame.maxX - anchorRect.maxX - gap
        let left = anchorRect.minX - screenFrame.minX - gap
        let goesRight = right >= preferredWidth || right >= left
        let availableWidth = min(preferredWidth, goesRight ? right : left)
        guard availableWidth >= 70, image.size.width > 0, image.size.height > 0 else { orderOut(nil); return }
        let scale = min(availableWidth / image.size.width, screenFrame.height * 0.7 / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let x = goesRight ? anchorRect.maxX + gap : anchorRect.minX - width - gap
        let y = max(screenFrame.minY, min(anchorRect.minY, screenFrame.maxY - height))
        imageView.image = image
        setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        orderFrontRegardless()
    }

    func dismiss() {
        orderOut(nil)
        imageView.image = nil
        contentView = nil
    }
}

// MARK: - Emoji Sub-toolbar

private final class EmojiSubToolbar: NSView {
    static let preferredVisibleWidth: CGFloat = horizontalPad * 2
        + moreButtonSize
        + moreButtonGap
        + CGFloat(visibleEmojiCount) * itemSize
        + CGFloat(visibleEmojiCount - 1) * itemGap
    static let minimumVisibleWidth: CGFloat = preferredVisibleWidth

    var emojis: [String] {
        didSet { rebuildEmojiViews() }
    }
    var selectedEmoji: String? {
        didSet { updateSelection() }
    }
    var onEmojiSelected: ((String) -> Void)?
    var onMoreRequested: ((NSView) -> Void)?

    private let moreButton = MoreOptionsButton(
        frame: .zero,
        toolTip: L10n.tipMoreEmoji
    )
    private var emojiViews: [EmojiChoiceView] = []

    private static let visibleEmojiCount = 10
    private static let itemSize: CGFloat = 30
    private static let itemGap: CGFloat = 4
    private static let horizontalPad: CGFloat = 8
    private static let moreButtonSize: CGFloat = 30
    private static let moreButtonGap: CGFloat = 8

    init(frame: NSRect, emojis: [String], selectedEmoji: String?) {
        self.emojis = emojis
        self.selectedEmoji = selectedEmoji
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setup() {
        moreButton.target = self
        moreButton.action = #selector(showMoreEmojiPicker)
        addSubview(moreButton)

        rebuildEmojiViews()
    }

    override func layout() {
        super.layout()

        let centerY = bounds.midY
        var x = Self.horizontalPad
        for view in emojiViews {
            view.frame = NSRect(
                x: x,
                y: centerY - Self.itemSize / 2,
                width: Self.itemSize,
                height: Self.itemSize
            )
            x += Self.itemSize + Self.itemGap
        }

        moreButton.frame = NSRect(
            x: bounds.maxX - Self.horizontalPad - Self.moreButtonSize,
            y: centerY - Self.moreButtonSize / 2,
            width: Self.moreButtonSize,
            height: Self.moreButtonSize
        )
    }

    private func rebuildEmojiViews() {
        for view in emojiViews {
            view.removeFromSuperview()
        }
        emojiViews.removeAll()

        for emoji in emojis.prefix(Self.visibleEmojiCount) {
            let item = EmojiChoiceView(
                frame: .zero,
                emoji: emoji,
                isSelected: emoji == selectedEmoji,
                fontSize: 19
            )
            item.onSelect = { [weak self] emoji in
                self?.onEmojiSelected?(emoji)
            }
            addSubview(item)
            emojiViews.append(item)
        }

        needsLayout = true
    }

    private func updateSelection() {
        for view in emojiViews {
            view.isSelected = view.emoji == selectedEmoji
        }
    }

    @objc private func showMoreEmojiPicker() {
        onMoreRequested?(moreButton)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8)
        AdaptiveChrome.toolbarBackground.setFill()
        path.fill()
    }
}

private final class EmojiPickerView: NSView {
    static let preferredSize = NSSize(width: 520, height: 226)

    var selectedEmoji: String? {
        didSet { updateSelection() }
    }
    var onEmojiSelected: ((String) -> Void)?

    private let emojis: [String]
    private var choiceViews: [EmojiChoiceView] = []

    private static let gridColumns = 8
    private static let gridItemSize: CGFloat = 32
    private static let gridColumnGap: CGFloat = 25
    private static let gridRowGap: CGFloat = 8
    private static let topPad: CGFloat = 16
    private static let maxGridItems = 40

    init(frame: NSRect, emojis: [String], selectedEmoji: String?) {
        self.emojis = emojis
        self.selectedEmoji = selectedEmoji
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setup() {
        wantsLayer = true

        let gridWidth = CGFloat(Self.gridColumns) * Self.gridItemSize
            + CGFloat(Self.gridColumns - 1) * Self.gridColumnGap
        let gridLeft = (bounds.width - gridWidth) / 2
        let gridTopY = bounds.maxY - Self.topPad - Self.gridItemSize

        for (index, emoji) in emojis.prefix(Self.maxGridItems).enumerated() {
            let row = index / Self.gridColumns
            let column = index % Self.gridColumns
            addChoice(
                emoji: emoji,
                frame: NSRect(
                    x: gridLeft + CGFloat(column) * (Self.gridItemSize + Self.gridColumnGap),
                    y: gridTopY - CGFloat(row) * (Self.gridItemSize + Self.gridRowGap),
                    width: Self.gridItemSize,
                    height: Self.gridItemSize
                ),
                fontSize: 23
            )
        }
    }

    private func addChoice(emoji: String, frame: NSRect, fontSize: CGFloat) {
        let item = EmojiChoiceView(
            frame: frame,
            emoji: emoji,
            isSelected: emoji == selectedEmoji,
            fontSize: fontSize
        )
        item.onSelect = { [weak self] emoji in
            self?.onEmojiSelected?(emoji)
        }
        addSubview(item)
        choiceViews.append(item)
    }

    private func updateSelection() {
        for view in choiceViews {
            view.isSelected = view.emoji == selectedEmoji
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
        AdaptiveChrome.popoverBackground.setFill()
        path.fill()

        AdaptiveChrome.border.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

private final class EmojiChoiceView: NSView {
    let emoji: String
    var onSelect: ((String) -> Void)?
    var isSelected: Bool {
        didSet { needsDisplay = true }
    }
    private let fontSize: CGFloat
    private var hoverTrackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet { needsDisplay = true }
    }

    init(frame: NSRect, emoji: String, isSelected: Bool, fontSize: CGFloat) {
        self.emoji = emoji
        self.isSelected = isSelected
        self.fontSize = fontSize
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?(emoji)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected || isHovering {
            let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
            (isSelected ? AdaptiveChrome.selectedFill : AdaptiveChrome.subtleFill).setFill()
            bg.fill()
            if isSelected {
                accentGreen.setStroke()
                bg.lineWidth = 1.4
                bg.stroke()
            }
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize)
        ]
        let size = (emoji as NSString).size(withAttributes: attributes)
        let point = NSPoint(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2
        )
        (emoji as NSString).draw(at: point, withAttributes: attributes)
    }
}

private final class MoreOptionsButton: NSButton {
    var isActive = false {
        didSet { needsDisplay = true }
    }

    private var hoverTrackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet { needsDisplay = true }
    }

    init(frame frameRect: NSRect, toolTip: String) {
        super.init(frame: frameRect)
        configure(toolTip: toolTip)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configure(toolTip: String) {
        bezelStyle = .regularSquare
        isBordered = false
        setButtonType(.momentaryPushIn)
        imagePosition = .imageOnly
        self.toolTip = toolTip
        setAccessibilityLabel(toolTip)
        contentTintColor = .secondaryLabelColor
        wantsLayer = true
        (cell as? NSButtonCell)?.highlightsBy = []

        if let image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: toolTip) {
            self.image = image.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            )
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
    }

    override func draw(_ dirtyRect: NSRect) {
        let emphasized = isHovering || isHighlighted || isActive
        contentTintColor = isActive ? accentGreen : (emphasized ? .labelColor : .secondaryLabelColor)
        if emphasized {
            let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
            (isActive ? AdaptiveChrome.selectedFill : AdaptiveChrome.subtleFill).setFill()
            bg.fill()
            if isActive {
                accentGreen.setStroke()
                bg.lineWidth = 1.2
                bg.stroke()
            }
        }
        super.draw(dirtyRect)
    }
}

// MARK: - Color + Size Sub-toolbar

private enum ShapeStrokePreviewShape {
    case rectangle
    case ellipse
}

private class ColorSizeSubToolbar: NSView {
    var currentColor: NSColor = EditorStyleDefaults.primaryColor
    var currentSize: CGFloat = 3.0
    var currentArrowStyle: ArrowStyle?
    var currentShapeFillMode: ShapeFillMode?
    var currentShapeStrokeStyle: ShapeStrokeStyle?
    var onColorChanged: ((NSColor) -> Void)?
    var onSizeBegan: (() -> Void)?
    var onSizeChanged: ((CGFloat) -> Void)?
    var onSizeEnded: (() -> Void)?
    var onArrowStyleChanged: ((ArrowStyle) -> Void)?
    var onShapeFillModeChanged: ((ShapeFillMode) -> Void)?
    var onShapeStrokeStyleChanged: ((ShapeStrokeStyle) -> Void)?

    private var sizeSlider: HUDSlider?
    private var colorButtons: [NSView] = []
    private var arrowStyleButtons: [ArrowStyleButtonView] = []
    private var shapeFillModeControl: ShapeFillModeSegmentedControl?
    private var shapeStrokeStyleButtons: [ShapeStrokeStyleButtonView] = []

    private let sizes: [CGFloat]
    private let sizeMinValue: CGFloat
    private let sizeMaxValue: CGFloat
    private let dynamicColor: NSColor?
    private let showsShapeFillModes: Bool
    private let showsShapeStrokeStyles: Bool
    private let shapeStrokePreviewShape: ShapeStrokePreviewShape
    private let baseColors: [NSColor] = EditorStyleDefaults.paletteColors
    private var colors: [NSColor] {
        guard let dynamicColor else { return baseColors }
        return baseColors + [dynamicColor]
    }

    private static let leadingPad: CGFloat = 12
    private static let sizeSliderWidth: CGFloat = 136
    private static let swatchSize: CGFloat = 18
    private static let swatchGap: CGFloat = 5
    private static let separatorGap: CGFloat = 6
    private static let arrowStyleGap: CGFloat = 8
    private static let arrowStyleButtonWidth: CGFloat = 27
    private static let arrowStyleButtonHeight: CGFloat = 20
    private static let arrowStyleButtonGap: CGFloat = 4
    private static let shapeButtonWidth: CGFloat = 27
    private static let shapeButtonHeight: CGFloat = 20
    private static let trailingPad: CGFloat = 12
    private static var baseColorCount: CGFloat { CGFloat(EditorStyleDefaults.paletteColors.count) }

    static func preferredWidth(
        sizes: [CGFloat],
        dynamicColor: NSColor?,
        showsShapeFillModes: Bool,
        showsArrowStyles: Bool = false,
        showsShapeStrokeStyles: Bool = false,
        shapeStrokePreviewShape: ShapeStrokePreviewShape = .rectangle
    ) -> CGFloat {
        var x = leadingPad
        if showsArrowStyles {
            let styleCount = CGFloat(ArrowStyle.allCases.count)
            x += styleCount * arrowStyleButtonWidth + max(styleCount - 1, 0) * arrowStyleButtonGap
            x += separatorGap + 1 + arrowStyleGap
        }

        if showsShapeStrokeStyles {
            let styleCount = CGFloat(shapeStrokeStyles(for: shapeStrokePreviewShape).count)
            x += styleCount * shapeButtonWidth + max(styleCount - 1, 0) * arrowStyleButtonGap
            x += separatorGap + 1 + arrowStyleGap
        }

        if !sizes.isEmpty {
            x += sizeSliderWidth
            x += 8 + 1 + 9
        }

        let colorCount = baseColorCount + (dynamicColor == nil ? 0.0 : 1.0)
        x += colorCount * swatchSize + max(colorCount - 1, 0) * swatchGap

        if showsShapeFillModes {
            x += separatorGap + 1 + arrowStyleGap
            x += ShapeFillModeSegmentedControl.preferredWidth()
        }

        return ceil(x + trailingPad)
    }

    private static func shapeStrokeStyles(for previewShape: ShapeStrokePreviewShape) -> [ShapeStrokeStyle] {
        switch previewShape {
        case .rectangle:
            return ShapeStrokeStyle.allCases
        case .ellipse:
            return ShapeStrokeStyle.allCases.filter { $0 != .rounded }
        }
    }

    init(
        frame: NSRect,
        sizes: [CGFloat] = [2, 4, 6],
        currentColor: NSColor = .red,
        dynamicColor: NSColor? = nil,
        currentSize: CGFloat = 3.0,
        sizeMinValue: CGFloat = CGFloat(Defaults.editorLineWidthMin),
        sizeMaxValue: CGFloat = CGFloat(Defaults.editorLineWidthMax),
        shapeFillMode: ShapeFillMode? = nil,
        shapeStrokeStyle: ShapeStrokeStyle? = nil,
        shapeStrokePreviewShape: ShapeStrokePreviewShape = .rectangle,
        arrowStyle: ArrowStyle? = nil
    ) {
        self.sizes = sizes
        self.sizeMinValue = sizeMinValue
        self.sizeMaxValue = max(sizeMinValue, sizeMaxValue)
        self.currentColor = currentColor
        self.dynamicColor = dynamicColor
        self.currentSize = min(max(currentSize, sizeMinValue), max(sizeMinValue, sizeMaxValue))
        self.currentShapeFillMode = shapeFillMode
        self.currentShapeStrokeStyle = shapeStrokeStyle
        self.currentArrowStyle = arrowStyle
        self.showsShapeFillModes = shapeFillMode != nil
        self.showsShapeStrokeStyles = shapeStrokeStyle != nil
        self.shapeStrokePreviewShape = shapeStrokePreviewShape
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setup() {
        var x = Self.leadingPad
        let midY = bounds.midY

        func addStyleSeparator() {
            x += Self.separatorGap
            addSubview(AdaptiveSeparatorView(frame: NSRect(
                x: x, y: 6, width: 1, height: bounds.height - 12
            )))
            x += 1 + Self.arrowStyleGap
        }

        // Match the mosaic toolbar: choose the style before its size slider.
        if currentArrowStyle != nil {
            for style in ArrowStyle.allCases {
                let button = ArrowStyleButtonView(
                    frame: NSRect(
                        x: x,
                        y: midY - Self.arrowStyleButtonHeight / 2,
                        width: Self.arrowStyleButtonWidth,
                        height: Self.arrowStyleButtonHeight
                    ),
                    style: style,
                    isSelected: currentArrowStyle == style
                )
                let click = NSClickGestureRecognizer(target: self, action: #selector(arrowStyleTapped(_:)))
                button.addGestureRecognizer(click)
                addSubview(button)
                arrowStyleButtons.append(button)
                x += Self.arrowStyleButtonWidth + Self.arrowStyleButtonGap
            }
            x -= Self.arrowStyleButtonGap
            addStyleSeparator()
        }

        if showsShapeStrokeStyles {
            for style in Self.shapeStrokeStyles(for: shapeStrokePreviewShape) {
                let button = ShapeStrokeStyleButtonView(
                    frame: NSRect(
                        x: x,
                        y: midY - Self.shapeButtonHeight / 2,
                        width: Self.shapeButtonWidth,
                        height: Self.shapeButtonHeight
                    ),
                    style: style,
                    previewShape: shapeStrokePreviewShape,
                    isSelected: currentShapeStrokeStyle == style
                )
                let click = NSClickGestureRecognizer(target: self, action: #selector(shapeStrokeStyleTapped(_:)))
                button.addGestureRecognizer(click)
                addSubview(button)
                shapeStrokeStyleButtons.append(button)
                x += Self.shapeButtonWidth + Self.arrowStyleButtonGap
            }
            x -= Self.arrowStyleButtonGap
            addStyleSeparator()
        }

        if !sizes.isEmpty {
            let slider = HUDSlider(
                value: Double(currentSize),
                minValue: Double(sizeMinValue),
                maxValue: Double(sizeMaxValue),
                target: self,
                action: #selector(sizeSliderChanged(_:))
            )
            slider.isContinuous = true
            slider.frame = NSRect(
                x: x,
                y: midY - HUDSlider.preferredHeight / 2,
                width: Self.sizeSliderWidth,
                height: HUDSlider.preferredHeight
            )
            slider.onEditingBegan = { [weak self] in self?.onSizeBegan?() }
            slider.onEditingEnded = { [weak self] in self?.onSizeEnded?() }
            addSubview(slider)
            sizeSlider = slider
            x += Self.sizeSliderWidth
        }

        // Separator only when there's a size section to separate from.
        if !sizes.isEmpty {
            x += 8
            let sep = AdaptiveSeparatorView(frame: NSRect(x: x, y: 6, width: 1, height: bounds.height - 12))
            addSubview(sep)
            x += 1 + 9
        }

        // Color swatches. The dynamic picked color uses an ink-bottle glyph
        // rather than another static-looking palette dot.
        let swatchSize: CGFloat = ColorSizeSubToolbar.swatchSize
        for (i, color) in colors.enumerated() {
            let style: ColorSwatchView.Style = (dynamicColor != nil && i == baseColors.count)
                ? .pickedInkBottle
                : .paletteDot
            let swatch = ColorSwatchView(
                frame: NSRect(x: x, y: midY - swatchSize/2, width: swatchSize, height: swatchSize),
                color: color,
                isSelected: colorsMatch(color, currentColor),
                style: style
            )
            if style == .pickedInkBottle {
                swatch.hoverTip = L10n.tipPickedInkBottle
            }
            swatch.itemIndex = i
            let click = NSClickGestureRecognizer(target: self, action: #selector(colorTapped(_:)))
            swatch.addGestureRecognizer(click)
            addSubview(swatch)
            colorButtons.append(swatch)
            x += swatchSize + ColorSizeSubToolbar.swatchGap
        }

        let lastSectionRightEdge = x - ColorSizeSubToolbar.swatchGap

        if showsShapeFillModes {
            let fillSepX = lastSectionRightEdge + ColorSizeSubToolbar.separatorGap
            let fillSep = AdaptiveSeparatorView(frame: NSRect(x: fillSepX, y: 6, width: 1, height: bounds.height - 12))
            addSubview(fillSep)

            x = fillSepX + 1 + ColorSizeSubToolbar.arrowStyleGap
            let controlWidth = ShapeFillModeSegmentedControl.preferredWidth()
            let control = ShapeFillModeSegmentedControl(
                frame: NSRect(
                    x: x,
                    y: midY - ShapeFillModeSegmentedControl.preferredHeight / 2,
                    width: controlWidth,
                    height: ShapeFillModeSegmentedControl.preferredHeight
                ),
                selectedMode: currentShapeFillMode ?? .none
            )
            control.onSelect = { [weak self] mode in
                self?.currentShapeFillMode = mode
                self?.onShapeFillModeChanged?(mode)
            }
            addSubview(control)
            shapeFillModeControl = control
        }
    }

    @objc private func sizeSliderChanged(_ sender: HUDSlider) {
        currentSize = min(max(CGFloat(sender.doubleValue), sizeMinValue), sizeMaxValue)
        onSizeChanged?(currentSize)
    }

    @objc private func colorTapped(_ gesture: NSGestureRecognizer) {
        guard let view = gesture.view as? ColorSwatchView else { return }
        let index = view.itemIndex
        let paletteColors = colors
        guard index < paletteColors.count else { return }
        currentColor = paletteColors[index]
        onColorChanged?(currentColor)
        updateColorSelection()
    }

    @objc private func arrowStyleTapped(_ gesture: NSGestureRecognizer) {
        ToolTipWindow.hide()
        guard let view = gesture.view as? ArrowStyleButtonView else { return }
        currentArrowStyle = view.style
        onArrowStyleChanged?(view.style)
        updateArrowStyleSelection()
    }

    @objc private func shapeStrokeStyleTapped(_ gesture: NSGestureRecognizer) {
        ToolTipWindow.hide()
        guard let view = gesture.view as? ShapeStrokeStyleButtonView else { return }
        currentShapeStrokeStyle = view.style
        onShapeStrokeStyleChanged?(view.style)
        updateShapeStrokeStyleSelection()
    }

    private func updateColorSelection() {
        let paletteColors = colors
        for (i, view) in colorButtons.enumerated() where i < paletteColors.count {
            (view as? ColorSwatchView)?.isSelected = colorsMatch(paletteColors[i], currentColor)
        }
    }

    private func updateArrowStyleSelection() {
        for view in arrowStyleButtons {
            view.isSelected = view.style == currentArrowStyle
        }
    }

    private func updateShapeFillModeSelection() {
        shapeFillModeControl?.selectedMode = currentShapeFillMode ?? .none
    }

    private func updateShapeStrokeStyleSelection() {
        for view in shapeStrokeStyleButtons {
            view.isSelected = view.style == currentShapeStrokeStyle
        }
    }

    private func colorsMatch(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ac = a.usingColorSpace(.deviceRGB), let bc = b.usingColorSpace(.deviceRGB) else { return false }
        return abs(ac.redComponent - bc.redComponent) < 0.01 &&
               abs(ac.greenComponent - bc.greenComponent) < 0.01 &&
               abs(ac.blueComponent - bc.blueComponent) < 0.01
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8)
        AdaptiveChrome.toolbarBackground.setFill()
        path.fill()
    }
}

private final class OpacityOptionsView: NSView {
    private let percentLabel = NSTextField(labelWithString: "")
    private var slider: HUDSlider!
    var onChange: ((CGFloat) -> Void)?
    var onBegin: (() -> Void)?
    var onEnd: (() -> Void)?

    init(x: CGFloat, opacity: CGFloat, title: String = L10n.spotlightOpacity) {
        super.init(frame: NSRect(x: x, y: 0, width: 213, height: 42))
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 0, y: 12, width: 56, height: 18)
        addSubview(label)
        let slider = HUDSlider(
            frame: NSRect(x: 62, y: 9, width: 100, height: 24),
            value: Double(opacity * 100), minValue: 0, maxValue: 100,
            target: self, action: #selector(sliderChanged(_:))
        )
        slider.usesOpacityTrack = true
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        slider.onEditingBegan = { [weak self] in self?.onBegin?() }
        slider.onEditingEnded = { [weak self] in self?.onEnd?() }
        addSubview(slider)
        self.slider = slider

        percentLabel.frame = NSRect(x: 174, y: 12, width: 39, height: 18)
        percentLabel.alignment = .right
        percentLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        addSubview(percentLabel)
        setOpacity(opacity)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setOpacity(_ value: CGFloat) {
        let percent = Int((value * 100).rounded())
        slider.doubleValue = Double(percent)
        percentLabel.stringValue = "\(percent) %"
    }

    @objc private func sliderChanged(_ sender: HUDSlider) {
        let percent = Int(sender.doubleValue.rounded())
        percentLabel.stringValue = "\(percent) %"
        onChange?(CGFloat(percent) / 100)
    }
}

final class SpotlightSubToolbar: NSView, PointedEditorOptions {
    static let preferredWidth: CGFloat = 383
    static let preferredHeight: CGFloat = 46

    var onShapeChanged: ((SpotlightShape) -> Void)?
    var onOpacityBegan: (() -> Void)?
    var onOpacityChanged: ((CGFloat) -> Void)?
    var onOpacityEnded: (() -> Void)?

    private let controls = NSView()
    private var shapeButtons: [ToolButton] = []
    private weak var opacityControls: OpacityOptionsView?
    private var pointerX: CGFloat = 0
    private var pointsDown = false

    init(frame: NSRect, shape: SpotlightShape, opacity: CGFloat) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .aqua)
        controls.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 40)
        addSubview(controls)
        pointerX = bounds.midX

        let titles = [L10n.tipRectangle, L10n.tipEllipse, L10n.spotlightRoundedRectangle]
        for (index, icon) in ["rectangle", "ellipse", "roundRectangle"].enumerated() {
            let button = ToolButton(
                frame: NSRect(x: 13 + CGFloat(index) * 40, y: 6, width: 28, height: 28),
                symbolName: "square", normalColor: toolbarIconGray, selectedColor: ToolbarItemID.spotlight.selectedColor,
                iconImage: FeishuVectorIcon.image(icon, size: 20, color: toolbarIconGray)
            )
            button.tag = index
            button.isSelected = SpotlightShape.allCases[index] == shape
            button.target = self
            button.action = #selector(shapeChanged(_:))
            button.hoverTip = titles[index]
            button.setAccessibilityLabel(titles[index])
            shapeButtons.append(button)
            controls.addSubview(button)
        }
        controls.addSubview(AdaptiveSeparatorView(frame: NSRect(x: 139, y: 10, width: 1, height: 20)))

        let opacity = OpacityOptionsView(x: 160, opacity: opacity)
        opacity.onBegin = { [weak self] in self?.onOpacityBegan?() }
        opacity.onChange = { [weak self] in self?.onOpacityChanged?($0) }
        opacity.onEnd = { [weak self] in self?.onOpacityEnded?() }
        controls.addSubview(opacity)
        opacityControls = opacity
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func shapeChanged(_ sender: ToolButton) {
        shapeButtons.forEach { $0.isSelected = $0 === sender }
        onShapeChanged?(SpotlightShape.allCases[sender.tag])
    }

    func setOpacity(_ value: CGFloat) {
        opacityControls?.setOpacity(value)
    }

    func pointAt(x: CGFloat, pointsDown: Bool) {
        pointerX = min(max(x, 14), bounds.width - 14)
        self.pointsDown = pointsDown
        controls.frame.origin.y = pointsDown ? 6 : 0
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawPointedOptionsBody(controls.frame, bounds: bounds, pointerX: pointerX, pointsDown: pointsDown)
    }
}

// MARK: - Mosaic Sub-toolbar

final class MosaicSubToolbar: NSView, PointedEditorOptions {
    private let controls = NSView(frame: NSRect(x: 0, y: 0, width: 462, height: 40))
    private let strength: OpacityOptionsView
    private var style: MosaicStyle
    private var blockSize: CGFloat
    private var blurRadius: CGFloat
    private var usesBrush: Bool
    private var brushWidth: CGFloat
    private var styleButtons: [ToolButton] = []
    private var modeButtons: [ToolButton] = []
    private let brushSelection = NSView(frame: NSRect(x: 120, y: 6, width: 40, height: 28))
    private weak var widthOptions: NSView?
    private var widthOptionsMonitor: Any?
    private weak var widthButton: ToolButton?
    private var pointerX: CGFloat = 231
    private var pointsDown = false

    var onAdjustmentBegan: (() -> Void)?
    var onSettingsChanged: ((MosaicStyle, CGFloat, CGFloat) -> Void)?
    var onAdjustmentEnded: (() -> Void)?
    var onModeChanged: ((Bool) -> Void)?
    var onBrushWidthChanged: ((CGFloat) -> Void)?

    init(style: MosaicStyle, blockSize: CGFloat, blurRadius: CGFloat, usesBrush: Bool, brushWidth: CGFloat) {
        self.style = style
        self.blockSize = blockSize
        self.blurRadius = blurRadius
        self.usesBrush = usesBrush
        self.brushWidth = brushWidth
        strength = OpacityOptionsView(x: 239, opacity: 0.5, title: Localizer.string("captureMosaicStrength"))
        super.init(frame: NSRect(x: 0, y: 0, width: 462, height: 46))
        appearance = NSAppearance(named: .aqua)
        addSubview(controls)
        controls.addSubview(AdaptiveSeparatorView(frame: NSRect(x: 99, y: 10, width: 1, height: 20)))
        controls.addSubview(AdaptiveSeparatorView(frame: NSRect(x: 218, y: 10, width: 1, height: 20)))
        styleButtons = [
            addButton(icon: "mosaic", title: L10n.tipMosaic, x: 13, tag: 0, action: #selector(changeStyle(_:))),
            addButton(icon: "blurOutlined", title: L10n.mosaicBlur, x: 53, tag: 1, action: #selector(changeStyle(_:))),
        ]
        brushSelection.wantsLayer = true
        brushSelection.layer?.cornerRadius = 6
        brushSelection.layer?.backgroundColor = NSColor(srgbRed: 0.91, green: 0.93, blue: 0.99, alpha: 1).cgColor
        controls.addSubview(brushSelection)
        modeButtons = [
            addButton(icon: "mosaicPoint", title: L10n.tipPen, x: 119, tag: 0, action: #selector(changeMode(_:))),
            addButton(icon: "mosaicRect", title: L10n.tipRectangle, x: 172, tag: 1, action: #selector(changeMode(_:))),
        ]
        modeButtons.first?.showsSelectionFill = false
        widthButton = addButton(icon: "iconDownBoldScreenshotOutlined", title: Localizer.string("captureMosaicBrushSize"),
                                x: 142, tag: 0, action: #selector(showBrushWidths(_:)), width: 17, iconSize: 9)
        strength.onBegin = { [weak self] in self?.onAdjustmentBegan?() }
        strength.onChange = { [weak self] value in self?.setStrength(value) }
        strength.onEnd = { [weak self] in self?.onAdjustmentEnded?() }
        controls.addSubview(strength)
        updateControls()
    }

    required init?(coder: NSCoder) { nil }

    private func addButton(icon: String, title: String, x: CGFloat, tag: Int, action: Selector,
                           width: CGFloat = 28, iconSize: CGFloat = 20) -> ToolButton {
        let button = ToolButton(
            frame: NSRect(x: x, y: 6, width: width, height: 28),
            symbolName: "", normalColor: toolbarIconGray, selectedColor: ToolbarItemID.mosaic.selectedColor,
            iconImage: FeishuVectorIcon.toolbarImage(icon, size: iconSize)
        )
        button.hoverTip = title
        button.setAccessibilityLabel(title)
        button.tag = tag
        button.target = self
        button.action = action
        controls.addSubview(button)
        return button
    }

    private var strengthRange: (minimum: CGFloat, middle: CGFloat, maximum: CGFloat) {
        switch style {
        case .pixelate: return (CGFloat(Defaults.mosaicBlockSizeMin), 10, CGFloat(Defaults.mosaicBlockSizeMax))
        case .blur: return (CGFloat(Defaults.mosaicBlurRadiusMin), 12, CGFloat(Defaults.mosaicBlurRadiusMax))
        }
    }

    private func updateControls() {
        for (index, button) in styleButtons.enumerated() {
            button.isSelected = index == (style == .blur ? 1 : 0)
        }
        for (index, button) in modeButtons.enumerated() {
            button.isSelected = index == (usesBrush ? 0 : 1)
        }
        brushSelection.isHidden = !usesBrush
        widthButton?.isEnabled = usesBrush
        let range = strengthRange
        let value = style == .blur ? blurRadius : blockSize
        let strengthValue = value <= range.middle
            ? (value - range.minimum) / (range.middle - range.minimum) / 2
            : 0.5 + (value - range.middle) / (range.maximum - range.middle) / 2
        strength.setOpacity(strengthValue)
    }

    private func setStrength(_ fraction: CGFloat) {
        let range = strengthRange
        let value = fraction <= 0.5
            ? range.minimum + fraction * 2 * (range.middle - range.minimum)
            : range.middle + (fraction - 0.5) * 2 * (range.maximum - range.middle)
        switch style {
        case .pixelate: blockSize = value
        case .blur: blurRadius = value
        }
        onSettingsChanged?(style, blockSize, blurRadius)
    }

    @objc private func changeStyle(_ sender: ToolButton) {
        let next: MosaicStyle = sender.tag == 0 ? .pixelate : .blur
        guard next != style else { return }
        onAdjustmentBegan?()
        style = next
        updateControls()
        onSettingsChanged?(style, blockSize, blurRadius)
        onAdjustmentEnded?()
    }

    @objc private func changeMode(_ sender: ToolButton) {
        usesBrush = sender.tag == 0
        updateControls()
        onModeChanged?(usesBrush)
    }

    @objc private func showBrushWidths(_ sender: ToolButton) {
        if dismissBrushWidths() { return }
        let sizes = EditorStyleDefaults.mosaicBrushSizes
        let selected = sizes.min(by: { abs($0 - brushWidth) < abs($1 - brushWidth) })
        guard let host = superview, let window else { return }
        let anchor = brushSelection.convert(brushSelection.bounds, to: host)
        let size = NSSize(width: 102, height: 51)
        let pointsDown = anchor.maxY + size.height + 2 <= host.bounds.maxY
        let x = max(host.bounds.minX + 4, min(anchor.midX - size.width / 2, host.bounds.maxX - size.width - 4))
        let y = pointsDown ? anchor.maxY + 2 : max(host.bounds.minY + 4, anchor.minY - size.height - 2)
        let options = MosaicBrushWidthsView(frame: NSRect(origin: CGPoint(x: x, y: y), size: size),
                                            pointerX: anchor.midX - x, pointsDown: pointsDown)
        for (index, size) in sizes.enumerated() {
            let side: CGFloat = [6, 10, 12][index]
            let color = NSColor(srgbRed: 0.57, green: 0.60, blue: 0.64, alpha: 1)
            let button = ToolButton(
                frame: NSRect(x: [9, 31, 58][index], y: pointsDown ? 16 : 10, width: 25, height: 26),
                symbolName: "", normalColor: color, selectedColor: feishuBlue,
                iconImage: FeishuVectorIcon.toolbarImage("dot\(Int(side))", size: side)
            )
            button.isSelected = size == selected
            button.showsSelectionFill = false
            button.tag = index
            button.target = self
            button.action = #selector(chooseBrushWidth(_:))
            button.setAccessibilityLabel("\(Int(size)) pt")
            options.addSubview(button)
        }
        host.addSubview(options, positioned: .above, relativeTo: nil)
        widthOptions = options
        sender.flipsIconVertically = true
        widthOptionsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self, weak options, weak sender, weak window] event in
            guard let options, let sender, event.window === window else { return event }
            let point = event.locationInWindow
            if !options.bounds.contains(options.convert(point, from: nil)),
               !sender.bounds.contains(sender.convert(point, from: nil)) {
                self?.dismissBrushWidths()
            }
            return event
        }
    }

    @objc private func chooseBrushWidth(_ sender: ToolButton) {
        brushWidth = EditorStyleDefaults.mosaicBrushSizes[sender.tag]
        dismissBrushWidths()
        onBrushWidthChanged?(brushWidth)
    }

    @discardableResult
    func dismissBrushWidths() -> Bool {
        if let monitor = widthOptionsMonitor {
            NSEvent.removeMonitor(monitor)
            widthOptionsMonitor = nil
        }
        guard let options = widthOptions else { return false }
        widthOptions = nil
        widthButton?.flipsIconVertically = false
        options.removeFromSuperview()
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { dismissBrushWidths() }
    }

    func pointAt(x: CGFloat, pointsDown: Bool) {
        pointerX = min(max(x, 14), bounds.width - 14)
        self.pointsDown = pointsDown
        controls.frame.origin.y = pointsDown ? 6 : 0
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        drawPointedOptionsBody(controls.frame, bounds: bounds, pointerX: pointerX, pointsDown: pointsDown)
    }
}

private final class MosaicBrushWidthsView: NSView {
    private let pointerX: CGFloat
    private let pointsDown: Bool

    init(frame: NSRect, pointerX: CGFloat, pointsDown: Bool) {
        self.pointerX = pointerX
        self.pointsDown = pointsDown
        super.init(frame: frame)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.15
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -3)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSRect(x: 0, y: pointsDown ? 6 : 0, width: bounds.width, height: 45)
        let border = NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor(srgbRed: 0.81, green: 0.82, blue: 0.84, alpha: 1).setStroke()
        drawPointedOptionsBody(body, bounds: bounds, pointerX: pointerX, pointsDown: pointsDown)
        border.stroke()
    }
}

// MARK: - Annotation Options

protocol PointedEditorOptions {
    func pointAt(x: CGFloat, pointsDown: Bool)
}

private func drawPointedOptionsBody(_ body: NSRect, bounds: NSRect, pointerX: CGFloat, pointsDown: Bool) {
    NSColor.white.setFill()
    NSBezierPath(roundedRect: body, xRadius: 8, yRadius: 8).fill()
    let baseY = pointsDown ? body.minY + 1 : body.maxY - 1
    let tipY = pointsDown ? bounds.minY : bounds.maxY
    let pointer = NSBezierPath()
    pointer.move(to: NSPoint(x: pointerX - 8, y: baseY))
    pointer.line(to: NSPoint(x: pointerX, y: tipY))
    pointer.line(to: NSPoint(x: pointerX + 8, y: baseY))
    pointer.close()
    pointer.fill()
}

final class CompactAnnotationOptions: NSView, NSTextFieldDelegate, PointedEditorOptions {
    enum Mode {
        case stroke(width: CGFloat)
        case font(size: CGFloat)
        case label(size: CGFloat)
        case watermark(WatermarkAnnotation)

        var leadingWidth: CGFloat {
            switch self {
            case .stroke: return 92
            case .font: return 110
            case .label: return 127
            case .watermark: return 476
            }
        }

        var isLabel: Bool {
            if case .label = self { return true }
            return false
        }

        var isWatermark: Bool {
            if case .watermark = self { return true }
            return false
        }
    }

    private static let bodyHeight: CGFloat = 42
    private static let pointerHeight: CGFloat = 8
    private static let swatchSize: CGFloat = 18
    private static let swatchStride: CGFloat = 25
    private let controls = NSView()
    private var pointerX: CGFloat = 0
    private var pointsDown = false
    private var swatches: [ColorSwatchView] = []
    private var watermark: WatermarkAnnotation?
    private weak var watermarkField: NSTextField?
    private weak var watermarkOpacity: OpacityOptionsView?
    var isEditingWatermark: Bool { watermarkField?.currentEditor() != nil }
    private var sizeButtons: [ToolButton] = []
    private var widthChoices = EditorStyleDefaults.standardLineSizes
    private var fontSize = 12
    private weak var fontMenu: FontSizeMenuView?
    private weak var fontMenuAnchor: HUDPopupButton?
    private var fontMenuClickMonitor: Any?

    var onColor: ((NSColor) -> Void)?
    var onWidth: ((CGFloat) -> Void)?
    var onFontSize: ((CGFloat) -> Void)?
    var onWatermark: ((WatermarkAnnotation) -> Void)?

    init(mode: Mode, color: NSColor) {
        let labelPalette = mode.isLabel
        let widePalette = mode.isWatermark || labelPalette
        let stride = widePalette ? 32 : Self.swatchStride
        let paletteWidth = CGFloat(EditorStyleDefaults.paletteColors.count - 1) * stride + Self.swatchSize
        let width = mode.leadingWidth + 12 + paletteWidth + (widePalette ? 12 : 13)
        let bodyHeight = widePalette ? 40 : Self.bodyHeight
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: bodyHeight + (widePalette ? 6 : Self.pointerHeight)))
        appearance = NSAppearance(named: .aqua)
        controls.frame = NSRect(x: 0, y: 0, width: width, height: bodyHeight)
        addSubview(controls)
        pointerX = bounds.midX

        switch mode {
        case .stroke(let width):
            let sizes = widthChoices
            let selected = sizes.indices.min { abs(sizes[$0] - width) < abs(sizes[$1] - width) }
            let disabledDotColor = NSColor(srgbRed: 187 / 255, green: 191 / 255, blue: 196 / 255, alpha: 1)
            for (index, side) in [CGFloat(6), 10, 12].enumerated() {
                let button = ToolButton(
                    frame: NSRect(x: 8.5 + CGFloat(index) * 25, y: 8, width: 25, height: 26),
                    symbolName: "circle.fill", normalColor: toolbarIconGray, selectedColor: ToolbarItemID.mosaic.selectedColor,
                    iconImage: FeishuVectorIcon.image("dot\(Int(side))", size: side, color: toolbarIconGray)
                )
                button.disabledIconColor = disabledDotColor
                button.tag = index
                button.target = self
                button.action = #selector(widthChanged(_:))
                button.isSelected = selected == index
                button.showsSelectionFill = false
                button.setAccessibilityLabel("\(Int(sizes[index])) pt")
                sizeButtons.append(button)
                controls.addSubview(button)
            }
        case .font(let size), .label(let size):
            fontSize = Int(size.rounded())
            let picker = HUDPopupButton(
                frame: NSRect(x: labelPalette ? 13 : 12, y: labelPalette ? 6 : 7, width: 86, height: 28),
                target: self, action: #selector(showFontSizes(_:))
            )
            picker.titleText = "\(fontSize)pt"
            picker.setAccessibilityLabel(L10n.textFontLabel)
            controls.addSubview(picker)
        case .watermark(let value):
            watermark = value
            let fieldFrame = NSRect(x: 13, y: 6, width: 184, height: 28)
            let fieldBorder = NSView(frame: fieldFrame)
            fieldBorder.wantsLayer = true
            fieldBorder.layer?.cornerRadius = 6
            fieldBorder.layer?.borderWidth = 1
            fieldBorder.layer?.borderColor = NSColor(srgbRed: 0.80, green: 0.82, blue: 0.84, alpha: 1).cgColor
            controls.addSubview(fieldBorder)
            let field = NSTextField(frame: fieldFrame.insetBy(dx: 8, dy: 1))
            field.isBezeled = false
            field.drawsBackground = false
            field.font = .systemFont(ofSize: 12)
            controls.addSubview(AdaptiveSeparatorView(frame: NSRect(x: 215, y: 10, width: 1, height: 20)))
            field.stringValue = value.text
            field.placeholderAttributedString = NSAttributedString(
                string: L10n.watermarkPlaceholder,
                attributes: [.foregroundColor: NSColor(srgbRed: 0.57, green: 0.60, blue: 0.64, alpha: 1)]
            )
            field.setAccessibilityLabel(L10n.tipWatermark)
            field.delegate = self
            controls.addSubview(field)
            watermarkField = field

            let opacity = OpacityOptionsView(x: 236, opacity: value.opacity)
            opacity.onChange = { [weak self] opacity in
                guard let self, var value = self.watermark else { return }
                value.opacity = opacity
                self.updateWatermark(value)
            }
            controls.addSubview(opacity)
            watermarkOpacity = opacity
        }

        let dividerX = labelPalette ? 117 : (mode.isWatermark ? 466 : mode.leadingWidth - 0.5)
        let divider = NSView(frame: NSRect(x: dividerX, y: 10, width: 1, height: 20))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = toolbarIconGray.withAlphaComponent(0.14).cgColor
        controls.addSubview(divider)
        let selectedSwatch = watermark?.color ?? EditorStyleDefaults.swatchColor(forInk: color)
        for (index, entry) in EditorStyleDefaults.paletteColors.enumerated() {
            let swatch = ColorSwatchView(
                frame: NSRect(x: mode.leadingWidth + 12 + CGFloat(index) * stride, y: widePalette ? 11 : 12,
                              width: Self.swatchSize, height: Self.swatchSize),
                color: entry, isSelected: entry.usingColorSpace(.sRGB) == selectedSwatch.usingColorSpace(.sRGB),
                style: labelPalette ? .labelPaletteDot : .paletteDot
            )
            swatch.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(colorChanged(_:))))
            swatches.append(swatch)
            controls.addSubview(swatch)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func pointAt(x: CGFloat, pointsDown: Bool) {
        pointerX = min(max(x, 14), bounds.width - 14)
        self.pointsDown = pointsDown
        controls.frame.origin.y = pointsDown ? bounds.height - controls.frame.height : 0
        needsDisplay = true
    }

    @objc private func widthChanged(_ sender: ToolButton) {
        sizeButtons.forEach { $0.isSelected = $0 == sender }
        let width = widthChoices[sender.tag]
        onWidth?(width)
    }

    @objc private func showFontSizes(_ sender: HUDPopupButton) {
        if fontMenu != nil {
            dismissFontSizeMenu()
            return
        }
        guard let host = superview, let window else { return }
        let anchor = sender.convert(sender.bounds, to: host)
        let size = NSSize(width: anchor.width, height: FontSizeMenuView.preferredHeight)
        let above = anchor.maxY + 5
        let below = anchor.minY - size.height - 5
        let top = host.bounds.maxY - size.height - 4
        let origin = NSPoint(x: anchor.minX, y: max(host.bounds.minY + 4, min(top, above <= top ? above : below)))
        let menu = FontSizeMenuView(frame: NSRect(origin: origin, size: size), selectedSize: fontSize)
        menu.onChoose = { [weak self, weak sender] points in
            guard let self else { return }
            self.dismissFontSizeMenu()
            self.fontSize = points
            sender?.titleText = "\(points)pt"
            self.onFontSize?(CGFloat(points))
        }
        fontMenu = menu
        fontMenuAnchor = sender
        sender.isMenuExpanded = true
        host.addSubview(menu, positioned: .above, relativeTo: nil)

        fontMenuClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self, weak menu, weak sender, weak window] event in
            guard let menu, let sender, event.window === window else { return event }
            let point = event.locationInWindow
            if !menu.bounds.contains(menu.convert(point, from: nil)),
               !sender.bounds.contains(sender.convert(point, from: nil)) {
                self?.dismissFontSizeMenu()
            }
            return event
        }
    }

    func handleFontSizeMenuKeyDown(_ event: NSEvent) -> Bool {
        guard let menu = fontMenu else { return false }
        if event.keyCode == 53 {
            dismissFontSizeMenu()
            return true
        }
        return menu.handleKeyDown(event)
    }

    private func dismissFontSizeMenu() {
        if let monitor = fontMenuClickMonitor {
            NSEvent.removeMonitor(monitor)
            fontMenuClickMonitor = nil
        }
        fontMenu?.removeFromSuperview()
        fontMenu = nil
        fontMenuAnchor?.isMenuExpanded = false
        fontMenuAnchor = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { dismissFontSizeMenu() }
    }

    @objc private func colorChanged(_ gesture: NSClickGestureRecognizer) {
        guard let swatch = gesture.view as? ColorSwatchView else { return }
        swatches.forEach { $0.isSelected = $0 === swatch }
        if var value = watermark {
            value.color = swatch.color
            updateWatermark(value)
        } else {
            onColor?(swatch.color)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        updateWatermarkText(from: notification)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        updateWatermarkText(from: notification)
    }

    private func updateWatermarkText(from notification: Notification) {
        guard let field = notification.object as? NSTextField, var value = watermark else { return }
        let editor = field.currentEditor() as? NSTextView
        guard editor?.hasMarkedText() != true else { return }
        let input = editor?.string ?? field.stringValue
        let sanitized = String(input.prefix(WatermarkAnnotation.characterLimit))
        if input != sanitized {
            editor?.string = sanitized
            field.stringValue = sanitized
        }
        value.text = sanitized
        updateWatermark(value)
    }

    func restoreWatermark(_ value: WatermarkAnnotation?) {
        guard watermark != nil else { return }
        let restored = value ?? WatermarkAnnotation()
        watermark = restored
        watermarkField?.stringValue = restored.text
        watermarkOpacity?.setOpacity(restored.opacity)
        for swatch in swatches {
            swatch.isSelected = swatch.color.usingColorSpace(.sRGB) == restored.color.usingColorSpace(.sRGB)
        }
    }

    private func updateWatermark(_ value: WatermarkAnnotation) {
        guard self.watermark != value else { return }
        self.watermark = value
        onWatermark?(value)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawPointedOptionsBody(controls.frame, bounds: bounds, pointerX: pointerX, pointsDown: pointsDown)
    }
}

/// Shared hover behaviour for the custom-drawn style choices.
private class StyleOptionView: NSView {
    var hoverTip: String? {
        didSet { setAccessibilityLabel(hoverTip) }
    }
    private var hoverTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard let hoverTip, let window else { return }
        let frameOnScreen = window.convertToScreen(convert(bounds, to: nil))
        ToolTipWindow.show(text: hoverTip, anchor: frameOnScreen)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        ToolTipWindow.hide()
    }

    override func mouseDown(with event: NSEvent) {
        ToolTipWindow.hide()
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ToolTipWindow.hide() }
    }
}

private final class ArrowStyleButtonView: StyleOptionView {
    let style: ArrowStyle
    var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    init(frame: NSRect, style: ArrowStyle, isSelected: Bool) {
        self.style = style
        self.isSelected = isSelected
        super.init(frame: frame)
        switch style {
        case .tapered: hoverTip = L10n.arrowStyleTapered
        case .doubleEnded: hoverTip = L10n.arrowStyleDoubleEnded
        case .line: hoverTip = L10n.arrowStyleLine
        case .dotTail: hoverTip = L10n.arrowStyleDotTail
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let color = isSelected ? accentGreen : NSColor.secondaryLabelColor
        color.setFill()
        color.setStroke()

        let start = NSPoint(x: bounds.minX + 3, y: bounds.midY)
        let end = NSPoint(x: bounds.maxX - 3, y: bounds.midY)

        switch style {
        case .tapered:
            let path = NSBezierPath()
            let headLength: CGFloat = 8
            let headHalf: CGFloat = 4.5
            let neckHalf: CGFloat = 2.3
            let tailHalf: CGFloat = 1.1
            let baseX = end.x - headLength
            let neckX = end.x - headLength * 0.7
            path.move(to: end)
            path.line(to: NSPoint(x: baseX, y: end.y + headHalf))
            path.line(to: NSPoint(x: neckX, y: end.y + neckHalf))
            path.line(to: NSPoint(x: start.x, y: start.y + tailHalf))
            path.line(to: NSPoint(x: start.x, y: start.y - tailHalf))
            path.line(to: NSPoint(x: neckX, y: end.y - neckHalf))
            path.line(to: NSPoint(x: baseX, y: end.y - headHalf))
            path.close()
            path.fill()

        case .doubleEnded:
            let headLength: CGFloat = 7.5
            let shaft = NSBezierPath()
            shaft.move(to: NSPoint(x: start.x + headLength, y: start.y))
            shaft.line(to: NSPoint(x: end.x - headLength, y: end.y))
            shaft.lineWidth = 2
            shaft.lineCapStyle = .round
            shaft.stroke()
            drawRoundedHead(tip: end, unitX: 1, length: headLength, width: 6)
            drawRoundedHead(tip: start, unitX: -1, length: headLength, width: 6)

        case .line:
            let headLength: CGFloat = 7.5
            let shaft = NSBezierPath()
            shaft.move(to: start)
            shaft.line(to: NSPoint(x: end.x - headLength, y: end.y))
            shaft.lineWidth = 2
            shaft.lineCapStyle = .round
            shaft.stroke()
            drawRoundedHead(tip: end, unitX: 1, length: headLength, width: 6)

        case .dotTail:
            let radius: CGFloat = 3.4
            let headLength: CGFloat = 7.5
            let shaft = NSBezierPath()
            shaft.move(to: start)
            shaft.line(to: NSPoint(x: end.x - headLength, y: end.y))
            shaft.lineWidth = 2
            shaft.lineCapStyle = .round
            shaft.stroke()
            NSBezierPath(ovalIn: NSRect(
                x: start.x - radius,
                y: start.y - radius,
                width: radius * 2,
                height: radius * 2
            )).fill()
            drawRoundedHead(tip: end, unitX: 1, length: headLength, width: 6)
        }
    }

    private func drawRoundedHead(tip: NSPoint, unitX: CGFloat, length: CGFloat, width: CGFloat) {
        let head = arrowHead(tip: tip, unitX: unitX, length: length, width: width)
        head.lineJoinStyle = .round
        head.lineWidth = 0.9
        head.fill()
        head.stroke()
    }

    private func arrowHead(tip: NSPoint, unitX: CGFloat, length: CGFloat, width: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let baseX = tip.x - unitX * length
        path.move(to: tip)
        path.line(to: NSPoint(x: baseX, y: tip.y + width / 2))
        path.line(to: NSPoint(x: baseX, y: tip.y - width / 2))
        path.close()
        return path
    }
}

// MARK: - Color Swatch View

private class ColorSwatchView: NSView {
    enum Style {
        case paletteDot
        case labelPaletteDot
        case pickedInkBottle
    }

    let color: NSColor
    private let style: Style
    var hoverTip: String?
    var isSelected: Bool = false {
        didSet { needsDisplay = true }
    }
    var itemIndex: Int = 0
    private var hoverTrackingArea: NSTrackingArea?

    init(frame: NSRect, color: NSColor, isSelected: Bool, style: Style = .paletteDot) {
        self.color = color
        self.isSelected = isSelected
        self.style = style
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard let tip = hoverTip, let window else { return }
        let frameInWindow = convert(bounds, to: nil)
        let frameOnScreen = window.convertToScreen(frameInWindow)
        ToolTipWindow.show(text: tip, anchor: frameOnScreen)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        ToolTipWindow.hide()
    }

    override func mouseDown(with event: NSEvent) {
        ToolTipWindow.hide()
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ToolTipWindow.hide() }
    }

    override func draw(_ dirtyRect: NSRect) {
        if style == .pickedInkBottle {
            drawInkBottle()
            return
        }

        // Feishu's swatch: an 18pt rounded square (2pt radius); the selected one carries a tick instead of a ring.
        let side = min(bounds.width, bounds.height, 18)
        let square = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let isWhite = rgb.redComponent > 0.97 && rgb.greenComponent > 0.97 && rgb.blueComponent > 0.97
        let radius = side * 2 / 18
        let fill = style == .labelPaletteDot ? EditorStyleDefaults.inkColor(forSwatch: color) : color
        fill.setFill()
        NSBezierPath(roundedRect: square, xRadius: radius, yRadius: radius).fill()

        if isWhite {
            let outline = NSBezierPath(roundedRect: square.insetBy(dx: 0.5, dy: 0.5), xRadius: radius * 0.75, yRadius: radius * 0.75)
            let border = style == .labelPaletteDot
                ? NSColor(srgbRed: 208 / 255, green: 210 / 255, blue: 213 / 255, alpha: 1)
                : NSColor(srgbRed: 82 / 255, green: 82 / 255, blue: 82 / 255, alpha: 1)
            border.setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }

        if isSelected {
            let tickSide = side * 16 / 18
            let tickRect = NSRect(x: bounds.midX - tickSide / 2, y: bounds.midY - tickSide / 2, width: tickSide, height: tickSide)
            FeishuVectorIcon.image(isWhite ? "tickBlack" : "tickWhite", size: tickSide, color: isWhite ? .black : .white)
                .draw(in: tickRect)
        }
    }

    private func drawInkBottle() {
        let unit = min(bounds.width, bounds.height) / 18.0
        let origin = NSPoint(
            x: bounds.midX - 9.0 * unit,
            y: bounds.midY - 9.0 * unit
        )

        func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
            NSRect(
                x: origin.x + x * unit,
                y: origin.y + y * unit,
                width: width * unit,
                height: height * unit
            )
        }

        if isSelected {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75))
            accentGreen.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }

        let bodyRect = rect(4.5, 4.0, 9.0, 9.8)
        let bodyPath = NSBezierPath(
            roundedRect: bodyRect,
            xRadius: 2.2 * unit,
            yRadius: 2.2 * unit
        )

        AdaptiveChrome.subtleFill.setFill()
        bodyPath.fill()

        let inkPath = NSBezierPath()
        let inset = 0.75 * unit
        let inkBottom = bodyRect.minY + inset
        let inkLeft = bodyRect.minX + inset
        let inkRight = bodyRect.maxX - inset
        let inkTop = bodyRect.minY + bodyRect.height * 0.58
        inkPath.move(to: NSPoint(x: inkLeft, y: inkBottom))
        inkPath.line(to: NSPoint(x: inkLeft, y: inkTop))
        inkPath.curve(
            to: NSPoint(x: inkRight, y: inkTop - 0.2 * unit),
            controlPoint1: NSPoint(x: bodyRect.minX + bodyRect.width * 0.36, y: inkTop + 1.15 * unit),
            controlPoint2: NSPoint(x: bodyRect.minX + bodyRect.width * 0.62, y: inkTop - 1.05 * unit)
        )
        inkPath.line(to: NSPoint(x: inkRight, y: inkBottom))
        inkPath.close()

        NSGraphicsContext.current?.saveGraphicsState()
        bodyPath.addClip()
        color.setFill()
        inkPath.fill()
        NSGraphicsContext.current?.restoreGraphicsState()

        let neckRect = rect(7.0, 12.7, 4.0, 2.0)
        let neckPath = NSBezierPath(roundedRect: neckRect, xRadius: 0.7 * unit, yRadius: 0.7 * unit)
        NSColor.secondaryLabelColor.setFill()
        neckPath.fill()

        let capRect = rect(6.2, 14.2, 5.6, 1.8)
        let capPath = NSBezierPath(roundedRect: capRect, xRadius: 0.8 * unit, yRadius: 0.8 * unit)
        NSColor.labelColor.setFill()
        capPath.fill()

        let highlight = NSBezierPath()
        highlight.move(to: NSPoint(x: bodyRect.minX + 2.5 * unit, y: bodyRect.minY + 2.1 * unit))
        highlight.line(to: NSPoint(x: bodyRect.minX + 2.5 * unit, y: bodyRect.maxY - 2.3 * unit))
        NSColor.quaternaryLabelColor.setStroke()
        highlight.lineWidth = 1
        highlight.lineCapStyle = .round
        highlight.stroke()

        NSColor.secondaryLabelColor.setStroke()
        bodyPath.lineWidth = 1
        bodyPath.stroke()

        AdaptiveChrome.border.setStroke()
        capPath.lineWidth = 0.6
        capPath.stroke()
    }
}

// MARK: - HUD Slider

final class HUDSlider: NSControl {
    var usesOpacityTrack = false
    var minValue: Double
    var maxValue: Double
    var onEditingBegan: (() -> Void)?
    var onEditingEnded: (() -> Void)?

    override var doubleValue: Double {
        get { value }
        set { setValue(newValue, notify: false) }
    }

    override var isEnabled: Bool {
        didSet {
            if !isEnabled {
                isDragging = false
            }
            needsDisplay = true
        }
    }

    private var value: Double
    private var isDragging = false {
        didSet { needsDisplay = true }
    }

    static let preferredHeight: CGFloat = 24
    private let trackLeftHeight: CGFloat = 5
    private let trackRightHeight: CGFloat = 14
    private let trackCornerRadius: CGFloat = 3
    private let knobHeight: CGFloat = 20
    private let knobMinWidth: CGFloat = 34
    private let knobHorizontalPadding: CGFloat = 12
    private let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)

    init(
        frame: NSRect = .zero,
        value: Double,
        minValue: Double,
        maxValue: Double,
        target: AnyObject?,
        action: Selector?
    ) {
        self.minValue = minValue
        self.maxValue = maxValue
        self.value = min(max(value, minValue), maxValue)
        super.init(frame: frame)
        self.target = target
        self.action = action
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.preferredHeight)
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isEnabled }

    override func draw(_ dirtyRect: NSRect) {
        let enabledAlpha: CGFloat = isEnabled ? 1 : 0.35
        let trackRect = currentTrackRect
        if usesOpacityTrack {
            drawOpacityTrack(in: trackRect)
            return
        }
        let trackPath = trapezoidPath(
            in: trackRect,
            leftHeight: trackLeftHeight,
            rightHeight: trackRightHeight
        )
        AdaptiveChrome.subtleFill.withAlphaComponent(enabledAlpha).setFill()
        trackPath.fill()

        let knobCenterX = trackRect.minX + normalizedValue * trackRect.width
        if knobCenterX > trackRect.minX {
            let fraction = normalizedValue
            let fillRightHeight = interpolatedTrackHeight(at: fraction)
            let fillPath = trapezoidPath(
                in: NSRect(
                    x: trackRect.minX,
                    y: trackRect.minY,
                    width: knobCenterX - trackRect.minX,
                    height: trackRect.height
                ),
                leftHeight: trackLeftHeight,
                rightHeight: fillRightHeight
            )
            accentGreen.withAlphaComponent(0.18 * enabledAlpha).setFill()
            fillPath.fill()
        }

        AdaptiveChrome.border.withAlphaComponent(enabledAlpha).setStroke()
        trackPath.lineWidth = 1.5
        trackPath.stroke()

        let knobWidth = currentKnobWidth
        let knobRect = NSRect(
            x: knobCenterX - knobWidth / 2,
            y: floor(bounds.midY - knobHeight / 2),
            width: knobWidth,
            height: knobHeight
        )
        let knobPath = NSBezierPath(
            roundedRect: knobRect,
            xRadius: knobHeight / 2,
            yRadius: knobHeight / 2
        )
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24 * enabledAlpha)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.controlBackgroundColor.withAlphaComponent(enabledAlpha).setFill()
        knobPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        AdaptiveChrome.border.withAlphaComponent(enabledAlpha).setStroke()
        knobPath.lineWidth = 0.6
        knobPath.stroke()

        drawValue(in: knobRect, enabledAlpha: enabledAlpha)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        window?.makeFirstResponder(self)
        isDragging = true
        onEditingBegan?()
        updateValue(with: event, notify: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        updateValue(with: event, notify: isContinuous)
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else {
            isDragging = false
            return
        }
        updateValue(with: event, notify: true)
        isDragging = false
        onEditingEnded?()
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        let fineStep = max((maxValue - minValue) / 100, 0.1)
        let coarseStep = max((maxValue - minValue) / 20, fineStep)
        let step = event.modifierFlags.contains(.shift) ? coarseStep : fineStep
        switch Int(event.keyCode) {
        case kVK_LeftArrow, kVK_DownArrow:
            onEditingBegan?()
            setValue(value - step, notify: true)
            onEditingEnded?()
        case kVK_RightArrow, kVK_UpArrow:
            onEditingBegan?()
            setValue(value + step, notify: true)
            onEditingEnded?()
        default:
            super.keyDown(with: event)
        }
    }

    private var normalizedValue: CGFloat {
        guard maxValue > minValue else { return 0 }
        return CGFloat((value - minValue) / (maxValue - minValue))
    }

    private var currentKnobWidth: CGFloat {
        if usesOpacityTrack { return 10 }
        let samples = [
            displayText(for: minValue),
            displayText(for: maxValue),
            displayText(for: value),
        ]
        let maxWidth = samples
            .map { ceil(($0 as NSString).size(withAttributes: [.font: valueFont]).width) }
            .max() ?? 0
        return max(knobMinWidth, maxWidth + knobHorizontalPadding)
    }

    private var currentTrackRect: NSRect {
        let knobWidth = currentKnobWidth
        return NSRect(
            x: knobWidth / 2 - (usesOpacityTrack ? 0.5 : 0),
            y: floor(bounds.midY - trackRightHeight / 2),
            width: max(1, bounds.width - knobWidth + (usesOpacityTrack ? 2 : 0)),
            height: trackRightHeight
        )
    }

    private func drawOpacityTrack(in rect: NSRect) {
        let center = bounds.midY
        let selectedX = rect.minX + normalizedValue * rect.width
        let trackColor = NSColor(srgbRed: 222 / 255, green: 224 / 255, blue: 227 / 255, alpha: 1)
        trackColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: rect.minX, y: center - 1, width: rect.width, height: 2),
                     xRadius: 1, yRadius: 1).fill()
        if selectedX > rect.minX {
            feishuBlue.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.minX, y: center - 1, width: selectedX - rect.minX, height: 2),
                         xRadius: 1, yRadius: 1).fill()
        }
        for fraction in [CGFloat(0), 0.5, 1] {
            let x = rect.minX + fraction * rect.width
            (fraction <= normalizedValue ? feishuBlue : trackColor).setFill()
            NSBezierPath(ovalIn: NSRect(x: x - 2.5, y: center - 2.5, width: 5, height: 5)).fill()
        }
        let knob = NSBezierPath(ovalIn: NSRect(x: selectedX - 4, y: center - 4, width: 8, height: 8))
        NSColor.white.setFill()
        knob.fill()
        feishuBlue.setStroke()
        knob.lineWidth = 1.5
        knob.stroke()
    }

    private func updateValue(with event: NSEvent, notify: Bool) {
        let point = convert(event.locationInWindow, from: nil)
        let trackRect = currentTrackRect
        let normalized = max(0, min(1, (point.x - trackRect.minX) / trackRect.width))
        setValue(minValue + Double(normalized) * (maxValue - minValue), notify: notify)
    }

    private func setValue(_ newValue: Double, notify: Bool) {
        value = min(max(newValue, minValue), maxValue)
        needsDisplay = true
        if notify, let action {
            sendAction(action, to: target)
        }
    }

    private func trapezoidPath(in rect: NSRect, leftHeight: CGFloat, rightHeight: CGFloat) -> NSBezierPath {
        let leftHalf = leftHeight / 2
        let rightHalf = rightHeight / 2
        return roundedPolygonPath(
            points: [
                NSPoint(x: rect.minX, y: rect.midY + leftHalf),
                NSPoint(x: rect.maxX, y: rect.midY + rightHalf),
                NSPoint(x: rect.maxX, y: rect.midY - rightHalf),
                NSPoint(x: rect.minX, y: rect.midY - leftHalf),
            ],
            radius: trackCornerRadius
        )
    }

    private func roundedPolygonPath(points: [NSPoint], radius: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        guard points.count > 2, radius > 0 else {
            if let first = points.first {
                path.move(to: first)
                for point in points.dropFirst() {
                    path.line(to: point)
                }
                path.close()
            }
            return path
        }

        for index in points.indices {
            let current = points[index]
            let previous = points[(index - 1 + points.count) % points.count]
            let next = points[(index + 1) % points.count]
            let previousVector = CGVector(dx: previous.x - current.x, dy: previous.y - current.y)
            let nextVector = CGVector(dx: next.x - current.x, dy: next.y - current.y)
            let previousLength = hypot(previousVector.dx, previousVector.dy)
            let nextLength = hypot(nextVector.dx, nextVector.dy)
            guard previousLength > 0, nextLength > 0 else { continue }

            let cornerDistance = min(radius, previousLength / 2, nextLength / 2)
            let start = NSPoint(
                x: current.x + previousVector.dx / previousLength * cornerDistance,
                y: current.y + previousVector.dy / previousLength * cornerDistance
            )
            let end = NSPoint(
                x: current.x + nextVector.dx / nextLength * cornerDistance,
                y: current.y + nextVector.dy / nextLength * cornerDistance
            )

            if index == points.startIndex {
                path.move(to: start)
            } else {
                path.line(to: start)
            }
            path.curve(to: end, controlPoint1: current, controlPoint2: current)
        }
        path.close()
        return path
    }

    private func interpolatedTrackHeight(at fraction: CGFloat) -> CGFloat {
        trackLeftHeight + (trackRightHeight - trackLeftHeight) * max(0, min(1, fraction))
    }

    private func drawValue(in rect: NSRect, enabledAlpha: CGFloat) {
        let text = displayText(for: value)
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: valueFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(enabledAlpha),
            ]
        )
        let textSize = attributed.size()
        let textRect = NSRect(
            x: floor(rect.midX - textSize.width / 2),
            y: floor(rect.midY - textSize.height / 2),
            width: ceil(textSize.width),
            height: ceil(textSize.height)
        )
        attributed.draw(in: textRect)
    }

    private func displayText(for rawValue: Double) -> String {
        "\(Int(rawValue.rounded()))"
    }
}

private final class ShapeFillModeSegmentedControl: NSView {
    static let preferredHeight: CGFloat = 24
    private static let minSegmentWidth: CGFloat = 54
    private static let segmentHorizontalPadding: CGFloat = 18
    private static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let modes = ShapeFillMode.allCases

    var selectedMode: ShapeFillMode {
        didSet { needsDisplay = true }
    }
    var onSelect: ((ShapeFillMode) -> Void)?

    init(frame: NSRect, selectedMode: ShapeFillMode) {
        self.selectedMode = selectedMode
        super.init(frame: frame)
        toolTip = "\(L10n.shapeFillEffect) (F)"
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func preferredWidth() -> CGFloat {
        segmentWidths().reduce(0, +)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let mode = mode(atX: point.x) else { return }
        selectedMode = mode
        onSelect?(mode)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let background = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        AdaptiveChrome.cardBackground.setFill()
        background.fill()

        let widths = Self.segmentWidths()
        var x = rect.minX
        for (index, mode) in Self.modes.enumerated() {
            let width = widths[index]
            let segmentRect = NSRect(x: x, y: rect.minY, width: width, height: rect.height)
            if mode == selectedMode {
                let selected = NSBezierPath(roundedRect: segmentRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
                accentGreen.setFill()
                selected.fill()
            } else if index > 0 {
                AdaptiveChrome.separator.setStroke()
                let sep = NSBezierPath()
                sep.move(to: NSPoint(x: x, y: rect.minY + 4))
                sep.line(to: NSPoint(x: x, y: rect.maxY - 4))
                sep.lineWidth = 1
                sep.stroke()
            }
            drawTitle(for: mode, in: segmentRect)
            x += width
        }

        AdaptiveChrome.border.setStroke()
        background.lineWidth = 1
        background.stroke()
    }

    private static func segmentWidths() -> [CGFloat] {
        modes.map { mode in
            let textWidth = ceil((title(for: mode) as NSString).size(withAttributes: [.font: font]).width)
            return max(minSegmentWidth, textWidth + segmentHorizontalPadding)
        }
    }

    private static func title(for mode: ShapeFillMode) -> String {
        switch mode {
        case .none: return L10n.shapeFillNone
        case .opaque: return L10n.shapeFillOpaque
        case .translucent: return L10n.shapeFillTranslucent
        }
    }

    private func mode(atX targetX: CGFloat) -> ShapeFillMode? {
        let widths = Self.segmentWidths()
        var x: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if targetX >= x && targetX <= x + width {
                return Self.modes[index]
            }
            x += width
        }
        return nil
    }

    private func drawTitle(for mode: ShapeFillMode, in rect: NSRect) {
        let selected = mode == selectedMode
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.font,
            .foregroundColor: selected ? NSColor.white : NSColor.labelColor,
        ]
        let title = Self.title(for: mode) as NSString
        let size = title.size(withAttributes: attributes)
        let point = NSPoint(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2
        )
        title.draw(at: point, withAttributes: attributes)
    }
}

private final class ShapeStrokeStyleButtonView: StyleOptionView {
    let style: ShapeStrokeStyle
    let previewShape: ShapeStrokePreviewShape
    var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    init(frame: NSRect, style: ShapeStrokeStyle, previewShape: ShapeStrokePreviewShape, isSelected: Bool) {
        self.style = style
        self.previewShape = previewShape
        self.isSelected = isSelected
        super.init(frame: frame)
        switch style {
        case .standard:
            hoverTip = previewShape == .rectangle ? L10n.tipRectangle : L10n.tipEllipse
        case .rounded:
            hoverTip = L10n.shapeStyleRounded
        case .handDrawn:
            hoverTip = L10n.shapeStyleHandDrawn
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let color = isSelected ? accentGreen : NSColor.secondaryLabelColor

        if isSelected {
            let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
            accentGreen.withAlphaComponent(0.12).setFill()
            bg.fill()
        }

        switch style {
        case .standard:
            drawStandardIcon(color: color)
        case .rounded:
            switch previewShape {
            case .rectangle:
                drawRoundedRectangleIcon(color: color)
            case .ellipse:
                drawStandardIcon(color: color)
            }
        case .handDrawn:
            switch previewShape {
            case .rectangle:
                drawHandDrawnRectangleIcon(color: color)
            case .ellipse:
                drawHandDrawnCircleIcon(color: color)
            }
        }
    }

    private func drawStandardIcon(color: NSColor) {
        color.setStroke()
        switch previewShape {
        case .rectangle:
            let rect = bounds.insetBy(dx: 6, dy: 4.5)
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 1.9
            path.stroke()
        case .ellipse:
            let side = min(bounds.width, bounds.height) - 8
            let rect = NSRect(
                x: bounds.midX - side / 2,
                y: bounds.midY - side / 2,
                width: side,
                height: side
            )
            let path = NSBezierPath(ovalIn: rect)
            path.lineWidth = 1.9
            path.stroke()
        }
    }

    private func drawRoundedRectangleIcon(color: NSColor) {
        color.setStroke()
        let rect = bounds.insetBy(dx: 6, dy: 4.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 4.3, yRadius: 4.3)
        path.lineWidth = 1.9
        path.stroke()
    }

    private func drawHandDrawnRectangleIcon(color: NSColor) {
        NSGraphicsContext.current?.cgContext.setShouldAntialias(true)

        let outerRect = bounds.insetBy(dx: 4.4, dy: 3.4)
        let innerRect = NSRect(
            x: outerRect.minX + 4.2,
            y: outerRect.minY + 3.2,
            width: outerRect.width - 7.4,
            height: outerRect.height - 5.5
        )
        let outerRadius: CGFloat = 5.2
        let innerRadius: CGFloat = 2.6
        let outer = NSBezierPath(roundedRect: outerRect, xRadius: outerRadius, yRadius: outerRadius)
        let inner = NSBezierPath(roundedRect: innerRect, xRadius: innerRadius, yRadius: innerRadius)
        fillHandDrawnPreviewRing(outer: outer, inner: inner, color: color)
    }

    private func drawHandDrawnCircleIcon(color: NSColor) {
        NSGraphicsContext.current?.cgContext.setShouldAntialias(true)

        let outerRect = NSRect(
            x: bounds.midX - 9.4,
            y: bounds.midY - 6.9,
            width: 18.8,
            height: 13.8
        )
        let innerRect = NSRect(
            x: outerRect.minX + 3.0,
            y: outerRect.minY + 2.35,
            width: outerRect.width - 5.7,
            height: outerRect.height - 5.25
        )
        let outer = NSBezierPath(ovalIn: outerRect)
        let inner = NSBezierPath(ovalIn: innerRect)
        fillHandDrawnPreviewRing(outer: outer, inner: inner, color: color)
    }

    private func fillHandDrawnPreviewRing(outer: NSBezierPath, inner: NSBezierPath, color: NSColor) {
        let shape = NSBezierPath()
        shape.append(outer)
        shape.append(inner)
        shape.windingRule = .evenOdd
        color.setFill()
        shape.fill()
    }
}

// MARK: - HUD Checkbox

private final class FontSizeMenuView: NSView {
    private static let sizes = [12, 16, 24, 36, 48, 60, 72, 96]
    private static let rowHeight: CGFloat = 30
    private static let rowInset: CGFloat = 4
    static let preferredHeight = CGFloat(sizes.count) * rowHeight + 2 * rowInset

    private let selectedSize: Int
    private var highlightedRow: Int?
    private let itemFont = NSFont.systemFont(ofSize: 14)
    var onChoose: ((Int) -> Void)?

    init(frame: NSRect, selectedSize: Int) {
        self.selectedSize = selectedSize
        super.init(frame: frame)
        setAccessibilityRole(.menu)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        ))
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.12
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), point.y >= Self.rowInset else { return nil }
        let index = Int((point.y - Self.rowInset) / Self.rowHeight)
        return Self.sizes.indices.contains(index) ? index : nil
    }

    override func mouseMoved(with event: NSEvent) {
        highlightedRow = row(at: event)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        highlightedRow = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        highlightedRow = row(at: event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let row = row(at: event) else { return }
        onChoose?(Self.sizes[row])
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let index = highlightedRow ?? Self.sizes.firstIndex(of: selectedSize) ?? 0
        switch event.keyCode {
        case 125: highlightedRow = min(index + 1, Self.sizes.count - 1)
        case 126: highlightedRow = max(index - 1, 0)
        case 36, 76: onChoose?(Self.sizes[index])
        default: return false
        }
        needsDisplay = true
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        NSColor.white.setFill()
        rim.fill()
        NSColor(srgbRed: 222 / 255, green: 224 / 255, blue: 226 / 255, alpha: 1).setStroke()
        rim.lineWidth = 1
        rim.stroke()

        let selectedColor = ToolbarItemID.text.selectedColor
        for (index, size) in Self.sizes.enumerated() {
            let y = Self.rowInset + CGFloat(index) * Self.rowHeight
            if highlightedRow == index {
                selectedColor.withAlphaComponent(0.08).setFill()
                NSRect(x: 3, y: y, width: bounds.width - 6, height: Self.rowHeight).fill()
            }
            let selected = size == selectedSize
            let attrs: [NSAttributedString.Key: Any] = [
                .font: itemFont,
                .foregroundColor: selected ? selectedColor : toolbarIconGray
            ]
            let label = "\(size)pt" as NSString
            let h = label.size(withAttributes: attrs).height
            label.draw(at: NSPoint(x: 12, y: y + (Self.rowHeight - h) / 2), withAttributes: attrs)
            if selected {
                let tickAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: selectedColor
                ]
                let tick = "✓" as NSString
                let tickSize = tick.size(withAttributes: tickAttrs)
                tick.draw(
                    at: NSPoint(x: bounds.width - 15 - tickSize.width, y: y + (Self.rowHeight - tickSize.height) / 2),
                    withAttributes: tickAttrs
                )
            }
        }
    }
}

/// Font-size menu in the compact text and label options.
private final class HUDPopupButton: NSButton {
    private let labelFont = NSFont.systemFont(ofSize: 14)
    private let horizontalPad: CGFloat = 11
    private let chevronSize: CGFloat = 13.5
    private let chevronCenterInset: CGFloat = 18
    private let chevronGap: CGFloat = 6

    var hoverTip: String?
    var isMenuExpanded = false {
        didSet { needsDisplay = true }
    }

    var titleText: String = "" {
        didSet {
            hoverTip = titleText
            setAccessibilityValue(titleText)
            needsDisplay = true
        }
    }

    private var hoverTrackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet { needsDisplay = true }
    }

    init(frame frameRect: NSRect, target: AnyObject?, action: Selector?) {
        super.init(frame: frameRect)
        self.title = ""
        self.target = target
        self.action = action
        setButtonType(.momentaryChange)
        bezelStyle = .regularSquare
        isBordered = false
        wantsLayer = true
        (cell as? NSButtonCell)?.highlightsBy = []
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        guard !isMenuExpanded, let tip = hoverTip, !tip.isEmpty, let window else { return }
        let frameOnScreen = window.convertToScreen(convert(bounds, to: nil))
        ToolTipWindow.show(text: tip, anchor: frameOnScreen)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        ToolTipWindow.hide()
    }

    override func mouseDown(with event: NSEvent) {
        ToolTipWindow.hide()
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ToolTipWindow.hide() }
    }

    override func draw(_ dirtyRect: NSRect) {
        let emphasized = isHovering || isHighlighted
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)

        (emphasized ? NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1) : .white).setFill()
        box.fill()
        let border = isMenuExpanded
            ? ToolbarItemID.text.selectedColor
            : NSColor(srgbRed: 208 / 255, green: 211 / 255, blue: 214 / 255, alpha: 1)
        border.setStroke()
        box.lineWidth = 1
        box.stroke()

        let foreground = toolbarIconGray.withAlphaComponent(isEnabled ? 1 : 0.35)
        let chevronCenterX = bounds.maxX - chevronCenterInset
        let halfChevron = chevronSize / 2
        let chevronColor = NSColor(
            srgbRed: 100 / 255, green: 106 / 255, blue: 115 / 255, alpha: isEnabled ? 1 : 0.35
        )
        let chevron = FeishuVectorIcon.image("iconDownBoldScreenshotOutlined", size: chevronSize, color: chevronColor)
        NSGraphicsContext.saveGraphicsState()
        if isMenuExpanded, let context = NSGraphicsContext.current?.cgContext {
            context.translateBy(x: 0, y: bounds.midY * 2)
            context.scaleBy(x: 1, y: -1)
        }
        chevron.draw(in: NSRect(x: chevronCenterX - halfChevron, y: bounds.midY - halfChevron,
                               width: chevronSize, height: chevronSize),
                     from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributed = NSAttributedString(
            string: titleText,
            attributes: [
                .font: labelFont,
                .foregroundColor: foreground,
                .paragraphStyle: paragraph,
            ]
        )
        let textHeight = ceil(attributed.size().height)
        let textRect = NSRect(
            x: horizontalPad,
            y: floor(bounds.midY - textHeight / 2),
            width: max(0, chevronCenterX - halfChevron - chevronGap - horizontalPad),
            height: textHeight
        )
        attributed.draw(in: textRect)
    }
}

private final class HUDCheckboxButton: NSButton {
    private let label: String
    private let labelFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private let boxSize: CGFloat = 16

    init(frame: NSRect, title: String, target: AnyObject?, action: Selector?) {
        self.label = title
        super.init(frame: frame)
        self.title = ""
        self.target = target
        self.action = action
        setButtonType(.toggle)
        bezelStyle = .regularSquare
        isBordered = false
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let enabledAlpha: CGFloat = isEnabled ? 1 : 0.35
        let boxRect = NSRect(
            x: 0,
            y: floor(bounds.midY - boxSize / 2),
            width: boxSize,
            height: boxSize
        )
        let boxPath = NSBezierPath(roundedRect: boxRect, xRadius: 4, yRadius: 4)

        if state == .on {
            accentGreen.withAlphaComponent(enabledAlpha).setFill()
        } else {
            AdaptiveChrome.subtleFill
                .withAlphaComponent((isHighlighted ? 1.0 : 0.72) * enabledAlpha)
                .setFill()
        }
        boxPath.fill()

        AdaptiveChrome.border.withAlphaComponent(enabledAlpha).setStroke()
        boxPath.lineWidth = 1
        boxPath.stroke()

        if state == .on {
            let check = NSBezierPath()
            check.move(to: NSPoint(x: boxRect.minX + 4.0, y: boxRect.midY + 0.5))
            check.line(to: NSPoint(x: boxRect.minX + 7.0, y: boxRect.midY + 3.5))
            check.line(to: NSPoint(x: boxRect.maxX - 3.5, y: boxRect.midY - 4.0))
            check.lineWidth = 2
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            NSColor(white: 0.08, alpha: enabledAlpha).setStroke()
            check.stroke()
        }

        let attributed = NSAttributedString(
            string: label,
            attributes: [
                .font: labelFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(enabledAlpha),
            ]
        )
        let textSize = attributed.size()
        let textRect = NSRect(
            x: boxRect.maxX + 8,
            y: floor(bounds.midY - textSize.height / 2),
            width: max(0, bounds.width - boxRect.maxX - 8),
            height: ceil(textSize.height)
        )
        attributed.draw(in: textRect)
    }
}

// MARK: - Selection Chrome Overlay

/// Sits above the editor's `canvasScrollView` (so the dashed border + handles
/// stay visible even when beautify expands the canvas frame with a gradient
/// background). Empty space falls through; only handle hits are claimed, and
/// they drive `SelectionView`'s external resize API so the rest of the editor
/// reuses the existing resize → relayout pipeline.
final class SelectionChromeOverlay: NSView {
    weak var selectionView: SelectionView?

    private(set) var selectionRectInView: NSRect = .zero
    private(set) var isActiveAndVisible: Bool = false

    private let handleSize: CGFloat = 8
    private let handleHitSize: CGFloat = 12
    private let borderWidth: CGFloat = 1
    private var showsResizeHandles = false

    private var dragHandle: SelectionView.HandlePosition?
    private var dragOriginalRect: NSRect = .zero

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(rect: NSRect, active: Bool, showsResizeHandles: Bool) {
        let changed = rect != selectionRectInView || active != isActiveAndVisible
            || showsResizeHandles != self.showsResizeHandles
        selectionRectInView = rect
        isActiveAndVisible = active
        self.showsResizeHandles = showsResizeHandles
        if changed {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard isActiveAndVisible, showsResizeHandles else { return }
        let positions = SelectionView.handlePositions(for: selectionRectInView)
        for (index, handle) in SelectionView.HandlePosition.allCases.enumerated() {
            let position = positions[index]
            let cursorRect = NSRect(
                x: position.x - handleHitSize / 2,
                y: position.y - handleHitSize / 2,
                width: handleHitSize,
                height: handleHitSize
            ).intersection(bounds)
            if !cursorRect.isNull {
                addCursorRect(
                    cursorRect,
                    cursor: SelectionView.cursorForHandle(handle)
                )
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isActiveAndVisible, showsResizeHandles else { return nil }
        // `point` is in the superview's coordinate space.
        let local = convert(point, from: superview)
        guard SelectionView.hitTestHandle(
            point: local,
            rect: selectionRectInView,
            hitSize: handleHitSize
        ) != nil else {
            return nil
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let handle = SelectionView.hitTestHandle(
            point: point,
            rect: selectionRectInView,
            hitSize: handleHitSize
        ) else { return }
        dragHandle = handle
        dragOriginalRect = selectionRectInView
        SelectionView.setCursorForHandle(handle)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let handle = dragHandle, let selectionView else { return }
        SelectionView.setCursorForHandle(handle)
        let point = convert(event.locationInWindow, from: nil)
        selectionView.resizeByExternalDrag(
            handle: handle,
            originalRect: dragOriginalRect,
            currentPoint: point
        )
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer {
            dragHandle = nil
            updateCursor(at: point)
        }
        guard dragHandle != nil, let selectionView else { return }
        selectionView.finalizeExternalResize()
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    private func updateCursor(at point: NSPoint) {
        guard isActiveAndVisible, showsResizeHandles else { return }
        if let handle = SelectionView.hitTestHandle(
            point: point,
            rect: selectionRectInView,
            hitSize: handleHitSize
        ) {
            SelectionView.setCursorForHandle(handle)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isActiveAndVisible,
              selectionRectInView.width > 0,
              selectionRectInView.height > 0,
              let context = NSGraphicsContext.current?.cgContext
        else { return }

        let rect = selectionRectInView
        context.saveGState()
        defer { context.restoreGState() }

        context.setStrokeColor(selectionOutlineBlue.cgColor)
        context.setLineWidth(borderWidth)
        context.stroke(rect)
        guard showsResizeHandles || dragHandle != nil else { return }

        for pos in SelectionView.handlePositions(for: rect) {
            let handleRect = NSRect(
                x: pos.x - handleSize / 2,
                y: pos.y - handleSize / 2,
                width: handleSize,
                height: handleSize
            )
            context.setFillColor(selectionHandleBlue.cgColor)
            context.fillEllipse(in: handleRect)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1)
            context.strokeEllipse(in: handleRect.insetBy(dx: 0.5, dy: 0.5))
        }

        // The SelectionView draws its own size label underneath, but the
        // editor image/beautify frame covers it. Re-draw it here, above the
        // frame, preserving the original-pixel label used by fixed images.
        SelectionView.drawSizeLabel(
            context: context,
            rect: rect,
            text: selectionView?.selectionSizeLabelOverride
        )
    }
}
