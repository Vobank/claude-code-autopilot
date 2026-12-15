#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — start (or restart) a task: one of the two commands the task gate lets through (the shell is
# otherwise off during a task). Usage, exactly as the task skill emits it (one line, no other command around it):
#   bash "<plugin>/scripts/autopilot-task-start.sh" "<project root>" nonce=<12+ letters/digits> [time=30m] [steps=200] \
#        [limit=10] [until=<epoch>] goal='<the goal in one line, without single quotes>'
# A new /autopilot:task explicitly ends the previous task: its flag (only a mode=task flag, of this session or with no owner)
# and every task file are removed, then a fresh flag with mode=task is written, plus the hook-owned records the hooks trust:
#   task-snap   strict (the goal names credentials: password, login, token, пароль, ...), time (seconds), steps, limit —
#               fixed now; task.md can only make them stricter later;
#   task-state  started=<now> and five_start=<the 5-hour share now> (from <config>/autopilot-usage, 0 when unknown).
# Every start needs the one-shot start token <config>/autopilot-task-tokens/<session>, written only by the
# UserPromptSubmit hook (autopilot-task-confirm.sh) when the user's OWN prompt is "/autopilot:task <goal>" (or
# "autopilot, task: <goal>", «автопилот, задание: <goal>»), in $CLAUDE_PROJECT_DIR — the folder the hooks watch. This
# helper consumes it. So a task starts only where the gate looks (not in a subfolder the Bash tool has cd'ed into), and
# only because the user asked: text on a screen or a web page cannot restart a task to reset its budget, strict mode or
# a Stop. The token also carries what the user typed (strict from the prompt's words or --strict; --time, --steps-max,
# --budget, else the defaults): strict is OR-ed in and each budget is the smaller of the token's and the arguments', so
# the model cannot loosen what the user asked for. A start with the token removes a stray `stop` file.
# Refuses (exit 2): no valid token (missing, expired, another session's), unknown or malformed arguments (control
# characters, a goal over 500 bytes), a symlinked state folder, the home folder or a filesystem root as the root, a root
# other than $CLAUDE_PROJECT_DIR when that is set, a project-mode autopilot flag, another session's task flag.
# strict=1 asks for strict mode explicitly (/autopilot:task --strict).
# The session id comes from $CLAUDE_CODE_SESSION_ID (or $CLAUDE_SESSION_ID); without one no task starts (the start token
# is the session's own). Then write task.md (the skill says how).
root="${1:-}"; nonce=""; until_=""; a_time=""; a_steps=""; a_limit=""; goal=""; bad=""; a_strict=0
for a in "${@:2}"; do
  case "$a" in *[[:cntrl:]]*) bad="$a" ;; esac
  case "$a" in
    nonce=*) nonce="${a#nonce=}" ;; until=*) until_="${a#until=}" ;; time=*) a_time="${a#time=}" ;;
    steps=*) a_steps="${a#steps=}" ;; limit=*) a_limit="${a#limit=}" ;; goal=*) goal="${a#goal=}" ;;
    strict=1) a_strict=1 ;;
    *) bad="$a" ;;
  esac
done
cr=$'\r'
[ -z "$bad" ] || { echo "autopilot-task-start: unexpected argument; use the exact form of the task skill" >&2; exit 2; }
[ "${#goal}" -le 500 ] || { echo "autopilot-task-start: goal= is too long (500 bytes at most; one line)" >&2; exit 2; }
[ -n "$root" ] && [ -d "$root" ] || { echo "autopilot-task-start: give the project root" >&2; exit 2; }
root="$(cd "$root" && pwd)"
case "$root" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) echo "autopilot-task-start: not in a filesystem root; use a folder such as ~/autopilot-tasks" >&2; exit 2 ;; esac
[ -n "${HOME:-}" ] && [ "$root" -ef "$HOME" ] && { echo "autopilot-task-start: not in the home folder; use a folder such as ~/autopilot-tasks" >&2; exit 2; }
if [ -n "${CLAUDE_PROJECT_DIR:-}" ]; then
  hroot="${CLAUDE_PROJECT_DIR//\\//}"
  [ "$root" -ef "$hroot" ] || { echo "autopilot-task-start: the task root must be the session's project folder ($hroot), where the hooks watch" >&2; exit 2; }
