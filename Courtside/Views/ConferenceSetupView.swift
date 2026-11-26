import SwiftUI

/// Przygotowanie konferencji: wybór meczu (dane z plk.pl) i osób, które przyjdą do sali.
struct ConferenceSetupView: View {
    @Environment(LiveSession.self) private var live
    @Environment(LeagueStore.self) private var league
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var showAway = false
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                if league.data == nil {
                    Text("Brak danych ligi. Uruchom tools/plk_scraper.py i zbuduj aplikację ponownie.")
                        .foregroundStyle(.secondary)
                } else {
                    gamesSection
                    if let game = live.selectedGame {
                        speakersSection(game)
                    }
                }
            }
            .searchable(text: $search, prompt: "Szukaj zawodnika")
            .navigationTitle("Konferencja")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { dismiss() } }
            }
            .onAppear {
                if live.selectedGame == nil, let g = league.suggestedHomeGame { live.selectGame(g) }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Mecze

    private var gamesSection: some View {
        Section {
            Toggle("Pokaż też mecze wyjazdowe", isOn: $showAway)
            ForEach(showAway ? league.allGames : league.homeGames) { game in
                Button { live.selectGame(game) } label: { gameRow(game) }
                    .buttonStyle(.plain)
            }
        } header: {
            Text("Mecz – \(league.data?.league ?? "") \(league.data?.season ?? "")")
        } footer: {
            if let d = league.data { Text("Dane: plk.pl, stan na \(d.generatedAt.prefix(10)).") }
        }
    }

    private func gameRow(_ game: Game) -> some View {
        let selected = settings.selectedGameID == game.id
        let suggested = league.suggestedHomeGame?.id == game.id
        return HStack(spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? Theme.accent : .secondary)
                .font(.system(size: 20))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(game.isHome ? "vs" : "@").foregroundStyle(.secondary)
                    Text(game.opponent.name).fontWeight(.semibold)
                }
                HStack(spacing: 6) {
                    Text(game.dateLabel)
                    Text("· \(game.round)")
                    if let score = game.score { Text("· \(score)").monospacedDigit() }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if suggested {
                Text("NAJBLIŻSZY")
                    .font(.system(size: 10, weight: .black))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accent.opacity(0.25)))
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: Mówcy

    @ViewBuilder
    private func speakersSection(_ game: Game) -> some View {
        let all = league.speakers(for: game)
        let filtered = search.isEmpty ? all : all.filter { $0.fullName.localizedCaseInsensitiveContains(search) }
        let teams = [league.data?.club.name ?? "", game.opponent.name]

        if !live.selectedSpeakers.isEmpty {
            Section("Na konferencji") {
                ForEach(live.selectedSpeakers) { s in
                    speakerRow(s)
                }
            }
        }
        ForEach(teams, id: \.self) { teamName in
            let people = filtered.filter { $0.teamName == teamName }
            if !people.isEmpty {
                Section(teamName) {
                    ForEach(people) { s in speakerRow(s) }
                }
            }
        }
    }

    private func speakerRow(_ s: Speaker) -> some View {
        let selected = settings.speakerIDs.contains(s.id)
        return Button { live.toggleSpeaker(s) } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.accent : .secondary)
                    .font(.system(size: 20))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.fullName).fontWeight(s.isCoach ? .bold : .regular)
                    Text(s.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(s.likelyLanguage.uppercased())
                        .font(.system(size: 11, weight: .heavy))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(s.likelyLanguage == "en" ? Color.blue.opacity(0.35) : Color.red.opacity(0.35)))
                    Text(s.country).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Podsumowanie po konferencji: lead, cytaty, post – do skopiowania.
struct SummaryView: View {
    @Environment(LiveSession.self) private var live
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if loading {
                        HStack { ProgressView(); Text("Claude przygotowuje podsumowanie…") }
                            .padding(.top, 40)
                    } else if let error {
                        Text(error).foregroundStyle(.orange)
                    } else {
                        Text(text).font(.system(size: 18)).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Podsumowanie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if !text.isEmpty {
                        ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    if !text.isEmpty { Button("Kopiuj całość") { live.copy(text) } }
                }
            }
            .task { await generate() }
        }
        .preferredColorScheme(.dark)
    }

    private func generate() async {
        guard text.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do { text = try await live.summarize() } catch { self.error = error.localizedDescription }
    }
}
