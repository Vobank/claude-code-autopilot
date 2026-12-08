#!/usr/bin/env bash
# claude-code-autopilot v2.3.0 — settle the run's identity file before the autopilot flag is deleted.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-settle.sh <project root>     (absolute path: the shell may be inside the run's worktree)
# Run by: the stop flow (/autopilot:stop step 1, the autopilot skill's Stopping step 1) right before it deletes
#         <project root>/.claude/autopilot/on. The Stop hook runs the same code (the settle block below) whenever it
#         switches autopilot off itself (panel or phone Stop, deadline, limits, spinning).
# Effect: see the settle block. Prints nothing, never prints the nonce, changes nothing in git; exits 0 (1 only for a
#         missing argument or a project root that is not a directory).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; bom=$'\xef\xbb\xbf'
# --- begin settle (identical in autopilot-stop.sh and autopilot-settle.sh; tests/run.sh compares them) ---
# settle <state folder>: settles the run file <state folder>/run while the flag <state folder>/on still exists — once the
# flag is gone, an earlier run's leftover run file could no longer be told from this run's (runid). The flag and the run
# file are read the way runid reads them (bounded, never through a link, CR and BOM stripped; the flag's LAST nonce=
# line, letters, digits, _ and - only, at least 8 characters, not the skill's example value; the run file's first
# flag= and stopped= lines). When the run file's flag= is the last 6 characters of that nonce, stopped=<that stamp> is
# appended (once: a file that already has it is left alone; after a newline if the last line lacked one), which the report and the doctor require of a stamped run
# file once the flag is gone. Otherwise — no flag= line, another stamp, or a stopped= line naming another stamp — the
# file is an earlier run's leftover (or not one the flows wrote) and is moved aside to run.stale-<epoch> (never over an
# existing name), so nothing after this trusts it; so is a run file of 16 lines or more (longer than runid reads). No run file, a linked one, no flag, or a flag without a usable nonce
# (older runs, the example value): nothing is changed. Builtins only, except one mv (and date on bash < 5) when a file
# is moved aside. No git.
settle() {
  local f="$1/run" fl="$1/on" ln i=0 fn="" rflag="" rstop="" ts dst n=0 nonl=0 big=0 rc=0 full=0
  { [ -f "$f" ] && [ ! -L "$f" ] && [ -f "$fl" ] && [ ! -L "$fl" ]; } || return 0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in nonce=*) fn="${ln#nonce=}" ;; esac
  done < "$fl"
  case "$fn" in *[!A-Za-z0-9_-]*) fn="" ;; esac
  { [ "${#fn}" -ge 8 ] && [ "$fn" != k3v9q2xw7m4p ]; } || return 0
  i=0
  {
    # the same reading as runid: at most 16 reads of up to 1024 characters (a longer line counts once per 1024)
    while [ "$i" -lt 16 ]; do
      rc=0; IFS= read -r -n 1024 ln || rc=1
      if [ "$rc" = 1 ]; then
        # end of file: a last line without its newline, or a full 1024-character read that was not followed by one
        { [ -n "$ln" ] || [ "$full" = 1 ]; } && nonl=1
        [ -n "$ln" ] || break
      fi
      full=0; [ "${#ln}" -ge 1024 ] && full=1
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        flag=*)    [ -z "$rflag" ] && rflag="${ln#flag=}" ;;
        stopped=*) [ -z "$rstop" ] && rstop="${ln#stopped=}" ;;
      esac
    done
    # 16 reads or more: stopped= would be line 17+, outside the window runid reads, so malformed (moved aside below)
    [ "$i" -ge 16 ] && big=1
  } < "$f"
  # a file that already carries this stamp's stopped= is settled, whatever its size: a second settle changes nothing
  [ -n "$rstop" ] && [ "$rstop" = "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && return 0
  if [ "$big" = 0 ] && [ -n "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && { [ -z "$rstop" ] || [ "$rstop" = "$rflag" ]; }; then
    if [ -z "$rstop" ]; then
      # a last line without its newline gets one first, so stopped= is a line of its own
      if [ "$nonl" = 1 ]; then { printf '\nstopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null
      else { printf 'stopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null; fi
    fi
    return 0
  fi
  ts="${EPOCHSECONDS:-}"; [ -n "$ts" ] || ts="$(date +%s)"
  dst="$1/run.stale-$ts"
  while [ -e "$dst" ] || [ -L "$dst" ]; do
    n=$((n + 1)); [ "$n" -le 99 ] || return 0
    dst="$1/run.stale-$ts-$n"
  done
  mv -f "$f" "$dst" 2>/dev/null
  return 0
}
# --- end settle ---

[ -n "${1:-}" ] || { echo "usage: autopilot-settle.sh <project root>" >&2; exit 1; }
p="${1//\\//}"   # a Windows path (C:\Users\...) works too
[ -d "$p" ] || { echo "autopilot-settle: no such directory: $1" >&2; exit 1; }
# A linked .claude or state folder is never the run's own (the hook ignores the run then too): leave it alone.
{ [ -L "$p/.claude" ] || [ -L "$p/.claude/autopilot" ]; } && exit 0
settle "$p/.claude/autopilot"
exit 0
