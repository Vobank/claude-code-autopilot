#!/usr/bin/env bash
# Tests of scripts/autopilot-loop.sh (in-turn loop detector, PostToolUse) and of what reads its ring: the start script
# (reset, loop_nudge=) and the review packet. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO) or run alone.
# shellcheck disable=SC2016
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo "loop detector"
LP="$REPO/scripts/autopilot-loop.sh"; LSH="${SH:-${TEST_BASH:-bash}}"   # the shell that runs the hook (CI: also macOS /bin/bash 3.2)
LT="$ROOT/loop-t"; mkdir -p "$LT"
_oldhome="$HOME"; _oldcfg="${CLAUDE_CONFIG_DIR:-}"; _oldpd="${CLAUDE_PROJECT_DIR:-}"
export HOME="$LT/home" CLAUDE_CONFIG_DIR="$LT/home/.claude"; mkdir -p "$CLAUDE_CONFIG_DIR"
lc=0
# lcase [nudge on|off|none]: a fresh project with a flag; the ring header as the start script writes it (none: no ring)
lcase() {
  lc=$((lc + 1)); LPJ="$LT/p$lc"; LA="$LPJ/.claude/autopilot"; mkdir -p "$LA"; printf 'session=s1\nnonce=abcdefgh1234\n' > "$LA/on"
  case "${1:-off}" in none) ;; *) printf 'loop1 %s 0 - 0 0\n' "${1:-off}" > "$LA/.loop" ;; esac
}
# ev <tool> <tool_input JSON> [agent id]: a PostToolUse event; tool_use_id and tool_response differ on every call
evn=0
lev() {
  evn=$((evn + 1)); local ag=""; [ -n "${3:-}" ] && ag=",\"agent_id\":\"$3\""
  printf '{"session_id":"s1","transcript_path":"/t/x.jsonl","cwd":"%s","permission_mode":"default","hook_event_name":"PostToolUse"%s,"tool_name":"%s","tool_input":%s,"tool_response":{"stdout":"run %s at %s","stderr":""},"tool_use_id":"toolu_%05d"}' \
    "$LPJ" "$ag" "$1" "$2" "$evn" "$RANDOM" "$evn"
}
# call <tool> <input> [agent]: one hook run; LOUT = its stdout, LERR = stderr
lcall() { LOUT="$(lev "$@" | CLAUDE_PROJECT_DIR="$LPJ" "$LSH" "$LP" 2>"$LT/err")"; LERR="$(cat "$LT/err")"; }
# rep <times> <tool> <input> [agent]: repeat a call; LOUTS = " <call number>:<W|S|?>" for each call that printed (warn, strong)
lrep() {
  local i; LOUTS=""; ALLERR=""
  for ((i = 1; i <= $1; i++)); do
    lcall "$2" "$3" "${4:-}"; ALLERR="$ALLERR$LERR"
    case "$LOUT" in "") ;; '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Autopilot loop check: '*) LOUTS="$LOUTS $i:W" ;;
      '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Autopilot loop check, second and last note: '*) LOUTS="$LOUTS $i:S" ;; *) LOUTS="$LOUTS $i:?" ;; esac
  done
}
lhdr() { head -n 1 "$LA/.loop" 2>/dev/null; }
lentries() { grep -c '^f[0-9]' "$LA/.loop" 2>/dev/null || true; }
BASHT='{"command":"npm test","description":"run the tests"}'

# 1. no flag: nothing recorded, nothing printed, a big event is drained
lcase off; rm -f "$LA/on" "$LA/.loop"
big="$(head -c 300000 /dev/zero | tr '\0' 'a')"
LOUT="$(printf '{"tool_name":"Read","tool_input":{"file_path":"/x"},"tool_response":"%s"}' "$big" | CLAUDE_PROJECT_DIR="$LPJ" "$LSH" "$LP" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$LOUT" ] && [ ! -e "$LA/.loop" ] && ok "no flag: exit 0, silent, no ring written (a 300 KB event is drained)" || bad "no flag" "rc=$rc out=$LOUT"

