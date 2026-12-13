#!/usr/bin/env bash
# Tests of scripts/autopilot-stop-failure.sh (StopFailure hook, issue #33) and how the Stop hook and the status line
# read its marker. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO, SH, PY) or run alone.
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0; SH=bash; PY=""
  for c in python3 python; do if "$c" -c 'import json' >/dev/null 2>&1; then PY="$c"; break; fi; done
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo "StopFailure hook (scripts/autopilot-stop-failure.sh: a turn that ended on an API error)"
SF="$REPO/scripts/autopilot-stop-failure.sh"
sfn=0
# sfcase <flag text>: a fresh project with a Russian log and the given flag; sets SP, SA, SHOME
sfcase() {
  sfn=$((sfn + 1)); SP="$ROOT/sf$sfn/proj"; SA="$SP/.claude/autopilot"; SHOME="$ROOT/sf$sfn/home"
  mkdir -p "$SA" "$SHOME/.claude"; printf '# Цель\nx\n\n# План\n- [ ] пункт\n' > "$SA/log.md"
  [ -n "$1" ] && printf '%s\n' "$1" > "$SA/on"
}
sfrun() {   # sfrun <session> <error> [details JSON-escaped]
  printf '{"session_id":"%s","transcript_path":"","cwd":"%s","hook_event_name":"StopFailure","error":"%s","error_details":"%s","last_assistant_message":"API Error"}' \
    "$1" "$SP" "$2" "${3:-}" | HOME="$SHOME" CLAUDE_PROJECT_DIR="$SP" "$SH" "$SF" > "$ROOT/sf$sfn/out" 2>&1
  SFC=$?
}
apilines() { grep -c 'API' "$SA/log.md"; }

sfcase 'session=sf-own'
sfrun sf-own rate_limit '429 Too Many Requests'
[ "$SFC" = 0 ] && [ ! -s "$ROOT/sf$sfn/out" ] && ok "StopFailure: exit 0, prints nothing (its output is ignored anyway)" || bad "sf exit/output" "$SFC $(cat "$ROOT/sf$sfn/out")"
grep -q '^error=rate_limit$' "$SA/api-error" && grep -q '^details=429 Too Many Requests$' "$SA/api-error" && grep -q '^at=[0-9]' "$SA/api-error" \
  && ok "StopFailure: the api-error marker names the error, its details and the time" || bad "sf marker" "$(cat "$SA/api-error" 2>&1)"
[ "$(apilines)" = 1 ] && grep -q 'Ход оборвался ошибкой API (rate_limit: 429 Too Many Requests)' "$SA/log.md" \
  && ok "StopFailure: one line in the log, in the log's language (the phone and panel show the log)" || bad "sf log line" "$(cat "$SA/log.md")"
grep -q '"ev":"stopfailure","error":"rate_limit"' "$SA/flight.jsonl" && ok "StopFailure: a flight-recorder line" || bad "sf flight" "$(cat "$SA/flight.jsonl" 2>&1)"
sfrun sf-own server_error
[ "$(apilines)" = 1 ] && grep -q '^error=server_error$' "$SA/api-error" && [ "$(grep -c stopfailure "$SA/flight.jsonl")" = 2 ] \
  && ok "StopFailure again before a Stop round: the marker is updated, the log gets no second line" || bad "sf repeat" "$(apilines) $(cat "$SA/api-error")"

# hostile details: quotes, backslashes, an escaped newline, non-ASCII: the flight line stays valid JSON
sfcase 'session=sf-own'
sfrun sf-own 'weird\"kind' 'say \"hi\" \\ back\nnext é ü'
grep -q '^error=unknown$' "$SA/api-error" && ok "StopFailure: an error kind that is not a plain word is recorded as unknown" || bad "sf kind" "$(cat "$SA/api-error")"
if [ -n "$PY" ]; then
  "$PY" -c 'import json,sys
for l in open(sys.argv[1], encoding="utf-8"): json.loads(l)' "$SA/flight.jsonl" 2>/dev/null \
    && ok "StopFailure: hostile details keep the flight line valid JSON (printable ASCII only)" || bad "sf json" "$(cat "$SA/flight.jsonl")"
fi

sfcase 'session=sf-own'
sfrun sf-other rate_limit
[ ! -e "$SA/api-error" ] && [ "$(apilines)" = 0 ] && [ ! -e "$SA/flight.jsonl" ] && ok "StopFailure: another session's failure writes nothing" || bad "sf other session" "wrote"
sfcase ''
sfrun sf-own rate_limit
[ ! -e "$SA/api-error" ] && [ "$(apilines)" = 0 ] && ok "StopFailure: no flag, nothing written" || bad "sf no flag" "wrote"
sfcase 'session=sf-own'; mv "$SA/on" "$ROOT/sf$sfn/real-on"
if MSYS=winsymlinks:nativestrict ln -s "$ROOT/sf$sfn/real-on" "$SA/on" 2>/dev/null && [ -L "$SA/on" ]; then
  sfrun sf-own rate_limit
  [ ! -e "$SA/api-error" ] && ok "StopFailure: a linked flag is not a run (nothing written)" || bad "sf linked flag" "wrote"
else ok "StopFailure linked flag (skipped: no symlinks here)"; fi

# The Stop hook: the next Stop round clears the marker and tells the model; the status line shows the stall meanwhile
sfcase 'session=sf-own'
sfrun sf-own rate_limit
OUT="$(printf '{"session_id":"sf-own","workspace":{"project_dir":"%s"}}' "$SP" | HOME="$SHOME" "$SH" "$REPO/scripts/autopilot-statusline.sh")"
case "$OUT" in *"autopilot: stalled (API error)"*) ok "status line: 'autopilot: stalled (API error)' while the marker exists" ;; *) bad "sf status line" "$OUT" ;; esac
OUT="$(printf '{"session_id":"sf-own","transcript_path":"","hook_event_name":"Stop","stop_hook_active":false}' | HOME="$SHOME" CLAUDE_PROJECT_DIR="$SP" "$SH" "$REPO/scripts/autopilot-stop.sh" 2>/dev/null)"
case "$OUT" in *'"decision"'*'previous turn ended on an API error (rate_limit at '[0-9][0-9]:[0-9][0-9]*) ok "Stop hook: the next round says the previous turn ended on an API error" ;; *) bad "sf stop note" "$OUT" ;; esac
[ ! -e "$SA/api-error" ] && ok "Stop hook: the marker is cleared by the next Stop round" || bad "sf marker left" "$(ls "$SA")"

if [ "${standalone:-0}" = 1 ]; then echo "passed: $pass, failed: $fails"; [ "$fails" = 0 ]; fi
