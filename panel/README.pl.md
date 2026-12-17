# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [**Polski**](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Panel na żywo dla wtyczki [autopilot](../README.md), rysowany przez Claude Code obok czatu: w terminalu, aplikacji desktopowej, VS Code i mobilnej aplikacji Claude (przez Remote Control).

Pokazuje:

- czy autopilot jest włączony w tym projekcie, która sesja jest właścicielem przebiegu i ile czasu zostało do terminu;
- cel, nad czym przebieg pracuje teraz, ostatni ukończony krok i gotowość, odczytane z `.autopilot/log.md` (w przebiegu uruchomionym starszą wersją wtyczki — z `.claude/autopilot/log.md`);
- limity subskrypcji 5-godzinny i tygodniowy jako paski, z progiem, przy którym autopilot się zatrzymuje, i czasem do resetu;
- przyciski zmiany progów (`five_hour_limit`, `weekly_limit`, `idle_limit`), zapisywane bezpośrednio w `~/.claude/autopilot.conf` (komentarze i pozostałe linie są zachowywane);
- przycisk **Stop autopilot** (tylko w sesji będącej właścicielem przebiegu): zapisuje osobny plik `.claude/autopilot/stop` (`stop=1`). Przy następnym zatrzymaniu sesji Stop hook wyłącza przebieg; kończy on bieżący krok, robi commit i podsumowuje. Nic nie jest przerywane w połowie edycji;
- powiadomienie, gdy przebieg zatrzyma się sam lub doda pozycję w „Waiting for you” (przy połączonym Remote Control trafia na telefon).

Panel otwiera się sam, gdy sesja startuje w projekcie z włączonym autopilotem. Otwórz go w dowolnej chwili poleceniem `/autopilot-panel`. Etykiety zależą od `lang=` w `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; aliasy `zh`, `pt`; każda inna wartość daje `en`).

## Instalacja

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Wymaga wersji Claude Code z wtyczkami function hooks (2.1.330 lub nowszej); działa razem z wtyczką `autopilot` albo z samodzielną instalacją autopilota. Czyta tylko pliki z `.claude/autopilot/` i `.autopilot/` projektu i zapisuje dokładnie trzy rzeczy: `autopilot.conf`, gdy naciśniesz przycisk progu; `.claude/autopilot/stop`, gdy naciśniesz Stop; oraz `~/.claude/autopilot-usage` po każdej turze, na podstawie wartości limitów, które Claude Code raportuje dla tej sesji. Dzięki temu dane o limitach dla hooka pozostają świeże tam, gdzie nie ma paska stanu terminala (aplikacja desktopowa, VS Code, mobilna). Nie wykonuje połączeń sieciowych.

## Rozwój

```
claude plugin validate panel
claude plugin test panel
```

Pełna dokumentacja: [README.md (po angielsku)](README.md).
