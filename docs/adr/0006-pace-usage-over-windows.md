# 0006. Pace usage over the 5-hour window and the week

Status: accepted · Date: 2026-12-13 · Issue: #16

## Context
A run can use up the 5-hour window in two hours and then sit OFF (`five_hour_action=off`, the default) or paused for the
rest of it, and it can eat the weekly limit early in the week. Today the only brakes are hard thresholds
(`five_hour_limit`, `weekly_limit`, `schedule=`, `autopilot-five-cap`, `weekstop=`, `daily_budget`). They decide *when
to stop*, not *how fast to spend*. The issue asks for pacing that is on by default, `pace=off`, an exception on the
user's word for the current window, and relaxation near a reset.

Constraints:
- The Stop hook runs on every stop. Its hot path uses builtins only, with no fork on Windows; it supports bash 3.2.
- The limit data (`<config>/autopilot-usage`: `five_pct five_reset week_pct week_reset updated`) is shared by the whole
  subscription. It is written by the status line or the panel, and it can be stale or missing.
- Model-facing text is English (ADR 0004).
- User records live in `<config>` and are keyed by session. The model must not be able to write them. The flag guard
  is a tripwire for this, not a barrier (SECURITY.md).

Quality attributes, ranked: (1) **safety of the run**: pacing never ends a run, never loosens a cap and never blocks a
user message; (2) **the run lasts**: in a long run no window reaches its cap before about its reset; (3) **hook
cost**: no fork on the non-pausing path and less than 5 ms added per stop in Git Bash; (4) **explainability**: every
decision can be stated in one line by the reason, the doctor and the docs. If (2) conflicts with (1), (1) wins. For
example, when the pause marker cannot be written, pacing falls back to a note instead of switching off.

