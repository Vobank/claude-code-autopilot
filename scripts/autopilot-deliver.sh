#!/usr/bin/env bash
# claude-code-autopilot v2.3.2 — PR delivery: at the end of a run, pushes the run's own branch and opens (or updates) a
# DRAFT pull request with the review packet's PR description. Opt-in: deliver=pr; the default deliver=local does nothing.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-deliver.sh [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
#         Run it after autopilot-report.sh (references/stopping.md): the PR body is report.md's PR description.
# Reads:  deliver= from <config>/autopilot.conf (else the [autopilot] section of <config>/vobank.conf), taint= the same
#         way; .claude/autopilot/{run,worktree,log.md,report.md}; the session's taint record
#         <config>/autopilot-taint/<$CLAUDE_CODE_SESSION_ID>.
# Checks, in this order (the first that fails skips delivery, says why, and changes nothing):
#         deliver=pr; the state folder is the project's own (no links); a run file with this run's start tag; git; the
#         run's branch autopilot/<ts> exists (mode=worktree: in the run's worktree, from the record's worktree=); at
#         least one commit since the start tag; origin is on GitHub (remote.origin.url as written: https://github.com/,
#         git@github.com: or ssh://git@github.com/); gh is installed and logged in; the session is not tainted while
#         taint=on (a pull request is a push: the taint guard's rule holds, and only the user's next message clears it);
#         report.md has a PR description.
# Does:   git push origin refs/heads/autopilot/<ts>:refs/heads/autopilot/<ts> — only that branch, never another branch,
#         a tag or --force, hooks not skipped; then, when an open PR has that head, gh pr edit --body-file (a continued
#         run), else gh pr create --draft into the branch the run started from (the worktree record's from=; else the
#         one local branch besides autopilot/* that contains the start tag; else origin's default branch). Title: the
#         first line of the log's goal. Each network step has a time limit (60 s; AUTOPILOT_DELIVER_TIMEOUT for tests).
# Writes: .claude/autopilot/pr (url=, number=, branch=, state=draft, at=), one "PR: <url>" line in log.md (once per
#         url) and a "Pull request" section at the end of report.md. Never merges, marks ready, requests reviewers,
#         comments, closes or deletes anything.
# Output: one line "deliver: off" / "deliver: skipped: <reason>" / "deliver: created <url>" / "deliver: updated <url>",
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
  local known=" five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes deliver "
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

[ $# -le 1 ] || { echo "usage: autopilot-deliver.sh [project dir]" >&2; exit 2; }
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
d="$root/.claude/autopilot"; log="$d/log.md"; rep="$d/report.md"; runf="$d/run"; rec="$d/worktree"
limit="${AUTOPILOT_DELIVER_TIMEOUT:-60}"; case "$limit" in ''|*[!0-9]*) limit=60 ;; esac
br=""

skip() {   # skip <reason>: nothing was pushed or opened
  printf 'deliver: skipped: %s\n' "$1"
  if [ -n "$br" ]; then printf 'tell user: no pull request was opened (%s); the run'"'"'s commits stay on %s\n' "$1" "$br"
  else printf 'tell user: no pull request was opened (%s)\n' "$1"; fi
  exit 0
}
lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# 1. opt-in
deliver=""; taint=""
while IFS= read -r ln; do
  case "$ln" in
    deliver=*) deliver="$(lc "${ln#deliver=}")" ;;
    taint=*) taint="$(lc "${ln#taint=}")" ;;
  esac
done < <(confcat "$cfgdir" 2>/dev/null)
deliver="${deliver//[[:space:]]/}"; taint="${taint//[[:space:]]/}"
[ "$deliver" = pr ] || { echo "deliver: off"; exit 0; }

# 2. the run: its own state, its start tag, its branch, its checkout
{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && skip "the state folder is reached through a link (foreign state)"
[ -f "$runf" ] && [ ! -L "$runf" ] || skip "no run file in .claude/autopilot (not an autopilot run)"
tag=""; mode=""; i=0
while [ "$i" -lt 16 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"
  case "$ln" in tag=*) [ -z "$tag" ] && tag="${ln#tag=}" ;; mode=*) [ -z "$mode" ] && mode="${ln#mode=}" ;; esac
done < "$runf"
case "$tag" in autopilot-start-[0-9]*) ;; *) skip "the run file names no start tag" ;; esac
case "$tag" in *[!A-Za-z0-9._-]*) skip "the run file's tag is not a tag name" ;; esac
br="autopilot/${tag#autopilot-start-}"
command -v git >/dev/null 2>&1 || skip "git is not installed"
gw="$root"; from=""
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
  [ -n "$wt" ] && [ -d "$wt" ] || skip "the run's worktree is gone (merged or removed)"
  gw="$wt"
