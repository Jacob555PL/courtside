import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LiveSession.self) private var live
    @Environment(LeagueStore.self) private var league
    @Environment(\.dismiss) private var dismiss

    @State private var sonioxKey = ""
    @State private var anthropicKey = ""

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    Picker("Silnik", selection: $settings.engineMode) {
                        ForEach(EngineMode.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Kierunek", selection: $settings.translationMode) {
                        ForEach(TranslationMode.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: settings.translationMode) { live.translationModeChanged() }
                } header: {
                    Text("Tryb pracy")
                } footer: {
                    Text("PRO: automatyczne wykrywanie EN/PL, rozpoznawanie mówców, słownik koszykarski, odporność na akcenty. Wymaga internetu.\nOffline: działa bez sieci, język przełączasz ręcznie.\nZmiany działają od następnego startu nagrywania.")
                }
                .disabled(live.isRunning)

                Section {
                    SecureField("Klucz Soniox", text: $sonioxKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: sonioxKey) { Keychain.set(sonioxKey, for: .soniox) }
                    SecureField("Klucz Anthropic (Claude)", text: $anthropicKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: anthropicKey) { Keychain.set(anthropicKey, for: .anthropic) }
                } header: {
                    Text("Klucze API (tryb PRO)")
                } footer: {
                    Text("Klucze są zapisane w pęku kluczy iPhone'a. Soniox: console.soniox.com · Anthropic: console.anthropic.com")
                }

                Section {
                    Toggle("Dopracowanie tłumaczenia przez Claude", isOn: $settings.claudeRefine)
                    Picker("Model", selection: $settings.claudeModel) {
                        ForEach(ClaudeModelOption.all) { Text($0.title).tag($0.id) }
                    }
                    .disabled(!settings.claudeRefine)
                    Toggle("Rozpoznawanie mówców", isOn: $settings.diarization)
                } header: {
                    Text("Jakość PRO")
                } footer: {
                    Text("Tłumaczenie pojawia się na żywo, a po każdej pauzie Claude poprawia je z kontekstem koszykarskim i nazwiskami (zielona pieczątka ✓). Haiku jest najszybszy, Opus najdokładniejszy.")
                }

                Section {
                    TextField("Rozgrywki", text: $settings.competition)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Dodatkowe nazwiska – jedno w linii (np. hala, sponsor, nowy zawodnik)").font(.footnote).foregroundStyle(.secondary)
                        TextEditor(text: $settings.rosterText)
                            .frame(minHeight: 140)
                            .font(.system(size: 15))
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("Kontekst meczu")
                } footer: {
                    Text("Składy obu drużyn i trenerzy są dodawane automatycznie po wybraniu meczu (ikona boiska na ekranie głównym). Tu dopisz tylko to, czego brakuje.")
                }

                Section {
                    LabeledContent("Dane", value: league.data.map { "\($0.games.count) meczów · \($0.generatedAt.prefix(10))" } ?? "brak")
                    TextField("URL do plk_data.json (opcjonalnie)", text: $settings.leagueDataURL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button(league.isUpdating ? "Aktualizuję…" : "Aktualizuj dane ligi") {
                        Task { await league.update(from: settings.leagueDataURL) }
                    }
                    .disabled(league.isUpdating)
                    if let msg = league.updateMessage { Text(msg).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Dane PLK (terminarz i składy)")
                } footer: {
                    Text("Dane są wbudowane w aplikację. Aktualizacja działa z publicznego adresu pliku (np. raw.githubusercontent.com Twojego repozytorium), który co tydzień odświeża GitHub Actions.")
                }

                Section("Wyświetlanie") {
                    Toggle("Pokazuj oryginał nad tłumaczeniem", isOn: $settings.showOriginal)
                    VStack(alignment: .leading) {
                        Text("Wielkość tekstu: \(Int(settings.fontScale * 100))%")
                        Slider(value: $settings.fontScale, in: 0.8...1.8, step: 0.1)
                    }
                }

                Section {
                    Toggle("Nagrywaj dźwięk (kopia zapasowa)", isOn: $settings.recordAudio)
                    VStack(alignment: .leading) {
                        Text("Pauza kończąca zdanie (offline): \(settings.pauseSeconds, specifier: "%.1f") s")
                        Slider(value: $settings.pauseSeconds, in: 0.6...2.5, step: 0.1)
                    }
                    LabeledContent("Rozpoznawanie EN na urządzeniu", value: AppleSpeechEngine.supportsOnDevice(languageCode: "en") ? "tak" : "nie (serwer)")
                    LabeledContent("Rozpoznawanie PL na urządzeniu", value: AppleSpeechEngine.supportsOnDevice(languageCode: "pl") ? "tak" : "nie (serwer)")
                    Button("Przygotuj tłumaczenie offline EN → PL") {
                        live.translator.setLanguages(source: "en", target: "pl")
                        live.translator.enqueue(id: UUID(), text: "Great defensive effort tonight.", isFinal: true)
                    }
                    if let err = live.translator.lastError {
                        Text(err).font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("Nagrania i offline")
                } footer: {
                    Text("Nagrania i transkrypcje są w aplikacji Pliki → Na moim iPhonie → Courtside. Przed konferencją kliknij „Przygotuj tłumaczenie offline”, żeby pobrać pakiety językowe.")
                }
            }
            .navigationTitle("Ustawienia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Gotowe") { dismiss() } }
            }
            .onAppear {
                sonioxKey = Keychain.get(.soniox) ?? ""
                anthropicKey = Keychain.get(.anthropic) ?? ""
            }
        }
        .preferredColorScheme(.dark)
    }
}
