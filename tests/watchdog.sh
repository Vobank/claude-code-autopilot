#!/usr/bin/env bash
# Tests of scripts/autopilot-watchdog.sh (#48) and where it is surfaced: the status line, the doctor, the flag guard and
# the start. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO) or run alone.
# shellcheck disable=SC2016
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  printf '[user]\n\tname = t\n\temail = t@t\n' > "$ROOT/gitconfig"
  export GIT_CONFIG_GLOBAL="$ROOT/gitconfig" GIT_CONFIG_NOSYSTEM=1
  standalone=1
fi
echo "watchdog"
WD="$REPO/scripts/autopilot-watchdog.sh"
WSH="${TEST_BASH:-bash}"
WT="$ROOT/watchdog-t"; mkdir -p "$WT"
WNOW="$(date +%s)"
# wago <minutes> <file>: set a file's mtime to N minutes in the past (GNU and BSD date)
wago() { local t=$((WNOW - $1 * 60)) s; s="$(date -d "@$t" +%Y%m%d%H%M.%S 2>/dev/null || date -r "$t" +%Y%m%d%H%M.%S)"; touch -t "$s" "$2"; }
# wcase: a fresh config folder and a project "with space" whose flag is owned by session own-1, transcript fresh
wk=0
wcase() {
  wk=$((wk + 1)); WC="$WT/c$wk/cfg"; WP="$WT/c$wk/pro ject"; WA="$WP/.claude/autopilot"
  mkdir -p "$WC/projects/p" "$WA"; echo "# log" > "$WA/log.md"
  printf 'session=own-1\nnonce=secretnonce42\n' > "$WA/on"; printf '{}\n' > "$WC/projects/p/own-1.jsonl"
}
wd() { WOUT="$(CLAUDE_CONFIG_DIR="$WC" "$WSH" "$WD" "$WP" 2>&1)"; WCODE=$?; WL1="${WOUT%%$'\n'*}"; }
wstate() { local s="${WL1#state=}"; printf '%s' "${s%% *}"; }
wexpect() {   # wexpect <name> <state> [fragment of the whole output]
  if [ "$WCODE" != 0 ] || [ "$(wstate)" != "$2" ]; then bad "$1" "exit $WCODE, want state=$2: $WOUT"; return; fi
  if [ -n "${3:-}" ]; then case "$WOUT" in *"$3"*) ;; *) bad "$1" "output lacks «$3»: $WOUT"; return ;; esac; fi
  ok "$1"
}

