#!/usr/bin/env bash
# Tests of scripts/autopilot-session-start.sh (SessionStart hook: re-anchor the run after a compaction or a resume,
# issue #29). Sourced by tests/run.sh (uses ok/bad, ROOT, REPO, SH, PY) or run alone.
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0; SH=bash; PY=""
  for c in python3 python; do if "$c" -c 'import json' >/dev/null 2>&1; then PY="$c"; break; fi; done
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo "SessionStart hook (scripts/autopilot-session-start.sh: re-anchor after a compaction or a resume)"
SS="$REPO/scripts/autopilot-session-start.sh"
ssn=0
SSLOG='# Goal
(what the user wants, in your own words)
Build a CSV-to-JSON converter for analysts.

# Bar (definition of a finished professional product)
- [x] The converter round-trips the sample files
  check: bash tests/roundtrip.sh
- [ ] Every CLI error names the bad input and exits non-zero
  check: bash tests/cli-errors.sh
- [ ] The README quick start works on a clean checkout

# Quality gates
bash tests/run.sh

# Plan (most valuable first)
- [x] [major] Parser skeleton
- [ ] [major] Streaming parser for big files — ~2 h
  - Outcome: 1 GB files convert in constant memory
- [ ] [small stuff] batch: typos

# Done (newest first)
- [x] Parser skeleton — tests — took 1 h
'
# sscase <flag text> [log text]: a fresh project with that flag (none when empty) and log; sets SP, SA, SHOME, SO
sscase() {
  ssn=$((ssn + 1)); SP="$ROOT/ss$ssn/proj"; SA="$SP/.claude/autopilot"; SHOME="$ROOT/ss$ssn/home"; SO="$ROOT/ss$ssn/out"
  mkdir -p "$SA" "$SHOME/.claude"; printf '%s' "${2-$SSLOG}" > "$SA/log.md"
  [ -n "$1" ] && printf '%s\n' "$1" > "$SA/on"
  return 0
}
ssrun() {   # ssrun <session> <source> [transcript]: the hook's stdout in SOUT, exit code in SSC, stderr in $SO.err
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","hook_event_name":"SessionStart","source":"%s","model":"claude-x"}' \
    "$1" "${3:-}" "$SP" "$2" | HOME="$SHOME" CLAUDE_CONFIG_DIR="$SHOME/.claude" CLAUDE_PROJECT_DIR="$SP" "$SH" "$SS" > "$SO" 2> "$SO.err"
  SSC=$?; SOUT="$(cat "$SO")"
}
ssraw() {   # ssraw <stdin text>: the hook on arbitrary stdin
  printf '%s' "$1" | HOME="$SHOME" CLAUDE_CONFIG_DIR="$SHOME/.claude" CLAUDE_PROJECT_DIR="$SP" "$SH" "$SS" > "$SO" 2> "$SO.err"
  SSC=$?; SOUT="$(cat "$SO")"
}
silent() { [ "$SSC" = 0 ] && [ -z "$SOUT" ] && [ ! -s "$SO.err" ]; }
# ssctx: the additionalContext of the output, decoded (python), or the raw output without python
ssctx() {
  if [ -n "$PY" ]; then
    CTX="$("$PY" -c 'import json,sys
d=json.loads(open(sys.argv[1],"rb").read().decode("utf-8"))
h=d["hookSpecificOutput"]; assert h["hookEventName"]=="SessionStart"; assert set(d)=={"hookSpecificOutput"}
sys.stdout.buffer.write(h["additionalContext"].encode("utf-8"))' "$SO" 2>/dev/null)" || CTX="(invalid JSON)"
  else CTX="$SOUT"; fi
}
has() { case "$CTX" in *"$1"*) return 0 ;; *) return 1 ;; esac; }

grep -q '"SessionStart"' "$REPO/hooks/hooks.json" && grep -q '"matcher": "compact|resume"' "$REPO/hooks/hooks.json" \
  && grep -q 'autopilot-session-start.sh\\"", "timeout": 10' "$REPO/hooks/hooks.json" \
  && ok "hooks.json registers SessionStart (compact|resume, timeout 10)" || bad "hooks.json SessionStart" "missing"

