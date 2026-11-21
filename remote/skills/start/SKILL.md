---
name: start
description: Start the autopilot phone app server (autopilot-remote) for this project and show the user how to pair their phone. Use when the user asks to watch or control autopilot from their phone, or to start, pair or set up the autopilot phone app.
---

# Start the autopilot phone app

The phone app talks to a small server on this computer. Start it, then let the user pair the phone.

1. **Start the server in the background** (it keeps running; it must not block this session). Use the
   Bash tool with `run_in_background: true`:

   ```bash
   "${CLAUDE_PLUGIN_ROOT}/bin/autopilot-remote" --project "$PWD"
   ```

   - More projects: repeat `--project <folder>`; the list is remembered for next time.
   - Already running ("cannot listen on port 8787") — it is fine, say so; to restart, stop the old one first.
     A different port: `--port 8790`.
   - Away from home: add `--host https://<machine>.<tailnet>.ts.net` after setting up `tailscale serve`
     (see the README of the autopilot-remote plugin), or `--local` to listen on this computer only.
   - Never run it with `--print-pairing` and never read `~/.claude/autopilot-remote.json`: the token must
     not appear in this conversation.

2. **Tell the user, in their language:**
   - open **http://127.0.0.1:8787/pair** on this computer (it only opens here) and scan a QR code:
     *Android app* (APK from the GitHub Releases page of Vobank/claude-code-autopilot) or *Browser* (then
     "Add to Home screen");
   - the phone must be on the same Wi-Fi, or connected through Tailscale when away from home;
   - on Windows, allow Python through the firewall for **private networks** when asked;
   - instructions sent from the phone reach Claude at the next step of a running autopilot; Stop finishes
     the current step and stops cleanly;
   - to unpair every phone: restart the server with `--new-token`.

3. If the server failed to start, show its error and the fix (Python 3.9+ missing → python.org; port busy →
   `--port`). Do not retry in a loop.
