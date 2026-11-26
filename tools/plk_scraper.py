#!/usr/bin/env python3
"""
Pobiera z plk.pl terminarz wybranej drużyny oraz składy (zawodnicy + trenerzy)
wszystkich drużyn, z którymi gra. Zapisuje Courtside/Resources/plk_data.json,
który aplikacja ma wbudowany (wybór meczu i mówcy na konferencji).

Użycie:
    python3 tools/plk_scraper.py                 # Toruń (id 101)
    python3 tools/plk_scraper.py --team 101 --out Courtside/Resources/plk_data.json

Tylko biblioteka standardowa Pythona. Strony plk.pl to Next.js renderowany po
stronie serwera, więc parsujemy zwykły HTML.
"""
import argparse
import datetime as dt
import html
import json
import re
import sys
import time
import urllib.request

BASE = "https://plk.pl"
UA = "Mozilla/5.0 (compatible; CourtsideScraper/1.0)"
FIELD_KEYS = {"Funkcja", "Pozycja", "Wzrost", "Paszport", "Urodzony"}


def fetch(path: str) -> str:
    req = urllib.request.Request(BASE + path, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode("utf-8", errors="replace")


def text_lines(page: str) -> list:
    t = re.sub(r"<script.*?</script>|<style.*?</style>", "", page, flags=re.S)
    t = re.sub(r"<[^>]+>", "\n", t)
    t = html.unescape(t)
    return [l.strip() for l in t.split("\n") if l.strip()]


def strip_tags(s: str) -> str:
    return html.unescape(re.sub(r"<[^>]+>", " ", s)).strip()


# ---------------------------------------------------------------- terminarz

def season_year(month: int, season_start: int) -> int:
    return season_start if month >= 7 else season_start + 1


def parse_schedule(page: str, team_id: int, season_start: int) -> list:
    games = []
    for row in re.findall(r"<tr>(.*?)</tr>", page, flags=re.S):
        teams = re.findall(r'href="/druzyny/(\d+)/[^"]*"[^>]*>(.*?)</a>', row, flags=re.S)
        if len(teams) < 2:
            continue
        rnd = re.search(r"<span>([^<]*kolejka[^<]*)</span>", row)
        when = re.findall(r'<span class="font-bold">([^<]+)</span>', row)
        game = re.search(r'href="/mecz/(\d+)/([^"]+)"', row)
        score = re.search(r'href="/mecz/\d+/[^"]+">\s*(\d+)\D+?(\d+)\s*</a>', row)
        if not when or not game:
            continue
        home_id, home_html = teams[0]
        away_id, away_html = teams[1]
        if int(team_id) not in (int(home_id), int(away_id)):
            continue
        day, month = (int(x) for x in when[0].split("."))
        has_time = len(when) > 1 and ":" in when[1]
        hour, minute = (int(x) for x in when[1].split(":")) if has_time else (0, 0)
        date = dt.datetime(season_year(month, season_start), month, day, hour, minute)
        g = {
            "id": int(game.group(1)),
            "round": rnd.group(1).strip() if rnd else "",
            "date": date.isoformat(),
            "home": {"id": int(home_id), "name": strip_tags(home_html)},
            "away": {"id": int(away_id), "name": strip_tags(away_html)},
            "isHome": int(home_id) == int(team_id),
            "timeTBD": not has_time,
            "url": f"{BASE}/mecz/{game.group(1)}/{game.group(2)}",
        }
        if score:
            g["score"] = f"{score.group(1)}:{score.group(2)}"
        games.append(g)
    # unikalne, chronologicznie
    unique = {g["id"]: g for g in games}
    return sorted(unique.values(), key=lambda g: g["date"])


# -------------------------------------------------------------------- skład

def parse_people(tokens: list, is_player: bool) -> list:
    """tokens: sekcja od pierwszej osoby do końca sekcji."""
    people, i = [], 0
    while i < len(tokens):
        number = None
        if is_player and re.fullmatch(r"\d{1,2}", tokens[i]):
            number = int(tokens[i])
            i += 1
        name = []
        while i < len(tokens) and tokens[i] not in FIELD_KEYS and len(name) < 5:
            name.append(tokens[i])
            i += 1
        if i >= len(tokens) or tokens[i] not in FIELD_KEYS or not name:
            break
        fields = {}
        while i < len(tokens) and tokens[i] in FIELD_KEYS:
            key = tokens[i]
            i += 1
            if i < len(tokens) and tokens[i] not in FIELD_KEYS and _valid_value(key, tokens[i]):
                fields[key] = tokens[i]
                i += 1
        person = {
            "firstName": name[0],
            "lastName": " ".join(name[1:]) if len(name) > 1 else "",
            "country": fields.get("Paszport", ""),
        }
        if is_player:
            person["number"] = number
            person["position"] = fields.get("Pozycja", "")
            person["height"] = int(fields["Wzrost"]) if fields.get("Wzrost", "").isdigit() else None
        else:
            person["role"] = fields.get("Funkcja", "")
        people.append(person)
    return people


def _valid_value(key: str, value: str) -> bool:
    """Wartość pola bywa pusta – wtedy następny token to już kolejna osoba."""
    if key == "Urodzony":
        return bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", value))
    if key == "Wzrost":
        return value.isdigit() and len(value) == 3
    return not re.fullmatch(r"\d{1,2}", value)


def parse_roster(page: str) -> dict:
    lines = text_lines(page)
    try:
        start = lines.index("Wyświetl jako tabela")
    except ValueError:
        start = 0
    rest = lines[start:]
    coaches, players = [], []
    if "Trenerzy" in rest:
        c0 = rest.index("Trenerzy") + 1
        c1 = rest.index("Zawodnicy", c0) if "Zawodnicy" in rest[c0:] else len(rest)
        coaches = parse_people(rest[c0:c1], is_player=False)
        players = parse_people(rest[c1 + 1:], is_player=True)
    return {"coaches": coaches, "players": players}


# --------------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--team", type=int, default=101)
    ap.add_argument("--slug", default="arriva-lotto-twarde-pierniki-torun")
    ap.add_argument("--season-start", type=int, default=None, help="rok początku sezonu, np. 2026")
    ap.add_argument("--out", default="Courtside/Resources/plk_data.json")
    args = ap.parse_args()

    today = dt.date.today()
    season_start = args.season_start or (today.year if today.month >= 7 else today.year - 1)

    schedule_page = fetch(f"/druzyny/{args.team}/{args.slug}/terminarz")
    games = parse_schedule(schedule_page, args.team, season_start)
    if not games:
        sys.exit("Nie znaleziono meczów – zmienił się układ strony plk.pl?")

    team_slugs = dict(re.findall(r'href="/druzyny/(\d+)/([a-z0-9-]+)"', schedule_page))
    team_names = {}
    for g in games:
        team_names[g["home"]["id"]] = g["home"]["name"]
        team_names[g["away"]["id"]] = g["away"]["name"]

    teams = {}
    for tid, name in sorted(team_names.items()):
        slug = team_slugs.get(str(tid))
        if not slug:
            continue
        roster = parse_roster(fetch(f"/druzyny/{tid}/{slug}/sklad"))
        teams[str(tid)] = {"id": tid, "name": name, **roster}
        print(f"  {name}: {len(roster['coaches'])} trenerów, {len(roster['players'])} zawodników", file=sys.stderr)
        time.sleep(0.6)  # grzecznie wobec serwera

    data = {
        "source": "plk.pl",
        "league": "PGE Basket Liga",
        "season": f"{season_start}/{str(season_start + 1)[-2:]}",
        "generatedAt": dt.datetime.now().replace(microsecond=0).isoformat(),
        "club": {"id": args.team, "name": team_names.get(args.team, "")},
        "games": games,
        "teams": teams,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=1)
    print(f"Zapisano {args.out}: {len(games)} meczów, {len(teams)} drużyn", file=sys.stderr)


if __name__ == "__main__":
    main()
