import SwiftUI
import Translation

struct ContentView: View {
    @Environment(LiveSession.self) private var live
    @Environment(AppSettings.self) private var settings
    @State private var showSettings = false
    @State private var showSetup = false
    @State private var showSummary = false
    @State private var confirmClear = false
    @State private var autoScroll = true

    var body: some View {
        VStack(spacing: 0) {
            header
            if let error = live.errorMessage { errorBanner(error) }
            Rectangle().fill(Theme.line).frame(height: 1)
            transcript
            Rectangle().fill(Theme.line).frame(height: 1)
            controls
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .overlay(alignment: .top) { toastView }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showSetup) { ConferenceSetupView() }
        .sheet(isPresented: $showSummary) { SummaryView() }
        .translationTask(live.translator.configuration) { session in
            await live.translator.run(session)
        }
        .confirmationDialog("Wyczyścić transkrypcję?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Wyczyść (kopia zostaje w Plikach)", role: .destructive) { live.clear() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("COURTSIDE")
                    .font(.system(size: 14, weight: .black))
                    .tracking(3)
                    .foregroundStyle(Theme.accent)
                Text(engineLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                Button { showSetup = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sportscourt.fill")
                        Text(matchLabel).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            if live.isRunning, let start = live.startedAt {
                HStack(spacing: 6) {
                    Circle().fill(Theme.live).frame(width: 9, height: 9)
                    TimelineView(.periodic(from: start, by: 1)) { context in
                        Text(elapsed(from: start, to: context.date))
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Theme.live.opacity(0.15)))
            }
            Button { autoScroll.toggle() } label: {
                Image(systemName: autoScroll ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(autoScroll ? Theme.accent : Theme.secondaryText)
            }
            .accessibilityLabel("Automatyczne przewijanie")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.85))
            }
            .accessibilityLabel("Ustawienia")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var matchLabel: String {
        guard let game = live.selectedGame else { return "Wybierz mecz i mówców" }
        let names = live.selectedSpeakers.map(\.lastName).joined(separator: ", ")
        return "vs \(game.opponent.name)" + (names.isEmpty ? "" : " · \(names)")
    }

    private var engineLabel: String {
        switch settings.engineMode {
        case .pro:
            let refine = settings.claudeRefine && Keychain.get(.anthropic) != nil ? " + Claude" : ""
            return "PRO · Soniox\(refine) · \(settings.translationMode.title)"
        case .offline:
            return "OFFLINE · Apple · \(settings.offlineLanguage.uppercased())"
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.system(size: 14)).foregroundStyle(.white)
            Spacer()
            Button { live.errorMessage = nil } label: { Image(systemName: "xmark").foregroundStyle(Theme.secondaryText) }
        }
        .padding(12)
        .background(Color.yellow.opacity(0.12))
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if live.segments.isEmpty { emptyState }
                    ForEach(live.blocks) { block in
                        BlockCard(block: block)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .onChange(of: live.revision) {
                guard autoScroll else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "basketball.fill")
                .font(.system(size: 54))
                .foregroundStyle(Theme.accent.opacity(0.9))
            Text("Gotowy do konferencji")
                .font(.system(size: 22, weight: .bold))
            Text("Naciśnij przycisk nagrywania. Angielskie wypowiedzi pojawią się od razu z tłumaczeniem na polski.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
        }
        .padding(.top, 80)
    }

    // MARK: Controls

    private var controls: some View {
        HStack(alignment: .center) {
            languageControl
                .frame(maxWidth: .infinity, alignment: .leading)
            RecordButton(isRunning: live.isRunning, isBusy: live.isStarting, level: live.level) {
                live.toggle()
            }
            Menu {
                ShareLink(item: live.exportText()) { Label("Udostępnij całą transkrypcję", systemImage: "square.and.arrow.up") }
                ShareLink(item: live.exportText(onlyStarred: true)) { Label("Udostępnij tylko ⭐ cytaty", systemImage: "star") }
                Button { live.copy(live.blocks.last?.translation ?? "", label: "Skopiowano ostatnie tłumaczenie") } label: {
                    Label("Kopiuj ostatnie tłumaczenie", systemImage: "doc.on.doc")
                }
                Button { showSummary = true } label: {
                    Label("Podsumowanie i cytaty (Claude)", systemImage: "sparkles")
                }
                .disabled(live.segments.isEmpty)
                Button { showSetup = true } label: { Label("Mecz i mówcy", systemImage: "sportscourt") }
                Divider()
                Button(role: .destructive) { confirmClear = true } label: { Label("Wyczyść", systemImage: "trash") }
                    .disabled(live.isRunning)
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.bg)
    }

    @ViewBuilder
    private var languageControl: some View {
        if settings.engineMode == .offline {
            HStack(spacing: 0) {
                ForEach(["en", "pl"], id: \.self) { code in
                    Button { live.setOfflineLanguage(code) } label: {
                        Text(code.uppercased())
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 48, height: 40)
                            .background(settings.offlineLanguage == code ? Theme.accent : Color.white.opacity(0.08))
                            .foregroundStyle(settings.offlineLanguage == code ? .black : .white)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("AUTO").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.secondaryText)
                Text((live.lastDetectedLanguage ?? "EN/PL").uppercased())
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }

    // MARK: Toast

    @ViewBuilder
    private var toastView: some View {
        if let toast = live.toast {
            Text(toast)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Capsule().fill(Color.white.opacity(0.15)).background(.ultraThinMaterial, in: Capsule()))
                .padding(.top, 60)
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeOut, value: live.toast)
        }
    }

    private func elapsed(from start: Date, to now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

struct RecordButton: View {
    let isRunning: Bool
    let isBusy: Bool
    let level: Float
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .stroke(Theme.live.opacity(0.35), lineWidth: 4)
                    .frame(width: 84, height: 84)
                    .scaleEffect(isRunning ? 1 + CGFloat(level) * 0.25 : 1)
                    .animation(.easeOut(duration: 0.1), value: level)
                Circle()
                    .fill(isRunning ? Theme.live : Color.white)
                    .frame(width: 70, height: 70)
                if isBusy {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: isRunning ? "stop.fill" : "mic.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(isRunning ? .white : Theme.live)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(isRunning ? "Zatrzymaj" : "Nagrywaj")
    }
}
