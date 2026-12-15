#!/usr/bin/env bash
# claude-code-autopilot — in-turn loop detector: the same tool call with the same input, repeated (PostToolUse, every
# tool; plugin installs).
# https://github.com/Vobank/claude-code-autopilot
#
# Why: the Stop hook sees only the ends of turns, so a loop inside one long turn (the same call, dozens of times) is
# invisible to idle_limit and to autopilot-churn.sh. This hook keeps a short ring of the run's recent calls as hashes
# and counts how often the current call occurs in it.
# Scope: only while this project's flag .claude/autopilot/on exists (a regular file, no link in .claude or
# .claude/autopilot); otherwise stdin is drained and the script exits (bash 4+: no fork).
# Ring: .claude/autopilot/.loop, rewritten whole on every recorded call (under 4 KB; never through a link):
#   loop1 <nudge on|off> <max K> <its tool> <incidents> <notes sent>   the header; the start script writes it fresh
#                                                                      at every run start (that is the reset)
#   w <key> ...       keys that reached the warn threshold (an incident each; at most 8 kept, newest last)
#   s <key> ...       keys that got the strong note (at most 8)
#   <key> <tool>      the last 20 recorded calls, oldest first
# Key: a hash of session_id + agent_id + tool_name + tool_input, where tool_input is the event text after "tool_input"
#   up to the first "tool_response", "tool_use_id" or "duration_ms" key. The event is read up to 64 KiB (the rest is
#   drained). The hash is a 32-bit FNV-1a in bash builtins (no fork: a cksum fork cost ~100 ms on Windows) over the
#   whole text up to 512 bytes; over a longer text, over its first and last 192 bytes and 128 bytes sampled evenly
#   between them. The key carries the full length too. So two long inputs of the same length that differ only between
#   the samples (or past the 64 KiB read) count as the same call: rare, and such near-identical retries look like a
#   loop anyway.
# Counting (always on, record only): K = how many of the last 20 recorded calls have this call's key. The highest K of
#   the run and its tool, the incidents (a key reaching K >= 8 that was not counted yet) and the notes sent are kept for
#   the review packet (autopilot-report.sh: "Repeated tool calls: max K× (tool)").
# Nudge (loop_nudge=on in autopilot.conf, read by the start script at run start; default off; not measured in Arena):
#   at an incident, PostToolUse additionalContext tells the model it made the same call K times and should step back;
#   at K >= 16, once per key, a stronger note. Otherwise, and always with loop_nudge off, it prints nothing.
# Polling is exempt (neither counted nor put into the ring):
#   - the tools Monitor, TaskOutput, BashOutput, TaskList, TaskGet;
#   - MCP tools whose action (the part after the last "__") starts with "wait" or ends with "status";
#   - Bash/PowerShell commands that sleep anywhere in their first 300 characters ("sleep " or Start-Sleep), or that
#     start, after an optional leading `cd <dir> &&` or `cd <dir>;`, with: gh run view|watch|list, gh pr checks|view|
#     status, git status, git fetch, tail, ps, jobs, Get-Job, Receive-Job, Wait-Job.
# Always exits 0; failures are ignored. Two calls finishing at once (parallel tools) may lose one entry: the ring is
#   advice, not an audit.
# Cost: no flag: bash start-up plus a test (stdin drained with builtins on bash 4+). Recording: builtins only, at most
#   about 520 bytes hashed and a ring of 20 lines read and rewritten.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows. External commands: cat (bash 3.2 only, to
#   drain stdin).
LC_ALL=C
set -f
W=20; WARN=8; STRONG=16; nl=$'\n'
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 262144 x; do :; done; else cat >/dev/null 2>&1; fi; } 2>/dev/null
root="${CLAUDE_PROJECT_DIR:-$PWD}"; root="${root//\\//}"
d="$root/.claude/autopilot"; ring="$d/.loop"
{ [ -f "$d/on" ] && [ ! -L "$d/on" ] && [ ! -L "$d" ] && [ ! -L "$root/.claude" ] && [ ! -L "$ring" ]; } || { drain; exit 0; }

