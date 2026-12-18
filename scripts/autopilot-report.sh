#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — review packet: writes <project>/.claude/autopilot/report.md from the log and git and
# prints its path.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-report.sh [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
# Reads:  .claude/autopilot/{log.md,archive.md,canary.tsv,receipt-log.jsonl,pr,.denials,.loop}; <config>/autopilot-usage and <config>/autopilot.conf (lang=; else the
#         [autopilot] section of <config>/vobank.conf);
#         the bar's verified/claimed status and gap through `autopilot-verify-bar.sh --status` next to this script (it
#         reads .claude/autopilot/bar-status and runs no check); the processes the run left running through
#         `autopilot-procs.sh list` next to this script (reads .claude/autopilot/procs and the process list; stops nothing);
#         the evidence notes through `autopilot-evidence.sh` next to this script (read-only: the tamper note — tests,
#         test config, CI and hook settings changed since the start tag — and Done claims of passing tests without a
#         gate receipt in .claude/autopilot/receipt-log.jsonl; #37, #39);
#         git: the run's start tag (tag= of .claude/autopilot/run when it is on HEAD, else the newest autopilot-start-*
#         tag on HEAD), the commits since it, diff totals, uncommitted tracked changes; wall time from the run's start
#         (its run file's tag, else that newest tag). When the run file says mode=worktree — or, with no run file (a run
#         started before run files existed), under isolation=worktree with a record (.claude/autopilot/worktree) — the
#         run's branch and worktree instead of HEAD, plus how to review, merge and clean up (never done here); the record
#         is the run's only when its base= is the run file's tag. Then nothing is read from HEAD and no reset is
#         suggested, even when the branch is gone (merged or deleted). Otherwise a leftover record is ignored. A reset
#         (`git reset --hard <tag>`) is suggested only when HEAD is on the run's own branch (with a run file: the branch
#         autopilot/<ts> of its tag autopilot-start-<ts>, and the tag is that one; without: any autopilot/* branch) and
#         no record (worktree, worktree.done-*) names the tag as base=: a worktree run's tag sits on the user's own
#         branch. Printed commands single-quote paths.
# Writes: only .claude/autopilot/report.md (a fresh temporary file renamed into place: never through a link).
# Safety: never pushes, commits, tags, checks out or resets. Git is only read (--no-optional-locks, core.fsmonitor
#         off, no external diff or textconv) and never over a home-directory or filesystem-root repository. The log's
#         text is copied, never executed. <config> = $CLAUDE_CONFIG_DIR or ~/.claude.
# Exit:   0 and the report's path on stdout; 1 with the reason on stderr when there is no log or the state folder is
#         foreign (a link, or tracked by git: it came with the repository).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

