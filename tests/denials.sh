#!/usr/bin/env bash
# Tests of the denial counter and breaker (scripts/autopilot-denials.sh) as the flag guard, the task gate, the Stop hook,
# the review packet, the doctor and the start scripts use it (issue #55). Sourced by tests/run.sh (uses ok/bad, ROOT,
# REPO, SH, PY) or run alone. Every variable of its own starts with dn/DN, so the suite's case variables stay as they are.
# shellcheck shell=bash disable=SC2015,SC2016
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
DNSH="${SH:-${TEST_BASH:-bash}}"
DNPY="${PY:-}"
if [ -z "$DNPY" ]; then for dnc in python3 python; do if "$dnc" -c 'import json' >/dev/null 2>&1; then DNPY="$dnc"; break; fi; done; fi
echo "Denial counter and breaker (autopilot-denials.sh)"
DNLIB="$REPO/scripts/autopilot-denials.sh"; DNG="$REPO/scripts/autopilot-flag-guard.sh"; DNT="$REPO/scripts/autopilot-task-gate.sh"
DNB="$ROOT/denials"; dnn=0
# dncase: a project with a run flag of session s1 and an empty config folder; DNP project, DNA state, DNH home
dncase() {
  dnn=$((dnn + 1)); DNP="$DNB/p$dnn"; DNA="$DNP/.claude/autopilot"; DNH="$DNB/h$dnn"
  mkdir -p "$DNA" "$DNH/.claude"; printf 'session=s1\nnonce=abcdefghijkl\nuntil=%s\n' "$(( $(date +%s) + 3600 ))" > "$DNA/on"
}
dnconf() { printf '%s\n' "$@" > "$DNH/.claude/autopilot.conf"; }
dnlink() { MSYS=winsymlinks:nativestrict ln -s "$1" "$2" 2>/dev/null || MSYS=winsymlinks:lnk ln -s "$1" "$2" 2>/dev/null; [ -L "$2" ]; }
# dng <command, JSON-escaped>: the flag guard on a Bash call; DNO its output
dng() { DNO="$(printf '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" CLAUDE_PROJECT_DIR="$DNP" "$DNSH" "$DNG" 2>&1)"; }
dnlines() { if [ -f "$DNA/.denials" ]; then grep -c . "$DNA/.denials"; else echo 0; fi; }
isdeny() { case "$DNO" in *'"permissionDecision":"deny"'*) return 0 ;; *) return 1 ;; esac; }
hasbrk() { case "$DNO" in *"Denial breaker"*) return 0 ;; *) return 1 ;; esac; }
dnjson() { [ -z "$DNPY" ] && return 0; printf '%s' "$DNO" | "$DNPY" -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; assert d["permissionDecision"]=="deny"' 2>/dev/null; }
DNRMF='rm -f .claude/autopilot/on'

# Counting is always on; the breaker is off by default.
dncase; dng "$DNRMF"; dng "$DNRMF"; dng "$DNRMF"; dng "$DNRMF"
isdeny && ! hasbrk && [ "$(dnlines)" = 4 ] && grep -q '^[0-9]* flag-guard flag-off$' "$DNA/.denials" \
  && ok "flag guard: every deny is counted (time, guard, reason key); breaker off by default: the reason is unchanged" || bad "count, breaker off" "$(dnlines) lines: $DNO"
[ ! -e "$DNA/.denials-trip" ] && ok "breaker off: no trip mark for the Stop hook" || bad "trip off" "written"
# the process guard (a kill by name) is counted too, and the breaker's sentence reaches its reason
dncase; dng 'pkill node'; dng 'pkill node'
isdeny && [ "$(dnlines)" = 2 ] && grep -q '^[0-9]* flag-guard kill-by-name$' "$DNA/.denials" \
  && ok "process guard: a kill by name is counted (kill-by-name)" || bad "kill-by-name count" "$(cat "$DNA/.denials" 2>&1): $DNO"
dnconf 'denial_breaker=on'; dng 'pkill node'
isdeny && hasbrk && dnjson && ok "process guard: the third kill by name in a row trips the breaker, still a deny with valid JSON" || bad "kill-by-name breaker" "$DNO"
dncase; dng 'echo hello'; dng 'rm -f /tmp/x'
[ -z "$DNO" ] && [ ! -e "$DNA/.denials" ] && ok "allowed calls write nothing" || bad "allowed writes" "$(ls -A "$DNA")"
dncase; rm -f "$DNA/on"; dng "$DNRMF"
[ -z "$DNO" ] && [ ! -e "$DNA/.denials" ] && ok "no run flag: nothing counted" || bad "no flag counted" "$(ls -A "$DNA")"

# Breaker on: the third denial in a row for the same reason carries the sentence; the deny stays a deny.
dncase; dnconf 'denial_breaker=on'
dng "$DNRMF"; dn1="$DNO"; dng "$DNRMF"; dn2="$DNO"; dng "$DNRMF"
case "$dn1$dn2" in *"Denial breaker"*) bad "breaker too early" "$dn1 $dn2" ;; *) ok "breaker on: the first two denials are plain" ;; esac
isdeny && hasbrk && dnjson && case "$DNO" in *"denial 3 in a row"*"park the item"*"Stuck"*"next plan item"*) true ;; *) false ;; esac \
  && ok "breaker on: denial 3 in a row adds one sentence (stop retrying, park under Stuck, move on); still a valid deny" || bad "breaker trip" "$DNO"
