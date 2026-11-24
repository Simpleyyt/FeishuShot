import AppKit

private enum MagnifierLensPanelLayout {
    static let panelWidth: CGFloat = 131
    static let infoRowCount = 4
    static let infoRowHeight: CGFloat = 18
    static let infoVerticalInset: CGFloat = 4
}

/// Cursor-adjacent magnifier color picker shown on the overlay's idle state.
///
/// Replaces the legacy "drag to screenshot" cursor chip while the user has not
/// yet started dragging a selection rectangle. Displays absolute desktop
/// coordinates, a magnification of the pixel neighborhood around the cursor,
/// and the current pixel value in either HEX or RGB. Listens for mouse-move
/// events to follow the cursor but never blocks input. Visual values are read
/// from `Defaults`, whose fallback values define the built-in lens style.
final class MagnifierLensPanelWindow: NSPanel {

    enum Format: String {
        case hex
        case rgb

        func string(for sample: Sample) -> String {
            switch self {
            case .hex: return String(format: "#%02X%02X%02X", sample.r, sample.g, sample.b)
            case .rgb: return "\(sample.r),\(sample.g),\(sample.b)"
            }
        }
    }

    /// Single-pixel sRGB sample. Channels are 0-255 integers.
    struct Sample: Equatable {
        let r: Int
        let g: Int
        let b: Int

        var color: NSColor {
            NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
    }

    private static let edgeMargin: CGFloat = 8

    private static func computePanelSize() -> NSSize {
        let infoRows = MagnifierLensPanelLayout.infoRowCount
        let infoHeight = CGFloat(infoRows) * MagnifierLensPanelLayout.infoRowHeight
            + MagnifierLensPanelLayout.infoVerticalInset * 2
        let width = MagnifierLensPanelLayout.panelWidth
        let height = width + infoHeight
        return NSSize(width: ceil(width), height: ceil(height))
    }

    private let lensView: MagnifierLensPanelView
    private var mouseMonitor: Any?
    private let panelSize: NSSize

    init() {
        let size = Self.computePanelSize()
        self.panelSize = size
        self.lensView = MagnifierLensPanelView(frame: NSRect(origin: .zero, size: size))
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver + 1
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        sharingType = .readOnly  // .none left the lens invisible on some Macs
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = lensView
    }

    deinit {
        stopTracking()
    }

    /// Only one lens may exist at a time; a leftover one would stay on screen as a blank panel.
    private static weak var current: MagnifierLensPanelWindow?

    func show() {
        if let old = Self.current, old !== self { old.dismiss() }
        Self.current = self
        orderFrontRegardless()
        updatePosition()
        startTracking()
    }

    func dismiss() {
        stopTracking()
        orderOut(nil)
    }

    func update(
        snapshot: CGImage?,
        screenFrame: NSRect,
        mouseLocation: NSPoint,
        format: Format
    ) {
        guard let snapshot else {
            // No frozen screen yet (or no Screen Recording permission): show nothing rather than an empty panel.
            lensView.clear()
            orderOut(nil)
            return
        }
        if !isVisible { orderFrontRegardless() }
        let pixelPoint = MagnifierLensPanelSampler.pixelCoordinate(
            globalPoint: mouseLocation,
            screenFrame: screenFrame,
            snapshotSize: CGSize(width: snapshot.width, height: snapshot.height)
        )
        let sample = MagnifierLensPanelSampler.sample(image: snapshot, at: pixelPoint)
            ?? Sample(r: 0, g: 0, b: 0)
        lensView.update(
            sample: sample,
            pixelPoint: pixelPoint,
            mouseLocation: mouseLocation,
            snapshot: snapshot,
            screenFrame: screenFrame,
            format: format
        )
        updatePosition()
    }

    func setFormat(_ format: Format) {
        lensView.format = format
    }

    func refreshDisplay() {
        lensView.needsDisplay = true
    }

    /// Returns the current sample and pixel location the lens is displaying.
    /// Used by the overlay controller to perform the actual copy on ⌘+C.
    var currentSample: Sample? { lensView.currentSample }
    var currentPixelPoint: CGPoint { lensView.currentPixelPoint }

    // MARK: - Position tracking

