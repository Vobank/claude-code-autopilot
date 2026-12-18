# Autopilot Arena: effectiveness report

**<!-- ARENA:HEADLINE -->**

Run on <!-- ARENA:DATE --> with model <!-- ARENA:MODEL -->. Total spent: <!-- ARENA:COST -->.

In the Arena, the same Claude Code model builds three small projects twice: once with the
autopilot plugin and once without it. Each result is scored by hidden acceptance tests that the
model never sees. This report compares the share of those tests passed by each arm.

## Results

<!-- ARENA:TABLE -->

How to read it:

- **Score** is the share of hidden tests a run passed, in percent. A hidden-test timeout counts as a failure (score 0).
- **±** is the standard deviation over runs of the same configuration.
- **Difference** is `with` minus `without`, in percentage points (not percent), followed by its 95% interval in
  brackets (see "Reading the statistics"). An interval that includes 0 means no difference was found.
- **Cost** is the model spend per run, as reported by `claude -p`.
- A configuration with fewer than 5 scored runs is marked "not publishable"; do not quote it.

## Reading the statistics

`python tools/arena.py report` prints the table, then a statistics section (`report --stats` prints only that,
`report --stats --json` as JSON). It covers every model and task, and all tasks together:

- **Per arm:** mean [95% interval] and n for `score` (share of hidden tests passed), `solved` (share of runs that
  passed every hidden test), `judge` (quality, overall / 10), `$/run`, `tokens` and `wall s`. The intervals are
  Student t intervals, clipped to the metric's range. `solved` is a proportion of runs and uses the Wilson interval.
- **Per comparison** `B - A` (for example `with - without`): the difference with its 95% interval. A difference is
  never printed without one ("[no interval]" when an arm has fewer than 2 runs, or the values do not vary at all).
  - **Paired** when both arms have the same number of scored runs (2 or more) of every task compared. Runs are matched
    by task and repeat index. The interval is a paired t interval of the mean pair difference (per task, then
    averaged over tasks with Welch-Satterthwaite degrees of freedom). Runs with the same repeat index share nothing,
    so the pairing only blocks by task. `p` is the exact two-sided Wilcoxon
    signed-rank p-value.
  - **Unpaired** otherwise: a Welch t interval, and no `p`; for `solved` on one task Newcombe's interval, over
    several tasks Welch on the 0/1 values per task (pooled counts let the task mix pose as an arm effect).
  - Over all tasks the difference is the mean of the task differences.
- **excl. 0:** whether the interval excludes 0.
- **A/A floor:** when the same configuration ran twice (an A/A arm: `prepare TASK --arm with2`, see
  [`arena/README.md`](../arena/README.md)), the gap between those two arms is the noise floor of that model and task.
  `beyond` means the whole interval lies outside ± the floor; `within` means the difference could be noise of the
  setup itself. An A/A comparison whose interval excludes 0 says the setup drifts: fix that before trusting any
  other difference.
- **80% power: detectable:** the smallest true difference this n and the observed spread would detect with 80%
  power at two-sided alpha 0.05 (normal approximation: 2.80 x the standard error). When it is larger than the gap you
  care about, the run is too small; the verdict then also says roughly how many runs per arm would detect the
  observed gap.
- **verdict:** `distinguishable` only when the interval excludes 0, a paired comparison has p < 0.05, and the
  interval clears the A/A floor when there is one. With 3 pairs the smallest possible Wilcoxon p is 0.25 (5 pairs:
  0.0625; 6 pairs: 0.031), so 3 runs per arm can never show a difference, however large it looks. (A percentile
  bootstrap was tried first: at 3-5 pairs its 95% interval covered the truth only 74-86% of the time.)
- **pass^3:** the chance that three runs in a row all solve the task, estimated without bias from n runs with c
  solved as C(c, 3) / C(n, 3) (shown from 3 runs on). It rewards consistency that the mean score hides: 4 of 5
  solved is 80% solved but 40% pass^3.
- **$ per solved run** (all the arm's known costs over its solved runs) and **score pts per $** (mean score in points
  over mean cost): a plugin that wins on score but costs more per solved run is not a free win.
- **Order in time:** `run --interleave` runs the given folders round robin over their arms (A B A B …) instead of
  arm after arm, so drift in the service during a batch falls on every arm alike.
- **Infra failures apart:** `retry-infra` finds runs that the service or the harness broke: an API error in the
  run's result or stderr (overloaded, 5xx, connection reset, usage limit reached), an exit before any model turn, or
  a run with no result at all. A timeout or a limit stop is a real result and is never retried. `--apply` prepares
  one rerun of each broken run with the same task and arm label (`run.json` gets `retry_of`), and marks the broken
  run `infra`. From then on `report` leaves it out of every figure and names it on stderr. A run whose grading broke
  (`harness:` in score.json) is graded again instead. Preparing is free; running the reruns is a normal paid `run`.

Result folders written before these statistics existed (`run.json` without `arm_base`) report the same way.

