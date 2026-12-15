#!/usr/bin/env bash
# Tests of scripts/autopilot-procs.sh (processes a run left running; list only) and its wiring into the start and the
# review packet. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO) or run alone. Every process started here is real,
# recorded by its PID, and stopped by that PID at the end; nothing is ever stopped by name.
# shellcheck shell=bash disable=SC2016
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo
echo "Leftover processes (autopilot-procs.sh)"
PRS="$REPO/scripts/autopilot-procs.sh"
PT="$ROOT/procs-t"; mkdir -p "$PT"
pwin=0; plinux=0
case "${OSTYPE:-}" in msys*|cygwin*|win*) pwin=1 ;; linux*) plinux=1 ;; esac
wpid() { local w="$1"; [ "$pwin" = 1 ] && read -r w < "/proc/$1/winpid"; printf '%s' "$w"; }   # the PID the list shows
pproj() { rm -rf "${PT:?}/$1"; mkdir -p "$PT/$1/.claude/autopilot"; }

# --- no record: said, never guessed -----------------------------------------------------------------------------------
pproj p0
out="$(bash "$PRS" list "$PT/p0")"
case "$out" in "Not checked: no record of the run's start"*) ok "procs: no record of the run's start -> 'Not checked'" ;; *) bad "procs: no record" "$out" ;; esac
out="$(bash "$PRS" list "$PT/p0" --lang ru)"
case "$out" in "Не проверено: нет записи"*) ok "procs: Russian labels" ;; *) bad "procs: ru" "$out" ;; esac
bash "$PRS" bogus "$PT/p0" 2>/dev/null; [ $? = 1 ] && ok "procs: unknown mode is a usage error" || bad "procs: usage" "exit not 1"

# --- masking of command lines -----------------------------------------------------------------------------------------
m="$(printf '%s\n' 'node srv.js --password hunter2 --Token=abc123 API_KEY=xyz1 Authorization: Bearer eyJhbGciOi https://bob:s3cret@host/x ghp_abcdefghijklmnop1234 x=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa -p 3000 /home/u/my-app/node_modules/vite/bin/vite.js' | bash "$PRS" mask)"
[ "$m" = 'node srv.js --password *** --Token=*** API_KEY=*** Authorization: *** *** https://***@host/x *** *** -p 3000 /home/u/my-app/node_modules/vite/bin/vite.js' ] \
  && ok "procs mask: --password value, key=value in any case, Bearer, URL credentials, token prefixes, long tokens; paths kept" || bad "procs mask" "$m"

# --- record: tag and since; the same tag keeps since, another tag starts anew; a linked state folder is refused --------
pproj p1
bash "$PRS" record "$PT/p1" autopilot-start-20260101-0001; rc=$?
rf="$PT/p1/.claude/autopilot/procs"
s1="$(sed -n 's/^since=//p' "$rf" 2>/dev/null)"
[ "$rc" = 0 ] && grep -qx 'tag=autopilot-start-20260101-0001' "$rf" && [ -n "$s1" ] && ok "procs record: writes tag= and since=" || bad "procs record" "rc=$rc $(cat "$rf" 2>&1)"
sed -i.bak "s/^since=.*/since=1000/" "$rf" && rm -f "$rf.bak"
bash "$PRS" record "$PT/p1" autopilot-start-20260101-0001
grep -qx 'since=1000' "$rf" && ok "procs record: a continued run (same tag) keeps its since" || bad "procs record keep" "$(cat "$rf")"
bash "$PRS" record "$PT/p1" autopilot-start-20260101-0002
grep -qx 'since=1000' "$rf" && bad "procs record new tag" "kept the old since" || ok "procs record: a new run (another tag) starts its own since"
printf 'tag=x\nsince=5\nanchor=1 2 s 3\nanchor=$(touch PWNED) 2 3 4\nanchor=* * * *\n' > "$rf"
bash "$PRS" record "$PT/p1" x
{ grep -q 'PWNED\|\*' "$rf" || [ -e PWNED ]; } && bad "procs record: hostile lines" "$(cat "$rf")" || ok "procs record: malformed anchor lines are dropped, never run"
mkdir -p "$PT/real"; rm -rf "$PT/plink"; mkdir -p "$PT/plink/.claude"
if ln -s "$PT/real" "$PT/plink/.claude/autopilot" 2>/dev/null && [ -L "$PT/plink/.claude/autopilot" ]; then
  bash "$PRS" record "$PT/plink" t 2>/dev/null; rc=$?
  [ "$rc" = 1 ] && [ ! -e "$PT/real/procs" ] && ok "procs record: a linked state folder is refused" || bad "procs record link" "rc=$rc"
