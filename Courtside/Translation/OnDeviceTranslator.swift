import Foundation
import Observation
import Translation

/// Tłumaczenie na urządzeniu (Apple Translation) dla trybu offline.
/// Widok podpina `.translationTask(configuration)` i wywołuje `run(_:)`.
@MainActor
@Observable
final class OnDeviceTranslator {
    var configuration: TranslationSession.Configuration?
    var isReady = false
    var lastError: String?

    @ObservationIgnored var onResult: ((UUID, String, Bool) -> Void)?

    private struct Job { let id: UUID; var text: String; var isFinal: Bool }
    @ObservationIgnored private var jobs: [Job] = []
    @ObservationIgnored private var signal: AsyncStream<Void>.Continuation?

    func setLanguages(source: String?, target: String?) {
        guard let source, let target else {
            if configuration != nil { configuration = nil }
            return
        }
        let s = Locale.Language(identifier: source)
        let t = Locale.Language(identifier: target)
        if configuration?.source != s || configuration?.target != t {
            configuration = TranslationSession.Configuration(source: s, target: t)
        }
    }

    /// Kolejne wywołania dla tego samego segmentu są scalane (tłumaczymy tylko najnowszy tekst).
    func enqueue(id: UUID, text: String, isFinal: Bool) {
        let text = text.trimmed
        guard !text.isEmpty else { return }
        if let i = jobs.firstIndex(where: { $0.id == id }) {
            jobs[i].text = text
            jobs[i].isFinal = jobs[i].isFinal || isFinal
        } else {
            jobs.append(Job(id: id, text: text, isFinal: isFinal))
        }
        signal?.yield()
    }

    func run(_ session: TranslationSession) async {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        signal = continuation
        isReady = true
        defer { isReady = false }

        // Pobiera pakiety językowe, jeśli ich brak (pokazuje systemowy arkusz).
        do { try await session.prepareTranslation() } catch { lastError = error.localizedDescription }

        if !jobs.isEmpty { continuation.yield() }
        for await _ in stream {
            while !jobs.isEmpty {
                if Task.isCancelled { return }
                let job = jobs.removeFirst()
                do {
                    let response = try await session.translate(job.text)
                    onResult?(job.id, response.targetText, job.isFinal)
                    lastError = nil
                } catch {
                    lastError = error.localizedDescription
                }
            }
        }
    }
}
