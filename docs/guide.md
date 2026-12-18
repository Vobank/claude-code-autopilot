# Autopilot for Claude Code: the guide

Everything in detail. The [README](../README.md) is the short version.

> Two terms used below. **Bar** = the definition of finished: a written list of checkable criteria for
> your project. **Stop hook** = a Claude Code hook that runs when Claude tries to end its turn; autopilot
> uses it to send Claude back to work.

## Before you run it

- **Git safety.** Autopilot creates and switches to a new branch `autopilot/YYYYMMDD-HHMM`, commits your
  uncommitted changes to *tracked* files there as "State before autopilot", and tags the start
  `autopilot-start-YYYYMMDD-HHMM`; your own branch stays untouched. Everything after that is local
  commits only — it never pushes, unless you opt in with `deliver=pr` (then, at the end, it pushes only its own
  branch and opens a draft pull request: see "Deliver a run as a draft pull request"). Say `roll everything back` to return to the tag. With no repository it
  runs `git init` locally, creates a `.gitignore` if
  there is none and commits the project's files as the starting point (secrets stay untracked); without
  git there is no rollback point. It refuses to start when the project is your home directory, a filesystem root or
  a folder above your home directory (no rollback point there, and any file below could change): open Claude Code in
  the project's own folder instead. `.claude/autopilot/` (its state) is added to `.git/info/exclude`.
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

**Guided installer** (checks your system, lets you pick plugins, dry-run available; [details](../install/README.md)).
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

**Upgrading from 2.2.x or older:** the first `enable autopilot` in a project you ran before is refused once. Autopilot
now continues only state it recorded starting on this computer, so it moves the old `.claude/autopilot` files, unread,
to `~/.claude/autopilot-untrusted/<time>-<id>/` and prints one command that puts them back. Run it (or don't, to start
fresh) and say `enable autopilot` again; from then on the project is recorded and continues as before.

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
custom config directory, `CLAUDE_CONFIG_DIR` is honoured: read `~/.claude` in this guide as
`$CLAUDE_CONFIG_DIR`.

**Optional live panel:** `/plugin install autopilot-panel@vobank` adds a pane next to the chat with the
current step, readiness, limit bars, the deadline, threshold buttons and a stop button, also in the
Claude mobile app through Remote Control. See [panel/README.md](../panel/README.md).

**Optional phone app:** `/plugin install autopilot-remote@vobank` adds a small local server and an app (Android APK or
any phone browser) to watch the run and send it instructions or a stop from your phone. See
[remote/README.md](../remote/README.md).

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
[docs/evaluation.md](../docs/evaluation.md). How the pieces fit together (skill, Stop hook, status line,
agents, log): [docs/how-it-works.md](../docs/how-it-works.md).

## Use

| Say | What happens |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Starts. If a log exists, continues where it left off |
| `autopilot for 3 hours` · `enable autopilot for 3 hours` · `autopilot until 8 am` | Starts with a deadline; the hook switches it off on time. A duration (with or without "enable") is caught by the prompt hook for sure; a clock time ("until 8 am") is left to Claude |
| `enable autopilot until 14% of the weekly limit` | Starts with a usage stop for this run: it switches off when the weekly limit reaches 14% (the daily budget is not applied to the run; the 70% weekly rule still is). Also with a deadline, in either order. Only right after the command; a start at or past the figure is refused |
| Esc → `how much is left?` · `/autopilot:status` | Readiness %, hours left as a range, main remaining blocks, what waits for you, limits. Work continues |
| `turn off autopilot` (also inside a short message: "great work, stop autopilot, I'm going to sleep"; the model reads it and decides, and if the hook refuses, it asks you for `/autopilot:stop`) · `/autopilot:stop` (a bare `stop`, `wait`, `pause`, `enough` or `halt` only pauses: autopilot stays on, the next message resumes; only the session running autopilot pauses or resumes it) | Saves, commits, and summarises: what was done, decisions to review, what waits for you. Also writes a review packet, `.claude/autopilot/report.md`: goal, readiness, commits since the start tag with diff totals, tests, decisions, limits, wall time and a ready-to-paste PR description. Only you can stop a run: if the model decides on its own that it is done and writes the stop file, that does not count and the work goes on, with one checked exception: `converged`, accepted only after a recorded nits-only strict review of this run (Convergence). |
| `/autopilot:lessons` | Lists the lessons waiting for your approval and prints the command you run yourself to approve or reject them. Changes nothing |
| `/autopilot:try` | The first-run proof card: runs the hook and status line in a temporary home, and a real read-only check of fresh-web (one search), arms (its doctor), the panel and the phone server, if installed: ✓ works / ✗ broken with the exact fix / – not installed, with the total time. `--json` for machines. Changes nothing |
| `/autopilot:doctor` | Checks the installation (hook registered once, status line and limit data, block cap, git and rollback tag, foreign state, `autopilot.conf` errors, a flag left by a dead session) and shows a fix for each problem. Changes nothing. `/autopilot:doctor --family` adds a read-only look at the rest of the Vobank family: old v1 hooks registered next to the plugin (double hooks), Python 3.9+, Chrome/Edge for fresh-web, the Windows Sandbox feature for arms, whether fresh-web and arms are configured, not verified connected, whether the optional `wake` plugin (turns the PC on from anywhere) is installed and its check-in mode set up, and what the family profile `~/.claude/vobank.conf` sets for them (`[fresh-web]`, `[arms]`, and the `[autopilot]` keys it sets where `autopilot.conf` does not; a commented template: [docs/vobank.conf.example](../docs/vobank.conf.example)) (warnings only, each with a one-line fix) |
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