# ---- the four states ----
wcase; rm -f "$WA/on"; wd; wexpect "no flag: off" off "autopilot: off"
wcase; wd; wexpect "fresh owner transcript: alive" alive "alive (last activity"
case "$WOUT" in *continue:*|*end:*) bad "alive: no recovery lines" "$WOUT" ;; *) ok "alive: no recovery lines" ;; esac
case "$WL1" in "state=alive session=own-1 mode=run heartbeat=transcript heartbeat_age="[0-9]*" last_stop_age=- stale_minutes=30 wait=-") ok "line 1 is machine-readable key=value" ;; *) bad "line 1 format" "$WL1" ;; esac
case "$WOUT" in *secretnonce42*) bad "the nonce is never printed" "$WOUT" ;; *) ok "the nonce is never printed" ;; esac
wago 40 "$WC/projects/p/own-1.jsonl"; wd; wexpect "owner transcript quiet for 40 min: dead" dead "looks dead (no activity for 40 min"
case "$WOUT" in *"continue: cd '$WP' && claude --resume own-1"*"end: /autopilot:stop"*) ok "dead: the exact resume command (in the quoted project folder) and /autopilot:stop" ;; *) bad "dead recovery lines" "$WOUT" ;; esac
case "$WL1" in *"heartbeat_age=24"[0-9][0-9]" "*) ok "dead: heartbeat_age in seconds" ;; *) bad "heartbeat_age" "$WL1" ;; esac
: > "$WA/.stamp"; wago 41 "$WA/.stamp"; wd
case "$WL1" in *"last_stop_age=24"[0-9][0-9]" "*) ok "last_stop_age: the age of the Stop hook's .stamp" ;; *) bad "last_stop_age" "$WL1" ;; esac
printf 'stale_minutes=45\nstale_minutes=5\n' > "$WC/autopilot.conf"; wd; wexpect "stale_minutes=45 (the first occurrence counts): 40 min is alive" alive
printf 'stale_minutes=0\n' > "$WC/autopilot.conf"; wd; wexpect "stale_minutes=0: never stale" alive "never counts as gone"
rm -f "$WC/autopilot.conf"; printf '[autopilot]\nstale_minutes = 60\n' > "$WC/vobank.conf"; wd
wexpect "stale_minutes from the family profile (autopilot.conf sets none)" alive
wcase; rm -f "$WC/projects/p/own-1.jsonl"; wd; wexpect "no transcript of the owner at all: dead" dead "no transcript of that session found"
# a recorded wait: silent
wcase; wago 90 "$WC/projects/p/own-1.jsonl"; printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused"; wd
wexpect "5-hour pause, reset ahead: silent" silent "paused by the 5-hour limit until"
case "$WL1" in *" wait=paused") ok "silent: wait=paused on line 1" ;; *) bad "wait field" "$WL1" ;; esac
case "$WOUT" in *"claude --resume own-1"*) ok "silent: the resume line too (a closed session cannot be told from disk)" ;; *) bad "silent resume" "$WOUT" ;; esac
printf '%s 70\r\n' $((WNOW + 3600)) > "$WA/.paused"; wd; wexpect "a pause marker with CRLF: still a pause" silent
printf '%s 70\n' $((WNOW - 60)) > "$WA/.paused"; wd; wexpect "pause whose reset has passed: dead" dead
printf '%s\n' $((WNOW + 3600)) > "$WA/.paused"; wd; wexpect "one-field (legacy) pause marker: dead" dead
printf '%s 70\n' $((WNOW + 30000)) > "$WA/.paused"; wd; wexpect "pause reset more than 5 hours ahead: dead" dead
: > "$WA/paused-user"; rm -f "$WA/.paused"; wd; wexpect "a user's pause is not a recorded wait (as in the doctor): dead" dead
# a task waiting for its user
wtask() { printf 'session=own-1\nnonce=secretnonce42\nmode=task\n' > "$WA/on"; printf 'goal=g\nstatus=%s\n\n## Checklist\n- [ ] a\n' "$1" > "$WA/task.md"; }
wcase; wago 90 "$WC/projects/p/own-1.jsonl"; wtask waiting; printf 'started=%s\nended=\nwait_at=%s\n' $((WNOW - 900)) $((WNOW - 600)) > "$WA/task-state"; wd
wexpect "task waiting for its user (under 12 h): silent" silent "the task waits for its user since"
case "$WL1" in *" mode=task "*" wait=task") ok "task: mode=task, wait=task" ;; *) bad "task fields" "$WL1" ;; esac
mkdir -p "$WT/alone"; cp "$WD" "$WT/alone/"; WOUT="$(CLAUDE_CONFIG_DIR="$WC" "$WSH" "$WT/alone/autopilot-watchdog.sh" "$WP" 2>&1)"; WL1="${WOUT%%$'\n'*}"
[ "$(wstate)" = silent ] && ok "a copy without the task library (the status line's) reads the task's status= too" || bad "lone copy task" "$WOUT"
printf 'started=%s\nended=\nwait_at=%s\n' $((WNOW - 50000)) $((WNOW - 46000)) > "$WA/task-state"; wd; wexpect "task waiting for over 12 hours: dead" dead
printf 'started=%s\nended=time\nwait_at=%s\n' $((WNOW - 900)) $((WNOW - 600)) > "$WA/task-state"; wd; wexpect "an ended task: dead" dead
wtask running; printf 'started=%s\nended=\nwait_at=0\n' $((WNOW - 900)) > "$WA/task-state"; wd; wexpect "a running task whose session is quiet: dead" dead
# a flag not claimed by a session yet: judged by the log, no resume line (no id to resume)
wcase; printf 'nonce=secretnonce42\n' > "$WA/on"; wd; wexpect "unclaimed flag, fresh log: alive" alive
case "$WL1" in *" heartbeat=log "*) ok "unclaimed: heartbeat=log" ;; *) bad "unclaimed heartbeat" "$WL1" ;; esac
wago 120 "$WA/log.md"; wd; wexpect "unclaimed flag, old log: dead" dead "end: /autopilot:stop"
case "$WOUT" in *continue:*) bad "unclaimed: no resume line" "$WOUT" ;; *) ok "unclaimed: no resume line (no session to resume)" ;; esac
# links: never a run of this project
wcase; mkdir -p "$WT/real$wk"; printf 'session=own-1\n' > "$WT/real$wk/on"; rm -f "$WA/on"
if ln -s "$WT/real$wk/on" "$WA/on" 2>/dev/null && [ -L "$WA/on" ]; then wd; wexpect "a linked flag: off" off "linked"; else ok "linked flag (skipped: no symlinks here)"; fi
# read-only
wcase; wago 40 "$WC/projects/p/own-1.jsonl"; printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused"
wsnap() { find "$WT/c$wk" -print | sort; find "$WT/c$wk" -type f -exec cksum {} + | sort; }
wbefore="$(wsnap)"; wd; [ "$(wsnap)" = "$wbefore" ] && [ -f "$WA/on" ] && ok "read-only: nothing written, moved or deleted (the flag stays)" || bad "watchdog read-only" "changed"
CLAUDE_CONFIG_DIR="$WC" "$WSH" "$WD" --x >/dev/null 2>&1; [ $? = 2 ] && ok "unknown option: exit 2" || bad "unknown option" "exit not 2"
# one confcat: the same as every other autopilot.conf reader
[ "$(sed -n '/^confcat() {/,/^}/p' "$WD")" = "$(sed -n '/^confcat() {/,/^}/p' "$REPO/scripts/autopilot-stop.sh")" ] \
  && ok "the watchdog carries the same confcat as the Stop hook" || bad "watchdog confcat" "differs"