# owner + compact: goal, the unticked bar, the top unfinished plan item, the rule
sscase 'session=ss-own'
ssrun ss-own compact; ssctx
[ "$SSC" = 0 ] && [ ! -s "$SO.err" ] && has 'Re-anchor after a compaction' && has 'Goal: Build a CSV-to-JSON converter for analysts.' \
  && has '- Every CLI error names the bad input and exits non-zero' && has '- The README quick start works on a clean checkout' \
  && has 'Bar, still open (2 of 3)' && has 'Next plan item: [major] Streaming parser for big files — ~2 h' \
  && has 're-open the autopilot skill' && has 'read .claude/autopilot/log.md' && has 'run the quality gates' \
  && ok "SessionStart compact, owner: goal, open bar criteria, top open plan item and the rule" || bad "ss compact owner" "$SSC $SOUT $(cat "$SO.err")"
has 'round-trips' || has 'Parser skeleton' || has 'what the user wants' || has 'check: bash' || has 'Outcome' || has 'typos'
[ $? = 1 ] && ok "SessionStart: ticked criteria, done items, template hints, check lines and later items are left out" || bad "ss content" "$CTX"
[ "${#SOUT}" -lt 1500 ] && ok "SessionStart: a typical re-anchor is under 1 500 bytes (${#SOUT})" || bad "ss size" "${#SOUT}"
if [ -n "$PY" ]; then [ "$CTX" != "(invalid JSON)" ] && ok "SessionStart: the output is valid JSON with hookSpecificOutput.additionalContext" || bad "ss json" "$SOUT"
else ok "SessionStart JSON check (skipped: no python)"; fi

# resume: the same; the plugin's skill path when CLAUDE_PLUGIN_ROOT is set
ssrun ss-own resume; ssctx
has 'Re-anchor after a resume' && has 'Next plan item: [major] Streaming parser' && has 'Bar, still open (2 of 3)' \
  && ok "SessionStart resume, owner: the same re-anchor" || bad "ss resume" "$SOUT"
OUT="$(printf '{"session_id":"ss-own","source":"compact"}' | HOME="$SHOME" CLAUDE_CONFIG_DIR="$SHOME/.claude" CLAUDE_PROJECT_DIR="$SP" CLAUDE_PLUGIN_ROOT="/opt/pl" "$SH" "$SS")"
case "$OUT" in *"re-open the autopilot skill ('/opt/pl/skills/autopilot/SKILL.md')"*) ok "SessionStart: names the plugin's SKILL.md when the plugin root is known" ;; *) bad "ss skill path" "$OUT" ;; esac

# other sources, other sessions, no flag: silent
for s in startup clear '' bogus; do ssrun ss-own "$s"; silent || bad "ss source '$s'" "$SOUT"; done
ssrun ss-own startup; silent && ok "SessionStart: startup, clear and unknown sources are silent" || bad "ss startup" "$SOUT"
ssrun ss-other compact; silent && ok "SessionStart: another session's run is silent" || bad "ss non-owner" "$SOUT"
sscase ''
ssrun ss-own compact; silent && ok "SessionStart: no flag, silent" || bad "ss no flag" "$SOUT"
sscase 'session=ss-own'; rm -f "$SA/log.md"
ssrun ss-own compact; silent && ok "SessionStart: no log, silent" || bad "ss no log" "$SOUT"
sscase "$(printf 'session=ss-own\nmode=task')"
ssrun ss-own compact; silent && ok "SessionStart: a task's flag is silent (task mode keeps no log)" || bad "ss task flag" "$SOUT"
sscase 'session=PLACEHOLDER_x y'
ssrun ss-own compact; silent && ok "SessionStart: a flag with a malformed session= is nobody's (silent)" || bad "ss bad owner" "$SOUT"