**From your phone.** The main way is the [autopilot-remote](../remote/README.md) plugin: install it with
`/plugin install autopilot-remote@vobank`, say "start the autopilot phone app", scan the QR code on the pairing
page that opens on the computer with the Android app (APK from Releases) or the phone browser (installable as a PWA).
You see the step, readiness, deadline and limits, and can send an instruction (the Stop hook hands it to Claude at the
next step; open Claude Code in the project folder itself, but a session opened in a folder above it still gets them) or stop the run. To talk to a session that is not on autopilot, connect it to the Claude app with Remote Control
(`/remote-control` in the session, or start it with `claude --remote-control`). The [autopilot-panel](../panel/README.md)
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

**What is promised.** During a task Claude acts only in a fresh parallel world that has none of your accounts or
logins, and actions on your real computer are impossible: a task gate refuses every other tool, the host shell and
files outside the task, asks you before risky steps (a code you confirm), and stops on its budgets. The full policy,
with every rule and its limits: [docs/task-mode.md](../docs/task-mode.md).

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
to review, what waits for you. The log survives context compaction; the next run continues from it. [See an illustrative log](../examples/log-example.md).

**Flight recorder and replay.** At every stop of a run the Stop hook appends one JSON line to
`.claude/autopilot/flight.jsonl` (time, round, progress, HEAD, readiness and current plan item from the log, limit
use; builtins only, rotated at 4000 lines, `flight_recorder=0` switches it off). `python tools/replay.py <project>`
turns it and the git history into one offline `replay.html`: the run played back in 90 seconds on a scrubbable
timeline, the readiness curve, commits per slice with diff stats, the limit burn; light and dark. The page leaves out
absolute paths, your user name, e-mail addresses and commit authors unless you pass `--include-paths`; commit
subjects, relative file names and the project folder name stay, so read the page before you share it.

**Loop detector.** The Stop hook sees only the ends of turns, so a loop inside one long turn (the same tool call with
the same input, again and again) would go unnoticed. A PostToolUse hook (`scripts/autopilot-loop.sh`, builtins only)
keeps hashes of the run's last 20 tool calls in `.claude/autopilot/.loop`, and the review packet says
"Repeated tool calls: max K× (tool)". With `loop_nudge=on` the model is also told when it repeats a call 8 times in its
last 20 (and once more, more firmly, at 16). Polling (`gh run view`, `gh pr checks`, `git status`, `tail`, a command
with `sleep`, Monitor and background-task output) is not counted. The nudge is off by default: it is not yet measured
in Arena.

**Where `tools/` and `scripts/` are.** Paths like `tools/replay.py` or `scripts/autopilot-receipt.py` in this guide
are relative to the plugin's folder. After `/plugin install` it is
`~/.claude/plugins/cache/vobank/autopilot/<version>/` (or under `$CLAUDE_CONFIG_DIR`); find it with
`ls -d ~/.claude/plugins/cache/vobank/autopilot/*/`, or run them from a clone of this repository. Inside a run the
skill uses `${CLAUDE_PLUGIN_ROOT}` and needs none of this.

The full method lives in [`skills/autopilot/references/`](../skills/autopilot/references/):
[engineering playbook](../skills/autopilot/references/engineering.md) ·
[quality gates](../skills/autopilot/references/quality-gates.md) ·
[strict review](../skills/autopilot/references/review.md) ·
[templates](../skills/autopilot/references/templates.md) ·
[look at what you build (arms world)](../skills/autopilot/references/world-preview.md).

## Arena results

<!-- ARENA:TABLE -->