# ---- the doctor applies the same rule (and now names the resume command) ----
WDOC="$REPO/scripts/autopilot-doctor.sh"
wdoc() { DOUT="$(HOME="$WT/c$wk/home" CLAUDE_CONFIG_DIR="$WC" CLAUDE_PROJECT_DIR="$WP" "$WSH" "$WDOC" "$WP" 2>/dev/null)"; }
agree=""
for fx in fresh old pause task-wait task-old unclaimed-old; do
  wcase
  case "$fx" in
    old) wago 40 "$WC/projects/p/own-1.jsonl" ;;
    pause) wago 40 "$WC/projects/p/own-1.jsonl"; printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused" ;;
    task-wait) wago 40 "$WC/projects/p/own-1.jsonl"; wtask waiting; printf 'started=%s\nended=\nwait_at=%s\n' $((WNOW - 900)) $((WNOW - 600)) > "$WA/task-state" ;;
    task-old) wago 40 "$WC/projects/p/own-1.jsonl"; wtask waiting; printf 'started=%s\nended=\nwait_at=%s\n' $((WNOW - 50000)) $((WNOW - 46000)) > "$WA/task-state" ;;
    unclaimed-old) printf 'nonce=secretnonce42\n' > "$WA/on"; wago 120 "$WA/log.md" ;;
  esac
  wd; wdoc; dorph=0; case "$DOUT" in *"orphaned flag"*|*"orphaned task flag"*) dorph=1 ;; esac
  wdead=0; [ "$(wstate)" = dead ] && wdead=1
  [ "$dorph" = "$wdead" ] || agree="$agree $fx(doctor orphaned=$dorph, watchdog $(wstate))"
