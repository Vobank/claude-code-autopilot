#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — isolation=worktree: gives the run a git worktree of its own, so the user can keep
# working in their checkout while autopilot works next to it.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-worktree.sh [project dir] [YYYYMMDD-HHMM]
#         (default: $CLAUDE_PROJECT_DIR, else the current directory; the time defaults to now)
#         AUTOPILOT_GIT_NOHOOKS=<empty folder> (optional env): every git call runs with core.hooksPath=<folder>, so
#         the user's git hooks do not run (autopilot-start.sh sets it).
# Does:   tags HEAD autopilot-start-<ts> (an existing tag of that name is used as it is), then
#           git worktree add <parent>/<project>-autopilot-<ts> -b autopilot/<ts> autopilot-start-<ts>
#         and records the result in <project>/.claude/autopilot/worktree (worktree=, branch=, base=, from=) — the
#         state folder stays in the original project, where the Stop hook looks for it. A run that already has a
#         worktree recorded keeps it: an existing one is reused, a missing one is re-attached to its branch (only
#         at <parent>/<project>-autopilot-*; also when the folder was deleted before the run's first commit). The
#         recorded path must be a linked worktree of this repository, not the project's own checkout, with the
#         recorded branch= (autopilot/*) checked out (or detached from it by a rebase or bisect in progress there),
#         else it is refused. A finished run's record — its worktree folder is gone and its branch is merged (into
#         the from= branch or HEAD, with commits) or gone — is archived as worktree.done-<YYYYMMDD-HHMMSS>, never
#         deleted, once the new worktree exists (all checks come first); git's registration of that run's deleted
#         folder is removed (`git worktree remove <that path>`, that entry only). With no time given, a name taken in
#         the same minute gets a numeric suffix (-2, -3, ...). Whenever it hands out a worktree (new, reused or
#         re-attached) it writes the run's identity <project>/.claude/autopilot/run: tag=<the record's base=> and
#         mode=worktree — the Stop hook, report, doctor and skills follow the record only while its base= is that tag.
#         One helper per project at a time (lock folder .claude/autopilot/.wtlock; a dead helper's lock is taken
#         over, and a helper whose lock was taken over stops before it changes anything).
# Never:  touches the user's checkout (no checkout, switch, commit, stash, reset: their branch, index and
#         uncommitted changes stay exactly as they are) or their other worktrees (no `git worktree prune`), deletes
#         or overwrites anything, deletes a tag a record names, pushes, merges. Git runs with core.fsmonitor off,
#         never over a home-directory or filesystem-root repository.
# Output: the worktree's absolute path on stdout (exit 0; an archived record is named on stderr). Exit 1 with the
#         reason on stderr: no git, no repository or no commit yet, the project is not the repository's top level,
#         foreign (linked or git-tracked) state, the target folder or branch already exists, the recorded worktree
#         cannot be restored. Paths and branches in messages are single-quoted, ready to paste.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; bom=$'\xef\xbb\xbf'
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
ts="${2:-}"
d="$root/.claude/autopilot"; rec="$d/worktree"
die() { printf 'autopilot-worktree: %s\n' "$1" >&2; exit 1; }
q() {   # q <s> -> stdout: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" a="'" r=""
  while :; do
    case "$s" in *"$a"*) r="$r${s%%"$a"*}$a\\$a$a"; s="${s#*"$a"}" ;; *) printf '%s' "$a$r$s$a"; return ;; esac
  done
}

git --version >/dev/null 2>&1 || die "git is not installed: isolation=worktree needs git"
[ -d "$root" ] || die "project folder $(q "$root") does not exist"
# AUTOPILOT_GIT_NOHOOKS=<folder>: every git call here runs with core.hooksPath=<folder> (the start script passes an empty one)
if [ -n "${AUTOPILOT_GIT_NOHOOKS:-}" ]; then git_() { git -c core.fsmonitor=false -c "core.hooksPath=$AUTOPILOT_GIT_NOHOOKS" -C "$root" "$@"; }
else git_() { git -c core.fsmonitor=false -C "$root" "$@"; }; fi