    private func startTracking() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.updatePosition()
            return event
        }
    }

    private func stopTracking() {
        if let m = mouseMonitor {
            NSEvent.removeMonitor(m)
            mouseMonitor = nil
        }
    }

    private func updatePosition() {
        let loc = NSEvent.mouseLocation
        let offsetX = CGFloat(Defaults.magnifierLensPanelOffsetX)
        let offsetY = CGFloat(Defaults.magnifierLensPanelOffsetY)
        // Default: panel sits directly below the cursor. AppKit panel origin
        // is the bottom-left corner, so panel.top = origin.y + height →
        // origin.y = cursor.y - offsetY - height.
        var origin = NSPoint(
            x: loc.x + offsetX,
            y: loc.y - offsetY - panelSize.height
        )
        if let screen = NSScreen.screens.first(where: { screen in
            let f = screen.frame
            return loc.x >= f.minX && loc.x <= f.maxX
                && loc.y >= f.minY && loc.y <= f.maxY
        }) {
            let frame = screen.frame
            let panelRight = origin.x + panelSize.width
            if panelRight > frame.maxX - Self.edgeMargin {
                origin.x = loc.x - offsetX - panelSize.width
            }
            if origin.y < frame.minY + Self.edgeMargin {
                origin.y = loc.y + offsetY
            }
        }
        setFrameOrigin(origin)
    }
}

/// Pure helpers for reading a single pixel from a `CGImage` and mapping a
/// global mouse location onto the image's coordinate space. Kept as a free
/// namespace so unit tests can exercise them without an `NSPanel`.
enum MagnifierLensPanelSampler {

    /// Maps an AppKit global mouse location (y-up) onto the CGImage coordinate
    /// space (y-down) of the supplied snapshot, accounting for the screen's
    /// pixel-to-point scale factor.
    static func pixelCoordinate(
        globalPoint: NSPoint,
        screenFrame: NSRect,
        snapshotSize: CGSize
    ) -> CGPoint {
        let scaleX = snapshotSize.width / max(screenFrame.width, 1)
        let scaleY = snapshotSize.height / max(screenFrame.height, 1)
        // Feishu reads the first backing pixel of the logical point under
        // the cursor. A half-point move at 2× stays in that same point.
        let logicalX = floor(globalPoint.x - screenFrame.minX)
        let logicalY = floor(screenFrame.maxY - globalPoint.y)
        let xInScreen = floor(logicalX * scaleX)
        let yInScreenFromTop = floor(logicalY * scaleY)
        let maxX = max(0, snapshotSize.width - 1)
        let maxY = max(0, snapshotSize.height - 1)
        return CGPoint(
            x: min(max(0, xInScreen), maxX),
            y: min(max(0, yInScreenFromTop), maxY)
        )
    }

    /// Samples a single pixel from `image` at `point` (CGImage coords). Returns
    /// `nil` if the point lies outside the image bounds or the context cannot
    /// be allocated.
    static func sample(image: CGImage, at point: CGPoint) -> MagnifierLensPanelWindow.Sample? {
        guard point.x >= 0, point.y >= 0,
              point.x < CGFloat(image.width),
              point.y < CGFloat(image.height) else {
            return nil
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel
        var pixelData = [UInt8](repeating: 0, count: bytesPerRow)

        guard let context = CGContext(
            data: &pixelData,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Position the target pixel so it exactly covers the 1×1 output
        // context. `interpolationQuality = .none` avoids edge rows blending
        // with adjacent or transparent pixels.
        context.interpolationQuality = .none
        let drawRect = CGRect(
            x: -point.x,
            y: 1 + point.y - CGFloat(image.height),
            width: CGFloat(image.width),
            height: CGFloat(image.height)
        )
        context.draw(image, in: drawRect)

        return MagnifierLensPanelWindow.Sample(
            r: Int(pixelData[0]),
            g: Int(pixelData[1]),
            b: Int(pixelData[2])
        )
    }

    /// Picks the dark- or light-mode background color according to the user's
    /// `followSystemAppearance` preference. Pass `effectiveAppearance` from
    /// the view that needs to draw so this works regardless of AppKit quirks.
    static func backgroundColor(forAppearance appearance: NSAppearance) -> NSColor {
        if Defaults.magnifierLensPanelFollowSystemAppearance {
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark]) == .darkAqua
            return isDark ? darkBackgroundColor() : lightBackgroundColor()
        }
        return darkBackgroundColor()
    }

    static func darkBackgroundColor() -> NSColor {
        NSColor(
            srgbRed: CGFloat(Defaults.magnifierLensPanelDarkBackgroundRed),
            green: CGFloat(Defaults.magnifierLensPanelDarkBackgroundGreen),
            blue: CGFloat(Defaults.magnifierLensPanelDarkBackgroundBlue),
            alpha: CGFloat(Defaults.magnifierLensPanelDarkBackgroundAlpha)
        )
    }

