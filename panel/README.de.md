# Autopilot Panel

[English](README.md) | [**Deutsch**](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Ein Live-Panel für das Plugin [autopilot](../README.md), das Claude Code neben dem Chat zeichnet: im Terminal, in der Desktop-App, in VS Code und in der mobilen Claude-App (über Remote Control).

Es zeigt:

- ob Autopilot in diesem Projekt läuft, welche Sitzung den Lauf besitzt und die Zeit bis zur Deadline;
- das Ziel, woran der Lauf gerade arbeitet, den letzten abgeschlossenen Schritt und den Fortschritt, gelesen aus `.autopilot/log.md` (bei einem Lauf, den eine ältere Plugin-Version gestartet hat, aus `.claude/autopilot/log.md`);
- das 5-Stunden- und das Wochenlimit als Balken, mit der Schwelle, bei der Autopilot stoppt, und der Zeit bis zum Reset;
- Schaltflächen zum Ändern der Schwellen (`five_hour_limit`, `weekly_limit`, `idle_limit`), direkt in `~/.claude/autopilot.conf` gespeichert (Kommentare und andere Zeilen bleiben erhalten);
- eine Schaltfläche **Stop autopilot** (nur in der Sitzung, die den Lauf besitzt): Sie schreibt die separate Datei `.claude/autopilot/stop` (`stop=1`). Beim nächsten Stopp der Sitzung schaltet der Stop-Hook den Lauf ab; der aktuelle Schritt wird beendet, committet und zusammengefasst. Nichts wird mitten in einer Änderung abgebrochen;
- eine Benachrichtigung, wenn der Lauf von selbst endet oder einen Punkt unter „Waiting for you“ ergänzt (mit Remote Control erreicht sie dein Handy).

Das Panel öffnet sich von selbst, wenn eine Sitzung in einem Projekt mit aktivem Autopilot startet. Jederzeit mit `/autopilot-panel` öffnen. Die Beschriftungen folgen `lang=` in `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; Aliase `zh`, `pt`; alles andere ergibt `en`).

## Installation

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Erforderlich ist eine Claude-Code-Version mit Funktions-Hook-Plugins (2.1.330 oder neuer); das Panel arbeitet mit dem Plugin `autopilot` oder einer eigenständigen Autopilot-Installation zusammen. Es liest nur die Dateien in `.claude/autopilot/` und `.autopilot/` des Projekts und schreibt genau drei Dinge: `autopilot.conf`, wenn du eine Schwellen-Schaltfläche drückst; `.claude/autopilot/stop`, wenn du Stop drückst; und `~/.claude/autopilot-usage` nach jedem Zug, aus den Limit-Werten, die Claude Code für diese Sitzung meldet. So bleiben die Limit-Daten des Hooks dort aktuell, wo es keine Terminal-Statuszeile gibt (Desktop-App, VS Code, Mobile). Es macht keine Netzwerkaufrufe.

## Entwicklung

```
claude plugin validate panel
claude plugin test panel
```

Vollständige Dokumentation: [README.md (Englisch)](README.md).
