# claude-code-autopilot v2.4.0 — task mode branch of the Stop hook. SOURCED by autopilot-stop.sh (never run alone) when the
# shellcheck shell=bash
# flag says mode=task, after ownership is settled and before the generic stop/deadline/limit rules; it always ends in
# block or exit, so nothing of the project-mode logic applies to a task.
# Needs from the hook: d now flag stopf stopreq ureqf deadline root cfgdir conf cr bom lim5 limw free unl unlk idlemax phone sched
# dbud five_hour_action active, and the functions digits off flight block hm sched_ctx sched_pick sched_eff alonetrack
# daybase dbover fivecap (the personal limit policy of autopilot.conf applies to a task as to a project run).
# Reads (bounded, never through a link): task.md (through autopilot-task-lib.sh),
# task-count, task-actions.log and task-world-open (the gate's), task-pending, task-report.md, <config>/autopilot-usage.
# Writes: task-state (hook-owned: started, five_start, ended, waited, send-backs, ...), the report skeleton at the end;
# through the policy helpers <config>/autopilot-daybase (daily_budget) and autopilot-lastseen/-other (schedule "alone").
# Order: (1) the report phase of a task that already ended; (2) stop / deadline / a schedule= line that does not parse /
# daily_budget / time / actions / task limit share / the 5-hour threshold (five_hour_action=pause: the task ends "paused
# by limits" instead of waiting hours for the reset) / the weekly threshold — the thresholds after the schedule rule and
# the 5-hour cap file — budgets and limits FIRST; (3) status: stopped, done (open items sent back at most
# twice), waiting|blocked|a pending confirmation (the turn may end, flag and gate stay; waiting time is not counted),
# unknown status (continues, capped); (4) no progress (task.md and the action count unchanged for idle_limit stops);
# (5) otherwise block with "continue the task". Ending = state ended=<why>, report skeleton written, Claude told to fill
# it in; the next stop lets Claude finish once the report exists without TODO (two reminders at most), then switches off —
# after one more reminder to call world_stop when the gate allowed a world_start after the last world_stop
# (task-world-open, the gate's marker).
tdir="${BASH_SOURCE[0]%/*}"
. "$tdir/autopilot-task-lib.sh"
tk="$d/task.md"; tks="$d/task-state"; tkc="$d/task-count"; tkp="$d/task-pending"; rep="$d/task-report.md"
tk_read "$tk"; tk_snap "$d" create   # the start helper wrote the snapshot; only a task.md with a goal may create a missing one
s_started=""; s_five=""; s_ended=""; s_ended_at=0; s_waited=0; s_wait_at=0; s_send=0; s_rep=0; s_unk=0; s_prog=""; s_idle=0; s_wrem=0
if [ -f "$tks" ] && [ ! -L "$tks" ]; then
  t_i=0; while [ "$t_i" -lt 30 ] && { IFS= read -r -n 256 t_ln || [ -n "$t_ln" ]; }; do
    t_i=$((t_i + 1)); t_ln="${t_ln%"$cr"}"
    case "$t_ln" in
      started=*) s_started="${t_ln#started=}" ;; five_start=*) s_five="${t_ln#five_start=}" ;; ended=*) s_ended="${t_ln#ended=}" ;;
      ended_at=*) s_ended_at="${t_ln#ended_at=}" ;; waited=*) s_waited="${t_ln#waited=}" ;; wait_at=*) s_wait_at="${t_ln#wait_at=}" ;;
      send_backs=*) s_send="${t_ln#send_backs=}" ;; report_reminders=*) s_rep="${t_ln#report_reminders=}" ;;
      unknown=*) s_unk="${t_ln#unknown=}" ;; prog=*) s_prog="${t_ln#prog=}" ;; idle=*) s_idle="${t_ln#idle=}" ;;
      world_reminded=*) s_wrem="${t_ln#world_reminded=}" ;;
    esac
  done < "$tks"
