#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — PR delivery: at the end of a run, pushes the run's own branch and opens (or updates) a
# DRAFT pull request with the review packet's PR description. Opt-in: deliver=pr; the default deliver=local does nothing.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-deliver.sh [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
#         bash autopilot-deliver.sh --check [project dir]   (autopilot-doctor.sh: the origin, config and gh checks only,
#         no run needed, nothing pushed or written; one line "deliver: check: ok: <owner/repo>" or
#         "deliver: check: repo|gh: <reason>")
#         Run it after autopilot-report.sh (references/stopping.md): the PR body is report.md's PR description.
# Reads:  deliver= from <config>/autopilot.conf (else the [autopilot] section of <config>/vobank.conf), taint= the same
#         way; .claude/autopilot/{run,worktree,log.md,report.md}; the session's taint record
#         <config>/autopilot-taint/<$CLAUDE_CODE_SESSION_ID>.
# Checks, in this order (the first that fails skips delivery, says why, and changes nothing):
#         deliver=pr; the state folder is the project's own (no links); a run file with this run's start tag; git; the
#         run's worktree (mode=worktree: the record's worktree=, a worktree of this project's repository); no grafts
#         file and no GIT_GRAFT_FILE / GIT_REPLACE_REF_BASE (replace refs are ignored: GIT_NO_REPLACE_OBJECTS for every
#         git command, the push included); the run's branch autopilot/<ts> exists (resolved once: that commit is what
#         is checked and pushed); the start tag still marks the run file's tagsha= (recorded at the start, carried
#         over by a continued start; no tagsha= refuses) and is an ancestor of the branch; started= is there and not in
#         the future; at least one commit since
#         the start tag; origin is on GitHub (remote.origin.url as written: https:// or ssh:// or user@ on github.com
#         or www.github.com, any case; no port, no extra path) and its effective address (after insteadOf,
#         pushInsteadOf, pushurl) is the same GitHub repository; the repository's own config (.git/config and the
#         worktree's config.worktree, never the user's global config) sets nothing that changes where or how the push
#         travels or who sees the credentials (credential helpers, core.askPass, core.sshCommand, core.gitProxy,
#         proxies, TLS trust and sslVerify, curloptResolve, extraHeader, url.*.insteadOf / pushInsteadOf,
#         remote.origin.pushurl/proxy/receivepack/uploadpack/vcs/mirror, includes); gh is installed and its active
#         account logged in (told apart from GitHub being unreachable or answering with an error); the session is
#         not tainted while taint=on (a pull request is a push: the taint guard's rule holds, and only the user's
#         next message clears it; deliver= and taint= are read with the guard's rules: '#' comments, spaces ignored,
#         the first line wins); report.md has a PR description; then, against origin's live listing only (never the
#         clone's refs/remotes): no commit the push would publish is a start snapshot (subject "State before
#         autopilot" / "Staged before autopilot" or the line "Autopilot-Snapshot: yes"; this run's own or another
#         run's), every commit below the start tag is on origin (else: the clone is behind origin — fetch advice — or
#         a local-only start branch), and no commit above the start tag that origin lacks is also on a local branch of
#         the user's (any but autopilot/*, lane/*, wt/*, worktree-agent-*), makes the same change as one of the
#         user's local-only commits (patch-id), or is older than the run's start (the run file's started=, required).
#         Squashes and hand copies are not caught (a documented limit). git log is read with UTF-8 output and no
#         signature lines whatever the repository's config says.
# Does:   git push origin <the checked commit>:refs/heads/autopilot/<ts> — only that branch, never another branch,
#         a tag (--no-follow-tags), a submodule or --force, hooks not skipped; then, when an open PR has that head, it
#         replaces only the autopilot section of its body (between <!-- autopilot:start --> and
#         <!-- autopilot:end -->; the user's text around it stays; without both markers the body is left alone), else
#         gh pr create --draft into the branch the run started from (the worktree record's from=; else the one local
#         branch besides autopilot/* and the run's lanes (lane/*, wt/*, worktree-agent-*) that contains the start
#         tag; else origin's default branch, and the output says
#         why). Title: the first item of the PR description's first section (else "Autopilot run <ts>"). Each network
#         step has a time limit (60 s, 15 s with --check; a stopped step takes up to the limit + 2 s: whole seconds,
#         then the kill; --check has two steps that can be slow (gh auth status, then one API call), so at most
#         about 34 s; AUTOPILOT_DELIVER_TIMEOUT for
#         tests; AUTOPILOT_DELIVER_TEST_ORIGIN, tests only,
#         names a local bare repository accepted as the effective address).
# Writes: .claude/autopilot/pr (url=, number=, branch=, state=draft|ready, at=), a "PR: <url> (<state>)" line in
#         log.md when the state differs from that PR's last line, and the PR's line in report.md (replaced when the
#         report already has one, else a "Pull request" section at its end). Never merges, marks ready, requests
#         reviewers, comments, closes or deletes anything; never fetches.
# Output: one line "deliver: off" / "deliver: skipped: <reason>" (nothing was pushed) / "deliver: pushed: <reason>" (the
#         branch is on origin, the PR step failed) / "deliver: unknown: ..." (the push or gh pr create hit the time
#         limit and was stopped) / "deliver: created <url>" / "deliver: updated <url>" (the push updated the open PR;
#         a "tell user:" line says when its description was not replaced, and why),
#         then "tell user: ..." lines. Exit 0 in every case (delivery never blocks switching autopilot off); 2 on a
#         usage error.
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

check=0; [ "${1:-}" = --check ] && { check=1; shift; }
[ $# -le 1 ] || { echo "usage: autopilot-deliver.sh [--check] [project dir]" >&2; exit 2; }
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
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
d="$root/.claude/autopilot"; logpath "$root"; log="$R"; rep="$d/report.md"; runf="$d/run"; rec="$d/worktree"
limit="${AUTOPILOT_DELIVER_TIMEOUT:-60}"; case "$limit" in ''|*[!0-9]*|0) limit=60 ;; esac
[ "$check" = 1 ] && [ -z "${AUTOPILOT_DELIVER_TIMEOUT:-}" ] && limit=15   # the doctor waits for it: a shorter limit
br=""; kind=repo   # kind: what a --check failure is about (repo: this project; gh: the GitHub CLI or GitHub itself)

skip() {   # skip <reason>: nothing was pushed or opened
  if [ "$check" = 1 ]; then printf 'deliver: check: %s: %s\n' "$kind" "$1"; exit 0; fi
  printf 'deliver: skipped: %s\n' "$1"
  if [ -n "$br" ]; then printf 'tell user: no pull request was opened (%s); the run'"'"'s commits stay on %s\n' "$1" "$br"
  else printf 'tell user: no pull request was opened (%s)\n' "$1"; fi
  exit 0
}
lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }
# setting <key> -> R: its value in the effective settings, read as the taint guard reads taint= (autopilot-taint.sh
# tainton) and as guide.md documents: a byte-order mark and CR dropped, '#' starts a comment anywhere, spaces around
# the key and in the value ignored, the FIRST line with the key wins. Same rules for deliver= and taint=, so the guard
# and this script can never disagree about whether taint is on.
settings=""
setting() {
  local ln k i=0; R=""
  while [ "$i" -lt 500 ] && IFS= read -r ln; do
    i=$((i + 1)); ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln%"$cr"}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"
    [ "$k" = "$1" ] || continue
    R="${ln#*=}"; R="${R//[[:space:]]/}"; R="$(lc "$R")"; return 0
  done <<< "$settings"
  return 1
}

# 1. opt-in
settings="$(confcat "$cfgdir" 2>/dev/null)"
setting deliver; deliver="$R"
setting taint; taint="$R"
[ "$check" = 1 ] || [ "$deliver" = pr ] || { echo "deliver: off"; exit 0; }

