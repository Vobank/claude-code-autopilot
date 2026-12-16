# Issue #85: writes to the run flag are guarded (Bash, PowerShell and the file tools), and under the plugin a run is held
# only on the user's word (the prompt hook's start record, bound to the run's nonce by its first stop).
# Sourced by tests/run.sh after the flag guard section (uses gp, gpm, gpw, gpu, grun, gdeny, gallow, gall, gflag,
# new_case, usage, hook, expect, mklink, ok, bad).
# shellcheck shell=bash disable=SC2016
echo
echo "Flag writes (#85): the guard denies writing the live flag; reads and other files pass"
gflag
o="$(gall deny Bash 'printf x > .claude/autopilot/on' 'printf x >| .claude/autopilot/on' ': > .claude/autopilot/on' \
  'echo until=1 >> .claude/autopilot/on' 'echo x &> .claude/autopilot/on' 'cp /dev/null .claude/autopilot/on' 'ln -sf x .claude/autopilot/on' \
  'echo x | tee -a .claude/autopilot/on' 'truncate -s 0 .claude/autopilot/on' 'mv x .claude/autopilot/on' 'install x .claude/autopilot/on' \
  'dd if=/dev/null of=.claude/autopilot/on' 'sed -i s/a/b/ .claude/autopilot/on' 'perl -pi -e s/a/b/ .claude/autopilot/on' \
  "python -c \\\"open('.claude/autopilot/on','w').write('x')\\\"" "python3 -c \\\"open('.claude/autopilot/on', 'a').write('until=1')\\\"" \
  "node -e \\\"require('fs').writeFileSync('.claude/autopilot/on','x')\\\"" 'cd .claude/autopilot && printf x > on' \
  "printf x > '$gpu/.claude/autopilot/on'" 'bash -c \"printf x > .claude/autopilot/on\"' 'echo ok; printf session= > .claude/autopilot/on')"
[ -z "$o" ] && ok "flag writes: redirections (> >> >| &>), cp, ln, tee, truncate, mv, install, dd, sed -i, perl -i, python/node writes, bash -c are denied" || bad "flag writes bash" "allowed:$o"
o="$(gall deny PowerShell 'Set-Content .claude\\autopilot\\on x' 'sc .claude/autopilot/on x' 'Clear-Content .claude/autopilot/on' \
  'New-Item -Force .claude/autopilot/on' 'Add-Content -Path .claude/autopilot/on -Value until=1' 'Out-File .claude/autopilot/on' \
  '[IO.File]::WriteAllText(\".claude/autopilot/on\", \"x\")' 'Copy-Item x .claude/autopilot/on' "Set-Content '$gpw"'\\.claude\\autopilot\\on'"' x")"
[ -z "$o" ] && ok "flag writes: Set-Content/sc, Clear-Content, New-Item, Add-Content, Out-File, WriteAllText, Copy-Item are denied" || bad "flag writes ps" "allowed:$o"
o="$(gall allow Bash 'grep -E ^session= .claude/autopilot/on' 'touch .claude/autopilot/on' 'cat .claude/autopilot/on > /tmp/x' \
  "python -c \\\"print(open('.claude/autopilot/on').read())\\\"" 'sed -n 1p .claude/autopilot/on' 'echo hi >> .claude/autopilot/log.md' \
  'printf x > .claude/autopilot/on.tmp' 'cp a b' 'bash scripts/autopilot-start.sh . --nonce abcdefghijklmn' \
  'git commit -m \"deny printf > .claude/autopilot/on\"' 'cat > notes.md <<EOF\nprintf x > .claude/autopilot/on\nEOF')$(gall allow PowerShell \
  'Get-Content .claude/autopilot/on' 'Set-Content .claude/autopilot/log.md x' 'Select-String session= .claude/autopilot/on')"
[ -z "$o" ] && ok "flag writes: reads, touch, other files, the start script, a commit message or heredoc naming it pass" || bad "flag writes false deny" "denied:$o"
case "$(grun Bash 'printf x > .claude/autopilot/on')" in *"writes the autopilot flag"*"start script"*) ok "flag writes: the reason names the start script" ;; *) bad "flag write reason" "missing" ;; esac
printf 'session=s1\nnonce=abcdefghijkl\nuntil=%s\n' "$(( $(date +%s) - 5 ))" > "$gp/.claude/autopilot/on"
gallow Bash 'printf x >> .claude/autopilot/on' && ok "flag writes: past the deadline a write passes (as a removal does)" || bad "flag write deadline" "denied"
rm -f "$gp/.claude/autopilot/on"
gallow Bash 'printf session=s1 > .claude/autopilot/on' && ok "flag writes: no flag, no guard (the Stop hook's start record covers that case)" || bad "flag write no flag" "denied"

