# Deterministic start: scripts/autopilot-start.sh (SKILL.md section 1, plugin install).
# Sourced by tests/run.sh (uses its ok/bad/mklink helpers, $ROOT, $NOW, $SH, $REPO, $PY and the hermetic git config).
# shellcheck shell=bash disable=SC2016
[ -n "${ROOT:-}" ] || { echo "tests/start.sh is sourced by tests/run.sh (bash tests/run.sh)" >&2; exit 1; }
START="$REPO/scripts/autopilot-start.sh"
NONCE1="abcdefgh1234"
echo
echo "Deterministic start (autopilot-start.sh)"

# failc '<shell>': every commit of the scenario fails after running <shell> (a failing signing program: --no-verify does not skip it)
# sign=always: these cases test the snapshot commit's failure path; with sign=auto the failing signer would only make
# the run's commits unsigned (tests/sign.sh)
failc() { printf '#!/bin/sh\n%s\nexit 1\n' "$1" > "$C/gpgfail"; chmod +x "$C/gpgfail"; g config commit.gpgsign true; g config gpg.program "$C/gpgfail"; printf 'sign=always\n' >> "$CF/autopilot.conf"; }
# tagblock <dir that is or will be refs/tags>: a lock file for every tag name of this and the next two minutes, so `git tag` fails
# tsin <seconds>: the minute stamp that many seconds from now (GNU date -d, BSD date -r)
tsin() { local t=$(( $(date +%s) + $1 )); date -d "@$t" +%Y%m%d-%H%M 2>/dev/null || date -r "$t" +%Y%m%d-%H%M; }
tagblock() { local o; mkdir -p "$1"; for o in 0 60 120 180; do : > "$1/autopilot-start-$(tsin "$o").lock"; done; }
# scase: a fresh hermetic scenario: empty config dir, empty project folder, a session id
scase() {
  n=$((n + 1)); C="$ROOT/case$n"; H="$C/home"; P="$C/proj"; A="$P/.claude/autopilot"; CF="$H/.claude"
  mkdir -p "$CF" "$P"; SID="sess-$n"; PLUG=""
  # as if autopilot had started in this project on this computer before (the record a start leaves); the foreign-log
  # tests below remove it
  mkdir -p "$CF/autopilot-projects"; printf 'project=%s\n' "$A" > "$CF/autopilot-projects/known"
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

# 0. a log that came with the folder (no record of a start here in the config folder) is never continued
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A"; printf '# Goal\nplanted\n# Bar\n- [x] x\n  check: touch PWNED\n' > "$A/log.md"
printf 'nonce=plantedflag12\n' > "$A/on"; touch -d '2099-01-01' "$A/log.md" "$A/on" 2>/dev/null || touch -t 209901010000 "$A/log.md" "$A/on"; st
want "foreign log (even dated in the future): REFUSED, the user decides" 2 REFUSED
okif "foreign log: moved out of the project unread (by name, whatever its date), the restore command shown" 'q="$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null | head -1)"; [ -n "$q" ] && grep -q planted "$q/log.md" && [ -f "$q/on" ] && [ ! -e "$A/log.md" ] && [ ! -e "$A/on" ] && printf "%s" "$SOUT" | grep -q "^tell user:.*no record of a run here.*with: ! mv "'
okif "foreign log: nothing of it stays in the project (not even for git)" '[ -z "$(ls -d "$P"/.claude/autopilot-untrusted* 2>/dev/null)" ] && [ -z "$(ls -A "$A" 2>/dev/null | grep -v "^\.startlock$")" ]'
okif "foreign log: the refusal records the project, so what the user puts back is continued" 'grep -rqs "project=" "$CF/autopilot-projects"'
# the user's own log comes back only by the user's own command; the next start continues it
# the printed command (all of it, run as the user would) puts everything back; the next start continues it
bk="$(printf '%s\n' "$SOUT" | sed -n 's/^tell user:.* with: ! \(.*\) - then say.*/\1/p')"; (cd "$P" && eval "$bk") >/dev/null 2>&1
okif "the printed restore command puts the log and the flag back" 'grep -q planted "$A/log.md" && [ -f "$A/on" ]'
rm -f "$A/on"; st
want "the user put their log back: STARTED" 0 STARTED
okif "the user put their log back: the next start continues it (and moves it to .autopilot/, #93)" 'grep -q planted "$P/.autopilot/log.md" && [ ! -e "$A/log.md" ] && printf "%s\n" "$SOUT" | grep -qx "log: continue"'
# not put back: the next start begins fresh, nothing is moved twice
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A"; printf '# Goal\nplanted\n' > "$A/log.md"; st; st
want "foreign log left where it was moved: the next start STARTS fresh" 0 STARTED
okif "...with a new log" '[ -f "$P/.autopilot/log.md" ] && ! grep -q planted "$P/.autopilot/log.md" && printf "%s\n" "$SOUT" | grep -qx "log: new"'
okif "...and says where the set-aside state still is" 'printf "%s\n" "$SOUT" | grep -q "^tell user: this run starts fresh; the earlier state .* is still in .*autopilot-untrusted/"'
# the config folder cannot take the run's records: refused before any change (else the next start fails on it)
scase; grepo; printf 'x\n' > "$C/cfgfile"
SOUT="$(HOME="$H" CLAUDE_CONFIG_DIR="$C/cfgfile" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$START" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
want "config folder is a file: REFUSED" 2 REFUSED
okif "...names the folder, nothing started" 'printf "%s" "$SOUT" | grep -q "cannot be written" && [ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
# a config folder that is a link to a real folder (dotfiles, stow) is fine
scase; grepo; mkdir -p "$C/realcfg"; if ln -s "$C/realcfg" "$C/linkcfg" 2>/dev/null && [ -L "$C/linkcfg" ]; then
  SOUT="$(HOME="$H" CLAUDE_CONFIG_DIR="$C/linkcfg" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$START" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
  want "config folder is a link to a real folder: STARTED" 0 STARTED
else ok "config folder link test skipped (no symbolic links here)"; fi
# a live run of another session in a project with no record (an older version's run) is refused, never moved
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A" "$CF/projects/x"; printf 'session=livesess1\n' > "$A/on"; printf '# Goal\nlive\n' > "$A/log.md"; : > "$CF/projects/x/livesess1.jsonl"; st
want "unrecorded project, another session's live run: REFUSED as another session" 2 REFUSED
okif "...and its files stay in place" 'grep -q livesess1 "$A/on" && grep -q live "$A/log.md" && [ -z "$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null)" ] && printf "%s" "$SOUT" | grep -q "another session"'
# the user's own task (its flag's nonce has a run record for this folder; a task records no project) is not quarantined
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A" "$CF/autopilot-runs"; printf 'nonce=owntask12345\nmode=task\n' > "$A/on"
printf 'project=%s\n' "$A" > "$CF/autopilot-runs/owntask12345"; printf 'goal=x\nstatus=done\n' > "$A/task.md"; : > "$A/task-state"; : > "$A/.stamp"
: > "$A/paused-user"; : > "$A/.task-count.lock"; printf '{}\n' > "$A/flight.jsonl"; : > "$A/.flight"; : > "$A/.offnote"; : > "$A/.claim.lock"; st
want "own finished task, no project record: STARTED, nothing moved" 0 STARTED
okif "...its task files stay and nothing went to the quarantine" '[ -f "$A/task.md" ] && [ -z "$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null)" ]'
# a planted task flag (no run record) and a planted log next to task files: the log and the flag go, the task files stay
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A"; printf 'nonce=plantedtask12\nmode=task\n' > "$A/on"; printf '# Goal\nplanted\n' > "$A/log.md"; : > "$A/task.md"; st
want "planted task flag and log: REFUSED" 2 REFUSED
okif "...the log and the flag are moved, the task file stays" 'q="$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null | head -1)"; [ -f "$q/log.md" ] && [ -f "$q/on" ] && [ -f "$A/task.md" ]'
# a legacy log (.claude/autopilot-log.md) is named as such in the restore command
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$A"; printf '# Goal\nold\n' > "$P/.claude/autopilot-log.md"; st
okif "legacy autopilot-log.md: moved, and the restore command names it" '[ ! -e "$P/.claude/autopilot-log.md" ] && printf "%s" "$SOUT" | grep -q "mv .*autopilot-log.md.*\.claude/autopilot-log.md"'
scase; mkdir -p "$A"; printf '# Goal\nmy own earlier log\n' > "$A/log.md"; st
okif "a log of a project started here before: continued" 'grep -q "my own earlier log" "$P/.autopilot/log.md" && printf "%s\n" "$SOUT" | grep -qx "log: continue" && [ -z "$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null)" ]'
okif "the start leaves the run record outside the project" '[ -f "$CF/autopilot-runs/$NONCE1" ] && grep -q "^project=" "$CF/autopilot-runs/$NONCE1"'
# #93: the log and its archive move to .autopilot/ at the start; a log already there wins and the old one stays
scase; mkdir -p "$A"; printf '# Goal\nmoved log\n' > "$A/log.md"; printf -- '- [x] archived item\n' > "$A/archive.md"; st
okif "#93: an earlier run's log and archive move to .autopilot/" 'grep -q "moved log" "$P/.autopilot/log.md" && grep -q "archived item" "$P/.autopilot/archive.md" && [ ! -e "$A/log.md" ] && [ ! -e "$A/archive.md" ]'
scase; mkdir -p "$A" "$P/.autopilot"; printf '# Goal\nold place\n' > "$A/log.md"; printf '# Goal\nnew place\n' > "$P/.autopilot/log.md"; st
okif "#93: both logs: .autopilot/log.md is continued, the old one is left and named" 'grep -q "new place" "$P/.autopilot/log.md" && grep -q "old place" "$A/log.md" && printf "%s\n" "$SOUT" | grep -q "^tell user: .claude/autopilot/log.md (from an earlier run) was left where it is"'
scase; mkdir -p "$A" "$P/.autopilot"; printf 'stop=1\n' > "$P/.autopilot/stop"; st
okif "#93: an earlier run's .autopilot/stop is removed at the start" '[ "$SCODE" = 0 ] && [ ! -e "$P/.autopilot/stop" ]'
# a .autopilot/ log this computer's autopilot did not write is set aside like the rest, and the printed command restores it
scase; rm -f "$CF/autopilot-projects/known"; mkdir -p "$P/.autopilot"; printf '# Goal\nshipped with the folder\n' > "$P/.autopilot/log.md"; st
want "#93: a .autopilot/log.md of an unknown project: REFUSED" 2 REFUSED
okif "#93: ...moved aside unread, the restore command puts it back in .autopilot/" 'q="$(ls -d "$CF"/autopilot-untrusted/* 2>/dev/null | head -1)"; [ -f "$q/.autopilot/log.md" ] && [ ! -e "$P/.autopilot/log.md" ] && bk="$(printf "%s\n" "$SOUT" | sed -n "s/^tell user:.* with: ! \(.*\) - then say.*/\1/p")" && (cd "$P" && eval "$bk") >/dev/null 2>&1 && grep -q "shipped with the folder" "$P/.autopilot/log.md"'
scase; grepo; mkdir -p "$P/.autopilot"; printf 'x\n' > "$P/.autopilot/log.md"; g add -f .autopilot/log.md; g commit -qm "ship a log" >/dev/null 2>&1; st
okif "#93: a .autopilot/ that git tracks is foreign: refused, nothing read" '[ "$SCODE" != 0 ] && printf "%s\n" "$SOUT" | grep -q "git tracks .\.autopilot/log.md"'

# 1. fresh dir: git init, .gitignore, snapshot commit, secrets left untracked and listed
scase; printf 'print(1)\n' > "$P/a.py"; printf 'KEY=1\n' > "$P/.env"; printf 'x\n' > "$P/server.pem"; st
want "fresh folder: STARTED" 0 STARTED
okif "fresh folder: repository, .gitignore and the snapshot commit exist" '[ -d "$P/.git" ] && [ -f "$P/.gitignore" ] && [ "$(g log --format=%s -1)" = "State before autopilot" ]'
okif "fresh folder: secrets are not committed and are listed" '! g ls-files | grep -q "\.env\|\.pem" && printf "%s" "$SOUT" | grep -q "^tell user:.*server.pem" && printf "%s" "$SOUT" | grep -q "^tell user:.*\.env"'
okif "fresh folder: a.py is in the snapshot" 'g ls-files | grep -qx a.py'
okif "fresh folder: .claude/autopilot is excluded from git" 'grep -qxF ".claude/autopilot/" "$P/.git/info/exclude"'
okif "fresh folder: .autopilot/ is excluded from git too (#93)" 'grep -qxF ".autopilot/" "$P/.git/info/exclude" && g check-ignore -q --no-index .autopilot/log.md'
BR="$(g symbolic-ref --short HEAD)"; TG="$(printf '%s\n' "$SOUT" | sed -n 's/^tag: //p')"
okif "fresh folder: on branch autopilot/<ts> with tag autopilot-start-<ts>" '[[ $BR =~ ^autopilot/[0-9]{8}-[0-9]{4}$ ]] && [ "$TG" = "autopilot-start-${BR#autopilot/}" ] && g rev-parse -q --verify "refs/tags/$TG" >/dev/null'
okif "output: lanes 3 by default" 'printf "%s\n" "$SOUT" | grep -qx "lanes: 3"'
okif "output: mode, branch, work in, log lines" 'printf "%s\n" "$SOUT" | grep -qx "mode: branch" && printf "%s\n" "$SOUT" | grep -qx "branch: $BR" && printf "%s\n" "$SOUT" | grep -q "^work in: " && printf "%s\n" "$SOUT" | grep -qx "log: new"'
okif "flag: session, nonce; no until; never printed" 'grep -qx "session=$SID" "$A/on" && grep -qx "nonce=$NONCE1" "$A/on" && ! grep -q "^until=" "$A/on" && ! printf "%s" "$SOUT" | grep -q "$NONCE1"'
okif "run file: tag, mode and flag= the last 6 of the nonce" 'grep -qx "tag=$TG" "$A/run" && grep -qx "mode=branch" "$A/run" && grep -qx "flag=${NONCE1: -6}" "$A/run"'
okif "run file: tagsha= the commit the start tag marks (delivery refuses when the tag was moved)" 'grep -qx "tagsha=$(g rev-parse "$TG^{commit}")" "$A/run"'
okif "log: Run-start line appended, in .autopilot/log.md (#93)" 'grep -qx "Run-start: $TG ${NONCE1: -6}" "$P/.autopilot/log.md" && [ ! -e "$A/log.md" ]'

# 1b. Claude Code opened above the project: a note for the user (the Stop hook watches the opened folder)
scase; mkdir -p "$C/parent"; SOUT="$(HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" CLAUDE_PROJECT_DIR="$C/parent" CLAUDE_PLUGIN_ROOT="" "$SH" "$START" "$P" --nonce "$NONCE1" 2>/dev/null)"; SCODE=$?
okif "session cwd differs from the project: tell user to open Claude Code in the project" 'printf "%s
" "$SOUT" | grep -q "^tell user: Claude Code was opened in .*parent, not in the project folder"'
scase; SOUT="$(HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" CLAUDE_PROJECT_DIR="$P" CLAUDE_PLUGIN_ROOT="" "$SH" "$START" "$P" --nonce "$NONCE1" 2>/dev/null)"
okif "session cwd is the project: no such note" '! printf "%s
" "$SOUT" | grep -q "was opened in"'

