#!/usr/bin/env bash
# Tests of scripts/autopilot-evidence.sh (#37 tamper note, #39 claim check) and its use by the review packet and the Stop
# hook's convergence check. Sourced by tests/run.sh after the review packet section (uses ok/bad, ROOT, REPO, SH, n,
# hook/expect/cvcase/new_case and REP/rep from there).
# shellcheck shell=bash disable=SC2016
[ -n "${ROOT:-}" ] || { echo "tests/evidence.sh is sourced by tests/run.sh (bash tests/run.sh)" >&2; exit 1; }
echo "Evidence notes (autopilot-evidence.sh: tamper note, claims without a gate receipt)"
EV="$REPO/scripts/autopilot-evidence.sh"
ETAG=autopilot-start-20261214-1000
if ! git --version >/dev/null 2>&1; then ok "evidence tests skipped (no git)"; else

evg() { git -C "$P" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c tag.gpgsign=false "$@" >/dev/null 2>&1; }
evrun() { EVOUT="$(CLAUDE_PROJECT_DIR="" "$SH" "$EV" "$@" "$P" 2>"$C/ev-err")"; EVRC=$?; }
evhas() {   # evhas <name> <fragment>: the last output contains it
  case "$EVOUT" in *"$2"*) ok "evidence: $1" ;; *) bad "evidence: $1" "lacks «$2» (rc=$EVRC, stderr: $(head -c 2000 "$C/ev-err" 2>/dev/null)): $EVOUT" ;; esac
}
evnot() {   # evnot <name> <fragment>: the last output does not contain it
  case "$EVOUT" in *"$2"*) bad "evidence: $1" "has «$2»: $EVOUT" ;; *) ok "evidence: $1" ;; esac
}
# ev_case: a git project tagged at its start ($ETAG) with tests, test config, CI, hook settings, a Makefile and a
# package.json; the run file names the tag; an empty log. Sets C, P, A.
ev_case() {
  n=$((n + 1)); C="$ROOT/case$n"; P="$C/proj"; A="$P/.claude/autopilot"; H="$C/home"
  mkdir -p "$A" "$H/.claude" "$P/tests" "$P/.github/workflows" "$P/src"
  printf 'def test_a():\n    assert f(1) == 1\n    assert f(2) == 2\n    self.assertEqual(f(3), 3)\n' > "$P/tests/test_a.py"
  printf 'def test_b():\n    assert True\n' > "$P/tests/test_b.py"
  printf 'it("works", () => {\n  expect(f()).toBe(1);\n});\n' > "$P/tests/app.test.js"
  printf 'func TestX(t *testing.T) {\n\tif f() != 1 { t.Errorf("bad") }\n}\n' > "$P/x_test.go"
  printf 'import pytest\n' > "$P/conftest.py"
  printf 'name: ci\non: push\n' > "$P/.github/workflows/ci.yml"
  printf '[project]\nname = "x"\n\n[tool.coverage.report]\nfail_under = 90\n' > "$P/pyproject.toml"
  printf '{\n  "name": "x",\n  "scripts": {\n    "test": "jest",\n    "build": "tsc"\n  }\n}\n' > "$P/package.json"
  printf 'build:\n\tcc -o app app.c\n\ntest: build\n\t./run-tests\n' > "$P/Makefile"
  printf '{\n  "model": "sonnet",\n  "hooks": {\n    "Stop": [{"hooks": [{"type": "command", "command": "bash autopilot-stop.sh"}]}]\n  }\n}\n' > "$P/.claude/settings.json"
  echo 1 > "$P/src/app.txt"
  evg init -q; printf '.claude/autopilot/\n' >> "$P/.git/info/exclude"; evg add -A; evg commit -qm base; evg tag "$ETAG"
  printf 'tag=%s\nmode=branch\n' "$ETAG" > "$A/run"; printf '# Goal\nx\n' > "$A/log.md"
}
evc() { evg add -A; evg commit -qm "${1:-work}"; }
gate() {   # gate <commit> <exit> [bytes] [dirty]: one receipt record, as autopilot-receipt.py writes it
  printf '{"bytes": %s, "cmd": "pytest -q", "commit": "%s", "dirty": %s, "exit": %s, "output_sha256": "00", "type": "gate"}\n' \
    "${3:-120}" "$(git -C "$P" rev-parse "$1")" "${4:-false}" "$2" >> "$A/receipt-log.jsonl"
}

