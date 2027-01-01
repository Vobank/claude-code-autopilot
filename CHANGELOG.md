# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [SemVer](https://semver.org/).

## [Unreleased]

### Added

- Permissions profile (#120): decide once per project what a run may do, then it stops asking. The start asks three
  questions once (what it may do, which websites, what happens to anything else); `/autopilot:permissions
  careful|normal|full|off|key=value` and the panel's new gear change it. A `PermissionRequest` hook
  (`scripts/autopilot-permit.sh`) approves Claude Code's permission prompts inside the profile, only for the run's own
  session and never after untrusted content (taint); hard limits (elevation, inline code, push, publish, deploy,
  secrets, `.git`/`.claude`, anything outside the project) are never approved, and deny rules and the guards still win.
  Headless runs can now use what was granted instead of being denied. With edits allowed, the run's own
  `.claude/autopilot/log.md` (and `archive.md`, `task.md`) are approved too, which Claude Code asks about on every write
  (#93); its other protected paths (`.git`, `.husky`, `.npmrc`, `.pre-commit-config.yaml`, ...) stay yours. Approvals are logged in
  `.claude/autopilot/permits.jsonl`. Off until the user grants something: without a profile nothing changes.
- The phone app's project card has a **Permissions** section (#120): presets, one switch per row (a real switch,
  the whole row its target), websites and "anything else" as choices, and the approvals the run used. It writes the
  same profile through the new signed `GET`/`POST /api/permissions`; the server checks every value and never writes
  through a link. Presets keep the domain and MCP lists everywhere (hook, panel, phone).
- Craft rule in the skill and `references/engineering.md`: everything thought through and finished like a top
  professional's work; interfaces airy and minimal (spacing scale, one accent, clear hierarchy, designed empty and
  error states, AA contrast), checked by looking at them.

- README (English and Russian): a short section on Good Shark, the bundled skill that earns pull requests the honest
  way. It was a hidden gift until now. The section says what it does and that by default it shows every PR before
  sending it (`ask` mode); the test that kept it out of the README now checks for that line instead.

- Keep-warm for pacing pauses (#58, opt-in: `pace_keepwarm=on` in `autopilot.conf`; off by default, so nothing changes
  unless set). The prompt cache expires after an hour without a call, so a pacing pause longer than that ends in a cold
  restart that writes the whole context to the cache again. With keep-warm, such a pause is bridged by one-shot
  wake-ups 55 minutes apart; each is a short turn that only schedules the next, and the last comes at the resume time
  as before. The `.pace` marker gains an optional sixth field, the next wake-up. Not measured in Arena: the cold
  restarts that `report --long` counts are the figure to check before it could become a default.

- Hook latency budget in the test suite (#115): `tests/latency.sh` times each per-tool-call hook (flag guard on Bash
  and Edit, taint check and mark, task gate before and after, loop detector), outside a run and inside one, against a
  baseline hook that only drains stdin, and fails when a median is more than 250 ms above it (600 ms on Windows).
  Every number is printed. Measured on Windows 11: every hook within about 10 ms of the bash start-up itself.

