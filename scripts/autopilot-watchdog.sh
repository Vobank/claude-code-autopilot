#!/usr/bin/env bash
# claude-code-autopilot — watchdog: is the run in a project alive, silent or dead? Read-only, reporting only.
# https://github.com/Vobank/claude-code-autopilot
#
# Why: a run's session can die without a word (the computer rebooted, the terminal was closed, the process was killed).
# Its flag .claude/autopilot/on stays, nothing tells the user, and hours later a new session in the same project still
# finds autopilot "on". This script tells the four cases apart and prints the exact way back.
#
# Usage:  bash autopilot-watchdog.sh [project root]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
# Output: line 1, machine-readable (key=value, space-separated, no spaces in values):
#           state=off|alive|silent|dead session=<owner id or -> mode=run|task heartbeat=transcript|log|-
#           heartbeat_age=<seconds or -> last_stop_age=<seconds or -> stale_minutes=<n> wait=paused|task|-
#         line 2, one sentence for the user; then, for silent and dead only, the recovery lines:
#           continue: cd '<project root>' && claude --resume <owner id>      (only when the flag names its owner)
#           end: /autopilot:stop  (in a Claude Code session started in that folder)
#         Exit 0 (2: unknown option).
# States (the rule of the stop skill, step 1, of the doctor and of the start's "another session" check — one rule):
#   off     no flag, or a linked .claude, state folder or flag (the hooks ignore those: not a run of this project).
#   alive   stale_minutes=0 (a run never goes stale), or the heartbeat is younger than stale_minutes (default 30,
#           <config>/autopilot.conf, then the family profile): the owner's transcript <config>/projects/*/<id>.jsonl,
#           which Claude Code writes on every message and tool call; a flag without session= (a run not claimed yet):
#           the log's modification time.
#   silent  the heartbeat is older, but the run itself recorded a wait during which its session writes nothing:
#           a pause by the 5-hour limit (.paused = "<window reset> <threshold>", the reset still ahead and at most 5 hours
#           away; the session wakes up after the reset), or a task waiting for its user (task.md status=waiting/blocked
#           or a pending confirmation, not ended, the wait begun under 12 hours ago). Probably fine — unless that session
#           was closed, which nothing on disk can tell: so the recovery lines are printed too.
#   dead    otherwise: the flag is on and nothing has moved for longer than stale_minutes.
# last_stop_age: the age of .stamp, which the Stop hook touches at every stop it holds (the run's own last round); it is
# reported, not judged. A user's pause (paused-user) is not a wait here: the hooks and the doctor do not count it either.
# Safety: never deletes or writes anything, never resumes or stops a run, never prints the flag's nonce, never executes
# what it reads. <config> = $CLAUDE_CONFIG_DIR or ~/.claude.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows. Forks: find (the transcript) and stat.

cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
root=""
for a in "$@"; do
  case "$a" in -*) echo "autopilot-watchdog: unknown option (usage: autopilot-watchdog.sh [project root])" >&2; exit 2 ;; *) [ -n "$root" ] || root="$a" ;; esac
