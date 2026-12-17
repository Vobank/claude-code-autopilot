#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — keep the run's log short: move what no step reads any more to archive.md.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-log-trim.sh [project root] [--keep N]
#         (default root: $CLAUDE_PROJECT_DIR, else the current directory; default N: 12)
# Run by: autopilot-start.sh after it writes this run's Run-start: marker, and by the skill whenever the log grows
#         past ~8 KB (SKILL.md section 4). Every compaction and every resumed session re-reads the log, so each
#         kilobyte of dead text is paid for again and again; trimming by hand cost the model a read and a rewrite.
# Moves:  1. the "Done" section's list items after the newest N (an item is a "- " or "* " line at the start of a
#            line plus the indented or non-list lines under it). The section is found by its heading, in English or
#            Russian, the same rule the review packet uses (autopilot-report.sh): "Done", "Сделано", "Выполнено",
#            "Готово" at the start of a "#" or "##" heading. A log in another language keeps its Done section.
#         2. the machine lines of earlier runs: "Run-start:", "Review-found:", "Lesson:", "Урок:" and
#            "Applied-lesson:" lines above the LAST "Run-start:" line. autopilot-lessons.sh reads only the lines after
#            the last marker, so these were already recorded (or can no longer be).
#         Nothing else is touched: goal, bar, plan, decisions (the phone app reads their D-n ids), waiting, stuck and
#         free notes stay word for word, in order (line endings come out as LF, as every autopilot script writes).
# Writes: appends the moved lines, under one dated heading, to .claude/autopilot/archive.md first; only then replaces
#         log.md by a fresh temporary file renamed into place (never through a link). If the archive cannot be
#         written the log is left as it was, so a failure never loses a line. Nothing to move: nothing is written.
# Prints: one line, "log-trim: ..." with what moved and the size before and after, and a hint when the log is still
#         over 8 KB (what is left is the model's own text to shorten).
# Safety: never reads or writes foreign state: a .claude/autopilot reached through a link, a log or archive that is a
#         link, or a state folder git tracks (it came with the repository) are refused. The log's text is moved,
#         never executed.
# Exit:   0 (also when there is nothing to do or no log); 1 with the reason on stderr for foreign state, a bad --keep
#         or a project root that is not a directory.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands (awk in the C locale: bytes, so any UTF-8 text passes unchanged),
#         Git Bash on Windows.

set -u
umask 077
die() { printf 'autopilot-log-trim: %s\n' "$1" >&2; exit 1; }

root="" keep=12
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) [ $# -ge 2 ] || die "--keep needs a number"; keep="$2"; shift 2 ;;
    --keep=*) keep="${1#--keep=}"; shift ;;
    -*) die "unknown option $1" ;;
    *) [ -z "$root" ] || die "one project root only"; root="$1"; shift ;;
  esac
done
case "$keep" in ''|*[!0-9]*) die "--keep wants a whole number, got '$keep'" ;; esac
[ "${#keep}" -le 4 ] || die "--keep is too large"
[ -n "$root" ] || root="${CLAUDE_PROJECT_DIR:-$PWD}"
[ -d "$root" ] || die "$root is not a directory"

