import AppKit

/// The local translation is part of the edit and is drawn below other
/// annotations, so clipboard and file output match the visible screenshot.
struct ScreenshotTranslationAnnotation: Annotation {
    struct Patch {
        let rect: CGRect
        let inkRect: CGRect
        let background: CGImage
        let text: NSAttributedString

        func translated(by delta: CGPoint) -> Self {
            Self(rect: rect.offsetBy(dx: delta.x, dy: delta.y),
                 inkRect: inkRect.offsetBy(dx: delta.x, dy: delta.y), background: background, text: text)
        }
    }

    let patches: [Patch]
    var boundingRect: CGRect { .zero }

    init(image: NSImage, canvasSize: CGSize, source: [RecognizedTextLine], translations: [String]) {
        guard let bitmap = image.cgImagePreservingBacking(), canvasSize.width > 0, canvasSize.height > 0 else {
            patches = []
            return
        }
        patches = zip(source, translations).compactMap { Self.patch(for: $0, translated: $1, bitmap: bitmap, size: canvasSize) }
    }

    private init(patches: [Patch]) { self.patches = patches }

    func containsPoint(_ point: CGPoint) -> Bool { false }

    func translated(by delta: CGPoint) -> Annotation {
        Self(patches: patches.map { $0.translated(by: delta) })
    }

    func draw(in context: CGContext, bounds: CGRect) {
        context.saveGState()
        context.clip(to: bounds)
        for patch in patches {
            context.saveGState()
            context.interpolationQuality = .none
            context.draw(patch.background, in: patch.rect)
            context.clip(to: patch.inkRect)
            patch.text.draw(in: patch.inkRect)
            context.restoreGState()
        }
        context.restoreGState()
    }

    private static func patch(for line: RecognizedTextLine, translated: String, bitmap: CGImage, size: CGSize) -> Patch? {
        let text = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != line.text else { return nil }
        let box = line.boundingBox.applying(CGAffineTransform(scaleX: size.width, y: size.height))
        let bounds = CGRect(origin: .zero, size: size)
        guard box.width > 0, box.height > 0 else { return nil }
        let rect = box.insetBy(dx: -1, dy: -max(1, box.height * 0.1)).intersection(bounds)
        guard !rect.isEmpty, !rect.isNull else { return nil }

        let sx = CGFloat(bitmap.width) / size.width
        let sy = CGFloat(bitmap.height) / size.height
        let above = Int(floor((size.height - rect.maxY) * sy)) - 1
        let below = Int(ceil((size.height - rect.minY) * sy))
        let row = above >= 0 ? above : below
        guard row < bitmap.height else { return nil }
        let left = floor(rect.minX * sx)
        let right = min(CGFloat(bitmap.width), ceil(rect.maxX * sx))
        guard right > left,
              let background = bitmap.cropping(to: CGRect(x: left, y: CGFloat(row), width: right - left, height: 1))
        else { return nil }

        let color: NSColor = isDark(background) ? .white : .black
        let fontSize = max(5, box.height * 1.15)
        let hanFont = TextAnnotation.hanScriptRanges(in: text).isEmpty ? nil : NSFont(name: "SongtiSC-Regular", size: fontSize)
        let base = hanFont ?? NSFont.systemFont(ofSize: fontSize)
        let sample = NSAttributedString(string: text, attributes: [.font: base])
        let ratio = min(1, box.width / max(1, ceil(sample.size().width)))
        let font = NSFont(descriptor: base.fontDescriptor, size: fontSize * ratio) ?? base
        let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let height = ceil(label.size().height)
        let ink = CGRect(x: box.minX, y: box.midY - height / 2, width: min(bounds.maxX - box.minX, box.width + 2), height: height)
        return Patch(rect: rect, inkRect: ink.intersection(bounds), background: background, text: label)
    }

    private static func isDark(_ image: CGImage) -> Bool {
        var pixel: UInt8 = 0
        return withUnsafeMutablePointer(to: &pixel) { pointer in
            guard let context = CGContext(data: pointer, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return pointer.pointee < 128
        }
    }
}