fi
case "$s_ended" in *[!A-Za-z0-9_-]*) s_ended="" ;; esac
for t_v in s_started s_ended_at s_waited s_wait_at s_send s_rep s_unk s_idle s_wrem; do digits "${!t_v}"; printf -v "$t_v" '%s' "${R:-0}"; done
case "$s_prog" in *[!0-9:]*) s_prog="" ;; esac
tk_save() {
  [ -L "$tks" ] && rm -f "$tks"
  printf 'started=%s\nfive_start=%s\nended=%s\nended_at=%s\nwaited=%s\nwait_at=%s\nsend_backs=%s\nreport_reminders=%s\nunknown=%s\nprog=%s\nidle=%s\nworld_reminded=%s\n' \
    "$s_started" "$s_five" "$s_ended" "$s_ended_at" "$s_waited" "$s_wait_at" "$s_send" "$s_rep" "$s_unk" "$s_prog" "$s_idle" "$s_wrem" > "$tks" 2>/dev/null
}
sq "$tdir/autopilot-task-report.sh"; t_q1="$R"; sq "$root"; t_q2="$R"
t_ref="Task state: $tk. Report: $rep (a skeleton is already there: bash $t_q1 $t_q2 --force rebuilds it)."

# Usage file: the 5-hour and weekly figures (written by the status line; may be missing or old).
t_fp=""; t_fr=0; t_wp=""; t_wr=0; t_u="$cfgdir/autopilot-usage"; t_fpr=""; t_wpr=""; t_hasu=0
if [ -f "$t_u" ] && [ ! -L "$t_u" ]; then
  t_hasu=1
  while IFS= read -r t_ln || [ -n "$t_ln" ]; do
    t_ln="${t_ln%"$cr"}"
    case "$t_ln" in five_pct=*) t_fp="${t_ln#*=}" ;; five_reset=*) t_fr="${t_ln#*=}" ;; week_pct=*) t_wp="${t_ln#*=}" ;; week_reset=*) t_wr="${t_ln#*=}" ;; esac
  done < "$t_u"
  t_fpr="${t_fp//[[:space:]]/}"; t_wpr="${t_wp//[[:space:]]/}"   # as written: tenths of a point matter to the daily budget
  digits "${t_fp%%[.,]*}"; t_fp="$R"; digits "${t_fr%%[.,]*}"; t_fr="${R:-0}"; digits "${t_wp%%[.,]*}"; t_wp="$R"; digits "${t_wr%%[.,]*}"; t_wr="${R:-0}"
fi
# The personal limit policy of autopilot.conf, through the Stop hook's own functions (defined before this file is
# sourced): schedule= rules (sched_ctx, sched_pick, sched_eff: the matching rule replaces the 5-hour and weekly thresholds;
# a line that does not parse ends the task, as it switches a project run off), the one-day 5-hour cap file (fivecap, the
# highest precedence) and daily_budget (daybase, dbover: a hard cap that no rule lifts). Evaluated in (2) below.
SCH_BAD=""; SCH_W=""; SCH_RULE=""
if [ "$t_hasu" = 1 ]; then
  case "$sched" in *alone*) alonetrack "$t_fpr" "$t_fr" ;; esac
  daybase "$t_wpr" "$t_wr"
fi
if [ -n "$sched" ]; then
  sched_ctx "$cfgdir" "$now" "$t_fr"; sched_pick "$now" "$t_wr"
  [ -n "$SCH_BAD" ] || sched_eff
fi
fivecap "$t_fr"
# started, five_start: written by autopilot-task-start.sh when the task starts. Fallback (a flag from an older start): the
# first task stop records them (task.md's started= only if it is a plausible epoch of
# the last 3 hours); malformed values are ignored. five_start: the 5-hour share when the task was first seen.
if [ "$s_started" = 0 ]; then
  s_started="$now"; digits "${t_started%%[.,]*}"
  if [ "${#R}" = 10 ] && [ "$R" -le "$now" ] && [ "$R" -ge $((now - 10800)) ]; then s_started="$R"; fi
  s_five=0; [ -n "$t_fp" ] && [ "$t_fr" -gt "$now" ] && s_five="$t_fp"
  tk_save
fi
digits "$s_five"; s_five="${R:-0}"
t_cnt=0
if [ -f "$tkc" ] && [ ! -L "$tkc" ]; then IFS= read -r -n 16 t_cnt < "$tkc"; digits "$t_cnt"; t_cnt="${R:-0}"; fi
t_wait=0
case "$t_status" in waiting|blocked) t_wait=1 ;; esac
[ -f "$tkp" ] && [ ! -L "$tkp" ] && t_wait=1
if [ "$t_wait" = 0 ] && [ "$s_wait_at" -gt 0 ]; then   # the wait is over: it does not count against the time budget
  [ "$s_wait_at" -le "$now" ] && s_waited=$((s_waited + now - s_wait_at)); s_wait_at=0; tk_save
