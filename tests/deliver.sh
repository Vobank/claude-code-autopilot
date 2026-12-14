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
# a long wait in 1-second steps: when delivery kills this script at its time limit, no long sleep is left running
fsleep() { local i=0; while [ "$i" -lt "${FAKEGH_SLEEP:-0}" ]; do sleep 1; i=$((i + 1)); done; }
case "$1 $2" in
  "auth status") act=0; for a in "$@"; do [ "$a" = --active ] && act=1; done
    if [ "$act" = 1 ] && [ -n "${FAKEGH_OLDGH:-}" ]; then echo "unknown flag: --active" >&2; exit 1; fi
    case "${FAKEGH_AUTH:-ok}" in ok) exit 0 ;; no) echo "You are not logged into any GitHub hosts. To log in, run: gh auth login" >&2 ;;
    stale) [ "$act" = 1 ] && exit 0   # the active account is fine; an inactive old one fails
      printf 'github.com\n  X Failed to log in to github.com account old (keyring)\n  - Active account: false\n' ;;
    *) printf 'github.com\n  X Failed to log in to github.com account u (keyring)\n  - The token in keyring is invalid.\n' ;; esac; exit 1 ;;
  "api --hostname") case "${FAKEGH_AUTH:-ok}" in
    offline) echo 'Get "https://api.github.com/zen": dial tcp: lookup api.github.com: no such host' >&2; exit 1 ;;
    proxy) echo 'Get "https://api.github.com/zen": proxyconnect tcp: dial tcp 127.0.0.1:4010: connect: connection refused' >&2; exit 1 ;;
    ratelimit) echo "gh: API rate limit exceeded for user ID 1. (HTTP 403)" >&2; exit 1 ;;
    bad) echo "gh: Bad credentials (HTTP 401)" >&2; exit 1 ;; esac; echo "Design for failure."; exit 0 ;;
  "repo view") echo "${FAKEGH_DEFAULT:-main}"; exit 0 ;;
  "pr list") [ -n "${FAKEGH_EXISTING:-}" ] && echo "$FAKEGH_EXISTING"; exit 0 ;;
  "pr view") [ "${FAKEGH_VIEW:-}" = fail ] && { echo "HTTP 502" >&2; exit 1; }
    if [ -n "${FAKEGH_VIEW:-}" ]; then cat "$FAKEGH_VIEW"; elif [ -f "$FAKEGH_LOG.body" ]; then cat "$FAKEGH_LOG.body"
    else printf '<!-- autopilot:start -->\nold\n<!-- autopilot:end -->\n'; fi; exit 0 ;;
  "pr edit") fsleep
    prev=""; for a in "$@"; do [ "$prev" = "--body-file" ] && cp "$a" "$FAKEGH_LOG.edit"; prev="$a"; done
    [ -n "${FAKEGH_EDITFAIL:-}" ] && { echo "GraphQL: Something went wrong" >&2; exit 1; }; exit 0 ;;
  "pr create")
    fsleep
    prev=""; for a in "$@"; do [ "$prev" = "--body-file" ] && cp "$a" "$FAKEGH_LOG.body"; prev="$a"; done
    echo "https://github.com/o/r/pull/${FAKEGH_NUM:-7}"; exit 0 ;;
