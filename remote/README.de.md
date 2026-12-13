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

Der Server spricht reines HTTP (kein TLS) und lauscht standardmäßig auf allen Netzwerkschnittstellen (`0.0.0.0`), sodass jeder im selben Netzwerk ihn erreichen kann. Jede Anfrage ist mit einem Token signiert, der nur auf deinem Computer angezeigt wird (QR-Code) und nie über das Netzwerk geht; wer im Netzwerk ist, kann also weder Befehle senden noch Anfragen wiederholen oder verändern. Aber **nichts ist verschlüsselt**: Status, Logtext, die Live-Sitzung und deine Anweisungen kann lesen, wer das Netzwerk mitschneidet, und im Handy-Browser (nicht in der Android-App) ist der Seitencode selbst nicht authentifiziert, sodass ein Man-in-the-Middle ihn ersetzen und den Token stehlen könnte. Sichere Varianten: ein vertrauenswürdiges Heimnetz oder `--local` (nur 127.0.0.1) hinter [Tailscale](https://tailscale.com) (`tailscale serve`) bzw. einem anderen Tunnel/VPN. Setze den Server nie dem Internet aus. Details: [docs/security.md](docs/security.md).

## Dokumentation

- [Anleitung](docs/guide.md) (Englisch): Kopplung, alle Funktionen, unterwegs, Server-Optionen, Android-App bauen, Tests
- [Sicherheit](docs/security.md) (Englisch): Bedrohungsmodell, Datenfluss, alle Regeln

Vollständige Dokumentation: [README.md (Englisch)](README.md)
