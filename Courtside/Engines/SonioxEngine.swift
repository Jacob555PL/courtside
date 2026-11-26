import AVFoundation

/// Tryb PRO: Soniox real-time STT przez WebSocket.
/// Automatyczne wykrywanie języka (EN/PL), rozpoznawanie mówców, tłumaczenie strumieniowe
/// i kontekst koszykarski (terminy + nazwiska).
///
/// Cała konfiguracja API jest w `configPayload()` – jeśli Soniox zmieni nazwę modelu
/// lub pola, poprawiasz tylko tam.
final class SonioxEngine: TranscriptionEngine, @unchecked Sendable {

    struct Options {
        var apiKey: String
        var model: String = "stt-rt-v6"
        var translation: TranslationMode
        var diarization: Bool
        var context: [String: Any]
    }

    var onEvent: (@MainActor (EngineEvent) -> Void)?
    let displayName = "Soniox"
    let providesTranslation = true

    private let options: Options
    private let urlSession = URLSession(configuration: .default)
    private let queue = DispatchQueue(label: "courtside.soniox")
    private let converter = PCM16Converter()   // używany tylko na wątku audio

    // Stan – dostęp wyłącznie na `queue`
    private var socket: URLSessionWebSocketTask?
    private var running = false
    private var finished = false
    private var outgoing = Data()

    private struct Seg {
        let id = UUID()
        var finalOriginal = ""
        var finalTranslation = ""
        var langVotes: [String: Int] = [:]
        var speakerVotes: [String: Int] = [:]
        var translationDeadline = Date.distantFuture
        var language: String? { langVotes.max { $0.value < $1.value }?.key }
        var speaker: String? { speakerVotes.max { $0.value < $1.value }?.key }
    }
    private var current = Seg()
    /// Segment już zamknięty pauzą, do którego mogą jeszcze dopływać tokeny tłumaczenia.
    private var trailing: Seg?

    init(options: Options) {
        self.options = options
    }

    // MARK: - Lifecycle

    func start() async throws {
        guard let url = URL(string: "wss://stt-rt.soniox.com/transcribe-websocket") else { return }
        // Klucz wysyłany przy połączeniu (pole api_key w konfiguracji jest wycofywane).
        var request = URLRequest(url: url)
        request.setValue("Bearer \(options.apiKey)", forHTTPHeaderField: "Authorization")
        let socket = urlSession.webSocketTask(with: request)
        socket.maximumMessageSize = 8 * 1024 * 1024
        socket.resume()

        let json = try JSONSerialization.data(withJSONObject: configPayload())
        try await socket.send(.string(String(decoding: json, as: UTF8.self)))

        queue.sync {
            self.socket = socket
            self.running = true
        }
        receive(on: socket)
        deliver(.connected)
    }

    func stop() async {
        let socket: URLSessionWebSocketTask? = queue.sync {
            running = false
            if !outgoing.isEmpty, let s = self.socket {
                s.send(.data(outgoing)) { _ in }
                outgoing = Data()
            }
            return self.socket
        }
        // Pusty tekst = koniec strumienia; czytamy do odpowiedzi "finished" (max 3 s).
        try? await socket?.send(.string(""))
        for _ in 0..<30 {
            if queue.sync(execute: { finished }) { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        socket?.cancel(with: .normalClosure, reason: nil)
        queue.sync {
            closeCurrent()
            if let t = trailing { emitTrailing(t, nonFinal: ""); trailing = nil }
            self.socket = nil
        }
    }

    func handle(buffer: AVAudioPCMBuffer) {
        guard let data = converter.convert(buffer) else { return }
        queue.async {
            guard self.running, let socket = self.socket else { return }
            self.outgoing.append(data)
            // ~100 ms audio na ramkę
            if self.outgoing.count >= 3_200 {
                let chunk = self.outgoing
                self.outgoing = Data()
                socket.send(.data(chunk)) { [weak self] error in
                    if let error { self?.fail(error.localizedDescription) }
                }
            }
        }
    }

    // MARK: - Konfiguracja API

    private func configPayload() -> [String: Any] {
        var cfg: [String: Any] = [
            "model": options.model,
            "audio_format": "pcm_s16le",
            "sample_rate": 16_000,
            "num_channels": 1,
            "language_hints": ["en", "pl"],
            "enable_language_identification": true,
            "enable_endpoint_detection": true,
            "enable_speaker_diarization": options.diarization,
            "context": options.context,
        ]
        switch options.translation {
        case .enToPl:
            cfg["translation"] = ["type": "one_way", "target_language": "pl"]
        case .bidirectional:
            cfg["translation"] = ["type": "two_way", "language_a": "en", "language_b": "pl"]
        }
        return cfg
    }

    /// Kontekst koszykarski przekazywany do Soniox.
    static func makeContext(club: String, opponent: String, competition: String,
                            names: [String], speakers: [String]) -> [String: Any] {
        var general: [[String: String]] = [
            ["key": "domain", "value": "Basketball"],
            ["key": "topic", "value": "Press conference of a professional basketball club"],
        ]
        if !club.isEmpty { general.append(["key": "organization", "value": club]) }
        if !opponent.isEmpty { general.append(["key": "opponent", "value": opponent]) }
        if !competition.isEmpty { general.append(["key": "competition", "value": competition]) }
        if !speakers.isEmpty { general.append(["key": "speakers", "value": speakers.joined(separator: "; ")]) }

        let terms = names + BasketballGlossary.extraTerms + BasketballGlossary.translations.map(\.en)
        let translationTerms = BasketballGlossary.translations.map { ["source": $0.en, "target": $0.pl] }
            + names.map { ["source": $0, "target": $0] }   // nazwisk nie tłumaczymy

        return [
            "general": general,
            "text": "Pre- and post-game press conference in Poland. Coaches and players speak English (often non-native, various accents) or Polish. Journalists ask questions in Polish.",
            "terms": terms,
            "translation_terms": translationTerms,
        ]
    }

    // MARK: - Odbiór

    private func receive(on socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                var data: Data?
                switch message {
                case .string(let s): data = Data(s.utf8)
                case .data(let d): data = d
                @unknown default: data = nil
                }
                if let data { self.queue.async { self.process(data) } }
                self.receive(on: socket)
            case .failure(let error):
                self.fail(error.localizedDescription)
            }
        }
    }

