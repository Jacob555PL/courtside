import SwiftUI

@main
struct CourtsideApp: App {
    @State private var settings: AppSettings
    @State private var live: LiveSession
    @State private var league: LeagueStore

    init() {
        let settings = AppSettings()
        let league = LeagueStore()
        _settings = State(initialValue: settings)
        _league = State(initialValue: league)
        _live = State(initialValue: LiveSession(settings: settings, league: league))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(settings)
                .environment(live)
                .environment(league)
        }
    }
}

enum Theme {
    static let bg = Color(red: 0.04, green: 0.045, blue: 0.055)
    static let card = Color(red: 0.09, green: 0.10, blue: 0.12)
    static let cardLive = Color(red: 0.12, green: 0.10, blue: 0.08)
    static let line = Color.white.opacity(0.08)
    static let accent = Color(red: 1.0, green: 0.48, blue: 0.12)   // pomarańcz piłki
    static let live = Color(red: 1.0, green: 0.23, blue: 0.23)
    static let secondaryText = Color.white.opacity(0.55)
}