# --- begin logpath (identical in the scripts that read the run's log; tests/run.sh compares them) ---
# logpath <project root> -> R: the run's log (#93). <root>/.autopilot/log.md when it exists (Claude Code protects
# .claude/, so the model writes its log there); else a run's older <root>/.claude/autopilot/log.md when that exists;
# else <root>/.autopilot/log.md (not there yet). A linked .autopilot is never used. Builtins only.
logpath() {
  local a="$1/.autopilot" o="$1/.claude/autopilot/log.md"
  R="$o"
  if [ ! -L "$a" ] && [ -f "$a/log.md" ] && [ ! -L "$a/log.md" ]; then R="$a/log.md"
  elif [ ! -L "$a" ] && [ ! -e "$o" ] && [ ! -L "$o" ]; then R="$a/log.md"; fi
}
# --- end logpath ---
d="$root/.claude/autopilot"; logpath "$root"; log="$R"; arch="${log%/*}/archive.md"   # the archive sits next to the log
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state, not trimmed"
[ -L "$log" ] && die "$log is a symbolic link: foreign state, not trimmed"
[ -L "$arch" ] && die "$arch is a symbolic link: foreign state, not trimmed"
[ -f "$log" ] || { echo "log-trim: no log, nothing to do"; exit 0; }
[ -e "$arch" ] && [ ! -f "$arch" ] && die "$arch is not a regular file"
if git --version >/dev/null 2>&1; then
  top="$(git -c core.fsmonitor=false --no-optional-locks -C "$root" rev-parse --show-toplevel 2>/dev/null)" || top=""
  if [ -n "$top" ] && [ -n "$(git -c core.fsmonitor=false --no-optional-locks -C "$root" ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ]; then
    die "git tracks files in $d: they came with the repository, not trimmed"
  fi
fi

before="$(wc -c < "$log" | tr -d ' ')"
tmp="$(mktemp "$d/.log-trim.XXXXXX")" || die "cannot create a temporary file in $d"
mv_="$tmp.moved"
trap 'rm -f "$tmp" "$mv_"' EXIT

# One pass over the log (it is small: the skill keeps it near 8 KB; a runaway one is still read whole, once).
# Output: the kept lines to $tmp, the moved lines to $mv_, and "<done items moved> <marker lines moved> <ru>" on stdout.
counts="$(LC_ALL=C awk -v keep="$keep" -v kept="$tmp" -v moved="$mv_" '
  function w(t, s,   L, c) { L = length(s); c = substr(t, L + 1, 1); return substr(t, 1, L) == s && (c == "" || index(" \t:(,.;-", c) > 0) }
  function any(t, list,   n, a, i) { n = split(list, a, "|"); for (i = 1; i <= n; i++) if (w(t, a[i])) return 1; return 0 }
  function mark(t) { return t ~ /^[-*[:space:]]*(Run-start|Review-found|Lesson|Applied-lesson|\320\243\321\200\320\276\320\272):/ }
  { L[NR] = $0; c = $0; sub(/\r$/, "", c); if (NR == 1 && substr(c, 1, 3) == "\357\273\277") c = substr(c, 4); C[NR] = c
    if (c ~ /^Run-start:/) last = NR }
  END {
    sec = ""; items = 0; dm = 0; mm = 0; ru = 0; cur = 0
    for (i = 1; i <= NR; i++) {
      c = C[i]
      if (c ~ /^##?[ \t]/) {
        t = c; sub(/^##?[ \t]+/, "", t)
        if (any(tolower(t), "done")) sec = "done"
        else if (any(t, "\320\241\320\264\320\265\320\273\320\260\320\275\320\276|\321\201\320\264\320\265\320\273\320\260\320\275\320\276|\320\222\321\213\320\277\320\276\320\273\320\275\320\265\320\275\320\276|\320\262\321\213\320\277\320\276\320\273\320\275\320\265\320\275\320\276|\320\223\320\276\321\202\320\276\320\262\320\276|\320\263\320\276\321\202\320\276\320\262\320\276")) { sec = "done"; ru = 1 }
        else sec = "other"
        if (t ~ /[\200-\377]/) ru = 1
        cur = 0; print L[i] > kept; continue
      }
      if (last && i < last && mark(c)) { print L[i] > moved; mm++; continue }
      if (sec == "done") {
        if (c ~ /^[-*][ \t]/) { items++; cur = (items > keep) }
        else if (c ~ /^[ \t]*$/) cur = 0
        if (cur) { print L[i] > moved; if (c ~ /^[-*][ \t]/) dm++; continue }
      }
      print L[i] > kept
    }
    printf "%d %d %d\n", dm, mm, ru
  }' "$log")" || die "could not read $log"
set -- $counts
dm="${1:-0}" mm="${2:-0}" ru="${3:-0}"

if [ "$dm" = 0 ] && [ "$mm" = 0 ]; then
  msg="log-trim: nothing to move ($before bytes)"
else
  if [ "$ru" = 1 ]; then hd="# Перенесено из журнала $(date '+%d.%m.%Y %H:%M')"; else hd="# Moved from the log $(date '+%Y-%m-%d %H:%M')"; fi
  # the archive first: if this fails the log keeps every line
  { [ ! -s "$arch" ] || [ -z "$(tail -c 1 "$arch")" ] || printf '\n'; printf '\n%s\n' "$hd"; cat "$mv_"; } >> "$arch" \
    || die "could not append to $arch: the log is unchanged"
  [ -L "$log" ] && die "$log became a symbolic link: not replaced (the moved lines are also in $arch)"
  mv -f "$tmp" "$log" || die "could not replace $log (the moved lines are also in $arch)"
  after="$(wc -c < "$log" | tr -d ' ')"
  msg="log-trim: moved $dm done item(s) and $mm old run line(s) to archive.md; log $before -> $after bytes"
  before="$after"
fi
[ "$before" -gt 8192 ] && msg="$msg; still over 8 KB: shorten the plan, waiting and decisions sections by hand"
printf '%s\n' "$msg"
exit 0
