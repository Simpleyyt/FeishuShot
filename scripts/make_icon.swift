#!/usr/bin/env swift
import AppKit
import ImageIO

let args = CommandLine.arguments
guard (3...4).contains(args.count) else {
    print("usage: make_icon.swift <Feishu app.icns> <output.icns> [preview.png]")
    exit(2)
}

let source = URL(fileURLWithPath: args[1])
guard let representations = CGImageSourceCreateWithURL(source as CFURL, nil),
      let image = (0..<CGImageSourceGetCount(representations))
        .compactMap({ CGImageSourceCreateImageAtIndex(representations, $0, nil) })
        .max(by: { $0.width < $1.width }),
      let mark = image.cropping(to: CGRect(
        x: CGFloat(image.width) * 0.184, y: CGFloat(image.height) * 0.238,
        width: CGFloat(image.width) * 0.659, height: CGFloat(image.height) * 0.528
      ).integral) else {
    print("Could not read the bird mark from the Feishu icon.")
    exit(1)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func render(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    context.interpolationQuality = .high

    let tile = CGRect(x: 99, y: 100, width: 826, height: 826)
    let roundedTile = CGPath(roundedRect: tile, cornerWidth: 190, cornerHeight: 190, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -21), blur: 35, color: color(0x163359, alpha: 0.24))
    context.setFillColor(color(0xF1F7FF))
    context.addPath(roundedTile)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(roundedTile)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [
        color(0xFFFFFF), color(0xF7FBFF), color(0xD6E9FF),
    ] as CFArray, locations: [0, 0.42, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 285, y: 900),
                               end: CGPoint(x: 735, y: 100),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.setBlendMode(.multiply)
    let markWidth: CGFloat = 467
    let markHeight = markWidth * CGFloat(mark.height) / CGFloat(mark.width)
    context.draw(mark, in: CGRect(x: 512 - markWidth / 2, y: 525 - markHeight / 2,
                                  width: markWidth, height: markHeight))
    context.restoreGState()

    context.addPath(roundedTile)
    context.setStrokeColor(color(0x8BB0E8, alpha: 0.65))
    context.setLineWidth(3)
    context.strokePath()

    let corner = CGMutablePath()
    corner.move(to: CGPoint(x: 344, y: 763))
    corner.addArc(tangent1End: CGPoint(x: 238, y: 763),
                  tangent2End: CGPoint(x: 238, y: 657), radius: 24)
    corner.addLine(to: CGPoint(x: 238, y: 657))

    context.setLineCap(.round)
    context.setLineWidth(pixels <= 64 ? 34 : 25)
    for sx: CGFloat in [-1, 1] {
        for sy: CGFloat in [-1, 1] {
            context.saveGState()
            context.translateBy(x: sx == -1 ? 1024 : 0, y: sy == -1 ? 1024 : 0)
            context.scaleBy(x: sx, y: sy)
            context.setStrokeColor(color(sy == 1 ? 0x244B91 : 0x315DB1))
            context.addPath(corner)
            context.strokePath()
            context.restoreGState()
        }
    }

    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let files = FileManager.default
let iconset = files.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset", isDirectory: true)
try files.createDirectory(at: iconset, withIntermediateDirectories: true)
func writeIcon() throws -> Int32 {
    defer { try? files.removeItem(at: iconset) }
    for size in [16, 32, 128, 256, 512] {
        try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
        try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
    }

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", args[2]]
    try iconutil.run()
    iconutil.waitUntilExit()
    if iconutil.terminationStatus == 0, args.count == 4 {
        try render(512).write(to: URL(fileURLWithPath: args[3]))
    }
    return iconutil.terminationStatus
}
exit(try writeIcon())
