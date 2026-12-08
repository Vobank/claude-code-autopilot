# Autopilot Remote — die autopilot-App fürs Handy

[English](README.md) | [**Deutsch**](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Sieh, was [autopilot](../README.md) gerade tut, und steuere es vom Handy: aktueller Schritt, Fortschritt, Frist, Abo-Limits, was auf dich wartet, das vollständige Log, außerdem **Claude eine Anweisung senden** oder **den Lauf stoppen**.

## Schnellstart

1. Installieren, in Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. Sag im Projekt, in dem autopilot läuft, **«starte die autopilot-Handy-App»** (oder führe `/autopilot-remote:start` aus).
3. Auf dem Computer öffnet sich eine Kopplungsseite. Scanne ihren QR-Code mit der Handykamera.

Das Handy muss im selben WLAN wie der Computer sein, oder unterwegs müssen beide über [Tailscale](https://tailscale.com) verbunden sein.
Nutze die Android-App (APK unter [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) oder einen beliebigen Handy-Browser.

## Was du tun kannst

- **Beobachten:** aktueller Schritt, Fortschritt, Frist, Limits, was auf dich wartet, das Log und die Live-Sitzung (`/api/session`).
- **Steuern:** Claude eine Anweisung senden, den Lauf pausieren, fortsetzen oder stoppen.
- **Entscheiden:** die Entscheidungen, die autopilot selbst getroffen hat, genehmigen, per Veto ablehnen oder hinterfragen.
- **Den PC aufwecken**, wenn er ausgeschaltet ist, mit dem optionalen [vobank-wake](https://github.com/Vobank/vobank-wake).
- Oberfläche in **13 Sprachen**, helles und dunkles Design. Keine Cloud, kein Konto: ein kleiner Server auf deinem Computer.

## Sicherheit

Jede Anfrage wird mit einem Token signiert, das nie über das Netzwerk geht, sodass sie weder wiederholt noch verändert werden kann. Im
lokalen Netzwerk ist der Datenverkehr selbst nicht verschlüsselt; unterwegs nutze Tailscale. Details: [docs/security.md](docs/security.md).

## Dokumentation

- [Anleitung](docs/guide.md) (Englisch): Kopplung, alle Funktionen, unterwegs, Server-Optionen, Android-App bauen, Tests
- [Sicherheit](docs/security.md) (Englisch): Bedrohungsmodell, Datenfluss, alle Regeln

Vollständige Dokumentation: [README.md (Englisch)](README.md)
