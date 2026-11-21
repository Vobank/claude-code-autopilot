# Autopilot Panel

A live panel for the [autopilot](../README.md) plugin, drawn by Claude Code next to the chat: in the
terminal, the desktop app, VS Code and the Claude mobile app (through Remote Control).

It shows:

- whether autopilot is on in this project, which session owns the run, and the time left to its deadline;
- the goal, what the run is working on now, the last finished step and readiness, read from
  `.claude/autopilot/log.md`;
- the 5-hour and weekly subscription limits as bars, with the threshold where autopilot stops and the
  time to the reset;
- buttons to change the thresholds (`five_hour_limit`, `weekly_limit`, `idle_limit`), saved straight
  to `~/.claude/autopilot.conf` (comments and other lines are kept);
- a **Stop autopilot** button, which asks the running session to stop cleanly (summary, final commit).

The panel opens by itself when a session starts in a project where autopilot is on. Open it any time
with `/autopilot-panel`. Labels follow `lang=` in `autopilot.conf` (`en` or `ru`).

## Install

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

It needs a Claude Code version with function-hook plugins (2.1.330 or newer) and works alongside the
`autopilot` plugin or a standalone autopilot install. It only reads the autopilot state files, never
follows symbolic links, and writes nothing but `autopilot.conf` when you press a threshold button.

## Development

```
claude plugin validate panel
claude plugin test panel
```
