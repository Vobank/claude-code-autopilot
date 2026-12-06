# Autopilot Remote — die autopilot-App fürs Handy

[English](README.md) | [**Deutsch**](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Українська](README.uk.md)

Sieh, was [autopilot](../README.md) gerade tut, und steuere es vom Handy: aktueller Schritt, Fortschritt, Frist, Abo-Limits, was auf dich wartet, das vollständige Log, außerdem **Claude eine Anweisung senden** oder **den Lauf stoppen**.

- **Android-App** (APK von [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) oder **jeder Handy-Browser** (lässt sich zum Startbildschirm hinzufügen; auf dem iPhone hat das Startbildschirm-Symbol einen eigenen Speicher, füge den Kopplungslink dort einmal ein).
- **Keine Cloud, kein Konto:** Ein kleiner Server auf deinem Computer (Python 3.9+, nur Standardbibliothek) liefert die App aus und antwortet nur gekoppelten Handys.
- **Offline-fähig:** Ist der Computer nicht erreichbar, behält die App die letzten Daten, zeigt, wann sie zuletzt aktualisiert wurden, versucht es mit wachsenden Pausen erneut (die Schaltfläche „Erneut versuchen“ sofort), und eine gesendete Nachricht steht auf „in Warteschlange“, bis Claude sie hat, dann „zugestellt“.
- Auch jede Antwort des Computers ist signiert; eine Antwort, die die Prüfung nicht besteht, wird nicht angezeigt („Antwort nicht authentisch“).
- Oberfläche in **13 Sprachen**, helles und dunkles Design.

## Installation

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Dann im Projekt, in dem autopilot läuft, Claude bitten: **«start the autopilot phone app»** (oder `/autopilot-remote:start` ausführen). Claude startet den Server im Hintergrund.

Ohne Claude-Code-Plugins: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Handy koppeln

1. Der Server öffnet im Browser des Computers von selbst eine **Kopplungsseite**. Das ist eine private lokale Datei, `<config>/autopilot-remote/pair.html`, keine Webadresse: Der Server hat keine Kopplungs-URL. Mit `--no-browser` wird sie nicht geöffnet. Mit `--local` und ohne `--host` zeigen die QR-Codes auf 127.0.0.1; setze also `--host`, wenn das Handy sie scannen soll.
2. Den **Browser**-QR-Code (oben) mit der Handykamera scannen und den Link im Browser öffnen (nicht suchen); mit *Zum Startbildschirm hinzufügen* erhältst du ein Symbol. Der **Android-App**-Code ist unter „Ich habe die Android-App installiert“ eingeklappt: zuerst das APK installieren (Releases-Seite → `autopilot-remote-<version>.apk`), sonst öffnet er eine Websuche.
3. Handy und Computer müssen im selben Netzwerk sein. Unter Windows Python in der Firewall für **private Netzwerke** erlauben, wenn danach gefragt wird.

Um alle Handys zu entkoppeln, den Server stoppen und mit `--new-token` neu starten.

## Was du tun kannst

| Auf dem Handy | Was auf dem Computer passiert |
|---|---|
| Status ansehen | Liest `.claude/autopilot/on` und `log.md`; Limits aus `~/.claude/autopilot-usage`, gegen `five_hour_limit` / `weekly_limit` aus `autopilot.conf` |
| Anweisung senden | Schreibt eine Datei, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (außerhalb des Projekts, atomar geschrieben; höchstens 20 unzugestellte, je 2000 Zeichen). Beim nächsten Stopp übergibt der Stop-Hook der besitzenden Sitzung sie alle der Reihe nach und vollständig als Nachricht von dir an Claude benennt sie in `.sent` um und löscht sie beim nächsten Stopp des Zuges, den sie ausgelöst haben (ging dieser Grund verloren, bekommt ein neuer Zug sie innerhalb eines Tages nach der Zustellung erneut, als „erneut gesendet“ markiert). |
| Stopp | Schreibt `.claude/autopilot/stop` (dieselbe Datei, die das Stop im autopilot-Panel nutzt). Claude beendet den aktuellen Schritt, committet und fasst zusammen. |
| Pause / Fortsetzen | Schreibt oder löscht `.claude/autopilot/paused-user`. Claude beendet den aktuellen Schritt und wartet; Fortsetzen löscht die Datei. Ist Claude schon untätig, tippe am Computer eine beliebige Nachricht. |
| Log öffnen | Zeigt `log.md` (bis zu den letzten 64 KB) |

Um mit einer Sitzung zu sprechen, die **nicht** im autopilot läuft, nutze Remote Control in der offiziellen Claude-App. Autopilot Remote ergänzt es um ein Dashboard auf einen Blick und funktioniert ohne Claude-Konto auf dem Handy.

## Unterwegs

Der Server spricht im lokalen Netz einfaches HTTP. Um ihn von überall zu erreichen, nimm beide Geräte in [Tailscale](https://tailscale.com) auf (für private Nutzung kostenlos, Ende-zu-Ende-verschlüsselt):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` lauscht nur auf diesem Computer (Tailscale serve leitet dorthin weiter). `--host` wird gemerkt und setzt diese Adresse in die Kopplungs-QR-Codes. Setze den Server **nicht** per Portweiterleitung dem öffentlichen Internet aus; nutzt du einen Tunnel (z. B. Cloudflare Tunnel), schütze ihn zusätzlich mit der Zugriffskontrolle des Tunnels.

## PC einschalten, wenn er aus ist (optional, vobank-wake)

Ein ausgeschalteter Computer kann dem Handy nicht antworten. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) ist ein eigenes Programm: ein kleiner, immer eingeschalteter Helfer zu Hause (Raspberry Pi, altes Android-Handy, NAS) sendet das Wake-on-LAN-Paket. Öffne seinen Kopplungslink (`vobank-wake://pair?...`, er gibt einen QR-Code aus) in der Android-App, dann erhält der Bildschirm „Computer nicht erreichbar“ eine Schaltfläche **PC einschalten**, die die eigene Seite des Relays öffnet, auf der die signierte Anfrage gestellt wird; **Wake-Relay vergessen** entfernt sie wieder. Die PWA erwähnt es nur (der PC liefert die PWA aus); wer es nicht nutzt, merkt nichts davon. Solange ein Relay gespeichert ist, zeigt das Banner, das die Hauptseite zeigt, wenn der Computer nicht antwortet, auch **Computer aus? Einschalten**, das diesen Bildschirm öffnet. Kein ständig laufendes Gerät zu Hause? Der Check-in-Modus von vobank-wake (der PC schläft, statt herunterzufahren) braucht keins; seinen eigenen Handy-Button liefert `checkin enable`.

## Server-Optionen

| Option | Bedeutung |
|---|---|
| `--project DIR` | Zu überwachendes Projekt; mehrfach angebbar. **Ersetzt** die gemerkte Liste in `~/.claude/autopilot-remote.json`. Standard: gemerkte Liste, sonst der aktuelle Ordner |
| `--add-project DIR` | Fügt der gemerkten Liste ein Projekt hinzu und behält die übrigen (der Start-Skill nutzt das) |
| `--port N` | Port (Standard 8787, wird gemerkt) |
| `--local` | Lauscht nur auf 127.0.0.1 (hinter Tailscale serve oder einem Tunnel; wird gemerkt); ohne `--host` zeigen die QR-Codes auf 127.0.0.1 |
| `--lan` | Lauscht wieder im lokalen Netz (macht ein gemerktes `--local` rückgängig) |
| `--stop` | Stoppt den auf diesem Computer laufenden Server; zum Hinzufügen eines Projekts erneut starten |
| `--host NAME` | Adresse für Kopplungslinks: Name/IP oder ein vollständiger Origin wie `https://pc.tailnet.ts.net` (wird gemerkt) |
| `--new-token` | Stellt ein neues Token aus; jedes gekoppelte Handy muss erneut koppeln |
| `--no-browser` | Öffnet die Kopplungsseite nicht automatisch (die Datei wird trotzdem geschrieben) |
| `--autostart on\|off\|status` | Den Server beim Anmelden starten, damit die Seite auf dem Handy immer funktioniert, wenn der PC an ist (`on`, ohne Adminrechte); `off` entfernt das, `status` zeigt es. Ein Projekt muss einmal gestartet worden sein (`/autopilot-remote:start`) |

## Sicherheit

- **Das Token wird nie über das Netzwerk gesendet.** Ein zufälliges 256-Bit-Token (`~/.claude/autopilot-remote.json`, Modus 600) wird einmalig über den Kopplungs-QR-Code geteilt (im URL-Fragment, das Browser weder senden noch protokollieren). Danach wird jeder API-Aufruf signiert: Header `X-AR-Time`, `X-AR-Nonce` und `X-AR-Sig` (HMAC-SHA256). Eine Anfrage ist 120 s nach der Signatur gültig, und jede Nonce wird nur einmal akzeptiert; wer im WLAN mithört, sieht Signaturen, nicht das Token, und kann Anfragen weder wiederholen noch verändern.
- **Nicht verschlüsselt, das solltest du wissen.** Status, Log-Text und deine Anweisungen laufen als einfaches HTTP durchs LAN und können von jemandem mitgelesen werden, der das WLAN abhört. In Netzen, denen du nicht traust, nutze Tailscale (verschlüsselt).
- **In Netzen, die du nicht kontrollierst, die Android-App statt des Browsers nutzen.** Die Android-App bringt ihre eigene Kopie der Web-App mit und hält das Token im privaten Speicher; die Browser-/Startbildschirm-Variante lädt ihren Code von der Adresse des Computers und hält das Token im Browser-Speicher dieser Adresse: Tritt das Handy später einem anderen Netz bei, in dem eine andere Maschine unter derselben Adresse antwortet (Hotel-WLAN), oder gibt sich jemand in deinem WLAN als dein Computer aus, kann diese Maschine ihre eigene Seite ausliefern und das Token lesen. Für die Browser-Variante unterwegs HTTPS über `tailscale serve` nutzen; in nicht vertrauenswürdigen Netzen im Zweifel mit `--new-token` widerrufen.
- **Kein Kopplungs-Endpunkt.** Der Server schreibt `<config>/autopilot-remote/pair.html` als private lokale Datei und öffnet sie; `/pair` und `/pair/info` existieren nicht, daher kann ein Reverse-Proxy oder Tunnel das Token nicht preisgeben.
- **Drosselung:** Nur fehlgeschlagene Signaturen werden gezählt (20 pro Adresse je 10 Minuten); eine gültige Signatur wird nie gesperrt. Höchstens 32 Verbindungen (8 pro Adresse), Anfragekörper bis 16 KB.
- **Anweisungen liegen außerhalb des Projekts:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, eine Datei pro Nachricht, atomar geschrieben; höchstens 20 unzugestellte, je 2000 Zeichen. Nichts innerhalb des Projekts wird als Handy-Nachricht behandelt, ein geklontes Repository kann also keine einschleusen.
- **Schmale Schreibfläche:** Der Server schreibt nur diese Nachrichtendateien und `stop`, `paused-user` (in den von dir aufgeführten Projekten, nur solange autopilot läuft). Er führt nie Befehle aus und liest keine anderen Dateien.
- **Anweisungen sind bewusst vertrauenswürdige Eingaben:** Wer das Token besitzt, kann Claude sagen, was zu tun ist, genau wie beim Tippen im Chat. Behandle die Kopplungsseite und `~/.claude/autopilot-remote.json` wie ein Passwort; `--new-token` widerruft alle Handys.

Vollständige Dokumentation: [README.md (Englisch)](README.md)

**Sitzungsansicht**: Der schreibgeschützte Abschnitt „Sitzung (live)“ jeder Projektkarte (`GET /api/session`, alle 3 s aktualisiert) zeigt, was Claude im Terminal tut: deine Eingaben, Claudes Antworten und eine Zeile pro Werkzeugaufruf (Name und Beschreibung). Befehlsausgaben, Dateiinhalte und Werkzeug-Eingaben werden absichtlich nicht gezeigt, denn dort liegen Geheimnisse; offensichtliche Schlüssel werden maskiert. Bestmöglich: Claudes eigene Antworten können Dateiinhalte zitieren. Bei einem großen Rückstand (mehr als 400 neue Einträge) liefert der Server nur die neuesten 400 ohne weitere Seiten, und die Seite zeigt die Zeile „(frühere Einträge übersprungen)“.