# malformed stdin: exit 0, silent
sscase 'session=ss-own'
for inp in '' 'not json at all' '{"session_id":"ss-own"}' '{"source":"compact"}' '{"session_id":"ss own;rm","source":"compact"}' \
           '{"session_id":"ss-own","source":"compactX"}' '{{{{"""'; do
  ssraw "$inp"; silent || bad "ss malformed stdin '$inp'" "$SSC $SOUT $(cat "$SO.err")"
done
OUT="$(HOME="$SHOME" CLAUDE_PROJECT_DIR="$SP" "$SH" "$SS" < /dev/null 2>&1)"; CODE=$?
[ "$CODE" = 0 ] && [ -z "$OUT" ] && ok "SessionStart: malformed, empty or partial stdin exits 0 and prints nothing" || bad "ss malformed" "$CODE $OUT"
# a large stdin is read bounded and drained
big="{\"session_id\":\"ss-own\",\"source\":\"compact\",\"pad\":\"$(printf '%*s' 200000 '' | tr ' ' a)\"}"
ssraw "$big"; ssctx
[ "$SSC" = 0 ] && has 'Next plan item' && ok "SessionStart: a 200 KB stdin is drained (fields from its bounded head)" || bad "ss big stdin" "$SSC $(cat "$SO.err")"

# Russian headings, CRLF, BOM
sscase 'session=ss-own' "$(printf '\xef\xbb\xbf# Цель\nКонвертер CSV в JSON для аналитиков.\n\n# Планка (готовый продукт)\n- [ ] Каждая ошибка называет плохой ввод\n- [x] Готово\n\n# Проверки\nbash tests/run.sh\n\n# План (сначала ценное)\n- [ ] [major] Потоковый разбор — ~2 ч\n\n# Сделано\n- [x] Скелет\n')"
ssrun ss-own compact; ssctx
has 'Goal: Конвертер CSV в JSON для аналитиков.' && has '- Каждая ошибка называет плохой ввод' && has 'Bar, still open (1 of 2)' \
  && has 'Next plan item: [major] Потоковый разбор — ~2 ч' && ok "SessionStart: Russian headings (Цель, Планка, План; «План» is not «Планка»), BOM" || bad "ss russian" "$CTX"
sscase 'session=ss-own'; printf '%s' "$SSLOG" | sed 's/$/\r/' > "$SA/log.md"
ssrun ss-own compact; ssctx
has 'Goal: Build a CSV-to-JSON converter for analysts.' && has 'Next plan item: [major] Streaming parser for big files — ~2 h' \
  && has 'Bar, still open (2 of 3)' && case "$CTX" in *$'\r'*|*'\r'*) false ;; esac \
  && ok "SessionStart: a CRLF log reads the same, no carriage returns in the context" || bad "ss crlf" "$SOUT"
# English headings in any case, ## level, and words that only start like a section are not one
sscase 'session=ss-own' '## GOAL: ship it
x goal
# Planning notes
- [ ] not the plan
# Barista
- [ ] not the bar
## plan
- [ ] the real item
'
ssrun ss-own compact; ssctx
has 'Goal: x goal' && has 'Next plan item: the real item' && has 'Bar: no criteria in the log yet.' && ! has 'not the' \
  && ok "SessionStart: heading words match whole (Planning is not Plan, Barista is not Bar), any case, # or ##" || bad "ss heading words" "$CTX"
sscase 'session=ss-own' '# Goal
g
# Bar
- [x] a
- [x] b
# Plan
- [x] done
'
ssrun ss-own compact; ssctx
has 'Bar: all 2 criteria ticked.' && has 'Plan: no open item in the log.' && ok "SessionStart: a ticked bar and an empty plan are said plainly" || bad "ss all ticked" "$CTX"

# hostile text keeps the JSON valid: quotes, backslashes, tabs, control characters, percent signs
sscase 'session=ss-own' "$(printf '# Goal\nsay "hi" \\ back\\\\slash\t%%s %%d $(x) `y`\x01\x07\n# Plan\n- [ ] "q" \\n not a newline\n')"
ssrun ss-own compact; ssctx
if [ -n "$PY" ]; then
  has 'say "hi" \ back\\slash' && has '%s %d $(x) `y`' && has 'Next plan item: "q" \n not a newline' \
    && ok "SessionStart: quotes, backslashes, control characters and % keep the JSON valid and the text intact" || bad "ss hostile" "$SOUT"