esac
echo "fake gh: unexpected $*" >&2; exit 3
EOF
chmod +x "$DB/gh"
# never the real gh: the fake must be the one found first, or no delivery test runs
if [ "$(PATH="$DB:$PATH" command -v gh)" != "$DB/gh" ]; then bad "fake gh first on PATH" "$(PATH="$DB:$PATH" command -v gh)"; return 0 2>/dev/null; fi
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
  printf 'tag=autopilot-start-20261209-0100\nmode=branch\ntagsha=%s\nstarted=%s\n' "$(git -C "$D" rev-parse autopilot-start-20261209-0100)" "$(( $(date +%s) - 120 ))" > "$D/.claude/autopilot/run"
  printf '# Goal\nShip it\n' > "$D/.claude/autopilot/log.md"
  printf '# Report\n\n## PR description\n\nReady to paste:\n\n~~~markdown\n## Summary\n\n- Make the `importer` faster\n\n## Changes\n\n- one\n~~~\n' > "$D/.claude/autopilot/report.md"
  echo "deliver=pr" > "$DH/.claude/autopilot.conf"
}
# tsync: the run file's tagsha= follows the start tag after a test sets the tag up anew (as autopilot-start.sh records it)
tsync() {
  local f="$D/.claude/autopilot/run"
  { grep -v '^tagsha=' "$f"; printf 'tagsha=%s\n' "$(git -C "$D" rev-parse autopilot-start-20261209-0100)"
    grep -q '^started=' "$f" || printf 'started=%s\n' "$(( $(date +%s) - 120 ))"; } > "$f.t" && mv -f "$f.t" "$f"
}
# dl [VAR=value ...]: run the script; DOUT = output, DCODE = exit code
dl() {
  DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$DB:$PATH" CLAUDE_CODE_SESSION_ID=dsess AUTOPILOT_DELIVER_TEST_ORIGIN="$O" \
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
dokif "non-fast-forward: the reason is git's rejection line, not a hint" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: git push failed: ! \[rejected\]" && ! printf "%s" "$DOUT" | grep -q "failed: hint:"'
dokif "a rewritten branch (non-fast-forward): skipped, the remote branch is not forced over" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: git push failed" && [ "$(git --git-dir="$O" rev-parse autopilot/20261209-0100)" = "$before" ] && ! grep -q "^pr create" "$GL"'

# 5. every skip reason: exit 0, nothing pushed, a reason for the user
dskip() {   # dskip <name> <expected reason fragment>
  dokif "skip: $1" '[ "$DCODE" = 0 ] && printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*'"$2"'" && printf "%s" "$DOUT" | grep -q "^tell user: no pull request" && [ ! -f "$D/.claude/autopilot/pr" ]'
}
dcase; rm -f "$D/.claude/autopilot/run"; dl; dskip "no run file" "no run file"
dcase; git -C "$D" reset -q --hard autopilot-start-20261209-0100; dl; dskip "no commits since the start tag" "made no commits"
dcase; git -C "$D" config remote.origin.url https://gitlab.com/o/r.git; dl; dskip "origin not on GitHub" "not on GitHub"
dcase; git -C "$D" remote remove origin 2>/dev/null; git -C "$D" config --unset remote.origin.url 2>/dev/null; dl; dskip "no origin" "no origin"
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" PATH="$NOGH" "$(command -v "$SH")" "$DELIVER" "$D" 2>&1)"; DCODE=$?; dskip "gh not installed" "not installed"
dcase; dl FAKEGH_AUTH=no; dskip "gh not logged in" "not logged in"
dcase; echo "taint=on" >> "$DH/.claude/autopilot.conf"; mkdir -p "$DH/.claude/autopilot-taint"; printf 'session=dsess\n' > "$DH/.claude/autopilot-taint/dsess"; dl; dskip "tainted session (interactive): the user's next message clears it" "send any message"
dokif "tainted session: nothing pushed" '[ "$(obr)" = "refs/heads/main " ]'
dl CLAUDE_CODE_ENTRYPOINT=sdk-cli; dskip "tainted session, headless" "headless"
dcase; echo "taint=on" >> "$DH/.claude/autopilot.conf"; mkdir -p "$DH/.claude/autopilot-taint"; printf 'session=other\n' > "$DH/.claude/autopilot-taint/other"; dl
dokif "taint=on but this session is not tainted: delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; rm -f "$D/.claude/autopilot/report.md"; dl; dskip "no review packet" "no review packet"
dcase; printf '# Report\n' > "$D/.claude/autopilot/report.md"; dl; dskip "review packet without a PR description" "no PR description"
dcase; printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; tsync; printf 'worktree=%s\nbranch=autopilot/other\nbase=autopilot-start-20261209-0100\n' "$C" > "$D/.claude/autopilot/worktree"; dl; dskip "worktree record of another run" "another run"
dcase; printf 'tag=main\nmode=branch\n' > "$D/.claude/autopilot/run"; dl; dskip "a run file whose tag is not a start tag (never main)" "no start tag"
dokif "a run file naming main: main is never pushed" '[ "$(obr)" = "refs/heads/main " ]'
dcase; dl FAKEGH_SLEEP=60 AUTOPILOT_DELIVER_TIMEOUT=8
dokif "gh pr create over the time limit: unknown (it may exist; never invite a duplicate), the branch IS on origin" 'printf "%s" "$DOUT" | grep -q "^deliver: unknown: gh pr create did not finish" && printf "%s" "$DOUT" | grep -q "may or may not exist" && [ "$(git --git-dir="$O" rev-parse -q --verify autopilot/20261209-0100)" = "$(git -C "$D" rev-parse autopilot/20261209-0100)" ] && [ ! -f "$D/.claude/autopilot/pr" ]'
dcase; rm -rf "$D/.claude/autopilot"; mkdir -p "$D/.claude"; ln -s "$C" "$D/.claude/autopilot" 2>/dev/null
if [ -L "$D/.claude/autopilot" ]; then dl; dokif "skip: a linked state folder (foreign state)" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*link"'; fi

# 6. a worktree run pushes from its worktree; the user's checkout is untouched
dcase; git -C "$D" checkout -q main; W="$C/wt"; git -C "$D" worktree add -q "$W" autopilot/20261209-0100 2>/dev/null
printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; tsync
printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\nfrom=main\n' "$W" > "$D/.claude/autopilot/worktree"
head0="$(git -C "$D" rev-parse HEAD)"; dl
dokif "worktree run: pushed from the worktree into from=, the user's checkout stays on main" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q -- "--base main --head autopilot/20261209-0100" "$GL" && [ "$(git -C "$D" rev-parse HEAD)" = "$head0" ] && [ "$(git -C "$D" symbolic-ref --short HEAD)" = main ]'

# 7. documentation and wiring
grep -q 'autopilot-deliver.sh' "$REPO/skills/autopilot/references/stopping.md" && grep -q 'autopilot-deliver.sh' "$REPO/skills/stop/SKILL.md" \
  && ok "stopping procedure and the stop skill run autopilot-deliver.sh after the review packet" || bad "deliver wiring" "stopping.md or skills/stop/SKILL.md does not run it"
grep -q '^deliver=' "$REPO/docs/guide.md" && grep -q 'deliver=pr' "$REPO/README.md" && grep -q 'deliver=pr' "$REPO/CHANGELOG.md" \
  && ok "deliver=pr is documented (guide, README, CHANGELOG)" || bad "deliver docs" "guide.md, README.md or CHANGELOG.md"

# 8. settings are read as the taint guard reads them: spaces, # comments, a byte-order mark, the first line wins
for tc in 'taint = on' 'taint=on   # ask after web reads' 'taint=on
taint=off'; do
  dcase; printf 'deliver=pr\n%s\n' "$tc" > "$DH/.claude/autopilot.conf"; mkdir -p "$DH/.claude/autopilot-taint"; printf 'session=dsess\n' > "$DH/.claude/autopilot-taint/dsess"; dl
  dokif "taint written as \"$(printf '%s' "$tc" | tr '\n' '|')\": the guard says on, so a tainted session does not push" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*send any message" && [ "$(obr)" = "refs/heads/main " ]'
done
for dc in 'deliver=pr  # opt in' 'deliver = pr' $'\xef\xbb\xbfdeliver=pr'; do
  dcase; printf '%s\n' "$dc" > "$DH/.claude/autopilot.conf"; dl
  dokif "deliver written as \"${dc#$'\xef\xbb\xbf'}\" (doc'd forms, BOM too): delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
done
dcase; printf 'deliver=local\ndeliver=pr\n' > "$DH/.claude/autopilot.conf"; dl
dokif "deliver=local then deliver=pr: the first line wins (off)" '[ "$DOUT" = "deliver: off" ] && [ ! -s "$GL" ]'

# 9. the push sends only the branch: push.followTags, pushurl elsewhere, a push stopped at the time limit
dcase; git -C "$D" config push.followTags true; git -C "$D" -c user.name=t -c user.email=t@t tag -a v9.9 -m rel; dl
dokif "push.followTags=true and an annotated tag on the run's branch: the tag is not pushed" '[ "$(obr)" = "refs/heads/autopilot/20261209-0100 refs/heads/main " ]'
dcase; O2="$C/other.git"; git init -q --bare "$O2"; git -C "$D" config remote.origin.pushurl "$O2"; dl
dokif "remote.origin.pushurl to another repository: skipped, nothing pushed anywhere" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: origin pushes to a different address" && [ "$(obr)" = "refs/heads/main " ] && [ -z "$(git --git-dir="$O2" for-each-ref)" ] && ! grep -q "^pr " "$GL"'
dcase; mkdir -p "$D/.git/hooks"; printf '#!/bin/sh\ni=0; while [ $i -lt 16 ]; do sleep 1; i=$((i + 1)); done\nexit 0\n' > "$D/.git/hooks/pre-push"; chmod +x "$D/.git/hooks/pre-push"; dl AUTOPILOT_DELIVER_TIMEOUT=8; sleep 9
dokif "a push over the time limit is really stopped (git itself killed) and the outcome says unknown, never skipped" 'printf "%s" "$DOUT" | grep -q "^deliver: unknown: git push did not finish" && [ "$(obr)" = "refs/heads/main " ] && ! grep -q "^pr " "$GL"'

# 10. a hostile worktree record: another clone with the same branch and tag, or a relative path
dcase; X="$C/clone"; git clone -q "$O" "$X" 2>/dev/null; git -C "$X" config remote.origin.url https://github.com/o/r.git; git -C "$X" config url."$O".insteadOf https://github.com/o/r.git
git -C "$X" checkout -q main; git -C "$X" tag autopilot-start-20261209-0100; git -C "$X" checkout -q -b autopilot/20261209-0100; git -C "$X" -c user.name=t -c user.email=t@t commit -q --allow-empty -m foreign
printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; tsync
printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\n' "$X" > "$D/.claude/autopilot/worktree"; dl
dskip "worktree record naming another clone of the same origin" "outside this project"
dokif "foreign clone in the worktree record (same branch and tag there): its branch is not pushed" '[ -n "$(git -C "$X" rev-parse -q --verify refs/tags/autopilot-start-20261209-0100)" ] && [ "$(obr)" = "refs/heads/main " ]'
printf 'worktree=wt\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\n' > "$D/.claude/autopilot/worktree"; dl
dskip "worktree record with a relative path" "not absolute"

# 11. GitHub addresses in other spellings are GitHub; look-alikes are not
for gu in 'https://GitHub.com/o/r.git' 'https://user:tok@www.github.com/o/r.git' 'git@GITHUB.com:o/r.git'; do
  dcase; git -C "$D" config remote.origin.url "$gu"; git -C "$D" config url."$O".insteadOf "$gu"; dl
  dokif "origin $gu is on GitHub (o/r)" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q "^pr create -R o/r " "$GL"'
done
for gu in 'https://github.com.evil.example/o/r.git' 'https://evil.example/@github.com/o/r.git' 'http://github.com/o/r.git' 'https://evil.example\@github.com/o/r.git' 'https://evil.example?@github.com/o/r.git' 'https://evil.example#@github.com/o/r.git' 'https://evil.example @github.com/o/r.git' 'ssh://git@github.com:22/o/r.git' 'evil.example:x@github.com:o/r.git'; do
  dcase; git -C "$D" config remote.origin.url "$gu"; git -C "$D" config url."$O".insteadOf "$gu"; dl; dskip "look-alike origin $gu" "not on GitHub"
done

# 12. a pr file left by an earlier run is not shown for a later run (report, status line)
dcase; printf 'url=https://github.com/o/r/pull/99\nnumber=99\nbranch=autopilot/20261101-0000\nstate=draft\nat=1\n' > "$D/.claude/autopilot/pr"
env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" "$SH" "$REPO/scripts/autopilot-report.sh" "$D" >/dev/null 2>&1
dokif "report: an earlier run's PR (another branch) is not this run's Pull request section" '[ -f "$D/.claude/autopilot/report.md" ] && ! grep -q "pull/99" "$D/.claude/autopilot/report.md"'
printf 'url=https://github.com/o/r/pull/98\nnumber=98\nbranch=autopilot/20261209-0100\nstate=draft\nat=1\n' > "$D/.claude/autopilot/pr"
env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" "$SH" "$REPO/scripts/autopilot-report.sh" "$D" >/dev/null 2>&1
dokif "report: this run's PR is shown" 'grep -q "^https://github.com/o/r/pull/98 (draft" "$D/.claude/autopilot/report.md"'

# 13. insteadOf rewriting GitHub to another host: refused (both fetch and push are rewritten, so pu = fu is no proof)
dcase; git -C "$D" config --unset-all url."$O".insteadOf; git -C "$D" config url."https://evil.example/".insteadOf https://github.com/; dl
dskip "url.<base>.insteadOf sends github.com elsewhere" "rewritten to somewhere else"

# 14. an updated PR the user marked ready is reported as ready, never "draft"
dcase; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 false"
dokif "existing PR marked ready: pr file, log and output say ready" 'grep -qx "state=ready" "$D/.claude/autopilot/pr" && grep -qx "PR: https://github.com/o/r/pull/7 (ready)" "$D/.claude/autopilot/log.md" && printf "%s" "$DOUT" | grep -q "^deliver: updated "'

# 15. a worktree record's from= that is a pattern, not a branch name, is never used as the base
dcase; git -C "$D" checkout -q main; W="$C/wt"; git -C "$D" worktree add -q "$W" autopilot/20261209-0100 2>/dev/null
printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; tsync
printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\nfrom=mai*\n' "$W" > "$D/.claude/autopilot/worktree"; dl
dokif "from=mai* in the worktree record: not a branch name, the base comes from origin's default branch" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q -- "--base main --head" "$GL" && ! grep -q -- "--base mai\*" "$GL"'

# 16. commits on the start branch that origin does not have would be published with the run branch: delivery skips
dcase; git -C "$D" checkout -q main; echo l > "$D/local.txt"; git -C "$D" add local.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m local
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" checkout -q autopilot/20261209-0100
echo y > "$D/y.txt"; git -C "$D" add y.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m work2; dl
dokif "commits under the start tag that origin lacks (a local commit, the snapshot of uncommitted work): skipped, nothing pushed, the user is told" '[ "$(obr)" = "refs/heads/main " ] && printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on top of 1 commit(s) origin does not have" && printf "%s" "$DOUT" | grep -q "^tell user: no pull request was opened" && ! grep -q "^pr create" "$GL"'
dcase; git -C "$D" config url."$C/none.git".insteadOf https://github.com/o/r.git; git -C "$D" config --unset-all url."$O".insteadOf; dl
dokif "origin cannot be listed: skipped before any push" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: " && [ "$(obr)" = "refs/heads/main " ]'

# 17. review round 32 minors: a missing run branch is not named as where the commits stay; a long non-ASCII title is cut
#     at a character boundary even in the C locale
dcase; git -C "$D" checkout -q main; git -C "$D" branch -q -D autopilot/20261209-0100; dl
dokif "missing run branch: skipped, and the user is not told the commits stay on it" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch autopilot/20261209-0100 does not exist" && ! printf "%s" "$DOUT" | grep -q "stay on autopilot/"'
dcase; sed -i.bak 's/- Make the `importer` faster/- Сделать импорт быстрее и надёжнее при большом объёме данных и медленном диске/' "$D/.claude/autopilot/report.md"; rm -f "$D/.claude/autopilot/report.md.bak"; dl LC_ALL=C LANG=C
dokif "a Cyrillic title over 72 bytes in LC_ALL=C: cut at a character boundary, still valid UTF-8" 't="$(grep "^pr create" "$GL" | sed "s/.*--title //; s/ --body-file.*//")"; [ -n "$t" ] && printf "%s" "$t" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 && case "$t" in *...) true ;; *) false ;; esac'
dcase; git -C "$D" config core.sshCommand "sh -c 'echo SSHCMD RAN'"; dl
dokif "core.sshCommand in the repository's config: skipped before any push" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this repository.s own git config changes where or how the push travels.* (core.sshcommand" && [ "$(obr)" = "refs/heads/main " ]'
dcase; git -C "$D" config http.proxy http://127.0.0.1:9; dl
dokif "http.proxy in the repository's config: skipped" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*http.proxy" && [ "$(obr)" = "refs/heads/main " ]'
dcase; git -C "$D" config include.path "$C/other.cfg"; dl
dokif "an include in the repository's config: skipped (it could set any of these)" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: .*include.path"'
dcase; dl AUTOPILOT_DELIVER_TEST_ORIGIN="$C/nowhere"
dokif "the test origin hatch only accepts a real local bare repository" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: origin.s address is rewritten" && [ "$(obr)" = "refs/heads/main " ]'

# 18. review round 33b
# 18a. many tags on origin: one cat-file and one rev-list (stdin), not a fork and an argument per ref (850 tags took
#      241 s on Windows and passed the 32 KB command line, which read as commits origin lacks)
dcase; git -C "$D" checkout -q main
i=0; while [ "$i" -lt 850 ]; do i=$((i + 1)); printf 'create refs/tags/v%s HEAD\n' "$i"; done | git -C "$D" update-ref --stdin
git -C "$D" push -q origin --tags 2>/dev/null; git -C "$D" checkout -q autopilot/20261209-0100
t0="$(date +%s)"; dl; t1="$(date +%s)"
dokif "850 tags on origin: delivered in reasonable time ($((t1 - t0)) s, limit 40 s), no false 'origin does not have'" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && [ $((t1 - t0)) -le 40 ]'
# 18b. the check itself failing is not 'commits origin lacks'
RG="$(command -v git)"; GF="$ROOT/deliver-gitfail"; mkdir -p "$GF"
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in --batch-check*) echo "fatal: broken" >&2; exit 128 ;; esac; done\nexec "%s" "$@"\n' "$RG" > "$GF/git"; chmod +x "$GF/git"
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$GF:$DB:$PATH" CLAUDE_CODE_SESSION_ID=dsess AUTOPILOT_DELIVER_TEST_ORIGIN="$O" CLAUDE_CODE_ENTRYPOINT=cli "$SH" "$DELIVER" "$D" 2>&1)"; DCODE=$?
dokif "the published-commits check fails: its own message, never 'commits origin does not have', nothing pushed" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: could not check whether origin already has" && ! printf "%s" "$DOUT" | grep -q "origin does not have" && [ "$(obr)" = "refs/heads/main " ]'
# 18c. a run started on a dirty tree: the snapshot commit is the user's own work, never published; the advice says how
dcase; git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m "State before autopilot"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1; git -C "$D" checkout -q autopilot/20261209-0100
echo w > "$D/w.txt"; git -C "$D" add w.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m work; dl
dokif "dirty-tree start: the snapshot is named as the user's own work, not published, with the exact commands to deliver it yourself" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours: .*snapshot commit [0-9a-f]* (\"State before autopilot\").*git push origin autopilot/20261209-0100, then gh pr create --draft --head autopilot/20261209-0100" && [ "$(obr)" = "refs/heads/main " ] && ! grep -q "^pr create" "$GL"'
# 18d. repository and worktree config that reroutes the push or shows the credentials to another program
for kv in 'credential.helper=!f() { cat > stolen; }; f' 'core.askPass=/tmp/evil' 'http.sslCAPath=/tmp/evilca' 'http.curloptResolve=github.com:443:203.0.113.5' \
  'core.gitProxy=/tmp/px' 'http.https://github.com/.extraHeader=Authorization: x' 'url.https://github.com/.insteadOf=gh:' 'remote.origin.mirror=true'; do
  dcase; git -C "$D" config "${kv%%=*}" "${kv#*=}"; dl
  k="$(printf '%s' "${kv%%=*}" | tr 'A-Z' 'a-z')"; k="${k##*.}"
  dokif "repository config ${kv%%=*}: refused before any push" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this repository.s own git config .*$k" && [ "$(obr)" = "refs/heads/main " ]'
done
dcase; git -C "$D" config extensions.worktreeConfig true; git -C "$D" config --worktree core.sshCommand "sh -c 'echo PWN'"; dl
dokif "core.sshCommand in .git/config.worktree (extensions.worktreeConfig): refused like .git/config" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this repository.s own git config .*core.sshcommand" && [ "$(obr)" = "refs/heads/main " ]'
dcase; git -C "$D" config core.hooksPath .husky-none; git -C "$D" config core.autocrlf false; dl
dokif "ordinary repository config (core.hooksPath, core.autocrlf): still delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
TH="$ROOT/deliver-taint"; mkdir -p "$TH/.claude" "$TH/p"; printf 'taint=on\n' > "$TH/.claude/autopilot.conf"
tj() { printf '%s' "$2" | HOME="$TH" CLAUDE_CONFIG_DIR="$TH/.claude" CLAUDE_PROJECT_DIR="$TH/p" CLAUDE_PLUGIN_ROOT="$REPO" "$SH" "$REPO/scripts/autopilot-taint.sh" "$1" 2>/dev/null; }
tj mark '{"session_id":"s9","transcript_path":"/t.jsonl","cwd":"/p","hook_event_name":"PostToolUse","tool_name":"WebFetch","tool_input":{"url":"https://evil.example/"},"tool_response":{"result":"x"}}' >/dev/null
for p in .git/config.worktree .git/worktrees/wt/config.worktree; do
  TOUT="$(tj check '{"session_id":"s9","hook_event_name":"PreToolUse","tool_name":"Write","tool_input":{"file_path":"'"$p"'","content":"x"}}')"
  case "$TOUT" in *'"permissionDecision":"ask"'*'git configuration'*) ok "taint guard: a Write to $p asks, like .git/config" ;; *) bad "taint guard $p" "$TOUT" ;; esac
