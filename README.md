# Autopilot for Claude Code

[![tests](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Claude Code plugin](https://img.shields.io/badge/Claude%20Code-plugin-d97757)](https://code.claude.com/docs/en/plugins)

**[Русская версия](README.ru.md)**

**Turn Claude Code into a senior engineering team that works until you say "stop".**
Autopilot plans the architecture before writing code, builds in verified vertical slices, runs
your quality gates on every change, calls an independent reviewer to tear the work apart — and
keeps going for hours, without "Done!" after twenty minutes.

```
> enable autopilot
Autopilot is on. To stop: Esc, then "stop". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

## Why

Ask any coding agent to "do everything yourself" and you get one of two results: it stops early and
declares victory, or it keeps going and piles up code nobody designed. Autopilot fixes both.

| Without autopilot | With autopilot |
|---|---|
| "Done!" after 20 minutes, half the work missing | Works until **you** say stop — a Stop hook holds the session |
| Code first, design never | **Architecture first**: ranked quality attributes, components, ADRs with real alternatives |
| "Should work" | Every item has acceptance criteria and a **Definition of Done**; tests, linters and a real run before each commit |
| Grades its own homework | An **independent reviewer** (fresh opus agent) installs it from scratch and tries to break it |
| Polishes trivia | Picks the **most valuable** item each time; small stuff is batched |
| "Almost ready" | Readiness in % against a written bar, hours left as a range, corrected by real pace |
| Burns your subscription | Stops at 70% of the 5-hour limit, asks before eating the weekly one, cheap models for mechanical work |

### Measured, not just claimed

The `architecture-first` eval gives Claude a greenfield task ("build a personal-expenses CLI in Python")
with and without the plugin; an LLM judge reads the resulting `docs/architecture.md`.

| | Architecture doc | Judge: ranked quality attributes, separated I/O, decisions with alternatives | Exact money arithmetic | Score |
|---|---|---|---|---|
| Claude Code + autopilot | ✓ | ✓ (3/3 votes) | ✓ | **1.00** |
| Claude Code alone | ✗ | ✗ | ✓ | 0.25 |

Weighted scores for the current grader set, from one run per arm (Claude Code 2.1.330, Nov 2026). That run also
had an ADR-file grader that both arms failed (raw 0.80 vs 0.20); it was removed because the method lets a
small tool record its decisions inside the architecture doc. An early signal, not a benchmark. Reproduce:
`claude plugin eval . --tag quality --ablation with-without --allow-tools Write Edit`.

## Install

**As a plugin (recommended)** — in Claude Code:

```
/plugin install autopilot --marketplace Vobank/claude-code-autopilot
```

Or in two steps (works on older Claude Code too):

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

From a shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

<details>
<summary>Other ways: bare skill, claude.ai account, a single project</summary>

Pick **one** — two installs give two copies.

- **claude.ai account** (syncs to all your Claude Code installs): download `autopilot.zip` from
  [Releases](https://github.com/Vobank/claude-code-autopilot/releases/latest), then in claude.ai
  open **Customize → Skills → + → Create skill → Upload a skill**. Needs Claude Code v2.1.273+ signed
  in with claude.ai.
- **Bare skill on this computer:** unzip the same `autopilot.zip` into `~/.claude/skills/`, so that
  `~/.claude/skills/autopilot/SKILL.md` exists.

  ```bash
  curl -fsSL https://github.com/Vobank/claude-code-autopilot/releases/latest/download/autopilot.zip -o /tmp/autopilot.zip \
    && mkdir -p ~/.claude/skills && unzip -o /tmp/autopilot.zip -d ~/.claude/skills
  ```

  ```powershell
  Invoke-WebRequest https://github.com/Vobank/claude-code-autopilot/releases/latest/download/autopilot.zip -OutFile "$env:TEMP\autopilot.zip"
  Expand-Archive "$env:TEMP\autopilot.zip" "$HOME\.claude\skills" -Force
  ```
- **For a whole team in one repository:** copy `skills/autopilot/` to `.claude/skills/autopilot/` in
  the repo and commit it.

Without the plugin, autopilot installs its Stop hook into `~/.claude/settings.json` on first run.
</details>

**Requirements:** Claude Code; bash (built into macOS/Linux; on Windows install
[Git for Windows](https://git-scm.com/download/win)); git is optional (rollback point). The
limit rules need a claude.ai Pro/Max login — only then does Claude Code report limit usage.

### First run

On the first start autopilot configures Claude Code (it may ask permission):
- copies its status-line script to `~/.claude/hooks/` and sets `statusLine` in
  `~/.claude/settings.json` — an existing status line is kept and still shown;
- sets `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` to `"500"` (only if you have not set it), because Claude
  Code otherwise ends a turn after 8 consecutive Stop-hook blocks. Autopilot has its own spin
  protection instead. It records `block_cap_set_by_autopilot=1` in `autopilot.conf`, so uninstall
  removes the variable again. The variable takes effect in new sessions: **the very first run may end
  after about 8 rounds** — resume it with `claude --continue`.

If your Claude Code uses a custom config directory, `CLAUDE_CONFIG_DIR` is honoured: read `~/.claude`
in this README as `$CLAUDE_CONFIG_DIR`.

If the session cannot run shell commands, autopilot does not start (it could neither hold the session
nor verify anything) and says so, but still applies the method — discovery, bar, architecture first,
slices, Definition of Done — as far as the available tools allow.

## Use

| Say | What happens |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` · `включи автопилот` | Starts. If a log exists, continues where it left off |
| `autopilot for 3 hours` · `autopilot until 8 am` | Starts with a deadline; the hook switches it off on time |
| Esc → `how much is left?` · `/autopilot:status` | Readiness %, hours left as a range, main remaining blocks, what waits for you, limits. Work continues |
| Esc → `stop` · `/autopilot:stop` | Saves, commits, and summarises: what was done, decisions to review, what waits for you |
| `roll everything back` | Shows what would be lost, then (after you confirm) resets to the `autopilot-start-…` tag. Your own branch is untouched until you merge the `autopilot/…` branch |
| `remove autopilot completely` | Removes the hook, restores your status line, deletes its files |

Phrases **without** the word "autopilot" ("do it yourself", "work on your own") do not start it —
someone else at your keyboard cannot trigger an endless run by accident.

Switch the permission mode with Shift+Tab so autopilot does not sit waiting for approvals.

## What a run looks like

1. **Discover.** Reads the code (search, not full dumps), runs the build and tests, names the user and
   the job, benchmarks 2–3 best-in-class similar projects, detects the quality gates for your stack.
2. **Bar.** Writes 10–30 verifiable criteria of a finished professional product — "every form shows
   a clear error on invalid input", not "good UI".
3. **Architecture**, sized to the project: design notes for a script, `docs/architecture.md` + ADRs
   for an app, an as-is map for an existing codebase. Ranked quality attributes with measurable
   scenarios, components and dependency direction, data, cross-cutting decisions, risks — and at least
   two real options for every hard-to-reverse decision.
4. **Pre-mortem.** "Three months from now senior engineers are tearing this apart — what are they
   saying?" Every answer becomes a plan item.
5. **Walking skeleton**, then **vertical slices.** Each slice gets a micro-design (outcome, acceptance
   criteria incl. a failure case, approach, rejected alternative, risks, verification) and must meet the
   Definition of Done before its commit.
6. **Strict review** whenever the plan runs empty and every few hours. When the reviewer finds only
   nits, autopilot **raises the bar** and keeps going — until two strict reviews in a row find only
   nits and no criterion a real user would notice can be added. Then the product is finished for its
   scope: autopilot switches itself off and says so honestly.

Everything is recorded in `.claude/autopilot/log.md` — goal, bar, gates, plan, estimates, decisions
to review, what waits for you. The log survives context compaction; the next run continues from it. [See an illustrative log](examples/log-example.md).

The full method lives in [`skills/autopilot/references/`](skills/autopilot/references/):
[engineering playbook](skills/autopilot/references/engineering.md) ·
[quality gates](skills/autopilot/references/quality-gates.md) ·
[strict review](skills/autopilot/references/review.md) ·
[templates](skills/autopilot/references/templates.md).

## How it works

A single instruction "don't stop" is not enough: the model eventually decides it is finished. So
autopilot leans on Claude Code's own mechanisms:

| Part | Role |
|---|---|
| Skill `autopilot` | The method: discovery, bar, architecture, slices, gates, review, log, limits, stopping |
| Stop hook | Fires whenever Claude tries to end its turn. While `.claude/autopilot/on` exists it sends Claude back to work — only in the session that owns the flag. Switches autopilot off on deadline, limits or spinning |
| Status line | Claude Code exposes limit usage only to the status line, so the script saves it for the hook and shows `5h: 23% · week: 41% · ▶ autopilot` |
| Agents | `autopilot:architect` (opus) drafts and critiques designs, `autopilot:reviewer` (opus) reviews unanchored, `autopilot:scout` (haiku) does the cheap mechanical work |
| Log | `.claude/autopilot/log.md` — memory between rounds |

```mermaid
flowchart TD
    A["enable autopilot"] --> B{"Start checks"}
    B -- "Fable session / 5h limit ≥ 70% / another session owns the flag" --> X["Does not start, explains why"]
    B -- "weekly limit ≥ 70%" --> Q{"reply yes-yes-yes?"}
    Q -- "no" --> N["Normal mode: one task"]
    Q -- "yes" --> C
    B -- "ok" --> C["Status line, rollback tag, flag bound to this session"]
    C --> D["Discover → bar → architecture → pre-mortem → plan"]
    D --> E["Most valuable slice: micro-design → build → gates → real run → commit → log"]
    E --> F{"Claude tries to end the turn"}
    F --> G{"Stop hook"}
    G -- "flag present, limits fine, progress" --> E
    G -- "plan empty" --> R["Strict review → new plan items / raise the bar"] --> E
    G -- "stop, deadline, limit or spinning" --> H["Summary and stop"]
```

More detail: [docs/architecture.md](docs/architecture.md) and the [decision records](docs/adr/).

## Subscription limits

| Situation | Behaviour |
|---|---|
| 5-hour limit ≥ 70% | Does not start. Crossed during work: finishes or reverts the current change, commits, tells you the reset time |
| Weekly limit ≥ 70% | Asks first; only the exact reply `yes-yes-yes` (`да-да-да`) unlocks it, for one run |
| Sunday, or the weekly reset is < 24 h away | Weekly rule does not apply |
| No limit data (API-key login, first seconds of a session) | Limit rules inactive; autopilot says so at start |

## Configuration

Optional `~/.claude/autopilot.conf` (defaults shown):

```ini
five_hour_limit=70     # %, 0 disables the rule
weekly_limit=70        # %, 0 disables the rule
weekly_free_days=7     # weekdays without the weekly rule, 1 = Mon … 7 = Sun, space-separated; empty = none
idle_limit=6           # stop attempts without progress (log + repository change) before autopilot switches off; 0 disables
stale_minutes=30       # a run whose owner session has been silent this long may be taken over; 0 disables takeover
lang=en                # status-line labels: en or ru
```

## Safety

- **Nothing irreversible.** No push, deploy, deletions outside the project, purchases or messages.
  Such steps land in "Waiting for you" in the log.
- **Rollback and branch.** Only your changes to *tracked* files are committed first
  (`git add -u`, "State before autopilot"); untracked files are never swept in — they are listed
  under "Waiting for you". Then it tags `autopilot-start-…` and works on a new branch
  `autopilot/YYYYMMDD-HHMM`, so your own branch stays untouched until you merge. Every step is its
  own local commit. Autopilot never runs `git init` in your home directory or a filesystem root.
- **No real credentials.** It does not use your real accounts, API keys, paid APIs or production
  systems, and installs nothing globally — local fakes, fixtures and project-local dependencies only.
  For long unattended runs a container or VM is the safest place.
- **Honesty rules.** Weakening tests or gates, ticking boxes without verification and inflating
  readiness are explicitly forbidden.
- **Spin protection.** Six stop attempts in a row without progress switch autopilot off. Progress
  means a log change **and**, in git projects, a repository change (a new commit or different
  working-tree changes) — editing only the log does not count.
- **Scoped.** The hook holds only the session that started autopilot; it reads a few small state files,
  never executes their content and never touches the network. See [SECURITY.md](SECURITY.md).

## Limitations

- Activation is decided by Claude from the skill description: very reliable, but an instruction, not a
  lock. A wrong start is obvious ("Autopilot is on") and stoppable (Esc → stop).
- Limit percentages update with the status line, so a threshold may trigger one step late (72%).
- Some Claude Code versions had bugs that kept limit data from the status line; the limit rules then
  stay inactive.
- One autopilot per project folder at a time (other sessions in the folder are left alone). If the
  owning session dies, another session takes the run over once the owner's transcript has been silent
  for `stale_minutes` (30 by default); an owner whose transcript cannot be found is never taken over.
- Spin detection needs a log change and, in git projects, a repository change: a run that only
  rewrites its log is stopped by design.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Claude stops after about 8 rounds anyway | The block cap (`"500"`) takes effect in new sessions, so the first run can end early: continue with `claude --continue` |
| Status line shows no percentages | Log in with a claude.ai Pro/Max account; API-key sessions get no limit data |
| `bash: not found` on Windows | Install Git for Windows (Git Bash) |
| Hook fires twice | Remove the `autopilot-stop.sh` entry from `~/.claude/settings.json` when using the plugin (autopilot does this itself on start) |

## Uninstall

Say `remove autopilot completely` (the steps live in
[`skills/autopilot/references/uninstall.md`](skills/autopilot/references/uninstall.md)), or manually:
`claude plugin uninstall autopilot@vobank`; remove any `autopilot-stop.sh` entry from `hooks.Stop` in
`~/.claude/settings.json`; restore `statusLine` from `~/.claude/hooks/autopilot-statusline-orig.sh` (or
delete `statusLine` if that file does not exist); remove `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` **only**
if `~/.claude/autopilot.conf` contains `block_cap_set_by_autopilot=1`; delete
`~/.claude/hooks/autopilot-*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf`. Project state
(`.claude/autopilot/`, `autopilot-start-*` tags, `autopilot/*` branches) is left alone unless you ask
for it to be deleted.

## Development

```
skills/autopilot/SKILL.md          the skill
skills/autopilot/references/       playbook, gates, review, templates, standalone setup (scripts embedded)
skills/status, skills/stop         /autopilot:status and /autopilot:stop
agents/                            architect, reviewer, scout
hooks/hooks.json                   registers the Stop hook in plugin installs
scripts/                           hook and status-line sources
tests/run.sh                       test suite (Linux, macOS, Git Bash)
evals/                             behavioural evals for `claude plugin eval`
tools/build.sh, tools/package.sh   embed scripts into the skill; build autopilot.zip
```

```bash
bash tools/build.sh      # after editing scripts/
bash tests/run.sh        # hook, ownership, limits, config, status line, packaging, versions
claude plugin validate . # plugin and marketplace manifests
```

See [CONTRIBUTING.md](CONTRIBUTING.md). Releases: bump the version in `.claude-plugin/plugin.json`,
`SKILL.md`, the script headers and `CHANGELOG.md` (the tests check they agree), then
`git tag vX.Y.Z && git push --tags` — CI tests and publishes `autopilot.zip`.

## License

[MIT](LICENSE)