fi

# --- a run with real processes under a fake Claude Code process ---------------------------------------------------------
# fake.sh plays Claude Code: CLAUDE_PID names it (or, named "claude", its program name does); its shells play the
# Bash tool. Every process it starts writes its PID to a file.
cat > "$PT/fake.sh" <<'EOF'
P="$1"; PRS="$2"; O="$3"
me=$$; [ -r "/proc/$$/winpid" ] && read -r me < "/proc/$$/winpid"
printf '%s\n' "$me" > "$O/anchor"
if [ "${FAKE_NAMED:-}" = 1 ]; then CLAUDECODE=1 bash "$PRS" record "$P" autopilot-start-named; exit 0; fi
export CLAUDE_PID="$me" CLAUDE_CODE_SESSION_ID="procstest$$"
bash -c 'sleep 306 & echo $! > "$1/kid0"; wait' _ "$O" & echo $! > "$O/shell0"   # before the run: not listed
sleep 2
bash "$PRS" record "$P" autopilot-start-fake
bash -c 'sleep 307 & echo $! > "$1/kid1"; wait' _ "$O" & echo $! > "$O/shell1"   # a tool shell's dev server
sleep 308 & echo $! > "$O/direct"                                                  # Claude Code's own helper (no shell)
bash -c '"$1/devserver" -c '\''sleep 310 & echo $! > "$0/kid2"; wait'\'' "$1" --password hunter2 api_key=SECRETVALUE ghp_abcdefghijklmnop1234 & echo $! > "$1/dev"; wait' _ "$O" & echo $! > "$O/shell2"
bash -c 'sleep 309 & echo $! > "$1/kid3"' _ "$O"                                   # detached: its shell ends at once
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  [ -s "$O/kid0" ] && [ -s "$O/kid1" ] && [ -s "$O/kid2" ] && [ -s "$O/kid3" ] && break; sleep 0.3
done
sleep 1
t0=$(date +%s); bash "$PRS" list "$P" > "$O/list.txt"; echo $(( $(date +%s) - t0 )) > "$O/took"
EOF
FO="$PT/out"; rm -rf "$FO"; mkdir -p "$FO"
if [ "$pwin" = 1 ]; then cp "$(command -v bash)" "$FO/devserver.exe"; else ln -s "$(command -v bash)" "$FO/devserver"; fi
pproj p2
bash "$PT/fake.sh" "$PT/p2" "$PRS" "$FO"
L="$(cat "$FO/list.txt" 2>/dev/null)"
k0="$(cat "$FO/kid0" 2>/dev/null)"; k1="$(cat "$FO/kid1" 2>/dev/null)"; k2="$(cat "$FO/kid2" 2>/dev/null)"; k3="$(cat "$FO/kid3" 2>/dev/null)"
dr="$(cat "$FO/direct" 2>/dev/null)"; dv="$(cat "$FO/dev" 2>/dev/null)"
s0="$(cat "$FO/shell0" 2>/dev/null)"; s1="$(cat "$FO/shell1" 2>/dev/null)"; s2="$(cat "$FO/shell2" 2>/dev/null)"
w1="$(wpid "$k1")"; wdv="$(wpid "$dv")"; ws1="$(wpid "$s1")"
grep -q "^anchor=$(cat "$FO/anchor") " "$PT/p2/.claude/autopilot/procs" && ok "procs record: the Claude Code process found through CLAUDE_PID" || bad "procs record anchor" "$(cat "$PT/p2/.claude/autopilot/procs")"
case "$L" in *"PID \`$w1\`"*"sleep"*"307"*) ok "procs list: a dev server started by a tool shell during the run is listed by PID" ;; *) bad "procs list kid1 ($w1)" "$L" ;; esac
case "$L" in *"sleep 306"*|*'sleep.exe" 306'*|*"sleep.exe 306"*) bad "procs list: before the run" "$L" ;; *) ok "procs list: a process started before the run is not listed" ;; esac
case "$L" in *"sleep 308"*|*'sleep.exe" 308'*|*"sleep.exe 308"*) bad "procs list: direct child" "$L" ;; *) ok "procs list: a child Claude Code started without a shell (MCP server, helper) is not listed" ;; esac
case "$L" in *"PID \`$ws1\`"*) bad "procs list: wrapper shell" "$L" ;; *) ok "procs list: the shell that only waits for a listed process is not listed" ;; esac
case "$L" in *"PID \`$wdv\`"*"devserver"*"(1 more process(es) below it)"*) ok "procs list: a non-shell program is listed, the processes below it counted" ;; *) bad "procs list devserver ($wdv)" "$L" ;; esac
case "$L" in *hunter2*|*SECRETVALUE*|*ghp_abc*) bad "procs list: secret leaked" "$L" ;; *) ok "procs list: --password value, key=value and token-like values never shown" ;; esac
case "$L" in *"list.txt"*|*"autopilot-procs.sh list"*) bad "procs list: own tree" "$L" ;; *) ok "procs list: the listing command's own tree is left out" ;; esac
if [ "$plinux" = 1 ]; then
  case "$L" in *"PID \`$k3\`"*"its parent has ended"*) ok "procs list (Linux): a detached process found by the session in its environment" ;; *) bad "procs list detached ($k3)" "$L" ;; esac
