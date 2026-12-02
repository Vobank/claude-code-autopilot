# Deterministic start: scripts/autopilot-start.sh (SKILL.md section 1, plugin install).
# Sourced by tests/run.sh (uses its ok/bad/mklink helpers, $ROOT, $NOW, $SH, $REPO, $PY and the hermetic git config).
# shellcheck shell=bash disable=SC2016
[ -n "${ROOT:-}" ] || { echo "tests/start.sh is sourced by tests/run.sh (bash tests/run.sh)" >&2; exit 1; }
START="$REPO/scripts/autopilot-start.sh"
NONCE1="abcdefgh1234"
echo
echo "Deterministic start (autopilot-start.sh)"

# scase: a fresh hermetic scenario: empty config dir, empty project folder, a session id
scase() {
  n=$((n + 1)); C="$ROOT/case$n"; H="$C/home"; P="$C/proj"; A="$P/.claude/autopilot"; CF="$H/.claude"
  mkdir -p "$CF" "$P"; SID="sess-$n"; PLUG=""
}
g() { git -C "$P" -c user.name=t -c user.email=t@t "$@"; }
grepo() { g init -q && g checkout -q -b main 2>/dev/null; printf 'one\n' > "$P/f.txt"; g add -A && g commit -q -m base; }
# st [args...]: run the start script; SOUT = stdout, SCODE = exit code, SERR = stderr
st() {
  SOUT="$(HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" CLAUDE_PLUGIN_ROOT="$PLUG" "$SH" "$START" "${SROOT:-$P}" --nonce "$NONCE1" "$@" 2>"$C/err")"; SCODE=$?
  SERR="$(cat "$C/err" 2>/dev/null)"
  slines="$(printf '%s\n' "$SOUT" | grep -c .)"
  [ "$slines" -le 15 ] || bad "output stays short" "$slines lines: $SOUT"
}
want() {   # want <name> <exit code> <first line prefix>
  local first; first="$(printf '%s\n' "$SOUT" | head -n 1)"
  if [ "$SCODE" = "$2" ] && case "$first" in "$3"*) true ;; *) false ;; esac; then ok "$1"; else bad "$1" "exit $SCODE (want $2), out: $SOUT / $SERR"; fi
}
okif() { if eval "$2"; then ok "$1"; else bad "$1" "${3:-condition failed}: $2 (out: $SOUT)"; fi; }
SROOT=""

# the skill: a short section 1 that runs the script, the full manual procedure in the reference
grep -q 'scripts/autopilot-start.sh" ' "$SKILL" && grep -q 'references/start-manual.md' "$SKILL" && [ -f "$REPO/skills/autopilot/references/start-manual.md" ]   && grep -q '^4\. \*\*Branch and rollback point\*\*' "$REPO/skills/autopilot/references/start-manual.md"   && ok "skill: section 1 runs autopilot-start.sh; the manual procedure is in references/start-manual.md" || bad "skill start script" "SKILL.md does not run the script or the manual is missing"
sec1="$(sed -n '/^## 1\. Start$/,/^## 2\. Limits$/p' "$SKILL" | wc -c)"
[ "$sec1" -lt 6000 ] && ok "skill: section 1 stays short ($sec1 bytes)" || bad "skill section 1 size" "$sec1 bytes: the procedure belongs in references/start-manual.md"

if ! git --version >/dev/null 2>&1; then ok "start tests skipped (no git)"; else

