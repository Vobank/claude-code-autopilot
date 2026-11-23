#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — isolation=worktree: gives the run a git worktree of its own, so the user can keep
# working in their checkout while autopilot works next to it.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-worktree.sh [project dir] [YYYYMMDD-HHMM]
#         (default: $CLAUDE_PROJECT_DIR, else the current directory; the time defaults to now)
# Does:   tags HEAD autopilot-start-<ts> (an existing tag of that name is used as it is), then
#           git worktree add <parent>/<project>-autopilot-<ts> -b autopilot/<ts> autopilot-start-<ts>
#         and records the result in <project>/.claude/autopilot/worktree (worktree=, branch=, base=, from=) — the
#         state folder stays in the original project, where the Stop hook looks for it. A run that already has a
#         worktree recorded keeps it: an existing one is reused, a missing one is re-attached to its branch.
# Never:  touches the user's checkout (no checkout, switch, commit, stash, reset: their branch, index and
#         uncommitted changes stay exactly as they are), deletes or overwrites anything, pushes, merges. Git runs
#         with core.fsmonitor off, never over a home-directory or filesystem-root repository.
# Output: the worktree's absolute path on stdout (exit 0). Exit 1 with the reason on stderr: no git, no repository
#         or no commit yet, the project is not the repository's top level, foreign (linked or git-tracked) state,
#         the target folder or branch already exists, the recorded worktree cannot be restored.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; bom=$'\xef\xbb\xbf'
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
ts="${2:-}"
d="$root/.claude/autopilot"; rec="$d/worktree"
die() { printf 'autopilot-worktree: %s\n' "$1" >&2; exit 1; }

git --version >/dev/null 2>&1 || die "git is not installed: isolation=worktree needs git"
[ -d "$root" ] || die "project folder $root does not exist"
git_() { git -c core.fsmonitor=false -C "$root" "$@"; }

top="$(git_ rev-parse --show-toplevel 2>/dev/null)" || top=""
[ -n "$top" ] || die "$root is not a git repository (start step 4 runs git init and the first commit before this)"
case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) die "the repository is at a filesystem root: autopilot does not branch there" ;; esac
if [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then die "the repository is the home directory (dotfiles): autopilot does not branch there"; fi
[ "$top" -ef "$root" ] || die "the project $root is a subfolder of the repository $top: isolation=worktree needs the project at the repository's top level (use isolation=branch here)"
git_ rev-parse -q --verify HEAD >/dev/null 2>&1 || die "the repository has no commit yet: commit the current state first (start step 4)"

# Foreign state: a linked state folder or record, or one git tracks, came with the repository.
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state"
[ -L "$rec" ] && die "$rec is a symbolic link: foreign state"
[ -n "$(git_ ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ] && die "git tracks files in $d: they came with the repository"

# gitdirof <checkout> -> R: the git directory its .git names ("" when it has none we trust).
gitdirof() {
  R=""; local g="$1/.git" ln=""
  if [ -d "$g" ] && [ ! -L "$g" ]; then R="$g"; return 0; fi
  { [ -f "$g" ] && [ ! -L "$g" ]; } || return 1
  IFS= read -r ln < "$g" || [ -n "$ln" ] || return 1
  ln="${ln%"$cr"}"
  case "$ln" in "gitdir: "*) R="${ln#gitdir: }" ;; *) return 1 ;; esac
  case "$R" in /*|[A-Za-z]:/*) ;; *) R="$1/$R" ;; esac
  R="${R%/}"
}
gitdirof "$top" || die "cannot read $top/.git"; common="$R"
[ -f "$top/.git" ] && common="${common%/worktrees/*}"   # the project is itself a linked worktree
isours() {   # isours <dir>: a linked worktree of this repository (its .git points into <common>/worktrees/)
  local w p
  gitdirof "$1" && [ -f "$1/.git" ] || return 1
  w="$R"; p="${w%/*}"
  [ "${p##*/}" = worktrees ] && [ "${p%/worktrees}" -ef "$common" ]
}

# A run that already has a worktree keeps it.
if [ -f "$rec" ]; then
  wt=""; br=""; i=0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in
      worktree=*) [ -z "$wt" ] && wt="${ln#worktree=}" ;;
      branch=*)   [ -z "$br" ] && br="${ln#branch=}" ;;
    esac
  done < "$rec"
  case "$wt" in /*|[A-Za-z]:/*) ;; *) die "$rec has no absolute worktree= line: delete it (it is autopilot's record, not your work) and run again" ;; esac
  if [ -d "$wt" ]; then
    isours "$wt" || die "$wt (recorded in $rec) is not a git worktree of $top: move it away or delete $rec, then run again"
    printf '%s\n' "$wt"; exit 0
  fi
  [ -e "$wt" ] && die "$wt (recorded in $rec) exists but is not a folder"
  case "$br" in autopilot/*) ;; *) die "the recorded worktree $wt is missing and $rec names no autopilot/ branch to restore it from" ;; esac
  git_ show-ref --verify -q "refs/heads/$br" || die "the recorded worktree $wt is missing and its branch $br is gone too (merged and removed?): if the run is over, delete $rec; then run again for a new worktree"
  # The branch must not be checked out in another existing folder (e.g. your checkout, for a review).
  cur=""
  while IFS= read -r ln; do
    case "$ln" in
      "worktree "*) cur="${ln#worktree }" ;;
      "branch refs/heads/$br") if [ -d "$cur" ] && ! [ "$cur" -ef "$wt" ]; then die "branch $br is checked out in $cur: switch that checkout to another branch, then run again"; fi ;;
    esac
  done < <(git_ worktree list --porcelain 2>/dev/null)
  # -f: git still has the missing folder registered; it re-creates the folder from the branch, nothing else.
  git_ worktree add -f "$wt" "$br" >/dev/null 2>&1 || die "git worktree add -f $wt $br failed"
  printf '%s\n' "$wt"; exit 0
fi

# A new worktree.
if [ -z "$ts" ]; then ts="$(date +%Y%m%d-%H%M)"; fi
re='^[0-9]{8}-[0-9]{4}$'
[[ $ts =~ $re ]] || die "the time must look like YYYYMMDD-HHMM, got \"$ts\""
tag="autopilot-start-$ts"; br="autopilot/$ts"; wt="${top%/*}/${top##*/}-autopilot-$ts"
from="$(git_ symbolic-ref --short -q HEAD 2>/dev/null)"; [ -n "$from" ] || from="$(git_ rev-parse --short HEAD 2>/dev/null)"
{ [ -e "$wt" ] || [ -L "$wt" ]; } && die "$wt already exists: nothing was changed"
git_ show-ref --verify -q "refs/heads/$br" && die "branch $br already exists: nothing was changed"
if ! git_ show-ref --verify -q "refs/tags/$tag"; then
  git_ tag "$tag" HEAD >/dev/null 2>&1 || die "git tag $tag failed"
fi
git_ worktree add -b "$br" "$wt" "$tag" >/dev/null 2>&1 || die "git worktree add -b $br $wt $tag failed"

mkdir -p "$d" 2>/dev/null || die "cannot create $d"
tmp="$(mktemp "$d/.worktree.XXXXXX" 2>/dev/null)" || die "cannot create a file in $d"
printf 'worktree=%s\nbranch=%s\nbase=%s\nfrom=%s\n' "$wt" "$br" "$tag" "$from" > "$tmp" \
  && mv -f "$tmp" "$rec" || { rm -f "$tmp"; die "cannot write $rec (the worktree $wt was created)"; }
printf '%s\n' "$wt"
