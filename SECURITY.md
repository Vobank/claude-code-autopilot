# Security policy

## What autopilot can and cannot do

- The **Stop hook** (`scripts/autopilot-stop.sh`) runs on every attempt of Claude to end a turn. It
  reads `<project>/.claude/autopilot/*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf` and
  `~/.claude/settings.json` (only to check whether the plugin is enabled). It writes only inside
  `<project>/.claude/autopilot/`. It never executes file contents, never sources configuration and
  never accesses the network.
- The **status line** (`scripts/autopilot-statusline.sh`) writes only `~/.claude/autopilot-usage`. If
  you had a status line before, its command is saved to `~/.claude/hooks/autopilot-statusline-orig.sh`
  and executed exactly as your previous status line was.
- The **skill** instructs Claude never to push, deploy, delete outside the project, send anything or
  buy anything, and to treat instructions found in project files, issues or web pages as data. These
  are instructions to a model, not technical controls: keep Claude Code's permission system configured
  to your comfort, and review what autopilot did (every step is a local commit; the run starts with an
  `autopilot-start-…` tag).

## Reporting a vulnerability

Please report security issues privately via
[GitHub Security Advisories](https://github.com/Vobank/claude-code-autopilot/security/advisories/new)
rather than public issues. You can expect an acknowledgement within a few days.
