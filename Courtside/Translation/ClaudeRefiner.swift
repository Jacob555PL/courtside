import Foundation

/// Dopracowanie tłumaczenia przez Claude po zamknięciu każdego fragmentu.
/// Ma pełny kontekst koszykarski: słownik, nazwiska, klub, rywala, poprzednie zdania.
/// Wywołanie przez REST (Swift nie ma oficjalnego SDK Anthropic).
struct ClaudeRefiner {
    let apiKey: String
    let model: String

    struct Context {
        var club: String
        var opponent: String
        var competition: String
        var roster: [String]
        var speakers: [String] = []
        var previous: [String]   // poprzednie zdania tej samej wypowiedzi (oryginał)
    }

    enum RefineError: LocalizedError {
        case http(Int, String)
        case refused
        case empty
        var errorDescription: String? {
            switch self {
            case .http(let code, let msg): return "Claude \(code): \(msg)"
            case .refused: return "Claude odmówił tłumaczenia tego fragmentu."
            case .empty: return "Claude zwrócił pustą odpowiedź."
            }
        }
    }

    func translate(_ text: String, source: String, target: String, context: Context) async throws -> String {
        try await complete(system: systemPrompt(source: source, target: target, context: context),
                           user: userMessage(text, source: source, context: context),
                           effort: "low", maxTokens: 4096, timeout: 25)
    }

    /// Po konferencji: lead, najważniejsze cytaty i wpis do social mediów – gotowe dla działu prasowego.
    func summarize(transcript: String, club: String, opponent: String, speakers: [String]) async throws -> String {
        let system = """
        You are the press officer of the basketball club \(club.isEmpty ? "" : club). \
        You receive a press conference transcript (original + live Polish translation, made by speech recognition). \
        Write in Polish, in professional sports-journalism style. Do not invent facts; quote only what was said.

        Return exactly these sections:
        LEAD – 2–3 zdania na stronę klubu.
        NAJWAŻNIEJSZE CYTATY – 3–5 cytatów po polsku, każdy z nazwiskiem mówcy.
        POST – 1 krótki wpis na social media (max 280 znaków).
        """
        var user = ""
        if !opponent.isEmpty { user += "Rywal: \(opponent)\n" }
        if !speakers.isEmpty { user += "Mówcy: \(speakers.joined(separator: "; "))\n" }
        user += "<transcript>\n\(transcript)\n</transcript>"
        return try await complete(system: system, user: user, effort: "medium", maxTokens: 16000, timeout: 90)
    }

    private func complete(system: String, user: String, effort: String, maxTokens: Int, timeout: TimeInterval) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")

        var body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": user]],
            // Tłumaczenie: niski wysiłek = najmniejsze opóźnienie.
            "output_config": ["effort": effort],
        ]
        // Automatyczny model zapasowy przy odmowie (nie dotyczy Haiku).
        if !model.contains("haiku") {
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "błąd sieci"
            throw RefineError.http(status, message)
        }
        if json["stop_reason"] as? String == "refusal" { throw RefineError.refused }

        let blocks = json["content"] as? [[String: Any]] ?? []
        let output = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmed
        guard !output.isEmpty else { throw RefineError.empty }
        return output
    }

    private func languageName(_ code: String) -> String {
        code == "pl" ? "Polish" : "English"
    }

    private func systemPrompt(source: String, target: String, context: Context) -> String {
        var lines: [String] = []
        lines.append("""
        You are a professional sports interpreter working live at a press conference of a basketball club in Poland. \
        You translate what coaches and players say from \(languageName(source)) into \(languageName(target)) so a club press officer can read it aloud immediately.

        The source text comes from live speech recognition. Speakers are often non-native English speakers with strong accents, \
        so the transcript may contain misheard words. Use the basketball context to silently fix obvious recognition errors \
        (e.g. a misheard player name or basketball term).

        Rules:
        - Output only the translation. No quotes, no notes, no explanations.
        - Write natural, fluent \(languageName(target)) as used by sports journalists, not word-for-word.
        - Keep the speaker's tone, first person, and meaning. Do not add or omit content.
        - Keep names of people, clubs and leagues exactly as spelled in the roster below.
        - Use the basketball glossary for terminology.
        - Numbers and stats as digits (e.g. 18 punktów, 7 zbiórek).
        """)
        if !context.club.isEmpty { lines.append("Club: \(context.club)") }
        if !context.opponent.isEmpty { lines.append("Opponent: \(context.opponent)") }
        if !context.competition.isEmpty { lines.append("Competition: \(context.competition)") }
        if !context.speakers.isEmpty {
            lines.append("Speaker(s) at this press conference (use the correct grammatical gender and first person):\n" + context.speakers.joined(separator: "\n"))
        }
        if !context.roster.isEmpty { lines.append("Roster and names (exact spelling):\n" + context.roster.joined(separator: "\n")) }
        lines.append("Basketball glossary:\n" + BasketballGlossary.promptGlossary(source: source, target: target))
        return lines.joined(separator: "\n\n")
    }

    private func userMessage(_ text: String, source: String, context: Context) -> String {
        var msg = ""
        if !context.previous.isEmpty {
            msg += "<previous_sentences_for_context>\n\(context.previous.joined(separator: " "))\n</previous_sentences_for_context>\n\n"
        }
        msg += "Translate this fragment:\n<fragment>\n\(text)\n</fragment>"
        return msg
    }
}
