---
name: doctor
description: Check the autopilot installation - Stop hook registered once, status line and limit data, block cap, git and rollback tag, foreign state, autopilot.conf errors, orphaned flag - with a fix for each problem. Changes nothing.
disable-model-invocation: true
---

# Autopilot doctor

Answer in the user's language. This command is **read-only**: it changes no file, setting or git state —
not even to apply a fix it suggests.

1. Run the check from the project root (the directory Claude Code was started in):
   `CLAUDE_PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT}" bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-doctor.sh" "${CLAUDE_PROJECT_DIR:-$PWD}"`
   It checks: bash; the Stop hook registered exactly once (the plugin and any `hooks.Stop` entry running
   `autopilot-stop.sh` in the user, project and project-local settings — a leftover standalone entry next to
   the plugin is a duplicate); the status line and the limit data it writes
   (`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot-usage`, fresh = under 15 minutes);
   `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` for this project; git, the branch and the rollback tag of an existing run;
   foreign (linked or git-tracked) state in `.claude/autopilot/`, which autopilot refuses to start from;
   `autopilot.conf` errors; a flag left by a session that is gone; for a run that started in its own worktree
   (`.claude/autopilot/run` says `mode=worktree`), that its recorded worktree (`.claude/autopilot/worktree`,
   `base=` = the run's tag) still exists with its branch checked out, is missing (the worktree helper restores
   it), or that the run is finished (the next start archives its record); a FAIL when a run that is on in
   worktree mode has no record of its own; a warning when isolation was switched off in `autopilot.conf`
   while such a run is on (the run keeps its worktree; the setting applies from the next run). It never
   prints the flag's nonce.
   With `--family` in the arguments (`/autopilot:doctor --family`), add the flag to the command
   (`... autopilot-doctor.sh --family "${CLAUDE_PROJECT_DIR:-$PWD}"`): an extra read-only section checks old v1
   `autopilot-*.sh` hooks registered in settings next to the plugin (double hooks), Python 3.9+, Chrome or Edge for fresh-web, the Windows Sandbox feature for arms (the query may need
   admin; it is never enabled here), whether fresh-web and arms are configured (not verified connected), and what the family profile
   `vobank.conf` sets for them (a file that does not parse, secret-looking keys and keys that can weaken safety are warned about). These are warnings only, each
   with a one-line fix.
2. Report briefly: every `FAIL` with its fix, then the warnings in one line each, then the verdict — exit
   code 0 means no problems. Translate the fixes; keep paths and commands exactly as printed.
3. Do not apply fixes yourself in this command. Most of them are applied by the next "enable autopilot"
   (start step 5 registers the hook, wires the status line and sets the block cap); say so where it fits.
   If the user then asks you to fix something, do it as a normal task.
