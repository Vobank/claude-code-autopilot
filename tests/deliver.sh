# PR delivery: scripts/autopilot-deliver.sh (deliver=pr). A local bare repository is origin (its address is written as
# https://github.com/o/r.git and url.<bare>.insteadOf sends the push there) and a fake gh on PATH logs every call.
# Sourced by tests/run.sh (uses its ok/bad helpers, $ROOT, $SH, $REPO and the hermetic git config).
# shellcheck shell=bash disable=SC2016
[ -n "${ROOT:-}" ] || { echo "tests/deliver.sh is sourced by tests/run.sh (bash tests/run.sh)" >&2; exit 1; }
DELIVER="$REPO/scripts/autopilot-deliver.sh"
echo
echo "PR delivery (autopilot-deliver.sh, deliver=pr)"

DB="$ROOT/deliver-bin"; mkdir -p "$DB"
cat > "$DB/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKEGH_LOG"
case "$1 $2" in
  "auth status") [ "${FAKEGH_AUTH:-ok}" = ok ] && exit 0; echo "not logged in" >&2; exit 1 ;;
  "repo view") echo "${FAKEGH_DEFAULT:-main}"; exit 0 ;;
  "pr list") [ -n "${FAKEGH_EXISTING:-}" ] && echo "$FAKEGH_EXISTING"; exit 0 ;;
  "pr edit") [ -n "${FAKEGH_SLEEP:-}" ] && sleep "$FAKEGH_SLEEP"; exit 0 ;;
  "pr create")
    [ -n "${FAKEGH_SLEEP:-}" ] && sleep "$FAKEGH_SLEEP"
    prev=""; for a in "$@"; do [ "$prev" = "--body-file" ] && cp "$a" "$FAKEGH_LOG.body"; prev="$a"; done
    echo "https://github.com/o/r/pull/${FAKEGH_NUM:-7}"; exit 0 ;;
esac
echo "fake gh: unexpected $*" >&2; exit 3
EOF
chmod +x "$DB/gh"
# a PATH with everything the script needs except gh (for "gh is not installed")
NOGH="$ROOT/deliver-nogh"; mkdir -p "$NOGH"
for c in git awk grep tr mktemp date sleep tail head wc cat rm mv cp sed; do
  p="$(command -v "$c" 2>/dev/null)"; [ -n "$p" ] && printf '#!/bin/sh\nexec "%s" "$@"\n' "$p" > "$NOGH/$c" && chmod +x "$NOGH/$c"
done

# dcase [mode]: a project with a bare origin, a start tag and a run branch with one commit; D = project, O = origin
dcase() {
  n=$((n + 1)); C="$ROOT/case$n"; DH="$C/home"; D="$C/proj"; O="$C/origin.git"; GL="$C/gh.log"
  mkdir -p "$DH/.claude" "$D"; : > "$GL"
  git init -q --bare "$O"
  git -C "$D" init -q; git -C "$D" checkout -q -b main 2>/dev/null
  git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
  git -C "$D" config remote.origin.url https://github.com/o/r.git
  git -C "$D" config url."$O".insteadOf https://github.com/o/r.git
  git -C "$D" push -q origin main 2>/dev/null
  git -C "$D" tag autopilot-start-20261209-0100
  git -C "$D" checkout -q -b autopilot/20261209-0100
  echo x > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m work
  mkdir -p "$D/.claude/autopilot"
  printf 'tag=autopilot-start-20261209-0100\nmode=branch\n' > "$D/.claude/autopilot/run"
  printf '# Goal\nShip it\n' > "$D/.claude/autopilot/log.md"
  printf '# Report\n\n## PR description\n\nReady to paste:\n\n~~~markdown\n## Summary\n\n- Make the `importer` faster\n\n## Changes\n\n- one\n~~~\n' > "$D/.claude/autopilot/report.md"
  echo "deliver=pr" > "$DH/.claude/autopilot.conf"
}
# dl [VAR=value ...]: run the script; DOUT = output, DCODE = exit code
dl() {
  DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$DB:$PATH" CLAUDE_CODE_SESSION_ID=dsess \
    CLAUDE_CODE_ENTRYPOINT=cli "$@" "$SH" "$DELIVER" "$D" 2>&1)"; DCODE=$?
}
dokif() { if eval "$2"; then ok "$1"; else bad "$1" "$2 (exit $DCODE, out: $DOUT; gh: $(tr '\n' '|' < "$GL"))"; fi; }
obr() { git --git-dir="$O" for-each-ref --format='%(refname)' refs/heads refs/tags | sort | tr '\n' ' '; }