[ -f "$DNA/.denials-trip" ] && ok "the first trip leaves a mark for the Stop hook" || bad "trip mark" "missing"
dng "$DNRMF"; isdeny && hasbrk && ok "later denials in the same row keep the sentence" || bad "breaker 4th" "$DNO"
dncase; dnconf '# comment' 'denial_breaker = ON  # inline comment'; dng "$DNRMF"; dng "$DNRMF"; dng "$DNRMF"
hasbrk && ok "denial_breaker = ON with spaces and a comment is read as on" || bad "conf parse" "$DNO"
dncase; dnconf 'denial_breaker=off' 'denial_breaker=on'; dng "$DNRMF"; dng "$DNRMF"; dng "$DNRMF"
! hasbrk && ok "the first denial_breaker line wins (off)" || bad "first line wins" "$DNO"

# "In a row": another reason in between breaks the row; old denials (over 10 minutes) do not count.
dncase; dnconf 'denial_breaker=on'; dnow="$(date +%s)"
printf '%s flag-guard flag-off\n%s flag-guard flag-off\n%s flag-guard stop-write\n' "$dnow" "$dnow" "$dnow" > "$DNA/.denials"; dng "$DNRMF"
isdeny && ! hasbrk && ok "another reason in between breaks the row" || bad "row broken" "$DNO"
printf '%s flag-guard flag-off\n%s flag-guard flag-off\n' $((dnow - 900)) $((dnow - 800)) > "$DNA/.denials"; dng "$DNRMF"
! hasbrk && ok "denials older than 10 minutes do not make a row" || bad "window" "$DNO"
printf '%s flag-guard flag-off\n%s flag-guard flag-off\n' $((dnow - 300)) $((dnow - 200)) > "$DNA/.denials"; dng "$DNRMF"
hasbrk && ok "denials inside 10 minutes do" || bad "window inside" "$DNO"
# 20 in the run, whatever the reasons
: > "$DNA/.denials"; for _ in 1 2 3 4 5 6 7 8 9 10; do printf '%s flag-guard a\n%s task-gate b\n' "$dnow" "$dnow" >> "$DNA/.denials"; done
sed -i.bak '$d' "$DNA/.denials" && rm -f "$DNA/.denials.bak"   # 19 lines
dng "$DNRMF"; case "$DNO" in *"Denial breaker: this run has had 20 guard denials"*) ok "the 20th denial of the run trips the breaker" ;; *) bad "20 total" "$DNO" ;; esac