## Method

**What is compared.** The same model, the same prompt, the same per-run budget and timeout. The only
difference is the autopilot plugin: in the `with` arm it is loaded and the skill is started with
`/autopilot:autopilot for 20 minutes. Goal: <prompt>`; in the `without` arm there is no plugin. Every `with` run is
checked for engagement (its log has a `Run-start:` line); runs where autopilot did not start are flagged.

**Tasks.** Each task has a short prompt, a seeded starter repository and hidden tests.

| Task | What is built | Difficulty | Hidden tests |
|---|---|---|---|
| `todo-cli` | Command-line todo app with JSON persistence | easy (about 20 min) | 9 |
| `rate-limiter` | Token-bucket rate limiter library with an injectable clock and thread safety | medium (about 30 min) | 9 |
| `md2html` | Converter from a Markdown subset to HTML | medium (about 45 min) | 10 |
| `semver` | Semantic versions and npm-style ranges | hard (about 60 min) | 17 |
| `cron` | Cron expressions: parsing, the day-of-month OR day-of-week rule, fast next/previous search | hard (about 90 min) | 77 |

**How a run works.**

1. A fresh temporary workspace is created from the task's seed repository.
2. The agent runs as `claude -p` with an empty temporary Claude Code config (temporary `HOME` and
   `CLAUDE_CONFIG_DIR`), so it sees none of the user's settings. Edits are auto-accepted; the allowed tools are
   `Bash, Read, Write, Edit, Glob, Grep`.
3. The hidden tests were written blind, from the prompt alone, before any run. They check only behaviour the
   prompt specifies. They are never in the agent's workspace: scoring copies the workspace to a temporary
   folder and adds the tests there. A workspace that contains any hidden file is refused.
4. Reference solutions exist only to prove that the tests are passable and are never given to an agent.
5. The score is the share of hidden tests passed. Wall time, tokens and cost are recorded too.

**Repeats.** At least 5 runs per task and arm, each in a fresh workspace. The report gives mean and spread,
not the best run.

**Spending cap.** Before every paid run its budget is reserved in a global ledger and passed to
`claude --max-budget-usd`. The summed cost is bounded by `--total-cap-usd`; the batch stops at the cap and
whenever a cost is unknown. Ground truth is always the billing page.

**Quality and effectiveness.** Hidden tests measure behaviour only, so `arena.py judge RUN_DIR...` has a model rate the final workspace blind (architecture, tests, error handling, readability, docs, overall; 1-10; `judge.json`). The judge gets an anonymized snapshot under a random label (no `.git`, `.claude`, hidden tests or anything mentioning the plugin) and never sees the arm, model or run name. quality = overall / 10; effectiveness = (mean score x mean quality) / mean time to solve, shown relative to the `without` row of the same model and task (without = x1.0). Reading guide: x3 tokens (`x$`) must buy x5 effectiveness, x5 tokens must buy x10.

## Limitations

- **Small tasks.** These tasks take 20 to 45 minutes. Autopilot is built for hours-long work (architecture,
  vertical slices, reviews), so the Arena understates its long-horizon benefit.
- **One model.** Results hold for the model named above only and may differ for others.
- **Small n.** With 5 runs per configuration the uncertainty is wide; a few points of difference may be noise.
  The statistics section prints the smallest difference each comparison could detect.
- **Functionality only.** Hidden tests measure behaviour, not code quality, documentation or architecture.
- **Cost.** Autopilot does more work per task (planning, review, gates), so a run may cost more. The table
  shows the actual cost per run.
- **Model variance.** The model is not deterministic, and the agent has network access during a run.

## Reproduce

Warning: real runs are paid API sessions and the agent has unsandboxed Bash. Use a VM or a disposable user,
a key made only for the Arena with a spend limit, and revoke it afterwards. Do not set the key globally:
Claude Code prefers `ANTHROPIC_API_KEY` over your subscription login. See "Authentication" in
[`arena/README.md`](../arena/README.md).

```bash
python tools/arena.py prepare todo-cli --arm with --repeat 5       # also: --arm without; rate-limiter; md2html
ANTHROPIC_API_KEY="$(cat ~/arena-key.txt)" python tools/arena.py run <run-dir>... \
    --model sonnet --i-accept-cost --max-budget-usd 3 --total-cap-usd 90 --hard-max-usd 100
python tools/arena.py score <run-dir>                              # for every run directory
python tools/arena.py report --markdown en                         # the table above (en, de or ru)
```

The default total cap is $20 (at most $30 without `--hard-max-usd`); 30 runs at up to $3 each can
exceed it, so raise it deliberately as shown. Without `--i-accept-cost` the `run` command is a dry run.

## Raw data

Every run directory (under `$TMP/autopilot-arena` by default, or `--root`) contains `run.json`, `prompt.md`
and a `result.json` with the `claude -p` output, cost and score. These files contain no credentials and can
be published together with the report.