done
[ -z "$agree" ] && ok "doctor and watchdog agree: orphaned exactly when dead (6 cases)" || bad "doctor vs watchdog" "$agree"
wcase; wago 40 "$WC/projects/p/own-1.jsonl"; wdoc
case "$DOUT" in *"claude --resume own-1 (run in $WP) continues it in its own session"*"/autopilot:stop"*) ok "doctor: an orphaned flag's fix names claude --resume <id> first" ;; *) bad "doctor resume fix" "$DOUT" ;; esac
printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused"; wdoc
case "$DOUT" in *"not orphaned"*"if that session was closed: claude --resume own-1"*) ok "doctor: a silent run says how to resume if its session was closed" ;; *) bad "doctor silent resume" "$DOUT" ;; esac

# ---- the status line: a marker in another session while the run's session is gone (cached for a minute) ----
WLINE="$REPO/scripts/autopilot-statusline.sh"
wline() { WOUT="$(printf '{"session_id":"%s","workspace":{"project_dir":"%s"}}' "$1" "$WP" | HOME="$WT/c$wk/home" CLAUDE_CONFIG_DIR="$WC" "$WSH" "$WLINE" 2>&1)"; }
wcase; wline other-2
[ -z "$WOUT" ] && ok "status line: another session's live run shows nothing (as before)" || bad "status line live other" "$WOUT"
rm -f "$WC/autopilot-watch"; wago 40 "$WC/projects/p/own-1.jsonl"; wline other-2
case "$WOUT" in *"⚠ autopilot: left on, its session is gone (/autopilot:status)"*) ok "status line: another session's dead run is marked" ;; *) bad "status line dead marker" "$WOUT" ;; esac
grep -q " own-1 dead $WP\$" "$WC/autopilot-watch" 2>/dev/null && ok "status line: the answer is cached in <config>/autopilot-watch" || bad "watch cache" "$(cat "$WC/autopilot-watch" 2>&1)"
printf '{}\n' > "$WC/projects/p/own-1.jsonl"; wline other-2
case "$WOUT" in *"left on"*) ok "status line: within a minute the cached answer is used (no fork)" ;; *) bad "status line cache used" "$WOUT" ;; esac
printf '%s own-1 dead %s\n' $((WNOW - 120)) "$WP" > "$WC/autopilot-watch"; wline other-2
[ -z "$WOUT" ] && ok "status line: an answer older than a minute is checked again (the session came back)" || bad "status line cache expiry" "$WOUT"
rm -f "$WC/autopilot-watch"; wago 40 "$WC/projects/p/own-1.jsonl"; printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused"; wline other-2
case "$WOUT" in *"autopilot: on in another session, silent (waiting)"*) ok "status line: a silent run is marked as such" ;; *) bad "status line silent" "$WOUT" ;; esac
rm -f "$WC/autopilot-watch" "$WA/.paused"; wline own-1
case "$WOUT" in *"autopilot: on"*) case "$WOUT" in *"left on"*) bad "status line owner" "$WOUT" ;; *) ok "status line: the owner's own session shows on, never the dead marker" ;; esac ;; *) bad "status line owner" "$WOUT" ;; esac
[ ! -e "$WC/autopilot-watch" ] && ok "status line: the owner's session never runs the watchdog" || bad "owner watch" "cache written"

