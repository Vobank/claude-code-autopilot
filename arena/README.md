# Autopilot Arena

A public, long-horizon benchmark skeleton: does Claude Code with autopilot finish small real projects
better than Claude Code without it? It complements [`evals/`](../evals/README.md), which checks single
behaviours (activation, design-before-code) in minutes; the Arena scores finished work.

**Status: a skeleton.** Three tasks, tooling and tests exist; no results are published. Do not quote a
number until a configuration has n >= 5 scored runs (the report marks fewer as "not publishable").

## Method

1. **Seeded repositories.** Each task (`arena/tasks/<id>/`) has `prompt.md` (the only instruction the agent
   gets), `seed/` (a small starter repo with stubs), `hidden/` (acceptance tests) and `meta.json`.
2. **Hidden tests, written blind.** They are written from the prompt alone, before any run, and test only
   behaviour the prompt specifies (an under-specified test is a bug in the task). `arena/reference/<id>/`
   holds a known-good solution used only to prove the tests are passable; it is never given to an agent.
3. **Two arms.** `with`: the plugin is loaded (`--plugin-dir`) and the prompt starts with "Enable autopilot."
   `without`: same prompt, no plugin. Disable any user-level autopilot install for the `without` arm.
4. **n >= 5 per configuration** (task x arm x model), a fresh workspace each time. Runs vary; report the
   mean and spread, not the best run.
5. **Scoring.** Primary: fraction of hidden tests passed. Also recorded: wall time and total tokens
   (input + output + cache) from the `claude -p --output-format json` result, and cost when reported.

## Anti-leak rules

- Hidden tests are never in the agent's workspace: `score` copies the workspace to a temp folder and adds
  the tests there; `prepare` and `run` refuse a workspace that contains any hidden file (by content) or a
  `hidden` folder.
- The prompt is stored beside the workspace (`run.json`, `prompt.md`), not inside it.
- Reference solutions and hidden tests live outside `seed/`. Do not run the agent from the repository root.
- Never edit a task after seeing results from it; add a new task id instead.
- The agent has network access in a real run; tasks use the standard library only and nothing to look up.

## Usage

```bash
python tools/arena.py list
python tools/arena.py prepare todo-cli --arm with --repeat 5      # prints run directories
python tools/arena.py run <run-dir>                               # dry run: prints the command
python tools/arena.py run <run-dir>... --model sonnet --i-accept-cost     # real, PAID sessions (cap $20)
python tools/arena.py score <run-dir>
python tools/arena.py report [--json]
```

Runs live under `$TMP/autopilot-arena` (override with `--root`). A real run starts `claude -p` in the
workspace with `acceptEdits` and `Bash,Read,Write,Edit,Glob,Grep` allowed. Review the command first.

## Cost control (hard stop)

- `--total-cap-usd` (default 20; cap + `--max-budget-usd` above 30 is refused, so at most 27 with the default per-run 3) bounds the summed
  `total_cost_usd`. ONE global ledger in a durable folder, not %TEMP% (Windows `%LOCALAPPDATA%/autopilot-arena/ledger.json`, else
  `${XDG_STATE_HOME:-~/.local/state}/autopilot-arena/ledger.json`), under an exclusive lock file with a
  `ledger.json.created` marker beside it (a missing ledger with the marker present stops the run);
  `ARENA_LEDGER` is honoured only with `ARENA_TEST=1` (tests); every paid run prints the ledger path and
  spent/cap is shared by every `run` process whatever `--root` is.
  Spend is a union by run (root, name): each run counts the larger of its ledger entries and its `result.json`
  cost, over every root the ledger has seen; a missing or malformed ledger never resets it to 0 (with result files present and no ledger, it
  stops and says how to rebuild). A run that costs more than its budget is recorded and stops the batch;
  Ctrl-C kills the child's process tree and records the run as unknown (stop).
- Before each paid run the budget `min(--max-budget-usd, cap - spent)` (default per run 3) is reserved in the
  ledger and always passed to `claude --max-budget-usd`; in-flight runs count as their reserved budget, so
  parallel processes cannot overshoot the cap together. A run is refused at the cap.
- Unknown cost = stop: if a result has no parsable, finite, non-negative `total_cost_usd`, or an earlier
  run's cost is missing, the batch stops and nothing more is started until you check the billing page and
  fix the ledger by hand. A crashed run leaves its reservation in the ledger (counted, conservative). Limit: deleting the whole `autopilot-arena` folder (ledger and marker) and all run roots is indistinguishable from a first-ever run and resets the guard to $0 - the guard protects against mistakes, not against wiping it; your billing page is the ground truth.
- Paid runs need `--i-accept-cost` and `--model` (recorded in `run.json`; `report` groups by model).
  Dry run is the default and touches nothing.

## What a real run can touch

The `with` arm gets a per-run temporary copy of the plugin's own files only (`.claude-plugin`, `agents`,
`hooks`, `scripts`, `skills`), never `arena/` (hidden tests, reference answers). Each `claude` process runs
with a temporary `HOME` and `CLAUDE_CONFIG_DIR`, so it does not see your settings or credentials; that also
means it has no login: use an API key in the environment (your own choice and bill) or pass
`--use-real-config` to use `~/.claude`. With `--use-real-config` (and in any case for Bash) the agent runs
with `acceptEdits` and unsandboxed Bash **with your user's access** to files and network. Run the Arena in
a VM or disposable sandbox user. The `score` step runs model-written code on the host (in a copy, with a
timeout; the whole process tree is killed on timeout, `taskkill /T /F` on Windows), so the same advice
applies. Credentials are never copied.

## Reading results

`report` lists, per model, task and arm: n (runs with both `result.json` and a valid score), errors
(harness/score crashes, kept apart and never counted as 0 passed), mean, stdev, min, max of the score, mean
wall time and tokens, total and per-run cost. A hidden-test timeout is a real failure (score 0).

## Tasks

| id | what | hidden tests |
|---|---|---|
| `todo-cli` | CLI todo app with JSON persistence | 9 |
| `rate-limiter` | token-bucket library, fake clock, thread safety | 9 |
| `md2html` | Markdown subset to HTML | 10 |

## Limitations

Tiny tasks finish fast, so autopilot's hours-long loop is barely exercised; add larger tasks before
drawing conclusions about long-horizon work. Hidden tests measure behaviour, not code quality or
architecture (use the `evals/` judge for that). Windows has no Bash sandbox in `claude plugin eval`, which
does not affect this tool.