else ok "SessionStart hostile JSON (skipped: no python)"; fi

# a huge log: capped, a cut never splits a character, and it stays fast (bounded reads)
sscase 'session=ss-own' ''
{ printf '# Goal\n'; for i in 1 2 3 4 5 6; do printf 'Ж%.0s' $(seq 1 400); printf '\n'; done
  printf '# Bar\n'; for i in $(seq 1 60); do printf -- '- [ ] criterion %s ' "$i"; printf 'ж%.0s' $(seq 1 300); printf '\n'; done
  printf '# Plan\n- [ ] '; printf 'п%.0s' $(seq 1 3000); printf '\n'
  for i in $(seq 1 20000); do printf 'filler line %s\n' "$i"; done; } > "$SA/log.md"
t0="$(date +%s)"; ssrun ss-own compact; t1="$(date +%s)"; ssctx
if [ "$SSC" = 0 ] && [ "${#SOUT}" -le 3000 ] && has 'Bar, still open (60 of 60)' && has '(+55 more in the log)' && has 'Next plan item: ппп'; then
  ok "SessionStart: a huge log is capped (output ${#SOUT} bytes, 5 criteria shown of 60)"
else bad "ss huge" "${#SOUT} $(printf '%s' "$CTX" | head -c 600)"; fi
[ $((t1 - t0)) -le 5 ] && ok "SessionStart: a huge log is read bounded ($((t1 - t0)) s)" || bad "ss huge slow" "$((t1 - t0)) s"
if [ -n "$PY" ]; then
  "$PY" -c 'import sys; open(sys.argv[1],"rb").read().decode("utf-8")' "$SO" 2>/dev/null && [ "$CTX" != "(invalid JSON)" ] \
    && ok "SessionStart: cut lines stay valid UTF-8 and valid JSON" || bad "ss huge utf8" "$(head -c 300 "$SO")"
fi
# a line longer than one read: its rest is not read as a heading or an item
sscase 'session=ss-own' "$(printf '# Goal\n%s# Plan\n- [ ] injected\n# Plan\n- [ ] real\n' "$(printf 'g%.0s' $(seq 1 1024))")"
ssrun ss-own compact; ssctx
has 'Next plan item: real' && ok "SessionStart: the rest of an over-long line is skipped, not parsed" || bad "ss long line" "$(printf '%s' "$CTX" | tail -c 300)"

# foreign state: a linked log, a linked state folder, a log git tracks
sscase 'session=ss-own'; mv "$SA/log.md" "$ROOT/ss$ssn/real-log.md"
if MSYS=winsymlinks:nativestrict ln -s "$ROOT/ss$ssn/real-log.md" "$SA/log.md" 2>/dev/null && [ -L "$SA/log.md" ]; then
  ssrun ss-own compact; silent && ok "SessionStart: a linked log is foreign state (silent)" || bad "ss linked log" "$SOUT"
  sscase 'session=ss-own'; mv "$SA" "$ROOT/ss$ssn/real-state"
  MSYS=winsymlinks:nativestrict ln -s "$ROOT/ss$ssn/real-state" "$SA" 2>/dev/null
  ssrun ss-own compact; silent && ok "SessionStart: a linked .claude/autopilot is foreign state (silent)" || bad "ss linked state" "$SOUT"
else ok "SessionStart linked log (skipped: no symlinks here)"; fi
if git --version >/dev/null 2>&1; then
  sscase 'session=ss-own'
  git -C "$SP" init -q && git -C "$SP" add .claude/autopilot/log.md 2>/dev/null \
    && git -C "$SP" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m x >/dev/null 2>&1
  ssrun ss-own compact; silent && ok "SessionStart: a log git tracks came with the repository (silent)" || bad "ss tracked" "$SOUT"
  sscase 'session=ss-own'; git -C "$SP" init -q
  ssrun ss-own compact; ssctx
  has 'Next plan item' && ok "SessionStart: an untracked state folder in a git repository is the run's" || bad "ss untracked" "$SOUT"
