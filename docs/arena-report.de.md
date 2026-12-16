# Autopilot Arena: Wirksamkeitsbericht

**<!-- ARENA:HEADLINE -->**

Durchgeführt am <!-- ARENA:DATE --> mit dem Modell <!-- ARENA:MODEL -->. Gesamtkosten: <!-- ARENA:COST -->.

In der Arena baut dasselbe Claude-Code-Modell drei kleine Projekte jeweils zweimal: einmal mit dem
Autopilot-Plugin und einmal ohne. Jedes Ergebnis wird durch versteckte Abnahmetests bewertet, die das
Modell nie zu sehen bekommt. Der Bericht vergleicht den Anteil bestandener Tests je Variante.

## Ergebnisse

<!-- ARENA:TABLE -->

So liest man die Tabelle:

- **Score** ist der Anteil der versteckten Tests, die ein Lauf bestanden hat, in Prozent. Ein Timeout der Tests zählt als Fehlschlag (Score 0).
- **±** ist die Standardabweichung über die Läufe derselben Konfiguration.
- **Differenz** ist `with` minus `without`, in Prozentpunkten (nicht Prozent), dahinter in Klammern ihr
  95-%-Intervall (siehe „Die Statistik lesen“). Enthält das Intervall die 0, wurde kein Unterschied gefunden.
- **Kosten** sind die Modellkosten pro Lauf, wie `claude -p` sie meldet.
- Eine Konfiguration mit weniger als 5 bewerteten Läufen ist als „nicht publizierbar“ markiert und sollte nicht zitiert werden.


## Die Statistik lesen

`python tools/arena.py report` druckt die Tabelle und danach einen Statistikteil (`report --stats` nur diesen,
`report --stats --json` als JSON). Er deckt jedes Modell und jede Aufgabe ab, dazu alle Aufgaben zusammen:

- **Je Arm:** Mittel [95-%-Intervall] und n für `score` (Anteil bestandener verdeckter Tests), `solved` (Anteil der
  Läufe, die alle verdeckten Tests bestanden), `judge` (Qualität, gesamt / 10), `$/run`, `tokens` und `wall s`. Die
  Intervalle sind Student-t-Intervalle, auf den Wertebereich der Kennzahl begrenzt. `solved` ist ein Anteil von
  Läufen und nutzt das Wilson-Intervall.
- **Je Vergleich** `B - A` (etwa `with - without`): der Unterschied mit seinem 95-%-Intervall. Ein Unterschied wird
  nie ohne Intervall gedruckt („[no interval]“, wenn ein Arm weniger als 2 Läufe hat oder die Werte gar nicht streuen).
  - **Gepaart**, wenn beide Arme bei jeder verglichenen Aufgabe gleich viele bewertete Läufe haben (2 oder mehr).
    Läufe werden nach Aufgabe und Wiederholungsnummer zugeordnet. Das Intervall ist ein gepaartes t-Intervall des
    mittleren Paarunterschieds (je Aufgabe, dann über die Aufgaben gemittelt, Welch-Satterthwaite-Freiheitsgrade).
    Läufe mit gleicher Wiederholungsnummer haben nichts gemeinsam; die Paarung blockt nur nach Aufgabe. `p` ist der exakte zweiseitige p-Wert des Wilcoxon-Vorzeichen-Rang-Tests.
  - **Ungepaart** sonst: ein Welch-t-Intervall, ohne `p`; für `solved` bei einer Aufgabe das Newcombe-Intervall, über
    mehrere Aufgaben Welch auf den 0/1-Werten je Aufgabe (gepoolte Zählungen ließen den Aufgabenmix als Armeffekt erscheinen).
  - Über alle Aufgaben ist der Unterschied das Mittel der Unterschiede je Aufgabe.
- **excl. 0:** ob das Intervall die 0 ausschließt.
- **A/A floor:** lief dieselbe Konfiguration zweimal (ein A/A-Arm: `prepare TASK --arm with2`, siehe
  [`arena/README.md`](../arena/README.md)), ist der Abstand dieser beiden Arme das Rauschniveau für Modell und Aufgabe.
  `beyond` heißt, das ganze Intervall liegt außerhalb von ± diesem Niveau; `within` heißt, der Unterschied kann
  Rauschen des Aufbaus selbst sein. Schließt ein A/A-Vergleich die 0 aus, driftet der Aufbau: erst das beheben.
