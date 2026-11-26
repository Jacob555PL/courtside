# Courtside – transkrypcja i tłumaczenie konferencji prasowych (iPhone)

Na żywo: mowa → tekst (EN/PL) → tłumaczenie na polski, gotowe w chwili, gdy trener kończy zdanie.
Zbudowane pod PGE Basket Ligę: wbudowany terminarz i składy z plk.pl, słownik koszykarski, wybór mówcy.

---

## Spis treści
1. [Co potrafi aplikacja](#1-co-potrafi-aplikacja)
2. [Instalacja krok po kroku](#2-instalacja-krok-po-kroku)
3. [Klucze API](#3-klucze-api)
4. [Przed każdą konferencją](#4-przed-każdą-konferencją)
5. [W trakcie i po konferencji](#5-w-trakcie-i-po-konferencji)
6. [Dane PLK (terminarz i składy)](#6-dane-plk-terminarz-i-składy)
7. [Automaty w GitHubie](#7-automaty-w-githubie)
8. [Struktura kodu i uwagi techniczne](#8-struktura-kodu-i-uwagi-techniczne)

---

## 1. Co potrafi aplikacja

| | **PRO** (domyślny) | **Offline** |
|---|---|---|
| Rozpoznawanie mowy | Soniox `stt-rt-v6`: odporny na akcenty, sam wykrywa EN/PL, rozróżnia mówców | Apple, na telefonie |
| Tłumaczenie na żywo | Soniox, słowo po słowie | Apple Translation, na telefonie |
| Dopracowanie po pauzie | Claude: słownik koszykarski, nazwiska, mecz, mówca (zielona pieczątka ✓) | Claude, jeśli jest internet |
| Internet | wymagany | niepotrzebny |

- **Mecz i mówcy:** wybierasz mecz domowy z terminarza i osoby, które przyjdą na konferencję (trener, zawodnik). Składy obu drużyn trafiają do rozpoznawania mowy, więc nazwiska są pisane poprawnie. Claude wie, kto mówi (rola, drużyna, narodowość), więc tłumaczy w pierwszej osobie i we właściwej formie gramatycznej.
- **Karta wypowiedzi:** kolejne fragmenty tego samego mówcy łączą się w jedną kartę. Przycisk 📄 kopiuje całą wypowiedź po polsku. Przytrzymanie karty pozwala przypisać nazwisko mówcy.
- **Podsumowanie (Claude):** po konferencji dostajesz lead na stronę, 3–5 cytatów z nazwiskami i wpis na social media.
- ⭐ cytaty; eksport całości albo samych cytatów (AirDrop / Mail / Udostępnij).
- Automatyczny zapis transkrypcji i nagrania audio w **Pliki → Na moim iPhonie → Courtside**.
- Duży tekst na ciemnym tle, regulowana czcionka, ekran nie gaśnie, nagrywanie działa przy zablokowanym ekranie.
- Automatyczne wznawianie połączenia po zerwaniu Wi-Fi; zewnętrzny mikrofon USB-C / Lightning działa od razu.

---

## 2. Instalacja krok po kroku

**Potrzebujesz:** Maca (macOS 15 lub nowszy) z Xcode 16 lub nowszym, iPhone'a z iOS 18 lub nowszym, kabla USB i Apple ID.

### Krok 1. Zainstaluj Xcode
App Store na Macu → wyszukaj **Xcode** → Pobierz (ok. 10 GB). Uruchom go raz i zaakceptuj licencję.

### Krok 2. Pobierz projekt z GitHuba
**Opcja A – bez Terminala:** na stronie repozytorium kliknij zielony przycisk **Code → Download ZIP**, rozpakuj w Dokumentach.

**Opcja B – Terminal:**
```bash
cd ~/Documents
```
```bash
git clone https://github.com/<twoj-login>/courtside.git
```

### Krok 3. Zainstaluj Homebrew i XcodeGen (jednorazowo)
Otwórz **Terminal** (Spotlight: ⌘ + spacja → „Terminal”). Jeśli nie masz Homebrew:
```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```
Potem:
```bash
brew install xcodegen
```

### Krok 4. Wygeneruj i otwórz projekt
```bash
cd ~/Documents/courtside
```
```bash
xcodegen
```
```bash
open Courtside.xcodeproj
```

### Krok 5. Podpisz aplikację swoim Apple ID
1. Xcode → menu **Xcode → Settings → Accounts** → **+** → Apple ID → zaloguj się.
2. W lewym panelu kliknij niebieską ikonę **Courtside** → target **Courtside** → zakładka **Signing & Capabilities**.
3. **Team:** wybierz swoje konto („Personal Team”).
4. Jeśli pojawi się błąd o identyfikatorze, zmień **Bundle Identifier** na unikalny, np. `pl.twojenazwisko.courtside`.

### Krok 6. Wgraj na iPhone'a
1. Podłącz iPhone'a kablem, odblokuj go i stuknij **Zaufaj temu komputerowi**.
2. Na iPhonie: **Ustawienia → Prywatność i ochrona → Tryb deweloperski → Włącz** (telefon się zrestartuje).
3. W Xcode u góry wybierz swojego iPhone'a jako urządzenie docelowe i naciśnij **▶︎** (⌘R).
4. Przy pierwszym uruchomieniu: na iPhonie **Ustawienia → Ogólne → VPN i urządzenia → [Twoje Apple ID] → Zaufaj**.
5. Uruchom Courtside i zezwól na **mikrofon** i **rozpoznawanie mowy**.

> **Darmowe Apple ID:** aplikacja działa 7 dni, potem powtórz Krok 6 (minuta).
> **Apple Developer Program (99 USD rocznie):** dystrybucja przez TestFlight, ważna 90 dni, bez kabla; możesz też dać aplikację kolegom z biura prasowego.

### Krok 7. Aktualizacja w przyszłości
```bash
cd ~/Documents/courtside
```
```bash
git pull
```
```bash
xcodegen
```
Potem znowu **▶︎** w Xcode.

---

## 3. Klucze API

W aplikacji: ⚙︎ → **Klucze API**. Klucze trafiają do pęku kluczy iPhone'a.

| Usługa | Do czego | Gdzie założyć konto |
|---|---|---|
| **Soniox** | rozpoznawanie i tłumaczenie na żywo (PRO) | console.soniox.com → API Keys |
| **Anthropic (Claude)** | dopracowanie tłumaczeń, podsumowanie | console.anthropic.com → API Keys |

Koszt: Soniox rozlicza minuty audio (grosze za konferencję). Claude: ~30-minutowa konferencja to rząd kilkudziesięciu centów na Opus 5.5, a na Haiku 5.5 ułamek tego (⚙︎ → Model). Aktualne cenniki sprawdzisz na stronach obu usług.

---

## 4. Przed każdą konferencją
1. Na ekranie głównym stuknij **🏀 Wybierz mecz i mówców**. Najbliższy mecz domowy jest zaznaczony sam.
2. Zaznacz osoby, które przyjdą (np. trener rywala, trener gospodarzy, zawodnik). Etykieta **EN/PL** podpowiada, w jakim języku prawdopodobnie będą mówić.
3. Zrób 30-sekundowy test: powiedz po angielsku zdanie z nazwiskiem zawodnika.
4. Jeśli Wi-Fi jest niepewne: ⚙︎ → **Przygotuj tłumaczenie offline EN → PL** (jednorazowe pobranie pakietu językowego).
5. Telefon naładowany, tryb **Nie przeszkadzać**, mikrofon jak najbliżej mówcy (zobacz wskazówki niżej).

## 5. W trakcie i po konferencji
- Czerwony przycisk: start/stop. Karta z pomarańczową ramką to wypowiedź **NA ŻYWO**.
- Tłumaczenie pojawia się na bieżąco; ✓ oznacza, że Claude je dopracował.
- 📄 kopiuje wypowiedź, ⭐ oznacza cytat, przytrzymanie karty → **Kto mówi?** przypisuje nazwisko.
- Menu **⋯** → **Podsumowanie i cytaty (Claude)**, **Udostępnij**, **Wyczyść**.

---

## 6. Dane PLK (terminarz i składy)

Plik `Courtside/Resources/plk_data.json` (terminarz drużyny, składy wszystkich rywali i trenerzy) generuje skrypt:
```bash
python3 tools/plk_scraper.py
```
Domyślnie dla Arriva Lotto Twarde Pierniki Toruń (id 101 na plk.pl). Inny klub:
```bash
python3 tools/plk_scraper.py --team 101 --slug arriva-lotto-twarde-pierniki-torun
```
Dane są wbudowane w aplikację. Gdy repozytorium jest **publiczne**, aplikacja może je też pobrać bez przebudowy: ⚙︎ → Dane PLK → wklej adres
`https://raw.githubusercontent.com/<login>/courtside/main/Courtside/Resources/plk_data.json` → **Aktualizuj**.

---

## 7. Automaty w GitHubie
- **iOS build** (`.github/workflows/ios-build.yml`): przy każdej zmianie kompiluje aplikację na Macu w chmurze GitHuba. Zielony znaczek w zakładce **Actions** oznacza, że kod się kompiluje, zanim jeszcze otworzysz Xcode.
- **Update PLK data** (`.github/workflows/update-plk-data.yml`): w każdy poniedziałek rano pobiera świeży terminarz i składy (transfery!) i zapisuje je w repozytorium. Możesz go też odpalić ręcznie: **Actions → Update PLK data → Run workflow**.

---

## 8. Struktura kodu i uwagi techniczne
```
Courtside/
  App/          start aplikacji, kolory
  Models/       Segment, ustawienia, pęk kluczy, słownik koszykarski, dane ligi
  Audio/        mikrofon, nagrywanie .m4a, konwersja do 16 kHz
  Engines/      SonioxEngine (PRO), AppleSpeechEngine (offline)
  Translation/  ClaudeRefiner (tłumaczenie + podsumowanie), OnDeviceTranslator
  Session/      LiveSession: łączy wszystko
  Views/        ekran główny, karta wypowiedzi, mecz i mówcy, ustawienia
  Resources/    plk_data.json
tools/plk_scraper.py   pobieranie danych z plk.pl
```
- Konfiguracja Soniox jest w jednym miejscu: `SonioxEngine.configPayload()` i `makeContext()`. Wersja zgodna z dokumentacją Soniox z listopada 2026: model `stt-rt-v6`, klucz w nagłówku `Authorization: Bearer`, endpoint `<end>`. Błąd zwrócony przez Soniox pojawia się na żółtym pasku.
- Słownik koszykarski: `Courtside/Models/BasketballGlossary.swift` – dopisuj terminy, które słyszysz na konferencjach.

### Wskazówki „turbo”
- **Dźwięk to 80% jakości.** Najlepiej wpiąć się w mikser nagłośnienia sali (wyjście liniowe → interfejs audio USB-C, np. iRig/Rode AI-Micro) albo położyć mikrofon bezprzewodowy (np. Rode Wireless) przy mówcy. Mikrofon iPhone'a z drugiego końca sali to najsłabsza opcja.
- **Drugi iPhone/iPad** w trybie Offline jako zapas.
- **Słownik i składy**: po każdej konferencji dopisz do słownika zwroty, które aplikacja przekręciła.