Arena gives the same coding task to Claude Code with autopilot and without it, then scores the result with hidden tests
and a blind judge ([arena/README.md](../arena/README.md)). Every measured run is published unedited, failed ones included:
[Vobank/autopilot-arena](https://github.com/Vobank/autopilot-arena) (transcripts, code, scores). The samples are small
(5 runs per variant on 01.12, fewer since): read them as directions, not proof. What they showed so far:

- **Cost (01.12; cron and semver, 5 runs per variant).** The same hidden-test score cost 3–4× more with autopilot on
  Sonnet (9–10.5× the tokens) and 20–36× more on Haiku (in one of the five Haiku cron runs autopilot did not
  engage). That build had a bug since fixed: the Stop hook switched autopilot off while it waited for a background
  reviewer, so 13 of the 20 runs with autopilot ended early by the idle rule. That is why autopilot has the
  token-economy rules and Convergence (stop when the reviews confirm the bar); a re-run is due.
- **Parallel helpers (v7, 05.12; minisql, Sonnet, 2 runs each).** `lanes` = 1, 3, 6 and 10 all scored 157–159 of 159
  hidden tests and 8–9 of 10 from the blind judge. Whatever the cap, the model started 1–4 helpers, and the runs that
  started more were the slowest and costliest (19–25 min against 10–15). On a task of this size more parallel helpers
  do not pay, so the default stays `lanes=3` (range 1–6).

Method and limitations: [docs/arena-report.md](../docs/arena-report.md).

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
(`report.md`) shows the canary recall. Details: [strict review](../skills/autopilot/references/review.md#canary-round).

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

For a refactor or a migration, "the tests pass" is weaker than "nothing changed". A `differential: <command>` line
under a criterion runs the command twice: on the code at the run's start (a `git archive` of the start tag, or
`--base REF`, unpacked into a temporary folder) and on the current code. It is met only when both runs exit with the
same code and print the same output (each side's folder path reads `<dir>`). To compare state rather than output, make
the command print a fingerprint: a sorted database dump, a listing of the files written, a hash. The old side has only
committed files, so the command must build what it needs; `AUTOPILOT_DIFF_SIDE` says `base` or `new`. The
review packet's output file shows the first lines of the difference.

## Subscription limits

| Situation | Behaviour |
|---|---|
| 5-hour limit ≥ 70% | Does not start. Crossed during work: finishes or reverts the current change, commits, tells you the reset time |
| Weekly limit ≥ 70% | Asks first; only the reply `yes-yes-yes` (case, spaces and hyphens don't matter) unlocks it, for one run |
| Sunday, or the weekly reset is < 24 h away | Weekly rule does not apply |
| Pacing (`pace=on`, default) | Spreads the usage over the 5-hour window and the week so that no window reaches its cap long before its reset. Ahead of an even spend, the hook's reason carries a "Pacing" note: one helper agent at a time, the cheapest model, targeted tests. Far ahead, autopilot stays ON and pauses until it is back on pace (at most 5 h at a time, `.claude/autopilot/.pace`), then continues by itself; in a headless run (`claude -p`, the Agent SDK) it never pauses, since the process would exit, and gets the note only. Saying **"use it all"** (or «выжми»; "use it all this week" for the week) as your whole message lifts pacing for the current window; `pace=off` switches it off. It never switches autopilot off, and every threshold still wins. Not with stale limit data or in task mode; the week is not paced on a free day, in its last 24 h, or with `daily_budget`, a weekly stop or the unlock |
| `five_hour_action=pause` | At the 5-hour threshold autopilot stays ON: one block "PAUSED until HH:MM", then silence until the window resets, unless you raise the threshold (a reset more than 5 h 10 min ahead gets the usual OFF instead) (`.claude/autopilot/.paused`); the weekly limit and `daily_budget` are checked first and still switch it off |
| `sign=auto` (default), `always`, `never` | Commit signing. `auto`: when your git config signs commits, the start tries one signature in a temporary repository (stdin closed, 10 s); a key that signs without you is used as usual, a key that asks for a passphrase, a touch or an approval (or fails) makes the run's commits and tags unsigned — each git command gets `-c commit.gpgsign=false -c tag.gpgsign=false`, your git config is never changed — and the start message, the Stop hook, the review packet and its PR description say so, with how to sign them when you merge. `always`: sign as your config says even if the key waits for you at every commit. `never`: the run's commits are never signed. `/autopilot:doctor` runs the same check |
| No limit data (API-key login, first seconds of a session) | Limit rules inactive; autopilot says so at start |

With `schedule=` lines in `autopilot.conf` the thresholds can differ by time of day (see "Limits as a schedule" under Configuration).

## Configuration

Optional `~/.claude/autopilot.conf` (defaults shown). The same keys can also sit in the `[autopilot]` section of the family
profile `~/.claude/vobank.conf` (`key = value`; template: [docs/vobank.conf.example](../docs/vobank.conf.example)): `autopilot.conf`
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
# denial breaker: on = after 3 guard denials in a row for the same reason (or 20 in a run) the deny also says: stop retrying, park the item; off = only count them
denial_breaker=off
# parallel lanes: how many helper agents may run at once on independent work (1-6; advice for the model; the 5-hour window can lower it)
lanes=3
# agent guard: deny an agent launch while this many agents of the session are in flight; 0 = off (a tripwire, not a tuning knob)
agents_inflight=12
# agent guard: how deep agents may launch agents (1 = only the main session launches, 2 = main -> agent -> agent); 0 = off
agent_depth=2
# loop detector: on = tell the model when it repeats the same tool call (8 and 16 times in its last 20); off = record only (review packet)
loop_nudge=off
# record one line per stop in .claude/autopilot/flight.jsonl (for tools/replay.py); 0 disables
flight_recorder=1
# points of the WEEKLY limit autopilot may use per calendar day (local time; unused points carry over within the week); 0 = off (see "Personal limit policy")
daily_budget=0
# at the 5-hour threshold: off = switch autopilot off; pause = stay ON, pause until the window resets
five_hour_action=off
# pacing: on = spread the usage over the 5-hour window and the week (economy when ahead, a pause when far ahead); off = none
pace=on
# keep-warm: on = a pacing pause of over an hour is bridged by short wake-ups 55 minutes apart, so the prompt cache (1 h) stays warm; off = one wake-up at the resume time
pace_keepwarm=off
# start record: on = a plugin run is held only when a prompt of yours in that session named autopilot (a flag the model writes on its own is not held); off = as before
start_record=on
# spend cap for sessions that pay per token (API key, cloud provider): the run's spend in dollars at which autopilot switches off; 0 = off
spend_limit_usd=0
# spend rate cap, dollars an hour over 15-minute windows: one warning, then off; 0 = off (both need the status line: no data in claude -p)
spend_per_hour_usd=0
# at the end of a run: local = keep the commits on autopilot/<ts>; pr = push only that branch and open a DRAFT pull request
deliver=local
```

`#` starts a comment anywhere on a line, so inline comments after a value are fine too. If a key appears twice, the
first line wins (`schedule=` lines are the exception: every one counts); a value that does not parse (empty, "six") keeps
the default, and `/autopilot:doctor` warns about unknown keys.

### Deliver a run as a draft pull request (`deliver=pr`)

By default a run ends with local commits on its own branch `autopilot/<ts>` and a review packet
(`.claude/autopilot/report.md`) with a ready-to-paste PR description. With `deliver=pr` in `autopilot.conf` the end of a
run (`/autopilot:stop`, "turn off autopilot", and the hook's own switch-offs) goes one step further, after the review
packet is written (`scripts/autopilot-deliver.sh`):

1. It checks, and skips delivery (says why; the commits stay local as before) when any of these fails:
   - the run has at least one commit;
   - `origin` is on GitHub, written as `https://github.com/owner/repository` or `git@github.com:owner/repository`
     (`ssh://`, `www.`, user info and any case are fine; a port such as `:22` or an extra path segment is not), and git
     would really send to that same repository (no `insteadOf`, `pushInsteadOf` or `pushurl` sending it elsewhere);
   - the repository's own git config (`.git/config`, and the worktree's `config.worktree` with
     `extensions.worktreeConfig`) sets nothing that changes where or how the push travels or who sees your credentials:
     a `credential.*helper`, `core.askPass`, `core.sshCommand`, `core.gitProxy`, an `http.*` proxy, `sslVerify`,
     `sslCAInfo`, `sslCAPath`, `curloptResolve` or `extraHeader`, `url.*.insteadOf` / `pushInsteadOf`,
     `remote.origin.pushurl` / `proxy` / `receivepack` / `uploadpack` / `vcs` / `mirror`, or an `include` /
     `includeIf`. The run could have written that config; your global config is yours and is not checked. Remove the
     key (`git config --unset`, also with `--worktree`) or deliver yourself;
   - `gh` is installed and its active account is logged in to github.com (`gh auth login`, yourself; a stale inactive
     account does not count: `gh auth status --active`, and on gh before 2.57 an API call with the active account). "Cannot reach GitHub" (offline, a proxy or firewall) is told apart from "not logged in",
     from a login GitHub no longer accepts (HTTP 401) and from another error GitHub answers with (such as a rate limit);
   - with `taint=on`, the session has not read web or screen content since your last message (see below);
   - the review packet has a PR description;
   - **every commit below the start tag is already on origin.** The run's branch carries them, so pushing it would
     publish them. Two cases: the run started on uncommitted changes, which autopilot saved as the commit
     "State before autopilot" (or "Staged before autopilot") — your own work, never published by delivery; the
     message names the commit and, if that work may be public, how to deliver yourself
     (`git push origin autopilot/<ts>`, then `gh pr create --draft --head autopilot/<ts>`: the PR then includes the
     snapshot). Or the start branch has commits origin does not have: push that branch yourself, then deliver again.
     "On origin" means only reachable from a branch or tag origin lists right now (`git ls-remote`), never this
     clone's `refs/remotes/origin/*`: those are local, can be stale (a commit force-pushed away, a branch deleted on
     origin, another repository after `git remote set-url`) or written by the run. If origin lists tips this clone
     does not have (the clone is behind origin), that cannot be told: delivery pushes nothing and says "run
     `git fetch origin --tags`, then deliver again" (`--tags`: a tag on a commit no branch reaches is not fetched
     otherwise); for a single-branch, shallow or narrowed clone, where that is not enough, it says so and gives
     `git fetch origin --tags '+refs/heads/*:refs/remotes/origin/*'` (with `--unshallow` for a shallow clone). It
     never fetches itself. The check reads the repository's real objects: replace refs (`git replace`) are ignored,
     a grafts file (`.git/info/grafts`) or `GIT_GRAFT_FILE` / `GIT_REPLACE_REF_BASE` refuses, and the start tag must
     still mark the commit recorded when the run started (`tagsha=` in `.claude/autopilot/run`; a moved tag, or a
     run file from an older version without it, refuses; a continuing start keeps the recorded value). Independently
     of the tag, anything the push would publish that is a start snapshot (its subject, or the trailer
     `Autopilot-Snapshot: yes` in its trailer block, also another run's merged in) refuses. Above the start tag, a
     commit the push would publish that origin lacks refuses when it is also on one of your local branches (every
     branch but `autopilot/*` and the run's lanes `lane/*`, `wt/*`, `worktree-agent-*`: a merge or reset brought
     your work in, also work you committed during the run), when it makes the same change as one of your local-only
     commits (a cherry-pick: equal `git patch-id --stable`), or when it is older than the run's start (the run
     file's `started=`; a wrong committer date — a clock set back, a rebase with `--committer-date-is-author-date`
     — refuses too, and the message says so). Merging origin's branches or the run's own lanes is fine. Refused too:
     a branch that no longer contains its start tag. A copy the other way — you cherry-picked the run's commit into
     your branch later — is not refused: when both commits were authored during the run, the later committer time
     marks the copy; a commit of yours authored before the run is always yours, also after an amend or rebase gave
     it a new committer time. Your stash counts as yours (the newest 200 entries). When your branch contains only
     the run's own first-parent commits because you merged the run's branch into it, the message says that first
     and gives the deliver-yourself and undo commands (`git switch`, then `git reset --hard`); a branch the run made under another name can be renamed to `lane/<name>`.
     If git fails during these checks, nothing is pushed ("run git fsck"); broken refs are skipped. Bounds: your
     newest 5000 local-only commits are compared, and at most 2000 commits a side by patch-id. The repair is to take such commits out of the run's history
     (`git reset --hard` or `git rebase --onto` on the run's branch): a `git revert` leaves them in the history the
     push would publish. **Limit:** the check is by commit identity, reachability, time and single-commit
     patch-id (within those bounds); content copied by a squash or by hand is not caught: look at the diff before you
     say publish. If this check itself cannot run (git fails in the clone),
     that is said as such, and nothing is pushed.
2. It pushes **only** the run's branch `autopilot/<ts>`: never `main`, another branch or a tag (also with
   `push.followTags`), never `--force`, hooks not skipped. With `isolation=worktree` it pushes from the run's worktree; your checkout is not touched.
3. It opens a **draft** pull request from that branch into the branch the run started from (the worktree record's
   start branch; else the one local branch besides `autopilot/*` and the run's lanes (`lane/*`, `wt/*`,
   `worktree-agent-*`) that contains the start tag; else — no such branch,
   several of them, or the start branch is not on origin — origin's default branch, and the output says which base it
   chose and why), titled with the first item of the PR description's summary. The body is the review packet's PR
   description inside an autopilot section (`<!-- autopilot:start -->` … `<!-- autopilot:end -->`, invisible on
   GitHub). A continued run updates the open PR of its branch instead of opening a second one: the push adds the new
   commits, and only the autopilot section of the body is replaced — text you wrote above or below it stays. If you
   removed the markers, the body is left as it is and the output says so (the new description is in the report). If
   the push updated the PR but its description could not be read or updated, the output says exactly that.