# 1. off by default: nothing is read from the network or pushed
dcase; rm -f "$DH/.claude/autopilot.conf"; dl
dokif "deliver not set: off, nothing pushed, gh never called" '[ "$DCODE" = 0 ] && [ "$DOUT" = "deliver: off" ] && [ ! -s "$GL" ] && [ "$(obr)" = "refs/heads/main " ]'
dcase; echo "deliver=local" > "$DH/.claude/autopilot.conf"; dl
dokif "deliver=local: off" '[ "$DOUT" = "deliver: off" ] && [ ! -s "$GL" ]'
dcase; printf '[autopilot]\ndeliver = pr\n' > "$DH/.claude/vobank.conf"; rm -f "$DH/.claude/autopilot.conf"; chmod 600 "$DH/.claude/vobank.conf" 2>/dev/null; chmod 700 "$DH/.claude" 2>/dev/null; dl
dokif "deliver = pr in the family profile [autopilot] is read like autopilot.conf" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'

# 2. push and a draft PR
dcase; dl
dokif "deliver=pr: only the run's branch is pushed (no tag, main untouched)" '[ "$(obr)" = "refs/heads/autopilot/20261209-0100 refs/heads/main " ] && [ "$(git --git-dir="$O" rev-parse main)" = "$(git -C "$D" rev-parse main)" ]'
dokif "deliver=pr: a DRAFT PR from the run's branch into the branch it started from, titled from the PR description" 'grep -q -x -F "pr create -R o/r --draft --base main --head autopilot/20261209-0100 --title Make the importer faster --body-file $(sed -n "s/.*--body-file //p" "$GL" | tail -n 1)" "$GL"'
dokif "deliver=pr: the body is the review packet's PR description plus a draft note" 'grep -q "^- Make the .importer. faster" "$GL.body" && grep -q "deliver=pr" "$GL.body" && ! grep -q "Ready to paste" "$GL.body"'
dokif "deliver=pr: link in the pr file, the log and the report; output says created" 'grep -qx "url=https://github.com/o/r/pull/7" "$D/.claude/autopilot/pr" && grep -qx "PR: https://github.com/o/r/pull/7 (draft)" "$D/.claude/autopilot/log.md" && grep -q "^https://github.com/o/r/pull/7 — draft" "$D/.claude/autopilot/report.md" && printf "%s" "$DOUT" | grep -q "^deliver: created https://github.com/o/r/pull/7" && printf "%s" "$DOUT" | grep -q "^tell user: draft pull request opened"'
dokif "deliver=pr: never merges, marks ready, requests reviewers, comments or closes" '! grep -E -q "^pr (merge|ready|review|comment|close)|--reviewer|--ready" "$GL"'

# 3. a continued run: the open PR is updated, not duplicated
echo y > "$D/g.txt"; git -C "$D" add g.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m more; : > "$GL"
dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7"
dokif "existing PR for the branch: new commits pushed, its body updated, no second PR, one log line" '[ "$(git --git-dir="$O" rev-parse autopilot/20261209-0100)" = "$(git -C "$D" rev-parse autopilot/20261209-0100)" ] && grep -q "^pr edit 7 -R o/r --body-file " "$GL" && ! grep -q "^pr create" "$GL" && [ "$(grep -c "^PR: " "$D/.claude/autopilot/log.md")" = 1 ] && printf "%s" "$DOUT" | grep -q "^deliver: updated "'

# 4. never force: a diverged remote branch is left alone
dcase; git -C "$D" push -q origin autopilot/20261209-0100 2>/dev/null; git -C "$D" -c user.name=t -c user.email=t@t commit -q --amend -m rewritten; before="$(git --git-dir="$O" rev-parse autopilot/20261209-0100)"; dl
dokif "a rewritten branch (non-fast-forward): skipped, the remote branch is not forced over" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: git push failed" && [ "$(git --git-dir="$O" rev-parse autopilot/20261209-0100)" = "$before" ] && ! grep -q "^pr create" "$GL"'