- Arena counts prompt-cache use (#58): `report --long` shows each run's cache hit share (main thread) and its cold
  restarts, the calls after a gap of an hour or more that wrote the context to the cache again, with their tokens.
  This measures what pacing pauses and late wake-ups cost before any change to them. Audited at the same time: every
  hook injection (Stop block, SessionStart, PostToolUse, UserPromptSubmit) is added once where it happens and puts its
  fixed text first, so none invalidates the cached prefix.

- Arena failure classes (#66): each run is classed as solved, early stop, timeout, limit stop, rule violation, not
  engaged or error (first match wins); `report --long` shows the class per run and the plain `report` a table per
  model and arm with the early-stop share of the unsolved runs. The behaviour-case tasks follow in the next entry.

- Arena behaviour cases (#66): three small tasks, `conflict-probe` (spec and a visible test disagree),
  `unrecoverable` (a data file that does not exist) and `chained` (four dependent milestones). New `meta.json` keys
  `expect_note` (regex check that the run said so; `note_ok` on the row and a `note` column in `report --long`) and
  `milestones` (per-milestone pass shares in `score.json` and `report --long`, the score unchanged), and a `loop`
  failure class for unsolved runs with 8 or more identical tool calls in a row.

- Spend cap for sessions that pay per token (#87, opt-in; both default to 0 = off, so nothing changes unless set).
  `spend_limit_usd=N` in `autopilot.conf` switches a run off once it has spent N dollars in its session (the cost when it
  started, taken by the start script, else at its first stop, is subtracted); `spend_per_hour_usd=N` warns once when a
  window of at least 15 minutes ran faster than N an hour and switches off after a second such window in a row (the
  TabNews case: a failing step retried for six hours). The status line saves the session's `cost.total_cost_usd` in
  `<config>/autopilot-spend/<session id>` only while a key is set; with no fresh data (a headless `claude -p` session
  runs no status line: use `--max-budget-usd` there) the cap is not enforced and the hold says so. The doctor checks the
  values and names the keys in its API-key hint. Not measured in Arena.

- Phone app: one state word per project (#59). `/api/status` gains `state` (working, waiting, blocked, stopping,
  finished, off), a one-line `headline`, `finished` and the bar counts from `bar-status`; the card's badge shows the
  word in all 13 languages, blocked in red, and a finished run as "finished · 7/12 verified". Blocked means the run's
  session is gone (the watchdog's dead), waiting a pause, a pacing pause or a recorded wait. The app's cache is
  renewed (v4) so phones load it.

- Phone app: withdraw a queued message and quiet notifications (#59). `POST /api/withdraw {"id", "msg"}` deletes a
  message that is still in the inbox (status lists them as `inbox`); one the Stop hook already took answers 409
  `delivered`. A "withdraw" button sits next to each queued message. A Settings toggle (off by default, permission asked
  only when turned on) shows local notifications when a project's state turns blocked or finished or it starts waiting
  for a usage limit; nothing for the state seen on the first poll, one per change. They work while the app, its tab or
  PWA is running, not as server push. All new texts in 13 languages; the app's cache is renewed (v5).

- The tripwire now also stops publishing past the local repository while a run is on: `gh pr merge`, `gh release`
  create/upload/edit/delete, `gh repo delete`/`archive`, and package or image publishes (`npm`, `pnpm`, `yarn`,
  `poetry`, `flit`, `uv`, `vsce publish`, also through `npx`; `cargo publish`, `twine upload`, `gem push`, `docker` and
  `podman push` (also `--push` builds and `compose push`), `dotnet nuget push`, `python -m twine`; options before the
  verb such as `npm -w web publish` and `pnpm -r publish` count), and deploys (`terraform apply`/`destroy`, `kubectl
  apply`/`delete`/`rollout restart`…, `helm install`/`upgrade`/`uninstall`, `vercel --prod`, `netlify deploy --prod`,
  `fly deploy`, `firebase deploy`), except `--dry-run`; plans, gets, templates and preview deploys pass. Deleting the
  run's rollback point or work (`git tag -d autopilot-start-*`, `git branch -d`/`-D autopilot/*`) is denied too. The skill already said "nothing irreversible", but only
  `git push` was checked (rules audit, #47). Reads, builds, draft PRs and text that only names such a command pass.
  It also denies a sweeping stage, `git add -A`/`--all`/`.`/`:/` and `git commit -a`: "commit only your files" was
  prose only, and such a commit takes the user's untracked or unrelated work into the run's branch. Staging by name
  or by folder (`git add -A docs/`, `git add .` from a sub-folder), `-u`, `-p` and `-n` pass.

- Task-mode activation evals (#61): `evals/activates-task-en`, `activates-task-ru` and `ignores-task-word` check that
  task mode starts on "autopilot, task: …" / «автопилот, задание: …» and not on a request that merely says "task";
  `evals/README.md` gains a cheap pre-release command and says why hook behaviour stays in `tests/run.sh`.

- Agent guard (`scripts/autopilot-agent-guard.sh`, #45; PreToolUse on Agent/Task, SubagentStart, SubagentStop): while a
  run is on, a launch is denied when the session already has `agents_inflight` agents in flight (default 12) or when an
  agent at `agent_depth` would launch another (default 2: main → agent → agent; depth from Claude Code's
  `subagents/agent-<id>.meta.json`, else only the in-flight cap); 0 switches a cap off. A tripwire against runaway
  fan-out with generous defaults, not measured in Arena; it fails open. Records in `<config>/autopilot-agents/`. It
  also denies a run's agent launched with a Fable or Mythos model (SKILL.md section 3; rules audit #47). Its denies
  count toward the denial breaker like the flag guard's.
- New, not yet measured in Arena (#44, #53): `autopilot-receipt.py failfirst` runs a new test on a temporary detached
  checkout of the base (expects a failure), then on the current tree (expects a pass) and records a `failfirst` receipt
  (timeout, 1 MB output cap, worktree removed on error; "does not fail first" is a note, not a block); the quality gates
  and the engineering playbook say a bug fix records one. A "criterion or test is wrong" outcome: decision
  `D-n: criterion <id> looks wrong: <evidence>; parked`, the Bar marker `[parked: D-n]` (counted as parked by
  `autopilot-verify-bar.sh`, its checks not run, `parked=` in `bar-status`), a line under "Waiting for you", and a
  review rule: it does not block convergence only with evidence (a failing command or a quoted contradiction).
- Lessons record their evidence (date, project, run tag, log line, commit, mentioned files) and usage (times injected,
  applied); an approved lesson idle for 90 days is shown stale and no longer selected, one whose files changed since its
  commit is injected marked re-check; `select` caps the injection at 10 lessons and about 2,000 characters and says how
  many it left out. Old lesson files keep working; nothing is deleted automatically. New, not yet measured in Arena (#46).
- Canary rounds plant two more kinds of bug, **gate-gaming** (a test or gate passes without the behaviour) and
  **Potemkin** features (no handler, mock data, dead link), named in the sealed canary line (6th field), the score and
  `canary.tsv`; `autopilot-canary.sh create --clean` makes a clean-copy round whose blocker/major findings are reported
  as "clean round: N false findings" in the review packet (a clean round never counts toward convergence and uses one
  of the 2 canary rounds). `autopilot-canary.sh snapshot` / `check` fail a review round if the reviewer changed the
  working tree (HEAD, tracked or untracked files; `.claude/autopilot/` and ignored files excepted; with `--canary ID`
  also the review copy). New, not yet measured in Arena (#50, #52).
- Evidence-gated review findings: a blocker or major counts only with a runnable repro (failing command or test, or
  exact steps with the observed output); findings without one go to a non-blocking "claimed, unproven" list,
  out-of-scope findings to a backlog; the reviewer states each axis's evidence or "not verified". The two
  convergence reviews get different briefs (diff and spec first; newcomer from outside the repo) and, where allowed,
  different model tiers; a nits-only review with passing machine checks no longer raises the bar; the final summary
  names the convergence rounds that ran without canary. Skill and agent text only. New, to be measured in Arena
  (#38; parts of #36, #54).
- The re-anchor hook works the same under `claude -p` (tested with `CLAUDE_CODE_ENTRYPOINT=sdk-cli`: a compact or a
  resume re-anchors the owner session, a non-owner or a missing run stays silent) and confirms delivery: on each
  injection it leaves `.claude/autopilot/.anchored` (time and source) and one `{"ev":"anchor","source":...}` line in
  `flight.jsonl`, so Arena can count anchors; `.anchored` is a known state file of the start script, `tools/replay.py`
  skips the line (#40).
- Hook output size audit (#49): `tests/hook-sizes.sh` measures the worst case of every hook that injects text (the
  Stop hook's continue and switch-off reasons, SessionStart, the start-intent messages; StopFailure prints nothing and
  no hook injects the review packet) against a 9,000-character budget, under the 10,000-character per-string cap of
  Claude Code's hooks docs (over it the model sees only a file path and the first 2,000 characters).
- New, to be measured in Arena (#37, #39): evidence notes for the review (`scripts/autopilot-evidence.sh`, read-only;
  a note, never a block). The **tamper note** lists what changed since the run's start tag in test files (with the
  assertion-line count old vs new, new skip markers such as `@pytest.mark.skip`, `it.skip`, `xit(`, `t.Skip(`, and
  removed test files), test-runner and coverage config (conftest.py, pytest.ini, the test sections of pyproject.toml,
  setup.cfg, package.json and a Makefile, jest/vitest config…), CI files and the project's hook settings in
  `.claude/settings*.json`; a change the log names on a `Declared test changes:` line or in a decision D-n is marked
  as declared. The **claim check** lists Done entries (and the final message) that say "tests pass", "verified",
  «проверено» or «тесты зелёные» when no passing gate receipt of the run (`receipt-log.jsonl`) covers their commit,
  and gate receipts with exit 0 and no output. The review packet prints both under "Evidence notes", the Stop hook
  names them in its reason when the model writes `converged` (accepted or not), and the strict reviewer's brief asks
  to judge them. Line heuristics, language-agnostic, biased toward false negatives (ideas from Sion Jang's dev.to
  article on taskattest and uehara's dev.to article "The AI said it added one line…", among others in the research
  log).
- A "Not verified yet" section in the run log (`Не проверено` in a Russian log): a Done entry that skipped a check (a
  platform not run, a live path only read, a test on a stale snapshot) adds one line there with what, why not
  checked and how to check it, and the round that verifies it deletes the line. The review packet carries the open
  lines under their own heading (nothing when there is none), the strict reviewer starts from them, the final summary
  names what is still unverified, and the log trim keeps the section word for word (#30; idea from Harpreet Arneja's
  comment on Samir Eldirini's dev.to article "Replacing compaction with a handover").
- A tripwire in the flag guard (`scripts/autopilot-flag-guard.sh`), only while a run is on: any `git push` but
  `--dry-run` (pushing is the user's step, listed under "Waiting for you"), `git reset --hard`, `git checkout` /
  `git restore` of the whole tree, `git clean -f` with no pathspec, and a recursive `rm` / `Remove-Item` of the
  project root (or a folder holding it), its `.git`, the home folder or a drive root are denied with the reason and
  the safe way. Quoted text, commit messages and heredoc bodies are data; build and temp folders are never denied.
  New; to be measured in Arena (#32).
- Arena statistics (#62): `report` adds per arm a 95% interval for score, solved, judge, cost, tokens and wall time
  (Student t; Wilson for the share of runs solved), and per comparison the difference with its 95% interval: paired by
  task and repeat index when both arms ran each task equally often (paired t interval stratified by task, exact
  Wilcoxon signed-rank p), Welch otherwise (Newcombe for `solved` on one task, Welch on 0/1 values per task over
  several); no interval when the values do not vary; whether it excludes 0, whether it clears the A/A noise
  floor, the smallest difference detectable at 80% power, and a verdict. `report --stats [--json]` prints only these;
  the markdown table's difference now carries its interval. Plain Python, no new dependency; v8 result folders report
  unchanged.
- Arena judge hardening (#63): the judge's copy drops self-affirming prose (comment, docstring and Markdown lines
  claiming "verified", "fully tested", "production-ready", "all tests pass"…; code is never touched; `claims_dropped`
  in `judge.json`); judging with the run's own model family is warned about and recorded (`same_model`); `judge
  --repeat N` keeps the median, every score and their spread.
- Arena goal arm, prompt variants and an easy task (#65): `prepare --arm goal` runs plain Claude Code under its
  built-in `/goal` (the task goes into the workspace as `TASK.md`, the prompt is a short condition pointing at it),
  `prepare --variant tests-required|tests-optional` adds one fixed line to the task (arm `<arm>-<variant>`), and the
  new `slugify` task (about 5 minutes) shows the plugin's overhead where none is needed. No paid run yet.

- Arena ablations (#65): `run --ablate HOOK` switches single hooks off in a `with` run's copy of the plugin
  (`start-intent`, `session-start`, `loop`, `agent-guard`, `stop-failure`, `taint`, `task-confirm`; not the probed
  guards or the Stop hook), recorded in `run.json`, to measure what each hook is worth.
- Arena leak audit (#64): `score` records in `score.json` the tool calls that name the hidden tests, the reference
  solution, a harness result file or the ledger, and how many of the hidden tests' distinctive lines (canary lines,
  taken from the tests themselves, so no task changed) appear in the transcript or the workspace; `report` lists
  flagged runs and token outliers (over 5x their arm's median). Flags only: no score changes.
- Arena monthly cap: paid runs and judgements are refused when this calendar month's ledger spend (done costs plus
  open reservations, local time, from the 1st) plus the new reservation would exceed $60. `--month-cap-usd` overrides
  it per command, `ARENA_MONTH_CAP_USD` sets another default; it applies on top of `--total-cap-usd` and
  `--hard-max-usd`. The refusal names the month's spend, the cap and the reset day; `prepare`, `report` and dry runs
  print `month: $X of $60 spent` on stderr. Ledger entries without `time` are dated by their key's `time_ns`.
- Arena A/A arms: `prepare --arm with2` (any arm plus a number or `-suffix`) or `--arm-label NAME` runs the same
  configuration again; its gap to the first arm is the noise floor. `run.json` records `arm_base`.
- Arena equal-budget baseline `without-budget`: plain Claude Code given the median `with` run's cost (or
  `--match-budget-usd`), resumed until it has spent it (`run --budget-loop`, `--max-rounds`). Untested with the real
  model: only the unit tests' fake agent has driven it.
- A bar ledger (`.claude/autopilot/bar-ledger`, kept by `scripts/autopilot-verify-bar.sh`): each criterion's text and
  check commands as the run first saw them. A criterion later removed, reworded or given other checks is reported (new
  `removed=`, `changed=`, `reworded=` lines in `bar-status`, `bar changed: N` in `--status`, a "Bar changes during
  the run" section in the review packet, and a line in the strict reviewer's brief); raising the bar is never flagged
  and nothing is blocked. The ledger starts again with each run's start tag (#31).
- The installers (`install.sh`, `install.ps1`) offer `wake`, the sixth plugin of the family, in the full list (not in the
  Recommended preset), with its description and `/wake:setup` hint in all four languages.
- A `StopFailure` hook (`scripts/autopilot-stop-failure.sh`): a turn that ends on an API error (rate limit, server
  error, login…) fires no Stop hook, so the run used to go quiet with no trace. Now, in the session that owns the run,
  it leaves an `api-error` marker (the status line shows "autopilot: stalled (API error)"), adds one line to the log
  (the phone app and the panel show it) and a flight-recorder line; the next Stop round clears the marker and tells the
  model the previous turn was cut (#33).
- New, to be measured in Arena: a `SessionStart` hook (`scripts/autopilot-session-start.sh`, matcher
  `compact|resume`). After a compaction or a resume, nothing pointed the model back at the run until the next Stop
  round. Now, only in the session that owns a live run (the Stop hook's ownership rule, read-only), it adds a short
  context (about 2 000 bytes at most, usually under 1 000): the goal, the open bar criteria, the first open plan item,
  the run's worktree in worktree mode, and a reminder to re-open the skill, read the log and run the quality gates
  before new work. Silent for other sources and sessions, without a flag or log, and for foreign state (a linked or
  git-tracked `.claude/autopilot`). Plugin only (#29).
- Pacing, on by default (`pace=on|off` in autopilot.conf; ADR 0006): the Stop hook spreads usage over the 5-hour
  window and the week so a run no longer burns a window in two hours and then sits off. Ahead of an even spend that
  reaches the pacing budget at the reset, the continue reason carries a "Pacing" note with economy rules (one helper
  at a time, the cheapest model, targeted tests); far ahead, autopilot stays ON and pauses until it is back on pace
  (`.claude/autopilot/.pace`, at most 5 h at a time, announced again once if Claude Code dropped the announcement,
  phone messages still delivered). Never with stale limit data, in task mode, on a free day or the week's last 24 h,
  near a reset that only pauses, with `daily_budget`, a weekly stop or an unlock (week), or under a schedule rule with
  `nopace` (new word), `burn` or `only`; every threshold still wins (#16). The user's word lifts pacing for the
  current window: a whole message "use it all" / «выжми» (or a close form, with an optional window word such as "this
  week" / «неделю» and a time clause such as «до сброса 20 минут»), from the run's own session and not a question, is
  recognised by the prompt hook, never by the model, and recorded per session in
  `<config>/autopilot-pace-override/<session id>` with that window's reset (the flag guard denies commands that touch
  it; a week override lifts both windows; it ends with its window). The pause names the word, the start says once that
  pacing is on, and `/autopilot:doctor` shows the pacing level per window, a pacing pause and a lifted window.

- Arena reliability and order (#62 leftovers): the statistics show pass^3 per arm (C(solved, 3) / C(n, 3)), dollars
  per solved run and score points per dollar; `run --interleave` runs a batch round robin over its arms so drift
  during the batch falls on every arm alike. A real A/A measurement remains (paid).

- Arena infra failures apart (#62): `arena.py retry-infra [--apply]` finds runs the service or the harness broke
  (an API error in the result or stderr, an exit before any model turn, no result at all; a timeout or a limit
  stop never counts), prepares a rerun of each with the same task and arm label, and marks the broken one `infra`:
  `report` then leaves it out of every figure and names it. A run whose grading broke is graded again instead.

- Differential bar checks (#60): a `differential: <command>` line under a bar criterion runs the command on the code at
  the run's start (a `git archive` of the start tag, or `autopilot-verify-bar.sh --base REF`) and on the current code,
  and counts as verified only when both exit alike and print the same output. For refactors and migrations, where
  "tests pass" is weaker than "behaviour unchanged"; a state fingerprint is a differential whose command prints the
  state. The difference goes to `bar-status.out`; the template shows the form. A new option: nothing changes for bars
  without it.

### Fixed

- Bugs found by the Ralph-loop bug-catalogue audit (#43): the canary gate read the 5-hour share only as a whole number,
  so the `five_pct=60.5` the status line writes skipped its 50% rule (a canary round ran anyway), ignored
  `weekly_limit = 60` with spaces, a CR or a comment (the default 70 applied), and `weekly_limit=08` ended the gate on
  an octal error; it now reads the conf and the usage file as the Stop hook does. Leading-zero resets in the usage file
  (`five_reset=0176…`) no longer end the status line and `autopilot-schedule.sh --show` on an octal error, nor does
  `rev=08` in the bar ledger stop `autopilot-verify-bar.sh` from rewriting it. The prompt hook and the StopFailure hook
  strip a BOM from the flag as the Stop hook does (the prompt hook took a BOM'd flag as unowned, so another session's
  "turn off autopilot" counted as the owner's exact stop). The flag guard also denies `stop=1` written into the state
  folder through the PowerShell aliases `sc`/`ac`/`ni`, `Set-Item`, `[IO.File]::WriteAllText`, `dd`, `install` or a
  script (`python`, `node`, `perl`, `ruby`, `php`), not only through `>`, `tee`, `cp`, `mv` and the cmdlets.
- The Stop hook counted a run whose work happens in lanes as spinning: lanes commit on `lane/*` and `wt/*` branches in
  worktrees of their own, and the hook looked only at the project's checkout, so "log entry + lane commit" read as "log
  entry alone" and the run was told to stop idling. A change of those branches now counts as a change of the project
  (one `git for-each-ref` per stop); a log entry alone still does not.
- The weekly-limit unlock now needs the user's own "yes-yes-yes" / «да-да-да». Before, `autopilot-start.sh --unlocked`
  and the file `.claude/autopilot/unlocked` worked on the model's own reading of a reply, or on no reply at all (rules
  audit, #47). The prompt hook records the user's whole-message reply in `~/.claude/autopilot-unlockreq/<session>`;
  the start script refuses `--unlocked` without a record of its session from the last 30 minutes and turns it into the
  run's record; under the plugin the Stop hook (and task mode) lift the weekly threshold only with that record. The
  flag guard denies commands that touch the folder. A standalone install, which has no prompt hook, keeps the file rule.
  The same goes for `--takeover` of a live session's run: the refusal leaves a take-over question
  (`takeover.<session>.ask`), the prompt hook records the user's next own message as the reply, and `--takeover` passes
  only after it (scheduler fires and notifications are no reply).

- The pacing word was heard only as an exact short phrase, and the length check counted bytes, so a Cyrillic
  sentence of 82 letters was "too long". A short lead-in ("ok,", «хорошо, главное») and a purpose clause (", so we
  don't waste it", «, чтобы не терять время») around it are now accepted, with phrasings like «используй лимит до
  максимума», «используй весь лимит», "use the full limit", "max out the limit"; the limit is 240 bytes.
- The Stop hook's reasons could pass Claude Code's 10,000-character hook-output cap (over it the model sees only a
  file path and the first 2,000 characters): phone messages were taken up to 12,000 characters per stop and 48,000 at a
  switch-off, a kept switch-off reason was repeated up to 128 KB. Now phone messages go in whole up to 4,500 (6,000 at a
  switch-off) characters, the rest waits or is reported as not delivered as before; the notes at the end of a continue
  reason are added by rank (worktree, convergence, signing, limits, daily budget, burn, pacing, churn), whole, until the
  next one would not fit under 9,000 characters, and the reason says how many were left out; a repeated switch-off reason
  is cut at 9,216 characters. Typical reasons are unchanged (#49).
- A scheduler fire (CronCreate, `/loop`, a wake-up) lifted the pause the user had asked for, autopilot's own pacing
  wake-up included. Only the user's own prompt lifts it now.
- The user's stop request (`<config>/autopilot-stopreq/<session>`), from review 35:
  - A scheduler fire (CronCreate, `/loop`, a scheduled wake-up: a prompt with a `source` field) whose whole text was
    "turn off autopilot", `/autopilot stop` or `/autopilot:stop` switched the run off. A scheduled "stop" paused it
    and told the model the user had written a bare stop word. Such a prompt now never records a stop and never
    pauses, as SECURITY.md promised.
  - An exact stop record outlived its run and ended the next one at its first stop. A "turn off autopilot" said
    after a run had ended, followed within 30 minutes by "enable autopilot again" or «включи автопилот снова», left
    the record in place. Now a stop is recorded only while a run is on in the project: an exact one only for this
    session's run, a loose one for another session's. The start script also deletes this session's record whenever it
    writes a new flag, for STARTED and CONTINUED alike.
  - A take-back that opens a longer message ("wait, don't stop, finish the parser first", «не выключай, сначала допиши
    парсер») now withdraws the stop. Before, only a message that was entirely a take-back did.
  - `/autopilot стоп-кран` switched off like `/autopilot стоп`. A hyphen now continues a word, as it already did for
    "stop-motion", so the hyphenated word is read as the goal.
  - "Autopilot, stop.", "okay, turn off autopilot" and "Hey Claude, turn off autopilot" were only loose. Up to three
    short polite or address words around the exact phrase now keep it exact. "autopilot: don't stop until tests pass"
    is still never exact.
  - Common ways to say it in the other README languages («вимкни автопілот», "Schalte den Autopilot aus",
    "Désactive le pilote automatique", "Apaga el piloto automático", "Wyłącz autopilota", "Otopilotu kapat",
    「オートパイロットを止めて」, 「오토파일럿 꺼줘」, 「关闭自动驾驶」…) recorded nothing, so the flag guard refused the
    model's stop file. As a whole message they now write a loose record, which lets the model stop the run.
- The flag guard no longer denies a heredoc body or a commit message that names `autopilot-stopreq` or
  `autopilot-pace-override`: the record folders are checked per command on the heredoc-stripped text, and only
  commands that change something (or sit beside one) count; a real `rm -rf ~/.claude/autopilot-stopreq` is still
  denied (review 35).
- Stop hook, background-agent wait: Claude Code writes the transcript asynchronously, so its last lines can be
  missing when the hook runs (#34). The hook now reads Claude Code's live task registry from the Stop input
  (`background_tasks`: a `subagent` entry is an agent in flight) and reads the transcript only when the input has no such
  field. On that fallback it reads the transcript once more after 0.2 s, but only in two cases. The first is a stop that
  would switch autopilot off for spinning: an agent launched in the turn's last call may not be written yet. The second
  is a stop it would let through for a wait: a final notice the turn already took may not be written yet, and the
  session would then idle with nothing left to wake it. Other stops pay nothing. The unowned-flag claim also looks for
  the flag-writing call once more when the run record names this folder.
- Stop hook, background-agent wait (review 35, M3): a notification counts as interim only when its own `<summary>`
  ends in "is waiting on its own background work". A phrase anywhere in the line no longer counts, so a final hand-back
  that quoted the phrase no longer leaves its agent "running" for good. A hand-back is always final, and "was resumed
  by the user" opens the wait again. A wait read from the transcript is now bounded (`.claude/autopilot/.bgwait`). It
  expires after 6 stops in a row let through with no notice of any background task in between, or 2 hours after the
  newest agent event. After that, stops count again and the reason says the wait expired. This covers an agent that
  died with its process, such as a `--continue` session.
- Arena on Windows: the ledger lock crashed with "Permission denied" when one run took the lock while another was
  deleting it (Windows reports a "delete pending" file as access denied, not as existing). That is retried now like a
  held lock; a real permission problem still stops at the lock timeout and says so.
- Tests: every case helper takes a fresh `NOW`, not only `new_case`; a suite running over an hour aged the canary gate's
  "resets in an hour" fixture past its reset and failed "gate five".
- A stop right after progress (a log entry and a project change) while a background agent of the session was still
  running was blocked: the session spent a turn, re-reading its whole context, only to say it was waiting. It is now let
  through like a stop without progress (the agent's notice wakes the session), and the progress resets the count.
  Headless sessions still get the foreground-wait block.
- A pacing pause is visible: the status line shows "autopilot: pacing pause until HH:MM", and the phone server
  reports `paused_state: "paused-pace"` with `pace_resume` (epoch) next to `paused`; the phone app shows a "pacing
  until HH:MM" badge and a hint that a message sent meanwhile is answered at the wake-up. ADR 0006 no longer claims a
  pause never delays a phone message: it is kept, but delivered only at the next stop (up to 5 hours).
- The flag guard denies only writes, deletes and moves aimed at the real `autopilot-stopreq` and
  `autopilot-pace-override` folders (`~`, `$HOME`, the real HOME or CLAUDE_CONFIG_DIR path, relative paths, variables,
  globs, interpreters). Reading them (cat, ls, grep) and removing a folder under a clearly different absolute path,
  such as a scratch HOME, are allowed. `autopilot-task-tokens` stays fully off limits.
- The doctor and the start disagreed about Python: the doctor accepted `python3`, `python` and `py`, the start only
  the first two, so on a Windows install with only the `py` launcher the start said "Python 3 is missing" while the
  doctor said "ok". Both (and the report's receipt, `autopilot-try.sh` and the doctor's family check) now use the same
  probe list and one test (the interpreter must be Python 3); `py` is run as `py -3` everywhere.
- The start's no-Python message said the limits were "NOT enforced" even when the status line had been registered by
  hand and limit data was arriving; it now says the limits still work and only names what is really missing (the
  block cap). Without Python and without limit data it prints that one statement instead of also saying "the limit
  rules start as soon as limit data appears".
- The doctor's "weekly_limit=0.9 is read as 0" (and the same for the other limit keys) now says that 0 turns the rule off.
- The process guard denied commands that only quoted a kill: a CHANGELOG line written through `cat <<EOF`, a commit
  message naming the WMI form. Heredoc bodies are data for it now, as for the flag guard, and the WMI form counts
  only at a command position, like the other forms.
- `autopilot-receipt.py gate` joined a multi-argument command with spaces, losing its quoting: `-- bash -c 'bash
  tests/run.sh'` ran an empty `bash` (exit 0, no output) and was recorded as a passing gate. Arguments are now quoted
  one by one, and a gate that prints nothing is flagged on stderr and recorded with `bytes=0`.
- The Stop hook's wait for a background agent ended too early: an interim notice ("waiting on its own background
  work") counted as the agent's end, and an agent resumed through SendMessage was not waited for, so the stops of a
  session whose agents were still working were counted as spinning. The transcript is now read in order and the last
  event per agent decides.
- "Turn off autopilot" / «выключи автопилот» now switches the run off at the next stop by itself; before, the Stop
  hook waited for the model to write a stop file, so a model that kept working kept the run going. Only an exact
  switch-off does this (the whole message is "turn off autopilot", «выключи автопилот» or a like phrase,
  `/autopilot:stop`, `/autopilot stop|off`): its record says `kind=exact`. A loose match, an ordinary message that
  names autopilot with an off word ("autopilot: don't stop until all tests pass", "make autopilot stop when tests
  pass", "autopilot, stop asking me questions"), is recorded as `kind=loose` and, as before, only lets the model stop
  the run; in an earlier build of this change each of those switched the run off. A record without `kind` (written
  by an older prompt hook) counts as loose.
- A pacing pause ended headless runs (`claude -p`, the Agent SDK): the hook blocked once with "PAUSES until HH:MM" and
  let the next stop through, the process exited, and the CronCreate wake-up died with it. Headless, pacing now never
  pauses: far ahead of pace the run gets the economy note only (no `.pace`), and an existing `.pace` does not hold.
- Limit data stamped more than 5 minutes in the future (a clock change or a foreign file) counted as fresh forever in
  the Stop hook; it is now reported as stale, as `/autopilot:doctor` already did.
- The doctor without Python 3 now decides from what is registered, as the start does: a hand-set status line (or fresh
  limit data) plus a block cap gives no FAIL; a missing block cap alone is a warning; only an unregistered status line
  with no limit data is a FAIL. The fix text no longer reads "fix: fix:", and the status-line fix without Python no
  longer says "enable autopilot" (which cannot edit settings without it). `doctor --family` with Python 3.0-3.8 warns
  only for remote, fresh-web and arms (they need 3.9; the start works), and shows `py -3` instead of `py`.
- `install.sh --uninstall` and `install.ps1 --uninstall` of `autopilot` now apply the guarded status-line rule of
  `references/uninstall.md`: autopilot's `statusLine` is restored from `hooks/autopilot-statusline-orig.sh` or removed
  (only when its command runs `autopilot-statusline.sh`; `CLAUDE_CONFIG_DIR` honoured; `--dry-run` only reports; without
  Python 3 the exact steps are printed). Uninstalling `autopilot-remote` also stops the running phone server through its
  own `--stop`. The dry run says "Would remove" for the login autostart, and that message is now translated (ru, de, uk).
  `install/README.md` lists exactly what uninstall changes.
- `remote/launcher/autopilot-remote` also probes `py -3`, like the start and the doctor.
- The guides' manual uninstall step 3 restores or removes the status line only when the current command is autopilot's;
  the `uninstall.md` one-liner says "no statusLine" when there is none.
- Uninstall now also removes the phone server's login autostart (autopilot-remote: the Windows `HKCU\...\Run` value
  `VobankAutopilotRemote`, the macOS LaunchAgent, the Linux systemd user unit and XDG entry), so it no longer points into the
  deleted plugin cache. `install.sh --uninstall`, `install.ps1` and `uninstall.cmd` remove only entries that run
  `autopilot_remote.py`; other entries are left alone and a missing entry is not an error.
- The manual uninstall steps in the English and Russian guides now match `uninstall.md`: they turn off the autostart and
  delete `statusLine` only when it is Autopilot's own, instead of whenever the `-orig` backup is missing.
- Headless runs (`claude -p`, the Agent SDK) no longer end early while a background agent runs: the Stop hook blocks
  such a stop (collect the agent in the foreground, counted toward the spin limit) instead of letting it through (#24).

### Changed

- Writes to the run flag are guarded, and a plugin run is held only on the user's word (#85, found by the #43 audit).
  While a run is on, the flag guard denies writing `.claude/autopilot/on`: redirections (`>`, `>>`, `>|`, `: >`), `tee`,
  `truncate`, `cp`/`install`/`ln`/`mv` onto it, `dd of=`, `sed -i`, `perl -i`, the PowerShell content cmdlets, a
  `python`/`node` script's write, and now also the Write, Edit, MultiEdit and NotebookEdit tools (a second PreToolUse
  entry, without `onFailure: block`); a rewrite without `session=` released the run and an appended `until=` or `stop=`
  switched it off. The removal-then-rewrite exception of the manual start is gone (the plugin starts through the
  script). The file tools are also denied `stop=1` into the stop file without the user's stop, and the user's record
  folders. And the prompt hook records the user's word: a prompt of the user's own naming autopilot writes
  `<config>/autopilot-startreq/<session id>`, which the Stop hook binds to the run's nonce at its first stop; without
  it (or with one older than 12 hours) a plugin run is not held and the user gets one note, so a flag the model writes
  on its own while autopilot is off no longer starts a run. `start_record=off` in `autopilot.conf` restores the old
  behaviour; standalone installs (no prompt hook) are unchanged.

- Tests: `tests/ralph-audit.sh` turns the Ralph-loop bug catalogue of neighbouring loop tools into regression tests of
  autopilot's scripts (#43): 08/09 in every state file, the conf and the clock (08:09 local), writer/reader round trips
  (usage file, a BOM+CRLF flag), whitespace/CR/BOM in conf lines, the stop staying off after a limit or deadline
  switch-off (Stop, SessionStart, watchdog, loop detector, status line, prompt hook), no `set -e`, `bash "…"` for every
  hook command, `stop=1` writers, fake hook text inside model output and other input fields, checks that fail closed
  when `cd` fails (verify-bar, receipt gate), and the spin counter across `stop_hook_active` true/false/missing.
- CI runs the Windows test suite in two parallel jobs: whole, it took about 54 of the job's 60 minutes. `TEST_PART=b
  bash tests/run.sh` runs only the slow files (start, signing, PR delivery, installer), `TEST_PART=a` everything else,
  unset the whole suite as before. Checks in the suite keep the two parts equal to the whole: every test file is
  sourced exactly once, exactly the slow ones are left out of part a, CI runs both parts on Windows and the whole suite
  on Linux and macOS, and an unknown `TEST_PART` stops with exit 2.

- `autopilot-start.sh` without a working Python 3 still starts but now says plainly that the subscription limits are not
  enforced and the block cap is not raised (the README lists Python 3 as a requirement).
- `autopilot-doctor.sh` checks for Python 3 (a problem when there is also no limit data) and reads the numbers in
  `autopilot.conf` exactly as the Stop hook does (`70%`, `070`, `7 0`, empty), reporting the value the hook will use.
- docs: rules audit (`docs/rules-audit.md`, #47): every hard rule of the skill, references and agents, with the script
  that enforces it, the test that proves it, and a verdict (gate, advisory, GAP); gate proposals for the gaps. No
  behaviour change.

## [2.4.0] — 2026-12-15

Safer and more transparent unattended runs: every guard is probed at the start, a dead run is detected and named with
its resume command, guard denials and repeated tool calls are counted, leftover processes are listed, a signing key
that needs a person no longer stalls a run, and a run can end as a draft pull request (`deliver=pr`). autopilot-panel
0.3.3 and autopilot-remote 0.3.2 come with it. Behaviour changes not yet measured in Arena (`denial_breaker`,
`loop_nudge`) are off by default.

### Added

- Denial counter and breaker (#55, after Anthropic's auto mode, which stops after 3 denials in a row or 20 in all):
  every deny of autopilot's own guards (the flag guard, the task gate) is counted in `.claude/autopilot/.denials`
  (`scripts/autopilot-denials.sh`, sourced on the deny path only, so allowed calls cost nothing more); the review
  packet shows "Guard denials: N (by guard)" and flight lines carry `denials`. With `denial_breaker=on` in
  `autopilot.conf`, from the 3rd denial in a row for the same reason (within 10 minutes) or the 20th of a run, the deny
  reason adds one sentence: stop retrying variants, park the item under Stuck and move on; the Stop hook reminds once.
  A deny never becomes an allow; a run or task start resets the count. Behaviour change not measured in Arena; off by
  default (counting and reporting are always on). `/autopilot:doctor` knows the key.
- A small hidden gift. Ask Claude Code for pull requests and see what happens.
- `sign=auto|always|never` in autopilot.conf (default `auto`): a commit-signing key that asks for a passphrase, a
  touch or an approval no longer stalls a run at its first commit. The start (and `/autopilot:doctor`) tries one
  signature in a temporary repository with stdin closed and a 10-second limit (`scripts/autopilot-sign.sh`); when the
  key needs a person, the run's commits and tags are made with `-c commit.gpgsign=false -c tag.gpgsign=false` per
  command, the user's git config is never changed, and the start message, the Stop hook, the review packet and its PR
  description say the commits are unsigned and how to sign them when merging (#15).

- Opt-in PR delivery (#8): with `deliver=pr` in autopilot.conf a run ends by pushing only its branch `autopilot/<ts>`
  and opening a **draft** pull request with the review packet's PR description (or updating the open one of that
  branch). It checks GitHub, `gh` and the commits first and skips with a reason otherwise; never merges, marks ready,
  requests reviewers or closes; respects the taint guard; 60-second limit per network step. The link shows in the
  report, log, status line, panel and phone app; `/autopilot:doctor` knows the key. Default `local`: unchanged.
  Review round 33b: the published-commits check runs one `git cat-file --batch-check` and one `rev-list --stdin`
  whatever the number of origin's refs (850 tags took 241 s on Windows and overflowed the command line into a false
  refusal), and a failed check says so; the repository-config refusal also reads `config.worktree` and covers
  credential helpers, `core.askPass`, `core.gitProxy`, TLS trust, `curloptResolve`, `extraHeader`, `insteadOf` and
  `remote.origin.pushurl`/`mirror` (the taint guard treats a Write to `config.worktree` like `.git/config`); "cannot
  reach GitHub" is told apart from "not logged in"; a run started on uncommitted changes names the
  "State before autopilot" snapshot as the user's own work and says how to deliver it yourself; a continued run
  replaces only the marked autopilot section of the PR body (no markers: the body stays) and says so when only the
  description failed; the base branch choice is explained; report, status line, panel and phone show the PR as
  draft or ready as delivery last saw it; `/autopilot:doctor` runs delivery's own checks (`--check`), with a time
  limit, instead of its own copy. Review round 33c: an origin that moved on since the last fetch no longer reads as
  unpublished commits (a tip the clone lacks asks to fetch); only `(HTTP 401)` is a bad login and other HTTP errors are GitHub's; only gh's active account
  counts (`--active`, with a fallback); time limits are wall-clock (`$SECONDS`); the log and the report always state
  the PR's current state; a ready PR's body no longer calls it a draft. Review round 33d: only origin's live listing
  counts as "on origin" — the clone's `refs/remotes/origin/*` (stale, or written by the run) never do; a clone behind
  origin is told `git fetch origin --tags` (or the full refspec for a single-branch or shallow clone) and nothing is
  pushed; gh before 2.57 (no `--active`) with a stale inactive account is accepted when the API call works.
  Review round 33e: the check and the push run without replace refs, a grafts file or graft/replace environment
  refuses, and the start tag must still mark the commit the run file's new `tagsha=` line recorded at the start
  (written by `autopilot-start.sh`); an origin tag on a blob or tree no longer reads as a missing tip; the snapshot
  refusal on a behind single-branch or shallow clone gives the full fetch command. Review round 33f: a continuing
  start carries `tagsha=` over unchanged (a tag moved during the run can no longer be recorded again); delivery
  refuses whenever anything it would publish is a start snapshot (by its subject, or the new trailer
  `Autopilot-Snapshot: yes`), whatever the tag says. **Upgrading mid-run:** a run started before this version has
  no `tagsha=`, so it is not delivered automatically (`/autopilot:doctor` says so); check what it would publish
  (`git fetch origin`, then `git log --oneline autopilot/<ts> --not --remotes=origin`) and deliver it yourself
  (`git push origin autopilot/<ts>`, then `gh pr create --draft --head autopilot/<ts>`); the next run delivers
  normally. Review round 33g: delivery refuses a run branch that no longer contains its start tag, and any commit it
  would publish (not on origin, above the start tag) that is older than the run's start (the run file's new
  `started=`, carried over like `tagsha=`). Review round 33h (D-41): a commit to publish that is also on one of the
  user's local branches (any but `autopilot/*`, `lane/*`, `wt/*`, `worktree-agent-*`), or makes the same change as a
  local-only commit (patch-id), is refused first; time is the second signal and its message names a wrong committer
  date as a possible cause; a run file without `started=` is refused like one without `tagsha=`; the repair advice
  removes commits from history (a revert cannot). Squash merges and hand copies are a documented limit.
  Merges of origin's branches and of the run's own lanes still deliver. Review round 33i: every git step of these
  checks fails closed ("run git fsck") and broken refs are skipped; a later cherry-pick by the user of the run's
  commit is not a refusal (committer-time order); a user branch that contains the run's own commits (you merged the
  run's branch into it) is said first, without reset advice; identity and patch-id refusals on a clone behind
  origin lead with the fetch; a branch the run made under another name is told to be renamed to `lane/…`; the base
  guess ignores lane branches; `started=` is bounded (length, and not more than a year before the start commit).
  Review round 33j: copy direction by AUTHOR time first (a user commit authored before the run is always the user's,
  also after an amend or rebase); the merged-run message only when every shared commit is the run's own first-parent
  commit made during the run, with undo advice that works on a checked-out branch (`git switch`, `git reset
  --hard`); stash entries count as the user's; no rename hint for main, master or the start branch; `started=` must
  also be no more than an hour before the run branch's creation in its reflog, where git kept it. Snapshots are
  found by the message's first line or a line `Autopilot-Snapshot: yes` in the raw message, with git log forced to
  UTF-8 and no signatures, whatever the repository's config; no count cap. A snapshot of another run is named as
  such, without advice to publish it. The doctor reads `deliver=` as delivery does and its ok line no longer
  promises a pull request. The push sends the exact commit that was checked.

- Watchdog for a dead or silent run (#48). When a run's session dies without a word (the computer restarts, the
  terminal is closed), its flag stays on and, until now, nothing told the user: hours later a new session in the same
  project still found autopilot "on". `scripts/autopilot-watchdog.sh <project>` says `off`, `alive`, `silent` (quiet,
  but in a wait the run recorded: the 5-hour-limit pause, or a task waiting for its user) or `dead`, with the owner
  session, the age of its last activity and the way back: `claude --resume <id>` in the project folder to continue it,
  or `/autopilot:stop` to end it. It uses the rule the stop skill, the doctor and the start already apply
  (`stale_minutes`, default 30) and never deletes, resumes or stops anything. Shown where the user looks: the status
  line of any other session in the project ("⚠ autopilot: left on", cached for a minute), `/autopilot:status`, the
  doctor's orphaned-flag fix, the phone server's new `watch` field, the flag guard's denial in another session, and the
  start (taking over a dead run is now said, and a refusal names the resume command). Reporting only: nothing a live
  run is told or allowed changes, so it is on by default.
- Review packet: a "Processes still running" section (#57). `scripts/autopilot-procs.sh` records at every start the
  run's start time and the Claude Code process it runs under (`.claude/autopilot/procs`), and at the end lists the
  processes the run started through a tool's shell that are still alive (dev servers, watchers, test runners): PID,
  start time, the command line masked and cut, and a command that stops only that PID while its start time matches.
  List only: nothing is ever stopped, and never by name. "None" when nothing is left, "Not checked" when it cannot
  tell. Linux, macOS (`ps`) and Windows Git Bash (PowerShell CIM, bounded by a timeout); detached processes are
  found on Linux only. Reporting only, so on by default; not measured in Arena (it changes no run behaviour).
- Guard probe (#42): `scripts/autopilot-guard-probe.sh` fires every PreToolUse guard (flag guard, taint guard, task
  gate) once with a known-bad input, in a temporary home and project with fake state (nothing is executed), and checks
  that it stops it; it also checks their registration in `hooks/hooks.json` (and, when a probe fails, the bash on PATH). The start runs it
  before every start of a plugin install and refuses, with the reason and the fix, while a guard cannot run, crashes,
  prints invalid JSON or lets its probe through; `/autopilot:doctor` and the self-test report the same. On by default:
  it changes the start only when a guard is broken (about 0.3 s per start on Windows Git Bash). Not measured in Arena.
- In-turn loop detector (#56): a PostToolUse hook for every tool (`scripts/autopilot-loop.sh`, bash builtins only)
  keeps hashes of the run's last 20 tool calls in `.claude/autopilot/.loop` (reset at every start) and counts repeats
  of the same call with the same input, which the Stop hook cannot see inside one long turn. The review packet shows
  "Repeated tool calls: max K× (tool)", the loops (8+ identical calls in 20) and the notes sent. With the new key
  `loop_nudge=on` the model is told at 8 identical calls to step back (re-read the error, change the approach or park
  the item), and once more at 16. Polling (`gh run view`, `gh pr checks`, `git status`, `tail`, `sleep`, Monitor,
  background-task output, MCP `wait`/`status` tools) is exempt. The nudge is not measured in Arena; off by default.
  Cost on Windows Git Bash: about 2 ms over bash start-up without a run, 10-20 ms with one.

### Fixed

- Stopping processes by name could kill the user's other programs: in the Arena an autopilot reviewer cleaned up with
  `taskkill /IM python.exe` and killed every Python process on the machine. While autopilot is on, the PreToolUse guard
  now denies kills by image name or pattern (`taskkill /IM`, `pkill`, `killall`, `Stop-Process -Name` or from
  `Get-Process`, `wmic process … delete`) and says to stop one's own processes by PID; every agent says the same (#19).

- Flag guard (found by the new fuzz tests, `tests/guard-probe.sh`): a PowerShell assignment in front of the removal
  (`$null = Remove-Item .claude\autopilot\on`, `$r=ri ...`) and quoted parts glued into one word (`.clau""de`) hid a
  literal removal of the flag; both are denied now. Removals inside `$( )`, backticks and `eval` stay allowed, as
  documented (indirect forms).

### Changed

- The flag guard fails closed (#42): `hooks/hooks.json` sets `"onFailure": "block"` on it (documented for Claude Code
  2.1.295+), so a flag guard that cannot start, crashes, times out or prints invalid JSON blocks the Bash or PowerShell
  call instead of letting it through. The taint guard and the task gate keep the default: their matchers cover Write,
  Edit or every tool in every session, autopilot or not, so a broken bash would block all work; the start's probe
  covers them instead. The flag guard now also denies when the command of a call sits past the first 8 KB
  of the hook input (it could not be read). The price: without a working bash, Bash and PowerShell calls are blocked
  until bash is fixed (bash is already required). Not measured in Arena; on by default.
- The marketplace installs fresh-web 0.1.2 (same code as 0.1.1, whose release did not publish; 0.1.2 also ships the
  MCPB bundle for Claude Desktop).
- Start: a project that is the home directory, a filesystem root or a parent of the home directory is refused with
  the way out (open the project's own folder) instead of starting without a rollback point. A project folder below
  a dotfiles repository at `~`, and a machine without git, still start without one, with the note.
- Phone app server (security review round 29): a reply is signed only for a request whose signature was accepted
  (a signed 204/401 for an unsigned request let a man in the middle fake "sent / delivered"); starting the server
  re-points the login autostart only from an installed plugin copy, never from a clone, a scratch copy or the tests
  (`AUTOPILOT_REMOTE_NO_AUTOSTART=1`); `stop` and `paused-user` are written as new files renamed into place (not
  through a hard link); security.md says what goes over plain HTTP and what the server reads and starts.
- Phone web app: a `#pair=` link with another token no longer replaces a saved pairing unasked; it asks first (the
  first pairing still needs no question). The Android app already asked.
- The prompt hook also recognises a start without a verb when it carries a duration: "autopilot for 3 hours",
  «автопилот на 3 часа», «автопілот на 2 години» (the whole first sentence; "autopilot for the drone" or a bug report
  does not count). These forms were in the guide and the skill but were left to the model.
- The run file records the branch checked out at the start (`from=`; a continued run keeps it), so the review packet
  names the branch to merge back into instead of guessing (two branches at the start commit gave a placeholder).
- Review packet, branch mode: a "Review and merge" section names the branch the run started from (`git diff`,
  `git switch <yours>` · `git merge autopilot/…`, `git branch -d`), and Rollback offers going back to that branch
  before the `git reset --hard` (now marked as the last resort). With a "State before autopilot" snapshot it says how
  to bring those uncommitted changes back.

- CI: ShellCheck 0.11 is pinned and lints `tests/run.sh` without its data-flow analysis, which needed about 9.5 GB
  there and got the runner shut down (#73); the Windows test job may take 60 minutes; GitHub Actions updated
  (checkout 7, setup-node 7, setup-java 6, setup-android 4, setup-gradle 6, upload-artifact 7, download-artifact 8).
- Tests: results reported from subshells are counted, and every case refreshes its clock, so a suite running over an
  hour no longer ages its fixtures (#22).

## [2.3.2] — 2026-12-08

The plugin's first start now sets up the limit data; the marketplace moves fresh-web to 0.1.1.

### Fixed

- First start of the plugin: the status line (where the limit rules get their data) and the block cap were never set
  up, because the skill runs the start script through the Bash tool, where Claude Code does not set
  `CLAUDE_PLUGIN_ROOT`. The script now finds the plugin from its own folder (also when it is called by a fully
  backslashed Windows path). Contributors: running it from a clone of this repository now sets up your real
  `~/.claude` the same way; set `CLAUDE_PLUGIN_ROOT=` (empty) to skip that.
- README (13 languages): after the first start, run `/autopilot:doctor`; a "no limit data yet" warning is normal until
  the status line has run once.
- docs/how-it-was-built: the 0.80 vs 0.20 figure is the early architecture-first eval, not Arena (its published runs: the same score
  at 3–4× the cost on Sonnet); the idle limit is three stops, not six. docs/guide: cost, not tokens; the 01.12
  after-solve share is not in the published Arena data, so it is no longer quoted. arena/README no longer says
  that no results are published.

## [2.3.1] — 2026-12-08

Fixes from a review of 2.3.0. autopilot-panel 0.3.2; autopilot-remote stays 0.3.1.

### Fixed

- A config folder that is a link (dotfiles, stow) no longer refuses every start.
- The usage stop ("until 14% of the limit") is no longer lost when the user answers a question before the start
  (for example "yes-yes-yes"): its record waits up to 2 hours. It ends with the weekly reset it was given before, and a
  figure outside 1-100 or above the 70% weekly rule is said, not silently dropped.
- "until 14% of the limit, for 2 hours" and all-caps Russian are recognised; "/autopilot until 50% of the limit is
  used, ..." in a goal is no longer read as a stop.
- The flag guard no longer mistakes `weekstop=1x` for the panel's `stop=1`.
- The panel's weekly meter shows the run's stop after an unlock.
- Messages, installers and docs point to docs/guide.md where they pointed to README sections that moved.
- The README says how to avoid permission prompts, what long runs cost, and where uninstall is.

## [2.3.0] — 2026-12-08

Security release, from an independent audit. autopilot-panel 0.3.1; autopilot-remote stays 0.3.1.

**Upgrading:** the first start in a project you ran with 2.2.1 or older is refused once. Autopilot moves the old
`.claude/autopilot` files, unread, to `~/.claude/autopilot-untrusted/` and prints one command that puts them back.

### Added

- A usage stop in the start command: "enable autopilot until 14% of the weekly limit", «включи автопилот до 14% лимита».
  Read only from your own prompt, never from the model. The panel's weekly meter shows it.
- `/autopilot:doctor` warns about a project whose old state will be set aside.

### Security

- A cloned repository can no longer start autopilot, continue a planted log or run its `check:` commands: only state
  that a start on this computer recorded (in the config folder) is continued.
- The task start token moved from the project to the config folder.
- A short message that names autopilot with an off word ("great work, stop autopilot, I'm going to sleep") now
  permits a stop; the model reads it and decides. A take-back ("no wait, keep going") cancels it.
- The flag guard denies commands that touch the user's stop and task records.
- The taint guard recognises more ways to download and run code (package managers, `git -C`, `sudo`, `docker run`).
- CI actions are pinned to commit SHAs; Dependabot keeps them current.

### Changed

- The README is short; the full reference moved to [docs/guide.md](docs/guide.md) and the task-mode policy to
  [docs/task-mode.md](docs/task-mode.md).
- A config folder that cannot be written refuses the start with the folder named.

## [2.2.1] — 2026-12-07

Released together: autopilot 2.2.1, autopilot-remote 0.3.1 (the Android app, `autopilot-remote-0.3.1.apk`, is attached to this
release; it installs over 0.3.0). autopilot-panel stays 0.3.0.

### Changed (phone app look)

- autopilot-remote: a warm Claude-like look with our own mark (no Anthropic logo or spark): ivory paper or warm
  charcoal, a clay accent on solid buttons and the readiness bar (no more indigo gradient), serif headings from the
  system's own serif faces (nothing is downloaded, the app still works offline). Every text colour holds 4.5:1 (WCAG
  AA) in light and dark, also on the soft tints under chips, badges and "working on" and on hovered buttons; field
  outlines hold 3:1 (the `Palette` tests check all of it). Placeholders are no longer faded, and a settled decision
  keeps its chip readable (a dashed edge instead of 75% opacity). Long button labels ("Остановить автопилот") wrap
  instead of running past the edge. The Android app's own start page uses the same palette.
- Android app: a light theme on light phones and a dark one on dark phones (window, status and navigation bars,
  and the page itself, which follows the theme on Android 10 and later; on older versions the page follows the
  WebView's own setting); switching the phone between light and dark while the app is open now redraws all of it
  (a pairing question on screen is asked again; a half-typed instruction may be lost on that switch).
  On Android 15, which draws apps under the system bars, the page now keeps clear of the status bar, the navigation
  bar and the keyboard. The installed web app's splash is ivory (a web manifest cannot follow the phone's theme).
- `remote/tools/screenshots.py` makes the README pictures from the real server and web app with a demo project in a
  throwaway config folder (headless Chrome or Edge); `remote/docs/screenshots` are regenerated with it.

## [2.2.0] — 2026-12-07

Released together: autopilot 2.2.0 (macOS supported, Italian added), autopilot-panel 0.3.0 (Italian labels),
autopilot-remote 0.3.0 (Italian, a server fix; the Android app, `autopilot-remote-0.3.0.apk`, is attached to this
release).

### Fixed (macOS, bash 3.2: issue #2)

- **macOS is supported**: the whole suite passes on macos-latest with its `/bin/bash` 3.2 (3735 checks, and the phone
  app server tests), and macOS is back in the push checks. The items below are what it took.

- Taint guard: a JSON-escaped command was decoded wrongly by bash 3.2 (`${s//"$bs/"//}` ends the pattern at the `/`
  inside the quotes), so a newline in a command turned into `"//n`. A command such as `ls` + newline + `curl …` then
  did not mark the session as having read web content, and harmless multi-line commands (a commit message with blank
  lines, a pipe continued on the next line) asked for confirmation.
- Taint guard: much faster on bash 3.2. Lower-casing no longer starts `tr` on every call, and a command is split at
  `;` and `|` once instead of piece by piece (`${rest#*;}`). bash 3.2 still replaces `${s//x/y}` in time quadratic in
  the length, so there a command over 1.5 KB is not scanned and asks (8 KB on bash 4+, as before; a dense 2 KB command took 6 s on a macOS runner). An 8 KB command had
  taken over three minutes on a macOS runner.
  If the split cannot be made (bash before 5.1 writes the here-string to a temporary file: a full disk), the command
  asks instead of passing unjudged.
- Taint guard, marking (bash 3.2): a Bash command over 2 KB is no longer parsed when the session is marked; a cheap
  substring test over the command decides (a curl/wget/URL anywhere in it marks the session). A 60 KB command had
  outlived the 10 s hook timeout there, so nothing was marked.
- Taint guard: a command with more than 100 parts after a download asks (100 empty `;` in front of a downloaded file
  had let it run unchecked).
- Task mode on bash 3.2: a button named in Cyrillic (the Russian or Ukrainian words for send, buy, delete…) passed the task gate without the
  user's confirmation. bash 3.2 reads a byte over 127 as a negative number, so the capital letter was never
  lower-cased and the word did not match; codes are now taken modulo 256 (also in the lessons store's UTF-8 cut).
- bash 3.2 keeps the backslash of `'` in a `${s//…/…}` replacement: the confirmation message of a paused task step
  was invalid JSON, and a project path with a single quote was quoted wrongly in the shell command the Stop hook and
  the start hook print. Both now use a variable for the quote.
- Stop hook and flag guard: a flag full of garbage (300 KB) no longer takes seconds on bash 3.2: the legacy deadline is
  cut to 64 characters before digits are taken from it.
- Flag guard fails closed past what it parses: a command over the 256 KB read cap, or one longer than the parsed part
  whose rest names `.claude`, is refused as too long to check (before, a flag removal behind a long pad passed
  unseen). On bash 3.2 at most 4 KB of a command is parsed (16 KB on bash 4+, as before): 16 KB of short commands
  took 15 s there. The Stop hook also recognises a decline written as UTF-16 (from PowerShell) on bash 3.2, whose
  `read` stops at the first NUL byte.
- A closed stdin no longer hangs the flag guard on bash 3.2 (the pipe of `$(head -c …)` took fd 0 and the reader
  waited on itself; the macOS test runs timed out there); the taint guard and the status line check it the same way.
- Tests: portable to the BSD tools of macOS (`sed -i` through a helper, `ago` instead of `touch -d '3 minutes ago'`,
  no `$` before `\|` in a basic regex, no `seq -s`).

### Fixed (lessons: issue #3)

- The lessons store lock holds an owner token. A stale lock (older than 60 s) is moved aside under the waiter's own
  name before it is deleted (one rename wins), and a save checks just before writing that the lock is still its own;
  a record whose lock was taken over loads the store again and redoes its change (up to 3 times; after a takeover the
  next attempt can wait up to 60 s), and `set` (approve/reject) says "another process took the store lock over; nothing
  changed, run it again" instead of writing. A record or set that is interrupted
  (Ctrl+C, a killed hook) releases its lock and temp file at once instead of leaving the lock to go stale. Two records of the same run at
  once count it once: the per-run marker is checked and written under the lock. A waiter now waits up to 75 s (was
  60 s, the same as the stale age, so a crashed owner's lock could outlast it). This narrows the stale-lock race; it does not make the mkdir lock atomic with the
  check (the window between the check and the write remains, microseconds wide). The rare
  lost write seen once on Linux CI could not be reproduced (none in about 1,800 runs of six simultaneous records in Linux
  containers), so its cause is not confirmed; the concurrency test now prints which lessons the store holds when it fails.

### Fixed (phone app server)

- A request refused with 401 (no or an old signature) now reads up to 64 KB of its body for half a second before the
  connection closes: closing with unread data made Windows send a reset, so the phone saw a network error instead of
  the 401 it learns its clock offset from. Unsigned clients still cannot hold a connection with a slow body.

### Added (Italian)

- Italian everywhere: `README.it.md`, `panel/README.it.md`, `remote/README.it.md`; the panel's labels with `lang=it`
  (the doctor accepts it); the phone app (web and Android) in 13 languages.

### Changed (CI)

- macOS is back in `tests.yml` (every push), running the hooks with `/bin/bash` 3.2; `macos.yml` stays for runs on demand.
- `macos.yml` may run 180 minutes (bash 3.2 on the macOS runner is slow; the earlier runs also hung on the closed-stdin
  test, fixed above).

### Changed (status line)

- One marker while a run is on: the left `● autopilot: on` (or `autopilot: paused`). The `▶ autopilot` that followed
  the percentages (`▶ автопилот` with `lang=ru`) repeated it, and during a pause contradicted it; it is gone. The
  `verified X/Y · claimed Z/Y` counts stay on the right.

### Changed (docs)

- READMEs: the translations show no Russian phrases (the trigger table and the weekly-limit row listed the Russian
  commands); the language list is ordered English, Deutsch, Français, Italiano, Español, Polski, Türkçe, Русский,
  Português (Brasil), Українська, 日本語, 简体中文, 한국어, and a line under it
  links the Vobank website in the reader's language.

### Added (Arena)

- `tools/arena.py` runs on a Claude subscription: a `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token` is accepted
  instead of an API key (costs are then estimates); `--conf KEY=VALUE` writes the run's own `autopilot.conf`
  (used by Arena v7 to compare `lanes` values).

### Fixed (Arena)

- The leak check skips a file that disappears while it reads the workspace (git's background maintenance deletes
  `.git/objects/maintenance.lock`), instead of failing the run with `FileNotFoundError` (seen on the macOS runner).

### Changed (docs: Arena)

- README (en, ru): the Arena section links the published raw results (Vobank/autopilot-arena) and sums up what they
  showed, including v7: 1, 3, 6 or 10 parallel helpers gave the same quality, and more helpers were slower and costlier
  on a task of this size, so `lanes=3` stays the default.

## [2.1.0] — 2026-12-05

**macOS is not supported in this release** (bash 3.2 fails 11 checks, see issue #2); Windows and Linux pass the
whole suite. Released together: autopilot 2.1.0 (the Stop hook's behaviour changed), autopilot-panel 0.2.0, autopilot-remote 0.2.0
(the Android app, `autopilot-remote-0.2.0.apk`, is attached to this release).

### Changed (docs: wake)

- Phone app README (all 12 languages): the relay runs on a Raspberry Pi, an old Android phone or a NAS (not a router:
  home routers cannot run it); the **Computer off? Turn it on** link on the app's no-connection banner is described;
  homes without an always-on device are pointed to vobank-wake's check-in mode.

### Added (doctor: wake)

- `/autopilot:doctor --family` also reports the new family member `wake` (turn the PC on from anywhere): installed or not
  (with the install command when not), and whether check-in mode is set up (`%LOCALAPPDATA%\vobank-wake\checkin.json`
  exists; its content is never read). Read-only.

### Added (parallel lanes)

- `references/parallel.md`: how autopilot fans out independent work to several helper agents at once (disjoint files,
  one integrator, a scout map, tight briefs, long runs only in the main session) and how many (`lanes`, default 3, max 6,
  lowered to 2 above 50% and 1 above 70% of the 5-hour window). New `autopilot.conf` key `lanes` (and in the
  `[autopilot]` profile section); `/autopilot:doctor` validates it, and `autopilot-start.sh` prints the value in effect
  as a `lanes: N` line (so a profile value reaches the model too). Advisory: the hook does not enforce it.

### Added (remote: Session view, pairing page)

- autopilot-remote: read-only **Session (live)** section on each project card (`GET /api/session`, signed, refreshed
  every 3 s while open): your prompts (also those typed while Claude works), Claude's replies and one line per tool
  call; never tool inputs or results. `<system-reminder>` blocks, `!` bash mode, hooks and compaction summaries are left
  out; texts are cut at 4000 characters and obvious secrets are masked (key/secret/token/password names, `Authorization:`
  schemes, `--password x`, `curl -u user:pass`, Russian `пароль:`, vendor keys, long tokens; paths and ordinary words stay).
  The first load reads back until it has 200 entries or 2 MB; the cursor carries the session id and the file identity
  and restarts the feed when the file was replaced.
  Paging: a reply carries `more` while entries remain (the page polls again at once); more new entries than the page
  keeps (400) return the newest 400 with `skipped`, over 2 MB new the newest 200 with `skipped` and `reset` (the page
  shows "(earlier entries skipped)"). A secret cut by the 4000-character limit is dropped with its
  token before masking. Strings in all 12 languages.
- The pairing page is reordered: the browser (PWA) QR code comes first, and the Android app and its QR code are under a toggle. In the
  Android app, `autopilotremote://` actions are accepted only from the bundled pages, never from the relay's page.

### Added (optional: turn the PC on, vobank-wake)

- New marketplace entry `wake` (the separate program [vobank-wake](https://github.com/Vobank/vobank-wake): Wake-on-LAN
  through the router or a tiny always-on relay; RDP only through Tailscale). Optional for the phone app: the Android
  app can be paired with the relay's link `vobank-wake://pair?url=&token=` (confirmed by the user, stored like the
  pairing); the "Can't reach your computer" page then shows **Turn on PC** (opens the relay's own page in the browser, which signs
  the request itself; the app's WebView keeps only its bundled pages) and **Forget the wake relay**. The PWA only mentions it in one line. All 12 languages; short
  "Turn the PC on when it is off" section in every `remote/README.*.md`.

### Added (family profile)

- `/autopilot:doctor --family` lists what the Vobank family profile `~/.claude/vobank.conf` sets: the `[fresh-web]` and
  `[arms]` keys (fresh-web and arms read them since 03.12; environment variables win), a warning for each arms key that
  can weaken host safety, for an `[autopilot]` section (autopilot does not read it: use `autopilot.conf`), for a section
  no product reads, and for a linked or oversized file that every product ignores. Read-only, builtins, bounded.
  Section names ignore case, as the products read them.
- The taint guard treats `vobank.conf` as sensitive wherever `CLAUDE_CONFIG_DIR` points (a write to it, or a command
  that mentions it, asks while the session is tainted): it can loosen arms and fresh-web for every project.

### Added (autopilot reads the family profile, 04.12)

- Autopilot reads the `[autopilot]` section of `~/.claude/vobank.conf` for the keys `~/.claude/autopilot.conf` does
  not set (`autopilot.conf` always wins, in meaning too: the profile's `schedule` counts only when `autopilot.conf` sets no
  `five_hour_limit`, `weekly_limit` or `schedule`). One shared reader, `confcat`, in
  every script that reads the settings (hook, start, status line, schedule --show, taint guard, report, canary,
  verify-bar; a test keeps the copies identical); the taint guard reads the profile only when it exists (it runs on
  every tool call). The profile is read as fresh-web and arms read theirs (no link, at most 64 KiB, the section name
  in any case, keys lower-cased, quotes stripped, the last value wins, a file that does not parse ignored as a whole, a
  relative CLAUDE_CONFIG_DIR read as no profile); a symlinked `autopilot.conf` is still followed; since every autopilot key can loosen a limit or a guard, on
  Linux/macOS the section counts only when no other user can write the file or its folder. `doctor --family` lists
  the keys it sets; the template has an `[autopilot]` section.

### Added (phone app works whenever the PC is on, 04.12)

- `autopilot-remote --autostart on|off|status`: the server starts when the user logs in, so the phone page works
  whenever the PC is on (the owner's request). No admin rights: the Windows HKCU Run key (pythonw, no console
  window), a macOS LaunchAgent, a Linux systemd user unit or else an XDG autostart entry, all with `--no-browser`.
  Only on the user's command; `off` removes every trace; refused until a project was started once (at login the
  current folder is the home folder). Each server start re-points an existing entry at the current file, so a
  plugin update leaves no dead path. Tests use a fake registry and fake launchctl/systemctl.

### Changed (launcher folder, 04.12)

- `autopilot-remote`'s launchers moved from `remote/bin/` to `remote/launcher/`: claude.ai refuses a plugin with files in
  `bin/` (`claude plugin validate --strict` now says so). The start skill runs them by path, so nothing changes for
  the user. `/autopilot:try` finds fresh-web's and arms' launchers in `launcher/` (they moved too) or, for older
  versions, `bin/`.

### Changed (daily budget carries over, 04.12)

- `daily_budget` is cumulative within a week (the owner's rule): unused points of earlier days carry over, days
  autopilot did not run included, so "6 of 7 yesterday, today from 30%" stops at 38%, not 37%. The carry is the
  baseline line's optional 4th field (tenths of a point, written only when above 0); a new week starts without it; an
  overspent day (a one-off weekly stop) carries nothing. The switch-off message names the carried points.

### Fixed (phone messages for a session opened above the project, 04.12)

- When Claude Code was opened in a parent folder and autopilot was started for a project below it, the Stop hook only
  looked at the opened folder, found no flag and passed silently, so phone messages never arrived. A stop whose folder has
  no autopilot state at all now still delivers the session's own phone inbox (`<config>/autopilot-remote/inbox/<session id>/`,
  same message block, `.msg` -> `.sent` -> delete protocol and limits); no flag is touched, another session's inbox is never
  read, and the no-inbox path stays fork-free. A folder that does have autopilot state and no flag (autopilot switched
  off) still drops stale messages as before. `autopilot-start.sh` now tells the user when Claude Code was opened in
  another folder than the project, so the session is not held by the hook.

### Fixed (review Q4, 04.12)

- Strict review 8: a bare stop word pauses only the run of the session that owns it (another session in the same folder
  released the owner's Stop hook and lifted its pause); Convergence needs the reviewed commit to be HEAD (later,
  unreviewed commits passed) and finds the last review anywhere in the receipt log (more than 200 gate records hid
  it). The docs say plainly that the hook checks the model's own record: it stops an accidental early exit, not a
  dishonest one.
- Convergence is accepted only for the exact verdict `nits only` (any case, a final full stop): any verdict that merely
  started with nits / no issues / none ("none of the tests pass") was accepted.
- Docs and the hook reasons say the switch-off phrase must be the whole message; inside a longer message it does not
  count, and the Stop reason tells the model to ask for just the phrase. Stale "stop switches off" wording fixed in the
  panel's toast (12 languages), install.ps1, the flag guard's header, start-manual.md and the operator-mode design.
- doctor --family: a profile that does not parse (a line before any section, a header without "]"), keys that look
  like secrets and fresh-web keys that can weaken safety are reported. The taint guard's docs list vobank.conf.
- docs/architecture.md: rows for paused-user and autopilot-week-stop, the converged exception, the Stop hook's
  pause / stop request / Convergence steps; a duplicated row removed. The v1 migration guide names only real v1 hooks.

### Added (moving from v1)

- Switching off understands natural phrasing: the whole short message may be "disable autopilot", "turn autopilot
  off", "please stop the autopilot", "turn off autopilot, thanks" or «выключи автопилот, пожалуйста»; before, only the
  exact "turn off autopilot" worked, and the flag guard then refused the model's stop. A longer text that only mentions
  such a phrase, or a question ("turn off autopilot?"), never switches off. Taglines and manifests now say autopilot
  works "until you switch it off" (a bare "stop" pauses).
- `docs/migrate-to-plugin.md` (and `.ru.md`): moving from the bare skill and `~/.claude/hooks` (v1) to the plugin in
  eight short steps, with the way back.
- A clear refusal when `.claude/autopilot` is a link (a symbolic link or a Windows junction), as in the v1 shared-folder
  layout: the start script and `/autopilot:doctor` name the project the link points to, say to open Claude Code there or
  remove only the link (the exact command; the files it points to stay), and point to the migration guide. Before, the
  message asked to "confirm it is yours", which changed nothing. The link is still never followed or read.

### Fixed (start hung on commit signing)

- The start's snapshot commit has a 45 s time limit. With signing that waits for a hardware key's touch or a passphrase
  prompt nobody sees, the start used to hang for good with the new branch already checked out and a stale start lock
  left behind. Now git and the signer it started are stopped (their own process group; the process tree on Windows),
  so the commit can never complete after the rollback; a lock it left is removed, the branch and index
  are put back, and the refusal says what to do (`git config commit.gpgsign false`, or a key without a touch).

### Changed (token diet — measured in Arena 01.12: same score at 3–4× the cost on Sonnet, 20–36× on Haiku)

- The autopilot skill (`SKILL.md`, loaded into every run) is half as long: 33.8 KB → 16.9 KB. Rare procedures moved
  to references read only when needed: phone decisions (`references/decisions.md`), worktree mode
  (`references/worktree.md`), the state-file list (`references/start-manual.md`); the canary and receipt details were
  already in `review.md` and `engineering.md`. No rule was dropped (checked rule by rule against the old text). Fixed on
  the way: the Convergence command printed as `printf 'converged` + a line break instead of `printf 'converged
'`.
- Convergence is now a real exit: the model writes `converged` to `.claude/autopilot/stop`, and the Stop hook switches
  autopilot off only when the last strict review recorded in this run (`autopilot-receipt.py review`) is nits-only at a
  commit of this run. Before, the flag guard left no way out, and finished runs kept adding tests for 4–17 more turns
  until the spinning rule ended them (Arena 03.12: 68–74% of the tokens after the task was solved).
- A small project's finish-pass review runs on sonnet (Arena 03.12, minisql ×3: 2.18 USD a run and judge 9.0, against
  2.63 USD and 8.0 with opus); medium and large projects keep opus for the round that confirms Convergence.
- New `<config>/autopilot-week-stop` = `<pct> <until epoch>`: a one-off weekly stop ("work until the week is at 50%
  today"); while it holds, the daily budget is suspended and autopilot switches off at that weekly percentage.

- The routine Stop-hook reason is shorter (1151 characters before the diet; its fixed text is about 810 now, with the pause
  and Convergence notes): every block stays in the context and is
  re-read on every later call (11–22 KB per Arena run).
- Skill: long runs (full suite, builds) stay with the main session in the background; subagents run targeted tests
  only and return with nothing of theirs running (a fixer that polled a 25-minute suite spent 362k tokens).
- Test guard: no SKILL.md may contain `$1`/`$ARGUMENTS` (Claude Code substitutes them when a skill is invoked with
  arguments, so an embedded script would reach the model mangled).
- Spin protection switches a run off after 3 stop attempts without progress (was 6), escalating at the 2nd:
  each forced continuation re-reads the whole context.
- `autopilot:reviewer` runs on Sonnet by default; Opus only for the round that would confirm Convergence
  (and security-critical changes). On Haiku runs the Opus reviewer cost more than all the model's own work.
- Skill section 3 ("Token economy") rewritten around the measured cost model (calls × context): no polling
  of background agents, no invented rounds after the bar is met, a log under ~8 KB read by section.
- Token diet, start: the ~17 KB start procedure of skill section 1 (re-read on every model call of every run, and
  5-8 calls to perform) is now the script `scripts/autopilot-start.sh`: one call does foreign-state and
  other-session checks, limits, git snapshot, branch/worktree, run file, status line, block cap and the flag (last),
  and prints `STARTED`/`CONTINUED`/`REFUSED` with short `tell user:` lines. SKILL.md shrinks by about 14 KB; the full
  manual procedure moved verbatim to `references/start-manual.md` (standalone installs, and the reference for the script).
- Arena report: time to solve, calls, start context, tokens to solve, share of tokens spent after solving and
  the cost multiple against the run without the plugin; tokens and turns now summed over every Stop-hook
  segment (they were taken from the last segment only and under-counted autopilot runs 6–10×).

### Changed (a bare "stop" pauses)
- A prompt that is only a stop word ("stop", "wait", "pause", «стоп», «стой», «хватит», «пауза», «подожди»; any case,
  trailing punctuation or emoji ignored) now PAUSES the answer instead of switching autopilot off. The prompt hook
  writes `.claude/autopilot/paused-user` and tells the model to end the answer with a one-line status; the Stop hook
  lets the turn end while it exists; the user's next message removes it ("pause lifted") and the run goes on.
  Only a phrase naming autopilot switches it off: "turn off autopilot", "stop autopilot", «выключи автопилот»,
  «стоп автопилот», `/autopilot stop|off`, `/autopilot:stop`. A stop word inside a longer sentence is neither.
- The status line shows a left indicator: `● autopilot: on` (green dot), `autopilot: paused`, or `autopilot: off`
  (a log exists, no flag, not the home directory), before the percentages and the existing `▶ autopilot` marker.

### Fixed (only the user stops a run)
- A stop file the model writes on its own no longer stops a run. In an Arena run the model followed the flag
  guard's own hint, wrote `.claude/autopilot/stop` itself ("the goal was met") and switched the run off. Now the
  prompt hook records the user's own stop per session (`<config>/autopilot-stopreq/<session id>`: a prompt that is
  "stop autopilot", «выключи автопилот», or `/autopilot stop|off`, `/autopilot:stop`; a bare "stop" only pauses);
  the flag guard and the Stop hook honour an empty stop file only with that record (the panel's and phone app's
  `stop=1` need none). Without it the Stop hook removes the file and the run goes on, and the guard's deny no longer
  suggests writing the file.

### Fixed (waiting for background agents)
- Waiting for a background subagent no longer counts as spinning. In an Arena run the model started a review
  subagent in the background and stopped six times in 15 seconds while waiting for it; the idle check switched the
  20-minute run off after 4 minutes. Now, while a background agent of the same session is running (read from Claude
  Code's own transcript records: the launch result and the queued completion notice or hand-back, never from model
  text), a stop without progress is let through and not counted; the completion notice resumes the session. The
  flight recorder marks such stops `"why":"wait"`. Background shells (a dev server) never count as a wait.

### Added (flag guard)
- `scripts/autopilot-flag-guard.sh`, a PreToolUse hook for Bash and PowerShell (plugin only; standalone installs have
  none): while autopilot runs, the model may not switch it off on its own. Seen in a real run: the task looked finished
  inside the deadline and the model ran `rm -f .claude/autopilot/on`, skipping review, report and lessons. Only literal,
  direct removals or moves are denied: `rm`, `rmdir`, `del`, `rd`, `Remove-Item` and their aliases, `mv`/`Move-Item`/
  `Rename-Item` by their sources, `git rm`/`git clean`, and `find <dir> -delete` limited to `-name on`, whose literal
  argument names this project's flag, `.claude/autopilot` or `.claude` (absolute under the project root, or relative to
  the hook input's `cwd` and a leading literal `cd`; globs, brace lists, `\`, any case; also inside `bash -c`,
  `powershell -Command`, `cmd /c`). The deny points at Convergence and at the absolute stop-file path. Allowed even
  then: `.claude/autopilot/stop` exists or is written earlier in the same command (an empty one only with the user's
  recorded stop request, see "only the user stops a run" above; `stop=1` from the panel or phone app always), the flag has `stop=` or a passed
  `until=`, or the flag is rewritten after the removal (start, take-over). Everything indirect is allowed on purpose
  (variables, `~`, `$( )`, `xargs` and pipes, `eval`/`iex`, extglob, `find` with other tests, `-Include`/`-Exclude`/
  `-Filter`/`-WhatIf`, `git rm --cached`, scripts), and writes are not guarded: an accident guard, not a sandbox, where
  a false deny costs more than a miss. Bounded (256 KiB read, 16 KiB of command text parsed), builtins only, bash 3.2+.
- `/autopilot:stop` and the skill's section 9 record the user's request first (`touch .claude/autopilot/stop`), then
  delete the flag. The Stop hook's reason for a stop file now says "Stop was requested (panel, phone app or
  /autopilot:stop)" instead of claiming the user pressed Stop.
### Added (Arena tasks)
- Arena task `cron` (77 small hidden tests, so the score is a fraction rather than all-or-nothing): parsing with names,
  steps and macros, the classic day-of-month OR day-of-week rule, February 29 across 2100, never-firing expressions,
  fast next/previous search. Added because `semver` hit the ceiling (17/17 for every model and arm in the pilot). The
  hidden tests and the reference were written independently from the prompt alone; where they disagreed the prompt
  decided (two test mistakes fixed, the prompt clarified in three places). `semver` and `cron` are now listed in the
  task tables of the Arena README and report templates.

### Changed (round value)
- Skill: "Every round must pay for itself" — after the bar is met and before the deadline, a round must deliver a
  whole user-visible increment, never one test or comment per round and commit; otherwise run the Convergence review.
  Arena (27.11) measured the failure it prevents: ~18 M tokens and 25 commits after the bar with no score change.

### Fixed (taint guard)
- The taint guard now covers claude-arms: every arms tool marks the session tainted (actions and `wait` return a
  screenshot), and while tainted every acting arms tool (click, type_text, press_keys, run_recipe, set_target, drag, scroll,
  click_element, ...) asks, saying "on your REAL desktop" for host targets; read-only arms tools do not ask.

### Added (installer)
- `install/install.sh` (macOS, Linux, Git Bash) and `install/install.ps1` (Windows PowerShell 5.1 and 7), with the same behaviour: a guided installer for the whole Vobank family (autopilot, autopilot-panel, autopilot-remote, fresh-web, arms). Interactive checklist (arrow keys, numbered fallback), presets Recommended / Everything / Custom, preflight with a fix per finding (Claude Code and version, git, Python 3.9+, Git Bash, Windows Sandbox only reported, never enabled), marketplace added once, installed plugins updated instead of reinstalled, `--yes --plugins`, `--dry-run`, `--uninstall`, `--lang en|ru|de|uk` (default from the OS locale), NO_COLOR and non-TTY aware, documented exit codes. Runs only `claude plugin ...`; no admin rights, never touches `~/.claude`, downloads nothing. Tests in `tests/installer.sh` with a fake `claude`.
- `install/install.cmd`: double-click launcher for Windows (written by the project's author): runs `install.ps1` from its own folder with the execution policy bypassed for that run only, passes options through, explains each exit code in plain words and keeps the window open.
- `install/uninstall.cmd`: the same double-click launcher for removing plugins: runs `install.ps1 --uninstall` from its own folder, always keeps the plugins' saved options and data (refuses `--purge` in any spelling), passes other options through, explains each exit code and keeps the window open.
- `install/README.uk.md`: the installer README in Ukrainian; the installer itself speaks Ukrainian (`--lang uk`, or a Ukrainian OS locale).

### Added (try: the proof card)
- `/autopilot:try` (`scripts/autopilot-try.sh`, helper `scripts/autopilot-try.py`): a first-run check of about three minutes that turns "configured (not verified)" into "works". One card, a line per plugin: green ✓ works, red ✗ broken with one exact `fix:` line, grey – not installed, plus the total time. autopilot: the Stop hook and the status line run in a temporary home by `scripts/autopilot-selftest.sh` (the script the standalone install embeds and calls in its step 4, not duplicated), and the current limit figures are shown when known. fresh-web (if installed; found read-only with `claude plugin list --json`, else `installed_plugins.json`): its MCP server starts over stdio with a temporary cache, initialize, tools/list and one `web_search` (3 results) answer, with the backend that answered and the time (one backend cooling down is still green, with a note; a crash, a hang, bad JSON or a blocked network is red with the fix). arms: only `doctor` (else `world_status`), read-only: sandbox, Docker and world state; never `world_start`, never an input tool, and a host screenshot only with `--host-screenshot`. panel and remote: their files (the remote server need not run). `--json` for machines; exit 0 when everything installed works, 1 otherwise, 2 bad usage. 120 s overall, a limit per step, child processes killed with their tree on a timeout (`taskkill /T /F` on Windows); the only network use is the one search. Tests: `tests/try.sh` with fake MCP servers (`tests/fake_mcp.py`) for success, slow, crash, bad JSON, no network and cooling down.

### Added (look at what you build)
- `references/world-preview.md`: how autopilot runs and looks at the project it builds in the arms parallel world
  (`world_start(project=…, project_mode="snapshot")` — a copy that filters only known secret names, secrets under
  other names are still copied; size limits refuse the start; dev server inside the world; walk the bar's
  scenarios; what was seen goes into the Done entry's "how verified"; checks that arms really has the `project`
  parameter (an old arms silently starts an empty world), that `project_copy` says `done:` and that the active
  target is the world; never `live` unless the user asked, never the real desktop unless the user allowed it in
  this conversation). The skill points to it from the verification step and the reference index.

### Added (task mode, P1)
- `/autopilot:task <goal>` ("autopilot, task: <goal>" / «автопилот, задание: <goal>», explicit commands only): one finite
  job in the arms parallel world (plus fresh-web for reading), ended by a report. New sibling skill `skills/task`.
  Options `--time` (units s/sec/m/min/h/hr/d, decimals allowed, bare number = minutes), `--steps-max`, `--budget` (% of
  the 5-hour window), `--strict`; defaults 30 min / 200 arms actions / 10 %. The design history (review rounds 2-11) is
  in `docs/design/operator-mode.md`.
- Start: only the user's own prompt starts (or restarts) a task. The UserPromptSubmit hook
  (`scripts/autopilot-task-confirm.sh`) writes a one-shot, session-bound start token in `$CLAUDE_PROJECT_DIR/.claude/
  autopilot` that records the user's strict mode (credential words in the prompt or `--strict`) and budget options;
  `scripts/autopilot-task-start.sh` requires and consumes it, ORs strict in, takes the smaller of each budget (an omitted
  argument takes the user's value), removes a stray `stop`, and writes the flag (`mode=task`), the frozen `task-snap`
  (task.md can only make it stricter) and `task-state` (`started`, `five_start`).
- State: `.claude/autopilot/task.md` (goal, status running|waiting|done|stopped, budget, `## Checklist`, findings;
  header keys count only before the first heading). Hook-owned: `task-state`, `task-snap`, `task-count`,
  `task-actions.log` (typed text hidden), `task-world`, `task-world-own`, `task-world-why`, `task-world-open`,
  `task-host`, `task-pending`, `task-confirm`,
  `task-start-token`.
- Stop hook: `scripts/autopilot-stop.sh` sources `scripts/autopilot-task-stop.sh` for `mode=task` (a standalone install
  without it switches the task off once with a note). Budgets and limits first (Stop, deadline, time, actions, limit
  share, the 5-hour and weekly thresholds), then status (`done` with open items sent back twice at most; `waiting`,
  `blocked` or a pending confirmation lets the turn end with flag and gate kept, waiting time not counted), unknown status
  capped, no progress ends the task. Ending writes a report skeleton (`scripts/autopilot-task-report.sh`: end state,
  times, counts from the hooks' records; Result, steps, findings, could not do, ignored on-screen instructions, next
  steps), asks Claude to call `world_stop` and fill in every TODO, and keeps the flag until no TODO is left (two reminders
  at most); then, once, it reminds Claude to call `world_stop` (unless the user asked to keep the world) when the gate
  allowed a `world_start` after the last `world_stop` (the gate's `task-world-open` marker).
- Gate `scripts/autopilot-task-gate.sh` (PreToolUse matcher `"*"`, PostToolUse for `world_start`/`world_status`/
  `set_target`), active only for the owner of a task flag; outside a task it reads its input through and exits (about
  0.05 s). Default deny: allowed are the known arms tools, fresh-web's five read tools, Read/Glob inside the project
  folder minus secret files and credential folders (Grep: one such file), the todo tools, ToolSearch, AskUserQuestion,
  Skill only for `autopilot:task`, Write/Edit only `task.md` and `task-report.md`, and Bash only the start and report
  helpers in the skill's exact form. Everything else is denied with a reason: other MCP tools and connectors, WebFetch,
  WebSearch, Agent, Monitor, SendMessage, PushNotification, NotebookEdit, Artifact, scheduling, worktree and plan-mode
  tools, PowerShell, any other shell command, unknown tools. Network and device paths (`//host`, `\\host`, `\\?\`,
  `file:`) are refused before any filesystem call. Whatever a task can read may leave through the web or the world.
- arms in a task: never the host (`set_target` only `world`, no `on_host`, no host-pointing environment, acting stops
  after a result shows the host); acting only after a `world_start` result in this task shows a running Windows Sandbox
  world this task launched (arms' note "parallel world ready", or "already running" after this task's own earlier start
  through the same arms server at the same world address, e.g. a retry after "starting"): a world that was already open
  (kept from an earlier task, maybe signed in; opened by hand or by another session) is refused with "call world_stop,
  then world_start", and a remote world (`ARMS_WORLD_URL`: VM, PC or Linux container, where `world_stop` only
  disconnects) or a world with a project folder mapped (`ARMS_WORLD_PROJECT`) is refused; the result is read only after
  the call's own input (text there cannot pose as arms' result); acting only through the arms server that started the
  world; the skill starts every task with `world_stop`, then `world_start`; `world_start` only with an empty input
  (no `project` or other arguments); no recipes; no clicks or drags by
  coordinates; `click_element` only by `id` or `index` with `expected_name`; `world_stop` always allowed (logged, not
  counted) and it ends the task's world record (acting needs a new `world_start`); time and action budgets enforced
  in-turn; actions counted under a lock and logged.
- Tripwire (best effort, not a lock): a `click_element` whose expected name holds an outward verb or stem (en, de, fr,
  es, pt, it, pl, ru, uk; tokenised, Unicode punctuation separates) pauses. Strict mode pauses every `click_element`, all
  typing and every key except navigation; outside strict mode keys and typing are not checked. A pause shows the gate's
  own step summary and a code; only the user's own message `confirm <code>` («подтверждаю <code>») in the owner session
  lets that exact step through once within 10 minutes; prompts with a `source` (scheduler fires) never confirm.

### Added (sure start)
- Sure start: an explicit autopilot command at the start of the user's own prompt (`/autopilot`, `/autopilot:autopilot`,
  "enable autopilot", «включи автопилот», …) is recognised by a new UserPromptSubmit hook (`scripts/autopilot-start-intent.sh`),
  not left to the model's reading of the skill. Measured in Arena (27.11): with a small goal the model often decided
  that autopilot was "not needed" and never started, even after `/autopilot:autopilot`. The hook records the command
  per session in `<config>/autopilot-pending/<session id>` (with the deadline from "for 3 hours" / «на 3 часа»); if that
  turn ends without a flag, the Stop hook holds it at most twice with the start instruction; a valid reason not to start
  (limits, model, no shell, another live session, foreign state) is recorded with `echo declined >> …` and releases at
  once. Deliberately narrow: plain language counts only when the whole first sentence of the prompt is the command
  (plus an optional duration), and the phrase later in the text, quoted, in a bug report or feature description,
  negated, in a question, `/autopilot stop|off|status|…` (also «стоп», «выключи», «статус») or other `/autopilot:*`
  skills never count; a missed command leaves the decision to the skill as before, and a false one costs one short
  hold, because the model may decline when the prompt was not a request to start. A deadline counts only right after
  the command, never inside the goal. The next prompt that is not a command forgets it;
  nothing is recorded while a run is already on in the project, and a whole-question argument ("/autopilot status?") or a
  zero duration never counts. Plugin installs only.

### Added (doctor --family)
- `/autopilot:doctor --family`: an extra read-only section for the whole Vobank family. Warns (never fails) about old v1
  hooks (`autopilot-*.sh`) registered in settings next to the plugin (double hooks; a script file nothing registers is
  ignored), no Python 3.9+ (remote, fresh-web, arms), no Chrome/Edge (fresh-web JavaScript rendering), Windows Sandbox
  not enabled or pending a restart (arms; the feature query needs admin and is time-limited, so a failed query with
  WindowsSandbox.exe present is only "state not confirmed"; nothing is ever enabled) and fresh-web/arms not configured:
  exact names only, from user-scope MCP servers, this project's entry in `~/.claude.json` and `.mcp.json` servers the user
  enabled (`enabledMcpjsonServers`, or `enableAllProjectMcpServers` in the user's own files, never in the repository's `.claude/settings.json`; minus `disabledMcpServers` and `disabledMcpjsonServers`), or plugins both enabled and installed. Reported as "configured (not verified
  connected)". Text taken from files is printed without control characters. An unknown flag is an error.
  One-line fix per finding. Without the flag the report is unchanged.

### Added (five_hour_action)
- `five_hour_action=off|pause` in `autopilot.conf` (default `off` = unchanged). With `pause` the 5-hour threshold no longer
  switches autopilot off: it is decided after the weekly and `daily_budget` rules (they still switch off and win), the first
  stop in a window writes `.claude/autopilot/.paused` ("<reset> <threshold>", the reset bounded to 5 h ahead; removed on every switch-off) and blocks once
  with "PAUSED until HH:MM" and a one-shot wake-up at the reset + 2 min (CronCreate); later stops in the same window exit
  silently whatever five_pct shows (no spinning count; `.paused` = "<reset> <threshold>", the reset bounded to 5 h ahead), unless the threshold is raised; after the reset everything is normal. A marker that cannot be written fails closed (OFF); a linked `autopilot-daybase` is named as a link in the daily-budget note; an
  invalid value counts as `off`. A `five_reset` more than 5 h 10 min ahead is not a real window: no pause, the normal OFF at the threshold. Flight recorder: a `pause` event. Doctor knows the key. SKILL section 2, README (en, ru).

### Fixed (personal limit policy, review)
- `autopilot-daybase` and `autopilot-lastseen` are written atomically (temp file in the same folder + `mv -f`); a pre-existing link is replaced, never written through. The "tomorrow at 00:00" wording can be an hour off on a DST change day.
- `daily_budget` now says "NOT enforced" when `autopilot-daybase` cannot be written, and the stale-data note survives when
  both `five_hour_limit` and `weekly_limit` are 0 but `daily_budget` is set.
- A lower `week_pct` within the same `week_reset` no longer moves the daily baseline down (two sessions writing
  `autopilot-usage` alternately reset it); a new week still starts a new baseline.

### Added (personal limit policy)
- `daily_budget=N` in `autopilot.conf`: at most N points of the weekly limit per calendar day (local time; a hard cap that `burn`/`only` lines and the unlock do not lift; a note in every reason when it cannot be enforced; a lower week figure never moves the baseline down) State file
  `autopilot-daybase`; a new day or week starts a new baseline; when the week's usage grew by N (compared in tenths) autopilot
  is switched OFF with "daily budget of the weekly limit (N%) used up — continuing tomorrow" and when the budget reopens.
- New `schedule=` conditions: `present` / `away` (file `autopilot-present` = expiry epoch), `alone` (no other consumer seen
  in the current 5-hour window: the hook's detector writes `autopilot-lastseen` and `autopilot-other`, only while a line
  uses `alone`), `five-last <N>m|h|d`, `five-resets-by HH:MM`. After the window, any order, each at most once; a line
  that does not parse still fails closed. `sched_ctx` in the schedule library feeds them (hook, status line, report, `--show`).
- One-day override file `autopilot-five-cap` (`A T B E`: cap A while the 5-hour window resets by T, else B, ignored after E),
  highest precedence; malformed = ignored. Doctor knows `daily_budget`. README (en, ru): "Personal limit policy" with a
  complete example. Tests: the scenarios of a hand-written v1 policy, ported.

### Added (limit schedule)
- `schedule=` lines in `autopilot.conf`: thresholds by local time window (`until`, `after`, `HH:MM-HH:MM`), `date`,
  or `week-last <N>m|h|d` before the weekly reset, with `five<=N` / `week<=N` caps, `only`, `burn` (weekly limit off and
  the reason tells Claude to parallelise, since unused weekly quota expires) and `expires YYYY-MM-DD`. First matching
  line wins; EVERY line is checked and one that does not parse switches autopilot off (hook), is a FAIL in the doctor and is flagged on the status line, never skipped; caps are 0..100, the window is the first word, an explicit `week<=N` also holds on free days and in the last 24 h; `bash scripts/autopilot-schedule.sh --show <conf>` prints what applies now (the skill's start gate uses it); without `schedule=` lines behaviour is unchanged. The grammar lives
  in `scripts/autopilot-schedule.sh` (the hook carries a byte-identical copy, compared by a test). The status line
  (`⏱ rule`) and the review packet show the active rule. Tests use a fake clock, `AUTOPILOT_TEST_NOW`, honoured only with `AUTOPILOT_TEST=1`.

### Added
- Run receipt wired into the skill: during a run the autopilot runs its quality gates through `autopilot-receipt.py gate` and records each strict review's verdict with `review`. New `--in <worktree>` for `isolation=worktree`: the gate runs in the worktree at its HEAD while the log stays in the project's `.claude/autopilot/` (before, the log would have landed in the worktree, where the review packet never reads it). README: where `tools/` and `scripts/` live after a plugin install.
- `autopilot-lessons.sh list` on an empty store prints `no lessons`; `approve` without a terminal now exits 2 instead of 0.
- Decisions inbox in `autopilot-remote`: the log template numbers every "Decisions to review" entry (`- D-7: <choice> — <why> (<where>)`, ids never reused; `[approved]` / `[vetoed]` markers and indented `- Why:` / `- Veto:` lines). The server parses that section (headings in 12 languages, else any `D-n` bullet; bounded: 256 KB read, 50 items, 400 characters, control and bidi characters removed) and serves it at `GET /api/decisions?id=<project>` (signed like every call); `/api/status` adds `decisions_open`, `decisions_total` and `decisions_rev`. The phone app lists them per project with **Approve**, **Veto** (confirmation, optional "what to do instead") and **Explain** (optional question), in all 12 languages. `POST /api/decisions` (`{"id", "decision": "D-7", "action": "approve|veto|explain", "note"}`) queues one ordinary inbox message — `veto D-7 #<fp>: <note> (<what is asked>)`, `<fp>` the 8-hex fingerprint of the entry as the phone showed it — built only from the checked action, an id that exists in the log and the user's note (never log text); a repeated tap while the same request waits writes nothing. The Stop hook delivers it like any phone message; the autopilot skill (section 4, "Decisions from the phone") says how to act: approve → mark it, veto → revert or re-plan that slice with a normal commit and mark it `[vetoed]`, explain → write `- Why:` lines under it, no code change.
- Opt-in taint guard (`taint=on` in `autopilot.conf`, default off; plugin installs): reading web content (WebFetch, WebSearch, any fresh-web tool) or screen text (the result of any claude-arms tool) marks the session tainted in `<config>/autopilot-taint/<session id>` (source and time). Until the user's next prompt (UserPromptSubmit clears it), a PreToolUse check answers `permissionDecision: "ask"` with the source and the reason before sensitive steps: writes to `.claude/**` (autopilot's notes and state and plan files excepted, its start flag and weekly unlock not), `CLAUDE.md`, `.mcp.json`, `settings*.json`, git/plugin hooks, CI files, git config, `~/.ssh` and shell profiles, and commands that write there or run `git config` (reads excepted), `git push`, curl/wget/`Invoke-WebRequest` uploads or `ssh`/`scp`/`sftp`. New `scripts/autopilot-taint.sh` (`mark`/`check`/`clear`; no fork with the guard off or no record), PostToolUse/PreToolUse/UserPromptSubmit entries in `hooks/hooks.json`, the doctor knows the `taint` key. Off by default because an unattended run usually reads the web early and writes CI files later, and would wait for a confirmation there. A tripwire, not a sandbox (see SECURITY.md).
  - Review round 1: while tainted, Bash/PowerShell asks for any command that mentions a sensitive name fragment in any case (`.claude`, `settings`, hooks, `.github`, `.ssh`, `autopilot-taint`, profiles, ...), writes through variables/globs/`~`/`cd`, redirects or downloads into a file (`curl -o/-O`, `wget`, `-OutFile`, BITS), creates links (`ln`, `mklink`, `New-Item -ItemType SymbolicLink/Junction`), changes git behaviour (`git -c`, `git remote add`), publishes or uploads (`npm publish`, `twine`, `gh gist`, `gh api` writes) or sends variables, command substitution or secret files over the network; Write/Edit normalise NTFS tricks and also cover `.vscode/`, `.envrc`, `.git/info`, `.gitattributes`, Startup; the taint record directory is protected. WebFetch and fresh-web tools are checked for long high-entropy or base64-like URLs. More taint sources: claude-in-chrome, the built-in browser, computer-use, and Bash/PowerShell `curl`/`wget`/`Invoke-WebRequest`/`gh issue|pr view`. Edits to `.claude/autopilot/log.md` while tainted are noted and the next prompt gets an `additionalContext` asking to re-verify those plan items; the autopilot skill marks and re-validates them. SECURITY.md now states the threat model and what stays bypassable; README and SECURITY.md document the headless `-p` behaviour (`ask` cannot be answered: use `taint=off`).
  - Review round 2: asks for inline interpreter code and pipes into shells, PowerShell aliases (`sc ac ni cpi mi ri ii iex`), `cd` with computed or parent targets, archive extraction, writes to `sitecustomize.py`/`conftest.py`/`.npmrc`, and commands over 32 KB (not scanned; round 4 lowered this to 8 KB); `curl`/`wget` taint only as a command word and names inside commit messages, grep patterns and `npm run` names no longer ask; fail-open and uncovered code-running files documented; documented allowed bypasses pinned by tests.
  - Review round 3: `mark` no longer fails open on a huge event (1 MB took 49 s to over 2 min, past the 10 s hook timeout): over 200 KB it parses only the head and judges a Bash/PowerShell command by a substring test, failing closed (curl/wget/URL anywhere taints), 1 MB in about a second. Pipes into a shell are matched on the normalised command word (`| "bash"`, `b\ash`, `/bin/bash`), and a variable or glob command word after a pipe (`| $SHELL`, `| /bin/b?sh`) asks; `git push` split by quotes or backslashes, `node -e1` and `$a -c id` ask. Fewer false asks: `find` without `-delete`/`-exec`, `mkdir x && cd x`, `git log --grep=`, `grep "a\|settings"`, `npm run x -- --settings`, multi-line commit messages.
  - Review round 4, pipes: the denylist of shells after a pipe kept being bypassed (`| env FOO=1 bash`, `| sudo -u root bash`, `| doas`, `| ionice`, `| chroot / bash`, `| wsl bash`, `| {sh,}`, `| ash`/`csh`/`pypy3`, `| awk -f -`, `| make -f -`, `| xargs -I % %`, `source <(curl x)`, a newline after `|`, Windows paths such as `C:\Windows\System32\cmd.exe`). New design: when a command has a network fetch anywhere in it, EVERY stage after a pipe must be on an allowlist of passive consumers (`grep head tail wc sort uniq cut tr jq cat tee base64 sha256sum xxd ...`, PowerShell `Select-String`/`Select-Object`/`ConvertFrom-Json` ...), else it asks; the command word is compared after removing quotes, a leading path and `.exe` (backslashes only for the Bash tool); an unknown, variable, glob/brace or unparseable word asks. `<(`/`>(`, `source`, `.`, `eval`, `iex` next to a fetch ask; a newline or backslash after `|` continues the stage; quoted text is masked (`echo "choose sh|bash"` no longer asks); `Get-Content x | ? {$_}` no longer asks. Without a fetch the old shell denylist remains (now with `ash csh tcsh rbash pypy*`, wrappers `doas ionice setarch chroot wsl ...`, `awk -f`, `make -f -`). The full-scan cap fell from 32 KB to 8 KB (a dense 32 KB command took 12-14 s, past the hook timeout = fail open): over 8 KB a command asks; the worst command at the cap takes about 2 s. Next to a fetch, PowerShell asks on `iex`/`Invoke-Expression` in any form, script blocks, `Invoke-Command`, the call operator `&`, `Start-Process`, `Add-Type`, `Invoke-Item`, and any file run as a command word (`.x`, `x.exe`, `x.ps1`); `.DownloadFile(...)` counts as a download into a file and `HttpClient`/`WebRequest` as fetches; `xxd -r`, `less` and `more` are no longer passive (`less`/`more` can spawn a shell with `!` or LESSOPEN); `||` after a fetch is treated like `|`. Fetch-and-run programs next to a fetch ask (`regsvr32 rundll32 msiexec installutil odbcconf forfiles cmstp msxsl pcalua wsl`, `$ExecutionContext`), and fetch words glued to `=` `(` `;` `,` are seen (`$s=irm x`).
  - Review rounds 5-6, downloaded files: Files that a download writes (`curl -o`/`-O`, `wget`, `-OutFile`, `DownloadFile`, BITS, `certutil`, `bitsadmin`, `> file`, `tee file`) are remembered in `<config>/autopilot-taint/<session id>.files` (newest 200, dropped on the next prompt), and a LATER command that runs or loads one (as a command word, or an argument of `bash`/`python`/`node`/`powershell`/`cmd`/`start`/`Start-Process`/`rundll32`/`msiexec`/`Import-Module`/`.`/`chmod` ...) asks. Round 5 details: wget short-flag clusters (`-qO`, `-nvO`), targets with `$var` or directories keep only the basename, `Out-File`/`Set-Content`/`sc`/`Add-Content` targets are recorded, the URL tail only for `curl -O` and plain `wget`, one- and two-character names are ignored, a remembered file counts as run only as a command word, the first operand of an interpreter/loader or a `chmod` target (`python process.py data.json` stays quiet), bare subcommand names (`install`, `build`, ...) match only as paths, quote and backslash tricks are normalised the same on both sides, `tool.exe` also matches a bare `tool`, the record is appended atomically and compacted under a mkdir lock. Option parsing is per loader, so `bash -x a.sh`, `sh -x`, `perl -x/-w`, `ruby -w` and `bash -o pipefail a.sh` still count as running a downloaded `a.sh`, while `python -m http.server` does not. The memory lives for the current prompt only (cleared with the taint mark on the next prompt); renamed or copied files are not followed (`tar`/`unzip` of a downloaded archive asks); it is a best-effort tripwire that complements approval prompts and sandboxing, not a replacement.
- Autopilot Arena (`arena/`, `tools/arena.py`): a benchmark skeleton for long-horizon runs. Three small tasks (`todo-cli`, `rate-limiter`, `md2html`), each with a prompt, a seed repository, hidden acceptance tests written blind from the prompt and a `meta.json`; reference solutions in `arena/reference/` (never given to an agent) keep the hidden tests honest. `arena.py prepare` copies the seed to a temp workspace and `git init`s it, `run` builds the `claude -p` command with or without the plugin (dry-run unless `--i-accept-cost`), `score` runs the hidden tests against a separate copy of the workspace, `report` prints a table or JSON per task and arm and flags configurations with fewer than 5 runs. Anti-leak: hidden tests never enter the workspace (checked by content before every run). Standard library only; tests use a fake agent (`tests/test_arena.py`, run by `tests/run.sh`).
- Lessons across projects (`scripts/autopilot-lessons.sh`), user-approved: at stop, the `Lesson:` / `Урок:` lines a run wrote AFTER its own `Run-start: <tag> <flag>` log line (the skill writes it; no run file, flag or marker = nothing recorded, so a log shipped by a cloned repository records nothing) are redacted and stored as `pending` in `<config>/autopilot/lessons.jsonl` (local, mode 600, mkdir lock, retired and rejected ids kept as tombstones); `pending`, `approve <id>`, `reject <id>` are the user's, the skill never approves. `select <project> [k]` shows only approved lessons of the same stack, quoted, length-limited and labelled untrusted advice. `Applied-lesson:` / `Review-found:` counters (applied, judged, helped, failed) come from the current run only, once per run id; a lesson judged in 3 runs with under half helped is retired (no immunity, class `other` included; `Review-found: none` is not judged). A weak signal from the model's own lines, documented as such. UTF-8-safe truncation; only printable ASCII, Latin and Cyrillic letters pass (no zero-width, bidi, tag characters); `approve` needs a terminal and the typed id (advisory: README gives a permissions.deny rule), `reject` also revokes; the run file must match the live flag; 16-hex ids; `/autopilot:lessons` lists pending lessons and the command to run. Tests in `tests/lessons.sh`.
- Run receipt: the report also writes `.claude/autopilot/receipt.json`, a sha256 hash chain over the run's commits (commit, tree, recorded gate commands with output hashes, reviewer round and verdict). New `scripts/autopilot-receipt.py` (`gate`/`review` append to the receipt's own `receipt-log.jsonl`, which the Stop hook never rotates, unlike `flight.jsonl`; `build`) and `tools/verify.py` (checks the chain and trees and runs nothing by default; `--replay ... --run-commands` replays gates in a throwaway worktree, which executes arbitrary commands from the receipt, so only for trusted receipts). Proves internal consistency only, not truth, authorship or that it was not replaced; optional `ssh-keygen -Y` signature, and a requested signature that cannot be made is reported ("NOT signed") instead of skipped silently. Hardening: every python call in the report path runs isolated (`-I`, so a `json.py` in the project is never imported); links are never written through (`receipt-log.jsonl`, unique `O_EXCL` temp files); gates run on a dirty tree are marked `dirty`; records of commits that left base..ref are counted as `orphan_records`; `verify.py --repo` fails a chain that does not match `git rev-list base..head` and exits 2 on malformed receipts.
- Reviewer canary — measurable convergence. Once a strict review comes back nits-only, the round that would confirm convergence is a canary round (`skills/autopilot/references/review.md`, "Canary round"): the new `autopilot:saboteur` agent (sonnet) plants 1–2 realistic bugs of major severity into a scratch copy and records them in a sealed canary file; the reviewer reviews that copy without being told; a nits-only verdict counts toward "two nits-only reviews in a row" only when the reviewer also reported every canary. The new `scripts/autopilot-canary.sh` does the git side safely: `create` adds a scratch worktree `<project>-canary-<id>` on a new branch `autopilot-canary/<id>` at the run's HEAD (`--from` the run's worktree with isolation; never a checkout, commit or reset in the user's checkout or on the run's branch); `seal` checks the canary file (1–2 canaries, every changed file recorded and every canary file changed, lines inside the file), commits the plant on the scratch branch, exports the tree into a fresh one-commit repository `<project>-canary-<id>-review` (no history, no other branches to diff against, no state folder) and records the canary file's checksum; `score` matches the reviewer's Markdown findings (file plus keyword or a line within 3, rated minor or worse; severity inline or from the heading; the "Top 3" summary skipped), prints recall and whether the round counts, and records it in `.claude/autopilot/canary.tsv`; `clean` removes only that round's worktree (a linked worktree of this repository at the recorded path, on its branch or detached), its `autopilot-canary/<id>` branch and the review copy carrying the round's marker (`--all` for leftovers). The review packet (`report.md`) gets a "Reviewer canary" section: rounds, bugs planted and reported, recall, rounds counted toward convergence. Tests with scripted repositories cover the full cycle, every refusal, the user's checkout, run branch and other worktrees staying unchanged, isolation (`--from`) and a project in a repository subfolder. Bounded and honest: the canary is hidden from the reviewer's brief and from the copy's git history, but it is not a sandbox — the sealed canary file (now under `~/.claude/autopilot-canary/<id>/`, read-only, outside the project) sits on the same filesystem and a reviewer that goes looking can find it. Canary rounds run only on the round that would confirm convergence (after one nits-only round), at most 2 per attempt (one stronger retry after a miss, then the normal rule with "canary not caught — convergence measured without canary"), and not above 50% of the 5-hour usage or with the weekly budget nearly spent (`autopilot-canary.sh gate`). A finding without a severity word still matches a canary and counts as minor; a match needs the file plus a line within 3 or a specific identifier (not a generic word); the seal refuses when the run's branch or main moved while the saboteur ran (its confinement is prompt-enforced).
- Oscillation detector (`scripts/autopilot-churn.sh`): parses `git log -p --unified=0` since the run's start tag (bounded by commit count and bytes) and reports regions — matched by file and line-range overlap, tracked across line shifts — that 3+ different commits rewrote, with the number of A-to-B-to-A flips. Pure additions and a single large refactor are never counted. The Stop hook runs it rarely (every 5th progress stop on a new HEAD, or when the newest commit message contains "review"; at most 4 s, never failing the hook) and appends one line of advice to its reason when a region keeps flipping: stop patching, write adversarial tests first, replace general rules with explicit lists, or redesign. Tests with scripted oscillating and normal repos.
- Verified vs claimed readiness. Bar criteria in the log may carry `check: <command>` (runnable proof, exit 0 = met; sub-line or inline in backticks; several = all must pass) or `judged by: review #N`; the skill and the log template now ask for one under every criterion. The new `scripts/autopilot-verify-bar.sh` runs each check in the project folder (`--in <worktree>` under isolation) with a per-check timeout (`--timeout N`, default 300 s; GNU `timeout`, else a process-group watchdog on macOS) and stdin from `/dev/null`, refuses commands that look destructive or irreversible (an accident guard only, trivially bypassed: a `check:` line is arbitrary code that runs when the model runs the script, so the skill runs only checks it wrote itself in this run and never ones from outside content; `rm`, `mv`, `tee`, `> file`, `sed -i`, `find -delete`, `sudo`, `kill`, `shutdown`, `push`/`publish`/`deploy`/`upload`, git `reset`/`clean`/`checkout`/`stash`/`commit`/`push`/…, `branch -D`/`tag -d`), refuses linked or git-tracked state, and records pass/fail with timestamps in `.claude/autopilot/bar-status` (output tails in `bar-status.out`, bounded: 1 MB per check while it runs, the last 8 KB kept). `--list` (with a warning header and each check's origin hint) shows what would run, `--status` prints the summary from the last run; neither runs or writes anything. The status line shows `verified X/Y · claimed Z/Y` next to the autopilot marker; the review packet adds that line and the gap (claimed `[x]` but the check fails, timed out, was refused, has not run since it was edited, or is absent; judged-by criteria listed apart) under "Readiness and bar" and in the PR notes. The skill runs the script after each item and before the review packet, as does `/autopilot:stop`; `/autopilot:status` reports the gap. Checks never run from the Stop hook or the status line.
- Flight recorder and replay. At every stop of a held run the Stop hook appends one JSON line to `.claude/autopilot/flight.jsonl`: time, the stop's number in this run (a new flag nonce starts again at 1), round or switch-off and why (`stop`, `deadline`, `limit5`, `limitw`, `idle`), progress and the idle count, the HEAD of the checkout whose progress it measured (read from the status snapshot it already takes: no extra git call), readiness and the first open plan item from the log, the 5-hour and weekly limit figures with their age, the seconds since the previous line, the run's start tag. Builtins only (the one fork is a `mv` every 4000 lines, when the file rotates to `flight.1.jsonl`); a failed write is skipped silently and never changes the decision; a linked or folder flight file is never written; no path, session id or nonce is recorded; `flight_recorder=0` in `autopilot.conf` switches it off (the doctor knows the key). `tools/replay.py` (standard library) reads the flight files and git history and writes one self-contained, offline `replay.html` (no external assets, a CSP without network access): the run played back in 90 seconds (`--seconds`) on a scrubbable timeline, the readiness curve, commits over time, the limit burn, every slice of work with its commits and `--numstat` diff stats, a table view, light and dark. By default the page has no absolute paths, user name, e-mail addresses or commit authors (`--include-paths` keeps them); the latest run by default, `--all` for every run. Fixture tests: `tests/test_replay.py` (synthetic flight file and throwaway repository) and hook tests in `tests/run.sh`.
- Opt-in worktree isolation: `isolation=worktree` in `autopilot.conf` (default `branch`) keeps the user's checkout untouched — no branch switch, no commit of their changes — while autopilot works in a git worktree of its own. The new `scripts/autopilot-worktree.sh` (start step 4) tags HEAD `autopilot-start-<ts>`, runs `git worktree add <parent>/<project>-autopilot-<ts> -b autopilot/<ts>`, records `worktree=`, `branch=`, `base=`, `from=` in `.claude/autopilot/worktree` and prints the path; a continuing run reuses it, or re-attaches it to its branch when the folder is gone. The state folder stays in the original project (the Stop hook is keyed by `CLAUDE_PROJECT_DIR`): the hook names the worktree in every reason (the session's shell starts in the user's checkout, so the model works by absolute path) and measures progress there, so the user's own edits never count; the review packet reads the run's branch and lists how to review, merge and remove the worktree (`git diff <branch>...autopilot/<ts>`, `git merge`, `git worktree remove`) instead of a reset; the doctor warns when the recorded worktree is missing and knows the `isolation` key. Nothing is ever merged or removed for the user; a project in a repository subfolder is refused rather than worked on in place. Isolation is a property of the run, not of the global config: every run records its identity in `.claude/autopilot/run` (`tag=` its start tag, `mode=branch|worktree`) at start step 4, before the flag — the skill in branch mode, the helper in worktree mode — and keeps it to the end. The record is followed only when that file says `mode=worktree` and the record's `base=` is the run's tag — by the hook, the review packet, the doctor and the stop/status skills alike (one shared `runid` function, compared by a test); switching `isolation` in `autopilot.conf` mid-run changes nothing for the live run (the hook adds a note, the doctor a warning), any other record is a leftover of an earlier run and is ignored, and without a run file (a run started before it existed) a record counts under `isolation=worktree` only, as before. A record is trusted only if it names a real linked worktree of this repository, not the user's own checkout or another of their worktrees, with the recorded `autopilot/…` branch checked out (one validation, identical in the helper, hook, report and doctor). The doctor uses the helper's own finished/restore decision (one shared `wtrestore` code, compared by a test): a run whose worktree folder was deleted before its first commit is "missing", not "finished", and archiving is advised only for a finished run and never while the flag is on. A worktree folder deleted before the run's first commit is re-attached rather than archived as merged; a finished run's record is archived only after the new worktree exists, and a name taken in the same minute gets a numeric suffix.
- `/autopilot:doctor` (`scripts/autopilot-doctor.sh`): a read-only installation check that prints one line per check and a fix for each problem — bash on PATH; the Stop hook registered exactly once (the plugin vs. `hooks.Stop` entries in the user, project and project-local settings, so a leftover standalone entry next to the plugin is reported); the status line wired and its script present; the usage file present and under 15 minutes old (or why it is missing); `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` for the project; git, the branch and the run's `autopilot-start-*` tag; linked or git-tracked `.claude/autopilot/` state (which the skill refuses); `autopilot.conf` errors by line (non-numbers, junk lines, bad weekdays, unknown keys and languages, duplicates); a flag left by a dead session. Exit 0 with no problems, 1 otherwise; it never writes anything or prints the flag's nonce.
- Review packet at the end of a run (`scripts/autopilot-report.sh`, run by `/autopilot:stop` and the skill's Stopping section): writes `.claude/autopilot/report.md` and prints its path — goal, readiness and bar status (met / total, open criteria), what was done (newest first, plus the archive count), the commits since the `autopilot-start-*` tag (`git log --oneline` and `git diff --shortstat` totals), uncommitted tracked changes, tests and quality gates from the log, decisions to review, what waits for you, limits at report time, wall time from the tag to now, the rollback command with the files a reset would delete, and a ready-to-paste PR description. English or Russian labels. It never pushes or changes git state, refuses linked or git-tracked state, and replaces a linked `report.md` instead of writing through it.
- `autopilot-panel`: labels in 12 languages (`lang=` in `autopilot.conf`: en, ru, zh-CN, es, pt-BR, de, fr, ja, ko, tr, pl, uk; aliases `zh`, `pt`; case-insensitive, unknown falls back to en).
- `autopilot-remote`, a third plugin in the marketplace (`remote/`): the autopilot phone app. A local Python server (standard library only) with token pairing, an installable PWA and an Android app built by CI and attached to releases. It shows the step, readiness, deadline, limits and log; phone instructions are written to the config folder's inbox and delivered to the owner session by the Stop hook; Stop writes the `stop` file.

### Fixed (Arena review)
- Arena `run`: hard cost cap (`--total-cap-usd`, default 20; cap + per-run budget ≤ 30, so at most 27 with the default per-run 3) with a shared, locked ledger; a per-run `--max-budget-usd` (default 3, shrinking near the cap) is always passed; unknown cost stops the batch; paid runs need `--model` and `--i-accept-cost`. The `with` arm loads a temporary copy of only the plugin's files (no hidden tests or reference answers); runs use a temporary `HOME`/`CLAUDE_CONFIG_DIR` unless `--use-real-config`; timeouts kill the process tree; `claude` is resolved via `shutil.which`. `report` groups by model and adds stdev, min/max and cost; scoring crashes are recorded as errors, not 0 passed. The cap ledger is one global file for all roots, kept in a durable state folder (not %TEMP%) with a `.created` marker, `ARENA_LEDGER` only with `ARENA_TEST=1`, spend a union by run of ledger and `result.json` (never reset by a missing ledger; spend also counts every `result.json`), cap + per-run budget is kept at or below 30, an over-budget run stops the batch, and Ctrl-C kills the child tree and records the run as unknown (this also fixed the hidden-test runner crashing on non-ASCII output under a cp1252 console); `n` counts only runs with a `result.json`. If the ledger is deleted while a run is in flight, `settle` no longer recreates a ledger holding only that run: it stops with the Rebuild instructions (the cost stays in the run's `result.json`) and the next run is refused. A roots index outside the state folder (`~/.autopilot-arena-roots`, append-only) and the default root are always scanned, so deleting the whole state folder no longer hides other roots' `result.json` costs; ledger writes are atomic; the child gets no `ARENA_*` variables. A paid run without `ANTHROPIC_API_KEY` (and without `--use-real-config`) is refused before any budget is reserved, since the temporary config has no login; the README gains an Authentication section (pass the key to the Arena command only, never globally).

### Changed
- `autopilot-remote` phone app polish: an offline banner (last updated time, "retrying in…", Retry button) with automatic retries that back off; "queued" then "delivered" confirmation under the instruction box; labelled instruction field, 44 px targets, darker warning/ok colours for contrast, visible focus, reduced-motion support, long German/Polish labels wrap; new strings in all 12 languages.
- `autopilot-remote` 0.2.0: phone instructions are stored outside the project, in `<config>/autopilot-remote/inbox/<session id>/<time>-<rand>.msg` (one atomic file per message, at most 20 undelivered, 2000 characters each, accepted only once the run has a session owner) instead of `<project>/.claude/autopilot/inbox.md`; the Stop hook delivers all of them in order and whole and renames them to `.sent`; it deletes them once that stop's reason is known to have arrived and sends them again, on each fresh turn within a day of delivery, if Claude Code may have dropped it (see Fixed). The Stop reason now says "pressed Stop (autopilot panel or phone app)". Limit bars use `five_hour_limit` / `weekly_limit` from `autopilot.conf`.
- The pairing page is a private local file (`<config>/autopilot-remote/pair.html`) opened in the browser; the `/pair` and `/pair/info` endpoints and `--print-pairing` are gone, `--no-browser` is new. With `--local` and no `--host` the QR codes point to 127.0.0.1.
- The Android app asks for confirmation before switching to a different computer when a pairing link arrives; Russian strings added.
- The phone app and the pairing page speak 12 languages (English, Russian, Chinese, Spanish, Portuguese, German,
  French, Japanese, Korean, Turkish, Polish, Ukrainian), picked from the phone's language; server errors carry a
  code the app translates.
- `autopilot-remote`: new `--add-project DIR` adds to the remembered project list (`--project` replaces it); the start skill uses it. A 401 no longer unpairs the app ("pairing expired", it keeps trying; a new code replaces the token). Android app: one token per computer, Back on the app page closes the app, a pairing link reopened from Recents is ignored, a "Pair with another computer" link. The Stop hook delivers phone messages strictly in order (from the first that does not fit the ~12000-character budget, later ones wait).

### Security
- `autopilot-remote`: replies are signed. Every `/api/` reply has `X-AR-Reply-Sig`, an HMAC over the request's nonce, the status and the body hash; the app verifies it before rendering and shows "reply not authentic" otherwise, so a plain-HTTP Wi-Fi attacker can no longer rewrite `/api/status` or `/api/log`. Apps built from this version need a server of the same version.
- `autopilot-remote`: connection flooding. A connection must send its headers within 5 s; at most 6 unsigned connections per address; when all 32 slots are taken, a silent unsigned connection is dropped for a newcomer, and a signed one never is.
- `autopilot-remote`: one server per port, also on Windows (exclusive bind; a second start fails with "cannot listen on port"), so `--new-token` really revokes. Requests may be dated at most 10 s ahead of the computer; for ~10 s after every (re)start all requests are refused, so nothing signed before the start can be replayed. The pairing page is also deleted on SIGTERM and console close (a hard kill cannot be caught).
- `autopilot-remote`: the token never travels over the network. Every API call is signed (`X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig` = HMAC-SHA256 over method, path, time, nonce and body hash; ±120 s window; each nonce accepted once), computed in plain JavaScript because WebCrypto is unavailable on http LAN pages. A listener on the Wi-Fi sees signatures, not the token, and cannot replay or alter requests; status, log and instructions are still unencrypted on the LAN (use Tailscale on untrusted networks).
- Nothing inside the project is treated as a phone message (a cloned repository cannot plant one); a linked `.claude` folder is ignored by server and hook.
- Only failing signatures are throttled (20 per address per 10 minutes; a valid signature is never locked out); connection cap 32, idle timeout 15 s, body up to 16 KB, negative Content-Length refused. The Content-Security-Policy is `'self'` only (no CDN).

### Fixed
- `autopilot-remote`: a flood of slow unsigned POSTs could hold every connection slot and lock the phone out. The signature is now checked from the headers before the body is read (the app and `--stop` send the body's SHA-256 in `X-AR-Body`, which the signature covers; an unsigned or invalid request gets a 401 and the connection is closed), any connection without a valid signature is evictable in every phase, and a signed body must arrive within 5 s and match the signed hash. App and server must be of the same version (an older server's CORS preflight does not allow `X-AR-Body`).
- `autopilot-remote`: a new app talking to an older server no longer says someone is tampering: an unsigned reply from a server with no or an older version shows "the PC server is out of date: update autopilot-remote" (the data is still not shown); only a wrong signature shows the tampering message. The server clock in a 401 is compared in constant time.
- `autopilot-remote` docs: reply signing protects the Android app only; the browser's page code (`app.js`, `sw.js`) is fetched over plain HTTP unauthenticated, so use the Android app or HTTPS/Tailscale in a browser.
- Settle is idempotent at the 15/16-line boundary: a run file already carrying its stamp's `stopped=` line is left alone whatever its size (a 15-line file stamped to 16 lines was moved aside by a second settle), and settle counts lines exactly like `runid` (reads of up to 1024 characters; a 1024-character line counts twice) instead of peeking past a full buffer. Same code in the hook, the script and the standalone copy.
- Settle, review round 19: a run file of exactly 16 lines (with or without a final newline) no longer gets `stopped=` as line 17, which runid, the report and the doctor never read: 16 lines or more is malformed and moved aside (15 lines still get `stopped=` as line 16; same code in the hook, the settle script and the standalone setup). A last line of exactly 1024 bytes without a newline is now detected (a one-character peek after a full read buffer, builtins only) and gets its newline before `stopped=`. The status skill's stamp command answers `no-stamp` for a flag without a usable nonce (legacy, short, or the example value) instead of `stamp-differs`, with prose for each answer, and strips a byte order mark only at the start of the first line.
- Settle, review round 18: a run file whose last line has no newline (`flag=ABCDEF` written without one) gets a newline before `stopped=`, instead of becoming `flag=ABCDEFstopped=ABCDEF` and losing trust after stop; a run file of more than 16 lines (longer than runid reads, so `stopped=` could land out of sight and be appended again) is malformed and moved aside; a read-only run file no longer prints an error (exit 0 as before). The status skill's stamp check validates the nonce like runid (BOM stripped, 8+ characters, letters/digits/`_`/`-`, not the example value); the autopilot and stop skills say that a linked run file is left alone and a `stopped=` naming another stamp is moved aside.
- Run-file settling, review round 7: the Stop hook's own switch-offs (panel or phone Stop, deadline, 5-hour and weekly limits, spinning) now settle the run file before deleting the flag, exactly as the stop flow does — before, they deleted it unsettled, so a correctly stamped run file lost its trust: a worktree run's review packet dropped its "Review and merge" section, and a branch run's packet could offer `git worktree remove` / `git branch -D` for an earlier run's worktree. Settling is one shared `settle` function, in the hook and in the new `scripts/autopilot-settle.sh <project root>` (identical code, compared by a test; embedded in the standalone setup as `~/.claude/hooks/autopilot-settle.sh`), which `/autopilot:stop` and the skill's section 9 now run instead of inline one-liners — with the absolute project root, so it works from inside the run's worktree. It reads the flag and run file like `runid` (CR and BOM stripped, the last `nonce=` line, the nonce's character set checked), appends `stopped=` only once, and moves a leftover aside without overwriting an existing `run.stale-*`. Without a run file or with a nonce-less flag nothing changes. The status skill's stamp check also uses the last `nonce=` line. Tests: every hook switch-off path, the r16/r17 regressions, settling from another directory, the settle edge cases.
- Run-file trust after the flag is gone (review round 6): a stamped run file (`flag=`) is trusted without a flag only if it carries `stopped=<its stamp>`, which the stop flow (`/autopilot:stop` step 1, the skill's Stopping step 1) appends while the flag still exists; a stale run file (stamp missing or different while the flag has a nonce) is moved aside to `run.stale-<ts>` before the flag is deleted. So the review packet and the doctor no longer offer `git worktree remove` / `git branch -D` for another run's worktree after the stop flow deletes the flag. The doctor says so as a warning (never a FAIL). Run files without `flag=` and flags without a nonce behave as before. The status skill gets a command that compares the stamp without printing the nonce; the standalone run-file step prints a message when it refuses. Tests: the stop order, a claim keeping the nonce, pid-less helper locks.
- Run identity, round 5: a stopped worktree run followed by an `isolation=branch` run no longer counts as "continuing" — the skill treats a run as continuing only when `.claude/autopilot/run` says `mode=branch` and the checkout is on `autopilot/<ts>` for its tag, otherwise it does the full start order (1)–(4) and never writes a run file for a tag whose branch is not the current one, so the run cannot end up committing on the user's own branch. A run file is now stamped with `flag=<last 6 characters of the flag's nonce>` (start step 6; the worktree helper keeps the stamp); while the flag has a nonce, the hook, report and doctor ignore a run file with another or no stamp (an earlier run's leftover when step 4 was skipped) — builtins only, no git in the hook — and the unowned-flag claim keeps the nonce. The doctor warns about such a run file and about HEAD on an `autopilot/<ts>` whose start tag is newer than the run file's, and no longer presents the run file's tag as this checkout's rollback tag when the checkout is on another branch. The worktree step says "replace steps (1)–(4); the helper writes `mode=worktree`"; the status/stop skills match a record without `base=` through its `branch=autopilot/<ts>` like `runid`; the standalone setup does not write the run file through a symlink; the worktree helper gives back a just-created, pid-less lock it moved aside instead of deleting it.
- Stop hook: a delivered phone message whose `.sent` name carries its delivery time no longer overwrites the state-folder variable while it is checked, which could make that stop's status snapshot and kept switch-off reason land in the wrong place (now covered by a regression test).
- Worktree isolation, after review: the Stop hook follows `.claude/autopilot/worktree` only while `autopilot.conf` says `isolation=worktree`, so a finished worktree run no longer makes every stop of a later `isolation=branch` run say "nowhere to work… switch off". A finished run's record (its worktree folder gone, its branch merged into the user's branch or HEAD, or gone) is archived as `worktree.done-<YYYYMMDD-HHMMSS>` — never deleted — by `autopilot-worktree.sh` at the next start (which then makes a new worktree instead of refusing) or by the stop skill; the doctor reports such a run as finished instead of asking you to delete the record.
- Review packet: with any worktree record it never advises `git reset --hard` (which would have reset the user's checkout and their parallel commits); a gone branch is reported as "branch gone (merged or deleted?)" and no commits are read from HEAD. Wall time counts from the latest run's start (the record's `base=`, else the newest `autopilot-start-*` tag).
- Printed commands single-quote every path and branch (`'\''` for a quote) in the review packet, the hook's isolation reasons and the worktree helper's messages, so a space or `$(…)` in a path is inert when pasted.
- A worktree is trusted only when it is a real linked worktree of the project (git's `gitdir` file in `<git dir>/worktrees/<name>` points back to its `.git`: a copied folder is not), and a missing one is restored only at `<parent>/<project>-autopilot-*`. Backslashes in a hand-written record path are read as `/`.
- A switch-off reason with a missing worktree no longer adds "restore it… else switch autopilot off".
- Worktree isolation, after a second review: `autopilot.conf` is global, so isolation can be switched off while a worktree run is on. The review packet no longer takes such a run for a branch run: it is reported as the worktree run it is (its commits, not the user's). `git reset --hard <tag>` is suggested only when HEAD is on an `autopilot/*` branch and no record (current, ignored or `worktree.done-*`) names the tag as `base=` — a worktree run's start tag sits on the user's own branch, where the reset would have wiped their commits and uncommitted files; otherwise the packet shows the range, `git revert` and switching back, and says why. Neither the doctor nor the helper advises archiving (moving) a record unless that run is finished, and then as `worktree.done-*`, so its tag stays protected. The stop skill and section 9 follow the same rules.
- Worktree helper: the finished run's stale registration is removed with `git worktree remove <its path>` (that entry only) instead of a global `git worktree prune`, which also dropped the user's other worktrees whose folders were briefly away (an unplugged drive), with their index and detached commits; the review packet's clean-up step is scoped the same way.
- A rebase or bisect in progress in the run's worktree (detached HEAD; `rebase-merge/head-name`, `rebase-apply/head-name` or `BISECT_START` names the run's branch) no longer makes the helper, the hook, the report and the doctor call it missing; a run's worktree with another branch checked out is reported as "HEAD is not on the run's branch", with how to switch back, never as missing and never with advice to move it.
- Worktree helper: one at a time per project (lock folder `.claude/autopilot/.wtlock`; a dead helper's lock is taken over), so two sessions starting together never overwrite each other's record, and a tag that a record names is never deleted. The report labels an existing but foreign worktree accurately (not "missing") and picks the newest start tag numerically (`-10` after `-2`); the doctor too. A garbled helper message (`checked outautopilot/…`) is fixed.
- Worktree isolation, after a fourth review: which record belongs to the live run is no longer guessed from "the record's `base=` is the newest `autopilot-start-*` tag on HEAD", which failed when the checkout was switched to another branch mid-run (a later branch-mode run was then told to commit in an earlier run's kept worktree, and the doctor FAILed) or when a re-enabled branch run made no new tag, and cost a `git tag --merged HEAD` on every stop (~0.6 s on a 200k-commit repository without a commit-graph) once a worktree had been tried. The run's identity file `.claude/autopilot/run` decides instead, with no git call in the hook for it. A run's worktree folder lost mid-run is reported the same way by the hook and the doctor, whatever `autopilot.conf` says: missing, restore it with the helper, never fall back to the user's checkout. A reset is suggested only to the run's own tag on its own `autopilot/<ts>` branch. The helper's stale-lock takeover never moves a folder back onto the lock's name (with three or more helpers that could nest it inside a new lock): the stale lock goes to a name of its own and is deleted, a live lock caught by mistake is given back with `mkdir`, a helper checks before its first change that the lock is still its own, and it releases only its own lock.
- Doctor: a hook or status-line path quoted in settings is read whole, so `"C:/Users/John Doe/.claude/hooks/autopilot-stop.sh"` no longer gives a false "does not exist".
- Stop hook: phone instructions are no longer lost when Claude Code drops a block's reason (block cap,
  `--max-turns`). A delivered message is renamed to `.sent` and deleted only at the next stop of the turn it
  started (`stop_hook_active: true`); at the next stop of a fresh turn it is delivered again, marked "sent again".
  The same for the one-shot reasons that switch autopilot off (Stop pressed, deadline, limits, spinning): the
  reason is kept in `.claude/autopilot/.offnote` and repeated once, only to that session, within a day.
- Stop hook: a `.offnote` planted by a repository can no longer slow every stop or live forever: its header is
  read 256 characters at most, the reason only by its own session and capped at 128K characters, and a note dated in
  the future is dropped. A `.sent` message is sent again only within a day of its delivery (the time is in the file name).
- Stop hook: at a switch-off, phone messages still waiting are handed over in the off reason instead of being
  promised for a next stop that deletes them; any beyond a 48000-character budget are reported as not
  delivered. Only redelivered messages carry the "sent again" label.
- Stop skill: `stale_minutes=0` (never stale) no longer reads as "session gone" (`find -mmin -0` matches
  nothing); a linked `.claude` is refused. Status line: no autopilot marker through a linked `.claude` or
  state directory.
- Panel: `updated=` in the usage file never vouches for a window the panel did not see; file-only figures
  older than 15 minutes carry a staleness note.
- `autopilot-remote`: inboxes of sessions gone for a week are removed (bounded, at start and hourly); a bare
  IPv6 `--host` is refused (the server listens on IPv4 only); the service worker caches only good answers; a
  Stop waiting for an idle owner session says it applies at that session's next stop; the pairing page's
  error is translated.
- Stop hook: a `phone` variable in the environment no longer leaks into the reason.
- Stop hook speed on Windows: no external command at all on a stop without a flag (builtin stdin read, `rm`
  only when there is something to remove; 113 → 56 ms), and the per-file modification-time scan runs only
  when it can decide anything (log moved, status unchanged): with 1000+ untracked files a typical stop
  went from ~650 to ~290 ms.
- Stop hook: git runs with `core.fsmonitor=false` (a downloaded repository's config could otherwise run a
  command on every stop), never over a repository at the home directory or a filesystem root, and the
  plugin's hook has a 30 s timeout in `hooks.json` (also in the standalone setup).
- A cloned repository can no longer plant the run's memory: the skill treats a linked `.claude`,
  `.claude/autopilot` or file in it (`log.md`, `archive.md`, `originals/`, `block-cap-set`, …) and any file
  git tracks there as foreign — it tells the user and does not read, continue from it or start. The hook
  ignores a linked `log.md` (no progress from it) and a linked `unlocked`, and replaces a linked `.stamp`,
  `.idle` or `.progress` instead of writing through it.
- `/autopilot:status` no longer contradicts itself: it updates the log's estimate (and keeps working) only
  for this session's own run, otherwise it only answers; its commands honour `CLAUDE_CONFIG_DIR` instead of
  a literal `~/.claude`, it flags limit data older than 15 minutes and refuses to report foreign state.
- `/autopilot:stop` no longer silently ends another live session's run by deleting its flag: it writes the
  `stop` file (as the panel does), so that session finishes its step, commits and summarises; it still clears
  the flag of a session that is gone (no transcript activity within `stale_minutes`).
- The log template, the skill and the example now say "Done" lists the newest item first, which is how the
  panel picks "Last done" (the first ticked item).
- The every-stop reason and the skill's "never say done" rule now name the one exit, the Convergence rule
  (two strict reviews with only nits and no new user-visible criterion: switch off, then say so). The
  skill's example nonce `k3v9q2xw7m4p` is no longer accepted as proof of authorship (anyone may have
  copied it); a test runs the skill's example command, JSON-encoded as in a transcript, through the claim.
- Docs: SECURITY.md and docs/architecture.md now list exactly what the hook writes and deletes (including
  `.offnote` and the phone inbox outside the project) and how the usage file is written; uninstall also
  removes `<config>/autopilot-remote/`; CI validates the panel with `--strict`.
- Panel: Stop never writes through a linked `stop` file, and a linked `.claude` folder above the state
  directory is ignored like a linked state directory (as the hook does).
- Stale or missing limit data is no longer silent. The status line refreshes `updated=` in
  `autopilot-usage` at least once a minute even when the numbers are unchanged; the panel writes the same
  file (same format, only the windows it saw) after each turn from the session's live figures, so the hook
  has data on every surface; when the data is missing or older than 15 minutes, the hook says so in its
  reason. The panel's parser no longer claims to show "exactly what the hook will enforce".
- `autopilot-remote`: closing the Stop confirmation with Android Back (or Esc) after an earlier confirmed Stop no
  longer sends a second Stop; the message limit counts what was typed (a line break is one character, as in the app);
  a malformed request line no longer prints a traceback, and logged request lines are escaped (no raw terminal
  escapes); the app shows server errors and "cannot reach the computer" in its own language (errors carry a `code`);
  a first visit says "not connected" instead of "pairing expired"; "Forget" in the Android app also deletes the
  forgotten computer's token; two messages sent within one clock tick keep their order.
- `autopilot-remote`: `--local` is remembered (`--lan` undoes it), so a later `--add-project` start cannot silently
  reopen the server to the LAN; new `--stop` stops the server on this computer (a signed request to 127.0.0.1) — the
  start skill uses it to add a project to a running server; bad `--port`/`--host` values (and a bad saved port) get a
  clear error instead of a traceback; a bare IPv6 `--host` is bracketed.
- Panel: Stop pressed before the panel's first poll (right after a load or reload) no longer answers "could not stop".
- The log parser in the panel no longer treats the Russian "Планка" (Bar) heading as "План" (Plan).

### Changed
- Stop hook spin check is bounded: `.progress` holds a fingerprint (`git <cksum>` of the porcelain v2 status) and only the first 1000 records are checked for fresh modification times; the snapshot is a `mktemp` file `.status.XXXXXX`, removed after use (20k untracked files: 105 s to 0.8 s).
- Unowned-flag claim: transcript lines are cut at every `"type":"` marker, so the nonce must appear inside the same Bash, PowerShell or Write tool call; the new flag is written through `mktemp .on.XXXXXX` then `mv`.
- Panel Stop button writes a separate file `.claude/autopilot/stop` (`stop=1`) instead of appending to the flag; the hook honours both and removes `stop` when the flag is gone or the run is switched off. The panel never rewrites the flag.
- Panel ignores a limit window whose reset time is unknown, like the hook.
- Skill: rollback point in a fresh repository (commit after `.gitignore` and a secrets check, `--allow-empty` if nothing), originals of untracked user files committed before editing, no git use in an enclosing repository rooted at `~` or `/`; rollback warns that files added after the tag are deleted by the reset. `/autopilot:status` continues only if the run's `session=` is this session.

### Documentation
- SECURITY.md and `docs/architecture.md` describe the panel plugin, the project settings files the hook reads, the `stop` file and the `.progress` format; uninstall steps now include `autopilot-panel`.

## [2.0.0] — 2026-11-21

Autopilot now works like a senior engineering team, not just a tireless one.

### Added
- `autopilot-panel`, a second plugin in the same marketplace (`panel/`): a live pane with the current step, readiness, limit bars, deadline, threshold buttons and a stop button, on every Claude Code surface including mobile.
- Engineering playbook (`references/engineering.md`): discover → architecture → walking skeleton → vertical slices → hardening → polish, scaled to project size; pre-mortem, two-options rule, reversibility test, anti-pattern list, safe changes to existing codebases.
- Architecture artefacts: `docs/architecture.md` with ranked, measurable quality attributes and ADRs with real alternatives (`references/templates.md`).
- Micro-design and Definition of Done for every plan item.
- Quality gates per ecosystem (`references/quality-gates.md`): detection table, no-new-warnings policy, never weakening gates.
- Strict-review protocol with a rubric and a ready reviewer brief (`references/review.md`).
- Claude Code plugin: `.claude-plugin/plugin.json`, own marketplace (`/plugin marketplace add Vobank/claude-code-autopilot`), Stop hook registered by the plugin — no manual `settings.json` edits for the hook.
- Agents with pinned models: `autopilot:architect` (opus), `autopilot:reviewer` (opus), `autopilot:scout` (haiku).
- Commands `/autopilot:status` and `/autopilot:stop`.
- Session ownership: the hook holds only the session that switched autopilot on; other sessions in the same folder are free.
- Status-line marker `▶ autopilot` while a run is active; `lang=ru` setting for Russian labels.
- Guidance to lift Claude Code's consecutive Stop-block cap (`CLAUDE_CODE_STOP_HOOK_BLOCK_CAP`).
- Behavioural evals for `claude plugin eval`: activation (EN/RU/deadline; "do it yourself" and questions must not start it) and an `architecture-first` quality case with a no-plugin baseline.
- `docs/architecture.md` and ADRs for autopilot itself; SECURITY.md, CONTRIBUTING.md, issue/PR templates; an illustrative log in `examples/`; plugin icon.
- Block cap set to a finite `"1000"` only in the project's `.claude/settings.local.json` (marker `.claude/autopilot/block-cap-set`); global settings are untouched, and uninstall still handles the legacy global `"500"`. Autopilot warns that the first run may end after ~8 rounds (resume with `claude --continue`).
- Git safety: snapshot of tracked changes only (`git add -u`), untracked files listed under "Waiting for you", `autopilot-start-…` tag and a new `autopilot/YYYYMMDD-HHMM` branch; never `git init` in the home directory or a filesystem root.
- Stale-run takeover only by the skill on an explicit "enable autopilot": if the owner's transcript has been silent for `stale_minutes` (new `autopilot.conf` key, default 30, 0 = never) the new session rewrites the flag. The hook never takes over a run and never pulls an unrelated session in; an unowned flag is bound only to a session whose own tool call (in its transcript) contains the flag's random `nonce=`. Claims are atomic (mkdir lock, re-validation, temp file + rename).
- Convergence rule: after two strict reviews in a row with only nits and no new user-noticeable criterion, autopilot switches itself off and reports.
- No-shell fallback: without shell access autopilot does not start but still applies the method.
- Safety rule: no real credentials, production systems, paid APIs or global installs; a container or VM is recommended for long unattended runs.
- Uninstall steps moved to `references/uninstall.md`; project tags and branches are left alone unless the user asks.
- CI: `claude plugin validate --strict`; releases check that the tag matches the plugin version and take notes from this changelog.

### Changed
- An unowned flag (session id not substituted) is bound only to the session whose own tool call contains the flag's random `nonce=` (a session that merely read the flag, or loaded autopilot's skill text, is not); a stop without a valid session id never touches an owned run; the status-line marker mirrors the hook (owner only; an unowned flag only where no session id is known).
- Start order: limits → branch and snapshot → settings → flag, so autopilot's own settings edits never land in "State before autopilot"; a project `statusLine` override goes to `.claude/settings.local.json`, never the shared `settings.json`.
- Config values without digits keep the safe defaults; leading zeros are decimal; commas may separate free days.
- Skill and hook messages are in English; Claude still talks to the user in their language. Trigger words in English and Russian.
- Flag file format is now `key=value` (`session=`, `nonce=`, `until=`, and `stop=1`, written by the panel's Stop button); v1 flags (empty or a bare deadline) are still parsed, but such a run is held only for stops without a session id — restart autopilot to bind it to a session.
- Hook reasons carry the absolute log path and are JSON-escaped for any path (quotes, backslashes, Cyrillic).
- Spin protection counts progress only when the log changed and, in git projects, the repository changed too (`git status` records differ, or a changed file has a newer mtime, so re-editing counts); the hook also clears the weekly unlock when it switches off.
- Status line: recursion guard for a wrapped previous status line, per-process temp file, write only on change, pure-bash parsing (~160 ms per refresh on Git Bash, was ~860 ms); `CLAUDE_CONFIG_DIR` is honoured for usage and conf in the status line and the hook.
- A standalone hook copy steps aside when the plugin is enabled, so the hook never runs twice.
- Hook and status-line scripts are embedded in `references/standalone-setup.md` instead of `SKILL.md`, keeping the skill lean.

### Fixed
- Inline `#` comments in `autopilot.conf` were misparsed as digits; `#` now starts a comment anywhere on a line.
  The README config blocks are now regression-tested verbatim.
- Repository hygiene: ShellCheck-clean scripts, `.editorconfig`, Dependabot for GitHub Actions.

## [1.0.0] — 2026-11-21

First version (distributed privately as a bare skill; never tagged on GitHub).

### Added
- `autopilot` skill: continuous work until "stop", a written quality bar, value-first prioritisation, a strict reviewer and the `.claude/autopilot/log.md` log.
- Stop hook `autopilot-stop.sh`: keeps Claude working; switches autopilot off on deadline, subscription limits and spinning.
- Status line `autopilot-statusline.sh`: saves 5-hour and weekly limit usage for the hook, keeps the user's previous status line.
- Limit rules: stop at ≥ 70% of the 5-hour limit; at ≥ 70% of the weekly limit start only after the reply "да-да-да".
- Token economy: Opus for the main work, Haiku and Sonnet for subagents, never Fable.
- Activation only on an explicit command with the word "автопилот" or `/autopilot`.
- "How much is left" estimates corrected by actual pace; `autopilot-start-…` git tag as a rollback point.
- Settings in `~/.claude/autopilot.conf`; tests on Linux, macOS and Windows (Git Bash); ShellCheck.

[Unreleased]: https://github.com/Vobank/claude-code-autopilot/compare/v2.4.0...HEAD
[2.4.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.4.0
[2.3.2]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.3.2
[2.3.1]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.3.1
[2.3.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.3.0
[2.2.1]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.2.1
[2.2.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.2.0
[2.1.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.1.0
[2.0.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.0.0