# 2. nudge off (the default): 20 identical calls print nothing; the ring records max, incident, no notes
lcase off; lrep 20 Bash "$BASHT"
[ -z "$LOUTS" ] && [ -z "$ALLERR" ] && [ "$(lhdr)" = "loop1 off 20 Bash 1 0" ] && [ "$(lentries)" = 20 ] \
  && ok "loop_nudge off: 20 identical calls are recorded (max 20, 1 incident) and nothing is said" || bad "nudge off" "outs=$LOUTS err=$ALLERR hdr=$(lhdr)"
# no ring file at all (a run started before this hook existed): recorded with the nudge off
lcase none; lrep 9 Bash "$BASHT"
[ -z "$LOUTS" ] && [ "$(lhdr)" = "loop1 off 9 Bash 1 0" ] && ok "no ring yet: created, nudge off" || bad "no ring" "outs=$LOUTS hdr=$(lhdr)"

# 3. nudge on: a note at the 8th identical call, a stronger one at the 16th, then silence
lcase on; lrep 24 Bash "$BASHT"
case "$LOUTS" in " 8:W 16:S") ok "loop_nudge on: notes at the 8th and 16th identical call only" ;; *) bad "nudge on" "outs=$LOUTS" ;; esac
lcase on; lrep 8 Bash "$BASHT"
case "$LOUT" in '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"Autopilot loop check: you have made the same Bash call with the same input 8 times in your last 8 tool calls.'*'park the item'*'"}}') ok "the warn note: PostToolUse additionalContext naming the tool and the count, suggesting to step back or park" ;; *) bad "warn text" "$LOUT" ;; esac
PYX=""; for c in python3 python; do if "$c" -c 'import json' >/dev/null 2>&1; then PYX="$c"; break; fi; done
if [ -n "$PYX" ]; then
  printf '%s' "$LOUT" | "$PYX" -c 'import json,sys; o=json.load(sys.stdin); assert o["hookSpecificOutput"]["hookEventName"]=="PostToolUse"' 2>/dev/null && ok "the note is valid JSON" || bad "note JSON" "$LOUT"
fi
lrep 8 Bash "$BASHT"
grep -q 'second and last note' <<< "$LOUT" && [ "$(lhdr)" = "loop1 on 16 Bash 1 2" ] && ok "the strong note at 16; the header counts 1 incident and 2 notes" || bad "strong note" "out=$LOUT hdr=$(lhdr)"

# 4. what makes a lcall "the same": tool_use_id and tool_response do not count; the input, the tool and the agent do
lcase on; for i in 1 2 3 4 5 6 7; do lcall Bash '{"command":"npm test -- a"}'; lcall Bash '{"command":"npm test -- b"}'; lcall Bash '{"command":"npm test -- c"}'; done
[ -z "$LOUT" ] && [ "$(lhdr)" = "loop1 on 7 Bash 0 0" ] && ok "three different commands in turn: max 7 in the window, no incident" || bad "different inputs" "hdr=$(lhdr)"
lcase on; for i in 1 2 3 4 5 6 7 8; do lcall Read '{"file_path":"/p/a.txt"}' agentA; o1="$LOUT"; lcall Read '{"file_path":"/p/a.txt"}' agentB; done
[ -n "$o1" ] && [ -n "$LOUT" ] && [ "$(lhdr)" = "loop1 on 8 Read 2 2" ] && ok "two agents with the same call are counted apart (each reaches 8 on its own)" || bad "agents" "o1=$o1 hdr=$(lhdr)"
lcase on; for i in 1 2 3 4 5 6 7 8 9 10; do lcall Grep '{"pattern":"foo"}'; lcall Glob '{"pattern":"foo"}'; done
[ "$(lhdr)" = "loop1 on 10 Grep 2 2" ] && ok "two tools with the same input are different calls; alternating loops are both caught" || bad "tools apart" "hdr=$(lhdr)"
# a window, not a run total: 7 repeats spread among other calls never reach 8 in the last 20
lcase on; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do lcall Bash "$BASHT"; lcall Bash "{\"command\":\"echo $i a\"}"; lcall Bash "{\"command\":\"echo $i b\"}"; done
[ "$(lhdr)" = "loop1 on 7 Bash 0 0" ] && ok "12 repeats spread over 36 calls: at most 7 in any window of 20, no incident" || bad "window" "hdr=$(lhdr)"

