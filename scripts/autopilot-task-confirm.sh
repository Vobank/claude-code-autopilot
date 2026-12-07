#!/usr/bin/env bash
# claude-code-autopilot v2.2.1 — UserPromptSubmit hook of task mode: the ONLY writer of task-confirm and of the start token
# <config>/autopilot-task-tokens/<session>.
# Input: hook JSON on stdin. A message counts as the USER's only when it has no `source` field: Claude Code adds `source`
# (loop_wakeup, schedule_wakeup, ...) when the prompt is a scheduler fire (ScheduleWakeup, CronCreate, /loop), which the
# model can arrange; any `source` is therefore treated as NOT the user (the gate also denies those scheduling tools).
# Cost: it runs on every prompt of every session: it keeps at most 256 KiB of input and reads the rest through without
# keeping it (builtin read -N; Claude Code counts an unread stdin as a failed hook); a longer input is not a command and
# writes nothing; the prompt is parsed only within the first 8 KiB, bytewise (LC_ALL=C).
# Steps 1-2 act only for the owner of a mode=task flag (or a flag not yet bound to a session); step 0 also without a
# flag. Silent; exits 0.
# 1. Resume stamp: a real user message closes the open wait in the hook-owned task-state (wait_at -> waited), so the
#    waiting time is not counted against the budget; a wait of more than 12 hours ends the task as "abandoned".
# 0. Start token (with or without a task): the user's own prompt "/autopilot:task <goal>" (or "autopilot, task: <goal>",
#    «автопилот, задание: <goal>», with the colon and a goal) writes <config>/autopilot-task-tokens/<session> (project, 10 minutes) for the
#    folder the hooks watch. The start helper needs it for every start (it consumes it); while a task flag exists the gate
#    also lets the start helper through only with it.
# 2. A paused step (the gate wrote <state>/task-pending: code, tool, hash, time, step) is resolved by this message:
#    "confirm <code>" (or «подтверждаю <code>») with the current code writes <state>/task-confirm (hash of that exact step's
#    tool input, expires in 10 minutes; the gate accepts it once); any other message just drops the pending step.
#    Only the flag's OWNER session confirms (a flag without session= confirms nothing until the Stop hook binds it).
#    The confirmation context repeats the gate's own summary of the step (tool, element name / keys; typed text by
#    size), so the user confirms the real step and not the model's description of it.
# Non-interactive prompts: UserPromptSubmit carries no field that tells a typed prompt from `claude -p` or an SDK prompt
# (only `source` for scheduler fires). A second session (claude -p, a subagent) has another session id and is ignored;
# within the task the model cannot start one: the gate denies the shell, Agent and the scheduling tools.
# Reads/writes only <project>/.claude/autopilot/{on,task-state,task-pending,task-confirm} and the start token
# <config>/autopilot-task-tokens/<session>. Builtins only.
cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'
LC_ALL=C
# shellcheck disable=SC2034  # x only receives the drained input
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 262144 x; do :; done; else cat >/dev/null 2>&1; fi; }
root="${CLAUDE_PROJECT_DIR:-$PWD}"; root="${root//\\//}"     # Windows backslashes become /
d="$root/.claude/autopilot"; flag="$d/on"; pend="$d/task-pending"; conf="$d/task-confirm"; tks="$d/task-state"; tok="$d/task-start-token"   # (older versions' in-project token: removed, never written)
{ [ -L "$d" ] || [ -L "$root/.claude" ] || [ -L "$flag" ]; } && { drain; exit 0; }
owner=""; fmode=""; i=0
if [ -f "$flag" ]; then
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in session=*) [ -z "$owner" ] && owner="${ln#session=}" ;; mode=*) fmode="${ln#mode=}" ;; esac
  done < "$flag"
fi
fmode="${fmode//[[:space:]]/}"
input=""; whole=1
if [ ! -t 0 ]; then
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then IFS= read -r -N 262144 input && { whole=0; drain; }
  else IFS= read -r -d '' -n 262144 input && { whole=0; drain; }; fi
fi
[ "$whole" = 1 ] || exit 0                                                # over 256 KiB: not a command, not checkable
hd="${input:0:8192}"
case "$hd" in *'"prompt"'*) ;; *) exit 0 ;; esac
flat="${input//$cr/}"; flat="${flat//$nl/ }"; input=""
re='"source"[[:space:]]*:[[:space:]]*"[^"]'; [[ $flat =~ $re ]] && exit 0          # a scheduler fire, not the user
re='"source"[[:space:]]*:[[:space:]]*[^"[:space:]]'; [[ $flat =~ $re ]] && exit 0   # a non-string source: unknown, not the user
case "${flat:0:8192}" in *'<task-notification'*|*'<agent-message'*|*'"prompt":"Another Claude session'*|*'[SYSTEM NOTIFICATION'*) exit 0 ;; esac   # a notification or an agent's message, not the user
hd="${flat:0:8192}"; flat=""
re='"session_id"[[:space:]]*:[[:space:]]*"([^"]*)"'; sid=""; [[ $hd =~ $re ]] && sid="${BASH_REMATCH[1]}"
case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac
[ "$fmode" = task ] && [ -n "$owner" ] && [ -n "$sid" ] && [ "$owner" != "$sid" ] && exit 0   # another session's task
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
# the prompt, only when it ends within the first 8 KiB (a longer message is never a command)
re='"prompt"[[:space:]]*:[[:space:]]*"((\\.|[^"\\])*)"'; prompt=""; [[ $hd =~ $re ]] && prompt="${BASH_REMATCH[1]}"

