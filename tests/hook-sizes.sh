#!/usr/bin/env bash
# Output-size audit of the hooks that put text in front of the model (issue #49). Sourced by tests/run.sh (uses its
# ok/bad/new_case/hook/gitq helpers, $ROOT, $NOW, $SH, $HOOK, $REPO).
# shellcheck shell=bash disable=SC2016
# The limit, from the hooks docs (https://code.claude.com/docs/en/hooks, checked 2026-12-14, "Hook output cap"): a hook's
# additionalContext, systemMessage and initialUserMessage strings and its plain stdout are capped at 10,000 characters,
# each string on its own. Over the cap Claude Code saves the output to a file and shows the model that file's path and
# a preview of the first 2,000 characters, without asking it to read the file. So the budget here is 9,000: below the cap
# with room for the JSON escaping the docs do not count, and every worst case must fit it with its most important text first.
echo
echo "Hook output sizes (worst case under the 10,000-character hook-output cap)"
SZB=9000
SZLOG="$ROOT/sizes.txt"; : > "$SZLOG"
SZW="$(head -c 1990 /dev/zero | tr '\0' 'w')"   # a phone message of the server's longest size (2000 characters with its label)
# szchk <name> <chars>: record the measured size, fail over the budget
szchk() { printf '%s %s\n' "$1" "$2" >> "$SZLOG"; [ "$2" -le "$SZB" ] && ok "$1: worst case $2 characters (budget $SZB)" || bad "$1 size" "$2 characters, budget $SZB"; }
# szreason: the decoded block reason of $OUT as UTF-8 (Python), else the raw JSON; szlen <text>: its length in characters
szreason() { if [ -n "$PY" ]; then printf '%s' "$OUT" | utf8 'import json; sys.stdout.buffer.write(json.loads(s)["reason"].encode("utf-8"))'; else printf '%s' "$OUT"; fi; }
szlen() { if [ -n "$PY" ]; then printf '%s' "$1" | utf8 'print(len(s))'; else printf '%s' "${#1}"; fi; }

# ---- the Stop hook: a continue reason with every note that has a trigger here, a long path, phone messages ----
new_case
LONGD="$(printf 'd%.0s' $(seq 1 120))"
P="$C/$LONGD/proj"; A="$P/.claude/autopilot"; mkdir -p "$A"; H="$C/home-$LONGD"; mkdir -p "$H/.claude"
printf '.claude/\n' > "$P/.gitignore"; echo "# log" > "$A/log.md"
gitq init -q; echo a > "$P/f"; gitq add -A; gitq commit -qm start; gitq tag autopilot-start-20261203-0600
printf 'session=sz-1\nnonce=szNonce123456\n' > "$A/on"; SID=sz-1
printf 'tag=autopilot-start-20261203-0600\nmode=worktree\nflag=123456\nsign=off\n' > "$A/run"   # no worktree record: wtnote + wtfix
printf 'error=rate_limit\nat=%s\n' "$NOW" > "$A/api-error"
printf 'daily_budget=5\n' > "$H/.claude/autopilot.conf"                                         # no limit data: limnote + dbnote
echo b > "$P/f"; gitq commit -qam work; c="$(git -C "$P" rev-parse HEAD)"
printf '{"commit": "%s", "round": 1, "type": "review", "verdict": "nits and one critical hole"}\n' "$c" > "$A/receipt-log.jsonl"
printf 'converged\n' > "$A/stop"                                                                   # a refused convergence: convnote
IBX="$H/.claude/autopilot-remote/inbox/sz-1"; mkdir -p "$IBX"
for i in 1 2 3 4 5 6; do printf 'm%s %s\n' "$i" "$SZW" > "$IBX/0000000000000000000$i-a.msg"; done
hook; R0="$(szreason)"
case "$R0" in *"AUTOPILOT IS ON"*"Isolation: this run started in its own git worktree"*"Find the run's worktree"*) ok "Stop worst case: the reason carries the worktree notes" ;; *) bad "Stop worst case notes" "$R0" ;; esac
case "$R0" in *"MESSAGE FROM THE USER"*"previous turn ended on an API error"*) ok "Stop worst case: the phone messages and the API-error note are in it" ;; *) bad "Stop worst case api/phone" "$R0" ;; esac
szchk "Stop hook, every-stop reason with notes and the phone budget (4500) used" "$(szlen "$R0")"
printf '  note: %s\n' "$(case "$R0" in *"lower-priority note(s) out"*) echo "some notes were left out at this size" ;; *) echo "no note had to be left out" ;; esac)" >> "$SZLOG"

# With the rank: where room is short, the lowest-ranked notes go first, whole, and the reason says so.
rmax_probe="$(grep -a -m1 '^rmax=' "$HOOK" | cut -d= -f2)"
[ "$rmax_probe" -le 10000 ] && ok "Stop hook: the reason ceiling rmax=$rmax_probe is under the 10,000-character cap" || bad "rmax" "$rmax_probe"

