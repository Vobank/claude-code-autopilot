#!/usr/bin/env bash
# Tests of scripts/autopilot-log-trim.sh. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO) or run alone.
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo "Log trim (scripts/autopilot-log-trim.sh)"
LT="$REPO/scripts/autopilot-log-trim.sh"
ltn=0
# ltcase: a fresh project with a log of 15 Done items (one with a continuation line), two earlier runs' marker lines
# and the current run's marker followed by its own lines; sets P, L, A
ltcase() {
  ltn=$((ltn + 1)); P="$ROOT/lt$ltn"; mkdir -p "$P/.claude/autopilot"; L="$P/.claude/autopilot/log.md"; A="$P/.claude/autopilot/archive.md"
  {
    printf '# Goal\nShip it.\n\n# Plan (most valuable first)\n- [ ] next thing\n\n# Done (newest first)\n'
    i=15; while [ "$i" -ge 1 ]; do printf -- '- item %s\n' "$i"; [ "$i" = 2 ] && printf '  more about item 2\n'; i=$((i - 1)); done
    printf '\n# Decisions to review\n- D-1: kept\n\n# Stuck\n'
    printf 'Run-start: autopilot-start-1 aaaaaa\nReview-found: docs\nLesson: [docs] old lesson text here\n'
    printf -- '- 08.12 a free note from the user\nRun-start: autopilot-start-2 bbbbbb\nReview-found: tests\n'
    printf 'Run-start: autopilot-start-2 cccccc\nReview-found: security\nLesson: [security] current lesson text\n'
  } > "$L"
}
ltrun() { OUT="$("${TEST_BASH:-bash}" "$LT" "$@" 2>"$ROOT/lt-err")"; CODE=$?; }

ltcase; ltrun "$P"
[ "$CODE" = 0 ] && grep -q 'moved 3 done item(s) and 5 old run line(s)' <<< "$OUT" && ok "trim reports what it moved" || bad "trim output" "$CODE $OUT $(cat "$ROOT/lt-err")"
{ grep -qx -- '- item 4' "$L" && ! grep -qx -- '- item 3' "$L" && ! grep -q 'more about item 2' "$L"; } \
  && ok "the newest 12 Done items stay; older ones (with their continuation lines) leave the log" || bad "done items kept" "$(cat "$L")"
{ grep -qx -- '- item 3' "$A" && grep -q 'more about item 2' "$A" && grep -qx 'Run-start: autopilot-start-1 aaaaaa' "$A" && grep -q 'old lesson text' "$A"; } \
  && ok "the moved lines are in archive.md" || bad "archive content" "$(cat "$A" 2>/dev/null)"
{ grep -qx 'Run-start: autopilot-start-2 cccccc' "$L" && grep -qx 'Review-found: security' "$L" && grep -q 'current lesson text' "$L" \
  && ! grep -q 'bbbbbb' "$L" && ! grep -qx 'Review-found: docs' "$L"; } \
  && ok "the current run's marker and every line after it stay; earlier runs' marker lines go" || bad "markers" "$(cat "$L")"
{ grep -q 'a free note from the user' "$L" && grep -qx -- '- D-1: kept' "$L" && grep -qxF -- '- [ ] next thing' "$L"; } \
  && ok "notes, decisions and the plan are untouched" || bad "other sections" "$(cat "$L")"
cp "$L" "$ROOT/lt-before"; ltrun "$P"
[ "$CODE" = 0 ] && grep -q 'nothing to move' <<< "$OUT" && cmp -s "$L" "$ROOT/lt-before" && ok "a second trim changes nothing" || bad "idempotent" "$OUT"

# Russian headings, --keep
ltcase; sed -i.bak 's/^# Done (newest first)$/# Сделано (последние)/' "$L"; rm -f "$L.bak"; ltrun "$P" --keep 5
grep -q 'moved 10 done item(s)' <<< "$OUT" && grep -q '^# Перенесено из журнала' "$A" && ok "a Russian Done heading is found; --keep 5; the archive heading is Russian" || bad "russian/keep" "$OUT"

# No Done heading this script knows (another language): only marker lines move
ltcase; sed -i.bak 's/^# Done (newest first)$/# Erledigt/' "$L"; rm -f "$L.bak"; ltrun "$P"
grep -q 'moved 0 done item(s) and 5 old run line(s)' <<< "$OUT" && grep -qx -- '- item 1' "$L" && ok "an unknown Done heading keeps its items; markers still move" || bad "unknown heading" "$OUT"

# "Not verified yet" / "Не проверено" stay word for word (a section the script does not know is never touched)
for hd in "Not verified yet" "Не проверено"; do
  # (split and joined, not ${txt/…/…}: bash 3.2 keeps the backslash of \# in a replacement)
  ltcase; txt="$(cat "$L")"; dh='# Decisions to review'
  txt="${txt%%"$dh"*}# $hd
- Windows path not run — no Windows box here — run tests/run.sh there
  more: the second line of that item

$dh${txt#*"$dh"}"; printf '%s\n' "$txt" > "$L"
  ltrun "$P"
  { [ "$CODE" = 0 ] && grep -qxF "# $hd" "$L" && grep -qxF -- '- Windows path not run — no Windows box here — run tests/run.sh there' "$L" \
    && grep -qxF '  more: the second line of that item' "$L" && ! grep -q 'Windows path' "$A"; } \
    && ok "trim keeps the \"$hd\" section word for word" || bad "unverified section kept ($hd)" "$CODE $(cat "$L")"
done

# Foreign state and bad input are refused; no log is not an error
ltcase; ln -s "$L" "$P/.claude/autopilot/archive.md" 2>/dev/null
if [ -L "$P/.claude/autopilot/archive.md" ]; then
  cp "$L" "$ROOT/lt-before"; ltrun "$P"
  [ "$CODE" = 1 ] && grep -q 'symbolic link' "$ROOT/lt-err" && cmp -s "$L" "$ROOT/lt-before" && ok "an archive that is a link is refused, the log untouched" || bad "archive link" "$CODE $(cat "$ROOT/lt-err")"
else
  ok "symbolic links unavailable here: link case skipped"
fi
ltcase; git -C "$P" init -q 2>/dev/null && git -C "$P" add .claude/autopilot/log.md && cp "$L" "$ROOT/lt-before"; ltrun "$P"
[ "$CODE" = 1 ] && grep -q 'git tracks' "$ROOT/lt-err" && cmp -s "$L" "$ROOT/lt-before" && ok "a state folder git tracks is refused" || bad "tracked state" "$CODE $(cat "$ROOT/lt-err")"
ltcase; ltrun "$P" --keep x; [ "$CODE" = 1 ] && ok "a bad --keep is refused" || bad "bad keep" "$CODE"
ltcase; rm -f "$L"; ltrun "$P"; [ "$CODE" = 0 ] && grep -q 'no log' <<< "$OUT" && ok "no log: nothing to do, exit 0" || bad "no log" "$CODE $OUT"

# The start script trims a continued run's log
ltcase; grep -q 'autopilot-log-trim.sh' "$REPO/scripts/autopilot-start.sh" && ok "the start script runs the trim" || bad "start wiring" "missing"

if [ "${standalone:-0}" = 1 ]; then echo "$pass passed, $fails failed"; [ "$fails" = 0 ]; fi