fi
git_() { git -c core.fsmonitor=false -C "$gw" "$@"; }
git_ rev-parse --is-inside-work-tree >/dev/null 2>&1 || skip "the project is not a git repository"
git_ rev-parse -q --verify "refs/heads/$br" >/dev/null 2>&1 || skip "the run's branch $br does not exist"
git_ rev-parse -q --verify "refs/tags/$tag" >/dev/null 2>&1 || skip "the run's start tag $tag does not exist"
n="$(git_ rev-list --count "refs/tags/$tag..refs/heads/$br" 2>/dev/null)"
case "$n" in ''|*[!0-9]*) n=0 ;; esac
[ "$n" -gt 0 ] || skip "the run made no commits"

# 3. GitHub, gh, taint
url="$(git_ config --get remote.origin.url 2>/dev/null)"
case "$url" in
  https://github.com/*) slug="${url#https://github.com/}" ;;
  git@github.com:*) slug="${url#git@github.com:}" ;;
  ssh://git@github.com/*) slug="${url#ssh://git@github.com/}" ;;
  '') skip "the project has no origin remote" ;;
  *) skip "origin is not on GitHub" ;;
esac
slug="${slug%/}"; slug="${slug%.git}"
case "$slug" in */*/*|/*|*/|*[!A-Za-z0-9._/-]*|'') skip "origin's GitHub address is not owner/repository" ;; */*) ;; *) skip "origin's GitHub address is not owner/repository" ;; esac
command -v gh >/dev/null 2>&1 || skip "the GitHub CLI (gh) is not installed"

tmpd="$(mktemp -d 2>/dev/null)" || skip "no temporary folder"
trap 'rm -rf "$tmpd"' EXIT
# timed <file stem> <command...>: runs it with stdout/stderr in $tmpd/<stem>.out/.err; 124 after $limit seconds
timed() {
  local stem="$1" pid t=0; shift
  "$@" > "$tmpd/$stem.out" 2> "$tmpd/$stem.err" < /dev/null &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$t" -ge $((limit * 10)) ]; then
      kill "$pid" 2>/dev/null; sleep 1; kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 124
    fi
    sleep 0.1; t=$((t + 1))
  done
  wait "$pid"
}
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1
timed auth gh auth status || skip "gh is not logged in (run gh auth login yourself)"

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
body="$tmpd/body.md"; : > "$body"
awk 'BEGIN{n=0} /^~~~markdown$/{n++} END{print n}' "$rep" > "$tmpd/blocks"
nb="$(cat "$tmpd/blocks")"; case "$nb" in ''|*[!0-9]*) nb=0 ;; esac
[ "$nb" -gt 0 ] || skip "the review packet has no PR description"
awk -v want="$nb" '/^~~~markdown$/{k++; if (k==want) {on=1; next}} on && /^~~~$/{exit} on{print}' "$rep" > "$body"
[ -s "$body" ] || skip "the review packet's PR description is empty"
title="$(awk '/^## /{s=1; next} s && NF {sub(/^[-*] +/, ""); print; exit}' "$body")"
title="${title//\`/}"; title="${title//\*\*/}"
[ -n "$title" ] || title="Autopilot run ${tag#autopilot-start-}"
[ "${#title}" -le 72 ] || title="${title:0:69}..."
printf '\n\n---\n*Opened as a draft by autopilot (deliver=pr) from `%s`. Review it, then mark it ready and merge it yourself.*\n' "$br" >> "$body"