4. The link goes into the report (its line for the PR is replaced, so it states the current state even when the
   report was written before delivery), the log (`PR: <url> (draft)`, or `(ready)` when you had marked it ready; a new
   line whenever the state changed), the status line (`autopilot: off · PR #N (draft)`), the panel and the phone app —
   the state as delivery last saw it.

It never merges, marks the PR ready, requests reviewers or closes anything: you decide. With `taint=on`, a session that
read web or screen content since your last message does not push (send any message, then run
`/autopilot:stop`'s delivery again); a headless run in that state skips and says so. Each network step has a 60-second
limit, and a failure never blocks switching autopilot off. Outcomes: `skipped` (nothing pushed), `pushed` (the branch is
on GitHub but no PR was opened: open it yourself), `unknown` (the push or `gh pr create` hit the time limit and was
stopped: it may or may not have happened — look before you retry), `created`, `updated`. `/autopilot:doctor` runs
delivery's own checks (`autopilot-deliver.sh --check`: origin, the repository's config, `gh`, GitHub reachable; nothing
pushed; it waits at most about 34 s when GitHub does not answer) when `deliver=pr` is set. It does not check what
only a run can show (commits, the published-commits check above, the review packet) or whether your account may push
to the repository, so an "ok" there is not a promise that every run ends with a pull request.
What is sent where and with whose login: SECURITY.md.

