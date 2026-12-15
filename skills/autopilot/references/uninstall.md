# Uninstall autopilot completely

`~/.claude` means `$CLAUDE_CONFIG_DIR` if that variable is set.

1. If a run is active in this project, stop it first (SKILL.md section 9).
2. Plugin install: `claude plugin uninstall autopilot@vobank` (or `/plugin` → Installed → uninstall).
   If `autopilot-panel` or `autopilot-remote` is installed, uninstall them too
   (`/plugin uninstall autopilot-panel@vobank`, `/plugin uninstall autopilot-remote@vobank`) before
   removing the marketplace. **Before** removing `autopilot-remote`, stop its server and remove its login autostart
   (the autostart entry points into the plugin's folder, so it is left dangling otherwise):
   `"<plugin folder>/launcher/autopilot-remote" --stop` and `"<plugin folder>/launcher/autopilot-remote" --autostart off`
   (`--autostart status` shows what is registered; the plugin folder is under `~/.claude/plugins/cache/`, in
   `autopilot-remote/<version>/`). If the plugin is already gone, remove exactly what `--autostart on` created, only
   the entry named here:
   - Windows (PowerShell): `Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name VobankAutopilotRemote -ErrorAction SilentlyContinue`
   - macOS: `launchctl unload -w ~/Library/LaunchAgents/com.vobank.autopilot-remote.plist; rm -f ~/Library/LaunchAgents/com.vobank.autopilot-remote.plist`
   - Linux: `systemctl --user disable --now autopilot-remote.service; rm -f ~/.config/systemd/user/autopilot-remote.service ~/.config/autostart/autopilot-remote.desktop; systemctl --user daemon-reload`

   Optionally `claude plugin marketplace remove vobank`.
3. In `~/.claude/settings.json` (carefully, keeping everything else):
   - remove any `hooks.Stop` entry whose command runs `autopilot-stop.sh` (drop the now-empty `Stop`
     array or `hooks` object);
   - `statusLine`: touch it only if its `command` is exactly the one autopilot wrote, `bash "<config dir>/hooks/autopilot-statusline.sh"`
     (it contains `autopilot-statusline.sh`); a `statusLine` with any other command is the user's own: leave it.
     If `~/.claude/hooks/autopilot-statusline-orig.sh` exists, put its text back as the
     `command`; otherwise remove `statusLine` entirely. Copy-paste (run before step 4 deletes the `orig` file; set `CLAUDE_CONFIG_DIR` first if you use one):
     `python3 -c "import json,os,sys;c=os.environ.get('CLAUDE_CONFIG_DIR') or os.path.expanduser('~/.claude');p=os.path.join(c,'settings.json');o=json.load(open(p,encoding='utf-8'));s=o.get('statusLine');ok=isinstance(s,dict) and 'autopilot-statusline.sh' in str(s.get('command'));f=os.path.join(c,'hooks','autopilot-statusline-orig.sh');ok and (s.update(command=open(f,encoding='utf-8').read()) if os.path.isfile(f) else o.pop('statusLine'));ok and json.dump(o,open(p,'w',encoding='utf-8'),indent=2);print('statusLine:','restored/removed' if ok else ('not ours, left alone' if s else 'no statusLine'))"`
     (on Windows use `python` instead of `python3`; this rewrites the file with 2-space indentation). In the project's `.claude/settings.local.json`
     (where autopilot puts its status line when the shared settings have their own), remove a
     `statusLine` that runs `autopilot-statusline.sh`, so the project falls back to its own line. If the project's own line was replaced, its text is in `.claude/autopilot/originals/statusline-local.txt`: put it back as that `command`. Older
     versions edited the project's `.claude/settings.json` directly: restore it there the same way.
   - In the current project (and any project the user names): if `.claude/autopilot/block-cap-set`
     exists as a regular file (a link, or a file git tracks, came with the repository: ignore it), remove `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` from that project's
     `.claude/settings.local.json` and delete the marker. Older versions set it globally: remove it from
     `~/.claude/settings.json` only if `~/.claude/autopilot.conf` contains `block_cap_set_by_autopilot=1`.
4. Delete `~/.claude/hooks/autopilot-*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf`, `~/.claude/autopilot-remote.json` (the phone pairing token),
   the folder `~/.claude/autopilot-remote/` (phone instruction inboxes and the pairing page), the folder `~/.claude/autopilot-taint/` (taint records), the folder `~/.claude/autopilot-agents/` (the agent guard's launch records),
   the folder `~/.claude/autopilot-pending/` (sure-start records of explicit commands), the folder `~/.claude/autopilot-stopreq/` (the user's recorded switch-off requests),
   the folder `~/.claude/autopilot-pace-override/` (the user's recorded "use it all" for one window), the folder
   `~/.claude/autopilot-unlockreq/` (the user's recorded "yes-yes-yes" weekly unlocks),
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