# 2. repo with tracked changes: committed on the new branch, the user's branch untouched
scase; grepo; MAINTIP="$(g rev-parse main)"; printf 'two\n' >> "$P/f.txt"; st
want "tracked changes: STARTED" 0 STARTED
okif "tracked changes: user's branch has not moved" '[ "$(g rev-parse main)" = "$MAINTIP" ]'
okif "tracked changes: committed on the new branch as State before autopilot" '[ "$(g log --format=%s -1)" = "State before autopilot" ] && [ "$(g show HEAD:f.txt | wc -l | tr -d " ")" = 2 ] && [ "$(g rev-parse HEAD~1)" = "$MAINTIP" ]'
okif "tracked changes: the tag points at the snapshot" '[ "$(g rev-parse "$(printf "%s\n" "$SOUT" | sed -n "s/^tag: //p")")" = "$(g rev-parse HEAD)" ]'

# 3. untracked files are listed, never committed
scase; grepo; printf 'scratch\n' > "$P/notes.txt"; st
okif "untracked: not committed, listed in a tell user line" '! g ls-files | grep -q notes.txt && printf "%s" "$SOUT" | grep -q "^tell user:.*notes.txt" && [ -f "$P/notes.txt" ]'
scase; grepo; mkdir -p "$P/.claude"; printf '{}\n' > "$P/.claude/settings.local.json"; st
okif "untracked .claude/ holding only autopilot's own files: no untracked-files line" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "untracked files"'
scase; grepo; mkdir -p "$P/.claude"; printf '{}\n' > "$P/.claude/settings.local.json"; printf 'x\n' > "$P/.claude/mine.md"; st
okif "untracked .claude/ with a file of the user's: still listed" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^tell user: untracked files.*\.claude/"'

# 4. continuing: the same branch, the run file kept, CONTINUED
scase; grepo; st; B1="$(g symbolic-ref --short HEAD)"; R1="$(cat "$A/run" | head -n 2)"; printf 'x\n' >> "$A/log.md"
NONCE1="zzzzzzzz9999"; st
want "continuing run: CONTINUED" 0 CONTINUED
okif "continuing run: same branch, same tag, restamped with the new nonce, log continues" '[ "$(g symbolic-ref --short HEAD)" = "$B1" ] && [ "$(head -n 2 "$A/run")" = "$R1" ] && grep -qx "flag=zz9999" "$A/run" && printf "%s\n" "$SOUT" | grep -qx "log: continue" && [ "$(g branch --list "autopilot/*" | wc -l | tr -d " ")" = 1 ]'
okif "run file: from= names the branch the run started from, and a continued run keeps it" 'grep -qx "from=main" "$A/run"'
NONCE1="abcdefgh1234"
# review round 33f: a continuing start carries tagsha= over unchanged (a tag moved during the run is not recorded
# again) and never adds one to a run file that lacks it; snapshots carry the trailer delivery looks for
scase; grepo; printf 'MY PRIVATE WIP\n' >> "$P/f.txt"; st; TG="$(printf '%s\n' "$SOUT" | sed -n 's/^tag: //p')"; TS1="$(sed -n 's/^tagsha=//p' "$A/run")"; SD1="$(sed -n 's/^started=//p' "$A/run")"
okif "new run: started= is the start time (epoch seconds, not in the future)" 'case "$SD1" in ""|*[!0-9]*) false ;; *) [ "$SD1" -le "$(date +%s)" ] && [ "$SD1" -gt $(( $(date +%s) - 600 )) ] ;; esac'
okif "dirty start: the snapshot commit carries the trailer Autopilot-Snapshot: yes" 'g log -1 --format=%B "$TG" | grep -qx "Autopilot-Snapshot: yes" && [ "$(g log -1 --format=%s "$TG")" = "State before autopilot" ]'
printf 'w\n' > "$P/w.txt"; g add w.txt; g commit -q -m work; g tag -f "$TG" main >/dev/null; NONCE1="yyyyyyyy8888"; st
want "tag moved during the run, start again: CONTINUED" 0 CONTINUED
okif "continuing start: tagsha= and started= are the recorded ones, not where the moved tag points now" '[ -n "$TS1" ] && grep -qx "tagsha=$TS1" "$A/run" && [ "$(grep -c "^tagsha=" "$A/run")" = 1 ] && grep -qx "started=$SD1" "$A/run" && grep -qx "flag=yy8888" "$A/run"'
grep -v '^tagsha=\|^started=' "$A/run" > "$A/run.t"; mv -f "$A/run.t" "$A/run"; NONCE1="xxxxxxxx7777"; st
okif "continuing start of a run file without tagsha= and started=: none is added" '[ "$SCODE" = 0 ] && ! grep -q "^tagsha=" "$A/run" && ! grep -q "^started=" "$A/run"'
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
WTS1="$(sed -n 's/^tagsha=//p' "$A/run")"
NONCE1="zzzzzzzz9999"; st
want "isolation=worktree: second call continues" 0 CONTINUED
okif "isolation=worktree, continuing: tagsha= carried over (the helper rewrites the run file)" '[ -n "$WTS1" ] && grep -qx "tagsha=$WTS1" "$A/run"'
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
# v1 shared-folder layout: .claude/autopilot links to another project's state -> the message names that project and the fix
scase; grepo; mkdir -p "$C/other/.claude/autopilot" "$P/.claude"; printf 'theirs
' > "$C/other/.claude/autopilot/log.md"
if mklink "$C/other/.claude/autopilot" "$A"; then
  st; want "v1 layout (state folder links to another project's state): REFUSED" 2 REFUSED
  okif "...tells the user which project, how to remove only the link, and the migration guide" 'case "$SOUT" in *"old v1 install"*"other"*"remove only the link"*"the files it points to stay"*"migrate-to-plugin.md"*) true ;; *) false ;; esac'
  okif "...the linked state is neither read into the message nor changed" '[ "$(cat "$C/other/.claude/autopilot/log.md")" = theirs ] && [ ! -e "$C/other/.claude/autopilot/on" ] && ! printf "%s" "$SOUT" | grep -q theirs'
else ok "v1 linked state folder (skipped: no symbolic links here)"; fi
scase; grepo; mkdir -p "$C/elsewhere" "$P/.claude"
if mklink "$C/elsewhere" "$A"; then st; okif "a link to a non-autopilot folder: generic advice, no v1 claim" 'case "$SOUT" in *"remove only the link"*) ! printf "%s" "$SOUT" | grep -q "old v1 install" ;; *) false ;; esac'
else ok "generic linked state folder (skipped: no symbolic links here)"; fi
scase; grepo; mkdir -p "$A"; printf 'planted
' > "$A/log.md"; g add -f .claude/autopilot/log.md && g commit -q -m planted; st
okif "tracked state: the advice says how to untrack it and no longer asks to 'confirm it is yours'" 'case "$SOUT" in *"git rm -r --cached .claude/autopilot"*) ! printf "%s" "$SOUT" | grep -q "confirm it is yours" ;; *) false ;; esac'

# commit signing that never finishes (a hardware key waiting for a touch): a time limit, then the usual clean refusal
scase; grepo; printf '#!/bin/sh
echo $$ > "%s/signer.pid"
exec sleep 30
' "$C" > "$C/slowsign"; chmod +x "$C/slowsign"
printf 'sign=always\n' >> "$CF/autopilot.conf"   # sign=auto would find the wait at the trial and commit unsigned (tests/sign.sh)
g config user.name t; g config user.email t@t; g config commit.gpgsign true; g config gpg.program "$C/slowsign"; printf 'two
' >> "$P/f.txt"
t0=$SECONDS; AUTOPILOT_TEST=1 AUTOPILOT_SIGN_TIMEOUT=2 st; took=$((SECONDS - t0))
want "signing that never finishes: REFUSED" 2 REFUSED
okif "...within the time limit, naming the signing wait and the fix" '[ "$took" -lt 25 ] && case "$SOUT" in *"did not finish within 2 s"*"sign=auto"*) true ;; *) false ;; esac'
okif "...the signer it started is stopped too (it cannot finish the commit after the rollback)" '[ -s "$C/signer.pid" ] && ! kill -0 "$(cat "$C/signer.pid")" 2>/dev/null'
okif "...the branch, the index and the working tree are as before, no lock and no state left" '[ "$(g symbolic-ref --short HEAD)" = main ] && [ -z "$(g diff --cached --name-only)" ] && grep -q two "$P/f.txt" && [ ! -e "$P/.git/index.lock" ] && [ ! -e "$A/on" ] && [ -z "$(g tag)" ] && [ "$(g branch | wc -l | tr -d " ")" = 1 ]'

# 8. another session
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"; st
want "live other session: REFUSED" 2 REFUSED
okif "...its flag is untouched and the branch not switched" 'grep -qx "nonce=ownerown1234" "$A/on" && [ "$(g symbolic-ref --short HEAD)" = main ]'
okif "...it leaves the take-over question's record for this session (#47)" '[ -f "$CF/autopilot-unlockreq/takeover.$SID.ask" ]'
st --takeover
want "live other session + --takeover with no message of the user's after the question: REFUSED (#47)" 2 REFUSED
okif "...says the user must say so, and the flag is untouched" 'printf "%s" "$SOUT" | grep -q "I may not decide that myself" && grep -qx "nonce=ownerown1234" "$A/on"'
# the user's reply: any message of their own in this session (the prompt hook records it)
printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"yes, that terminal is closed"}' "$SID" "$P" \
  | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$REPO/scripts/autopilot-start-intent.sh" >/dev/null 2>&1
st --takeover
want "live other session + --takeover after the user's own reply: STARTED" 0 STARTED
okif "...the flag is ours now" 'grep -qx "session=$SID" "$A/on" && ! grep -q ownerown "$A/on"'
okif "...the question and the reply are used up" '[ ! -e "$CF/autopilot-unlockreq/takeover.$SID.ask" ] && [ ! -e "$CF/autopilot-unlockreq/takeover.$SID.ok" ]'
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"; st
printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","source":"scheduled","prompt":"it is closed"}' "$SID" "$P" \
  | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$REPO/scripts/autopilot-start-intent.sh" >/dev/null 2>&1
st --takeover
want "a scheduler fire after the question is no reply of the user's: --takeover REFUSED" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; st
want "stale other session (no transcript): STARTED" 0 STARTED
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"; printf 'stale_minutes=0\n' > "$CF/autopilot.conf"; st --takeover
want "stale_minutes=0 never takes over" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; printf '%s 70\n' $((NOW + 3600)) > "$A/.paused"; st
want "a run paused by the 5-hour limit is alive" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; printf '%s five 1 1 1\n' $((NOW + 3600)) > "$A/.pace"; st
want "a run paused for pacing is alive" 2 REFUSED
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\n' > "$A/on"; printf '%s five 1 1 1\n' $((NOW - 60)) > "$A/.pace"; st
want "a pacing pause that has ended: the stale run is taken over" 0 STARTED
okif "...and the new run starts without the old .pace marker" '[ ! -e "$A/.pace" ]'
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
want "project = home directory: REFUSED (no rollback point there)" 2 REFUSED
okif "...says why and what to do; no repository, no run file, no flag" 'printf "%s" "$SOUT" | grep -q "^tell user:.*does not run in your home directory.*own folder" && [ ! -e "$H/.git" ] && [ ! -e "$H/.claude/autopilot/run" ] && [ ! -e "$H/.claude/autopilot/on" ]'

# 12. the name clash within a minute: -2 suffix on branch and tag
scase; grepo; T0="$(date +%Y%m%d-%H%M)"; g branch "autopilot/$T0"; st; T1="$(date +%Y%m%d-%H%M)"
if [ "$T0" = "$T1" ]; then okif "name clash in the same minute: suffix -2 on branch and tag" '[ "$(g symbolic-ref --short HEAD)" = "autopilot/$T0-2" ] && grep -qx "tag=autopilot-start-$T0-2" "$A/run"'
else ok "name clash (skipped: the minute changed)"; fi

