# Autopilot Remote — aplikacja autopilot na telefon

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md) | [**Polski**](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Українська](README.uk.md)

Obserwuj, co robi [autopilot](../README.md), i steruj nim z telefonu: bieżący krok, gotowość, termin, limity subskrypcji, co czeka na ciebie, pełny dziennik, a do tego **wyślij Claude instrukcję** lub **zatrzymaj przebieg**.

- **Aplikacja na Androida** (APK z [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) lub **dowolna przeglądarka w telefonie** (można dodać do ekranu głównego; na iPhonie ikona ekranu głównego ma własną pamięć, więc wklej do niej raz link parowania).
- **Bez chmury i bez konta:** mały serwer na twoim komputerze (Python 3.9+, tylko biblioteka standardowa) serwuje aplikację i odpowiada wyłącznie sparowanym telefonom.
- **Świadoma braku połączenia:** gdy komputer jest nieosiągalny, aplikacja zachowuje ostatnie dane, pokazuje, kiedy ostatnio je odświeżono, ponawia próby ze wzrastającymi przerwami (przycisk Ponów robi to od razu), a wysłana wiadomość ma status „w kolejce”, dopóki Claude jej nie odbierze, potem „dostarczona”.
- Każda odpowiedź komputera jest także podpisana; odpowiedź, która nie przejdzie weryfikacji, nie jest wyświetlana („odpowiedź nieautentyczna”).
- Interfejs w **13 językach**, motyw jasny i ciemny.

## Instalacja

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Następnie w projekcie, w którym działa autopilot, poproś Claude: **«start the autopilot phone app»** (albo uruchom `/autopilot-remote:start`). Claude uruchomi serwer w tle.

Bez wtyczek Claude Code: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Parowanie telefonu

1. Serwer sam otwiera **stronę parowania** w przeglądarce na komputerze. To prywatny plik lokalny, `<config>/autopilot-remote/pair.html`, a nie adres internetowy: serwer nie ma adresu URL parowania. Użyj `--no-browser`, aby jej nie otwierać. Z `--local` i bez `--host` kody QR wskazują na 127.0.0.1, więc ustaw `--host`, jeśli telefon ma je skanować.
2. Zeskanuj aparatem telefonu kod QR **przeglądarki** (pierwszy) i otwórz link w przeglądarce (nie wyszukuj go); *Dodaj do ekranu głównego* daje ikonę. Kod **aplikacji na Androida** jest zwinięty pod „Mam zainstalowaną aplikację na Androida”: najpierw zainstaluj APK (strona Releases → `autopilot-remote-<version>.apk`), inaczej otworzy wyszukiwanie w sieci.
3. Telefon i komputer muszą być w tej samej sieci. W Windows zezwól Pythonowi w zaporze dla **sieci prywatnych**, gdy zostaniesz zapytany.

Aby odparować wszystkie telefony, zatrzymaj serwer i uruchom go ponownie z `--new-token`.

## Co możesz zrobić

| Na telefonie | Co dzieje się na komputerze |
|---|---|
| Zobaczyć status | Czyta `.claude/autopilot/on` i `log.md`; limity z `~/.claude/autopilot-usage`, porównane z `five_hour_limit` / `weekly_limit` z `autopilot.conf` |
| Wysłać instrukcję | Zapisuje jeden plik, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (poza projektem, zapis atomowy; najwyżej 20 niedostarczonych, po 2000 znaków każda). Przy następnym zatrzymaniu hook Stop sesji-właściciela przekazuje je wszystkie Claude, po kolei i w całości, jako wiadomość od ciebie, zmienia ich nazwy na `.sent` i usuwa je przy następnym zatrzymaniu tury, którą zaczęły (jeśli ten powód zaginął, nowa tura dostaje je ponownie, z oznaczeniem „wysłane ponownie”, w ciągu doby od dostarczenia). |
| Zatrzymać | Zapisuje `.claude/autopilot/stop` (ten sam plik, którego używa Stop w panelu autopilot). Claude kończy bieżący krok, robi commit i podsumowuje. |
| Pauza / Wznów | Zapisuje lub usuwa `.claude/autopilot/paused-user`. Claude kończy bieżący krok i czeka; Wznów usuwa plik. Jeśli Claude już czeka bezczynnie, wpisz dowolną wiadomość na komputerze. |
| Otworzyć dziennik | Pokazuje `log.md` (do ostatnich 64 KB) |

Aby rozmawiać z sesją, która **nie** jest na autopilocie, użyj Remote Control w oficjalnej aplikacji Claude. Autopilot Remote uzupełnia go panelem do spojrzenia „na szybko” i działa bez konta Claude na telefonie.

## Poza domem

Serwer mówi zwykłym HTTP w twojej sieci lokalnej. Aby dotrzeć do niego z dowolnego miejsca, dodaj oba urządzenia do [Tailscale](https://tailscale.com) (za darmo do użytku osobistego, szyfrowanie od końca do końca):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` nasłuchuje tylko na tym komputerze (Tailscale serve przekazuje do niego ruch). `--host` jest zapamiętywany i wstawia ten adres do kodów QR parowania. **Nie** wystawiaj serwera do publicznego internetu przez przekierowanie portów; jeśli używasz tunelu (np. Cloudflare Tunnel), zabezpiecz go dodatkowo kontrolą dostępu tunelu.

## Włączanie wyłączonego komputera (opcjonalnie, vobank-wake)

Wyłączony komputer nie odpowie telefonowi. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) to osobny program: mały, zawsze włączony pomocnik w domu (Raspberry Pi, stary telefon z Androidem, NAS) wysyła pakiet Wake-on-LAN. Otwórz jego link parowania (`vobank-wake://pair?...`, wypisuje kod QR) w aplikacji na Androida, a ekran „Nie można połączyć się z komputerem” dostanie przycisk **Włącz komputer**, który otwiera własną stronę przekaźnika, gdzie wysyłane jest podpisane żądanie; **Zapomnij przekaźnik wybudzania** usuwa go. PWA tylko o tym wspomina (PWA serwuje komputer); jeśli z tego nie korzystasz, nic się nie zmienia. Gdy przekaźnik jest zapisany, baner, który strona główna pokazuje, gdy komputer nie odpowiada, pokazuje też **Komputer wyłączony? Włącz go**, który otwiera ten ekran. Nie masz w domu zawsze włączonego urządzenia? Tryb check-in vobank-wake (PC usypia się zamiast wyłączać) go nie potrzebuje; własny przycisk na telefon daje `checkin enable`.

## Opcje serwera

| Opcja | Znaczenie |
|---|---|
| `--project DIR` | Projekt do obserwowania; można powtarzać. **Zastępuje** zapamiętaną listę w `~/.claude/autopilot-remote.json`. Domyślnie: zapamiętana lista, a jeśli jej nie ma, bieżący folder |
| `--add-project DIR` | Dodaje projekt do zapamiętanej listy, zachowując pozostałe (używa tego skill startowy) |
| `--port N` | Port (domyślnie 8787, zapamiętywany) |
| `--local` | Nasłuchuje tylko na 127.0.0.1 (za Tailscale serve lub tunelem; zapamiętywane); bez `--host` kody QR wskazują na 127.0.0.1 |
| `--lan` | Znów nasłuchuje w sieci lokalnej (cofa zapamiętane `--local`) |
| `--stop` | Zatrzymuje serwer działający na tym komputerze; uruchom go ponownie, aby dodać projekt |
| `--host NAME` | Adres w linkach parowania: nazwa/IP albo pełny origin, np. `https://pc.tailnet.ts.net` (zapamiętywany) |
| `--new-token` | Wydaje nowy token; każdy sparowany telefon musi sparować się ponownie |
| `--no-browser` | Nie otwiera strony parowania automatycznie (plik nadal jest zapisywany) |
| `--autostart on\|off\|status` | Uruchamiaj serwer przy logowaniu, aby strona na telefonie działała zawsze, gdy komputer jest włączony (`on`, bez uprawnień administratora); `off` usuwa, `status` pokazuje. Wymaga projektu uruchomionego choć raz (`/autopilot-remote:start`) |

## Bezpieczeństwo

- **Token nigdy nie podróżuje przez sieć.** Losowy 256-bitowy token (`~/.claude/autopilot-remote.json`, tryb 600) jest przekazywany jednorazowo przez kod QR parowania (we fragmencie URL, którego przeglądarki nigdy nie wysyłają ani nie logują). Potem każde wywołanie API jest podpisane: nagłówki `X-AR-Time`, `X-AR-Nonce` i `X-AR-Sig` (HMAC-SHA256). Żądanie jest ważne 120 s od podpisania, a każdy nonce jest akceptowany tylko raz, więc osoba podsłuchująca Wi-Fi widzi podpisy, a nie token, i nie może ani odtworzyć, ani zmienić żądań.
- **Brak szyfrowania, miej to na uwadze.** Status, tekst dziennika i twoje instrukcje płyną zwykłym HTTP po sieci LAN i mogą być odczytane przez kogoś, kto podsłuchuje Wi-Fi. W sieciach, którym nie ufasz, używaj Tailscale (szyfrowany).
- **W sieciach, których nie kontrolujesz, używaj aplikacji na Androida zamiast przeglądarki.** Aplikacja na Androida zawiera własną kopię aplikacji webowej i trzyma token w prywatnej pamięci; wersja przeglądarkowa/z ekranu głównego ładuje kod z adresu komputera i trzyma token w pamięci przeglądarki dla tego adresu: jeśli telefon później połączy się z inną siecią, w której pod tym samym adresem odpowiada inna maszyna (Wi-Fi w hotelu), albo ktoś w twoim Wi-Fi podszyje się pod komputer, ta maszyna może podać własną stronę i odczytać token. Dla wersji przeglądarkowej poza domem używaj HTTPS przez `tailscale serve`; w sieciach niezaufanych w razie wątpliwości unieważnij token przez `--new-token`.
- **Brak endpointu parowania.** Serwer zapisuje `<config>/autopilot-remote/pair.html` jako prywatny plik lokalny i go otwiera; `/pair` i `/pair/info` nie istnieją, więc reverse proxy ani tunel nie mogą ujawnić tokenu.
- **Ograniczanie tempa:** liczone są tylko błędne podpisy (20 na adres na 10 minut); poprawny podpis nigdy nie jest blokowany. Najwyżej 32 połączenia (8 na adres), treść żądania do 16 KB.
- **Instrukcje żyją poza projektem:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, jeden plik na wiadomość, zapis atomowy; najwyżej 20 niedostarczonych, po 2000 znaków. Nic wewnątrz projektu nie jest traktowane jako wiadomość z telefonu, więc sklonowane repozytorium nie może jej podłożyć.
- **Wąska powierzchnia zapisu:** serwer zapisuje tylko te pliki wiadomości i `stop`, `paused-user` (w podanych przez ciebie projektach, tylko gdy autopilot działa). Nigdy nie uruchamia poleceń i nie czyta innych plików.
- **Instrukcje są z założenia zaufanym wejściem:** kto ma token, może mówić Claude, co ma robić, dokładnie tak, jakby pisał na czacie. Traktuj stronę parowania i `~/.claude/autopilot-remote.json` jak hasło; `--new-token` unieważnia wszystkie telefony.

Pełna dokumentacja: [README.md (angielski)](README.md)

**Widok sesji**: tylko do odczytu sekcja „Sesja (na żywo)” na karcie projektu (`GET /api/session`, odświeżana co 3 s) pokazuje, co Claude robi w terminalu: twoje polecenia, jego odpowiedzi i jedną linię na wywołanie narzędzia (nazwa i opis). Wyniki poleceń, zawartość plików i dane wejściowe narzędzi celowo nie są pokazywane, bo tam bywają sekrety; oczywiste klucze są maskowane. W miarę możliwości: własne odpowiedzi Claude mogą cytować zawartość plików. Przy dużej zaległości (ponad 400 nowych wpisów) serwer zwraca tylko 400 najnowszych, bez kolejnych stron, a strona pokazuje wiersz „(pominięto wcześniejsze wpisy)”.