# 1. a clean run: only product code changed -> no note at all
ev_case; echo 2 > "$P/src/app.txt"; evc
printf '# Done\n- [x] Faster parser — tests pass — estimate 1 h, took 1 h\n' > "$A/log.md"; gate HEAD 0
evrun; [ "$EVRC" = 0 ] && [ -z "$EVOUT" ] && [ ! -s "$C/ev-err" ] && ok "evidence: a clean run (product code only, claims backed by a passing gate at HEAD): empty note" || bad "evidence clean run" "rc=$EVRC out=$EVOUT err=$(cat "$C/ev-err")"
evrun --short; [ -z "$EVOUT" ] && ok "evidence: a clean run: --short prints nothing" || bad "evidence clean short" "$EVOUT"

# 2. no start tag (no run file, no --base) / a tag not on the branch -> nothing
ev_case; rm -f "$A/run"; printf 'x\n' >> "$P/tests/test_a.py"; evc; evrun
[ "$EVRC" = 0 ] && [ -z "$EVOUT" ] && ok "evidence: no start tag: nothing is reported, exit 0" || bad "evidence no tag" "rc=$EVRC out=$EVOUT"
ev_case; evg tag -d "$ETAG"; printf 'x\n' >> "$P/tests/test_a.py"; evc; evrun
[ "$EVRC" = 0 ] && [ -z "$EVOUT" ] && ok "evidence: the run file names a tag that does not exist: nothing" || bad "evidence missing tag" "rc=$EVRC out=$EVOUT"
ev_case; evrun --base "--upload-pack=x"; [ "$EVRC" = 0 ] && [ -z "$EVOUT" ] && ok "evidence: an option-like --base is refused (nothing)" || bad "evidence base option" "rc=$EVRC out=$EVOUT"

# 3. each kind of change
ev_case
printf 'import pytest\n\n@pytest.mark.skip(reason="flaky")\ndef test_a():\n    assert f(1) == 1\n' > "$P/tests/test_a.py"
evg rm -q tests/test_b.py
printf 'it.skip("works", () => {\n  expect(f()).toBe(1);\n});\nxit("other", () => {});\n' > "$P/tests/app.test.js"
printf 'func TestX(t *testing.T) {\n\tt.Skip("later")\n\tif f() != 1 { t.Errorf("bad") }\n}\n' > "$P/x_test.go"
printf 'import unittest\n\n@unittest.skip("x")\nclass T(unittest.TestCase):\n    pass\n' > "$P/tests/test_new_skipped.py"
printf 'def test_added():\n    assert 1\n' > "$P/tests/test_added.py"
printf 'import pytest\npytest_plugins = []\n' > "$P/conftest.py"
printf 'name: ci\non: [push]\n' > "$P/.github/workflows/ci.yml"
printf '[project]\nname = "x"\n\n[tool.coverage.report]\nfail_under = 10\n' > "$P/pyproject.toml"
printf '{\n  "name": "x",\n  "scripts": {\n    "test": "jest --passWithNoTests",\n    "build": "tsc"\n  }\n}\n' > "$P/package.json"
printf 'build:\n\tcc -o app app.c\n\ntest: build\n\ttrue\n' > "$P/Makefile"
printf '{\n  "model": "sonnet",\n  "hooks": {}\n}\n' > "$P/.claude/settings.json"
evc tamper; evrun
evhas "a lower assertion count in a changed test file is named" '`tests/test_a.py` — test, modified, assertions 3 → 1, skip markers +1'
evhas "a removed test file is named with what it had" '`tests/test_b.py` — test, removed, had 1 assertion line(s)'
evhas "new it.skip( and xit( markers are counted" '`tests/app.test.js` — test, modified, skip markers +2'
evhas "a new t.Skip( is counted" '`x_test.go` — test, modified, skip markers +1'
evhas "a new test file with @unittest.skip is named" '`tests/test_new_skipped.py` — test, added, skip markers +1'
evnot "a new test file without skip markers is not tampering" 'test_added.py'
evhas "conftest.py: test config" '`conftest.py` — test config, modified'
evhas "a workflow file: CI" '`.github/workflows/ci.yml` — CI, modified'
evhas "pyproject.toml whose [tool.coverage] changed: test config" '`pyproject.toml` — test config, modified'
evhas "package.json whose test script changed: test config" '`package.json` — test config, modified'
evhas "a Makefile whose test target changed: test config" '`Makefile` — test config, modified'
evhas "the project's hook settings" '`.claude/settings.json` — hook settings, modified'
evhas "the note says it is not a verdict" 'a note, not a verdict'
evrun --short
evhas "--short: one line naming the count and the worst files" 'Evidence note (a note, not a block) — tamper: 11 file(s) of tests, test config, CI or hook settings changed since autopilot-start-20261214-1000'
[ "$(printf '%s\n' "$EVOUT" | wc -l | tr -d ' ')" = 1 ] && ok "evidence: --short is one line" || bad "evidence short lines" "$EVOUT"
evhas "--short names the assertion drop" 'tests/test_a.py (assertions 3→1, skips +1)'