# ---- the event, bounded: 64 KiB kept, the rest drained (Claude Code counts an unread stdin as a failed hook) ----
input=""
# a closed stdin must not be read: its pipe would take fd 0 and the reader wait on itself (bash 3.2 hung)
if [ ! -t 0 ] && { : 9<&0; } 2>/dev/null; then
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then IFS= read -r -N 65536 input && drain
  else IFS= read -r -d '' -n 65536 input && drain; fi
fi 2>/dev/null
h="${input:0:8192}"
jstr() { local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]{0,200})\""; R=""; [[ $h =~ $re ]] && R="${BASH_REMATCH[1]}"; }
jstr tool_name; tool="${R//[!A-Za-z0-9_.-]/}"; tool="${tool:0:64}"
[ -n "$tool" ] || exit 0

# ---- polling is exempt ----
case "$tool" in
  Monitor|TaskOutput|BashOutput|TaskList|TaskGet) exit 0 ;;
  mcp__*__*) act="${tool##*__}"; case "$act" in wait*|*status) exit 0 ;; esac ;;
esac
k='"tool_input"'; t="${input%%"$k"*}"; [ "$t" != "$input" ] || exit 0
ti="${input:${#t}+${#k}}"; input=""
ti="${ti%%\"tool_response\"*}"; ti="${ti%%\"tool_use_id\"*}"; ti="${ti%%\"duration_ms\"*}"
case "$tool" in Bash|PowerShell)
  k='"command"'; t="${ti%%"$k"*}"
  if [ "$t" != "$ti" ]; then
    c="${ti:${#t}+${#k}:320}"; c="${c#"${c%%[!:[:space:]]*}"}"; c="${c#\"}"; c="${c:0:300}"
    c="${c//\\\\/__}"; c="${c//\\\"/__}"; c="${c%%\"*}"   # the command string only: escapes masked, cut at its closing quote
    case "$c" in *"sleep "*|*[Ss]tart-[Ss]leep*) exit 0 ;; esac
    case "$c" in "cd "*|"Set-Location "*)   # a leading cd: judge what follows it
      x="${c%%[;&]*}"; if [ "$x" != "$c" ]; then c="${c:${#x}}"; c="${c#;}"; c="${c#&&}"; c="${c#"${c%%[![:space:]]*}"}"; fi ;;
    esac
    case "$c" in
      "gh run view"*|"gh run watch"*|"gh run list"*|"gh pr checks"*|"gh pr view"*|"gh pr status"*|"git status"*|"git fetch"*|"tail "*|ps|"ps "*|jobs|"jobs "*|Get-Job*|Receive-Job*|Wait-Job*) exit 0 ;;
    esac
  fi ;;
esac