## Options (the pause mechanism, the only hard-to-reverse choice)
1. **Idle pause with a marker** (the same mechanism as `five_hour_action=pause`). The hook blocks once with "PAUSED for
   pacing until HH:MM", writes `.claude/autopilot/.pace` and lets every stop through silently until then. The model
   schedules one CronCreate wake-up.
   - Pros: the idle session spends no tokens. A user message is answered at once because no tool is running. The
     machinery and its wording are already proven by `.paused`.
   - Cons: it depends on a wake-up (CronCreate, or else the user's next message). Claude Code can drop the announcement
     (block cap), and then nobody schedules the wake-up. That is retired below by `told`.
2. **In-turn wait.** The hook blocks with "run `sleep N`, then continue". The model sleeps in a Bash call (at most 10
   min per call) and loops.
   - Pros: no scheduler needed, and it resumes on time without help.
   - Cons: every 10 minutes a turn re-reads the whole context, so pacing spends usage in order to save usage. A message
     the user types waits until the running `sleep` finishes, which violates attribute (1). The idle check sees no
     progress and counts the stops toward spinning.
3. **Notes only, never pause** (rejected outright). It cannot stop a run that ignores the economy advice, and the
   issue requires a pause when the run is far ahead.

## Decision
Option 1. It has a marker of its own (`.pace`), separate from `.paused`, so the semantics of the threshold pause
stay as they are. The design follows.

### Formula (per window, integer arithmetic, one shared function `pacewin`)
Inputs: `U` = the window's used percent in tenths of a point (`tenths` from the percentage as written), `R` = the
reset epoch, `now`, the window length `L` (5-hour window: 18000 s; week: 604800 s) and the effective cap `C` in percent
(5-hour: `lim5` after `sched_eff` and `fivecap`; week: `limw` after `sched_eff`; 0 = no cap).

- The window is known only when `0 < R − now ≤ L + tol` (tol is 600 s for the 5-hour window, matching the
  existing 5 h 10 min bound, and 3600 s for the week). Otherwise that window is not paced.
- `el = L − (R − now)`, clamped at 0 or above. Week elapsed is therefore `604800 − (week_reset − now)`, which assumes a
  7-day window that ends at `week_reset`.
- **Pacing budget** `B10` (tenths):
  - `1000` when `C = 0`.
  - `C·10` when crossing the cap only pauses (the 5-hour window under `five_hour_action=pause`).
  - `C·10·5/6` when crossing the cap ends the run (the 5-hour window under `off`, and the week).

  Why 5/6: the far-ahead line below is `B·(e + 0.2)`, which equals the cap exactly at the reset. A run that pauses
  whenever it is far ahead therefore never reaches a cap that would switch it off before about the reset; the only
  exception is one turn's overshoot.
- **Lead**, meaning how far usage runs ahead of the clock, in seconds: `lead = U·L / B10 − el`. Spending at an even
  rate reaches `B` at the reset.
- Levels, with `A = L/10` and `FA = L/5`:
  - **on pace**: `lead ≤ A`.
  - **ahead**: `A < lead ≤ FA`. For the 5-hour window that is 30–60 min ahead. For the week it is 16.8–33.6 h ahead,
    which at cap 70 (B ≈ 58.3) is 5.8–11.7 points over the line.
  - **far ahead**: `lead > FA`.
- **Floor** (noise at the start of a window): no judgement while `el < 900` s on the 5-hour window or `el < 28800` s
  on the week.
- **Relaxation near a reset** (pacing is off for that window):
  - 5-hour: the last 1800 s, but only when crossing the cap does not end the run (`five_hour_action=pause` or
    `lim5 = 0`). Under `off`, spending the rest would end the run, so there is no free last half hour; the 5/6
    budget already leaves the end of the window as slack.
  - Week: exactly when the weekly threshold does not apply, which is a free day (`weekly_free_days`, local weekday
    via `printf '%(%u)T'`, or `date +%u` on bash < 4.2) or the last 86400 s. Neither holds when an explicit `week<=N`
    schedule rule is in force (as with the threshold).
- **Resume time** (far ahead only): `res = now + lead − A`, which is back on pace assuming no further spending. It is
  capped at, in order:
  - `R` minus the relax span, if any;
  - the flag's `until=` deadline;
  - `now + 18000` (the same bound as `.paused`; a long weekly pause is taken in chunks of at most 5 h, and each wake-up
    re-evaluates).

  If the capped `res − now < 600`, the level drops to *ahead* (a pause shorter than 10 min is not worth a turn).
- Combination: the worse level of the two windows wins. When both windows are far ahead, the later `res` is used.

Worked example: `five_hour_action=off` and `lim5 = 70` give `B = 58.3`. After 1 h, 30% is used, so
`lead = 300·18000/583 − 3600 = 5662` s, which is 94 min and therefore far ahead. The run pauses for `5662 − 1800`
s, about 64 min. At the resume time it is 30 min ahead, the edge of on pace.

### When pacing does not run (checked in this order, all builtins)
1. Task mode (`mode=task`): the task branch exits before this code.
2. `pace=off`.
3. No usage file, or stale data (the hook's existing test: `updated` missing, older than 900 s, or more than 300 s in
   the future). Pacing then adds no note of its own; the existing `limnote` already says the data is old.
4. A matching schedule rule with `nopace` (new word), `burn` or `only`. Both windows are off for as long as the rule
   matches.
5. Per window. Week: `daily_budget > 0` (the user's own pacing of the week), an active `weekstop=` or
   `autopilot-week-stop` (`wson`), the `unlocked` file, free day or last 24 h, or the user's override. 5-hour: its
   relax span, or the user's override (a week override lifts both windows, because what is left of the week is lost
   at its reset).

Precedence is unchanged above pacing. Stop requests, convergence, the user's bare-"stop" pause, the deadline, every
threshold (5-hour OFF or pause, weekly OFF, weekstop OFF, daily budget OFF) and the `.paused` hold run first and win.
Pacing never switches autopilot off and never raises or lowers a threshold. A `schedule=` cap (`five<=90`) changes
`C` and therefore the pace line.

### What the hook does at each level
Pacing goes after the `.paused` hold and before the spinning check.

- **On pace**: nothing.
- **Ahead**: `pacenote` is appended to the normal continue reason and to the "without progress" nudge, not to any OFF
  reason. It has no fork; times are relative ("in about 40 min"):
  > Pacing: the 5-hour window is ahead of pace (30% used at 20% of its time; pacing budget 58%; back on pace in about
  > 40 min if spending stops). Economise until then: at most one helper agent at a time, only for work that cannot
  > wait, on the cheapest model that will certainly cope (haiku for mechanical work, never opus); targeted tests, not
  > the full suite; read only what you need (grep, line ranges, no whole-file dumps, no re-reading what you know); no
  > optional reviews, research or refactors; fewer, larger steps. This is not a reason to stop.

  As built (slice 2): a time back to pace over 90 min is given in hours ("in about 7 h", as the week needs); when
  both windows are ahead, both are named in the one note ("…; the week is ahead of pace (…)"); a window that is far
  ahead but cannot pause (no marker could be written, or slice 2 alone) says "far ahead of pace". Percentages are
  whole points, rounded down.
- **Far ahead**: the hook writes `.pace` atomically (`wstate`, never through a link) and blocks once. It calls `flight
  pause pace` and removes `.stamp` and `.idle`, as the threshold pause does. The block reason:
  > PACING: the 5-hour window is far ahead of pace (30% used at 20% of its time; pacing budget 58%), so autopilot
  > PAUSES until HH:MM, when it is back on pace; autopilot stays ON. Start nothing new: bring the current change to a
  > working state or revert it and note in <log> where you stopped. Then schedule ONE one-shot wake-up at HH:MM+1 (the
  > CronCreate tool, non-recurring, prompt 'continue autopilot: back on pace'); if no such tool exists, tell the user
  > you continue after HH:MM as soon as they send any message. Tell the user briefly about the pause and that saying
  > 'use it all' (or «выжми») lifts pacing for this window, then end your turn.

  As built (slice 3): when a cap shortened the pause (the reset or its relax span, the deadline, or the 5-hour chunk),
  the reason says "when pacing is checked again" instead of "when it is back on pace", which would be untrue then.
  Both windows far ahead read "the 5-hour window (…) and the week (…) are far ahead of pace". Until slice 4 lands,
  the last sentence names the exit that exists, "putting pace=off in <autopilot.conf> switches pacing off" (one
  variable, `paceexit`, that slice 4 replaces with the word): telling the user about a word the plugin does not yet
  recognise would be false. The repeat for `told=0` (below) starts "Repeated because Claude Code may have dropped
  this message at the previous stop; …" and gives the resume and wake-up times without the figures.

  If `.pace` cannot be written (a directory, or a read-only folder), the hook **fails open to the ahead note** with
  "(the pacing pause could not be recorded)". It does not switch off, and it does not re-announce at every stop, which
  would spin.

  Amended (review, 14.12): a headless session (`claude -p`, the Agent SDK; the same `headless` test as the
  background-agent wait) never pauses. There the stop after the block is let through, the process exits and the
  CronCreate wake-up dies with it, so the run silently ended. Far ahead it gets the ahead note with "(no pause under
  claude -p or the Agent SDK: …)" instead, no `.pace` is written, and an existing `.pace` is removed, not honoured.