nl=$'\n'; tab=$'\t'; cr=$'\r'; bom=$'\xef\xbb\xbf'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
# confcat: the effective autopilot.conf, one setting per line: autopilot.conf itself (a link is followed, as before),
# then the [autopilot] section of the family profile <config>/vobank.conf as key=value lines for the known keys
# autopilot.conf does not set. autopilot.conf wins in meaning too: the profile's schedule counts only when autopilot.conf
# sets none of five_hour_limit, weekly_limit and schedule. The profile is read as fresh-web and arms read theirs
# (vobank_conf.py, configparser): a file that does not parse (a line before any section, a header without "]" or empty,
# a line without = or :, an empty key) or is a link, over 64 KiB or in a relative CLAUDE_CONFIG_DIR is ignored as a
# whole; section names in any case; keys lower-cased, "-" as "_"; # and ; comments, also indented; a line indented deeper
# than its key continues the value, which drops the key (a line break in a value is refused); quotes stripped; the last
# value of a key wins. Every autopilot key can loosen a limit or a guard, so on POSIX the section counts only when the
# file and its folder are the user's own and not group- or world-writable (Windows has no cheap check).
confcat() {   # confcat [config folder, default $cfgdir] [autopilot.conf path, default <folder>/autopilot.conf] [only: the profile's lines]
  local cd="${1:-$cfgdir}" ln k val h t sec=0 last="" ki=-1 ind=0 have=" " size=0 out="" cr=$'\r' bom=$'\xef\xbb\xbf' nl=$'\n'
  local f="${2:-$cd/autopilot.conf}" v="$cd/vobank.conf" limits=0 LC_ALL=C
  local up=ABCDEFGHIJKLMNOPQRSTUVWXYZ lo=abcdefghijklmnopqrstuvwxyz
  local known=" five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes sign pace pace_keepwarm deliver loop_nudge "
  if [ -f "$f" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      [ "${3:-}" = only ] || printf '%s\n' "$ln"
      ln="${ln#"$bom"}"; ln="${ln%%#*}"; k="${ln%%=*}"; k="${k//[[:space:]]/}"
      case "$ln" in *=*) [ -n "$k" ] && have="$have$k " ;; esac
    done < "$f"
  fi
  case "$cd" in /*|[A-Za-z]:[/\\]*) ;; *) return 0 ;; esac   # a relative config folder: no profile (it may be a repository)
  [ -f "$v" ] && [ ! -L "$v" ] || return 0
  case "${OSTYPE:-}" in msys*|cygwin*|win*) ;; *)
    t="$(find -H "$v" "$cd/." -maxdepth 0 \( ! -uid "${EUID:-x}" -o -perm -020 -o -perm -002 \) 2>/dev/null)" || return 0
    [ -z "$t" ] || return 0 ;;
  esac
  case " $have " in *" five_hour_limit "*|*" weekly_limit "*|*" schedule "*) limits=1 ;; esac
  while IFS= read -r -n 65537 ln || [ -n "$ln" ]; do   # -n: a huge one-line file is not read whole before it is refused
    size=$((size + ${#ln} + 1)); [ "$size" -le 65537 ] || return 0   # bytes (LC_ALL=C): over 64 KiB, ignored as a whole
    ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    t="${ln#"${ln%%[![:space:]]*}"}"; ind=$(( ${#ln} - ${#t} ))
    case "$t" in ""|"#"*|";"*) continue ;; esac   # blank and comment lines, indented or not
    if [ -n "$last" ] && [ "$ind" -gt "$ki" ]; then out="$out-$last$nl"; continue; fi   # a continuation: drops its key
    if [ "${t:0:1}" = "[" ]; then
      h="${t%%[[:space:]][#;]*}"
      case "$h" in "["?*"]"*) ;; *) return 0 ;; esac   # "[name" or "[]": does not parse
      h="${h#[}"; h="${h%]*}"; h="${h#"${h%%[![:space:]]*}"}"; h="${h%"${h##*[![:space:]]}"}"
      case "$h" in [Aa][Uu][Tt][Oo][Pp][Ii][Ll][Oo][Tt]) sec=1 ;; *) sec=2 ;; esac
      last=""; continue
    fi
    [ "$sec" = 0 ] && return 0   # before any section: the products ignore the whole file
    k="${t%%[=:]*}"; [ "$k" = "$t" ] && return 0   # no "=" or ":": does not parse
    case "$k" in *[[:space:]][#\;]*) return 0 ;; esac   # "note #x: 1": the comment hides the "=" (does not parse)
    val="${t#"$k"}"; val="${val#?}"; k="${k%"${k##*[![:space:]]}"}"
    [ -n "$k" ] || return 0
    last=""; ki="$ind"
    [ "$sec" = 1 ] || { last="(other)"; continue; }
    [ "${#k}" -le 40 ] || { last="(long)"; continue; }   # no known key is that long (its continuations still count as such)
    case "$k" in *[A-Z]*)   # lower-case with builtins: a fork per key would cost a second on Windows for a dozen keys
      t="$k"; k=""; while [ -n "$t" ]; do h="${t:0:1}"; t="${t:1}"
        case "$h" in [A-Z]) h="${up%%"$h"*}"; h="${lo:${#h}:1}" ;; esac; k="$k$h"; done ;;
    esac
    k="${k//-/_}"
    val="${val%%[[:space:]][#;]*}"; val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
    while [ "${val:0:1}" = '"' ]; do val="${val#\"}"; done
    while [ -n "$val" ] && [ "${val:${#val}-1}" = '"' ]; do val="${val%\"}"; done
    last="$k"
    case "$val" in *[[:cntrl:]]*) out="$out-$k$nl"; continue ;; esac   # a control character: the products drop the key
    case "$known" in *" $k "*) out="$out+$k=$val$nl" ;; esac   # only keys autopilot reads: the list stays short
  done < "$v"
  # Newest first: the last value of a key wins (as configparser), and a key whose last value went on to a continuation
  # line ("-key") is dropped; autopilot.conf's keys win; the order of the remaining lines is kept.
  local rev="" seen=" " emit=""
  while IFS= read -r ln; do [ -n "$ln" ] && rev="$ln$nl$rev"; done <<< "$out"
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    k="${ln#?}"; k="${k%%=*}"
    case "$seen" in *" $k "*) continue ;; esac
    seen="$seen$k "
    case "$ln" in -*) continue ;; esac
    case "$have" in *" $k "*) continue ;; esac
    [ "$k" = schedule ] && [ "$limits" = 1 ] && continue
    emit="${ln#+}$nl$emit"
  done <<< "$rev"
  printf '%s' "$emit"
}
case "${1:-}" in
  -h|--help) echo "usage: autopilot-report.sh [project dir]   writes <project>/.claude/autopilot/report.md and prints its path"; exit 0 ;;
  -*) echo "usage: autopilot-report.sh [project dir] (unknown option: $1)" >&2; exit 2 ;;
esac
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
# droot: the path as shown in the packet, as Windows tools and the start script show it (C:/…), not /c/… or /tmp/…
droot="$root"
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*)
  [ "$root" != / ] && command -v cygpath >/dev/null 2>&1 && { wr="$(cygpath -m "$root" 2>/dev/null)"; [ -n "$wr" ] && droot="$wr"; } ;;
esac
d="$root/.claude/autopilot"; log="$d/log.md"; arch="$d/archive.md"; out="$d/report.md"
die() { printf 'autopilot-report: %s\n' "$1" >&2; exit 1; }

{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state, not reported"
[ -L "$log" ] && die "$log is a symbolic link: foreign state, not reported"
[ -f "$log" ] || die "no autopilot log at $log: nothing to report"
[ -d "$out" ] && die "$out is a directory"

git_() { git -c core.fsmonitor=false --no-optional-locks -C "$root" "$@"; }
top=""
if git --version >/dev/null 2>&1 && top="$(git_ rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ]; then
  case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) top="" ;; esac   # a filesystem or drive root
  if [ -n "$top" ] && [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then top=""; fi   # a dotfiles repository
fi
if [ -n "$top" ] && [ -n "$(git_ ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ]; then
  die "git tracks files in $d: they came with the repository, not reported"
fi
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then now="$AUTOPILOT_TEST_NOW"; fi ;; esac   # a fake clock: all digits AND AUTOPILOT_TEST=1, tests only

# --- isolation=worktree: the run's commits live in its own worktree, recorded in .claude/autopilot/worktree ----------
# (worktree=, branch=, base=, from=; written by autopilot-worktree.sh). Which run the report is about is said by the
# run's identity file .claude/autopilot/run (tag=, mode=; runid below, the rule of the Stop hook and the doctor):
# mode=worktree is a worktree run — its record is the one whose base= is the run's tag — whatever autopilot.conf
# (global: it may have changed since the run started) says now; mode=branch is a run in the project's own checkout,
# and any record is a leftover of an earlier run. With no run file the record counts under isolation=worktree (the
# first isolation= line wins, as in the Stop hook), as before.
# Trusted only when the path is a linked worktree of this repository (not the project's own checkout) with the
# recorded branch checked out (wtvalid below); then the branch, commits, totals and uncommitted changes are read there,
# and the user's own checkout is left out of the report. Under isolation=worktree any record means the run was
# isolated: its work is never read from, and no reset is ever suggested for, the user's own checkout — also when the
# record is stale (branch merged or deleted, worktree removed).
isolation=branch
if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; [ "$k" = isolation ] || continue
    raw="${ln#*=}"; case "${raw//[[:space:]]/}" in [Ww][Oo][Rr][Kk][Tt][Rr][Ee][Ee]) isolation=worktree ;; esac
    break
  done < <(confcat)
fi
# --- begin wtvalid (identical in autopilot-stop.sh, autopilot-report.sh, autopilot-doctor.sh, autopilot-worktree.sh, autopilot-session-start.sh; tests/run.sh compares them) ---
gitdirof() {   # gitdirof <checkout> -> R: the git directory its .git names ("" when there is none we trust)
  R=""; local g="$1/.git" ln=""
  if [ -d "$g" ] && [ ! -L "$g" ]; then R="$g"; return 0; fi
  { [ -f "$g" ] && [ ! -L "$g" ]; } || return 1
  IFS= read -r -n 1024 ln < "$g" || [ -n "$ln" ] || return 1
  ln="${ln%"$cr"}"
  case "$ln" in "gitdir: "*) R="${ln#gitdir: }" ;; *) return 1 ;; esac
  case "$R" in /*|[A-Za-z]:/*) ;; *) R="$1/$R" ;; esac
  R="${R%/}"
}
# wtvalid <worktree> <branch> <project checkout>: 0 only for the run's own worktree — a linked worktree of the project's
# repository (its .git points into <git dir>/worktrees/<name>, whose gitdir file points back to that .git), NOT the
# project checkout itself, with the recorded branch (autopilot/...) checked out — or detached from it by a rebase or
# bisect in progress there (rebase-merge/head-name, rebase-apply/head-name or BISECT_START names that branch).
# Builtins only. On failure W says why: W=head when it is the run's own worktree (linked as above and named
# <project>-autopilot-<ts> for branch autopilot/<ts>) but its HEAD is not on the run's branch; W=bad otherwise.
wtvalid() {
  local w="$1" b="$2" pr="$3" gd p common back="" h="" f
  W=bad
  case "$b" in autopilot/*) case "$b" in *[!A-Za-z0-9/_.-]*) return 1 ;; esac ;; *) return 1 ;; esac
  [ -d "$w" ] && [ ! "$w" -ef "$pr" ] || return 1
  gitdirof "$pr" || return 1; common="$R"; [ -f "$pr/.git" ] && common="${common%/worktrees/*}"
  [ -f "$w/.git" ] && gitdirof "$w" || return 1
  gd="$R"; p="${gd%/*}"
  [ "${p##*/}" = worktrees ] && [ "${p%/worktrees}" -ef "$common" ] && [ -f "$gd/gitdir" ] && [ ! -L "$gd/gitdir" ] || return 1
  IFS= read -r -n 1024 back < "$gd/gitdir" || [ -n "$back" ] || return 1
  back="${back%"$cr"}"
  case "$back" in /*|[A-Za-z]:/*) ;; *) back="$gd/$back" ;; esac   # worktree.useRelativePaths
  [ "$back" -ef "$w/.git" ] || return 1
  case "${w##*/}" in *"-autopilot-${b#autopilot/}") W=head ;; esac
  { [ -f "$gd/HEAD" ] && [ ! -L "$gd/HEAD" ]; } || return 1
  IFS= read -r -n 1024 h < "$gd/HEAD" || [ -n "$h" ] || return 1
  h="${h%"$cr"}"; [ "$h" = "ref: refs/heads/$b" ] && { W=""; return 0; }
  for f in rebase-merge/head-name rebase-apply/head-name BISECT_START; do   # HEAD detached by a rebase or bisect
    { [ -f "$gd/$f" ] && [ ! -L "$gd/$f" ]; } || continue
    h=""; IFS= read -r -n 1024 h < "$gd/$f" || [ -n "$h" ] || continue
    h="${h%"$cr"}"; h="${h#refs/heads/}"; [ "$h" = "$b" ] && { W=""; return 0; }
  done
  return 1
}
# --- end wtvalid ---
# --- begin runid (identical in autopilot-stop.sh, autopilot-report.sh, autopilot-doctor.sh, autopilot-session-start.sh; tests/run.sh compares them) ---
# runid <state folder>: which run the worktree record belongs to. The run's identity is <state folder>/run — tag=<its
# autopilot-start-* tag> and mode=branch|worktree, frozen when the run started (written before the flag by the skill, in
# worktree mode by autopilot-worktree.sh) and kept while it continues. autopilot.conf is global and can change mid-run,
# so it never decides which run a record belongs to. Sets rmode and rtag ("" without a valid run file: a run started
# before run files existed), the record's wt, wbr, wbase, wfrom (hasrec=1 when there is a record; with no base= line the
# base is the helper's autopilot-start-<ts> for branch=autopilot/<ts>) and wlive=1 when the record is the run's own:
# mode=worktree and the record's base= is the run's tag. Bounded reads, never through a link. Builtins only (no fork).
# A run file is trusted only for the flag it was written for: its flag= line is the last 6 characters of the flag's
# nonce= (the skill stamps it when it writes the flag). While the flag has a nonce, a run file with another flag= (or
# none) is an earlier run's leftover: rstale=1, stag/smode say what it names, and rtag/rmode stay empty (as with no run
# file). A flag without a usable nonce (older runs, the example value) is not checked.
# Without a flag (the run was stopped: the stop flow deletes the flag first) a run file that carries a flag= stamp is
# trusted only if it also has stopped=<the same stamp>, which the stop flow appends while the flag still exists (and
# a stale file is moved aside to run.stale-<ts> then): otherwise rstale=2 and it counts as no run file. A run file
# without a flag= line (before stamping existed) is trusted as before.
runid() {
  local f="$1/run" ln i=0 rflag="" rstop="" fn=""
  rtag=""; rmode=""; rstale=0; stag=""; smode=""; wt=""; wbr=""; wbase=""; wfrom=""; hasrec=0; wlive=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        tag=*)  [ -z "$rtag" ] && rtag="${ln#tag=}" ;;
        mode=*) [ -z "$rmode" ] && rmode="${ln#mode=}" ;;
        flag=*) [ -z "$rflag" ] && rflag="${ln#flag=}" ;;
        stopped=*) [ -z "$rstop" ] && rstop="${ln#stopped=}" ;;
      esac
    done < "$f"
    case "$rtag" in autopilot-start-*) case "$rtag" in *[!A-Za-z0-9_.-]*) rtag="" ;; esac ;; *) rtag="" ;; esac
    case "$rmode" in branch|worktree) ;; *) rmode=""; rtag="" ;; esac
    if [ -n "$rmode" ] && [ -n "$rflag" ] && { [ ! -f "$1/on" ] || [ -L "$1/on" ]; }; then
      # No flag: a stamped run file is trusted only once the stop flow wrote stopped=<its flag= stamp> (while the flag existed)
      if [ "$rstop" != "$rflag" ]; then rstale=2; stag="$rtag"; smode="$rmode"; rtag=""; rmode=""; fi
    elif [ -n "$rmode" ] && [ -f "$1/on" ] && [ ! -L "$1/on" ]; then
      i=0
      while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
        i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
        case "$ln" in nonce=*) fn="${ln#nonce=}" ;; esac
      done < "$1/on"
      case "$fn" in *[!A-Za-z0-9_-]*) fn="" ;; esac
      { [ "${#fn}" -ge 8 ] && [ "$fn" != k3v9q2xw7m4p ]; } || fn=""
      if [ -n "$fn" ] && [ "${fn: -6}" != "$rflag" ]; then rstale=1; stag="$rtag"; smode="$rmode"; rtag=""; rmode=""; fi
    fi
  fi
  f="$1/worktree"; i=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    hasrec=1
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        worktree=*) [ -z "$wt" ] && wt="${ln#worktree=}" ;;
        branch=*)   [ -z "$wbr" ] && wbr="${ln#branch=}" ;;
        base=*)     [ -z "$wbase" ] && wbase="${ln#base=}" ;;
        from=*)     [ -z "$wfrom" ] && wfrom="${ln#from=}" ;;
      esac
    done < "$f"
    wt="${wt//\\//}"; wt="${wt%/}"   # a hand-written Windows path (C:\Users\...) works too
    case "$wt" in *[[:cntrl:]]*) wt="" ;; /*|[A-Za-z]:/*) ;; *) wt="" ;; esac   # an absolute path or nothing
    case "$wbr" in autopilot/*) case "$wbr" in *[!A-Za-z0-9/_.-]*) wbr="" ;; esac ;; *) wbr="" ;; esac
    [ -z "$wbase" ] && [ -n "$wbr" ] && wbase="autopilot-start-${wbr#autopilot/}"
    case "$wbase" in autopilot-start-*) case "$wbase" in *[!A-Za-z0-9_.-]*) wbase="" ;; esac ;; *) wbase="" ;; esac
    case "$wfrom" in *[!A-Za-z0-9/_.-]*|-*) wfrom="" ;; esac
  fi
  if [ "$rmode" = worktree ] && [ -n "$rtag" ] && [ "$wbase" = "$rtag" ]; then wlive=1; fi
  return 0
}
# --- end runid ---
# newest: the newest of the autopilot-start-<YYYYMMDD>-<HHMM>[-<n>] tag names on stdin (numeric: -10 comes after -2)
newest() { LC_ALL=C sort -t- -k3,3n -k4,4n -k5,5n | tail -n 1; }
wtok=0; iso=0; switched=0; W=""; rec="$d/worktree"; runbr=""
runid "$d"
[ -n "$rtag" ] && runbr="autopilot/${rtag#autopilot-start-}"   # the run's own branch: the skill and the helper name them as a pair
if [ -z "$top" ]; then wt=""; wbr=""; wbase=""; wfrom=""
elif [ "$rmode" = worktree ]; then
  iso=1; [ "$isolation" = worktree ] || switched=1   # isolation switched off after this worktree run started
  # A record that is not the run's (gone, or another run's base=): the run's branch is still known from its tag.
  [ "$wlive" = 1 ] || { wt=""; wbr="$runbr"; wbase="$rtag"; wfrom=""; }
elif [ -z "$rmode" ] && [ "$hasrec" = 1 ] && [ "$isolation" = worktree ]; then iso=1
else wt=""; wbr=""; wbase=""; wfrom=""; fi
[ "$iso" = 1 ] && [ -n "$wt" ] && wtvalid "$wt" "$wbr" "$top" && wtok=1
# recbase <tag>: a worktree run's record (the current one, ignored or not, or an archived worktree.done-*) names the
# tag as its base=. Such a tag sits on the user's own branch: a reset to it would discard their work.
recbase() { grep -q -s -x -F -e "base=$1" -e "base=$1$cr" -- "$rec" "$d"/worktree.done-* 2>/dev/null; }
gr="$root"; [ "$wtok" = 1 ] && gr="$wt"
gw_() { git -c core.fsmonitor=false --no-optional-locks -C "$gr" "$@"; }   # the checkout the run works in
sq() {   # sq <s> -> R: s single-quoted for a POSIX shell (' becomes '\''), for the commands the report prints
  local s="$1" q="'"; R=""
  while :; do
    case "$s" in *"$q"*) R="$R${s%%"$q"*}$q\\$q$q"; s="${s#*"$q"}" ;; *) R="$q$R$s$q"; break ;; esac
  done
}

# --- the log: "<section><TAB><line>" for the template's sections (headings in English or Russian) ---------------------
parsed="$(head -c 1048576 "$log" | LC_ALL=C awk '
  function w(t, s,   L, c) { L = length(s); c = substr(t, L + 1, 1); return substr(t, 1, L) == s && (c == "" || index(" \t:(,.;-", c) > 0) }
  function any(t, list,   n, a, i) { n = split(list, a, "|"); for (i = 1; i <= n; i++) if (w(t, a[i])) return 1; return 0 }
  NR == 1 && substr($0, 1, 3) == "\357\273\277" { $0 = substr($0, 4) }
  { sub(/\r$/, "") }
  !rd && match($0, /^[ \t]*([Rr]eadiness|Готовность|готовность)[ \t]*:[ \t]*/) { rd = 1; print "ready\t" substr($0, RSTART + RLENGTH) }
  /^##?[ \t]/ {
    t = $0; sub(/^##?[ \t]+/, "", t); lt = tolower(t); sec = "other"
    if      (any(lt, "goal"))                                  sec = "goal"
    else if (any(lt, "bar"))                                   sec = "bar"
    else if (any(lt, "quality gates|quality|gates|checks"))    sec = "gates"
    else if (any(lt, "estimate|estimates"))                    sec = "estimate"
    else if (any(lt, "plan"))                                  sec = "plan"
    else if (any(lt, "done"))                                  sec = "done"
    else if (any(lt, "not verified"))                          sec = "unverified"
    else if (any(lt, "decisions"))                             sec = "decisions"
    else if (any(lt, "waiting"))                               sec = "waiting"
    else if (any(lt, "stuck"))                                 sec = "stuck"
    else {
      if      (any(t, "Цель|цель"))                                          sec = "goal"
      else if (any(t, "Планка|планка|Критерии|критерии"))                     sec = "bar"
      else if (any(t, "Проверки|проверки|Гейты|гейты|Качество|качество"))     sec = "gates"
      else if (any(t, "Оценка|оценка|Прогноз|прогноз"))                       sec = "estimate"
      else if (any(t, "План|план"))                                          sec = "plan"
      else if (any(t, "Сделано|сделано|Выполнено|выполнено|Готово|готово"))   sec = "done"
      else if (any(t, "Не проверено|не проверено"))                          sec = "unverified"
      else if (any(t, "Решения|решения"))                                    sec = "decisions"
      else if (any(t, "Ждёт|ждёт|Ждет|ждет|Ожидает|ожидает"))                 sec = "waiting"
      else if (any(t, "Застряло|застряло|Тупик|тупик"))                       sec = "stuck"
      if (sec != "other") ru = 1
    }
    next
  }
  sec != "" && sec != "other" { print sec "\t" $0 }
  END { if (ru) print "lang\tru" }
