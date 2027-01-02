# Hunt Lista

Gildyjny addon do **WoW Forever** — wspólna lista graczy PvP do oznaczania ("hunt list").

Gdy ktoś z listy pojawi się w grze, dostajesz **alert**, **dźwięk** i **czerwoną czaszkę** przy nameplate / targetcie.
Po śmierci wyskakuje **okienko z nickiem zabójcy** do skopiowania, jeśli gra wysłała rozpoznany komunikat o Twojej śmierci. Sam target nie jest uznawany za zabójcę.
Jeśli dostępny jest tylko log obrażeń, okno pokazuje **„Ostatni atak”** z informacją, że zabójca nie jest potwierdzony. Tekst może zawierać nazwę umiejętności. Późniejszy komunikat potwierdzający zabójcę zastępuje tę wskazówkę; po wskrzeszeniu dane są czyszczone.

Lista jest wspólna dla gildii: dodajecie ludzi przez **bota na Discordzie**, a addon ściąga aktualne dane z tego repo.

---

## Funkcje

| Funkcja | Opis |
|--------|------|
| Lista hunt | Wspólna baza graczy (nick + powód + kto dodał) |
| Czaszka na nameplate | Czerwona ikona przy osobach z listy |
| Alert + dźwięk | Raid warning gdy ktoś z listy jest w pobliżu / na targetcie |
| Okno listy | `/hl` — podgląd całej listy |
| Okienko po śmierci | Nick zabójcy do skopiowania (Ctrl+C) |
| Powiadomienia gildii | Kto zabił gracza z listy — komunikat i dźwięk dla członków gildii z addonem |
| Updater (ręczny) | Jednorazowe ściągnięcie `Data.lua` |
| **Auto Updater** | Okno Windows — aktualizacja bazy co X minut |
| Discord bot | `/hunt add` / `remove` / `list` → push na GitHub |
| Tryb testowy | Alerty także na sojusznikach (do testów) |

---

## Instalacja addona