### Limits as a schedule

`schedule=` lines (as many as you like, unlike the other keys) change the thresholds by time of day, date or distance to the weekly reset. The first line that matches right now wins; no line matches (or none exists) means the thresholds above, exactly as without the feature. Every line is checked, matching or not (see "A line that does not parse" below).

```ini
schedule=until 18:40 five<=90          # before 18:40 local: stop the 5-hour window at 90%
schedule=after 18:40 five<=75          # from 18:40: stop at 75%
schedule=week-last 20m burn            # the last 20 min before the weekly reset: use it or lose it
schedule=date 2026-11-23 only          # that day: no limits at all
```

Grammar, words separated by spaces; the window, if any, must be the FIRST word, the others follow in any order, each at most once:
`[WINDOW] [CONDITION...] [five<=N] [week<=N] [burn] [only] [nopace] [expires YYYY-MM-DD]` (conditions: see "Personal limit policy" below)

| Word | Meaning |
|---|---|
| `always` (default), `until HH:MM`, `after HH:MM`, `HH:MM-HH:MM` | Local 24 h time window; the range may wrap midnight (`22:00-06:00`) |
| `date YYYY-MM-DD` | That local day only |
| `week-last 30m` / `2h` / `3d` | The last N before the weekly reset (needs limit data) |
| `five<=N`, `week<=N` | This rule's threshold: stop when usage reaches N% (0 = no limit); N is 0..100; an explicit `week<=N` is also enforced on free days and in the last 24 h before the weekly reset (an explicit rule beats those built-in exemptions); replaces `five_hour_limit` / `weekly_limit` |
| `only` | Caps the rule does not name are off (otherwise they keep the conf values) |
| `burn` | Weekly limit off (unless `week<=N`), and the reason tells Claude to split the work and run subagents in parallel, because the unused weekly quota is lost at the reset |
| `nopace` | No pacing while the rule matches (both windows); `burn` and `only` imply it |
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

