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
- **Withdraw** a message while it is still queued (`POST /api/withdraw`); once the run has taken it, the app says it is too late.
- **Quiet notifications** (off by default, a toggle under Settings): the app notifies only when a project turns blocked or finished, or starts waiting for a usage limit, never for what was already so when it loaded. These are local notifications from the app while it (or its tab or PWA) is running and polling, not server push: a closed app sends nothing.
- **Decide:** approve, veto or ask about the choices autopilot made on its own.
- **Wake the PC** when it is off, with the optional [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interface in **13 languages**, light and dark theme. No cloud, no account: a small server on your computer.

## Security

The server speaks plain HTTP (no TLS) and by default listens on all network interfaces (`0.0.0.0`), so anyone on the same network can reach it. Every request is signed with a token that is only ever shown on your computer (QR code) and never sent over the network, so someone on the network cannot send commands, replay or alter requests. But **nothing is encrypted**: status, log text, the live session and your instructions can be read by anyone who can sniff the network, and in a phone browser (not in the Android app) the page code itself is unauthenticated, so a man in the middle could replace it and steal the token. Safe setups: a trusted home network; or `--local` (listen on 127.0.0.1 only) behind [Tailscale](https://tailscale.com) (`tailscale serve`) or another tunnel/VPN. Never expose the server to the internet. Details: [docs/security.md](docs/security.md).

## Documentation

- [Guide](docs/guide.md): pairing, every feature, away from home, server options, building the Android app, tests
- [Security](docs/security.md): threat model, data flow, every rule
