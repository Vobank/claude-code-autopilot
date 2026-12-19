# Autopilot for Claude Code

[English](README.md) | [**Deutsch**](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Website:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/de/index.html) — alle Vobank-Plugins für Claude Code an einem Ort

**Lass Claude Code an deinem Projekt weiterarbeiten, bis du es abschaltest.**
Autopilot plant die Architektur, bevor Code entsteht, baut in geprüften vertikalen Slices, lässt
bei jeder Änderung deine Qualitäts-Gates laufen, holt einen unabhängigen Reviewer, der die Arbeit
zerpflückt, und arbeitet stundenlang weiter, ohne nach zwanzig Minuten „Fertig!“ zu melden.

[Wie es gebaut wurde](docs/how-it-was-built.md) (auf Englisch): wer was gemacht hat und was schiefging.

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

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="Die Autopilot-Handy-App während eines Demo-Laufs: Der Fortschritt steigt von 30 % auf 100 %, während sich der aktuelle Schritt und der zuletzt erledigte Punkt ändern" width="300"></p>
<p align="center"><sub>Verfolge den Lauf auf dem Handy; die <a href="remote/README.md">Handy-App</a> nimmt auch Anweisungen entgegen und kann ihn stoppen (Demo-Projekt).</sub></p>

## Was es macht

- **Arbeitet, bis du es stoppst.** Ein Stop-Hook schickt Claude zurück an die Arbeit. Der Lauf endet auf dein Wort, zu einer Deadline, an einem Nutzungslimit oder wenn zwei unabhängige Reviews in Folge nur Kleinigkeiten finden. Stirbt seine Sitzung (Absturz, Neustart), sagt die Statuszeile das und wie du sie fortsetzt.
- **Plant, bevor es baut.** Zuerst Architektur und eine schriftliche Bar aus prüfbaren Kriterien, dann geprüfte vertikale Slices.
- **Belegt seine Arbeit.** Deine Qualitäts-Gates bei jeder Änderung, ein unabhängiger Reviewer und ein Beleg dafür, was tatsächlich ausgeführt wurde.
- **Hält deinen Code sicher.** Eigener Branch mit Rollback-Tag, nur lokale Commits, nie ein Push, außer du schaltest `deliver=pr` ein: dann pusht es nur diesen Branch und öffnet einen Draft-Pull-Request zur Prüfung. Ein Signaturschlüssel, der nach Passphrase oder Berührung fragt, hält ihn nicht auf: mit `sign=auto` (Standard) entstehen die Commits des Laufs dann unsigniert, deine git-Konfiguration bleibt unverändert, und er sagt dir, wie du sie beim Mergen signierst. Jeder Start prüft zuerst, ob seine Schutzmechanismen funktionieren.
- **Respektiert deine Limits.** Hält an den Schwellen für 5 Stunden und Woche an, die du festlegst (standardmäßig 70 %; die Wochenschwelle gilt standardmäßig sonntags nicht und nicht in den letzten 24 Stunden vor dem Wochen-Reset), oder bei einem Wert, den du für einen Lauf nennst; außerdem teilt er den Verbrauch ein, damit ein Fenster nicht lange vor seinem Reset aufgebraucht ist (die Nachricht "use it all" hebt das für das aktuelle Fenster auf).

## Installation

In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Starte danach Claude Code neu und führe `/autopilot:try` aus: ein Zwei-Minuten-Check, ob alles funktioniert. Ein geführter Installer gibt es
ebenfalls ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [Details](install/README.md)).

Führe nach dem ersten `enable autopilot` `/autopilot:doctor` aus: Es prüft, ob die Limit-Daten und der Stop-Hook eingerichtet sind, und nennt für jedes Problem eine Lösung. Eine Warnung, dass noch keine Limit-Daten vorliegen, ist normal, bis die Statuszeile einmal gelaufen ist.

**Voraussetzungen:** Claude Code mit Plugin-Unterstützung, bash (unter Windows: [Git for Windows](https://git-scm.com/download/win)),
git für den Rollback-Punkt, Python 3 (der Start nutzt es, um die Statuszeile zu registrieren, die Ihre Limits erfasst, und die Block-Obergrenze zu setzen; ohne Python werden die Limits nicht durchgesetzt) und ein claude.ai-Login mit Pro oder Max für die Limit-Regeln. Windows, Linux und macOS. Die Hauptsitzung läuft auf Opus (Sonnet und Haiku gehen, schlechter); auf Fable oder Mythos startet es nicht — wechsle mit `/model opus`.

**Update von 2.2.x:** Der erste Start in einem Projekt, in dem du schon gearbeitet hast, wird einmal abgelehnt. Autopilot legt den
alten Zustand beiseite und gibt einen Befehl aus, der ihn zurückholt.

## Benutzung

| Sag | Was passiert |
|---|---|
| `enable autopilot` | Startet oder macht anhand des Logs weiter |
| `enable autopilot for 3 hours` | Startet mit einer Deadline |
| `enable autopilot until 14% of the weekly limit` | Hält an, wenn das Wochenlimit 14 % erreicht |
| Esc, dann `how much is left?` | Fortschritt, Restzeit, was auf dich wartet |
| `turn off autopilot` · `/autopilot:stop` | Committet, schreibt einen Bericht und eine Zusammenfassung. Ein einfaches `stop` pausiert nur |
| `/autopilot:task <goal>` | Ein Auftrag in einer abgeschotteten Parallelwelt, dann ein Bericht ([Task-Modus](docs/task-mode.md)) |
| `/autopilot:doctor` | Prüft die Installation und nennt für jedes Problem eine Lösung |

Verfolge einen Lauf auf dem Handy mit der [Handy-App](remote/README.md) oder neben dem Chat mit dem [Panel](panel/README.md).

Erlaube Routinebefehle oder wechsle den Berechtigungsmodus (Shift+Tab), sonst wartet Autopilot auf deine Bestätigungen. Lange Läufe verbrauchen viele Tokens: Dafür gibt es die Limit-Regeln. Entfernen: [Uninstall](docs/guide.md#uninstall).

## FAQ

**Was passiert, wenn ein Test immer wieder fehlschlägt?**
Es versucht einen anderen Ansatz und macht zurück, was nicht geholfen hat. Nach 3 gescheiterten Versuchen trägt es den Punkt mit dem Grund unter "Stuck" ein und arbeitet an anderem weiter. Es schwächt oder löscht nie einen Test oder ein Qualitätstor, nur um grün zu werden. Steckengebliebene Punkte stehen im Protokoll und im Abschlussbericht. Kommt es mehrere Stopps in Folge nicht voran (`idle_limit`, Standard 3), schaltet der Stop-Hook den Autopiloten ab.

## Dokumentation

- [Guide](docs/guide.md) (Englisch): Konfiguration, Limits, Lessons, Sicherheit, Fehlerbehebung, Deinstallation, Entwicklung
- [Funktionsweise](docs/how-it-works.md) · [Architektur](docs/architecture.md) · [Task-Modus](docs/task-mode.md)
- [Sicherheit](SECURITY.md) · [Changelog](CHANGELOG.md) · [Mitwirken](CONTRIBUTING.md)

## Lizenz

[MIT](LICENSE)
