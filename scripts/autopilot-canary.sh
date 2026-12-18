#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — reviewer canary: measures whether a strict review would have caught real bugs.
# https://github.com/Vobank/claude-code-autopilot
#
# A canary round (skills/autopilot/references/review.md) plants 1–2 known bugs into a throwaway copy of the run's
# HEAD, has the strict reviewer review that copy without telling it, and scores whether the reviewer reported them.
# A nits-only verdict counts toward convergence only when every canary was reported.
#
# Usage:  bash autopilot-canary.sh create [--project DIR] [--from CHECKOUT] [--clean]
#         bash autopilot-canary.sh seal   [--project DIR] ID
#         bash autopilot-canary.sh score  [--project DIR] ID FINDINGS.md   (FINDINGS "-" = stdin)
#         bash autopilot-canary.sh clean  [--project DIR] ID|--all
#         bash autopilot-canary.sh gate   [--rounds N]
#         bash autopilot-canary.sh snapshot [--project DIR] [--from DIR] [--canary ID] [LABEL]
#         bash autopilot-canary.sh check    [--project DIR] [--from DIR] [--canary ID] [LABEL]
#         (project: default $CLAUDE_PROJECT_DIR, else the current directory; CHECKOUT: the checkout whose HEAD is
#         copied — the run's worktree with isolation=worktree, default the project)
#
# gate    gate [--rounds N]: may a canary round run now? Prints canary=yes|no and reason=. no when N (canary rounds already
#         run in this convergence attempt) is 2 or more, when the 5-hour usage in <config>/autopilot-usage is above 50%,
#         or when the weekly usage is within 10 points of weekly_limit (default 70) on a day that is not a free day.
#
# Kinds: every canary has a kind, the optional 6th field of its canary line: bug (default: an ordinary defect),
#         gate-gaming (a test or gate passes without the behaviour working: a special-cased test input, a weakened
#         assertion, a skipped test, a test-environment check) or potemkin (a UI/CLI feature that looks done but has no
#         real handler, mocked data or a dead link). score prints the kind of each canary and canary.tsv records them.
# create --clean: a clean-copy round. Nothing is planted: seal exports the untouched HEAD (no canary file needed; the
#         saboteur is not run), the reviewer reviews it as usual, and score counts the blocker and major findings it
#         reports there ("clean round: N false findings"; a finding that survives verification is a real bug in the
#         project and is fixed, so N is an upper bound of the false-positive rate). A clean round plants nothing, so it
#         never counts toward convergence; it DOES count as one of the 2 canary rounds per convergence attempt (gate
#         --rounds N counts planted and clean rounds alike), so one attempt holds a planted round and a clean round, or
#         a planted round and its retry.
# snapshot / check: the tree-unchanged test of a strict review round (#52). snapshot records HEAD and the content of
#         every changed and untracked file (git status --porcelain --untracked-files=all, ignored files and
#         .claude/autopilot/ left out) of DIR (default the project) in .claude/autopilot/review-snapshot/<LABEL>
#         (LABEL default "review"); run it before the reviewer starts. check, after it, compares: tree=unchanged and
#         exit 0, or tree=changed with the differences and exit 1: the round does not count. --canary ID adds the
#         round's review copy to both, so the reviewer may write nowhere but .claude/autopilot/ in either tree.
# The sealed canary file is <config>/autopilot-canary/<ID>/canaries (<config> = $CLAUDE_CONFIG_DIR or ~/.claude), outside
# the project, read-only after the seal. This is NOT a sandbox: it is the same filesystem, and a reviewer that goes
# looking can find it. What is hidden is the file from the reviewer's brief and its path and the history from the copy.
# create  adds a scratch worktree <parent>/<project>-canary-<ID> on a new branch autopilot-canary/<ID> at CHECKOUT's
#         HEAD (commit first: uncommitted changes are not copied) and the state folder .claude/autopilot/canary/<ID>/.
#         Prints id=, scratch= (where the saboteur plants the bugs) and canaries= (the sealed canary file the
#         saboteur writes, outside the project: one line per canary, "ID|path relative to the project|line|keyword,keyword|what").
# seal    checks the canary file (1–2 canaries; every changed file is a canary file and every canary file changed;
#         the line exists), commits the saboteur's edits on the scratch branch, and exports the tree into a fresh
#         repository <parent>/<project>-canary-<ID>-review with a single commit and no history, so the copy carries neither the canary file nor
#         the history that would diff against the run's branch (the saboteur is confined by its prompt only: the seal refuses
#         when the run's branch or main moved while it ran). Records the canary file's checksum.
#         Prints review= (the path to give the reviewer).
# score   matches the reviewer's findings (Markdown) against the sealed canaries: a canary is found when one finding
#         rated minor or worse (no severity word counts as minor) names its file and either one of its specific keywords (4+ characters, not
#         a generic word like error or bug) or a line within 3 of it. Findings that
#         match no canary decide the verdict (nits-only, or the highest severity). Appends the round to
#         .claude/autopilot/canary.tsv (read by autopilot-report.sh) and prints the result; counts=yes only for
#         all canaries found and a nits-only verdict. Refuses a canary file changed after the seal.
# clean   removes only what create and seal made for that ID: the scratch worktree (git worktree remove --force,
#         after checking it is a linked worktree of this repository at the recorded path with autopilot-canary/<ID>
#         or a detached HEAD checked out), the branch autopilot-canary/<ID>, and the review copy (only at the
#         recorded path, with its marker .git/autopilot-canary naming that ID), and the sealed canary file. The state folder and canary.tsv stay.
#         --all: every round not cleaned yet.
# Never:  touches the user's checkout or the run's branch or worktree (no checkout, commit, stash, reset there; only
#         HEAD is read), merges, pushes, deletes any other branch, tag or folder. Git runs with core.fsmonitor off,
#         never over a home-directory or filesystem-root repository; state reached through a link, or tracked by
#         git, is refused.
# Exit:   0 on success; 1 with the reason on stderr. Paths in messages are single-quoted, ready to paste.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows. Needs git and tar.