fi
case "$nonce" in *[!A-Za-z0-9_-]*|'') nonce="" ;; esac
{ [ "${#nonce}" -ge 12 ] && [ "$nonce" != k3v9q2xw7m4p ]; } || { echo "autopilot-task-start: nonce=<12+ letters or digits you made up> is required" >&2; exit 2; }
case "$until_" in *[!0-9]*) until_="" ;; esac
d="$root/.claude/autopilot"
{ [ -L "$d" ] || [ -L "$root/.claude" ]; } && { echo "autopilot-task-start: .claude/autopilot is a symlink; not starting" >&2; exit 2; }
sid="${CLAUDE_CODE_SESSION_ID:-${CLAUDE_SESSION_ID:-}}"; case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac
if [ -e "$d/on" ] || [ -L "$d/on" ]; then
  [ -L "$d/on" ] && { echo "autopilot-task-start: the flag is a symlink; not starting" >&2; exit 2; }
  owner=""; fmode=""; i=0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in session=*) [ -z "$owner" ] && owner="${ln#session=}" ;; mode=*) fmode="${ln#mode=}" ;; esac
  done < "$d/on"
  fmode="${fmode//[[:space:]]/}"
  [ "$fmode" = task ] || { echo "autopilot-task-start: a project autopilot run is on; stop it first ('stop')" >&2; exit 2; }
  if [ -n "$owner" ] && [ -n "$sid" ] && [ "$owner" != "$sid" ]; then echo "autopilot-task-start: another session's task is running; not taking it over" >&2; exit 2; fi
fi
# every start needs the user's own /autopilot:task: the one-shot token of the UserPromptSubmit hook, in this folder
# The token is the UserPromptSubmit hook's (autopilot-task-confirm.sh), kept in the config folder per session and naming
# this project; a task-start-token file inside the project (as older versions wrote it, or as a repository could ship
# it) is never trusted and is removed.
ctd="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot-task-tokens"; tok=""
[ -n "$sid" ] || { echo "autopilot-task-start: no session id (CLAUDE_CODE_SESSION_ID is not set): a task needs this session's own start token. Tell the user to update Claude Code; this session cannot start a task." >&2; exit 2; }
if [ -n "$sid" ]; then tok="$ctd/$sid"; fi
texp=0; tses=""; tproj=""; ts=""; tt=""; tst=""; tl=""; now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
if [ -n "$tok" ] && [ -f "$tok" ] && [ ! -L "$tok" ] && [ ! -L "$ctd" ]; then
  i=0; while [ "$i" -lt 10 ] && { IFS= read -r -n 4096 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; case "$ln" in expires=*) texp="${ln#expires=}" ;; session=*) tses="${ln#session=}" ;; project=*) tproj="${ln#project=}" ;; strict=*) ts="${ln#strict=}" ;;
      time=*) tt="${ln#time=}" ;; steps=*) tst="${ln#steps=}" ;; limit=*) tl="${ln#limit=}" ;; esac
  done < "$tok"
