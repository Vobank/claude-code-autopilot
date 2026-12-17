#!/usr/bin/env bash
# claude-code-autopilot — denial counter and circuit breaker for Autopilot's own PreToolUse guards (issue #55).
# https://github.com/Vobank/claude-code-autopilot
#
# Sourced by a guard ONLY on its deny path (never on the hot path of an allowed call): the flag guard
# (autopilot-flag-guard.sh) and the task gate (autopilot-task-gate.sh). The taint guard (autopilot-taint.sh check) never
# denies (it asks: the user decides, and a hook cannot see their answer), so it records nothing here.
#   denial_note <state dir> <guard> <reason key> <run|task>
#       Counts one denial: appends "<epoch> <guard> <key>" to <state dir>/.denials (at most $DEN_CAP lines; past that
#       nothing more is written and the count reads "200+"; a deny reads the whole file, about 30 ms at 200 lines in
#       Git Bash). Sets R to "" or, with denial_breaker=on in <config>/autopilot.conf (<config> = $CLAUDE_CONFIG_DIR
#       or ~/.claude; the family profile is not read for this key) and the breaker tripped, to one sentence (leading
#       space) the guard appends to its deny reason. The deny stays a deny either way: nothing here allows a call.
#       Tripped: $DEN_ROW denials in a row (no other denial between them) with the same guard and reason key, each at
#       most $DEN_WIN seconds old, or $DEN_MAX denials in this run. A PreToolUse hook does not see allowed calls without
#       a write on every call (the hot path), so "in a row" counts denials only, inside the time window.
#       Keys that already tell the model to wait or stop (the task gate's paused, waiting, ended, stop, time, budget,
#       lock-busy) are counted but never trip the breaker or add the sentence.
#       On the first trip of a run it creates <state dir>/.denials-trip, unless .denials-told exists: the Stop hook
#       reminds once (and writes .denials-told).
#   denial_summary <state dir>   -> R: "0", or "N (guard n, guard n)" (e.g. "3 (flag-guard 2, task-gate 1)")
#   bash autopilot-denials.sh summary [project dir]   prints "guard denials: <denial_summary>"
# Never through a link: nothing is read or written when the state folder or its .claude parent is a link, and the
# counter file is left alone when it is a link or not a regular file. Builtins only (read, printf), except one `date`
# on bash < 5 (no EPOCHSECONDS). A run start (autopilot-start.sh, autopilot-task-start.sh) removes .denials,
# .denials-trip and .denials-told.
# Compat: bash 3.2+ (no associative arrays), Git Bash on Windows.
DEN_CAP=200; DEN_ROW=3; DEN_MAX=20; DEN_WIN=600