# 2. the run: its own state, its start tag, its branch, its checkout (--check: only git and the repository)
tag=""; mode=""; tagsha=""; started=""; i=0
if [ "$check" = 0 ]; then
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && skip "the state folder is reached through a link (foreign state)"
[ -f "$runf" ] && [ ! -L "$runf" ] || skip "no run file in .claude/autopilot (not an autopilot run)"
while [ "$i" -lt 16 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"
  case "$ln" in tag=*) [ -z "$tag" ] && tag="${ln#tag=}" ;; mode=*) [ -z "$mode" ] && mode="${ln#mode=}" ;;
    tagsha=*) [ -z "$tagsha" ] && tagsha="${ln#tagsha=}" ;; started=*) [ -z "$started" ] && started="${ln#started=}" ;; esac
done < "$runf"
case "$tag" in autopilot-start-[0-9]*) ;; *) skip "the run file names no start tag" ;; esac
case "$tag" in *[!A-Za-z0-9._-]*) skip "the run file's tag is not a tag name" ;; esac
br="autopilot/${tag#autopilot-start-}"
fi
command -v git >/dev/null 2>&1 || skip "git is not installed"
gw="$root"; from=""
git_() { git -c core.fsmonitor=false -C "$gw" "$@"; }
# git log, read the same whatever the repository's config says: UTF-8 text, no signature lines in the output
glog() { git_ -c i18n.logOutputEncoding=UTF-8 -c log.showSignature=false log --no-show-signature --encoding=UTF-8 "$@"; }
commondir() {   # commondir <dir>: the physical path of the repository's shared .git folder ("" when not a repository)
  local c; c="$(git -c core.fsmonitor=false -C "$1" rev-parse --git-common-dir 2>/dev/null | tr -d '\r')" || return 0
  [ -n "$c" ] || return 0
  case "$c" in /*|[A-Za-z]:[/\\]*) ;; *) c="$1/$c" ;; esac
  (cd "$c" 2>/dev/null && pwd -P)
}
if [ "$mode" = worktree ]; then
  [ -f "$rec" ] && [ ! -L "$rec" ] || skip "the run used a worktree but its record is missing"
  wt=""; rbr=""; rbase=""; i=0
  while [ "$i" -lt 16 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in
      worktree=*) [ -z "$wt" ] && wt="${ln#worktree=}" ;;
      branch=*) [ -z "$rbr" ] && rbr="${ln#branch=}" ;;
      base=*) [ -z "$rbase" ] && rbase="${ln#base=}" ;;
      from=*) [ -z "$from" ] && from="${ln#from=}" ;;
    esac
  done < "$rec"
  [ "$rbase" = "$tag" ] && [ "$rbr" = "$br" ] || skip "the worktree record belongs to another run"
  case "$wt" in /*|[A-Za-z]:[/\\]*) ;; *) skip "the worktree record's path is not absolute" ;; esac
  [ -n "$wt" ] && [ -d "$wt" ] || skip "the run's worktree is gone (merged or removed)"
  # the record must name a worktree of THIS project's repository, never another clone with a matching branch and tag
  wcd="$(commondir "$wt")"; pcd="$(commondir "$root")"
  [ -n "$wcd" ] && [ -n "$pcd" ] && [ "$wcd" -ef "$pcd" ] || skip "the worktree record names a folder outside this project's repository"
  gw="$wt"
fi
git_ rev-parse --is-inside-work-tree >/dev/null 2>&1 || skip "the project is not a git repository"
# --check: a run in progress whose run file has no tagsha= (started by an older autopilot) will end without a PR
if [ "$check" = 1 ] && [ -f "$d/on" ] && [ -f "$runf" ] && [ ! -L "$runf" ] && grep -q '^tag=autopilot-start-' "$runf" 2>/dev/null \
   && { ! grep -q '^tagsha=' "$runf" 2>/dev/null || ! grep -q '^started=' "$runf" 2>/dev/null; }; then
  skip "the run in progress was started by an older autopilot (its run file has no tagsha= or started=), so delivery will refuse it at the end; deliver that run yourself (git push origin <its autopilot/ branch>, then gh pr create --draft), the next run delivers normally"
fi
# What is published is decided from the repository's real objects: replace refs (git replace --graft) and grafts can
# make any commit look like a descendant of origin's history, and the run could have written them. Every git command
# below runs without replace refs (GIT_NO_REPLACE_OBJECTS, inherited by the push's own rev-list and pack-objects);
# a grafts file or a graft/replace setting in the environment refuses.
export GIT_NO_REPLACE_OBJECTS=1
[ -z "${GIT_GRAFT_FILE:-}" ] && [ -z "${GIT_REPLACE_REF_BASE:-}" ] || skip "GIT_GRAFT_FILE or GIT_REPLACE_REF_BASE is set in the environment: they change which commits git sees, so what would be published cannot be checked; unset them (unset GIT_GRAFT_FILE GIT_REPLACE_REF_BASE) and run delivery again"
gf="$(git_ rev-parse --git-path info/grafts 2>/dev/null | tr -d '\r')"
case "$gf" in ''|/*|[A-Za-z]:[/\\]*) ;; *) gf="$gw/$gf" ;; esac
[ -z "$gf" ] || [ ! -e "$gf" ] || skip "this repository has a grafts file ($gf): it changes which commits git sees, so what would be published cannot be checked; remove it (it is deprecated; git replace is the modern form), or deliver yourself"
if [ "$check" = 0 ]; then
# the branch is resolved once: every check below and the push use this commit, so a commit that lands on the branch
# in between is never pushed unchecked
brsha="$(git_ rev-parse -q --verify "refs/heads/$br^{commit}" 2>/dev/null | tr -d '\r')"
[ -n "$brsha" ] || { b0="$br"; br=""; skip "the run's branch $b0 does not exist"; }
git_ rev-parse -q --verify "refs/tags/$tag" >/dev/null 2>&1 || skip "the run's start tag $tag does not exist"
# the start tag must still mark the commit it marked when the run started (the run file's tagsha=, written by
# autopilot-start.sh): a moved tag would change which commits count as the run's and which as already published
case "$tagsha" in
  '') skip "the run file has no tagsha= (the run was started by an older autopilot), so it cannot be checked that the start tag $tag still marks where the run began. Look at what the branch would publish (git fetch origin, then git log --oneline $br --not --remotes=origin); if all of it may be public, deliver yourself: git push origin $br, then gh pr create --draft --head $br" ;;
esac
case "${#tagsha}" in 40|64) ;; *) tagsha="x" ;; esac
case "$tagsha" in *[!0-9a-f]*) skip "the run file's tagsha= is invalid (not a full commit id), so the start cannot be checked; deliver yourself: git push origin $br, then gh pr create --draft --head $br, after checking git log --oneline $tag..$br and below" ;; esac
tnow="$(git_ rev-parse -q --verify "refs/tags/$tag^{commit}" 2>/dev/null | tr -d '\r')"
[ "$tnow" = "$tagsha" ] || skip "the start tag $tag no longer points at the commit it marked when the run started (${tagsha:0:12}; now ${tnow:0:12}): it was moved, so which commits are the run's cannot be told; put it back (git tag -f $tag $tagsha) or deliver yourself"
# the run's branch must still grow from where the run began: a branch reset or rebased elsewhere carries commits that
# cannot be told apart from the run's
git_ merge-base --is-ancestor "$tagsha" "$brsha" 2>/dev/null || skip "the start tag $tag is not on the run's branch $br any more (the branch was reset or rebased away from where the run began), so the run's own commits cannot be told from others; nothing was pushed. Rebuild the branch on the tag (git checkout $br, then git rebase --onto $tag <the commit the run's work sits on>), or, if everything on it may be public (git log --oneline $br --not --remotes=origin), deliver yourself: git push origin $br, then gh pr create --draft --head $br"
# when the run started: the run file's started= (autopilot-start.sh, carried over by a continued start). Without it
# (a run started by an older autopilot) nothing is guessed: the start commit's own time can be much earlier.
case "$started" in
  '') skip "the run file has no started= (the run was started by an older autopilot), so commits merged in from before the run cannot be told apart. Look at what the branch would publish (git fetch origin, then git log --oneline $br --not --remotes=origin); if all of it may be public, deliver yourself: git push origin $br, then gh pr create --draft --head $br" ;;
  *[!0-9]*|??????????????*) skip "the run file's started= is not a time (epoch seconds); deliver yourself after checking git log --oneline $br --not --remotes=origin: git push origin $br, then gh pr create --draft --head $br" ;;
esac
started=$((10#$started))
# not earlier than a year before the start commit itself: a run file edited to started=1 would switch the time check off
tct="$(glog -1 --format=%ct "$tagsha" 2>/dev/null | tr -d '\r')"
case "$tct" in ''|*[!0-9]*) skip "the start commit's time could not be read (git failed in this clone), so nothing was pushed: run git fsck, then deliver again" ;; esac
[ "$started" -ge $((tct - 31622400)) ] || skip "the run file's started= is more than a year before the start commit (edited, or a clock far off), so commit times cannot be compared; check git log --format='%h %cd %s' $br --not --remotes=origin and deliver yourself: git push origin $br, then gh pr create --draft --head $br"
# a tighter anchor where git kept it: the run's branch's own creation entry in its reflog ("branch: Created from ...";
# start.sh records started= just before it creates the branch). Missing or expired reflogs leave the year bound.
bct="$(glog -g --date=unix --format='%gd%x09%gs' "refs/heads/$br" 2>/dev/null | tr -d '\r' | tail -n 1 | awk -F '\t' '$2 ~ /^branch: Created from / { t = $1; sub(/.*@\{/, "", t); sub(/\}.*/, "", t); print t }')"
case "$bct" in ''|*[!0-9]*) ;; *)
  [ "$started" -ge $((bct - 3600)) ] || skip "the run file's started= is more than an hour before the run's branch $br was created (its reflog), so it was edited or the clock was far off and commit times cannot be compared; check git log --format='%h %cd %s' $br --not --remotes=origin and deliver yourself: git push origin $br, then gh pr create --draft --head $br" ;;