    private func fail(_ message: String) {
        queue.async {
            guard self.running else { return }
            self.running = false
            self.closeCurrent()
            self.deliver(.error("Połączenie PRO przerwane: \(message)"))
        }
    }

    private func process(_ data: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }

        if let code = obj["error_code"] {
            let msg = obj["error_message"] as? String ?? "kod \(code)"
            if running {
                running = false
                closeCurrent()
                deliver(.error("Soniox: \(msg)"))
            }
            return
        }

        let now = Date()
        if let t = trailing, now > t.translationDeadline { trailing = nil }

        var nfOriginal = ""
        var nfTranslation = ""
        var nfTrailing = ""
        var trailingChanged = false

        for token in (obj["tokens"] as? [[String: Any]]) ?? [] {
            guard let text = token["text"] as? String else { continue }
            let isFinal = token["is_final"] as? Bool ?? false

            if text == "<end>" || text == "<fin>" {
                if isFinal {
                    // Pauza – zamykamy segment, tłumaczenie może jeszcze dopłynąć.
                    if !(current.finalOriginal + nfOriginal).trimmed.isEmpty {
                        current.finalOriginal += nfOriginal
                        nfOriginal = ""
                        if let t = trailing, trailingChanged { emitTrailing(t, nonFinal: nfTrailing) }
                        current.finalTranslation += nfTranslation
                        nfTranslation = ""
                        nfTrailing = ""
                        trailingChanged = false
                        var closed = current
                        closed.translationDeadline = now.addingTimeInterval(1.5)
                        emit(closed, nonFinalOriginal: "", nonFinalTranslation: "", open: false)
                        deliver(.closed(closed.id))
                        trailing = closed
                        current = Seg()
                    }
                }
                continue
            }

            if (token["translation_status"] as? String) == "translation" {
                if trailing != nil {
                    if isFinal { trailing!.finalTranslation += text } else { nfTrailing += text }
                    trailing!.translationDeadline = max(trailing!.translationDeadline, now.addingTimeInterval(0.6))
                    trailingChanged = true
                } else {
                    if isFinal { current.finalTranslation += text } else { nfTranslation += text }
                }
            } else {
                if isFinal { current.finalOriginal += text } else { nfOriginal += text }
                if let lang = token["language"] as? String { current.langVotes[lang, default: 0] += 1 }
                if let speaker = token["speaker"] { current.speakerVotes["\(speaker)", default: 0] += 1 }
            }
        }

        if let t = trailing, trailingChanged { emitTrailing(t, nonFinal: nfTrailing) }
        if !(current.finalOriginal + nfOriginal).trimmed.isEmpty {
            emit(current, nonFinalOriginal: nfOriginal, nonFinalTranslation: nfTranslation, open: true)
        }
        if obj["finished"] as? Bool == true {
            finished = true
            closeCurrent()
            deliver(.status("Sesja PRO zakończona"))
        }
    }

    private func emit(_ seg: Seg, nonFinalOriginal: String, nonFinalTranslation: String, open: Bool) {
        deliver(.update(SegmentUpdate(
            id: seg.id,
            original: seg.finalOriginal + nonFinalOriginal,
            translation: seg.finalTranslation + nonFinalTranslation,
            language: seg.language,
            speaker: options.diarization ? seg.speaker : nil,
            isOpen: open)))
    }

    private func emitTrailing(_ seg: Seg, nonFinal: String) {
        deliver(.update(SegmentUpdate(
            id: seg.id, original: nil,
            translation: seg.finalTranslation + nonFinal,
            language: nil, speaker: nil, isOpen: false)))
    }

    private func closeCurrent() {
        guard !current.finalOriginal.trimmed.isEmpty else { return }
        emit(current, nonFinalOriginal: "", nonFinalTranslation: "", open: false)
        deliver(.closed(current.id))
        trailing = current
        current = Seg()
    }
}
