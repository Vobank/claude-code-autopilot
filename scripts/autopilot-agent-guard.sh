#!/usr/bin/env bash
# claude-code-autopilot — agent guard (issue #45): while a run is on, caps how many agents a session has in flight at
# once and how deep agents launch agents.
# https://github.com/Vobank/claude-code-autopilot
#
# Hooks:  PreToolUse on Agent (Task in older Claude Code), no argument: may deny the launch;
#         SubagentStart, argument "start": records the agent as running; SubagentStop, argument "stop": records its end.
# Why:    a runaway fan-out, or a chain of agents launching agents, burns the usage limits within minutes (issue #45:
#         reports of 50+ levels and 1.2M tokens in 30 minutes); references/parallel.md caps lanes in prose only.
# Caps:   <config>/autopilot.conf (<config> = $CLAUDE_CONFIG_DIR or ~/.claude; the family profile does not set these),
#         read with the Stop hook's number rule (the digits of the integer part, leading zeros dropped: 08 is 8; the first
#         line of a key wins); 0 switches a cap off; no number means the default:
#           agents_inflight=12  agents of this session in flight at once
#           agent_depth=2       nesting: 1 = only the main session launches agents, 2 = main -> agent -> agent
# Depth:  the hook input names the calling agent (agent_id) but not its parent. Claude Code's own record of that agent,
#         <session folder>/subagents/agent-<agent_id>.meta.json beside the session's transcript, carries "spawnDepth"
#         (1: launched by the main session). That record is undocumented: where it is missing or has no spawnDepth the
#         depth is unknown and only the in-flight cap applies. A launch by the main session (no agent_id) is depth 1.
# In flight: <config>/autopilot-agents/<session id>, one line per event, appended (hooks running at once never lose a
#         line): "L <epoch>" a launch this guard let through, "S <epoch> <agent id>" a start, "E <epoch> <agent id>" an
#         end. In flight = agents started and not ended, plus the launches of the last 60 s beyond the starts of the last
#         60 s (parallel launches from one message, before they start). An agent may never report its end (it crashed,
#         the session was interrupted), so a start older than 6 hours never counts, and at the cap one whose transcript
#         (subagents/agent-<id>.jsonl) has been idle for 30 minutes does not either. Count and launch line are taken
#         under a lock (a file created with noclobber; one older than 5 s is broken; after 2 s without it the guard goes
#         on unlocked rather than deny), so parallel launches are counted one by one. Over 600 lines the file is
#         rewritten with what still counts. Files of sessions idle for 2 days are pruned when a new one is made.
# Model:  a launch whose "model" is Fable or Mythos (any case, any id containing the name) is denied: SKILL.md section 3
#         keeps them out of a run's agents (rules audit, #47).
# Scope:  only while a run is on (<project>/.claude/autopilot/on, not a link); otherwise silent, records nothing, except
#         the end of an agent in a session that already has a record (a run may end while its agents still work).
# Output: nothing (allow) or a PreToolUse deny with the reason; start and stop print nothing. Every part exits 0.
#         A cost cap, not a safety guard: it fails open. Only the flag guard fails closed (issue #42, "onFailure":
#         "block" in hooks/hooks.json); here a guard that cannot run lets the launch through, which costs tokens at
#         worst, while a broken cap that blocked every launch would stop all delegated work.
# Cost:   only on Agent launches and agent starts and ends; builtins, plus find when the cap is reached or a record is
#         made, and date on bash < 5.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

mode="${1:-pre}"
LC_ALL=C
cr=$'\r'
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 65536 x; do :; done; else cat >/dev/null 2>&1; fi; } 2>/dev/null
root="${CLAUDE_PROJECT_DIR:-$PWD}"; root="${root//\\//}"
flag="$root/.claude/autopilot/on"
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; sd="$cfg/autopilot-agents"
run=0; { [ -f "$flag" ] && [ ! -L "$flag" ]; } && run=1
case "$mode" in
  pre|start) [ "$run" = 1 ] || { drain; exit 0; } ;;
  stop) { [ -d "$sd" ] && [ ! -L "$sd" ]; } || { drain; exit 0; } ;;
  *) drain; exit 0 ;;
esac

# ---- the input: at most 256 KiB kept (an Agent prompt can be long), the rest drained ----
input=""
if [ ! -t 0 ] && { : 9<&0; } 2>/dev/null; then
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then IFS= read -r -N 262144 input && drain
  else IFS= read -r -d '' -n 262144 input && drain; fi
fi
# Fields are found by their structural form: inside a JSON string (a prompt) every quote is escaped, so text cannot fake them.
jid() { local re="\"$1\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9_-]{1,128})\""; R=""; [[ $input =~ $re ]] && R="${BASH_REMATCH[1]}"; }
jid session_id; sid="$R"
[ -n "$sid" ] || exit 0
jid agent_id; aid="$R"
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
sf="$sd/$sid"