esac
tnow0="${EPOCHSECONDS:-$(date +%s)}"
[ "$started" -le $((tnow0 + 300)) ] || skip "the run file's started= is in the future (this computer's clock was set back since the run started, or the file was edited), so commit times cannot be compared; check git log --format='%h %cd %s' $br --not --remotes=origin and deliver yourself: git push origin $br, then gh pr create --draft --head $br"
n="$(git_ rev-list --count "$tagsha..$brsha" 2>/dev/null)"
case "$n" in ''|*[!0-9]*) n=0 ;; esac
[ "$n" -gt 0 ] || skip "the run made no commits"
fi

# 3. GitHub, gh, taint
url="$(git_ config --get remote.origin.url 2>/dev/null | tr -d '\r')"
[ -n "$url" ] || skip "the project has no origin remote"
# the host in any case, with or without www. and user info (https://user:token@github.com/...); an ssh host alias
# (git@github-work:...) cannot be told apart from another server, so it is not taken for GitHub
# ghslug <url> -> R = owner/repository when <url> is a GitHub address git would really send to github.com: https://
# or ssh:// or scp-like user@host:path; host github.com or www.github.com in any case; user info only of the URL
# user-info characters. Anything git might read another way (\ ? # spaces, control characters, a port, two @) is
# refused: "https://evil\@github.com/o/r" goes to evil, not GitHub.
ghslug() {
  local u="$1" ui h s scp=0; R=""
  case "$u" in *[[:space:][:cntrl:]\\?#]*|'') return 1 ;; esac
  case "$(lc "${u%%:*}")" in https|ssh) u="${u#*://}" ;; *) case "$u" in *://*) return 1 ;; *@*) scp=1 ;; *) return 1 ;; esac ;; esac
  case "$u" in *@*) ui="${u%%@*}"
    if [ "$scp" = 1 ]; then   # scp-like user@host:path: "evil:x@github.com:o/r" goes to the host evil
      case "$ui" in ''|*[!A-Za-z0-9._-]*) return 1 ;; esac
    else
      case "$ui" in ''|*[!A-Za-z0-9._~%!\$\&\'\(\)*+,\;=:-]*) return 1 ;; esac
    fi
    u="${u#*@}" ;; esac
  h="${u%%[:/]*}"; s="${u#"$h"}"; s="${s#[:/]}"
  case "$(lc "$h")" in github.com|www.github.com) ;; *) return 1 ;; esac
  s="${s%/}"; s="${s%.git}"
  case "$s" in */*/*|/*|*/|*[!A-Za-z0-9._/-]*|'') return 1 ;; */*) R="$s" ;; *) return 1 ;; esac
}
ghslug "$url" || skip "origin is not on GitHub (or its address is not https://github.com/owner/repository or git@github.com:owner/repository)"
slug="$R"
# git sends to the address after url.<base>.insteadOf / pushInsteadOf and remote.origin.pushurl: that effective address
# must be the same GitHub repository, or the branch would land in one place while the pull request is opened in another
fu="$(git_ remote get-url origin 2>/dev/null | tr -d '\r')"; pu="$(git_ remote get-url --push --all origin 2>/dev/null | tr -d '\r')"
[ -n "$fu" ] || skip "origin's address could not be read (git remote get-url needs git 2.7 or newer)"
[ "$pu" = "$fu" ] || skip "origin pushes to a different address than it fetches from (remote.origin.pushurl or pushInsteadOf)"
# AUTOPILOT_DELIVER_TEST_ORIGIN (tests only): a local bare repository that stands in for GitHub, accepted as the
# effective address only when it is exactly that path and really is a local bare repository (nothing leaves the machine)
tor="${AUTOPILOT_DELIVER_TEST_ORIGIN:-}"
if [ -n "$tor" ] && { [ ! -d "$tor" ] || [ "$(git --git-dir="$tor" rev-parse --is-bare-repository 2>/dev/null)" != true ]; }; then tor=""; fi
if [ -z "$tor" ] || [ "$fu" != "$tor" ]; then
  ghslug "$fu" && [ "$(lc "$R")" = "$(lc "$slug")" ] \
    || skip "origin's address is rewritten to somewhere else (url.<base>.insteadOf in your git config): the push would not go to $slug on GitHub"
fi
# The address is not all: the repository's own config can still send the push elsewhere, unverified, or with the
# credentials shown to another program (a credential helper or askPass program, a program run for ssh or as a proxy,
# a proxy, no or another TLS trust, a forced DNS answer, extra headers, an address rewrite, another transport helper,
# a mirror push, include files that could set any of these). The user's global config is theirs; the repository's
# config (.git/config, and the worktree's own config.worktree when extensions.worktreeConfig is on) may have been
# written during the run, so those keys refuse here. Only the test origin's own insteadOf (tests only) is accepted.
ovrre='^(core\.(sshcommand|askpass|gitproxy)|credential\..*helper|http\..*(proxy.*|sslverify|sslcainfo|sslcapath|curloptresolve|extraheader)|url\..*\.(insteadof|pushinsteadof)|remote\.origin\.(pushurl|proxy|receivepack|uploadpack|vcs|mirror)|include\.path|includeif\..*)$'
ovr="$( { git_ config --local --name-only --get-regexp "$ovrre"; git_ config --worktree --name-only --get-regexp "$ovrre"; } 2>/dev/null \
  | tr -d '\r' | { if [ -n "$tor" ]; then grep -v -x -F "url.$tor.insteadof"; else cat; fi; } | sort -u | head -n 3 | tr '\n' ' ')"
[ -z "$ovr" ] || skip "this repository's own git config changes where or how the push travels or who sees your credentials (${ovr% }): remove it (git config --unset, also --worktree), or deliver yourself"
kind=gh
command -v gh >/dev/null 2>&1 || skip "the GitHub CLI (gh) is not installed"

tmpd="$(mktemp -d 2>/dev/null)" || skip "no temporary folder"
trap 'rm -rf "$tmpd"' EXIT
# timed <file stem> <program> [args...]: runs it with stdout/stderr in $tmpd/<stem>.out/.err; 124 after $limit seconds.
# The program must be an external command, never a shell function: then $! is the program itself, and the kill on
# the time limit stops it (a function would run in a subshell whose kill leaves the program running on its own).
# Time is read from $SECONDS, never counted in sleeps: one "sleep 0.1" costs about 0.25 s on Windows (a process start).
# $SECONDS ticks in whole seconds, so "more than limit" gives every step at least $limit s (at most one more).
timed() {
  local stem="$1" pid t0=$SECONDS; shift
  "$@" > "$tmpd/$stem.out" 2> "$tmpd/$stem.err" < /dev/null &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - t0)) -gt "$limit" ]; then
      kill "$pid" 2>/dev/null; sleep 1; kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 124
    fi
    sleep 0.1
  done
  wait "$pid"
}
# GH: gh run through env with MSYS2_ARG_CONV_EXCL='*' so Git Bash passes every argument as written (a title such as
# "/status shows the PR" would otherwise reach gh.exe as "C:/Program Files/Git/status ..."); harmless elsewhere.
GH=(env "MSYS2_ARG_CONV_EXCL=*" gh)
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1 GH_HOST=github.com   # -R owner/repo means github.com, never $GH_HOST
# gh auth status fails the same way for a token GitHub refuses and for a GitHub it cannot reach ("The token in keyring
# is invalid" in both cases, gh 2.x): when it fails without saying "not logged in", one small API call tells them
# apart ("HTTP 401" / Bad credentials: the login; another HTTP status: GitHub answered with an error; a connection
# error or the time limit: the network). --active: only the account gh uses counts, never a stale inactive one (plain
# gh auth status fails when ANY account of the host does); gh before 2.57.0 has no --active, then the plain form, and
# there a failure that the API call does not confirm (it answers with the active account's token) is a stale inactive
# account, not a problem with the login gh uses.
plain=0
timed auth "${GH[@]}" auth status --active -h github.com; rc=$?
if [ "$rc" != 0 ] && [ "$rc" != 124 ] && grep -q -i "unknown flag" "$tmpd/auth.err" 2>/dev/null; then
  timed auth "${GH[@]}" auth status -h github.com; rc=$?; plain=1
fi
if [ "$rc" = 124 ]; then skip "cannot reach GitHub: gh auth status did not answer within $limit s (offline, or a proxy or firewall in the way)"
elif [ "$rc" != 0 ]; then
  if grep -q -i "not logged in" "$tmpd/auth.out" "$tmpd/auth.err" 2>/dev/null; then
    skip "gh is not logged in to github.com (run gh auth login yourself)"
  fi
  timed probe "${GH[@]}" api --hostname github.com zen; rc=$?
  pe="$(tr -d '\r' < "$tmpd/probe.err" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 1)"; pe="${pe:0:160}"
  if [ "$rc" = 124 ]; then skip "cannot reach GitHub: it did not answer within $limit s (offline, or a proxy or firewall in the way)"
  elif grep -q -E "\(HTTP 401\)|Bad credentials" "$tmpd/probe.out" "$tmpd/probe.err" 2>/dev/null; then
    skip "gh's login for github.com is no longer valid (run gh auth login -h github.com yourself)"
  elif grep -q -E "\(HTTP [0-9][0-9][0-9]\)" "$tmpd/probe.err" 2>/dev/null; then
    skip "GitHub answered gh with an error (${pe:-an HTTP error}), such as a rate limit: try again later"
  elif [ "$rc" != 0 ]; then skip "cannot reach GitHub (${pe:-gh could not connect}): check the network, then run delivery again"
  elif [ "$plain" = 1 ]; then :   # gh without --active: the API works with the active account, so the login is fine
  else
    ae="$(tr -d '\r' < "$tmpd/auth.out" 2>/dev/null; tr -d '\r' < "$tmpd/auth.err" 2>/dev/null)"
    ae="$(printf '%s\n' "$ae" | grep -E '(X|✗) |error' | head -n 1)"; ae="${ae#"${ae%%[![:space:]]*}"}"
    skip "gh auth status reports a problem with the github.com login${ae:+ (${ae:0:160})} (run gh auth status yourself)"
  fi
fi
if [ "$check" = 1 ]; then printf 'deliver: check: ok: %s\n' "$slug"; exit 0; fi

case "$taint" in on|1|yes|true)
  sid="${CLAUDE_CODE_SESSION_ID:-${CLAUDE_SESSION_ID:-}}"
  case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac
  if [ -z "$sid" ]; then skip "taint=on and the session is unknown, so a push cannot be cleared"; fi
  if [ -e "$cfgdir/autopilot-taint/$sid" ] || [ -L "$cfgdir/autopilot-taint/$sid" ]; then
    case "${CLAUDE_CODE_ENTRYPOINT:-cli}" in
      cli) skip "the session read web or screen content since your last message (taint=on); send any message, then run delivery again" ;;
      *) skip "the session read web or screen content and runs without a person to clear it (taint=on, headless)" ;;
    esac
  fi
;; esac

# 4. title and body from the review packet
[ -f "$rep" ] && [ ! -L "$rep" ] || skip "no review packet (.claude/autopilot/report.md): run autopilot-report.sh first"
body="$tmpd/body.md"; desc="$tmpd/desc.md"; : > "$body"
winpath() {   # winpath <file> -> R: the path as gh.exe reads it on Windows (C:/...), as is elsewhere
  R="$1"
  case "${OSTYPE:-}" in msys*|cygwin*|win*) command -v cygpath >/dev/null 2>&1 && R="$(cygpath -m "$1" 2>/dev/null || printf '%s' "$1")" ;; esac
}
winpath "$body"; bodyarg="$R"
# The pull request's body: the review packet's PR description inside autopilot's own section. A continued run replaces
# only that section of the open PR's body (step 7), so text the user added around it stays.
mstart='<!-- autopilot:start -->'; mend='<!-- autopilot:end -->'
awk 'BEGIN{n=0} /^~~~markdown$/{n++} END{print n}' "$rep" > "$tmpd/blocks"
nb="$(cat "$tmpd/blocks")"; case "$nb" in ''|*[!0-9]*) nb=0 ;; esac
[ "$nb" -gt 0 ] || skip "the review packet has no PR description"
awk -v want="$nb" '/^~~~markdown$/{k++; if (k==want) {on=1; next}} on && /^~~~$/{exit} on{print}' "$rep" \
  | grep -v -x -F -e "$mstart" -e "$mend" > "$desc"   # a marker line inside the description would split the section
[ -s "$desc" ] || skip "the review packet's PR description is empty"
title="$(awk '/^## /{s=1; next} s && NF {sub(/^[-*] +/, ""); print; exit}' "$desc")"
title="${title//\`/}"; title="${title//\*\*/}"
[ -n "$title" ] || title="Autopilot run ${tag#autopilot-start-}"
# at most 72 bytes, cut at a UTF-8 character boundary whatever the locale (in C/POSIX ${t:0:n} counts bytes)
title_cut() {
  local t="$1" nx LC_ALL=C
  if [ "${#t}" -le 72 ]; then R="$t"; return 0; fi
  nx="${t:69:1}"; t="${t:0:69}"
  case "$nx" in [$'\x80'-$'\xbf'])   # the cut fell inside a character: drop its bytes and its lead byte
    while :; do case "${t: -1}" in [$'\x80'-$'\xbf']) t="${t%?}" ;; *) break ;; esac; done
    t="${t%?}" ;;
  esac
  R="$t..."
}
title_cut "$title"; title="$R"
mkbody() {   # mkbody <draft|ready>: the autopilot section, its closing note worded for the PR's state
  local nt
  if [ "$1" = ready ]; then nt="Updated by autopilot (deliver=pr) from \`$br\`. Review it and merge it yourself."
  else nt="Opened as a draft by autopilot (deliver=pr) from \`$br\`. Review it, then mark it ready and merge it yourself."; fi
  { printf '%s\n' "$mstart"; cat "$desc"
    printf '\n\n---\n*%s A continued run replaces only this autopilot section of the description; text you add above or below it stays.*\n' "$nt"
    printf '%s\n' "$mend"; } > "$body"
}
mkbody draft