echo "Flag writes (#85): the Write, Edit, MultiEdit and NotebookEdit tools"
gfile() {   # gfile <tool> <path key> <path, JSON-escaped> [more tool_input JSON] -> the guard's output
  printf '{"session_id":"s1","tool_name":"%s","tool_input":{"%s":"%s"%s}}' "$1" "$2" "$3" "${4:-}" \
    | HOME="$ROOT/guard-home" CLAUDE_PROJECT_DIR="$gpm" "$SH" "$GUARD"
}
gfd() { case "$(gfile "$@")" in *'"permissionDecision":"deny"'*) return 0 ;; *) return 1 ;; esac; }
gfa() { [ -z "$(gfile "$@")" ]; }
gpj="$(printf %s "$gpw" | sed 's|\\\\|\\\\\\\\|g')"   # the root with JSON-escaped backslashes
gflag; o=""
gfd Write file_path "$gpm/.claude/autopilot/on" ',"content":"session=x\n"' || o="$o write"
gfd Write file_path "$gpj\\\\.claude\\\\Autopilot\\\\ON" ',"content":"x"' || o="$o backslash"
gfd Edit file_path "$gpm/.claude/autopilot/on" ',"old_string":"session=s1","new_string":"session="' || o="$o edit"
gfd MultiEdit file_path "$gpm/.claude/autopilot/on" ',"edits":[]' || o="$o multiedit"
gfd NotebookEdit notebook_path "$gpm/.claude/autopilot/on" ',"new_source":"x"' || o="$o notebook"
gfd Write file_path "$gpm/.claude/autopilot/x/../on" ',"content":"x"' || o="$o dotdot"
gfd Write file_path "$gpm/.claude/autopilot/stop" ',"content":"stop=1\n"' || o="$o stop1"
gfd Write file_path "$ROOT/guard-home/.claude/autopilot-startreq/s1" ',"content":"at=1\n"' || o="$o startreq"
gfd Write file_path "$ROOT/guard-home/.claude/autopilot-stopreq/s1" ',"content":"at=1\n"' || o="$o stopreq"
[ -z "$o" ] && ok "file tools: Write/Edit/MultiEdit/NotebookEdit of the flag (any path form), stop=1 in the stop file and the user's record folders are denied" || bad "file tools deny" "allowed:$o"
o=""
gfa Write file_path "$gpm/.claude/autopilot/log.md" ',"content":"x"' || o="$o log"
gfa Edit file_path "$gpm/src/main.py" ',"old_string":"a","new_string":"b"' || o="$o src"
gfa Write file_path "$gpm/.claude/autopilot/stop" ',"content":"converged\n"' || o="$o converged"
gfa Write file_path "$gpm/.claude/autopilot/stop" ',"content":"weekstop=12\n"' || o="$o weekstop"
gfa Write file_path "$gpm/.claude/autopilot/on.bak" ',"content":"x"' || o="$o onbak"
gfa Write file_path "$ROOT/elsewhere/autopilot-startreq/x" ',"content":"x"' || o="$o scratch-record"
[ -z "$o" ] && ok "file tools: the log, project files, 'converged', on.bak and a scratch record folder pass" || bad "file tools allow" "denied:$o"
mkdir -p "$ROOT/guard-home/.claude/autopilot-stopreq"; printf 'session=s1\nat=%s\n' "$(date +%s)" > "$ROOT/guard-home/.claude/autopilot-stopreq/s1"
gfa Write file_path "$gpm/.claude/autopilot/stop" ',"content":"stop=1\n"' && gfd Write file_path "$gpm/.claude/autopilot/on" ',"content":"x"' \
  && ok "file tools: with the user's recorded stop, stop=1 passes (as for Bash); the flag itself stays the scripts'" || bad "file tools ureq" "wrong"