')"

# sect <name> [max] -> R: the section's meaningful lines (no blanks, no template hints in parentheses), at most max
sect() {
  R=""; local s l t c=0 max="${2:-40}"
  while IFS="$tab" read -r s l; do
    [ "$s" = "$1" ] || continue
    t="${l//[[:space:]]/}"; [ -z "$t" ] && continue
    case "$t" in \(*\)) continue ;; esac
    c=$((c + 1)); [ "$c" -le "$max" ] && R="$R$l$nl"
  done <<< "$parsed"
  [ "$c" -gt "$max" ] && R="$R$(printf "$T_more" $((c - max)))$nl"
}
item() {   # item <list line> -> R: the text without the list marker and checkbox
  R="${1#"${1%%[![:space:]]*}"}"; R="${R#[-*+] }"; R="${R#\[[xX ]\] }"; R="${R#\[[xX ]\]}"
}
getval() { R=""; local s l; while IFS="$tab" read -r s l; do [ "$s" = "$1" ] && { R="$l"; return 0; }; done <<< "$parsed"; return 1; }

# Labels: Russian when the conf says lang=ru or the log's headings are Russian, English otherwise.
lang=""
if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln//[[:space:]]/}"; case "$ln" in lang=*) lang="${ln#lang=}"; break ;; esac
  done < <(confcat)