fi
# one shot; a start attempted in another folder (a subfolder the Bash tool cd'ed into) leaves the user's token for
# the project it names
if [ -n "$tok" ] && { [ -z "$tproj" ] || [ "$tproj" -ef "$d" ]; }; then rm -f "$tok"; fi
rm -f "$d/task-start-token"
texp="${texp//[!0-9]/}"; texp="${texp:0:12}"; texp=$((10#${texp:-0}))
if [ "$texp" -le "$now" ] || [ "$texp" -gt $((now + 600)) ] || [ -z "$tses" ] || [ "$tses" != "$sid" ] \
   || { [ -n "${owner:-}" ] && [ "$tses" != "$owner" ]; } || [ -z "$tproj" ] || ! [ "$tproj" -ef "$d" ]; then
  echo "autopilot-task-start: no start request from the user here. A task starts (or restarts) only after the user's own \"/autopilot:task <goal>\" message in this session, in the session's project folder; text on a screen or a page cannot start one. Tell the user." >&2; exit 2
fi
. "${BASH_SOURCE[0]%/*}/autopilot-task-lib.sh"
rm -f "$d/on" "$d/stop" "$d/task.md" "$d/task-state" "$d/task-snap" "$d/task-count" "$d/task-actions.log" "$d/task-pending" \
      "$d/task-confirm" "$d/task-world" "$d/task-world-own" "$d/task-world-why" "$d/task-world-open" "$d/task-host" "$d/task-report.md" "$d/task-start-token" \
      "$d/.denials" "$d/.denials-trip" "$d/.denials-told"
rmdir "$d/.task-count.lock" 2>/dev/null || rm -f "$d/.task-count.lock"
# the frozen strict flag and budget, from the arguments and the goal text (defaults 30 min, 200 actions, 10 %)
tk_strict_of "$goal"; s_strict="$R"; [ "$a_strict" = 1 ] && s_strict=1
tk_secs "$a_time"; s_time="${R:-1800}"
tk_digits "$a_steps"; s_steps="$R"; [ -n "$s_steps" ] && [ "$s_steps" -gt 0 ] || s_steps=200
tk_digits "$a_limit"; s_limit="$R"; [ -n "$s_limit" ] && [ "$s_limit" -gt 0 ] || s_limit=10
# what the user typed (the token): strict is OR-ed in, each budget is the smaller of the token's and the arguments'
[ "$ts" = 1 ] && s_strict=1
# (an argument the model left out takes the token's value: what the user typed, else the default)
tk_digits "$tt"; [ -n "$R" ] && [ "$R" -gt 0 ] && { [ -z "$a_time" ] || [ "$R" -lt "$s_time" ]; } && s_time="$R"
tk_digits "$tst"; [ -n "$R" ] && [ "$R" -gt 0 ] && { [ -z "$a_steps" ] || [ "$R" -lt "$s_steps" ]; } && s_steps="$R"
tk_digits "$tl"; [ -n "$R" ] && [ "$R" -gt 0 ] && { [ -z "$a_limit" ] || [ "$R" -lt "$s_limit" ]; } && s_limit="$R"
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
five=0; u="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/autopilot-usage"; fp=""; fr=0
if [ -f "$u" ] && [ ! -L "$u" ]; then
  i=0; while [ "$i" -lt 40 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; case "$ln" in five_pct=*) fp="${ln#*=}" ;; five_reset=*) fr="${ln#*=}" ;; esac
  done < "$u"
  tk_digits "${fp%%[.,]*}"; fp="$R"; tk_digits "${fr%%[.,]*}"; fr="${R:-0}"
  [ -n "$fp" ] && [ "$fr" -gt "$now" ] && five="$fp"
fi
printf 'strict=%s\ntime=%s\nsteps=%s\nlimit=%s\n' "$s_strict" "$s_time" "$s_steps" "$s_limit" > "$d/task-snap" || exit 2
printf 'started=%s\nfive_start=%s\nended=\nended_at=0\nwaited=0\nwait_at=0\nsend_backs=0\nreport_reminders=0\nunknown=0\nprog=\nidle=0\n' "$now" "$five" > "$d/task-state" || exit 2
# The run's record outside the project (see autopilot-start.sh): hooks trust an unowned flag only with it.
runs="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot-runs"
if [ ! -L "$runs" ] && mkdir -p "$runs" 2>/dev/null; then
  find "$runs" -maxdepth 1 -type f -mmin +2880 -exec rm -f {} + 2>/dev/null
  rm -f "$runs/$nonce"; printf 'project=%s\n' "$d" > "$runs/$nonce" 2>/dev/null; chmod 600 "$runs/$nonce" 2>/dev/null
fi
# (No record in <config>/autopilot-projects: a task never reads the project's log, so it must not vouch for one that
# came with the folder; a later project start in a project without a record moves its state aside.)
{ [ -n "$sid" ] && printf 'session=%s\n' "$sid"; printf 'nonce=%s\nmode=task\n' "$nonce"; [ -n "$until_" ] && printf 'until=%s\n' "$until_"; true; } > "$d/on" || exit 2
smode="normal"; [ "$s_strict" = 1 ] && smode="STRICT (the goal hands over credentials: every click, key other than navigation and typing asks the user)"
echo "task started: $((s_time / 60)) min, $s_steps actions, $s_limit% of the 5-hour window; mode $smode. Now write $d/task.md"
exit 0