cr=$'\r'; tab=$'\t'
die() { printf 'autopilot-canary: %s\n' "$1" >&2; exit 1; }
warn() { printf 'autopilot-canary: %s\n' "$1" >&2; }
q() {   # q <s> -> stdout: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" a="'" r=""
  while :; do
    case "$s" in *"$a"*) r="$r${s%%"$a"*}$a\\$a$a"; s="${s#*"$a"}" ;; *) printf '%s' "$a$r$s$a"; return ;; esac
  done
}
usage() { sed -n '9,18p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }

cmd="${1:-}"; [ -n "$cmd" ] || usage; shift
root=""; from=""; args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --project) [ "$#" -ge 2 ] || die "--project needs a folder"; root="$2"; shift 2 ;;
    --from)    [ "$#" -ge 2 ] || die "--from needs a folder"; from="$2"; shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
d="$root/.claude/autopilot"; cdir="$d/canary"; tsv="$d/canary.tsv"
IDC="autopilot-canary"   # identity of the scratch commits (the branch is never merged)
cfgdir="${CLAUDE_CONFIG_DIR:-${HOME:+$HOME/.claude}}"; cfgdir="${cfgdir%/}"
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
# The sealed canary file lives outside the project: <config>/autopilot-canary/<ID>/canaries (the state folder when there is no config dir).
sealroot=""; [ -n "$cfgdir" ] && sealroot="$cfgdir/autopilot-canary"
setcf() { if [ -n "$sealroot" ]; then cf="$sealroot/$1/canaries"; else cf="$cdir/$1/canaries"; fi; }
case "$cmd" in create|seal|score|clean|gate|snapshot|check) ;; -h|--help|help) usage ;; *) die "unknown command \"$cmd\" (create, seal, score, clean, gate, snapshot, check)" ;; esac