fi
t_el=$((now - s_started)); [ "$t_el" -lt 0 ] && t_el=0
t_el=$((t_el - s_waited)); [ "$s_wait_at" -gt 0 ] && [ "$s_wait_at" -le "$now" ] && t_el=$((t_el - (now - s_wait_at)))
[ "$t_el" -lt 0 ] && t_el=0
t_used=0
if [ -n "$t_fp" ] && [ "$t_fr" -gt "$now" ]; then if [ "$t_fp" -ge "$s_five" ]; then t_used=$((t_fp - s_five)); else t_used="$t_fp"; fi; fi

t_end() {   # t_end <why> <sentence>: the task is over; report skeleton; Claude fills it in; the flag stays until the report is there
  s_ended="$1"; s_ended_at="$now"; tk_save
  bash "$tdir/autopilot-task-report.sh" "$root" --force >/dev/null 2>&1
  flight off "task-$1"
  block "$2: the task is over (reason: $1). No more arms actions (the gate refuses them) except world_stop: call world_stop now (always allowed) unless the user asked to keep the world, so nothing they signed in to stays open. $t_ref Fill in every TODO in the report: the Result (3-8 plain sentences), what was done (✓/✗, screenshots by path), findings, what you could not do, next steps; remove all TODO markers; then present the Result and the 3 most useful findings in the chat, in the user's language. Do no other work."
}

# (1) the report phase
if [ -n "$s_ended" ]; then
  t_ready=0
  [ -f "$rep" ] || bash "$tdir/autopilot-task-report.sh" "$root" --force >/dev/null 2>&1   # ended by the confirmation hook (abandoned): no skeleton yet
  if [ -f "$rep" ] && [ ! -L "$rep" ]; then
    t_ready=1; t_i=0
    while [ "$t_i" -lt 2000 ] && { IFS= read -r -n 1024 t_ln || [ -n "$t_ln" ]; }; do
      t_i=$((t_i + 1)); case "$t_ln" in *TODO*) t_ready=0; break ;; esac
    done < "$rep"
  fi
  if [ "$t_ready" = 1 ] || [ "$s_rep" -ge 2 ]; then
    # ONE reminder when the gate allowed a world_start after the last world_stop (its task-world-open marker)
    if [ "$s_wrem" = 0 ] && [ -f "$d/task-world-open" ] && [ ! -L "$d/task-world-open" ]; then
      s_wrem=1; tk_save
      block "TASK MODE: the report is done, but the gate allowed a world_start after the last world_stop: the parallel world may still be open (in strict mode with the sign-ins the user gave). Call world_stop (unless the user asked to keep the world), then end your turn."
    fi
    flight off "task-$s_ended"; off; exit 0
  fi
  s_rep=$((s_rep + 1)); tk_save
  block "TASK MODE: the task is over (reason: $s_ended), but the report is not finished: $rep must exist and contain no TODO. $t_ref Fill in every TODO, call world_stop if the world is still open (always allowed), then present the Result in the chat."
fi

# (2) budgets and limits first
# stopreq is set by the hook only for the user's stop (panel/phone stop=1, or the prompt hook's stop record); a stop
# file the model wrote on its own was already removed there.
if [ -n "$stopreq" ]; then [ -n "$ureqf" ] && rm -f "$ureqf" 2>/dev/null; t_end stop "The user pressed Stop"; fi
if [ -n "$deadline" ] && [ "$now" -ge "$deadline" ]; then t_end deadline "The autopilot deadline has passed"; fi
[ -n "$SCH_BAD" ] && t_end schedule "Autopilot's limit schedule cannot be read ($SCH_BAD in $(schedsrc); fix it, see Limits as a schedule in docs/guide.md), so autopilot is off"
if [ "$dbud" -gt 0 ] && dbover "$t_wpr" "$t_wr"; then
  t_end daily "The daily budget of the weekly limit (${dbud}%) is used up (today the weekly limit grew by $((DBU / 10)).$((DBU % 10)) points)"