- **While paused**: `.pace` = `<resume> <cause five|week|both> <five_reset> <week_reset> <told 0|1>`. The marker is
  valid while all of these hold:
  - it is a regular file;
  - `now < resume ≤ now + 18000`;
  - pacing still applies to its cause (on, not overridden, no `nopace` rule);
  - with fresh data, the cause window's reset is within 1800 s (5-hour) or 3600 s (week) of the recorded one, so a new
    window ends the pause. With stale or missing data the pause keeps holding, like `.paused`.

  An invalid marker is removed and the stop is evaluated normally. A valid one is handled as follows:
  - `stop_hook_active=1` and `told=0`: the hook rewrites `told=1` (the announcement arrived) and exits 0 silently.
  - `active=0` and `told=0`: Claude Code may have dropped the announcement, so the hook repeats it **once**, sets
    `told=1` and blocks.
  - A phone message is waiting (`$phone` is set): the hook blocks with the message plus "(autopilot is paused for
    pacing until HH:MM: answer the message, then end your turn; the pause continues)". A pause never loses a phone
    message: it stays in the inbox and is delivered at the next stop. It is not delivered promptly: phone messages (and
    the phone's stop request) reach the session only through the Stop hook, and during a pause the session is idle
    until the one-shot wake-up, so a phone message can wait up to 5 hours (the wake-up is at the resume time). The
    phone app says so while the pause lasts. A message typed in the terminal starts its own turn and is answered
    normally. A fix would be a shorter polling wake-up (for example every 15-30 minutes: `CronCreate` with a recurring
    schedule, whose prompt only ends the turn when the inbox is empty) in `paceblock` of `autopilot-stop.sh`; it costs
    a model turn per poll, so it is not done.
  - Otherwise: `rm -f .stamp .idle` and exit 0 silently. No spin is counted.

  As built (slice 3): "pacing still applies to its cause" also counts the weekly exclusions (daily_budget, a weekly
  stop, the unlock, a free day), and a `both` marker holds only while both windows are still paced (otherwise it is
  removed and the stop re-judged, which pauses again if one window is still far ahead). The phone pass-through leaves
  `told` as it is. The marker's temporary file (`wstate`) is `..pace.XXXXXX`, which the start script's step 1 list
  knows too.
- **Cleanup**: `.pace` joins every list that names `.paused`:
  - `off()`, `claim()` and the cleanup without a flag in `autopilot-stop.sh`;
  - the known service files in `autopilot-start.sh` (step 1 list) and its liveness check (a pace-paused run is alive);
  - the doctor's orphan check;
  - `references/uninstall.md`.

  A new run starts with no marker. As built: `references/uninstall.md` names no file inside `.claude/autopilot/` (it
  removes the folder), so `.pace` needs no line there; slice 4 adds `autopilot-pace-override/`. The documented lists
  that do name `.paused` got `.pace` too (`start-manual.md`, `docs/design/start-script.md`, `SECURITY.md`, the state
  table in `docs/architecture.md`). In slices 1-3 only the Stop hook carries `pacewin`; the start script and the
  doctor read just the marker's resume epoch for liveness (their `pacewin` copies come with slice 5).

### The user's word (one window, captured by the prompt hook, never by the model)
`autopilot-start-intent.sh` already runs on every prompt. One new branch is added, reached only when all of these hold:
- the prompt is the user's own (`notuser` is not set, so no `source`, notification or agent message);
- a run is on in this project and this session owns it (`ownrun`);
- the **whole** message is a recognised phrase and not a question.

Phrases, case-insensitive for ASCII; Cyrillic is listed in lower case, capitalised and all caps, as in `offru`:
- English core: `use it all`, `use it up`, `use (up) the rest`, `spend it all`, `burn it (all)`, `go all out`,
  `full speed`, `no pacing`, `stop pacing`, `don't pace`, `pace off`.
- Russian core: `выжми`, `выжимай`, `выжми всё/все`, `используй всё/все`, `трать всё/все`, `жги`, `не экономь`,
  `без экономии`.
- Optional window word: `5-hour|five-hour|5h` and `пятичасов…`, or `weekly|week` and `недельн…|недел…`.
- Optional time clause before or after the core, separated by `, — – : ;`: `N min|minutes|h|hours (left|to (the)
  reset)`, `до сброса N минут|мин|час…`, `N минут до сброса`, `осталось N минут`.

Choosing the window:
1. A window word decides.
2. Otherwise, with a time clause of N minutes: the week if `week_reset` is within `max(10 min, N/2)` of `now + N`, else
   the 5-hour window.
3. Otherwise the 5-hour window, the smaller exposure.

The reset epoch is read from `autopilot-usage` (a builtin read, only on a match). The reset is trusted when it is still
ahead, even if `updated` is stale, because the reset of a window does not move. If the chosen window's reset is
unknown, nothing is written: there is no pacing without data anyway, and the model is told so in one line.

The record is `<config>/autopilot-pace-override/<session id>` with the lines `window=five|week`, `until=<that window's
reset epoch>` and `at=<now>`. It is written through a temporary file and `mv`, never through a link, and never into a
linked folder.

The prompt hook adds one context line: "[autopilot] The user lifted pacing for the current 5-hour window until HH:MM
(recognised by the plugin): use the rest of it — no economy, lanes up to the lanes limit; the limit thresholds still
apply." Under `five_hour_action=off` it adds: "the 5-hour threshold N% still switches autopilot OFF".

The Stop hook honours the record only when all of these hold:
- it is a regular file for this session id;
- at most 4 lines of up to 64 characters are read;
- `at ≤ now + 60` and `now < until`;
- `until ≤ at + 18600` for the 5-hour window, or `until ≤ at + 608400` for the week;
- `until` is within 1800 s (5-hour) or 3600 s (week) of the current window's reset.

Otherwise the hook deletes the record. A valid override also invalidates a `.pace` marker whose cause it covers. The
override ends with its window by construction.

Safety:
- The record is outside the project, so a cloned repository cannot plant it. It is keyed by session, so another
  session cannot use it. Only the owner's own prompt writes it.
- The flag guard adds `autopilot-pace-override` to its deny case for user records, next to `autopilot-stopreq` and
  `autopilot-task-tokens` (any Bash/PowerShell command text that names it).
- Residual risk: the Write and Edit tools are not guarded. This is the same accepted tripwire stance as for
  `autopilot-stopreq`. A forged override only removes the spreading of usage within the thresholds, which still
  apply. Slice 6 below closes the gap for all user records.

As built (slice 4):
- Phrases also take `do not pace`, `five hour`, `remaining` and `until|till|before the reset`, and «N минут осталось».
  A glued `5h` alone is the window word; `5h left` or `5 h` is a time clause. The message must be read whole and be at
  most 120 bytes; a notification anywhere in the input (`notstart`) excludes it too. A matching message also lifts a
  bare-"stop" pause and drops a pending start record, like any other prompt.
- The context line under `five_hour_action=off` does not give N%: the prompt hook does not compute the effective cap
  (schedule rules, the family profile). It reads only `five_hour_action` from `autopilot.conf` and leaves the OFF
  sentence out when that says `pause`.
- The Stop hook compares `until` with the current reset only when the usage file gives one. Without limit data, the
  record's own bounds apply (`now < until ≤ at + span`). A record inside a linked folder is neither read nor removed.
- `paceexit` is set per pause cause: a 5-hour pause names 'use it all' (or «выжми»), while a weekly or both-window
  pause names 'use it all this week' (or «выжми неделю»), because a bare word lifts only the 5-hour window. Each
  version still adds "and pace=off in <autopilot.conf> switches it off". A standalone install has no prompt hook next to
  the Stop hook, so it names only pace=off.

### Configuration and doctor
- `pace=on` (default) or `pace=off`. `0` also counts as off; any other value counts as on and the doctor warns.
- `pace` is added to the `known=` list in **all eight** `confcat` copies (the identity test enforces this) and to the
  doctor's unknown-key hint.
- There are no tuning keys for the margins: the constants are derived from the window (10%, 20%, the floor, the relax
  span), and tunables would be speculative.
- New `schedule=` word `nopace`, in both `# >>> schedule` copies. `burn` and `only` imply it. `--show` prints
  `pace=off` when the active rule lifts pacing.
- Doctor, one line each, through the same `pacewin` copy:
  - `pacing: on — 5-hour 30% at 20% of the window (budget 58%): far ahead; week 22% at 40% (budget 58%): on pace`
  - or `pacing: off (pace=off)`
  - or `pacing waits for fresh limit data`
  - `paused for pacing until HH:MM (resumes by itself)`, which also counts the run as alive, not orphaned
  - `pacing lifted by your word for the 5-hour window until HH:MM`
  - for a bad value: `warn: pace=maybe is neither on nor off, so on is used`
- Optional: the start script prints `pace: ahead (5-hour)` so the first step already economises. It uses the same
  `pacewin` copy.

As built (slice 5):
- The doctor carries the only other `pacewin` copy, and a test keeps it identical to the Stop hook's. It reads the
  effective caps through `autopilot-schedule.sh --show`, together with `pace`, `five_hour_action`, `daily_budget` and
  `weekly_free_days` from the effective conf. For the week it names `daily_budget`, the unlock and a free day; it does
  not model a weekly stop or the deadline, so its line is a close reading, not the hook's verdict. The lifted-window line
  reads the record of the flag's owner session.
- The start script does not run `pacewin`. Its one tell line says that pacing is on, with the word that lifts it and
  `pace=off`. It is shown only with limit data and when no `nopace`, `burn` or `only` rule matches.
- SKILL.md section 2 has no room under its size test (9 bytes left), so the pacing rules for the model live in
  `references/limits.md`, which section 2 already says to read on every limit or pause message.

### Tests (tests/run.sh, fake clock `AUTOPILOT_TEST_NOW`)
1. Default on, fresh data, on pace: the reason has no "Pacing".
2. 5-hour window ahead: the note and its economy instructions are present, and the run is not paused.
3. 5-hour far ahead: the block says PAUSED with the exact HH:MM computed from the formula. `.pace` holds the expected
   epoch, the flag is kept, and the flight line is `pause/pace`.
4. While paused, `stop_hook_active=true`: silent, `told=1`, `.idle` not incremented.
5. While paused, fresh turn, `told=0`: announced again exactly once, then silent.
6. While paused with a phone `.msg`: the block carries the message and the marker is kept.
7. `pace=off` (and `pace=0`): no note and no pause at far-ahead figures.
8. Stale (`updated` 20 min old), future-stamped and missing usage: no pacing; a valid marker still holds.
9. Floor: 10 min into the window with 15% used: no judgement.
10. Relaxation: reset in 20 min with far-ahead figures. Under `five_hour_action=pause` there is no pause; under `off`
    the run pauses, capped at the reset.
11. Week far ahead: the resume time is capped at now+5 h. On a fake free day and in the last 24 h there is no weekly
    pacing; an explicit `week<=N` rule paces it anyway.
12. Exclusions: `daily_budget`, `weekstop=` in the flag, `unlocked`, and `burn`/`only`/`nopace` rules turn off the
    weekly pacing (both windows for the schedule words). A bad `nopace` usage (twice in a line) fails closed like
    any schedule error.
13. Override: "use it all" from the owner writes the record with `five_reset`. At far-ahead figures nothing pauses,
    and an existing `.pace` is removed. «до сброса 20 минут — выжми» with the week reset 25 min away selects
    `window=week`.
14. Override failure paths, each with nothing honoured or written:
    - a record for another session;
    - a rolled window (`until` ≠ the current reset);
    - `at` in the future;
    - a linked record;
    - a `source`/`<task-notification>` prompt;
    - "use it all?";
    - no run on, or another session's run;
    - no limit data.
15. Precedence: weekly ≥ threshold switches OFF despite a valid `.pace`; a `.paused` hold beats pacing; a deadline
    inside the pause caps the resume time, and a deadline that passes while paused switches OFF.
16. Fail open: `.pace` is a directory, so the note is shown with "could not be recorded", and there is no OFF and no
    loop. A linked `.pace` and one with `resume > now+18000` are ignored and removed.
17. Flag guard denies `echo x > ~/.claude/autopilot-pace-override/s1`. Task mode is never paced.
18. Doctor: `pace=bogus` warns, `pace=off` is ok, and a pace-paused run is alive. The `pacewin` copies are identical,
    and so are the `confcat` and `schedule` copies.
19. Cost: with a PATH shim that counts `date`/`mktemp`/`mv`, the ahead path forks nothing.

As built (slices 1-3): the cost test runs on bash 5 only (bash 4 forks `date` for the clock, bash < 4.2 for the
weekday). The free-day check reads the weekday from the hook's own clock (`printf '%(%u)T' "$now"`), while the
weekly threshold still asks `date +%u`, which the older tests fake with a PATH shim; tests about thresholds whose
figures are far ahead of pace (the 5-hour/weekly limit cases, the schedule and personal-policy fixtures, the
threshold pause) therefore set `pace=off`, and pacing is tested on its own with a fake-clock weekday.

### Docs to update
- `docs/guide.md` and `docs/guide.ru.md`: a "Pacing" row in Subscription limits, `pace=on` in Configuration, `nopace`
  in the schedule grammar table, and the precedence in Personal limit policy.
- `skills/autopilot/references/limits.md`: a pacing section, the user's words, and the instruction not to write or
  raise the override yourself.
- `references/parallel.md`: lanes = 1 while the hook says ahead, 0 while paused; the override restores the configured
  lanes, and the window rule still applies.
- `SKILL.md` section 2: one line, "a Pacing note: economise as it says; PAUSED for pacing: as the threshold pause".
- `docs/vobank.conf.example`, `SECURITY.md` (the new user record and its guard), `references/uninstall.md` (remove
  `autopilot-pace-override/`), `docs/how-it-works(.ru).md`, `docs/architecture.md` (ADR list, flow diagram: the
  prompt hook writes the override), and `CHANGELOG`.

## Consequences
- Runs last longer, and the default `five_hour_action=off` switches off much less often. The price is idle time that
  is visible in the doctor and in the reason, together with the word that lifts it.
- A pace pause needs a wake-up. Without CronCreate the run waits for the user's next message, as the threshold pause
  already does.
- A weekly far-ahead pause can last more than a day, taken in chunks of 5 h or less. This is intended (issue #16).
  `pace=off` and "use it all" are the exits.
- About 60 lines of arithmetic are added to the Stop hook, plus one `[ -f ]` per stop for the override and one for the
  marker. Three more copy-identity checks are needed (`pacewin` in stop/doctor/start, `confcat` ×8, schedule ×2).
- Build order (each slice is a separate PR and lands after the concurrent `autopilot-stop.sh` work is merged):
  1. `pacewin`, the formula tests, and the `pace` key.
  2. The ahead note and all exclusions.
  3. The far-ahead pause, `told`, phone pass-through, cleanups and liveness.
  4. The override (prompt hook, guard, honouring).
  5. Doctor, start line and docs.
  6. Optional: guard Write/Edit for `autopilot-stopreq`, `autopilot-task-tokens` and `autopilot-pace-override`, and a
     `⏸ pace` marker in the status line.
