#!/usr/bin/env bash
# Tests of the agent guard (scripts/autopilot-agent-guard.sh, issue #45): the in-flight cap (agents_inflight) and the
# depth cap (agent_depth) on Agent/Task launches, and the SubagentStart/SubagentStop records. Sourced by tests/run.sh
# (uses ok/bad, ROOT, REPO, SH, PY) or run alone. Every variable and helper of its own starts with ag/AG, so the
# suite's names stay as they are.
# shellcheck shell=bash disable=SC2015,SC2016
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
AGSH="${SH:-${TEST_BASH:-bash}}"
AGPY="${PY:-}"
if [ -z "$AGPY" ]; then for agc in python3 python; do if "$agc" -c 'import json' >/dev/null 2>&1; then AGPY="$agc"; break; fi; done; fi
echo
echo "Agent guard (autopilot-agent-guard.sh: in-flight and depth caps on agent launches)"
AGG="$REPO/scripts/autopilot-agent-guard.sh"; AGB="$ROOT/agentguard"; agn=0
# agcase: a project with a run flag, an empty config folder, a session transcript beside its subagents folder.
# AGP project, AGH config folder, AGT transcript, AGS subagents folder, AGD record folder, AGF the record of session s1
agcase() {
  agn=$((agn + 1)); AGP="$AGB/p$agn"; AGH="$AGB/h$agn/.claude"; AGT="$AGB/t$agn/s1.jsonl"; AGS="$AGB/t$agn/s1/subagents"
  AGD="$AGH/autopilot-agents"; AGF="$AGD/s1"
  mkdir -p "$AGP/.claude/autopilot" "$AGH" "$AGS"; : > "$AGT"; printf 'session=s1\nnonce=abcdefghijkl\n' > "$AGP/.claude/autopilot/on"
}
agconf() { printf '%s\n' "$@" > "$AGH/autopilot.conf"; }
agrec() { mkdir -p "$AGD"; printf '%s\n' "$@" > "$AGF"; }   # agrec <line>...: the record of s1, written directly
agrun() { AGO="$(printf '%s' "$1" | HOME="$AGB/home" CLAUDE_CONFIG_DIR="$AGH" CLAUDE_PROJECT_DIR="$AGP" "$AGSH" "$AGG" ${2:+"$2"} 2>&1)"; AGRC=$?; }
# agpre [agent id] [tool] [transcript]: a PreToolUse launch (from that agent, or from the main session)
agpre() {
  local aj=""; [ -n "${1:-}" ] && aj=",\"agent_id\":\"$1\",\"agent_type\":\"general-purpose\""
  agrun "{\"session_id\":\"s1\",\"transcript_path\":\"${3:-$AGT}\",\"cwd\":\"$AGP\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"${2:-Agent}\",\"tool_input\":{\"description\":\"lane\",\"prompt\":\"say \\\"agent_id\\\":\\\"zz\\\" and work\"}$aj}"
}
agev() { agrun "{\"session_id\":\"${3:-s1}\",\"transcript_path\":\"$AGT\",\"hook_event_name\":\"x\",\"agent_id\":\"$2\",\"agent_type\":\"general-purpose\"}" "$1"; }   # agev start|stop <id> [session]
agdeny() { case "$AGO" in *'"permissionDecision":"deny"'*) return 0 ;; *) return 1 ;; esac; }
agjson() { [ -z "$AGPY" ] && { case "$AGO" in '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"'*'"}}') return 0 ;; *) return 1 ;; esac; }; printf '%s' "$AGO" | "$AGPY" -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; assert d["hookEventName"]=="PreToolUse" and d["permissionDecision"]=="deny"' 2>/dev/null; }
aglink() { MSYS=winsymlinks:nativestrict ln -s "$1" "$2" 2>/dev/null || MSYS=winsymlinks:lnk ln -s "$1" "$2" 2>/dev/null; [ -L "$2" ]; }
agnow="$(date +%s)"; ago=$((agnow - 100))