fi
[ "$t_el" -ge "$t_tmax" ] && t_end time "The task time budget ($((t_tmax / 60)) min) is spent"
[ "$t_cnt" -ge "$t_smax" ] && t_end actions "The task action budget ($t_smax actions) is spent"
[ "$t_used" -ge "$t_lmax" ] && t_end limit "The task limit budget ($t_lmax% of the 5-hour window) is spent"
if [ "$lim5" -gt 0 ] && [ -n "$t_fp" ] && [ "$now" -lt "$t_fr" ] && [ "$t_fp" -ge "$lim5" ]; then
  # five_hour_action=pause holds a project run until the window resets (hours); a task is short: it ends, paused by limits
  if [ "$five_hour_action" = pause ] && [ "$t_fr" -le $((now + 18600)) ]; then
    t_end paused "The 5-hour limit is ${t_fp}% used (threshold ${lim5}%): paused by limits until the window resets at $(hm "$t_fr"); a task does not wait that long (tell the user they can start it again after that)"
  fi
  t_end limit5 "The 5-hour limit is ${t_fp}% used (threshold ${lim5}%)"
fi
# the weekly rule: as for a project run, an explicit week<=N of the schedule beats the free days and the last day
if [ "$limw" -gt 0 ] && [ -n "$t_wp" ] && [ "$now" -lt "$t_wr" ] && [ "$t_wp" -ge "$limw" ] && { [ -n "$SCH_W" ] || [ $((t_wr - now)) -gt 86400 ]; } && ! unlk; then   # unlk: the Stop hook's weekly unlock check (#47)
  t_fd=" "; [ -n "$SCH_W" ] || t_fd="$free"
  case "$t_fd" in *" $(date +%u) "*) ;; *) t_end limitw "The weekly limit is ${t_wp}% used (threshold ${limw}%)" ;; esac
fi

# (3) status
case "$t_status" in
  stopped) t_end stopped "The user stopped the task" ;;
  done)
    if [ "$t_open" -gt 0 ] && [ "$s_send" -lt 2 ]; then
      s_send=$((s_send + 1)); tk_save
      block "TASK MODE: task.md says status=done but $t_open checklist item(s) under ## Checklist are still '- [ ]'. Resolve each ('- [x]', or '- [!] reason'), or set status=running and continue. $tk"
    fi
    t_end done "The task is finished" ;;
esac
if [ "$t_wait" = 1 ]; then
  [ "$s_wait_at" = 0 ] && { s_wait_at="$now"; tk_save; }
  [ $((now - s_wait_at)) -gt 43200 ] && t_end abandoned "The task has waited for the user for more than 12 hours"
  [ -z "$phone" ] && exit 0   # the task waits for the user: the turn may end; the flag and the gate stay
  block "TASK MODE: the task is waiting for the user, and a message from them arrived (above). If it answers the question, act on it and set status=running in task.md; if it says stop, set status=stopped. $tk"
fi
if [ "$t_status" = unknown ]; then
  s_unk=$((s_unk + 1)); tk_save
  [ "$s_unk" -ge 5 ] && t_end unknown-status "task.md has an unknown status= value for 5 stops (use running, waiting, done or stopped)"
elif [ "$s_unk" -gt 0 ]; then s_unk=0; tk_save
fi

# (4) progress: task.md or the action count must change between stops
t_txt=""; [ -f "$tk" ] && [ ! -L "$tk" ] && t_txt="$(< "$tk")"
t_key="${#t_txt}:$t_cnt:$t_open"
if [ "$t_key" = "$s_prog" ]; then s_idle=$((s_idle + 1)); else s_idle=0; s_prog="$t_key"; fi
tk_save
[ "$idlemax" -gt 0 ] && [ "$s_idle" -ge "$idlemax" ] && t_end idle "$s_idle stops in a row without progress (task.md and the actions did not change)"

# (5) continue
block "TASK MODE: continue the task${t_goal:+ — goal: ${t_goal:0:200}}. Open checklist items: $t_open. Used: $((t_el / 60)) of $((t_tmax / 60)) min, $t_cnt of $t_smax actions, ${t_used}% of ${t_lmax}% limit share. Keep $tk current (checklist, findings). When every item is resolved set status=done in it. If you need the user (a decision, a sign-in, a paused step: the gate tells you), set status=waiting, say what you need in the chat and end your turn. Never loop: when nothing is left to try, set status=done. The parallel world only; never the host."
