import AppKit

/* usage: sheet <dir> <outPrefix> [cell] [perSheet] [bg: dark|light|gray] */
let args = CommandLine.arguments
let dir = args[1], outPrefix = args[2]
let cell = CGFloat(Int(args.count > 3 ? args[3] : "72")!)
let per = Int(args.count > 4 ? args[4] : "200")!
let bg = (args.count > 5 ? args[5] : "gray")
let files = (try! FileManager.default.contentsOfDirectory(atPath: dir)).filter { $0.hasSuffix(".png") }.sorted()
let cols = 16
var idx = 0, sheet = 0
while idx < files.count {
    let chunk = Array(files[idx..<min(idx + per, files.count)])
    let rows = (chunk.count + cols - 1) / cols
    let W = Int(cell) * cols, H = Int(cell + 14) * rows
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    (bg == "dark" ? NSColor(white: 0.15, alpha: 1) : bg == "light" ? NSColor.white : NSColor(white: 0.55, alpha: 1)).setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, f) in chunk.enumerated() {
        let c = i % cols, r = i / cols
        let x = CGFloat(c) * cell, y = CGFloat(H) - CGFloat(r + 1) * (cell + 14)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: dir + "/" + f)), let img = NSBitmapImageRep(data: data) else { continue }
        let iw = CGFloat(img.pixelsWide), ih = CGFloat(img.pixelsHigh)
        let s = min(1, min((cell - 6) / iw, (cell - 6) / ih))
        img.draw(in: NSRect(x: x + (cell - iw * s) / 2, y: y + 14 + (cell - ih * s) / 2, width: iw * s, height: ih * s), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        let label = "\(f.dropLast(4)) \(img.pixelsWide)" as NSString
        label.draw(at: NSPoint(x: x + 2, y: y + 1), withAttributes: [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.yellow])
    }
    NSGraphicsContext.current = nil
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outPrefix)_\(sheet).png"))
    idx += per
    sheet += 1
}
print("sheets:", sheet, "files:", files.count)