# --- no run: silent, nothing recorded
agcase; rm -f "$AGP/.claude/autopilot/on"; agpre; agev start a1
[ -z "$AGO" ] && [ "$AGRC" = 0 ] && [ ! -e "$AGD" ] && ok "no run: silent, records nothing (launch and start)" || bad "no run" "$AGRC: $AGO; $(ls "$AGD" 2>&1)"

# --- a launch under the cap is allowed and recorded; a start is recorded with its agent id
agcase; agpre
[ -z "$AGO" ] && [ "$AGRC" = 0 ] && grep -q "^L [0-9][0-9]*\$" "$AGF" 2>/dev/null && ok "a launch under the cap: allowed, the L line recorded" || bad "launch allowed" "$AGRC: $AGO; $(cat "$AGF" 2>&1)"
agev start a1
grep -q '^S [0-9][0-9]* a1$' "$AGF" && [ -z "$AGO" ] && ok "SubagentStart: the S line with the agent id, no output" || bad "start record" "$AGO; $(cat "$AGF")"
agev stop a1
grep -q '^E [0-9][0-9]* a1$' "$AGF" && [ -z "$AGO" ] && ok "SubagentStop: the E line, no output" || bad "stop record" "$AGO; $(cat "$AGF")"
agpre; [ -z "$AGO" ] && [ "$(grep -c . "$AGF")" = 4 ] && ok "a second launch by the main session: allowed and recorded" || bad "main launch" "$AGO"
agpre "" Bash; [ -z "$AGO" ] && [ "$(grep -c . "$AGF")" = 4 ] && ok "a non-Agent tool is ignored (nothing recorded)" || bad "non-Agent" "$AGO; $(cat "$AGF")"
agpre "" Task; [ -z "$AGO" ] && [ "$(grep -c '^L' "$AGF")" = 3 ] && ok "Task (older Claude Code) counts as a launch" || bad "Task" "$AGO; $(cat "$AGF")"

# --- the in-flight cap
agcase; agconf 'agents_inflight=2'; agrec "S $ago a1" "S $ago a2"; agpre
agdeny && agjson && case "$AGO" in *"2 agents of this session are already in flight"*"agents_inflight=2"*"Wait for one to finish"*"do this step yourself"*) true ;; *) false ;; esac \
  && ok "at the in-flight cap: deny, with the count, the key and what to do" || bad "in-flight deny" "$AGO"
[ "$(grep -c '^L' "$AGF")" = 0 ] && ok "a denied launch is not recorded" || bad "denied L" "$(cat "$AGF")"
agev stop a1; agpre
[ -z "$AGO" ] && ok "an ended agent frees its slot" || bad "end frees" "$AGO"
agrec "S $ago a1" "S $ago a1" "S $ago a2" "E $ago a2"; agpre
[ -z "$AGO" ] && ok "a start recorded twice counts once" || bad "double start" "$AGO"

# --- parallel launches of the last 60 s count until their agents start
agcase; agconf 'agents_inflight=2'; agpre; agpre; agpre
agdeny && [ "$(grep -c '^L' "$AGF")" = 2 ] && ok "two launches of the last minute fill a cap of 2 before their agents start" || bad "parallel launches" "$AGO; $(cat "$AGF")"
agrec "L $agnow" "L $agnow" "S $agnow a1"; agpre
agdeny && ok "a start answers one launch: running 1 + pending 1 = 2 is the cap" || bad "start answers launch" "$AGO"
agconf 'agents_inflight=3'; agpre
[ -z "$AGO" ] && ok "the same under a cap of 3: allowed" || bad "cap 3" "$AGO"
agconf 'agents_inflight=2'; agrec "L $((agnow - 120))" "L $((agnow - 120))" "L $((agnow - 120))"; agpre
[ -z "$AGO" ] && ok "launches older than a minute without a start no longer count" || bad "old launches" "$AGO"

