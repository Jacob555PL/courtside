import Foundation
import Observation

// Dane z plk.pl generowane skryptem tools/plk_scraper.py (Resources/plk_data.json).

struct LeagueData: Codable {
    let league: String
    let season: String
    let generatedAt: String
    let club: TeamRef
    let games: [Game]
    let teams: [String: Team]
}

struct TeamRef: Codable, Hashable {
    let id: Int
    let name: String
}

struct Game: Codable, Identifiable, Hashable {
    let id: Int
    let round: String
    let date: String
    let home: TeamRef
    let away: TeamRef
    let isHome: Bool
    let url: String
    let score: String?
    let timeTBD: Bool?

    var dateValue: Date { Game.parser.date(from: date) ?? .distantPast }
    var opponent: TeamRef { isHome ? away : home }

    var dateLabel: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = (timeTBD ?? false) ? "EEE d MMM" : "EEE d MMM, HH:mm"
        return f.string(from: dateValue)
    }

    static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Warsaw")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()
}

struct Team: Codable {
    let id: Int
    let name: String
    let coaches: [Coach]
    let players: [Player]
}

struct Coach: Codable, Hashable {
    let firstName: String
    let lastName: String
    let country: String
    let role: String
}

struct Player: Codable, Hashable {
    let firstName: String
    let lastName: String
    let country: String
    let number: Int?
    let position: String
    let height: Int?
}

/// Osoba, która może wystąpić na konferencji.
struct Speaker: Identifiable, Hashable {
    let id: String
    let firstName: String
    let lastName: String
    let teamName: String
    let role: String          // "Trener", "Zawodnik"
    let detail: String        // "#1 · rozgrywający"
    let country: String
    let isCoach: Bool

    var fullName: String { "\(firstName) \(lastName)".trimmed }
    /// Polacy zwykle mówią po polsku, obcokrajowcy po angielsku.
    var likelyLanguage: String { country == "Polska" ? "pl" : "en" }

    /// Opis dla Claude (rola, drużyna, narodowość – m.in. dla poprawnej formy gramatycznej).
    var promptDescription: String {
        "\(fullName) – \(isCoach ? role.lowercased() : "zawodnik") \(teamName), narodowość: \(country)"
    }
}

extension Team {
    var speakers: [Speaker] {
        let c = coaches.map { c in
            Speaker(id: "\(id)-c-\(c.firstName)-\(c.lastName)", firstName: c.firstName, lastName: c.lastName,
                    teamName: name, role: c.role, detail: c.role, country: c.country, isCoach: true)
        }
        let p = players.sorted { ($0.number ?? 999) < ($1.number ?? 999) }.map { p in
            Speaker(id: "\(id)-p-\(p.firstName)-\(p.lastName)", firstName: p.firstName, lastName: p.lastName,
                    teamName: name, role: "Zawodnik",
                    detail: [p.number.map { "#\($0)" }, p.position.isEmpty ? nil : p.position].compactMap { $0 }.joined(separator: " · "),
                    country: p.country, isCoach: false)
        }
        return c + p
    }

    var allNames: [String] {
        coaches.map { "\($0.firstName) \($0.lastName)" } + players.map { "\($0.firstName) \($0.lastName)" }
    }
}

/// Wczytuje dane ligi: najpierw pobraną aktualizację, potem wersję wbudowaną w aplikację.
@MainActor
@Observable
final class LeagueStore {
    var data: LeagueData?
    var isUpdating = false
    var updateMessage: String?

    private static var cacheURL: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("plk_data.json")
    }

    init() {
        if let url = Self.cacheURL, let d = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(LeagueData.self, from: d) {
            data = decoded
        } else if let url = Bundle.main.url(forResource: "plk_data", withExtension: "json"),
                  let d = try? Data(contentsOf: url) {
            data = try? JSONDecoder().decode(LeagueData.self, from: d)
        }
    }

    var homeGames: [Game] { data?.games.filter(\.isHome) ?? [] }
    var allGames: [Game] { data?.games ?? [] }

    func game(id: Int) -> Game? { data?.games.first { $0.id == id } }
    func team(id: Int) -> Team? { data?.teams[String(id)] }

    /// Najbliższy mecz domowy od dziś (albo ostatni, jeśli sezon się skończył).
    var suggestedHomeGame: Game? {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return homeGames.first { $0.dateValue >= startOfToday } ?? homeGames.last
    }

    func speakers(for game: Game) -> [Speaker] {
        guard let data else { return [] }
        let own = team(id: data.club.id)?.speakers ?? []
        let opp = team(id: game.opponent.id)?.speakers ?? []
        return own + opp
    }

    func names(for game: Game) -> [String] {
        guard let data else { return [] }
        return [team(id: data.club.id), team(id: game.opponent.id)].compactMap { $0 }.flatMap(\.allNames)
    }

    /// Opcjonalna aktualizacja z adresu URL (np. plik JSON z repozytorium odświeżany przez GitHub Actions).
    func update(from urlString: String) async {
        guard let url = URL(string: urlString.trimmed), !urlString.trimmed.isEmpty else {
            updateMessage = "Podaj adres pliku plk_data.json"
            return
        }
        isUpdating = true
        defer { isUpdating = false }
        do {
            let (d, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(LeagueData.self, from: d)
            data = decoded
            if let cache = Self.cacheURL { try? d.write(to: cache) }
            updateMessage = "Zaktualizowano: \(decoded.games.count) meczów, \(decoded.teams.count) drużyn"
        } catch {
            updateMessage = "Nie udało się: \(error.localizedDescription)"
        }
    }
}
