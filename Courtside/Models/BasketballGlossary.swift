import Foundation

/// Słownik koszykarski: podpowiedzi dla rozpoznawania mowy i preferowane tłumaczenia.
/// Edytuj śmiało – to jest „DNA” trybu PRO.
enum BasketballGlossary {

    /// Preferowane tłumaczenia EN → PL (używane przez Soniox i Claude).
    static let translations: [(en: String, pl: String)] = [
        ("rebound", "zbiórka"),
        ("offensive rebound", "zbiórka w ataku"),
        ("defensive rebound", "zbiórka w obronie"),
        ("turnover", "strata"),
        ("assist", "asysta"),
        ("steal", "przechwyt"),
        ("block", "blok"),
        ("blocked shot", "zablokowany rzut"),
        ("three-pointer", "rzut za trzy punkty"),
        ("three-point shot", "rzut za trzy punkty"),
        ("free throw", "rzut wolny"),
        ("free throws", "rzuty wolne"),
        ("layup", "lay-up"),
        ("dunk", "wsad"),
        ("jump shot", "rzut z wyskoku"),
        ("mid-range", "półdystans"),
        ("the paint", "strefa podkoszowa"),
        ("fast break", "kontratak"),
        ("transition", "gra w przejściu"),
        ("transition defense", "powrót do obrony"),
        ("half-court offense", "atak pozycyjny"),
        ("zone defense", "obrona strefowa"),
        ("man-to-man defense", "obrona każdy swego"),
        ("full-court press", "pressing na całym boisku"),
        ("screen", "zasłona"),
        ("pick and roll", "pick and roll"),
        ("pick and pop", "pick and pop"),
        ("box out", "zastawienie"),
        ("help defense", "pomoc w obronie"),
        ("switch", "zmiana krycia"),
        ("double team", "podwojenie"),
        ("foul trouble", "problemy z faulami"),
        ("technical foul", "faul techniczny"),
        ("unsportsmanlike foul", "faul niesportowy"),
        ("flagrant foul", "faul niesportowy"),
        ("and-one", "akcja 2+1"),
        ("shot clock", "zegar 24 sekund"),
        ("timeout", "czas"),
        ("overtime", "dogrywka"),
        ("buzzer-beater", "rzut równo z syreną"),
        ("bench", "ławka"),
        ("second unit", "druga piątka"),
        ("starting five", "pierwsza piątka"),
        ("starting lineup", "wyjściowa piątka"),
        ("point guard", "rozgrywający"),
        ("shooting guard", "rzucający obrońca"),
        ("small forward", "niski skrzydłowy"),
        ("power forward", "silny skrzydłowy"),
        ("center", "środkowy"),
        ("big man", "podkoszowy"),
        ("rotation", "rotacja"),
        ("playoffs", "play-offy"),
        ("regular season", "sezon zasadniczy"),
        ("home court", "własny parkiet"),
        ("road game", "mecz wyjazdowy"),
        ("back-to-back", "mecz dzień po dniu"),
        ("second-chance points", "punkty z drugiej szansy"),
        ("points in the paint", "punkty spod kosza"),
        ("field goal percentage", "skuteczność z gry"),
        ("shooting percentage", "skuteczność rzutów"),
        ("game plan", "plan na mecz"),
        ("scouting report", "raport scoutingowy"),
        ("head coach", "trener"),
        ("assistant coach", "asystent trenera"),
        ("referees", "sędziowie"),
    ]

    /// Dodatkowe terminy (żargon, rozgrywki) – tylko jako podpowiedź do rozpoznawania.
    static let extraTerms: [String] = [
        "EuroLeague", "EuroCup", "Basketball Champions League", "FIBA Europe Cup", "FIBA",
        "PGE Basket Liga", "Orlen Basket Liga", "NBA", "G League", "NCAA",
        "clutch", "momentum", "spacing", "mismatch", "drop coverage", "hedge", "ICE",
        "closeout", "corner three", "post-up", "isolation", "floater", "alley-oop",
        "plus-minus", "efficiency", "pace", "pick-and-roll", "DHO", "handoff",
        "stretch four", "rim protection", "and one", "triple-double", "double-double",
    ]

    /// Terminy polskie (pytania dziennikarzy, polscy trenerzy).
    static let polishTerms: [String] = [
        "zbiórka", "strata", "asysta", "przechwyt", "rzut za trzy", "rzuty wolne", "dogrywka",
        "kontratak", "obrona strefowa", "pick and roll", "play-offy", "sezon zasadniczy",
        "PGE Basket Liga", "Puchar Polski", "kadra", "rozgrywający", "środkowy", "skrzydłowy",
    ]

    /// Lista dla Apple SFSpeechRecognizer (max ~100 pozycji).
    static func contextualStrings(language: String, roster: [String]) -> [String] {
        let base = language == "pl" ? polishTerms : translations.map(\.en) + extraTerms
        return Array((roster + base).prefix(100))
    }

    /// Tekstowa wersja słownika do promptu Claude.
    static func promptGlossary(source: String, target: String) -> String {
        let pairs = translations.map { source == "pl" ? "\($0.pl) → \($0.en)" : "\($0.en) → \($0.pl)" }
        return pairs.joined(separator: "\n")
    }
}