1. Pobierz folder [`HuntLista/`](https://github.com/frethborn/HuntLista/tree/main/HuntLista)
2. Wrzuć folder `HuntLista` do:
   ```
   World of Warcraft\_forever_\Interface\AddOns\
   ```
3. Na ekranie wyboru postaci włącz **Hunt Lista**.
4. W grze: `/hl` — powinno otworzyć listę.

W folderze addona muszą być m.in.:
```
HuntLista.toc
Data.lua
Core.lua
UI.lua
Alerts.lua
Death.lua
Kills.lua
KillDetection.lua
GuildKills.lua
```

---

## Komendy w grze

| Komenda | Opis |
|--------|------|
| `/hl` | Otwiera listę huntowanych graczy; filtr nie rozróżnia wielkości liter także dla znaków diakrytycznych i cyrylicy; pełny powód jest w dymku po najechaniu na wiersz |
| `/hl status` | Wersja addona, wersja danych, liczba graczy, status modułów |
| `/reload` | Wczytuje zaktualizowany `Data.lua` przez przeładowanie interfejsu gry |
| `/hl reload` | Przypomina o użyciu `/reload`; samo nie wczytuje pliku |
| `/hl test` | **Tryb testowy ON** — alertuje też sojuszników |
| `/hl test off` | Tryb testowy OFF — tylko wroga frakcja |
| `/hl death` | Włącza okienko po śmierci |
| `/hl death off` | Wyłącza okienko po śmierci |
| `/hl killer` | Test okienka zabójcy (target albo przykładowy nick) |
| `/hl killer Nick` | Test okienka z podanym nickiem |
| `/hl check` | Debug: target / mouseover — pełny nick oraz czy jest na liście, poza listą albo niejednoznaczny |
| `/hl debug` | Włącza/wyłącza logi w chacie |
| `/hl close` | Zamyka okienko zabójcy |
| `/hl guildkills on` | Włącza wysyłanie i odbieranie powiadomień o zabójstwach |
| `/hl guildkills off` | Wyłącza powiadomienia o zabójstwach dla tej instalacji addona |
| `/hl kills` | Wspólny ranking i osobny licznik lokalny (wszystkie postacie na koncie) |
| `/hl kill Nick` | Ręczna korekta lokalna; wspólny ranking zmienia `/hunt kill Nick` na Discordzie |
| `/hl killreset Nick` | Zeruje lokalny licznik pełnego nicku |
| `/hl killreset all confirm` | Jawnie zeruje wszystkie lokalne liczniki |

Alias: `/huntlista` działa tak samo jak `/hl`.

Od **1.3.10** alerty, ikony i ręczne naliczanie wymagają pełnego, jednoznacznego nicku. Addon łączy imię i nazwisko zwracane przez API Forever, zachowuje łączniki i pomija ukryte nazwy. Nie dopasowuje osoby po samym imieniu do podobnego wpisu na liście. Od **1.3.13** wielkość liter nie ma znaczenia także dla liter łacińskich ze znakami diakrytycznymi i cyrylicy, tak jak w bocie. Czaszka przy targetcie pozostaje widoczna tak długo, jak cel spełnia warunki, i znika przy zmianie na inną osobę. Ustawienia alertów sterują komunikatem i dźwiękiem, a `showIcon` osobno steruje ikonami.

### Powiadomienia o zabójstwach w gildii

Wersja **1.3.9** wykrywa zabójstwa przez natywne zdarzenie Forever `PARTY_KILL`: sprawdza, czy śmiertelny cios należał do Ciebie lub Twojego peta, czy ofiarą jest gracz i czy pełny nick jednoznacznie pasuje do listy. Imię i nazwisko są odczytywane razem. Śmierć targetu, asysta lub zabójstwo innego członka grupy nie wystarczają.

Nadawca powinien mieć **1.3.9 lub nowszą**; odbiorcy mogą mieć **1.3.0 lub nowszą**. Wszyscy muszą być online w tej samej gildii. Powiadomienia są domyślnie włączone. Addon wysyła informację ukrytym kanałem addonowym `GUILD`. Pozostali zobaczą komunikat „Zabójstwo: kto → kogo” i usłyszą dźwięk zgodnie ze swoim ustawieniem `sound`. Zwykły czat gildyjny pozostaje bez nowych wpisów.

Wiadomości nie zwiększają lokalnych liczników odbiorców i nie są przekazywane dalej. Powtórzenia tego samego zgłoszenia są tłumione przez 3 sekundy. Od **1.3.13** własne zgłoszenie jest rozpoznawane po nadawcy, więc zabójstwo tej samej ofiary przez innego członka gildii nie jest ukrywane. Odbiorca może mieć starszą listę i nadal otrzyma powiadomienie.

Jeśli klient ukrywa GUID lub nazwę (`secret values`), addon pomija zdarzenie. Gdy zniknie token jednostki, może użyć pełnego nicku zaobserwowanego dla dokładnie tego GUID-u na targetcie, mouseover lub nameplate w ostatnich 120 sekundach (pamięć maksymalnie 256 graczy). Nie zgaduje nazwiska po pierwszym słowie. Brak pełnego nicku oznacza brak naliczenia. Rozpoznany komunikat w pierwszej osobie, np. `You have slain Mega Enemy.`, pozostaje dodatkowym źródłem potwierdzenia; duplikaty obu źródeł są tłumione wspólnie.

`/hl status` pokazuje rejestrację wykrywania, liczbę zdarzeń od `/reload`, naliczenia z listy oraz pominięcia przez ukryte dane, brak nicku i cudzego zabójcę. Sama rejestracja nie potwierdza otrzymania zabójstwa. Błędy wysyłania są pokazane lokalnie. [Źródła API i procedura sprawdzenia w grze](docs/forever-kill-detection.md).

Automatyka zmienia **lokalny licznik i wysyła powiadomienie w grze**. Nie aktualizuje wspólnego rankingu na GitHubie/Discordzie — nadal służy do tego `/hunt kill Nick`. `/hl kill Nick` pozostaje ręczną korektą lokalną i nie ogłasza zabójstwa gildii.

Instalacja tej funkcji wymaga aktualizacji całego folderu `HuntLista`, w tym `KillDetection.lua`, `GuildKills.lua` i pliku `.toc`, oraz ponownego uruchomienia gry po dodaniu nowego modułu. Updatery pobierające tylko `Data.lua` nie instalują nowego kodu addona.

---

## Aktualizacja listy graczy

Lista żyje w `HuntLista/Data.lua` na gałęzi `data`. Gdy ktoś doda osobę przez Discord, bot zapisuje ten plik na gałęzi `data`, a nie na `main`. Trzeba go zaciągnąć do gry.

### Opcja A — Auto Updater (zalecane)

Folder: [`auto-updater/`](https://github.com/frethborn/HuntLista/tree/main/auto-updater)

1. Pobierz cały folder `auto-updater`, razem z `HuntLista-Data.ps1`
2. Odpal **`Start-AutoUpdater.bat`**
3. Ustaw ścieżkę do `HuntLista` (często wykryje sam)
4. Ustaw interwał (np. 5 minut) → **Start auto**
5. Po każdym update w grze:`/reload`

Program musi działać w tle przy grze (WoW sam nie ściąga plików z netu).

### Opcja B — Updater jednorazowy

1. Pobierz cały folder [`updater/`](https://github.com/frethborn/HuntLista/tree/main/updater), razem z `HuntLista-Data.ps1`
2. Odpal **`Update-HuntLista.bat`**
3. W grze: `/reload`

### Opcja C — ręcznie

1. Pobierz [Data.lua](https://raw.githubusercontent.com/frethborn/HuntLista/data/HuntLista/Data.lua)
2. Nadpisz `Interface\AddOns\HuntLista\Data.lua`
3. W grze: `/reload`

---

## Flow w gildii

```
Discord  →  /hunt add Nick "powod"
    ↓
Bot zapisuje Data.lua na gałęzi data
    ↓
Auto Updater / updater sciaga Data.lua
    ↓
W grze /reload  →  czaszka + alert dzialaja
```

Po śmierci przeciwnika:
```
Smierc → okienko z nickiem → Ctrl+C → /hunt add na Discordzie
```

---

## Discord bot (dla adminów)

Folder: [`HuntListaBot/`](https://github.com/frethborn/HuntLista/tree/main/HuntListaBot)

### Komendy na Discordzie

| Komenda | Opis |
|--------|------|
| `/hunt add <nick> [powód]` | Dodaje gracza na listę; przy istniejącym wpisie zmienia tylko powód |
| `/hunt remove <nick>` | Usuwa z listy |
| `/hunt list [strona]` | Pokazuje listę, np. `/hunt list strona:2` |
| `/hunt info <nick>` | Szczegóły wpisu (pełny nick albo jednoznaczne imię) |
| `/hunt kill <nick> [ile]` | Dodaje zabójstwa do wspólnego licznika |
| `/hunt kills [strona]` | Pokazuje cały ranking na kolejnych stronach |
| `/hunt killreset <nick>` | Zeruje wspólny licznik gracza |

### Szybki setup

1. [Discord Developer Portal](https://discord.com/developers/applications) — stwórz bota, skopiuj token
2. Zaproś bota (scope: `bot` + `applications.commands`)
3. GitHub → Personal Access Token z uprawnieniem `repo`
4. W folderze bota:
   ```bash
   cp .env.example .env
   # uzupelnij DISCORD_TOKEN, CLIENT_ID, GUILD_ID, GITHUB_TOKEN, GITHUB_BRANCH=data i dane repozytorium
   npm install
   npm start
   ```

**Uprawnienia bota:** `GUILD_ID` jest wymagane. Bot rejestruje komendy na tym serwerze i sprawdza serwer oraz członkostwo przy każdym wywołaniu. Każdy członek tego serwera może używać `list`, `info`, `kills`, `add` i `kill` bez ustawiania ról. `remove` i `killreset` wymagają uprawnienia **Administrator** lub roli wskazanej w `MODERATOR_ROLE_IDS` w `.env` (ID ról rozdzielone przecinkami). Pusta lista ról moderatorów pozostawia usuwanie wpisów i reset liczników tylko administratorom.

**Przy aktualizacji bota:** `CONTRIBUTOR_ROLE_IDS` nie jest już używane i można je usunąć z `.env`. Po aktualizacji kodu zrestartuj bota. Restart rejestruje także opcję `strona`; jeśli stara instalacja używała komend globalnych, administrator może usunąć ich dawną rejestrację, aby uniknąć duplikatów. Kod odrzuca ich wywołania spoza skonfigurowanego serwera.

Bot odczytuje i zapisuje `Data.lua` na gałęzi `GITHUB_BRANCH` (domyślnie `data`) przed każdą dozwoloną komendą. Gałąź `main` zostaje dla kodu addona. Updatery pobierają listę z `data`, więc po wdrożeniu bota trzeba podmienić też updater. Ochronę `main` (wymagany pull request i testy) włącz dopiero wtedy, gdy bot już pisze na `data`; inaczej zapis listy przestanie działać. Plik w repozytorium jest źródłem danych; brak lub uszkodzenie starego `local_data.json` nie zeruje listy. Ten lokalny plik nie jest już używany. Przed aktualizacją bota zachowaj jego kopię, jeśli zawiera zmiany, których poprzednia wersja nie wysłała na GitHuba, i dodaj brakujące wpisy ponownie przez Discord.

Komendy zmieniające dane (`/hunt add`, `remove`, `kill`, `killreset`) dopasowują **pełny nick**, bez rozróżniania wielkości liter. Skrót nie usuwa wpisu ani nie zmienia jego licznika. `/hunt add Audit` tworzy osobnego gracza `Audit`, nawet gdy istnieje `Audit Alpha`; aktualizacja wymaga wpisania `Audit Alpha`.

`/hunt add` dla gracza, który już jest na liście, nie zmienia autora, daty ani licznika. Bez nowego powodu bot tylko informuje, kto dodał wpis. Nowy powód może wpisać autor wpisu, Administrator lub moderator Hunt Listy; pozostali dostają odmowę, a plik się nie zmienia. Autora rozpoznaje stałe ID z Discorda, zapisywane w komentarzu na końcu `Data.lua` (starsze updatery go pomijają). Wpisy bez zapisanego ID są porównywane po nazwie użytkownika, a ID jest dopisywane przy pierwszej zmianie powodu przez autora. Powód nie może zawierać znaku `|`, bo gra traktuje go jako początek kodu formatowania. Nick nie może zawierać znaku `|` (addon nie dopasuje takiej nazwy w grze), a wielokrotne spacje są zamieniane na jedną.

`/hunt info` przyjmuje pełny nick albo samo imię, jeśli pasuje do dokładnie jednego wpisu. Przy kilku pasujących graczach bot wypisuje ich nicki i prosi o pełny nick.

Odczyt danych nie wykonuje kodu Lua. Niepoprawny format, brak pliku lub błąd odczytu blokują zapis. Komendy zmieniające listę są wykonywane kolejno. Gdy plik zmieni się między odczytem a zapisem (konflikt SHA), bot do dwóch razy odczytuje go ponownie i nakłada zmianę na nowszą wersję; dopiero potem zgłasza błąd. Zapis bez jednoznacznej odpowiedzi GitHuba nie jest ponawiany, aby nie naliczyć zabójstwa dwa razy. Przy niepewnym wyniku połączenia najpierw sprawdź `/hunt list`.

Testy regresji: w folderze `HuntListaBot` uruchom `npm ci --ignore-scripts` i `npm test`. CI sprawdza Node.js 22 i 26 na Windows. Testy obejmują zapis/odczyt tekstu Lua, role bota, stronicowanie w limitach Discorda, operacje na liście z atrapą GitHuba, pełne nazwy, ikony i przełączniki alertów, wykrywanie zabójcy, licznik, dźwięki oraz powiadomienia między symulowanymi klientami gildii z atrapami API WoW. Na Windows uruchamiają też Windows PowerShell 5.1: sprawdzają zgodność walidatora z parserem bota, podmianę plików, backup, błędy pobierania/zapisu, edycję ścieżki GUI oraz równoległe procesy updaterów. Testy Windows są pomijane na innych systemach. Nie wymagają tokenów ani połączenia z grą; pliki testowe powstają w izolowanych katalogach tymczasowych. Testy z atrapami nie zastępują próby w żywym kliencie Forever i na działającym bocie.

---

## Struktura repo

```
HuntLista/          ← addon do skopiowania do AddOns
  HuntLista.toc
  Data.lua          ← lista graczy (zapisywana przez bota)
  Core.lua          ← dane, komendy /hl, zdarzenia jednostek
  UI.lua            ← okno /hl i przycisk przy minimapie
  Alerts.lua        ← alerty i czaszki
  Death.lua         ← okienko zabójcy po śmierci
  Kills.lua         ← lokalny licznik zabójstw
  KillDetection.lua ← wykrywanie zabójstw przez PARTY_KILL
  GuildKills.lua    ← powiadomienia gildii
HuntListaBot/       ← bot Discord + push na GitHub, testy w test/
updater/            ← jednorazowy updater Windows
auto-updater/       ← auto updater z GUI (co X minut)
docs/               ← źródła API Forever i procedury testów w grze
.github/workflows/  ← testy CI
```

---

## Uwagi (WoW Forever)

- Nicki ze **spacją** (np. `Mega Chad`) — addon czyta imię i nazwisko z API; brak pełnej, jawnej nazwy oznacza pominięcie alertu, bez zgadywania osoby.
- Domyślnie alerty tylko na **przeciwną frakcję**. Do testów: `/hl test`.
- Po zmianie `Data.lua` zawsze `/reload`. `/hl reload` wyświetla jedynie tę instrukcję.
- Czerwony komunikat Blizzarda o „blocked action” przy śmierci — kliknij **Ignore**; na listę i czaszkę nie wpływa.
- W `Death.lua` eventy wpinają się z lekkim opóźnieniem po logowaniu (omija błędy protected `RegisterEvent` na Forever).

---

**Repo:** [frethborn/HuntLista](https://github.com/frethborn/HuntLista)