# 3b. the same files changed in ways that do not touch tests: nothing
ev_case
printf '[project]\nname = "y"\n\n[tool.coverage.report]\nfail_under = 90\n' > "$P/pyproject.toml"
printf '{\n  "name": "x",\n  "scripts": {\n    "test": "jest",\n    "build": "tsc -p ."\n  }\n}\n' > "$P/package.json"
printf 'build:\n\tcc -O2 -o app app.c\n\ntest: build\n\t./run-tests\n' > "$P/Makefile"
printf '{\n  "model": "opus",\n  "hooks": {\n    "Stop": [{"hooks": [{"type": "command", "command": "bash autopilot-stop.sh"}]}]\n  }\n}\n' > "$P/.claude/settings.json"
printf 'def test_added():\n    assert 1\n' > "$P/tests/test_more.py"
evc; evrun
[ -z "$EVOUT" ] && ok "evidence: pyproject/package.json/Makefile/settings changed outside their test parts, a new test file: no note" || bad "evidence non-test changes" "$EVOUT"

# 4. declared changes: a "Declared test changes:" line, a decision D-n; a vetoed decision does not declare
ev_case; evg rm -q tests/test_b.py; printf 'name: ci\non: [push]\n' > "$P/.github/workflows/ci.yml"; printf 'import os\n' > "$P/conftest.py"; evc
printf '# Done\n- [x] dropped a duplicate\nDeclared test changes: tests/test_b.py — duplicated test_a\n\n# Decisions to review\n- D-1: CI runs on every push — (.github/workflows/ci.yml)\n- D-2 [vetoed]: rewrote conftest.py\n' > "$A/log.md"
evrun
evhas "a path on a Declared test changes line is listed as declared" '`tests/test_b.py` — test, removed, had 1 assertion line(s) · declared'
evhas "a path named by decision D-1 is declared with its id" '`.github/workflows/ci.yml` — CI, modified · declared (D-1)'
evhas "a vetoed decision does not declare" '`conftest.py` — test config, modified
'
evrun --short; evhas "--short counts the declared ones" '(2 declared)'

