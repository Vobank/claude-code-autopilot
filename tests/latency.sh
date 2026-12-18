#!/usr/bin/env bash
# Latency budget of the per-tool-call hooks (issue #115). Claude Code waits for every PreToolUse and PostToolUse hook
# on every tool call, so a fork added to a hot path costs the user on each call (bash starts slowly on Windows). Each
# hook is timed against a baseline hook that only drains stdin (`bash -c 'cat >/dev/null'`), outside a run and inside
# one, and fails only when its median is far above the baseline: the numbers are printed for every hook, the limit is
# generous so CI runners do not flake. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO, SH, PY) or run alone.
# Every variable of its own starts with lt/LT.
# shellcheck shell=bash disable=SC2015
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  ltalone=1
fi
LTSH="${SH:-${TEST_BASH:-bash}}"
LTPY="${PY:-}"
if [ -z "$LTPY" ]; then for ltc in python3 python; do if "$ltc" -c 'import json' >/dev/null 2>&1; then LTPY="$ltc"; break; fi; done; fi
echo "Hook latency budget (#115)"
# extra milliseconds a hook may take over the baseline (median of LTN calls); Windows starts processes slowly
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) LTLIM=600 ;; *) LTLIM=250 ;; esac
LTN=7
LTP="$ROOT/latency/p"; LTH="$ROOT/latency/h"; mkdir -p "$LTP/.claude/autopilot" "$LTH/.claude"
LTS="$REPO/scripts"
# lttime <name> <script and args> <stdin JSON> [flag]: prints "<median ms> <baseline median ms>"
lttime() {
  "$LTPY" - "$LTSH" "$LTN" "$LTP" "$LTH" "$2" "$3" <<'PY'
import os, statistics, subprocess, sys, time
sh, n, proj, home, cmd, data = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6]
env = dict(os.environ, HOME=home, CLAUDE_CONFIG_DIR=os.path.join(home, ".claude"), CLAUDE_PROJECT_DIR=proj)
def med(argv):
    ts = []
    for _ in range(n):
        t = time.perf_counter()
        subprocess.run(argv, input=data.encode(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=proj, env=env)
        ts.append((time.perf_counter() - t) * 1000)
    return statistics.median(ts)
base = med([sh, "-c", "cat >/dev/null"])
print("%d %d" % (round(med([sh] + cmd.split("\x1f"))), round(base)))
PY
}
ltbash='{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"ls -la"},"cwd":"."}'
ltedit='{"session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"src/a.py","old_string":"a","new_string":"b"}}'
ltpost='{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"ls -la"},"tool_response":{"stdout":"x"}}'
if [ -z "$LTPY" ]; then
  ok "hook latency: skipped (no python to time with)"
else
  for ltstate in off on; do
    if [ "$ltstate" = on ]; then
      printf 'session=s1\nnonce=abcdefghijkl\nuntil=%s\n' "$(( $(date +%s) + 3600 ))" > "$LTP/.claude/autopilot/on"
    else
      rm -f "$LTP/.claude/autopilot/on"
    fi
    for ltcase in "flag guard (Bash)|$LTS/autopilot-flag-guard.sh|$ltbash" "flag guard (Edit)|$LTS/autopilot-flag-guard.sh|$ltedit" \
                  "taint check|$LTS/autopilot-taint.sh"$'\x1f'"check|$ltbash" "task gate|$LTS/autopilot-task-gate.sh|$ltbash" \
                  "taint mark|$LTS/autopilot-taint.sh"$'\x1f'"mark|$ltpost" "task gate post|$LTS/autopilot-task-gate.sh"$'\x1f'"post|$ltpost" \
                  "loop detector|$LTS/autopilot-loop.sh|$ltpost"; do
      ltname="${ltcase%%|*}"; ltrest="${ltcase#*|}"; ltcmd="${ltrest%%|*}"; ltin="${ltrest#*|}"
      ltout="$(lttime "$ltname" "$ltcmd" "$ltin")"; ltms="${ltout%% *}"; ltbase="${ltout##* }"
      if [ -n "$ltms" ] && [ -n "$ltbase" ] && [ $((ltms - ltbase)) -le "$LTLIM" ]; then
        ok "hook latency ($ltstate run): $ltname ${ltms} ms (baseline ${ltbase} ms, limit +${LTLIM})"
      else
        bad "hook latency ($ltstate run): $ltname" "median ${ltms:-?} ms against a baseline of ${ltbase:-?} ms: over +${LTLIM} ms"
      fi
    done
  done
fi
if [ -n "${ltalone:-}" ]; then printf '%d passed, %d failed\n' "$pass" "$fails"; [ "$fails" = 0 ]; fi