# ---- the flag guard: the denial stands; in another session it names the way back ----
WGUARD="$REPO/scripts/autopilot-flag-guard.sh"
wguard() { WOUT="$(printf '{"session_id":"%s","tool_name":"Bash","tool_input":{"command":"rm -f .claude/autopilot/on"}}' "$1" | HOME="$WT/c$wk/home" CLAUDE_CONFIG_DIR="$WC" CLAUDE_PROJECT_DIR="$WP" "$WSH" "$WGUARD" 2>&1)"; }
wjson() { if command -v python >/dev/null 2>&1 && python -c 1 >/dev/null 2>&1; then printf '%s' "$1" | python -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; else return 0; fi; }
wcase; wago 40 "$WC/projects/p/own-1.jsonl"; wguard other-2
case "$WOUT" in *'"permissionDecision":"deny"'*"belongs to the run of another session (own-1), and that session looks dead"*"claude --resume own-1 in $WP"*"/autopilot:stop"*) ok "guard: another session's dead run - still denied, with the resume line" ;; *) bad "guard dead other" "$WOUT" ;; esac
wjson "$WOUT" && ok "guard: that denial is valid JSON" || bad "guard JSON" "$WOUT"
wguard own-1
case "$WOUT" in *'"permissionDecision":"deny"'*"you may not switch autopilot off yourself"*) ok "guard: the owner's own session gets the usual denial" ;; *) bad "guard owner" "$WOUT" ;; esac
printf '{}\n' > "$WC/projects/p/own-1.jsonl"; wguard other-2
case "$WOUT" in *'"permissionDecision":"deny"'*"you may not switch autopilot off yourself"*) ok "guard: another session's live run - the usual denial" ;; *) bad "guard live other" "$WOUT" ;; esac

# ---- the start: taking over a dead run is said; a refusal names the resume command ----
if git --version >/dev/null 2>&1; then
  WSTART="$REPO/scripts/autopilot-start.sh"
  wstart() {
    git -C "$WP" init -q 2>/dev/null; git -C "$WP" checkout -q -b main 2>/dev/null; printf 'one\n' > "$WP/f.txt"
    git -C "$WP" add f.txt && git -C "$WP" -c commit.gpgsign=false commit -q -m base
    mkdir -p "$WC/autopilot-projects"; printf 'project=%s\n' "$WA" > "$WC/autopilot-projects/known"
    WOUT="$(HOME="$WT/c$wk/home" CLAUDE_CONFIG_DIR="$WC" CLAUDE_CODE_SESSION_ID=new-3 CLAUDE_PLUGIN_ROOT="" "$WSH" "$WSTART" "$WP" --nonce abcdefgh1234 2>&1)"; WCODE=$?
  }
  wcase; wago 40 "$WC/projects/p/own-1.jsonl"; wstart
  case "$WCODE:$WOUT" in 0:STARTED*"tell user: the run of session own-1 had been silent for over 30 min"*"takes it over"*) ok "start: taking over a dead run is told, never silent" ;; *) bad "start takeover tell" "$WCODE: $WOUT" ;; esac
  wcase; wago 40 "$WC/projects/p/own-1.jsonl"; printf '%s 70\n' $((WNOW + 3600)) > "$WA/.paused"; wstart
  case "$WCODE:$WOUT" in 2:REFUSED*"claude --resume own-1 (run in "*"pro ject)"*) ok "start: a silent run of another session is refused, with its resume command" ;; *) bad "start refuse resume" "$WCODE: $WOUT" ;; esac
else ok "start checks (skipped: no git)"; fi

# ---- docs and skills ----
grep -q 'autopilot-watchdog.sh' "$REPO/skills/status/SKILL.md" && ok "status skill runs the watchdog for another session's run" || bad "status skill" "no watchdog"
grep -q 'scripts/autopilot-watchdog.sh' "$REPO/docs/architecture.md" && ok "architecture: the watchdog is in the scripts table" || bad "architecture" "missing"
grep -q 'autopilot-watchdog.sh' "$REPO/scripts/autopilot-start.sh" && ok "start copies the watchdog next to the status line" || bad "start copy" "missing"
[ -n "${standalone:-}" ] && { echo "passed $pass failed $fails"; [ "$fails" = 0 ]; }