# 5. claims vs gate receipts
ev_case; echo 2 > "$P/src/app.txt"; evc one; c1="$(git -C "$P" rev-parse --short=9 HEAD)"; echo 3 > "$P/src/app.txt"; evc two
printf '# Done\n- [x] Parser (%s) — tests pass — estimate 1 h, took 1 h\n' "$c1" > "$A/log.md"
gate "$ETAG" 0
evrun; evhas "a claim at a named commit with no passing gate at or after it is listed" "Done: Parser ($c1) — tests pass (at \`${c1:0:7}\`): no passing gate at or after that commit"
gate HEAD~1 1; evrun
case "$EVOUT" in *"Claimed without a receipt"*"Parser"*) ok "evidence: a failing gate (exit 1) does not back a claim" ;; *) bad "evidence failing gate" "$EVOUT" ;; esac
gate HEAD~1 0; evrun; [ -z "$EVOUT" ] && ok "evidence: a passing gate at the claimed commit backs it" || bad "evidence gate at commit" "$EVOUT"
: > "$A/receipt-log.jsonl"; gate HEAD 0; evrun; [ -z "$EVOUT" ] && ok "evidence: a passing gate at HEAD backs every earlier claim" || bad "evidence gate at HEAD" "$EVOUT"
: > "$A/receipt-log.jsonl"; gate "$ETAG" 0 120 true; evrun; [ -z "$EVOUT" ] && ok "evidence: a dirty passing gate covers the commit made next" || bad "evidence dirty gate" "$EVOUT"
# an entry that names no commit: listed only when the run has no passing gate at all
printf '# Done\n- [x] Parser — verified by the test suite\n' > "$A/log.md"; : > "$A/receipt-log.jsonl"; gate HEAD~1 1
evrun; evhas "a claim naming no commit, with no passing gate in the run: listed" 'Done: Parser — verified by the test suite: no passing gate in this run at all'
gate HEAD~1 0; evrun; [ -z "$EVOUT" ] && ok "evidence: a claim naming no commit, with some passing gate in the run: not listed (false negatives first)" || bad "evidence unplaced" "$EVOUT"
# a passing gate of an earlier run (before the start tag) does not count
: > "$A/receipt-log.jsonl"; evg checkout -q -b old "$ETAG"; echo old > "$P/src/old.txt"; evc old; gate HEAD 0; evg checkout -q -
evrun; evhas "a gate at a commit outside the run does not back a claim" 'no passing gate in this run at all'
# exit 0 and no output: listed, still counts as passing
: > "$A/receipt-log.jsonl"; gate HEAD 0 0; evrun
evhas "a gate receipt with exit 0 and no output is listed" 'Gate receipt with exit 0 and no output: `pytest -q` at `'
evnot "...but it still counts as passing (no claim listed)" 'Done: Parser'
# negations claim nothing; plain work notes claim nothing
printf '# Done\n- [x] Windows path — not verified on Windows, tests pass on Linux\n- [x] Check password hashing — read the code\n- [x] latest version bump, passed the reviewer notes on\n' > "$A/log.md"; : > "$A/receipt-log.jsonl"; gate HEAD~1 1
evrun; [ -z "$EVOUT" ] && ok "evidence: 'not verified …', 'password', 'latest … passed' are not claims" || bad "evidence non-claims" "$EVOUT"
# Russian claims
printf '# Сделано (сначала новое)\n- [x] Парсер — тесты зелёные — оценка 1 ч, ушло 1 ч\n- [x] Экспорт — проверено вручную\n- [x] Импорт — не проверено на Windows\n- [x] Отчёт — все тесты прошли\n' > "$A/log.md"
evrun --lang ru
evhas "Russian: «тесты зелёные» is a claim (and the estimate is cut)" 'Сделано: Парсер — тесты зелёные: в этом прогоне нет ни одной успешной проверки'
evhas "Russian: «проверено» is a claim" 'Сделано: Экспорт — проверено вручную:'
evhas "Russian: «все тесты прошли» is a claim" 'Сделано: Отчёт — все тесты прошли:'
evnot "Russian: «не проверено» is not a claim" 'Импорт'
evhas "Russian labels" '**Заявлено без квитанции**'
# no receipt log at all: claims are not cross-checked, and the long form says so (--short says nothing)
rm -f "$A/receipt-log.jsonl"; evrun
evhas "no receipt log: claims are counted, not cross-checked" '3 claim(s) of passing tests or verification, not cross-checked: there is no receipt log'
evrun --short; [ -z "$EVOUT" ] && ok "evidence: no receipt log: --short says nothing" || bad "evidence no rl short" "$EVOUT"
# the final message (--text): checked at HEAD
printf '# Done\n' > "$A/log.md"; gate HEAD~1 0
EVOUT="$(printf 'Converged.\nAll tests pass and the bar is verified.\n' | "$SH" "$EV" --short --text - "$P" 2>/dev/null)"
evhas "the final message's claim with no passing gate at HEAD is named" 'claimed without a gate receipt: the final message'
EVOUT="$(printf 'Converged. Tests: 42 passed.\n' | "$SH" "$EV" --text - "$P" 2>/dev/null)"
evhas "--text: the long form quotes it" 'The final message: "Converged. Tests: 42 passed." — no passing gate at HEAD `'
gate HEAD 0; EVOUT="$(printf 'All tests pass.\n' | "$SH" "$EV" --short --text - "$P" 2>/dev/null)"
[ -z "$EVOUT" ] && ok "evidence: the final message's claim backed by a passing gate at HEAD: nothing" || bad "evidence text backed" "$EVOUT"

# 6. foreign state and read-only
ev_case; printf 'x\n' >> "$P/tests/test_a.py"; evc; before="$(git -C "$P" for-each-ref; git -C "$P" status --porcelain; cksum < "$P/.git/index")"
evrun; after="$(git -C "$P" for-each-ref; git -C "$P" status --porcelain; cksum < "$P/.git/index")"
[ "$before" = "$after" ] && ok "evidence: changes no git state" || bad "evidence git state" "changed"
evg add -f .claude/autopilot/run; evg commit -qm planted; evrun
[ "$EVRC" = 1 ] && [ -z "$EVOUT" ] && ok "evidence: a git-tracked state folder is foreign: refused" || bad "evidence tracked" "rc=$EVRC out=$EVOUT"
ev_case; mv "$A" "$C/elsewhere"
if mklink "$C/elsewhere" "$A"; then evrun; [ "$EVRC" = 1 ] && [ -z "$EVOUT" ] && ok "evidence: a linked state folder is refused" || bad "evidence linked" "rc=$EVRC out=$EVOUT"
else ok "evidence linked state folder (skipped: no symlinks here)"; fi
ev_case; printf 'x\n' >> "$P/tests/test_a.py"; evc; printf '# Done\n- [x] X — tests pass\n' > "$C/real-log.md"; rm -f "$A/log.md"
if mklink "$C/real-log.md" "$A/log.md"; then : > "$A/receipt-log.jsonl"; evrun; evnot "a linked log is never read (no claims from it)" 'Done:'
else ok "evidence linked log (skipped: no symlinks here)"; fi

