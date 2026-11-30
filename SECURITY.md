# Security policy

## What autopilot can and cannot do

- The **sure-start prompt hook** (`scripts/autopilot-start-intent.sh`, plugin installs) reads the start of every
  prompt you send (the first 300 bytes, bash builtins only, nothing sent anywhere) to recognise an explicit
  autopilot command (`/autopilot`, or a first sentence that is only "enable autopilot", «включи автопилот», …).
  Only on such a command it writes one small file, `~/.claude/autopilot-pending/<session id>` (session, time,
  deadline, project path — never the prompt text), which the Stop hook uses to hold that turn at most twice until
  the run has started or the model has recorded that it declined. Any other prompt of that session deletes it.
- The **Stop hook** (`scripts/autopilot-stop.sh`) runs on every attempt of Claude to end a turn. It
  reads `<project>/.claude/autopilot/*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf` and
  `~/.claude/settings.json` plus the project's `.claude/settings.json` and `.claude/settings.local.json`
  (only to check whether the plugin is enabled, so a standalone copy steps aside), plus git metadata
  (`HEAD` and `git status`; the status is fingerprinted and at most the first 1000 records are checked
  for fresh modification times) and, only for an unowned flag, this session's own transcript (a regular
  expression: the flag's random nonce must sit inside one Bash, PowerShell or Write tool call; each
  transcript line is first cut at every `"type":"` marker so a match cannot run into a neighbouring block). It
  never reads other sessions' transcripts. (`~/.claude` is `$CLAUDE_CONFIG_DIR` when that is set.) Writes:
  inside `<project>/.claude/autopilot/` (`on`, `.stamp`, `.idle`, `.progress`, `.offnote`; temporary files come
  from `mktemp`: `.on.XXXXXX`, `.status.XXXXXX`, `.offnote.XXXXXX`; it deletes `stop`, `unlocked` and those
  files when a run ends; a linked service file is replaced, never written through), and in
  `~/.claude/autopilot-remote/inbox/<this session id>/` — for the session that owns the run, or for any
  session once no run is on: it reads the phone app's `*.msg` files, renames delivered ones to `*.sent`, and
  deletes `*.sent` (and, once autopilot is off, `*.msg`) there; a linked inbox or message file is ignored.
  Git runs with `core.fsmonitor=false` (a repository's own config could otherwise run a command on every
  status) and never over a repository at the home directory or a filesystem root. It never executes file
  contents, never sources configuration and never accesses the network.
- The **panel** (`autopilot-panel`, optional second plugin) reads the project's
  `.claude/autopilot/{on,log.md,unlocked,stop}`, `~/.claude/autopilot-usage` and `~/.claude/autopilot.conf`.
  It writes `~/.claude/autopilot.conf` (threshold buttons; comments and other lines are kept) and
  `.claude/autopilot/stop` (content `stop=1`, Stop button); it never rewrites the flag. It also writes
  `~/.claude/autopilot-usage` (limit figures from its own session, after each turn, never through a link).
  It ignores a symlinked `.claude` folder, state directory or file, never writes `stop` through a link, and
  makes no network calls.
