# Moving from the bare skill (v1) to the plugin

[Русская версия](migrate-to-plugin.ru.md)

You have the old install if autopilot came as a skill (`autopilot.zip` uploaded to claude.ai, or unzipped into
`~/.claude/skills/autopilot`) and its hooks live in `~/.claude/hooks/autopilot-*.sh`. The plugin does the same job with
scripts it keeps up to date itself. Moving takes about five minutes. `~/.claude` means `$CLAUDE_CONFIG_DIR` if you set it.

1. **Finish or stop the current run.** Say "turn off autopilot" in the session that runs it (or wait until it stops).
   Your projects' logs stay: `.claude/autopilot/log.md` has the same format (the next start moves it to `.autopilot/log.md`), and "enable autopilot" in the plugin
   continues from it.
2. **Back up your settings:** copy `~/.claude/settings.json` to `~/.claude/settings.json.bak-v1`.
3. **Install the plugin** (in Claude Code):
   ```
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot@vobank
   ```
4. **Remove the old hooks** from `~/.claude/settings.json`: every hook entry whose command runs
   `hooks/autopilot-stop.sh`, or any other `hooks/autopilot-*.sh` you added yourself (leave everything else as it is;
   the status line `autopilot-statusline.sh` may stay — the plugin's start replaces it). Two Stop hooks would hold
   every session twice. Keep `~/.claude/hooks/autopilot-*.sh` for now if you want an easy way back.
5. **Turn the old skill off.** claude.ai: Settings → Capabilities → Skills → `autopilot` off. On this computer: move
   `~/.claude/skills/autopilot` out of `~/.claude/skills`. Otherwise "enable autopilot" may start the old skill, which
   can write the old hook back.
6. **Limits.** If you changed the limit numbers inside the old hook, put them into `~/.claude/autopilot.conf` instead
   (keys such as `weekly_limit=`, `daily_budget=`, `five_hour_action=pause`, `schedule=`; see
   [Configuration](guide.md#configuration)). The usage file `~/.claude/autopilot-usage` and the day markers are reused.
7. **Shared state folders.** Some v1 setups linked a parent folder's `.claude/autopilot` to one project's state (a
   symbolic link, or a junction on Windows). The plugin never works through a link, because a repository could plant
   one, and refuses to start there. Open Claude Code in the project folder itself, or remove only the link
   (Windows `cmd`: `rmdir "<folder>\.claude\autopilot"`; macOS/Linux: `rm <folder>/.claude/autopilot`); the files it
   pointed to are not touched.
8. **Restart Claude Code and check:** run `/autopilot:doctor --family`. It reports old v1 hooks still registered next to
   the plugin, a missing status line or limit data, and how to fix each.

**Going back:** `/plugin uninstall autopilot@vobank`, restore `~/.claude/settings.json.bak-v1`, turn the skill on again.