Precedence: your stop, the deadline, every threshold (the 5-hour and weekly limits, a weekly stop, the daily budget) and a `five_hour_action=pause` hold come first. Pacing comes only after them and only spreads the usage within them, using the effective caps of the matching rule as its budget. `daily_budget`, a weekly stop and the unlock take the week out of pacing, because you pace the week yourself then; a `nopace`, `burn` or `only` rule takes out both windows.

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

## Permissions: decide once, then it stops asking

Autopilot is meant to work alone, but Claude Code still asks before a new command, a new website or an install, and a
run with nobody at the keyboard waits there (a headless run is refused instead). So at the first start in a project
Autopilot asks you **once**, in three questions: what it may do without asking (edit project files, run tests and
builds, install packages, commit), which websites (none, docs and code hosts, all), and what happens to anything else
(ask you, or skip it and note it under "Waiting for you"). From then on a `PermissionRequest` hook approves every
permission prompt inside your answers, and logs each approval in `.claude/autopilot/permits.jsonl`.

Change it any time:

| How | Example |
|---|---|
| A preset | `/autopilot:permissions careful` (only edits), `normal` (edits, tests and builds, commits, docs sites), `full` (everything but the hard limits; the rest is skipped and noted), `off` (no automatic approvals) |
| One switch | `/autopilot:permissions install=on web=all`, `domains=docs.rs,*.example.org`, `mcp=github`, `outside=skip` |
| The panel | the gear (⚙) in the Autopilot panel: switches for each capability, presets, and how many approvals this run used |
| The phone app | **Permissions** in the project's card: the same switches, from anywhere |