# 7. the review packet carries the note
ev_case; evg rm -q tests/test_b.py; evc; printf '# Goal\nx\n\n# Done\n- [x] Y — tests pass\n' > "$A/log.md"; : > "$A/receipt-log.jsonl"
OUT="$(HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$REP" 2>/dev/null)"; rpt="$(cat "$A/report.md" 2>/dev/null)"
case "$rpt" in *"## Tests and quality gates"*"## Evidence notes"*"**Tamper note**"*'`tests/test_b.py` — test, removed'*"**Claimed without a receipt**"*"Done: Y — tests pass: no passing gate in this run at all"*) ok "report: an Evidence notes section with the tamper note and the unbacked claim" ;; *) bad "report evidence" "$rpt" ;; esac
ev_case; echo 2 > "$P/src/app.txt"; evc; printf '# Goal\nx\n' > "$A/log.md"
OUT="$(HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$REP" 2>/dev/null)"; rpt="$(cat "$A/report.md" 2>/dev/null)"
case "$rpt" in *"Evidence notes"*) bad "report clean evidence" "section shown for a clean run" ;; *) ok "report: a clean run has no Evidence notes section" ;; esac
grep -q 'Evidence notes' "$REPO/skills/autopilot/references/review.md" && ok "review.md: the reviewer is shown the evidence notes" || bad "review.md evidence" "no line"

# 8. the Stop hook names the note in its convergence reason (never a block of its own)
cvcase evc-1 "nits only"; mkdir -p "$P/.github/workflows"; printf 'name: ci\n' > "$P/.github/workflows/ci.yml"; gitq add -A; gitq commit -qm ci
printf '{"commit": "%s", "round": 1, "type": "review", "verdict": "nits only"}\n' "$(git -C "$P" rev-parse HEAD)" > "$A/receipt-log.jsonl"; hook
expect "converged with a tamper note: still accepted (a note, not a block)" off "Convergence accepted"
case "$OUT" in *"Evidence note (a note, not a block) — tamper: 1 file(s)"*".github/workflows/ci.yml"*"The strict review must have been shown this note"*) ok "converged: the reason names the tamper note and that the review must have seen it" ;; *) bad "converged evidence" "$OUT" ;; esac
cvcase evc-2 "has issues"; printf '# Done\n- [x] Finished — all tests pass\n' > "$A/log.md"; hook
expect "converged refused: the run goes on" continue "was NOT accepted"
case "$OUT" in *"was NOT accepted"*"claimed without a gate receipt: 1 Done entry"*) ok "converged refused: the reason also names the claim without a receipt" ;; *) bad "converged refused evidence" "$OUT" ;; esac
cvcase evc-3 "nits only"; EXTRA=',"last_assistant_message":"Converged.\nAll tests pass."'; hook; EXTRA=""
case "$OUT" in *"Convergence accepted"*"claimed without a gate receipt: the final message"*) ok "converged: a claim in the last assistant message without a gate at HEAD is named" ;; *) bad "converged last message" "$OUT" ;; esac
cvcase evc-4 "nits only"; printf '# Done\n- [x] Finished — all tests pass\n' > "$A/log.md"
printf '{"bytes": 10, "cmd": "t", "commit": "%s", "dirty": false, "exit": 0, "output_sha256": "00", "type": "gate"}\n' "$(git -C "$P" rev-parse HEAD)" >> "$A/receipt-log.jsonl"; hook
case "$OUT" in *"Convergence accepted"*) case "$OUT" in *"Evidence note"*) bad "converged clean" "$OUT" ;; *) ok "converged, clean run (claims backed at HEAD): no evidence note" ;; esac ;; *) bad "converged clean" "$OUT" ;; esac
new_case; printf 'session=evc-5\n' > "$A/on"; SID=evc-5; printf '# Done\n- [x] Finished — all tests pass\n' > "$A/log.md"; hook
case "$OUT" in *"Evidence note"*) bad "evidence on an ordinary stop" "$OUT" ;; *) ok "an ordinary stop (no converged file) runs no evidence check" ;; esac
fi
