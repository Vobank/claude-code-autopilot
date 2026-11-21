# Autopilot Remote — the autopilot phone app

Watch what [autopilot](../README.md) is doing and steer it from your phone: current step, readiness, deadline,
subscription limits, what waits for you, the full log — plus **send Claude an instruction** or **stop the run**.

- **Android app** (APK from [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) or
  **any phone browser** (installable to the home screen as a PWA; iPhone too).
- **No cloud, no account:** a small server on your computer (Python 3.9+, standard library only) serves the app
  and answers only paired phones.
- **English and Russian** interface, light and dark theme.

> Russian version: [README.ru.md](README.ru.md)

```
 phone ── Wi-Fi / Tailscale ──▶ autopilot-remote server (your PC) ──▶ <project>/.claude/autopilot/
                                  token-checked JSON API               log.md, on      (read)
                                                                       inbox.md, stop  (write)
                                                                            │
                                         autopilot's Stop hook ◀────────────┘ hands inbox.md to Claude
```

## Install

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Then, in the project where autopilot runs, ask Claude **"start the autopilot phone app"**
(or run `/autopilot-remote:start`). Claude starts the server in the background.

Without Claude Code plugins: `python3 remote/server/autopilot_remote.py --project /path/to/project`
(Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Pair your phone

1. On the computer open **http://127.0.0.1:8787/pair** (this page opens only on the computer itself).
2. Scan a QR code with the phone camera:
   - **Android app** — install the APK first (Releases page → `autopilot-remote-<version>.apk`; allow
     "install unknown apps" for your browser once);
   - **Browser** — opens the app in the browser; use *Add to Home screen* for an app icon.
3. Phone and computer must be on the same network. On Windows allow Python through the firewall for
   **private networks** when asked.

To unpair every phone, restart the server with `--new-token`.

## What you can do

| On the phone | What happens on the computer |
|---|---|
| See status | Reads `.claude/autopilot/on` (only the owner's short id and the deadline) and `log.md`; limits from `~/.claude/autopilot-usage` |
| Send an instruction | Appends one line to `.claude/autopilot/inbox.md`. At the run's next step the Stop hook hands it to the owning Claude session as a message from you and deletes the file. Accepted only while autopilot runs. |
| Stop | Writes `.claude/autopilot/stop` (the same file the autopilot panel's Stop uses). Claude finishes the current step, commits and summarises. |
| Open the log | Shows `log.md` (up to the last 64 KB) |

To talk to a session that is **not** on autopilot, use Remote Control in the official Claude app — that is what
it is for. Autopilot Remote complements it with an at-a-glance dashboard and works without a Claude account
on the phone.

## Away from home

The server speaks plain HTTP on your local network. To reach it from anywhere, put both devices on
[Tailscale](https://tailscale.com) (free for personal use, end-to-end encrypted):

```bash
python3 remote/server/autopilot_remote.py --local --project .      # listen on this computer only
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --local --host https://<pc>.<tailnet>.ts.net
```

`--host` is remembered and puts that address into the pairing QR codes. Do **not** expose the server to the
public internet with port forwarding; if you use a tunnel (e.g. Cloudflare Tunnel), protect it with the
tunnel's access control as well.

## Server options

| Option | Meaning |
|---|---|
| `--project DIR` | Project to watch; repeat for several. Remembered in `~/.claude/autopilot-remote.json`. Default: remembered list, else the current folder |
| `--port N` | Port (default 8787, remembered) |
| `--local` | Listen on 127.0.0.1 only (behind Tailscale serve or a tunnel) |
| `--host NAME` | Address for pairing links: a name/IP, or a full origin such as `https://pc.tailnet.ts.net` (remembered) |
| `--new-token` | Issue a new token; every paired phone must pair again |
| `--print-pairing` | Print the pairing link and exit (it contains the token — keep it private) |

## Security

- **Token pairing.** A random 256-bit token (`~/.claude/autopilot-remote.json`, mode 600) is required for
  every API call (`Authorization: Bearer`), compared in constant time. The pairing link carries it in the URL
  fragment, which browsers never send to servers or write to logs; the app removes it from the address bar.
- **Brute force:** 10 failed tokens from one address lock that address out for 10 minutes.
- **Pairing page** (`/pair`) answers only a browser on the computer itself: loopback address, a `localhost`
  Host header and no proxy headers — so a reverse proxy (Tailscale serve, a tunnel) cannot leak the token.
- **Narrow write surface:** the server can only append to `inbox.md` (2000 characters per message, 16 KB of
  undelivered messages) and create `stop` — in the projects you listed, only while autopilot runs there.
  It never runs commands, never reads other files, never follows a linked `.claude/autopilot`.
- **Instructions are trusted input by design:** whoever holds the token can tell Claude what to do, exactly as
  if typing in the chat. Treat the pairing link like a password. The Stop hook ignores an `inbox.md` committed
  to the repository, and autopilot clears stale ones when it starts.
- **Web app:** strict Content-Security-Policy (no inline scripts, no third-party requests), no cookies,
  `X-Frame-Options: DENY`, nothing cached by the server.
- **Android app:** shows only the paired origin and its bundled pages; other links open in the browser; no
  JavaScript bridge; cleartext HTTP is allowed because LAN servers have no certificate.

## Build the Android app yourself

```bash
cd remote/android
gradle testReleaseUnitTest lintRelease assembleRelease     # JDK 17, Android SDK 35, Gradle 8.10
```

The release workflow builds the APK and attaches it to each GitHub Release. To sign releases with your own key,
add the repository secrets `ANDROID_KEYSTORE_BASE64` (`base64 -w0 release.jks`), `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Create the key once:

```bash
keytool -genkeypair -v -keystore release.jks -alias autopilot -keyalg RSA -keysize 4096 -validity 10000
```

Without secrets the APK is signed with a throwaway debug key: it installs, but an update needs an uninstall first.

## Tests

```bash
python3 -m unittest discover -s remote/tests -v     # server, security rules, phone → hook end to end
```