# 1. fresh dir: git init, .gitignore, snapshot commit, secrets left untracked and listed
scase; printf 'print(1)\n' > "$P/a.py"; printf 'KEY=1\n' > "$P/.env"; printf 'x\n' > "$P/server.pem"; st
want "fresh folder: STARTED" 0 STARTED
okif "fresh folder: repository, .gitignore and the snapshot commit exist" '[ -d "$P/.git" ] && [ -f "$P/.gitignore" ] && [ "$(g log --format=%s -1)" = "State before autopilot" ]'
okif "fresh folder: secrets are not committed and are listed" '! g ls-files | grep -q "\.env\|\.pem" && printf "%s" "$SOUT" | grep -q "^tell user:.*server.pem" && printf "%s" "$SOUT" | grep -q "^tell user:.*\.env"'
okif "fresh folder: a.py is in the snapshot" 'g ls-files | grep -qx a.py'
okif "fresh folder: .claude/autopilot is excluded from git" 'grep -qxF ".claude/autopilot/" "$P/.git/info/exclude"'
BR="$(g symbolic-ref --short HEAD)"; TG="$(printf '%s\n' "$SOUT" | sed -n 's/^tag: //p')"
okif "fresh folder: on branch autopilot/<ts> with tag autopilot-start-<ts>" '[[ $BR =~ ^autopilot/[0-9]{8}-[0-9]{4}$ ]] && [ "$TG" = "autopilot-start-${BR#autopilot/}" ] && g rev-parse -q --verify "refs/tags/$TG" >/dev/null'
okif "output: mode, branch, work in, log lines" 'printf "%s\n" "$SOUT" | grep -qx "mode: branch" && printf "%s\n" "$SOUT" | grep -qx "branch: $BR" && printf "%s\n" "$SOUT" | grep -q "^work in: " && printf "%s\n" "$SOUT" | grep -qx "log: new"'
okif "flag: session, nonce; no until; never printed" 'grep -qx "session=$SID" "$A/on" && grep -qx "nonce=$NONCE1" "$A/on" && ! grep -q "^until=" "$A/on" && ! printf "%s" "$SOUT" | grep -q "$NONCE1"'
okif "run file: tag, mode and flag= the last 6 of the nonce" 'grep -qx "tag=$TG" "$A/run" && grep -qx "mode=branch" "$A/run" && grep -qx "flag=${NONCE1: -6}" "$A/run"'
okif "log: Run-start line appended" 'grep -qx "Run-start: $TG ${NONCE1: -6}" "$A/log.md"'

# 2. repo with tracked changes: committed on the new branch, the user's branch untouched
scase; grepo; MAINTIP="$(g rev-parse main)"; printf 'two\n' >> "$P/f.txt"; st
want "tracked changes: STARTED" 0 STARTED
okif "tracked changes: user's branch has not moved" '[ "$(g rev-parse main)" = "$MAINTIP" ]'
okif "tracked changes: committed on the new branch as State before autopilot" '[ "$(g log --format=%s -1)" = "State before autopilot" ] && [ "$(g show HEAD:f.txt | wc -l | tr -d " ")" = 2 ] && [ "$(g rev-parse HEAD~1)" = "$MAINTIP" ]'
okif "tracked changes: the tag points at the snapshot" '[ "$(g rev-parse "$(printf "%s\n" "$SOUT" | sed -n "s/^tag: //p")")" = "$(g rev-parse HEAD)" ]'

# 3. untracked files are listed, never committed
scase; grepo; printf 'scratch\n' > "$P/notes.txt"; st
okif "untracked: not committed, listed in a tell user line" '! g ls-files | grep -q notes.txt && printf "%s" "$SOUT" | grep -q "^tell user:.*notes.txt" && [ -f "$P/notes.txt" ]'

# 4. continuing: the same branch, the run file kept, CONTINUED
scase; grepo; st; B1="$(g symbolic-ref --short HEAD)"; R1="$(cat "$A/run" | head -n 2)"; printf 'x\n' >> "$A/log.md"
NONCE1="zzzzzzzz9999"; st
want "continuing run: CONTINUED" 0 CONTINUED
okif "continuing run: same branch, same tag, restamped with the new nonce, log continues" '[ "$(g symbolic-ref --short HEAD)" = "$B1" ] && [ "$(head -n 2 "$A/run")" = "$R1" ] && grep -qx "flag=zz9999" "$A/run" && printf "%s\n" "$SOUT" | grep -qx "log: continue" && [ "$(g branch --list "autopilot/*" | wc -l | tr -d " ")" = 1 ]'
NONCE1="abcdefgh1234"

# 5. a run file with mode=worktree while the checkout is on the user's branch: a new run
scase; grepo; mkdir -p "$A"; printf 'tag=autopilot-start-20200101-0101\nmode=worktree\n' > "$A/run"; st
want "worktree run file + the user's branch: a new run" 0 STARTED
okif "...on a new autopilot/<ts> branch with a fresh run file" 'g symbolic-ref --short HEAD | grep -q "^autopilot/2" && ! grep -q 20200101 "$A/run" && grep -qx "mode=branch" "$A/run"'
# ...and a run file whose tag belongs to another branch: also new
scase; grepo; g checkout -q -b autopilot/20200202-0202; mkdir -p "$A"; printf 'tag=autopilot-start-20200101-0101\nmode=branch\n' > "$A/run"; st
want "run file of another branch: a new run" 0 STARTED

