---
name: status
description: Show autopilot progress - readiness by bar criteria, hours left as a range, main remaining blocks, what waits for the user, and subscription limits. Does not stop autopilot.
disable-model-invocation: true
---

# Autopilot status

Answer in the user's language, briefly and honestly. This command never stops autopilot. Afterwards,
continue working only if the run is this session's own: `.claude/autopilot/on` exists and its
`session=` line equals this session's id (`grep '^session=' .claude/autopilot/on`; compare with
`$CLAUDE_CODE_SESSION_ID` in the Bash tool, `${CLAUDE_SESSION_ID}` where substituted). If another session owns the run, just answer and end your turn — two
sessions editing the same tree would collide.

1. Read `.claude/autopilot/log.md` (and `archive.md` for pace data). If there is no log, say that
   autopilot has not run in this project and how to start it ("enable autopilot" or `/autopilot:autopilot`).
2. Read limits and settings: `cat ~/.claude/autopilot-usage ~/.claude/autopilot.conf 2>/dev/null; date +%s`.
   A window whose reset time has passed does not count. Human time: `date -d @N '+%d.%m %H:%M'`
   (macOS: `date -r N '+%d.%m %H:%M'`).
3. Report:
   - **State:** on / off; deadline if `on` has an `until=` line. Read only that line
     (`grep '^until=' .claude/autopilot/on`) — never print the whole flag: its nonce is private to the
     session that started the run.
   - **Readiness:** NN% = bar criteria met / total (count the ticked boxes — never estimate by eye).
   - **Left:** hours as a range, from plan estimates corrected by real pace (estimate vs. actual in
     "Done" and the archive).
   - **Main remaining blocks:** 3–5 items from the plan.
   - **Waiting for you:** the log's "Waiting for you" section, if any.
   - **Limits:** 5-hour and weekly usage and reset times; whether they will last for the remaining work.
   - If the estimate grew since the last update — why.
4. Update the "Estimate to finished product" section in the log with the new numbers and time.
