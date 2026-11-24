import AppKit

/// Narrow interface for the translation panel. Apple's `TranslationSession` is only vended through a SwiftUI view
/// modifier (macOS 15+), so the session lives behind this small bridge. Everything runs on-device.
@MainActor
protocol TranslationSessionProviding: AnyObject {
    var hostView: NSView { get }
    func translate(lines: [String], targetIdentifier: String) async throws -> [String]
    func cancel()
}

@MainActor
enum TranslationBridge {
    static func makeProvider() -> TranslationSessionProviding? {
#if canImport(Translation) && canImport(SwiftUI)
        guard #available(macOS 15.0, *) else { return nil }
        return SessionProvider()
#else
        return nil
#endif
    }

    /// The user's first preferred language, e.g. "zh-Hans" or "en".
    static var targetIdentifier: String {
        UserDefaults.standard.string(forKey: "captureTranslationTarget") ?? Locale.preferredLanguages.first ?? "en"
    }

    static func selectTarget(_ identifier: String) {
        UserDefaults.standard.set(identifier, forKey: "captureTranslationTarget")
    }

    static func targets() async -> [(identifier: String, title: String, isSupported: Bool)] {
#if canImport(Translation) && canImport(SwiftUI)
        guard #available(macOS 15.0, *) else { return [] }
        let supported = Set(await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier))
        let displayOrder = [
            ("zh-Hans", "简体中文"), ("en", "English"), ("ja", "日本語"), ("th", "ไทย"), ("hi", "हिन्दी"),
            ("id", "Bahasa Indonesia"), ("zh-Hant", "繁體中文"), ("fr", "Français"),
            ("es", "Español"), ("pt", "Português"), ("ko", "한국어"), ("vi", "Tiếng Việt"),
            ("de", "Deutsch"), ("ru", "Русский"), ("it", "Italiano"), ("ms", "Bahasa Melayu"),
        ]
        return displayOrder.map { identifier, title in
            (identifier, title, supported.contains(Locale.Language(identifier: identifier).minimalIdentifier))
        }
#else
        return []
#endif
    }

    static func isSelected(_ identifier: String) -> Bool {
        Locale.Language(identifier: identifier).minimalIdentifier
            == Locale.Language(identifier: targetIdentifier).minimalIdentifier
    }
}

#if canImport(Translation) && canImport(SwiftUI)
import SwiftUI
import Translation

private enum TranslationUnavailable: Error {
    case languagesNotInstalled
}

@available(macOS 15.0, *)
@MainActor
private final class SessionProvider: TranslationSessionProviding {
    private let model = BridgeModel()

    lazy var hostView: NSView = NSHostingView(rootView: BridgeView(model: model))

    func translate(lines: [String], targetIdentifier: String) async throws -> [String] {
        let target = Locale.Language(identifier: targetIdentifier)
        guard try await LanguageAvailability().status(for: lines.joined(separator: "\n"), to: target) == .installed else {
            throw TranslationUnavailable.languagesNotInstalled
        }
        return try await model.translate(lines: lines, targetIdentifier: targetIdentifier)
    }

    func cancel() { model.cancel() }
}

@available(macOS 15.0, *)
@MainActor
private final class BridgeModel: ObservableObject {
    @Published var configuration: TranslationSession.Configuration?

    private struct Pending {
        let id: UUID
        let lines: [String]
        let continuation: CheckedContinuation<[String], Error>
    }

    private var pending: Pending?

    func translate(lines: [String], targetIdentifier: String) async throws -> [String] {
        let requestID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending?.continuation.resume(throwing: CancellationError())
                pending = Pending(id: requestID, lines: lines, continuation: continuation)
                configuration = TranslationSession.Configuration(
                    source: nil,
                    target: Locale.Language(identifier: targetIdentifier)
                )
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard self?.pending?.id == requestID else { return }
                self?.cancel()
            }
        }
    }

    func perform(using session: TranslationSession) async {
        guard let request = pending else { return }
        do {
            let batch = request.lines.enumerated().map { index, text in
                TranslationSession.Request(sourceText: text, clientIdentifier: String(index))
            }
            let responses = try await session.translations(from: batch)
            var translated = request.lines
            for response in responses {
                guard let id = response.clientIdentifier, let index = Int(id), translated.indices.contains(index) else { continue }
                translated[index] = response.targetText
            }
            finish(request.id, .success(translated))
        } catch {
            finish(request.id, .failure(error))
        }
    }

    func cancel() {
        configuration = nil
        guard let request = pending else { return }
        pending = nil
        request.continuation.resume(throwing: CancellationError())
    }

    private func finish(_ id: UUID, _ result: Result<[String], Error>) {
        guard let request = pending, request.id == id else { return }
        pending = nil
        configuration = nil
        request.continuation.resume(with: result)
    }
}

@available(macOS 15.0, *)
private struct BridgeView: View {
    @ObservedObject var model: BridgeModel

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .translationTask(model.configuration) { session in
                await model.perform(using: session)
            }
    }
}
#endif
