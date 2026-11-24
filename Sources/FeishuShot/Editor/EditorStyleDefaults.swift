import AppKit

enum EditorStyleDefaults {
    /// Feishu's seven annotation colours, in the order of its sub-toolbar (Red … White). Red, yellow, green and
    /// blue are the literal ARGB values inside kColorRedIcon etc. Grey uses the Universe Design N500 neutral.
    /// Black and white use the palette's solid fills.
    static let paletteColors: [NSColor] = [
        NSColor(srgbRed: 245 / 255, green: 74 / 255, blue: 69 / 255, alpha: 1),   // Red    #F54A45
        NSColor(srgbRed: 255 / 255, green: 198 / 255, blue: 10 / 255, alpha: 1),  // Yellow #FFC60A
        NSColor(srgbRed: 52 / 255, green: 199 / 255, blue: 36 / 255, alpha: 1),   // Green  #34C724
        NSColor(srgbRed: 78 / 255, green: 131 / 255, blue: 253 / 255, alpha: 1),  // Blue   #4E83FD
        NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),                         // Black
        NSColor(srgbRed: 143 / 255, green: 149 / 255, blue: 158 / 255, alpha: 1), // Grey   #8F959E
        NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),                         // White
    ]

    // The green and blue swatches are brighter than the inks used in the exported image.
    private static let swatchInks: [(swatch: NSColor, ink: NSColor)] = [
        (paletteColors[2], NSColor(srgbRed: 53 / 255, green: 189 / 255, blue: 75 / 255, alpha: 1)),
        (paletteColors[3], NSColor(srgbRed: 51 / 255, green: 109 / 255, blue: 244 / 255, alpha: 1)),
    ]

    static func inkColor(forSwatch swatch: NSColor) -> NSColor {
        let srgb = swatch.usingColorSpace(.sRGB)
        return swatchInks.first { $0.swatch == srgb }?.ink ?? swatch
    }

    static func swatchColor(forInk ink: NSColor) -> NSColor {
        let srgb = ink.usingColorSpace(.sRGB)
        return swatchInks.first { $0.ink == srgb }?.swatch ?? ink
    }

    static var primaryColor: NSColor {
        inkColor(forSwatch: color(fromHex: Defaults.lastEditorColorHex) ?? paletteColors[0])
    }

    static var markerColor: NSColor {
        color(fromHex: Defaults.lastMarkerColorHex) ?? paletteColors[1]
    }

    static let standardLineSizes: [CGFloat] = [4, 10, 16]
    static let mosaicBrushWidthScale: CGFloat = 5
    static let mosaicBrushSizes = standardLineSizes.map { $0 * mosaicBrushWidthScale }
    static let markerLineSizes: [CGFloat] = [3, 5, 8]

    static var standardLineWidth: CGFloat {
        let savedWidth = CGFloat(Defaults.lastEditorLineWidth)
        return standardLineSizes.min { abs($0 - savedWidth) < abs($1 - savedWidth) } ?? standardLineSizes[0]
    }
    static var markerLineWidth: CGFloat { CGFloat(Defaults.lastMarkerLineWidth) }
    static var numberSize: CGFloat { CGFloat(Defaults.lastNumberSize) }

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
}