done
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"
case "${OSTYPE:-}" in msys*|cygwin*|win*) root="$(printf '%s' "$root" | tr '\\' '/')" ;; esac
root="${root%/}"; [ -n "$root" ] || root="/"
# --- begin logpath (identical in the scripts that read the run's log; tests/run.sh compares them) ---
# logpath <project root> -> R: the run's log (#93). <root>/.autopilot/log.md when it exists (Claude Code protects
# .claude/, so the model writes its log there); else a run's older <root>/.claude/autopilot/log.md when that exists;
# else <root>/.autopilot/log.md (not there yet). A linked .autopilot is never used. Builtins only.
logpath() {
  local a="$1/.autopilot" o="$1/.claude/autopilot/log.md"
  R="$o"
  if [ ! -L "$a" ] && [ -f "$a/log.md" ] && [ ! -L "$a/log.md" ]; then R="$a/log.md"
  elif [ ! -L "$a" ] && [ ! -e "$o" ] && [ ! -L "$o" ]; then R="$a/log.md"; fi
}
# --- end logpath ---
d="$root/.claude/autopilot"; flag="$d/on"; logpath "$root"; log="$R"
here="${BASH_SOURCE[0]%/*}"; [ "$here" = "${BASH_SOURCE[0]}" ] && here="."
# confcat: the effective autopilot.conf, one setting per line: autopilot.conf itself (a link is followed, as before),
# then the [autopilot] section of the family profile <config>/vobank.conf as key=value lines for the known keys
# autopilot.conf does not set. autopilot.conf wins in meaning too: the profile's schedule counts only when autopilot.conf
# sets none of five_hour_limit, weekly_limit and schedule. The profile is read as fresh-web and arms read theirs
# (vobank_conf.py, configparser): a file that does not parse (a line before any section, a header without "]" or empty,
# a line without = or :, an empty key) or is a link, over 64 KiB or in a relative CLAUDE_CONFIG_DIR is ignored as a
# whole; section names in any case; keys lower-cased, "-" as "_"; # and ; comments, also indented; a line indented deeper
# than its key continues the value, which drops the key (a line break in a value is refused); quotes stripped; the last
# value of a key wins. Every autopilot key can loosen a limit or a guard, so on POSIX the section counts only when the
# file and its folder are the user's own and not group- or world-writable (Windows has no cheap check).
confcat() {   # confcat [config folder, default $cfgdir] [autopilot.conf path, default <folder>/autopilot.conf] [only: the profile's lines]
  local cd="${1:-$cfgdir}" ln k val h t sec=0 last="" ki=-1 ind=0 have=" " size=0 out="" cr=$'\r' bom=$'\xef\xbb\xbf' nl=$'\n'
  local f="${2:-$cd/autopilot.conf}" v="$cd/vobank.conf" limits=0 LC_ALL=C
  local up=ABCDEFGHIJKLMNOPQRSTUVWXYZ lo=abcdefghijklmnopqrstuvwxyz
  local known=" five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes sign pace pace_keepwarm deliver loop_nudge "
  if [ -f "$f" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      [ "${3:-}" = only ] || printf '%s\n' "$ln"
      ln="${ln#"$bom"}"; ln="${ln%%#*}"; k="${ln%%=*}"; k="${k//[[:space:]]/}"
      case "$ln" in *=*) [ -n "$k" ] && have="$have$k " ;; esac
    done < "$f"
  fi
  case "$cd" in /*|[A-Za-z]:[/\\]*) ;; *) return 0 ;; esac   # a relative config folder: no profile (it may be a repository)
  [ -f "$v" ] && [ ! -L "$v" ] || return 0
  case "${OSTYPE:-}" in msys*|cygwin*|win*) ;; *)
    t="$(find -H "$v" "$cd/." -maxdepth 0 \( ! -uid "${EUID:-x}" -o -perm -020 -o -perm -002 \) 2>/dev/null)" || return 0
    [ -z "$t" ] || return 0 ;;
  esac
  case " $have " in *" five_hour_limit "*|*" weekly_limit "*|*" schedule "*) limits=1 ;; esac
  while IFS= read -r -n 65537 ln || [ -n "$ln" ]; do   # -n: a huge one-line file is not read whole before it is refused
    size=$((size + ${#ln} + 1)); [ "$size" -le 65537 ] || return 0   # bytes (LC_ALL=C): over 64 KiB, ignored as a whole
    ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    t="${ln#"${ln%%[![:space:]]*}"}"; ind=$(( ${#ln} - ${#t} ))
    case "$t" in ""|"#"*|";"*) continue ;; esac   # blank and comment lines, indented or not
    if [ -n "$last" ] && [ "$ind" -gt "$ki" ]; then out="$out-$last$nl"; continue; fi   # a continuation: drops its key
    if [ "${t:0:1}" = "[" ]; then
      h="${t%%[[:space:]][#;]*}"
      case "$h" in "["?*"]"*) ;; *) return 0 ;; esac   # "[name" or "[]": does not parse
      h="${h#[}"; h="${h%]*}"; h="${h#"${h%%[![:space:]]*}"}"; h="${h%"${h##*[![:space:]]}"}"
      case "$h" in [Aa][Uu][Tt][Oo][Pp][Ii][Ll][Oo][Tt]) sec=1 ;; *) sec=2 ;; esac
      last=""; continue
    fi
    [ "$sec" = 0 ] && return 0   # before any section: the products ignore the whole file
    k="${t%%[=:]*}"; [ "$k" = "$t" ] && return 0   # no "=" or ":": does not parse
    case "$k" in *[[:space:]][#\;]*) return 0 ;; esac   # "note #x: 1": the comment hides the "=" (does not parse)
    val="${t#"$k"}"; val="${val#?}"; k="${k%"${k##*[![:space:]]}"}"
    [ -n "$k" ] || return 0
    last=""; ki="$ind"
    [ "$sec" = 1 ] || { last="(other)"; continue; }
    [ "${#k}" -le 40 ] || { last="(long)"; continue; }   # no known key is that long (its continuations still count as such)
    case "$k" in *[A-Z]*)   # lower-case with builtins: a fork per key would cost a second on Windows for a dozen keys
      t="$k"; k=""; while [ -n "$t" ]; do h="${t:0:1}"; t="${t:1}"
        case "$h" in [A-Z]) h="${up%%"$h"*}"; h="${lo:${#h}:1}" ;; esac; k="$k$h"; done ;;
    esac
    k="${k//-/_}"
    val="${val%%[[:space:]][#;]*}"; val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
    while [ "${val:0:1}" = '"' ]; do val="${val#\"}"; done
    while [ -n "$val" ] && [ "${val:${#val}-1}" = '"' ]; do val="${val%\"}"; done
    last="$k"
    case "$val" in *[[:cntrl:]]*) out="$out-$k$nl"; continue ;; esac   # a control character: the products drop the key
    case "$known" in *" $k "*) out="$out+$k=$val$nl" ;; esac   # only keys autopilot reads: the list stays short
  done < "$v"
  # Newest first: the last value of a key wins (as configparser), and a key whose last value went on to a continuation
  # line ("-key") is dropped; autopilot.conf's keys win; the order of the remaining lines is kept.
  local rev="" seen=" " emit=""
  while IFS= read -r ln; do [ -n "$ln" ] && rev="$ln$nl$rev"; done <<< "$out"
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    k="${ln#?}"; k="${k%%=*}"
    case "$seen" in *" $k "*) continue ;; esac
    seen="$seen$k "
    case "$ln" in -*) continue ;; esac
    case "$have" in *" $k "*) continue ;; esac
    [ "$k" = schedule ] && [ "$limits" = 1 ] && continue
    emit="${ln#+}$nl$emit"
  done <<< "$rev"
  printf '%s' "$emit"
}
digits() { R="${1//[!0-9]/}"; R="${R:0:12}"; if [ -n "$R" ]; then R="${R#"${R%%[!0]*}"}"; R="${R:-0}"; fi; }
mtime() {   # mtime <file> -> R: its modification time (epoch seconds), "" when unknown (GNU stat, then BSD stat)
  R="$(stat -c %Y "$1" 2>/dev/null)" || R=""
  case "$R" in ''|*[!0-9]*) R="$(stat -f %m "$1" 2>/dev/null)" || R="" ;; esac
  case "$R" in ''|*[!0-9]*) R="" ;; esac
}
q() {   # q <s> -> stdout: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" a="'" r=""
  while :; do
    case "$s" in *"$a"*) r="$r${s%%"$a"*}$a\\$a$a"; s="${s#*"$a"}" ;; *) printf '%s' "$a$r$s$a"; return ;; esac
  done
}
dur() {   # dur <seconds> -> R: "N min" or "H h M min"
  local s="$1"; [ "$s" -ge 0 ] 2>/dev/null || s=0
  if [ "$s" -lt 60 ]; then R="under a minute"; elif [ "$s" -lt 3600 ]; then R="$((s / 60)) min"; else R="$((s / 3600)) h $(((s % 3600) / 60)) min"; fi
}
hhmm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null || printf '%s' "$1"; }
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then now="$AUTOPILOT_TEST_NOW"; fi ;; esac

# ---- settings: stale_minutes, first occurrence wins (as the start reads it) ----
stale=30; seen=" "
if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"
    [ "$k" = stale_minutes ] || continue
    case "$seen" in *" $k "*) continue ;; esac
    seen="$seen$k "; n="${ln#*=}"; n="${n%%[.,]*}"; n="${n//[!0-9]/}"
    [ -n "$n" ] && stale="$n"
  done < <(confcat "$cfgdir")
fi
digits "$stale"; stale="${R:-30}"

out() {   # out <state> <sentence>: line 1 and line 2, then the recovery lines for silent and dead
  local hb="${hbsrc:--}" ha="${hbage:--}" la="${lsage:--}"
  printf 'state=%s session=%s mode=%s heartbeat=%s heartbeat_age=%s last_stop_age=%s stale_minutes=%s wait=%s\n' \
    "$1" "${owner:--}" "${fmode:-run}" "$hb" "$ha" "$la" "$stale" "${wait:--}"
  printf '%s\n' "$2"
  case "$1" in silent|dead)
    [ -n "$owner" ] && printf 'continue: cd %s && claude --resume %s\n' "$(q "$root")" "$owner"
    printf 'end: /autopilot:stop (in a Claude Code session started in %s)\n' "$(q "$root")" ;;
  esac
  exit 0
}
owner=""; fmode=""; hbsrc=""; hbage=""; lsage=""; wait=""
if [ -L "$root/.claude" ] || [ -L "$d" ] || [ -L "$flag" ]; then
  out off "autopilot: off here (a linked .claude, state folder or flag is never a run of this project; the hooks ignore it)."
fi
[ -f "$flag" ] || out off "autopilot: off (no flag in $root)."

i=0
while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do   # only session= and mode=: never the nonce
  i=$((i + 1)); ln="${ln%"$cr"}"; [ "$i" = 1 ] && ln="${ln#"$bom"}"
  case "$ln" in
    session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
    mode=*)    [ -z "$fmode" ] && { fmode="${ln#mode=}"; fmode="${fmode//[[:space:]]/}"; } ;;
  esac
done < "$flag"
case "$owner" in *[!A-Za-z0-9_-]*) owner="" ;; esac
[ "$fmode" = task ] || fmode=run
what="run"; [ "$fmode" = task ] && what="task"

# ---- heartbeat: the owner's transcript (the newest, if a resumed session left it in two project folders) ----
hbt=""
if [ -n "$owner" ]; then
  hbsrc=transcript
  if [ -d "$cfgdir/projects" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] && [ ! -L "$f" ] || continue
      mtime "$f"; [ -n "$R" ] && { [ -z "$hbt" ] || [ "$R" -gt "$hbt" ]; } && hbt="$R"
    done < <(find "$cfgdir/projects" -maxdepth 2 -type f -name "$owner.jsonl" 2>/dev/null | head -n 8)
  fi
else
  hbsrc=log
  if [ -f "$log" ] && [ ! -L "$log" ]; then mtime "$log"; hbt="$R"; fi
fi
[ -n "$hbt" ] && hbage=$((now - hbt)) && [ "$hbage" -lt 0 ] && hbage=0
if [ -f "$d/.stamp" ] && [ ! -L "$d/.stamp" ]; then mtime "$d/.stamp"; [ -n "$R" ] && lsage=$((now - R)) && [ "$lsage" -lt 0 ] && lsage=0; fi
who="session $owner"; [ -n "$owner" ] || who="a session that has not claimed it yet"

if [ "$stale" = 0 ]; then
  out alive "autopilot: on, $what of $who (stale_minutes=0: a run never counts as gone)."
fi
if [ -n "$hbage" ] && [ "$hbage" -lt $((stale * 60)) ]; then
  dur "$hbage"; out alive "autopilot: on, $what of $who, alive (last activity: $R ago)."
fi

# ---- a recorded wait: the 5-hour pause, or a task waiting for its user ----
reep='^[0-9]{1,12}$'; wnote=""
if [ "$fmode" != task ] && [ -f "$d/.paused" ] && [ ! -L "$d/.paused" ]; then
  pa=""; pb=""; read -r pa pb < "$d/.paused" 2>/dev/null || :; pb="${pb%"$cr"}"
  if [[ $pa =~ $reep ]] && [[ $pb =~ $reep ]] && [ $((10#$pa)) -gt "$now" ] && [ $((10#$pa)) -le $((now + 18000)) ]; then
    wait=paused; wnote="paused by the 5-hour limit until $(hhmm $((10#$pa))); it wakes up after the window resets"
  fi
fi
if [ "$fmode" = task ]; then
  tst=""
  if [ -f "$here/autopilot-task-lib.sh" ]; then
    # shellcheck source=autopilot-task-lib.sh
    t_status=""; . "$here/autopilot-task-lib.sh"; tk_read "$d/task.md"; tst="$t_status"
  elif [ -f "$d/task.md" ] && [ ! -L "$d/task.md" ]; then   # a copy without the library (the status line's): its header rule
    i=0
    while [ "$i" -lt 400 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in '#'*) break ;; [Ss][Tt][Aa][Tt][Uu][Ss]=*) tst="${ln#*=}"; tst="${tst//[[:space:]]/}"; break ;; esac
    done < "$d/task.md"
    case "$tst" in [Ww][Aa][Ii][Tt][Ii][Nn][Gg]) tst=waiting ;; [Bb][Ll][Oo][Cc][Kk][Ee][Dd]) tst=blocked ;; esac
  fi
  twait=0; case "$tst" in waiting|blocked) twait=1 ;; esac
  [ -f "$d/task-pending" ] && [ ! -L "$d/task-pending" ] && twait=1
  tend=""; twat=0; i=0
  if [ -f "$d/task-state" ] && [ ! -L "$d/task-state" ]; then
    while [ "$i" -lt 30 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in ended=*) tend="${ln#ended=}" ;; wait_at=*) digits "${ln#wait_at=}"; twat="${R:-0}" ;; esac
    done < "$d/task-state"
  fi
  if [ "$twait" = 1 ] && [ -z "$tend" ]; then
    if [ "$twat" -gt 0 ]; then
      [ "$twat" -le "$now" ] && [ $((now - twat)) -le 43200 ] && { wait=task; wnote="the task waits for its user since $(hhmm "$twat")"; }
    elif [ -n "$(find "$d/task.md" -maxdepth 0 -mmin -720 2>/dev/null)" ]; then
      wait=task; wnote="the task waits for its user"
    fi
  fi
fi

quiet="no activity for over $stale min"
[ -n "$hbage" ] && { dur "$hbage"; quiet="no activity for $R"; }
[ -z "$hbage" ] && [ -n "$owner" ] && quiet="no transcript of that session found"
if [ -n "$wait" ]; then
  out silent "autopilot: on, $what of $who, silent ($quiet) but $wnote. Fine if that session is still open; if it was closed, nothing will wake it."
fi
out dead "autopilot: the $what of $who looks dead ($quiet: crashed, closed or the computer restarted), but its flag is still on."