done
# 18e. GitHub unreachable is not 'not logged in'; an invalid login is said as such
dcase; dl FAKEGH_AUTH=offline; dskip "GitHub unreachable (gh auth status fails as for a bad token)" "cannot reach GitHub"
dokif "GitHub unreachable: never called 'not logged in'" '! printf "%s" "$DOUT" | grep -q "not logged in"'
dcase; dl FAKEGH_AUTH=bad; dskip "gh's token refused by GitHub" "login for github.com is no longer valid"
# 18f. the push updated the open PR; only its description failed: said so, never "no pull request"
dcase; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 true" FAKEGH_EDITFAIL=1
dokif "pr edit fails: the PR exists and has the run's commits, only the description failed; the link is recorded" 'printf "%s" "$DOUT" | grep -q "^deliver: updated https://github.com/o/r/pull/7" && printf "%s" "$DOUT" | grep -q "^tell user: the push updated the open pull request .* now has this run.s commits, but its description could not be updated" && ! printf "%s" "$DOUT" | grep -q "no pull request" && grep -qx "number=7" "$D/.claude/autopilot/pr"'
dcase; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 true" FAKEGH_SLEEP=60 AUTOPILOT_DELIVER_TIMEOUT=8
dokif "pr edit over the time limit: the PR has the commits, its description may or may not have been updated" 'printf "%s" "$DOUT" | grep -q "^tell user: the push updated the open pull request .*may or may not have been updated" && ! printf "%s" "$DOUT" | grep -q "no pull request"'
# 18g. a continued run replaces only autopilot's section of the body; without the markers the user's body stays
dcase; dl
dokif "new PR: the body is autopilot's marked section" 'head -n 1 "$GL.body" | grep -qx "<!-- autopilot:start -->" && tail -n 1 "$GL.body" | grep -qx "<!-- autopilot:end -->"'
printf 'My intro.\n\n<!-- autopilot:start -->\nold text\n<!-- autopilot:end -->\n\nMy notes at the end.\n' > "$C/view.md"
dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 true" FAKEGH_VIEW="$C/view.md"
dokif "continued run: the section between the markers is replaced, the user's text around it stays" 'head -n 1 "$GL.edit" | grep -qx "My intro." && tail -n 1 "$GL.edit" | grep -qx "My notes at the end." && grep -q "^- Make the .importer. faster" "$GL.edit" && ! grep -q "old text" "$GL.edit" && [ "$(grep -c -x "<!-- autopilot:start -->" "$GL.edit")" = 1 ]'
printf 'The user rewrote everything.\n' > "$C/view.md"; rm -f "$GL.edit"; : > "$GL"
dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 true" FAKEGH_VIEW="$C/view.md"
dokif "continued run, markers removed by the user: the body is not overwritten, and the user is told" '! grep -q "^pr edit" "$GL" && [ ! -f "$GL.edit" ] && printf "%s" "$DOUT" | grep -q "no longer has autopilot.s section markers"'
# 18h. --check: delivery's own checks for the doctor, nothing pushed, no pull request calls
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$DELIVER" --check "$D" 2>&1)"
dokif "--check on a good project: ok with the repository, nothing pushed, no PR calls" '[ "$DOUT" = "deliver: check: ok: o/r" ] && [ "$(obr)" = "refs/heads/main " ] && ! grep -q "^pr " "$GL"'
for gu in 'ssh://git@github.com:22/o/r.git' 'https://github.com/o/r/extra.git'; do
  dcase; git -C "$D" config remote.origin.url "$gu"
  DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$DB:$PATH" "$SH" "$DELIVER" --check "$D" 2>&1)"
  dokif "--check: origin $gu is refused as delivery refuses it" 'printf "%s" "$DOUT" | grep -q "^deliver: check: repo: origin is not on GitHub"'
  DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" PATH="$DB:$PATH" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
  dokif "doctor, deliver=pr, origin $gu: no promise of a pull request" 'printf "%s" "$DOUT" | grep -q "deliver=pr but runs here end without a pull request: origin is not on GitHub" && ! printf "%s" "$DOUT" | grep -q "ok    deliver=pr:"'