# 0. start token, with or without a task: the user's own command that starts a task, with a goal after it
#    (/autopilot:task <goal>, "autopilot, task: <goal>", «автопилот, задание: <goal>»; a question about a task is none).
#    It lands in <config>/autopilot-task-tokens/<session> naming ${CLAUDE_PROJECT_DIR}/.claude/autopilot — the folder the
#    hooks watch (created here, so the start helper can compare it) — and the start helper requires it for that folder
#    (first start too), so a task can only ever start where the gate looks, and only from the user's own prompt.
p0="${prompt#"${prompt%%[![:space:]]*}"}"; p0="${p0:0:120}"
shopt -s nocasematch
sre='^(/autopilot:task[[:space:]]+[^[:space:]]|autopilot[[:space:],]*task[[:space:]]*:[[:space:]]*[^[:space:]])'
st=0; [[ $p0 =~ $sre ]] && st=1
shopt -u nocasematch
# (no nocasematch here: bash 5.3 on Cygwin exits silently on a non-ASCII regex under nocasematch with LC_ALL=C)
rre='^(автопилот|Автопилот|АВТОПИЛОТ)[[:space:],]*(задание|Задание|ЗАДАНИЕ)[[:space:]]*:[[:space:]]*[^[:space:]]'; [[ $p0 =~ $rre ]] && st=1
# the same command as Claude Code may also pass it expanded: <command-name>/autopilot:task</command-name> ... <command-args>goal
cre='<command-name>/?autopilot:task</command-name>'; are='<command-args>[[:space:]]*[^[:space:]<]'
case "$p0" in "<command-"*) p4="${prompt:0:400}"; [[ $p4 =~ $cre ]] && [[ $p4 =~ $are ]] && st=1 ;; esac
if [ "$st" = 1 ]; then
  # what the USER asked for, so the model cannot loosen it in the helper's arguments: strict (the same words as the
  # helper, or --strict) and any --time / --steps-max / --budget typed; the helper takes the smaller of these and its
  # own arguments (defaults 30 min, 200 actions, 10 %)
  . "${BASH_SOURCE[0]%/*}/autopilot-task-lib.sh"
  ut="${prompt:0:2000}"; tk_strict_of "$ut"; ustr="$R"; utime=1800; usteps=200; ulim=10
  shopt -s nocasematch
  re='(^|[[:space:]])--strict([[:space:]]|$)'; [[ $ut =~ $re ]] && ustr=1
  # --time N[.F] [s|sec|m|min|h|hr|d] (a bare number is minutes); an unreadable value (1w, soon) is ignored: the default
  # stays. --steps-max: a whole number. --budget N[.F][%]: rounded down, at least 1. Never partial digits.
  re='--time[[:space:]=]+([0-9]{1,6})([.,]([0-9]{1,3}))?[[:space:]]*(seconds|second|secs|sec|s|minutes|minute|mins|min|m|hours|hour|hrs|hr|h|days|day|d)?([^[:alnum:].,]|$)'
  if [[ $ut =~ $re ]]; then
    tn="${BASH_REMATCH[1]}"; tf="${BASH_REMATCH[3]}"; tu="${BASH_REMATCH[4]}"
    case "$tu" in s*) mul=1 ;; h*) mul=3600 ;; d*) mul=86400 ;; *) mul=60 ;; esac
    tk_digits "$tn"; v=$(( ${R:-0} * mul )); pw=1; k=0; while [ "$k" -lt "${#tf}" ]; do pw=$((pw * 10)); k=$((k + 1)); done
    [ -n "$tf" ] && { tk_digits "$tf"; v=$(( v + ${R:-0} * mul / pw )); }
    [ "$v" -gt 0 ] && utime="$v"
  fi
  re='--steps-max[[:space:]=]+([0-9]{1,9})([^[:alnum:].,]|$)'; [[ $ut =~ $re ]] && { tk_digits "${BASH_REMATCH[1]}"; [ -n "$R" ] && [ "$R" -gt 0 ] && usteps="$R"; }
  re='--budget[[:space:]=]+([0-9]{1,3})([.,][0-9]{1,3})?[[:space:]]*%?([^[:alnum:].,%]|$)'
  [[ $ut =~ $re ]] && { tk_digits "${BASH_REMATCH[1]}"; ulim="${R:-0}"; [ "$ulim" -gt 0 ] || ulim=1; }
  shopt -u nocasematch
  [ -d "$d" ] || mkdir -p "$d" 2>/dev/null
  # the token lives in the config folder, per session and naming this project (a file inside the project could have
  # come with the repository): autopilot-task-start.sh accepts only this one
  ctd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot-task-tokens"; ctok="$ctd/$sid"
  if [ -n "$sid" ] && [ -d "$d" ] && [ ! -L "$d" ] && [ ! -L "$root/.claude" ] && [ ! -L "$ctd" ] && mkdir -p "$ctd" 2>/dev/null; then
    rm -f "$tok" "$ctok"; printf 'session=%s\nproject=%s\nexpires=%s\nstrict=%s\ntime=%s\nsteps=%s\nlimit=%s\n' "$sid" "$d" $((now + 600)) "$ustr" "$utime" "$usteps" "$ulim" > "$ctok" 2>/dev/null
  fi