fi
case "$lang" in [Rr][Uu]) lang=ru ;; *) getval lang && lang=ru || lang=en ;; esac
if [ "$lang" = ru ]; then
  T_title="Отчёт автопилота для проверки"; T_project="Проект"; T_branch="Ветка"; T_generated="Создан"
  H_barchg="Изменения планки за прогон"; H_goal="Цель"; H_ready="Готовность и планка"; H_done="Что сделано (сначала новое)"; H_commits="Коммиты с"
  H_tests="Тесты и проверки качества"; H_dec="Решения на проверку"; H_unver="Не проверено"; H_wait="Ждёт вас"; H_stuck="Не получилось"
  H_evid="Заметки о доказательствах"; H_limits="Лимиты (на момент отчёта)"; H_procs="Процессы, которые ещё работают"; H_time="Время работы"; H_rollback="Откат"; H_pr="Описание для PR"
  T_readylog="Готовность (по логу)"; T_bar="Планка: выполнено %s из %s критериев."; T_open="Ещё открыто:"; T_nobar="В логе нет критериев планки."
  T_none="В логе ничего не записано."; T_older="Ещё %s старых пунктов в archive.md."; T_more="… и ещё %s строк в логе"
  T_nogit="Нет git-репозитория: коммитов нет."; T_notag="На этой ветке нет тега autopilot-start-*: коммиты с начала прогона неизвестны."
  H_canary="Канарейки ревьюера"; T_canary="Раундов: %s · заложено ошибок: %s · ревьюер нашёл: %s · полнота (recall): %s%% · раундов, засчитанных к сходимости: %s"
  T_cclean="чистый раунд: ложных замечаний (blocker/major) на нетронутой копии: %s"; T_ckind="виды: %s"
  T_cround="найдено %s из %s, остальные замечания: %s, к сходимости: %s"
  H_probes="Скрытые пробы ревьюера"; T_probes="Ревью с пробами: %s · проб прошло: %s из %s (%s%%) · видимые проверки (последний gate на тех же коммитах) прошли: %s из %s. Разница между ними — то, что собственные тесты прогона не видят."
  T_ncommits="Коммитов: %s"; T_dirty="Незакоммиченные изменения в %s отслеживаемых файлах: закоммитьте или откатите их перед слиянием."
  T_nolimits="Неизвестны (нет данных о лимитах)."; T_five="5 часов"; T_week="неделя"; T_resets="сброс"; T_asof="данные от"; T_stale="могли устареть"
  T_denials="Отказы защит автопилота"; T_started="Начало"; T_now="сейчас"; T_total="итого"; T_notime="Неизвестно (нет тега autopilot-start-*)."
  T_loop="Повторы вызовов инструментов: максимум %s× (%s) в окне из 20 вызовов · петель (8+ одинаковых вызовов): %s · подсказок о петле: %s"
  T_reset="Откатить весь прогон на этой ветке (крайняя мера): \`git reset --hard %s\` — только после проверки."; T_added="Файлы, добавленные после тега (сброс удалит их с диска):"
  T_unsigned='Коммиты прогона не подписаны: %s. Подпишите их при слиянии — squash-merge с подписью или `git rebase --exec "git commit --amend --no-edit -S" %s`.'
  T_sig_asks="ваш ключ просит подтверждения"; T_sig_never="так задано в autopilot.conf (sign=never)"; T_sig_fails="подпись не сработала без вас"
  T_paste="Готово к вставке:"; P_sum="## Кратко"; P_chg="## Изменения"; P_test="## Проверка"; P_notes="## На что посмотреть"
  P_nogates="Команды проверок — в разделе «Проверки качества» лога."; T_readiness="Готовность"
  U_d="д"; U_h="ч"; U_min="мин"
  T_wt="Рабочая копия прогона"; T_frombr="коммиты взяты из ветки"; T_wtmiss="не найдена"; H_merge="Проверка и слияние"
  T_wthead="HEAD там не на ветке прогона"; T_wtbad="не рабочая копия этого прогона (не git worktree этого репозитория с веткой прогона)"
  T_switched="В autopilot.conf больше нет isolation=worktree, но этот прогон начался в собственном worktree (его стартовый тег %s записан в .claude/autopilot/run): отчёт — о нём, из вашей копии ничего не берётся."
  T_noreset_rec="Сброс не предлагается: %s — точка старта прогона в worktree (его запись называет этот тег в base=), и тег стоит на вашей собственной ветке — сброс к нему удалил бы ваши коммиты и незакоммиченные изменения. Посмотреть, что после него: \`git log %s\`; отменить отдельный коммит: \`git revert <коммит>\`."
  T_noreset_br="Сброс не предлагается: ваша копия на ветке %s, а не на ветке прогона autopilot/…, поэтому сброс к %s удалил бы там ваши коммиты и незакоммиченные изменения. Посмотреть, что после тега: \`git log %s\`; отменить отдельный коммит: \`git revert <коммит>\`; если прогон шёл на ветке autopilot/…, вернитесь на неё (\`git switch autopilot/…\`) и создайте отчёт заново."
  T_brgone="ветки нет (слита или удалена?)"; T_nobranch="Ветки прогона %s нет (слита или удалена?), поэтому её коммиты не показаны: из вашей копии ничего не берётся."
  T_norollback="Прогон не менял вашу копию, сбрасывать нечего. Ветки прогона нет (слита или удалена?), отказываться тоже не от чего."
  T_untouched="Автопилот работал в своей рабочей копии (git worktree); ваша копия %s не менялась. Ничего не сливается автоматически."
  T_review="Посмотреть"; T_merge="Слить: в своей копии"; T_mergenote="(свои незакоммиченные изменения сначала закоммитьте или уберите в stash)"
  T_yourbr="ВАША-ВЕТКА"; T_snapnote="Ваши незакоммиченные изменения на момент старта — в первом коммите прогона «State before autopilot» (\`git cherry-pick -n %s\` вернёт их в рабочую копию, подготовленными к коммиту).";  T_switchback="Вернуться на свою ветку без прогона (ветка прогона остаётся на потом): %s"; T_cleanup="Убрать после слияния"; T_discard="Ваша копия не менялась, сбрасывать нечего. Отказаться от прогона: %s — это удалит работу прогона, только после проверки."; T_and="и"
else
  T_title="Autopilot review packet"; T_project="Project"; T_branch="Branch"; T_generated="Generated"
  H_barchg="Bar changes during the run"; H_goal="Goal"; H_ready="Readiness and bar"; H_done="What was done (newest first)"; H_commits="Commits since"
  H_tests="Tests and quality gates"; H_dec="Decisions to review"; H_unver="Not verified yet"; H_wait="Waiting for you"; H_stuck="Stuck"
  H_evid="Evidence notes"; H_limits="Limits (at report time)"; H_procs="Processes still running"; H_time="Wall time"; H_rollback="Rollback"; H_pr="PR description"
  T_readylog="Readiness (from the log)"; T_bar="Bar: %s of %s criteria met."; T_open="Still open:"; T_nobar="No bar criteria in the log."
  T_none="Nothing recorded in the log."; T_older="%s older item(s) in archive.md."; T_more="… and %s more line(s) in the log"
  T_nogit="No git repository: no commits to show."; T_notag="No autopilot-start-* tag on this branch: the commits since the run started are unknown."
  H_canary="Reviewer canary"; T_canary="Rounds: %s · bugs planted: %s · reported by the reviewer: %s · recall: %s%% · rounds counted toward convergence: %s"
  T_cclean="clean round: %s false findings (blocker or major on an untouched copy)"; T_ckind="kinds: %s"
  T_cround="found %s of %s, other findings: %s, counts toward convergence: %s"
  H_probes="Held-out probes"; T_probes="Reviews with probes: %s · probes passed: %s of %s (%s%%) · visible gates (the last gate at the same commits) passed: %s of %s. The gap between them is what the run's own tests do not see."
  T_ncommits="%s commit(s)"; T_dirty="Uncommitted changes to %s tracked file(s): commit or revert them before merging."
  T_nolimits="Not known (no limit data)."; T_five="5-hour"; T_week="weekly"; T_resets="resets"; T_asof="as of"; T_stale="may be out of date"
  T_denials="Guard denials"; T_started="Started"; T_now="now"; T_total="total"; T_notime="Unknown (no autopilot-start-* tag)."
  T_loop="Repeated tool calls: max %s× (%s) in a window of 20 calls · loops (8+ identical calls): %s · loop notes sent: %s"
  T_reset="To undo the whole run on this branch (last resort): \`git reset --hard %s\` — only after review."; T_added="Files added since the tag (a reset deletes them from disk):"
  T_unsigned='The run'"'"'s commits are not signed: %s. Sign them when you merge: a signed squash merge, or `git rebase --exec "git commit --amend --no-edit -S" %s`.'
  T_sig_asks="your key asks for confirmation"; T_sig_never="sign=never is set in autopilot.conf"; T_sig_fails="signing did not work without you"
  T_paste="Ready to paste:"; P_sum="## Summary"; P_chg="## Changes"; P_test="## Testing"; P_notes="## Notes for reviewers"
  P_nogates="The gate commands are in the log's Quality gates section."; T_readiness="Readiness"
  U_d="d"; U_h="h"; U_min="min"
  T_wt="Run worktree"; T_frombr="commits are read from the branch"; T_wtmiss="missing"; H_merge="Review and merge"
  T_wthead="HEAD there is not on the run's branch"; T_wtbad="not this run's worktree (not a git worktree of this repository with the run's branch checked out)"
  T_switched="autopilot.conf no longer says isolation=worktree, but this run started in its own worktree (its start tag %s is recorded in .claude/autopilot/run): it is reported as the worktree run it is, and nothing is read from your checkout."
  T_noreset_rec="No reset is suggested: %s is where a worktree run started (its record names it as base=), and it sits on your own branch — a reset to it would discard your own commits and uncommitted changes. To see what came after it: \`git log %s\`; to undo a single commit: \`git revert <commit>\`."
  T_noreset_br="No reset is suggested: your checkout is on %s, not on the run's autopilot/… branch, so a reset to %s would discard your own commits and uncommitted changes there. To see what came after the tag: \`git log %s\`; to undo a single commit: \`git revert <commit>\`; if the run worked on an autopilot/… branch, switch back to it (\`git switch autopilot/…\`) and write this report again."
  T_brgone="branch gone (merged or deleted?)"; T_nobranch="The run's branch %s is gone (merged or deleted?), so its commits are not listed: nothing is read from your own checkout."
  T_norollback="Your checkout was never changed by the run, so there is nothing to reset. The run's branch is gone (merged or deleted?), so there is nothing to discard either."
  T_untouched="Autopilot worked in its own git worktree; your checkout %s was not touched. Nothing is merged automatically."
  T_review="Review"; T_merge="Merge: in your checkout"; T_mergenote="(commit or stash your own uncommitted changes first)"
  T_yourbr="YOUR-BRANCH"; T_snapnote="Your uncommitted changes from before the start are in the run's first commit \"State before autopilot\" (\`git cherry-pick -n %s\` brings them back, staged).";  T_switchback="Back to your own branch without the run (the run's branch stays for later): %s"; T_cleanup="Clean up after merging"; T_discard="Your checkout was never changed, so there is nothing to reset. To discard the run instead: %s — this deletes the run's work; only after review."; T_and="and"
