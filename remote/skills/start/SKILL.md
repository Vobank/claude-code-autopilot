---
name: start
description: Start the autopilot phone app server (autopilot-remote) for this project and show the user how to pair their phone. Use when the user asks to watch or control autopilot from their phone, or to start, pair or set up the autopilot phone app.
---

# Start the autopilot phone app

The phone app talks to a small server on this computer. Start it, then let the user pair the phone.

1. **Start the server in the background** (it keeps running; it must not block this session). Use the
   Bash tool with `run_in_background: true`:

   ```bash
   "${CLAUDE_PLUGIN_ROOT}/launcher/autopilot-remote" --add-project "$PWD"
   ```

   - It opens the pairing page in the browser by itself: a private file,
     `~/.claude/autopilot-remote/pair.html` (or under `$CLAUDE_CONFIG_DIR`). Never read that file or
     `~/.claude/autopilot-remote.json` yourself: the token must not appear in this conversation.
   - `--add-project` adds this folder to the remembered list (other projects stay watched); `--project <folder>`
     (repeatable) replaces the list.
   - Already running ("cannot listen on port 8787"): stop it with
     `"${CLAUDE_PLUGIN_ROOT}/launcher/autopilot-remote" --stop` (foreground, it waits a few seconds at most), then run
     the start command above again — that is also how a second project gets added to a running server. A
     different port: `--port 8790` (remembered).
   - `--local` (and `--host`) are remembered: a later start keeps listening on this computer only. `--lan`
     undoes `--local`.
   - Away from home: see "Away from home" in the plugin's README (Tailscale; `--local --host https://…`).

2. **Tell the user, in their language:**
   - scan a QR code on the pairing page that just opened: *Android app* (APK from the GitHub Releases page
     of Vobank/claude-code-autopilot) or *Browser* (then "Add to Home screen");
   - the phone must be on the same Wi-Fi, or connected through Tailscale when away from home;
   - on Windows, allow Python through the firewall for **private networks** when asked;
   - instructions sent from the phone reach Claude at the next step of a running autopilot; Stop finishes
     the current step and stops cleanly;
   - to unpair every phone: restart the server with `--new-token`;
   - so that the phone page works whenever this PC is on, the server can start at login: only if the user asks
     for it, run `"${CLAUDE_PLUGIN_ROOT}/launcher/autopilot-remote" --autostart on` (foreground; `off` removes it,
     `status` shows it; no admin rights).

3. If the server failed to start, show its error and the fix (Python 3.9+ missing → python.org; port busy →
   `--port`). Do not retry in a loop.