fi

# an unowned flag: only with the Stop hook's proof (run record for this folder + the nonce in this session's own call)
sscase "$(printf 'nonce=ssNonce12345')"
TPS="$ROOT/ss$ssn/t.jsonl"
printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"printf nonce=ssNonce12345 > .claude/autopilot/on"}}]}}\n' > "$TPS"
ssrun ss-own compact "$TPS"; silent && ok "SessionStart: an unowned flag without a run record is silent" || bad "ss unowned no record" "$SOUT"
mkdir -p "$SHOME/.claude/autopilot-runs"; printf 'project=%s\n' "$SA" > "$SHOME/.claude/autopilot-runs/ssNonce12345"
ssrun ss-own compact "$TPS"; ssctx
has 'Next plan item' && [ -f "$SHOME/.claude/autopilot-runs/ssNonce12345" ] && [ "$(cat "$SA/on")" = 'nonce=ssNonce12345' ] \
  && ok "SessionStart: an unowned flag this session wrote (record + nonce in its own call) re-anchors, claims nothing" || bad "ss unowned proof" "$SOUT"
printf '{"type":"user","message":{"content":[{"type":"tool_result","content":"nonce=ssNonce12345"}]}}\n' > "$TPS"
ssrun ss-own compact "$TPS"; silent && ok "SessionStart: the nonce only in a tool result is no proof (silent)" || bad "ss unowned result" "$SOUT"

# Headless (issue #40): claude -p sets CLAUDE_CODE_ENTRYPOINT=sdk-cli and compacts like an interactive session; the hook
# reads only stdin and the project, so the same text comes out, as one JSON line, nothing on stderr.
sscase 'session=ss-own'
ssh_run() {   # ssh_run <session> <source>: the hook as claude -p runs it
  printf '{"session_id":"%s","transcript_path":"","cwd":"%s","hook_event_name":"SessionStart","source":"%s"}' "$1" "$SP" "$2" \
    | HOME="$SHOME" CLAUDE_CONFIG_DIR="$SHOME/.claude" CLAUDE_PROJECT_DIR="$SP" CLAUDE_CODE_ENTRYPOINT=sdk-cli "$SH" "$SS" > "$SO" 2> "$SO.err"
  SSC=$?; SOUT="$(cat "$SO")"
}
ssh_run ss-own compact; ssctx
[ "$SSC" = 0 ] && [ ! -s "$SO.err" ] && has 'Re-anchor after a compaction' && has 'Next plan item: [major] Streaming parser' && [ "$(wc -l < "$SO" | tr -d ' ')" = 1 ] \
  && ok "SessionStart under claude -p (sdk-cli): compact re-anchors, one JSON line, no stderr" || bad "ss headless compact" "$SSC $SOUT $(cat "$SO.err")"
ssh_run ss-own resume; ssctx
has 'Re-anchor after a resume' && has 'Bar, still open (2 of 3)' && ok "SessionStart under claude -p: a resumed run gets the same re-anchor" || bad "ss headless resume" "$SOUT"
ssh_run ss-other compact; silent && ok "SessionStart under claude -p: another session's run is silent" || bad "ss headless non-owner" "$SOUT"
ssh_run ss-own startup; silent && ok "SessionStart under claude -p: startup is silent" || bad "ss headless startup" "$SOUT"
sscase ''; ssh_run ss-own compact; silent && [ ! -e "$SA/.anchored" ] && ok "SessionStart under claude -p: no live run, silent" || bad "ss headless no run" "$SOUT"