# 5. push only the run's branch
[ "${br#autopilot/}" != "$br" ] || skip "refusing to push a branch outside autopilot/*"
# Publish nothing the user never published: the run's branch carries every commit below the start tag, which sits on the
# "State before autopilot" snapshot of the user's uncommitted changes and on any commits of a local-only start branch.
# Every such commit must already be on origin: origin's branch and tag heads are listed (ls-remote), and the commits
# below the tag that none of them reaches (among the heads this clone has) are counted. A head this clone lacks only
# makes the check stricter; a failed listing skips. A constant number of processes whatever the number of refs: one
# cat-file --batch-check for every listed object (a tag object peeled to its commit), the commits fed to rev-list on
# its standard input (never one argument each: hundreds of tags would pass Windows' 32 KB command line).
# Only origin's live listing counts, never the clone's refs/remotes/origin/*: those are local, can be stale (a commit
# force-pushed away, a branch deleted on origin, another repository after git remote set-url) or written by the run.
# When origin lists tips this clone does not have (it is behind origin), commits not reached prove nothing: nothing is
# pushed, and the user is told how to fetch them. Delivery does not fetch itself: it changes nothing in the clone but
# its own state files, and a fetch of a long-unfetched origin can be large.
timed heads git -c core.fsmonitor=false -C "$gw" ls-remote --heads --tags origin || skip "origin's branches could not be listed"
tr -d '\r' < "$tmpd/heads.out" 2>/dev/null | awk '$1 ~ /^[0-9a-f]+$/ && length($1) >= 40 {print $1 "^{}"}' | sort -u > "$tmpd/heads.q"
unpub="?"; nmiss=0
if git_ cat-file --batch-check='%(objectname) %(objecttype)' < "$tmpd/heads.q" > "$tmpd/heads.have" 2>/dev/null; then
  awk '$2 == "commit" {print "^" $1}' "$tmpd/heads.have" | sort -u > "$tmpd/heads.not"
  unpub="$(git_ rev-list --count --stdin "refs/tags/$tag" < "$tmpd/heads.not" 2>/dev/null)" || unpub="?"
  nmiss="$(awk '$2 == "missing" {n++} END {print n + 0}' "$tmpd/heads.have")"
