import AppKit
import CoreImage

enum MosaicStyle: String {
    case pixelate
    case blur
}

struct MosaicRegion {
    let rect: NSRect
    let pixelatedImage: NSImage

    func cropped(to requestedRect: NSRect) -> MosaicRegion? {
        let crop = rect.intersection(requestedRect)
        guard !crop.isEmpty else { return nil }
        if crop == rect { return self }
        guard let image = pixelatedImage.cgImagePreservingBacking() else { return nil }
        let scaleX = CGFloat(image.width) / rect.width
        let scaleY = CGFloat(image.height) / rect.height
        let pixels = CGRect(
            x: (crop.minX - rect.minX) * scaleX,
            y: (rect.maxY - crop.maxY) * scaleY,
            width: crop.width * scaleX, height: crop.height * scaleY
        )
        guard let cropped = image.cropping(to: pixels) else { return nil }
        return MosaicRegion(rect: crop, pixelatedImage: NSImage(cgImage: cropped, size: crop.size))
    }
}

struct MosaicTool {
    private static let context = CIContext()

    /// Sweep a screen-aligned square along the pointer path. Each segment
    /// contributes the convex hull of its two endpoint squares.
    static func brushOutline(through points: [CGPoint], width: CGFloat) -> CGPath? {
        guard let first = points.first, width > 0 else { return nil }
        let radius = width / 2
        if points.count == 1 {
            return CGPath(rect: CGRect(
                x: first.x - radius, y: first.y - radius, width: width, height: width
            ), transform: nil)
        }

        let path = CGMutablePath()
        for (start, end) in zip(points, points.dropFirst()) {
            let dx = end.x < start.x ? -radius : radius
            let dy = end.y < start.y ? -radius : radius
            let hull = [
                CGPoint(x: start.x - dx, y: start.y - dy),
                CGPoint(x: start.x + dx, y: start.y - dy),
                CGPoint(x: end.x + dx, y: end.y - dy),
                CGPoint(x: end.x + dx, y: end.y + dy),
                CGPoint(x: end.x - dx, y: end.y + dy),
                CGPoint(x: start.x - dx, y: start.y + dy)
            ]
            // Keep adjacent hulls wound consistently so they union at turns.
            path.addLines(between: (dx < 0) == (dy < 0) ? hull : Array(hull.reversed()))
            path.closeSubpath()
        }
        return path
    }

    /// Apply the selected obscuring effect to the screenshot region.
    static func createMosaicRegion(
        rect: NSRect,
        imageSize: NSSize,
        baseImage: NSImage,
        blockSize: CGFloat = 10,
        style: MosaicStyle = .pixelate,
        blurRadius: CGFloat = 12
    ) -> MosaicRegion? {
        guard imageSize.width > 0, imageSize.height > 0 else { return nil }
        // Clamp the dragged rect to the image bounds.
        let clamped = rect.intersection(NSRect(origin: .zero, size: imageSize))
        guard clamped.width > 0, clamped.height > 0 else { return nil }

        guard let cgImage = baseImage.cgImagePreservingBacking() else { return nil }
        let scaleX = CGFloat(cgImage.width) / imageSize.width
        let scaleY = CGFloat(cgImage.height) / imageSize.height
        let region = CGRect(
            x: clamped.minX * scaleX, y: clamped.minY * scaleY,
            width: clamped.width * scaleX, height: clamped.height * scaleY
        )
        let ciImage = CIImage(cgImage: cgImage)
        let sampleImage = ciImage.clampedToExtent()
        let outputCG: CGImage?

        if style == .blur {
            let radius = CGFloat(Defaults.normalizedMosaicBlurRadius(Double(blurRadius)))
            let blurred = sampleImage.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius * scaleX])
            outputCG = context.createCGImage(blurred, from: region)
        } else {
            // Feishu resamples a shared texture before applying each mask.
            // At 2×, the default grid advances 20 pixels per tile. The
            // texture is stretched from an inset region with a slightly
            // different sampling phase on each axis.
            let blockPixels = max(blockSize, 4) * scaleX
            // Match the sampled color response before averaging the tile.
            let samplingGamma = 0.9
            let weighted = sampleImage.applyingFilter("CIGammaAdjust", parameters: ["inputPower": samplingGamma])
            let sampled = weighted.applyingFilter("CIBoxBlur", parameters: [kCIInputRadiusKey: blockPixels])
            let tiled = sampled.applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: blockPixels,
                kCIInputCenterKey: CIVector(x: ciImage.extent.minX, y: ciImage.extent.maxY)
            ])
            let stretchX = textureStretch(for: imageSize.width, trailingInset: 15.625)
            let stretchY = textureStretch(for: imageSize.height, trailingInset: 14.875)
            let placement = CGAffineTransform(
                a: stretchX, b: 0, c: 0, d: stretchY,
                tx: 0, ty: ciImage.extent.maxY * (1 - stretchY) - scaleY / 8
            )
            // Smooth the original grid first so stretching can interpolate
            // between edge pixels instead of snapping the tile boundaries.
            let softened = tiled.applyingFilter(
                "CIGaussianBlur",
                parameters: [kCIInputRadiusKey: scaleX * 0.35]
            ).transformed(by: placement)
            // Bake the texture in image coordinates before extracting masks.
            // Rendering the stretched filter separately inside each small
            // region can move its sampling phase near a mask boundary.
            let balanced = softened.applyingFilter(
                "CIGammaAdjust", parameters: ["inputPower": 1 / samplingGamma]
            )
            let tileGain: CGFloat = 0.99
            let tinted = balanced.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: tileGain, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: tileGain, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: tileGain, w: 0)
            ])
            let texture = context.createCGImage(tinted, from: ciImage.extent)
            let crop = CGRect(
                x: region.minX, y: ciImage.extent.maxY - region.maxY,
                width: region.width, height: region.height
            )
            outputCG = texture?.cropping(to: crop)
        }

        guard let outputCG else { return nil }
        let pixelatedImage = NSImage(cgImage: outputCG, size: clamped.size)
        return MosaicRegion(rect: clamped, pixelatedImage: pixelatedImage)
    }

    private static func textureStretch(for length: CGFloat, trailingInset: CGFloat) -> CGFloat {
        // Keep the inset proportional in very small captures.
        length / (length - min(trailingInset, length / 4))
    }
}