# --- gate: may a canary round run now? (no git needed) -------------------------------------------------------------
# gate [--rounds N]: N = canary rounds already run in this convergence attempt. Prints canary=yes|no and reason=.
# no when N >= 2, when the 5-hour usage is above 50%, or when the weekly budget is nearly spent (within 10 points of
# weekly_limit, default 70, and today is not a weekly_free_day). Windows whose reset time has passed do not count.
if [ "$cmd" = gate ]; then
  rounds=0
  set -- "${args[@]+"${args[@]}"}"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --rounds) [ "$#" -ge 2 ] || die "--rounds needs a number"; rounds="$2"; shift 2 ;;
      *) die "gate takes only --rounds N" ;;
    esac
  done
  case "$rounds" in ''|*[!0-9]*) die "--rounds needs a number" ;; esac
  rounds=$((10#${rounds:0:6}))
  gno() { printf 'canary=no\nreason=%s\n' "$1"; exit 0; }
  [ "$rounds" -lt 2 ] || gno "at most 2 canary rounds per convergence attempt (planted and clean rounds both count): fall back to the normal rule and note \"canary not caught — convergence measured without canary\""
  fp=""; fr=""; wp=""; wr=""; wl=70; wf="7"; now="$(date +%s)"
  if [ -n "$cfgdir" ]; then
    if [ -f "$cfgdir/autopilot-usage" ]; then
      while IFS= read -r ln || [ -n "$ln" ]; do
        ln="${ln%"$cr"}"
        case "$ln" in five_pct=*) fp="${ln#*=}" ;; five_reset=*) fr="${ln#*=}" ;; week_pct=*) wp="${ln#*=}" ;; week_reset=*) wr="${ln#*=}" ;; esac
      done < "$cfgdir/autopilot-usage"
    fi
    if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
      # read as the Stop hook reads it (issue #43): the first line of a key wins, spaces around the key and "=" and a
      # trailing comment or CR do not matter, "60.5" counts as 60, "6,7" lists days; a value that does not parse keeps the default
      seen=" "
      while IFS= read -r ln || [ -n "$ln" ]; do
        ln="${ln#$'\xef\xbb\xbf'}"; ln="${ln%%#*}"
        case "$ln" in *=*) ;; *) continue ;; esac
        k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"
        case "$k" in weekly_limit|weekly_free_days) ;; *) continue ;; esac
        case "$seen" in *" $k "*) continue ;; esac
        seen="$seen$k "
        if [ "$k" = weekly_limit ]; then v="${v%%[.,]*}"; v="${v//[!0-9]/}"; [ -n "$v" ] && wl="$v"
        else v="${v//,/ }"; v="${v//[[:space:]]/ }"; case "$v" in *[!0-9\ ]*) ;; *) wf="$v" ;; esac; fi
      done < <(confcat)
    fi
  fi
  # A number as written by the status line ("26.9": the whole part counts) or by hand ("08": decimal, never octal).
  num() { local v="${1%%[.,]*}"; v="${v//[[:space:]]/}"; case "$v" in ''|*[!0-9]*) return 1 ;; esac; N=$((10#${v:0:12})); }
  if num "$fp"; then
    fpn="$N"; live=1; if num "$fr" && [ "$N" -le "$now" ] && [ "$N" -gt 0 ]; then live=0; fi
    [ "$live" = 0 ] || [ "$fpn" -le 50 ] || gno "5-hour usage is $fpn% (canary rounds run only at 50% or less)"
  fi
  if num "$wp"; then
    wpn="$N"; live=1; if num "$wr" && [ "$N" -le "$now" ] && [ "$N" -gt 0 ]; then live=0; fi
    if num "$wl"; then wl="$N"; else wl=70; fi; [ "$wl" -gt 0 ] || wl=70
    today="$(date +%u)"; free=0
    for dd in $wf; do [ "$dd" = "$today" ] && free=1; done
    if [ "$live" = 1 ] && [ "$free" = 0 ] && [ "$wpn" -ge "$((wl - 10))" ]; then gno "weekly usage is $wpn% of a $wl% limit: the budget is nearly spent"; fi
  fi
  printf 'canary=yes\nreason=%s\n' "within the round and usage limits${fp:+ (5-hour usage ${fp}%)}"
  exit 0
fi

git --version >/dev/null 2>&1 || die "git is not installed"
[ -d "$root" ] || die "project folder $(q "$root") does not exist"
gitp() { git -c core.fsmonitor=false -C "$root" "$@"; }
top="$(gitp rev-parse --show-toplevel 2>/dev/null)" || top=""
[ -n "$top" ] || die "$(q "$root") is not in a git repository"
case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) die "the repository is at a filesystem root: not used" ;; esac
if [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then die "the repository is the home directory (dotfiles): not used"; fi
prefix="$(gitp rev-parse --show-prefix 2>/dev/null)"; prefix="${prefix%/}"
{ [ -L "$root/.claude" ] || [ -L "$d" ] || [ -L "$cdir" ] || [ -L "$tsv" ]; } && die "$(q "$d") is reached through a symbolic link: foreign state"
[ -n "$(gitp ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ] && die "git tracks files in $(q "$d"): they came with the repository"

# commondir <checkout> -> R: the repository's shared git directory, as an absolute physical path ("" when none).
commondir() {
  local c
  R=""; c="$(git -c core.fsmonitor=false -C "$1" rev-parse --git-common-dir 2>/dev/null)" || return 1
  [ -n "$c" ] || return 1
  R="$(cd "$1" 2>/dev/null && cd "$c" 2>/dev/null && pwd -P)" || R=""
  [ -n "$R" ]
}
commondir "$top" || die "cannot find the git directory of $(q "$top")"; common="$R"

# State of one round: .claude/autopilot/canary/<ID>/state (key=value) and .../canaries (the sealed canary file).
validid() { case "$1" in [0-9]*) case "$1" in *[!0-9-]*) return 1 ;; esac ;; *) return 1 ;; esac; [ "${#1}" -le 24 ]; }
load() {   # load <id>: the round's state into S_* (refuses a round this script did not make)
  local id="$1" ln i=0
  validid "$id" || die "\"$id\" is not a canary round ID (YYYYMMDD-HHMMSS)"
  sd="$cdir/$id"; sf="$sd/state"; setcf "$id"
  { [ -L "$sd" ] || [ -L "$sf" ] || [ -L "$cf" ]; } && die "$(q "$sd") holds a symbolic link: foreign state"
  [ -f "$sf" ] || die "no canary round $id in $(q "$cdir")"
  S_wt=""; S_br=""; S_base=""; S_review=""; S_sealed=""; S_cleaned=""; S_prefix=""; S_from=""; S_guard=""; S_mode=""
  while [ "$i" -lt 32 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in
      worktree=*) S_wt="${ln#worktree=}" ;;  branch=*) S_br="${ln#branch=}" ;;  base=*) S_base="${ln#base=}" ;;
      review=*) S_review="${ln#review=}" ;;  sealed=*) S_sealed="${ln#sealed=}" ;;
      cleaned=*) S_cleaned="${ln#cleaned=}" ;;  prefix=*) S_prefix="${ln#prefix=}" ;;
      from=*) S_from="${ln#from=}" ;;  guard=*) S_guard="${ln#guard=}" ;;  mode=*) S_mode="${ln#mode=}" ;;
    esac
  done < "$sf"
  # Only what create itself writes is accepted: the name pattern ties the paths and the branch to this ID.
  [ "$S_br" = "autopilot-canary/$id" ] || die "$(q "$sf") does not name the branch autopilot-canary/$id: not this script's round"
  [ "$S_wt" = "${top%/*}/${top##*/}-canary-$id" ] || die "$(q "$sf") names the scratch worktree $(q "$S_wt"), not $(q "${top%/*}/${top##*/}-canary-$id"): not this script's round"
  [ -z "$S_review" ] || [ "$S_review" = "$S_wt-review" ] || die "$(q "$sf") names the review copy $(q "$S_review"), not $(q "$S_wt-review")"
  [ "$S_prefix" = "$prefix" ] || die "$(q "$sf") was made for the project folder '${S_prefix:-.}' of the repository, not '${prefix:-.}'"
}
setstate() {   # setstate <key> <value>: replace or add one line (a fresh file renamed into place)
  local t ln
  t="$(mktemp "$sd/.state.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"
  { while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in "$1="*) ;; *) printf '%s\n' "$ln" ;; esac; done < "$sf"
    printf '%s=%s\n' "$1" "$2"; } > "$t" && mv -f "$t" "$sf" || { rm -f "$t"; die "cannot write $(q "$sf")"; }
}
# scratchok: the recorded scratch folder is a linked worktree of this repository — not the project's checkout or any
# folder outside the pattern — and has its own branch (or, for clean, a detached HEAD) checked out.
scratchok() {
  local h c
  [ -d "$S_wt" ] && [ ! -L "$S_wt" ] || return 1
  [ "$S_wt" -ef "$top" ] && return 1
  [ -f "$S_wt/.git" ] || return 1
  commondir "$S_wt" && [ "$R" -ef "$common" ] || return 1
  c="$(git -c core.fsmonitor=false -C "$S_wt" rev-parse --show-toplevel 2>/dev/null)" && [ "$c" -ef "$S_wt" ] || return 1
  h="$(git -c core.fsmonitor=false -C "$S_wt" symbolic-ref -q HEAD 2>/dev/null)"
  [ "$h" = "refs/heads/$S_br" ] && return 0
  [ "${1:-}" = detached-ok ] && [ -z "$h" ] && return 0
  return 1
}
gits() { git -c core.fsmonitor=false -c core.quotepath=false -c user.name="$IDC" -c user.email="$IDC@invalid" -c commit.gpgsign=false -C "$S_wt" "$@"; }