fi
case "$unpub" in ''|*[!0-9]*) skip "could not check whether origin already has every commit below the start tag (git cat-file or rev-list failed in this clone), so nothing was pushed: run git fsck, then deliver again" ;; esac
# how a clone behind origin catches up: a plain git fetch brings every listed tip only with the full branch refspec,
# --tags (a tag on a commit no branch reaches is not followed) and a full history; a single-branch, shallow or
# narrowed clone needs the refspec on the command line (and --unshallow)
fetchcmd="git fetch origin --tags"; fetchall=1
if ! git_ config --get-all remote.origin.fetch 2>/dev/null | tr -d '\r' | grep -q -x -E '\+?refs/heads/\*:refs/remotes/origin/\*' \
   || [ "$(git_ rev-parse --is-shallow-repository 2>/dev/null | tr -d '\r')" = true ]; then
  fetchall=0; fetchcmd="git fetch origin --tags '+refs/heads/*:refs/remotes/origin/*'"
  [ "$(git_ rev-parse --is-shallow-repository 2>/dev/null | tr -d '\r')" = true ] && fetchcmd="$fetchcmd --unshallow"
fi
# The snapshot commits autopilot-start.sh makes of the user's uncommitted (and staged) changes, searched in everything
# the push would publish (the run's branch minus origin's live tips), whatever the start tag says: a tag moved during
# the run and recorded again cannot hide one. Known by their exact subject (the message's first line) or by a line
# "Autopilot-Snapshot: yes" (the trailer new starts add), read from the raw message (%B): no --grep and no trailer
# parsing, which repository config (grep.patternType, trailer.*) could change.
# fsckfail <what>: a git step of the published-commits check failed: never deliver on a check that did not run
fsckfail() { skip "could not check what the push would publish (git $1 failed in this clone), so nothing was pushed: run git fsck, then deliver again"; }
glog --format='%x1e%H%n%B' --stdin "$brsha" < "$tmpd/heads.not" > "$tmpd/msgs" 2>/dev/null || fsckfail "log (snapshot scan)"
snapall="$(awk 'BEGIN { RS = "\036" } { n = split($0, L, "\n"); sha = L[1]; if (sha == "") next
      for (i = 2; i <= n; i++) sub(/\r$/, "", L[i])
      s = L[2]; hit = (s == "State before autopilot" || s == "Staged before autopilot")
      # the trailer counts only in the message'"'"'s last paragraph (the trailer block), never in the subject or a
      # body that merely mentions it
      last = n; while (last >= 2 && L[last] ~ /^[ \t]*$/) last--
      first = last; while (first > 2 && L[first - 1] !~ /^[ \t]*$/) first--
      if (first > 2) for (i = first; i <= last; i++) if (L[i] == "Autopilot-Snapshot: yes") hit = 1
      if (hit) { gsub(/\t/, " ", s); print sha "\t" s } }' "$tmpd/msgs")"
own=""; foreign=""; fsub=""
while IFS="$tab" read -r c csub; do
  case "$c" in ''|*[!0-9a-f]*) continue ;; esac
  if git_ merge-base --is-ancestor "$c" "$tagsha" 2>/dev/null; then own="$own${own:+ }${c:0:10}"
  else foreign="$foreign${foreign:+ }${c:0:10}"; [ -n "$fsub" ] || fsub="${csub:0:80}"; fi
done <<< "$snapall"
# how to take commits out of the run's history: a revert adds a commit but leaves the old one in the history the
# push publishes, so only a history without it helps
rmadv="take them out of the run's history (git checkout $br, then git reset --hard <the run's last commit before they came in>, or git rebase --onto <that commit> <the commit that brought them> $br; a git revert does not help: the commit stays in the history the push would publish)"
if [ -n "$foreign" ]; then   # not where this run began: an earlier run's snapshot, merged or reset in
  skip "the run's branch contains a start snapshot that is not this run's own (${foreign// /, }, \"$fsub\": another run's, brought in by a merge or reset): it holds uncommitted work and is not on origin, so delivery does not publish it. To deliver, $rmadv, then deliver again"
fi
if [ -n "$own" ]; then
  nsnap="$(printf '%s\n' $own | wc -l | tr -d ' ')"; other=$((unpub - nsnap)); oth=""
  if [ "$nmiss" -gt 0 ]; then oth=", and other commits are not known to be on origin (this clone is behind origin: $fetchcmd)"
  elif [ "$other" -gt 0 ]; then oth=", and $other other commit(s) origin does not have"; fi
  skip "the run started on uncommitted changes of yours: autopilot saved them as the snapshot commit ${own// /, } (\"State before autopilot\") under the run's work$oth. Delivery never publishes your own work that is not on origin yet. If that work may be public, deliver yourself: git push origin $br, then gh pr create --draft --head $br (the pull request then includes the snapshot)"
