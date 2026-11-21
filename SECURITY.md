# Security policy

## What autopilot can and cannot do

- The **Stop hook** (`scripts/autopilot-stop.sh`) runs on every attempt of Claude to end a turn. It
  reads `<project>/.claude/autopilot/*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf` and
  `~/.claude/settings.json` plus the project's `.claude/settings.json` and `.claude/settings.local.json`
  (only to check whether the plugin is enabled, so a standalone copy steps aside), plus git metadata
  (`HEAD` and `git status`; the status is fingerprinted and at most the first 1000 records are checked
  for fresh modification times) and, only for an unowned flag, this session's own transcript (a regular
  expression: the flag's random nonce must sit inside one Bash, PowerShell or Write tool call; each
  transcript line is first cut at every `"type":"` marker so a match cannot run into a neighbouring block). It
  never reads other sessions' transcripts. (`~/.claude` is `$CLAUDE_CONFIG_DIR` when that is set.) It writes
  only inside `<project>/.claude/autopilot/` (temporary files come from `mktemp`: `.on.XXXXXX`,
  `.status.XXXXXX`). It never executes file contents, never sources
  configuration and never accesses the network.
- The **panel** (`autopilot-panel`, optional second plugin) reads the project's
  `.claude/autopilot/{on,log.md,unlocked,stop}`, `~/.claude/autopilot-usage` and `~/.claude/autopilot.conf`.
  It writes only `~/.claude/autopilot.conf` (threshold buttons; comments and other lines are kept) and
  `.claude/autopilot/stop` (content `stop=1`, Stop button); it never rewrites the flag. It ignores a symlinked
  state directory or file, and makes no network calls.
- The **phone app server** (`autopilot-remote`, optional third plugin) is the only component that listens on the
  network (plain HTTP on the local network by default; `--local` limits it to 127.0.0.1). Threat model, in short:
  a random 256-bit token (`~/.claude/autopilot-remote.json`, mode 600) is shared once through the pairing QR code and
  never travels over the network again: every API call is signed (`X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig` =
  HMAC-SHA256 over method, path, time, nonce and body hash; ±120 s window; each nonce accepted once), so a listener
  on the Wi-Fi sees signatures, not the token, and cannot replay or alter requests. Caveat: status, log text and
  instructions are not encrypted on the LAN and can be read by someone sniffing the Wi-Fi; use Tailscale on
  untrusted networks. Only failing signatures are throttled (20 per address per 10 minutes; a valid signature is
  never locked out); at most 32 connections, 15 s idle timeout, 16 KB bodies. There is no pairing endpoint: the
  server writes a private local file (`<config>/autopilot-remote/pair.html`) and opens it in the browser. The write
  surface is narrow: it writes one message file per instruction to `<config>/autopilot-remote/inbox/<session id>/`
  (outside the project; 2000 characters each, 20 undelivered, only once the run has a session owner) and creates
  `stop`, only while autopilot runs in a listed project; it never runs commands and never reads other files.
  Nothing inside the project is treated as a phone message, so a cloned repository cannot plant one, and a linked
  `.claude` folder is ignored by server and hook. Instructions are trusted input by design: whoever holds the token
  can steer Claude as if typing in the chat, so treat the pairing page as a password (a leaked token is revoked with
  `--new-token`). The web app has a Content-Security-Policy of `'self'` only (no CDN, no inline scripts), no cookies and
  `X-Frame-Options: DENY`; the Android app shows only the paired origin and bundled pages, has no JavaScript bridge and
  allows cleartext HTTP only because LAN servers have no certificate. Do not expose the server to the internet by
  port forwarding; use Tailscale. Details: [remote/README.md](remote/README.md).
- The **status line** (`scripts/autopilot-statusline.sh`) writes only `~/.claude/autopilot-usage`. If
  you had a status line before, its command is saved to `~/.claude/hooks/autopilot-statusline-orig.sh`
  and executed exactly as your previous status line was.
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
