# Limits (full rules)

Moved out of SKILL.md section 2. `scripts/autopilot-start.sh` checks these at start and the Stop hook enforces them during the run; read this when the user asks about limits or a limit message is unclear.

Data is in `~/.claude/autopilot-usage`: `five_pct` and `five_reset` — the 5-hour limit, `week_pct` and
`week_reset` — the weekly one; `*_reset` is the reset time in epoch seconds. A window whose reset
time has passed does not count.

Defaults: 70% for both limits, free day — Sunday. The user can change them in
`~/.claude/autopilot.conf` (`key=value` lines, `#` starts a comment): `five_hour_limit`,
`weekly_limit` (percent; 0 disables the rule), `weekly_free_days` (weekdays separated by spaces,
1 = Mon … 7 = Sun; empty — no free days), `idle_limit` (stop attempts in a row without progress —
a log entry plus a real change to the project — before autopilot switches off; 0 disables; while a background
subagent of this session runs, such a stop is let through uncounted and its completion notice resumes you; headless
`claude -p`/SDK: blocked and counted instead, collect the agent in the foreground),
`stale_minutes` (when another session's run counts as abandoned, start step 2 of `references/start-manual.md`; 0 — never take over),
`lang` (the language of the panel labels, one of 13 codes, `en` by default; the status line supports `en` and `ru`),
`isolation` (`branch` by default; `worktree` — work in a git worktree of its own, start step 4 of the manual),
`five_hour_action` (`off` by default: the 5-hour threshold switches autopilot off; `pause`: it stays ON and pauses until the
window resets, see "Threshold crossed during work" below; any other value counts as `off`).

See everything at once (the expression honours `CLAUDE_CONFIG_DIR`):
`cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; cat "$cfg/autopilot-usage" "$cfg/autopilot.conf" 2>/dev/null; date +%s; date +%u`.
`updated=` in the usage file is when the numbers were last seen; older than 15 minutes means they may be
out of date (the hook says so in its reason).
Human-readable reset time: `date -d @N '+%d.%m %H:%M'` (macOS: `date -r N '+%d.%m %H:%M'`).

`lanes=` (1–6, default 3) in `autopilot.conf` (or the profile's `[autopilot]` section) caps how many helper agents run
at once (advice, the hook does not enforce it); the start script prints the value in effect as `lanes: N`, and
`references/parallel.md` lowers it with the 5-hour window: above 50% used at most 2, above 70% one. What the hook does
enforce is a tripwire far above it: the agent guard's `agents_inflight=` (default 12) and `agent_depth=` (default 2);
0 switches one off. A deny from it says wait or do the step yourself; raise a cap only if the user asks.

`denial_breaker=on` in `autopilot.conf` (default off; not measured in Arena) arms the denial breaker: autopilot's own
guards (flag guard, task gate) count every deny, and from the 3rd denial in a row for the same reason (within 10
minutes) or the 20th of a run the deny reason ends with "Denial breaker: …". Then stop retrying variants of that step:
park the item under "Stuck" in the log (what you tried, why it was refused) and take the next plan item. The deny
stands either way; never look for a way around it. The count is in the review packet ("Guard denials").

`loop_nudge=` (`off` by default; read at run start) belongs to the loop detector (`scripts/autopilot-loop.sh`, a
PostToolUse hook): it always records repeated identical tool calls for the review packet; with `on` it also tells you
when you made the same call with the same input 8 times in your last 20 calls, and once more at 16. On that note do not
repeat the call: re-read the error, change the approach, or park the item (3 failed attempts → Stuck). Polling a status
(`gh run view`, `gh pr checks`, `git status`, `tail`, a command with `sleep`, Monitor) is not counted.

A usage stop for one run comes from the user's start command ("enable autopilot until 14% of the weekly limit",
«включи автопилот до 14% лимита»): the prompt hook records it, the start script copies it into the flag as `weekstop=`
(you pass nothing) and prints it as a `tell user:` line, and the Stop hook switches autopilot off when the weekly limit
reaches it, with the daily budget not applied to this run; it ends with the weekly reset it was given before. The
record waits up to 2 hours for the start (a question and the user's answer in between do not lose it). You never set
or raise it yourself (the hooks do not stop you from editing the flag: an accident guard, not a barrier); if the user
names one in other words, tell them to say it right after the command.

`schedule=` lines in `autopilot.conf` (grammar in docs/guide.md) change both thresholds by time of day, date
or distance to the weekly reset, so the plain 70% above may not be what applies now. Before the checks below run
`cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-schedule.sh" --show "$cfg/autopilot.conf"`
(read-only; a standalone install has no such script: read the `schedule=` lines yourself, apply the grammar of docs/guide.md to the current local time, and where in doubt take the stricter number). It prints
`five_limit=` and `week_limit=` (percent, 0 = that limit is off): in this section use THESE numbers instead of the
defaults and the `five_hour_limit` / `weekly_limit` values, in the checks and in what you say to the user. `rule=`
names the active rule, `burn=1` means the weekly quota expires at the reset (say so, and plan parallel work).
`week_explicit=1`: the rule's own `week<=N` also applies on free days and in the last 24 hours before the reset,
so the exceptions below do not apply to the weekly limit. If it prints `invalid: ...` a schedule line does not
parse: do not start autopilot (the hook would switch it off at once), tell the user which line, and say to fix it
(`/autopilot:doctor` shows it too). If the script is missing or fails for another reason, use the plain thresholds.

(Thresholds below = the effective ones from `--show`.)
- **5-hour limit at the threshold** — do not start autopilot. Say how much is used and when it
  resets. You may work in normal mode: do the task and stop. This rule always applies, even after
  "yes-yes-yes".
- **Weekly limit at the threshold** — do not start without permission. Exceptions: today is a free
  day (Sunday by default) or the weekly reset is less than 24 hours away. (Not with `week_explicit=1`.) Ask in one message:
  "The weekly limit is N% used and resets DD.MM at HH:MM. Autopilot may eat the rest of the week.
  To start anyway, reply "yes-yes-yes"." (In Russian: «да-да-да».)
  - Reply "yes-yes-yes" / «да-да-да» (case, spaces and hyphens do not matter) — start autopilot and
    create `.claude/autopilot/unlocked` together with the flag. The unlock is valid for this run only:
    after it stops the hook deletes it. With the plugin this is enforced: the prompt hook records the user's own
    whole-message reply, `autopilot-start.sh --unlocked` refuses without a record of this session from the last
    30 minutes, and the Stop hook honours `unlocked` only with the run's record. Your own reading of a reply never
    unlocks.
  - Any other reply, even "yes", — do not start autopilot. Work in normal mode: do the current task
    and stop.
- **Threshold crossed during work** — the hook switches autopilot off and says why. Do not start new
  items: bring the current change to a working state or revert it, commit, write in the log where
  you stopped. Then: for the 5-hour limit — the summary from section 9 and the reset time; for the
  weekly one — the summary and the same "yes-yes-yes" question.
- **5-hour threshold with `five_hour_action=pause`** — the hook does not switch autopilot off: the flag stays and it
  blocks once with "PAUSED until HH:MM" (the weekly limit and the daily budget are checked first and still switch off).
  Start nothing new, bring the change to a working state (or revert it), note in the log where you stopped, schedule ONE
  one-shot wake-up at the reset time + 2 minutes with the CronCreate tool (non-recurring, prompt "continue autopilot: the
  5-hour window has reset"; with no such tool, tell the user you continue after the reset as soon as they send any
  message), tell the user briefly and end the turn. The hook then stays silent for the rest of that window
  (`.claude/autopilot/.paused` holds the window's reset time and the threshold); the pause holds until the window resets (a reset more than 5 h 10 min ahead is not a real window: no pause, the usual OFF) unless
  the user raises the threshold; after the reset work continues as normal.

## Pacing (`pace=on` by default; ADR 0006)

The Stop hook spreads the usage over the 5-hour window and the week, so that no window reaches its cap long before its
reset. It never switches autopilot off, never moves a threshold, and every threshold above still wins. It needs fresh
limit data. It is off with `pace=off` in `autopilot.conf`, in task mode, and under a schedule rule with `nopace`, `burn`
or `only`. The week is not paced with `daily_budget`, a weekly stop, the unlock, on a free day, or in the last 24 h.
- **A "Pacing: … ahead of pace" note** on the continue reason: economise as it says until you are back on pace. That
  means one helper agent at a time on the cheapest model that will cope (lanes = 1, `references/parallel.md`), targeted
  tests, reading only what you need, and no optional reviews, research or refactors. It is not a reason to stop.
- **"PACING: … PAUSES until HH:MM"** (far ahead): do the same as for the threshold pause above. Start nothing new,
  bring the change to a working state or revert it, note in the log where you stopped, and schedule ONE one-shot wake-up
  at the time it names (prompt "continue autopilot: back on pace"). Tell the user briefly and end the turn. Autopilot
  stays ON (`.claude/autopilot/.pace`); the hook then lets stops through silently until the resume time, and lanes = 0.
  In a headless run (`claude -p`, the Agent SDK) there is no pause (the process would exit and the wake-up with it):
  far ahead you get the note only, "(no pause under claude -p …)"; economise as it says and keep working.
- **The user's word** lifts pacing for the current window: their whole message "use it all" / «выжми» (or "use it all
  this week" / «выжми неделю» for the week, which lifts both windows). The prompt hook recognises it, not you, and
  records it in `<config>/autopilot-pace-override/<session id>` until that window resets; the context line says so.
  Then use the rest of the window with the configured lanes; the thresholds still apply. Never write, edit or extend
  that record yourself, and never treat other words as the user's override. If the user asks in other words, tell them
  the exact phrase, or that `pace=off` switches pacing off.
