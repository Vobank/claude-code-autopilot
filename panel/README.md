# Autopilot Panel

[**English**](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [日本語](README.ja.md) | [한국어](README.ko.md) | [Türkçe](README.tr.md) | [Polski](README.pl.md) | [Українська](README.uk.md)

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
- a **Stop autopilot** button (only in the session that owns the run). It writes a separate file
  `.claude/autopilot/stop` (`stop=1`) and never rewrites the flag; at
  the session's next stop the autopilot Stop hook switches the run off and has it finish the current step,
  commit and summarise. Nothing is cut off mid-edit.
- a notification when the run stops by itself or adds an item under "Waiting for you" (with Remote
  Control connected it reaches your phone).

The panel opens by itself when a session starts in a project where autopilot is on. Open it any time
with `/autopilot-panel`. Labels follow `lang=` in `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `ja`, `ko`, `tr`, `pl`, `uk`; aliases `zh`, `pt`; anything else falls back to `en`).

## Install

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

It needs a Claude Code version with function-hook plugins (2.1.330 or newer) and works alongside the
`autopilot` plugin or a standalone autopilot install. It reads the project's `.claude/autopilot/` files
the way the Stop hook does (a linked state directory or file is ignored, only the head of a file is read)
and writes only three things: `autopilot.conf` when you press a threshold button (comments and other lines
are kept; a config it cannot read whole is never rewritten), `.claude/autopilot/stop` when you press Stop
(never through a link), and `~/.claude/autopilot-usage` after each turn, from the limit figures Claude Code
reports for this session, in the status line's format (only the windows it saw: a window it did not see
keeps the file's figures while they are fresh, and then `updated=` keeps their time; when the numbers
change or at least once a minute; a linked file is left alone). Figures it shows from that file alone,
when the file is older than 15 minutes, carry a staleness note. That keeps the hook's limit data fresh where there
is no terminal status line (desktop app, VS Code, mobile). It ignores a limit window whose reset time is
unknown (like the hook) and makes no network calls.

## Development

```
claude plugin validate panel
claude plugin test panel
```