fi
case "$unpub" in 0) ;;
  *)
  ex="$(git_ rev-list --max-count=3 --abbrev-commit --stdin "$tagsha" < "$tmpd/heads.not" 2>/dev/null | tr '\n' ' ')"
  ex="${ex% }"; ex="${ex//[!0-9a-f ]/}"
  if [ "$nmiss" -gt 0 ]; then
    behind="this clone is behind origin: $nmiss of the branch or tag tips origin lists are not in it, so it cannot be told whether origin already has the ${unpub} commit(s) below the start tag${ex:+ (${ex// /, })}; nothing was pushed"
    [ "$fetchall" = 1 ] && skip "$behind. Run $fetchcmd, then deliver again"
    skip "$behind. This clone does not fetch all of origin (a single-branch or shallow clone, or a narrower remote.origin.fetch), so git fetch origin --tags alone leaves them out: run $fetchcmd, then deliver again, or deliver yourself"
  fi
  skip "the run started on top of ${unpub} commit(s) origin does not have${ex:+ (${ex// /, })}, from a start branch that is not (fully) on origin: pushing the run's branch would publish them. Push the start branch yourself (or drop those commits), then deliver again"
;; esac
# Above the start tag, everything the push would publish must be the run's own work (D-41: identity, reachability and
# time; content copied by a squash or by hand is a documented limit). The run's own branches: autopilot/* (this and
# earlier runs: their snapshots and older work are caught above and below), its lanes lane/*, wt/* and
# worktree-agent-* (references/parallel.md). Every other local branch is the user's.
git_ rev-list "$brsha" "^$tagsha" --stdin < "$tmpd/heads.not" > "$tmpd/pub.raw" 2>/dev/null || fsckfail "rev-list (the commits to publish)"
tr -d '\r' < "$tmpd/pub.raw" > "$tmpd/pub"
ownb='^refs/heads/(autopilot/|lane/|wt/|worktree-agent-)'
git_ for-each-ref --format='%(refname) %(objectname)' refs/heads > "$tmpd/refs.raw" 2>/dev/null || fsckfail "for-each-ref"
# the user's branch tips, only those that are commits this clone has (a broken ref is dropped, never an error that
# would leave the list empty)
tr -d '\r' < "$tmpd/refs.raw" | awk -v re="$ownb" '$1 !~ re {print $2}' | sort -u > "$tmpd/usertips.q"
: > "$tmpd/usertips"
if [ -s "$tmpd/usertips.q" ]; then
  git_ cat-file --batch-check='%(objectname) %(objecttype)' < "$tmpd/usertips.q" > "$tmpd/usertips.t" 2>/dev/null || fsckfail "cat-file (branch tips)"
  tr -d '\r' < "$tmpd/usertips.t" | awk '$2 == "commit" {print $1}' > "$tmpd/usertips"
fi
: > "$tmpd/useronly"
# stashed changes are the user's too: every refs/stash reflog entry (the newest 200) adds its own commits — the stash
# commit and its index/untracked parents, never the commit it was made on (that may be the run's own)
: > "$tmpd/stashc"
if git_ rev-parse -q --verify refs/stash >/dev/null 2>&1; then
  glog -g -n 200 --format='%H %P' refs/stash > "$tmpd/stash.raw" 2>/dev/null || fsckfail "log -g (refs/stash)"
  tr -d '\r' < "$tmpd/stash.raw" | awk '{print $1; for (i = 3; i <= NF; i++) print $i}' | sort -u > "$tmpd/stashc"
fi
if [ -s "$tmpd/usertips" ]; then   # the user's local commits that origin lacks (bounded: the newest 5000)
  { cat "$tmpd/usertips"; cat "$tmpd/heads.not"; printf '^%s\n' "$tagsha"; } > "$tmpd/useronly.q"
  git_ rev-list --max-count=5000 --stdin < "$tmpd/useronly.q" > "$tmpd/useronly.raw" 2>/dev/null || fsckfail "rev-list (your branches)"
  tr -d '\r' < "$tmpd/useronly.raw" > "$tmpd/useronly"
fi
if [ -s "$tmpd/stashc" ]; then cat "$tmpd/stashc" >> "$tmpd/useronly"; sort -u "$tmpd/useronly" -o "$tmpd/useronly"; fi
# commit times of everything compared below (one call): direction and the time check
cat "$tmpd/pub" "$tmpd/useronly" | sort -u > "$tmpd/both"
: > "$tmpd/times"
if [ -s "$tmpd/both" ]; then
  glog --no-walk --stdin --format='%H %ct %at' < "$tmpd/both" > "$tmpd/times.raw" 2>/dev/null || fsckfail "log (commit times)"
  tr -d '\r' < "$tmpd/times.raw" > "$tmpd/times"
fi
# behind origin: what looks like the user's might already be on origin; fetch first
behindfirst() { [ "$nmiss" -gt 0 ] && skip "$1, and this clone is behind origin (origin may already have them): run $fetchcmd, then deliver again"; }
# 1. identity and reachability: a commit to publish that is also on a local branch of the user's
mine="$(awk 'NR == FNR {u[$1] = 1; next} ($1 in u)' "$tmpd/useronly" "$tmpd/pub")"
if [ -n "$mine" ]; then
  nm="$(printf '%s\n' "$mine" | wc -l | tr -d ' ')"; m1="$(printf '%s\n' "$mine" | head -n 1)"
  ml="$(printf '%s\n' "$mine" | head -n 3 | cut -c1-10 | tr '\n' ' ')"; ml="${ml% }"; [ "$nm" -gt 3 ] && ml="$ml ..."
  ub="$(git_ for-each-ref --format='%(refname:short)' --contains "$m1" refs/heads 2>/dev/null | tr -d '\r' \
    | grep -v -E '^(autopilot/|lane/|wt/|worktree-agent-)' | head -n 2 | tr '\n' ' ')"; ub="${ub% }"; ub1="${ub%% *}"
  where="your local branch ${ub// /, }"; [ -n "$ub" ] || where="your stash (refs/stash: stashed changes)"
  behindfirst "the run's branch has $nm commit(s) that origin's tips in this clone do not reach and that are also on $where (${ml// /, })"
  # the other direction: the user merged the run's branch into their branch — only when EVERY shared commit is on the
  # run's own first-parent line and was made during the run; one commit of the user's among them (merged in by the
  # run, say) and the generic refusal holds
  git_ rev-list --first-parent "$brsha" "^$tagsha" > "$tmpd/fp.raw" 2>/dev/null || fsckfail "rev-list (first parents)"
  printf '%s\n' "$mine" > "$tmpd/mine"; tr -d '\r' < "$tmpd/fp.raw" > "$tmpd/fp"
  notrun="$(awk -v s="$started" 'FILENAME == ARGV[1] {t[$1] = $2; next} FILENAME == ARGV[2] {f[$1] = 1; next}
    !(($1 in f) && ($1 in t) && t[$1] >= s) {print $1; exit}' "$tmpd/times" "$tmpd/fp" "$tmpd/mine")"
  # undoing a merge in a branch: git branch -f fails on a checked-out branch (main, in worktree mode always)
  undo="git switch $ub1, then git reset --hard <its commit before the merge> (where $ub1 is checked out; else git branch -f $ub1 <that commit>)"
  # renaming is advice only for a branch the run could have made: never the start branch, main or master
  ren=" If $ub1 is a branch the run made itself, rename it to a lane name: git branch -m $ub1 lane/${ub1##*/}, then deliver again"
  case "$ub1" in ''|main|master|"${from:-//}") ren="" ;; esac
  if [ -n "$ub1" ] && [ -z "$notrun" ]; then
    skip "your local branch $ub1 contains the run's own commits (${ml// /, }): you merged the run's branch into it, so delivery cannot tell the run's commits from yours. If $ub1 has nothing else that origin lacks, deliver yourself: git push origin $br, then gh pr create --draft --head $br; or undo that merge ($undo), then deliver again.$ren"
  fi
  skip "the run's branch has $nm commit(s) that origin does not have and that are also on $where (${ml// /, }): not the run's own work (a merge or reset brought them in), so delivery does not publish them. To deliver the run's work alone, $rmadv, then deliver again.$ren"
