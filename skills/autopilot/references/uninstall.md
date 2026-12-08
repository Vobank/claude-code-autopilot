# Uninstall autopilot completely

`~/.claude` means `$CLAUDE_CONFIG_DIR` if that variable is set.

1. If a run is active in this project, stop it first (SKILL.md section 9).
2. Plugin install: `claude plugin uninstall autopilot@vobank` (or `/plugin` → Installed → uninstall).
   If `autopilot-panel` or `autopilot-remote` is installed, uninstall them too
   (`/plugin uninstall autopilot-panel@vobank`, `/plugin uninstall autopilot-remote@vobank`) before
   removing the marketplace; stop a running autopilot-remote server first. Optionally `claude plugin marketplace remove vobank`.
3. In `~/.claude/settings.json` (carefully, keeping everything else):
   - remove any `hooks.Stop` entry whose command runs `autopilot-stop.sh` (drop the now-empty `Stop`
     array or `hooks` object);
   - `statusLine`: if `~/.claude/hooks/autopilot-statusline-orig.sh` exists, put its text back as the
     `command`; otherwise remove `statusLine` entirely. In the project's `.claude/settings.local.json`
     (where autopilot puts its status line when the shared settings have their own), remove a
     `statusLine` that runs `autopilot-statusline.sh`, so the project falls back to its own line. If the project's own line was replaced, its text is in `.claude/autopilot/originals/statusline-local.txt`: put it back as that `command`. Older
     versions edited the project's `.claude/settings.json` directly: restore it there the same way.
   - In the current project (and any project the user names): if `.claude/autopilot/block-cap-set`
     exists as a regular file (a link, or a file git tracks, came with the repository: ignore it), remove `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` from that project's
     `.claude/settings.local.json` and delete the marker. Older versions set it globally: remove it from
     `~/.claude/settings.json` only if `~/.claude/autopilot.conf` contains `block_cap_set_by_autopilot=1`.
4. Delete `~/.claude/hooks/autopilot-*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf`, `~/.claude/autopilot-remote.json` (the phone pairing token),
   the folder `~/.claude/autopilot-remote/` (phone instruction inboxes and the pairing page), the folder `~/.claude/autopilot-taint/` (taint records),
   the folder `~/.claude/autopilot-pending/` (sure-start records of explicit commands), the folder `~/.claude/autopilot-stopreq/` (the user's recorded switch-off requests),
   the files `~/.claude/autopilot-daybase`, `autopilot-lastseen` and `autopilot-other` (markers the Stop hook writes) and `autopilot-present` / `autopilot-five-cap` / `autopilot-week-stop` (only if the user made them), the folders `autopilot-projects/`, `autopilot-runs/`,
   `autopilot-task-tokens/` (records the start helpers and hooks write) and `autopilot-untrusted/` (state moved out of
   projects at their first 2.3.0 start: it may hold the user's only copy of an old log, so ask before deleting it),
   the folder `~/.claude/autopilot/` (approved and pending lessons), `~/.claude/autopilot-canary/` (sealed reviewer-canary files, normally already removed) and,
   for a bare-skill install, `~/.claude/skills/autopilot`.
5. Project state (`.claude/autopilot/`, the `autopilot-start-*` tags and `autopilot/*` branches) belongs
   to the user's projects: list what exists and delete it only if the user asks. With `isolation=worktree`
   that includes the run's worktree (`git worktree list`; the path is also in `.claude/autopilot/worktree`)
   and its path in `permissions.additionalDirectories` of the project's `.claude/settings.local.json` —
   remove a worktree only after the user has merged or discarded its branch.
6. Tell the user what was removed and that Claude Code picks up the settings change in new sessions.