# record <line>: append one event line, making the folder (and pruning other sessions' old files) the first time
record() {
  if [ ! -d "$sd" ]; then mkdir -p "$sd" 2>/dev/null || return 0; fi
  [ -L "$sd" ] && return 0
  if [ ! -e "$sf" ]; then find "$sd" -maxdepth 1 -type f -mtime +2 -exec rm -f {} + 2>/dev/null; fi
  [ -L "$sf" ] && return 0
  printf '%s\n' "$1" >> "$sf" 2>/dev/null
}

case "$mode" in
  start) [ -n "$aid" ] && record "S $now $aid"; exit 0 ;;
  stop) [ -n "$aid" ] && [ -f "$sf" ] && [ ! -L "$sf" ] && printf 'E %s %s\n' "$now" "$aid" >> "$sf" 2>/dev/null; exit 0 ;;
esac

# ---- PreToolUse ----
re='"tool_name"[[:space:]]*:[[:space:]]*"(Agent|Task)"'; [[ $input =~ $re ]] || exit 0

# The caps, read as the Stop hook reads its numbers
capn=12; capd=2; seen=" "; i=0; bom=$'\xef\xbb\xbf'
if [ -f "$cfg/autopilot.conf" ]; then
  while [ "$i" -lt 500 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; [ "$i" = 1 ] && ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"
    case "$k" in agents_inflight|agent_depth) ;; *) continue ;; esac
    case "$seen" in *" $k "*) continue ;; esac; seen="$seen$k "
    v="${v%%[.,]*}"; v="${v//[!0-9]/}"
    [ -n "$v" ] || continue
    v="${v#"${v%%[!0]*}"}"; v="${v:-0}"; [ "${#v}" -le 6 ] || v=999999   # a cap past any real fan-out is no cap
    if [ "$k" = agents_inflight ]; then capn="$v"; else capd="$v"; fi
  done < "$cfg/autopilot.conf"
fi
deny() {   # deny <reason> <key>: counted like the flag guard's denies (autopilot-denials.sh, the denial breaker)
  R=""; local lib="${BASH_SOURCE[0]%[/\\]*}/autopilot-denials.sh"
  # shellcheck source=autopilot-denials.sh
  [ -f "$lib" ] && { . "$lib" && denial_note "$root/.claude/autopilot" agent-guard "$2" run; } 2>/dev/null
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1$R"
  exit 0
}

# ---- the model: never Fable or Mythos for a run's agents (SKILL.md section 3; rules audit #47). The "model" key is
# matched in its structural form: inside the prompt string every quote is escaped, so text there cannot fake it.
re='"model"[[:space:]]*:[[:space:]]*"([^"\\]{1,64})"'
if [[ $input =~ $re ]]; then
  m="${BASH_REMATCH[1]}"; shopt -s nocasematch
  case "$m" in *fable*|*mythos*) shopt -u nocasematch
    deny "Autopilot agent guard: model $m is not for a run's agents (SKILL.md section 3: never Fable or Mythos for subagents). Launch it with model haiku, sonnet or opus - the cheapest that copes." agent-model ;;
  esac
  shopt -u nocasematch
fi