# Delivery marker and flight line (issue #40): written only when the hook injects, never through a link.
sscase 'session=ss-own'
ssrun ss-own compact
grep -q '^at=[0-9][0-9]*$' "$SA/.anchored" && grep -q '^source=compact$' "$SA/.anchored" && [ "$(wc -l < "$SA/.anchored" | tr -d ' ')" = 2 ] \
  && ok "SessionStart: an injection leaves .anchored (at=<epoch>, source=compact)" || bad "ss marker" "$(cat "$SA/.anchored" 2>&1)"
grep -q '^{"v":1,"t":[0-9][0-9]*,"ev":"anchor","source":"compact"}$' "$SA/flight.jsonl" && ok "SessionStart: one flight line {ev:anchor, source}" || bad "ss flight" "$(cat "$SA/flight.jsonl" 2>&1)"
[ -n "$PY" ] && { "$PY" -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1])]' "$SA/flight.jsonl" && ok "SessionStart: the flight line is valid JSON" || bad "ss flight json" "$(cat "$SA/flight.jsonl")"; }
ssrun ss-own resume
grep -q '^source=resume$' "$SA/.anchored" && [ "$(grep -c '"ev":"anchor"' "$SA/flight.jsonl")" = 2 ] && [ -z "$(ls -A "$SA" | grep -E '^\.anchored\.')" ] \
  && ok "SessionStart: a second anchor replaces the marker (no temp file left) and adds a flight line" || bad "ss marker again" "$(cat "$SA/.anchored"); $(ls -A "$SA")"
sscase 'session=ss-own'; ssrun ss-other compact; silent && [ ! -e "$SA/.anchored" ] && [ ! -e "$SA/flight.jsonl" ] && ok "SessionStart: another session's run: no marker, no flight line" || bad "ss non-owner marker" "$(ls -A "$SA")"
sscase 'session=ss-own'; ssrun ss-own startup; [ ! -e "$SA/.anchored" ] && ok "SessionStart: a source it ignores leaves no marker" || bad "ss startup marker" "$(ls -A "$SA")"
sscase "$(printf 'session=ss-own\nmode=task')"; ssrun ss-own compact; [ ! -e "$SA/.anchored" ] && ok "SessionStart: a task flag leaves no marker" || bad "ss task marker" "$(ls -A "$SA")"
sscase 'session=ss-own'; mkdir "$SA/.anchored"; ssrun ss-own compact; ssctx
has 'Re-anchor' && [ -d "$SA/.anchored" ] && ok "SessionStart: a folder where the marker goes is left alone, the anchor is still injected" || bad "ss marker folder" "$SOUT"
sscase 'session=ss-own'; : > "$ROOT/ss$ssn/elsewhere"
if mklink "$ROOT/ss$ssn/elsewhere" "$SA/.anchored" 2>/dev/null || MSYS=winsymlinks:nativestrict ln -s "$ROOT/ss$ssn/elsewhere" "$SA/.anchored" 2>/dev/null; then
  if [ -L "$SA/.anchored" ]; then
    mkdir -p "$ROOT/ss$ssn/fl"; MSYS=winsymlinks:nativestrict ln -s "$ROOT/ss$ssn/fl-target" "$SA/flight.jsonl" 2>/dev/null; : > "$ROOT/ss$ssn/fl-target"
    ssrun ss-own compact; ssctx
    [ ! -s "$ROOT/ss$ssn/elsewhere" ] && [ ! -s "$ROOT/ss$ssn/fl-target" ] && has 'Re-anchor' && ok "SessionStart: a linked marker or flight file is never written through" || bad "ss linked marker" "$(cat "$ROOT/ss$ssn/elsewhere") $(cat "$ROOT/ss$ssn/fl-target")"
  fi
else ok "SessionStart linked marker (skipped: no symlinks here)"; fi
grep -q '\.anchored' "$REPO/scripts/autopilot-start.sh" && grep -q '\.bgwait \.anchored api-error' "$REPO/scripts/autopilot-start.sh" \
  && ok "autopilot-start.sh knows .anchored (state list and the start cleanup)" || bad "start .anchored" "missing"

