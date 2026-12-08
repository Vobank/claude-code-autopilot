# Autopilot Remote — the autopilot phone app

Watch what [autopilot](../README.md) is doing and steer it from your phone: current step, readiness, deadline,
subscription limits, what waits for you, the full log — plus **send Claude an instruction** or **stop the run**.

[**English**](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

<p align="center"><img src="docs/screenshots/phone-demo.gif" alt="A demo run on the phone: readiness climbs from 30% to 100% while the current step and the last finished item change" width="300"> <img src="docs/screenshots/phone-en-dark.png" alt="The autopilot phone app: limits, the running project's goal, readiness, current step and last result, an instruction box and a Stop button" width="320"></p>
<p align="center"><sub>A demo run, then the app on a phone (dark theme, demo project).</sub></p>

## Quickstart

1. Install, in Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. In the project where autopilot runs, say **"start the autopilot phone app"** (or run `/autopilot-remote:start`).
3. A pairing page opens on the computer. Scan its QR code with the phone camera.

The phone must be on the same Wi-Fi as the computer, or both on [Tailscale](https://tailscale.com) when away from home.
Use the Android app (APK from [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) or any phone browser.

## What you can do

- **Watch** the current step, readiness, deadline, limits, what waits for you, the log and the live session (`/api/session`).
- **Steer:** send Claude an instruction, pause, resume or stop the run.
- **Decide:** approve, veto or ask about the choices autopilot made on its own.
- **Wake the PC** when it is off, with the optional [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interface in **13 languages**, light and dark theme. No cloud, no account: a small server on your computer.

## Security

Every request is signed with a token that never travels over the network, so it cannot be replayed or altered. On
the local network the traffic itself is not encrypted; away from home use Tailscale. Details: [docs/security.md](docs/security.md).

## Documentation

- [Guide](docs/guide.md): pairing, every feature, away from home, server options, building the Android app, tests
- [Security](docs/security.md): threat model, data flow, every rule