# 6. isolation=worktree
scase; grepo; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; MAINTIP="$(g rev-parse main)"; printf 'dirty\n' >> "$P/f.txt"; st
want "isolation=worktree: STARTED" 0 STARTED
WT="$(printf '%s\n' "$SOUT" | sed -n 's/^work in: //p')"
okif "isolation=worktree: delegates to the helper (worktree exists, mode=worktree, user's checkout untouched)" '[ -d "$WT" ] && [ "$WT" != "$P" ] && printf "%s\n" "$SOUT" | grep -qx "mode: worktree" && grep -qx "mode=worktree" "$A/run" && [ "$(g symbolic-ref --short HEAD)" = main ] && grep -q dirty "$P/f.txt" && [ -f "$A/worktree" ]'
okif "isolation=worktree: run file stamped with the flag" 'grep -qx "flag=${NONCE1: -6}" "$A/run"'
NONCE1="zzzzzzzz9999"; st
want "isolation=worktree: second call continues" 0 CONTINUED
NONCE1="abcdefgh1234"
scase; grepo; mkdir -p "$P/sub"; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; SROOT="$P/sub"; st; SROOT=""
want "isolation=worktree: a subfolder project is refused" 2 REFUSED
okif "...with the way out and no flag" 'printf "%s" "$SOUT" | grep -q "isolation=branch" && [ ! -e "$P/sub/.claude/autopilot/on" ]'

# 7. foreign state
scase; grepo; mkdir -p "$C/elsewhere"
if mklink "$C/elsewhere" "$P/.claude"; then
  st; want "symlinked .claude: REFUSED" 2 REFUSED
  okif "...and nothing written" '[ -z "$(ls -A "$C/elsewhere")" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
else ok "symlinked .claude (skipped: no symbolic links here)"; fi
scase; grepo; mkdir -p "$A"; printf 'planted\n' > "$A/log.md"; g add -f .claude/autopilot/log.md && g commit -q -m planted; st
want "tracked file under .claude/autopilot: REFUSED" 2 REFUSED
okif "...no flag, branch untouched" '[ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
scase; grepo; mkdir -p "$A"; if mklink "$C/elsewhere" "$A/originals"; then st; want "a link inside .claude/autopilot: REFUSED" 2 REFUSED; else ok "link inside the state folder (skipped: no symbolic links here)"; fi

# 8. another session
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"; st
want "live other session: REFUSED" 2 REFUSED
okif "...its flag is untouched and the branch not switched" 'grep -qx "nonce=ownerown1234" "$A/on" && [ "$(g symbolic-ref --short HEAD)" = main ]'
st --takeover
want "live other session + --takeover: STARTED" 0 STARTED
okif "...the flag is ours now" 'grep -qx "session=$SID" "$A/on" && ! grep -q ownerown "$A/on"'
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; st
want "stale other session (no transcript): STARTED" 0 STARTED
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"; printf 'stale_minutes=0\n' > "$CF/autopilot.conf"; st --takeover
want "stale_minutes=0 never takes over" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; printf '%s 70\n' $((NOW + 3600)) > "$A/.paused"; st
want "a run paused by the 5-hour limit is alive" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; st
okif "a stale task flag: a project run starts, with a note" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^tell user:.*task"'

# 9. argument checks: nothing written
scase; grepo; NONCE1="k3v9q2xw7m4p"; st; want "the example nonce is refused" 2 REFUSED
NONCE1="short1"; st; want "a short nonce is refused" 2 REFUSED
NONCE1="abcdefgh1234"; st --until $((NOW - 60)); want "--until in the past is refused" 2 REFUSED
okif "...nothing written" '[ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
st --until $((NOW + 3600)); want "--until in the future: STARTED" 0 STARTED
okif "...until= in the flag" 'grep -qx "until=$((NOW + 3600))" "$A/on"'

# 10. the flag is written last: a failing snapshot commit leaves no flag
scase; printf 'x\n' > "$P/a.txt"; : > "$C/emptycfg"
SOUT="$(HOME="$H" GIT_CONFIG_GLOBAL="$C/emptycfg" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$START" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
want "a failing snapshot commit: REFUSED" 2 REFUSED
okif "...and no flag was written" '[ ! -e "$A/on" ]'

# 11. the home directory: git skipped, with a note
scase; SROOT="$H"; st; SROOT=""
want "project = home directory: STARTED" 0 STARTED
okif "...git skipped with a note, no repository created, no run file" 'printf "%s" "$SOUT" | grep -q "^tell user:.*git was skipped" && [ ! -e "$H/.git" ] && [ ! -e "$H/.claude/autopilot/run" ] && [ -f "$H/.claude/autopilot/on" ]'