# 5. long inputs: hashed without a fork; identical long inputs repeat, different ones do not
long="$(head -c 4000 /dev/zero | tr '\0' 'x')"
lcase on; lrep 8 Write "{\"file_path\":\"/p/a.txt\",\"content\":\"$long\"}"
[ -n "$LOUT" ] && grep -q 'same Write call' <<< "$LOUT" && ok "a long input (4 KB) repeated 8 times: noticed" || bad "long same" "$LOUT / $(lhdr)"
lcase on; for i in 1 2 3 4 5 6 7 8 9; do lcall Write "{\"file_path\":\"/p/a$i.txt\",\"content\":\"$long\"}"; done
[ "$(lhdr)" = "loop1 on 1 Write 0 0" ] && ok "long inputs that differ (another file) are different calls" || bad "long differ" "$(lhdr)"
lcase on; for i in 1 2 3 4 5 6 7 8 9; do lcall Write "{\"file_path\":\"/p/a.txt\",\"content\":\"$long$i\"}"; done
[ "$(lhdr)" = "loop1 on 1 Write 0 0" ] && ok "long inputs that differ at the end are different calls" || bad "long differ end" "$(lhdr)"

# 6. polling is exempt: neither counted nor put into the ring
for spec in 'Monitor|{"task_id":"b1"}' 'TaskOutput|{"task_id":"b1"}' 'BashOutput|{"bash_id":"b1"}' 'mcp__arms__world_status|{}' 'mcp__plugin_arms_arms__wait|{"ms":500}' \
            'Bash|{"command":"gh pr checks 12"}' 'Bash|{"command":"gh run view 123 --log-failed"}' 'Bash|{"command":"cd /p/repo && gh run watch 9"}' \
            'Bash|{"command":"git status --short"}' 'Bash|{"command":"sleep 30; curl -s localhost:3000/health"}' 'Bash|{"command":"tail -n 20 build.log"}' \
            'PowerShell|{"command":"Start-Sleep -Seconds 5; Get-Content out.txt"}' 'PowerShell|{"command":"Receive-Job -Id 3"}' 'Bash|{"command":"ps","description":"list"}'; do
  lcase on; lrep 12 "${spec%%|*}" "${spec#*|}"
  if [ -z "$LOUTS" ] && [ "$(lentries)" = 0 ] && [ "$(lhdr)" = "loop1 on 0 - 0 0" ]; then ok "exempt poll: ${spec%%|*} ${spec#*|}"; else bad "exempt ${spec}" "outs=$LOUTS hdr=$(lhdr)"; fi
done
for spec in 'Bash|{"command":"gh pr merge 12"}' 'Bash|{"command":"cat src/app.js"}' 'Bash|{"command":"cd /p && npm test"}' 'mcp__arms__click|{"x":1,"y":2}' 'Read|{"file_path":"/p/status"}' \
            'Bash|{"command":"npm run build","description":"build, then sleep "}' 'Bash|{"command":"echo \\\"git status\\\""}'; do
  lcase on; lrep 8 "${spec%%|*}" "${spec#*|}"
  if [ -n "$LOUT" ] && [ "$(lentries)" = 8 ]; then ok "not a poll, counted: ${spec%%|*} ${spec#*|}"; else bad "counted ${spec}" "out=$LOUT hdr=$(lhdr)"; fi
done