# --- lost ends: a start older than 6 hours, and (at the cap) an agent whose transcript is idle for 30 minutes
agcase; agconf 'agents_inflight=2'; agrec "S $((agnow - 22000)) a1" "S $((agnow - 22000)) a2"; agpre
[ -z "$AGO" ] && ok "a start older than 6 hours is not counted" || bad "6 h" "$AGO"
agrec "S $ago a1" "S $ago a2"; : > "$AGS/agent-a1.jsonl"; : > "$AGS/agent-a2.jsonl"; agpre
agdeny && ok "at the cap with both transcripts active: deny" || bad "active transcripts" "$AGO"
touch -t 202001010000 "$AGS/agent-a1.jsonl"; agpre
[ -z "$AGO" ] && ok "at the cap, an agent whose transcript is idle for 30 minutes is not counted" || bad "idle transcript" "$AGO"

# --- depth: from the agent's meta record beside the session transcript
agcase; printf '{"agentType":"general-purpose","spawnDepth":2,"finished":false}' > "$AGS/agent-b2.meta.json"
printf '{"agentType":"general-purpose","spawnDepth":1}\n' > "$AGS/agent-b1.meta.json"
agpre b2
agdeny && agjson && case "$AGO" in *"launched at depth 2"*"level 3"*"agent_depth=2"*"Do this step yourself"*) true ;; *) false ;; esac \
  && ok "depth: an agent at depth 2 may not launch (agent_depth=2), with the reason" || bad "depth deny" "$AGO"
[ ! -e "$AGF" ] && ok "a depth deny records nothing" || bad "depth deny record" "$(cat "$AGF")"
agpre b1; [ -z "$AGO" ] && ok "depth: an agent at depth 1 may launch (level 2)" || bad "depth 1" "$AGO"
agpre b2 Agent "$AGS/agent-b2.jsonl"
agdeny && ok "depth: the agent's own transcript path finds the same subagents folder" || bad "depth own transcript" "$AGO"
agconf 'agent_depth=3'; agpre b2; [ -z "$AGO" ] && ok "depth: agent_depth=3 lets depth 2 launch" || bad "depth 3" "$AGO"
agconf 'agent_depth=0'; agpre b2; [ -z "$AGO" ] && ok "depth: agent_depth=0 switches the depth cap off" || bad "depth off" "$AGO"
agconf 'agent_depth=1'; agpre b1; agdeny && ok "depth: agent_depth=1 keeps launches to the main session" || bad "depth 1 cap" "$AGO"
agconf 'agents_inflight=1'; agrec "S $ago a1"; agpre b9
agdeny && case "$AGO" in *"in flight"*) true ;; *) false ;; esac && ok "unknown depth (no meta record): only the in-flight cap applies" || bad "unknown depth" "$AGO"
agrec "E $ago a1"; agpre b9; [ -z "$AGO" ] && ok "unknown depth under the in-flight cap: allowed" || bad "unknown depth allowed" "$AGO"

# --- the caps from autopilot.conf
agcase; agrec "S $ago a1" "S $ago a2" "S $ago a3"
agconf 'agents_inflight=0'; agpre; [ -z "$AGO" ] && ok "conf: agents_inflight=0 switches the in-flight cap off" || bad "inflight off" "$AGO"
agrec "S $ago a1" "S $ago a2" "S $ago a3"
agconf 'agents_inflight=003'; agpre; agdeny && ok "conf: leading zeros (003 is 3)" || bad "leading zeros" "$AGO"
agconf 'agents_inflight=3' 'agents_inflight=50'; agpre; agdeny && ok "conf: the first line of a key wins" || bad "first wins" "$AGO"
agconf '# caps' 'agents_inflight = 3  # three' 'agent_depth=2'; agpre; agdeny && ok "conf: spaces and an inline comment" || bad "conf spaces" "$AGO"
printf '\357\273\277agents_inflight=3\r\n' > "$AGH/autopilot.conf"; agpre; agdeny && ok "conf: a BOM and CRLF line" || bad "conf bom" "$AGO"
agconf 'agents_inflight=many'; agpre; [ -z "$AGO" ] && ok "conf: no number keeps the default (12)" || bad "conf default" "$AGO"

