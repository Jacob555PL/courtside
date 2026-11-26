import AVFoundation
import Observation
import UIKit

/// Serce aplikacji: łączy mikrofon, silnik rozpoznawania, tłumaczenie i Claude.
@MainActor
@Observable
final class LiveSession {
    let settings: AppSettings
    let league: LeagueStore
    let translator = OnDeviceTranslator()

    var segments: [Segment] = []
    var revision = 0
    var isRunning = false
    var isStarting = false
    var startedAt: Date?
    var level: Float = 0
    var errorMessage: String?
    var toast: String?
    var engineName = ""
    var lastDetectedLanguage: String?
    /// Przypisanie mówców z diaryzacji ("1", "2") do nazwisk.
    var speakerNames: [String: String] = [:]

    @ObservationIgnored private var engine: TranscriptionEngine?
    @ObservationIgnored private let audio = AudioCapture()
    @ObservationIgnored private let router = AudioRouter()
    @ObservationIgnored private var lastLiveTranslation: [UUID: Date] = [:]
    @ObservationIgnored private var reconnectAttempts = 0
    @ObservationIgnored private var sessionStamp = AudioCapture.stamp()

    init(settings: AppSettings, league: LeagueStore) {
        self.settings = settings
        self.league = league
        translator.onResult = { [weak self] id, text, _ in
            self?.applyLiveTranslation(id: id, text: text)
        }
        audio.onBuffer = { [router] buffer in router.route(buffer) }
        audio.onLevel = { [weak self] value in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.level = value } }
        }
        updateTranslatorLanguages()
    }

    // MARK: - Start / stop

    func toggle() {
        Task {
            if isRunning { await stop() } else { await start() }
        }
    }

    func start() async {
        guard !isRunning, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        errorMessage = nil

        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "Brak dostępu do mikrofonu. Włącz go w Ustawieniach iOS → Courtside."
            return
        }
        do {
            updateTranslatorLanguages()
            let engine = try makeEngine()
            try await connect(engine)
            try audio.start(record: settings.recordAudio)
            if segments.isEmpty { sessionStamp = AudioCapture.stamp() }
            isRunning = true
            startedAt = Date()
            reconnectAttempts = 0
            UIApplication.shared.isIdleTimerDisabled = true
            haptic(.success)
        } catch {
            errorMessage = error.localizedDescription
            await engine?.stop()
            engine = nil
            router.engine = nil
        }
    }

    func stop() async {
        guard isRunning else { return }
        isRunning = false
        audio.stop()
        let engine = self.engine
        self.engine = nil
        router.engine = nil
        await engine?.stop()
        closeAllOpen()
        level = 0
        UIApplication.shared.isIdleTimerDisabled = false
        autosave()
        haptic(.warning)
    }

    /// Przełączenie języka w trybie offline (EN/PL) bez zatrzymywania nagrania.
    func setOfflineLanguage(_ code: String) {
        guard settings.offlineLanguage != code else { return }
        settings.offlineLanguage = code
        updateTranslatorLanguages()
        guard isRunning, settings.engineMode == .offline else { return }
        Task { await restartEngine() }
    }

    private func connect(_ engine: TranscriptionEngine) async throws {
        engine.onEvent = { [weak self] event in self?.handle(event) }
        try await engine.start()
        self.engine = engine
        router.engine = engine
        engineName = engine.displayName
    }

    private func restartEngine() async {
        let old = engine
        engine = nil
        router.engine = nil
        await old?.stop()
        closeAllOpen()
        guard isRunning else { return }
        do {
            try await connect(try makeEngine())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeEngine() throws -> TranscriptionEngine {
        switch settings.engineMode {
        case .pro:
            guard let key = Keychain.get(.soniox) else {
                throw EngineError.message("Brak klucza Soniox. Wpisz go w Ustawieniach albo przełącz na tryb Offline.")
            }
            return SonioxEngine(options: .init(
                apiKey: key,
                translation: settings.translationMode,
                diarization: settings.diarization,
                context: SonioxEngine.makeContext(club: clubName, opponent: opponentName,
                                                  competition: settings.competition,
                                                  names: effectiveRoster,
                                                  speakers: selectedSpeakers.map(\.promptDescription))))
        case .offline:
            let lang = settings.offlineLanguage
            return AppleSpeechEngine(
                languageCode: lang,
                contextualStrings: BasketballGlossary.contextualStrings(language: lang, roster: effectiveRoster),
                pauseSeconds: settings.pauseSeconds)
        }
    }

    // MARK: - Zdarzenia silnika

    private func handle(_ event: EngineEvent) {
        switch event {
        case .connected:
            errorMessage = nil
        case .status(let text):
            showToast(text)
        case .error(let message):
            errorMessage = message
            closeAllOpen()
            scheduleReconnect()
        case .update(let update):
            apply(update)
        case .closed(let id):
            segmentClosed(id)
        }
    }

    private func apply(_ u: SegmentUpdate) {
        if let i = segments.firstIndex(where: { $0.id == u.id }) {
            if let o = u.original { segments[i].original = o }
            if let t = u.translation { segments[i].translation = t }
            if let l = u.language { segments[i].language = l }
            if let s = u.speaker { segments[i].speaker = s }
            if segments[i].isOpen { segments[i].isOpen = u.isOpen }
        } else {
            guard let o = u.original, !o.trimmed.isEmpty else { return }
            segments.append(Segment(id: u.id, createdAt: Date(), speaker: u.speaker, language: u.language,
                                    original: o, translation: u.translation ?? "", isOpen: u.isOpen))
        }
        if let l = u.language { lastDetectedLanguage = l }
        revision &+= 1

        // Offline: tłumaczenie na żywo co ~0,6 s w trakcie mówienia.
        if engine?.providesTranslation == false, u.isOpen,
           let seg = segments.first(where: { $0.id == u.id }), targetLanguage(for: seg) != nil {
            let last = lastLiveTranslation[u.id] ?? .distantPast
            if Date().timeIntervalSince(last) > 0.6 {
                lastLiveTranslation[u.id] = Date()
                translator.enqueue(id: u.id, text: seg.original, isFinal: false)
            }
        }
    }

    private func segmentClosed(_ id: UUID) {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[i].isOpen = false
        revision &+= 1
        let seg = segments[i]
        if targetLanguage(for: seg) != nil {
            if engine?.providesTranslation == false || settings.engineMode == .offline {
                translator.enqueue(id: id, text: seg.original, isFinal: true)
            }
            refine(id)
        }
        autosave()
    }

    private func applyLiveTranslation(id: UUID, text: String) {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[i].translation = text
        revision &+= 1
    }

    private func closeAllOpen() {
        for i in segments.indices where segments[i].isOpen {
            segments[i].isOpen = false
            let seg = segments[i]
            if targetLanguage(for: seg) != nil { refine(seg.id) }
        }
        revision &+= 1
    }

    private func scheduleReconnect() {
        guard isRunning, reconnectAttempts < 6 else {
            if isRunning { errorMessage = (errorMessage ?? "") + "\nNie udało się wznowić. Zatrzymaj i uruchom ponownie albo przełącz na Offline." }
            return
        }
        reconnectAttempts += 1
        let delay = UInt64(min(reconnectAttempts, 4)) * 700_000_000
        Task {
            try? await Task.sleep(nanoseconds: delay)
            guard isRunning else { return }
            showToast("Wznawiam połączenie…")
            await restartEngine()
        }
    }

    // MARK: - Tłumaczenie

    /// nil = nie tłumaczymy (np. polska wypowiedź w trybie EN → PL).
    func targetLanguage(for seg: Segment) -> String? {
        let source = seg.language ?? (settings.engineMode == .offline ? settings.offlineLanguage : "en")
        if source == "pl" { return settings.translationMode == .bidirectional ? "en" : nil }
        return "pl"
    }

    private func updateTranslatorLanguages() {
        let source = settings.offlineLanguage
        if source == "pl" {
            translator.setLanguages(source: "pl", target: settings.translationMode == .bidirectional ? "en" : nil)
        } else {
            translator.setLanguages(source: "en", target: "pl")
        }
    }

    func translationModeChanged() { updateTranslatorLanguages() }

    private func refine(_ id: UUID) {
        guard settings.claudeRefine, let key = Keychain.get(.anthropic),
              let i = segments.firstIndex(where: { $0.id == id }),
              !segments[i].refining, segments[i].refined == nil,
              let target = targetLanguage(for: segments[i]) else { return }
        let seg = segments[i]
        let source = seg.language ?? (target == "pl" ? "en" : "pl")
        segments[i].refining = true

        let previous = segments[..<i].suffix(3)
            .filter { $0.speaker == seg.speaker && $0.language == seg.language }
            .map { $0.original.trimmed }
        let context = ClaudeRefiner.Context(club: clubName, opponent: opponentName,
                                            competition: settings.competition, roster: effectiveRoster,
                                            speakers: speakerDescriptions(for: seg),
                                            previous: Array(previous))
        let refiner = ClaudeRefiner(apiKey: key, model: settings.claudeModel)

        Task {
            do {
                let text = try await refiner.translate(seg.original.trimmed, source: source, target: target, context: context)
                if let j = segments.firstIndex(where: { $0.id == id }) { segments[j].refined = text }
            } catch {
                showToast(error.localizedDescription)
            }
            if let j = segments.firstIndex(where: { $0.id == id }) { segments[j].refining = false }
            revision &+= 1
            autosave()
        }
    }

    // MARK: - Mecz i mówcy

    var selectedGame: Game? { league.game(id: settings.selectedGameID) }

    var selectedSpeakers: [Speaker] {
        guard let game = selectedGame else { return [] }
        let ids = Set(settings.speakerIDs)
        return league.speakers(for: game).filter { ids.contains($0.id) }
    }

    var clubName: String { league.data?.club.name ?? settings.clubName }
    var opponentName: String { selectedGame?.opponent.name ?? settings.opponent }

    /// Nazwiska: najpierw wybrani mówcy, potem wpisane ręcznie, potem składy obu drużyn.
    var effectiveRoster: [String] {
        var seen = Set<String>()
        let all = selectedSpeakers.map(\.fullName) + settings.rosterNames + (selectedGame.map { league.names(for: $0) } ?? [])
        return all.filter { seen.insert($0).inserted }
    }

    func selectGame(_ game: Game) {
        if settings.selectedGameID != game.id {
            settings.selectedGameID = game.id
            settings.speakerIDs = []
            speakerNames = [:]
        }
        settings.opponent = game.opponent.name
        if let club = league.data?.club.name { settings.clubName = club }
        if let leagueName = league.data?.league { settings.competition = leagueName }
    }

    func toggleSpeaker(_ speaker: Speaker) {
        if let i = settings.speakerIDs.firstIndex(of: speaker.id) {
            settings.speakerIDs.remove(at: i)
        } else {
            settings.speakerIDs.append(speaker.id)
        }
    }

    /// Nazwa wyświetlana na karcie wypowiedzi.
    func displayName(for block: SegmentBlock) -> String? {
        if let sid = block.speaker, let name = speakerNames[sid] { return name }
        let speakers = selectedSpeakers.filter { $0.likelyLanguage == (block.language ?? "en") }
        return speakers.count == 1 ? speakers[0].fullName : nil
    }

    func assign(_ speaker: Speaker?, to block: SegmentBlock) {
        guard let sid = block.speaker else { return }
        speakerNames[sid] = speaker?.fullName
        revision &+= 1
    }

    private func speakerDescriptions(for seg: Segment) -> [String] {
        if let sid = seg.speaker, let name = speakerNames[sid],
           let s = selectedSpeakers.first(where: { $0.fullName == name }) {
            return ["Aktualnie mówi: " + s.promptDescription]
        }
        return selectedSpeakers.map(\.promptDescription)
    }

    // MARK: - Podsumowanie (Claude)

    func summarize() async throws -> String {
        guard let key = Keychain.get(.anthropic) else {
            throw EngineError.message("Brak klucza Anthropic w Ustawieniach.")
        }
        let refiner = ClaudeRefiner(apiKey: key, model: settings.claudeModel)
        return try await refiner.summarize(transcript: exportText(),
                                           club: clubName, opponent: opponentName,
                                           speakers: selectedSpeakers.map(\.promptDescription))
    }

    // MARK: - Bloki, kopiowanie, eksport

    var blocks: [SegmentBlock] {
        var out: [SegmentBlock] = []
        for seg in segments {
            if var last = out.last, Self.sameSpeaker(last, seg) {
                last.segments.append(seg)
                out[out.count - 1] = last
            } else {
                out.append(SegmentBlock(id: seg.id, speaker: seg.speaker, language: seg.language, segments: [seg]))
            }
        }
        return out
    }

    private static func sameSpeaker(_ block: SegmentBlock, _ seg: Segment) -> Bool {
        if let a = block.speaker, let b = seg.speaker, a != b { return false }
        if let a = block.language, let b = seg.language, a != b { return false }
        return true
    }

    func toggleStar(_ block: SegmentBlock) {
        let newValue = !block.isStarred
        let ids = Set(block.segments.map(\.id))
        for i in segments.indices where ids.contains(segments[i].id) { segments[i].starred = newValue }
        revision &+= 1
    }

    func copy(_ text: String, label: String = "Skopiowano") {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        haptic(.success)
        showToast(label)
    }

    func clear() {
        guard !isRunning else { return }
        autosave()
        segments.removeAll()
        lastLiveTranslation.removeAll()
        revision &+= 1
    }

    func exportText(onlyStarred: Bool = false) -> String {
        let df = DateFormatter()
        df.dateFormat = "dd.MM.yyyy HH:mm"
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm:ss"

        var lines = ["KONFERENCJA PRASOWA – \(df.string(from: segments.first?.createdAt ?? Date()))"]
        let header = [clubName, opponentName.isEmpty ? "" : "vs \(opponentName)", settings.competition]
            .filter { !$0.isEmpty }.joined(separator: " ")
        if !header.isEmpty { lines.append(header) }
        lines.append("")

        for block in blocks where !onlyStarred || block.isStarred {
            let who = displayName(for: block).map { "\($0) · \((block.language ?? "").uppercased())" } ?? block.title
            lines.append("[\(tf.string(from: block.startedAt))] \(who)\(block.isStarred ? " ⭐" : "")")
            lines.append("\((block.language ?? "").uppercased()): \(block.original)")
            if block.hasTranslation {
                let target = block.language == "pl" ? "EN" : "PL"
                lines.append("\(target): \(block.translation)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// Automatyczny zapis do Pliki → Courtside → Transkrypcje.
    private func autosave() {
        guard !segments.isEmpty else { return }
        let text = exportText()
        let stamp = sessionStamp
        DispatchQueue.global(qos: .utility).async {
            guard let docs = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return }
            let dir = docs.appendingPathComponent("Transkrypcje", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? text.write(to: dir.appendingPathComponent("\(stamp).txt"), atomically: true, encoding: .utf8)
        }
    }

    // MARK: - UI helpers

    func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == text { toast = nil }
        }
    }

    private func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}