# 7. bounded and robust: a long run keeps 20 entries and a small file; a damaged ring is rebuilt; a linked ring is never written
lcase off; for i in $(seq 1 60); do lcall Bash "{\"command\":\"echo $i\"}"; done
sz="$(wc -c < "$LA/.loop" | tr -d ' ')"
[ "$(lentries)" = 20 ] && [ "$sz" -lt 4096 ] && ok "60 different calls: the ring keeps the last 20 ($sz bytes)" || bad "bounded" "entries=$(lentries) size=$sz"
lcase on; printf 'garbage line\nloop1 on x99 $(id) -3 zz\nw\nf12 Bash\n%s\n' "$(head -c 3000 /dev/zero | tr '\0' 'q')" > "$LA/.loop"; lcall Bash "$BASHT"
[ -z "$LERR" ] && [ "$(lhdr)" = "loop1 on 1 Bash 0 0" ] && ok "a damaged ring: numbers reset, nothing executed, a valid header again" || bad "damaged ring" "err=$LERR hdr=$(lhdr)"
lcase off; rm -f "$LA/.loop"; printf 'outside\n' > "$LT/target$lc"
if ln -s "$LT/target$lc" "$LA/.loop" 2>/dev/null && [ -L "$LA/.loop" ]; then
  lcall Bash "$BASHT"; [ "$(cat "$LT/target$lc")" = outside ] && ok "a linked ring is never written through" || bad "linked ring" "$(cat "$LT/target$lc")"
fi
lcase off; rm -f "$LA/.loop"; mv "$LA/on" "$LA/on.real"; if ln -s "$LA/on.real" "$LA/on" 2>/dev/null && [ -L "$LA/on" ]; then
  lcall Bash "$BASHT"; [ ! -e "$LA/.loop" ] && ok "a linked flag does not count: nothing recorded" || bad "linked flag" "ring written"
fi
lcase off; LOUT2="$(printf '{"session_id":"s1","tool_name":"Bash","tool_response":{"stdout":""}}' | CLAUDE_PROJECT_DIR="$LPJ" "$LSH" "$LP" 2>&1)"
LOUT="$(printf 'not json' | CLAUDE_PROJECT_DIR="$LPJ" "$LSH" "$LP" 2>&1)"
[ -z "$LOUT2$LOUT" ] && [ "$(lentries)" = 0 ] && ok "an event without tool_input, or not JSON: silent, nothing recorded" || bad "bad events" "$LOUT2 / $LOUT"
LOUT="$(CLAUDE_PROJECT_DIR="$LPJ" "$LSH" "$LP" < /dev/null 2>&1)"; [ -z "$LOUT" ] && ok "an empty stdin: silent" || bad "empty stdin" "$LOUT"

# 8. the start script resets the ring and takes loop_nudge= from autopilot.conf
if git --version >/dev/null 2>&1; then
  for conf in 'loop_nudge=on' 'loop_nudge = yes  # inline' 'loop_nudge=maybe' ''; do
    lcase off; printf 'loop1 on 19 Bash 4 4\nf1-1 Bash\n' > "$LA/.loop"; rm -f "$LA/on"
    git -C "$LPJ" init -q 2>/dev/null; printf 'x\n' > "$LPJ/f.txt"; git -C "$LPJ" -c user.name=t -c user.email=t@t add f.txt >/dev/null 2>&1
    git -C "$LPJ" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m base >/dev/null 2>&1
    mkdir -p "$CLAUDE_CONFIG_DIR/autopilot-projects"; printf 'project=%s\n' "$LA" > "$CLAUDE_CONFIG_DIR/autopilot-projects/known$lc"
    printf '%s\n' "$conf" > "$CLAUDE_CONFIG_DIR/autopilot.conf"
    sout="$(CLAUDE_CODE_SESSION_ID="sess$lc" CLAUDE_PLUGIN_ROOT="" GIT_CONFIG_GLOBAL=/dev/null bash "$REPO/scripts/autopilot-start.sh" "$LPJ" --nonce "abcdefgh12$lc" 2>&1)"
    lwant=off; case "$conf" in *on*|*yes*) lwant=on ;; esac
    if [ "$(lhdr)" = "loop1 $lwant 0 - 0 0" ] && [ "$(lentries)" = 0 ]; then ok "start resets the ring; '${conf:-no conf}' -> nudge $lwant"
    else bad "start reset ($conf)" "hdr=$(lhdr); $(printf '%s' "$sout" | head -3)"; fi
  done
  rm -f "$CLAUDE_CONFIG_DIR/autopilot.conf"