fi
fmt() { date -d "@$1" "+$2" 2>/dev/null || date -r "$1" "+$2" 2>/dev/null; }
dur() {   # dur <seconds> -> R: "2 h 05 min" / "1 d 3 h" / "7 min"
  local m=$(($1 / 60)) h; h=$((m / 60)); m=$((m % 60))
  if [ "$h" -ge 24 ]; then R="$((h / 24)) $U_d $((h % 24)) $U_h"
  elif [ "$h" -gt 0 ]; then R="$h $U_h $(printf '%02d' "$m") $U_min"
  else R="$m $U_min"; fi
}
digits() { R="${1%%[.,]*}"; R="${R//[!0-9]/}"; R="${R:0:12}"; [ -n "$R" ] && R=$((10#$R)); }

# --- reviewer canary: .claude/autopilot/canary.tsv, one line per scored round (scripts/autopilot-canary.sh) ------------
# id, planted, found, nit_rated, other, verdict, counts, scored. Only well-formed lines are counted; the newest 5 listed.
can_n=0; can_p=0; can_f=0; can_y=0; can_rows=""; can_cn=0; can_cfp=0   # + kinds (bug,gate-gaming,potemkin,clean) and the clean round's false findings
if [ -f "$d/canary.tsv" ] && [ ! -L "$d/canary.tsv" ]; then
  while IFS="$tab" read -r c_id c_p c_f _ _ c_v c_y _ c_k c_fp || [ -n "$c_id" ]; do
    case "$c_id" in ''|*[!0-9-]*) continue ;; esac
    case "$c_p" in ''|*[!0-9]*) continue ;; esac
    case "$c_f" in ''|*[!0-9]*) continue ;; esac
    case "$c_v" in nits-only|minor|major|blocker) ;; *) continue ;; esac
    case "$c_y" in yes|no) ;; *) continue ;; esac
    [ "$can_n" -lt 1000 ] || break
    c_p=$((10#${c_p:0:3})); c_f=$((10#${c_f:0:3})); [ "$c_f" -le "$c_p" ] || continue
    can_n=$((can_n + 1)); can_p=$((can_p + c_p)); can_f=$((can_f + c_f)); [ "$c_y" = yes ] && can_y=$((can_y + 1))
    case "$c_k" in ''|*[!a-z,-]*) c_k="-" ;; esac; c_k="${c_k:0:60}"
    case "$c_fp" in ''|*[!0-9]*) c_fp="-" ;; *) c_fp=$((10#${c_fp:0:6})) ;; esac
    if [ "$c_k" = clean ] && [ "$c_fp" != - ]; then can_cn=$((can_cn + 1)); can_cfp=$((can_cfp + c_fp)); fi
    can_rows="$can_rows$c_id$tab$c_f$tab$c_p$tab$c_v$tab$c_y$tab$c_k$tab$c_fp$nl"
  done < "$d/canary.tsv"
fi

# --- held-out probes (#51): review records with "probes" in .claude/autopilot/receipt-log.jsonl (autopilot-receipt.py
# review --probes P/N). Against them: the visible gates, i.e. whether the last gate recorded at each reviewed commit passed.
pr_n=0; pr_p=0; pr_t=0; pr_g=0; pr_gn=0
if [ -f "$d/receipt-log.jsonl" ] && [ ! -L "$d/receipt-log.jsonl" ]; then
  re_pr='"probes": \{"passed": ([0-9]{1,2}), "total": ([0-9]{1,2})\}'; re_c='"commit": "([0-9a-f]{7,64})"'; re_x='"exit": (-?[0-9]+)'
  pr_lines="$(grep -a -F '"type": "review"' "$d/receipt-log.jsonl" 2>/dev/null | grep -a -F '"probes": {' | tail -n 200)"
  while IFS= read -r l; do
    [[ $l =~ $re_pr ]] || continue
    p1=$((10#${BASH_REMATCH[1]})); t1=$((10#${BASH_REMATCH[2]})); [ "$t1" -ge 1 ] && [ "$p1" -le "$t1" ] || continue
    pr_n=$((pr_n + 1)); pr_p=$((pr_p + p1)); pr_t=$((pr_t + t1))
    if [[ $l =~ $re_c ]]; then
      g="$(grep -a -F '"type": "gate"' "$d/receipt-log.jsonl" 2>/dev/null | grep -a -F "\"commit\": \"${BASH_REMATCH[1]}\"" | tail -n 1)"
      if [[ $g =~ $re_x ]]; then pr_gn=$((pr_gn + 1)); [ "${BASH_REMATCH[1]}" = 0 ] && pr_g=$((pr_g + 1)); fi
    fi
  done <<< "$pr_lines"
fi

# --- loop detector: .claude/autopilot/.loop, its header "loop1 <nudge> <max> <tool> <incidents> <notes>" (autopilot-loop.sh)
loop_max=""; loop_tool=""; loop_inc=0; loop_notes=0
if [ -f "$d/.loop" ] && [ ! -L "$d/.loop" ]; then
  IFS=' ' read -r l_h _ l_m l_t l_i l_n _ < "$d/.loop" 2>/dev/null
  if [ "${l_h:-}" = loop1 ]; then
    case "$l_m" in ''|*[!0-9]*) ;; *) loop_max=$((10#${l_m:0:6})) ;; esac
    loop_tool="${l_t//[!A-Za-z0-9_.-]/}"; loop_tool="${loop_tool:0:64}"; [ -n "$loop_tool" ] || loop_tool="-"
    case "$l_i" in ''|*[!0-9]*) ;; *) loop_inc=$((10#${l_i:0:6})) ;; esac
    case "$l_n" in ''|*[!0-9]*) ;; *) loop_notes=$((10#${l_n:0:6})) ;; esac
  fi
fi

# --- log sections -------------------------------------------------------------------------------------------------------
sect goal 8; goal="$R"
getval ready; ready="$R"
met=0; total=0; openl=""
while IFS="$tab" read -r s l; do
  [ "$s" = bar ] || continue
  case "$l" in
    *[-*+]\ \[[xX]\]*) met=$((met + 1)); total=$((total + 1)) ;;
    *[-*+]\ \[\ \]*)   total=$((total + 1)); openl="$openl$l$nl" ;;
  esac
done <<< "$parsed"
done_items=""; ndone=0
while IFS="$tab" read -r s l; do
  [ "$s" = done ] || continue
  case "$l" in [-*+]\ *) ndone=$((ndone + 1)); [ "$ndone" -le 15 ] && done_items="$done_items$l$nl" ;; esac
done <<< "$parsed"
older=0
if [ -f "$arch" ] && [ ! -L "$arch" ]; then
  older="$(grep -c '^[-*+] \[[xX]\]' "$arch" 2>/dev/null)"; older="${older:-0}"