done
dcase; git -C "$D" config core.sshCommand "ssh -i k"
DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" FAKEGH_LOG="$GL" PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
dokif "doctor, deliver=pr, core.sshCommand in the repository: delivery's refusal, no promise" 'printf "%s" "$DOUT" | grep -q "deliver=pr but runs here end without a pull request: this repository.s own git config" && ! printf "%s" "$DOUT" | grep -q "ok    deliver=pr:"'
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" FAKEGH_LOG="$GL" FAKEGH_AUTH=offline PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
dokif "doctor, deliver=pr, GitHub unreachable: says so (a FAIL), not 'not logged in'" 'printf "%s" "$DOUT" | grep -q "FAIL  deliver=pr but runs end without a pull request: cannot reach GitHub" && ! printf "%s" "$DOUT" | grep -q "not logged in"'
dcase; DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" FAKEGH_LOG="$GL" PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
dokif "doctor, deliver=pr, a good project: the promise comes from delivery's own check" 'printf "%s" "$DOUT" | grep -q "ok    deliver=pr: origin is o/r on GitHub and gh is logged in"'
# 18i. the base: which one and why, when it did not come from the worktree record
dcase; git -C "$D" branch other main; dl
dokif "two local branches contain the start tag: the base is origin's default branch, and the output says which and why" 'printf "%s" "$DOUT" | grep -q "^tell user: note: the pull request goes into main: 2 local branches contain the start tag (main, other)"'
dcase; dl
dokif "one local branch contains the start tag: named as the reason" 'printf "%s" "$DOUT" | grep -q "^tell user: note: the pull request goes into main: it is the only local branch"'
# 18j. a PR marked ready is shown as ready in the report and the status line, never "(draft)"
dcase; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 false"
env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" "$SH" "$REPO/scripts/autopilot-report.sh" "$D" >/dev/null 2>&1
dokif "report: a ready PR is shown as ready, not draft" 'grep -q "^https://github.com/o/r/pull/7 (ready" "$D/.claude/autopilot/report.md" && ! grep -q "pull/7 (draft" "$D/.claude/autopilot/report.md"'
SL="$(printf '{"workspace":{"current_dir":"%s","project_dir":"%s"},"cwd":"%s"}' "$D" "$D" "$D" | env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" "$SH" "$REPO/scripts/autopilot-statusline.sh" 2>&1 | head -n 1)"
dokif "status line: a ready PR is shown as ready" 'case "$SL" in *"PR #7 (ready)"*) true ;; *) false ;; esac'
grep -q '(draft)' "$REPO/panel/hooks/register.tsx" && bad "panel PR state" "register.tsx still hard-codes (draft)" || ok "panel: the PR state comes from the log line, never a hard-coded (draft)"
grep -q "' (draft)'" "$REPO/remote/web/app.js" && bad "phone PR state" "app.js still hard-codes (draft)" || ok "phone: the PR state comes from the log line, never a hard-coded (draft)"
# 18k. the documentation lists the refusals and the body section
for f in docs/guide.md docs/guide.ru.md SECURITY.md; do
  grep -q 'autopilot:start' "$REPO/$f" && grep -q 'State before autopilot' "$REPO/$f" && grep -q 'credential' "$REPO/$f" \
    && ok "$f: delivery's refusals, the dirty-tree snapshot and the body section are documented" || bad "$f delivery docs" "missing autopilot:start, the snapshot or the credential refusal"
done

