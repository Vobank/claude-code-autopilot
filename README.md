# Autopilot for Claude Code

[![tests](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml/badge.svg)](https://github.com/Vobank/claude-code-autopilot/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Claude Code plugin](https://img.shields.io/badge/Claude%20Code-plugin-d97757)](https://code.claude.com/docs/en/plugins)

[**English**](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Website:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/en/index.html) — all Vobank plugins for Claude Code in one place

**Turn Claude Code into a senior engineering team that works until you switch it off.**
Autopilot plans the architecture before writing code, builds in verified vertical slices, runs
your quality gates on every change, calls an independent reviewer to tear the work apart — and
keeps going for hours, without "Done!" after twenty minutes.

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

> Two terms used below. **Bar** = the definition of finished: a written list of checkable criteria for
> your project. **Stop hook** = a Claude Code hook that runs when Claude tries to end its turn; autopilot
> uses it to send Claude back to work.

## Before you run it

- **Git safety.** Autopilot creates and switches to a new branch `autopilot/YYYYMMDD-HHMM`, commits your
  uncommitted changes to *tracked* files there as "State before autopilot", and tags the start
  `autopilot-start-YYYYMMDD-HHMM`; your own branch stays untouched. Everything after that is local
  commits only — it never pushes. Say `roll everything back` to return to the tag. With no repository it
  runs `git init` locally (never in your home directory or a filesystem root), creates a `.gitignore` if
  there is none and commits the project's files as the starting point (secrets stay untracked); without
  git there is no rollback point. `.claude/autopilot/` (its state) is added to `.git/info/exclude`.
- **Settings it edits.** `~/.claude/settings.json`: sets `statusLine` (an existing one is saved and still
  shown); its status-line script is copied to `~/.claude/hooks/`. The project's
  `.claude/settings.local.json`: sets `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` to `"1000"` (this project only),
  and `statusLine` too when the project's shared settings define their own. Claude Code may ask your
  permission. If `~/.claude/settings.json` still registers an old `autopilot-stop.sh` Stop hook (a v1 install), that entry is
  removed, so one Stop hook runs, not two; `.claude/settings.local.json` is added to `.git/info/exclude` unless git
  already ignores it. A project's shared `.claude/settings.json` is never edited. Full list and uninstall:
  [Uninstall](#uninstall).
- **Hooks on every call.** The plugin registers hooks that run on every tool call and on every prompt (the task
  gate, the task-confirm hook, the taint guard and the flag guard on Bash/PowerShell, next to the Stop hook and the
  sure-start prompt hook that recognises your explicit autopilot command). They are cheap and local: with no task and
  `taint=off` each one only checks a file and exits, and nothing is sent anywhere. Typing `/autopilot:task ...` or
  "autopilot, task: ..." writes a one-shot start token in your config folder (`autopilot-task-tokens/<session id>`,
  naming that project; the project's `.claude/autopilot` folder is created for it) even when no task starts (it
  expires after 10 minutes).
- **First run.** The block-cap setting only applies to new sessions, so the very first run may stop after
  about 8 rounds: type `claude --continue` and it carries on.

## Install

**Guided installer** (checks your system, lets you pick plugins, dry-run available; [details](install/README.md)).
Download it, read it, then run it:

```bash
curl -fsSLO https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.sh
# read install.sh, then:
bash install.sh
```

```powershell
Invoke-WebRequest https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.ps1 -OutFile install.ps1
# read install.ps1, then:
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

(To skip the reading step, join the two lines of either block with `&&` / `;`: the script then runs straight after the download.)

It only runs the `claude plugin ...` commands below, needs no admin rights and downloads nothing itself.
`--dry-run` prints the commands without running them, `--yes --plugins autopilot,fresh-web` skips the questions.

**Or by hand.** In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

From a shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

### Try it

**After installing, restart Claude Code and run `/autopilot:try`.** Within 120 seconds at most (the command's overall limit) it turns "configured" into "works": one card with a green ✓ / red ✗ / grey – per plugin and, for each red one, the exact fix. It runs the Stop hook and the status line in a temporary home, and for what you installed: fresh-web answers one small real search (the only network use), arms reports its sandbox, Docker and world state (read-only: it never starts the world or touches the mouse, keyboard or screen), the panel and the phone server are checked as files. Exit code 0 when everything installed works (`--json` for scripts; `--host-screenshot` adds one screenshot of the real desktop for arms, only if you ask).

Then open any project in Claude Code and type:

```
enable autopilot for 1 hour
```

You will see "Autopilot is on. To pause: Esc, then "stop"; to switch off: "turn off autopilot"", then the run's steps as in the example above
(discover, the bar, architecture, slices, review), and a status line such as `● autopilot: on · 5h: 23% · week: 41%` (if you already had a status line, yours is shown in place of the percentages). It
stops by itself after an hour; to end it sooner send `turn off autopilot` as a message of its own (a bare `stop` only pauses the answer; your next message resumes).

**Requirements:** Claude Code with plugin support (the optional panel needs 2.1.330 or newer, so that
version covers everything here); bash (built into Linux; on Windows install
[Git for Windows](https://git-scm.com/download/win)); git is optional (rollback point). **macOS** works with its
own `/bin/bash` 3.2 since 2.2.0 (release 2.1.0 failed 11 checks there, the taint guard among them:
[#2](https://github.com/Vobank/claude-code-autopilot/issues/2)); Windows, Linux and macOS pass the whole suite on every push. The limit rules
need a claude.ai Pro/Max login — only then does Claude Code report limit usage. If your Claude Code uses a
custom config directory, `CLAUDE_CONFIG_DIR` is honoured: read `~/.claude` in this README as
`$CLAUDE_CONFIG_DIR`.

**Optional live panel:** `/plugin install autopilot-panel@vobank` adds a pane next to the chat with the
current step, readiness, limit bars, the deadline, threshold buttons and a stop button, also in the
Claude mobile app through Remote Control. See [panel/README.md](panel/README.md).

**Optional phone app:** `/plugin install autopilot-remote@vobank` adds a small local server and an app (Android APK or
any phone browser) to watch the run and send it instructions or a stop from your phone. See
[remote/README.md](remote/README.md).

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

**Also by Vobank:** [fresh-web](https://github.com/Vobank/fresh-web) (keyless, current web search and
page reading) and [claude-arms](https://github.com/Vobank/claude-arms) (screenshots, mouse and keyboard
on Windows, in a sandbox). All three install from the same `vobank` marketplace. Optional for the phone app:
[vobank-wake](https://github.com/Vobank/vobank-wake) (`wake`, turn the PC on from anywhere).

## Why

Ask any coding agent to "do everything yourself" and you get one of two results: it stops early and
declares victory, or it keeps going and piles up code nobody designed. Autopilot fixes both.

| Without autopilot | With autopilot |
|---|---|
| "Done!" after 20 minutes, half the work missing | Works until **you** switch it off — the Stop hook holds the session |
| Code first, design never | **Architecture first**: ranked quality attributes, components, ADRs with real alternatives |
| "Should work" | Every item has acceptance criteria and a **Definition of Done**; tests, linters and a real run before each commit |
| Grades its own homework | An **independent reviewer** (a fresh agent; opus for the round that decides convergence of a medium or large project, sonnet in a small one) installs it from scratch and tries to break it |
| Polishes trivia | Picks the **most valuable** item each time; small stuff is batched |
| "Almost ready" | Readiness in % against the written bar, hours left as a range, corrected by real pace |
| Burns your subscription | Stops at 70% of the 5-hour limit, asks before eating the weekly one, cheap models for mechanical work |

Early eval result: with the plugin 0.80 vs 0.20 without on an architecture-first task (n=1 per
configuration, an early signal, not a benchmark) — details and how to reproduce:
[docs/evaluation.md](docs/evaluation.md). How the pieces fit together (skill, Stop hook, status line,
agents, log): [docs/how-it-works.md](docs/how-it-works.md).

## Use

| Say | What happens |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Starts. If a log exists, continues where it left off |
| `autopilot for 3 hours` · `autopilot until 8 am` | Starts with a deadline; the hook switches it off on time |
| Esc → `how much is left?` · `/autopilot:status` | Readiness %, hours left as a range, main remaining blocks, what waits for you, limits. Work continues |
| `turn off autopilot` (the whole message) · `/autopilot:stop` (a bare `stop`, `wait`, `pause`, `enough` or `halt` only pauses: autopilot stays on, the next message resumes; only the session running autopilot pauses or resumes it) | Saves, commits, and summarises: what was done, decisions to review, what waits for you. Also writes a review packet, `.claude/autopilot/report.md`: goal, readiness, commits since the start tag with diff totals, tests, decisions, limits, wall time and a ready-to-paste PR description. Only you can stop a run: if the model decides on its own that it is done and writes the stop file, that does not count and the work goes on, with one checked exception: `converged`, accepted only after a recorded nits-only strict review of this run (Convergence). |
| `/autopilot:lessons` | Lists the lessons waiting for your approval and prints the command you run yourself to approve or reject them. Changes nothing |
| `/autopilot:try` | The first-run proof card: runs the hook and status line in a temporary home, and a real read-only check of fresh-web (one search), arms (its doctor), the panel and the phone server, if installed: ✓ works / ✗ broken with the exact fix / – not installed, with the total time. `--json` for machines. Changes nothing |
| `/autopilot:doctor` | Checks the installation (hook registered once, status line and limit data, block cap, git and rollback tag, foreign state, `autopilot.conf` errors, a flag left by a dead session) and shows a fix for each problem. Changes nothing. `/autopilot:doctor --family` adds a read-only look at the rest of the Vobank family: old v1 hooks registered next to the plugin (double hooks), Python 3.9+, Chrome/Edge for fresh-web, the Windows Sandbox feature for arms, whether fresh-web and arms are configured, not verified connected, whether the optional `wake` plugin (turns the PC on from anywhere) is installed and its check-in mode set up, and what the family profile `~/.claude/vobank.conf` sets for them (`[fresh-web]`, `[arms]`, and the `[autopilot]` keys it sets where `autopilot.conf` does not; a commented template: [docs/vobank.conf.example](docs/vobank.conf.example)) (warnings only, each with a one-line fix) |
| `roll everything back` | Shows what would be lost, then (after you confirm) resets to the `autopilot-start-…` tag — only on the run's own `autopilot/…` branch, never on yours. Your own branch is untouched until you merge the `autopilot/…` branch. With `isolation=worktree` nothing is reset: your checkout was never changed, so rolling back means discarding the run (`git worktree remove`, `git branch -D`) — or, once you like it, merging it and removing the worktree |
| `remove autopilot completely` | Removes the hook, restores your status line, deletes its files |

Phrases **without** the word "autopilot" ("do it yourself", "work on your own") do not start it —
someone else at your keyboard cannot trigger an endless run by accident.

Switch the permission mode with Shift+Tab so autopilot does not sit waiting for approvals.

**Oscillation detector.** Now and then (every 5th stop that made progress, on a HEAD not analysed yet) the hook
runs `scripts/autopilot-churn.sh`, which scans the run's commits since its start tag for code that
keeps flipping: the same lines or region rewritten back and forth in 3+ different commits. If it finds some, the next
reason carries one line of advice (up to 2 spots) — "the same code keeps flipping (file:lines) — stop patching: write adversarial tests
first, replace general rules with explicit lists, or redesign". A single big refactor or plain appends never count. You
can run it by hand: `bash scripts/autopilot-churn.sh [--repo DIR] [--tag TAG] [--min 3] [--top 3]` (the hook uses `--top 2`); it is read-only,
bounded and always exits 0.

**From your phone.** The main way is the [autopilot-remote](remote/README.md) plugin: install it with
`/plugin install autopilot-remote@vobank`, say "start the autopilot phone app", scan the QR code on the pairing
page that opens on the computer with the Android app (APK from Releases) or the phone browser (installable as a PWA).
You see the step, readiness, deadline and limits, and can send an instruction (the Stop hook hands it to Claude at the
next step; open Claude Code in the project folder itself, but a session opened in a folder above it still gets them) or stop the run. To talk to a session that is not on autopilot, connect it to the Claude app with Remote Control
(`/remote-control` in the session, or start it with `claude --remote-control`). The [autopilot-panel](panel/README.md)
plugin draws its panel there too, and you get a notification when autopilot stops or needs you.

## Tasks: let autopilot do a job for you

Project mode works on a codebase until you switch it off. **Task mode** does one job for you and **finishes** with a report.
It uses the same Stop hook, plus [claude-arms](https://github.com/Vobank/claude-arms) (screen, mouse and keyboard in a
parallel world) and [fresh-web](https://github.com/Vobank/fresh-web) (reading the web).

**Requirements, up front:** task mode needs claude-arms with its **Windows Sandbox** world (Windows Pro or Enterprise,
with the Windows Sandbox feature on; `ARMS_WORLD_URL` unset). The task gate accepts only a sandbox world that this task
launched itself; any other kind of world (a VM, another PC or a container reached through `ARMS_WORLD_URL`) is refused,
and then the task waits and tells you so. Without arms and Windows Sandbox there is nothing a task can act in.

Start it with `/autopilot:task <goal>`, or say "autopilot, task: <goal>" (only an explicit
command starts it). Defaults: 30 minutes, 200 arms actions, 10 % of the 5-hour limit window; change them per task with
`--time 45m`, `--steps-max 100`, `--budget 5%`.

Examples:

- `/autopilot:task explore this app and tell me what is confusing` (open it in the world, walk through the main screens, report the confusing spots with screenshots)
- `/autopilot:task fill this form with these values in the test site: name Ann, city Oslo, plan Basic` (in a browser inside the world, on a test site)
- `/autopilot:task check these 5 links and report which are broken: <five URLs>` (it reads each page and lists the broken ones with the reason)

**What is promised (P1).** During a task Claude acts **only in a fresh parallel world that has none of your accounts
or logins**, and actions on your real computer are impossible. The task gate enforces this for the task's session while
the task runs:

- **Tools (default deny):** the gate sees every tool call of the task's session. Allowed: the arms tools, fresh-web
  (reading the web; known tool names only), the todo list, ToolSearch, AskUserQuestion (it only asks you in the chat),
  Skill only for the task skill itself (other skills can run commands when they load), plus the reading, file and shell
  rules below. Everything else is refused: every other MCP tool (claude.ai
  connectors such as Gmail, Slack or Docs, your own browser, computer-use, any other server), WebFetch, WebSearch,
  subagents (Agent), Monitor, SendMessage, PushNotification, NotebookEdit, Artifact, the worktree, plan-mode and
  scheduling tools, and any tool not on the list.
- **Reading:** Read and Glob only inside the project folder, never secret files (`.env*`, keys, `id_*`, `.netrc`,
  `credentials*`, `*.tfstate`, `.mcp.json`, `.claude/*.json`, `*.db`, `*.sqlite`, ...) or credential folders (`.ssh`,
  `.aws`, `.gnupg`, `.config`, `.git`, ...), no links, no network paths (`//host`, `\\host`, `file:`; refused before any
  file access); Grep one such file. Whatever a task can read may leave through the web or the world; a task can read only the project
  folder minus secret files.
- **Files:** Write/Edit only `.claude/autopilot/task.md` and `.claude/autopilot/task-report.md`.
- **Shell: off.** Bash runs only the two task helpers (start, report) in the exact form the skill writes; any other
  command and all PowerShell are refused.
- **arms:** only its known tools; `set_target` to anything but `world`, `on_host`, a host-pointing environment and
  `world_start` with any arguments (`project` or others) are refused; acting is refused until a `world_start` result in
  this task shows a running Windows Sandbox world **this task launched**, and again after any result shows the host or
  after `world_stop`; acting goes only through the arms server that started the world. A world that was already open
  (kept from an earlier task, perhaps with your sign-ins, or opened by hand or by another session) does not count: each
  task starts with `world_stop`, then `world_start`. A remote world (`ARMS_WORLD_URL`: a VM, another PC or a Linux
  container, where `world_stop` only disconnects and the machine keeps its sign-ins) and a world with a project folder
  mapped (`ARMS_WORLD_PROJECT`) are refused in task mode. Clicks and drags by coordinates are refused, and
  `click_element` must name its element exactly (`id` or `index` with `expected_name`, which arms checks); recipes are
  off.
- **Budgets:** time, actions and the limit share are fixed when the task starts (`task.md` can only lower them); the
  gate refuses acting once the time or the actions are spent. A task starts or restarts only after **your own**
  message `/autopilot:task <goal>` (the prompt hook writes a one-shot start token in the project folder, which the start
  helper needs), never because of text on a screen or page. The token also records what you typed (strict mode from
  your words or `--strict`, and `--time`, `--steps-max`, `--budget`, else the defaults): the task gets at most that.

On top of that sits a best-effort tripwire, not a lock: a `click_element` on an element whose *name* holds an outward
or irreversible verb (send, submit, reply, share, buy, pay, delete, post, confirm, sign up, install and more, also in
German, French, Spanish, Portuguese, Italian, Polish, Russian and Ukrainian) is paused. With `--strict`, or when the goal text hands over sign-in
details (password, passwd, passphrase, login/logon, token, credential, secret (anywhere in a word); the whole words log in, sign in, signin, pass, pwd, pin, api key, apikey, 2fa, mfa, otp, totp, one-time code, auth code, "code" next to a 4+ digit number; and the same words in Russian), it runs in **strict mode**: every `click_element`, all typing and every key except navigation (arrows, Home/End,
PageUp/PageDown, Esc, Tab) is paused. Outside strict mode keys and typed text are **not** checked: typing a search and
pressing Enter is ordinary. A pause stops the step, shows what it was (the element name or the keys; typed text only by
length) and a code; only **your own message** `confirm <code>` lets that one step through (once, 10 minutes, the
identical input). The confirmation is written by a UserPromptSubmit hook from a message in the task's own session; a
prompt that carries a `source` (a scheduler fire) never counts. A pause does not end the task: it waits
(`status=waiting`), the flag and the gate stay. Every arms action is counted and logged in
`.claude/autopilot/task-actions.log` (typed text is not logged). The taint guard is unchanged. Honest limit: these
checks stop accidents and injected steps of a cooperating model, not a determined adversary; the world, which holds
none of your identity, is the boundary. Task mode needs the plugin install (a standalone hook switches a task off with a
note).

A task also honours the usual limits of the Stop hook: the 5-hour and weekly thresholds, `daily_budget` and the thresholds
of the `schedule=` rule that is active. `/autopilot:status` and `/autopilot:stop` handle a task too: status shows it,
stop ends it and builds the report. A task that is paused or waiting for you counts as alive (it is not treated as
finished or abandoned until you answer or 12 hours pass).

The task ends by itself when its checklist (`.claude/autopilot/task.md`) is done, the time, action, limit or the usual
5-hour/weekly budget is spent, nothing changes for several stops, or you switch it off. The hook then writes a report skeleton
`.claude/autopilot/task-report.md` from its own records (end state, times, action counts), Claude fills in the narrative
(result, what was done, findings with screenshot paths, what it could not do, next steps), and the task finishes only when no
`TODO` is left. `scripts/autopilot-task-report.sh` builds the skeleton. Claude closes the world with `world_stop` (always
allowed) unless you asked to keep it for questions; if the gate allowed a `world_start` after the last `world_stop`,
the hook reminds it once. A kept world is never reused by the next task.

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
   scope (a small project: one nits-only review after a finish pass): autopilot switches itself off and says so
   honestly. The Stop hook enforces the last step: it accepts the run's `converged` request only when the last strict
   review recorded in this run is exactly `nits only` at HEAD, a commit of this run; the two-in-a-row and canary rules
   are the skill's. The hook checks the model's own record, so it stops an accidental early exit, not a dishonest one.

Everything is recorded in `.claude/autopilot/log.md` — goal, bar, gates, plan, estimates, decisions
to review, what waits for you. The log survives context compaction; the next run continues from it. [See an illustrative log](examples/log-example.md).

**Flight recorder and replay.** At every stop of a run the Stop hook appends one JSON line to
`.claude/autopilot/flight.jsonl` (time, round, progress, HEAD, readiness and current plan item from the log, limit
use; builtins only, rotated at 4000 lines, `flight_recorder=0` switches it off). `python tools/replay.py <project>`
turns it and the git history into one offline `replay.html`: the run played back in 90 seconds on a scrubbable
timeline, the readiness curve, commits per slice with diff stats, the limit burn; light and dark. The page leaves out
absolute paths, your user name, e-mail addresses and commit authors unless you pass `--include-paths`; commit
subjects, relative file names and the project folder name stay, so read the page before you share it.

**Where `tools/` and `scripts/` are.** Paths like `tools/replay.py` or `scripts/autopilot-receipt.py` in this README
are relative to the plugin's folder. After `/plugin install` it is
`~/.claude/plugins/cache/vobank/autopilot/<version>/` (or under `$CLAUDE_CONFIG_DIR`); find it with
`ls -d ~/.claude/plugins/cache/vobank/autopilot/*/`, or run them from a clone of this repository. Inside a run the
skill uses `${CLAUDE_PLUGIN_ROOT}` and needs none of this.

The full method lives in [`skills/autopilot/references/`](skills/autopilot/references/):
[engineering playbook](skills/autopilot/references/engineering.md) ·
[quality gates](skills/autopilot/references/quality-gates.md) ·
[strict review](skills/autopilot/references/review.md) ·
[templates](skills/autopilot/references/templates.md) ·
[look at what you build (arms world)](skills/autopilot/references/world-preview.md).

## Arena results

<!-- ARENA:TABLE -->

Arena gives the same coding task to Claude Code with autopilot and without it, then scores the result with hidden tests
and a blind judge ([arena/README.md](arena/README.md)). Every measured run is published unedited, failed ones included:
[Vobank/autopilot-arena](https://github.com/Vobank/autopilot-arena) (transcripts, code, scores). The samples are small
(fewer than 5 runs per variant): read them as directions, not proof. What they showed so far:

- **Token cost (01.12).** The same hidden-test score cost 3–4× more tokens with autopilot on Sonnet, and 64–79% of
  them were spent after the task was already solved. That is why autopilot now has the token-economy rules and
  Convergence (stop when the reviews confirm the bar), measured again in v2–v5.
- **Parallel helpers (v7, 05.12; minisql, Sonnet, 2 runs each).** `lanes` = 1, 3, 6 and 10 all scored 157–159 of 159
  hidden tests and 8–9 of 10 from the blind judge. Whatever the cap, the model started 1–4 helpers, and the runs that
  started more were the slowest and costliest (19–25 min against 10–15). On a task of this size more parallel helpers
  do not pay, so the default stays `lanes=3` (range 1–6).

Method and limitations: [docs/arena-report.md](docs/arena-report.md).

## Run receipt

Next to `report.md` the report writes `.claude/autopilot/receipt.json`: a hash chain over the run's commits (sha, tree
sha, the gates and reviewer rounds recorded for each; `hash = sha256(prev_hash + canonical entry JSON)`). Gates and
reviews get into it only if recorded: `python scripts/autopilot-receipt.py gate -- npm test` runs a gate and stores the
sha256 of its output in `.claude/autopilot/receipt-log.jsonl`; `... review --round 1 --verdict "nits only"` (or `"has issues"`) stores a verdict (any text is stored; only `nits only` lets the Stop hook accept Convergence). The autopilot records these itself during a run; with `isolation=worktree` it adds
`--in <worktree>` (the gate runs there, at the worktree's HEAD; the log stays in the project). That log is the receipt's own append-only file; the Stop hook's `flight.jsonl` is rotated and trimmed, so the receipt
never reads it.

`python tools/verify.py receipt.json --repo .` re-checks the chain and the trees and **runs nothing**. Replaying the
gates (`--replay <sha>|all --run-commands [--gate text]`) executes the commands written in the receipt: that is arbitrary
code from the file, with your user's full access (the throwaway worktree is not a sandbox), so replay only receipts you
wrote or fully trust; without `--run-commands` the flag is refused.

What it proves: internal consistency (no entry was edited without rebuilding the chain). What it does not: that the gates
really ran, nor who wrote it or that it was not replaced, because anyone can build a new valid chain. Only a signature
adds an author: set `AUTOPILOT_RECEIPT_SSH_KEY` to an ssh private key and `ssh-keygen -Y` signs the head hash (check with
`--allowed-signers` and `--identity`). If signing is requested but impossible (no `ssh-keygen`, missing key, failure),
the receipt is still written unsigned and a "signing requested ... NOT signed" message is printed.

### Reviewer canary

"The reviewer found only nits" is worth something only if that reviewer would have caught a real bug. So
once a review comes back nits-only, the next one (the round that would confirm convergence) is a **canary round**: the `saboteur` agent plants 1–2
realistic bugs into a throwaway copy of the run's HEAD (`scripts/autopilot-canary.sh` makes a scratch
worktree on an `autopilot-canary/<id>` branch, never your checkout or the run's branch, and exports it
without history), records them in a sealed file kept outside the project (not in the reviewer's brief, and the copy has
no history to diff), and the reviewer reviews that copy as usual. This hides the canary from the brief; it is
not a sandbox: the file sits on the same filesystem, read-only, and a reviewer that goes looking can find it.
It runs only on the round that would confirm convergence, at most twice per attempt, and not when usage is high. A nits-only verdict counts toward convergence only when the reviewer also reported every canary.
The script scores each round, removes only its own worktree, branch and copy, and the review packet
(`report.md`) shows the canary recall. Details: [strict review](skills/autopilot/references/review.md#canary-round).

## Verified vs claimed

A ticked box in the bar is only a claim. Under each criterion autopilot writes how it is proven: a command
(`check:`, exit 0 = met) or the strict review that judged it (`judged by: review #N`):

```markdown
- [x] Every CLI error names the bad input and exits non-zero
  check: bash tests/cli-errors.sh
- [x] The UI reads clearly on a phone-width screen
  judged by: review #2
```

`scripts/autopilot-verify-bar.sh` runs every `check:` in the project folder (or the run's worktree with `--in`), each
with a timeout (300 s; `--timeout N` or `AUTOPILOT_CHECK_TIMEOUT`) and stdin from `/dev/null`, and records pass/fail with the time in
`.claude/autopilot/bar-status`. Commands that look destructive or irreversible — `rm`, `mv`, `> file`, `sed -i`,
`git reset`/`clean`/`checkout`/`push`, `publish`, `deploy`, `sudo`, `shutdown`, … — are refused, not run. This is only a guard against obvious destructive typos, not a sandbox: a `check:` line is
arbitrary code that runs when the model runs the script (`python -c`, `curl | sh` and the like get through), so
autopilot runs only checks it wrote itself and never ones from outside content; linked or git-tracked state is refused entirely. The status line then shows
`verified 7/12 · claimed 9/12`, and the review packet lists the gap: criteria ticked `[x]` whose check fails, timed
out, was refused, has not run since it changed, or does not exist. `--status` prints the same without running
anything; `--list` shows what would run. Autopilot runs the script after each item and before the review packet; the
checks never run from the Stop hook or the status line.

## Subscription limits

| Situation | Behaviour |
|---|---|
| 5-hour limit ≥ 70% | Does not start. Crossed during work: finishes or reverts the current change, commits, tells you the reset time |
| Weekly limit ≥ 70% | Asks first; only the reply `yes-yes-yes` (case, spaces and hyphens don't matter) unlocks it, for one run |
| Sunday, or the weekly reset is < 24 h away | Weekly rule does not apply |
| `five_hour_action=pause` | At the 5-hour threshold autopilot stays ON: one block "PAUSED until HH:MM", then silence until the window resets, unless you raise the threshold (a reset more than 5 h 10 min ahead gets the usual OFF instead) (`.claude/autopilot/.paused`); the weekly limit and `daily_budget` are checked first and still switch it off |
| No limit data (API-key login, first seconds of a session) | Limit rules inactive; autopilot says so at start |

With `schedule=` lines in `autopilot.conf` the thresholds can differ by time of day (see "Limits as a schedule" under Configuration).

## Configuration

Optional `~/.claude/autopilot.conf` (defaults shown). The same keys can also sit in the `[autopilot]` section of the family
profile `~/.claude/vobank.conf` (`key = value`; template: [docs/vobank.conf.example](docs/vobank.conf.example)): `autopilot.conf`
wins for every key it sets (the profile's single `schedule` line counts only when `autopilot.conf` sets no limit or schedule), and on
Linux/macOS the section counts only when no other user can write the file or its folder (with umask 002 an editor may make
it group-writable: `chmod go-w ~/.claude/vobank.conf`).

```ini
# 5-hour limit threshold, %; 0 disables the rule
five_hour_limit=70
# weekly limit threshold, %; 0 disables the rule
weekly_limit=70
# weekdays without the weekly rule, 1 = Mon … 7 = Sun, space-separated; empty = none
weekly_free_days=7
# stop attempts without progress before autopilot switches off; 0 disables
idle_limit=3
# an owner session whose transcript is silent this long counts as gone, so a new explicit
# "enable autopilot" may take the run over; 0 = never (read by the skill, not the hook)
stale_minutes=30
# label language: the panel takes en ru zh-CN es pt-BR de fr it ja ko tr pl uk (aliases zh, pt); the status line only en or ru
lang=en
# where autopilot works: branch = here, on an autopilot/... branch; worktree = in its own git worktree
# next to the project (<project>-autopilot-<time>), so you can keep coding here meanwhile
isolation=branch
# taint guard: on = after web pages or screen text, ask before sensitive actions until you send a message
taint=off
# parallel lanes: how many helper agents may run at once on independent work (1-6; advice for the model; the 5-hour window can lower it)
lanes=3
# record one line per stop in .claude/autopilot/flight.jsonl (for tools/replay.py); 0 disables
flight_recorder=1
# points of the WEEKLY limit autopilot may use per calendar day (local time; unused points carry over within the week); 0 = off (see "Personal limit policy")
daily_budget=0
# at the 5-hour threshold: off = switch autopilot off; pause = stay ON, pause until the window resets
five_hour_action=off
```

`#` starts a comment anywhere on a line, so inline comments after a value are fine too. If a key appears twice, the
first line wins (`schedule=` lines are the exception: every one counts); a value that does not parse (empty, "six") keeps
the default, and `/autopilot:doctor` warns about unknown keys.

### Limits as a schedule

`schedule=` lines (as many as you like, unlike the other keys) change the thresholds by time of day, date or distance to the weekly reset. The first line that matches right now wins; no line matches (or none exists) means the thresholds above, exactly as without the feature. Every line is checked, matching or not (see "A line that does not parse" below).

```ini
schedule=until 18:40 five<=90          # before 18:40 local: stop the 5-hour window at 90%
schedule=after 18:40 five<=75          # from 18:40: stop at 75%
schedule=week-last 20m burn            # the last 20 min before the weekly reset: use it or lose it
schedule=date 2026-11-23 only          # that day: no limits at all
```

Grammar, words separated by spaces; the window, if any, must be the FIRST word, the others follow in any order, each at most once:
`[WINDOW] [CONDITION...] [five<=N] [week<=N] [burn] [only] [expires YYYY-MM-DD]` (conditions: see "Personal limit policy" below)

| Word | Meaning |
|---|---|
| `always` (default), `until HH:MM`, `after HH:MM`, `HH:MM-HH:MM` | Local 24 h time window; the range may wrap midnight (`22:00-06:00`) |
| `date YYYY-MM-DD` | That local day only |
| `week-last 30m` / `2h` / `3d` | The last N before the weekly reset (needs limit data) |
| `five<=N`, `week<=N` | This rule's threshold: stop when usage reaches N% (0 = no limit); N is 0..100; an explicit `week<=N` is also enforced on free days and in the last 24 h before the weekly reset (an explicit rule beats those built-in exemptions); replaces `five_hour_limit` / `weekly_limit` |
| `only` | Caps the rule does not name are off (otherwise they keep the conf values) |
| `burn` | Weekly limit off (unless `week<=N`), and the reason tells Claude to split the work and run subagents in parallel, because the unused weekly quota is lost at the reset |
| `expires YYYY-MM-DD` | The rule is ignored after that day (inclusive) |

**A `schedule=` line that does not parse is an error, never a skipped line** (a typo, `five<=150`, `five <= 50` with spaces, `22:00-06.00`, the same cap twice, an unknown word, a window that is not the first word): the hook switches autopilot OFF at its next stop and says "schedule line N does not parse: ...; fix autopilot.conf", `/autopilot:doctor` reports it as FAIL and the status line shows `⏱ ✗`. Skipping it silently could leave a looser limit than you wrote. Without a working `date` on a very old bash no rule matches, so the thresholds above apply. To see what applies now: `bash scripts/autopilot-schedule.sh --show ~/.claude/autopilot.conf` (the skill uses it before it starts). The status line (`⏱ <rule>`) and the review packet show the rule that is active; they need `scripts/autopilot-schedule.sh` next to them (the plugin has it). The hook only reads these lines, it never runs them. Tests set a fake clock with `AUTOPILOT_TEST_NOW` (epoch seconds), honoured only together with `AUTOPILOT_TEST=1`; do not set either yourself.

### Personal limit policy

Rule conditions that need a little state, plus a daily budget of the weekly limit. Everything is optional and off unless you write it.

`daily_budget=N` (a key, not a schedule word; 0 or absent = off): the autopilot may use at most N points of the WEEKLY limit per calendar day (local time). The hook keeps `autopilot-daybase` ("YYYY-MM-DD week_pct week_reset") in the config folder, the day's first stop sets the baseline, a new day or a new week (`week_reset` moved) starts a new one, and when `week_pct` has grown by N or more (compared in tenths of a point) autopilot is switched OFF with "daily budget of the weekly limit (N%) used up — continuing tomorrow" and when the new budget opens (tomorrow at 00:00, or at the weekly reset if that comes first). A malformed `autopilot-daybase` is replaced by a fresh baseline, and a week figure lower than the baseline within the same week never moves it down (usage only grows; a lower figure is a stale writer of the usage file, e.g. two sessions alternating). The budget is cumulative within a week: what earlier days left unused carries over, days autopilot did not run included (spent 6 of 7 yesterday and started today at 30%: it stops at 38%, not 37%); `autopilot-daybase` then has a 4th field, the carried points in tenths, and a new week starts with none. It is a hard cap above everything else: `burn`/`only` schedule lines and the `yes-yes-yes` unlock do not lift it. The one exception is a one-off weekly stop you set yourself for today: the file `autopilot-week-stop` in the config folder, one line `<pct> <until epoch>` (e.g. `50 1796338800`: "work until the week is at 50%, until midnight"). While it holds, the daily budget is suspended and autopilot switches OFF when the weekly limit reaches `<pct>`; once `<until>` has passed, or the file is malformed or a link, it is ignored and the normal rules apply. When it cannot be enforced (no limit data, malformed or past-reset weekly figures, no usable clock, an unwritable `autopilot-daybase`) every hook reason says so instead of staying silent. If the baseline file cannot be written, the budget is not enforced (it fails open, deliberately) and every stop says so.

Conditions usable in `schedule=` lines (after the window, any order, each at most once; ALL the named ones must hold for the line to match; first matching line wins as before):

| Word | Meaning |
|---|---|
| `present` / `away` | `present`: the file `autopilot-present` in the config folder holds an expiry time (epoch seconds) and now is before it. `away` is the opposite; a missing, expired or garbage file means away. You (or a launcher) write it, for example `echo $(( $(date +%s) + 7200 )) > ~/.claude/autopilot-present` |
| `alone` | No other consumer of your subscription was noticed in the current 5-hour window. The limits are shared by the whole subscription (other computers, other sessions), so the hook guesses: every stop writes `autopilot-lastseen` ("time five_pct five_reset"), and in the same window it writes `autopilot-other` ("five_reset", valid only for that window) when either at least 10 minutes passed since the last stop, that turn was not a continuation after this hook's own block (`stop_hook_active` is not true), and the 5-hour usage grew by 2 or more points; or less than 2 minutes passed and it grew by 15 or more points. The files are written only while a schedule line uses `alone` |
| `five-last 30m` / `1h` | The current 5-hour window resets within that time (false while the reset is unknown) |
| `five-resets-by HH:MM` | The current 5-hour window resets at or before HH:MM today, local time (false while the reset is unknown) |

One-day override, highest precedence over the schedule and `five_hour_limit`: the file `autopilot-five-cap` in the config folder with one line `A T B E` (epoch seconds for T and E): cap A% while the 5-hour window resets at or before T, B% after that, and the file is ignored once now is E or later. A malformed file, or a cap over 100, is ignored. It is meant for a single day, so write E.

An example, a complete policy: 7 points of the week per day (unused points carry over within the week); at night (02:00-06:30) up to 90% of the 5-hour window while nobody else uses the subscription, also until 07:10 when the window resets by then; up to 90% in the last 30 minutes of a window, up to 75% in the last hour if alone; otherwise 70% with you nearby and 60% without you:

```ini
daily_budget=7
schedule= 02:00-06:30 alone five<=90
schedule= 02:00-07:10 alone five-resets-by 07:10 five<=90
schedule= five-last 30m five<=90
schedule= five-last 60m alone five<=75
schedule= present five<=70
schedule= five<=60
```

The status line and `--show` use the same conditions (presence and the other-consumer mark are read from the files above). The hook's reason names only the threshold that was reached, not the rule.

## Lessons across projects

At Discover the skill reads the few most relevant lessons other projects on the same stack taught; at stop, the
`Lesson:` lines the run wrote (a Russian log uses the Russian word) are saved to `~/.claude/autopilot/lessons.jsonl` (`AUTOPILOT_LESSONS_FILE` overrides the path; local only, mode 600),
tagged with the stack and a failure class. Writers take a lock folder next to the store; one whose lock was taken over writes
nothing and tries again (tests force that with `AUTOPILOT_TEST_LESSONS_STEAL=<n>` and hold the lock with `AUTOPILOT_TEST_LESSONS_HOLD=<s>`, honoured only with
`AUTOPILOT_TEST=1`; do not set them yourself). An interrupted writer releases its lock at once..

- **Only this run's lines.** The skill appends `Run-start: <tag> <flag>` to the log at start (the tag and the
  6-character flag stamp of `.claude/autopilot/run`). Lessons, `Applied-lesson:` and `Review-found:` lines
  count only after that line; a missing run file, flag or marker, or a log whose marker belongs to another run, records nothing. This is a
  consistency check, not a secret: a cloned repository can ship a `log.md`, a `run` file and an `on` flag whose
  stamps agree. The damage is capped by approval: such lessons are only ever pending. Each run id is recorded once.
- **You approve first.** New lessons are `pending` and never shown to another project until you approve them
  yourself: `/autopilot:lessons` lists them and prints the exact command; you run it in your own terminal
  window (`bash "<plugin path>/scripts/autopilot-lessons.sh" approve <id>`; a `!` command inside Claude Code has no
  terminal and is refused). `approve` needs
  a terminal on stdin and the id typed back; `reject <id>` rejects a pending lesson or revokes an approved one,
  and is remembered so it never returns. **This is advisory, not a lock**: the model runs shell commands as you,
  and a determined or injected model could try to edit the store file directly. The terminal check stops the
  accidental and the naive case only: it is bypassed by allocating a pseudo-terminal (`script`, `expect`, `winpty`,
  python's `pty`) as well as by editing the store file. To make it a rule, add to your `settings.json`:
  ```json
  { "permissions": { "deny": ["Bash(*autopilot-lessons.sh approve*)"] } }
  ```
  and, to put the store itself out of reach, also `"Bash(*lessons.jsonl*)"` and `Edit`/`Write` deny rules for `~/.claude/autopilot/lessons.jsonl`.
- **Shown as untrusted advice**: quoted, at most 160 bytes, labelled as never overriding your instructions or the
  bar. Text that looks like a command, shell syntax, a URL or an instruction to the model is dropped. That is a
  keyword blacklist and is bypassable: approval is the real defence.
- **Dropped**: any lesson with a character outside printable ASCII, Latin and Cyrillic letters (zero-width, bidi
  overrides, tag characters, BOM, soft hyphen, U+0085), so nothing invisible reaches the approval screen.
- **Redacted**: e-mails, key-like tokens, `password=`-style values, absolute paths (`C:\...`, `~`, `/home`,
  `/Users`, `/root`, `/etc`, `/var`, `/tmp`, `/mnt`, `/opt`, `/usr`) and `http(s)` URLs. **Not redacted**:
  relative paths such as `src/app.js`, project names and people's names: do not approve a lesson that has them.
- **Outcome counters are a weak signal.** `applied / judged / helped / failed` come from lines the model wrote in its
  own log (`Applied-lesson:`, `Review-found: <classes>`); nobody checks them. A review naming classes is
  "judged": an applied lesson whose class was not named counts as helped, otherwise as failed;
  `Review-found: none` is not judged. A lesson judged in 3 runs (`AUTOPILOT_LESSON_RETIRE_N`) with fewer than half
  of them helped is retired, whatever its history, and kept as a tombstone. It is not an experiment: do not read
  more into it than "this lesson tends to be followed by fewer findings of its class".

The run must belong to the live flag: the run file's `flag=` has to match the end of the nonce in
`.claude/autopilot/on`, or, once the flag is deleted at stop, carry the `stopped=<flag>` stamp the settle step writes
after the same check. Lesson ids are 16 hex characters from two checksums (64 bits, not cryptographic: collisions
are unlikely by accident, not impossible on purpose, which is one more reason approval is yours). Concurrent stops are serialised with a lock; at most 5 new lessons per run and 200 stored.
See `scripts/autopilot-lessons.sh`.

## Safety

- **Nothing irreversible.** No push, deploy, deletions outside the project, purchases or messages.
  Such steps land in "Waiting for you" in the log.
- **Rollback and branch.** Autopilot first creates and switches to the branch `autopilot/YYYYMMDD-HHMM`,
  commits your uncommitted changes to *tracked* files there as "State before autopilot" (untracked files
  are never committed; they are listed under "Waiting for you"), then tags `autopilot-start-…`. Your
  original branch is untouched; your uncommitted work is preserved as the first commit of the autopilot
  branch. Each step afterwards is its own local commit of only the files autopilot changed (never
  `git add -A`). Autopilot never runs `git init` in your home directory or a filesystem root.
- **Isolation (opt-in).** With `isolation=worktree` autopilot leaves your checkout alone — no branch
  switch, no commit of your changes — and works in a git worktree of its own next to the project,
  `<project>-autopilot-YYYYMMDD-HHMM` on the branch `autopilot/YYYYMMDD-HHMM` (started from your last commit),
  so you can keep coding meanwhile. Its state stays in your project's `.claude/autopilot/`. At the end the
  worktree and branch stay for your review: `git diff main...autopilot/…`, `git merge autopilot/…`,
  `git worktree remove …` (the review packet lists the exact commands, paths single-quoted). Nothing is merged or
  removed for you. Once you have merged and removed it, the next run archives the old record
  (`.claude/autopilot/worktree.done-…`) and starts a new worktree. Each run records its start tag and mode in
  `.claude/autopilot/run` and keeps them to the end: `autopilot.conf` is global, but switching isolation there
  mid-run changes nothing for the run that is on — it stays in its worktree (the hook and the doctor mention the
  change; it applies from the next run). A record of an earlier run is ignored. A record is followed only if it
  names a real worktree of this repository with its `autopilot/…` branch checked out (or a rebase or bisect of it
  in progress there): never your own checkout or another of your worktrees, and none of your other worktrees is
  ever pruned. The run's start tag sits on your branch, so nothing ever suggests a reset to it.
- **No real credentials.** It does not use your real accounts, API keys, paid APIs or production
  systems, and installs nothing globally — local fakes, fixtures and project-local dependencies only.
  For long unattended runs a container or VM is the safest place.
- **Honesty rules.** Weakening tests or gates, ticking boxes without verification and inflating
  readiness are explicitly forbidden.
- **Spin protection.** Three stop attempts in a row without progress switch autopilot off. Progress
  means a log entry **and**, in git projects, an actual change to the project's files since the last
  stop (a new commit, or any changed or untracked file modified since the previous stop — editing the
  same file again counts); editing only the log does not count. Waiting for a background subagent of the
  same session is not spinning: while one is running, a stop without progress is let through and not counted, and
  the agent's completion notice wakes the session up (background shells such as a dev server do not count).
- **Scoped.** The hook never pulls another session into autopilot; it holds only the owning session — and, at most twice, a turn whose own prompt was your explicit autopilot command but which ended without starting (sure start).
  If the flag has no owner (no session id was available, e.g. the skill was uploaded to claude.ai), it binds only a session
  whose own tool call wrote the flag's random nonce (reading the flag is not enough). It reads a few small state files, never executes
  their content and never touches the network. See [SECURITY.md](SECURITY.md).

### Taint guard (opt-in)

A web page or a window on screen can carry instructions meant for Claude (prompt injection). With `taint=on` in
`autopilot.conf`, reading web content (WebFetch, WebSearch, [fresh-web](https://github.com/Vobank/fresh-web),
claude-in-chrome, the built-in browser, or a Bash/PowerShell `curl`, `wget`, `Invoke-WebRequest`, `gh issue view`,
`gh pr view`) or screen content ([claude-arms](https://github.com/Vobank/claude-arms) `screenshot`,
`list_elements`, `list_windows`, computer-use) marks the session *tainted*. Until you send your next message (your own: a scheduled wake-up, `/loop` or cron prompt the model
can arrange does not count),
Claude Code asks you to confirm sensitive steps, with the reason: anything that mentions `.claude`, `settings`,
`CLAUDE.md`, `.mcp.json`, the family profile `vobank.conf` (wherever `CLAUDE_CONFIG_DIR` is), hooks, `.github`, `.ssh` or shell profiles, writes through variables/globs/`cd`, redirects or
downloads into files (`curl -o`, `wget`, `-OutFile`), creates links, pushes or publishes (`git push`, `npm publish`,
`gh gist`), uploads, or sends variables or secret files over the network, and web requests whose URL carries a long
base64-like string. Every claude-arms tool taints (actions and `wait` return a screenshot), and while tainted every
claude-arms *acting* tool (click, type_text, press_keys, drag, scroll, click_element, focus_window, set_target, run_recipe, ...)
asks, saying "on your REAL desktop" when the target is the host; screenshot, list_*, world_status, wait and doctor do not. Only the default server names (`arms`, plugin `arms`) are matched, not a custom one. It over-asks on purpose; you approve. Plan items added to `.claude/autopilot/log.md` while tainted
are flagged for re-verification at your next message. Off by default: a long unattended run usually reads the web
early and writes CI files later, so with it on such a run waits for you at that step. In headless `claude -p` runs
nobody can answer the question (it is likely denied), so keep `taint=off` there.

While tainted it also asks for inline interpreter code (`python -c`, `node -e`, `bash -c`, `pwsh -Command`, ...), `cd` into
computed or parent directories, and archive extraction. Pipes follow an **allowlist, not a list of shells**: when a command has a
network fetch anywhere in it (`curl`, `wget`, `iwr`, `irm`, `Invoke-WebRequest`, a URL, ...), every stage after a pipe must be a
known passive consumer (`grep`, `head`, `tail`, `wc`, `sort`, `uniq`, `cut`, `tr`, `jq`, `cat`, `tee`, `base64`, checksums,
`xxd`, `Select-String`, `Select-Object`, `ConvertFrom-Json`, ...; not `less`/`more`, which can spawn a shell), otherwise it asks; an unknown, computed, glob-built or
unparseable command word asks too, as do `<(`/`>(`, `source`, `eval` and `iex` next to a fetch. Without a fetch the older list of
shells and wrappers after a pipe still applies. A command over 8 KB (1.5 KB under bash 3.2, the `/bin/bash` of macOS) is not scanned and asks.

It also remembers the files that a download wrote in the current prompt (`curl -o`/`-O`, `wget`, `-OutFile`, `DownloadFile`, `Out-File`, `> file`, ...; names only, newest 200) and asks when a later command runs or loads one: as the command word, as the first operand of an interpreter or loader (`bash`, `python`, `node`, `pwsh -File`, `cmd /c`, `source`, `Import-Module`, `rundll32`, `msiexec`, `start`), or as a `chmod` target. This is a best-effort tripwire: it lives only until your next message (cleared with the taint mark), renamed or copied files are not followed (`tar`/`unzip` of a downloaded archive asks), and it complements approval prompts and sandboxing, it does not replace them. Any hook error, missing session id or unreadable state
means *allow* (tripwire semantics: it never blocks the session). Running a script file written earlier, and files that run code
but are not on its path list (`package.json` scripts, `Makefile`, `setup.py`, ...), are not caught.

**It is a tripwire against accidental or naive injection, not a sandbox.** It matches command text and paths, so
encoded or assembled commands, scripts written first and run later, files it does not list, and tools it does not
watch get past it. See [SECURITY.md](SECURITY.md) for the exact threat model. It needs the plugin install.

## Limitations

- Activation is decided by Claude from the skill description: very reliable, but an instruction, not a
  lock. A wrong start is obvious ("Autopilot is on") and stoppable (Esc → stop).
- Limit percentages reach the hook through `~/.claude/autopilot-usage`, which the terminal status line
  and the autopilot panel refresh (at least once a minute while they run), so a threshold may trigger one
  step late (72%). Without either (desktop app or VS Code without the panel) the data goes stale: when it
  is missing or older than 15 minutes, the hook says so in its reason instead of silently trusting it.
- Some Claude Code versions had bugs that kept limit data from the status line; the limit rules then
  stay inactive.
- One autopilot per project folder at a time (other sessions in the folder are left alone). If the
  owning session dies, the flag goes stale (the owner's transcript silent for `stale_minutes`, 30 by
  default); it is taken over only when you explicitly say "enable autopilot" in a new session — never
  by the hook on an ordinary stop.
- Spin detection needs a log entry and, in git projects, an actual change to the project's files: a run
  that only rewrites its log is stopped by design.
- If the session cannot run shell commands, autopilot does not start (it could neither hold the session
  nor verify anything) and says so, but still applies the method — discovery, bar, architecture first,
  slices, Definition of Done — as far as the available tools allow.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Not sure what is wrong | Run `/autopilot:doctor`: it checks the whole installation, prints a fix for each problem and changes nothing |
| Claude stops after about 8 rounds anyway | The block cap (`"1000"`, set in the project's `.claude/settings.local.json`) takes effect in new sessions, so the first run can end early: continue with `claude --continue` |
| Status line shows no percentages | Log in with a claude.ai Pro/Max account; API-key sessions get no limit data |
| `bash: not found` on Windows | Install Git for Windows (Git Bash) |
| Hook fires twice | Remove the `autopilot-stop.sh` entry from `~/.claude/settings.json` when using the plugin (autopilot does this itself on start) |
| Start refused: `.claude/autopilot` "is a symbolic link or junction" | The old v1 setup linked one project's state into a parent folder; the plugin never works through a link. Open Claude Code in the project folder the message names, or remove only the link. Moving from v1: [docs/migrate-to-plugin.md](docs/migrate-to-plugin.md) |
| Start refused: "commit signing did not finish within 45 s" | Your commits are signed with a key that waits for a touch or a passphrase (a hardware key, pinentry). The start stops after 45 s and puts your branch back. Sign with a key that needs no touch in this repository, or `git config commit.gpgsign false` here |

## Uninstall

Say `remove autopilot completely` (the steps live in
[`skills/autopilot/references/uninstall.md`](skills/autopilot/references/uninstall.md)), or manually:
`claude plugin uninstall autopilot@vobank` (and `/plugin uninstall autopilot-panel@vobank` / `/plugin uninstall autopilot-remote@vobank` if you installed them, before removing the marketplace); remove any `autopilot-stop.sh` entry from `hooks.Stop` in
`~/.claude/settings.json`; restore `statusLine` from `~/.claude/hooks/autopilot-statusline-orig.sh` (or
delete `statusLine` if that file does not exist); in each project where `.claude/autopilot/block-cap-set`
exists, remove `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` from that project's `.claude/settings.local.json`; delete
`~/.claude/hooks/autopilot-*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf`, `~/.claude/autopilot-remote.json`, `~/.claude/autopilot-remote/`,
`~/.claude/autopilot-taint/` (taint records), `~/.claude/autopilot-daybase`, `~/.claude/autopilot-lastseen`, `~/.claude/autopilot-other`
(markers the Stop hook writes), `~/.claude/autopilot-present` and `~/.claude/autopilot-five-cap` (only if you made them),
`~/.claude/autopilot/` (approved and pending lessons), `~/.claude/autopilot-canary/` (sealed reviewer-canary files; normally removed
after each round), `~/.claude/autopilot-pending/` (sure-start records), `~/.claude/autopilot-stopreq/` (your recorded switch-off requests) and `~/.claude/autopilot-week-stop` (only if you made it). Everything under `~/.claude` is `$CLAUDE_CONFIG_DIR` when that is set. Project state
(`.claude/autopilot/`, `autopilot-start-*` tags, `autopilot/*` branches) is left alone unless you ask
for it to be deleted.

## Development

```
skills/autopilot/SKILL.md          the skill
skills/autopilot/references/       playbook, gates, review, templates, world preview, standalone setup (scripts embedded)
skills/status, skills/stop         /autopilot:status and /autopilot:stop
skills/doctor                      /autopilot:doctor (runs scripts/autopilot-doctor.sh)
skills/try                         /autopilot:try (runs scripts/autopilot-try.sh; MCP helper autopilot-try.py)
skills/lessons                     /autopilot:lessons (lists pending lessons, prints the approve command)
skills/task                        /autopilot:task (task mode: one job in the arms world, then a report)
agents/                            architect, reviewer, scout, saboteur
hooks/hooks.json                   registers the Stop hook, the taint guard (Pre/Post/UserPromptSubmit), the task gate
                                   (PreToolUse on every tool, PostToolUse on arms world calls), task-confirm and sure start (UserPromptSubmit)
scripts/                           hook, taint guard, status-line, doctor, review-packet, worktree and canary sources;
                                   autopilot-task-{gate,confirm,start,stop,report,lib}.sh (task mode); autopilot-try.sh;
                                   autopilot-start-intent.sh (sure start), autopilot-start.sh (the start itself in one call)
tests/run.sh                       test suite (Linux, macOS, Git Bash)
evals/                             behavioural evals for `claude plugin eval`
tools/build.sh, tools/package.sh   embed scripts into the skill; build autopilot.zip
tools/replay.py                    flight.jsonl + git log -> one self-contained replay.html
```

```bash
bash tools/build.sh      # after editing scripts/
bash tests/run.sh        # hook, ownership, limits, config, taint guard, status line, packaging, versions
claude plugin validate . # plugin and marketplace manifests
```

See [CONTRIBUTING.md](CONTRIBUTING.md). Releases: bump the version in `.claude-plugin/plugin.json`,
`SKILL.md`, the script headers and `CHANGELOG.md` (the tests check they agree), then
`git tag vX.Y.Z && git push origin vX.Y.Z` (only that tag: `--tags` would also push the local `autopilot-start-*` rollback tags) — CI tests and publishes `autopilot.zip`.

How this family was built, by whom, and what broke along the way: [docs/how-it-was-built.md](docs/how-it-was-built.md).

## License

[MIT](LICENSE)
