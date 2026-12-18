---
name: status
description: Show autopilot progress - readiness by bar criteria, hours left as a range, main remaining blocks, what waits for the user, and subscription limits. Does not stop autopilot.
disable-model-invocation: true
---

# Autopilot status

Answer in the user's language, briefly and honestly. This command never stops autopilot.

`<config>` below is your Claude Code config directory: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` in the shell
(`$CLAUDE_CONFIG_DIR` when it is set, otherwise `~/.claude`). Use that expression in commands, never a
literal `~/.claude`.

**A task?** First look at the flag with the **Grep tool** (not the shell: during a task the task gate turns the
shell off): pattern `^(session|mode)=`, path `<project root>/.claude/autopilot/on`, output mode content. If it shows
`mode=task`, this is a task (`/autopilot:task`), not a project run: skip steps 1–4 and report the task from its files,
read with the **Read tool** (they are in the project folder, which a task may read; change none of them):
`.claude/autopilot/task.md` (goal, `status=`, the Checklist with its open `- [ ]` and resolved items, Findings),
`.claude/autopilot/task-state` (hook-owned: `started=` epoch, `waited=` seconds not counted, `wait_at=` when the
current wait began, `ended=` the reason once the task is over), `.claude/autopilot/task-count` (actions counted by the
gate) and `.claude/autopilot/task-snap` (the budget fixed at the start: `time=` seconds, `steps=`, `limit=` percent of
the 5-hour window, `strict=`). Report: whose task (this session's or another's), the state (running, waiting for the
user and since when, ended and why), the checklist progress, actions used of `steps=`, and — in the task's own session
— the time and limit share the Stop hook's last "TASK MODE" message stated. Then, in the task's own session, go on
with the task (or keep waiting, if it waits for the user); in any other session end your turn.

**Whose run is it?** Read only the flag's `session=` and `until=` lines
(`grep -E '^(session|until)=' .claude/autopilot/on` — never print the whole flag: its nonce is private to
the session that started the run). The run is **this session's own** when `.claude/autopilot/on` exists
and its `session=` equals this session's id (`$CLAUDE_CODE_SESSION_ID` in the Bash tool,
`${CLAUDE_SESSION_ID}` where substituted). Everything below is read-only, except step 4, which only this
session's own run does.

**Another session's run: is that session still there?** When the flag exists and is not this session's own, run the
watchdog (read-only; it never resumes, stops or deletes anything):
`bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-watchdog.sh" '<project root>'`. Its first line says `state=alive`,
`silent` (quiet, but in a wait the run recorded: the 5-hour-limit pause or a task waiting for its user) or `dead` (its
session wrote nothing for longer than `stale_minutes`: crashed, closed, the computer restarted). Report its second line
first, in the user's language; for `silent` and `dead` give its `continue:` and `end:` lines as they are (`claude
--resume <id>` in the project folder continues the run in its own session; `/autopilot:stop` ends it cleanly). Never
delete the flag or take the run over yourself.

1. Read `.autopilot/log.md` (an earlier run's: `.claude/autopilot/log.md`) and `archive.md` next to it for pace data. If there is no log, say that
   autopilot has not run in this project and how to start it ("enable autopilot" or `/autopilot:autopilot`).
   If `.claude`, `.claude/autopilot` or the log is a symbolic link, or git tracks a file in
   `.claude/autopilot` (`git ls-files .claude/autopilot`), the state came with the repository: say so and
   do not read or report it.
2. Read limits and settings:
   `cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; cat "$cfg/autopilot-usage" "$cfg/autopilot.conf" 2>/dev/null; date +%s`.
   A window whose reset time has passed does not count. `updated=` is when the numbers were last seen:
   if it is more than 15 minutes ago, say the figures may be out of date. Human time:
   `date -d @N '+%d.%m %H:%M'` (macOS: `date -r N '+%d.%m %H:%M'`).
3. Report:
   - **State:** on / off; whose run (this session or another one); deadline if the flag has `until=`;
     with isolation the worktree path and branch from the record's `worktree=` and `branch=` lines, and
     whether that folder still exists. Which run is which: the run's identity `.claude/autopilot/run`
     (`grep -E '^(tag|mode)=' .claude/autopilot/run`), fixed when the run started; a run file whose
     `flag=` line is not the last 6 characters of the live flag's `nonce=` belongs to an earlier run: treat it as no run file. Compare without printing the nonce: `cd '<project root>' && b=$(printf '\357\273\277'); n=$(sed -n -e "1s/^$b//" -e 's/^nonce=//p' .claude/autopilot/on | tr -d '\r' | tail -n 1); case "$n" in *[!A-Za-z0-9_-]*) n="" ;; esac; if [ "${#n}" -lt 8 ] || [ "$n" = k3v9q2xw7m4p ]; then echo no-stamp; elif [ "${n: -6}" = "$(sed -n -e "1s/^$b//" -e 's/^flag=//p' .claude/autopilot/run | tr -d '\r' | head -n 1)" ]; then echo stamp-matches; else echo stamp-differs; fi` (the flag's last `nonce=` line counts, as in the hook; a byte order mark is stripped only at the start of the first line). `stamp-matches`: the run file is this flag's run, use it. `stamp-differs`: an earlier run's file, treat it as no run file. `no-stamp`: the flag has no usable nonce (a legacy flag, one under 8 characters, with other characters than letters, digits, `_` and `-`, or with the skill's example value), so the run file is not checked, as in the hook: use it as it is, and say the run is unchecked (legacy) (no flag at all: a stamped run file counts only with a `stopped=` line equal to its `flag=`). `mode=worktree`: the
     run's record is `.claude/autopilot/worktree` when its `base=` equals that `tag=` (a record without a
     `base=` line counts through its `branch=autopilot/<ts>`: its base is `autopilot-start-<ts>`; else say the record
     is missing or another run's — the run's branch is `autopilot/<ts>` for `autopilot-start-<ts>`);
     if `autopilot.conf` no longer says `isolation=worktree`, say that the setting applies from the next
     run and this run stays in its worktree. `mode=branch`: any record is a leftover of an earlier run —
     ignore it. No run file (an older run): isolation only when `autopilot.conf`, read above, says
     `isolation=worktree` (the first `isolation=` line counts) and a regular file
     `.claude/autopilot/worktree` exists.
   - **Readiness:** NN% = bar criteria met / total (count the ticked boxes — never estimate by eye).
     Then how many of them are proven: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-verify-bar.sh" --status "<project root>"`
     prints "verified X/Y · claimed Z/Y" from the last check run and the gap (claimed but failing or
     unchecked); it runs nothing. Name the gap in one line.
   - **Left:** hours as a range, from plan estimates corrected by real pace (estimate vs. actual in
     "Done" and the archive).
   - **Main remaining blocks:** 3–5 items from the plan.
   - **Waiting for you:** the log's "Waiting for you" section, if any.
   - **Limits:** 5-hour and weekly usage and reset times; whether they will last for the remaining work.
   - If the estimate grew since the last update — why.
4. Only if the run is this session's own: update the "Estimate to finished product" section in the log
   with the new numbers and time, then continue working. Otherwise (another session's run, or no run)
   change no file — two sessions editing the same log would collide — and end your turn after answering.