# worktree mode, from the run file: the re-anchor says where the work goes
if git --version >/dev/null 2>&1; then
  sscase "$(printf 'session=ss-own\nnonce=ssWtNonce9876')"
  git -C "$SP" init -q && git -C "$SP" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m x >/dev/null 2>&1
  git -C "$SP" worktree add -q -b autopilot/20260101-0000 "$ROOT/ss$ssn/proj-autopilot-20260101-0000" >/dev/null 2>&1
  WTP="$(git -C "$ROOT/ss$ssn/proj-autopilot-20260101-0000" rev-parse --show-toplevel)"
  printf 'tag=autopilot-start-20260101-0000\nmode=worktree\nflag=ce9876\n' > "$SA/run"
  printf 'worktree=%s\nbranch=autopilot/20260101-0000\nbase=autopilot-start-20260101-0000\n' "$WTP" > "$SA/worktree"
  ssrun ss-own compact; ssctx
  has "Isolation: work in the run's own git worktree '$WTP'" && ok "SessionStart: a worktree run is pointed at its worktree" || bad "ss worktree" "$CTX"
  printf 'tag=autopilot-start-20260101-0000\nmode=worktree\nflag=ssWtNo\n' > "$SA/run"   # a run file for another flag
  ssrun ss-own compact; ssctx
  has 'Isolation' && bad "ss stale run file" "$CTX" || ok "SessionStart: a run file stamped for another flag is not this run's (no worktree line)"
  printf 'tag=autopilot-start-20260101-0000\nmode=worktree\nflag=ce9876\n' > "$SA/run"; rm -f "$SA/worktree"
  ssrun ss-own compact; ssctx
  has 'does not lead to it now' && has 'never fall back' && ok "SessionStart: a worktree run without its record is told not to fall back to the checkout" || bad "ss no record" "$CTX"
  git -C "$SP" worktree remove --force "$WTP" >/dev/null 2>&1
fi

# Re-anchor v2 (#41): the user's words verbatim, non-goals, settled decisions, dead ends, last commits, the transcript
SSLOG2='# Goal
> Сделай конвертер CSV в JSON, "быстрый" и без зависимостей.
> Потом — флаг --pretty.
(what the user wants, in your own words)
Build a CSV-to-JSON converter for analysts.

# Non-goals
- No GUI
  - (a note under it is not a non-goal)
- No Excel files

# Bar
- [ ] Every CLI error names the bad input

# Plan
- [ ] [major] Streaming parser — ~2 h

# Decisions to review
- D-1: stdlib csv module — fast enough
- D-2 [vetoed]: pandas
  - Veto: removed in abc123
- D-3 [approved]: streaming by default
- D-4: one
- D-5: two
- D-6: three
- D-7: four

# Stuck
- Memory-mapped reader: no gain on Windows, dropped
'
sscase 'session=ss-own' "$SSLOG2"
if git --version >/dev/null 2>&1; then
  git -C "$SP" init -q && for m in first second third fourth; do git -C "$SP" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q --allow-empty -m "$m commit" >/dev/null 2>&1; done
fi
printf '{}\n' > "$ROOT/ss$ssn/transcript.jsonl"
ssrun ss-own compact "$ROOT/ss$ssn/transcript.jsonl"; ssctx
has 'The user'"'"'s words (verbatim): Сделай конвертер CSV в JSON, "быстрый" и без зависимостей. / Потом — флаг --pretty.' \
  && has 'Goal: Build a CSV-to-JSON converter for analysts.' && ! has 'Goal: Сделай' \
  && ok "SessionStart v2: the Goal's quoted lines are the user's words, verbatim and apart from the restatement" || bad "ss words" "$CTX"
has 'Non-goals (do not drift into these):' && has '- No GUI' && has '- No Excel files' && ! has 'a note under it' \
  && ok "SessionStart v2: non-goals listed" || bad "ss non-goals" "$CTX"
has 'Settled decisions (newest 5 of 6;' && has '- D-3 [approved]: streaming by default' && has '- D-7: four' && ! has 'D-1:' && ! has 'pandas' && ! has 'Veto:' \
  && ok "SessionStart v2: the newest five settled decisions, vetoed ones and notes left out" || bad "ss decisions" "$CTX"