# The session's folder: the transcript sits beside it (<folder>.jsonl), or inside it for an agent's own transcript.
tp=""; re='"transcript_path"[[:space:]]*:[[:space:]]*"([^"]+)"'
[[ $input =~ $re ]] && [ "${#BASH_REMATCH[1]}" -le 4096 ] && { tp="${BASH_REMATCH[1]//\\\\//}"; case "$tp" in *\\*) tp="" ;; esac; }
subs=""
case "$tp" in
  */subagents/*.jsonl) subs="${tp%/*}" ;;
  *.jsonl) subs="${tp%.jsonl}/subagents" ;;
esac

# ---- depth: only an agent's own launch can go past the cap ----
if [ -n "$aid" ] && [ "$capd" -gt 0 ] && [ -n "$subs" ]; then
  dep=""
  for mf in "$subs/agent-$aid.meta.json" "$subs/$aid.meta.json"; do
    if [ -f "$mf" ] && [ ! -L "$mf" ]; then
      m=""; IFS= read -r -d '' -n 8192 m < "$mf" 2>/dev/null
      re='"spawnDepth"[[:space:]]*:[[:space:]]*([0-9]{1,4})[^0-9]'; [[ $m =~ $re ]] && dep="${BASH_REMATCH[1]}"
      break
    fi
  done
  if [ -n "$dep" ]; then
    dep=$((10#$dep))
    if [ $((dep + 1)) -gt "$capd" ]; then
      deny "Autopilot agent guard: you are an agent launched at depth $dep, so this agent would be level $((dep + 1)), past agent_depth=$capd in autopilot.conf. Do this step yourself, or finish and say in your answer what should be launched; the agent that launched you decides. Chains of agents launching agents are how a run burns its limits." agent-depth
    fi
  fi
fi
[ "$capn" -gt 0 ] || exit 0

# ---- in flight, under the lock ----
lock="$sf.lock"; held=0; tries=0; SECONDS=0
unlock() { [ "$held" = 1 ] && rm -f "$lock" 2>/dev/null; held=0; }
if [ -d "$sd" ] && [ ! -L "$sd" ]; then
  set -C
  while [ "$SECONDS" -lt 2 ]; do
    if [ ! -L "$lock" ] && { printf '%s\n' "$now" > "$lock"; } 2>/dev/null; then held=1; break; fi
    tries=$((tries + 1))
    if [ $((tries % 20)) = 1 ]; then   # a lock older than 5 s is stale (its holder died): break it
      lt=""; IFS= read -r -n 16 lt 2>/dev/null < "$lock"; lt="${lt//[!0-9]/}"   # (the lock may vanish meanwhile)
      t="${EPOCHSECONDS:-}"; [ -n "$t" ] || t="$(date +%s)"
      if [ -n "$lt" ] && [ $((t - 10#$lt)) -gt 5 ]; then rm -f "$lock" 2>/dev/null; continue; fi
    fi
    [ "$tries" -gt 2 ] && { sleep 0.02 2>/dev/null || :; }
  done
  set +C
fi
ends=" "; starts=""; nlines=0; rl=0; rls=""
if [ -f "$sf" ] && [ ! -L "$sf" ]; then
  while [ "$nlines" -lt 5000 ] && { IFS=' ' read -r k t a || [ -n "$k" ]; }; do
    nlines=$((nlines + 1)); a="${a%"$cr"}"; t="${t//[!0-9]/}"; t="${t:0:12}"; [ -n "$t" ] || continue
    t=$((10#$t))
    case "$k" in
      L) [ $((now - t)) -le 60 ] && { rl=$((rl + 1)); rls="$rls $t"; } ;;
      S) case "$a" in ''|*[!A-Za-z0-9_-]*) ;; *) starts="$starts$t:$a "; ends="${ends// $a / }" ;; esac ;;   # a resumed agent runs again
      E) ends="$ends$a " ;;
    esac
  done < "$sf"
fi
run_ids=""; running=0; rs=0
for e in $starts; do
  t="${e%%:*}"; a="${e#*:}"
  [ $((now - t)) -le 60 ] && rs=$((rs + 1))          # a start of the last minute answers one launch of the last minute
  case "$ends" in *" $a "*) continue ;; esac
  [ $((now - t)) -le 21600 ] || continue
  case " $run_ids " in *" $a "*) continue ;; esac   # a start recorded twice counts once
  run_ids="$run_ids $a"; running=$((running + 1))
done
pend=$((rl - rs)); [ "$pend" -ge 0 ] || pend=0
if [ $((running + pend)) -ge "$capn" ] && [ "$running" -gt 0 ] && [ -n "$subs" ] && [ -d "$subs" ]; then
  # at the cap: an agent whose transcript has been idle for 30 minutes most likely ended without a word
  act=" $(find "$subs" -maxdepth 1 -name 'agent-*.jsonl' -mmin -30 2>/dev/null | tr '\n' ' ')"
  for a in $run_ids; do
    if [ -f "$subs/agent-$a.jsonl" ]; then case "$act" in *"/agent-$a.jsonl "*) ;; *) running=$((running - 1)) ;; esac; fi
  done
fi
inf=$((running + pend))
if [ "$inf" -ge "$capn" ]; then
  unlock
  deny "Autopilot agent guard: $inf agents of this session are already in flight (the cap is agents_inflight=$capn in autopilot.conf). Wait for one to finish - its notice arrives by itself - or do this step yourself, then launch. A runaway fan-out burns the usage limits; raise the cap only if the user asks." agents-inflight
fi
record "L $now"
# Compaction, rarely: keep only what still counts (open starts of the last 6 hours, launches of the last minute)
if [ "$nlines" -gt 600 ] && [ "$held" = 1 ]; then
  tmpf="$sf.tmp.$$"
  if { for e in $starts; do t="${e%%:*}"; a="${e#*:}"
         case "$ends" in *" $a "*) continue ;; esac
         [ $((now - t)) -le 21600 ] && printf 'S %s %s\n' "$t" "$a"
       done
       for t in $rls; do printf 'L %s\n' "$t"; done
       printf 'L %s\n' "$now"; } > "$tmpf" 2>/dev/null && mv -f "$tmpf" "$sf" 2>/dev/null; then :; else rm -f "$tmpf" 2>/dev/null; fi
fi
unlock
exit 0