fi
# 2. the same change as one of the user's local commits (a cherry-pick of it): equal patch-ids (git patch-id --stable,
#    non-merge commits, at most 2000 a side). Direction: amend, rebase and cherry-pick keep the AUTHOR date, so a
#    user's commit authored before the run's start is the user's own work whatever its committer time says: always
#    refused. Only when both were authored during the run does the committer-time order tell the copy: the user's
#    commit being the later one means the user copied the run's commit into their branch, no reason to refuse.
if [ -s "$tmpd/useronly" ] && [ -s "$tmpd/pub" ]; then
  pids() {   # pids <file of commits> <out>: "<patch-id> <commit>" lines
    head -n 2000 "$1" > "$2.q"
    glog --no-walk --stdin --no-merges -p --format='commit %H' --no-ext-diff --no-textconv --no-color < "$2.q" > "$2.diff" 2>/dev/null || fsckfail "log -p (patch-ids)"
    git_ patch-id --stable < "$2.diff" > "$2.raw" 2>/dev/null || fsckfail "patch-id"
    tr -d '\r' < "$2.raw" > "$2"
  }
  pids "$tmpd/useronly" "$tmpd/upid"; pids "$tmpd/pub" "$tmpd/ppid"
  same="$(awk -v s="$started" 'FILENAME == ARGV[1] {t[$1] = $2; a[$1] = $3; next} FILENAME == ARGV[2] {u[$1] = $2; next}
    ($1 in u) { uc = u[$1]; p = $2
      copy = (a[uc] + 0 >= s && a[p] + 0 >= s && t[uc] + 0 > t[p] + 0)   # the user copied the run'"'"'s commit
      if (!copy) { print substr(p, 1, 10) " " substr(uc, 1, 10); exit } }' "$tmpd/times" "$tmpd/upid" "$tmpd/ppid")"
  if [ -n "$same" ]; then
    ub="$(git_ for-each-ref --format='%(refname:short)' --contains "${same#* }" refs/heads 2>/dev/null | tr -d '\r' \
      | grep -v -E '^(autopilot/|lane/|wt/|worktree-agent-)' | head -n 1)"
    behindfirst "the run's commit ${same%% *} makes the same change as your local commit ${same#* }${ub:+ on $ub}"
    skip "the run's commit ${same%% *} makes the same change as your local commit ${same#* }${ub:+ on $ub}, which origin does not have (a cherry-pick of your work: yours was authored before the run, or is the older of the two), so delivery does not publish it. To deliver the run's work alone, $rmadv, then deliver again; if that change may be public, deliver yourself: git push origin $br, then gh pr create --draft --head $br"
  fi
fi
# 3. time, the second signal: a commit to publish that origin lacks and that is older than the run's start came in by a
#    merge or reset (from a branch since deleted, say) — or its committer date is off (a clock set back, a rebase with
#    --committer-date-is-author-date)
old="$(awk 'NR == FNR {p[$1] = 1; next} ($1 in p)' "$tmpd/pub" "$tmpd/times" \
  | awk -v s="$started" '$2 ~ /^[0-9]+$/ && $2 < s {print substr($1, 1, 10)}')"
if [ -n "$old" ]; then
  nold="$(printf '%s\n' "$old" | wc -l | tr -d ' ')"; ol="$(printf '%s\n' "$old" | head -n 3 | tr '\n' ' ')"; ol="${ol% }"
  [ "$nold" -gt 3 ] && ol="$ol ..."
  if [ "$nmiss" -gt 0 ]; then
    skip "the run's branch has $nold commit(s) older than the run (${ol// /, }) that origin's tips in this clone do not reach, and this clone is behind origin: run $fetchcmd, then deliver again"
  fi
  skip "the run's branch has $nold commit(s) made before the run started that origin does not have (${ol// /, }): a merge or reset brought them in (or their committer date is off: a clock set back, a rebase with --committer-date-is-author-date; see git log --format='%h %cd %s' $br --not --remotes=origin), so delivery does not publish them. To deliver, $rmadv, then deliver again; if they are the run's own and may be public, deliver yourself: git push origin $br, then gh pr create --draft --head $br"
fi
# --no-follow-tags: push.followTags=true would also send annotated tags the run made; no submodule pushes either
timed push git -c core.fsmonitor=false -C "$gw" push --no-follow-tags --recurse-submodules=no origin "$brsha:refs/heads/$br"; rc=$?
if [ "$rc" = 124 ]; then
  printf 'deliver: unknown: git push did not finish within %s s and was stopped\n' "$limit"
  printf 'tell user: no pull request was opened: git push of %s did not finish within %s s and was stopped; it may or may not have reached origin (check with git ls-remote origin %s)\n' "$br" "$limit" "$br"
  exit 0
elif [ "$rc" != 0 ]; then   # git's own error line, not the hint that follows it
  e="$(tr -d '\r' < "$tmpd/push.err" 2>/dev/null | grep -E '^( ! \[|error:|fatal:|remote: error)' | head -n 1)"
  [ -n "$e" ] || e="$(tr -d '\r' < "$tmpd/push.err" 2>/dev/null | grep -v '^hint:' | tail -n 1)"
  e="$(printf '%s' "$e" | tr -s ' \t' '  ')"; e="${e# }"   # git aligns the ref columns with runs of spaces
  skip "git push failed${e:+: ${e:0:160}}"
fi
pushed() {   # pushed <reason>: the branch IS on origin, only the pull request step failed
  printf 'deliver: pushed: %s\n' "$1"
  printf 'tell user: %s was pushed to origin, but no pull request was opened or updated (%s); open it on GitHub yourself\n' "$br" "$1"
  exit 0
}

# 6. the base branch: the one the run started from
basewhy=""   # why the base is what it is, when it did not come from the worktree record (told with a new PR)
if [ -z "$from" ]; then
  cands="$(git_ for-each-ref --format='%(refname:short)' --contains "refs/tags/$tag" refs/heads 2>/dev/null | tr -d '\r' | grep -v -E '^(autopilot/|lane/|wt/|worktree-agent-)')"
  nc=0; [ -n "$cands" ] && nc="$(printf '%s\n' "$cands" | wc -l | tr -d ' ')"
  if [ "$nc" = 1 ]; then from="$cands"; basewhy="it is the only local branch besides autopilot/* and the run's lanes that contains the start tag"
  elif [ "$nc" -gt 1 ]; then
    cl="$(printf '%s\n' "$cands" | head -n 3 | tr '\n' ' ')"; cl="${cl% }"; [ "$nc" -gt 3 ] && cl="$cl ..."
    basewhy="$nc local branches contain the start tag (${cl// /, }), so the run's start branch is not known and origin's default branch is used; change the base on GitHub if it is another"
  else basewhy="no local branch besides autopilot/* and the run's lanes contains the start tag, so origin's default branch is used"; fi
fi
if [ -n "$from" ]; then
  # a worktree record's from= is data: only a valid branch name, matched exactly (ls-remote takes patterns: "mai*")
  case "$from" in *[*?\[]*|-*) from="" ;; esac
  [ -z "$from" ] || git check-ref-format --branch "$from" >/dev/null 2>&1 || from=""
fi
if [ -n "$from" ]; then
  # origin's heads were listed before the push (step 5)
  basesha="$(tr -d '\r' < "$tmpd/heads.out" 2>/dev/null | awk -v r="refs/heads/$from" '$2 == r {print $1; exit}')"
  if [ -z "$basesha" ]; then basewhy="the start branch $from is not on origin, so origin's default branch is used"; from=""; fi
  # step 5 made sure every commit below the start tag is reachable from a branch or tag origin listed, but maybe not
  # from this one: then origin's copy of the start branch lacks some of them, and the pull request into it lists those
  # commits as well — say so
  if [ -n "$basesha" ] && git_ cat-file -e "$basesha^{commit}" 2>/dev/null && ! git_ merge-base --is-ancestor "refs/tags/$tag" "$basesha" 2>/dev/null; then
    basenote="the run started from a commit that origin's $from does not contain (it is on another branch or tag of origin), so the pull request into $from also lists the commits between them"
  fi