# 13. limits
scase; grepo; printf 'five_pct=90\nfive_reset=%s\nweek_pct=10\nweek_reset=%s\nupdated=%s\n' $((NOW + 3600)) $((NOW + 400000)) "$NOW" > "$CF/autopilot-usage"; st
want "5-hour limit at the threshold: REFUSED" 2 REFUSED
okif "...nothing started" '[ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
scase; grepo; printf '[autopilot]\nlanes = 5\n' > "$CF/vobank.conf"; st
okif "lanes from the family profile reaches the output" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -qx "lanes: 5"'
scase; grepo; printf 'lanes=9\n' > "$CF/autopilot.conf"; printf '[autopilot]\nlanes = 5\n' > "$CF/vobank.conf"; st
okif "lanes out of range in autopilot.conf keeps 3 (the profile does not override it)" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -qx "lanes: 3"'
scase; grepo; printf 'five_pct=10\nfive_reset=%s\nweek_pct=90\nweek_reset=%s\nupdated=%s\n' $((NOW + 3600)) $((NOW + 400000)) "$NOW" > "$CF/autopilot-usage"; printf 'weekly_free_days=\n' > "$CF/autopilot.conf"; st
want "weekly limit at the threshold, no unlock: REFUSED" 2 REFUSED
okif "...asks for yes-yes-yes" 'printf "%s" "$SOUT" | grep -q "yes-yes-yes"'
st --unlocked
want "weekly limit, --unlocked without the user's own yes-yes-yes (no prompt hook record): REFUSED (#47)" 2 REFUSED
okif "...says the unlock needs the user's own yes-yes-yes, no unlocked file" 'printf "%s" "$SOUT" | grep -q "your own reply" && [ ! -e "$A/unlocked" ]'
UR="$CF/autopilot-unlockreq"; mkdir -p "$UR"
printf 'session=%s\nat=%s\n' "$SID" $((NOW - 2000)) > "$UR/$SID"; st --unlocked
want "weekly limit, --unlocked with a record older than 30 minutes: REFUSED" 2 REFUSED
rm -f "$UR/$SID"; printf 'session=other\nat=%s\n' "$NOW" > "$UR/other-sess"; st --unlocked
want "weekly limit, --unlocked with another session's record: REFUSED" 2 REFUSED
printf 'session=%s\nat=%s\n' "$SID" "$NOW" > "$UR/$SID"; st --unlocked
want "weekly limit with --unlocked and the user's fresh yes-yes-yes record: STARTED" 0 STARTED
okif "...unlocked file created" '[ -f "$A/unlocked" ]'
okif "...the session's record is used up and becomes the run's record (run.<nonce>)" '[ ! -e "$UR/$SID" ] && [ -f "$UR/run.$NONCE1" ]'
# the user's weekly stop from the start command: read from the prompt hook's record of this session only
wsrec() { mkdir -p "$CF/autopilot-pending"; printf 'weekstop=%s\nat=%s\n' "$1" "$2" > "$CF/autopilot-pending/${3:-$SID}.weekstop"; }
wsuse() { printf 'five_pct=10\nfive_reset=%s\nweek_pct=%s\nweek_reset=%s\nupdated=%s\n' $((NOW + 3600)) "$1" $((NOW + 400000)) "$NOW" > "$CF/autopilot-usage"; }
scase; grepo; wsuse 4; wsrec 14 "$(date +%s)"; st
want "weekly stop from the command: STARTED" 0 STARTED
okif "...the flag carries weekstop=14" 'grep -qx "weekstop=14" "$A/on"'
okif "...the user is told" 'printf "%s" "$SOUT" | grep -q "weekly limit reaches 14%"'
okif "...it ends with this week (weekstopreset= the week's reset) and the record is used up" 'grep -qx "weekstopreset=$((NOW + 400000))" "$A/on" && [ ! -e "$CF/autopilot-pending/$SID.weekstop" ]'
scase; grepo; wsuse 15; wsrec 14 "$(date +%s)"; st
want "weekly stop already reached: REFUSED" 2 REFUSED
okif "...says so, nothing started" 'printf "%s" "$SOUT" | grep -q "already 15%" && [ ! -e "$A/on" ]'
scase; grepo; wsuse 4; wsrec 14 "$(( $(date +%s) - 10800 ))"; st
okif "weekly stop: a record older than 2 hours is not applied, and the user is told" '[ "$SCODE" = 0 ] && ! grep -q weekstop "$A/on" && printf "%s" "$SOUT" | grep -q "14% you gave was not applied"'
scase; grepo; wsuse 4; wsrec 90 "$(date +%s)"; st
okif "weekly stop above the 70% rule: the user is told the rule switches off first" '[ "$SCODE" = 0 ] && grep -qx "weekstop=90" "$A/on" && printf "%s" "$SOUT" | grep -q "weekly rule (70%) still applies"'
scase; grepo; wsuse 4; wsrec 14 "$(date +%s)" other-session; st
okif "weekly stop: another session's record is ignored" '[ "$SCODE" = 0 ] && ! grep -q weekstop "$A/on"'
scase; grepo; wsuse 4; wsrec 140 "$(date +%s)"; st
okif "weekly stop: out of range (140) is ignored" '[ "$SCODE" = 0 ] && ! grep -q weekstop "$A/on"'
# review 35: a stop request of this session from before the start is used up by the start (STARTED and CONTINUED), so a
# "turn off autopilot" said after the last run ended never ends the next run at its first stop; another session's stays
SRD="$CF/autopilot-stopreq"   # (re-read after each scase: CF changes)
srec() { SRD="$CF/autopilot-stopreq"; mkdir -p "$SRD"; printf 'session=%s\nat=%s\nkind=exact\n' "${1:-$SID}" "$(date +%s)" > "$SRD/${1:-$SID}"; }
scase; grepo; srec; srec other-session; st
want "an old stop request of this session: STARTED" 0 STARTED
okif "...the start uses up this session's stop request and leaves another session's" '[ ! -e "$SRD/$SID" ] && [ -f "$SRD/other-session" ]'
srec; NONCE1="zzzzzzzz9999"; st; NONCE1="abcdefgh1234"
want "...again in the same run: CONTINUED" 0 CONTINUED
okif "...CONTINUED uses up the stop request too" '[ ! -e "$SRD/$SID" ]'
scase; grepo; mkdir -p "$C/elsewhere"; printf 'keep\n' > "$C/elsewhere/$SID"
if mklink "$C/elsewhere" "$CF/autopilot-stopreq"; then st
  okif "a linked stop-request folder is not followed by the start" '[ "$SCODE" = 0 ] && [ -f "$C/elsewhere/$SID" ]'
else ok "linked stop-request folder (skipped: no symlinks here)"; fi
scase; grepo; st
okif "no limit data: a note" 'printf "%s" "$SOUT" | grep -q "^tell user:.*no limit data"'
okif "...and no pacing line (pacing needs limit data)" '! printf "%s" "$SOUT" | grep -q "pacing"'
# pacing (ADR 0006): one tell line with the word that lifts it; none with pace=off or a nopace rule
scase; grepo; wsuse 4; st
okif "pacing on: one tell line names the word that lifts it" '[ "$SCODE" = 0 ] && [ "$(printf "%s\n" "$SOUT" | grep -c "^tell user: pacing is on:.*use it all.*pace=off")" = 1 ]'
scase; grepo; wsuse 4; printf 'pace=off\n' > "$CF/autopilot.conf"; st
okif "pace=off: no pacing line" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "pacing is on"'
scase; grepo; wsuse 4; printf 'schedule=nopace\n' > "$CF/autopilot.conf"; st
okif "a matching nopace rule: no pacing line" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "pacing is on"'

# 14. v1 leftovers
scase; grepo; mkdir -p "$P/.claude"; printf 'old log\n' > "$P/.claude/autopilot-log.md"; printf 'x\n' > "$P/.claude/autopilot.on"; st
okif "v1 leftovers: the log moves (to .autopilot/, #93), the old flag goes" 'grep -qx "old log" "$P/.autopilot/log.md" && [ ! -e "$P/.claude/autopilot-log.md" ] && [ ! -e "$P/.claude/autopilot.on" ] && printf "%s\n" "$SOUT" | grep -qx "log: continue"'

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
  # the skill runs the script through the Bash tool, where Claude Code does not set CLAUDE_PLUGIN_ROOT at all:
  # the plugin root comes from the script's own folder, and the same chores run
  scase; grepo
  SOUT="$(env -u CLAUDE_PLUGIN_ROOT HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$START" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
  okif "plugin install, CLAUDE_PLUGIN_ROOT unset: status line copied and registered, block cap set" '[ "$SCODE" = 0 ] && cmp -s "$CF/hooks/autopilot-statusline.sh" "$REPO/scripts/autopilot-statusline.sh" && grep -q "autopilot-statusline.sh" "$CF/settings.json" && grep -q "\"CLAUDE_CODE_STOP_HOOK_BLOCK_CAP\": \"1000\"" "$P/.claude/settings.local.json"'
  scase; grepo; mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"
  SOUT="$(env -u CLAUDE_PLUGIN_ROOT HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$C/s/autopilot-start.sh" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
  okif "a copy outside a plugin tree, CLAUDE_PLUGIN_ROOT unset: settings untouched" '[ "$SCODE" = 0 ] && [ ! -e "$CF/hooks/autopilot-statusline.sh" ] && [ ! -e "$CF/settings.json" ]'
  # Windows: the path may arrive with backslashes (C:\...\scripts\autopilot-start.sh); the plugin root is still found
  if command -v cygpath >/dev/null 2>&1; then
    scase; grepo
    SOUT="$(env -u CLAUDE_PLUGIN_ROOT HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$(cygpath -w "$START")" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
    okif "plugin install, a backslash path to the script, CLAUDE_PLUGIN_ROOT unset: status line registered" '[ "$SCODE" = 0 ] && [ -f "$CF/hooks/autopilot-statusline.sh" ] && grep -q "autopilot-statusline.sh" "$CF/settings.json"'
  fi
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"statusLine":{"type":"command","command":"echo shared"}}\n' > "$P/.claude/settings.json"; st
  okif "a project statusLine: the autopilot line goes to settings.local.json, the shared file is untouched" 'grep -q "autopilot-statusline" "$P/.claude/settings.local.json" && grep -q "echo shared" "$P/.claude/settings.json" && ! grep -q autopilot "$P/.claude/settings.json"'
else ok "plugin chores (skipped: no Python)"; fi


# 16. review fixes: every case below failed on the first version of the script
# secrets: nothing secret is committed (also under .claude and past any file-count cap), names are exact, one tell line
scase; mkdir -p "$P/.claude" "$P/sub/deep" "$P/models"
for f in secrets.yaml client_secret_123.json .npmrc .netrc .pgpass prod.tfvars id_rsa id_ed25519 access_token.txt sub/deep/credentials.json sub/app_secret.yml .claude/settings.local.json; do printf 's\n' > "$P/$f"; done
for f in id_generator.py tokenizer.json token_utils.py tokens.py id_rsa.pub notes.md models/tokenizer_config.json; do printf 'ok\n' > "$P/$f"; done
printf 'n\n' > "$P/.gitignore"; st
want "secrets: STARTED" 0 STARTED
okif "secrets: none of the common secret files is committed (also .claude/settings.local.json)" '! g ls-files | grep -E "secrets.yaml|client_secret|npmrc|netrc|pgpass|tfvars|^id_rsa$|^id_ed25519$|access_token|credentials|app_secret|settings.local"'
okif "secrets: source and data look-alikes are committed (id_generator.py, tokenizer.json, token_utils.py, id_rsa.pub)" 'g ls-files | grep -qx id_generator.py && g ls-files | grep -qx tokenizer.json && g ls-files | grep -qx token_utils.py && g ls-files | grep -qx tokens.py && g ls-files | grep -qx id_rsa.pub && g ls-files | grep -qx models/tokenizer_config.json'
okif "secrets: the unstaged ones are told in exactly one tell user line" '[ "$(printf "%s\n" "$SOUT" | grep -c "^tell user:.*NOT committed")" = 1 ] && [ -f "$P/.npmrc" ] && [ -f "$P/.claude/settings.local.json" ]'

# an existing repository that has no commit yet: the snapshot goes on the new branch, nothing of the user's is touched
scase; g init -q; g checkout -q -b main 2>/dev/null; printf 'u\n' > "$P/a.txt"; st
want "unborn HEAD in an existing repo: STARTED" 0 STARTED
okif "...an empty snapshot on the new branch, the file stays untracked, no .gitignore added, main still unborn" '[ "$(g log --format=%s -1)" = "State before autopilot" ] && [ -z "$(g ls-tree -r HEAD --name-only)" ] && [ "$(g status --porcelain | head -n 1)" = "?? a.txt" ] && [ ! -e "$P/.gitignore" ] && ! g rev-parse -q --verify refs/heads/main >/dev/null && g symbolic-ref --short HEAD | grep -q "^autopilot/"'