fi

# 9. the review packet shows the record
lcase off; lrep 9 Bash "$BASHT"; printf '# Goal\nx\n# Plan\n- [ ] a\n# Done\n' > "$LA/log.md"
rp="$(CLAUDE_PROJECT_DIR="$LPJ" bash "$REPO/scripts/autopilot-report.sh" "$LPJ" 2>/dev/null)"
grep -q '^Repeated tool calls: max 9× (Bash) in a window of 20 calls · loops (8+ identical calls): 1 · loop notes sent: 0$' "$LA/report.md" 2>/dev/null \
  && ok "review packet: repeated tool calls: max K× (tool), incidents, notes" || bad "report line" "$rp: $(grep -i 'repeated' "$LA/report.md" 2>/dev/null)"
rm -f "$LA/.loop"; CLAUDE_PROJECT_DIR="$LPJ" bash "$REPO/scripts/autopilot-report.sh" "$LPJ" >/dev/null 2>&1
grep -q 'Repeated tool calls' "$LA/report.md" && bad "report without ring" "line shown" || ok "review packet: no ring, no line"

# 10. the doctor knows the key and names a bad value
mkdir -p "$LT/doc"; printf 'loop_nudge=maybe\n' > "$CLAUDE_CONFIG_DIR/autopilot.conf"
dout="$(bash "$REPO/scripts/autopilot-doctor.sh" "$LT/doc" 2>&1)"
printf 'loop_nudge=on\n' > "$CLAUDE_CONFIG_DIR/autopilot.conf"
dout2="$(bash "$REPO/scripts/autopilot-doctor.sh" "$LT/doc" 2>&1)"; rm -f "$CLAUDE_CONFIG_DIR/autopilot.conf"
grep -q 'loop_nudge=maybe is neither on nor off, so off is used' <<< "$dout" && ! grep -q 'loop_nudge\|unknown key' <<< "$dout2" \
  && ok "doctor: loop_nudge=on is a known key; a bad value is named" || bad "doctor loop_nudge" "$(grep -i loop <<< "$dout$dout2")"

# 11. wiring and docs
grep -q 'autopilot-loop.sh' "$REPO/hooks/hooks.json" && sed -n '/"PostToolUse"/,/"PreToolUse"/p' "$REPO/hooks/hooks.json" | grep -B3 'autopilot-loop.sh' | grep -q '"matcher": "\*"' \
  && ok "hooks.json: PostToolUse for every tool runs the loop detector" || bad "hooks.json loop" "missing"
grep -q '^loop_nudge=off$' "$REPO/docs/guide.md" && grep -q '^loop_nudge=off$' "$REPO/docs/guide.ru.md" && grep -q 'autopilot-loop.sh' "$REPO/docs/architecture.md" \
  && grep -q 'loop_nudge' "$REPO/skills/autopilot/references/limits.md" && ok "docs: guide config blocks, architecture, limits reference" || bad "loop docs" "missing"

export HOME="$_oldhome"; if [ -n "$_oldcfg" ]; then export CLAUDE_CONFIG_DIR="$_oldcfg"; else unset CLAUDE_CONFIG_DIR; fi
if [ -n "$_oldpd" ]; then export CLAUDE_PROJECT_DIR="$_oldpd"; fi
[ -n "${standalone:-}" ] && { echo "passed $pass failed $fails"; [ "$fails" = 0 ]; }