rm -f "$ROOT/guard-home/.claude/autopilot-stopreq/s1"
rm -f "$gp/.claude/autopilot/on"
gfa Write file_path "$gpm/.claude/autopilot/on" ',"content":"x"' && ok "file tools: no flag, no guard" || bad "file tools no flag" "denied"
# Cost: a 2 MB Write with the flag on (path elsewhere, and the log) stays far below the hook timeout
gflag
{ printf '{"session_id":"s1","tool_name":"Write","tool_input":{"file_path":"%s/src/big.txt","content":"' "$gpm"; head -c 2000000 /dev/zero | tr '\0' x; printf '"}}'; } > "$ROOT/gbigw.json"
t0="$(date +%s)"; o="$(HOME="$ROOT/guard-home" CLAUDE_PROJECT_DIR="$gpm" "$SH" "$GUARD" < "$ROOT/gbigw.json")"; t1="$(date +%s)"
[ -z "$o" ] && [ $((t1 - t0)) -le 5 ] && ok "file tools: a 2 MB Write passes within the budget ($((t1 - t0)) s)" || bad "file tools 2 MB" "$((t1 - t0)) s: $o"
{ printf '{"session_id":"s1","tool_name":"Write","tool_input":{"content":"'; head -c 100000 /dev/zero | tr '\0' x; printf '","file_path":"%s/.claude/autopilot/on"}}' "$gpm"; } > "$ROOT/gbigw.json"
case "$(HOME="$ROOT/guard-home" CLAUDE_PROJECT_DIR="$gpm" "$SH" "$GUARD" < "$ROOT/gbigw.json")" in *deny*) ok "file tools: a path after a 100 KB content is still found" ;; *) bad "file tools late path" "allowed" ;; esac
rm -f "$ROOT/gbigw.json" "$gp/.claude/autopilot/on"

echo "Start record (#85): the prompt hook records the user's word"
SRI="$REPO/scripts/autopilot-start-intent.sh"
sri() {   # sri <prompt> [extra JSON fields]: one prompt of session sr1 in this case's project
  printf '{"session_id":"sr1","transcript_path":"/x/claude-code-autopilot/t.jsonl","cwd":"%s","hook_event_name":"UserPromptSubmit"%s,"prompt":"%s"}' "$P" "${2:-}" "$1" \
    | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$SRI" >/dev/null 2>>"$ERR"
}
srf() { printf '%s' "$H/.claude/autopilot-startreq/sr1"; }
o=""
for t in '/autopilot:autopilot for 20 minutes. Goal: build it' 'Enable autopilot.' 'please fix the parser, then turn on AUTOPILOT' 'включи автопилот' 'Запусти Автопилот на 3 часа' 'увімкни автопілот'; do
  new_case; rm -f "$A/on"; sri "$t"; { [ -f "$(srf)" ] && grep -q '^at=[0-9]' "$(srf)"; } || o="$o [$t]"
done
[ -z "$o" ] && ok "start record: a prompt of the user's naming autopilot (any case, Russian, Ukrainian) writes it" || bad "start record yes" "missing:$o"
o=""
new_case; rm -f "$A/on"; sri 'fix the failing test'; [ -e "$(srf)" ] && o="$o plain"
new_case; rm -f "$A/on"; sri 'continue autopilot: back on pace' ',"source":"cron"'; [ -e "$(srf)" ] && o="$o scheduler"
new_case; rm -f "$A/on"; sri '<task-notification>autopilot agent done</task-notification>'; [ -e "$(srf)" ] && o="$o notification"
[ -z "$o" ] && ok "start record: not for a prompt without the word (in an autopilot-named folder), a scheduler fire or a notification" || bad "start record no" "written:$o"
new_case; printf 'session=sr1\nnonce=srnonce123456\n' > "$A/on"; mkdir -p "$H/.claude/autopilot-startreq"; printf 'at=%s\n' "$NOW" > "$(srf)"
sri 'turn off autopilot'; [ ! -e "$(srf)" ] && ok "start record: the user's stop removes an unconsumed one" || bad "start record stop" "kept"
new_case; rm -f "$A/on"; mkdir -p "$C/elsewhere"; mklink "$C/elsewhere" "$H/.claude/autopilot-startreq" && {
  sri 'enable autopilot'; [ -z "$(ls -A "$C/elsewhere")" ] && ok "start record: never written through a linked folder" || bad "start record link" "$(ls -A "$C/elsewhere")"; }

