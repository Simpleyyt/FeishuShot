import AppKit
import ImageIO
@preconcurrency import Vision
import VisionKit

struct RecognizedTextToken: Equatable {
    let text: String
    /// Vision-normalized rectangle with bottom-left origin.
    let boundingBox: CGRect
}

struct RecognizedTextLine: Equatable {
    let text: String
    /// Vision-normalized rectangle with bottom-left origin.
    let boundingBox: CGRect
    let tokens: [RecognizedTextToken]

    init(text: String, boundingBox: CGRect, tokens: [RecognizedTextToken] = []) {
        self.text = text
        self.boundingBox = boundingBox
        self.tokens = tokens
    }
}

/// Apple OCR helpers. Vision supplies geometric reading order; VisionKit adds
/// native Live Text interactions and a fallback when Vision finds no lines.
enum OCRService {
    private static let preferredRecognitionLanguages = [
        "zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"
    ]

    /// Recognizes text in `image` and returns it as newline-joined lines,
    /// ordered by text block, then top-to-bottom. Returns an empty string when
    /// nothing is found or the image cannot be decoded.
    static func recognize(image: NSImage) async -> String {
        let lines = await recognizeLines(image: image, splitColumns: true)
        guard !Task.isCancelled else { return "" }
        if !lines.isEmpty {
            return lines.map(\.text).joined(separator: "\n")
        }
        if let analysis = await analyzeText(image: image) {
            return analysis.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    /// Runs the same system Live Text analyzer used by Preview. The returned
    /// analysis can be attached to `ImageAnalysisOverlayView` for native text
    /// selection, menus, and keyboard copy.
    static func analyzeText(image: NSImage) async -> ImageAnalysis? {
        guard ImageAnalyzer.isSupported else { return nil }

        let configuration = ImageAnalyzer.Configuration(.text)

        do {
            let analysis = try await AsyncDeadline.run(seconds: 3) {
                let cgImage = await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        continuation.resume(returning: image.cgImage(
                            forProposedRect: nil, context: nil, hints: nil
                        ))
                    }
                }
                try Task.checkCancellation()
                guard let cgImage else { return nil as ImageAnalysis? }
                return try await ImageAnalyzer().analyze(
                    cgImage,
                    orientation: .up,
                    configuration: configuration
                )
            }
            return analysis?.hasResults(for: .text) == true ? analysis : nil
        } catch {
            return nil
        }
    }

    /// Recognizes text in `image` and returns ordered text lines with their
    /// source rectangles so result panels can draw per-line copy targets.
    static func recognizeLines(image: NSImage) async -> [RecognizedTextLine] {
        await recognizeLines(image: image, splitColumns: false)
    }

