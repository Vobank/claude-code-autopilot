# The weekly unlock needs the user's own "yes-yes-yes" (#47): the prompt hook records it, the Stop hook requires the
# start script's run record beside .claude/autopilot/unlocked under the plugin (the start script's side: tests/start.sh,
# the flag guard's: the record-folder checks in tests/run.sh).
# Sourced by tests/run.sh (uses new_case, usage, hook, expect, mklink, ok, bad).
# shellcheck shell=bash disable=SC2016
echo
echo "Weekly unlock: the user's own yes-yes-yes (prompt hook record, Stop hook check)"
ULK_INTENT="$REPO/scripts/autopilot-start-intent.sh"
ulk_intent() { printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"%s"}' "$SID" "$P" "$1" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$ULK_INTENT" >/dev/null 2>>"$ERR"; }
ulk_rec() { printf '%s' "$H/.claude/autopilot-unlockreq/$SID"; }
ulk_yes() {   # ulk_yes <name> <prompt>: the prompt writes this session's record
  new_case; rm -f "$A/on"; SID=ul1; ulk_intent "$2"
  if [ -f "$(ulk_rec)" ] && grep -q "^at=[0-9]" "$(ulk_rec)" && grep -qx "session=$SID" "$(ulk_rec)"; then ok "$1"; else bad "$1" "no record: $(ls -A "$H/.claude" 2>&1)"; fi
}
ulk_no() {   # ulk_no <name> <prompt>: no record
  new_case; rm -f "$A/on"; SID=ul1; ulk_intent "$2"
  if [ ! -e "$(ulk_rec)" ]; then ok "$1"; else bad "$1" "recorded: $(cat "$(ulk_rec)")"; fi
}
ulk_yes "unlock record: yes-yes-yes"                   'yes-yes-yes'
ulk_yes "unlock record: Yes-Yes-Yes! (case, end punctuation)" 'Yes-Yes-Yes!'
ulk_yes "unlock record: «да-да-да»"                    'да-да-да'
ulk_yes "unlock record: «Дадада» (no hyphens)"         'Дадада'
ulk_yes "unlock record: «ДА ДА ДА.» (spaces, caps, a dot)" 'ДА ДА ДА.'
ulk_no  "no unlock record: a bare yes"                 'yes'
ulk_no  "no unlock record: «да»"                       'да'
ulk_no  "no unlock record: yes-yes (two)"              'yes-yes'
ulk_no  "no unlock record: yes-yes-yes inside a longer message" 'yes-yes-yes, and then fix the parser'
ulk_no  "no unlock record: four times"                 'да-да-да-да'
ulk_no  "no unlock record: a notification wrapping it (not the whole message)" '<task-notification>yes-yes-yes</task-notification>'
new_case; rm -f "$A/on"; SID=ul1
printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","source":"scheduled","prompt":"yes-yes-yes"}' "$SID" "$P" \
  | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$ULK_INTENT" >/dev/null 2>>"$ERR"
[ ! -e "$(ulk_rec)" ] && ok "no unlock record: a scheduler fire (source) saying yes-yes-yes" || bad "unlock record scheduler" "recorded"
new_case; rm -f "$A/on"; SID=ul1; mkdir -p "$C/elsewhere"; mklink "$C/elsewhere" "$H/.claude/autopilot-unlockreq" && {
  ulk_intent 'yes-yes-yes'; [ -z "$(ls -A "$C/elsewhere")" ] && ok "no unlock record through a linked record folder" || bad "unlock record link" "$(ls -A "$C/elsewhere")"; }

# The Stop hook: week over the threshold, .claude/autopilot/unlocked present
ulk_on() {   # the user's start record too (#85): without it the plugin's Stop hook would not hold the run at all
  printf 'session=ul2\nnonce=ulknonce12345\n' > "$A/on"; SID=ul2; usage 10 3600 80 259200; touch "$A/unlocked"
  mkdir -p "$H/.claude/autopilot-startreq"; printf 'session=ul2\nat=%s\n' "$NOW" > "$H/.claude/autopilot-startreq/ul2"
}
new_case; ulk_on; PLUGIN="$REPO"; hook; PLUGIN=""
expect "plugin: unlocked file without the run's unlock record: the weekly limit still switches off" off "weekly limit"
new_case; ulk_on; mkdir -p "$H/.claude/autopilot-unlockreq"; printf 'session=ul2\nat=%s\n' "$NOW" > "$H/.claude/autopilot-unlockreq/run.ulknonce12345"; PLUGIN="$REPO"; hook; PLUGIN=""
expect "plugin: unlocked file + the start script's run record: keeps working past the weekly threshold" continue "$ON"
new_case; ulk_on; mkdir -p "$H/.claude/autopilot-unlockreq"; : > "$H/.claude/autopilot-unlockreq/run.othernonce1234"; PLUGIN="$REPO"; hook; PLUGIN=""
expect "plugin: another run's unlock record does not count" off "weekly limit"
new_case; ulk_on; hook
expect "standalone (no plugin, no prompt hook): the unlocked file alone still counts, as before" continue "$ON"