else
  case "$L" in *"parent shell has already ended are not seen"*) ok "procs list: says that detached processes are not seen on this system" ;; *) bad "procs list detached note" "$L" ;; esac
fi
pmax=8; [ "$pwin" = 1 ] && pmax=15   # the timeouts (4 s ps, 8 s PowerShell) plus the walk, on a busy machine
[ "$(cat "$FO/took" 2>/dev/null || echo 99)" -le "$pmax" ] && ok "procs list: bounded ($(cat "$FO/took")s)" || bad "procs list time" "$(cat "$FO/took" 2>/dev/null)"

# The printed stop command: stops that one process, and not when the start time differs (a reused PID).
cmd="$(printf '%s\n' "$L" | grep "PID \`$w1\`" | sed 's/.* · stop: `//; s/`$//')"
alive() { if [ "$pwin" = 1 ]; then [ -e "/proc/$1" ]; else kill -0 "$1" 2>/dev/null; fi; }
if [ -n "$cmd" ]; then
  if [ "$pwin" = 1 ]; then wrong="$(printf '%s' "$cmd" | sed 's/-eq /-eq 1/')"; else wrong="$(printf '%s' "$cmd" | sed "s/grep -qF '/grep -qF 'X/")"; fi
  eval "$wrong" >/dev/null 2>&1; sleep 1
  alive "$k1" && ok "procs stop command: does nothing when the start time does not match" || bad "procs stop wrong" "$wrong stopped it"
  eval "$cmd" >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do alive "$k1" || break; sleep 0.3; done
  alive "$k1" && bad "procs stop command" "$cmd did not stop $k1" || ok "procs stop command: stops that process by PID and start time"
else bad "procs stop command" "not found in: $L"; fi

# --- the Claude Code process found by its program name (no CLAUDE_PID) --------------------------------------------------
if [ "$pwin" = 1 ]; then cp "$(command -v bash)" "$FO/claude.exe"; FC="$FO/claude.exe"; else ln -s "$(command -v bash)" "$FO/claude"; FC="$FO/claude"; fi
pproj p3
env -u CLAUDE_PID FAKE_NAMED=1 "$FC" "$PT/fake.sh" "$PT/p3" "$PRS" "$FO"
grep -q "^anchor=$(cat "$FO/anchor") " "$PT/p3/.claude/autopilot/procs" && ok "procs record: the Claude Code process found by its program name (claude)" || bad "procs record by name" "$(cat "$PT/p3/.claude/autopilot/procs")"