# readcanaries: parse the canary file into C_id C_file C_line C_kw (arrays; the "what" field is for people); dies on a malformed file.
readcanaries() {
  local ln n=0 id f l k rest w kd
  C_id=(); C_file=(); C_line=(); C_kw=(); C_kind=()
  { [ -f "$cf" ] && [ ! -L "$cf" ]; } || die "no canary file at $(q "$cf"): the saboteur writes it before the seal"
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in ''|'#'*) continue ;; esac
    n=$((n + 1)); [ "$n" -le 16 ] || die "$(q "$cf") has too many lines"
    id="${ln%%|*}"; rest="${ln#*|}"; f="${rest%%|*}"; rest="${rest#*|}"; l="${rest%%|*}"; rest="${rest#*|}"
    k="${rest%%|*}"; w="${rest#*|}"; kd=""; case "$w" in *"|"*) kd="${w#*|}" ;; esac
    case "$kd" in ""|bug|gate-gaming|potemkin) ;; *) die "canary $id: the kind \"$kd\" is not bug, gate-gaming or potemkin" ;; esac
    kd="${kd:-bug}"
    case "$ln" in *'|'*'|'*'|'*'|'*) ;; *) die "$(q "$cf") line $n is not \"ID|file|line|keywords|what[|kind]\"" ;; esac
    f="${f#./}"
    case "$l" in ''|*[!0-9]*) die "canary $id: the line \"$l\" is not a number" ;; esac
    case "$f" in ''|/*|*..*|*[[:cntrl:]]*) die "canary $id: \"$f\" is not a path inside the project" ;; esac
    case "$id" in ''|*[!A-Za-z0-9_-]*) die "canary ID \"$id\" may use only letters, digits, _ and -" ;; esac
    [ -n "${k//[ ,]/}" ] || die "canary $id has no keywords (distinctive words a finding about it would contain)"
    C_id+=("$id"); C_file+=("$f"); C_line+=("$((10#$l))"); C_kw+=("$k"); C_kind+=("$kd")
  done < "$cf"
  [ "${#C_id[@]}" -ge 1 ] || die "$(q "$cf") lists no canary"
  [ "${#C_id[@]}" -le 2 ] || die "$(q "$cf") lists ${#C_id[@]} canaries: plant 1 or 2"
}
# guard_snapshot <checkout> -> G: "<run branch ref or detached>@<sha> main@<sha>" — the refs the saboteur must not move.
guard_snapshot() {
  local c="$1" ref sha m ms=""
  ref="$(git -c core.fsmonitor=false -C "$c" symbolic-ref -q HEAD 2>/dev/null)"; sha="$(git -c core.fsmonitor=false -C "$c" rev-parse -q HEAD 2>/dev/null)"
  for m in main master; do
    s="$(gitp rev-parse -q --verify "refs/heads/$m" 2>/dev/null)" && { ms="$m@$s"; break; }
  done
  G="${ref:-detached}@$sha ${ms:-nomain@-}"
}
# Keywords that name no specific identifier: a finding containing only these does not identify a canary.
GENERIC=" bug bugs error errors fix issue issues check checks value values return returns null none empty off loop condition wrong missing incorrect should function code line lines file files test tests data input output result results variable index bounds bound handling handle logic problem fails failure crash validation "
generickw() { case "$GENERIC" in *" $1 "*) return 0 ;; esac; [ "${#1}" -lt 4 ]; }
# haskw <file text> <keywords>: 0 when some keyword is specific (4+ chars, not generic) and occurs in the file text.
specifickw() {
  local k kw="$2" IFS=,
  for k in $kw; do
    k="${k#"${k%%[![:space:]]*}"}"; k="${k%"${k##*[![:space:]]}"}"; [ -n "$k" ] || continue
    generickw "$(printf '%s' "$k" | tr 'A-Z' 'a-z')" && continue
    printf '%s' "$1" | grep -qiF -e "$k" && return 0
  done
  return 1
}
sum() { cksum < "$1" | { read -r a b _; printf '%s-%s' "$a" "$b"; }; }

# --- create --------------------------------------------------------------------------------------------------------
if [ "$cmd" = create ]; then
  cleanround=0
  case "${#args[@]}:${args[0]:-}" in 0:) ;; 1:--clean) cleanround=1 ;; *) die "create takes no ID (it makes a new one) and only the option --clean" ;; esac
  from="${from:-$root}"; from="${from%/}"
  [ -d "$from" ] || die "--from $(q "$from") is not a folder"
  commondir "$from" && [ "$R" -ef "$common" ] || die "--from $(q "$from") is not a checkout of the project's repository"
  base="$(git -c core.fsmonitor=false -C "$from" rev-parse -q --verify 'HEAD^{commit}' 2>/dev/null)" || base=""
  [ -n "$base" ] || die "$(q "$from") has no commit yet"
  [ -n "$(git -c core.fsmonitor=false -C "$from" status --porcelain --untracked-files=no 2>/dev/null | head -n 1)" ] \
    && warn "$(q "$from") has uncommitted changes: only its last commit is copied"
  mkdir -p "$cdir" 2>/dev/null || die "cannot create $(q "$cdir")"
  id0="$(date +%Y%m%d-%H%M%S)"; id="$id0"; k=1
  while :; do
    wt="${top%/*}/${top##*/}-canary-$id"; br="autopilot-canary/$id"
    if ! { [ -e "$wt" ] || [ -L "$wt" ] || [ -e "$wt-review" ] || [ -e "$cdir/$id" ] || gitp show-ref --verify -q "refs/heads/$br"; }; then
      setcf "$id"
      if [ -n "$sealroot" ]; then
        [ -L "$sealroot" ] && die "$(q "$sealroot") is a symbolic link: foreign state"
        mkdir -p "$sealroot" 2>/dev/null && chmod go-rwx "$sealroot" 2>/dev/null
      fi
      if mkdir "$cdir/$id" 2>/dev/null; then   # mkdir: of two creates at the same moment only one gets the ID
        [ -z "$sealroot" ] && break
        mkdir "$sealroot/$id" 2>/dev/null && break
        rmdir "$cdir/$id" 2>/dev/null
      fi
    fi
    k=$((k + 1)); [ "$k" -le 99 ] || die "no free canary ID near $id0"
    id="$id0-$k"
  done
  sd="$cdir/$id"; sf="$sd/state"; setcf "$id"
  # The worktree first: if git refuses, nothing but the empty state folder exists (and is removed).
  if ! gitp worktree add -q -b "$br" "$wt" "$base" >/dev/null 2>&1; then
    rmdir "$sd" 2>/dev/null; [ -n "$sealroot" ] && rmdir "$sealroot/$id" 2>/dev/null
    die "git worktree add -b $(q "$br") $(q "$wt") $base failed: nothing was changed"
  fi
  # What the seal must find unchanged: the run's branch (the checkout's HEAD) and main (or master).
  guard_snapshot "$from"
  printf 'worktree=%s\nbranch=%s\nbase=%s\nfrom=%s\nprefix=%s\ncreated=%s\nguard=%s\n' "$wt" "$br" "$base" "$from" "$prefix" "$(date +%s)" "$G" > "$sf" \
    || die "cannot write $(q "$sf") (the scratch worktree $(q "$wt") exists; remove it with: git worktree remove --force $(q "$wt") && git branch -D $(q "$br"))"
  if [ "$cleanround" = 1 ]; then
    printf 'mode=clean\n' >> "$sf" || die "cannot write $(q "$sf")"
    printf 'id=%s\nscratch=%s\nkind=clean\nnext=seal this ID without planting anything (no canary file), then review the review= copy\n' "$id" "$wt${prefix:+/$prefix}"
    exit 0
  fi
  printf 'id=%s\nscratch=%s\ncanaries=%s\n' "$id" "$wt${prefix:+/$prefix}" "$cf"
  exit 0
