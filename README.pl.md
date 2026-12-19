# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [**Polski**](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Strona:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/pl/index.html) — wszystkie wtyczki Vobank dla Claude Code w jednym miejscu

**Niech Claude Code pracuje nad twoim projektem, dopóki go nie wyłączysz.**
Autopilot planuje architekturę, zanim napisze kod, buduje w zweryfikowanych pionowych wycinkach,
uruchamia twoje bramki jakości przy każdej zmianie, wzywa niezależnego recenzenta, który rozbiera pracę
na części, i działa godzinami, nie ogłaszając „Gotowe!” po dwudziestu minutach.

[Jak powstał](docs/how-it-was-built.md) (po angielsku): kto co zrobił i co poszło nie tak.

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="Aplikacja autopilota na telefon podczas przebiegu demonstracyjnego: gotowość rośnie z 30% do 100%, a bieżący krok i ostatnia ukończona pozycja się zmieniają" width="300"></p>
<p align="center"><sub>Śledź przebieg z telefonu; <a href="remote/README.md">aplikacja na telefon</a> wysyła też polecenia i może go zatrzymać (projekt demonstracyjny).</sub></p>

## Co robi

- **Pracuje, dopóki go nie zatrzymasz.** Hak Stop odsyła Claude'a z powrotem do pracy. Przebieg kończy się na twoje słowo, w terminie, przy limicie zużycia albo gdy dwie niezależne recenzje z rzędu znajdą tylko drobiazgi. Gdy jego sesja padnie (awaria, restart), pasek stanu o tym mówi i podaje, jak ją wznowić.
- **Planuje, zanim zbuduje.** Najpierw architektura i spisana poprzeczka sprawdzalnych kryteriów, potem zweryfikowane pionowe wycinki.
- **Dowodzi swojej pracy.** Twoje bramki jakości przy każdej zmianie, niezależny recenzent i potwierdzenie tego, co faktycznie uruchomiono.
- **Chroni twój kod.** Własna gałąź z tagiem do wycofania, tylko lokalne commity, nigdy push, chyba że włączysz `deliver=pr`: wtedy wypycha tylko tę gałąź i otwiera szkic pull requesta do przejrzenia. Klucz podpisu, który prosi o hasło lub dotyk, go nie zatrzymuje: z `sign=auto` (domyślnie) commity przebiegu powstają wtedy bez podpisu, twoja konfiguracja git pozostaje nietknięta, a on podpowie, jak je podpisać przy scalaniu. Każdy start najpierw sprawdza, czy jego zabezpieczenia działają.
- **Szanuje twoje limity.** Zatrzymuje się na ustawionych przez ciebie progach 5-godzinnym i tygodniowym (domyślnie 70%; tygodniowy domyślnie nie obowiązuje w niedziele ani w ostatnich 24 godzinach przed resetem tygodnia) albo na wartości podanej na jeden przebieg; do tego rozkłada zużycie, żeby okno nie wyczerpało się długo przed resetem (wiadomość "use it all" wyłącza to dla bieżącego okna).

## Instalacja

W Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Następnie uruchom ponownie Claude Code i wykonaj `/autopilot:try`: dwuminutowe sprawdzenie, czy wszystko działa. Dostępny jest też
instalator z przewodnikiem ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [szczegóły](install/README.md)).

Po pierwszym `enable autopilot` wykonaj `/autopilot:doctor`: sprawdza, czy dane o limitach i hook Stop są skonfigurowane, i podaje poprawkę dla każdego problemu. Ostrzeżenie, że nie ma jeszcze danych o limitach, jest normalne, dopóki linia statusu nie uruchomi się raz.

**Wymagania:** Claude Code z obsługą wtyczek, bash (w Windows: [Git for Windows](https://git-scm.com/download/win)),
git dla punktu wycofania, Python 3 (start używa go do zarejestrowania paska stanu, który zapisuje Twoje limity, i do ustawienia limitu blokad; bez niego limity nie są egzekwowane) oraz konto claude.ai Pro lub Max dla reguł limitów. Windows, Linux i macOS. Główna sesja działa na Opus (Sonnet i Haiku działają, gorzej); na Fable ani Mythos się nie uruchamia — przełącz `/model opus`.

**Aktualizacja z 2.2.x:** pierwszy start w projekcie, z którego korzystałeś wcześniej, zostaje raz odrzucony. Autopilot odkłada
stary stan na bok i wypisuje jedno polecenie, które go przywraca.

## Użycie

| Powiedz | Co się dzieje |
|---|---|
| `enable autopilot` | Startuje albo kontynuuje na podstawie dziennika |
| `enable autopilot for 3 hours` | Startuje z terminem |
| `enable autopilot until 14% of the weekly limit` | Zatrzymuje się, gdy limit tygodniowy dojdzie do 14% |
| Esc, potem `how much is left?` | Gotowość, pozostały czas, co czeka na ciebie |
| `turn off autopilot` · `/autopilot:stop` | Robi commit, pisze raport i podsumowanie. Samo `stop` tylko wstrzymuje |
| `/autopilot:task <goal>` | Jedno zadanie w odizolowanym świecie równoległym, potem raport ([tryb zadania](docs/task-mode.md)) |
| `/autopilot:doctor` | Sprawdza instalację i podaje rozwiązanie każdego problemu |

Śledź przebieg z telefonu w [aplikacji na telefon](remote/README.md) albo obok czatu w [panelu](panel/README.md).

Zezwól na rutynowe polecenia lub przełącz tryb uprawnień (Shift+Tab), inaczej autopilot będzie czekał na Twoje zatwierdzenia. Długie przebiegi zużywają dużo tokenów: do tego służą reguły limitów. Usuwanie: [Uninstall](docs/guide.md#uninstall).

## FAQ

**Co robi, gdy test wciąż nie przechodzi?**
Próbuje innego podejścia i cofa to, co nie pomogło. Po 3 nieudanych próbach zapisuje pozycję w sekcji "Stuck" wraz z powodem i przechodzi do innej pracy. Nigdy nie osłabia ani nie usuwa testu czy bramki jakości, żeby uzyskać zielony wynik. Zablokowane pozycje trafiają do dziennika i raportu końcowego. Jeśli przez kilka kolejnych zatrzymań nie ma postępu (`idle_limit`, domyślnie 3), hook Stop wyłącza autopilota.

## Dokumentacja

- [Przewodnik](docs/guide.md) (po angielsku): konfiguracja, limity, lekcje, bezpieczeństwo, rozwiązywanie problemów, odinstalowanie, rozwój
- [Jak to działa](docs/how-it-works.md) · [Architektura](docs/architecture.md) · [Tryb zadania](docs/task-mode.md)
- [Bezpieczeństwo](SECURITY.md) · [Dziennik zmian](CHANGELOG.md) · [Współtworzenie](CONTRIBUTING.md)

## Licencja

[MIT](LICENSE)