# 5. push only the run's branch
[ "${br#autopilot/}" != "$br" ] || skip "refusing to push a branch outside autopilot/*"
timed push git_ push origin "refs/heads/$br:refs/heads/$br"; rc=$?
if [ "$rc" = 124 ]; then skip "git push did not finish within $limit s"
elif [ "$rc" != 0 ]; then
  e="$(tail -n 1 "$tmpd/push.err" 2>/dev/null | tr -d '\r')"; skip "git push failed${e:+: ${e:0:160}}"
fi

# 6. the base branch: the one the run started from
if [ -z "$from" ]; then
  cands="$(git_ for-each-ref --format='%(refname:short)' --contains "refs/tags/$tag" refs/heads 2>/dev/null | grep -v '^autopilot/')"
  [ -n "$cands" ] && [ "$(printf '%s\n' "$cands" | wc -l | tr -d ' ')" = 1 ] && from="$cands"
fi
if [ -n "$from" ]; then
  timed base git_ ls-remote --heads origin "refs/heads/$from"
  [ -s "$tmpd/base.out" ] || from=""
fi
if [ -z "$from" ]; then
  timed def gh repo view "$slug" --json defaultBranchRef --jq .defaultBranchRef.name || skip "the branch was pushed, but origin's default branch could not be read"
  from="$(head -n 1 "$tmpd/def.out" | tr -d '\r')"
  [ -n "$from" ] || skip "the branch was pushed, but origin has no default branch"
fi
[ "$from" != "$br" ] || skip "the run's branch is its own base"

# 7. update the open PR of this branch, or open a draft
timed list gh pr list -R "$slug" --head "$br" --state open --json number,url --jq '.[0] | "\(.number) \(.url)"' \
  || skip "the branch was pushed, but its pull requests could not be listed"
existing="$(head -n 1 "$tmpd/list.out" | tr -d '\r')"
case "$existing" in [0-9]*' 'https://*) ;; *) existing="" ;; esac
if [ -n "$existing" ]; then
  num="${existing%% *}"; prurl="${existing#* }"
  timed edit gh pr edit "$num" -R "$slug" --body-file "$body" || skip "the branch was pushed, but the PR body could not be updated"
  verb=updated
else
  timed create gh pr create -R "$slug" --draft --base "$from" --head "$br" --title "$title" --body-file "$body" \
    || { e="$(tail -n 1 "$tmpd/create.err" 2>/dev/null | tr -d '\r')"; skip "the branch was pushed, but the PR could not be opened${e:+: ${e:0:160}}"; }
  prurl="$(grep -o 'https://github.com/[^ ]*/pull/[0-9][0-9]*' "$tmpd/create.out" | tail -n 1)"
  [ -n "$prurl" ] || skip "the branch was pushed, but gh printed no PR address"
  num="${prurl##*/}"; verb=created
fi

# 8. record the link: pr file, log, report
now="$(date +%s)"
{ printf 'url=%s\nnumber=%s\nbranch=%s\nstate=draft\nat=%s\n' "$prurl" "$num" "$br" "$now"; } > "$d/pr.tmp.$$" 2>/dev/null \
  && { [ -L "$d/pr" ] && rm -f "$d/pr"; mv -f "$d/pr.tmp.$$" "$d/pr" 2>/dev/null || rm -f "$d/pr.tmp.$$"; }
if [ -f "$log" ] && [ ! -L "$log" ] && ! grep -q -F -x "PR: $prurl (draft)" "$log" 2>/dev/null; then
  printf 'PR: %s (draft)\n' "$prurl" >> "$log"
fi
if ! grep -q -F "$prurl" "$rep" 2>/dev/null; then
  printf '\n## Pull request\n\n%s — draft, from `%s` into `%s`. Review it, mark it ready and merge it yourself.\n' "$prurl" "$br" "$from" >> "$rep"
fi
printf 'deliver: %s %s\n' "$verb" "$prurl"
if [ "$verb" = created ]; then printf 'tell user: draft pull request opened: %s (%s into %s); review it, mark it ready and merge it yourself\n' "$prurl" "$br" "$from"
else printf 'tell user: the open pull request %s now has this run'"'"'s commits and an updated description\n' "$prurl"; fi
exit 0