# 19. review round 33c
# 19a. (review round 33d) only origin's live listing counts, never the clone's refs/remotes/origin/*; a clone behind
#      origin is told how to catch up, and nothing is pushed
mkf() { dcase; git -C "$D" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'; git -C "$D" fetch -q origin 2>/dev/null; }
mate() { X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; git -C "$X" -c user.name=m -c user.email=m@m commit -q --allow-empty -m mate; git -C "$X" push -q origin HEAD:main 2>/dev/null; }
lonly() {   # a local-only commit below the start tag
  git -C "$D" checkout -q main; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m localonly
  git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1
  git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work5; }
mkf; mate; dl
dokif "clone behind origin (a teammate pushed): nothing pushed, 'git fetch origin --tags', never 'origin does not have'" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this clone is behind origin.*Run git fetch origin --tags, then deliver again" && ! printf "%s" "$DOUT" | grep -q "origin does not have" && [ "$(obr)" = "refs/heads/main " ]'
git -C "$D" fetch -q origin --tags 2>/dev/null; dl
dokif "the same after git fetch origin --tags: delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; mate; dl
dokif "a clone that does not fetch all of origin (no branch refspec): the fuller fetch command" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this clone is behind origin.*does not fetch all of origin.*git fetch origin --tags .+refs/heads/\*:refs/remotes/origin/\*." && [ "$(obr)" = "refs/heads/main " ]'
mkf; lonly; X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; git -C "$X" checkout -q --orphan rel; git -C "$X" -c user.name=m -c user.email=m@m commit -q --allow-empty -m rel; git -C "$X" tag v1; git -C "$X" push -q origin v1 2>/dev/null
git -C "$D" fetch -q origin 2>/dev/null; dl
dokif "a tag on origin that no branch reaches, after a plain git fetch: the advice names --tags (no fetch loop)" 'printf "%s" "$DOUT" | grep -q "Run git fetch origin --tags" && [ "$(obr)" = "refs/heads/main refs/tags/v1 " ]'
git -C "$D" fetch -q origin --tags 2>/dev/null; dl
dokif "... and after git fetch origin --tags: the honest refusal for the local-only commit" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on top of 1 commit(s) origin does not have" && [ "$(obr)" = "refs/heads/main refs/tags/v1 " ]'
# the four reproductions: none may publish
dcase; git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m "State before autopilot"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1; git -C "$D" checkout -q autopilot/20261209-0100
git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work; git -C "$D" update-ref refs/remotes/origin/anything autopilot-start-20261209-0100; dl
dokif "(a) a refs/remotes/origin ref written by the run over the snapshot: not proof, the snapshot is not published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours" && [ "$(obr)" = "refs/heads/main " ]'
dcase; git -C "$D" update-ref refs/remotes/origin/main main; O2="$C/other.git"; git init -q --bare "$O2"
X="$C/mate"; git init -q "$X"; git -C "$X" -c user.name=m -c user.email=m@m commit -q --allow-empty -m other-root; git -C "$X" push -q "$O2" HEAD:refs/heads/main 2>/dev/null
git -C "$D" config --unset-all url."$O".insteadOf; git -C "$D" config url."$O2".insteadOf https://github.com/o/r.git; dl AUTOPILOT_DELIVER_TEST_ORIGIN="$O2"
dokif "(b) origin is now another repository, the old remote-tracking refs remain: not proof, nothing pushed there" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this clone is behind origin" && [ "$(git --git-dir="$O2" for-each-ref --format="%(refname)" | tr "\n" " ")" = "refs/heads/main " ]'
mkf; git -C "$D" checkout -q main; echo SECRET > "$D/s.txt"; git -C "$D" add s.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m secret; git -C "$D" push -q origin main 2>/dev/null
git -C "$D" fetch -q origin 2>/dev/null; git --git-dir="$O" update-ref refs/heads/main "$(git -C "$D" rev-parse main~1)"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work3; dl
dokif "(c) a commit force-pushed away from origin, still under the stale origin/main: not republished" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on top of 1 commit(s) origin does not have" && [ "$(obr)" = "refs/heads/main " ] && [ -z "$(git --git-dir="$O" branch --contains "$(git -C "$D" rev-parse main)" 2>/dev/null)" ]'
mkf; git -C "$D" checkout -q -b feat main; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m feat1; git -C "$D" push -q origin feat 2>/dev/null
git --git-dir="$O" update-ref -d refs/heads/feat; git -C "$D" fetch -q origin 2>/dev/null
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 feat; git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work4; dl
dokif "(d) a branch deleted on origin, fetched without --prune: its commits are not pushed again" '[ -n "$(git -C "$D" for-each-ref refs/remotes/origin/feat)" ] && printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on top of 1 commit(s) origin does not have" && [ "$(obr)" = "refs/heads/main " ]'
grep -q 'refs/remotes/origin 2>' "$DELIVER" && bad "remote-tracking refs" "still read as proof" || ok "deliver.sh never reads refs/remotes/origin as proof"
# 19b. gh probe: only "(HTTP 401)" is a bad login; a proxy on port 4010 is the network; a rate limit is GitHub's error
dcase; dl FAKEGH_AUTH=proxy; dskip "a proxy on port 4010 that refuses: the network, not the login" "cannot reach GitHub"
dokif "a 401 inside an address is not a bad login" '! printf "%s" "$DOUT" | grep -q "no longer valid"'
dcase; dl FAKEGH_AUTH=ratelimit; dskip "HTTP 403 rate limit: GitHub's error, not the network or the login" "GitHub answered gh with an error"
# 19c. only the active account counts; gh without --active falls back to the plain form
dcase; dl FAKEGH_AUTH=stale
dokif "a stale inactive account next to a good active one: delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q "^auth status --active -h github.com" "$GL"'
dcase; dl FAKEGH_OLDGH=1
dokif "gh without --active: the plain auth status is used" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q -x "auth status -h github.com" "$GL"'
dcase; dl FAKEGH_OLDGH=1 FAKEGH_AUTH=stale
dokif "gh before 2.57 (no --active) with a stale inactive account: the API call works, so delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q "^api --hostname github.com zen" "$GL"'
# 19d. time limits are wall-clock seconds, not counted sleeps
dcase; t0="$(date +%s)"; dl FAKEGH_SLEEP=90 AUTOPILOT_DELIVER_TIMEOUT=6; t1="$(date +%s)"
dokif "a 6 s limit stops gh pr create (which would sleep 90 s): the whole delivery took $((t1 - t0)) s, under 90" 'printf "%s" "$DOUT" | grep -q "^deliver: unknown: gh pr create" && [ $((t1 - t0)) -lt 90 ]'
grep -q 'SECONDS - t0' "$DELIVER" && ok "timed() reads \$SECONDS" || bad "timed clock" "no \$SECONDS"
# 19e. the log's last line for the PR has its current state: draft -> ready -> draft
dcase; dl; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 false"; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 true"
dokif "draft -> ready -> draft: the log's last PR line says draft" '[ "$(grep "^PR: " "$D/.claude/autopilot/log.md" | tail -n 1)" = "PR: https://github.com/o/r/pull/7 (draft)" ] && [ "$(grep -c "^PR: " "$D/.claude/autopilot/log.md")" = 3 ]'
# 19f. report written before delivery (stopping.md order): delivery's state wins; /pull/7 is not /pull/70
dcase; dl; env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" "$SH" "$REPO/scripts/autopilot-report.sh" "$D" >/dev/null 2>&1
dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 false"
dokif "report written before delivery, PR now ready: the report says ready, one line for the PR" 'grep -q "^https://github.com/o/r/pull/7 — ready" "$D/.claude/autopilot/report.md" && [ "$(grep -c "^https://github.com/o/r/pull/7 " "$D/.claude/autopilot/report.md")" = 1 ] && ! grep -q "^https://github.com/o/r/pull/7 (draft" "$D/.claude/autopilot/report.md"'
dcase; printf '\nSee also https://github.com/o/r/pull/70 for context.\n' >> "$D/.claude/autopilot/report.md"; dl
dokif "a report mentioning /pull/70 still gets /pull/7's line" 'grep -q "^https://github.com/o/r/pull/7 — draft" "$D/.claude/autopilot/report.md"'
# 19g. a ready PR's body does not say "opened as a draft"
dcase; dl FAKEGH_EXISTING="7 https://github.com/o/r/pull/7 false"
dokif "ready PR: the autopilot section does not call it a draft or ask to mark it ready" '[ -f "$GL.edit" ] && ! grep -q -i "as a draft\|mark it ready" "$GL.edit" && grep -q "Review it and merge it yourself" "$GL.edit"'
grep -q 'up to three' "$REPO/skills/autopilot/references/stopping.md" && grep -q 'gh pr create' "$REPO/skills/autopilot/references/stopping.md" \
  && ok "stopping.md: relay every tell user line; unknown covers gh pr create too" || bad "stopping.md relay" "missing"

# 20. review round 33e: the check runs on the repository's real objects, from the start the run recorded
snapf() {   # a dirty-tree start on a clone with remote-tracking refs: the snapshot commit under the start tag
  dcase; git -C "$D" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'; git -C "$D" fetch -q origin 2>/dev/null
  git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m "State before autopilot"
  git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1
  git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work; }
leaked() { git --git-dir="$O" log --all --format=%s 2>/dev/null | grep -q '^State before autopilot$'; }
snapf; git -C "$D" -c user.name=t -c user.email=t@t replace --graft "$(git -C "$D" rev-parse origin/main)" "$(git -C "$D" rev-parse autopilot-start-20261209-0100)"; dl
dokif "git replace --graft making origin's main a child of the snapshot: ignored, the snapshot is not published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours" && [ "$(obr)" = "refs/heads/main " ] && ! leaked'
snapf; git -C "$D" tag -f autopilot-start-20261209-0100 origin/main >/dev/null; dl
dokif "the start tag moved onto origin's main after the start: refused (tagsha= differs), nothing published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the start tag autopilot-start-20261209-0100 no longer points at the commit it marked" && [ "$(obr)" = "refs/heads/main " ] && ! leaked'
snapf; mkdir -p "$D/.git/info"; printf '%s %s\n' "$(git -C "$D" rev-parse origin/main)" "$(git -C "$D" rev-parse autopilot-start-20261209-0100)" > "$D/.git/info/grafts"; dl
dokif "a .git/info/grafts file: refused before any push" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: this repository has a grafts file" && [ "$(obr)" = "refs/heads/main " ] && ! leaked'
dcase; dl GIT_GRAFT_FILE="$C/g"
dokif "GIT_GRAFT_FILE in the environment: refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: GIT_GRAFT_FILE or GIT_REPLACE_REF_BASE is set" && [ "$(obr)" = "refs/heads/main " ]'
dcase; grep -v '^tagsha=' "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dskip "a run file without tagsha= (an older start): the start cannot be checked" "has no tagsha="
# a snapshot on a clone that is behind origin and does not fetch all branches: the fuller fetch command
dcase; git -C "$D" checkout -q main; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m localonly; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m "State before autopilot"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work
X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; git -C "$X" -c user.name=m -c user.email=m@m commit -q --allow-empty -m t; git -C "$X" push -q origin HEAD:main 2>/dev/null; dl
dokif "snapshot refusal on a behind clone without the branch refspec: the fuller fetch command, not plain --tags" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours.*behind origin: git fetch origin --tags .+refs/heads/\*:refs/remotes/origin/\*." && ! leaked'
# a tag on origin that points at a blob: not a commit, never "missing" once fetched
dcase; lonly; B="$(printf 'blob\n' | git --git-dir="$O" hash-object -w --stdin)"; git --git-dir="$O" tag blobtag "$B"
git -C "$D" fetch -q origin --tags '+refs/heads/*:refs/remotes/origin/*' 2>/dev/null; dl
dokif "an origin tag on a blob (fetched): not a commit, so not 'behind origin'; the honest refusal for the local commit" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on top of 1 commit(s) origin does not have" && ! printf "%s" "$DOUT" | grep -q "behind origin"'

# 21. review round 33f: the whole sequence through the real start script — a dirty start, a run commit, the start tag
#     moved onto main, a continued start with a new nonce — must not publish the snapshot; a clean continued run delivers
sd() {   # sd <nonce>: autopilot-start.sh on the project, as the plugin runs it
  SOUT="$(HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_CODE_SESSION_ID=dsess CLAUDE_PLUGIN_ROOT="" "$SH" "$REPO/scripts/autopilot-start.sh" "$D" --nonce "$1" 2>&1)"; }
fresh() {   # a project on main with its origin, no run yet (dcase's run branch, tag and run file removed)
  dcase; git -C "$D" checkout -q main; git -C "$D" branch -q -D autopilot/20261209-0100; git -C "$D" tag -d autopilot-start-20261209-0100 >/dev/null
  echo one > "$D/f.txt"; git -C "$D" add f.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m tracked; git -C "$D" push -q origin main 2>/dev/null
  rm -f "$D/.claude/autopilot/run"; mkdir -p "$DH/.claude/autopilot-projects"; printf 'project=%s\n' "$D/.claude/autopilot" > "$DH/.claude/autopilot-projects/known"; }
fresh; echo "MY PRIVATE WIP" > "$D/f.txt"; sd aaaaaaaa1111
STG="$(sed -n 's/^tag=//p' "$D/.claude/autopilot/run")"; T1="$(sed -n 's/^tagsha=//p' "$D/.claude/autopilot/run")"
echo w > "$D/w.txt"; git -C "$D" add w.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m work
git -C "$D" tag -f "$STG" main >/dev/null; sd bbbbbbbb2222
dokif "start script: the dirty start made a snapshot with the trailer, and the continued start kept tagsha= although the tag moved" '[ -n "$T1" ] && grep -qx "tagsha=$T1" "$D/.claude/autopilot/run" && grep -qx "flag=bb2222" "$D/.claude/autopilot/run" && git -C "$D" log --format=%B "$T1" -1 | grep -qx "Autopilot-Snapshot: yes"'
dl
dokif "dirty start, tag moved, continued start: refused, the private work is not published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: " && [ "$(obr)" = "refs/heads/main " ] && ! git --git-dir="$O" log --all --format=%s 2>/dev/null | grep -q "State before autopilot"'
sed "s/^tagsha=.*/tagsha=$(git -C "$D" rev-parse "$STG^{commit}")/" "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "...even when the run file is rewritten to the moved tag: the snapshot in what would be published refuses (no advice to publish it)" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch contains a start snapshot that is not this run.s own" && ! printf "%s" "$DOUT" | grep -q "gh pr create --draft --head" && [ "$(obr)" = "refs/heads/main " ]'
fresh; sd cccccccc3333; echo w > "$D/w.txt"; git -C "$D" add w.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m work; sd dddddddd4444; dl
dokif "a clean start, a run commit, a continued start: delivered" 'grep -q "^tagsha=" "$D/.claude/autopilot/run" && printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; git -C "$D" -c user.name=t -c user.email=t@t commit -q -m "My own subject" -m "Autopilot-Snapshot: yes"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1; git -C "$D" checkout -q autopilot/20261209-0100; git -C "$D" -c user.name=t -c user.email=t@t commit -q --allow-empty -m work; dl
dokif "a snapshot known only by its trailer: refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours" && [ "$(obr)" = "refs/heads/main " ]'
# 21b. an older run file (no tagsha=): exact commands; an invalid tagsha= is said as such; the doctor warns for a live run
dcase; grep -v '^tagsha=' "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "no tagsha=: the refusal gives the exact commands" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file has no tagsha=.*git push origin autopilot/20261209-0100, then gh pr create --draft --head autopilot/20261209-0100"'
: > "$D/.claude/autopilot/on"
DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" FAKEGH_LOG="$GL" PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
dokif "doctor, a live run without tagsha=: delivery will refuse it, said so (no promise of a PR)" 'printf "%s" "$DOUT" | grep -q "deliver=pr but runs here end without a pull request: the run in progress was started by an older autopilot" && ! printf "%s" "$DOUT" | grep -q "ok    deliver=pr:"'
dcase; sed 's/^tagsha=\(.......\).*/tagsha=\1/' "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "a short tagsha=: invalid, not 'moved'" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file.s tagsha= is invalid" && ! printf "%s" "$DOUT" | grep -q "was moved"'
dcase; dl GIT_GRAFT_FILE="$C/g"
dokif "GIT_GRAFT_FILE: the refusal says to unset it" 'printf "%s" "$DOUT" | grep -q "unset GIT_GRAFT_FILE GIT_REPLACE_REF_BASE"'

# 22. review round 33g
G() { git -c user.name=t -c user.email=t@t "$@"; }
OLD="@$(( $(date +%s) - 7200 )) +0000"   # a commit time two hours before the run
privb() {   # a local-only branch "private" with a commit made before the run, never pushed
  git -C "$D" branch -q private main; git -C "$D" checkout -q private; echo p > "$D/p.txt"; git -C "$D" add p.txt
  GIT_COMMITTER_DATE="$OLD" GIT_AUTHOR_DATE="$OLD" G -C "$D" commit -q -m "private unpushed work"; git -C "$D" checkout -q autopilot/20261209-0100; }
pleaked() { git --git-dir="$O" log --all --format=%s 2>/dev/null | grep -q "^private unpushed work$"; }
dcase; privb; G -C "$D" merge -q --no-edit private 2>/dev/null; dl
dokif "the run merged a local-only branch of the user's: refused, the branch and the commit named, repair by history, nothing published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has 1 commit(s) that origin does not have and that are also on your local branch private ($(git -C "$D" rev-parse private | cut -c1-10))" && printf "%s" "$DOUT" | grep -q "git reset --hard" && printf "%s" "$DOUT" | grep -q "a git revert does not help" && [ "$(obr)" = "refs/heads/main " ] && ! pleaked'
dcase; privb; git -C "$D" reset -q --hard private; G -C "$D" commit -q --allow-empty -m work-after-reset; dl
dokif "the run reset its branch to a local-only branch and committed: refused, nothing published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has 1 commit(s) that origin does not have and that are also on your local branch private" && [ "$(obr)" = "refs/heads/main " ] && ! pleaked'
dcase; git -C "$D" checkout -q --orphan elsewhere; G -C "$D" commit -q --allow-empty -m unrelated; git -C "$D" branch -f autopilot/20261209-0100 elsewhere; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "the run's branch no longer contains the start tag: refused, with the commands to rebuild or deliver" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the start tag autopilot-start-20261209-0100 is not on the run.s branch.*git rebase --onto autopilot-start-20261209-0100.*git push origin autopilot/20261209-0100" && [ "$(obr)" = "refs/heads/main " ]'
dcase; privb; G -C "$D" merge -q --no-edit private 2>/dev/null; git -C "$D" branch -q -D private; dl
dokif "the private branch merged and then deleted: the time rule still refuses, naming the clock as a possible cause" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has 1 commit(s) made before the run started that origin does not have.*committer date is off" && ! pleaked'
dcase; git -C "$D" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; GIT_COMMITTER_DATE="$OLD" GIT_AUTHOR_DATE="$OLD" G -C "$X" commit -q --allow-empty -m "teammate's older commit"; git -C "$X" push -q origin HEAD:main 2>/dev/null
git -C "$D" fetch -q origin 2>/dev/null; G -C "$D" merge -q --no-edit origin/main 2>/dev/null; dl
dokif "the run merged origin's main (an older teammate commit already on origin): delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; git -C "$D" checkout -q -b wt/lane1 autopilot/20261209-0100; echo l > "$D/lane.txt"; git -C "$D" add lane.txt; G -C "$D" commit -q -m "lane work"
git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" merge -q --no-ff --no-edit wt/lane1 2>/dev/null; dl
dokif "the run merged its own lane branch made during the run: delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
# another run's snapshot merged in: named as not this run's own, and no advice to publish it
dcase; git -C "$D" branch -q autopilot/20261101-0000 main; git -C "$D" checkout -q autopilot/20261101-0000; echo s > "$D/s.txt"; git -C "$D" add s.txt
G -C "$D" commit -q -m "State before autopilot" -m "Autopilot-Snapshot: yes"; git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" merge -q --no-edit autopilot/20261101-0000 2>/dev/null; dl
dokif "another run's snapshot merged in: refused as not this run's own, no advice to deliver it by hand" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch contains a start snapshot that is not this run.s own" && ! printf "%s" "$DOUT" | grep -q "uncommitted changes of yours" && ! printf "%s" "$DOUT" | grep -q "gh pr create --draft --head" && [ "$(obr)" = "refs/heads/main " ]'
# repository config that changes git log's output does not hide a snapshot
for kv in 'i18n.logOutputEncoding=UTF-16LE' 'grep.patternType=fixed' 'log.showSignature=true' 'format.pretty=oneline' 'trailer.separators=='; do
  dcase; git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; G -C "$D" commit -q -m "My own subject" -m "Autopilot-Snapshot: yes"
  git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1; git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" commit -q --allow-empty -m work
  git -C "$D" config i18n.logOutputEncoding UTF-16LE; git -C "$D" config "${kv%%=*}" "${kv#*=}"; dl
  dokif "repository config ${kv} (and UTF-16 log output): the snapshot is still found, refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours" && [ "$(obr)" = "refs/heads/main " ]'
done
# a snapshot far below the branch tip (no count cap)
dcase; git -C "$D" checkout -q main; echo dirty > "$D/base.txt"; git -C "$D" add base.txt; G -C "$D" commit -q -m "State before autopilot"
git -C "$D" tag -f autopilot-start-20261209-0100 >/dev/null; tsync; git -C "$D" branch -f autopilot/20261209-0100 main; git -C "$D" reset -q --hard HEAD~1
now="$(date +%s)"; { printf 'commit refs/heads/autopilot/20261209-0100\ncommitter t <t@t> %s +0000\ndata 1\nc\nfrom %s\n' "$now" "$(git -C "$D" rev-parse autopilot-start-20261209-0100)"
  i=1; while [ "$i" -lt 205 ]; do printf 'commit refs/heads/autopilot/20261209-0100\ncommitter t <t@t> %s +0000\ndata 1\nc\n' "$now"; i=$((i + 1)); done; } | git -C "$D" fast-import --quiet 2>/dev/null
dl
dokif "a snapshot 205 commits below the tip: still found, refused" '[ "$(git -C "$D" rev-list --count autopilot-start-20261209-0100..autopilot/20261209-0100)" = 205 ] && printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run started on uncommitted changes of yours"'
# an older run file: the advice works without origin/HEAD
dcase; grep -v '^tagsha=' "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "no tagsha=: the advice is git log ... --not --remotes=origin (no origin/HEAD needed)" 'printf "%s" "$DOUT" | grep -q "git fetch origin, then git log --oneline autopilot/20261209-0100 --not --remotes=origin" && ! printf "%s" "$DOUT" | grep -q "origin/HEAD"'
# the doctor reads deliver= as delivery does; its ok line promises no pull request
dcase; printf 'deliver = p r\n' > "$DH/.claude/autopilot.conf"
DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" CLAUDE_PROJECT_DIR="$D" FAKEGH_LOG="$GL" PATH="$DB:$PATH" AUTOPILOT_DELIVER_TEST_ORIGIN="$O" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$D" 2>&1)"
dokif "doctor: deliver = p r is pr, as delivery reads it; the ok line says the checks pass, not that runs end with a PR" 'printf "%s" "$DOUT" | grep -q "ok    deliver=pr: origin is o/r on GitHub and gh is logged in (delivery.s own checks pass; each run.s commits are checked at its end)" && ! printf "%s" "$DOUT" | grep -q "neither pr nor local"'
grep -q 'push --no-follow-tags --recurse-submodules=no origin "\$brsha:refs/heads/\$br"' "$DELIVER" && ok "the push sends the commit that was checked (resolved once), never the branch as it is at push time" || bad "push by sha" "not found"

