import AVFoundation
import Speech

/// Tryb offline: rozpoznawanie mowy Apple na urządzeniu (gdy dostępne dla języka).
/// Segmenty są zamykane po pauzie, potem startuje nowe zadanie – bez limitów długości.
final class AppleSpeechEngine: TranscriptionEngine, @unchecked Sendable {

    var onEvent: (@MainActor (EngineEvent) -> Void)?
    let providesTranslation = false
    var displayName: String { onDevice ? "Apple (na urządzeniu)" : "Apple (serwer)" }

    let languageCode: String
    private let locale: Locale
    private let contextualStrings: [String]
    private let pauseSeconds: Double

    private let queue = DispatchQueue(label: "courtside.apple-speech")
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?

    // Stan – dostęp na `queue`
    private var recognizer: SFSpeechRecognizer?
    private var tasks: [UUID: SFSpeechRecognitionTask] = [:]
    private var currentID = UUID()
    private var currentText = ""
    private var segmentStart = Date()
    private var lastResultAt = Date()
    private var running = false
    private var closedIDs = Set<UUID>()
    private var textIDs = Set<UUID>()
    private var timer: DispatchSourceTimer?
    private var onDevice = false

    init(languageCode: String, contextualStrings: [String], pauseSeconds: Double) {
        self.languageCode = languageCode
        self.locale = Locale(identifier: languageCode == "pl" ? "pl-PL" : "en-US")
        self.contextualStrings = contextualStrings
        self.pauseSeconds = pauseSeconds
    }

    static func supportsOnDevice(languageCode: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: languageCode == "pl" ? "pl-PL" : "en-US"))?.supportsOnDeviceRecognition ?? false
    }

    func start() async throws {
        let status = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard status == .authorized else {
            throw EngineError.message("Brak zgody na rozpoznawanie mowy. Włącz ją w Ustawieniach iOS → Courtside.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw EngineError.message("Rozpoznawanie mowy dla \(languageCode.uppercased()) jest teraz niedostępne.")
        }
        queue.sync {
            self.recognizer = recognizer
            self.onDevice = recognizer.supportsOnDeviceRecognition
            self.running = true
            self.beginTask()
            self.startTimer()
        }
        deliver(.connected)
    }

    func stop() async {
        queue.sync {
            running = false
            timer?.cancel()
            timer = nil
            request?.endAudio()
        }
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        queue.sync {
            closeSegment(currentID)
            tasks.values.forEach { $0.cancel() }
            tasks.removeAll()
            request = nil
        }
    }

    func handle(buffer: AVAudioPCMBuffer) {
        request?.append(buffer)
    }

    private var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return _request }
        set { lock.lock(); _request = newValue; lock.unlock() }
    }

    // MARK: - Na `queue`

    private func beginTask() {
        guard let recognizer, running else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = contextualStrings

        let id = UUID()
        currentID = id
        currentText = ""
        segmentStart = Date()
        lastResultAt = Date()
        request = req

        tasks[id] = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            self.queue.async { self.onResult(id: id, text: text, isFinal: isFinal, failed: error != nil) }
        }
    }

    private func onResult(id: UUID, text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty, !closedIDs.contains(id) {
            textIDs.insert(id)
            if id == currentID {
                if text != currentText { lastResultAt = Date() }
                currentText = text
            }
            deliver(.update(SegmentUpdate(id: id, original: text, translation: nil,
                                          language: languageCode, speaker: nil, isOpen: !isFinal)))
        }
        if isFinal || failed {
            closeSegment(id)
            tasks[id] = nil
            if failed && id == currentID && running {
                // Zadanie padło (np. cisza) – startujemy nowe po chwili.
                request = nil
                queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.running, self.currentID == id else { return }
                    self.beginTask()
                }
            }
        }
    }

    private func startTimer() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.3, repeating: 0.3)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        guard running, !currentText.isEmpty else { return }
        let silence = Date().timeIntervalSince(lastResultAt)
        let length = Date().timeIntervalSince(segmentStart)
        if silence > pauseSeconds || length > 50 {
            let oldID = currentID
            request?.endAudio()
            beginTask()
            // Zabezpieczenie, gdyby stare zadanie nie oddało wyniku końcowego.
            queue.asyncAfter(deadline: .now() + 3) { [weak self] in self?.closeSegment(oldID) }
        }
    }

    private func closeSegment(_ id: UUID) {
        guard !closedIDs.contains(id) else { return }
        closedIDs.insert(id)
        if textIDs.contains(id) { deliver(.closed(id)) }
    }
}