fi
if [ -z "$from" ]; then
  timed def "${GH[@]}" repo view "$slug" --json defaultBranchRef --jq .defaultBranchRef.name || pushed "origin's default branch could not be read"
  from="$(head -n 1 "$tmpd/def.out" | tr -d '\r')"
  [ -n "$from" ] || pushed "origin has no default branch"
  [ -n "$basewhy" ] || basewhy="the run's start branch is not known, so origin's default branch is used"
fi
[ "$from" != "$br" ] || pushed "the run's branch is its own base"

# 7. update the open PR of this branch, or open a draft
# --head matches the branch NAME in every fork: only a PR whose head is in this repository's owner's account is ours
owner="$(lc "${slug%%/*}")"
timed list "${GH[@]}" pr list -R "$slug" --head "$br" --state open --json number,url,headRepositoryOwner,isDraft \
  --jq '[.[] | select((.headRepositoryOwner.login // "" | ascii_downcase) == "'"$owner"'")] | .[0] // empty | "\(.number) \(.url) \(.isDraft)"' \
  || pushed "its pull requests could not be listed"
existing="$(head -n 1 "$tmpd/list.out" | tr -d '\r')"
case "$existing" in [0-9]*' 'https://*) ;; *) existing="" ;; esac
state=draft; descnote=""
if [ -n "$existing" ]; then
  num="${existing%% *}"; prurl="${existing#* }"; dr="${prurl#* }"; prurl="${prurl%% *}"
  [ "$dr" = false ] && state=ready   # the user may have marked it ready: say so, never "draft"
  verb=updated   # the push already put this run's commits into the open PR, whatever happens to its description
  # Only autopilot's section of the body is replaced: the user's text around it stays. Without exactly one start and
  # one end marker, in that order, the user rewrote the body: it is left as it is.
  timed view "${GH[@]}" pr view "$num" -R "$slug" --json body --jq .body; rc=$?
  if [ "$rc" = 124 ]; then descnote="gh pr view did not finish within $limit s, so its description was left as it was"
  elif [ "$rc" != 0 ]; then descnote="its description could not be read, so it was left as it was"
  else
    nst="$(tr -d '\r' < "$tmpd/view.out" | grep -c -x -F "$mstart")"; nen="$(tr -d '\r' < "$tmpd/view.out" | grep -c -x -F "$mend")"
    ord="$(tr -d '\r' < "$tmpd/view.out" | awk -v a="$mstart" -v b="$mend" '$0 == a && !s {s = NR} $0 == b && !e {e = NR} END {print (s && e && s < e) ? "ok" : "no"}')"
    if [ "$nst" != 1 ] || [ "$nen" != 1 ] || [ "$ord" != ok ]; then
      descnote="its description no longer has autopilot's section markers ($mstart ... $mend), so your text was kept and not replaced; the new description is in .claude/autopilot/report.md"
    else
      merged="$tmpd/merged.md"; mkbody "$state"
      NEWF="$body" awk -v a="$mstart" -v b="$mend" '{ l = $0; sub(/\r$/, "", l) }
        l == a { while ((getline x < ENVIRON["NEWF"]) > 0) print x; skip = 1; next }
        skip && l == b { skip = 0; next }
        !skip { print }' "$tmpd/view.out" > "$merged"
      winpath "$merged"
      timed edit "${GH[@]}" pr edit "$num" -R "$slug" --body-file "$R"; rc=$?
      if [ "$rc" = 124 ]; then descnote="gh pr edit did not finish within $limit s and was stopped, so its description may or may not have been updated"
      elif [ "$rc" != 0 ]; then
        e="$(tr -d '\r' < "$tmpd/edit.err" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 1)"
        descnote="its description could not be updated${e:+ (${e:0:160})}"
      fi
    fi
  fi
else
  timed create "${GH[@]}" pr create -R "$slug" --draft --base "$from" --head "$br" --title "$title" --body-file "$bodyarg"; rc=$?
  if [ "$rc" = 124 ]; then   # gh may have opened it before it was stopped: never invite a duplicate
    printf 'deliver: unknown: gh pr create did not finish within %s s and was stopped\n' "$limit"
    printf 'tell user: %s was pushed; gh pr create did not finish within %s s, so a draft pull request may or may not exist: look at the repository'"'"'s pull requests before opening one\n' "$br" "$limit"
    exit 0
  elif [ "$rc" != 0 ]; then
    e="$(tail -n 1 "$tmpd/create.err" 2>/dev/null | tr -d '\r')"; pushed "the PR could not be opened${e:+: ${e:0:160}}"
  fi
  prurl="$(grep -o 'https://github.com/[^ ]*/pull/[0-9][0-9]*' "$tmpd/create.out" | tail -n 1)"
  [ -n "$prurl" ] || pushed "gh printed no PR address"
  num="${prurl##*/}"; verb=created
fi

# 8. record the link: pr file, log, report
now="$(date +%s)"
{ printf 'url=%s\nnumber=%s\nbranch=%s\nstate=%s\nat=%s\n' "$prurl" "$num" "$br" "$state" "$now"; } > "$d/pr.tmp.$$" 2>/dev/null \
  && { [ -L "$d/pr" ] && rm -f "$d/pr"; mv -f "$d/pr.tmp.$$" "$d/pr" 2>/dev/null || rm -f "$d/pr.tmp.$$"; }
# the log's last line for this PR carries its current state (draft -> ready -> draft adds a line each time)
if [ -f "$log" ] && [ ! -L "$log" ] \
   && [ "$(grep -F "PR: $prurl (" "$log" 2>/dev/null | tr -d '\r' | tail -n 1)" != "PR: $prurl ($state)" ]; then
  printf 'PR: %s (%s)\n' "$prurl" "$state" >> "$log"
fi
# the report's line for this PR (the whole URL as the line's first word: /pull/7 is not /pull/70) states the current
# state, also when the report was written before delivery from an older pr file; no such line: a new section
if [ "$state" = ready ]; then nx="Review it and merge it yourself."; else nx="Review it, mark it ready and merge it yourself."; fi
prline="$(printf '%s — %s, from `%s` into `%s`. %s' "$prurl" "$state" "$br" "$from" "$nx")"
if [ -f "$rep" ] && [ ! -L "$rep" ]; then
  if U="$prurl" awk '{ l = $0; sub(/\r$/, "", l) } l == ENVIRON["U"] || index(l, ENVIRON["U"] " ") == 1 { f = 1 } END { exit !f }' "$rep"; then
    U="$prurl" L="$prline" awk '{ l = $0; sub(/\r$/, "", l) }
      l == ENVIRON["U"] || index(l, ENVIRON["U"] " ") == 1 { print ENVIRON["L"]; next } { print }' "$rep" > "$rep.tmp.$$" \
      && mv -f "$rep.tmp.$$" "$rep" 2>/dev/null || rm -f "$rep.tmp.$$"
  else
    printf '\n## Pull request\n\n%s\n' "$prline" >> "$rep"
  fi
fi
printf 'deliver: %s %s\n' "$verb" "$prurl"
if [ "$verb" = created ]; then
  [ -z "${basenote:-}" ] || printf 'tell user: note: %s\n' "$basenote"
  [ -z "$basewhy" ] || printf 'tell user: note: the pull request goes into %s: %s\n' "$from" "$basewhy"
  printf 'tell user: draft pull request opened: %s (%s into %s); review it, mark it ready and merge it yourself\n' "$prurl" "$br" "$from"
elif [ -n "$descnote" ]; then
  printf 'tell user: the push updated the open pull request %s (%s): it now has this run'"'"'s commits, but %s\n' "$prurl" "$state" "$descnote"
else printf 'tell user: the open pull request %s (%s) now has this run'"'"'s commits and an updated autopilot section in its description (your own text around it stays)\n' "$prurl" "$state"; fi
exit 0