echo "Start record (#85): the Stop hook holds a plugin run only on the user's word"
sr_case() { new_case; printf 'session=sr1\nnonce=srnonce123456\n' > "$A/on"; SID=sr1; TP=""; usage 10 3600 10 259200; mkdir -p "$H/.claude/autopilot-startreq"; }
sr_rec() { printf 'session=sr1\nat=%s\n' "${1:-$NOW}" > "$H/.claude/autopilot-startreq/sr1"; }
srb() { printf '%s' "$H/.claude/autopilot-startreq/sr1.run"; }
sr_case; PLUGIN="$REPO" hook; PLUGIN=""
case "$OUT" in *'"systemMessage"'*'enable autopilot'*) case "$OUT" in *'"decision"'*) bad "start record none" "blocked: $OUT" ;; *) json_ok "$OUT" && flag_on && ok "Stop hook: a plugin run without the user's start record is not held (a note, the flag kept)" || bad "start record none" "$OUT" ;; esac ;; *) bad "start record none" "${OUT:-no output}" ;; esac
PLUGIN="$REPO" hook; PLUGIN=""
[ -z "$OUT" ] && ok "Stop hook: the note comes once per run" || bad "start record note once" "$OUT"
sr_case; sr_rec; PLUGIN="$REPO" hook; PLUGIN=""
expect "Stop hook: with the user's start record the run is held" continue
[ ! -e "$H/.claude/autopilot-startreq/sr1" ] && [ "$(cat "$(srb)" 2>/dev/null)" = key=srnonce123456 ] \
  && ok "Stop hook: the first stop binds the record to the run's nonce (record consumed)" || bad "start record bind" "$(ls -A "$H/.claude/autopilot-startreq")"
PLUGIN="$REPO" hook; PLUGIN=""
expect "Stop hook: later stops of the same run need only the binding" continue
printf 'session=sr1\nnonce=othernonce9876\n' > "$A/on"; PLUGIN="$REPO" hook; PLUGIN=""
case "$OUT" in *'"decision"'*) bad "start record new nonce" "held: $OUT" ;; *) ok "Stop hook: a new flag (another nonce) needs a new word" ;; esac
printf 'session=sr1\n' > "$A/on"; sr_rec; PLUGIN="$REPO" hook; PLUGIN=""
expect "Stop hook: a flag without a nonce binds as key=-" continue
[ "$(cat "$(srb)" 2>/dev/null)" = key=- ] && ok "Stop hook: the binding of a nonce-less flag is key=-" || bad "start record dash" "$(cat "$(srb)" 2>&1)"
sr_case; sr_rec $((NOW - 13 * 3600)); PLUGIN="$REPO" hook; PLUGIN=""
case "$OUT" in *'"decision"'*) bad "start record stale" "held" ;; *) ok "Stop hook: a start record older than 12 hours counts no more" ;; esac
sr_case; sr_rec $((NOW + 3600)); PLUGIN="$REPO" hook; PLUGIN=""
case "$OUT" in *'"decision"'*) bad "start record future" "held" ;; *) ok "Stop hook: a start record dated in the future does not count" ;; esac
sr_case; printf 'start_record=off\n' > "$H/.claude/autopilot.conf"; PLUGIN="$REPO" hook; PLUGIN=""
expect "Stop hook: start_record=off holds the run without a record (as before)" continue
sr_case; hook
expect "Stop hook: a standalone install (no prompt hook) holds the run without a record, as before" continue
sr_case; sr_rec; PLUGIN="$REPO" hook; PLUGIN=""; rm -f "$A/on"; hook
[ ! -e "$(srb)" ] && ok "Stop hook: once the flag is gone, the run's binding goes (a later flag needs the user's word)" || bad "start record unbind" "kept"
sr_case; mkdir -p "$C/elsewhere"; rm -rf "$H/.claude/autopilot-startreq"; mklink "$C/elsewhere" "$H/.claude/autopilot-startreq" && {
  printf 'session=sr1\nat=%s\n' "$NOW" > "$C/elsewhere/sr1"; PLUGIN="$REPO" hook; PLUGIN=""
  case "$OUT" in *'"decision"'*) bad "start record link" "held through a linked folder" ;; *) ok "Stop hook: a linked record folder never counts" ;; esac; }
grep -q '^start_record=on' docs/guide.md && grep -q '^start_record=on' docs/guide.ru.md \
  && ok "docs: the guide's config blocks document start_record=" || bad "docs start_record" "no start_record= line"