fi
older=$((older + (ndone > 15 ? ndone - 15 : 0)))
sect gates 15; gates="$R"
sect unverified 20; unverified="$R"
sect decisions 20; decisions="$R"
sect waiting 20; waiting="$R"
sect stuck 10; stuck="$R"
# The run's guard denials (flag guard, task gate), counted by autopilot-denials.sh next to this script; read only.
dsum=0; case "$0" in */*) dl="${0%/*}/autopilot-denials.sh" ;; *) dl="./autopilot-denials.sh" ;; esac
# shellcheck source=autopilot-denials.sh
if [ -f "$dl" ]; then . "$dl" && denial_summary "$d" && dsum="$R"; fi
# Verified vs claimed: the bar's check: results recorded by autopilot-verify-bar.sh (next to this script), joined with
# the log's current bar. Nothing is run here: --status only reads .claude/autopilot/bar-status.
vstat=""; case "$0" in */*) vb="${0%/*}/autopilot-verify-bar.sh" ;; *) vb="autopilot-verify-bar.sh" ;; esac
if [ "$total" -gt 0 ] && [ -f "$vb" ]; then
  vstat="$(CLAUDE_CONFIG_DIR="$cfgdir" "${BASH:-bash}" "$vb" --status --lang "$lang" "$root" 2>/dev/null)" || vstat=""
fi
# Criteria or checks removed, reworded or changed since the run's bar ledger first saw them (report only; read-only).
vchg=""
if [ -f "$vb" ]; then
  vchg="$(CLAUDE_CONFIG_DIR="$cfgdir" "${BASH:-bash}" "$vb" --changes --lang "$lang" "$root" 2>/dev/null)" || vchg=""
fi

# --- git ------------------------------------------------------------------------------------------------------------------
tag=""; br=""; ncommits=0; commits=""; short=""; added=""; dirty=0
if [ -n "$top" ]; then
  # Isolation: the run's branch (also when its worktree folder is gone) — and when that branch is gone too, nothing:
  # the user's checkout (HEAD) holds their own work, never the run's. Without isolation: whatever is checked out here.
  ref=HEAD
  if [ "$iso" = 1 ]; then
    ref=""; br="${wbr:-?} ($T_brgone)"
    if [ -n "$wbr" ] && gw_ show-ref --verify -q "refs/heads/$wbr" 2>/dev/null; then ref="refs/heads/$wbr"; br="$wbr"; fi
  else
    br="$(gw_ symbolic-ref --short -q HEAD 2>/dev/null)"
    [ -n "$br" ] || br="$(gw_ rev-parse --short HEAD 2>/dev/null) (detached)"
  fi
  # The run's start tag first (its run file's, else its record's, when it is on that branch), else the newest one on it.
  if [ -z "$ref" ]; then tag=""
  elif [ -n "$rtag" ] && gw_ merge-base --is-ancestor "refs/tags/$rtag" "$ref" 2>/dev/null; then tag="$rtag"
  elif [ -n "$wbase" ] && gw_ merge-base --is-ancestor "refs/tags/$wbase" "$ref" 2>/dev/null; then tag="$wbase"
  else tag="$(gw_ tag -l 'autopilot-start-*' --merged "$ref" 2>/dev/null | newest)"; fi
  if [ -n "$tag" ]; then
    ncommits="$(gw_ rev-list --count "$tag..$ref" 2>/dev/null)"; ncommits="${ncommits:-0}"
    commits="$(gw_ log --oneline --no-decorate --no-color -n 60 "$tag..$ref" 2>/dev/null)"
    short="$(gw_ diff --no-ext-diff --no-textconv --shortstat "$tag" "$ref" 2>/dev/null)"; short="${short# }"
    added="$(gw_ diff --no-ext-diff --no-textconv --name-only --diff-filter=A "$tag" "$ref" 2>/dev/null | head -n 21)"
  fi
  # Uncommitted work of the run: in its worktree (the user's own checkout is theirs, not the run's).
  if [ "$wtok" = 1 ] || [ "$iso" = 0 ]; then
    dirty="$(gw_ status --porcelain --untracked-files=no -- . ':(exclude).claude/autopilot' 2>/dev/null | wc -l | tr -d ' ')"
  fi
fi

# Evidence notes (#37, #39; a note, never a verdict): the tamper note and the claims without a gate receipt, from
# autopilot-evidence.sh next to this script, for the run's commits (tag..ref, in the checkout the run works in).
evid=""; ev="${BASH_SOURCE[0]%/*}/autopilot-evidence.sh"
if [ -n "$top" ] && [ -n "$tag" ] && [ -n "${ref:-}" ] && [ -f "$ev" ]; then
  evid="$(CLAUDE_CONFIG_DIR="$cfgdir" "${BASH:-bash}" "$ev" --lang "$lang" --repo "$gr" --base "$tag" --ref "$ref" "$root" </dev/null 2>/dev/null)" || evid=""
fi

# --- wall time: from the latest run's start — its run file's tag, else the run's own record (base=) under isolation,
# else the newest autopilot-start-* tag on the branch — by the tag's name (the local time the run started), else the
# tag's date -----------------------------------------------------------------------------------------------------------
start=""; ttag="$tag"
if [ -n "$rtag" ]; then ttag="$rtag"
elif [ "$iso" = 1 ] && [ -n "$wbase" ]; then ttag="$wbase"
elif [ -n "$top" ] && [ -n "$ref" ]; then
  t="$(gw_ tag -l 'autopilot-start-*' --merged "$ref" 2>/dev/null | newest)"
  [ -n "$t" ] && { [ -z "$ttag" ] || [ "$(printf '%s\n' "$t" "$ttag" | newest)" = "$t" ]; } && ttag="$t"
fi
re='^autopilot-start-([0-9]{4})([0-9]{2})([0-9]{2})-([0-9]{2})([0-9]{2})'
if [[ $ttag =~ $re ]]; then
  b=("${BASH_REMATCH[@]}")
  start="$(date -d "${b[1]}-${b[2]}-${b[3]} ${b[4]}:${b[5]}" +%s 2>/dev/null || date -j -f '%Y%m%d%H%M%S' "${b[1]}${b[2]}${b[3]}${b[4]}${b[5]}00" +%s 2>/dev/null)"
fi
if [ -z "$start" ] && [ -n "$ttag" ]; then
  start="$(git_ for-each-ref --format='%(creatordate:raw)' "refs/tags/$ttag" 2>/dev/null)"; start="${start%% *}"
fi
digits "$start"; start="$R"

# --- limits ---------------------------------------------------------------------------------------------------------------
limits=""; u="$cfgdir/autopilot-usage"
if [ -f "$u" ]; then
  fp=""; fr=""; wp=""; wr=""; upd=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in five_pct=*) fp="${ln#*=}" ;; five_reset=*) fr="${ln#*=}" ;; week_pct=*) wp="${ln#*=}" ;; week_reset=*) wr="${ln#*=}" ;; updated=*) upd="${ln#*=}" ;; esac
  done < "$u"
  digits "$fp"; fp="$R"; digits "$fr"; fr="${R:-0}"; digits "$wp"; wp="$R"; digits "$wr"; wr="${R:-0}"; digits "$upd"; upd="$R"
  [ -n "$fp" ] && [ "$now" -lt "$fr" ] && limits="$T_five: $fp% ($T_resets $(fmt "$fr" '%H:%M'))"
  [ -n "$wp" ] && [ "$now" -lt "$wr" ] && limits="${limits:+$limits · }$T_week: $wp% ($T_resets $(fmt "$wr" '%d.%m %H:%M'))"
  if [ -n "$limits" ] && [ -n "$upd" ]; then
    limits="$limits · $T_asof $(fmt "$upd" '%d.%m %H:%M')"
    [ $((now - upd)) -gt 900 ] && limits="$limits ($T_stale)"
  fi
fi