# --- links, other sessions, compaction
agcase; mkdir -p "$AGB/elsewhere$agn"
if aglink "$AGB/elsewhere$agn" "$AGD"; then
  agpre; agev start a1
  [ -z "$AGO" ] && [ -z "$(ls -A "$AGB/elsewhere$agn")" ] && ok "a linked record folder: allowed, nothing written through it" || bad "linked folder" "$AGO; $(ls -A "$AGB/elsewhere$agn")"
else ok "a linked record folder: skipped (no symlinks here)"; fi
agcase; mkdir -p "$AGD"; agev stop a1 s2
[ -z "$AGO" ] && [ -z "$(ls -A "$AGD")" ] && ok "stop for a session without a record does nothing" || bad "stop no record" "$AGO; $(ls -A "$AGD")"
agrec "S $ago a1"; rm -f "$AGP/.claude/autopilot/on"; agev stop a1
grep -q '^E [0-9]* a1$' "$AGF" && ok "stop after the run ended still records the end in an existing record" || bad "stop after run" "$(cat "$AGF")"
agcase; mkdir -p "$AGD"
{ for agi in $(seq 1 300); do printf 'S %s c%s\nE %s c%s\n' "$ago" "$agi" "$ago" "$agi"; done
  printf 'S %s a1\nS %s a2\nS %s a3\nL %s\nS %s old\n' "$ago" "$ago" "$ago" "$((agnow - 500))" "$((agnow - 22000))"; } > "$AGF.tmp"
mv "$AGF.tmp" "$AGF"; agpre
agl="$(grep -c . "$AGF")"
[ -z "$AGO" ] && [ "$agl" = 4 ] && grep -q "^S $ago a1\$" "$AGF" && grep -q "^S $ago a3\$" "$AGF" && [ "$(grep -c '^L' "$AGF")" = 1 ] && ! grep -q '^E\|old\|c1' "$AGF" \
  && ok "over 600 lines the record is compacted to the open starts and the new launch" || bad "compaction" "$AGO; $agl lines: $(head -5 "$AGF")"
[ ! -e "$AGF.lock" ] && ok "the lock is released" || bad "lock left" "$(ls "$AGD")"

# --- the doctor knows both keys; wiring and docs
agcase; mkdir -p "$AGB/doc$agn"; agconf 'agents_inflight=many' 'agent_depth=03'
agd1="$(cd "$AGB/doc$agn" && HOME="$AGB/home" CLAUDE_CONFIG_DIR="$AGH" "$AGSH" "$REPO/scripts/autopilot-doctor.sh" "$AGB/doc$agn" 2>&1)"
agconf 'agents_inflight=4' 'agent_depth=0'
agd2="$(cd "$AGB/doc$agn" && HOME="$AGB/home" CLAUDE_CONFIG_DIR="$AGH" "$AGSH" "$REPO/scripts/autopilot-doctor.sh" "$AGB/doc$agn" 2>&1)"
grep -q 'agents_inflight="many" is not a number, so the default (12) is used' <<< "$agd1" && grep -q 'agent_depth=03 is read as 3' <<< "$agd1" \
  && ! grep -q 'agents_inflight\|agent_depth\|unknown key' <<< "$agd2" \
  && ok "doctor: agents_inflight and agent_depth are known keys; a bad value is named" || bad "doctor agent keys" "$(grep -i 'agent' <<< "$agd1$agd2")"