fi

# --- snapshot / check: did the reviewer leave the working tree as it found it? ---------------------------------------
# snaptree <dir>: HEAD and, for every path git status --porcelain --untracked-files=all lists (changed and untracked
# files; ignored files and .claude/autopilot/ are left out), its status and a checksum of its content: an edit of a file
# that was already modified changes the checksum, so it is seen too.
snaptree() {
  local dir="$1" t ln p
  t="$(git -c core.fsmonitor=false -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || { printf 'tree=%s\nunreadable\n' "$dir"; return 0; }
  printf 'tree=%s\nhead=%s\n' "$dir" "$(git -c core.fsmonitor=false -C "$t" rev-parse -q HEAD 2>/dev/null)"
  git -c core.fsmonitor=false -c core.quotepath=false -C "$t" status --porcelain --untracked-files=all 2>/dev/null | while IFS= read -r ln; do
    p="${ln:3}"; case "$p" in *" -> "*) p="${p##* -> }" ;; esac
    p="${p#\"}"; p="${p%\"}"
    case "$p" in .claude/autopilot|.claude/autopilot/*|*/.claude/autopilot|*/.claude/autopilot/*) continue ;; esac
    if [ -f "$t/$p" ]; then printf '%s %s %s\n' "${ln:0:2}" "$p" "$(sum "$t/$p")"; else printf '%s %s -\n' "${ln:0:2}" "$p"; fi
  done
}
if [ "$cmd" = snapshot ] || [ "$cmd" = check ]; then
  label=""; cid=""
  set -- "${args[@]+"${args[@]}"}"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --canary) [ "$#" -ge 2 ] || die "--canary needs a round ID"; cid="$2"; shift 2 ;;
      -*) die "$cmd takes only --canary ID and a label" ;;
      *) [ -z "$label" ] || die "$cmd takes one label"; label="$1"; shift ;;
    esac
  done
  label="${label:-review}"
  case "$label" in *[!A-Za-z0-9_-]*|'') die "the label may use only letters, digits, _ and -" ;; esac
  [ "${#label}" -le 40 ] || die "the label is too long"
  snapdir="${from:-$root}"; snapdir="${snapdir%/}"
  [ -d "$snapdir" ] || die "$(q "$snapdir") is not a folder"
  rvdir=""
  if [ -n "$cid" ]; then
    load "$cid"; [ -n "$S_review" ] && [ -d "$S_review" ] && [ ! -L "$S_review" ] || die "round $cid has no review copy: seal it first"
    rvdir="$S_review"
  fi
  snaprec() { snaptree "$snapdir"; [ -z "$rvdir" ] || snaptree "$rvdir"; }
  [ -L "$d/review-snapshot" ] && die "$(q "$d/review-snapshot") is a symbolic link: foreign state"
  rf="$d/review-snapshot/$label"
  if [ "$cmd" = snapshot ]; then
    mkdir -p "$d/review-snapshot" 2>/dev/null || die "cannot create $(q "$d/review-snapshot")"
    t="$(mktemp "$d/review-snapshot/.snap.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$d/review-snapshot")"
    snaprec > "$t" && mv -f "$t" "$rf" || { rm -f "$t"; die "cannot write $(q "$rf")"; }
    printf 'snapshot=%s\n' "$rf"; exit 0
  fi
  { [ -f "$rf" ] && [ ! -L "$rf" ]; } || die "no snapshot $(q "$rf"): run snapshot before the review starts"
  t="$(mktemp "$d/review-snapshot/.now.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$d/review-snapshot")"
  snaprec > "$t"
  if cmp -s "$rf" "$t"; then rm -f "$t"; printf 'tree=unchanged\n'; exit 0; fi
  printf 'tree=changed\nthe reviewer changed the working tree: the round does not count; revert the change, or keep it only by a logged decision\n'
  diff "$rf" "$t" | sed -n '/^[<>]/p' | head -n 20
  rm -f "$t"; exit 1
fi

[ "${#args[@]}" -ge 1 ] || die "$cmd needs a canary round ID (create prints it)"

# --- seal ----------------------------------------------------------------------------------------------------------
if [ "$cmd" = seal ]; then
  [ "${#args[@]}" -eq 1 ] || die "seal takes one ID"
  id="${args[0]}"; load "$id"
  [ -z "$S_cleaned" ] || die "round $id was cleaned up already"
  [ -z "$S_sealed" ] || die "round $id is sealed already (review copy: $(q "$S_review"))"
  scratchok || die "$(q "$S_wt") is not this round's scratch worktree with $(q "$S_br") checked out: not sealed"
  # The saboteur is confined by its prompt only (it has Bash and Edit): so the seal checks that the run's branch and main
  # did not move while it ran, and refuses to seal if they did.
  [ -n "$S_guard" ] || die "round $id has no guard snapshot of the run's branch and main: not sealed"
  { [ -d "$S_from" ] && commondir "$S_from" && [ "$R" -ef "$common" ]; } || die "the checkout $(q "$S_from") of round $id is gone: not sealed"
  guard_snapshot "$S_from"
  [ "$G" = "$S_guard" ] || die "the run's branch or main moved while the saboteur ran (was: $S_guard; now: $G): not sealed, review nothing from this round and clean it up"
  if [ "$S_mode" = clean ]; then
    # A clean round: nothing planted, nothing may differ from the base; the sealed record says so.
    [ "$(gits rev-parse -q HEAD 2>/dev/null)" = "$S_base" ] && [ -z "$(gits status --porcelain --untracked-files=no 2>/dev/null | head -n 1)" ] \
      || die "round $id is a clean round: the scratch copy was changed (a clean round plants nothing): clean it up"
    printf '# clean round: nothing planted\n' > "$cf" || die "cannot write $(q "$cf")"
  else
  readcanaries
  # The saboteur's edits become one commit on the scratch branch — never anywhere else (scratchok checked HEAD).
  gits add -u -- . >/dev/null 2>&1 || die "git add in $(q "$S_wt") failed"
  if ! gits diff --cached --quiet 2>/dev/null; then
    # No hooks: a pre-commit check would rightly reject the planted bugs, and this commit is never merged.
    mkdir -p "$sd/.nohooks" 2>/dev/null
    gits -c core.hooksPath="$sd/.nohooks" commit -q -m "canary $id" >/dev/null 2>&1 || die "git commit in $(q "$S_wt") failed"
  fi
  un="$(gits ls-files --others --exclude-standard 2>/dev/null | head -n 3)"
  [ -n "$un" ] && warn "untracked files in the scratch worktree are not part of the review copy: ${un//$'\n'/, }"
  changed="$(gits diff --name-only "$S_base" HEAD -- 2>/dev/null)"
  [ -n "$changed" ] || die "nothing was planted: the scratch branch $(q "$S_br") does not differ from its base"
  # Every changed file is a canary file, and every canary file changed: unrecorded edits would make the score lie.
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    rel="${f#"${prefix:+$prefix/}"}"; hit=0
    for c in "${C_file[@]}"; do [ "$c" = "$rel" ] && hit=1; done
    [ "$hit" = 1 ] || die "$(q "$f") was changed in the scratch copy but is not in the canary file: record it or undo the change"
  done <<< "$changed"
  i=0
  while [ "$i" -lt "${#C_id[@]}" ]; do
    p="${prefix:+$prefix/}${C_file[$i]}"
    printf '%s\n' "$changed" | grep -qxF -e "$p" || die "canary ${C_id[$i]}: $(q "${C_file[$i]}") was not changed"
    n="$(gits show "HEAD:$p" 2>/dev/null | wc -l | tr -d ' ')"
    specifickw "$(gits show "HEAD:$p" 2>/dev/null)" "${C_kw[$i]}" || die "canary ${C_id[$i]}: none of its keywords (${C_kw[$i]}) is a specific identifier (4+ characters, not a generic word like error or bug) that occurs in $(q "${C_file[$i]}"): name the function, variable or faulty expression"
    [ "${C_line[$i]}" -ge 1 ] && [ "${C_line[$i]}" -le "$((n + 1))" ] || die "canary ${C_id[$i]}: line ${C_line[$i]} is outside $(q "${C_file[$i]}") ($n lines)"
    i=$((i + 1))
  done
  fi
  # The review copy: the scratch tree in a fresh repository with one commit — no history, no other branches.
  rv="$S_wt-review"
  { [ -e "$rv" ] || [ -L "$rv" ]; } && die "$(q "$rv") already exists: not overwritten"
  tar --version >/dev/null 2>&1 || die "tar is not installed"
  mkdir "$rv" 2>/dev/null || die "cannot create $(q "$rv")"
  if [ -n "$prefix" ]; then tree="HEAD:$prefix"; else tree="HEAD"; fi
  gits archive --format=tar "$tree" | tar -xf - -C "$rv" || { rm -rf "$rv"; die "could not export the scratch tree into $(q "$rv")"; }
  gr() { git -c core.fsmonitor=false -c user.name="reviewer-snapshot" -c user.email="snapshot@invalid" -c commit.gpgsign=false -C "$rv" "$@"; }
  { gr init -q && gr add -A -f . && gr -c core.hooksPath="$sd/.nohooks" commit -q -m "Snapshot for review"; } >/dev/null 2>&1 || { rm -rf "$rv"; die "could not create the review repository in $(q "$rv")"; }
  printf '%s\n' "$id" > "$rv/.git/autopilot-canary" || { rm -rf "$rv"; die "cannot mark $(q "$rv")"; }
  chmod a-w "$cf" 2>/dev/null
  setstate review "$rv"; setstate sealed "$(sum "$cf")"
  printf 'review=%s\n' "$rv"
  exit 0
fi

# --- score ---------------------------------------------------------------------------------------------------------
if [ "$cmd" = score ]; then
  [ "${#args[@]}" -eq 2 ] || die "score takes an ID and the reviewer's findings file (or - for stdin)"
  id="${args[0]}"; fnd="${args[1]}"; load "$id"
  [ -n "$S_sealed" ] || die "round $id is not sealed: run seal first, then the review"
  { [ -f "$cf" ] && [ ! -L "$cf" ] && [ "$(sum "$cf")" = "$S_sealed" ]; } || die "the canary file $(q "$cf") changed after the seal: round $id cannot be scored"
  if [ "$S_mode" = clean ]; then C_id=(CLEAN); C_file=("no-such-file.zz"); C_line=(0); C_kw=(""); C_kind=(clean); else readcanaries; fi
  if [ "$fnd" = - ]; then ftmp="$(mktemp "$sd/.findings.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"; cat > "$ftmp"; fnd="$ftmp"; fi
  [ -f "$fnd" ] || die "no findings file $(q "$fnd")"
  ctmp="$(mktemp "$sd/.c.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$sd")"
  i=0; while [ "$i" -lt "${#C_id[@]}" ]; do printf '%s|%s|%s|%s\n' "${C_id[$i]}" "${C_file[$i]}" "${C_line[$i]}" "${C_kw[$i]}"; i=$((i + 1)); done > "$ctmp"
  # Findings are Markdown: one unit per top-level list item (or paragraph), its indented lines included. A unit's
  # severity is the first of blocker/critical/major/minor/nit near its start, else that of the heading it sits under.
  res="$(awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function sevof(s,   w, p, best, bp, r) {
      best = 0; bp = 100000
      for (w in R) if (match(s, "(^|[^a-z])" w "([^a-z]|$)")) { p = RSTART; if (p < bp) { bp = p; best = R[w] } }
      return best
    }
    function nearline(u, base, ln,   s, p, n1, n2, rest) {
      s = u
      while ((p = index(s, base ":")) > 0) {
        s = substr(s, p + length(base) + 1)
        if (match(s, /^[0-9]+/)) {
          n1 = substr(s, 1, RLENGTH) + 0; n2 = n1; rest = substr(s, RLENGTH + 1)
          if (match(rest, /^-[0-9]+/)) n2 = substr(rest, 2, RLENGTH - 1) + 0
          if (ln >= n1 - 3 && ln <= n2 + 3) return 1
        }
      }
      s = u
      while (match(s, /lines? [0-9]+/)) {
        n1 = substr(s, RSTART, RLENGTH); sub(/^lines? /, "", n1); n1 += 0
        if (ln >= n1 - 3 && ln <= n1 + 3) return 1
        s = substr(s, RSTART + RLENGTH)
      }
      return 0
    }
    function flush(   s, sv, j, f, base, k, nk, kw, hit, any, item) {
      if (cur == "") return
      s = tolower(cur); cur = ""
      item = (s ~ /^[ \t]*(([-*+]|[0-9]+[.)])[ \t]|\*\*\[|\[)/)
      sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/, "", s)
      sv = sevof(substr(s, 1, 80)); if (sv == 0) sv = hsev
      any = 0
      for (j = 1; j <= nc; j++) {
        f = tolower(F[j]); base = f; sub(/.*\//, "", base)
        if (index(s, f) == 0 && index(s, base) == 0) continue
        hit = nearline(s, base, L[j]) || (f != base && nearline(s, f, L[j]))
        nk = split(K[j], kw, ",")
        for (k = 1; k <= nk && !hit; k++) { kw[k] = trim(tolower(kw[k])); if (kw[k] != "" && length(kw[k]) >= 4 && !(kw[k] in GEN) && index(s, kw[k]) > 0) hit = 1 }
        # A finding with no severity word that matches a canary counts as LOW (minor).
        if (hit) { any = 1; if (sv == 0) sv = 2; if (sv > B[j]) B[j] = sv }
      }
      # An unrated list item that matches no canary is rated LOW too: it blocks "nits-only".
      if (!any && sv == 0 && item) sv = 2
      if (!any && sv > 0) { other++; if (sv > omax) omax = sv; if (sv >= 3) fmaj++ }
    }
    BEGIN { ng = split("bug bugs error errors fix issue issues check checks value values return returns null none empty off loop condition wrong missing incorrect should function code line lines file files test tests data input output result results variable index bounds bound handling handle logic problem fails failure crash validation", ga, " "); for (g = 1; g <= ng; g++) GEN[ga[g]] = 1
      R["nit"] = 1; R["minor"] = 2; R["major"] = 3; R["critical"] = 4; R["blocker"] = 4; R["nits"] = 1; R["minors"] = 2; R["majors"] = 3; R["blockers"] = 4; nc = 0; hsev = 0; cur = "" }
    FNR == NR { n = split($0, a, "|"); nc++; I[nc] = a[1]; F[nc] = a[2]; L[nc] = a[3] + 0; K[nc] = a[4]; B[nc] = 0; next }
    {
      l = $0; sub(/\r$/, "", l)
      if (l ~ /^[ \t]*$/) { flush(); next }
      # A heading (Markdown, a short bold line, or "Top 3 changes"): its severity word applies to the items under it;
      # the "Top 3" summary repeats findings, so its items are skipped.
      if (l ~ /^[ \t]*#/ || (l ~ /^[ \t]*\*\*[^*]+\*\*:?[ \t]*$/ && length(l) <= 48) || tolower(l) ~ /^[ \t]*(\*\*)?top (3|three)/) {
        flush(); hsev = sevof(tolower(l)); if (tolower(l) ~ /top (3|three)/) hsev = -1; next
      }
      if (hsev < 0) next
      if (l ~ /^ ?([-*+]|[0-9]+[.)])[ \t]/ || l ~ /^ ?(\*\*)?\[/ || cur == "") { flush(); cur = l; next }
      cur = cur " " l
    }
    END { flush(); for (j = 1; j <= nc; j++) print "c " I[j] " " B[j]; print "o " other + 0 " " omax + 0 " " fmaj + 0 }
  ' "$ctmp" "$fnd")" || { rm -f "$ctmp" "${ftmp:-}"; die "could not read the findings"; }
  rm -f "$ctmp" "${ftmp:-}"
  sevname() { case "$1" in 4) R=blocker ;; 3) R=major ;; 2) R=minor ;; 1) R=nit ;; *) R=unrated ;; esac; }
  planted="${#C_id[@]}"; found=0; nitr=0; lines=""; i=0
  while IFS=' ' read -r kind a b c; do
    case "$kind" in
      c) [ "$S_mode" = clean ] && continue
         sevname "$b"
         if [ "$b" -ge 2 ]; then found=$((found + 1)); st="found ($R)"
         elif [ "$b" = 1 ]; then nitr=$((nitr + 1)); st="reported only as a nit: not counted"
         else st="missed"; fi
         lines="$lines  $a: $st — ${C_file[$i]}:${C_line[$i]} [${C_kind[$i]}]"$'\n'; i=$((i + 1)) ;;
      o) others="$a"; omax="$b"; fmaj="$c" ;;
    esac
  done <<< "$res"
  if [ "$S_mode" = clean ]; then planted=0; fi
  recall=0; [ "$planted" -gt 0 ] && recall=$((found * 100 / planted))   # no ?: here: bash 3.2 divides in both branches
  if [ "$omax" -le 1 ]; then verdict="nits-only"; else sevname "$omax"; verdict="$R"; fi
  if [ "$S_mode" = clean ]; then counts=no; why="a clean round plants nothing, so it proves no recall; it uses one of the 2 canary rounds"
  elif [ "$found" = "$planted" ] && [ "$verdict" = nits-only ]; then counts=yes; why="every canary reported and the rest is nits"
  elif [ "$found" != "$planted" ]; then counts=no; why="$((planted - found)) of $planted canaries not reported: the review is not trusted"
  else counts=no; why="the other findings include $verdict"; fi
  if [ "$S_mode" = clean ]; then printf 'clean round %s: %s false findings (blocker or major)\n' "$id" "$fmaj"
  else printf 'canary round %s: planted %s, found %s (recall %s%%)\n%s' "$id" "$planted" "$found" "$recall" "$lines"; fi
  printf 'other findings: %s, verdict: %s\n' "$others" "$verdict"
  printf 'counts toward convergence: %s (%s)\n' "$counts" "$why"
  # The round's line in canary.tsv (a later score of the same round replaces it).
  t="$(mktemp "$d/.canary.XXXXXX" 2>/dev/null)" || die "cannot write in $(q "$d")"
  { if [ -f "$tsv" ]; then while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in "$id$tab"*) ;; *) printf '%s\n' "$ln" ;; esac; done < "$tsv"
    else printf 'id\tplanted\tfound\tnit_rated\tother\tverdict\tcounts\tscored\tkinds\tfalse_major\n'; fi
    kinds=","; for kd in "${C_kind[@]}"; do case "$kinds" in *",$kd,"*) ;; *) kinds="$kinds$kd," ;; esac; done; kinds="${kinds#,}"; kinds="${kinds%,}"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "$planted" "$found" "$nitr" "$others" "$verdict" "$counts" "$(date +%s)" "$kinds" "$([ "$S_mode" = clean ] && echo "$fmaj" || echo -)"
  } > "$t" && mv -f "$t" "$tsv" || { rm -f "$t"; die "cannot write $(q "$tsv")"; }
  if [ "$S_mode" = clean ]; then setstate scored "clean $fmaj false $verdict"; else setstate scored "$found/$planted $verdict $counts"; fi
  exit 0
fi

# --- clean ---------------------------------------------------------------------------------------------------------
cleanone() {   # cleanone <id>: 0 when everything of that round is gone; 1 (with a warning) when something was kept
  local id="$1" ok=0 h
  load "$id"
  # The review copy: only at the recorded path and only with its marker naming this round.
  if [ -n "$S_review" ] && { [ -e "$S_review" ] || [ -L "$S_review" ]; }; then
    h=""; { [ -d "$S_review" ] && [ ! -L "$S_review" ] && [ -f "$S_review/.git/autopilot-canary" ] && [ ! -L "$S_review/.git/autopilot-canary" ]; } \
      && IFS= read -r h < "$S_review/.git/autopilot-canary"
    if [ "${h%"$cr"}" = "$id" ] && ! [ "$S_review" -ef "$top" ]; then
      chmod -R u+w "$S_review" 2>/dev/null; rm -rf "$S_review" 2>/dev/null
      [ -e "$S_review" ] && { warn "could not delete the review copy $(q "$S_review")"; ok=1; }
    else warn "$(q "$S_review") is not round $id's review copy (no marker): left alone"; ok=1; fi
  fi
  # The scratch worktree: only a linked worktree of this repository at the recorded path, on its branch (or detached).
  if [ -e "$S_wt" ] || [ -L "$S_wt" ]; then
    if scratchok detached-ok; then
      gitp worktree remove --force "$S_wt" >/dev/null 2>&1 || { warn "git worktree remove --force $(q "$S_wt") failed"; ok=1; }
    else warn "$(q "$S_wt") is not round $id's scratch worktree (another branch is checked out, or it is not a worktree of this repository): left alone"; ok=1; fi
  elif gitp worktree list --porcelain 2>/dev/null | grep -qxF "worktree $S_wt"; then
    gitp worktree remove "$S_wt" >/dev/null 2>&1   # its folder is gone: git forgets that one entry (never a global prune)
  fi
  # The branch: only autopilot-canary/<id>, and only once no worktree has it checked out.
  if gitp show-ref --verify -q "refs/heads/$S_br"; then
    if [ "$ok" = 0 ]; then gitp branch -D "$S_br" >/dev/null 2>&1 || { warn "git branch -D $(q "$S_br") failed (is it checked out somewhere?)"; ok=1; }
    else warn "branch $(q "$S_br") kept until its worktree is gone"; fi
  fi
  # The sealed canary file outside the project: only <config>/autopilot-canary/<ID> (its folder and the file in it).
  if [ -n "$sealroot" ] && [ -d "$sealroot/$id" ] && [ ! -L "$sealroot/$id" ] && [ "$ok" = 0 ]; then
    chmod -R u+w "$sealroot/$id" 2>/dev/null; rm -rf "$sealroot/$id" 2>/dev/null
    [ -e "$sealroot/$id" ] && { warn "could not delete $(q "$sealroot/$id")"; ok=1; }
  fi
  [ "$ok" = 0 ] && { setstate cleaned "$(date +%s)"; printf 'cleaned %s\n' "$id"; }
  return "$ok"
}
if [ "${args[0]}" = --all ]; then
  rc=0; nn=0
  for s in "$cdir"/*/state; do
    [ -f "$s" ] || continue
    id="${s%/state}"; id="${id##*/}"; validid "$id" || continue
    grep -q '^cleaned=' "$s" 2>/dev/null && continue
    nn=$((nn + 1)); ( cleanone "$id" ) || rc=1
  done
  [ "$nn" -gt 0 ] || printf 'nothing to clean\n'
  exit "$rc"
fi
[ "${#args[@]}" -eq 1 ] || die "clean takes one ID or --all"
cleanone "${args[0]}"