top="$(git_ rev-parse --show-toplevel 2>/dev/null)" || top=""
[ -n "$top" ] || die "$(q "$root") is not a git repository (start step 4 runs git init and the first commit before this)"
case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) die "the repository is at a filesystem root: autopilot does not branch there" ;; esac
if [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then die "the repository is the home directory (dotfiles): autopilot does not branch there"; fi
[ "$top" -ef "$root" ] || die "the project $(q "$root") is a subfolder of the repository $(q "$top"): isolation=worktree needs the project at the repository's top level (use isolation=branch here)"
git_ rev-parse -q --verify HEAD >/dev/null 2>&1 || die "the repository has no commit yet: commit the current state first (start step 4)"

# Foreign state: a linked state folder or record, or one git tracks, came with the repository.
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$(q "$d") is reached through a symbolic link: foreign state"
[ -L "$rec" ] && die "$(q "$rec") is a symbolic link: foreign state"
runf="$d/run"; [ -L "$runf" ] && die "$(q "$runf") is a symbolic link: foreign state"
[ -n "$(git_ ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ] && die "git tracks files in $(q "$d"): they came with the repository"

# One helper at a time per project: a second one (another session starting at the same moment) waits, so neither
# overwrites the other's record nor deletes a tag the other's record names. A lock whose helper is gone (its pid no
# longer runs, or it never wrote one and is over a minute old) is taken over.
mkdir -p "$d" 2>/dev/null || die "cannot create $(q "$d")"
lk="$d/.wtlock"; tries=0
lockpid() { R=""; { [ -f "$1/pid" ] && [ ! -L "$1/pid" ]; } && IFS= read -r -n 32 R < "$1/pid"; R="${R//[!0-9]/}"; }
while ! mkdir "$lk" 2>/dev/null; do
  # one test per type, each true only while such a thing exists: "-e and not -d" saw a lock folder that another helper
  # was moving away in between as a foreign file
  { [ -L "$lk" ] || [ -f "$lk" ] || [ -p "$lk" ] || [ -S "$lk" ] || [ -b "$lk" ] || [ -c "$lk" ]; } && die "$(q "$lk") is not autopilot's lock folder: foreign state"
  tries=$((tries + 1)); lockpid "$lk"; lpid="$R"
  if { [ -n "$lpid" ] && ! kill -0 "$lpid" 2>/dev/null; } || { [ -z "$lpid" ] && [ -n "$(find "$lk" -maxdepth 0 -mmin +1 2>/dev/null)" ]; }; then
    # Take over atomically: of several waiters only one `mv` of the lock folder succeeds (rm + rmdir would let a second
    # waiter delete the lock the first has just taken). The folder goes to a name of this helper's own and is deleted
    # there; nothing is ever moved back to the lock's name (it may exist again by then, and a folder moved onto an
    # existing one lands inside it). If a live helper's fresh lock slipped in between the read and the move, it is
    # given back as a new lock folder (mkdir: only if none exists) — and that helper checks before every change that
    # the lock is still its own (mine below), so at most one of them goes on.
    stl="$lk.stale.$$.$tries"; lockpid "$lk"
    if [ "$R" = "$lpid" ] && [ ! -e "$stl" ] && mv "$lk" "$stl" 2>/dev/null; then
      lockpid "$stl"
      if [ "$R" != "$lpid" ] && [ -n "$R" ] && kill -0 "$R" 2>/dev/null && mkdir "$lk" 2>/dev/null; then
        printf '%s\n' "$R" > "$lk/pid" 2>/dev/null
      elif [ -z "$R" ] && [ -z "$lpid" ] && [ -z "$(find "$stl" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
        mkdir "$lk" 2>/dev/null   # a helper that has just made its lock and not yet written its pid: given back too (its pid write lands in the new folder)
      fi
      rm -f "$stl/pid"; rmdir "$stl" 2>/dev/null
    fi
  fi
  [ "$tries" -le 120 ] || die "another autopilot-worktree.sh${lpid:+ (pid $lpid)} is working on $(q "$root"): run again when it is done (if none is running, delete the lock folder $(q "$lk"))"
  [ -d "$lk" ] && { sleep 0.25 2>/dev/null || sleep 1; }
done
# The lock is released only while it is still this helper's (a lock another helper has taken over is not touched).
trap 'lockpid "$lk"; if [ "$R" = "$$" ]; then rm -f "$lk/pid"; rmdir "$lk" 2>/dev/null; fi' EXIT
# A failed write never removes the folder: it may already be another helper's fresh lock (one that took this one over
# between the mkdir and this write); a pid-less lock older than a minute is taken over anyway.
printf '%s\n' "$$" > "$lk/pid" 2>/dev/null || {
  [ -d "$lk" ] || die "another autopilot-worktree.sh took this helper's lock $(q "$lk") over: nothing was changed by this one; run again"
  die "cannot write the pid file in $(q "$lk") (if no autopilot-worktree.sh is running, delete that folder)"; }
mine() {   # before every change: the lock is still this helper's
  lockpid "$lk"; [ "$R" = "$$" ] || die "another autopilot-worktree.sh took this helper's lock $(q "$lk") over: nothing was changed by this one; run again"
}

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
gitdirof "$top" || die "cannot read $(q "$top/.git")"
# --- begin wtrestore (identical in autopilot-worktree.sh and autopilot-doctor.sh; tests/run.sh compares them) ---
# wtrestore <branch> <from> <base>: the helper's decision about a run whose worktree folder is gone. Needs git_ (git in the
# project). Sets hasbr (the branch exists), merged_ (its commits are all in the user's branch <from> or in HEAD), stale
# (git still has the branch checked out at a folder that is gone), stalewt, elsewhere (another existing folder has it
# out) and restore: 1 = re-attach the worktree to the branch (unmerged work, or the folder was lost before the run's
# first commit — the branch is "merged" only because its tip is still the <base> tag); 0 = the run is finished.
wtrestore() {
  local b="$1" f="$2" t="$3" ln cur=""
  hasbr=0; merged_=0; stale=0; stalewt=""; elsewhere=""; restore=0
  [ -n "$b" ] && git_ show-ref --verify -q "refs/heads/$b" 2>/dev/null && hasbr=1
  [ "$hasbr" = 1 ] || return 0
  while IFS= read -r ln; do
    case "$ln" in
      "worktree "*) cur="${ln#worktree }" ;;
      "branch refs/heads/$b") if [ -d "$cur" ]; then elsewhere="$cur"; else stale=1; stalewt="$cur"; fi ;;
    esac
  done < <(git_ worktree list --porcelain 2>/dev/null)
  if [ -n "$f" ] && git_ show-ref --verify -q "refs/heads/$f" 2>/dev/null && git_ merge-base --is-ancestor "refs/heads/$b" "refs/heads/$f" 2>/dev/null; then merged_=1
  elif git_ merge-base --is-ancestor "refs/heads/$b" HEAD 2>/dev/null; then merged_=1; fi
  if [ "$merged_" = 0 ]; then restore=1
  elif [ "$stale" = 1 ] && [ -n "$t" ] && [ "$(git_ rev-parse -q --verify "refs/heads/$b" 2>/dev/null)" = "$(git_ rev-parse -q --verify "refs/tags/$t^{commit}" 2>/dev/null)" ]; then restore=1; fi
}
# --- end wtrestore ---
# setrun <tag>: the run's identity .claude/autopilot/run (tag=<its start tag>, mode=worktree), which the Stop hook, the
# report, the doctor and the stop/status skills use to tell the live run's record from an earlier run's: written
# afresh (a new file renamed into place, never through a link) whenever this helper hands out a worktree.
setrun() {
  local t ln i=0 fl=""
  # The flag= stamp the skill added for the live flag (see runid in the Stop hook) stays when the same run is written again.
  if [ -f "$runf" ] && [ ! -L "$runf" ]; then
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in flag=*) fl="${ln#flag=}"; break ;; esac
    done < "$runf"
    case "$fl" in *[!A-Za-z0-9_-]*) fl="" ;; esac
  fi
  t="$(mktemp "$d/.run.XXXXXX" 2>/dev/null)" || die "cannot create a file in $(q "$d") (the worktree $(q "$wt") is ready, but $(q "$runf") was not written)"
  { printf 'tag=%s\nmode=worktree\n' "$1" > "$t" && { [ -z "$fl" ] || printf 'flag=%s\n' "$fl" >> "$t"; } && mv -f "$t" "$runf"; } || { rm -f "$t"; die "cannot write $(q "$runf") (the worktree $(q "$wt") is ready)"; }
}
# A run that already has a worktree keeps it; a finished run's record is archived — but only once the new worktree
# exists (every check comes first, so a failure never leaves the record archived and nothing in its place).
fin=0; stale=0
if [ -f "$rec" ]; then
  wt=""; br=""; from=""; base=""; i=0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in
      worktree=*) [ -z "$wt" ] && wt="${ln#worktree=}" ;;
      branch=*)   [ -z "$br" ] && br="${ln#branch=}" ;;
      from=*)     [ -z "$from" ] && from="${ln#from=}" ;;
      base=*)     [ -z "$base" ] && base="${ln#base=}" ;;
    esac
  done < "$rec"
  wt="${wt//\\//}"; wt="${wt%/}"   # a hand-written Windows path (C:\Users\...) works too
  case "$br" in autopilot/*) case "$br" in *[!A-Za-z0-9/_.-]*) br="" ;; esac ;; *) br="" ;; esac
  case "$from" in *[!A-Za-z0-9/_.-]*|-*) from="" ;; esac
  [ -z "$base" ] && [ -n "$br" ] && base="autopilot-start-${br#autopilot/}"   # the helper names them as a pair
  case "$base" in autopilot-start-*) case "$base" in *[!A-Za-z0-9_.-]*) base="" ;; esac ;; *) base="" ;; esac
  case "$wt" in *[[:cntrl:]]*) wt="" ;; /*|[A-Za-z]:/*) ;; *) wt="" ;; esac
  # The record may be a live run's: never advise archiving it unconditionally (a run without its record would work in
  # the user's checkout). Archived as worktree.done-*, its base= tag stays known, so nothing suggests a reset to it.
  fixrec="put the run's worktree path in its worktree= line (git worktree list shows it, on its autopilot/... branch), then run again; only if that run is finished (stopped, its branch merged or discarded), archive the record instead: mv $(q "$rec") $(q "$rec.done-$(date +%Y%m%d-%H%M%S)")"
  [ -n "$wt" ] || die "$(q "$rec") has no absolute worktree= line, so the run's worktree is unknown: $fixrec"
  if [ -d "$wt" ]; then
    [ "$wt" -ef "$top" ] && die "$(q "$wt") (recorded in $(q "$rec")) is your own checkout, not a run's worktree: $fixrec"
    if ! wtvalid "$wt" "$br" "$top"; then
      [ "$W" = head ] && die "$(q "$wt") (recorded in $(q "$rec")) is the run's worktree, but HEAD there is not on the run's branch $(q "$br") (another branch or a detached HEAD is checked out): check the branch out there again (cd $(q "$wt") && git switch $(q "$br")), then run again"
      if [ -n "$br" ]; then want="the recorded branch $(q "$br")"; else want="an autopilot/... branch (the record has no branch= line)"; fi
      die "$(q "$wt") (recorded in $(q "$rec")) is not a git worktree of $(q "$top") with $want checked out: $fixrec"
    fi
    [ -n "$base" ] || die "$(q "$rec") has no base= line and no autopilot/... branch= line, so the run's start tag is unknown: $fixrec"
    mine; setrun "$base"; printf '%s\n' "$wt"; exit 0
  fi
  { [ -e "$wt" ] || [ -L "$wt" ]; } && die "$(q "$wt") (recorded in $(q "$rec")) exists but is not a folder"
  wtrestore "$br" "$from" "$base"
  if [ "$restore" = 1 ]; then
    # Restore only where this helper puts worktrees: <parent>/<project>-autopilot-*.
    case "${wt##*/}" in "${top##*/}-autopilot-"*) ;; *) wt_bad=1 ;; esac
    { [ -z "${wt_bad:-}" ] && [ -d "${wt%/*}" ] && [ "${wt%/*}" -ef "${top%/*}" ]; } \
      || die "the recorded worktree $(q "$wt") is missing and is not at $(q "${top%/*}/${top##*/}-autopilot-")…: not restored there; its branch $(q "$br") still holds the run's commits"
    # The branch must not be checked out in another existing folder (e.g. your checkout, for a review).
    [ -z "$elsewhere" ] || [ "$elsewhere" -ef "$wt" ] || die "branch $(q "$br") is checked out in $(q "$elsewhere"): switch that checkout to another branch, then run again"
    # -f: git still has the missing folder registered; it re-creates the folder from the branch, nothing else.
    mine; git_ worktree add -f "$wt" "$br" >/dev/null 2>&1 || die "git worktree add -f $(q "$wt") $(q "$br") failed"
    setrun "$base"; printf '%s\n' "$wt"; exit 0
  fi
  fin=1; owt="$wt"; obr="$br"   # the run is over: its worktree is gone and its branch merged (with commits) or gone
fi

# A new worktree. Every check comes before anything is changed.
auto=0; if [ -z "$ts" ]; then ts="$(date +%Y%m%d-%H%M)"; auto=1; fi
re='^[0-9]{8}-[0-9]{4}$'
[[ $ts =~ $re ]] || die "the time must look like YYYYMMDD-HHMM, got \"$ts\""
from="$(git_ symbolic-ref --short -q HEAD 2>/dev/null)"; [ -n "$from" ] || from="$(git_ rev-parse --short HEAD 2>/dev/null)"
ts0="$ts"; k=1
while :; do
  tag="autopilot-start-$ts"; nbr="autopilot/$ts"; nwt="${top%/*}/${top##*/}-autopilot-$ts"
  if [ "$auto" = 0 ]; then   # a time given by the caller is used as it is
    { [ -e "$nwt" ] || [ -L "$nwt" ]; } && die "$(q "$nwt") already exists: nothing was changed"
    git_ show-ref --verify -q "refs/heads/$nbr" && die "branch $(q "$nbr") already exists: nothing was changed"
    break
  fi
  # No time given: never collide with an earlier run of the same minute — add a number.
  if ! { [ -e "$nwt" ] || [ -L "$nwt" ] || git_ show-ref --verify -q "refs/heads/$nbr" || git_ show-ref --verify -q "refs/tags/$tag"; }; then break; fi
  k=$((k + 1)); [ "$k" -le 99 ] || die "no free name for a new worktree near autopilot-$ts0 (99 tried)"
  ts="$ts0-$k"
done
br="$nbr"; wt="$nwt"
mkdir -p "$d" 2>/dev/null || die "cannot create $(q "$d")"
mine
tmp="$(mktemp "$d/.worktree.XXXXXX" 2>/dev/null)" || die "cannot create a file in $(q "$d")"
printf 'worktree=%s\nbranch=%s\nbase=%s\nfrom=%s\n' "$wt" "$br" "$tag" "$from" > "$tmp" || { rm -f "$tmp"; die "cannot write in $(q "$d")"; }
newtag=0
if ! git_ show-ref --verify -q "refs/tags/$tag"; then
  # a lightweight local marker: with tag.gpgSign=true in the user's git config a plain `git tag` fails ("no tag message?")
  git_ -c tag.gpgsign=false tag "$tag" HEAD >/dev/null 2>&1 || { rm -f "$tmp"; die "git tag $(q "$tag") failed"; }
  newtag=1
fi
# recbase <tag>: some record (the current one or an archived worktree.done-*) names the tag as its run's base=.
recbase() { grep -q -s -x -F -e "base=$1" -e "base=$1$cr" -- "$rec" "$d"/worktree.done-* 2>/dev/null; }
git_ worktree add -b "$br" "$wt" "$tag" >/dev/null 2>&1 || {
  rm -f "$tmp"; [ "$newtag" = 1 ] && ! recbase "$tag" && git_ tag -d "$tag" >/dev/null 2>&1
  die "git worktree add -b $(q "$br") $(q "$wt") $(q "$tag") failed"
}
if [ "$fin" = 1 ]; then
  # Archive the finished run's record — never delete it.
  done_="$d/worktree.done-$(date +%Y%m%d-%H%M%S)"; k=1; base_="$done_"
  while [ -e "$done_" ] || [ -L "$done_" ]; do k=$((k + 1)); done_="$base_-$k"; done
  mv "$rec" "$done_" 2>/dev/null || { rm -f "$tmp"; die "cannot archive $(q "$rec") as $(q "$done_") (the new worktree $(q "$wt") was created, the old record is unchanged)"; }
  printf 'autopilot-worktree: the finished run'"'"'s record (worktree %s gone, branch %s merged or gone) was archived as %s\n' \
    "$(q "$owt")" "$(q "${obr:-?}")" "$(q "$done_")" >&2
  # The deleted folder's registration would block `git branch -d`: git forgets that one entry, and only it — never a
  # global `git worktree prune`, which also drops your other worktrees whose folders are briefly away (an unplugged
  # drive), with their index and detached commits. No -f: git refuses if the folder has come back.
  [ "$stale" = 1 ] && [ -n "$stalewt" ] && [ ! -e "$stalewt" ] && git_ worktree remove "$stalewt" >/dev/null 2>&1
fi
mv -f "$tmp" "$rec" || { rm -f "$tmp"; die "cannot write $(q "$rec") (the worktree $(q "$wt") was created)"; }
setrun "$tag"
printf '%s\n' "$wt"
