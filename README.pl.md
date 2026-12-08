# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [**Polski**](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Strona:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/pl/index.html) — wszystkie wtyczki Vobank dla Claude Code w jednym miejscu

**Zamień Claude Code w doświadczony zespół inżynierów, który pracuje, dopóki go nie wyłączysz.** Autopilot planuje architekturę przed napisaniem kodu, buduje w zweryfikowanych pionowych plasterkach, przy każdej zmianie uruchamia twoje quality gates, wzywa niezależnego recenzenta, który rozbiera pracę na części, i pracuje godzinami, bez „Gotowe!” po dwudziestu minutach.

> Dwa pojęcia używane poniżej. **Bar** = definicja „gotowe”: spisana lista sprawdzalnych kryteriów dla Twojego projektu. **Stop hook** = hook Claude Code uruchamiany, gdy Claude próbuje zakończyć swoją turę; autopilot używa go, by odesłać Claude'a z powrotem do pracy.

## Zanim uruchomisz

- **Bezpieczeństwo Git.** Autopilot tworzy nową gałąź `autopilot/YYYYMMDD-HHMM` i przełącza się na nią, zatwierdza tam Twoje niezatwierdzone zmiany w plikach *śledzonych* jako „State before autopilot” i oznacza początek tagiem `autopilot-start-YYYYMMDD-HHMM`; Twoja własna gałąź pozostaje nietknięta. Wszystko potem to wyłącznie lokalne commity, nigdy nie robi push. Powiedz `roll everything back`, aby wrócić do tagu. Bez repozytorium wykonuje lokalnie `git init` (nigdy w katalogu domowym ani w katalogu głównym systemu plików), tworzy `.gitignore`, jeśli go nie ma, i zatwierdza pliki projektu jako punkt wyjścia (sekrety pozostają nieśledzone); bez git nie ma punktu cofnięcia. `.claude/autopilot/` (jego stan) jest dodawany do `.git/info/exclude`.
- **Ustawienia, które zmienia.** `~/.claude/settings.json`: ustawia `statusLine` (istniejący jest zapisywany i nadal wyświetlany); jego skrypt linii stanu jest kopiowany do `~/.claude/hooks/`. Plik `.claude/settings.local.json` projektu: ustawia `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` na `"1000"` (tylko w tym projekcie), a także `statusLine`, gdy współdzielone ustawienia projektu definiują własny. Claude Code może poprosić o zgodę. Współdzielony `.claude/settings.json` projektu nigdy nie jest edytowany. Pełna lista i odinstalowanie: [README.md](docs/guide.md#uninstall).
- **Pierwsze uruchomienie.** Ustawienie limitu blokad działa dopiero w nowych sesjach, więc pierwsze uruchomienie może zatrzymać się po około 8 rundach: wpisz `claude --continue`, a pracuje dalej.

## Instalacja

W Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Z powłoki: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Aktualizacja z 2.2.x lub starszej:** pierwsze `enable autopilot` w projekcie, w którym już pracowałeś, zostanie raz odrzucone: autopilot kontynuuje tylko stan, który sam zapisał przy starcie na tym komputerze. Stare pliki z `.claude/autopilot` przenosi, nie czytając ich, do `~/.claude/autopilot-untrusted/` i pokazuje polecenie, które je przywraca. Uruchom je (albo nie, by zacząć od nowa) i powiedz znowu `enable autopilot`.

### Wypróbuj

Otwórz dowolny projekt w Claude Code i wpisz:

```
enable autopilot for 1 hour
```

Po godzinie zatrzyma się sam; aby zakończyć wcześniej, powiedz `turn off autopilot` (samo `stop` tylko wstrzymuje).

Opcjonalnie: `/plugin install autopilot-panel@vobank` dodaje panel na żywo obok czatu (zob. [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` dodaje mały lokalny serwer i aplikację do śledzenia przebiegu i sterowania nim z telefonu (zob. [remote/README.md](remote/README.md)).

**Wymagania:** Claude Code; bash (wbudowany w macOS/Linux; w Windows [Git for Windows](https://git-scm.com/download/win)); git jest opcjonalny (punkt cofania). Reguły limitów wymagają logowania claude.ai Pro/Max: tylko wtedy Claude Code raportuje zużycie limitów. macOS: obsługiwany od wersji 2.2.0 (z /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Użycie

| Powiedz | Co się dzieje |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Uruchamia. Jeśli istnieje log, kontynuuje od miejsca, w którym przerwał |
| `autopilot for 3 hours` · `autopilot until 8 am` | Uruchamia z terminem; hook wyłącza go na czas |
| Esc → `how much is left?` · `/autopilot:status` | Gotowość w %, pozostały czas jako przedział, główne zostające bloki, co czeka na ciebie, limity. Praca trwa dalej |
| `turn off autopilot` · `/autopilot:stop` | Samo `stop` tylko wstrzymuje (następna wiadomość wznawia). Zapisuje, robi commit i podsumowuje: co zrobiono, decyzje do przeglądu, co czeka na ciebie |
| `roll everything back` | Pokazuje, co zostałoby utracone, i po twoim potwierdzeniu wraca do tagu `autopilot-start-…`. Twoja własna gałąź pozostaje nietknięta |
| `remove autopilot completely` | Usuwa hook, przywraca twój pasek stanu i kasuje swoje pliki |

Frazy wywołujące pozostają po angielsku. Słowo „autopilot” jest obowiązkowe: zdania bez niego („zrób to sam”) go nie uruchamiają, żeby nikt przypadkiem nie wywołał niekończącego się przebiegu. Przełącz tryb uprawnień klawiszami Shift+Tab, aby autopilot nie czekał na zatwierdzenia.

## Jak wygląda przebieg

1. **Discover:** czyta kod, uruchamia build i testy, porównuje 2–3 podobne projekty, wykrywa quality gates.
2. **Bar:** 10–30 weryfikowalnych kryteriów gotowego profesjonalnego produktu.
3. **Architektura** dopasowana do rozmiaru projektu, z ADR i co najmniej dwiema prawdziwymi opcjami dla każdej trudnej do odwrócenia decyzji.
4. **Pre-mortem:** każda odpowiedź staje się pozycją planu.
5. **Walking skeleton**, potem **pionowe plasterki**; każdy spełnia Definition of Done przed swoim commitem.
6. **Ścisły przegląd**, gdy plan się opróżni, i co kilka godzin. Gdy dwa ścisłe przeglądy z rzędu znajdują tylko drobiazgi, autopilot sam się wyłącza i uczciwie o tym mówi.

Wszystko trafia do `.claude/autopilot/log.md`; log przetrwa kompaktowanie kontekstu, a następny przebieg kontynuuje na jego podstawie.

## Limity subskrypcji

| Sytuacja | Zachowanie |
|---|---|
| Limit 5-godzinny ≥ 70 % | Nie startuje. Jeśli zostanie przekroczony w trakcie pracy: kończy lub cofa bieżącą zmianę, robi commit i podaje czas resetu |
| Limit tygodniowy ≥ 70 % | Najpierw pyta; tylko odpowiedź `yes-yes-yes` (wielkość liter, spacje i myślniki nie mają znaczenia) odblokowuje go na jeden przebieg |
| Niedziela lub do resetu tygodniowego < 24 h | Reguła tygodniowa nie obowiązuje |
| Brak danych o limitach (logowanie kluczem API, pierwsze sekundy sesji) | Reguły limitów nieaktywne; autopilot informuje o tym na starcie |

## Konfiguracja

Opcjonalny plik `~/.claude/autopilot.conf` (pokazano wartości domyślne):

| Nazwa | Domyślnie | Znaczenie |
|---|---|---|
| `five_hour_limit` | `70` | Próg limitu 5-godzinnego, %; `0` wyłącza regułę |
| `weekly_limit` | `70` | Próg limitu tygodniowego, %; `0` wyłącza regułę |
| `weekly_free_days` | `7` | Dni tygodnia bez reguły tygodniowej, 1 = pon … 7 = niedz., oddzielone spacjami; puste = brak |
| `idle_limit` | `3` | Próby zatrzymania bez postępu, po których autopilot się wyłącza; `0` wyłącza |
| `stale_minutes` | `30` | Minuty ciszy, po których sesja-właściciel uznawana jest za nieobecną (nowe „enable autopilot” może wtedy przejąć przebieg); `0` = nigdy |
| `lang` | `en` | Język panelu (13 kodów: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; aliasy `zh`, `pt`); pasek stanu tylko `en` lub `ru` |

## Bezpieczeństwo

- **Nic nieodwracalnego.** Żadnego push, wdrożeń, usuwania poza projektem, zakupów ani wiadomości. Takie kroki trafiają do „Waiting for you” w logu.
- **Cofanie i gałąź.** Autopilot najpierw tworzy gałąź `autopilot/YYYYMMDD-HHMM`, commituje tam twoje niezatwierdzone zmiany w plikach *śledzonych* jako „State before autopilot” i ustawia tag `autopilot-start-…`. Twoja oryginalna gałąź pozostaje nietknięta. Każdy krok to osobny lokalny commit tylko zmienionych plików (nigdy `git add -A`).
- **Żadnych prawdziwych poświadczeń.** Nie używa twoich prawdziwych kont, kluczy API, płatnych API ani systemów produkcyjnych i niczego nie instaluje globalnie. Przy długich przebiegach bez nadzoru najbezpieczniejszy jest kontener lub VM.
- **Uczciwość.** Osłabianie testów lub gates, odhaczanie bez weryfikacji i zawyżanie gotowości są wyraźnie zakazane.
- **Ochrona przed kręceniem się w miejscu.** Trzy próby zatrzymania z rzędu bez postępu wyłącza autopilot.

Pełna dokumentacja: [README.md (po angielsku)](README.md).