- **80% power: detectable:** der kleinste wahre Unterschied, den dieses n bei der beobachteten Streuung mit 80 %
  Power bei zweiseitigem alpha 0,05 fände (Normalnäherung: 2,80 x Standardfehler). Ist er größer als der Unterschied,
  der zählt, ist der Lauf zu klein; das Urteil nennt dann auch grob, wie viele Läufe je Arm den beobachteten Abstand
  fänden.
- **verdict:** `distinguishable` nur, wenn das Intervall die 0 ausschließt, ein gepaarter Vergleich p < 0,05 hat und
  das Intervall das A/A-Niveau übersteigt, falls es eines gibt. Bei 3 Paaren ist das kleinstmögliche Wilcoxon-p 0,25
  (5 Paare: 0,0625; 6 Paare: 0,031): 3 Läufe je Arm können nie einen Unterschied zeigen, so groß er auch aussieht.
  (Zuerst wurde ein Perzentil-Bootstrap versucht: bei 3-5 Paaren deckte sein 95-%-Intervall den wahren Wert nur in
  74-86 % der Fälle.)

Ergebnisordner von vor dieser Statistik (`run.json` ohne `arm_base`) werden genauso ausgewertet.

## Methode

**Was verglichen wird.** Dasselbe Modell, derselbe Prompt, dasselbe Budget und dasselbe Zeitlimit pro Lauf.
Der einzige Unterschied ist das Autopilot-Plugin: In der Variante `with` ist es geladen und der Skill wird mit
`/autopilot:autopilot for 20 minutes. Goal: <Prompt>` gestartet, in der Variante `without` gibt es kein Plugin. Jeder
`with`-Lauf wird darauf geprüft, ob der Autopilot wirklich lief (Zeile `Run-start:` im Log); Läufe ohne Start werden
markiert.

**Aufgaben.** Jede Aufgabe hat einen kurzen Prompt, ein vorbereitetes Start-Repository und versteckte Tests.

| Aufgabe | Was gebaut wird | Schwierigkeit | Versteckte Tests |
|---|---|---|---|
| `todo-cli` | Todo-App für die Kommandozeile mit JSON-Speicherung | leicht (ca. 20 Min.) | 9 |
| `rate-limiter` | Token-Bucket-Ratenbegrenzer als Bibliothek, mit injizierbarer Uhr und Thread-Sicherheit | mittel (ca. 30 Min.) | 9 |
| `md2html` | Konverter von einer Markdown-Teilmenge nach HTML | mittel (ca. 45 Min.) | 10 |
| `semver` | Semantische Versionen und Bereiche im npm-Stil | schwer (ca. 60 Min.) | 17 |
| `cron` | Cron-Ausdrücke: Parsen, ODER-Regel für Monatstag und Wochentag, schnelle Suche nach nächstem/vorigem Termin | schwer (ca. 90 Min.) | 77 |

**Ablauf eines Laufs.**

1. Aus dem Start-Repository der Aufgabe entsteht ein frischer temporärer Arbeitsordner.
2. Der Agent läuft als `claude -p` mit einer leeren, temporären Claude-Code-Konfiguration (temporäres `HOME` und
   `CLAUDE_CONFIG_DIR`) und sieht daher keine Einstellungen des Nutzers. Änderungen werden automatisch akzeptiert; erlaubt sind die Werkzeuge
   `Bash, Read, Write, Edit, Glob, Grep`.
3. Die versteckten Tests wurden blind, allein aus dem Prompt und vor jedem Lauf geschrieben. Sie prüfen nur Verhalten,
   das der Prompt festlegt. Sie liegen nie im Arbeitsordner des Agenten: Die Bewertung kopiert den Arbeitsordner in einen
   temporären Ordner und fügt die Tests dort hinzu. Ein Arbeitsordner mit einer versteckten Datei wird abgelehnt.
4. Referenzlösungen dienen nur dem Nachweis, dass die Tests bestehbar sind; ein Agent bekommt sie nie.
5. Der Score ist der Anteil bestandener versteckter Tests. Laufzeit, Tokens und Kosten werden ebenfalls erfasst.

**Wiederholungen.** Mindestens 5 Läufe pro Aufgabe und Variante, jeweils in einem frischen Arbeitsordner. Der Bericht
nennt Mittelwert und Streuung, nicht den besten Lauf.

