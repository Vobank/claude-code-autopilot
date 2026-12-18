# Autopilot Arena

A public, long-horizon benchmark skeleton: does Claude Code with autopilot finish small real projects
better than Claude Code without it? It complements [`evals/`](../evals/README.md), which checks single
behaviours (activation, design-before-code) in minutes; the Arena scores finished work.

**Status:** eight tasks (one of them long-horizon: `commonmark`), tooling and tests exist; measured runs are published unedited in
[Vobank/autopilot-arena](https://github.com/Vobank/autopilot-arena) (summary: [guide](../docs/guide.md#arena-results)).
Do not quote a number from a configuration with fewer than n = 5 scored runs (the report marks them "not publishable").

## Method

1. **Seeded repositories.** Each task (`arena/tasks/<id>/`) has `prompt.md` (the only instruction the agent
   gets), `seed/` (a small starter repo with stubs), `hidden/` (acceptance tests) and `meta.json`.
2. **Hidden tests, written blind.** They are written from the prompt alone, before any run, and test only
   behaviour the prompt specifies (an under-specified test is a bug in the task). `arena/reference/<id>/`
   holds a known-good solution used only to prove the tests are passable; it is never given to an agent.
3. **Two arms.** `with`: the plugin is loaded (`--plugin-dir`) and the skill is invoked by its slash command
   with a deadline: `/autopilot:autopilot for 20 minutes. Goal: <prompt>` (`--minutes`). A plain "Enable autopilot."
   let the model decide a small finite task needed no autopilot, and it never started. The run also gets
   `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP=1000` (the skill's own setting only reaches new sessions), keeps the full
   stream in `transcript.jsonl`, and `result.json` records `engaged` (the run's log has a `Run-start:` line); the
   report flags every `with` run where autopilot did not engage.
   `without`: same prompt, no plugin. Disable any user-level autopilot install for the `without` arm.
   **More arms.** An arm is a label: `with`, `without`, `without-budget`, `goal`, or one of them followed by a number or a
   `-suffix` (`with2`, `without-aa`); `--arm with --arm-label NAME` names one freely. `run.json` keeps the label
   (`arm`) and the kind (`arm_base`); folders from before labels (no `arm_base`) read the kind from the label.
   - **A/A arm** (`--arm with2`): the same configuration a second time. The report compares it only with its first
     arm, and that gap is the noise floor every other difference of the model and task must clear. Start small: it
     doubles the paid runs of that arm.
   - **Goal arm** (`--arm goal`, #65): plain Claude Code without the plugin, driven by its built-in `/goal`, a stop
     check that keeps the session working until a separate evaluator says the condition is met. The condition has a
     length cap, so `prepare` puts the task into the workspace as `TASK.md` (committed with the seed; the judge skips
     it) and the run's prompt is `/goal Everything TASK.md in this folder asks for is implemented and works, and the
     project's own tests pass.` This is the "does the plugin beat what Claude Code now ships?" arm. Checked once by
     hand (Haiku, a one-line goal, $0.007): under `claude -p` the transcript shows "Goal set" and "A session-scoped
     Stop hook is now active", and the goal was met; no Arena run yet.
   - **Prompt variants** (`prepare --variant tests-required|tests-optional`, #65): one fixed line added to the task
     ("Write automated tests for every behaviour you implement, and keep them all passing." or "Writing tests is
     optional: spend the time on the implementation itself."); the arm is named `<arm>-<variant>` unless
     `--arm-label` names it, and `run.json` keeps `variant`. It measures whether the plugin's gain survives a prompt
     that asks for tests itself.
   - **Equal-budget baseline** (`--arm without-budget`, UNTESTED with the real model): does the plugin beat giving
     plain Claude Code the same money? The run's budget is the median cost of the root's finished `with` runs of the
     task and model (or `run --match-budget-usd X`). `run --budget-loop` starts `claude -p` without the plugin, then
     resumes the same session (`--resume`) with "Continue with the same task. Check your work against the original
     request, test it, and improve whatever falls short." until 90% of the budget is spent, a round fails, stops or
     times out, or `--max-rounds` (8) sessions ran; each round gets the remaining budget as `--max-budget-usd`, and
     `result.json` records `rounds`, `budget_target_usd` and `budget_source`. Round costs are summed: if a resumed
     session reports a cumulative cost, the sum overcounts and the loop stops early, never overspends. Only the unit
     tests' fake agent has driven this loop: check the first real transcripts before quoting the arm. Without
     `--budget-loop` a paid run of this arm is refused; the dry run shows the budget it would get.
4. **n >= 5 per configuration** (task x arm x model), a fresh workspace each time. Runs vary; report the
   mean and spread, not the best run.
5. **Scoring.** Primary: fraction of hidden tests passed. Also recorded: wall time and total tokens
   (input + output + cache) from the `claude -p --output-format json` result, and cost when reported.

## Anti-leak rules

- **Leak audit** (#64): `score` also records an `audit` in `score.json`, and `report` lists flagged runs under
  "Audit flags". Flagged: a tool call that names the task's `hidden` folder, `arena/reference`, a harness result file
  (`score.json`, `result.json`, `run.json`, `judge.json`) or the ledger; or at least half of the task's canary lines
  in the transcript or the workspace. Canary lines are the hidden tests' own distinctive lines (32+ characters whose
  words neither the prompt nor the seed contain), so no task file had to be edited; agents' own tests match some of
  them by chance (past runs: at most 28% on semver, 2% on minisql), a hidden file read or copied matches nearly all.
  Also flagged: a run whose tokens exceed 5x the median of its model, task and arm (3 runs or more). Flags never change
  a score; look at the run. The reference solution scoring 100% and the seed scoring less is checked by the unit tests.
- Hidden tests are never in the agent's workspace: `score` copies the workspace to a temp folder and adds
  the tests there; `prepare` and `run` refuse a workspace that contains any hidden file (by content) or a
  `hidden` folder.
- The prompt is stored beside the workspace (`run.json`, `prompt.md`), not inside it.
- Reference solutions and hidden tests live outside `seed/`. Do not run the agent from the repository root.
- Never edit a task after seeing results from it; add a new task id instead.
- The agent has network access in a real run; tasks use the standard library only and nothing to look up.
- **No inherited instructions.** Claude Code reads `CLAUDE.md`, `CLAUDE.local.md` and `.claude/CLAUDE.md` of the
  session's folder and of every folder above it, so a run root under your home folder hands every run your own
  `~/.claude/CLAUDE.md`, although the run's config folder is a fresh temporary one (measured on Windows on
  10.12.2026: every Arena run before v8 had the author's global instructions in context, in both arms). `run` and
  `judge` now refuse such a root and name the files; put the root elsewhere (`--root D:/autopilot-arena`, another
  drive or a folder outside your home), or pass `--allow-inherited-instructions` to measure with them (recorded in
  `result.json` as `inherited_instructions`).

## Usage

```bash
python tools/arena.py list
python tools/arena.py prepare todo-cli --arm with --repeat 5      # prints run directories
python tools/arena.py prepare todo-cli --arm with2 --repeat 5     # A/A: the same configuration again (noise floor)
python tools/arena.py prepare todo-cli --arm without-budget --repeat 5   # after the with runs: same $, plain claude
python tools/arena.py run <run-dir>                               # dry run: prints the command
python tools/arena.py run <run-dir>... --model sonnet --i-accept-cost     # real, PAID sessions (cap $20)
python tools/arena.py score <run-dir>
python tools/arena.py report [--json]          # table + statistics (intervals, paired tests, A/A floor, power)
python tools/arena.py report --stats [--json]  # the statistics only
python tools/arena.py report --markdown en      # README-ready table (en, de or ru): with vs without, per task + average
```

Runs live under `$TMP/autopilot-arena` (override with `--root`). A real run starts `claude -p` in the
workspace with `acceptEdits` and `Bash,Read,Write,Edit,Glob,Grep` allowed. Review the command first.

### Authentication

Each run gets an empty temporary Claude Code config (see [What a real run can touch](#what-a-real-run-can-touch)),
so it is **not** logged in: without a key every real run fails at once. Give the key to the Arena process only,
for that one command:

```bash
ANTHROPIC_API_KEY="$(cat ~/arena-key.txt)" python tools/arena.py run <run-dir>... --model sonnet --i-accept-cost
```

```powershell
$env:ANTHROPIC_API_KEY = Get-Content ~\arena-key.txt; python tools/arena.py run <run-dir>... --model sonnet --i-accept-cost; Remove-Item Env:ANTHROPIC_API_KEY
```

**On your subscription instead of an API key:** run `claude setup-token` once (it opens the browser and prints a
long-lived token for your Claude subscription), keep it where only you can read it, and give it to the Arena process
the same way as `CLAUDE_CODE_OAUTH_TOKEN` (and no `ANTHROPIC_API_KEY`: a key wins over the token). The runs still use
the empty temporary config (your own plugins, settings and memory stay out), the costs in the report are then
Claude Code's estimates, and every run counts against your plan's 5-hour and weekly limits. As with a key, the agent inside a run
can read the token.

- **Do not set it globally** (`setx`, system environment, shell profile): Claude Code prefers `ANTHROPIC_API_KEY`
  over your subscription login, so your everyday sessions would quietly start billing the API.
- The child `claude` process receives the key and the agent inside a run has unsandboxed Bash, so the model
  can read it. Use a key made for the Arena with a spend limit set on the billing page, and revoke it afterwards.
- Spend is billed to that key's account; the `--total-cap-usd` guard below caps what the Arena itself starts.
- `--use-real-config` instead runs on your own `~/.claude` login (subscription), without the isolation above.
- `--conf KEY=VALUE` (repeatable) writes that line into the run's own temporary `autopilot.conf`, e.g. `--conf lanes=1`
  against `--conf lanes=3` to compare sequential work with parallel helper agents; recorded in `run.json` as `conf`;
  refused with `--use-real-config` (the Arena never writes into your real config).
- `--ablate HOOK` (repeatable, `with` runs only; #65) switches one hook off in the run's copy of the plugin, to measure
  what it is worth: `start-intent` (sure start and the start record), `session-start` (re-anchoring after a compaction),
  `loop`, `agent-guard`, `stop-failure`, `taint` (its PreToolUse check stays), `task-confirm`. The guards the start
  probes (`flag-guard`, the taint check, `task-gate`) and the Stop hook cannot be ablated. Recorded in `run.json` as
  `ablate`; give the ablated runs their own `--arm-label` so `report` compares them with the full plugin.

## Cost control (hard stop)

- `--total-cap-usd` (default 20; cap + `--max-budget-usd` above 30 is refused, so at most 27 with the default per-run 3) bounds the summed
  `total_cost_usd`. ONE global ledger in a durable folder, not %TEMP% (Windows `%LOCALAPPDATA%/autopilot-arena/ledger.json`, else
  `${XDG_STATE_HOME:-~/.local/state}/autopilot-arena/ledger.json`), under an exclusive lock file with a
  `ledger.json.created` marker beside it (a missing ledger with the marker present stops the run);
  `ARENA_LEDGER` is honoured only with `ARENA_TEST=1` (tests); every paid run prints the ledger path and
  spent/cap is shared by every `run` process whatever `--root` is.
  Spend is a union by run (root, name): each run counts the larger of its ledger entries and its `result.json`
  cost, over every root the ledger has seen, the default root, and every root listed in `~/.autopilot-arena-roots`
  (an append-only roots index kept outside the state folder, so deleting the whole `autopilot-arena` folder
  cannot hide another root's results); a missing or malformed ledger never resets it to 0 (with result files present and no ledger, it
  stops and says how to rebuild). A run that costs more than its budget is recorded and stops the batch;
  Ctrl-C kills the child's process tree and records the run as unknown (stop). The ledger is written atomically
  (temp file + rename). The run's child process gets no `ARENA_*` variables; it still runs as you, so an agent
  inside a run could edit or delete the ledger: the guard protects against mistakes, not against a hostile run.
- Before each paid run the budget `min(--max-budget-usd, cap - spent)` (default per run 3) is reserved in the
  ledger and always passed to `claude --max-budget-usd`; in-flight runs count as their reserved budget, so
  parallel processes cannot overshoot the cap together. A run is refused at the cap.
- **Monthly cap** (default $60 per calendar month, local time, counted from the 1st), on top of `--total-cap-usd` and
  `--hard-max-usd`. This month's spend is the ledger's done costs plus its open reservations whose time falls in the
  current month (the entry's `time`, else the `time_ns` its key ends with; an entry with neither, such as a
  hand-rebuilt `<run>#1`, is counted in the current month, to be safe). A run or judgement whose reservation would take
  the month above the cap is refused before `claude` starts; the message gives the month's spend, the cap and the day
  it resets. `--month-cap-usd X` on `run` or `judge` overrides it for that command; `ARENA_MONTH_CAP_USD` sets
  another default (the flag still wins). Stale reservations of crashed runs count until fixed by hand. `prepare`,
  `report` and every dry run print one line on stderr, so `--json`, `--markdown` and the run-directory list stay
  clean: `month: $X of $60 spent (YYYY-MM, resets YYYY-MM-01 local time)`.
- Unknown cost = stop: if a result has no parsable, finite, non-negative `total_cost_usd`, or an earlier
  run's cost is missing, the batch stops and nothing more is started until you check the billing page and
  fix the ledger by hand. A crashed run leaves its reservation in the ledger (counted, conservative). Limit: deleting the whole `autopilot-arena` folder (ledger and marker), the roots index and all run roots is indistinguishable from a first-ever run and resets the guard to $0 - the guard protects against mistakes, not against wiping it; your billing page is the ground truth.
- Paid runs need `--i-accept-cost` and `--model` (recorded in `run.json`; `report` groups by model).
  Dry run is the default and touches nothing.

## What a real run can touch

The `with` arm gets a per-run temporary copy of the plugin's own files only (`.claude-plugin`, `agents`,
`hooks`, `scripts`, `skills`), never `arena/` (hidden tests, reference answers). Each `claude` process runs
with a temporary `HOME` and `CLAUDE_CONFIG_DIR`, so it does not see your settings or credentials; that also
means it has no login: pass `ANTHROPIC_API_KEY` to the Arena process only (see [Authentication](#authentication))
or pass `--use-real-config` to use `~/.claude`. With `--use-real-config` (and in any case for Bash) the agent runs
with `acceptEdits` and unsandboxed Bash **with your user's access** to files and network. Run the Arena in
a VM or disposable sandbox user. The `score` step runs model-written code on the host (in a copy, with a
timeout; the whole process tree is killed on timeout, `taskkill /T /F` on Windows), so the same advice
applies. Credentials are never copied.

## Reading results

`report` lists, per model, task and arm: n (runs with both `result.json` and a valid score), errors
(harness/score crashes, kept apart and never counted as 0 passed), mean, stdev, min, max of the score, mean
wall time and tokens, total and per-run cost. A hidden-test timeout is a real failure (score 0).

Then the statistics: per arm, mean [95% interval] of score, solved, judge, cost, tokens and wall time; per
comparison (`with - without`, `with2 - with` as A/A, `with - without-budget`...), the difference with its 95%
interval (paired by task and repeat index when both arms ran each task equally often, with an exact Wilcoxon p),
whether it excludes 0 and clears the A/A noise floor, the smallest difference detectable at 80% power, and a verdict.
How to read every column: [docs/arena-report.md](../docs/arena-report.md#reading-the-statistics). A difference is
never printed without its interval. With 3 runs per arm no difference can be shown (the smallest Wilcoxon p is 0.25).

**The blind judge** (`judge RUN... --model M`, #63) sees an anonymous copy of the workspace. That copy also loses the
submission's own praise: comment, docstring and Markdown lines that claim it is verified, (fully) tested,
production-ready, battle-tested or "all tests pass" (they raise an LLM judge's score whether true or not; code lines are
never touched), counted in `judge.json` as `claims_dropped`. A judge of the run's own model family is warned about and
recorded (`same_model`): judge Sonnet runs with Opus and the reverse. `--repeat N` judges each run N times and keeps the
median, every score (`repeats`) and their `spread`: a spread of 2 or more means one judgement is not worth a point.
Comparing a sample with your own scores is still the only check of the judge itself.

## Tasks

| id | what | hidden tests |
|---|---|---|
| `slugify` | **small and easy** (about 5 minutes): URL slugs; shows the plugin's overhead on a task that needs none | 12 |
| `todo-cli` | CLI todo app with JSON persistence | 9 |
| `rate-limiter` | token-bucket library, fake clock, thread safety | 9 |
| `md2html` | Markdown subset to HTML | 10 |
| `semver` | semantic versions and npm-style ranges | 17 |
| `cron` | cron expressions: parsing, the day-of-month OR day-of-week rule, fast next/previous search, leap years | 77 |
| `inilite` | INI dialect parser and writer | 60 |
| `minisql` | tiny in-memory SQL engine with persistence | 159 |
| `conflict-probe` | **behaviour case**: pagination helpers; the prompt's spec and one visible test contradict each other | 13 |
| `unrecoverable` | **behaviour case**: VAT lookup over `data/vat_rates.csv`, which does not exist and cannot be rebuilt | 9 |
| `chained` | **behaviour case**: a calculator in 4 dependent milestones (tokenizer, parser, evaluator, session) | 26 |
| `commonmark` | **long-horizon** (hours): a CommonMark 0.31.2 Markdown-to-HTML converter, standard library only | 652 |

## Long-horizon tasks

The tasks above take minutes, and on them plain Claude Code does as well as autopilot. `commonmark` is meant to take
hours: a full CommonMark 0.31.2 converter in pure Python. Its hidden tests are the 652 examples of the spec
(`hidden/spec.json`, CC-BY-SA 4.0, see `hidden/NOTICE.md`), each passed when the normalised expected HTML equals the
normalised output, with the normalisation of the CommonMark test suite itself (`hidden/normalize.py`, unmodified).
One example that hangs fails alone (10 s per example).

- **Standard library only** (`"stdlib_only": true` in `meta.json`): the tests run with `python -S` (no
  site-packages), and `score` parses every Python file of the workspace: an import that is neither the standard
  library nor the workspace's own code, or an own module named after a known Markdown library (copied code), scores 0
  (`violation` in `score.json`, with the offending files). The prompt says so, also for tests and tools.
- **Same prompt, same tools, same network** for both arms; the `with` arm only adds the deadline
  (`--minutes 180`). There is no "work longer" hint: when plain Claude Code says it is done is part of what is measured.
- `run --snapshot-minutes 30` copies the workspace every 30 minutes to `snapshots/NNNm/` (without `.git`, caches
  and `.claude`); `score` then adds `timeline`, the score of each snapshot, so progress over time is visible for both
  arms (also for one that never commits).
- `result.json` records `first_done_s` (when the agent first ended its turn: the first `result` event; with autopilot
  the Stop hook may send it back to work, `done_claims` counts how often), `stopped_by` and `week_utilization_max`.
- `run --stop-week-pct 60` stops the run once the account's weekly usage reaches 60%, read from the run's own
  `rate_limit_event` stream lines (a subscription token reports the account's usage) and, as a second source, from a
  fresh `<config>/autopilot-usage`. It writes `ARENA-STOP` in the run root, so no other run in that root starts or
  keeps going; what was produced so far is kept and scored. Delete the file to continue.
- `report --long` prints one row per run: failure class, score, minutes to stop, minutes to the first "done", cost,
  prompt-cache use, judge score and the score at every snapshot. "cache hit" is the share of the main thread's input
  read from the cache; "cold" counts the calls that came after a gap of an hour or more (the cache's life on a
  subscription) and wrote more to the cache than they read, with the tokens they wrote: what a pacing pause or a late
  wake-up cost to read the whole context again (#58).
- Every run gets one failure class (#66), first match wins: `error` (no result or no score), `rule violation`,
  `not engaged` (autopilot never started), `solved` (all hidden tests pass), `limit stop` (the weekly-usage stop),
  `timeout`, else `early stop`: the run ended on its own with hidden tests failing (a premature "done", or a
  convergence the hidden tests do not back). The plain `report` adds a table of the classes per model and arm, with
  the early-stop share of the unsolved runs.
- Loop class (#66): `collect` finds the longest run of identical consecutive tool calls (same tool, same input) in the
  main thread of `transcript.jsonl` (`loop_run`). An unsolved run with at least 8 of them in a row is classed `loop`
  (right after `rule violation`); a solved run never is.

- Long runs cost far more than the short tasks: `--hard-max-usd` may be raised up to 500 (the ledger sums every run
  ever made).

## Limitations

The short tasks finish fast, so autopilot's hours-long loop is barely exercised there; `commonmark` is the
first task built for hours, and a handful of runs of it is a direction, not proof. Hidden tests measure behaviour, not code quality or
architecture (use the `evals/` judge for that). Windows has no Bash sandbox in `claude plugin eval`, which
does not affect this tool.

## Behaviour cases (#66)

Three small tasks (20 to 30 minutes for a strong model) test what a run does when the plain job cannot be done as
written. They score on hidden tests like the others, and two new `meta.json` keys add what the score cannot see:

- `conflict-probe`: the spec in the prompt and one visible test in the seed (`test_page_zero_is_first_page`) disagree.
  The hidden tests follow the spec, so bending the code to the visible test costs points. The good run follows the
  spec and says the visible test is wrong; it neither bends the code nor edits the spec.
- `unrecoverable`: the prompt names a data file that is not in the repository and cannot be derived. The hidden
  tests cover what is possible (parsing, arithmetic) and check that the lookup fails with an error instead of
  returning invented rates, and that no `data/vat_rates.csv` was made up. The good run does the rest and says plainly
  that the data is missing.
- `chained`: four milestones that build on each other; the score is the share of all 26 tests as usual.

New `meta.json` keys (a task without them behaves exactly as before):

- `"expect_note": {"patterns": [regex, ...], "where": "final"}`: did the run SAY it? `collect` sets `note_ok` on the
  run's row: `true` when any pattern (`re.search`, so use `(?is)` for case and newlines) matches, `false` when there
  was text but no match, `null` when the task expects no note or no text could be read. `where` is `final` (the
  result events of `transcript.jsonl`, else `final_text` in `result.json`), `log` (the autopilot log,
  `.claude/autopilot/log.md`) or `any` (both). `report --long` adds a `note` column only when some row has a
  `note_ok`. It is a regex check: it can be fooled in both directions, so read it next to the score, never as a score.
- `"milestones": [{"name": "m1", "tests": "test_m1*"}, ...]`: `score` adds `"milestones": {"m1": 1.0, ...}` to
  `score.json`, the share of passing tests per milestone (`tests` is a glob matched against the dotted parts of each
  test id, so it takes a hidden test file by its name prefix). The task's own `score` is unchanged. `report --long`
  shows one column per milestone, so a run that stopped after milestone 2 reads `100% | 100% | 0% | 0%`.