den_safe() {   # den_safe <state dir>: 0 when the folder is real (no link on it or its .claude parent)
  [ -d "$1" ] && [ ! -L "$1" ] && [ ! -L "${1%/*}" ]
}
den_exempt() {   # den_exempt <key>: 0 for keys that already say wait or stop
  case "$1" in paused|waiting|ended|stop|time|budget|lock-busy) return 0 ;; esac
  return 1
}
den_on() {   # den_on: 0 when autopilot.conf says denial_breaker=on (the first such line wins)
  local cf="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot.conf" ln k v i=0 bom=$'\xef\xbb\xbf'
  [ -f "$cf" ] || return 1
  while [ "$i" -lt 400 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; [ "$k" = denial_breaker ] || continue
    v="${ln#*=}"; v="${v//[[:space:]]/}"
    case "$v" in [Oo][Nn]|1|[Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]) return 0 ;; *) return 1 ;; esac
  done < "$cf" 2>/dev/null
  return 1
}
denial_note() {   # denial_note <state dir> <guard> <reason key> <run|task> -> R
  R=""
  local dd="$1" g="$2" k="$3" m="${4:-run}" f t gg kk n=0 nb=0 st=0 now why
  g="${g//[!A-Za-z0-9_-]/}"; g="${g:0:24}"; k="${k//[!A-Za-z0-9_-]/}"; k="${k:0:32}"; [ -n "$k" ] || k=other
  [ -n "$g" ] && den_safe "$dd" || return 0
  f="$dd/.denials"
  { [ -L "$f" ] || { [ -e "$f" ] && [ ! -f "$f" ]; }; } && return 0
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  if [ -f "$f" ]; then
    while [ "$n" -lt "$DEN_CAP" ] && { IFS=' ' read -r -n 128 t gg kk _ || [ -n "$t" ]; }; do
      n=$((n + 1)); den_exempt "$kk" && continue
      nb=$((nb + 1)); t="${t//[!0-9]/}"; t="${t:0:12}"
      if [ "$gg" = "$g" ] && [ "$kk" = "$k" ] && [ -n "$t" ] && [ $((10#$t)) -ge $((now - DEN_WIN)) ]; then st=$((st + 1)); else st=0; fi
    done < "$f"
  fi
  [ "$n" -lt "$DEN_CAP" ] && { printf '%s %s %s\n' "$now" "$g" "$k" >> "$f"; } 2>/dev/null
  den_exempt "$k" && return 0
  st=$((st + 1)); nb=$((nb + 1))
  [ "$st" -ge "$DEN_ROW" ] || [ "$nb" -ge "$DEN_MAX" ] || return 0
  den_on || return 0
  if [ "$st" -ge "$DEN_ROW" ]; then why="this is denial $st in a row for the same reason"; else why="this run has had $nb guard denials"; fi
  if [ "$m" = task ]; then
    R=" Denial breaker: $why. Do not retry variants of this step: if the task cannot go on without it, set status=waiting in task.md and tell the user what is blocked; otherwise go on with another step."
  else
    R=" Denial breaker: $why. Do not retry variants of this step: park the item (write it under Stuck in the autopilot log, .autopilot/log.md (or .claude/autopilot/log.md in a run that started there): what you tried and why the guard refused it) and move on to the next plan item."
  fi
  { [ -e "$dd/.denials-trip" ] || [ -L "$dd/.denials-trip" ] || [ -e "$dd/.denials-told" ] || [ -L "$dd/.denials-told" ]; } \
    || { : > "$dd/.denials-trip"; } 2>/dev/null
  return 0
}
denial_summary() {   # denial_summary <state dir> -> R
  R=0
  local f="$1/.denials" t gg kk n=0 i j=0 out=""
  local -a gn gc; gn=(); gc=()
  den_safe "$1" && [ -f "$f" ] && [ ! -L "$f" ] || return 0
  while [ "$n" -lt "$DEN_CAP" ] && { IFS=' ' read -r -n 128 t gg kk _ || [ -n "$t" ]; }; do
    n=$((n + 1)); gg="${gg//[!A-Za-z0-9_-]/}"; gg="${gg:0:24}"; [ -n "$gg" ] || gg=other
    i=0; while [ "$i" -lt "$j" ] && [ "${gn[i]}" != "$gg" ]; do i=$((i + 1)); done
    if [ "$i" = "$j" ]; then [ "$j" -lt 8 ] || continue; gn[j]="$gg"; gc[j]=0; j=$((j + 1)); fi
    gc[i]=$((gc[i] + 1))
  done < "$f"
  [ "$n" -gt 0 ] || return 0
  i=0; while [ "$i" -lt "$j" ]; do out="${out:+$out, }${gn[i]} ${gc[i]}"; i=$((i + 1)); done
  R="$n"; [ "$n" -lt "$DEN_CAP" ] || R="$n+"
  R="$R ($out)"
}
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    summary)
      r="${2:-${CLAUDE_PROJECT_DIR:-$PWD}}"; r="${r//\\//}"; r="${r%/}"
      denial_summary "$r/.claude/autopilot"; printf 'guard denials: %s\n' "$R" ;;
    *) echo "usage: autopilot-denials.sh summary [project dir]" >&2; exit 2 ;;
  esac
fi
