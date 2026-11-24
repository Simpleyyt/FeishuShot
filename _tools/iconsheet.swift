import AppKit

/* usage: iconsheet <out.png> [scale]  — renders every extracted Feishu icon with its name. */
@main
struct IconSheet {
    static func main() {
        let out = CommandLine.arguments[1]
        let names = FeishuVectorIcon.names
        let cols = 10
        let cellW = 150, cellH = 96
        let rows = (names.count + cols - 1) / cols
        let W = cols * cellW, H = rows * cellH
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let gc = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = gc
        let ctx = gc.cgContext
        ctx.setFillColor(NSColor(white: 0.93, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        for (i, name) in names.enumerated() {
            let c = i % cols, r = i / cols
            let x = CGFloat(c * cellW), yTop = CGFloat(r * cellH)
            let natural = FeishuVectorIcon.naturalSize(name)
            let side = min(60, natural * 3)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(H))
            ctx.scaleBy(x: 1, y: -1)
            FeishuVectorIcon.draw(name, in: CGRect(x: x + (CGFloat(cellW) - side) / 2, y: yTop + 8, width: side, height: side), color: NSColor(srgbRed: 0.12, green: 0.14, blue: 0.16, alpha: 1), context: ctx)
            ctx.restoreGState()
            let label = "\(name) \(Int(natural))" as NSString
            label.draw(at: NSPoint(x: x + 4, y: CGFloat(H) - yTop - CGFloat(cellH) + 4), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.blue])
        }
        NSGraphicsContext.current = nil
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
        print("rendered", names.count)
    }
}