    static func lightBackgroundColor() -> NSColor {
        NSColor(
            srgbRed: CGFloat(Defaults.magnifierLensPanelLightBackgroundRed),
            green: CGFloat(Defaults.magnifierLensPanelLightBackgroundGreen),
            blue: CGFloat(Defaults.magnifierLensPanelLightBackgroundBlue),
            alpha: CGFloat(Defaults.magnifierLensPanelLightBackgroundAlpha)
        )
    }
}

final class MagnifierLensPanelView: NSView {

    var format: MagnifierLensPanelWindow.Format = .hex {
        didSet { needsDisplay = true }
    }

    private(set) var currentSample: MagnifierLensPanelWindow.Sample?
    private(set) var currentPixelPoint: CGPoint = .zero
    private var mouseLocation: NSPoint = .zero
    private var snapshot: CGImage?
    private var screenFrame: NSRect = .zero

    private static let infoFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)

    func clear() {
        currentSample = nil
        snapshot = nil
        needsDisplay = true
    }

    func update(
        sample: MagnifierLensPanelWindow.Sample,
        pixelPoint: CGPoint,
        mouseLocation: NSPoint,
        snapshot: CGImage,
        screenFrame: NSRect,
        format: MagnifierLensPanelWindow.Format
    ) {
        self.currentSample = sample
        self.currentPixelPoint = pixelPoint
        self.mouseLocation = mouseLocation
        self.snapshot = snapshot
        self.screenFrame = screenFrame
        self.format = format
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let panelWidth = bounds.width
        let panelHeight = bounds.height
        let magnifiedRect = NSRect(
            x: 0,
            y: panelHeight - panelWidth,
            width: panelWidth,
            height: panelWidth
        )

        let background = MagnifierLensPanelSampler.backgroundColor(forAppearance: effectiveAppearance)
        background.setFill()
        bounds.fill()
        drawMagnifiedArea(in: magnifiedRect)
        let luminance = background.usingColorSpace(.sRGB).map {
            0.2126 * $0.redComponent + 0.7152 * $0.greenComponent + 0.0722 * $0.blueComponent
        } ?? 0
        drawInfo(textColor: luminance > 0.55 ? .black : .white)

        NSColor(white: 0.35, alpha: 0.55).setStroke()
        let border = NSBezierPath(rect: magnifiedRect.insetBy(dx: 0.25, dy: 0.25))
        border.lineWidth = 0.5
        border.stroke()
    }

    private func drawMagnifiedArea(in rect: NSRect) {
        // Fill the entire area with a visually distinct out-of-bounds
        // colour so the user can tell which region sits beyond the
        // screen boundary. The valid crop is drawn on top afterwards.
        NSColor(calibratedWhite: 0.15, alpha: 0.6).setFill()
        NSBezierPath(rect: rect).fill()

        guard let snapshot else { return }

        // Source region (in pixels) = display size / zoom factor.
        let regionSize = max(2, rect.width / CGFloat(Defaults.magnifierLensPanelMagnification))
        let sourceX = max(0, currentPixelPoint.x - regionSize / 2)
        let sourceY = max(0, currentPixelPoint.y - regionSize / 2)
        let clampedWidth = min(regionSize, CGFloat(snapshot.width) - sourceX)
        let clampedHeight = min(regionSize, CGFloat(snapshot.height) - sourceY)

        guard clampedWidth > 0, clampedHeight > 0,
              let cropped = snapshot.cropping(to: CGRect(
                x: sourceX, y: sourceY, width: clampedWidth, height: clampedHeight
              )),
              let context = NSGraphicsContext.current?.cgContext else { return }

        // Compute where the valid crop should sit inside the display
        // rect so the out-of-bounds portion stays visible as the dimmed
        // background fill. The cursor pixel must land at rect.mid.
        // CGContext maps CGImage y=0 to drawRect.maxY (AppKit y-up),
        // so the cursor (at crop-y cursorOffsetY) sits at
        // drawRect.maxY - cursorOffsetY * scale == rect.midY.
        let scale = rect.width / regionSize
        let missingLeft = sourceX - (currentPixelPoint.x - regionSize / 2)  // ≥ 0
        let cursorOffsetY = currentPixelPoint.y - sourceY  // in crop (y-down)
        let drawMaxY = rect.midY + cursorOffsetY * scale
        let drawRect = NSRect(
            x: rect.minX + missingLeft * scale,
            y: drawMaxY - clampedHeight * scale,
            width: clampedWidth * scale,
            height: clampedHeight * scale
        )

        context.saveGState()
        context.clip(to: rect)
        context.interpolationQuality = .none
        context.draw(cropped, in: drawRect)
        context.restoreGState()

        let centerX = rect.midX
        let centerY = rect.midY
        NSColor(
            srgbRed: CGFloat(Defaults.magnifierLensPanelCrosshairRed),
            green: CGFloat(Defaults.magnifierLensPanelCrosshairGreen),
            blue: CGFloat(Defaults.magnifierLensPanelCrosshairBlue),
            alpha: CGFloat(Defaults.magnifierLensPanelCrosshairAlpha)
        ).setStroke()
        let cross = NSBezierPath()
        cross.lineWidth = CGFloat(Defaults.magnifierLensPanelCrosshairWidth)
        cross.move(to: NSPoint(x: rect.minX, y: centerY))
        cross.line(to: NSPoint(x: rect.maxX, y: centerY))
        cross.move(to: NSPoint(x: centerX, y: rect.minY))
        cross.line(to: NSPoint(x: centerX, y: rect.maxY))
        cross.stroke()

        if let sample = currentSample {
            let target = NSRect(x: centerX - 3, y: centerY - 3, width: 6, height: 6)
            sample.color.setFill()
            target.fill()
            NSColor(white: 0.2, alpha: 0.9).setStroke()
            let rim = NSBezierPath(rect: target.insetBy(dx: 0.25, dy: 0.25))
            rim.lineWidth = 0.5
            rim.stroke()
        }
    }

    private func drawInfo(textColor: NSColor) {
        let point = Defaults.magnifierLensPanelCoordinateMode == .points ? mouseLocation : currentPixelPoint
        let coordinates = "\(L10n.magnifierLensPanelCoordinatesLabel): \(Int(point.x)),\(Int(point.y))"
        drawInfoRow(coordinates, index: 3, textColor: textColor)
        if let sample = currentSample {
            let title = format == .hex ? "HEX" : "RGB"
            drawInfoRow("\(title): \(format.string(for: sample))", index: 2, textColor: textColor, swatch: sample.color)
        }
        if Defaults.magnifierLensPanelShowCopyHint {
            drawInfoRow(L10n.wxLensCopyHint, index: 1, textColor: textColor)
        }
        if Defaults.magnifierLensPanelShowFormatHint {
            drawInfoRow(L10n.magnifierLensPanelFormatHint, index: 0, textColor: textColor)
        }
    }

    private func drawInfoRow(_ text: String, index: Int, textColor: NSColor, swatch: NSColor? = nil) {
        let side: CGFloat = 7
        let swatchWidth = swatch == nil ? 0 : side + 4
        let availableWidth = max(1, bounds.width - 12 - swatchWidth)
        let string = text as NSString
        var attributes: [NSAttributedString.Key: Any] = [.font: Self.infoFont, .foregroundColor: textColor]
        let measured = string.size(withAttributes: attributes)
        if measured.width > availableWidth {
            attributes[.font] = NSFont.systemFont(
                ofSize: Self.infoFont.pointSize * availableWidth / measured.width, weight: .semibold
            )
        }

        let size = string.size(withAttributes: attributes)
        let left = (bounds.width - size.width - swatchWidth) / 2
        let centerY = MagnifierLensPanelLayout.infoVerticalInset
            + (CGFloat(index) + 0.5) * MagnifierLensPanelLayout.infoRowHeight
        if let swatch {
            swatch.setFill()
            NSRect(x: left, y: centerY - side / 2, width: side, height: side).fill()
        }
        string.draw(at: NSPoint(x: left + swatchWidth, y: centerY - size.height / 2), withAttributes: attributes)
    }

    private func aspectHintValue() -> String {
        if Defaults.hasSelectionAspectRatio {
            return aspectRatioLabel(for: CGFloat(Defaults.selectionAspectRatio))
        }
        return L10n.magnifierLensPanelAspectFree
    }

    private func aspectRatioLabel(for aspectRatio: CGFloat) -> String {
        let presets: [(CGFloat, String)] = [
            (1.0, "1:1"),
            (2.35, "2.35:1"),
            (3.0, "3:1"),
            (3.0 / 2.0, "3:2"),
            (4.0 / 3.0, "4:3"),
            (9.0 / 16.0, "9:16"),
            (16.0 / 9.0, "16:9"),
        ]
        if let preset = presets.first(where: { abs($0.0 - aspectRatio) < 0.000_001 }) {
            return preset.1
        }
        return String(format: "%.2f:1", Double(aspectRatio))
    }
}
