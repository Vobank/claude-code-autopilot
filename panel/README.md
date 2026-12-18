# Autopilot Panel

[**English**](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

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
- a gear (⚙) next to the status: what autopilot may do in this project without asking you (edit files, tests and
  builds, installs, commits, any other command, which websites, and what happens to anything else), as presets and
  one switch per row, saved to the profile the permissions hook reads (`~/.claude/autopilot-permits-<key>.conf`,
  never through a link), with the number of approvals this run used;
- a **Stop autopilot** button (only in the session that owns the run). It writes a separate file
  `.claude/autopilot/stop` (`stop=1`) and never rewrites the flag; at
  the session's next stop the autopilot Stop hook switches the run off and has it finish the current step,
  commit and summarise. Nothing is cut off mid-edit.
- a notification when the run stops by itself or adds an item under "Waiting for you" (with Remote
  Control connected it reaches your phone).

The panel opens by itself when a session starts in a project where autopilot is on. Open it any time
with `/autopilot-panel`. Labels follow `lang=` in `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; aliases `zh`, `pt`; anything else falls back to `en`).

## Install

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

It needs Claude Code 2.1.330 or newer (function-hook plugins) and works alongside the `autopilot` plugin
or a standalone autopilot install. It makes no network calls.

It writes only: `autopilot.conf` (threshold buttons), `.claude/autopilot/stop` (Stop button),
`~/.claude/autopilot-usage` (limit figures). Details of what it reads and how it writes:
[docs/architecture.md](../docs/architecture.md#9-panel-read-and-write-rules).

## Development

```
claude plugin validate panel
claude plugin test panel
```
