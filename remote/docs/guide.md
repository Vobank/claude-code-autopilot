# Autopilot Remote: the guide

Everything in detail. The [README](../README.md) is the short version.

## Quickstart

1. Install, in Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. In the project where autopilot runs, say **"start the autopilot phone app"** (or run
   `/autopilot-remote:start`). Claude starts the server in the background.
3. A pairing page opens in the browser on the computer. Scan its QR code with the phone camera.

**The phone must be on the same Wi-Fi as the computer (or both on [Tailscale](https://tailscale.com)).** The
server speaks plain HTTP (no TLS) and by default listens on all interfaces (`0.0.0.0`). Every request is
HMAC-signed with a token that never travels over the network, so it cannot be replayed or altered by someone on
the network, but nothing is encrypted: they can read status, logs and instructions. Use a trusted home network, or
`--local` behind Tailscale or another tunnel/VPN.
Summary below, details in [docs/security.md](security.md).

- **Android app** (APK from [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) or
  **any phone browser** (can be added to the home screen; on iPhone the home-screen icon has its own storage, so paste the pairing link into it once).
- **No cloud, no account:** a small server on your computer (Python 3.9+, standard library only) serves the app
  and answers only paired phones.
- **Offline-aware:** when the computer cannot be reached the app keeps the last data, says when it was last updated,
  retries with growing pauses (a Retry button tries at once), and a message you sent shows "queued" until Claude has it, then "delivered".
- Every reply from the computer is signed too; a reply that fails the check is not shown ("reply not authentic").
- Interface in **13 languages** (English, Russian, Chinese, Spanish, Portuguese, German, French, Italian, Japanese, Korean,
  Turkish, Polish, Ukrainian; picked from the phone's language), light and dark theme.

Without Claude Code plugins: `python3 remote/server/autopilot_remote.py --project /path/to/project`
(Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Pair your phone

1. The server opens a **pairing page** in the browser on the computer by itself. It is a private local file,
   `<config>/autopilot-remote/pair.html` (`~/.claude`, or `$CLAUDE_CONFIG_DIR`), not a web address: the server has
   no pairing URL. Use `--no-browser` to skip opening it. With `--local` and no `--host` the QR codes point to
   127.0.0.1, so set `--host` (see "Away from home") if the phone is to scan them.
2. Scan the **Browser** QR code (the first one) with the phone camera and open the link in the browser (don't search it):
   - **Browser** — opens the app in the browser; use *Add to Home screen* for an app icon;
   - **Android app** — its code is collapsed under "I have the Android app installed": install the APK first
     (Releases page → `autopilot-remote-<version>.apk`; allow "install unknown apps" for your browser once),
     otherwise the code opens a web search.
3. Phone and computer must be on the same network. On Windows allow Python through the firewall for
   **private networks** when asked.

To unpair every phone, stop the server and start it again with `--new-token`. Only one server can listen on a port (on Windows too), so a second start fails with "cannot listen on port" instead of running beside the old one; once the old server is stopped, the new token really revokes the old one.

In the Android app there is one token per computer, and a "Pair with another computer" link. Back on the app page first closes an open dialog (the log, a confirmation — closing it never confirms), then closes the app (it never returns to a previously paired computer), and a pairing link reopened from Recents is ignored. If the computer stops accepting the app, it shows "pairing expired" and keeps trying; it does not unpair itself. Scanning a new code replaces the token.

## What you can do

| On the phone | What happens on the computer |
|---|---|
| See status | Reads `.claude/autopilot/on` (only the owner's short id and the deadline) and `log.md`; limits from `~/.claude/autopilot-usage`, bars against `five_hour_limit` / `weekly_limit` from `autopilot.conf`. The card names the state in one word: working, waiting (a pause, a pacing pause or a recorded wait), blocked (the run's session is gone: only you can bring it back), finished (off, with a review packet; with "7/12 verified" from `bar-status` when the bar was checked) or off |
| Send an instruction | Writes one file, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (outside the project, written atomically; at most 20 undelivered, 2000 characters each). At its next stop the owning session's Stop hook hands all of them, in order and whole, to Claude as a message from you, renames them to `.sent` and deletes them at the next stop of the turn they started (if Claude Code dropped that reason, a fresh turn gets them again, marked "sent again", within a day of delivery). Accepted only once the run has a session owner (otherwise "autopilot is just starting"). |
| Stop | Writes `.claude/autopilot/stop` (the same file the autopilot panel's Stop uses). Claude finishes the current step, commits and summarises; the hook's reason says "Stop was requested (panel, phone app or /autopilot:stop)". |
| Pause / Resume | Writes or removes `.claude/autopilot/paused-user`. Claude finishes the current step and waits; Resume removes the file. If Claude is already idle, type any message at the computer to continue. |
| Open the log | Shows `log.md` (up to the last 64 KB) |
| Review decisions | See [Decisions inbox](#decisions-inbox) below |
| Permissions | The **Permissions** section of a project card: what autopilot may do there without asking you (presets, one switch per row, which websites, what happens to anything else). Writes `<config>/autopilot-permits-<key>.conf`, the profile `/autopilot:permissions` and the panel's gear write too, checks every value again, and never writes through a link. Shows how many prompts the run approved. Issue #120. |

### Decisions inbox

Autopilot asks no questions; it records each choice it made without you under "Decisions to review" in its
log, numbered `D-1`, `D-2`… The card's **Decisions to review** list shows them (open ones first, with any
`- Why:` lines under them) and offers three buttons:

- **Approve** — Claude marks it `[approved]`.
- **Veto** (asks for an optional "what to do instead") — Claude undoes that choice: it reverts or reworks the
  slice it shaped as a normal commit, keeps the tests green and marks it `[vetoed]` with what it did.
- **Explain** (optional question) — Claude writes the reasoning under the decision; the phone shows it.

Each tap becomes one ordinary phone instruction (`veto D-7 #<fp8>: keep the flag (<instruction sentence>)`), with the same limits and
delivery as a typed one. Only the id and your note go into it, never text from the log. The server reads the
log's decisions section (`GET /api/decisions?id=<project>`, signed like every call; at most 50 items, 400
characters each, control characters removed); the app shows that text as plain text.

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

## Turn the PC on when it is off (optional, vobank-wake)

A switched-off computer cannot answer the phone. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) is a separate program: a tiny always-on helper at home (Raspberry Pi, old Android phone, NAS) sends the Wake-on-LAN packet. Open its pairing link (`vobank-wake://pair?...`, it prints a QR code) on the Android app and the "Can't reach your computer" screen gets a **Turn on PC** button that opens the relay's own page in the browser (never inside the app), where the signed request is made; **Forget the wake relay** removes it from the app (the browser keeps its own copy of the relay page and its pairing link in its history: to revoke a lost phone, run `relay rotate` on the relay device). The PWA only mentions it (the PC serves the PWA), and nothing changes if you do not use it. While a relay is saved, the banner the main page shows when the computer does not answer also shows **Computer off? Turn it on**, which opens that screen. No always-on device at home? vobank-wake's check-in mode (the PC sleeps instead of shutting down) needs none; its own phone button comes from `checkin enable`.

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
| `--autostart on\|off\|status` | Start the server when you log in to this computer, so the phone page works whenever the PC is on (`on`; Windows login startup, macOS LaunchAgent, Linux systemd user unit, no admin rights); `off` removes it, `status` shows it. Needs a project started once (`/autopilot-remote:start`) |

## Security (summary)

- **Signed requests, no token on the wire.** The 256-bit token is shared once through the pairing QR code; after that every API call carries an HMAC-SHA256 signature, valid for 120 s and accepted once, so someone listening on the Wi-Fi cannot replay or alter requests.
- **Not encrypted on the LAN.** The server listens on `0.0.0.0` by default (`--local` limits it to 127.0.0.1) and speaks plain HTTP: status, log text, the live session and your instructions can be read by someone sniffing the Wi-Fi, and in a browser the page code is not authenticated (a man in the middle could steal the token). Away from home, or on networks you do not trust, use Tailscale (encrypted); prefer the Android app over the browser there. Never expose the server to the public internet.
- **Narrow reach.** The server writes only message files (outside the project) and `stop`, `paused-user`, never runs commands, and whoever holds the token can instruct Claude: treat the pairing page and `~/.claude/autopilot-remote.json` like a password; `--new-token` revokes every phone.

Full details, the data-flow diagram and every rule: [docs/security.md](security.md).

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

### Session view

Each project card has a read-only **Session (live)** section (`GET /api/session`, signed like the other reads; refreshed every 3 s while open). It shows what Claude does in the terminal: your prompts, Claude's replies, and one line per tool call (tool name and its description, e.g. `Bash: Run the tests`). It deliberately does **not** show command outputs, file contents, or tool inputs such as the commands themselves: those are where secrets live, and a phone view of what is going on does not need them. `<system-reminder>` blocks are stripped, texts are cut at 4000 characters, and obvious secrets (`sk-…`, `ghp_…`, `AKIA…`, `#pair=…`, long hex strings, JWTs, Telegram bot tokens, Slack/Discord webhook URLs, long random-looking tokens (also with `/` or `+`; plain paths and kebab-case words are left alone, but UUIDs and other long identifiers mixing digits and letters may be hidden too), `NAME=value` pairs whose name mentions a key, secret, token or password, URL passwords, `Bearer` tokens, private-key blocks) are masked. Output of `!` bash mode and hooks is skipped, and so are compaction summaries. This is best effort: Claude’s own replies can quote file contents, so treat the feed as sensitive. Entries come 200 at a time: while `more` is true the page polls again at once; if more entries are new than the page keeps (400), the reply holds only the newest 400 with `skipped`; if over 2 MB are new, it holds the newest 200 with `skipped` and `reset` (the page starts over). Either way there is no further paging and the page shows one line "(earlier entries skipped)". The cursor (`after`) is `<session id>:<inode>:<offset>`; one from another session or file restarts the feed (`reset`). The server reads only the transcript of the session that owns the run (`<config>/projects/*/<session id>.jsonl`, no links followed), never anything else.
