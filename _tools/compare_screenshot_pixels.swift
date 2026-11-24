// Usage: swift _tools/compare_screenshot_pixels.swift [--crop x y width height] reference.png actual.png [reference.png actual.png ...]
import AppKit

enum ComparisonError: Error {
    case invalidArguments
    case unreadableImage(String)
    case mismatchedSize(String, String)
    case cropOutsideImage
    case unsupportedColorSpace
}

struct PixelRegion {
    let x: Int
    let y: Int
    let width: Int
    let height: Int

    func fits(width imageWidth: Int, height imageHeight: Int) -> Bool {
        x >= 0 && y >= 0 && width > 0 && height > 0
            && x <= imageWidth && y <= imageHeight
            && width <= imageWidth - x && height <= imageHeight - y
    }
}

func readBitmap(_ path: String) throws -> NSBitmapImageRep {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let bitmap = NSBitmapImageRep(data: data) else {
        throw ComparisonError.unreadableImage(path)
    }
    return bitmap
}

func pixel(_ bitmap: NSBitmapImageRep, x: Int, y: Int) throws -> SIMD4<Int> {
    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
        throw ComparisonError.unsupportedColorSpace
    }
    func byte(_ component: CGFloat) -> Int { min(255, max(0, Int((component * 255).rounded()))) }
    return SIMD4(byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent),
                 byte(color.alphaComponent))
}

func compare(reference: String, actual: String, crop: PixelRegion?) throws -> Bool {
    let lhs = try readBitmap(reference)
    let rhs = try readBitmap(actual)
    guard lhs.pixelsWide == rhs.pixelsWide, lhs.pixelsHigh == rhs.pixelsHigh else {
        throw ComparisonError.mismatchedSize(reference, actual)
    }
    let region = crop ?? PixelRegion(x: 0, y: 0, width: lhs.pixelsWide, height: lhs.pixelsHigh)
    guard region.fits(width: lhs.pixelsWide, height: lhs.pixelsHigh) else {
        throw ComparisonError.cropOutsideImage
    }

    var differentPixels = 0
    var substantialDifferences = 0
    for y in region.y..<region.y + region.height {
        for x in region.x..<region.x + region.width {
            let a = try pixel(lhs, x: x, y: y)
            let b = try pixel(rhs, x: x, y: y)
            let delta = max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z), abs(a.w - b.w))
            if delta > 0 { differentPixels += 1 }
            if delta > 8 { substantialDifferences += 1 }
        }
    }

    let total = region.width * region.height
    print("\(actual)  \(total - differentPixels)/\(total) exact, \(differentPixels) different, \(substantialDifferences) above 8")
    return differentPixels == 0
}

do {
    var arguments = Array(CommandLine.arguments.dropFirst())
    var region: PixelRegion?
    if arguments.first == "--crop" {
        let values = arguments.dropFirst().prefix(4).compactMap { Int($0) }
        guard values.count == 4 else { throw ComparisonError.invalidArguments }
        region = PixelRegion(x: values[0], y: values[1], width: values[2], height: values[3])
        arguments.removeFirst(5)
    }
    guard !arguments.isEmpty, arguments.count.isMultiple(of: 2) else {
        throw ComparisonError.invalidArguments
    }

    var allExact = true
    for index in stride(from: 0, to: arguments.count, by: 2) {
        if try !compare(reference: arguments[index], actual: arguments[index + 1], crop: region) {
            allExact = false
        }
    }
    exit(allExact ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(2)
}