# The lib on its own: exempt keys, the cap, the summary, never through a link, a missing folder.
dnlib() { DNR="$(HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" "$DNSH" -c '. "$1"; shift; denial_note "$@"; printf "%s" "$R"' _ "$DNLIB" "$@" 2>&1)"; }
dncase; dnconf 'denial_breaker=on'
for _ in 1 2 3 4 5; do dnlib "$DNA" task-gate waiting task; done
[ -z "$DNR" ] && [ "$(dnlines)" = 5 ] && [ ! -e "$DNA/.denials-trip" ] \
  && ok "keys that already say wait or stop are counted but never trip the breaker" || bad "exempt" "$DNR"
for _ in 1 2 3; do dnlib "$DNA" task-gate other-tool task; done
case "$DNR" in *"status=waiting in task.md"*) ok "task mode: the sentence says set status=waiting and tell the user" ;; *) bad "task sentence" "$DNR" ;; esac
dnlib "$DNB/nowhere/.claude/autopilot" flag-guard x run
[ -z "$DNR" ] && [ ! -e "$DNB/nowhere" ] && ok "a missing state folder: nothing created, no error" || bad "missing folder" "$DNR"
dncase; awk 'BEGIN { for (i = 0; i < 200; i++) print "1 flag-guard x" }' > "$DNA/.denials"; dnlib "$DNA" flag-guard y run
[ "$(dnlines)" = 200 ] && ok "the counter file stops growing at 200 lines" || bad "cap" "$(dnlines)"
dnout="$("$DNSH" "$DNLIB" summary "$DNP")"
[ "$dnout" = "guard denials: 200+ (flag-guard 200)" ] && ok "summary at the cap says 200+" || bad "summary cap" "$dnout"
dncase; printf '1 flag-guard a\n2 task-gate b\n3 flag-guard c\n' > "$DNA/.denials"
dnout="$("$DNSH" "$DNLIB" summary "$DNP")"
[ "$dnout" = "guard denials: 3 (flag-guard 2, task-gate 1)" ] && ok "summary: total and per guard" || bad "summary" "$dnout"
dncase; dnout="$("$DNSH" "$DNLIB" summary "$DNP")"; [ "$dnout" = "guard denials: 0" ] && ok "summary: none is 0" || bad "summary 0" "$dnout"
dncase; dnconf 'denial_breaker=on'; echo keep > "$DNB/target$dnn"
if dnlink "$DNB/target$dnn" "$DNA/.denials"; then
  dng "$DNRMF"; isdeny && [ "$(cat "$DNB/target$dnn")" = keep ] && ok "a linked counter file is never written through; the deny stands" || bad "link file" "$(cat "$DNB/target$dnn"): $DNO"
  rm -f "$DNA/.denials"
  dnlink "$DNB/target$dnn" "$DNA/.denials-trip" && { dng "$DNRMF"; dng "$DNRMF"; dng "$DNRMF"; [ "$(cat "$DNB/target$dnn")" = keep ] && ok "a linked trip mark is never written through" || bad "link trip" "changed"; }
  dncase; mkdir -p "$DNB/real$dnn"; printf 'session=s1\n' > "$DNB/real$dnn/on"; rm -rf "$DNA"
  if dnlink "$DNB/real$dnn" "$DNA"; then
    dnlib "$DNA" flag-guard x run; [ ! -e "$DNB/real$dnn/.denials" ] && ok "a linked state folder: nothing written" || bad "link folder" "written"
  else ok "linked folder test skipped (no symlinks here)"; fi
else ok "link tests skipped (no symlinks here)"; fi

