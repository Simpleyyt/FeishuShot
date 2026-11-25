#!/usr/bin/env swift
import AppKit

let args = CommandLine.arguments
guard args.count == 3 else {
    print("usage: make_dmg_background.swift <output-directory> <app-name>")
    exit(2)
}
let output = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let appName = args[2]
let size = NSSize(width: 640, height: 394)

func ink(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: alpha)
}

func text(_ string: String, x: CGFloat, top: CGFloat, font: NSFont, color: NSColor) {
    (string as NSString).draw(at: NSPoint(x: x, y: size.height - top - font.ascender + font.descender),
                              withAttributes: [.font: font, .foregroundColor: color])
}

func paint() {
    NSGradient(starting: ink(248, 251, 255), ending: ink(227, 239, 254))!
        .draw(in: NSRect(origin: .zero, size: size), angle: -62)

    let title = ink(25, 45, 78)
    let subtitle = ink(60, 83, 116)
    text(appName, x: 40, top: 32, font: .systemFont(ofSize: 30, weight: .semibold), color: title)
    text("将应用拖入「应用程序」文件夹", x: 41, top: 75, font: .systemFont(ofSize: 15), color: subtitle)

    for center: CGFloat in [175, 465] {
        let panel = NSBezierPath(roundedRect: NSRect(x: center - 94, y: 104, width: 188, height: 162),
                                 xRadius: 24, yRadius: 24)
        ink(255, 255, 255, alpha: 0.75).setFill()
        panel.fill()
        ink(155, 186, 227, alpha: 0.55).setStroke()
        panel.lineWidth = 1
        panel.stroke()
    }

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 297, y: 191))
    arrow.line(to: NSPoint(x: 343, y: 191))
    arrow.move(to: NSPoint(x: 331, y: 203))
    arrow.line(to: NSPoint(x: 343, y: 191))
    arrow.line(to: NSPoint(x: 331, y: 179))
    arrow.lineWidth = 3
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink(44, 89, 170).setStroke()
    arrow.stroke()

    let footer = "复制完成后，从「应用程序」打开 \(appName)"
    let footerFont = NSFont.systemFont(ofSize: 13)
    let width = (footer as NSString).size(withAttributes: [.font: footerFont]).width
    text(footer, x: (size.width - width) / 2, top: 328, font: footerFont, color: subtitle)
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                  pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    paint()
    NSGraphicsContext.restoreGraphicsState()
    bitmap.size = size
    let name = scale == 1 ? "installer.tiff" : "installer@2x.tiff"
    try bitmap.tiffRepresentation!.write(to: output.appendingPathComponent(name))
}