**Never approved, whatever you allow:** `sudo` and other elevation, `eval`/`source`, inline code (`bash -c`,
`python -c`), `$( )` and backticks, redirection into files, `git push`, publishing and deploys, ssh and network tools,
system changes, secret files, `.git` and `.claude` internals, anything outside the project, and MCP servers that drive
a browser or the desktop. PowerShell commands always ask. After untrusted content with `taint=on`, nothing is approved
until your next message. The profile lives in `~/.claude/autopilot-permits-<key>.conf`, outside the project, so a cloned
repository cannot plant one.

Know the trade-off: "tests and builds" runs whatever your test scripts do, and with edits allowed Autopilot can change
those scripts. It saves you the prompts and keeps accidents and naive prompt injection out; it is not a sandbox.
For untrusted code, a VM or container is still the answer.

## Safety

- **Nothing irreversible.** No push, deploy, deletions outside the project, purchases or messages.
  Such steps land in "Waiting for you" in the log. The one exception is opt-in: with `deliver=pr` the stop pushes
  the run's own branch and opens a draft pull request (never merged, never another branch).
- **Commit signing never stalls a run.** If your key asks for a passphrase, a touch or an approval at every
  commit, `sign=auto` (the default) makes the run's commits unsigned with `-c` options per command (your git config is
  never changed) and says so: "The run's commits are not signed: your key asks for confirmation. Sign them when you
  merge: a signed squash merge, or `git rebase --exec "git commit --amend --no-edit -S" <start tag>`."
- **Rollback and branch.** Autopilot first creates and switches to the branch `autopilot/YYYYMMDD-HHMM`,
  commits your uncommitted changes to *tracked* files there as "State before autopilot" (untracked files
  are never committed; they are listed under "Waiting for you"), then tags `autopilot-start-…`. Your
  original branch is untouched; your uncommitted work is preserved as the first commit of the autopilot
  branch. Each step afterwards is its own local commit of only the files autopilot changed (never
  `git add -A`). Autopilot never runs `git init` in your home directory or a filesystem root. When the run ends, the
  review packet names the ways out, non-destructive first: merge the run's branch into the branch you started from
  (`git switch <yours>` · `git merge autopilot/…`), or go back to your branch and keep the run's branch for later; a
  `git reset --hard` to the start tag is the last resort.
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
  the agent's completion notice wakes the session up (background shells such as a dev server do not count). In a
  headless session (`claude -p`, the Agent SDK) the process would exit instead, so there the stop is blocked: the model
  is told to collect the agent in the foreground, and such stops count toward the spin limit.
- **Denial breaker (opt-in; not measured in Arena, off by default).** Every deny of autopilot's own guards (the
  flag guard, the task gate) is counted in `.claude/autopilot/.denials`; the review packet shows
  "Guard denials: N (by guard)" and each flight line its `denials`. With `denial_breaker=on`, from the 3rd denial in a
  row for the same reason (within 10 minutes) or the 20th of a run, the deny reason gains one sentence: stop retrying
  variants, park the item under "Stuck" in the log and move on (in a task: set `status=waiting` and tell you); the
  Stop hook reminds once. A deny never turns into an allow. A new run or task starts the count again.
- **Scoped.** The hook never pulls another session into autopilot; it holds only the owning session — and, at most twice, a turn whose own prompt was your explicit autopilot command but which ended without starting (sure start).
  If the flag has no owner (no session id was available, e.g. the skill was uploaded to claude.ai), it binds only a session
  whose own tool call wrote the flag's random nonce (reading the flag is not enough). It reads a few small state files, never executes
  their content and never touches the network. See [SECURITY.md](../SECURITY.md).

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
watch get past it. See [SECURITY.md](../SECURITY.md) for the exact threat model. It needs the plugin install.

## Limitations

- Activation: an explicit command (`enable autopilot`, `/autopilot`, «включи автопилот», also with a duration such
  as "for 3 hours" or "until 20% of the weekly limit", and "autopilot for 3 hours" without a verb) is recognised by a prompt hook, which holds the turn until the
  start has run. Other phrasings, a clock time ("until 8 am") included, are left to Claude reading the skill
  description: very reliable, but an instruction, not a lock. A wrong start is obvious ("Autopilot is on") and stoppable (Esc → stop).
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
| Start refused: "a guard failed its probe" | A safety guard of the plugin could not run or did not stop its test input, so the run would go unguarded. Do what the `Fix:` part says (usually `claude plugin update autopilot@vobank` and a restart of Claude Code); `/autopilot:doctor` shows each guard |
| Hook fires twice | Remove the `autopilot-stop.sh` entry from `~/.claude/settings.json` when using the plugin (autopilot does this itself on start) |
| Start refused: `.claude/autopilot` "is a symbolic link or junction" | The old v1 setup linked one project's state into a parent folder; the plugin never works through a link. Open Claude Code in the project folder the message names, or remove only the link. Moving from v1: [docs/migrate-to-plugin.md](../docs/migrate-to-plugin.md) |
| Start refused: "commit signing did not finish within 45 s" | Your commits are signed with a key that waits for a touch or a passphrase (a hardware key, pinentry). The start stops after 45 s and puts your branch back. Sign with a key that needs no touch in this repository, or `git config commit.gpgsign false` here |