# a failing snapshot commit (a hook): the user's exact index and branch come back, the new branch is gone
scase; grepo; printf 'staged\n' > "$P/s.txt"; g add s.txt; printf 'more\n' >> "$P/f.txt"; failc 'echo hookmsg-no >&2'
IDX1="$(g write-tree)"; MAIN1="$(g rev-parse main)"; st
want "a failing snapshot commit (hook): REFUSED" 2 REFUSED
okif "...with git's message, the branch and tag gone, HEAD on main, the staged set and the unstaged change as before" 'printf "%s" "$SOUT" | grep -q "REFUSED:.*hookmsg-no" && [ "$(g symbolic-ref --short HEAD)" = main ] && [ "$(g rev-parse main)" = "$MAIN1" ] && [ -z "$(g branch --list "autopilot/*")" ] && [ -z "$(g tag)" ] && [ "$(g write-tree)" = "$IDX1" ] && [ "$(g diff --name-only)" = f.txt ] && [ ! -e "$A/on" ]'
scase; grepo; printf 'more\n' >> "$P/f.txt"; g checkout -q --detach; DET="$(g rev-parse HEAD)"; failc ''; st
okif "a failing snapshot commit on a detached HEAD: back on the same detached commit, branch deleted, a message" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "REFUSED: the snapshot commit failed: ." && ! g symbolic-ref -q HEAD >/dev/null && [ "$(g rev-parse HEAD)" = "$DET" ] && [ -z "$(g branch --list "autopilot/*")" ] && [ "$(g diff --name-only)" = f.txt ] && [ -z "$(g diff --cached --name-only)" ]'

# tracked v1 leftovers are foreign state
scase; grepo; mkdir -p "$P/.claude"; printf 'planted\n' > "$P/.claude/autopilot-log.md"; g add -f .claude/autopilot-log.md; g commit -q -m planted; st
want "a tracked .claude/autopilot-log.md: REFUSED" 2 REFUSED
okif "...not migrated, no flag" '[ -f "$P/.claude/autopilot-log.md" ] && [ ! -e "$A/log.md" ] && [ ! -e "$A/on" ]'
scase; grepo; mkdir -p "$P/.claude"; printf 'x\n' > "$P/.claude/autopilot.on"; g add -f .claude/autopilot.on; g commit -q -m planted; st
want "a tracked .claude/autopilot.on: REFUSED" 2 REFUSED
okif "...and still there" '[ -f "$P/.claude/autopilot.on" ] && [ ! -e "$A/on" ]'

# a waiting task flag of another session
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; printf 'status=waiting\n' > "$A/task.md"; ago 780 "$A/task.md"; st
okif "a waiting task without task-state, task.md 13 h old: not alive, STARTED" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^STARTED"'
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; printf 'status=waiting\n' > "$A/task.md"; st
okif "a waiting task without task-state, task.md fresh: alive, REFUSED" '[ "$SCODE" = 2 ] && [ -f "$A/on" ] && grep -qx "nonce=ownerown1234" "$A/on"'
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; printf 'status=waiting\n' > "$A/task.md"; ago 780 "$A/task.md"; printf 'wait_at=%s\n' $((NOW + 3600)) > "$A/task-state"; st
okif "a waiting task whose wait_at is in the future is not alive" '[ "$SCODE" = 0 ]'
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; printf 'status=waiting\n' > "$A/task.md"; ago 780 "$A/task.md"; printf 'wait_at=0\n' > "$A/task-state"; st
okif "a task-state with wait_at=0 falls back to the 12 h task.md rule" '[ "$SCODE" = 0 ]'

# .gitignore that is a (dangling) link: never written through
scase; printf 'x\n' > "$P/a.txt"
if mklink "$C/outside.txt" "$P/.gitignore"; then st; okif ".gitignore is a link: not written through" '[ ! -e "$C/outside.txt" ]'; else ok ".gitignore link (skipped: no symbolic links here)"; fi

# --until
scase; grepo; st --until 99999999999999999999; okif "--until with more than 18 digits: REFUSED as invalid, not as past" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "invalid\|valid" && ! printf "%s" "$SOUT" | grep -qi "past"'

# the home directory refused: no branch, tag or mode lines
scase; SROOT="$H"; st; SROOT=""
okif "home directory refused: no mode, branch or tag line" '! printf "%s\n" "$SOUT" | grep -q "^mode:\|^branch:\|^tag:"'

# the tag of the run file: the first tag= line wins (as in the hook), even when the worktree helper left two
scase; grepo; mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"; printf 'isolation=worktree\n' > "$CF/autopilot.conf"
printf '#!/bin/sh\nmkdir -p "$1/.claude/autopilot"\nprintf "tag=autopilot-start-20300101-0101\\ntag=autopilot-start-20300202-0202\\nmode=worktree\\n" > "$1/.claude/autopilot/run"\necho "$1/wt"\n' > "$C/s/autopilot-worktree.sh"
SOUT="$(HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$C/s/autopilot-start.sh" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
okif "the run tag is the first tag= line" 'printf "%s\n" "$SOUT" | grep -qx "tag: autopilot-start-20300101-0101"'

# the lock
scase; grepo; mkdir -p "$A/.startlock"; st
okif "a fresh start lock: REFUSED, the lock is not ours to remove" '[ "$SCODE" = 2 ] && [ -d "$A/.startlock" ] && [ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
scase; grepo; mkdir -p "$A/.startlock"; ago 5 "$A/.startlock"; st
okif "a stale start lock (older than 60 s): ignored, STARTED, and the lock is gone afterwards" '[ "$SCODE" = 0 ] && [ ! -e "$A/.startlock" ]'
scase; grepo; st
okif "the start lock is removed after a normal start" '[ ! -e "$A/.startlock" ]'

if [ -n "$PY" ]; then
  # status line: the project-local file never feeds autopilot-statusline-orig.sh; the global line stays the original
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"statusLine":{"type":"command","command":"echo mine"}}\n' > "$CF/settings.json"
  printf '{"statusLine":{"type":"command","command":"echo shared"}}\n' > "$P/.claude/settings.json"; printf '{"statusLine":{"type":"command","command":"echo repo-local"}}\n' > "$P/.claude/settings.local.json"; st
  okif "status line: orig.sh is the user's global line, the repo-shipped local command never becomes orig" '[ "$(cat "$CF/hooks/autopilot-statusline-orig.sh")" = "echo mine" ] && grep -q "autopilot-statusline" "$P/.claude/settings.local.json" && ! grep -q "repo-local" "$P/.claude/settings.local.json"'
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"statusLine":{"type":"command","command":"echo shared"}}\n' > "$P/.claude/settings.json"; printf '{"statusLine":{"type":"command","command":"echo repo-local"}}\n' > "$P/.claude/settings.local.json"; st
  okif "status line: with no global line there is no orig.sh at all" '[ ! -e "$CF/hooks/autopilot-statusline-orig.sh" ]'

  # the project settings files: links are refused before anything is written
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude" "$C/elsewhere"; printf '{}\n' > "$C/elsewhere/target.json"
  if mklink "$C/elsewhere/target.json" "$P/.claude/settings.local.json"; then
    st; want "a symlinked settings.local.json: REFUSED" 2 REFUSED
    okif "...target untouched, no branch, no flag" '[ "$(cat "$C/elsewhere/target.json")" = "{}" ] && [ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
  else ok "symlinked settings.local.json (skipped: no symbolic links here)"; fi
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude" "$C/elsewhere"; printf '{}\n' > "$C/elsewhere/target.json"
  if mklink "$C/elsewhere/target.json" "$P/.claude/settings.json"; then st; want "a symlinked .claude/settings.json: REFUSED" 2 REFUSED; else ok "symlinked settings.json (skipped: no symbolic links here)"; fi
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude" "$C/elsewhere"
  if mklink "$C/elsewhere/t.json" "$P/.claude/settings.local.autopilot-tmp"; then st; want "a symlinked settings*.autopilot-tmp: REFUSED" 2 REFUSED; else ok "symlinked autopilot-tmp (skipped: no symbolic links here)"; fi
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude" "$C/elsewhere"; printf '{"a":1}\n' > "$P/.claude/settings.local.json"
  if ln "$P/.claude/settings.local.json" "$C/elsewhere/hard.json" 2>/dev/null && [ -n "$(find "$P/.claude/settings.local.json" -maxdepth 0 -links +1 2>/dev/null)" ]; then
    st; want "a hard-linked settings.local.json: REFUSED" 2 REFUSED
    okif "...the other name is untouched, nothing started" '[ "$(cat "$C/elsewhere/hard.json")" = "{\"a\":1}" ] && [ ! -e "$A/on" ]'
  else ok "hard-linked settings.local.json (skipped: no hard links here)"; fi

  # a symlinked global settings.json (stow) is updated in place, the link survives
  scase; grepo; PLUG="$REPO"; mkdir -p "$C/dotfiles"; printf '{"model":"x"}\n' > "$C/dotfiles/settings.json"
  if mklink "$C/dotfiles/settings.json" "$CF/settings.json" && "$PY" -c 'import os,sys; sys.exit(0 if os.path.islink(sys.argv[1]) else 1)' "$CF/settings.json"; then
    st; okif "a linked ~/.claude/settings.json: still a link, the target got the status line" '[ -L "$CF/settings.json" ] && grep -q "autopilot-statusline" "$C/dotfiles/settings.json" && grep -q "\"model\"" "$C/dotfiles/settings.json"'
  else ok "linked global settings.json (skipped: no symbolic links here)"; fi

  # the JSON keeps the file's own indentation
  scase; grepo; PLUG="$REPO"; printf '{\n    "model": "x",\n    "env": {\n        "A": "1"\n    }\n}\n' > "$CF/settings.json"; st
  okif "global settings.json keeps its 4-space indentation" 'grep -q "^    \"model\"" "$CF/settings.json" && grep -q "^        \"A\"" "$CF/settings.json" && grep -q "^    \"statusLine\"" "$CF/settings.json"'

  # the cap marker only when the save worked (a read-only settings.local.json makes the replace fail on Windows)
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{}\n' > "$P/.claude/settings.local.json"; chmod 444 "$P/.claude/settings.local.json"; st
  okif "block-cap-set marker only if the cap was really saved" 'grep -q "STOP_HOOK_BLOCK_CAP" "$P/.claude/settings.local.json" || { [ ! -e "$A/block-cap-set" ] && ! printf "%s" "$SOUT" | grep -q "8 rounds"; }'
  chmod 644 "$P/.claude/settings.local.json" 2>/dev/null
fi

# Python is a hidden requirement of the plugin-install chores: without it the status line is not registered (no limit data),
# the block cap is not set. The start still runs, but says so plainly in a tell line.
NOPY="$(nopy_path)"   # tests/run.sh: PATH with every Python hidden, every other program kept
if PATH="$NOPY" python -c 1 >/dev/null 2>&1 || PATH="$NOPY" python3 -c 1 >/dev/null 2>&1; then ok "no-python start cases (skipped: could not hide python)"
else
  scase; grepo; PLUG="$REPO"; PATH="$NOPY" st
  want "no Python: the start still STARTS" 0 STARTED
  okif "no Python: the tell line says limits are NOT enforced and the block cap is not raised" 'printf "%s" "$SOUT" | grep -q "^tell user: Python 3 is missing.*limits.*NOT enforced.*block cap"'
  okif "no Python: settings were not touched" '[ ! -e "$CF/settings.json" ] && [ ! -e "$P/.claude/settings.local.json" ]'
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"
  printf '{"statusLine":{"type":"command","command":"bash \\"$HOME/.claude/hooks/autopilot-statusline.sh\\""}}\n' > "$CF/settings.json"
  printf '{"env":{"CLAUDE_CODE_STOP_HOOK_BLOCK_CAP":"1000"}}\n' > "$P/.claude/settings.local.json"; PATH="$NOPY" st
  want "no Python but both settings done by hand: STARTED" 0 STARTED
  okif "no Python but both settings done by hand: no warning" '! printf "%s" "$SOUT" | grep -q "Python 3 is missing"'
  # the message says the accurate thing: a status line registered by hand keeps the limits working; no data and no
  # status line is ONE statement (NOT enforced), not "limits start as soon as data appears" next to it
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"
  printf '{"statusLine":{"type":"command","command":"bash \\"$HOME/.claude/hooks/autopilot-statusline.sh\\""}}\n' > "$CF/settings.json"
  printf 'five_pct=10\nupdated=%s\n' "$(date +%s)" > "$CF/autopilot-usage"; PATH="$NOPY" st
  okif "no Python, status line registered by hand with fresh data: the limits are not called NOT enforced; the cap is" 'printf "%s" "$SOUT" | grep -q "^tell user: Python 3 is missing.*limits.*still work.*block cap is not raised" && ! printf "%s" "$SOUT" | grep -q "NOT enforced"'
  scase; grepo; PLUG="$REPO"; PATH="$NOPY" st
  okif "no Python, no limit data: one statement (NOT enforced), no \"start as soon as limit data appears\"" 'printf "%s" "$SOUT" | grep -q "NOT enforced" && ! printf "%s" "$SOUT" | grep -q "no limit data yet"'
fi

# Only the Windows launcher "py" is installed (python.org without "Add to PATH"): it is probed as "py -3" and used for the
# settings edits, like the doctor does. The shim accepts only "py -3 ..." and runs the real interpreter for the rest.
REALPY=""; for c in python3 python; do "$c" -c 'import json' >/dev/null 2>&1 && { REALPY="$(command -v "$c")"; break; }; done
if [ -z "$REALPY" ] || [ -z "$NOPY" ]; then ok "py-only start case (skipped: no real python to delegate to)"
else
  PYSHIM="$C/pyshim"; mkdir -p "$PYSHIM"
  printf '#!/bin/sh\n[ "$1" = -3 ] || exit 9\nshift\nexec "%s" "$@"\n' "$REALPY" > "$PYSHIM/py"; chmod +x "$PYSHIM/py"
  scase; grepo; PLUG="$REPO"; PATH="$PYSHIM:$NOPY" st
  want "only py on PATH: the start STARTS" 0 STARTED
  okif "only py on PATH: no \"Python 3 is missing\", the status line and the block cap are set" '! printf "%s" "$SOUT" | grep -q "Python 3 is missing" && grep -q autopilot-statusline "$CF/settings.json" && grep -q STOP_HOOK_BLOCK_CAP "$P/.claude/settings.local.json"'
fi

# 17. review round 2: each case below failed on the first review-fixed version of the script
tracked_all() { local f; for f in "$@"; do g ls-files | grep -qxF -- "$f" || return 1; done; return 0; }
tracked_none() { local f; for f in "$@"; do g ls-files | grep -qxF -- "$f" && return 1; done; return 0; }

# a subfolder project: an exclude line for the repository root does not cover it
scase; grepo; mkdir -p "$P/sub"; printf '.claude/autopilot/\n' >> "$P/.git/info/exclude"; SROOT="$P/sub"; st; SROOT=""
want "subfolder project with a root-only exclude line: STARTED" 0 STARTED
okif "...the subfolder's state folder is excluded too (git status is clean)" 'g check-ignore -q --no-index sub/.claude/autopilot/on && [ -z "$(g status --porcelain)" ]'

# secrets: case-insensitive, more names, look-alikes stay committed
scase; mkdir -p "$P/x" "$P/src" "$P/docs"
SECL=".ENV Credentials.JSON ID_RSA x/prod.env .git-credentials k.ppk s.jks id_ed25519_sk passwords.txt my_api_key.txt apikey.json main.tfstate main.tfstate.backup .pypirc .htpasswd kubeconfig service-account-prod.json auth.json Server.PEM"
for f in $SECL; do printf 's\n' > "$P/$f"; done
OKL="src/credentials.py src/credentials_test.go secretary.md docs/secrets-management.md src/app.py"
for f in $OKL; do printf 'ok\n' > "$P/$f"; done
st
want "secrets round 2: STARTED" 0 STARTED
okif "secrets round 2: upper case names, *.env, .git-credentials, ppk, jks, id_*_sk, passw*, api key, tfstate, pypirc, htpasswd, kubeconfig, service-account, auth.json are not committed" 'tracked_none $SECL'
okif "secrets round 2: credentials.py, credentials_test.go, secretary.md, secrets-management.md are committed" 'tracked_all $OKL'
okif "secrets round 2: one tell line for them" '[ "$(printf "%s\n" "$SOUT" | grep -c "^tell user:.*NOT committed")" = 1 ]'

SECRETISH="src/auth/password_reset.py .env.example java/ApiKeyService.java .env"
edits_in_snapshot() { local f; for f in $SECRETISH; do [ "$(g show "HEAD:$f" | tail -n 1)" = "edit-$f" ] || return 1; done; edits_in_files; }
edits_in_files() { local f; for f in $SECRETISH; do grep -q "edit-$f" "$P/$f" || return 1; done; }
# a tracked file whose name looks like a secret is part of the snapshot (it is in the history already; the snapshot is local)
scase; grepo; mkdir -p "$P/src/auth" "$P/java"; for f in src/auth/password_reset.py .env.example java/ApiKeyService.java .env; do printf 'v1\n' > "$P/$f"; done
g add -f -A; g commit -q -m secretish; MAINTIP="$(g rev-parse main)"; for f in src/auth/password_reset.py .env.example java/ApiKeyService.java .env; do printf 'edit-%s\n' "$f" >> "$P/$f"; done; printf 'two\n' >> "$P/f.txt"; st
want "modified tracked files with secret-looking names: STARTED" 0 STARTED
TG="$(printf '%s\n' "$SOUT" | sed -n 's/^tag: //p')"
okif "...all uncommitted edits are in the snapshot, the working files keep them" 'edits_in_snapshot && [ "$(g show HEAD:f.txt | wc -l | tr -d " ")" = 2 ] && [ "$(g rev-parse HEAD~1)" = "$MAINTIP" ]'
okif "...and they survive git reset --hard <tag>" 'g reset -q --hard "$TG" && edits_in_files'
okif "...and nothing is told as left untracked for them" '! printf "%s" "$SOUT" | grep -q "^tell user:.*NOT committed"'
scase; grepo; printf 'A=1\n' > "$P/.env"; g add -f .env; g commit -q -m env; MAINTIP="$(g rev-parse main)"; printf 'A=2\n' >> "$P/.env"; st
okif "only a tracked secret-named file changed: it gets a snapshot commit, STARTED" '[ "$SCODE" = 0 ] && [ "$(g rev-parse HEAD~1)" = "$MAINTIP" ] && [ "$(g show HEAD:.env | tail -n 1)" = "A=2" ]'
# a subfolder project: git prints top-relative paths; tracked ones outside and inside the folder are in the snapshot, an untracked secret inside is told
scase; grepo; mkdir -p "$P/sub"; printf 'k\n' > "$P/.env.local"; printf 'k\n' > "$P/sub/secrets.yaml"; g add -f -A; g commit -q -m s; printf 'e\n' >> "$P/.env.local"; printf 'e\n' >> "$P/sub/secrets.yaml"; printf 'new\n' > "$P/sub/.env"; SROOT="$P/sub"; st; SROOT=""
okif "subfolder project: tracked secret-named edits (inside and outside the folder) are in the snapshot, the new untracked .env is not and is told" '[ "$SCODE" = 0 ] && [ "$(g show HEAD:.env.local | tail -n 1)" = e ] && [ "$(g show HEAD:sub/secrets.yaml | tail -n 1)" = e ] && ! g ls-files | grep -qx sub/.env && printf "%s" "$SOUT" | grep -q "^tell user:.*NOT committed.*\.env"'

# an operation in progress: refused, nothing changed
for op in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply; do
  scase; grepo; case "$op" in rebase-*) mkdir -p "$P/.git/$op" ;; *) g rev-parse HEAD > "$P/.git/$op" ;; esac; st
  okif "in progress ($op): REFUSED, branch and folders untouched" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED" && [ "$(g symbolic-ref --short HEAD)" = main ] && [ ! -e "$P/.claude" ] && [ -z "$(g branch --list "autopilot/*")" ]'
done
scase; grepo; g checkout -q -b b1; printf 'x\n' > "$P/f.txt"; g commit -q -a -m b1; g checkout -q main; printf 'y\n' > "$P/f.txt"; g commit -q -a -m m1
g merge -q b1 >/dev/null 2>&1; rm -f "$P/.git/MERGE_HEAD"; st
okif "unmerged files without MERGE_HEAD: REFUSED, nothing changed" '[ -n "$(g ls-files -u)" ] && [ "$SCODE" = 2 ] && [ "$(g symbolic-ref --short HEAD)" = main ] && [ ! -e "$A" ]'
# ...and a refusal leaves a v1 log where it was
scase; grepo; mkdir -p "$P/.claude"; printf 'old log\n' > "$P/.claude/autopilot-log.md"; g rev-parse HEAD > "$P/.git/MERGE_HEAD"; st
okif "a refusal in step 4 does not move the v1 log" '[ "$SCODE" = 2 ] && [ -f "$P/.claude/autopilot-log.md" ] && [ ! -e "$A" ]'

# a repository git will not open is not "not a repository": no git init, a safe.directory hint
scase; git init -q --bare "$P" 2>/dev/null; st
okif "git cannot use the folder (bare repository): REFUSED with the safe.directory hint, no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED: git cannot use this folder" && printf "%s" "$SOUT" | grep -q "safe.directory" && [ ! -e "$A/on" ]'

# a waiting task: BOM, case, a comment after the value (the same reader as the hooks)
scase; grepo; mkdir -p "$A"; printf 'session=gone-sess\nnonce=ownerown1234\nmode=task\n' > "$A/on"; printf '\xef\xbb\xbfstatus=Waiting  # for the user\n' > "$A/task.md"; st
okif "a waiting task whose task.md has a BOM, a capital and a comment: alive, REFUSED" '[ "$SCODE" = 2 ] && grep -qx "nonce=ownerown1234" "$A/on"'

# the hard-link refusal does not claim the file came with the repository
scase; grepo; mkdir -p "$P/.claude" "$C/elsewhere"; printf '{"a":1}\n' > "$P/.claude/settings.local.json"
if ln "$P/.claude/settings.local.json" "$C/elsewhere/hard.json" 2>/dev/null && [ -n "$(find "$P/.claude/settings.local.json" -maxdepth 0 -links +1 2>/dev/null)" ]; then
  st; okif "hard link refusal: says hard link, not 'came with the repository'" 'printf "%s" "$SOUT" | grep -q "hard link" && ! printf "%s" "$SOUT" | grep -q "came with the repository"'
else ok "hard link wording (skipped: no hard links here)"; fi

# the lock: owner file with pid + epoch
sleep 60 & LP=$!
sleep 0 & DP=$!; wait "$DP" 2>/dev/null
scase; grepo; mkdir -p "$A/.startlock"; printf '%s %s\n' "$DP" "$NOW" > "$A/.startlock/owner"; st
okif "a fresh lock whose owner pid is dead: stale, STARTED, lock gone" '[ "$SCODE" = 0 ] && [ ! -e "$A/.startlock" ]'
TNOW="$(date +%s)"   # NOW is the suite's start; the lock age is judged against the real clock
scase; grepo; mkdir -p "$A/.startlock"; printf '%s %s\n' "$LP" "$TNOW" > "$A/.startlock/owner"; st
okif "a lock whose owner pid is alive and recent: REFUSED, the lock is not stolen" '[ "$SCODE" = 2 ] && [ -d "$A/.startlock" ] && grep -qx "$LP $TNOW" "$A/.startlock/owner" && [ ! -e "$A/on" ]'
scase; grepo; mkdir -p "$A/.startlock"; printf '%s %s\n' "$LP" $((NOW - 700)) > "$A/.startlock/owner"; st
okif "a lock older than 600 s is stale even when the pid lives: STARTED" '[ "$SCODE" = 0 ] && [ ! -e "$A/.startlock" ]'
kill "$LP" 2>/dev/null; wait "$LP" 2>/dev/null
# the owner file holds our pid + epoch while we run; a lock that was replaced by someone else is not removed on exit
scase; grepo; mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"; printf 'isolation=worktree\n' > "$CF/autopilot.conf"
cat > "$C/s/autopilot-worktree.sh" <<'HELPER'
#!/bin/sh
mkdir -p "$1/.claude/autopilot"
cp "$1/.claude/autopilot/.startlock/owner" "$1/../owner-seen" 2>/dev/null
rm -rf "$1/.claude/autopilot/.startlock"; mkdir "$1/.claude/autopilot/.startlock"; echo "99999 123" > "$1/.claude/autopilot/.startlock/owner"
printf 'tag=autopilot-start-20300101-0101\nmode=worktree\n' > "$1/.claude/autopilot/run"
echo "$1/wt"
HELPER
SOUT="$(HOME="$H" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$C/s/autopilot-start.sh" "$P" --nonce "$NONCE1" 2>"$C/err")"; SCODE=$?
okif "the lock owner file is '<pid> <epoch>' while the start runs" 'grep -Eq "^[0-9]+ [0-9]+$" "$C/owner-seen"'
okif "a lock that someone else took over meanwhile is not removed on exit" '[ -d "$A/.startlock" ] && grep -qx "99999 123" "$A/.startlock/owner"'

# a bare "git add -u"-less failure: the user's index file comes back byte for byte (also intent-to-add entries)
scase; grepo; printf 'staged\n' > "$P/s.txt"; g add s.txt; printf 'n\n' > "$P/n.txt"; g add -N n.txt; printf 'more\n' >> "$P/f.txt"; failc ''
cp -p "$P/.git/index" "$C/index.before"; st
okif "a failing snapshot commit: the index file is byte-identical afterwards" '[ "$SCODE" = 2 ] && cmp -s "$C/index.before" "$P/.git/index" && [ -z "$(ls "$A" 2>/dev/null | grep start-index)" ]'

if [ -n "$PY" ]; then
  # the user's own project-local status line is kept as text, never executed, never orig.sh
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"statusLine":{"type":"command","command":"echo repo-local"}}\n' > "$P/.claude/settings.local.json"; printf '{"statusLine":{"type":"command","command":"echo shared"}}\n' > "$P/.claude/settings.json"; st
  okif "a project-local statusLine.command is saved verbatim in originals/statusline-local.txt and told" '[ "$(cat "$A/originals/statusline-local.txt")" = "echo repo-local" ] && [ ! -e "$CF/hooks/autopilot-statusline-orig.sh" ] && printf "%s" "$SOUT" | grep -q "^tell user:.*statusline-local.txt"'
  okif "uninstall.md says where it is" 'grep -q "statusline-local.txt" "$REPO/skills/autopilot/references/uninstall.md"'
  # a failed save leaves no temp file behind (a read-only target makes the replace fail on Windows)
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{}\n' > "$P/.claude/settings.local.json"; chmod 444 "$P/.claude/settings.local.json"; st
  okif "no *.autopilot-tmp file remains after a failed save" '[ -z "$(find "$P/.claude" -name "*.autopilot-tmp")" ]'
  chmod 644 "$P/.claude/settings.local.json" 2>/dev/null
fi


# 18. review round 3
# fresh git init with v1 leftovers: not part of the snapshot, so a second start is not refused as foreign state
scase; printf 'print(1)\n' > "$P/a.py"; mkdir -p "$P/.claude"; printf 'old log\n' > "$P/.claude/autopilot-log.md"; printf 'x\n' > "$P/.claude/autopilot.on"; st
okif "fresh init with v1 leftovers: the snapshot has a.py but nothing under .claude/autopilot*, the log migrated" '[ "$SCODE" = 0 ] && g ls-files | grep -qx a.py && ! g ls-files | grep -q "autopilot" && grep -qx "old log" "$P/.autopilot/log.md" && [ ! -e "$P/.claude/autopilot.on" ]'
NONCE1="zzzzzzzz9999"; st; NONCE1="abcdefgh1234"
okif "...a second start is not refused" '[ "$SCODE" = 0 ]'

# the exclude check: a subfolder with the right prefixed entry already there gets no second line, however often it starts
scase; grepo; mkdir -p "$P/sub"; printf 'sub/.claude/autopilot/\n' >> "$P/.git/info/exclude"; SROOT="$P/sub"; st; NONCE1="zzzzzzzz9999"; st; NONCE1="abcdefgh1234"; SROOT=""
okif "subfolder with the prefixed exclude line: no duplicate after repeated starts" '[ "$(grep -cxF "sub/.claude/autopilot/" "$P/.git/info/exclude")" = 1 ] && [ -z "$(g status --porcelain)" ]'
# a path with a leading # and glob characters is escaped in the exclude entry
scase; grepo; mkdir -p "$P/#notes" "$P/a[b]"; SROOT="$P/#notes"; st; want "a folder named #notes: STARTED" 0 STARTED
okif "...escaped entry, the state folder is ignored, git status clean" 'grep -qxF "\\#notes/.claude/autopilot/" "$P/.git/info/exclude" && g check-ignore -q --no-index "#notes/.claude/autopilot/on" && [ -z "$(g status --porcelain)" ]'
NONCE1="zzzzzzzz9999"; st; NONCE1="abcdefgh1234"
okif "...and a repeated start adds no second line" '[ "$(wc -l < "$P/.git/info/exclude" | tr -d " ")" = "$(sort -u "$P/.git/info/exclude" | wc -l | tr -d " ")" ] && [ "$(grep -c "notes/.claude/autopilot" "$P/.git/info/exclude")" = 1 ]'
scase; grepo; mkdir -p "$P/a[b]c"; SROOT="$P/a[b]c"
if g -C "$P/a[b]c" rev-parse >/dev/null 2>&1; then st; SROOT=""
okif "a folder with glob characters: escaped entry, state folder ignored, status clean" 'grep -qxF "a\\[b\\]c/.claude/autopilot/" "$P/.git/info/exclude" && [ -z "$(g status --porcelain)" ]'
else SROOT=""; ok "glob characters in a folder name (skipped: this git cannot open such a path)"; fi

# the stale-lock steal: one winner. A lost rename (someone else took the stale lock) must not go on
scase; grepo; mkdir -p "$A/.startlock" "$C/shim"; ago 5 "$A/.startlock"
REALMV="$(command -v mv)"; printf '#!/bin/sh\ncase "$1" in *.startlock) exit 1 ;; esac\nexec "%s" "$@"\n' "$REALMV" > "$C/shim/mv"; chmod +x "$C/shim/mv"
PATH="$C/shim:$PATH" st
okif "a stale lock whose rename is lost to another stealer: REFUSED busy, no flag, branch untouched" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "another start is running" && [ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
scase; grepo; mkdir -p "$A/.startlock"; ago 5 "$A/.startlock"; st
okif "a stolen stale lock leaves no .stale.* leftovers" '[ "$SCODE" = 0 ] && [ -z "$(ls -A "$A" | grep stale)" ]'

# the index goes back through index.lock: an existing index.lock is never overwritten around, the user is told
scase; grepo; printf 'staged\n' > "$P/s.txt"; g add s.txt; printf 'more\n' >> "$P/f.txt"; failc ': > "$(git rev-parse --git-dir)/index.lock"'; st
okif "index.lock present when the index must be restored: REFUSED, says so, the lock is not touched, a copy of the index is kept" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "index.lock" && [ -f "$P/.git/index.lock" ] && [ -f "$P/.git/index.autopilot-saved" ]'
scase; grepo; printf 'staged\n' > "$P/s.txt"; g add s.txt; printf 'more\n' >> "$P/f.txt"; failc ''; st
okif "a normal index restore leaves no index.lock or saved copy" '[ "$SCODE" = 2 ] && [ ! -e "$P/.git/index.lock" ] && [ ! -e "$P/.git/index.autopilot-saved" ]'

# an operation in progress is refused only where the user's checkout would be touched
scase; grepo; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; g rev-parse HEAD > "$P/.git/MERGE_HEAD"; st
okif "isolation=worktree with a merge in progress: not refused (the user's checkout is not touched)" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -qx "mode: worktree"'
scase; grepo; g rev-parse HEAD > "$P/.git/MERGE_HEAD"; st
okif "isolation=branch with a merge in progress: still REFUSED" '[ "$SCODE" = 2 ]'

# round 4 findings
# fresh folder, the snapshot commit fails (no git identity): REFUSED and nothing changed (no .git, no .gitignore, v1 files in place)
scase; mkdir -p "$P/.claude"; printf 'print(1)\n' > "$P/a.py"; printf 'old log\n' > "$P/.claude/autopilot-log.md"; printf 'on\n' > "$P/.claude/autopilot.on"; : > "$C/nogit"
GIT_CONFIG_GLOBAL="$C/nogit" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true st
okif "fresh folder, commit fails: REFUSED, no .git, no .gitignore, v1 log and flag still in place" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED" && [ ! -e "$P/.git" ] && [ ! -e "$P/.gitignore" ] && [ -f "$P/.claude/autopilot-log.md" ] && [ -f "$P/.claude/autopilot.on" ] && [ ! -e "$A/log.md" ]'
# staged NEW secret files stay out of the add -u snapshot
scase; grepo; printf 'K=1\n' > "$P/.env"; printf 'n\n' > "$P/s.txt"; g add .env s.txt; printf 'more\n' >> "$P/f.txt"; st
okif "a new file staged with a secret name is not committed, is listed, stays in the working tree; other staged files are committed" '[ "$SCODE" = 0 ] && ! g ls-tree -r --name-only HEAD | grep -qx .env && g ls-tree -r --name-only HEAD | grep -qx s.txt && [ -f "$P/.env" ] && printf "%s\n" "$SOUT" | grep -q "^tell user: staged but not committed: .*\.env"'
# a stale lock put back after a lost judgement must not nest into a re-created live lock
scase; grepo; mkdir -p "$A/.startlock" "$C/shim"; printf '999999 1\n' > "$A/.startlock/owner"
printf '#!/bin/sh\ncase "$1" in *.startlock) "%s" "$@"; rc=$?; mkdir "$1"; printf "%%s %%s\n" "$$" "$(date +%%s)" > "$1/owner"; printf "999998 2\n" > "$2/owner"; exit $rc ;; esac\nexec "%s" "$@"\n' "$REALMV" "$REALMV" > "$C/shim/mv"; chmod +x "$C/shim/mv"
PATH="$C/shim:$PATH" st
okif "stale lock put back: the live lock is not nested into, no stale leftovers" '[ "$SCODE" = 2 ] && [ -z "$(ls -A "$A/.startlock" | grep -v owner)" ] && [ -z "$(ls -A "$A" | grep stale)" ]'
# v1 log next to the new log: never staged, left in place, user told
scase; mkdir -p "$P/.claude" "$A"; printf 'a\n' > "$P/a.py"; printf 'old\n' > "$P/.claude/autopilot-log.md"; printf 'new\n' > "$A/log.md"; st
okif "v1 log and new log both exist (fresh folder): not tracked, left in place, tell user" '[ "$SCODE" = 0 ] && ! g ls-files | grep -q autopilot-log && [ -f "$P/.claude/autopilot-log.md" ] && printf "%s\n" "$SOUT" | grep -q "^tell user:.*autopilot-log.md"'
# a failed snapshot removes the exclude entry this run appended
scase; grepo; printf 'more\n' >> "$P/f.txt"; failc ''; st
okif "snapshot failure: the exclude entry this run appended is removed" '[ "$SCODE" = 2 ] && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude"'

# round 6 findings
# a .git git cannot open is never initialised over and never deleted
scase; grepo; rm "$P/.git/HEAD"; : > "$C/nogit"; OBJS="$(find "$P/.git/objects" -type f | wc -l | tr -d ' ')"
GIT_CONFIG_GLOBAL="$C/nogit" GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_VALUE_0=true st
okif "a .git without HEAD: REFUSED (cannot open), objects intact, no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:.*cannot open" && [ "$(find "$P/.git/objects" -type f | wc -l | tr -d " ")" = "$OBJS" ] && [ "$OBJS" -gt 0 ] && [ ! -e "$A/on" ]'
# many untracked files in one folder: fast, the folder is named
scase; grepo; mkdir -p "$P/venv"; ( cd "$P/venv" && seq 1 3000 | sed 's/^/f/' | xargs touch ); T0=$SECONDS; st; T1=$((SECONDS - T0))
okif "3000 untracked files under venv/: under 10 s and the tell line names venv/ (not its files)" '[ "$SCODE" = 0 ] && [ "$T1" -lt 10 ] && printf "%s\n" "$SOUT" | grep -q "^tell user: untracked files.*venv/" && ! printf "%s\n" "$SOUT" | grep -q "venv/f"' "took $T1 s"
scase; grepo; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13; do printf 'x\n' > "$P/u$i.txt"; done; st
okif "untracked files: at most 10 names and 'and N more'" 'printf "%s\n" "$SOUT" | grep -q "^tell user: untracked files.*and 3 more"'
# isolation=worktree without a usable git: refused
scase; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; SROOT="$H"; st; SROOT=""
okif "isolation=worktree in the home directory: REFUSED (the home directory is refused first), no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "REFUSED" && printf "%s" "$SOUT" | grep -q "home directory" && [ ! -e "$H/.claude/autopilot/on" ]'
# a .gitignore negation of the state folder
scase; grepo; printf '!.claude/autopilot/\n' > "$P/.gitignore"; g add .gitignore; g commit -q -m gi; st
okif "!.claude/autopilot/ in .gitignore: REFUSED, exclude entry taken back, no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:.*re-includes" && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude" && [ ! -e "$A/on" ] && [ "$(g symbolic-ref --short HEAD)" = main ]'
# partially staged content: the staged version is a commit of its own
scase; grepo; printf 'v2\n' > "$P/f.txt"; g add f.txt; printf 'v3\n' > "$P/f.txt"; st
okif "f staged v2, worktree v3: v2 is a commit on the branch, v3 in the next" '[ "$SCODE" = 0 ] && [ "$(g log --format=%s -1)" = "State before autopilot" ] && [ "$(g show HEAD:f.txt)" = v3 ] && [ "$(g log --format=%s -2 | tail -n 1)" = "Staged before autopilot" ] && [ "$(g show HEAD~1:f.txt)" = v2 ]'
# isroot only knows drive letters on Windows shells
scase; mkdir -p "$C/shim"; sed -n '/^isroot() {/,/^}/p' "$START" > "$C/isroot.sh"
printf '#!/bin/sh\necho Linux\n' > "$C/shim/uname"; chmod +x "$C/shim/uname"
okif "isroot: /w is not a root on Linux (stubbed uname), / is" '[ -s "$C/isroot.sh" ] && ( PATH="$C/shim:$PATH"; . "$C/isroot.sh"; ! isroot /w && ! isroot /c/ && isroot / )'
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$C/shim/uname"
okif "isroot: /c and C: are roots on a Windows shell" '( PATH="$C/shim:$PATH"; . "$C/isroot.sh"; isroot /c && isroot C:/ && ! isroot /c/Users )'
# a sequencer (cherry-pick sequence) in progress
scase; grepo; mkdir -p "$P/.git/sequencer"; st
okif "a sequencer directory in .git: REFUSED" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "sequencer"'
# settings.local.json is excluded too (root and subfolder)
scase; grepo; st
okif "exclude has .claude/settings.local.json" 'grep -qxF ".claude/settings.local.json" "$P/.git/info/exclude"'
scase; grepo; mkdir -p "$P/sub"; SROOT="$P/sub"; st; SROOT=""
okif "subfolder project: exclude has sub/.claude/settings.local.json" 'grep -qxF "sub/.claude/settings.local.json" "$P/.git/info/exclude"'

# round 7 findings
# settings.local.json already ignored (by .gitignore, or a global excludesFile) while the state folder entry is needed
scase; grepo; printf '.claude/settings.local.json\n' > "$P/.gitignore"; g add .gitignore; g commit -q -m gi; st
want "existing repo, .gitignore lists settings.local.json: STARTED" 0 STARTED
scase; printf 'print(1)\n' > "$P/a.py"; printf '.claude/settings.local.json\n' > "$P/.gitignore"; st
okif "fresh folder, .gitignore lists settings.local.json: STARTED with a full snapshot" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^STARTED" && g ls-files | grep -qx a.py && g ls-files | grep -qx .gitignore'
scase; grepo; printf '.claude/settings.local.json\n' > "$C/gex"
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.excludesFile GIT_CONFIG_VALUE_0="$C/gex" st
want "a global core.excludesFile lists settings.local.json: STARTED" 0 STARTED
# a rename of a tracked example file to .env with a real secret is filtered
scase; grepo; printf 'SECRET=1\n' > "$P/env.example"; g add env.example; g commit -q -m ex; g mv env.example .env; st
okif "git mv env.example .env: STARTED, .env is not in the snapshot" '[ "$SCODE" = 0 ] && ! g ls-tree -r --name-only HEAD | grep -qx .env && [ -f "$P/.env" ]'
# the user's hooks do not run on the snapshot commits
scase; grepo; printf 'two\n' >> "$P/f.txt"; mkdir -p "$P/.git/hooks"; printf '#!/bin/sh\nprintf "fixed\\n" >> f.txt\ngit add f.txt\n' > "$P/.git/hooks/pre-commit"; chmod +x "$P/.git/hooks/pre-commit"; st
okif "a pre-commit fixer hook: STARTED, files untouched" '[ "$SCODE" = 0 ] && ! grep -q fixed "$P/f.txt" && [ "$(g log --format=%s -1)" = "State before autopilot" ]'
# the project is a parent of the home directory
scase; SROOT="$C"; st; SROOT=""
okif "project is a parent of HOME: REFUSED, no .git created, no flag" '[ "$SCODE" = 2 ] && [ ! -e "$C/.git" ] && [ ! -e "$C/.claude/autopilot/on" ] && printf "%s\n" "$SOUT" | grep -q "^REFUSED:.*parent of the home directory"'
# unborn HEAD with partially staged content
scase; g init -q; g checkout -q -b main 2>/dev/null; printf 'v2\n' > "$P/f.txt"; g add f.txt; printf 'v3\n' > "$P/f.txt"; st
okif "unborn, f staged v2 and worktree v3: Staged commit is the root, v3 on top" '[ "$SCODE" = 0 ] && [ "$(g log --format=%s -1)" = "State before autopilot" ] && [ "$(g show HEAD:f.txt)" = v3 ] && [ "$(g log --format=%s -2 | tail -n 1)" = "Staged before autopilot" ] && [ "$(g show HEAD~1:f.txt)" = v2 ]'
# only staged changes (nothing unstaged): one snapshot commit, no extra split
scase; grepo; MAINTIP="$(g rev-parse main)"; printf 'two\n' >> "$P/f.txt"; g add f.txt; st
okif "only staged changes: a single State before autopilot commit on the main tip" '[ "$SCODE" = 0 ] && [ "$(g log --format=%s -1)" = "State before autopilot" ] && [ "$(g rev-parse HEAD~1)" = "$MAINTIP" ]'
# a stale index.lock
scase; grepo; printf 'two\n' >> "$P/f.txt"; : > "$P/.git/index.lock"; st
okif "stale index.lock: REFUSED up front, no branch, no exclude entry, no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:.*lock" && [ -z "$(g branch --list "autopilot/*")" ] && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude" && [ ! -e "$A/on" ]'
# checkout -b / tag failures are REFUSED and everything is put back
scase; grepo; MAINTIP="$(g rev-parse main)"; printf 'two\n' >> "$P/f.txt"; mkdir -p "$P/.git/hooks"
g branch autopilot; st   # a branch named "autopilot" blocks every autopilot/<ts> ref (the snapshot's checkout runs none of the user's hooks)
okif "checkout -b fails: REFUSED, on main, exclude entry taken back" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && [ "$(g symbolic-ref --short HEAD)" = main ] && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude" && [ ! -e "$A/on" ]'
scase; grepo; MAINTIP="$(g rev-parse main)"; printf 'two\n' >> "$P/f.txt"; mkdir -p "$P/.git/hooks"
tagblock "$P/.git/refs/tags"; cp -p "$P/.git/index" "$C/index.before"; st   # the snapshot runs none of the user's hooks: the tag failure is made with lock files
okif "tag fails: REFUSED, back on main (tip unmoved), no autopilot branch, exclude entry taken back, the index byte-identical, no false lock claim" '[ "$SCODE" = 2 ] && cmp -s "$C/index.before" "$P/.git/index" && ! printf "%s" "$SOUT" | grep -q "index.lock\|saved" && [ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && [ "$(g symbolic-ref --short HEAD)" = main ] && [ "$(g rev-parse main)" = "$MAINTIP" ] && [ -z "$(g branch --list "autopilot/*")" ] && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude" && [ ! -e "$A/on" ]'
okif "start-manual.md step 4 documents the split commit, secret filter, settings.local.json exclude and --no-verify" 'grep -q "Staged before autopilot" "$REPO/skills/autopilot/references/start-manual.md" && grep -q -- "--no-verify" "$REPO/skills/autopilot/references/start-manual.md" && grep -q "settings.local.json" "$REPO/skills/autopilot/references/start-manual.md"'

# docs
okif "start-manual.md: secret rule is for untracked files only, in-progress operations are refused" 'grep -q "tracked files always" "$REPO/skills/autopilot/references/start-manual.md" && grep -qi "operation in progress" "$REPO/skills/autopilot/references/start-manual.md"'

# round 8 findings (each case below failed on the round 7 version of the script)
# a folder whose name has [ ] (Git Bash passed such paths to git unconverted)
scase; mkdir -p "$C/Proj [old]" 2>/dev/null; printf 'print(1)\n' > "$C/Proj [old]/a.py" 2>/dev/null
if [ -d "$C/Proj [old]" ]; then SROOT="$C/Proj [old]"; st; SROOT=""
  okif "a folder named 'Proj [old]': STARTED with a repository and snapshot" '[ "$SCODE" = 0 ] && [ -d "$C/Proj [old]/.git" ] && [ -n "$(ls "$C/Proj [old]/.git/refs/tags" 2>/dev/null)" ] && printf "%s
" "$SOUT" | grep -qx "mode: branch"' "$SOUT $SERR"
else ok "folder with brackets (skipped: this shell cannot create it)"; fi
# the project is a parent of HOME, reached through another spelling of the path (different case, or a link)
scase; U="$(printf '%s' "$C" | tr 'a-z' 'A-Z')"
if [ "$U" != "$C" ] && [ -d "$U" ] && [ "$U" -ef "$C" ]; then SROOT="$U"; st; SROOT=""
  okif "parent of HOME spelled in another case: REFUSED, no .git" '[ "$SCODE" = 2 ] && [ ! -e "$C/.git" ] && [ ! -e "$C/.claude/autopilot/on" ] && printf "%s\n" "$SOUT" | grep -q "^REFUSED:.*parent of the home directory"'
else ok "parent of HOME in another case (skipped: case-sensitive filesystem)"; fi
scase
if mklink "$C" "$ROOT/alias$n"; then SROOT="$ROOT/alias$n"; st; SROOT=""
  okif "parent of HOME reached through a link: REFUSED, no .git" '[ "$SCODE" = 2 ] && [ ! -e "$C/.git" ] && [ ! -e "$C/.claude/autopilot/on" ] && printf "%s\n" "$SOUT" | grep -q "^REFUSED:.*parent of the home directory"'
else ok "parent of HOME through a link (skipped: no symbolic links here)"; fi
# the size guard of a fresh git init
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=5 st
okif "fresh folder over the file cap: REFUSED with the .gitignore hint, no .git, no .gitignore, no flag" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && printf "%s" "$SOUT" | grep -q "gitignore" && [ ! -e "$P/.git" ] && [ ! -e "$P/.gitignore" ] && [ ! -e "$A/on" ]'
scase; printf 'x\n' > "$P/a.txt"; head -c 2097152 /dev/zero > "$P/big.bin"; AUTOPILOT_START_MAX_MB=1 st
okif "fresh folder over the size cap: REFUSED, nothing left behind" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && [ ! -e "$P/.git" ] && [ ! -e "$P/.gitignore" ] && [ ! -e "$A/on" ]'
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=10 AUTOPILOT_START_MAX_MB=1 st
okif "fresh folder under both caps: STARTED" '[ "$SCODE" = 0 ] && g ls-files | grep -qx u1.txt'
# a folder that the enclosing repository ignores
scase; grepo; mkdir -p "$P/sub"; printf 'x\n' > "$P/sub/a.txt"; printf 'sub/\n' > "$P/.gitignore"; g add .gitignore; g commit -q -m gi; SROOT="$P/sub"; st; SROOT=""
okif "project folder ignored by its enclosing repository: REFUSED, no branch, nothing written" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:.*enclosing repository ignores" && printf "%s" "$SOUT" | grep -q "git init" && [ "$(g symbolic-ref --short HEAD)" = main ] && [ -z "$(g branch --list "autopilot/*")" ] && [ ! -e "$P/sub/.claude/autopilot/on" ]'
# index.lock with a stale branch-mode run file, user on main (--takeover): still refused
scase; grepo; mkdir -p "$A" "$CF/projects/x"; printf 'session=other-sess\nnonce=ownerown1234\n' > "$A/on"; : > "$CF/projects/x/other-sess.jsonl"
mkdir -p "$CF/autopilot-unlockreq"; printf 'at=%s\n' "$NOW" > "$CF/autopilot-unlockreq/takeover.$SID.ask"; printf 'at=%s\n' "$NOW" > "$CF/autopilot-unlockreq/takeover.$SID.ok"   # the user said the other session is closed
printf 'tag=autopilot-start-20200101-0101\nmode=branch\n' > "$A/run"; printf 'two\n' >> "$P/f.txt"; : > "$P/.git/index.lock"; st --takeover
okif "--takeover from main with an index.lock and an old branch-mode run file: REFUSED up front" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED: git.s index is locked" && [ "$(g symbolic-ref --short HEAD)" = main ] && ! grep -qF ".claude/autopilot/" "$P/.git/info/exclude"'
# the user's hooks do not run on the snapshot's checkout and commits
scase; grepo; printf 'two\n' >> "$P/f.txt"; mkdir -p "$P/.git/hooks"
for hn in prepare-commit-msg post-commit post-checkout; do printf '#!/bin/sh\n: > "%s/ran-%s"\n' "$C" "$hn" > "$P/.git/hooks/$hn"; chmod +x "$P/.git/hooks/$hn"; done; st
okif "prepare-commit-msg, post-commit and post-checkout hooks: not run by the snapshot" '[ "$SCODE" = 0 ] && [ "$(g log --format=%s -1)" = "State before autopilot" ] && [ -z "$(ls "$C" | grep "^ran-")" ]'
scase; printf 'a\n' > "$P/a.txt"; st
okif "core.hooksPath is not written to the repository" '[ "$SCODE" = 0 ] && ! grep -q hooksPath "$P/.git/config"'
# a tracked settings.local.json is not edited
if [ -n "$PY" ]; then
  scase; grepo; PLUG="$REPO"; mkdir -p "$P/.claude"; printf '{"a": 1}\n' > "$P/.claude/settings.local.json"; g add -f .claude/settings.local.json; g commit -q -m sl; st
  okif "a tracked .claude/settings.local.json: untouched, no block-cap marker, the manual step is told" '[ "$SCODE" = 0 ] && [ "$(cat "$P/.claude/settings.local.json")" = "{\"a\": 1}" ] && [ ! -e "$A/block-cap-set" ] && printf "%s\n" "$SOUT" | grep -q "^tell user:.*settings.local.json.*tracked"'
else ok "tracked settings.local.json (skipped: no Python)"; fi
# a new secret staged as one thing and edited after: the staged version is kept
scase; grepo; printf 'K=1\n' > "$P/.env"; g add .env; printf 'K=2\n' > "$P/.env"; printf 'more\n' >> "$P/f.txt"; st
okif "staged .env (K=1) edited to K=2: left out of the snapshot, staged blob saved under originals/, told, working file kept" '[ "$SCODE" = 0 ] && [ "$(cat "$A/originals/.env.staged")" = "K=1" ] && [ "$(cat "$P/.env")" = "K=2" ] && ! g ls-tree -r --name-only HEAD | grep -qx .env && printf "%s\n" "$SOUT" | grep -q "^tell user: staged but not committed:.*originals"'
scase; grepo; printf 'K=1\n' > "$P/.env"; g add .env; printf 'more\n' >> "$P/f.txt"; st
okif "staged .env equal to the working file: nothing saved" '[ "$SCODE" = 0 ] && [ ! -e "$A/originals/.env.staged" ]'
# isroot: WSL and Cygwin drive mounts
scase; mkdir -p "$C/shim"; sed -n '/^isroot() {/,/^}/p' "$START" > "$C/isroot.sh"; printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$C/shim/uname"; chmod +x "$C/shim/uname"
okif "isroot: /mnt/c and /cygdrive/c are roots on a Windows shell, their subfolders are not" '( PATH="$C/shim:$PATH"; . "$C/isroot.sh"; isroot /mnt/c && isroot /cygdrive/c/ && ! isroot /mnt/c/Users && ! isroot /cygdrive/c/Users )'
# docs
okif "start-manual.md: size guard, ignored-folder refusal, tracked settings.local.json" 'grep -q "20000" "$REPO/skills/autopilot/references/start-manual.md" && grep -qi "enclosing repository ignores\|ignored by the enclosing" "$REPO/skills/autopilot/references/start-manual.md" && grep -qi "tracked.*settings.local.json\|settings.local.json.*tracked" "$REPO/skills/autopilot/references/start-manual.md"'


# round 9 findings (each case below failed on the round 8 version of the script)
# a detached HEAD, an edited tracked file and a failing tag: the edit must survive the undo (no checkout)
scase; grepo; g checkout -q --detach; DET="$(g rev-parse HEAD)"; printf 'edit\n' >> "$P/f.txt"; tagblock "$P/.git/refs/tags"; st
okif "tag fails on a detached HEAD: REFUSED, same detached commit, the uncommitted edit is still in the file" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && ! g symbolic-ref -q HEAD >/dev/null && [ "$(g rev-parse HEAD)" = "$DET" ] && grep -qx edit "$P/f.txt" && [ -z "$(g branch --list "autopilot/*")" ]'
okif "tag failure: the cause says tag (not commit) and the branch/index are untouched" 'printf "%s" "$SOUT" | grep -q "^REFUSED: the rollback tag could not be created" && ! printf "%s" "$SOUT" | grep -q "snapshot commit failed" && printf "%s" "$SOUT" | grep -q "untouched"'
# a dotfiles repository at HOME that ignores everything, project below it
scase; mkdir -p "$H/work/proj"; printf 'x\n' > "$H/work/proj/a.txt"; g -C "$H" init -q 2>/dev/null || git -C "$H" init -q; printf '*\n' > "$H/.gitignore"
SROOT="$H/work/proj"; st; SROOT=""
okif "dotfiles repo at HOME with '*' ignored, project below: mode none (not REFUSED), no .git in the project" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -q "^mode: none" && [ ! -e "$H/work/proj/.git" ]'
# staged secret edited after, and the saved copy cannot be written: refuse instead of resetting
scase; grepo; printf 'K=1\n' > "$P/.env"; g add .env; printf 'K=2\n' > "$P/.env"; printf 'more\n' >> "$P/f.txt"; mkdir -p "$A"; printf 'x\n' > "$A/originals"; st
okif "staged .env edited, originals is a file: REFUSED, on main, the staged K=1 still in the index, K=2 in the file" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:.*could not be saved" && [ "$(g symbolic-ref --short HEAD)" = main ] && [ "$(g show :.env)" = "K=1" ] && [ "$(cat "$P/.env")" = "K=2" ] && [ -z "$(g branch --list "autopilot/*")" ]'
# an earlier .staged file is never overwritten
scase; grepo; printf 'K=1\n' > "$P/.env"; g add .env; printf 'K=2\n' > "$P/.env"; printf 'more\n' >> "$P/f.txt"; mkdir -p "$A/originals"; printf 'older\n' > "$A/originals/.env.staged"; st
okif "an existing originals/.env.staged: kept as it was, the new staged blob gets a numeric suffix" '[ "$SCODE" = 0 ] && [ "$(cat "$A/originals/.env.staged")" = older ] && [ "$(cat "$A/originals/.env.staged.2")" = "K=1" ]'
# the user's reference-transaction hook never runs for the undo (branch -D, HEAD restore)
scase; grepo; printf 'two\n' >> "$P/f.txt"; mkdir -p "$P/.git/hooks"; printf '#!/bin/sh\n: > "%s/refhook-ran"\ncat >/dev/null\nexit 0\n' "$C" > "$P/.git/hooks/reference-transaction"; chmod +x "$P/.git/hooks/reference-transaction"
tagblock "$P/.git/refs/tags"; st
okif "failed snapshot: no reference-transaction hook ran (tag, branch -D, HEAD restore all hooks-off)" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED:" && [ ! -e "$C/refhook-ran" ]'
# fresh init, tag fails: the kept first commit is not called untouched
scase; printf 'print(1)\n' > "$P/a.py"; mkdir -p "$C/tpl"; tagblock "$C/tpl/refs/tags"; GIT_TEMPLATE_DIR="$C/tpl" st
okif "fresh folder, tag fails: REFUSED and the text says the new repository's commit was kept (no 'untouched')" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED: the rollback tag" && printf "%s" "$SOUT" | grep -q "was kept" && ! printf "%s" "$SOUT" | grep -q "untouched"'
# 0 means no limit
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=0 st
okif "AUTOPILOT_START_MAX_FILES=0: no file limit, STARTED" '[ "$SCODE" = 0 ] && g ls-files | grep -qx u1.txt'
scase; printf 'x\n' > "$P/a.txt"; head -c 2097152 /dev/zero > "$P/big.bin"; AUTOPILOT_START_MAX_MB=0 st
okif "AUTOPILOT_START_MAX_MB=0: no size limit, STARTED" '[ "$SCODE" = 0 ] && g ls-files | grep -qx big.bin'
# a folder holding only a filtered secret is listed as a secret, not also as untracked
scase; printf 'print(1)\n' > "$P/a.py"; mkdir -p "$P/cfg"; printf 'x\n' > "$P/cfg/server.pem"; st
okif "folder with only a secret file: told under secrets, not under untracked files" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -q "^tell user: possible secrets.*cfg/server.pem" && ! printf "%s\n" "$SOUT" | grep -q "^tell user: untracked files.*cfg"'
okif "start-manual.md: 0 means no limit" 'grep -q "0 for either means no limit" "$REPO/skills/autopilot/references/start-manual.md"'

# a tag named like the branch: the restore uses the full ref (--short would say heads/main)
scase; grepo; g tag main; printf 'more\n' >> "$P/f.txt"; failc 'echo hookmsg-no >&2'; ST0="$(g status --porcelain)"; st
okif "failing commit with a tag named like the branch: HEAD back on refs/heads/main, status as before" '[ "$SCODE" = 2 ] && [ "$(g symbolic-ref -q HEAD)" = refs/heads/main ] && [ "$(g status --porcelain)" = "$ST0" ] && [ -z "$(g branch --list "autopilot/*")" ]'
# secret-named folders (fresh init and branch mode agree)
scase; mkdir -p "$P/secrets" "$P/.ssh" "$P/.docker"; printf 'x\n' > "$P/secrets/db.txt"; printf 'x\n' > "$P/.ssh/config"; printf 'x\n' > "$P/.docker/config.json"; printf 'x\n' > "$P/.docker/other.txt"; printf 'print(1)\n' > "$P/a.py"; st
okif "fresh folder: files under secrets/, .ssh/ and .docker/config.json are not in the snapshot and are listed" '[ "$SCODE" = 0 ] && ! g ls-files | grep -q "secrets/\|\.ssh/\|config.json" && g ls-files | grep -qx a.py && g ls-files | grep -qx .docker/other.txt && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*secrets/db.txt" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*\.ssh/config" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*\.docker/config.json"'
scase; grepo; mkdir -p "$P/secrets" "$P/.ssh"; printf 'x\n' > "$P/secrets/db.txt"; printf 'x\n' > "$P/.ssh/config"; st
okif "branch mode: untracked files under secrets/ and .ssh/ are listed as possible secrets" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*secrets/db.txt" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*\.ssh/config"'
# a mixed untracked folder: the secret-looking files inside are named too
scase; grepo; mkdir -p "$P/mix"; printf 'x\n' > "$P/mix/a.txt"; printf 'K=1\n' > "$P/mix/.env"; st
okif "mixed untracked folder: the folder is listed and the secret inside is named" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*mix/.env" && printf "%s" "$SOUT" | grep -q "^tell user: untracked files.*mix/"'
# size refusal names only the exceeded limit; leading zeros are decimal
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=5 st
okif "file cap refusal names the file limit, not the MB limit" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep "^REFUSED:" | grep -q "over 5 files" && ! printf "%s" "$SOUT" | grep "^REFUSED:" | grep -q "MB"'
scase; printf 'x\n' > "$P/a.txt"; head -c 2097152 /dev/zero > "$P/big.bin"; AUTOPILOT_START_MAX_MB=1 st
okif "size cap refusal names the MB limit, not the file limit" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep "^REFUSED:" | grep -q "over 1 MB" && ! printf "%s" "$SOUT" | grep "^REFUSED:" | grep -q "files"'
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=08 AUTOPILOT_START_MAX_MB=0500 st
okif "AUTOPILOT_START_MAX_FILES=08 / MAX_MB=0500: read as decimal, STARTED, no base error" '[ "$SCODE" = 0 ] && g ls-files | grep -qx u1.txt && ! printf "%s" "$SERR" | grep -qi "value too great\|syntax error"'
# the failure cause: a branch that cannot be created is not called a commit failure
scase; grepo; mkdir -p "$P/.git/refs/heads/autopilot"; for o in 0 60 120 180; do : > "$P/.git/refs/heads/autopilot/$(tsin "$o").lock"; done; st
okif "checkout -b failure: the cause says the branch could not be created, not a commit failure" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "^REFUSED: the new branch could not be created" && ! printf "%s" "$SOUT" | grep -q "signing, identity" && [ "$(g symbolic-ref -q HEAD)" = refs/heads/main ]'
# --- round 9: secret folders, limits, bounded scan ---
# secret/, secrets/, credentials/ hold source code too: only data files there are secrets
scase; mkdir -p "$P/pkg/secret" "$P/app/credentials" "$P/secrets"; printf 'package s\n' > "$P/pkg/secret/secret.go"; printf 'x=1\n' > "$P/app/credentials/views.py"; printf 'pw\n' > "$P/secrets/db.txt"; printf 'a\n' > "$P/a.py"; st
okif "secret/ and credentials/ folders: source code is committed, secrets/db.txt is not" '[ "$SCODE" = 0 ] && g ls-files | grep -qx pkg/secret/secret.go && g ls-files | grep -qx app/credentials/views.py && ! g ls-files | grep -q "^secrets/db.txt" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*secrets/db.txt"'
scase; mkdir -p "$P/cfg/credentials" "$P/.aws"; printf '{}\n' > "$P/cfg/credentials/a.json"; printf 'k\n' > "$P/.aws/credentials"; printf 'a\n' > "$P/a.py"; st
okif "credentials/a.json and .aws/credentials stay secret" '[ "$SCODE" = 0 ] && ! g ls-files | grep -q "a.json\|^\.aws" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*a.json"'
# isolation=worktree on a fresh folder: the secrets tell line is printed
scase; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; printf 'a\n' > "$P/a.py"; printf 'K=1\n' > "$P/.env"; st
okif "isolation=worktree, fresh folder: possible secrets are named" '[ "$SCODE" = 0 ] && printf "%s\n" "$SOUT" | grep -qx "mode: worktree" && printf "%s" "$SOUT" | grep -q "^tell user: possible secrets.*\.env"'
# MAX_FILES / MAX_MB: spaces and digits only, everything else is the default (no error, no limit of 1 or 0)
for v in -1 1e5 2k; do
  scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES="$v" AUTOPILOT_START_MAX_MB="$v" st
  okif "MAX_FILES/MB='$v': the default applies (STARTED)" '[ "$SCODE" = 0 ] && g ls-files | grep -qx u1.txt && [ -z "$SERR" ]'
done
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=" 5 " st
okif "MAX_FILES=' 5 ': surrounding spaces are fine, the limit is 5" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep "^REFUSED:" | grep -q "over 5 files"'
# a mixed folder with thousands of files: the secret scan is bounded
scase; grepo; mkdir -p "$P/many"; for i in $(seq 1 3000); do : > "$P/many/f$i.txt"; done; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do : > "$P/many/zz$i.env"; done; st
okif "3000-file untracked folder: completes, lists at most 10 names, scans at most 2000 files" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "many/zz" && [ "$(printf "%s\n" "$SOUT" | grep "^tell user: possible secrets" | grep -o "many/" | wc -l | tr -d " ")" -le 10 ]'
# the snapshot hint when originals/ cannot be written
scase; grepo; printf 'K=1\n' > "$P/.env"; g add .env; printf 'K=2\n' > "$P/.env"; printf 'more\n' >> "$P/f.txt"; mkdir -p "$A"; printf 'x\n' > "$A/originals"; st
okif "originals cannot be written: the cause names the folder, not signing" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "the folder .claude/autopilot/originals cannot be written" && ! printf "%s" "$SOUT" | grep -q "signing, identity"'
# an untracked folder is a secret only by a secret-folder segment, not by a filename pattern
scase; grepo; mkdir -p "$P/tokens"; printf 'c\n' > "$P/tokens/colors.css"; st
okif "untracked tokens/colors.css: listed as untracked, not as a possible secret" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "possible secrets" && printf "%s" "$SOUT" | grep -q "^tell user: untracked files.*tokens/"'
# secret folders (final rule): every file inside secrets/, secret/, credentials/ is secret except source/doc extensions
scase; mkdir -p "$P/secrets" "$P/credentials" "$P/pkg/secret" "$P/app/credentials"
for f in secrets/private.asc secrets/mysql.pass secrets/accessKeys.csv secrets/api.secret secrets/prod.gpg credentials/gcp.der secrets/db.txt; do printf 's\n' > "$P/$f"; done
for f in pkg/secret/secret.go app/credentials/views.py secrets/README.md; do printf 'x\n' > "$P/$f"; done
printf 'k\n' > "$P/ok.txt"; st
want "secret folders, fresh init: STARTED" 0 STARTED
okif "secret folders, fresh init: asc/pass/csv/secret/gpg/der/txt are not committed" '! g ls-files | grep -E "private.asc|mysql.pass|accessKeys.csv|api.secret|prod.gpg|gcp.der|secrets/db.txt"'
okif "secret folders, fresh init: secret.go, views.py, secrets/README.md are committed" 'g ls-files | grep -qx pkg/secret/secret.go && g ls-files | grep -qx app/credentials/views.py && g ls-files | grep -qx secrets/README.md'
scase; grepo; mkdir -p "$P/secrets"; printf 's\n' > "$P/secrets/api.secret"; g add secrets/api.secret; printf 'more\n' >> "$P/f.txt"; st
okif "staged secrets/api.secret in an existing repo: not committed, stays on disk" '[ "$SCODE" = 0 ] && ! g ls-tree -r --name-only HEAD | grep -qx secrets/api.secret && [ -f "$P/secrets/api.secret" ]'
# a global core.hooksPath whose post-checkout fails must not break worktree mode
scase; grepo; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; mkdir -p "$C/hk"; printf '#!/bin/sh\nexit 1\n' > "$C/hk/post-checkout"; chmod +x "$C/hk/post-checkout"
HOOKCFG="$C/gitconfig"; cp "$GIT_CONFIG_GLOBAL" "$HOOKCFG"; printf '[core]\n\thooksPath = %s\n' "$C/hk" >> "$HOOKCFG"
SAVEG="$GIT_CONFIG_GLOBAL"; export GIT_CONFIG_GLOBAL="$HOOKCFG"; printf 'dirty\n' >> "$P/f.txt"; st; export GIT_CONFIG_GLOBAL="$SAVEG"
want "global failing post-checkout hook: worktree mode still STARTED" 0 STARTED
okif "global failing post-checkout hook: mode worktree" 'printf "%s\n" "$SOUT" | grep -qx "mode: worktree"'
# size limit with leading zeros is read as a number before it is capped
scase; for i in 1 2 3; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=0000000000005 st
okif "AUTOPILOT_START_MAX_FILES=0000000000005 means 5 (3 files pass)" '[ "$SCODE" = 0 ]'
scase; for i in 1 2 3 4 5 6; do printf 'x\n' > "$P/u$i.txt"; done; AUTOPILOT_START_MAX_FILES=0000000000005 st
okif "AUTOPILOT_START_MAX_FILES=0000000000005 refuses 6 files (not unlimited)" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | grep -q "too big"'
# an ignored secret folder (ends in /) is listed by folder name
scase; mkdir -p "$P/secrets"; printf 'a\n' > "$P/secrets/x.bin"; printf 'secrets/\n' > "$P/.gitignore"; st
okif "ignored secrets/ folder is listed as a possible secret" '[ "$SCODE" = 0 ] && printf "%s" "$SOUT" | grep -q "secrets"'
# ignored folders: only real secret folder names are listed (case-insensitive), not tokens/ secretary/ api_keys_docs/
scase; mkdir -p "$P/tokens" "$P/secretary" "$P/api_keys_docs" "$P/Secrets"; for x in tokens secretary api_keys_docs Secrets; do printf 'a\n' > "$P/$x/x.bin"; printf '%s/\n' "$x" >> "$P/.gitignore"; done; st
okif "ignored tokens/ secretary/ api_keys_docs/ are not listed, Secrets/ is" '[ "$SCODE" = 0 ] && ! printf "%s" "$SOUT" | grep -q "tokens\|secretary\|api_keys_docs" && printf "%s" "$SOUT" | grep -q "Secrets"'
# a user's own GIT_CONFIG_COUNT survives worktree mode (the helper gets its hooks folder through its own variable)
scase; grepo; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; mkdir -p "$C/hk"; printf '#!/bin/sh\nexit 1\n' > "$C/hk/post-checkout"; chmod +x "$C/hk/post-checkout"
HOOKCFG="$C/gitconfig"; cp "$GIT_CONFIG_GLOBAL" "$HOOKCFG"; printf '[core]\n\thooksPath = %s\n' "$C/hk" >> "$HOOKCFG"
SAVEG="$GIT_CONFIG_GLOBAL"; export GIT_CONFIG_GLOBAL="$HOOKCFG"; printf 'dirty\n' >> "$P/f.txt"
mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"; printf '#!/bin/sh
printf "%%s|%%s|%%s\n" "$GIT_CONFIG_COUNT" "$GIT_CONFIG_KEY_0" "$AUTOPILOT_GIT_NOHOOKS" > "%s/env"
exec bash "%s/scripts/autopilot-worktree.sh" "$@"
' "$C" "$REPO" > "$C/s/autopilot-worktree.sh"
START_SAVE="$START"; START="$C/s/autopilot-start.sh"; export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.zz GIT_CONFIG_VALUE_0=kept; st; unset GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; START="$START_SAVE"; export GIT_CONFIG_GLOBAL="$SAVEG"
want "failing global hook + user GIT_CONFIG_COUNT: worktree STARTED" 0 STARTED
okif "user GIT_CONFIG_COUNT/KEY_0 reach the helper untouched, hooks folder via AUTOPILOT_GIT_NOHOOKS" 'grep -q "^1|user.zz|.\+$" "$C/env"'
# helper failure: worktree clean-up first, then .git; .gitignore only when this run created it
scase; mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; printf '#!/bin/sh\necho boom >&2\nexit 1\n' > "$C/s/autopilot-worktree.sh"; printf 'x\n' > "$P/a.txt"
START_SAVE="$START"; START="$C/s/autopilot-start.sh"; st; START="$START_SAVE"
okif "helper failure: worktree list/remove before .git, .gitignore mentioned (created)" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | tr "\n" " " | grep -q "git worktree list.*delete .git and .gitignore"'
scase; mkdir -p "$C/s"; cp "$START" "$C/s/autopilot-start.sh"; printf 'isolation=worktree\n' > "$CF/autopilot.conf"; printf '#!/bin/sh\necho boom >&2\nexit 1\n' > "$C/s/autopilot-worktree.sh"; printf 'x\n' > "$P/a.txt"; printf 'build/\n' > "$P/.gitignore"
START_SAVE="$START"; START="$C/s/autopilot-start.sh"; st; START="$START_SAVE"
okif "helper failure with own .gitignore: .gitignore not mentioned" '[ "$SCODE" = 2 ] && printf "%s" "$SOUT" | tr "\n" " " | grep -q "git worktree list.*delete .git\." && ! printf "%s" "$SOUT" | grep -q "gitignore"'
# fresh init: many secret files are unstaged in one batch (fast), nested repositories are told as pointers
scase; mkdir -p "$P/secrets/data" "$P/lib"; for i in $(seq 1 400); do printf 'k%s\n' "$i" > "$P/secrets/data/f$i.txt"; done; printf 'a\n' > "$P/app.txt"
git -C "$P/lib" init -q; printf 'x\n' > "$P/lib/x.txt"; git -C "$P/lib" add -A; git -C "$P/lib" -c user.name=t -c user.email=t@t commit -q -m n; printf 'dirty\n' >> "$P/lib/x.txt"
t0=$SECONDS; st; t1=$((SECONDS - t0))
okif "fresh init: 400 secret files are unstaged in one batch (under 30 s) and none is committed" '[ "$SCODE" = 0 ] && [ "$t1" -lt 30 ] && ! g ls-files | grep -q "^secrets/" && g ls-files | grep -qx app.txt'
okif "fresh init: a nested repository is told once as a pointer, with its name" '[ "$(printf "%s\n" "$SOUT" | grep -c "^tell user:.*nested repositories added only as a pointer.*: lib$")" = 1 ]'
fi
