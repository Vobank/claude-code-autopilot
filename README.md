# Autopilot for Claude Code

[![tests](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Claude Code plugin](https://img.shields.io/badge/Claude%20Code-plugin-d97757)](https://code.claude.com/docs/en/plugins)

[**English**](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Website:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/en/index.html) — all Vobank plugins for Claude Code in one place

**Make Claude Code keep working on your project until you switch it off.**
Autopilot plans the architecture before writing code, builds in verified vertical slices, runs
your quality gates on every change, calls an independent reviewer to tear the work apart — and
keeps going for hours, without "Done!" after twenty minutes.

[How it was built](docs/how-it-was-built.md): who did what, and what went wrong.

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="The autopilot phone app during a demo run: readiness climbs from 30% to 100% while the current step and the last finished item change" width="300"></p>
<p align="center"><sub>Follow the run from your phone; the <a href="remote/README.md">phone app</a> also sends instructions and stops it (staged demo project).</sub></p>

## What it does

- **Works until you stop it.** A Stop hook sends Claude back to work. The run ends on your word, at a deadline, at a usage limit, or when two independent reviews in a row find only nits. If its session dies (a crash, a restart), the status line says so and how to resume it.
- **Plans before it builds.** Architecture and a written bar of checkable criteria first, then verified vertical slices.
- **Proves its work.** Your quality gates on every change, an independent reviewer, and a receipt of what was actually run.
- **Keeps your code safe.** Its own branch with a rollback tag, local commits only, never a push, unless you opt in with `deliver=pr`: then it pushes only that branch and opens a draft pull request for you to review. A signing key that asks for a passphrase or a touch does not stall it: with `sign=auto` (the default) the run's commits are then made unsigned, your git config untouched, and it tells you how to sign them when you merge. Every start first checks that its safety guards work.
- **Asks once, then works.** At the first start it asks what it may do without asking you (edit files, run tests, install, commit, which websites); from then on those permission prompts are approved for it and logged, the hard limits never. Change it with `/autopilot:permissions` or the gear in the panel.
- **Respects your limits.** Stops at the 5-hour and weekly thresholds you set (70% by default; the weekly one is off on Sundays by default and in the last 24 hours before the weekly reset), or at a figure you name for one run; it also paces its usage so that a window is not used up long before it resets (saying "use it all" lifts that for the current window).

## Install

In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Then restart Claude Code and run `/autopilot:try`: a two-minute check that everything works. A guided installer is also
available ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [details](install/README.md)).

After your first `enable autopilot`, run `/autopilot:doctor`: it checks that the limit data and the Stop hook are set up and names a fix for each problem. A warning that there is no limit data yet is normal until the status line has run once.

**Requirements:** Claude Code with plugin support, bash (on Windows: [Git for Windows](https://git-scm.com/download/win)),
git for the rollback point, Python 3 (the start uses it to register the status line that records your limits and to set the block cap; without it the limits are not enforced), and a claude.ai Pro or Max login for the limit rules. Windows, Linux and macOS. The main
session runs on Opus (Sonnet and Haiku work, less well); it does not start on Fable or Mythos — switch with `/model opus`.

**Upgrading from 2.2.x:** the first start in a project you ran before is refused once. Autopilot sets the old state aside
and prints one command that puts it back.

## Use

| Say | What happens |
|---|---|
| `enable autopilot` | Starts, or continues from its log |
| `enable autopilot for 3 hours` | Starts with a deadline |
| `enable autopilot until 14% of the weekly limit` | Stops when the weekly limit reaches 14% (say it right after the command) |
| Esc, then `how much is left?` | Readiness, time left, what waits for you |
| `turn off autopilot` · `/autopilot:stop` | Commits, writes a report and a summary. A bare `stop` only pauses |
| `/autopilot:task <goal>` | One job in a sandboxed parallel world, then a report ([task mode](docs/task-mode.md)) |
| `/autopilot:doctor` | Checks the installation and names a fix for each problem |

Follow a run from your phone with the [phone app](remote/README.md), or next to the chat with the [panel](panel/README.md).

Allow routine commands or switch the permission mode (Shift+Tab), or autopilot waits for your approvals. Long runs
use a lot of tokens: the limit rules exist for that. To remove it: [Uninstall](docs/guide.md#uninstall).

## Good Shark: honest pull requests

Autopilot also ships **Good Shark**, a skill that earns you merged pull requests the honest way. Ask for it in any
language ("earn me some PRs"). It finds small, active open-source projects that need help, fixes real issues with
tests, and ends each PR with "Claude helped write the code." It skips projects that ban AI-assisted contributions,
never signs a CLA for you, and sends at most 2 new PRs a day and one open PR per project.

**By default it shows you every PR before sending it** (repo, link, what and why) and sends only after your yes. Say
"send without asking" to switch that off, and "ask me first" to switch it back. Also available on its own:
[Vobank/good-shark](https://github.com/Vobank/good-shark).

## FAQ

**What does it do when a test keeps failing?**
It tries a different approach and reverts whatever did not help. After 3 failed attempts it records the item under "Stuck" with the reason and moves on to other work. It never weakens or deletes a test or a quality gate to get green. Stuck items appear in the log and in the final report. If it makes no progress for several stops in a row (`idle_limit`, default 3), the Stop hook switches autopilot off.

## Documentation

- [Guide](docs/guide.md): configuration, limits, lessons, safety, troubleshooting, uninstall, development
- [How it works](docs/how-it-works.md) · [Architecture](docs/architecture.md) · [Task mode](docs/task-mode.md)
- [Security](SECURITY.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md)

## Related projects

- [claude-code-hooks](https://github.com/Vobank/claude-code-hooks): tiny single-file hooks to copy into `settings.json`, among them a
  guard for destructive commands and the same kind of Stop hook that keeps Claude working until every box in `TODO.md` is ticked.

## License

[MIT](LICENSE)