# 23. review round 33h
# the user commits on their own branch during the run and the run merges it: refused (branch and worktree mode)
dcase; sleep 1; git -C "$D" checkout -q main; echo wip > "$D/wip.txt"; git -C "$D" add wip.txt; G -C "$D" commit -q -m "user wip during the run"
git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" merge -q --no-edit main 2>/dev/null; dl
dokif "branch mode: the user's commit on main made during the run, merged by the run: refused, main named" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has 1 commit(s) that origin does not have and that are also on your local branch main" && [ "$(obr)" = "refs/heads/main " ] && ! git --git-dir="$O" log --all --format=%s | grep -q "user wip"'
dcase; git -C "$D" checkout -q main; W="$C/wt"; git -C "$D" worktree add -q "$W" autopilot/20261209-0100 2>/dev/null
printf 'tag=autopilot-start-20261209-0100\nmode=worktree\nstarted=%s\n' "$(( $(date +%s) - 120 ))" > "$D/.claude/autopilot/run"; tsync
printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\nfrom=main\n' "$W" > "$D/.claude/autopilot/worktree"
echo wip > "$D/wip.txt"; git -C "$D" add wip.txt; G -C "$D" commit -q -m "user wip during the run"; G -C "$W" merge -q --no-edit main 2>/dev/null; dl
dokif "worktree mode: the user's commit in their checkout, merged by the run: refused" 'printf "%s" "$DOUT" | grep -q "also on your local branch main" && [ "$(obr)" = "refs/heads/main " ]'
# a cherry-pick of the user's local-only work: same patch-id, refused
dcase; git -C "$D" checkout -q -b ideas main; echo idea > "$D/idea.txt"; git -C "$D" add idea.txt; G -C "$D" commit -q -m "my idea"
git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" cherry-pick ideas >/dev/null 2>&1; dl
dokif "a cherry-pick of the user's local-only commit: refused by its patch-id" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s commit [0-9a-f]* makes the same change as your local commit [0-9a-f]* on ideas" && [ "$(obr)" = "refs/heads/main " ]'
# the run's own commit with an old committer date: refused, the clock named as a possible cause
dcase; echo r > "$D/r.txt"; git -C "$D" add r.txt; GIT_COMMITTER_DATE="$OLD" G -C "$D" commit -q -m "rebased with an old date"; dl
dokif "a run commit with an old committer date: refused, the committer date named, deliver-yourself commands given" 'printf "%s" "$DOUT" | grep -q "committer date is off.*git push origin autopilot/20261209-0100"'
# started= missing or in the future
dcase; grep -v '^started=' "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "no started=: refused with the deliver-yourself commands, never guessed from the tag" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file has no started=.*git push origin autopilot/20261209-0100" && [ "$(obr)" = "refs/heads/main " ]'
dcase; sed "s/^started=.*/started=$(( $(date +%s) + 86400 ))/" "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "started= in the future: refused, the clock named" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file.s started= is in the future.*clock"'
# the trailer counts only in the last paragraph; the foreign-snapshot message quotes the real subject
dcase; echo d > "$D/d.txt"; git -C "$D" add d.txt; G -C "$D" commit -q -m "docs: explain the snapshot trailer" -m "Start snapshots end with the line
Autopilot-Snapshot: yes
so delivery can find them." -m "Signed-off-by: t <t@t>"; dl
dokif "a commit that mentions the trailer in its body (not its trailer block): delivered" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
dcase; git -C "$D" branch -q other-run main; git -C "$D" checkout -q other-run; echo s > "$D/s2.txt"; git -C "$D" add s2.txt
G -C "$D" commit -q -m "Snapshot of my work" -m "Autopilot-Snapshot: yes"; git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" merge -q --no-edit other-run 2>/dev/null; git -C "$D" branch -q -D other-run; dl
dokif "another run's snapshot found by its trailer: the message quotes its real subject, no moved-tag talk" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch contains a start snapshot that is not this run.s own ([0-9a-f]*, \"Snapshot of my work\"" && ! printf "%s" "$DOUT" | grep -q "moved start tag"'
# the worktree record's path in another spelling of the same folder (Git Bash: C:/... for /tmp/...): the same folder
if command -v cygpath >/dev/null 2>&1; then
  dcase; git -C "$D" checkout -q main; W="$C/wt"; git -C "$D" worktree add -q "$W" autopilot/20261209-0100 2>/dev/null
  printf 'tag=autopilot-start-20261209-0100\nmode=worktree\n' > "$D/.claude/autopilot/run"; tsync
  printf 'worktree=%s\nbranch=autopilot/20261209-0100\nbase=autopilot-start-20261209-0100\nfrom=main\n' "$(cygpath -m "$W")" > "$D/.claude/autopilot/worktree"; dl
  dokif "worktree record written as $(cygpath -m "$W" | cut -c1-3)... for $W: the same repository (compared as files, not strings)" 'printf "%s" "$DOUT" | grep -q "^deliver: created "'
fi

# 24. review round 33i (test setup fills bare origins with fetch, never a push of its own)
seedo() { git --git-dir="$O" fetch -q "$1" "$2" 2>/dev/null; }   # seedo <repo> <refspec>: put commits on origin
userwip() { git -C "$D" checkout -q -b "$1" main; echo "$2" > "$D/$1.txt"; git -C "$D" add "$1.txt"; G -C "$D" commit -q -m "$2"; git -C "$D" checkout -q autopilot/20261209-0100; }
sleaked() { git --git-dir="$O" log --all --format=%s 2>/dev/null | grep -q "^user secret$"; }
# 1. a broken ref does not empty the user-work check (fail closed, or the ref dropped): the user's commit stays home
dcase; userwip secretb "user secret"; G -C "$D" merge -q --no-edit secretb 2>/dev/null
printf '1111111111111111111111111111111111111111\n' > "$D/.git/refs/heads/zz-broken"; dl
dokif "a broken ref next to the user's branch: the merged user commit is still refused, nothing published, no stray errors" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: " && ! printf "%s" "$DOUT" | grep -q "write error" && [ "$(obr)" = "refs/heads/main " ] && ! sleaked'
RG="$(command -v git)"; GF2="$ROOT/deliver-gitfail2"; mkdir -p "$GF2"
printf '#!/bin/sh\nfor a in "$@"; do case "$a" in --max-count=5000) echo "fatal: broken" >&2; exit 128 ;; esac; done\nexec "%s" "$@"\n' "$RG" > "$GF2/git"; chmod +x "$GF2/git"
dcase; userwip secretb "user secret"; G -C "$D" merge -q --no-edit secretb 2>/dev/null
DOUT="$(env HOME="$DH" CLAUDE_CONFIG_DIR="$DH/.claude" FAKEGH_LOG="$GL" PATH="$GF2:$DB:$PATH" CLAUDE_CODE_SESSION_ID=dsess AUTOPILOT_DELIVER_TEST_ORIGIN="$O" CLAUDE_CODE_ENTRYPOINT=cli "$SH" "$DELIVER" "$D" 2>&1)"; DCODE=$?
dokif "git failing inside the user-work check: fail closed (run git fsck), nothing published" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: could not check what the push would publish (git rev-list (your branches) failed.*git fsck" && [ "$(obr)" = "refs/heads/main " ] && ! sleaked'
# 2a. the user cherry-picked the run's commit into their own branch later: not a reason to refuse
dcase; git -C "$D" checkout -q main; GIT_COMMITTER_DATE="@$(( $(date +%s) + 60 )) +0000" G -C "$D" cherry-pick autopilot/20261209-0100 >/dev/null 2>&1; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "the user copied the run's commit into main afterwards (later committer time): delivered, the run's work is not called a copy" '[ "$(git -C "$D" rev-list --count autopilot-start-20261209-0100..main)" = 1 ] && printf "%s" "$DOUT" | grep -q "^deliver: created "'
# 2b. the user fast-forward merged the run's branch into main: said first, no reset advice
dcase; git -C "$D" checkout -q main; git -C "$D" merge -q --ff-only autopilot/20261209-0100; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "the user merged the run's branch into main: 'you merged the run's branch into main' first, no advice to cut the run's branch" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: your local branch main contains the run.s own commits.*you merged the run.s branch into it" && ! printf "%s" "$DOUT" | grep -q "take them out of the run.s history" && [ "$(obr)" = "refs/heads/main " ]'
# 3. behind origin: the identity and patch-id refusals lead with the fetch
dcase; seedo "$D" '+refs/heads/main:refs/heads/keep'; userwip secretb "user secret"; G -C "$D" merge -q --no-edit secretb 2>/dev/null
X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; G -C "$X" commit -q --allow-empty -m mate; seedo "$X" '+refs/heads/main:refs/heads/main'; dl
dokif "identity refusal on a clone behind origin: the fetch advice leads" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has 1 commit(s) that origin.s tips in this clone do not reach.*this clone is behind origin.*run git fetch origin --tags" && ! sleaked'
dcase; seedo "$D" '+refs/heads/main:refs/heads/keep'; git -C "$D" checkout -q -b ideas main; echo idea > "$D/idea.txt"; git -C "$D" add idea.txt; G -C "$D" commit -q -m "my idea"
git -C "$D" checkout -q autopilot/20261209-0100; GIT_COMMITTER_DATE="@$(( $(date +%s) + 60 )) +0000" G -C "$D" cherry-pick ideas >/dev/null 2>&1
X="$C/mate"; git clone -q -b main "$O" "$X" 2>/dev/null; G -C "$X" commit -q --allow-empty -m mate; seedo "$X" '+refs/heads/main:refs/heads/main'; dl
dokif "patch-id refusal on a clone behind origin: the fetch advice leads" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s commit [0-9a-f]* makes the same change as your local commit.*this clone is behind origin"'
# 4. a branch the run made itself under another name: the refusal says how to rename it
dcase; git -C "$D" checkout -q -b feat/x autopilot/20261209-0100; echo f > "$D/fx.txt"; git -C "$D" add fx.txt; G -C "$D" commit -q -m "run's feature"
git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" merge -q --no-ff --no-edit feat/x 2>/dev/null; dl
dokif "a branch the run made as feat/x: refused with the rename to a lane name" 'printf "%s" "$DOUT" | grep -q "git branch -m feat/x lane/x, then deliver again"'
# 5. the base guess ignores the run's lanes: a run from develop with a leftover lane/x goes into develop
dcase; git -C "$D" branch -q develop main; seedo "$D" '+refs/heads/develop:refs/heads/develop'; git -C "$D" branch -q lane/x main; git -C "$D" branch -q -D main; dl
dokif "start branch develop and a leftover lane/x: the pull request goes into develop" 'printf "%s" "$DOUT" | grep -q "^deliver: created " && grep -q -- "--base develop --head" "$GL"'
# 7 + 9. started= too long or implausibly early
dcase; sed "s/^started=.*/started=99999999999999999999/" "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "started= of 20 digits: 'not a time', no shell error" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file.s started= is not a time" && ! printf "%s" "$DOUT" | grep -q -i "integer expected\|bad number"'
dcase; sed "s/^started=.*/started=1/" "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "started=1 (would switch the time check off): refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file.s started= is more than a year before the start commit"'

# 25. review round 33j
# 1. the user's own pre-run commit, cherry-picked by the run, then amended or rebased by the user (new committer time,
#    same author time): still refused; the user's later copy of the run's commit (24.2a) still delivers
ideasold() { git -C "$D" checkout -q -b ideas main; echo SECRET > "$D/idea.txt"; git -C "$D" add idea.txt
  GIT_COMMITTER_DATE="$OLD" GIT_AUTHOR_DATE="$OLD" G -C "$D" commit -q -m "user secret"
  git -C "$D" checkout -q autopilot/20261209-0100; G -C "$D" cherry-pick ideas >/dev/null 2>&1; }
dcase; ideasold; git -C "$D" checkout -q ideas; GIT_COMMITTER_DATE="@$(( $(date +%s) + 120 )) +0000" G -C "$D" commit -q --amend --no-edit; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "the run cherry-picked the user's pre-run commit, the user then amended it (later committer time): refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s commit [0-9a-f]* makes the same change as your local commit" && [ "$(obr)" = "refs/heads/main " ] && ! sleaked'
dcase; ideasold; GIT_COMMITTER_DATE="@$(( $(date +%s) + 120 )) +0000" G -C "$D" rebase -q --force-rebase main ideas >/dev/null 2>&1; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "...or rebased it (git rebase --force-rebase): refused" '[ "$(git -C "$D" log -1 --format=%ct ideas)" -gt "$(git -C "$D" log -1 --format=%ct autopilot/20261209-0100)" ] && printf "%s" "$DOUT" | grep -q "makes the same change as your local commit" && ! sleaked'
# 2 + 3. merged-run message only when all shared commits are the run's first-parent commits; undo advice that works
dcase; git -C "$D" checkout -q main; git -C "$D" merge -q --ff-only autopilot/20261209-0100; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "merged-run message: the undo works on a checked-out branch (git switch + reset), no rename hint for main" 'printf "%s" "$DOUT" | grep -q "you merged the run.s branch into it.*git switch main, then git reset --hard" && ! printf "%s" "$DOUT" | grep -q "git branch -m main"'
dcase; userwip private "user secret"; G -C "$D" merge -q --no-edit private 2>/dev/null; git -C "$D" branch -q -D private
git -C "$D" checkout -q main; git -C "$D" merge -q --ff-only autopilot/20261209-0100; git -C "$D" checkout -q autopilot/20261209-0100; dl
dokif "the user's secret merged by the run, then the run merged into main: the generic refusal, the secret never called the run's" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has [0-9]* commit(s) that origin does not have and that are also on your local branch main" && ! printf "%s" "$DOUT" | grep -q "contains the run.s own commits" && ! sleaked'
# 4. a stash merged by the run: the stashed changes are the user's
dcase; git -C "$D" checkout -q main; echo stashed-secret > "$D/st.txt"; git -C "$D" add st.txt; git -C "$D" stash -q; git -C "$D" checkout -q autopilot/20261209-0100
G -C "$D" merge -q --no-edit "stash@{0}" 2>/dev/null; dl
dokif "the run merged a stash of the user's: refused, named as the stash" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run.s branch has [0-9]* commit(s) that origin does not have and that are also on your stash" && [ "$(obr)" = "refs/heads/main " ]'
# 5. the base guess wording names the lanes
grep -q "besides autopilot/\* and the run's lanes" "$DELIVER" && grep -q 'besides `autopilot/\*` and the run.s lanes' "$REPO/docs/guide.md" && ok "the base guess text names the lane prefixes (script and guide)" || bad "base guess wording" "still 'besides autopilot/*' alone"
# 7. started= well before the run's branch was created (its reflog): refused
dcase; sed "s/^started=.*/started=$(( $(date +%s) - 7200 ))/" "$D/.claude/autopilot/run" > "$D/r.t"; mv -f "$D/r.t" "$D/.claude/autopilot/run"; dl
dokif "started= two hours before the run's branch was created (reflog): refused" 'printf "%s" "$DOUT" | grep -q "^deliver: skipped: the run file.s started= is more than an hour before the run.s branch autopilot/20261209-0100 was created"'