# 5. every skip reason: exit 0, nothing pushed, a reason for the user
dskip() {   # dskip <name> <expected reason fragment>
  dokif "skip: $1" '[ "$DCODE" = 0 ] && printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*'"$2"'" && printf "%s" "$DOUT" | grep -q "^tell user: no pull request" && [ ! -f "$D/.claude/autopilot/pr" ]'
}
dcase; rm -f "$D/.claude/autopilot/run"; dl; dskip "no run file" "no run file"
dcase; git -C "$D" reset -q --hard autopilot-start-20261209-0100; dl; dskip "no commits since the start tag" "made no commits"
dcase; git -C "$D" config remote.origin.url https://gitlab.com/o/r.git; dl; dskip "origin not on GitHub" "not on GitHub"
dcase; git -C "$D" remote remove origin 2>/dev/null; git -C "$D" config --unset remote.origin.url 2>/dev/null; dl; dskip "no origin" "no origin"
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" PATH="$NOGH" "$(command -v "$SH")" "$DELIVER" "$D" 2>&1)"; DCODE=$?; dskip "gh not installed" "not installed"
dcase; dl FAKEGH_AUTH=no; dskip "gh not logged in" "not logged in"
dcase; echo "taint=on" >> "$DH/.claude/autopilot.conf"; mkdir -p "$DH/.claude/autopilot-taint"; printf 'session=dsess\n' > "$DH/.claude/autopilot-taint/dsess"; dl; dskip "tainted session (interactive): the user's next message clears it" "send any message"
dokif "tainted session: nothing pushed" '[ "$(obr)" = "refs/heads/main " ]'
dl CLAUDE_CODE_ENTRYPOINT=sdk-cli; dskip "tainted session, headless" "headless"
dcase; echo "taint=on" >> "$DH/.claude/autopilot.conf"; mkdir -p "$DH/.claude/autopilot-taint"; printf 'session=other\n' > "$DH/.claude/autopilot-taint/other"; dl
dokif "taint=on but this session is not tainted: delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; rm -f "$D/.claude/autopilot/report.md"; dl; dskip "no review packet" "no review packet"
dcase; printf '# Report\n' > "$D/.claude/autopilot/report.md"; dl; dskip "review packet without a PR description" "no PR description"
dcase; printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; printf 'worktree=%s\nbranch=autopilot/other\nbase=autopilot-start-20261209-0100\n' "$C" > "$D/.claude/autopilot/worktree"; dl; dskip "worktree record of another run" "another run"
dcase; printf 'tag=main\nmode=branch\n' > "$D/.claude/autopilot/run"; dl; dskip "a run file whose tag is not a start tag (never main)" "no start tag"
dokif "a run file naming main: main is never pushed" '[ "$(obr)" = "refs/heads/main " ]'
dcase; dl FAKEGH_SLEEP=5 AUTOPILOT_DELIVER_TIMEOUT=1; dskip "gh pr create over the time limit" "could not be opened"
dcase; rm -rf "$D/.claude/autopilot"; mkdir -p "$D/.claude"; ln -s "$C" "$D/.claude/autopilot" 2>/dev/null
if [ -L "$D/.claude/autopilot" ]; then dl; dokif "skip: a linked state folder (foreign state)" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*link"'; fi

# 6. a worktree run pushes from its worktree; the user's checkout is untouched
dcase; git -C "$D" checkout -q main; W="$C/wt"; git -C "$D" worktree add -q "$W" autopilot/20261209-0100 2>/dev/null
printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"
printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\nfrom=main\n' "$W" > "$D/.claude/autopilot/worktree"
head0="$(git -C "$D" rev-parse HEAD)"; dl
dokif "worktree run: pushed from the worktree into from=, the user's checkout stays on main" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q -- "--base main --head autopilot/20261209-0100" "$GL" && [ "$(git -C "$D" rev-parse HEAD)" = "$head0" ] && [ "$(git -C "$D" symbolic-ref --short HEAD)" = main ]'

# 7. documentation and wiring
grep -q 'autopilot-deliver.sh' "$REPO/skills/autopilot/references/stopping.md" && grep -q 'autopilot-deliver.sh' "$REPO/skills/stop/SKILL.md" \
  && ok "stopping procedure and the stop skill run autopilot-deliver.sh after the review packet" || bad "deliver wiring" "stopping.md or skills/stop/SKILL.md does not run it"
grep -q '^deliver=' "$REPO/docs/guide.md" && grep -q 'deliver=pr' "$REPO/README.md" && grep -q 'deliver=pr' "$REPO/CHANGELOG.md" \
  && ok "deliver=pr is documented (guide, README, CHANGELOG)" || bad "deliver docs" "guide.md, README.md or CHANGELOG.md"