# Active schedule= rule (autopilot-schedule.sh next to this script; without it no rule is shown).
lib="${BASH_SOURCE[0]%/*}/autopilot-schedule.sh"
if { [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; } && [ -f "$lib" ]; then
  sched=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln%"$cr"}"
    case "$ln" in *=*) k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"; v="${v#"${v%%[![:space:]]*}"}"
      [ "$k" = schedule ] && [ -n "$v" ] && sched="$sched$v$nl" ;; esac
  done < <(confcat)
  if [ -n "$sched" ]; then
    # shellcheck source=autopilot-schedule.sh
    . "$lib"
    sched_ctx "$cfgdir" "$now" "${fr:-0}"
    sched_pick "$now" "${wr:-0}"
    T_rule="Schedule rule"; [ "$lang" = ru ] && T_rule="Правило расписания"
    if [ -n "$SCH_BAD" ]; then limits="${limits:+$limits · }$T_rule: ✗ $SCH_BAD"
    elif [ -n "$SCH_RULE" ]; then limits="${limits:+$limits · }$T_rule: $SCH_RULE"; fi
  fi
fi

# --- processes the run left running: autopilot-procs.sh next to this script (list only; it never stops anything) -------
case "${BASH_SOURCE[0]}" in */*) pl="${BASH_SOURCE[0]%/*}/autopilot-procs.sh" ;; *) pl="autopilot-procs.sh" ;; esac
T_noprocs="Not checked: autopilot-procs.sh is missing next to this script."; T_procsfail="Not checked: the check failed."
[ "$lang" = ru ] && { T_noprocs="Не проверено: рядом с этим скриптом нет autopilot-procs.sh."; T_procsfail="Не проверено: проверка не сработала."; }
procs=""; if [ -f "$pl" ]; then procs="$("${BASH:-bash}" "$pl" list "$root" --lang "$lang" 2>/dev/null)"; [ -n "$procs" ] || procs="$T_procsfail"; fi

# --- write ----------------------------------------------------------------------------------------------------------------
bullets() {   # bullets <lines> -> the lines as a Markdown list (list lines kept as they are)
  local l
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    case "$l" in [-*+]\ *|' '*[-*+]\ *|[0-9]*.\ *) printf '%s\n' "$l" ;; *) printf -- '- %s\n' "$l" ;; esac
  done <<< "$1"
}
section() { printf '\n## %s\n\n' "$1"; if [ -n "$2" ]; then bullets "$2"; else printf '%s\n' "$T_none"; fi; }

tmp="$(mktemp "$d/.report.XXXXXX" 2>/dev/null)" || die "cannot create a file in $d"
{
  printf '# %s\n\n' "$T_title"
  printf '%s: `%s`' "$T_project" "$droot"
  [ -n "$br" ] && printf ' · %s: `%s`' "$T_branch" "$br"
  printf ' · %s: %s\n' "$T_generated" "$(fmt "$now" '%Y-%m-%d %H:%M')"
  if [ -n "$wt" ]; then
    printf '\n%s: `%s`' "$T_wt" "$wt"
    if [ "$wtok" = 0 ]; then
      if [ ! -d "$wt" ]; then st="$T_wtmiss"; elif [ "$W" = head ]; then st="$T_wthead"; else st="$T_wtbad"; fi
      if [ -n "$ref" ]; then printf ' — %s: %s `%s`' "$st" "$T_frombr" "$wbr"; else printf ' — %s; %s' "$st" "$T_brgone"; fi
    fi
    printf '\n'
  fi
  # shellcheck disable=SC2059
  [ "$switched" = 1 ] && printf "\n$T_switched\n" "\`$wbase\`"

  printf '\n## %s\n\n' "$H_goal"
  if [ -n "$goal" ]; then printf '%s' "$goal"; else printf '%s\n' "$T_none"; fi

  printf '\n## %s\n\n' "$H_ready"
  [ -n "$ready" ] && printf '%s: %s\n\n' "$T_readylog" "$ready"
  if [ "$total" -gt 0 ]; then
    # shellcheck disable=SC2059  # the format is one of the label strings above
    printf "$T_bar\n" "$met" "$total"
    [ -n "$openl" ] && { printf '\n%s\n\n' "$T_open"; printf '%s' "$openl"; }
    [ -n "$vstat" ] && printf '\n%s\n' "$vstat"
  else printf '%s\n' "$T_nobar"; fi
  [ -n "$vchg" ] && printf '\n## %s\n\n%s\n' "$H_barchg" "$vchg"

  printf '\n## %s\n\n' "$H_done"
  if [ -n "$done_items" ]; then printf '%s' "$done_items"; else printf '%s\n' "$T_none"; fi
  # shellcheck disable=SC2059
  [ "$older" -gt 0 ] && printf "\n$T_older\n" "$older"

  if [ -z "$top" ]; then printf '\n## %s\n\n%s\n' "${H_commits% *}" "$T_nogit"
  elif [ -z "$ref" ]; then
    # shellcheck disable=SC2059
    printf "\n## %s\n\n$T_nobranch\n" "${H_commits% *}" "\`${wbr:-?}\`"
  elif [ -z "$tag" ]; then printf '\n## %s\n\n%s\n' "${H_commits% *}" "$T_notag"
  else
    printf '\n## %s `%s`\n\n' "$H_commits" "$tag"
    # shellcheck disable=SC2059
    printf "$T_ncommits" "$ncommits"; [ -n "$short" ] && printf ' · %s' "$short"; printf '\n'
    if [ -n "$commits" ]; then
      printf '\n```text\n%s\n' "$commits"
      [ "$ncommits" -gt 60 ] && printf '… (+%s)\n' $((ncommits - 60))
      printf '```\n'
    fi
  fi
  # shellcheck disable=SC2059
  [ "${dirty:-0}" -gt 0 ] && printf "\n$T_dirty\n" "$dirty"

  section "$H_tests" "$gates"
  [ -n "$evid" ] && printf '\n## %s\n\n%s\n' "$H_evid" "$evid"
  if [ "$can_n" -gt 0 ]; then
    printf '\n## %s\n\n' "$H_canary"
    can_r=0; [ "$can_p" -gt 0 ] && can_r=$((can_f * 100 / can_p))   # no ?: here: bash 3.2 divides in both branches
    # shellcheck disable=SC2059  # the formats are label strings above
    printf "$T_canary\n\n" "$can_n" "$can_p" "$can_f" "$can_r" "$can_y"
    printf '%s' "$can_rows" | tail -n 5 | while IFS="$tab" read -r c_id c_f c_p c_v c_y c_k c_fp; do
      if [ "$c_k" = clean ] && [ "$c_fp" != - ]; then
        # shellcheck disable=SC2059
        printf -- "- \`%s\`: $T_cclean\n" "$c_id" "$c_fp"; continue
      fi
      # shellcheck disable=SC2059
      printf -- "- \`%s\`: $T_cround" "$c_id" "$c_f" "$c_p" "$c_v" "$c_y"
      # shellcheck disable=SC2059
      if [ "$c_k" != - ]; then printf " · $T_ckind" "$c_k"; fi; printf '\n'
    done
  fi
  if [ "$pr_n" -gt 0 ]; then
    pr_r=$((pr_p * 100 / pr_t))
    # shellcheck disable=SC2059  # the format is a label string above
    printf "\n## %s\n\n$T_probes\n" "$H_probes" "$pr_n" "$pr_p" "$pr_t" "$pr_r" "$pr_g" "$pr_gn"
  fi
  [ -n "$unverified" ] && section "$H_unver" "$unverified"
  section "$H_dec" "$decisions"
  section "$H_wait" "$waiting"
  [ -n "$stuck" ] && section "$H_stuck" "$stuck"

  printf '\n## %s\n\n' "$H_procs"
  if [ -n "$procs" ]; then printf '%s\n' "$procs"; else printf '%s\n' "$T_noprocs"; fi

  printf '\n## %s\n\n%s\n' "$H_limits" "${limits:-$T_nolimits}"

  printf '\n## %s\n\n' "$H_time"
  if [ -n "$start" ] && [ "$start" -le "$now" ]; then
    dur $((now - start)); printf '%s %s · %s %s · %s: %s\n' "$T_started" "$(fmt "$start" '%Y-%m-%d %H:%M')" "$T_now" "$(fmt "$now" '%Y-%m-%d %H:%M')" "$T_total" "$R"
  else printf '%s\n' "$T_notime"; fi
  printf '\n%s: %s\n' "$T_denials" "$dsum"
  # shellcheck disable=SC2059  # the format is a label string above
  [ "${loop_max:-0}" -gt 0 ] && printf "\n$T_loop\n" "$loop_max" "$loop_tool" "$loop_inc" "$loop_notes"

  # Commands are printed with every path and branch single-quoted: a space or a $(…) in a path stays inert when pasted.
  if [ "$iso" = 1 ] && [ -n "$ref" ]; then
    # Isolation: the user's checkout was never touched; the run waits on its branch for review. Never merged here.
    sq "${wfrom:-HEAD}...$wbr"; qrange="$R"; sq "$wbr"; qbr="$R"; sq "$wt"; qwt="$R"
    printf '\n## %s\n\n' "$H_merge"
    # shellcheck disable=SC2059
    printf "$T_untouched\n\n" "\`$droot\`"
    printf -- '- %s: `git diff %s`%s\n' "$T_review" "$qrange" "$( [ "$wtok" = 1 ] && printf ' · `%s`' "$wt")"
    printf -- '- %s `git merge %s` %s\n' "$T_merge" "$qbr" "$T_mergenote"
    # The run's own worktree only (also a missing one: git then forgets just that registration) — never a global
    # `git worktree prune`, and nothing for a recorded folder that is not this run's worktree.
    rmwt=""
    if [ -n "$wt" ] && { [ "$wtok" = 1 ] || [ ! -e "$wt" ] || [ "$W" = head ]; }; then rmwt="\`git worktree remove $qwt\`"; fi
    printf -- '- %s: %s`git branch -d %s`\n' "$T_cleanup" "${rmwt:+$rmwt · }" "$qbr"
    printf '\n## %s\n\n' "$H_rollback"
    # shellcheck disable=SC2059
    printf "$T_discard\n" "${rmwt:+$rmwt $T_and }\`git branch -D $qbr\`"
  elif [ "$iso" = 1 ]; then
    # Isolation, but the run's branch is gone (merged or deleted): nothing to reset — HEAD is the user's own work.
    printf '\n## %s\n\n%s\n' "$H_rollback" "$T_norollback"
  elif [ -n "$tag" ]; then
    sq "$tag"; qtag="$R"; sq "$tag..HEAD"; qrng="$R"
    # A reset only on the run's own autopilot/* branch, and never to a worktree run's start tag (it was put on the
    # user's own branch): anywhere else `git reset --hard` would discard the user's commits and uncommitted changes.
    # With a run file the run's own branch is known exactly: autopilot/<ts> of its tag, and the tag must be the run's.
    case "$br" in autopilot/*) onrun=1 ;; *) onrun=0 ;; esac
    if [ -n "$rmode" ] && { [ "$br" != "$runbr" ] || [ "$tag" != "$rtag" ]; }; then onrun=0; fi
    if [ "$onrun" = 1 ] && ! recbase "$tag"; then
      # Branch mode leaves the checkout on the run's branch: the non-destructive ways out come first (merge it into
      # the branch the run started from, or go back to that branch and keep the run's branch), the reset last.
      # The start branch: the one local branch besides autopilot/* that contains the start tag (as autopilot-deliver.sh).
      # A start with uncommitted changes tagged its snapshot commit on the run's branch: "State before autopilot",
      # with a "Staged before autopilot" commit under it when part of the changes was staged. The start branch
      # contains the first commit below the snapshots (the base); the switch back leaves the changes in them, and
      # cherry-picking base..tag brings all of them back.
      sref="refs/tags/$tag"; snap=0; k=0
      while [ "$k" -lt 3 ]; do
        case "$(gw_ log -1 --format=%s "$sref" 2>/dev/null)" in
          "State before autopilot"|"Staged before autopilot")
            gw_ rev-parse -q --verify "$sref^" >/dev/null 2>&1 || break
            sref="$sref^"; snap=1 ;;
          *) break ;;
        esac
        k=$((k + 1))
      done
      sbase="$(gw_ rev-parse --short "$sref" 2>/dev/null)"
      # %(refname), not :short: a tag named like the branch would make it "heads/<name>", which git switch refuses
      obr="$(gw_ for-each-ref --format='%(refname)' --contains "$sref" refs/heads 2>/dev/null | sed 's|^refs/heads/||' | grep -v '^autopilot/')"
      [ -n "$obr" ] && [ "$(printf '%s\n' "$obr" | wc -l | tr -d ' ')" = 1 ] || obr=""
      # the run file's from= (the branch the start saw checked out) wins over the guess while that branch exists
      rfrom=""; i=0
      if [ -f "$d/run" ] && [ ! -L "$d/run" ]; then
        while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
          i=$((i + 1)); ln="${ln%"$cr"}"; case "$ln" in from=*) rfrom="${ln#from=}"; break ;; esac
        done < "$d/run"
      fi
      if [ -n "$rfrom" ] && [ "$tag" = "$rtag" ] && gw_ show-ref --verify -q "refs/heads/$rfrom" 2>/dev/null; then obr="$rfrom"; fi
      case "$obr" in -*|*[[:cntrl:]]*) obr="" ;; esac   # any other name is safe: sq quotes it
      sq "$br"; qbr="$R"
      if [ -n "$obr" ]; then sq "$obr"; qobr="$R"; else qobr="$T_yourbr"; fi
      printf '\n## %s\n\n' "$H_merge"
      printf -- '- %s: `git diff %s...%s`\n' "$T_review" "$qobr" "$qbr"
      printf -- '- %s `git switch %s` · `git merge %s` %s\n' "$T_merge" "$qobr" "$qbr" "$T_mergenote"
      printf -- '- %s: `git branch -d %s`\n' "$T_cleanup" "$qbr"
      printf '\n## %s\n\n' "$H_rollback"
      # shellcheck disable=SC2059
      printf -- "- $T_switchback" "\`git switch $qobr\`"
      # shellcheck disable=SC2059
      if [ "$snap" = 1 ] && [ -n "$sbase" ]; then sq "$sbase..$tag"; printf " — $T_snapnote\n" "$R"; else printf '\n'; fi
      printf -- '- '
    else
      printf '\n## %s\n\n' "$H_rollback"
    fi
    # shellcheck disable=SC2059
    if recbase "$tag"; then printf "$T_noreset_rec\n" "$qtag" "$qrng"; added=""
    elif [ "$onrun" = 0 ]; then printf "$T_noreset_br\n" "\`$br\`" "$qtag" "$qrng"; added=""
    else printf "$T_reset\n" "$qtag"; fi
    if [ -n "$added" ]; then
      printf '\n%s\n\n' "$T_added"
      i=0; while IFS= read -r f; do i=$((i + 1)); [ "$i" -le 20 ] && printf -- '- `%s`\n' "$f"; done <<< "$added"
      [ "$i" -gt 20 ] && printf -- '- …\n'
    fi
  fi

  # Commit signing (autopilot-sign.sh at start): the run file of this run says sign=off when its commits are unsigned
  unsigned=""
  if [ -n "${rtag:-}" ] && [ -f "$d/run" ] && [ ! -L "$d/run" ] && grep -q '^sign=off' "$d/run" 2>/dev/null; then
    case "$(sed -n 's/^signwhy=//p' "$d/run" | head -n 1 | tr -d '\r')" in asks) sw="$T_sig_asks" ;; never) sw="$T_sig_never" ;; *) sw="$T_sig_fails" ;; esac
    # shellcheck disable=SC2059
    unsigned="$(printf "$T_unsigned" "$sw" "$rtag")"
    printf '\n%s\n' "$unsigned"
  fi

  # deliver=pr (autopilot-deliver.sh): the draft pull request this run was delivered as
  # only the PR of this run's branch: a pr file left by an earlier run is not this run's delivery
  pru=""; [ -f "$d/pr" ] && [ ! -L "$d/pr" ] && case "$tag" in autopilot-start-?*) ;; *) false ;; esac && grep -q -x -F "branch=autopilot/${tag#autopilot-start-}" "$d/pr" 2>/dev/null \
    && pru="$(grep -m 1 '^url=https://github.com/' "$d/pr" 2>/dev/null | cut -c5-300)"
  # its state as delivery last saw it (state=draft or ready; the user may have marked it ready since): never a guess
  prs=""; [ -n "$pru" ] && prs="$(grep -m 1 '^state=' "$d/pr" 2>/dev/null | cut -c7-20 | tr -d '\r')"
  case "$prs" in draft) prs="draft: review it, mark it ready and merge it yourself" ;; ready) prs="ready: review it and merge it yourself" ;; *) prs="review it and merge it yourself" ;; esac
  case "$pru" in https://github.com/*/pull/[0-9]*) printf '\n## Pull request\n\n%s (%s)\n' "$pru" "$prs" ;; esac
  printf '\n## %s\n\n%s\n\n~~~markdown\n' "$H_pr" "$T_paste"
  printf '%s\n\n' "$P_sum"
  if [ -n "$goal" ]; then
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 3 ] && { item "$l"; printf '%s\n' "$R"; }; done <<< "$goal"
  else printf '%s\n' "$T_none"; fi
  printf '\n%s\n\n' "$P_chg"
  if [ -n "$done_items" ]; then
    # The log's time bookkeeping ("— estimate 1 h, took 2 h") is not for reviewers.
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 10 ] && { item "$l"; R="${R%% — estimate *}"; R="${R%% — оценка *}"; printf -- '- %s\n' "$R"; }; done <<< "$done_items"
  else printf '%s\n' "$T_none"; fi
  printf '\n%s\n\n' "$P_test"
  if [ -n "$gates" ]; then
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 8 ] && { item "$l"; printf -- '- %s\n' "$R"; }; done <<< "$gates"
  else printf -- '- %s\n' "$P_nogates"; fi
  printf '\n%s\n\n' "$P_notes"
  if [ -n "$decisions" ]; then
    while IFS= read -r l; do [ -n "$l" ] || continue; item "$l"; printf -- '- %s\n' "$R"; done <<< "$decisions"
  fi
  if [ -n "$ready" ]; then printf -- '- %s: %s\n' "$T_readiness" "$ready"
  elif [ "$total" -gt 0 ]; then printf -- '- %s: %s/%s\n' "$T_readiness" "$met" "$total"; fi
  [ -n "$vstat" ] && printf -- '- %s\n' "${vstat%%"$nl"*}"
  [ -n "$unsigned" ] && printf -- '- %s\n' "$unsigned"
  if [ -n "$tag" ]; then
    # shellcheck disable=SC2059
    printf -- "- $T_ncommits" "$ncommits"; [ -n "$short" ] && printf ' · %s' "$short"; printf '\n'
  fi
  printf '~~~\n'
} > "$tmp" || { rm -f "$tmp"; die "cannot write $tmp"; }
[ -L "$out" ] && rm -f "$out"   # a planted link goes away (rename replaces it too, but not Cygwin-style links)
mv -f "$tmp" "$out" || { rm -f "$tmp"; die "cannot write $out"; }
# receipt.json: a hash chain over the run's commits (scripts/autopilot-receipt.py; verify with tools/verify.py).
# Best effort: needs python and a start tag; never fails or changes the report.
if [ -n "$top" ] && [ -n "$tag" ] && [ -n "${ref:-}" ]; then
  for pyc in python3 python py; do
    command -v "$pyc" >/dev/null 2>&1 || continue
    pya=""; [ "$pyc" = py ] && pya="-3"   # the Windows launcher needs -3 to pick Python 3
    # shellcheck disable=SC2086
    if "$pyc" $pya -I -c 'import json, sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
      "$pyc" $pya -I "$(dirname "${BASH_SOURCE[0]}")/autopilot-receipt.py" build --repo "$gr" --base "$tag" --ref "$ref" \
        --flight "$d/receipt-log.jsonl" --out "$d/receipt.json" >/dev/null || :   # stderr (e.g. "signing requested but ...") reaches the caller
      break
    fi
  done
fi
printf '%s\n' "$out"