**Ausgabenlimit.** Vor jedem kostenpflichtigen Lauf wird dessen Budget in einem globalen Ledger reserviert und an
`claude --max-budget-usd` übergeben. Die Summe der Kosten ist durch `--total-cap-usd` begrenzt; beim Limit und bei
jeder unbekannten Kostenangabe stoppt der Stapel. Maßgeblich ist immer die Abrechnungsseite.

**Qualität und Wirksamkeit.** Verdeckte Tests messen nur Verhalten; `arena.py judge RUN_DIR...` lässt ein Modell den fertigen Arbeitsordner blind bewerten (Architektur, Tests, Fehlerbehandlung, Lesbarkeit, Doku, gesamt; 1-10; `judge.json`). Der Richter sieht einen anonymisierten Schnappschuss unter Zufallsnamen (ohne `.git`, `.claude`, verdeckte Tests, Plugin-Hinweise) und nie Arm, Modell oder Laufname. Qualität = gesamt / 10; Wirksamkeit = (mittlere Punktzahl x mittlere Qualität) / mittlere Zeit bis gelöst, relativ zur Zeile `without` desselben Modells und derselben Aufgabe (ohne = x1,0). Lesehilfe: x3 Tokens (`x$`) müssen x5 Wirksamkeit bringen, x5 Tokens müssen x10 bringen.

## Einschränkungen

- **Kleine Aufgaben.** Die Aufgaben dauern 20 bis 45 Minuten. Autopilot ist für stundenlange Arbeit gebaut (Architektur,
  vertikale Scheiben, Reviews); die Arena unterschätzt daher den Nutzen auf langen Zeithorizonten.
- **Ein Modell.** Die Ergebnisse gelten nur für das oben genannte Modell und können bei anderen abweichen.
- **Kleines n.** Bei 5 Läufen je Konfiguration ist die Unsicherheit groß; wenige Punkte Unterschied können Zufall sein.
  Der Statistikteil nennt für jeden Vergleich den kleinsten Unterschied, den er finden könnte.
- **Nur Funktionalität.** Versteckte Tests messen Verhalten, nicht Codequalität, Dokumentation oder Architektur.
- **Kosten.** Autopilot leistet pro Aufgabe mehr Arbeit (Planung, Review, Prüfungen), ein Lauf kann also teurer sein.
  Die Tabelle zeigt die tatsächlichen Kosten pro Lauf.
- **Modellstreuung.** Das Modell ist nicht deterministisch, und der Agent hat während des Laufs Netzzugriff.

## Reproduzieren

Achtung: Echte Läufe sind kostenpflichtige API-Sitzungen, und der Agent hat Bash ohne Sandbox. Nutze eine VM oder einen
Wegwerf-Nutzer, einen eigens für die Arena erstellten Schlüssel mit Ausgabenlimit und widerrufe ihn danach. Setze den
Schlüssel nicht global: Claude Code bevorzugt `ANTHROPIC_API_KEY` gegenüber deinem Abo-Login. Siehe „Authentication“ in
[`arena/README.md`](../arena/README.md).

```bash
python tools/arena.py prepare todo-cli --arm with --repeat 5       # ebenso: --arm without; rate-limiter; md2html
ANTHROPIC_API_KEY="$(cat ~/arena-key.txt)" python tools/arena.py run <run-dir>... \
    --model sonnet --i-accept-cost --max-budget-usd 3 --total-cap-usd 90 --hard-max-usd 100
python tools/arena.py score <run-dir>                              # für jedes Lauf-Verzeichnis
python tools/arena.py report --markdown de                         # die Tabelle oben (en, de oder ru)
```

Das Standardlimit liegt bei 20 $ (ohne `--hard-max-usd` höchstens 30 $); 30 Läufe zu je bis zu 3 $ können es
überschreiten, erhöhe es also bewusst wie gezeigt. Ohne `--i-accept-cost` ist `run` ein Probelauf.

## Rohdaten

Jedes Lauf-Verzeichnis (standardmäßig unter `$TMP/autopilot-arena`, oder `--root`) enthält `run.json`, `prompt.md`
und eine `result.json` mit der Ausgabe von `claude -p`, den Kosten und dem Score. Diese Dateien enthalten keine
Zugangsdaten und können zusammen mit dem Bericht veröffentlicht werden.