fi
[ "$fmode" = task ] || exit 0

# 1. resume stamp
if [ -f "$tks" ] && [ ! -L "$tks" ]; then
  lines=(); i=0; wat=0; waited=0; ended=""
  while [ "$i" -lt 30 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; lines[$i]="$ln"
    case "$ln" in wait_at=*) wat="${ln#wait_at=}" ;; waited=*) waited="${ln#waited=}" ;; ended=*) ended="${ln#ended=}" ;; esac
  done < "$tks"
  wat="${wat//[!0-9]/}"; wat="${wat:0:12}"; wat="${wat:-0}"; wat=$((10#$wat)); waited="${waited//[!0-9]/}"; waited="${waited:0:12}"; waited=$((10#${waited:-0}))
  if [ "$wat" -gt 0 ] && [ "$wat" -le "$now" ]; then
    out=""; k=1
    while [ "$k" -le "$i" ]; do
      ln="${lines[$k]}"
      case "$ln" in
        wait_at=*) ln="wait_at=0" ;;
        waited=*) ln="waited=$((waited + now - wat))" ;;
        ended=*) if [ $((now - wat)) -gt 43200 ] && [ -z "$ended" ]; then ln="ended=abandoned"; fi ;;
        ended_at=*) if [ $((now - wat)) -gt 43200 ] && [ -z "$ended" ]; then ln="ended_at=$now"; fi ;;
      esac
      out="$out$ln"$'\n'; k=$((k + 1))
    done
    printf '%s' "$out" > "$tks" 2>/dev/null
  fi
fi

# 2. the pending confirmation
{ [ -f "$pend" ] && [ ! -L "$pend" ]; } || exit 0
[ -n "$owner" ] && [ -n "$sid" ] || exit 0                               # only the bound owner session confirms
code=""; hash=""; step=""; i=0
while [ "$i" -lt 8 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); case "$ln" in code=*) code="${ln#code=}" ;; hash=*) hash="${ln#hash=}" ;; step=*) step="${ln#step=}" ;; esac
done < "$pend"
rm -f "$pend"
sq="'"; step="${step:0:160}"; step="${step//[[:cntrl:]]/ }"; step="${step//\\/}"; step="${step//\"/$sq}"   # JSON-safe ($sq: bash 3.2 keeps the backslash of \' here)
case "$code" in *[!0-9a-f]*|'') exit 0 ;; esac
case "$hash" in *[!0-9a-f]*|'') exit 0 ;; esac
shopt -s nocasematch
# The whole message must be the confirmation ("confirm <code>", optional punctuation and a trailing new line): a code
# quoted inside a longer text (a pasted page, a report) never confirms a step.
cre="^[[:space:]]*confirm[[:space:]]+${code}[[:space:].!]*(\\\\n)*[[:space:]]*\$"; okc=0; [[ $prompt =~ $cre ]] && okc=1
pc="${prompt#"${prompt%%[![:space:]]*}"}"; pc="${pc%\\n}"; pc="${pc%"${pc##*[![:space:].!]}"}"
case "$pc" in "подтверждаю $code"|"Подтверждаю $code"|"ПОДТВЕРЖДАЮ $code") okc=1 ;; esac
if [ "$okc" = 1 ]; then
  rm -f "$conf"; printf 'hash=%s\nexpires=%s\n' "$hash" $((now + 600)) > "$conf" 2>/dev/null
  printf '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"The user confirmed the paused task step (code %s): %s. Set status=running in task.md and repeat exactly that one step, with exactly the same input; nothing else is confirmed."}}\n' "$code" "${step:-the step the gate paused}"
fi
exit 0