# cleanup: every process started above, by its own PID
for p in "$k0" "$k1" "$k2" "$k3" "$dr" "$dv" "$s0" "$s1" "$s2"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
sleep 0.5; for p in "$k0" "$k1" "$k2" "$k3" "$dr" "$dv"; do [ -n "$p" ] && alive "$p" && kill -9 "$p" 2>/dev/null; done

# --- the process list cannot be read: "Not checked", never a guess ---------------------------------------------------------
mkdir -p "$PT/bin"
if [ "$pwin" = 1 ]; then printf '#!/bin/sh\nexit 3\n' > "$PT/bin/powershell.exe"; else printf '#!/bin/sh\nexit 3\n' > "$PT/bin/ps"; fi
chmod +x "$PT/bin/"*
out="$(PATH="$PT/bin:$PATH" bash "$PRS" list "$PT/p2")"
case "$out" in "Not checked: "*) ok "procs list: an unreadable process list -> 'Not checked' ($out)" ;; *) bad "procs list unreadable" "$out" ;; esac
pproj p6; t0=$SECONDS; env -u CLAUDECODE -u CLAUDE_PID bash "$PRS" record "$PT/p6" autopilot-start-y; rc=$?
[ "$rc" = 0 ] && grep -q '^since=[0-9]' "$PT/p6/.claude/autopilot/procs" && ! grep -q '^anchor=' "$PT/p6/.claude/autopilot/procs" && [ $((SECONDS - t0)) -le 2 ] \
  && ok "procs record: outside Claude Code only tag= and since=, no process list read" || bad "procs record outside" "rc=$rc $(cat "$PT/p6/.claude/autopilot/procs" 2>&1)"
pproj p5; CLAUDECODE=1 PATH="$PT/bin:$PATH" bash "$PRS" record "$PT/p5" autopilot-start-x; rc=$?
[ "$rc" = 0 ] && grep -q '^since=[0-9]' "$PT/p5/.claude/autopilot/procs" && ! grep -q '^anchor=' "$PT/p5/.claude/autopilot/procs" \
  && ok "procs record: without a process list the run's start is still recorded (no anchor)" || bad "procs record no list" "rc=$rc $(cat "$PT/p5/.claude/autopilot/procs" 2>&1)"

# --- wiring: the start records, the review packet has the section --------------------------------------------------------
grep -q 'autopilot-procs.sh" record "$root" "$tag"' "$REPO/scripts/autopilot-start.sh" && ok "start: records the run's start for the process check" || bad "start wiring" "no record call"
pproj p4; printf '# Goal\nA thing.\n' > "$PT/p4/.claude/autopilot/log.md"
mkdir -p "$PT/cfg"; : > "$PT/cfg/autopilot.conf"
rp="$(CLAUDE_CONFIG_DIR="$PT/cfg" bash "$REPO/scripts/autopilot-report.sh" "$PT/p4" 2>&1)"; rpt="$(cat "$PT/p4/.claude/autopilot/report.md" 2>/dev/null)"
case "$rpt" in *"## Processes still running

Not checked: no record of the run's start"*"## Limits"*) ok "report: 'Processes still running' section before Limits ($rp)" ;; *) bad "report section" "$rpt" ;; esac
printf 'lang=ru\n' > "$PT/cfg/autopilot.conf"
CLAUDE_CONFIG_DIR="$PT/cfg" bash "$REPO/scripts/autopilot-report.sh" "$PT/p4" >/dev/null 2>&1; rpt="$(cat "$PT/p4/.claude/autopilot/report.md" 2>/dev/null)"
case "$rpt" in *"## Процессы, которые ещё работают

Не проверено: нет записи"*) ok "report: the section in Russian" ;; *) bad "report section ru" "$rpt" ;; esac
grep -q 'Processes still running' "$REPO/skills/stop/SKILL.md" && grep -q 'Processes still running' "$REPO/skills/autopilot/references/stopping.md" \
  && ok "stop skill and stopping.md name the section and never stop the processes themselves" || bad "stop docs" "section not named"

[ -n "${standalone:-}" ] && { echo "passed $pass failed $fails"; [ "$fails" = 0 ]; }