# 12. the name clash within a minute: -2 suffix on branch and tag
scase; grepo; T0="$(date +%Y%m%d-%H%M)"; g branch "autopilot/$T0"; st; T1="$(date +%Y%m%d-%H%M)"
if [ "$T0" = "$T1" ]; then okif "name clash in the same minute: suffix -2 on branch and tag" '[ "$(g symbolic-ref --short HEAD)" = "autopilot/$T0-2" ] && grep -qx "tag=autopilot-start-$T0-2" "$A/run"'
else ok "name clash (skipped: the minute changed)"; fi

# 13. limits
scase; grepo; printf 'five_pct=90\nfive_reset=%s\nweek_pct=10\nweek_reset=%s\nupdated=%s\n' $((NOW + 3600)) $((NOW + 400000)) "$NOW" > "$CF/autopilot-usage"; st
want "5-hour limit at the threshold: REFUSED" 2 REFUSED
okif "...nothing started" '[ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
scase; grepo; printf 'five_pct=10\nfive_reset=%s\nweek_pct=90\nweek_reset=%s\nupdated=%s\n' $((NOW + 3600)) $((NOW + 400000)) "$NOW" > "$CF/autopilot-usage"; printf 'weekly_free_days=\n' > "$CF/autopilot.conf"; st
want "weekly limit at the threshold, no unlock: REFUSED" 2 REFUSED
okif "...asks for yes-yes-yes" 'printf "%s" "$SOUT" | grep -q "yes-yes-yes"'
st --unlocked
want "weekly limit with --unlocked: STARTED" 0 STARTED
okif "...unlocked file created" '[ -f "$A/unlocked" ]'
scase; grepo; st
okif "no limit data: a note" 'printf "%s" "$SOUT" | grep -q "^tell user:.*no limit data"'

# 14. v1 leftovers
scase; grepo; mkdir -p "$P/.claude"; printf 'old log\n' > "$P/.claude/autopilot-log.md"; printf 'x\n' > "$P/.claude/autopilot.on"; st
okif "v1 leftovers: the log moves, the old flag goes" 'grep -qx "old log" "$A/log.md" && [ ! -e "$P/.claude/autopilot-log.md" ] && [ ! -e "$P/.claude/autopilot.on" ] && printf "%s\n" "$SOUT" | grep -qx "log: continue"'

# 15. plugin-install chores: status line, block cap, leftover standalone hook
if [ -n "$PY" ]; then
  scase; grepo; PLUG="$REPO"
  printf '{"model":"x","statusLine":{"type":"command","command":"echo mine"},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bash \\"$HOME/.claude/hooks/autopilot-stop.sh\\""}]}]}}\n' > "$CF/settings.json"
  st; want "plugin install: STARTED" 0 STARTED
  okif "status line script copied, the user's line saved verbatim and replaced, other keys kept" '[ -f "$CF/hooks/autopilot-statusline.sh" ] && [ "$(cat "$CF/hooks/autopilot-statusline-orig.sh")" = "echo mine" ] && grep -q "autopilot-statusline.sh" "$CF/settings.json" && grep -q "\"model\"" "$CF/settings.json"'
  okif "leftover standalone Stop hook removed" '! grep -q "autopilot-stop.sh" "$CF/settings.json"'
  okif "block cap set in settings.local.json with the marker, and told" 'grep -q "\"CLAUDE_CODE_STOP_HOOK_BLOCK_CAP\": \"1000\"" "$P/.claude/settings.local.json" && [ -f "$A/block-cap-set" ] && printf "%s" "$SOUT" | grep -q "^tell user:.*8 rounds"'
  NONCE1="zzzzzzzz9999"; st
  okif "second start: no cap note again, the status line is not saved onto itself" '! printf "%s" "$SOUT" | grep -q "8 rounds" && [ "$(cat "$CF/hooks/autopilot-statusline-orig.sh")" = "echo mine" ]'
  NONCE1="abcdefgh1234"
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"statusLine":{"type":"command","command":"echo shared"}}\n' > "$P/.claude/settings.json"; st
  okif "a project statusLine: the autopilot line goes to settings.local.json, the shared file is untouched" 'grep -q "autopilot-statusline" "$P/.claude/settings.local.json" && grep -q "echo shared" "$P/.claude/settings.json" && ! grep -q autopilot "$P/.claude/settings.json"'
else ok "plugin chores (skipped: no Python)"; fi

fi