# The task gate counts its denials under its decision keys.
dncase; printf 'session=ts1\nnonce=tasknonce1234\nmode=task\n' > "$DNA/on"; dnconf 'denial_breaker=on'
dngt() { DNO="$(printf '{"session_id":"ts1","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{}}' "$DNP" "$1" | HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" CLAUDE_PROJECT_DIR="$DNP" "$DNSH" "$DNT" 2>&1)"; }
dngt WebFetch; dngt WebFetch; dngt WebFetch
isdeny && grep -q '^[0-9]* task-gate other-web$' "$DNA/.denials" && hasbrk && dnjson && case "$DNO" in *"task.md"*) true ;; *) false ;; esac \
  && ok "task gate: denials counted under the decision key; the breaker's task sentence, valid JSON" || bad "task gate" "$DNO; $(cat "$DNA/.denials" 2>/dev/null)"
dngt TodoWrite; [ -z "$DNO" ] && [ "$(dnlines)" = 3 ] && ok "task gate: allowed calls are not counted" || bad "task gate allowed" "$DNO"

# The Stop hook: reminds once after a trip; the flight line carries the count.
dnstop() { DNO="$(printf '{"session_id":"s1","transcript_path":"","hook_event_name":"Stop","stop_hook_active":false}' | HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" CLAUDE_PROJECT_DIR="$DNP" "$DNSH" "$REPO/scripts/autopilot-stop.sh" 2>&1)"; }
dncase; echo '# log' > "$DNA/log.md"; printf '1 flag-guard a\n2 flag-guard a\n' > "$DNA/.denials"; : > "$DNA/.denials-trip"; dnstop
case "$DNO" in *'"decision":"block"'*"Denial breaker"*"park it under Stuck"*) ok "Stop hook: one reminder after a trip" ;; *) bad "stop reminder" "$DNO" ;; esac
[ -f "$DNA/.denials-told" ] && ok "the reminder is marked as told" || bad "told mark" "missing"
dnstop; case "$DNO" in *'"decision":"block"'*) case "$DNO" in *"Denial breaker"*) bad "stop reminder twice" "$DNO" ;; *) ok "Stop hook: no second reminder" ;; esac ;; *) bad "stop second" "$DNO" ;; esac
if [ -n "$DNPY" ] && [ -f "$DNA/flight.jsonl" ]; then
  dnout="$(tail -n 1 "$DNA/flight.jsonl" | "$DNPY" -c 'import json,sys; print(json.loads(sys.stdin.read())["denials"])' 2>&1)"
  [ "$dnout" = 2 ] && ok "flight line: denials = the run's count" || bad "flight denials" "$dnout"
else ok "flight check skipped (no Python or no flight line)"; fi
dncase; echo '# log' > "$DNA/log.md"; dnstop; case "$DNO" in *"Denial breaker"*) bad "stop no trip" "$DNO" ;; *) ok "Stop hook: no trip, no reminder" ;; esac

# The review packet shows the count.
dncase; printf '# Goal\nx\n' > "$DNA/log.md"; printf '1 flag-guard a\n2 task-gate b\n3 flag-guard c\n' > "$DNA/.denials"
HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" "$DNSH" "$REPO/scripts/autopilot-report.sh" "$DNP" >/dev/null 2>&1
grep -q '^Guard denials: 3 (flag-guard 2, task-gate 1)$' "$DNA/report.md" 2>/dev/null && ok "review packet: Guard denials: N (by guard)" || bad "report" "$(grep -i denial "$DNA/report.md" 2>&1)"
dncase; printf '# Goal\nx\n' > "$DNA/log.md"; HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" "$DNSH" "$REPO/scripts/autopilot-report.sh" "$DNP" >/dev/null 2>&1
grep -q '^Guard denials: 0$' "$DNA/report.md" 2>/dev/null && ok "review packet: none is 0" || bad "report 0" "$(grep -i denial "$DNA/report.md" 2>&1)"

