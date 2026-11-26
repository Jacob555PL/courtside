import Foundation
import Observation

enum EngineMode: String, CaseIterable, Identifiable {
    case pro, offline
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pro: return "PRO (chmura, koszykówka)"
        case .offline: return "Offline (Apple, na urządzeniu)"
        }
    }
}

enum TranslationMode: String, CaseIterable, Identifiable {
    case enToPl, bidirectional
    var id: String { rawValue }
    var title: String {
        switch self {
        case .enToPl: return "EN → PL"
        case .bidirectional: return "EN ⇄ PL (dwukierunkowo)"
        }
    }
}

struct ClaudeModelOption: Identifiable, Hashable {
    let id: String
    let title: String
    static let all: [ClaudeModelOption] = [
        .init(id: "claude-opus-5-5", title: "Opus 5.5 – najlepsza jakość"),
        .init(id: "claude-sonnet-5-5", title: "Sonnet 5.5 – szybszy"),
        .init(id: "claude-haiku-5-5", title: "Haiku 5.5 – najszybszy, najtańszy"),
    ]
}

@Observable
final class AppSettings {
    @ObservationIgnored private let d = UserDefaults.standard

    var engineMode: EngineMode { didSet { d.set(engineMode.rawValue, forKey: "engineMode") } }
    var translationMode: TranslationMode { didSet { d.set(translationMode.rawValue, forKey: "translationMode") } }
    var claudeRefine: Bool { didSet { d.set(claudeRefine, forKey: "claudeRefine") } }
    var claudeModel: String { didSet { d.set(claudeModel, forKey: "claudeModel") } }
    var diarization: Bool { didSet { d.set(diarization, forKey: "diarization") } }
    var recordAudio: Bool { didSet { d.set(recordAudio, forKey: "recordAudio") } }
    var showOriginal: Bool { didSet { d.set(showOriginal, forKey: "showOriginal") } }
    var fontScale: Double { didSet { d.set(fontScale, forKey: "fontScale") } }
    var offlineLanguage: String { didSet { d.set(offlineLanguage, forKey: "offlineLanguage") } }
    var pauseSeconds: Double { didSet { d.set(pauseSeconds, forKey: "pauseSeconds") } }

    // Kontekst koszykarski
    var clubName: String { didSet { d.set(clubName, forKey: "clubName") } }
    var opponent: String { didSet { d.set(opponent, forKey: "opponent") } }
    var competition: String { didSet { d.set(competition, forKey: "competition") } }
    var rosterText: String { didSet { d.set(rosterText, forKey: "rosterText") } }

    // Mecz i mówcy (dane PLK)
    var selectedGameID: Int { didSet { d.set(selectedGameID, forKey: "selectedGameID") } }
    var speakerIDs: [String] { didSet { d.set(speakerIDs, forKey: "speakerIDs") } }
    var leagueDataURL: String { didSet { d.set(leagueDataURL, forKey: "leagueDataURL") } }

    init() {
        let d = UserDefaults.standard
        engineMode = EngineMode(rawValue: d.string(forKey: "engineMode") ?? "") ?? .pro
        translationMode = TranslationMode(rawValue: d.string(forKey: "translationMode") ?? "") ?? .enToPl
        claudeRefine = d.object(forKey: "claudeRefine") as? Bool ?? true
        claudeModel = d.string(forKey: "claudeModel") ?? "claude-opus-5-5"
        diarization = d.object(forKey: "diarization") as? Bool ?? true
        recordAudio = d.object(forKey: "recordAudio") as? Bool ?? true
        showOriginal = d.object(forKey: "showOriginal") as? Bool ?? true
        fontScale = d.object(forKey: "fontScale") as? Double ?? 1.0
        offlineLanguage = d.string(forKey: "offlineLanguage") ?? "en"
        pauseSeconds = d.object(forKey: "pauseSeconds") as? Double ?? 1.2
        clubName = d.string(forKey: "clubName") ?? ""
        opponent = d.string(forKey: "opponent") ?? ""
        competition = d.string(forKey: "competition") ?? "PGE Basket Liga"
        rosterText = d.string(forKey: "rosterText") ?? ""
        selectedGameID = d.integer(forKey: "selectedGameID")
        speakerIDs = d.stringArray(forKey: "speakerIDs") ?? []
        leagueDataURL = d.string(forKey: "leagueDataURL") ?? ""
    }

    /// Nazwiska / nazwy wpisane przez użytkownika (jedna w linii).
    var rosterNames: [String] {
        rosterText.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
    }
}
