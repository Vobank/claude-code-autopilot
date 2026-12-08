# Autopilot for Claude Code

[English](README.md) | [**Deutsch**](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Website:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/de/index.html) — alle Vobank-Plugins für Claude Code an einem Ort

**Mach aus Claude Code ein erfahrenes Engineering-Team, das arbeitet, bis du es abschaltest.** Autopilot plant die Architektur, bevor Code entsteht, baut in geprüften vertikalen Slices, lässt bei jeder Änderung deine Qualitäts-Gates laufen, holt einen unabhängigen Reviewer, der die Arbeit zerpflückt, und arbeitet stundenlang weiter, statt nach zwanzig Minuten „Fertig!“ zu melden.

> Zwei Begriffe, die unten vorkommen. **Bar** = die Definition von „fertig“: eine schriftliche Liste prüfbarer Kriterien für dein Projekt. **Stop hook** = ein Claude-Code-Hook, der läuft, wenn Claude seinen Zug beenden will; Autopilot schickt Claude damit zurück an die Arbeit.

## Bevor du startest

- **Git-Sicherheit.** Autopilot legt einen neuen Branch `autopilot/YYYYMMDD-HHMM` an und wechselt dorthin, committet deine uncommitteten Änderungen an *getrackten* Dateien dort als „State before autopilot“ und setzt den Start-Tag `autopilot-start-YYYYMMDD-HHMM`; dein eigener Branch bleibt unberührt. Alles danach sind ausschließlich lokale Commits, es wird nie gepusht. Mit `roll everything back` kehrst du zum Tag zurück. Ohne Repository führt er lokal `git init` aus (nie im Home-Verzeichnis oder im Wurzelverzeichnis eines Dateisystems), legt eine `.gitignore` an, falls keine existiert, und committet die Projektdateien als Ausgangspunkt (Geheimnisse bleiben ungetrackt); ohne git gibt es keinen Rücksetzpunkt. `.claude/autopilot/` (sein Zustand) wird in `.git/info/exclude` eingetragen.
- **Einstellungen, die geändert werden.** `~/.claude/settings.json`: setzt `statusLine` (eine vorhandene wird gesichert und weiterhin angezeigt); sein Statuszeilen-Skript wird nach `~/.claude/hooks/` kopiert. Die `.claude/settings.local.json` des Projekts: setzt `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` auf `"1000"` (nur für dieses Projekt) und außerdem `statusLine`, wenn die gemeinsamen Einstellungen des Projekts eine eigene definieren. Claude Code fragt eventuell nach deiner Erlaubnis. Die gemeinsame `.claude/settings.json` eines Projekts wird nie bearbeitet. Vollständige Liste und Deinstallation: [README.md](docs/guide.md#uninstall).
- **Erster Lauf.** Die Block-Cap-Einstellung gilt erst für neue Sitzungen, daher kann der allererste Lauf nach etwa 8 Runden stoppen: Gib `claude --continue` ein, dann geht es weiter.

## Installation

**Geführter Installer** (prüft dein System, Plugins zum Auswählen, Probelauf mit `--dry-run`): zum Herunterladen unter `https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.sh` (Windows: `install.ps1`); erst lesen, dann `bash install.sh` ausführen. Details in [install/README.md](install/README.md). Er führt nur die `claude plugin ...`-Befehle unten aus.

**Oder von Hand.** In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Aus einer Shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Update von 2.2.x oder älter:** Der erste `enable autopilot` in einem Projekt, in dem du schon gearbeitet hast, wird einmal abgelehnt: Autopilot setzt nur noch Zustand fort, den er beim Start auf diesem Computer selbst aufgezeichnet hat. Die alten Dateien aus `.claude/autopilot` verschiebt er ungelesen nach `~/.claude/autopilot-untrusted/` und zeigt einen Befehl, der sie zurücklegt. Führe ihn aus (oder nicht, um neu zu beginnen) und sag erneut `enable autopilot`.

### Ausprobieren

Öffne ein beliebiges Projekt in Claude Code und tippe:

```
enable autopilot for 1 hour
```

Nach einer Stunde stoppt er von selbst; um früher zu beenden, sage `turn off autopilot` (ein einfaches `stop` pausiert nur).

Optional: `/plugin install autopilot-panel@vobank` fügt ein Live-Panel neben dem Chat hinzu (siehe [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` fügt einen kleinen lokalen Server und eine App hinzu, um den Lauf vom Handy aus zu beobachten und zu steuern (siehe [remote/README.md](remote/README.md)).

**Voraussetzungen:** Claude Code; bash (unter macOS/Linux eingebaut, unter Windows [Git for Windows](https://git-scm.com/download/win)); git ist optional (Rollback-Punkt). Die Limit-Regeln brauchen ein claude.ai-Pro/Max-Login, nur dann meldet Claude Code die Limit-Auslastung. macOS: unterstützt ab Version 2.2.0 (mit /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Benutzung

| Sagen | Was passiert |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Startet. Gibt es ein Log, wird dort weitergemacht, wo es aufgehört hat |
| `autopilot for 3 hours` · `autopilot until 8 am` | Startet mit Deadline; der Hook schaltet pünktlich ab |
| Esc → `how much is left?` · `/autopilot:status` | Fortschritt in %, Restzeit als Spanne, größte offene Blöcke, was auf dich wartet, Limits. Die Arbeit läuft weiter |
| `turn off autopilot` · `/autopilot:stop` | Ein einfaches `stop` pausiert nur (die nächste Nachricht setzt fort). Speichert, committet und fasst zusammen: Erledigtes, zu prüfende Entscheidungen, was auf dich wartet |
| `roll everything back` | Zeigt, was verloren ginge, und setzt nach deiner Bestätigung auf das Tag `autopilot-start-…` zurück. Dein eigener Branch bleibt unberührt |
| `remove autopilot completely` | Entfernt den Hook, stellt deine Statuszeile wieder her und löscht die Dateien |

Die Auslösephrasen bleiben Englisch. Das Wort „autopilot“ ist zwingend: Formulierungen ohne dieses Wort („mach es selbst“) starten ihn nicht, damit niemand versehentlich einen endlosen Lauf auslöst. Mit Shift+Tab den Berechtigungsmodus wechseln, damit Autopilot nicht auf Freigaben wartet.

## Wie ein Lauf aussieht

1. **Discover:** liest den Code, führt Build und Tests aus, vergleicht 2–3 ähnliche Projekte, erkennt die Quality-Gates.
2. **Bar:** 10–30 überprüfbare Kriterien für ein fertiges professionelles Produkt.
3. **Architektur:** passend zur Projektgröße, mit ADRs und mindestens zwei echten Optionen bei schwer umkehrbaren Entscheidungen.
4. **Pre-Mortem:** jede Antwort wird zu einem Planpunkt.
5. **Walking Skeleton**, dann **vertikale Slices**; jeder Slice erfüllt vor dem Commit die Definition of Done.
6. **Striktes Review**, wenn der Plan leer ist und alle paar Stunden. Finden zwei strikte Reviews in Folge nur Kleinigkeiten, schaltet sich Autopilot selbst ab und sagt das ehrlich.

Alles steht in `.claude/autopilot/log.md`; das Log übersteht die Kontextkomprimierung, der nächste Lauf macht dort weiter.

## Arena-Ergebnisse

<!-- ARENA:TABLE -->

Arena ist ein Benchmark von Autopilot gegen reines Claude Code an 5 Aufgaben; die Ergebnisse werden nach dem ersten vollständigen Lauf veröffentlicht: [arena/README.md](arena/README.md). Methode und Einschränkungen: [docs/arena-report.de.md](docs/arena-report.de.md).

## Abo-Limits

| Situation | Verhalten |
|---|---|
| 5-Stunden-Limit ≥ 70 % | Startet nicht. Wird es während der Arbeit überschritten: Autopilot beendet oder verwirft die aktuelle Änderung, committet und nennt die Reset-Zeit |
| Wochenlimit ≥ 70 % | Fragt zuerst; nur die Antwort `yes-yes-yes` (Groß-/Kleinschreibung, Leerzeichen und Bindestriche egal) schaltet es für einen Lauf frei |
| Sonntag oder Wochen-Reset in < 24 h | Wochenregel gilt nicht |
| Keine Limit-Daten (API-Key-Login, erste Sekunden einer Sitzung) | Limit-Regeln inaktiv; Autopilot sagt das beim Start |

## Konfiguration

Optionale Datei `~/.claude/autopilot.conf` (Standardwerte angegeben):

| Name | Standard | Bedeutung |
|---|---|---|
| `five_hour_limit` | `70` | Schwelle für das 5-Stunden-Limit in %; `0` deaktiviert die Regel |
| `weekly_limit` | `70` | Schwelle für das Wochenlimit in %; `0` deaktiviert die Regel |
| `weekly_free_days` | `7` | Wochentage ohne Wochenregel, 1 = Mo … 7 = So, durch Leerzeichen getrennt; leer = keine |
| `idle_limit` | `3` | Stopp-Versuche ohne Fortschritt, bevor sich Autopilot abschaltet; `0` deaktiviert |
| `stale_minutes` | `30` | Minuten, nach denen eine stille Besitzer-Sitzung als verschwunden gilt (dann darf ein neues „enable autopilot“ übernehmen); `0` = nie |
| `lang` | `en` | Sprache des Panels (13 Codes: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; Aliasse `zh`, `pt`); die Statuszeile kennt nur `en` und `ru` |

## Sicherheit

- **Nichts Unumkehrbares.** Kein Push, Deploy, Löschen außerhalb des Projekts, keine Käufe oder Nachrichten. Solche Schritte landen im Log unter „Waiting for you“.
- **Rollback und Branch.** Autopilot legt zuerst den Branch `autopilot/YYYYMMDD-HHMM` an, committet dort deine uncommitteten Änderungen an *getrackten* Dateien als „State before autopilot“ und setzt das Tag `autopilot-start-…`. Dein ursprünglicher Branch bleibt unberührt. Jeder Schritt ist ein eigener lokaler Commit nur der geänderten Dateien (nie `git add -A`).
- **Keine echten Zugangsdaten.** Keine echten Konten, API-Keys, kostenpflichtigen APIs oder Produktivsysteme; nichts wird global installiert. Für lange unbeaufsichtigte Läufe ist ein Container oder eine VM am sichersten.
- **Ehrlichkeit.** Tests oder Gates abzuschwächen, Häkchen ohne Prüfung zu setzen und den Fortschritt aufzublasen ist ausdrücklich verboten.
- **Schutz vor Leerlauf.** Drei Stopp-Versuche in Folge ohne Fortschritt schalten Autopilot ab.

Vollständige Dokumentation: [README.md (Englisch)](README.md).
