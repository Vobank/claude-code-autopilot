# Autopilot Remote — the autopilot phone app

Watch what [autopilot](../README.md) is doing and steer it from your phone: current step, readiness, deadline,
subscription limits, what waits for you, the full log — plus **send Claude an instruction** or **stop the run**.

- **Android app** (APK from [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) or
  **any phone browser** (can be added to the home screen; on iPhone the home-screen icon has its own storage, so paste the pairing link into it once).
- **No cloud, no account:** a small server on your computer (Python 3.9+, standard library only) serves the app
  and answers only paired phones.
- Interface in **12 languages** (English, Russian, Chinese, Spanish, Portuguese, German, French, Japanese, Korean,
  Turkish, Polish, Ukrainian; picked from the phone's language), light and dark theme.

[**English**](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Türkçe](README.tr.md) | [Polski](README.pl.md) | [Українська](README.uk.md)

<p align="center"><img src="docs/screenshots/phone-en-dark.png" alt="The autopilot phone app: limits, the running project's goal, readiness, current step and last result, an instruction box and a Stop button" width="320"></p>
<p align="center"><sub>The app on a phone (dark theme, demo project).</sub></p>

```
 phone ── Wi-Fi / Tailscale ──▶ autopilot-remote server (your PC) ──▶ <project>/.claude/autopilot/
         every request signed          signature-checked JSON API          log.md, on  (read)
         (the token is never sent)                                         stop        (write)
                                                  │
                                                  ▼  writes
                                  <config>/autopilot-remote/inbox/<session>/*.msg   (outside the project)
                                                  │
                          autopilot's Stop hook ◀─┘ hands them to Claude (renamed .sent; deleted once seen)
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

1. The server opens a **pairing page** in the browser on the computer by itself. It is a private local file,
   `<config>/autopilot-remote/pair.html` (`~/.claude`, or `$CLAUDE_CONFIG_DIR`), not a web address: the server has
   no pairing URL. Use `--no-browser` to skip opening it. With `--local` and no `--host` the QR codes point to
   127.0.0.1, so set `--host` (see "Away from home") if the phone is to scan them.
2. Scan a QR code with the phone camera:
   - **Android app** — install the APK first (Releases page → `autopilot-remote-<version>.apk`; allow
     "install unknown apps" for your browser once);
   - **Browser** — opens the app in the browser; use *Add to Home screen* for an app icon.
3. Phone and computer must be on the same network. On Windows allow Python through the firewall for
   **private networks** when asked.

To unpair every phone, stop the server and start it again with `--new-token`. Only one server can listen on a port (on Windows too), so a second start fails with "cannot listen on port" instead of running beside the old one; once the old server is stopped, the new token really revokes the old one.

In the Android app there is one token per computer, and a "Pair with another computer" link. Back on the app page first closes an open dialog (the log, a confirmation — closing it never confirms), then closes the app (it never returns to a previously paired computer), and a pairing link reopened from Recents is ignored. If the computer stops accepting the app, it shows "pairing expired" and keeps trying; it does not unpair itself. Scanning a new code replaces the token.

## What you can do

| On the phone | What happens on the computer |
|---|---|
| See status | Reads `.claude/autopilot/on` (only the owner's short id and the deadline) and `log.md`; limits from `~/.claude/autopilot-usage`, bars against `five_hour_limit` / `weekly_limit` from `autopilot.conf` |
| Send an instruction | Writes one file, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (outside the project, written atomically; at most 20 undelivered, 2000 characters each). At its next stop the owning session's Stop hook hands all of them, in order and whole, to Claude as a message from you, renames them to `.sent` and deletes them at the next stop of the turn they started (if Claude Code dropped that reason, a fresh turn gets them again, marked "sent again", within a day of delivery). Accepted only once the run has a session owner (otherwise "autopilot is just starting"). |
| Stop | Writes `.claude/autopilot/stop` (the same file the autopilot panel's Stop uses). Claude finishes the current step, commits and summarises; the hook's reason says "pressed Stop (autopilot panel or phone app)". |
| Open the log | Shows `log.md` (up to the last 64 KB) |

To talk to a session that is **not** on autopilot, use Remote Control in the official Claude app — that is what
it is for. Autopilot Remote complements it with an at-a-glance dashboard and works without a Claude account
on the phone.

## Away from home

The server speaks plain HTTP on your local network. To reach it from anywhere, put both devices on
[Tailscale](https://tailscale.com) (free for personal use, end-to-end encrypted):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` listens on this computer only (Tailscale serve forwards to it). `--host` is remembered and puts that address into the pairing QR codes. Do **not** expose the server to the
public internet with port forwarding; if you use a tunnel (e.g. Cloudflare Tunnel), protect it with the
tunnel's access control as well.

## Server options

| Option | Meaning |
|---|---|
| `--project DIR` | Project to watch; repeat for several. **Replaces** the remembered list in `~/.claude/autopilot-remote.json`. Default: remembered list, else the current folder |
| `--add-project DIR` | Add a project to the remembered list, keeping the others (the start skill uses this) |
| `--port N` | Port (default 8787, remembered) |
| `--local` | Listen on 127.0.0.1 only (behind Tailscale serve or a tunnel; remembered); without `--host` the QR codes point to 127.0.0.1 |
| `--lan` | Listen on the local network again (undoes a remembered `--local`) |
| `--stop` | Stop the server running on this computer (a signed request to 127.0.0.1); start it again to add a project |
| `--host NAME` | Address for pairing links: a name or IPv4 address (the server listens on IPv4 only), or a full origin such as `https://pc.tailnet.ts.net` (remembered) |
| `--new-token` | Issue a new token; every paired phone must pair again |
| `--no-browser` | Do not open the pairing page automatically (the file is still written) |

## Security

- **The token never travels over the network.** A random 256-bit token (`~/.claude/autopilot-remote.json`,
  mode 600) is shared once through the pairing QR code (in the URL fragment, which browsers never send or log).
  After that every API call is signed: headers `X-AR-Time`, `X-AR-Nonce` (16 random bytes, hex) and
  `X-AR-Sig` = HMAC-SHA256(token, `METHOD\nPATH(+query)\nTIME\nNONCE\nSHA256hex(BODY)`), compared in constant
  time. A request is valid for 120 s after it was signed (and may be dated at most 10 s ahead of the computer) and each nonce is accepted once, so someone listening on the Wi-Fi sees
  signatures, not the token, and can neither replay nor alter requests. The phone computes the HMAC in plain
  JavaScript (`sign.js`) because WebCrypto is unavailable on http pages of a LAN. A 401 carries the server time,
  signed with the token over the request's nonce, so a phone with a wrong clock corrects itself and a man in the
  middle cannot push a false clock onto it. Nonces are remembered in memory only, so for
  about 10 s after every (re)start all requests are refused: nothing signed before the start can be replayed. Phones whose clock is
  further ahead correct themselves from the signed 401.
- **Not encrypted — be aware.** Status, log text and your instructions travel as plain HTTP on the LAN and can
  be read by someone sniffing the Wi-Fi. On networks you do not trust, use Tailscale (encrypted).
- **Use the Android app rather than the browser on networks you do not control.** The Android app carries its
  own copy of the web app and keeps the token in its private storage; it only *calls* the computer's signed API.
  The browser/home-screen version loads its code from the computer's address (for example
  `http://192.168.1.5:8787`) and keeps the token in that address's browser storage: if the phone later joins
  another network where a different machine answers at the same address (a hotel Wi-Fi), or someone on your
  Wi-Fi spoofs the computer, that machine can serve its own page and read the token. For the browser version
  away from home, use HTTPS through `tailscale serve`; on untrusted networks, revoke with `--new-token` if in
  doubt.
- **No pairing endpoint.** The server writes `<config>/autopilot-remote/pair.html` (with `pair.js`, `style.css`,
  `vendor/qrcode.min.js` beside it) as a private local file and opens it; `/pair` and `/pair/info` do not exist,
  so a reverse proxy or tunnel cannot leak the token.
- **Throttling:** only failing signatures are counted (20 per address per 10 minutes); a valid signature is never
  locked out. At most 32 connections (8 per address), 15 s idle timeout, every connection cut after 30 s however
  slowly it sends, request body up to 16 KB, negative Content-Length refused, disk errors answered with a 500.
- **CORS:** API responses allow any origin, because the Android app calls them from its bundled page. Every API
  call needs a signature and there are no cookies, so this grants nothing to other sites (they can at most learn
  that a server answers). The web app itself is not shared cross-origin.
- **Instructions live outside the project:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, one file per
  message, written atomically; at most 20 undelivered, 2000 characters each, and only once the run's flag has a
  session owner. The Stop hook delivers whole messages only, strictly in order (up to ~12000 characters per stop; from the first message that does not fit, all later ones wait for
  the next stop), keeps delivered ones as `.sent` until the next stop shows Claude saw them (sent again on each fresh turn otherwise, and only within a day of delivery) and drops a session's leftover messages once its autopilot is off. The server also removes the inbox of a session with no watched run once nothing in it has been touched for a week. Nothing inside the project is ever treated as a phone message, so a cloned repository cannot
  plant one; a linked `.claude` folder is ignored by the server and the hook.
- **Narrow write surface:** the server writes only those message files and `stop` (in the projects you listed,
  only while autopilot runs). It never runs commands and never reads other files.
- **Instructions are trusted input by design:** whoever holds the token can tell Claude what to do, exactly as
  if typing in the chat. Treat the pairing page and `~/.claude/autopilot-remote.json` like a password; `--new-token`
  revokes every phone.
- **Web app:** Content-Security-Policy allows `'self'` only (no CDN, no inline scripts, no third-party requests),
  no cookies, `X-Frame-Options: DENY`, nothing cached by the server.
- **Android app:** runs only its bundled pages (`file:///android_asset/`); every other link, the computer's own
  address included, opens in the browser; no JavaScript bridge; no backups of app data; cleartext HTTP is
  allowed because LAN servers have no certificate. Any web page or app can fire a pairing link
  (`autopilotremote://pair`), so every pairing asks for confirmation and shows the computer's address.
- **Pairing page lifetime:** the server deletes `pair.html` on Ctrl+C, SIGTERM and console close. A hard kill (for example Task Manager) cannot be caught: the page then stays until the next start overwrites it; delete it by hand or use `--new-token` if that worries you. On Windows "mode 600" does not apply:
  the files inherit the permissions of your user profile folder.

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