# ---- the key ----
jstr session_id; sid="$R"; jstr agent_id; aid="$R"
txt="$sid $aid $tool $ti"; ti=""; n=${#txt}
if [ "$n" -le 512 ]; then s="$txt"
else   # a long input: its first and last 192 bytes and 128 bytes sampled evenly between them (no fork)
  s="${txt:0:192}"; step=$(( (n - 384) / 128 )); [ "$step" -ge 1 ] || step=1; i=192; j=0
  while [ "$j" -lt 128 ] && [ "$i" -lt $((n - 192)) ]; do s="$s${txt:i:1}"; i=$((i + step)); j=$((j + 1)); done
  s="$s${txt:n-192}"
fi
txt=""; m=${#s}; s="$s   "; hv=2166136261; i=0
while [ "$i" -lt "$m" ]; do   # 32-bit FNV-1a, four bytes per printf
  # shellcheck disable=SC2089  # the leading ' is printf's "character code" form, not quoting
  printf -v x '%d %d %d %d' "'${s:i:1}" "'${s:i+1:1}" "'${s:i+2:1}" "'${s:i+3:1}"
  # shellcheck disable=SC2086,SC2090  # four numbers, split on purpose (globbing is off)
  set -- $x
  hv=$(( ((hv ^ ($1 & 255)) * 16777619) & 4294967295 )); hv=$(( ((hv ^ ($2 & 255)) * 16777619) & 4294967295 ))
  hv=$(( ((hv ^ ($3 & 255)) * 16777619) & 4294967295 )); hv=$(( ((hv ^ ($4 & 255)) * 16777619) & 4294967295 ))
  i=$((i + 4))
done
key="f$hv-$n"; s=""

# ---- the ring ----
nudge=off; max=0; mtool=-; inc=0; notes=0; wl=""; sl=""; keys=(); tools=(); i=0
if [ -f "$ring" ]; then
  while [ "$i" -lt 64 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln:0:200}"
    case "$ln" in
      "loop1 "*) # shellcheck disable=SC2086
                 set -- $ln; nudge="${2:-off}"; max="${3:-0}"; mtool="${4:--}"; inc="${5:-0}"; notes="${6:-0}" ;;
      "w "*) wl="${ln#w }"; wl="${wl//[!a-z0-9 -]/}" ;;
      "s "*) sl="${ln#s }"; sl="${sl//[!a-z0-9 -]/}" ;;
      f[0-9]*" "*) keys[${#keys[@]}]="${ln%% *}"; x="${ln#* }"; tools[${#tools[@]}]="${x//[!A-Za-z0-9_.-]/}" ;;
    esac
  done < "$ring" 2>/dev/null
fi
[ "$nudge" = on ] || nudge=off
case "$max" in ''|*[!0-9]*) max=0 ;; esac; max=$((10#${max:0:6}))
case "$inc" in ''|*[!0-9]*) inc=0 ;; esac; inc=$((10#${inc:0:6}))
case "$notes" in ''|*[!0-9]*) notes=0 ;; esac; notes=$((10#${notes:0:6}))
mtool="${mtool//[!A-Za-z0-9_.-]/}"; mtool="${mtool:0:64}"; [ -n "$mtool" ] || mtool=-
keys[${#keys[@]}]="$key"; tools[${#tools[@]}]="$tool"
first=$(( ${#keys[@]} - W )); [ "$first" -ge 0 ] || first=0
cnt=0; nr=0; i=$first
while [ "$i" -lt "${#keys[@]}" ]; do [ "${keys[i]}" = "$key" ] && cnt=$((cnt + 1)); nr=$((nr + 1)); i=$((i + 1)); done
[ "$cnt" -gt "$max" ] && { max="$cnt"; mtool="$tool"; }
lastn() {   # lastn <list> <item>: R = the list with the item appended, at most 8 entries
  # shellcheck disable=SC2086
  set -- $1 "$2"; while [ $# -gt 8 ]; do shift; done; R="$*"
}
msg=""
if [ "$cnt" -ge "$WARN" ]; then
  case " $wl " in *" $key "*) ;; *)
    inc=$((inc + 1)); lastn "$wl" "$key"; wl="$R"
    [ "$nudge" = on ] && msg="Autopilot loop check: you have made the same $tool call with the same input $cnt times in your last $nr tool calls. Repeating it will not change the result. Step back: re-read the last error or output, change the approach (another command, a smaller step, check the assumption that failed), or park the item in the log and move on to the next one." ;;
  esac
fi
if [ "$cnt" -ge "$STRONG" ]; then
  case " $sl " in *" $key "*) ;; *)
    lastn "$sl" "$key"; sl="$R"
    [ "$nudge" = on ] && msg="Autopilot loop check, second and last note: the same $tool call with the same input, $cnt times in your last $nr tool calls. Stop repeating it now. Write in the log what you tried and why it failed, move the item to Stuck if no different approach is left, and continue with the next open plan item." ;;
  esac
fi
[ -n "$msg" ] && notes=$((notes + 1))
out="loop1 $nudge $max $mtool $inc $notes$nl"
[ -n "$wl" ] && out="${out}w $wl$nl"
[ -n "$sl" ] && out="${out}s $sl$nl"
i=$first; while [ "$i" -lt "${#keys[@]}" ]; do out="$out${keys[i]} ${tools[i]:--}$nl"; i=$((i + 1)); done
[ -L "$ring" ] || printf '%s' "$out" > "$ring" 2>/dev/null
[ -n "$msg" ] && printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$msg"
exit 0