agpreh="$(awk '/"PreToolUse"/ {f=1} /"SubagentStart"/ {f=0} f' "$REPO/hooks/hooks.json")"
printf '%s\n' "$agpreh" | grep -B2 'autopilot-agent-guard.sh\\""' | grep -q '"matcher": "\^(Agent|Task)\$"' \
  && ! printf '%s\n' "$agpreh" | grep 'autopilot-agent-guard.sh' | grep -q onFailure \
  && sed -n '/"SubagentStart"/,/\]/p' "$REPO/hooks/hooks.json" | grep -q 'autopilot-agent-guard.sh\\" start"' \
  && sed -n '/"SubagentStop"/,/\]/p' "$REPO/hooks/hooks.json" | grep -q 'autopilot-agent-guard.sh\\" stop"' \
  && ok "hooks.json: PreToolUse on Agent and Task (fails open), SubagentStart start, SubagentStop stop" || bad "hooks.json agent guard" "$(grep -n 'agent-guard\|Subagent' "$REPO/hooks/hooks.json")"
# a resumed agent (same id, a start after its end) runs again and counts (review 1, minor 8)
agcase; agconf 'agents_inflight=2'; agrec "S $ago a1" "E $ago a1" "S $ago a1" "S $ago a2"; agpre
agdeny && ok "agent guard: an agent started again after its end (resumed) counts as in flight" || bad "agent guard resumed" "$AGO"
# a deny is counted for the denial breaker like the flag guard's (review 1, nit)
agcase; agconf 'agents_inflight=1'; agrec "S $ago a1"; agpre
{ agdeny && grep -q 'agent-guard' "$AGP/.claude/autopilot/.denials" 2>/dev/null; } && ok "agent guard: a deny is counted in .claude/autopilot/.denials (agent-guard)" || bad "agent guard denial count" "$(cat "$AGP/.claude/autopilot/.denials" 2>&1)"
# the model: never Fable or Mythos for a run's agents (rules audit #47); a "model" inside the prompt text is data
agmod() { agrun "{\"session_id\":\"s1\",\"transcript_path\":\"$AGT\",\"cwd\":\"$AGP\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Agent\",\"tool_input\":{\"description\":\"lane\",\"prompt\":\"${2:-work}\"$1}}"; }
o=""; for m in fable claude-fable-5-2 Mythos 'claude-mythos[1m]'; do agcase; agmod ",\"model\":\"$m\""; agdeny && agjson || o="$o [$m]"; done
[ -z "$o" ] && ok "agent guard: model fable, claude-fable-5-2, Mythos, claude-mythos[1m] is denied for a run's agent" || bad "agent guard model deny" "allowed:$o $AGO"
o=""; for m in haiku sonnet opus claude-opus-5-5; do agcase; agmod ",\"model\":\"$m\""; agdeny && o="$o [$m]"; done
agcase; agmod "" 'use \\\"model\\\": \\\"fable\\\" here'; agdeny && o="$o [in prompt]"
agcase; rm -f "$AGP/.claude/autopilot/on"; agmod ',\"model\":\"fable\"'; agdeny && o="$o [no run]"
[ -z "$o" ] && ok "agent guard: haiku, sonnet, opus, a model named only in the prompt text, and any model with no run on are let through" || bad "agent guard model allow" "denied:$o $AGO"
grep -q '^agents_inflight=12$' "$REPO/docs/guide.md" && grep -q '^agent_depth=2$' "$REPO/docs/guide.ru.md" && grep -q '^| `scripts/autopilot-agent-guard.sh` |' "$REPO/docs/architecture.md" \
  && grep -q 'agents_inflight' "$REPO/skills/autopilot/references/parallel.md" && grep -q 'autopilot-agent-guard' "$REPO/CHANGELOG.md" \
  && ok "docs: guide config blocks, architecture, parallel reference, changelog" || bad "agent guard docs" "missing"

if [ "${standalone:-0}" = 1 ]; then echo "Passed: $pass, failed: $fails"; [ "$fails" = 0 ]; fi
