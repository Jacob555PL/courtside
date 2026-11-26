import Foundation

/// Jeden fragment wypowiedzi zamknięty pauzą (endpoint).
struct Segment: Identifiable, Equatable, Codable {
    let id: UUID
    var createdAt: Date
    var speaker: String?
    var language: String?          // "en", "pl", ...
    var original: String = ""
    var translation: String = ""   // tłumaczenie na żywo (Soniox / Apple)
    var refined: String?           // tłumaczenie dopracowane przez Claude
    var refining = false
    var isOpen = true
    var starred = false

    var bestTranslation: String { refined ?? translation }
}

/// Kolejne segmenty tego samego mówcy (albo w tym samym języku) = jedna „wypowiedź”.
struct SegmentBlock: Identifiable {
    let id: UUID
    var speaker: String?
    var language: String?
    var segments: [Segment]

    var startedAt: Date { segments.first?.createdAt ?? Date() }
    var original: String { segments.map { $0.original.trimmed }.filter { !$0.isEmpty }.joined(separator: " ") }
    var translation: String { segments.map { $0.bestTranslation.trimmed }.filter { !$0.isEmpty }.joined(separator: " ") }
    var hasTranslation: Bool { !translation.isEmpty }
    var isOpen: Bool { segments.contains { $0.isOpen } }
    var isRefining: Bool { segments.contains { $0.refining } }
    var isFullyRefined: Bool { !segments.isEmpty && segments.allSatisfy { $0.refined != nil } }
    var isStarred: Bool { segments.contains { $0.starred } }

    var title: String {
        var parts: [String] = []
        if let speaker { parts.append("MÓWCA \(speaker)") }
        if let language { parts.append(language.uppercased()) }
        return parts.isEmpty ? "WYPOWIEDŹ" : parts.joined(separator: " · ")
    }
}

/// Aktualizacja segmentu wysyłana przez silnik rozpoznawania.
struct SegmentUpdate {
    let id: UUID
    var original: String?
    var translation: String?
    var language: String?
    var speaker: String?
    var isOpen: Bool
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
