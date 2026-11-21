# Uninstall autopilot completely

`~/.claude` means `$CLAUDE_CONFIG_DIR` if that variable is set.

1. If a run is active in this project, stop it first (SKILL.md section 9).
2. Plugin install: `claude plugin uninstall autopilot@vobank` (or `/plugin` → Installed → uninstall).
   Optionally `claude plugin marketplace remove vobank`.
3. In `~/.claude/settings.json` (carefully, keeping everything else):
   - remove any `hooks.Stop` entry whose command runs `autopilot-stop.sh` (drop the now-empty `Stop`
     array or `hooks` object);
   - `statusLine`: if `~/.claude/hooks/autopilot-statusline-orig.sh` exists, put its text back as the
     `command`; otherwise remove `statusLine` entirely. Do the same in the project's
     `.claude/settings.json` if autopilot changed it there.
   - In the current project (and any project the user names): if `.claude/autopilot/block-cap-set`
     exists, remove `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` from that project's
     `.claude/settings.local.json` and delete the marker. Older versions set it globally: remove it from
     `~/.claude/settings.json` only if `~/.claude/autopilot.conf` contains `block_cap_set_by_autopilot=1`.
4. Delete `~/.claude/hooks/autopilot-*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf` and,
   for a bare-skill install, `~/.claude/skills/autopilot`.
5. Project state (`.claude/autopilot/`, the `autopilot-start-*` tags and `autopilot/*` branches) belongs
   to the user's projects: list what exists and delete it only if the user asks.
6. Tell the user what was removed and that Claude Code picks up the settings change in new sessions.
