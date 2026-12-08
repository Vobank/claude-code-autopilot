#!/usr/bin/env bash
# claude-code-autopilot v2.3.2 — skeleton of a task report.
# Usage: bash autopilot-task-report.sh [project root] [--force]
# Reads <root>/.claude/autopilot/{task-state,task-count,task-actions.log} (written by the hooks, not by the model: the end
# state, the times, the action counts come from there) and task.md (goal, checklist, findings: what the model wrote), and
# writes <root>/.claude/autopilot/task-report.md with TODO markers where Claude writes the narrative (Result, what was
# done, screenshots by path, next steps). The Stop hook lets the task finish only when no TODO is left. An existing report
# is kept unless --force. Typed text and recipe parameters are never in the log, so never in the report. Always exits 0.
root=""; force=0
for a in "$@"; do case "$a" in --force) force=1 ;; *) root="$a" ;; esac; done
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"
d="$root/.claude/autopilot"; tk="$d/task.md"; lg="$d/task-actions.log"; out="$d/task-report.md"
cr=$'\r'
{ [ -L "$d" ] || [ -L "$root/.claude" ] || [ -L "$out" ]; } && { echo "autopilot-task-report: linked state, nothing written" >&2; exit 0; }
[ -d "$d" ] || { echo "autopilot-task-report: no $d" >&2; exit 0; }
if [ -f "$out" ] && [ "$force" = 0 ]; then echo "$out exists (use --force to rebuild the skeleton)"; exit 0; fi
. "${BASH_SOURCE[0]%/*}/autopilot-task-lib.sh"
tk_read "$tk"; tk_snap "$d"
# task.md body: checklist items and findings (the sections as the model wrote them)
sec=""; check=""; finds=""; failed=""; i=0; ln=""
if [ -f "$tk" ] && [ ! -L "$tk" ]; then
  while [ "$i" -lt 600 ] && { IFS= read -r -n 2048 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in
      '#'*) t="${ln#"${ln%%[!#]*}"}"; t="${t#"${t%%[![:space:]]*}"}"; sec=""
            shopt -s nocasematch
            case "$t" in checklist*|plan*|Чеклист*|чеклист*|План*|план*) sec=check ;; finding*|Наход*|наход*|Вывод*|вывод*) sec=find ;; esac
            shopt -u nocasematch; continue ;;
    esac
    case "$sec" in
      check) case "$ln" in *'- [!]'*) failed="$failed$ln"$'\n' ;; esac
             case "$ln" in *'- ['*) check="$check$ln"$'\n' ;; esac ;;
      find)  [ -n "$ln" ] && finds="$finds$ln"$'\n' ;;
    esac
  done < "$tk"
fi
# hook-owned state
started=0; ended=""; ended_at=0; waited=0
if [ -f "$d/task-state" ] && [ ! -L "$d/task-state" ]; then
  i=0; while [ "$i" -lt 30 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in started=*) started="${ln#started=}" ;; ended=*) ended="${ln#ended=}" ;; ended_at=*) ended_at="${ln#ended_at=}" ;; waited=*) waited="${ln#waited=}" ;; esac
  done < "$d/task-state"
fi
tk_digits "$started"; started="${R:-0}"; tk_digits "$ended_at"; ended_at="${R:-0}"; tk_digits "$waited"; waited="${R:-0}"
case "$ended" in *[!A-Za-z0-9_-]*) ended="" ;; esac
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
fin="$ended_at"; [ "$fin" = 0 ] && fin="$now"
mins="?"; [ "$started" -gt 0 ] && [ "$started" -le "$fin" ] && mins=$(( (fin - started - waited) / 60 ))
cnt=0; [ -f "$d/task-count" ] && [ ! -L "$d/task-count" ] && { IFS= read -r -n 16 cnt < "$d/task-count"; tk_digits "$cnt"; cnt="${R:-0}"; }
case "$ended" in
  '') endtxt="not ended by the hook yet" ;; done) endtxt="done (all checklist items resolved)" ;; stopped) endtxt="stopped by the user" ;;
  stop) endtxt="stopped by the user (Stop)" ;; time) endtxt="time budget spent" ;; actions) endtxt="action budget spent" ;;
  limit|limit5|limitw) endtxt="limit budget spent" ;; paused) endtxt="paused by limits (the 5-hour limit; a task does not wait for the window reset: start it again after it)" ;;
  daily) endtxt="daily budget of the weekly limit used up" ;; schedule) endtxt="autopilot off: a schedule= line (autopilot.conf or the [autopilot] section of vobank.conf) does not parse" ;; deadline) endtxt="deadline passed" ;; idle) endtxt="no progress" ;; abandoned) endtxt="abandoned (waited for you more than 12 hours)" ;; *) endtxt="$ended" ;;
esac
# Action log: epoch<TAB>tool<TAB>decision<TAB>short input
total=0; allowed=0; paused=0; refused=0; tools=""; last=""
if [ -f "$lg" ] && [ ! -L "$lg" ]; then
  i=0
  while [ "$i" -lt 5000 ] && IFS=$'\t' read -r -n 1024 t tl dec rest; do
    i=$((i + 1)); total=$((total + 1))
    case "$dec" in allow|confirmed*) allowed=$((allowed + 1)) ;; paused*) paused=$((paused + 1)) ;; *) refused=$((refused + 1)) ;; esac
    case " $tools " in *" $tl "*) ;; *) tools="$tools $tl" ;; esac
    last="$last$t $tl $dec ${rest:0:80}"$'\n'
  done < "$lg"
  last="$(printf '%s' "$last" | tail -n 25)"
fi
{
  printf '# Task report\n\n'
  printf -- '- Goal: %s\n- End state: %s\n- Time used: %s min (waiting for you not counted) · actions counted by the gate: %s · budget: %s min, %s actions, %s%% of the 5-hour window\n\n' \
    "${t_goal:-?}" "$endtxt" "$mins" "$cnt" "$((t_tmax / 60))" "$t_smax" "$t_lmax"
  printf '## Result\n\nTODO: the answer in 3-8 plain sentences, in the user'"'"'s language.\n\n'
  printf '## What was done\n\nTODO: numbered steps with ✓ / ✗, each with the screenshot it refers to (by path).\n\n'
  [ -n "$check" ] && printf '## Checklist (from task.md)\n\n%s\n' "$check"
  printf '## Findings\n\n'
  if [ -n "$finds" ]; then printf '%s\n' "$finds"; else printf 'TODO (none recorded in task.md): or write "none".\n\n'; fi
  printf '## What I could not do\n\n'
  if [ -n "$failed" ]; then printf '%s\n' "$failed"; else printf 'TODO: or "nothing".\n\n'; fi
  printf '## Ignored on-screen instructions\n\nTODO: instructions seen on screens or pages that were not followed, or "none".\n\n'
  printf '## Needs you / next steps\n\nTODO\n\n'
  printf '## Actions (from the gate log)\n\n'
  printf -- '- calls logged: %s · allowed: %s · paused for confirmation: %s · refused: %s\n- tools used:%s\n\n' "$total" "$allowed" "$paused" "$refused" "${tools:- none}"
  if [ -n "$last" ]; then printf 'Last actions (epoch, tool, decision, short input):\n\n```\n%s\n```\n\n' "$last"; fi
  printf '## Files\n\n- Task state: %s\n- Action log: %s\n- Screenshots: where arms saved them (ARMS_AUDIT_SCREENSHOTS=1 keeps every frame); reference them by path.\n' "$tk" "$lg"
} > "$out" 2>/dev/null
echo "$out"
exit 0