has 'Dead ends (tried and failed' && has '- Memory-mapped reader: no gain on Windows, dropped' && ok "SessionStart v2: dead ends from Stuck" || bad "ss stuck" "$CTX"
has 'unverified since this compaction' && has "The full transcript before it: '$ROOT/ss$ssn/transcript.jsonl'" \
  && ok "SessionStart v2: the summary's claims are unverified; the transcript path to search" || bad "ss unverified/transcript" "$CTX"
if git --version >/dev/null 2>&1; then
  has 'Last commits:' && has ' fourth commit' && has ' second commit' && ! has ' first commit' && ok "SessionStart v2: the last 3 commits" || bad "ss commits" "$CTX"
fi
[ "${#SOUT}" -le 3600 ] && ok "SessionStart v2: still bounded (${#SOUT} bytes)" || bad "ss v2 size" "${#SOUT}"
ssrun ss-own resume; ssctx; has 'unverified since this resume' && ! has 'The full transcript' && ok "SessionStart v2: resume wording; no transcript line without a transcript file" || bad "ss v2 resume" "$CTX"

# PreCompact (#41): the same ownership rules, plain-text instructions for the summariser, no marker
ssprecompact() {   # ssprecompact <session>: the hook as PreCompact
  printf '{"session_id":"%s","transcript_path":"","cwd":"%s","hook_event_name":"PreCompact","trigger":"auto","custom_instructions":null}' \
    "$1" "$SP" | HOME="$SHOME" CLAUDE_CONFIG_DIR="$SHOME/.claude" CLAUDE_PROJECT_DIR="$SP" "$SH" "$SS" > "$SO" 2> "$SO.err"
  SSC=$?; SOUT="$(cat "$SO")"
}
grep -q '"PreCompact"' "$REPO/hooks/hooks.json" && ok "hooks.json registers PreCompact" || bad "hooks.json PreCompact" "missing"
sscase 'session=ss-own' "$SSLOG2"; ssprecompact ss-own
[ "$SSC" = 0 ] && [ ! -s "$SO.err" ] && case "$SOUT" in "Autopilot run in progress"*"verbatim: Сделай конвертер CSV в JSON, \"быстрый\""*"failed attempts"*"unverified"*) true ;; *) false ;; esac \
  && [ ! -e "$SA/.anchored" ] && [ ! -e "$SA/flight.jsonl" ] \
  && ok "PreCompact, owner: plain instructions to keep the user's words, decisions, failures, unverified claims; no marker" || bad "precompact owner" "$SSC $SOUT"
case "$SOUT" in '{'*) bad "precompact json" "$SOUT" ;; *) ok "PreCompact: plain text, not JSON" ;; esac
[ "${#SOUT}" -le 3100 ] && ok "PreCompact: bounded (${#SOUT} bytes)" || bad "precompact size" "${#SOUT}"
ssprecompact ss-other; silent && ok "PreCompact: another session's run is silent" || bad "precompact other" "$SOUT"
sscase ''; ssprecompact ss-own; silent && ok "PreCompact: no run, silent" || bad "precompact no run" "$SOUT"
sscase 'session=ss-own'; ssprecompact ss-own
case "$SOUT" in *"(the user's first request in this conversation)"*) ok "PreCompact: no quoted words in the log: points at the first request" ;; *) bad "precompact no words" "$SOUT" ;; esac
grep -q 'Non-goals' "$REPO/skills/autopilot/references/templates.md" && grep -q "the user's request, quoted verbatim" "$REPO/skills/autopilot/references/templates.md" \
  && grep -q 'A recorded decision is' "$REPO/skills/autopilot/references/templates.md" && grep -q 'dead ends' "$REPO/skills/autopilot/references/templates.md" \
  && ok "log template: verbatim words, non-goals, settled decisions, dead ends (#41)" || bad "template v2" "missing"

if [ "${standalone:-0}" = 1 ]; then echo "passed: $pass, failed: $fails"; [ "$fails" = 0 ]; fi