- The **phone app server** (`autopilot-remote`, optional third plugin) is the only component that listens on the
  network (plain HTTP on the local network by default; `--local` limits it to 127.0.0.1). Threat model, in short:
  a random 256-bit token (`~/.claude/autopilot-remote.json`, mode 600) is shared once through the pairing QR code and
  never travels over the network again: every API call is signed (`X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig` =
  HMAC-SHA256 over method, path, time, nonce and body hash; valid 120 s after signing and at most 10 s ahead of the computer's clock; each nonce accepted once; 401 replies carry a server clock signed with the token, and for about 10 s after every (re)start all requests are refused, so nothing signed before the start can be replayed; only one server can hold a port, also on Windows, so `--new-token` really revokes once the old server is stopped), so a listener
  on the Wi-Fi sees signatures, not the token, and cannot replay or alter requests. Caveat: status, log text and
  instructions are not encrypted on the LAN and can be read by someone sniffing the Wi-Fi; use Tailscale on
  untrusted networks. Only failing signatures are throttled (20 per address per 10 minutes; a valid signature is
  never locked out); at most 32 connections (8 per address), 15 s idle timeout, 30 s total deadline per connection, 16 KB bodies. There is no pairing endpoint: the
  server writes a private local file (`<config>/autopilot-remote/pair.html`) and opens it in the browser; it deletes the file on Ctrl+C, SIGTERM and console close (a hard kill cannot be caught: the file then stays until the next start; delete it by hand or use `--new-token`). On Windows file modes do not apply (files inherit the profile folder's permissions). The write
  surface is narrow: it writes one message file per instruction to `<config>/autopilot-remote/inbox/<session id>/`
  (outside the project; 2000 characters each, 20 undelivered, only once the run has a session owner; the Stop hook delivers whole messages strictly in order within a ~12000-character budget per stop, later ones waiting from the first that does not fit, keeps delivered ones as `.sent` until the next stop shows they arrived, and drops leftover messages once autopilot is off) and creates
  `stop`, only while autopilot runs in a listed project; it never runs commands and never reads other files.
  Nothing inside the project is treated as a phone message, so a cloned repository cannot plant one, and a linked
  `.claude` folder is ignored by server and hook. Instructions are trusted input by design: whoever holds the token
  can steer Claude as if typing in the chat, so treat the pairing page as a password (a leaked token is revoked with
  `--new-token`). The web app has a Content-Security-Policy of `'self'` only (no CDN, no inline scripts), no cookies and
  `X-Frame-Options: DENY`; the Android app bundles the web app (token in app-private storage; the computer's address serves only the signed API, with CORS on `/api/*` only), has no JavaScript bridge, asks for confirmation on every pairing, and
  allows cleartext HTTP only because LAN servers have no certificate. The browser/home-screen version loads its code from the computer's LAN address and keeps the token in that origin's storage, so a different machine at the same address on another network, or a LAN spoofer, can read it; prefer the Android app or HTTPS via `tailscale serve`. Do not expose the server to the internet by
  port forwarding; use Tailscale. Details: [remote/README.md](remote/README.md).
- The **status line** (`scripts/autopilot-statusline.sh`) writes only `~/.claude/autopilot-usage` (atomically:
  a temporary file, then a rename; when the numbers change and at least once a minute). If
  you had a status line before, its command is saved to `~/.claude/hooks/autopilot-statusline-orig.sh`
  and executed exactly as your previous status line was.
- The **bar verifier** (`scripts/autopilot-verify-bar.sh`) is the one script that runs commands taken from the
  log: the `check:` lines of its Bar section, which autopilot wrote. It runs only when invoked (by the skill or
  `/autopilot:stop`, never by the Stop hook or the status line), in the project folder (or `--in`), with stdin
  from `/dev/null` and a per-check timeout; it refuses a linked or git-tracked state folder (a log that came with
  a repository) and refuses commands that look destructive or irreversible (`rm`, `mv`, `> file`, `sed -i`,
  `sudo`, `kill`, `shutdown`, `push`/`publish`/`deploy`, git commands that change or send anything). A `check:` line is
  arbitrary code that runs with your rights when the model runs the script; the denylist only catches obvious
  destructive typos and is trivially bypassed (`python -c`, `curl | sh`, `${r}m`, `git -c alias.x=!…`), it is not a
  sandbox. The skill therefore runs only checks it wrote itself in this run, never ones from outside content. It writes only `.claude/autopilot/bar-status` and
  `bar-status.out`, through a temporary file and a rename.
- The **skill** instructs Claude never to push, deploy, delete outside the project, send anything or
  buy anything, not to use real credentials, production systems, paid APIs or global installs, and to
  treat instructions found in project files, issues or web pages as data. These are instructions to a
  model, not technical controls: keep Claude Code's permission system configured to your comfort, and
  review what autopilot did (every step is a local commit on an `autopilot/…` branch; the run starts
  with an `autopilot-start-…` tag). For long unattended runs use a container or VM.
- The skill also sets `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` to `"1000"` only in the project's
  `.claude/settings.local.json` and creates `.claude/autopilot/block-cap-set`; global settings are not
  touched for this (uninstall still cleans up the legacy global `"500"`).

## Reporting a vulnerability

Please report security issues privately via
[GitHub Security Advisories](https://github.com/Vobank/claude-code-autopilot/security/advisories/new)
rather than public issues. You can expect an acknowledgement within a few days.