    private static func recognizeLines(image: NSImage, splitColumns: Bool) async -> [RecognizedTextLine] {
        let work = RecognitionWork()
        // Read results after synchronous perform returns. Its completion handler
        // can run before perform throws; resuming from both paths was unsafe.
        // Include image decoding and token assembly in the deadline as well.
        return (try? await AsyncDeadline.run(seconds: 15) {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let lines = autoreleasepool { work.recognize(image: image, splitColumns: splitColumns) }
                        continuation.resume(returning: lines)
                    }
                }
            } onCancel: {
                work.cancel()
            }
        }) ?? []
    }

    private final class RecognitionWork: @unchecked Sendable {
        private let lock = NSLock()
        private var activeRequests: [VNRequest] = []
        private var cancelled = false

        func recognize(image: NSImage, splitColumns: Bool) -> [RecognizedTextLine] {
            guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            let request = makeTextRequest()
            guard perform([request], on: handler) else { return [] }
            let lines = OCRService.assembleLines(request.results ?? [])
            guard splitColumns, !lines.isEmpty else { return lines }

            let detection = VNDetectTextRectanglesRequest()
            detection.reportCharacterBoxes = true
            guard perform([detection], on: handler),
                  let gutter = OCRService.columnGutter(in: detection.results ?? [], near: lines, image: cgImage)
            else { return lines }

            let left = makeTextRequest()
            left.regionOfInterest = CGRect(x: 0, y: 0, width: gutter, height: 1)
            let right = makeTextRequest()
            right.regionOfInterest = CGRect(x: gutter, y: 0, width: 1 - gutter, height: 1)
            guard perform([left, right], on: handler) else { return lines }
            let leftLines = OCRService.assembleLines(left.results ?? [])
            let rightLines = OCRService.assembleLines(right.results ?? [])
            guard !leftLines.isEmpty, !rightLines.isEmpty else { return lines }

            let columns = leftLines + rightLines
            // Keep the full-image result when the masked passes lost or duplicated text.
            let fullCount = OCRService.characterCount(in: lines)
            let columnCount = OCRService.characterCount(in: columns)
            return abs(columnCount - fullCount) * 10 <= fullCount ? columns : lines
        }

        private func makeTextRequest() -> VNRecognizeTextRequest {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = OCRService.preferredRecognitionLanguages
            request.automaticallyDetectsLanguage = true
            return request
        }

        private func perform(_ requests: [VNRequest], on handler: VNImageRequestHandler) -> Bool {
            lock.lock()
            guard !cancelled else { lock.unlock(); return false }
            activeRequests = requests
            lock.unlock()
            do {
                try handler.perform(requests)
                return true
            } catch {
                return false
            }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let requests = activeRequests
            lock.unlock()
            requests.forEach { $0.cancel() }
        }
    }

    /// Find an uninterrupted vertical gutter from glyph bounds. OCR token bounds may
    /// span the whitespace when the recognizer merged two blocks into one line.
    private static func columnGutter(
        in observations: [VNTextObservation],
        near lines: [RecognizedTextLine],
        image: CGImage
    ) -> CGFloat? {
        let aspect = CGFloat(image.height) / CGFloat(image.width)
        let textBounds = lines.map { line in
            line.boundingBox.insetBy(dx: -line.boundingBox.height * aspect * 0.25,
                                     dy: -line.boundingBox.height * 0.25)
        }
        let rows = observations.compactMap { observation -> [CGRect]? in
            let glyphs = (observation.characterBoxes ?? []).map(\.boundingBox).filter { glyph in
                let center = CGPoint(x: glyph.midX, y: glyph.midY)
                return textBounds.contains { $0.contains(center) }
            }
            return glyphs.count >= 3 ? glyphs : nil
        }
        let glyphs = rows.flatMap { $0 }.sorted { $0.minX < $1.minX }
        let heights = rows.compactMap { row in row.map(\.height).max() }.sorted()
        guard glyphs.count >= 6, !heights.isEmpty else { return nil }
        let minimumGap = heights[heights.count / 2] * aspect * 0.8
        var rightEdge = glyphs[0].maxX
        var widestGap = minimumGap
        var gutter: CGFloat?
        for (index, glyph) in glyphs.enumerated().dropFirst() {
            let width = glyph.minX - rightEdge
            if index >= 3, glyphs.count - index >= 3, width >= widestGap {
                gutter = (rightEdge + glyph.minX) / 2
                widestGap = width
            }
            rightEdge = max(rightEdge, glyph.maxX)
        }
        return gutter
    }

    private static func characterCount(in lines: [RecognizedTextLine]) -> Int {
        lines.reduce(0) { $0 + $1.text.count(where: { !$0.isWhitespace }) }
    }

    /// Orders observations into natural reading order. Vision bounding boxes
    /// are normalized with a bottom-left origin, so a larger `midY` means a
    /// higher line on screen.
    private static func assembleLines(_ observations: [VNRecognizedTextObservation]) -> [RecognizedTextLine] {
        let fragments: [RecognizedTextLine] = observations
            .compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let rawText = candidate.string
                guard let contentRange = rawText.nonWhitespaceRange else { return nil }
                let text = String(rawText[contentRange])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                return RecognizedTextLine(
                    text: text,
                    boundingBox: observation.boundingBox,
                    tokens: Self.tokens(in: rawText, contentRange: contentRange, candidate: candidate)
                )
            }
        return readingOrderLines(fragments)
    }

    /// Group by actual line height rather than a fixed fraction of the image.
    /// A fuzzy comparison inside `sorted` is not transitive, and emitting every
    /// observation on a new line turns widely spaced horizontal titles vertical.
    private static func readingOrderLines(_ fragments: [RecognizedTextLine]) -> [RecognizedTextLine] {
        let sorted = fragments.sorted {
            if $0.boundingBox.midY != $1.boundingBox.midY {
                return $0.boundingBox.midY > $1.boundingBox.midY
            }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        var rows: [[RecognizedTextLine]] = []
        for fragment in sorted {
            let box = fragment.boundingBox
            let matchingRow = rows.indices.filter { index in
                let reference = rows[index][0].boundingBox
                let height = min(box.height, reference.height)
                let overlap = min(box.maxY, reference.maxY) - max(box.minY, reference.minY)
                return height > 0 && overlap >= height * 0.5
                    && abs(box.midY - reference.midY) <= height * 0.5
            }.min { lhs, rhs in
                abs(rows[lhs][0].boundingBox.midY - box.midY)
                    < abs(rows[rhs][0].boundingBox.midY - box.midY)
            }
            if let matchingRow {
                rows[matchingRow].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map { row in
            let ordered = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            var text = ordered[0].text
            var bounds = ordered[0].boundingBox
            for index in ordered.indices.dropFirst() {
                let previous = ordered[index - 1]
                let fragment = ordered[index]
                let characterWidth = max(
                    previous.boundingBox.width / CGFloat(max(previous.text.count, 1)),
                    fragment.boundingBox.width / CGFloat(max(fragment.text.count, 1))
                )
                let gap = fragment.boundingBox.minX - previous.boundingBox.maxX
                text += gap > characterWidth * 3 ? "\t" : " "
                text += fragment.text
                bounds = bounds.union(fragment.boundingBox)
            }
            return RecognizedTextLine(
                text: text,
                boundingBox: bounds,
                tokens: ordered.flatMap(\.tokens)
            )
        }
    }

    private static func tokens(
        in rawText: String,
        contentRange: Range<String.Index>,
        candidate: VNRecognizedText
    ) -> [RecognizedTextToken] {
        var tokens: [RecognizedTextToken] = []
        var index = contentRange.lowerBound

        while index < contentRange.upperBound {
            if rawText[index].isWhitespace {
                index = rawText.index(after: index)
                continue
            }

            let start = index
            if rawText[index].isCJKLike {
                index = rawText.index(after: index)
            } else {
                repeat {
                    index = rawText.index(after: index)
                } while index < contentRange.upperBound
                    && !rawText[index].isWhitespace
                    && !rawText[index].isCJKLike
            }

            let range = start..<index
            guard let observation = try? candidate.boundingBox(for: range) else { continue }
            let text = String(rawText[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            tokens.append(RecognizedTextToken(text: text, boundingBox: observation.boundingBox))
        }

        return tokens
    }

}

private extension String {
    var nonWhitespaceRange: Range<String.Index>? {
        guard let first = firstIndex(where: { !$0.isWhitespace }),
              let last = lastIndex(where: { !$0.isWhitespace }) else {
            return nil
        }
        return first..<index(after: last)
    }
}

private extension Character {
    var isCJKLike: Bool {
        unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, // Hiragana + Katakana
                 0x3400...0x4DBF, // CJK Extension A
                 0x4E00...0x9FFF, // CJK Unified Ideographs
                 0xAC00...0xD7AF, // Hangul Syllables
                 0xF900...0xFAFF: // CJK Compatibility Ideographs
                return true
            default:
                return false
            }
        }
    }
}
