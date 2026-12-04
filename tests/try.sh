#!/usr/bin/env bash
# Tests of scripts/autopilot-try.sh (the proof card). Sourced by tests/run.sh (uses ok/bad, ROOT, REPO, PY) or run alone.
# Plugins are faked: tests/fake_mcp.py behind a fake plugin folder per scenario, listed through AUTOPILOT_TRY_PLUGIN_LIST.
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  PY=""; for c in python3 python; do "$c" -c 'import json' >/dev/null 2>&1 && { PY="$c"; break; }; done
  standalone=1
fi
echo "Try (proof card: scripts/autopilot-try.sh)"
TRY="$REPO/scripts/autopilot-try.sh"
TT="$ROOT/try-t"; mkdir -p "$TT/home/.claude"
wp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }   # a path Python understands
FAKE="$(wp "$REPO/tests/fake_mcp.py")"
tn=0
# mkplug <fresh-web|arms|autopilot-panel|autopilot-remote> <mode>: a fake plugin folder; sets PLUG
mkplug() {
  tn=$((tn + 1)); PLUG="$TT/p$tn"
  case "$1" in
    fresh-web) mkdir -p "$PLUG/bin"; printf '#!/bin/sh\nexec %s "%s" fresh %s\n' "$PY" "$FAKE" "$2" > "$PLUG/bin/fresh-web" ;;
    arms) mkdir -p "$PLUG/bin"; printf '#!/bin/sh\nexec %s "%s" arms %s\n' "$PY" "$FAKE" "$2" > "$PLUG/bin/claude-arms" ;;
    autopilot-panel) mkdir -p "$PLUG/hooks" "$PLUG/.claude-plugin"; echo '{"modules":[]}' > "$PLUG/hooks/hooks.json"; : > "$PLUG/hooks/register.tsx"; echo '{"name":"autopilot-panel","version":"0.2.0"}' > "$PLUG/.claude-plugin/plugin.json" ;;
    autopilot-remote) mkdir -p "$PLUG/server" "$PLUG/launcher" "$PLUG/.claude-plugin"; echo 'x = 1' > "$PLUG/server/autopilot_remote.py"; : > "$PLUG/launcher/autopilot-remote"; echo '{"name":"autopilot-remote","version":"0.2.0"}' > "$PLUG/.claude-plugin/plugin.json" ;;
  esac
  chmod +x "$PLUG"/bin/* 2>/dev/null
}
# list <name=dir>...: write the fake `claude plugin list --json`
list() {
  local f="$TT/list.json" sep=""; printf '[' > "$f"
  for kv in "$@"; do printf '%s{"id":"%s@vobank","enabled":true,"installPath":"%s"}' "$sep" "${kv%%=*}" "$(wp "${kv#*=}")" >> "$f"; sep=","; done
  printf ']' >> "$f"
}
# card [args]: run the card in a temporary home with the fake list; OUT, CODE, plus the seconds it took
card() {
  local t=$SECONDS
  OUT="$(HOME="$TT/home" CLAUDE_CONFIG_DIR="$TT/home/.claude" AUTOPILOT_TRY_PLUGIN_LIST="$TT/list.json" FAKE_MCP_LOG="$TT/calls.log" \
    "${TEST_BASH:-bash}" "$TRY" "$@" 2>"$TT/err")"; CODE=$?; TOOK=$((SECONDS - t))
}
jq_() { printf '%s' "$OUT" | "$PY" -I -c "import sys, json; d = json.load(sys.stdin); print($1)" 2>&1 | tr -d '\r'; }

if [ -z "$PY" ]; then ok "no Python: try-card tests skipped"; else
list
card; [ "$CODE" = 0 ] && ok "try: nothing else installed -> exit 0 ($TOOK s)" || bad "try none" "code $CODE: $OUT"
case "$OUT" in *"✓ autopilot"*"– fresh-web"*"not installed"*"– arms"*"– panel"*"– remote"*) ok "try: autopilot green, the rest grey 'not installed'" ;; *) bad "try card (none)" "$OUT" ;; esac
case "$OUT" in *"limits:"*) ok "try: the limit figures (or why unknown) are shown" ;; *) bad "try limits" "$OUT" ;; esac
[ ! -s "$TT/err" ] && ok "try: nothing on stderr" || bad "try stderr" "$(cat "$TT/err")"
card --json; [ "$CODE" = 0 ] && [ "$(jq_ 'd["ok"], d["plugins"]["autopilot"]["status"], d["plugins"]["arms"]["status"], d["version"], type(d["total_ms"]).__name__')" = "True ok absent 1 int" ] \
  && ok "try --json: shape (ok, plugins.<n>.status, total_ms)" || bad "try --json" "$OUT"
[ "$(jq_ 'sorted(d["plugins"])')" = "['arms', 'autopilot', 'fresh-web', 'panel', 'remote']" ] && ok "try --json: five plugins" || bad "try --json plugins" "$OUT"
card --nope; [ "$CODE" = 2 ] && ok "try: unknown option -> exit 2" || bad "try usage" "code $CODE"
card --json --host-screenshot; [ "$CODE" = 0 ] && ok "try: --host-screenshot is accepted" || bad "try host flag" "$OUT"

# autopilot red: the Stop hook script is missing next to the try script
cp -R "$REPO/scripts" "$TT/sc"; cp -R "$REPO/skills" "$TT/skills"; rm -f "$TT/sc/autopilot-stop.sh"
OUT="$(HOME="$TT/home" CLAUDE_CONFIG_DIR="$TT/home/.claude" AUTOPILOT_TRY_PLUGIN_LIST="$TT/list.json" bash "$TT/sc/autopilot-try.sh" 2>&1)"; CODE=$?
[ "$CODE" = 1 ] && case "$OUT" in *"✗ autopilot"*"is missing"*"fix:"*) true ;; *) false ;; esac && ok "try: broken autopilot -> red with a fix, exit 1" || bad "try autopilot red" "code $CODE: $OUT"

# fresh-web
rm -f "$TT/calls.log"; mkplug fresh-web ok; list "fresh-web=$PLUG"; card
[ "$CODE" = 0 ] && case "$OUT" in *"✓ fresh-web"*"web_search answered via bing 3, ddg 3, 3 result(s)"*) true ;; *) false ;; esac && ok "fresh-web ok: backends, result count, time" || bad "fresh-web ok" "code $CODE: $OUT"
[ "$(cat "$TT/calls.log" 2>/dev/null | wc -l | tr -d ' ')" = 1 ] && grep -q '"max_results": 3' "$TT/calls.log" && ok "fresh-web: exactly one web_search call, max 3 results" || bad "fresh-web calls" "$(cat "$TT/calls.log" 2>&1)"
mkplug fresh-web cooling; list "fresh-web=$PLUG"; card
[ "$CODE" = 0 ] && case "$OUT" in *"ddg (cooling down) failed - ok, bing 3 answered"*) true ;; *) false ;; esac && ok "fresh-web: one backend cooling down is still green, with a note" || bad "fresh-web cooling" "$OUT"
mkplug fresh-web netdown; list "fresh-web=$PLUG"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ fresh-web"*"no backend answered"*"fix: network blocked"*) true ;; *) false ;; esac && ok "fresh-web: no network -> red with 'network blocked' fix, exit 1" || bad "fresh-web netdown" "code $CODE: $OUT"
mkplug fresh-web crash; list "fresh-web=$PLUG"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ fresh-web"*"exited (code 3)"*"fake: boom"*"fix:"*) true ;; *) false ;; esac && ok "fresh-web: a crashing server -> red with its exit code and stderr" || bad "fresh-web crash" "code $CODE: $OUT"
mkplug fresh-web badjson; list "fresh-web=$PLUG"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ fresh-web"*"not JSON"*) true ;; *) false ;; esac && ok "fresh-web: bad JSON on stdout -> red" || bad "fresh-web badjson" "code $CODE: $OUT"
mkplug fresh-web slow; list "fresh-web=$PLUG"; AUTOPILOT_TRY_MAX_STEP=3 card
[ "$CODE" = 1 ] && [ "$TOOK" -le 20 ] && case "$OUT" in *"✗ fresh-web"*"no answer within"*"fix:"*) true ;; *) false ;; esac && ok "fresh-web: a hung server times out (step limit), red, quickly ($TOOK s)" || bad "fresh-web slow" "code $CODE in $TOOK s: $OUT"
sleep 1; if command -v pgrep >/dev/null 2>&1; then pgrep -f "fake_mcp.py fresh slow" >/dev/null && bad "timeout kills the server" "fake server still running" || ok "timeout: the server process was killed"; else ok "pgrep unavailable: kill check skipped"; fi
mkplug fresh-web ok; list "fresh-web=$PLUG"; card --json
[ "$(jq_ 'd["plugins"]["fresh-web"]["status"], d["plugins"]["fresh-web"]["detail"][:19]')" = "ok web_search answered" ] && ok "try --json: fresh-web ok with detail" || bad "try --json fresh-web" "$OUT"
mkplug fresh-web crash; list "fresh-web=$PLUG"; card --json
[ "$CODE" = 1 ] && [ "$(jq_ 'd["ok"], d["plugins"]["fresh-web"]["status"], bool(d["plugins"]["fresh-web"]["fix"])')" = "False fail True" ] && ok "try --json: red plugin -> ok=false, fix present, exit 1" || bad "try --json red" "code $CODE: $OUT"

# arms: doctor only, never anything that acts
rm -f "$TT/calls.log"; mkplug arms ok; list "arms=$PLUG"; card
[ "$CODE" = 0 ] && case "$OUT" in *"✓ arms"*"doctor answered"*"windows sandbox: enabled"*"docker: docker not found"*"world running: no sandbox is running"*) true ;; *) false ;; esac && ok "arms: doctor answered; sandbox, Docker and world state reported" || bad "arms ok" "code $CODE: $OUT"
[ "$(cat "$TT/calls.log")" = "doctor {}" ] && ok "arms: only the doctor tool was called (no world_start, no input, no screenshot)" || bad "arms calls" "$(cat "$TT/calls.log")"
rm -f "$TT/calls.log"; mkplug arms nodoctor; list "arms=$PLUG"; card
[ "$CODE" = 0 ] && [ "$(cat "$TT/calls.log")" = "world_status {}" ] && case "$OUT" in *"world_status answered; world: stopped"*) true ;; *) false ;; esac && ok "arms: no doctor tool -> falls back to world_status" || bad "arms nodoctor" "code $CODE: $OUT / $(cat "$TT/calls.log")"
mkplug arms emptystatus; list "arms=$PLUG"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ arms"*"no usable answer"*"fix: update arms"*) true ;; *) false ;; esac && case "$OUT" in *"python -m claude_arms doctor"*) false ;; *) true ;; esac && ok "arms: empty world_status -> red; no doctor suggested when the tool is absent" || bad "arms empty status" "code $CODE: $OUT"
mkplug arms nodoctor; list "arms=$PLUG"; card
case "$OUT" in *"update it for sandbox/Docker details"*) ok "arms: world_status-only (released arms) is green with a hint to update" ;; *) bad "arms world_status hint" "$OUT" ;; esac
mkplug arms armsfail; list "arms=$PLUG"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ arms"*"Windows Sandbox: not enabled"*"fix: enable the Windows Sandbox feature"*) true ;; *) false ;; esac && ok "arms: a failing doctor check -> red with the doctor's own fix" || bad "arms fail" "code $CODE: $OUT"
rm -f "$TT/calls.log"; mkplug arms ok; list "arms=$PLUG"; card --host-screenshot
[ "$CODE" = 0 ] && grep -qx 'screenshot {}' "$TT/calls.log" && case "$OUT" in *"host screenshot ok"*) true ;; *) false ;; esac && ok "arms --host-screenshot: the one screenshot is taken only when asked" || bad "arms host" "code $CODE: $OUT / $(cat "$TT/calls.log")"
mkplug arms slow; list "arms=$PLUG"; AUTOPILOT_TRY_MAX_STEP=3 card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ arms"*"no answer within"*) true ;; *) false ;; esac && ok "arms: a hung server times out, red" || bad "arms slow" "code $CODE: $OUT"

# a plugin path with a space; the launcher taken from .mcp.json (command, args, env, ${CLAUDE_PLUGIN_ROOT})
mkplug fresh-web ok; mkdir -p "$TT/with space"; cp -R "$PLUG" "$TT/with space/fw"
printf '#!/bin/sh
exec %s "%s" "$@"
' "$PY" "$FAKE" > "$TT/with space/fw/bin/launch"; chmod +x "$TT/with space/fw/bin/launch"
printf '{"mcpServers":{"fresh-web":{"command":"${CLAUDE_PLUGIN_ROOT}/bin/launch","args":["fresh","cooling"],"env":{"FAKE_MCP_LOG":"${CLAUDE_PLUGIN_ROOT}/calls.log"}}}}' > "$TT/with space/fw/.mcp.json"
list "fresh-web=$TT/with space/fw"; card
[ "$CODE" = 0 ] && case "$OUT" in *"ddg (cooling down) failed"*) true ;; *) false ;; esac && [ -s "$TT/with space/fw/calls.log" ] && ok "fresh-web: launcher from .mcp.json (command, args, env) in a path with a space" || bad ".mcp.json launcher" "code $CODE: $OUT"
cp -R "$REPO/scripts" "$TT/with space/sc"; cp -R "$REPO/skills" "$TT/with space/skills"
OUT="$(HOME="$TT/home" CLAUDE_CONFIG_DIR="$TT/home/.claude" AUTOPILOT_TRY_PLUGIN_LIST="$TT/list.json" bash "$TT/with space/sc/autopilot-try.sh" 2>&1)"; CODE=$?
[ "$CODE" = 0 ] && case "$OUT" in *"✓ autopilot"*) true ;; *) false ;; esac && ok "autopilot check: green when the plugin path contains a space" || bad "autopilot space path" "code $CODE: $OUT"
printf 'rewritten
' > "$TT/with space/skills/autopilot/references/standalone-setup.md"
OUT="$(HOME="$TT/home" CLAUDE_CONFIG_DIR="$TT/home/.claude" AUTOPILOT_TRY_PLUGIN_LIST="$TT/list.json" bash "$TT/with space/sc/autopilot-try.sh" 2>&1)"; CODE=$?
[ "$CODE" = 0 ] && case "$OUT" in *"✓ autopilot"*) true ;; *) false ;; esac && ok "autopilot check: does not depend on the docs (standalone-setup.md rewritten)" || bad "autopilot doc independent" "code $CODE: $OUT"

# panel and remote: file checks only
mkplug autopilot-panel x; P1="$PLUG"; mkplug autopilot-remote x; list "autopilot-panel=$P1" "autopilot-remote=$PLUG"; card
[ "$CODE" = 0 ] && case "$OUT" in *"✓ panel"*"files present"*"✓ remote"*"need not be running"*) true ;; *) false ;; esac && ok "panel and remote: files present -> green (no server needed)" || bad "panel/remote ok" "code $CODE: $OUT"
rm -f "$PLUG/server/autopilot_remote.py"; card
[ "$CODE" = 1 ] && case "$OUT" in *"✗ remote"*"missing server/autopilot_remote.py"*"fix: reinstall"*) true ;; *) false ;; esac && ok "remote: a missing server file -> red with a fix" || bad "remote missing" "code $CODE: $OUT"

# everything at once: a mixed card, exit 1, one fix line per red
mkplug fresh-web ok; A="$PLUG"; mkplug arms crash; list "fresh-web=$A" "arms=$PLUG"; card
[ "$CODE" = 1 ] && [ "$(printf '%s\n' "$OUT" | grep -c '✗')" = 1 ] && [ "$(printf '%s\n' "$OUT" | grep -c 'fix:')" = 1 ] && case "$OUT" in *"✓ fresh-web"*"✗ arms"*"2 works, 1 broken, 2 not installed"*) true ;; *) false ;; esac && ok "mixed card: green + red + grey, one fix line per red, totals" || bad "mixed card" "code $CODE: $OUT"
# the card must leave no temp directory behind
ls "${TMPDIR:-/tmp}"/autopilot-try-* >/dev/null 2>&1 && bad "try cleans up" "autopilot-try-* left in the temp dir" || ok "try: no temporary files left behind"
fi
[ "${standalone:-0}" = 1 ] && { echo "Passed: $pass, failed: $fails"; [ "$fails" = 0 ]; }