## Uninstall

Say `remove autopilot completely` (the steps live in
[`skills/autopilot/references/uninstall.md`](../skills/autopilot/references/uninstall.md)), or manually:

1. If you turned on the phone server's login autostart (`--autostart on`), turn it off first:
   `python3 <plugin folder>/server/autopilot_remote.py --autostart off` (the folder is under
   `~/.claude/plugins/cache/`, in `autopilot-remote/<version>/`). If the plugin is already gone, delete exactly its
   entry: Windows, the value `VobankAutopilotRemote` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`
   (`reg delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v VobankAutopilotRemote /f`); macOS,
   `~/Library/LaunchAgents/com.vobank.autopilot-remote.plist` (`launchctl unload -w` it, then delete it); Linux,
   `~/.config/systemd/user/autopilot-remote.service` (`systemctl --user disable autopilot-remote.service`, then delete
   it) or `~/.config/autostart/autopilot-remote.desktop`. Leave any entry that does not run `autopilot_remote.py`.
   Then `claude plugin uninstall autopilot@vobank` (and `/plugin uninstall autopilot-panel@vobank` /
   `/plugin uninstall autopilot-remote@vobank` if you installed them, before removing the marketplace).
2. Remove any `autopilot-stop.sh` entry from `hooks.Stop` in `~/.claude/settings.json`.
3. `statusLine` in `~/.claude/settings.json`: only if its current `command` runs `autopilot-statusline.sh` (a status
   line of your own stays untouched): if `~/.claude/hooks/autopilot-statusline-orig.sh` exists, put its text back as
   the `command`; otherwise remove `statusLine`. (`install.sh --uninstall` / `install.ps1 --uninstall` apply exactly this
   rule when you uninstall `autopilot`, with Python 3.) In a project's `.claude/settings.local.json`, remove a `statusLine` that runs
   `autopilot-statusline.sh` (the project's own line, if it was replaced, is in
   `.claude/autopilot/originals/statusline-local.txt`: put it back as the `command`).
4. In each project where `.claude/autopilot/block-cap-set` exists, remove `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` from that
   project's `.claude/settings.local.json`.
5. Delete under `~/.claude` (that is `$CLAUDE_CONFIG_DIR` when it is set):
   - `hooks/autopilot-*`, `autopilot-usage`, `autopilot.conf`, `autopilot-remote.json`, `autopilot-remote/`
   - `autopilot-taint/` (taint records); `autopilot-agents/` (the agent guard's launch records); `autopilot-daybase`, `autopilot-lastseen`, `autopilot-other` (markers the Stop
     hook writes)
   - `autopilot-present`, `autopilot-five-cap` and `autopilot-week-stop` (only if you made them)
   - `autopilot/` (approved and pending lessons); `autopilot-canary/` (sealed reviewer-canary files; normally removed
     after each round)
   - `autopilot-pending/` (sure-start records), `autopilot-stopreq/` (your recorded switch-off requests),
     `autopilot-pace-override/` (your recorded "use it all" for one window), `autopilot-unlockreq/` (your recorded
     "yes-yes-yes" weekly unlocks),
     `autopilot-projects/`, `autopilot-runs/` and `autopilot-task-tokens/` (records the start helpers and hooks write)
   - `autopilot-untrusted/` (state moved out of projects at their first 2.3.0 start: it may hold your only copy of an old
     log, so look before deleting it)

Project state (`.claude/autopilot/`, `autopilot-start-*` tags, `autopilot/*` branches) is left alone unless you ask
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
hooks/hooks.json                   registers the Stop hook, StopFailure, the SessionStart re-anchor (compact|resume),
                                   the taint guard (Pre/Post/UserPromptSubmit), the flag guard, the task gate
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

See [CONTRIBUTING.md](../CONTRIBUTING.md). Releases: bump the version in `.claude-plugin/plugin.json`,
`SKILL.md`, the script headers and `CHANGELOG.md` (the tests check they agree), then
`git tag vX.Y.Z && git push origin vX.Y.Z` (only that tag: `--tags` would also push the local `autopilot-start-*` rollback tags) — CI tests and publishes `autopilot.zip`.

How this family was built, by whom, and what broke along the way: [docs/how-it-was-built.md](../docs/how-it-was-built.md).