# fit() itself, taken from the hook: notes are added whole, in order, until one does not fit; everything after it is left
# out (a lower-ranked note never jumps the queue), and the reason names how many.
eval "$(sed -n '/^fit() {/,/^}/p' "$HOOK")"
rmax=1000; phone=""; n1="$(printf 'a%.0s' $(seq 1 300))."; n2="$(printf 'b%.0s' $(seq 1 600))."; n3="short note."
fit "head " "$n1" "$n2" "$n3"
case "$R" in "head $n1 (Autopilot left 2 lower-priority note(s) out"*"10,000-character hook-output limit"*) [ "${#R}" -le 1000 ] && ok "fit(): the first note fits, the next does not and neither does the one after it (whole, in order, named)" || bad "fit length" "${#R}" ;; *) bad "fit order" "$R" ;; esac
phone="$(printf 'p%.0s' $(seq 1 800))"; fit "head " "$n1" "$n3"
case "$R" in "head "*"left 2 lower-priority"*) ok "fit(): the phone part counts against the ceiling" ;; *) bad "fit phone" "$R" ;; esac
rmax=9000; phone=""; fit "head " "" "$n1"
[ "$R" = "head $n1" ] && ok "fit(): an empty note is skipped and nothing is said when everything fits" || bad "fit all" "$R"

# ---- a switch-off with a pile of waiting phone messages: the budget keeps it whole and the rest is reported ----
new_case; printf 'session=sz-3\n' > "$A/on"; SID=sz-3; printf 'stop=1\n' > "$A/stop"
IBX="$H/.claude/autopilot-remote/inbox/sz-3"; mkdir -p "$IBX"
for i in 10 11 12 13 14 15 16 17 18 19; do printf 'm%s %s\n' "$i" "$SZW" > "$IBX/000000000000000000$i-a.msg"; done
hook; R3="$(szreason)"
szchk "Stop hook, switch-off reason with 10 waiting phone messages" "$(szlen "$R3")"
case "$R3" in *"more message(s) from the phone were NOT delivered"*) ok "Stop: phone messages beyond the budget are reported as not delivered, never cut" ;; *) bad "Stop off overflow" "${R3:0:300}" ;; esac
hook; R4="$(szreason)"
case "$R4" in *"AUTOPILOT IS OFF. Repeated"*) szchk "Stop hook, the repeated switch-off reason (.offnote)" "$(szlen "$R4")" ;; *) bad "Stop repeated off reason" "${R4:0:300}" ;; esac

# ---- SessionStart: a huge log and a long plugin path ----
SSH="$REPO/scripts/autopilot-session-start.sh"
new_case; printf 'session=sz-4\n' > "$A/on"
{ printf '# Goal\n'; for i in 1 2 3 4 5 6; do printf 'Ж%.0s' $(seq 1 400); printf '\n'; done
  printf '# Bar\n'; for i in $(seq 1 60); do printf -- '- [ ] criterion %s ' "$i"; printf 'ж%.0s' $(seq 1 300); printf '\n'; done
  printf '# Plan\n- [ ] '; printf 'п%.0s' $(seq 1 3000); printf '\n'; } > "$A/log.md"
SSOUT="$(printf '{"session_id":"sz-4","source":"compact"}' | HOME="$H" CLAUDE_PROJECT_DIR="$P" CLAUDE_PLUGIN_ROOT="$C/$LONGD/plugin" "$SH" "$SSH")"
if [ -n "$PY" ]; then SSN="$(printf '%s' "$SSOUT" | utf8 'import json; print(len(json.loads(s)["hookSpecificOutput"]["additionalContext"]))')"; else SSN="${#SSOUT}"; fi
szchk "SessionStart hook, a huge log and a long plugin path" "$SSN"

# ---- UserPromptSubmit (start intent): the start message with a long config path ----
INT="$REPO/scripts/autopilot-start-intent.sh"
new_case; rm -f "$A/on"; CD="$C/cfg-$LONGD"; mkdir -p "$CD"
IOUT="$(printf '{"session_id":"sz-5","transcript_path":"","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"/autopilot make it better for 3 hours"}' "$P" | HOME="$H" CLAUDE_CONFIG_DIR="$CD" CLAUDE_PROJECT_DIR="$P" "$SH" "$INT" 2>/dev/null)"
[ -n "$IOUT" ] && szchk "start-intent hook, the start message with a long config path" "$(szlen "$IOUT")" || bad "start-intent output" "nothing printed"
new_case; printf 'session=sz-6\n' > "$A/on"
IOUT="$(printf '{"session_id":"sz-6","transcript_path":"","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"stop"}' "$P" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INT" 2>/dev/null)"
[ -n "$IOUT" ] && szchk "start-intent hook, the bare-stop message" "$(szlen "$IOUT")" || ok "start-intent hook: the bare-stop path printed nothing here (nothing to measure)"

# ---- StopFailure: its output is ignored and it prints nothing ----
SFH="$REPO/scripts/autopilot-stop-failure.sh"
new_case; printf 'session=sz-7\n' > "$A/on"
SFO="$(printf '{"session_id":"sz-7","cwd":"%s","hook_event_name":"StopFailure","error":"rate_limit","error_details":"%s"}' "$P" "$(head -c 5000 /dev/zero | tr '\0' 'e')" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$SFH" 2>&1)"
[ -z "$SFO" ] && ok "StopFailure hook: prints nothing (0 characters), whatever the error details" || bad "StopFailure output" "${#SFO} characters"
# The review packet (scripts/autopilot-report.sh) is a file for the user; no hook injects it.
grep -q 'autopilot-report' "$REPO/hooks/hooks.json" && bad "report in hooks.json" "a hook now injects the review packet: audit its size" || ok "the review packet is not injected by any hook (no size to audit)"
printf 'Hook output sizes (characters), worst cases:\n'; sed 's/^/  /' "$SZLOG"
