---
name: try
description: A two-minute first-run proof card - runs the autopilot Stop hook and status line in a temporary home, and for fresh-web, arms, the panel and the remote server that are installed, a real read-only check; green when it works, red with one exact fix when not. Changes nothing.
disable-model-invocation: true
---

# Autopilot try (proof card)

Answer in the user's language. This command changes no setting, file or git state of the user's. It never starts
autopilot on a project and never starts arms' parallel world or clicks or types anything.

1. Run the card:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-try.sh"`
   (add `--json` for machine output; `--host-screenshot` only if the user asks for it by name: arms then takes one
   screenshot of the REAL desktop and its consent dialog appears). It takes up to about two minutes at worst.
   What it does: the Stop hook and the status line run in a temporary home (the same self-test as the standalone
   install); fresh-web, if installed: its MCP server starts with a temporary cache and answers one small
   `web_search` (the only network use); arms, if installed: its `doctor` (else `world_status`), read-only; the panel
   and the remote server: their files, the server need not run.
2. Show the card as printed (✓ works, ✗ broken with a `fix:` line, – not installed), then one line of verdict. Exit
   code 0 means every installed plugin works. Translate the fixes; keep paths and commands exactly as printed.
3. Do not apply fixes in this command. If the user then asks you to fix something, do it as a normal task.
