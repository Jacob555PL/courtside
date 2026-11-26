import SwiftUI

/// Karta jednej wypowiedzi: oryginał (mniejszy) + tłumaczenie (duże, do odczytania na głos).
struct BlockCard: View {
    let block: SegmentBlock
    @Environment(LiveSession.self) private var live
    @Environment(AppSettings.self) private var settings

    private var scale: CGFloat { CGFloat(settings.fontScale) }
    private var timeText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: block.startedAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if settings.showOriginal || !block.hasTranslation {
                Text(block.original)
                    .font(.system(size: (block.hasTranslation ? 17 : 24) * scale,
                                  weight: block.hasTranslation ? .regular : .semibold))
                    .foregroundStyle(block.hasTranslation ? Theme.secondaryText : .white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }

            if block.hasTranslation {
                Text(block.translation)
                    .font(.system(size: 26 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .animation(.easeOut(duration: 0.12), value: block.translation)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(block.isOpen ? Theme.cardLive : Theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(block.isOpen ? Theme.accent.opacity(0.7) : (block.isStarred ? Color.yellow.opacity(0.5) : Theme.line),
                        lineWidth: block.isOpen ? 1.5 : 1)
        )
        .contextMenu {
            Button { live.copy(block.translation) } label: { Label("Kopiuj tłumaczenie", systemImage: "doc.on.doc") }
            Button { live.copy(block.original) } label: { Label("Kopiuj oryginał", systemImage: "text.quote") }
            Button { live.copy("\(block.original)\n\n\(block.translation)") } label: { Label("Kopiuj oba", systemImage: "doc.on.clipboard") }
            Button { live.toggleStar(block) } label: {
                Label(block.isStarred ? "Usuń gwiazdkę" : "Oznacz jako cytat", systemImage: "star")
            }
            if block.speaker != nil, !live.selectedSpeakers.isEmpty {
                Menu("Kto mówi? (MÓWCA \(block.speaker ?? ""))") {
                    ForEach(live.selectedSpeakers) { s in
                        Button(s.fullName) { live.assign(s, to: block) }
                    }
                    Button("Bez nazwiska") { live.assign(nil, to: block) }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(live.displayName(for: block).map { "\($0.uppercased()) · \((block.language ?? "").uppercased())" } ?? block.title)
                .font(.system(size: 12, weight: .heavy))
                .lineLimit(1)
                .tracking(1)
                .foregroundStyle(Theme.accent)
            Text(timeText)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.secondaryText)
            if block.isOpen {
                Text("NA ŻYWO")
                    .font(.system(size: 10, weight: .black))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.live))
            }
            Spacer()
            if block.isRefining {
                ProgressView().controlSize(.small)
            } else if block.isFullyRefined {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Dopracowane przez Claude")
            }
            Button { live.toggleStar(block) } label: {
                Image(systemName: block.isStarred ? "star.fill" : "star")
                    .foregroundStyle(block.isStarred ? .yellow : Theme.secondaryText)
            }
            Button { live.copy(block.hasTranslation ? block.translation : block.original) } label: {
                Image(systemName: "doc.on.doc").foregroundStyle(.white.opacity(0.8))
            }
        }
        .font(.system(size: 17))
        .buttonStyle(.plain)
    }
}
