# Autopilot for Claude Code

[![tests](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**[Русская версия](README.md)**

A skill for [Claude Code](https://code.claude.com) that keeps Claude working on your project **non-stop until you say "stop"**, pushing it toward a finished, professional-grade product instead of polishing trivia.

You know the drill: you say "just do it all yourself", and 20 minutes later Claude reports "done" while most of the work is still ahead. Autopilot fixes that.

> The skill's instructions are written in Russian. Claude follows them regardless and talks to you in your own language. English trigger phrases work too.

```
> enable autopilot
Autopilot is on. To stop: Esc, then "stop". To see how much is left: Esc and ask.
```

## Features

- **Runs until you say stop.** A Stop hook keeps Claude from ending its turn and sends it back to work.
- **Sets the bar first.** Writes 10–30 checkable criteria describing what a strong professional team would ship, then closes the gap, most valuable item first.
- **Verifies for real:** tests, builds, running the program. Periodically brings in a "strict reviewer" — a separate agent that hasn't seen the work and hunts for problems.
- **Answers "how much is left?"** Readiness as a percentage of the criteria and a time range in hours, calibrated against its actual pace.
- **Protects your plan limits.** Stops when the 5-hour limit reaches 70%. If more than 70% of the weekly limit is used, it asks first, and only the answer `да-да-да` ("yes-yes-yes") unlocks it.
- **Saves tokens.** Opus for the main work, Haiku and Sonnet for subagents doing simpler tasks, never Fable.
- **Safe.** No pushes, no deploys. Tags a rollback point in git before it starts. Turns itself off if it is spinning in place.
- **Explicit activation only.** It needs a command containing the word "autopilot". "Just do it yourself" won't start it, so someone else at your computer can't trigger an endless run by accident.

## How it works

| Part | Role |
|---|---|
| `SKILL.md` | The skill itself: setting the bar, choosing tasks, verifying, keeping the log, when to stop |
| `autopilot-stop.sh` Stop hook | Runs every time Claude tries to end its turn. While `.claude/autopilot/on` exists in the project, it sends Claude back to work. It also turns autopilot off on deadline, limits, or idling |
| `autopilot-statusline.sh` | Claude Code exposes plan-limit percentages only to the status line. This script saves them for the hook and shows `5ч: 23% · неделя: 41%` at the bottom of the screen |
| `.claude/autopilot/log.md` | Memory between rounds: goal, criteria, plan, done items, time estimate. Context gets compacted over hours, the log stays |

## Requirements

- Claude Code with bash (built into macOS/Linux; on Windows use Git Bash from [Git for Windows](https://git-scm.com/download/win)).
- git is optional (used for the rollback point; autopilot creates a local repo if there is none).
- The limit rules need a claude.ai Pro or Max login, since only then does Claude Code expose limit percentages.

## Installation

Pick **one** method. Installing it two ways at once gives you two copies.

**Claude Code on this machine (recommended):**

```bash
mkdir -p ~/.claude/skills/autopilot
curl -fsSL https://raw.githubusercontent.com/Vobank/claude-code-autopilot/main/skills/autopilot/SKILL.md \
  -o ~/.claude/skills/autopilot/SKILL.md
```

**Through your claude.ai account:** download `autopilot.zip` from [Releases](https://github.com/Vobank/claude-code-autopilot/releases/latest), then in claude.ai go to **Customize → Skills → "+" → Create skill → Upload a skill**. Claude Code v2.1.273+ signed in with that account syncs it automatically (check with `/skills`).

**For a team project:** commit `skills/autopilot/SKILL.md` to `.claude/skills/autopilot/SKILL.md` in your repository.

On first activation the skill sets Claude Code up by itself: it writes two scripts to `~/.claude/hooks/` and adds the Stop hook and status line to `~/.claude/settings.json`, leaving your other settings untouched. Your existing status line is preserved and still displayed.

## Usage

| Say | Result |
|---|---|
| `enable autopilot`, `autopilot mode`, `/autopilot` | Starts (or resumes from the log) |
| `autopilot for 3 hours` | Starts with a deadline |
| Esc → `how much is left?` | Readiness %, hours remaining as a range, what's left, whether limits suffice. Then it keeps working |
| Esc → `stop` | Saves work, commits, gives a summary |
| `roll everything back` | After your confirmation, resets to the `autopilot-start-…` tag |
| `remove autopilot completely` | Removes the hook and status line (restoring yours) and its files |

## Configuration

Optional `~/.claude/autopilot.conf` (defaults shown):

```ini
five_hour_limit=70   # %, 0 disables the rule
weekly_limit=70      # %, 0 disables the rule
weekly_free_days=7   # days without the weekly rule: 1 = Mon … 7 = Sun; empty = none
idle_limit=6         # turns without a log update before autopilot shuts off; 0 disables
```

## Limitations

- Whether to activate the skill is decided from its description by Claude Code. That is reliable, but it's an instruction, not a lock. A mistaken activation is obvious ("Autopilot is on") and can be stopped with Esc → "stop".
- Limit percentages update with the status line, so a threshold may trigger one step late (e.g. at 72%).
- Some Claude Code versions had bugs where limit percentages weren't passed to the status line; the limit rules don't work then.
- The hook applies to every Claude Code session in the project folder. Don't open a second session in the same folder while autopilot runs.

## Development

```bash
bash tools/build.sh   # embed scripts/*.sh into SKILL.md
bash tests/run.sh     # test suite (Linux, macOS, Git Bash)
```

Release: bump the version in `SKILL.md`, the script headers and `CHANGELOG.md`, then `git tag vX.Y.Z && git push --tags`. GitHub Actions runs the tests and publishes `autopilot.zip` to Releases.

## License

[MIT](LICENSE)