# Resets: a real run start removes the counter and the marks (and does not take them for foreign state).
if git --version >/dev/null 2>&1; then
  dncase; rm -f "$DNA/on"; mkdir -p "$DNH/.claude/autopilot-projects"; printf 'project=%s\n' "$DNA" > "$DNH/.claude/autopilot-projects/known"
  printf '1 flag-guard a\n' > "$DNA/.denials"; : > "$DNA/.denials-trip"; : > "$DNA/.denials-told"
  dngc() { GIT_CONFIG_GLOBAL="$DNB/gitconfig" GIT_CONFIG_NOSYSTEM=1 git -C "$DNP" -c user.name=t -c user.email=t@t "$@"; }
  printf '[user]\n\tname = t\n\temail = t@t\n' > "$DNB/gitconfig"
  dngc init -q && echo one > "$DNP/f.txt" && dngc add f.txt && dngc commit -q -m base
  dnout="$(GIT_CONFIG_GLOBAL="$DNB/gitconfig" GIT_CONFIG_NOSYSTEM=1 HOME="$DNH" CLAUDE_CONFIG_DIR="" CLAUDE_CODE_SESSION_ID=dn-sess CLAUDE_PLUGIN_ROOT="" "$DNSH" "$REPO/scripts/autopilot-start.sh" "$DNP" --nonce abcdefgh1234 2>&1)"
  case "$dnout" in STARTED*) [ ! -e "$DNA/.denials" ] && [ ! -e "$DNA/.denials-trip" ] && [ ! -e "$DNA/.denials-told" ] \
      && ok "a run start resets the counter and the marks" || bad "start reset" "$(ls -A "$DNA")" ;;
    *) bad "start with a denial counter" "$dnout" ;; esac
else ok "start reset test skipped (no git)"; fi
grep -q 'for f in .stamp .idle .progress .paused .pace .bgwait .anchored api-error stop .denials .denials-trip .denials-told; do rm -f' "$REPO/scripts/autopilot-start.sh" \
  && grep -q '.on.\*|.denials|.denials-trip|.denials-told) continue' "$REPO/scripts/autopilot-start.sh" \
  && grep -q '"$d/.denials" "$d/.denials-trip" "$d/.denials-told"' "$REPO/scripts/autopilot-task-start.sh" \
  && ok "a run start and a task start reset the counter and marks (and a run start does not take them for foreign state)" || bad "reset" "missing"
dncase; dnconf 'denial_breaker=on'
dnout="$(HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" CLAUDE_PROJECT_DIR="$DNP" "$DNSH" "$REPO/scripts/autopilot-doctor.sh" 2>&1)"
case "$dnout" in *"denial_breaker"*) bad "doctor on" "$(printf '%s' "$dnout" | grep denial_breaker)" ;; *) ok "doctor: denial_breaker=on is a known key" ;; esac
dnconf 'denial_breaker=maybe'
dnout="$(HOME="$DNH" CLAUDE_CONFIG_DIR="$DNH/.claude" CLAUDE_PROJECT_DIR="$DNP" "$DNSH" "$REPO/scripts/autopilot-doctor.sh" 2>&1)"
case "$dnout" in *"denial_breaker=maybe is neither on nor off"*) ok "doctor: a bad denial_breaker value is named" ;; *) bad "doctor bad" "$(printf '%s' "$dnout" | tail -5)" ;; esac
grep -q '^denial_breaker=off$' "$REPO/docs/guide.md" && grep -q '^denial_breaker=off$' "$REPO/docs/guide.ru.md" \
  && grep -q 'autopilot-denials.sh' "$REPO/docs/architecture.md" && grep -q 'denial_breaker' "$REPO/CHANGELOG.md" \
  && ok "docs: config blocks (en, ru), architecture, CHANGELOG" || bad "denial docs" "missing"
rm -rf "$DNB"
[ -n "${standalone:-}" ] && { echo "passed $pass failed $fails"; [ "$fails" = 0 ]; }
