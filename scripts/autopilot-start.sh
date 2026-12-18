#!/usr/bin/env bash
# claude-code-autopilot — deterministic start of an autopilot run (SKILL.md section 1, plugin install).
# https://github.com/Vobank/claude-code-autopilot
#
# Why: the start used to be ~17 KB of prose that rode in the context of every call and took the model 5-8 calls.
# This script does the same steps in one call, identically every time; the skill only acts on its output. The full
# manual procedure (standalone installs) is skills/autopilot/references/start-manual.md; its step numbers are used here.
#
# Usage:  bash autopilot-start.sh '<project root>' --nonce <12+ letters/digits, written literally> \
#              [--until <epoch>] [--unlocked] [--takeover]
#         The session id comes from $CLAUDE_CODE_SESSION_ID (or $CLAUDE_SESSION_ID); the nonce is the proof for the Stop
#         hook that this session wrote the flag when the id is missing (the example value k3v9q2xw7m4p never counts).
#         --until   deadline epoch (the "[autopilot]" context line may name it); must be in the future
#         --unlocked the user just answered "yes-yes-yes" to the weekly-limit question: creates .claude/autopilot/unlocked
#         --takeover the user confirmed that the other session owning the flag is closed
#         A weekly stop ("until 14% of the limit") is no argument: it is read from the prompt hook's record of the session.
# Steps:  0 guards: each PreToolUse guard stops a known-bad probe (autopilot-guard-probe.sh; plugin installs only)
#         1 foreign state (links, git-tracked files in .claude/autopilot)  2 another live session  3 limits
#         (autopilot-schedule.sh --show + the usage file)  4 git: repository, .gitignore, snapshot commit, exclude entry,
#         branch autopilot/<ts> + tag autopilot-start-<ts> + .claude/autopilot/run (isolation=branch), or
#         autopilot-worktree.sh (isolation=worktree)  5 plugin-install chores: status-line script and settings, block cap
#         (python3 for the JSON edits)  6 the flag, LAST: nothing is switched on unless everything before it worked.
# Output (stdout, short): exit 0: STARTED or CONTINUED, then `key: value` lines (mode, tag, branch, work in, log) and
#         `tell user: ...` lines; exit 2: REFUSED: <reason> + `tell user: ...` (nothing was started; the flag is never
#         touched by a refusal); exit 1: unexpected error on stderr. The flag is never printed.
# Never:  pushes, merges, removes a worktree, changes the user's git config or signing, writes through a link, touches
#         the user's own branch or commits (isolation=branch commits tracked changes on the NEW branch only).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; bom=$'\xef\xbb\xbf'
# A Windows path may come with backslashes (C:\...\scripts\autopilot-start.sh): turn them into slashes first, or the
# folder would be "." and the scripts beside this one, and the plugin root, would not be found. tr, not ${x//\\//}:
# bash 3.2 keeps backslashes in that replacement literally.
# Only on Windows (Git Bash, MSYS, Cygwin): on Linux and macOS a backslash is an ordinary character of a folder name.
self="${BASH_SOURCE[0]}"
case "${OSTYPE:-}" in msys*|cygwin*|win*) self="$(printf '%s' "$self" | tr '\\' '/')" ;; esac
here="${self%/*}"; [ "$here" = "$self" ] && here="."
out_tells=(); lognotes=()
tell() { out_tells+=("tell user: $1"); }
refuse() {   # refuse <reason> <what the user must do>
  printf 'REFUSED: %s\n' "$1"; printf 'tell user: %s\n' "$2"; exit 2
}
die() { printf 'autopilot-start: %s\n' "$1" >&2; exit 1; }
digits() { R="${1//[!0-9]/}"; R="${R:0:12}"; if [ -n "$R" ]; then R="${R#"${R%%[!0]*}"}"; R="${R:-0}"; fi; }
hm() { date -d "@$1" '+%d.%m %H:%M' 2>/dev/null || date -r "$1" '+%d.%m %H:%M' 2>/dev/null || printf '%s' "$1"; }

# ---- arguments ----
root=""; nonce=""; until_=""; unlocked=0; takeover=0
while [ $# -gt 0 ]; do
  case "$1" in
    --nonce) nonce="${2:-}"; shift ;;
    --until) until_="${2:-}"; shift ;;
    --unlocked) unlocked=1 ;;
    --takeover) takeover=1 ;;
    --*) die "unknown option $1" ;;
    *) [ -z "$root" ] && root="$1" || die "unexpected argument $1" ;;
  esac
  shift
done
[ -n "$root" ] || root="${CLAUDE_PROJECT_DIR:-$PWD}"
[ -d "$root" ] || die "project folder '$root' does not exist"
root="$(CDPATH= cd -- "$root" && pwd)" || die "cannot enter '$root'"
root="${root%/}"; [ -n "$root" ] || root="/"
# Git Bash: git is a native program and sees paths with [ ] ' ; * ? unconverted; hand it Windows-style (C:/...) paths, once
winpath() { case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*) [ "$1" != / ] && command -v cygpath >/dev/null 2>&1 && R="$(cygpath -m "$1" 2>/dev/null)" && [ -n "$R" ] && return 0 ;; esac; R="$1"; }
winpath "$root"; root="$R"
# The folder Claude Code was opened in (CLAUDE_PROJECT_DIR): the Stop hook watches that one, so a run for another
# folder is never held. Compared like root; a note for the user comes at the end (see tell below).
sesscwd="${CLAUDE_PROJECT_DIR:-}"
if [ -n "$sesscwd" ] && [ -d "$sesscwd" ] && sesscwd="$(CDPATH= cd -- "$sesscwd" && pwd)"; then
  sesscwd="${sesscwd%/}"; [ -n "$sesscwd" ] || sesscwd="/"; winpath "$sesscwd"; sesscwd="$R"
  [ "$sesscwd" = "$root" ] || tell "Claude Code was opened in $sesscwd, not in the project folder: the Stop hook watches $sesscwd, so open Claude Code in $root for autopilot to hold the session"
fi
now="$(date +%s)"
case "$nonce" in
  *[!A-Za-z0-9]*|'') refuse "--nonce must be 12 or more letters and digits" "autopilot did not start; say \"enable autopilot\" again" ;;
esac
{ [ "${#nonce}" -ge 12 ] && [ "$nonce" != k3v9q2xw7m4p ]; } || refuse "--nonce must be 12 or more letters and digits and not the example value" "autopilot did not start; say \"enable autopilot\" again"
if [ -n "$until_" ]; then
  case "$until_" in *[!0-9]*) refuse "--until must be an epoch in seconds" "autopilot did not start; give the deadline again" ;; esac
  [ "${#until_}" -le 18 ] || refuse "--until is not a valid epoch (more than 18 digits)" "the deadline is invalid; autopilot did not start; give the deadline again"
  [ "$until_" -gt "$now" ] || refuse "--until is in the past" "the deadline has already passed; autopilot did not start"
fi
sid="${CLAUDE_CODE_SESSION_ID:-${CLAUDE_SESSION_ID:-}}"
case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac

cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; cfg="${cfg%/}"; winpath "$cfg"; cfg="$R"
# --takeover of a live session's run needs a message of the user's own after the take-over question (#47): the refusal
# leaves takeover.<session>.ask (at=) in <config>/autopilot-unlockreq/, the prompt hook answers any later message of the
# user's with takeover.<session>.ok. No session id: nothing to check (as before).
takeask() {
  [ -n "$sid" ] || return 0
  local ud="$cfg/autopilot-unlockreq"; [ -L "$ud" ] && return 0
  mkdir -p "$ud" 2>/dev/null || return 0
  rm -f "$ud/takeover.$sid.ok" 2>/dev/null; printf 'at=%s\n' "$now" > "$ud/takeover.$sid.ask" 2>/dev/null
  return 0
}
takeok() {
  [ -n "$sid" ] || return 0
  local ud="$cfg/autopilot-unlockreq" a="" o=""
  { [ ! -L "$ud" ] && [ -f "$ud/takeover.$sid.ask" ] && [ ! -L "$ud/takeover.$sid.ask" ] && [ -f "$ud/takeover.$sid.ok" ] && [ ! -L "$ud/takeover.$sid.ok" ]; } || return 1
  a="$(sed -n 's/^at=//p' "$ud/takeover.$sid.ask" 2>/dev/null | head -n 1)"; digits "$a"; a="$R"
  o="$(sed -n 's/^at=//p' "$ud/takeover.$sid.ok" 2>/dev/null | head -n 1)"; digits "$o"; o="$R"
  [ -n "$a" ] && [ -n "$o" ] && [ "$o" -ge "$a" ] && [ "$o" -le $((now + 60)) ] && [ $((now - a)) -le 3600 ]
}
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
d="$root/.claude/autopilot"; flag="$d/on"; logpath "$root"; log="$R"; runf="$d/run"
ad="$root/.autopilot"   # the files the model writes: log.md, archive.md, stop (#93: Claude Code protects .claude/)

# ---- settings: <config>/autopilot.conf, first occurrence of a key wins (same parsing as the Stop hook) ----
stale=30; isolation=branch; free_days="7"; lanes=3; signset=auto; paceset=on; loopn=off; seen=" "
conf="$cfg/autopilot.conf"; lim5=70; limw=70
if [ -f "$conf" ] || [ -f "$cfg/vobank.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; raw="${ln#*=}"
    n="${raw%%[.,]*}"; n="${n//[!0-9]/}"
    v="${raw//,/ }"; v="${v//[[:space:]]/ }"
    case "$seen" in *" $k "*) continue ;; esac
    case "$k" in
      stale_minutes)    [ -n "$n" ] && stale="$n" ;;
      isolation)        case "${raw//[[:space:]]/}" in [Ww][Oo][Rr][Kk][Tt][Rr][Ee][Ee]) isolation=worktree ;; esac ;;
      weekly_free_days) case "$v" in *[!0-9\ ]*) continue ;; *) free_days="$v" ;; esac ;;
      five_hour_limit)  [ -n "$n" ] && lim5="$n" ;;
      weekly_limit)     [ -n "$n" ] && limw="$n" ;;
      lanes)            lv="${raw//[[:space:]]/}"   # 1-6; anything else keeps 3 (as the doctor says)
                        if [[ $lv =~ ^[0-9]{1,3}$ ]] && [ "$((10#$lv))" -ge 1 ] && [ "$((10#$lv))" -le 6 ]; then lanes="$((10#$lv))"; fi ;;
      sign)             sv="$(printf '%s' "${raw//[[:space:]]/}" | tr 'A-Z' 'a-z')"   # auto|always|never; else auto
                        case "$sv" in auto|always|never) signset="$sv" ;; esac ;;
      pace)             case "${raw//[[:space:]]/}" in [Oo][Ff][Ff]|0) paceset=off ;; esac ;;   # else on (as the Stop hook)
      loop_nudge)       case "${raw//[[:space:]]/}" in [Oo][Nn]|1|[Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]) loopn=on ;; esac ;;   # the loop detector's notes (autopilot-loop.sh)
      *) continue ;;
    esac
    seen="$seen$k "
  done < <(confcat "$cfg")
fi
digits "$stale"; stale="${R:-30}"

# The run's records live in the config folder (<config>/autopilot-runs, -projects, -untrusted): a start that cannot
# write them would run without them and refuse the next start in this project, so it refuses now, before any change.
if ! { mkdir -p "$cfg" 2>/dev/null && [ -d "$cfg" ] && [ -w "$cfg" ]; }; then   # a linked config folder (dotfiles) is fine
  refuse "the config folder '$cfg' cannot be written" "Autopilot keeps its run records in $cfg, and that folder cannot be written (not a folder, or no permission; CLAUDE_CONFIG_DIR sets it). Fix it, then say \"enable autopilot\" again."
fi

# ---- 0. guards (issue #42): every PreToolUse guard of the plugin must stop a known-bad probe ----
# A plugin install only (hooks/hooks.json above this folder; a standalone install has no guards). A guard that cannot
# run, crashes, prints no valid decision or lets its probe through would leave the run unguarded: Claude Code lets a
# call through when its hook fails. So the start refuses, before it changes anything. The probe works in a temporary
# folder (a fake flag there) and executes nothing; about 0.3 s on Windows.
if [ -f "$here/../hooks/hooks.json" ]; then
  if [ -f "$here/autopilot-guard-probe.sh" ]; then
    gp="$("${BASH:-bash}" "$here/autopilot-guard-probe.sh" "$here/.." 2>&1)"; gprc=$?
  else gp="guard probe FAIL: guard probe: $here/autopilot-guard-probe.sh is missing -- fix: update or reinstall the plugin (claude plugin update autopilot@vobank) and restart Claude Code"; gprc=1; fi
  if [ "$gprc" != 0 ]; then
    gl=""; while IFS= read -r ln; do case "$ln" in "guard probe FAIL: "*) gl="${ln#guard probe FAIL: }"; break ;; esac; done <<< "$gp"
    [ -n "$gl" ] || gl="guard probe: it failed without a reason (exit $gprc) -- fix: run /autopilot:doctor"
    gwhy="${gl%% -- fix: *}"; gfix="${gl#* -- fix: }"
    refuse "a guard failed its probe: $gwhy" "Autopilot did not start: a safety guard does not work ($gwhy), and a run without it would go unguarded. Fix: $gfix. Then say \"enable autopilot\" again (/autopilot:doctor checks every guard)."
  fi
fi

# ---- 1. foreign state: never read it, never continue from it ----
linkfix() {   # linkfix <linked path>: what the user can do about a link, in plain words (FIX); never follows it
  local t w rm; t="$(readlink "$1" 2>/dev/null || :)"; t="${t%/}"
  w="$1"; command -v cygpath >/dev/null 2>&1 && w="$(cygpath -w "$1" 2>/dev/null || printf '%s' "$1")"
  if [ "$w" != "$1" ]; then rm="in cmd: rmdir \"$w\""; else rm="rm '$1'"; fi   # removes only the link (a junction too), never its target
  case "$t" in
    */.claude/autopilot)
      local pj="${t%/.claude/autopilot}"; [ "$w" != "$1" ] && pj="$(cygpath -w "$pj" 2>/dev/null || printf '%s' "$pj")"
      FIX="It points to the autopilot state of the project '$pj': the shared-folder layout of the old v1 install. Autopilot never works through a link, because a repository could plant one. Open Claude Code in '$pj' and say \"enable autopilot\" there, or remove only the link ($rm; the files it points to stay) and say it again here. Moving from v1: docs/migrate-to-plugin.md in the autopilot repository." ;;
    *)
      FIX="Autopilot never works through a link, because a repository could plant one. If the link is yours, remove only the link ($rm; the files it points to stay) and say \"enable autopilot\" again." ;;
  esac
}
foreign=""; FIX=""
if [ -L "$root/.claude" ]; then foreign="'$root/.claude' is a symbolic link"; linkfix "$root/.claude"
elif [ -L "$d" ]; then foreign="'$d' is a symbolic link or junction"; linkfix "$d"
elif [ -d "$d" ]; then
  l="$(find "$d" -maxdepth 2 -type l 2>/dev/null | head -n 1)"
  [ -n "$l" ] && { foreign="'$l' is a symbolic link"; linkfix "$l"; }
fi
git --version >/dev/null 2>&1 && havegit=1 || havegit=0
git_() { git -c core.fsmonitor=false --literal-pathspecs -C "$root" "$@"; }
# gcommit <git commit args...>: a snapshot commit with a time limit. Commit signing that waits for a hardware key's touch
# or a passphrase prompt nobody sees would otherwise hang the start for good, with the branch already switched. On
# timeout git is stopped (its whole process tree on Windows), an index.lock it left behind is removed (only if it was not
# there before), and the caller's usual failure path puts the branch and index back.
gcommit() {
  local lim=45 out pid t0="$SECONDS" rc lockf hadlock=0
  case "${AUTOPILOT_TEST:-}:${AUTOPILOT_SIGN_TIMEOUT:-}" in 1:[1-9]|1:[1-9][0-9]) lim="$AUTOPILOT_SIGN_TIMEOUT" ;; esac
  lockf="$(git_ rev-parse --git-path index.lock 2>/dev/null)"; case "$lockf" in /*|[A-Za-z]:*) ;; ?*) lockf="$root/$lockf" ;; esac
  [ -n "$lockf" ] && [ -e "$lockf" ] && hadlock=1
  out="$(mktemp 2>/dev/null || printf '%s' "$d/.start-commit.$$")"
  # exec: the background pid IS git (not a subshell around it); set -m: git and the signer it starts get their own
  # process group, so a timeout stops both, and git can never finish the commit after the branch was put back
  set -m
  ( exec git -c core.fsmonitor=false --literal-pathspecs -C "$root" "${hk[@]}" ${sgn[@]+"${sgn[@]}"} commit -q --no-verify "$@" > "$out" 2>&1 < /dev/null ) & pid=$!
  set +m
  while kill -0 "$pid" 2>/dev/null; do
    if [ $((SECONDS - t0)) -ge "$lim" ]; then
      if [ -r "/proc/$pid/winpid" ] && command -v taskkill >/dev/null 2>&1; then taskkill //F //T //PID "$(cat "/proc/$pid/winpid")" >/dev/null 2>&1; fi
      { kill -TERM -- "-$pid" || kill -TERM "$pid"; } 2>/dev/null
      sleep 1; { kill -KILL -- "-$pid" || kill -KILL "$pid"; } 2>/dev/null
      wait "$pid" 2>/dev/null
      [ "$hadlock" = 0 ] && [ -n "$lockf" ] && rm -f "$lockf"
      rm -f "$out"
      printf 'commit signing did not finish within %s s (a hardware key waiting for a touch, or a passphrase prompt?)' "$lim"
      return 124
    fi
    sleep 0.2 2>/dev/null || sleep 1
  done
  wait "$pid" 2>/dev/null; rc=$?; cat "$out" 2>/dev/null; rm -f "$out"; return "$rc"
}
gtop() { git -c core.fsmonitor=false --literal-pathspecs -C "$top" "$@"; }   # for paths that git prints relative to the repository top
if [ -z "$foreign" ] && [ "$havegit" = 1 ]; then
  t="$(git_ ls-files -- .claude/autopilot .claude/autopilot-log.md .claude/autopilot.on .autopilot 2>/dev/null | head -n 1)"
  [ -n "$t" ] && foreign="git tracks '$t'"
fi
if [ -z "$foreign" ]; then
  for lf in autopilot-log.md autopilot.on settings.json settings.local.json; do
    [ -L "$root/.claude/$lf" ] && { foreign="'$root/.claude/$lf' is a symbolic link"; break; }
  done
  for lf in "$ad" "$ad/log.md" "$ad/archive.md" "$ad/stop"; do
    [ -L "$lf" ] && { foreign="'$lf' is a symbolic link"; break; }
  done
fi
if [ -z "$foreign" ] && [ -d "$root/.claude" ]; then
  l="$(find "$root/.claude" -maxdepth 1 -type l -name 'settings*.autopilot-tmp' 2>/dev/null | head -n 1)"
  [ -n "$l" ] && foreign="'$l' is a symbolic link"
fi
if [ -z "$foreign" ] && [ -f "$root/.claude/settings.local.json" ] && [ -n "$(find "$root/.claude/settings.local.json" -maxdepth 0 -links +1 2>/dev/null)" ]; then
  foreign="'$root/.claude/settings.local.json' is a hard link (a second name for the same file; it would be written through)"
fi
[ -n "$FIX" ] || FIX="Such state comes with the repository and may hold planted instructions. If it is yours by mistake, remove it (a file git tracks: git rm -r --cached .claude/autopilot) and say \"enable autopilot\" again."
[ -z "$foreign" ] || refuse "foreign state: $foreign (not read, not continued)" "$foreign. $FIX Autopilot did not start."

# ---- lock: two simultaneous starts must not race. The owner file (pid + epoch) decides: stale only when that pid is dead
# or the lock is older than 600 s (an owner-less lock dir, i.e. a crash between mkdir and the owner file, after 60 s) ----
dpre=0; [ -d "$d" ] && dpre=1; cpre=0; [ -d "$root/.claude" ] && cpre=1
lock="$d/.startlock"; haslock=0
cleanup() {   # remove only our own lock, then the folders this call created if nothing is in them
  if [ "$haslock" = 1 ]; then local op=""; read -r op _ < "$lock/owner" 2>/dev/null || :; [ "$op" = "$$" ] && rm -rf "$lock"; fi
  rm -f "$d/.start-index.$$"; [ -n "${nohooks:-}" ] && rm -rf "$nohooks"
  # a repository this run created is taken back on every exit that comes before its snapshot commit succeeded
  if [ "${inited:-0}" = 1 ] && [ "${snapok:-0}" != 1 ]; then
    rm -rf "$root/.git"; [ "${gicreated:-0}" = 1 ] && rm -f "$root/.gitignore"
  fi
  [ "$dpre" = 0 ] && rmdir "$d" 2>/dev/null; [ "$cpre" = 0 ] && rmdir "$root/.claude" 2>/dev/null
  return 0
}
isroot() {   # a filesystem root; the drive-letter forms (/c, C:) only on Windows shells, /w is an ordinary folder elsewhere
  case "$1" in /) return 0 ;; esac
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*) case "$1" in /[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/|/mnt/[A-Za-z]|/mnt/[A-Za-z]/|/cygdrive/[A-Za-z]|/cygdrive/[A-Za-z]/) return 0 ;; esac ;;
    Linux*) case "$1" in /mnt/[A-Za-z]|/mnt/[A-Za-z]/) grep -qi microsoft /proc/version 2>/dev/null && return 0 ;; esac ;;   # WSL drives
  esac
  return 1
}
# The project itself is the home directory, a filesystem root or a parent of the home directory: git is never set up
# there, so there would be no rollback point, and an autonomous run could change any file below. Almost always an
# accident (Claude Code opened in ~): refused before anything is written or asked (limits), with the way out. (A project
# folder below a dotfiles repository at ~ and a machine without git still start without a rollback point, with a note.)
homeroot=""
if isroot "$root" || { [ -n "${HOME:-}" ] && [ "$root" -ef "$HOME" ]; }; then homeroot="the project is the home directory or a filesystem root"
elif [ -n "${HOME:-}" ]; then
  for hd in "$HOME" "$(CDPATH= cd -- "$HOME" 2>/dev/null && pwd -P)"; do
    [ -n "$hd" ] || continue
    while :; do
      if [ "$hd" -ef "$root" ]; then homeroot="the project is a parent of the home directory"; break 2; fi
      hn="$(dirname -- "$hd")"; { [ "$hn" = "$hd" ] || [ "$hn" = . ]; } && break; hd="$hn"
    done
  done
fi
[ -z "$homeroot" ] || refuse "$homeroot: no rollback point" "Autopilot does not run in your home directory, a filesystem root or a folder above your home directory: git is never set up there, so there would be no way back, and an autonomous run could change any file in it. Open Claude Code in your project's own folder (or create one, e.g. mkdir my-project, and open it there) and say \"enable autopilot\" again; autopilot did not start and changed nothing."
trap cleanup EXIT
mkdir -p "$d" 2>/dev/null || die "cannot create '$d'"
busy() { refuse "another start is running in this project right now" "Another autopilot start is running here at this moment; wait a few seconds and say \"enable autopilot\" again."; }
if ! mkdir "$lock" 2>/dev/null; then
  lp=""; le=""; [ -f "$lock/owner" ] && read -r lp le < "$lock/owner" 2>/dev/null || :
  digits "$lp"; lp="$R"; digits "$le"; le="$R"; lstale=0
  if [ -n "$lp" ] && [ -n "$le" ]; then
    { ! kill -0 "$lp" 2>/dev/null || [ $((now - le)) -gt 600 ]; } && lstale=1
  else
    [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] && lstale=1
  fi
  [ "$lstale" = 1 ] || busy
  # one winner: the atomic rename moves the stale lock away; a lost rename means someone else took it. If what we moved is
  # not what we judged stale (a live lock created in between), it is put back and we are busy
  mv "$lock" "$lock.stale.$$" 2>/dev/null || busy
  sp=""; se=""; [ -f "$lock.stale.$$/owner" ] && read -r sp se < "$lock.stale.$$/owner" 2>/dev/null || :
  digits "$sp"; sp="$R"; digits "$se"; se="$R"
  if [ "$sp" != "$lp" ] || [ "$se" != "$le" ]; then   # put back only into an empty place (never nest into a re-created live lock)
    if [ ! -e "$lock" ]; then mv "$lock.stale.$$" "$lock" 2>/dev/null || rm -rf "$lock.stale.$$"; else rm -rf "$lock.stale.$$"; fi
    busy
  fi
  rm -rf "$lock.stale.$$" 2>/dev/null; mkdir "$lock" 2>/dev/null || busy
fi
haslock=1; printf '%s %s\n' "$$" "$now" > "$lock/owner" 2>/dev/null

# The project record (<config>/autopilot-projects; section 2b): is this state folder one this computer's autopilot
# started?
projrecs="$cfg/autopilot-projects"; projkey="$(printf '%s' "$d" | cksum 2>/dev/null)"; projkey="${projkey%% *}"
projrec="$projrecs/${projkey:-none}"
known_project() {
  local rec rd
  for rec in "$projrecs"/*; do
    { [ -f "$rec" ] && [ ! -L "$rec" ]; } || continue
    rd=""; IFS= read -r -n 4096 rd < "$rec" 2>/dev/null; rd="${rd#project=}"; rd="${rd%$'\r'}"
    [ -n "$rd" ] && [ "$rd" -ef "$d" ] && return 0
  done
  return 1
}
# ---- 2. another session ----
logexisted=0; { [ -f "$log" ] || [ -f "$root/.claude/autopilot-log.md" ]; } && logexisted=1
if [ -f "$flag" ]; then
  osid=""; ountil=""; omode=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in
      session=*) [ -z "$osid" ] && osid="${ln#session=}" ;;
      until=*)   [ -z "$ountil" ] && ountil="${ln#until=}" ;;
      mode=*)    [ -z "$omode" ] && omode="${ln#mode=}" ;;
    esac
  done < "$flag"
  case "$osid" in *[!A-Za-z0-9_-]*) osid="" ;; esac
  other=0
  if [ -n "$osid" ]; then [ "$osid" = "$sid" ] || other=1
  elif known_project; then   # an unowned flag counts as a run only where this computer's autopilot started one
    [ -f "$log" ] && [ -n "$(find "$log" -maxdepth 0 -mmin "-$stale" 2>/dev/null)" ] && [ "$stale" -gt 0 ] && other=1
    [ "$stale" = 0 ] && other=1
  fi
  if [ "$other" = 1 ]; then
    alive=0
    if [ "$stale" = 0 ]; then alive=1
    else
      if [ -n "$osid" ]; then
        [ -n "$(find "$cfg/projects" -name "$osid.jsonl" -mmin "-$stale" 2>/dev/null | head -n 1)" ] && alive=1
      else
        [ -n "$(find "$log" -maxdepth 0 -mmin "-$stale" 2>/dev/null)" ] && alive=1
      fi
      # a run paused by the 5-hour limit resumes by itself after the reset (reset ahead by at most 5 hours)
      if [ -f "$d/.paused" ] && [ ! -L "$d/.paused" ]; then
        pa=""; pb=""; read -r pa pb < "$d/.paused" || :; digits "$pa"; pa="${R:-0}"
        [ "$pa" -gt "$now" ] && [ "$pa" -le $((now + 18000)) ] && alive=1
      fi
      # a run paused for pacing (ADR 0006: .pace = "<resume> <cause> ...") resumes by itself (resume ahead by at most 5 hours)
      if [ -f "$d/.pace" ] && [ ! -L "$d/.pace" ]; then
        pa=""; read -r pa _ < "$d/.pace" || :; digits "$pa"; pa="${R:-0}"
        [ "$pa" -gt "$now" ] && [ "$pa" -le $((now + 18000)) ] && alive=1
      fi
      # a task waiting for its user (under 12 hours)
      if [ "$omode" = task ]; then
        tst=""; tm="$d/task.md"
        if [ -f "$tm" ] && [ -f "$here/autopilot-task-lib.sh" ]; then   # the same reader as the hooks and doctor: BOM, case, comments
          # shellcheck source=autopilot-task-lib.sh
          . "$here/autopilot-task-lib.sh"; tk_read "$tm"; tst="$t_status"
        fi
        wait_ok=0; { [ "$tst" = waiting ] || [ "$tst" = blocked ] || [ -e "$d/task-pending" ]; } && wait_ok=1
        if [ "$wait_ok" = 1 ]; then
          wat=0; ended=""
          if [ -f "$d/task-state" ]; then
            while IFS= read -r ln || [ -n "$ln" ]; do
              ln="${ln%"$cr"}"; case "$ln" in wait_at=*) digits "${ln#wait_at=}"; wat="${R:-0}" ;; ended=*) ended="${ln#ended=}" ;; esac
            done < "$d/task-state"
          fi
          [ -z "$ended" ] || wait_ok=0
          if [ "$wait_ok" = 1 ]; then
            if [ "$wat" -gt 0 ]; then { [ "$wat" -le "$now" ] && [ $((now - wat)) -lt 43200 ]; } || wait_ok=0
            else [ -n "$(find "$tm" -maxdepth 0 -mmin -720 2>/dev/null)" ] || wait_ok=0; fi
          fi
        fi
        [ "$wait_ok" = 1 ] && alive=1
      fi
    fi
    if [ "$stale" = 0 ]; then
      refuse "another session owns the run here and stale_minutes=0 never takes a run over" "Another session is running autopilot in this project (stale_minutes=0 in autopilot.conf: never taken over). Stop it there, or delete .claude/autopilot/on if that session is gone, then say \"enable autopilot\" again."
    fi
    resume=""; [ -n "$osid" ] && resume=" To continue it in its own session instead: claude --resume $osid (run in $root)."
    if [ "$alive" = 1 ] && [ "$takeover" = 0 ]; then
      takeask
      refuse "another session is running autopilot in this project" "Another session is running autopilot here (its files are not touched). If that session is closed (crashed, terminal closed), tell me and I will take the run over; otherwise stop it there first.$resume"
    fi
    if [ "$alive" = 1 ] && [ "$takeover" = 1 ] && ! takeok; then
      takeask
      refuse "--takeover without the user's reply to the take-over question" "Another session is running autopilot here. If that session is closed (crashed, terminal closed), tell me so in a message of your own and I will take the run over; I may not decide that myself.$resume"
    fi
    [ "$alive" = 1 ] && rm -f "$cfg/autopilot-unlockreq/takeover.$sid.ask" "$cfg/autopilot-unlockreq/takeover.$sid.ok" 2>/dev/null
    # Taken over: say so, never silently (the other session wrote nothing for over stale_minutes: crashed, closed, rebooted)
    if [ "$alive" = 0 ] && [ -n "$osid" ]; then
      tell "the run of session $osid had been silent for over $stale min (crashed, closed or the computer restarted); this session takes it over."
    fi
    [ "$omode" = task ] && tell "the old task of the other session is left behind (its files stay); a project run starts"
  elif [ "$omode" = task ]; then
    tell "the old task flag is left behind (its files stay); a project run starts"
  fi
fi

# ---- 2b. state this computer's autopilot did not write is never continued ----
# Every start leaves a record in <config>/autopilot-projects/ (project=<state folder>). State in a project without one
# came with the folder (a cloned or downloaded repository, an archive, a shared drive) and may carry planted plan items
# or check: commands. Here, after the other-session check (a live run of another session is refused above, never
# moved) and before anything reads it: everything in the state folder now (by name, whatever its timestamps) is moved
# out of the project, unread, to <config>/autopilot-untrusted/<time>-<key>/; the project is recorded as known and this
# start is refused with the user's choice. Their own log (after an upgrade from a version that kept no record, or from
# another computer) goes back by their own command; the next start continues what is then in the folder.
if ! known_project; then
  # A task (autopilot-task-start.sh) records no project: it never reads the log, so it must not vouch for one. Its own
  # files stay: the task files and the hooks' bookkeeping (nothing of them is continued: a task start replaces them, and
  # this start removes the bookkeeping below), and its flag when the run record of its nonce names this folder.
  ownflag=""
  if [ -f "$flag" ] && [ ! -L "$flag" ]; then
    fn=""; while IFS= read -r ln || [ -n "$ln" ]; do ln="${ln%"$cr"}"; case "$ln" in nonce=*) fn="${ln#nonce=}"; break ;; esac; done < "$flag"
    case "$fn" in ''|*[!A-Za-z0-9]*) fn="" ;; esac
    rr="$cfg/autopilot-runs/$fn"; rd=""
    if [ -n "$fn" ] && [ -f "$rr" ] && [ ! -L "$rr" ]; then
      IFS= read -r -n 4096 rd < "$rr" 2>/dev/null; rd="${rd#project=}"; rd="${rd%"$cr"}"
      [ -n "$rd" ] && [ "$rd" -ef "$d" ] && ownflag=1
    fi
  fi
  pre=()
  for f in "$d"/* "$d"/.[!.]* "$d"/..?*; do
    { [ -e "$f" ] || [ -L "$f" ]; } || continue
    [ -L "$f" ] || case "${f##*/}" in
      .startlock|task.md|task-*|.task-*|.stamp|.idle|.progress|.paused|.pace|..pace.*|api-error|.api-error.*|.anchored|.anchored.*|.churn|.bgwait|.flight|.loop|stop|paused-user|flight.jsonl|flight.*.jsonl|.offnote*|.claim.lock|.on.*|.denials|.denials-trip|.denials-told) continue ;;
      on) [ -n "$ownflag" ] && continue ;;
    esac
    [ "${f##*/}" = .startlock ] && continue
    pre+=("$f")
  done
  [ -f "$root/.claude/autopilot-log.md" ] && pre+=("$root/.claude/autopilot-log.md")
  apre=()   # #93: the log, archive and stop file in .autopilot/ came with the folder just the same
  for f in "$ad/log.md" "$ad/archive.md" "$ad/stop"; do { [ -e "$f" ] || [ -L "$f" ]; } && apre+=("$f"); done
  if [ "${#pre[@]}" -gt 0 ] || [ "${#apre[@]}" -gt 0 ]; then
    q="$cfg/autopilot-untrusted/$now-${projkey:-none}"
    { [ ! -L "$cfg/autopilot-untrusted" ] && mkdir -p "$q" 2>/dev/null; } \
      || refuse "cannot create '$q'" "Autopilot found files in .claude/autopilot that it did not write on this computer and must move them out of the project before starting, but cannot create $q (permissions?). Fix that folder, then say \"enable autopilot\" again."
    for f in ${pre[@]+"${pre[@]}"}; do mv -f "$f" "$q/" 2>/dev/null; done
    if [ "${#apre[@]}" -gt 0 ]; then mkdir -p "$q/.autopilot" 2>/dev/null; for f in "${apre[@]}"; do mv -f "$f" "$q/.autopilot/" 2>/dev/null; done; fi
    for f in ${pre[@]+"${pre[@]}"} ${apre[@]+"${apre[@]}"}; do
      { [ -e "$f" ] || [ -L "$f" ]; } && refuse "state that this computer's autopilot did not write could not be moved aside ($f)" "Autopilot found files in .claude/autopilot that it did not write here and could not move them out of the project ($f; locked by another program?; the others are in $q). Close what uses them, or delete .claude/autopilot yourself, then say \"enable autopilot\" again."
    done
    { [ ! -L "$projrecs" ] && mkdir -p "$projrecs" 2>/dev/null && rm -f "$projrec" && printf 'project=%s\n' "$d" > "$projrec" && chmod 600 "$projrec" 2>/dev/null; } \
      || refuse "the project could not be recorded in '$projrecs'" "Autopilot moved files it did not write here out of the project, unread, to $q, but could not record the project in $projrecs (permissions?). Fix that folder, then say \"enable autopilot\" again."
    # the restore command: every path single-quoted (a folder named x$(cmd) must not run anything when the user pastes it)
    sq() { local s="$1" bq="'" rq="'\\''"; R="'${s//$bq/$rq}'"; }   # (pattern and replacement in variables: bash 3.2 and 5 alike)
    back=""
    # everything back (the run file, worktree link, receipts and lessons too), the legacy log to its own place first
    if [ -f "$q/autopilot-log.md" ]; then sq "$q/autopilot-log.md"; a1="$R"; sq "$root/.claude/autopilot-log.md"; back="mv $a1 $R"; fi
    if [ -d "$q/.autopilot" ]; then   # first, so the next mv does not carry the folder into .claude/autopilot
      sq "$q/.autopilot"; a1="$R"; sq "$ad"; back="${back:+$back && }mkdir -p $R && mv $a1/* $R/ && rmdir $a1"
    fi
    if [ "${#pre[@]}" -gt 0 ]; then sq "$q"; a1="$R"; sq "$d"; back="${back:+$back && }mv $a1/* $a1/.[!.]* $R/ 2>/dev/null; ls -A $R"
    else sq "$ad"; back="$back; ls -A $R"; fi
    [ -n "$back" ] && back="! $back"
    refuse "autopilot state that this computer's autopilot did not write was found and moved out of the project, unread, to $q" "Autopilot set the old files in .claude/autopilot aside: this computer has no record of a run here (usually a log from autopilot 2.2 or older; also one from another computer or one that came with the project, which autopilot never reads). They are unread in $q. Yours? Put them back with: $back - then say \"enable autopilot\" again and the run continues them. Or just say \"enable autopilot\" to start fresh; the files stay in that folder."
  fi
fi

# ---- 3. limits ----
usage="$cfg/autopilot-usage"; fp=""; fr=0; wp=""; wr=0
if [ -f "$usage" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in
      five_pct=*) fp="${ln#*=}" ;; five_reset=*) fr="${ln#*=}" ;;
      week_pct=*) wp="${ln#*=}" ;; week_reset=*) wr="${ln#*=}" ;;
    esac
  done < "$usage"
  digits "${fp%%.*}"; fp="$R"; digits "${fr%%.*}"; fr="${R:-0}"; digits "${wp%%.*}"; wp="$R"; digits "${wr%%.*}"; wr="${R:-0}"
else
  nodata=1   # told after section 5 (without Python the status line is not registered, and that section says so instead)
fi
wexplicit=0
if [ -f "$here/autopilot-schedule.sh" ]; then
  if show="$(bash "$here/autopilot-schedule.sh" --show "$conf" 2>/dev/null)"; then
    while IFS= read -r ln; do
      ln="${ln%"$cr"}"
      case "$ln" in
        five_limit=*) digits "${ln#*=}"; [ -n "$R" ] && lim5="$R" ;;
        week_limit=*) digits "${ln#*=}"; [ -n "$R" ] && limw="$R" ;;
        week_explicit=1) wexplicit=1 ;;
        pace=off) paceset=rule ;;   # a nopace, burn or only rule matches now
      esac
    done <<EOF
$show
EOF
  else
    case "$show" in
      invalid:*) refuse "a schedule= line in autopilot.conf does not parse (${show#invalid: })" "A schedule= line in autopilot.conf does not parse: ${show#invalid: }. Fix it (/autopilot:doctor shows it too); autopilot did not start." ;;
    esac
  fi
fi
if [ "$lim5" -gt 0 ] && [ -n "$fp" ] && [ "$now" -lt "$fr" ] && [ "$fp" -ge "$lim5" ]; then
  refuse "5-hour limit at the threshold (${fp}% of ${lim5}%), resets $(hm "$fr")" "The 5-hour limit is ${fp}% used (threshold ${lim5}%) and resets $(hm "$fr"); autopilot does not start now. I do the task in normal mode instead."
fi
# --unlocked needs the user's own "yes-yes-yes" (#47): the prompt hook's record of this session in
# <config>/autopilot-unlockreq/<session id>, at most 30 minutes old (the model's word alone unlocked the week before).
ulr=""
if [ "$unlocked" = 1 ]; then
  ud="$cfg/autopilot-unlockreq"; uat=""
  if [ -n "$sid" ] && [ ! -L "$ud" ] && [ -f "$ud/$sid" ] && [ ! -L "$ud/$sid" ]; then
    uat="$(sed -n 's/^at=//p' "$ud/$sid" 2>/dev/null | head -n 1)"; digits "$uat"; uat="$R"
  fi
  if [ -n "$uat" ] && [ "$uat" -le $((now + 60)) ] && [ $((now - uat)) -le 1800 ]; then ulr="$ud/$sid"
  else
    refuse "--unlocked without the user's own yes-yes-yes" "Unlocking the weekly limit needs your own reply \"yes-yes-yes\" (or «да-да-да») as a whole message in this session, at most 30 minutes before the start. Reply with it and I start again; anything else keeps the weekly limit."
  fi
fi
if [ "$limw" -gt 0 ] && [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$wp" -ge "$limw" ] && [ "$unlocked" = 0 ] \
   && { [ "$wexplicit" = 1 ] || [ $((wr - now)) -gt 86400 ]; }; then
  fd=" $free_days "; [ "$wexplicit" = 1 ] && fd=" "
  case "$fd" in *" $(date +%u) "*) ;; *)
    refuse "weekly limit at the threshold (${wp}% of ${limw}%), needs the unlock" "The weekly limit is ${wp}% used and resets $(hm "$wr"). Autopilot may eat the rest of the week. To start anyway, reply \"yes-yes-yes\" (then I run the start again with --unlocked); any other reply: I do the task in normal mode."
  esac
fi
# Pacing (docs/adr/0006-pace-usage-over-windows.md): said once at the start, with the word that lifts it, so a later
# "ahead of pace" economy or pacing pause surprises nobody. Only with limit data (without it pacing does not run).
if [ "$paceset" = on ] && [ -f "$usage" ]; then
  tell "pacing is on: autopilot spreads its usage over the 5-hour window and the week (it economises when ahead of pace and pauses when far ahead); say 'use it all' (or «выжми») to lift it for the current window, or put pace=off in $conf"
fi
# The user's weekly stop from the start command ("enable autopilot until 14% of the limit"): read from the prompt hook's
# record of this session (<config>/autopilot-pending/<session>, written from the user's own prompt in the last 30
# minutes), never from an argument, so the model cannot set one. The run switches off when the weekly limit reaches it,
# with the daily budget suspended for the run; the weekly limit above still applies.
wstop=""; wsreset=""
wpf="$cfg/autopilot-pending/$sid.weekstop"   # the prompt hook's record of this session's command (kept across later prompts)
if [ -n "$sid" ] && [ -f "$wpf" ] && [ ! -L "$wpf" ]; then
  wat=""; wv=""; i=0
  while [ "$i" -lt 8 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"
    case "$ln" in
      at=*) digits "${ln#at=}"; wat="$R" ;;
      weekstop=*) digits "${ln#weekstop=}"; wv="$R" ;;
    esac
  done < "$wpf"
  if [ -n "$wat" ] && [ "$wat" -le "$now" ] && [ $((now - wat)) -le 7200 ] && [ -n "$wv" ] && [ "$wv" -ge 1 ] && [ "$wv" -le 100 ]; then
    wstop="$wv"
  elif [ -n "$wv" ]; then
    tell "the weekly stop of ${wv}% you gave was not applied (its record is over 2 hours old or unreadable); say it again with the command if you still want it"
  fi
fi
if [ -n "$wstop" ]; then
  if [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$wp" -ge "$wstop" ]; then
    refuse "the weekly limit (${wp}%) is already at the stop the command gave (${wstop}%)" "The weekly limit is already ${wp}% used, at or past the ${wstop}% you gave, so autopilot did not start. Give a higher percentage, or say \"enable autopilot\" without one."
  fi
  # the stop ends with this week: after the reset the normal rules (daily budget) apply again
  [ -n "$wr" ] && [ "$wr" -gt "$now" ] && wsreset="$wr"
  tell "autopilot switches off when the weekly limit reaches ${wstop}% (from your command; until the weekly reset); the daily budget is not applied to this run"
  if [ "$unlocked" = 0 ] && [ "$limw" -gt 0 ] && [ "$wstop" -gt "$limw" ]; then
    tell "the weekly rule (${limw}%) still applies and switches autopilot off first, at ${limw}%, unless you unlock it"
  fi
fi

# ---- 4. git ----
# Commit signing (sign= in autopilot.conf, default auto): a key that asks for a passphrase, a touch or an approval at
# every commit would stall an unattended run at its first commit. autopilot-sign.sh tries one signature in a temporary
# repository (stdin closed, 10 s); with sign=off the run's commits and tags get -c commit.gpgsign=false -c
# tag.gpgsign=false on each command (sgn). The user's git config is never changed.
sgn=(); signdec=none; signwhy=""; signreason=""
if [ "$havegit" = 1 ] && [ -f "$here/autopilot-sign.sh" ]; then
  while IFS= read -r ln; do
    case "$ln" in sign=*) signdec="${ln#sign=}" ;; reason=*) signreason="${ln#reason=}" ;; probe=*) signwhy="${ln#probe=}" ;; esac
  done < <(bash "$here/autopilot-sign.sh" --setting "$signset" "$root" 2>/dev/null)
  case "$signdec" in on|off|none) ;; *) signdec=none ;; esac
  [ "$signset" = never ] && [ "$signdec" = off ] && signwhy=never
  [ "$signdec" = off ] && sgn=(-c commit.gpgsign=false -c tag.gpgsign=false)
fi
ts=""; tag=""; branch=""; mode=branch; workin="$root"; verdict=STARTED
skipgit=""
if [ "$havegit" = 0 ]; then skipgit="git is not installed"
elif isroot "$root" || { [ -n "${HOME:-}" ] && [ "$root" -ef "$HOME" ]; }; then skipgit="the project is the home directory or a filesystem root"
elif [ -n "${HOME:-}" ]; then
  # walk up from the home directory (as given and with links resolved): a parent of it is the project when it is the same
  # directory (-ef: case-insensitive filesystems, links and aliases included)
  for hd in "$HOME" "$(CDPATH= cd -- "$HOME" 2>/dev/null && pwd -P)"; do
    [ -n "$hd" ] || continue
    while :; do
      if [ "$hd" -ef "$root" ]; then skipgit="the project is a parent of the home directory"; break 2; fi
      hn="$(dirname -- "$hd")"; { [ "$hn" = "$hd" ] || [ "$hn" = . ]; } && break; hd="$hn"
    done
  done
fi
top=""
if [ -z "$skipgit" ]; then
  topout="$(LC_ALL=C git_ rev-parse --show-toplevel 2>&1)"; toprc=$?
  if [ "$toprc" = 0 ]; then top="$topout"
  else
    case "$topout" in
      *"not a git repository"*)   # only this means: make one, and only where there is no .git at all
        if [ -e "$root/.git" ] || [ -L "$root/.git" ]; then
          refuse "there is a .git here that git cannot open" "There is a .git in '$root' that git cannot open (damaged or incomplete). Repair it first (or move it away), then say \"enable autopilot\" again; autopilot did not start and changed nothing."
        fi
        top="" ;;
      *) topmsg="$(printf '%s' "$topout" | head -n 2 | tr '\n' ' ')"
         sdcmd="$(printf '%s\n' "$topout" | grep 'safe\.directory' | head -n 1 | sed 's/^[[:space:]]*//')"; [ -n "$sdcmd" ] || sdcmd="git config --global --add safe.directory '$root'"
         refuse "git cannot use this folder: $topmsg" "git refused to work in '$root' ($topmsg). If it says 'dubious ownership', the folder belongs to another user: run $sdcmd yourself if you trust it. Autopilot did not start and changed nothing." ;;
    esac
  fi
  if [ -n "$top" ] && { isroot "$top" || { [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; }; }; then skipgit="the enclosing repository is the home directory or a filesystem root"; fi
  if [ -n "$top" ] && [ -z "$skipgit" ]; then
    # a project folder that the enclosing repository ignores would be branched and committed without its files
    ptop="$(git -c core.fsmonitor=false -C "$root" rev-parse --show-prefix 2>/dev/null)"
    if [ -n "$ptop" ] && git -c core.fsmonitor=false -C "$top" check-ignore -q -- "$ptop" 2>/dev/null; then
      refuse "the enclosing repository ignores this folder" "The repository around '$root' ignores this folder (a .gitignore or exclude line), so a snapshot would not contain its files. Run git init in this folder or un-ignore it, then say \"enable autopilot\" again; autopilot did not start and changed nothing."
    fi
  fi
fi
# Secret names (case-insensitive). *.key stays a secret on purpose: a missed real key is worse than a skipped Keynote file.
# credentials*/secret* only with data extensions (or none), so credentials.py, credentials_test.go, secretary.md and
# docs/secrets-management.md are committed; *passw* and *api?key* are deliberately broad (a skipped file is only listed).
is_secret() { shopt -s nocasematch; _is_secret "$1"; local r=$?; shopt -u nocasematch; return $r; }
_is_secret() {   # _is_secret <path> (nocasematch is on): a file that must not be committed unasked
  local b="${1##*/}" x dp="/$1"
  case "$1" in .claude/settings.local.json|*/.claude/settings.local.json) return 0 ;; esac
  # a file under a secret-named folder is secret too (the folder itself as well)
  case "$dp/" in */.ssh/*|*/.gnupg/*|*/.aws/*|*/.kube/*|*/.docker/config.json/) return 0 ;; esac
  # FINAL RULE: inside a folder named secrets/, secret/ or credentials/ (any depth, case-insensitive) EVERY file is secret
  # EXCEPT source/doc files: go py js mjs cjs ts jsx tsx java kt kts rb rs cs php c h cc cpp hpp swift scala m mm sh bash
  # ps1 sql md rst html css scss vue svelte, plus README* and LICENSE*. txt is NOT exempt (it stays secret). So
  # pkg/secret/secret.go, app/credentials/views.py and secrets/README.md are committed; secrets/private.asc,
  # secrets/mysql.pass, secrets/accessKeys.csv, secrets/api.secret, secrets/prod.gpg, credentials/gcp.der, secrets/db.txt are not.
  case "$dp/" in */secrets/|*/secret/|*/credentials/) return 0 ;; esac
  case "$dp/" in */secrets/*|*/secret/*|*/credentials/*)
    case "$b" in README*|LICENSE*) ;; *.*)
      x="${b##*.}"
      case "$x" in go|py|js|mjs|cjs|ts|jsx|tsx|java|kt|kts|rb|rs|cs|php|c|h|cc|cpp|hpp|swift|scala|m|mm|sh|bash|ps1|sql|md|rst|html|css|scss|vue|svelte) ;; *) return 0 ;; esac ;;
    *) return 0 ;; esac ;;
  esac
  case "$b" in
    .env*|*.env|.git-credentials|*.pem|*.key|*.p12|*.pfx|*.keystore|*.ppk|*.jks|id_rsa|id_ed25519|id_ecdsa|id_dsa|id_*_sk) return 0 ;;
    client_secret*|.npmrc|.netrc|.pgpass|.pypirc|.htpasswd|*.tfvars|*.tfstate|*.tfstate.*|kubeconfig|service-account*.json|auth.json) return 0 ;;
    *passw*|*api?key*|*apikey*|*secret*.json|*secret*.yaml|*secret*.yml) return 0 ;;
    credentials*|secret*)
      case "$b" in *.*) x="${b##*.}" ;; *) return 0 ;; esac
      case "$x" in json|yaml|yml|txt|ini|cfg|conf|toml|xml|properties|env) return 0 ;; esac
      return 1 ;;
    # token files: data-like names only (*token*.txt/.json/.yaml/.yml/.ini/.cfg/.conf/.toml/.token or no extension);
    # tokenizer data and source code are not secrets
    *tokenizer*) return 1 ;;
    *token*.txt|*token*.json|*token*.yaml|*token*.yml|*token*.ini|*token*.cfg|*token*.conf|*token*.toml|*.token) return 0 ;;
    *token*.*) return 1 ;;
    *token*) return 0 ;;
  esac
  return 1
}
is_secret_dir() { case "/${1%/}/" in */secrets/*|*/secret/*|*/.ssh/*|*/.gnupg/*|*/.aws/*|*/.kube/*|*/credentials/*) return 0 ;; esac; return 1; }   # untracked folders: folder names only
unstage_secrets() {   # fresh repository only: untracked (new) files with secret names are taken out of the index and remembered.
  # Tracked files are never filtered: they are already in the history and the snapshot is local, so the user's uncommitted
  # edits to them must survive a rollback. Names from git are relative to the repository top.
  local f sec=()
  while IFS= read -r -d '' f; do is_secret "$f" && sec+=("$f"); done < <(gtop diff --cached --name-only -z 2>/dev/null)
  [ "${#sec[@]}" -gt 0 ] || return 0
  printf '%s\0' "${sec[@]}" | xargs -0 git -c core.fsmonitor=false --literal-pathspecs -C "$top" rm -q --cached --ignore-unmatch -- >/dev/null 2>&1
  for f in "${sec[@]}"; do secrets="$secrets$f"$'\n'; done
}
runtag=""; runmode=""; runtagsha=""; runstarted=""; secrets=""
if [ -f "$runf" ] && [ ! -L "$runf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in tag=*) [ -z "$runtag" ] && runtag="${ln#tag=}" ;; mode=*) [ -z "$runmode" ] && runmode="${ln#mode=}" ;;
      tagsha=*) [ -z "$runtagsha" ] && runtagsha="${ln#tagsha=}" ;; started=*) [ -z "$runstarted" ] && runstarted="${ln#started=}" ;; esac
  done < "$runf"
fi
tagre='^autopilot-start-[0-9]{8}-[0-9]{4}(-[0-9]+)?$'
[[ $runtag =~ $tagre ]] || { runtag=""; runmode=""; runtagsha=""; runstarted=""; }
runtag0="$runtag"   # the run file's tag before this start (the worktree helper rewrites the file): tagsha= belongs to it
t_start="${EPOCHSECONDS:-$(date +%s)}"   # before any commit of this start: a new run's started=
# the snapshot commits carry this trailer, so PR delivery can tell them apart from the run's own work
snaptrailer="Autopilot-Snapshot: yes"

if [ -n "$skipgit" ] && [ "$isolation" = worktree ] && ! { [ -f "$flag" ] && [ "$runmode" = branch ]; }; then
  refuse "isolation=worktree needs a usable git ($skipgit)" "isolation=worktree is set but git cannot be used here ($skipgit), so there is no safe place to work. Set isolation=branch in autopilot.conf (or fix git), then say \"enable autopilot\" again; autopilot did not start."
fi
if [ -n "$skipgit" ]; then
  mode=none; tell "git was skipped ($skipgit): there is no rollback point"; lognotes+=("git skipped: $skipgit")
else
  # the mode of a run whose flag still exists (taken over or resumed) is the run file's; otherwise isolation= decides
  if [ -f "$flag" ] && { [ "$runmode" = worktree ] || [ "$runmode" = branch ]; }; then mode="$runmode"; else mode="$isolation"; fi
  git_fail() { die "git $1 failed: $(printf '%s' "$2" | head -n 3 | tr '\n' ' ')"; }
  gref() { git_ show-ref --verify -q "$1" 2>/dev/null; }
  gpath() {   # gpath <name>: an absolute path inside the git directory
    R="$(git_ rev-parse --git-path "$1" 2>/dev/null)"
    [ -n "$R" ] || return 1
    case "$R" in /*|[A-Za-z]:/*) ;; *) R="$root/$R" ;; esac
  }
  # an operation in progress (merge, cherry-pick, revert, rebase, bisect, unresolved conflicts): switching branches and
  # committing would tangle with it, so nothing is changed
  # (only where the user's own checkout would be touched: not for isolation=worktree on a repository with a commit)
  if [ -n "$top" ] && { [ "$mode" != worktree ] || ! git_ rev-parse -q --verify HEAD >/dev/null 2>&1; }; then
    inprog=""
    for gn in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD sequencer rebase-merge rebase-apply BISECT_LOG; do
      if gpath "$gn" && [ -e "$R" ]; then inprog="$gn"; break; fi
    done
    [ -n "$inprog" ] || { [ -n "$(git -c core.fsmonitor=false -C "$top" ls-files -u 2>/dev/null | head -n 1)" ] && inprog="unmerged files"; }
    [ -z "$inprog" ] || refuse "a git operation is in progress here ($inprog)" "A git operation is unfinished in this repository ($inprog: merge, cherry-pick, revert, rebase, bisect or unresolved conflicts). Finish or abort it first, then say \"enable autopilot\" again; autopilot did not start and changed nothing."
  fi
  curref="$(git_ symbolic-ref -q HEAD 2>/dev/null)"; curbr0="${curref#refs/heads/}"   # the full ref: a tag named like the branch makes --short say heads/<name>
  if [ -n "$top" ] && [ "$mode" = branch ] && ! { [ -f "$flag" ] && [ "$runmode" = branch ] && [ -n "$runtag" ] && [ "$curbr0" = "autopilot/${runtag#autopilot-start-}" ]; } && gpath index.lock && [ -e "$R" ]; then
    refuse "git's index is locked ($R exists)" "git's index is locked ('$R' exists: another git process, or a leftover of a crashed one). Wait for it or remove that file, then say \"enable autopilot\" again; autopilot did not start and changed nothing."
  fi
  # repository, .gitignore, exclude entry, snapshot commit
  inited=0; snapok=0
  nohooks="$(mktemp -d 2>/dev/null)" || die "cannot create a temporary folder"
  winpath "$nohooks"; nohooks="$R"
  hk=(-c "core.hooksPath=$nohooks")   # the snapshot's checkout and commits run none of the user's hooks
  if [ -z "$top" ]; then
    inited=1
    gi="$(git_ init -q 2>&1)" || git_fail init "$gi"
    top="$(git_ rev-parse --show-toplevel 2>/dev/null)" || top="$root"
  fi
  gpath info/exclude || refuse "git did not name its exclude file" "git could not tell where its exclude file is; autopilot did not start. Check the repository (git rev-parse --git-path info/exclude)."
  exfile="$R"
  prefix="$(git_ rev-parse --show-prefix 2>/dev/null)"
  # the entry is a gitignore pattern: backslash-escape glob characters (and a leading # or !) of the folder's path
  eprefix="$(printf '%s' "$prefix" | sed 's/[][*?\\]/\\&/g')"
  case "$eprefix" in '#'*|'!'*) eprefix="\\$eprefix" ;; esac
  entry="${eprefix}.claude/autopilot/"
  # excluded = git itself says so for the state file in THIS folder (an entry for the repository root does not cover a
  # subfolder); 0 yes, 1 no, 128 git cannot tell: then the exact line decides. No --literal-pathspecs here (check-ignore rejects it)
  git -c core.fsmonitor=false -C "$top" check-ignore -q --no-index -- "${prefix}.claude/autopilot/on" 2>/dev/null; circ=$?
  if [ "$circ" != 0 ] && [ "$circ" != 1 ] && grep -qxF -e "$entry" -- "$exfile" 2>/dev/null; then circ=0; fi
  aentry="${eprefix}.autopilot/"   # #93: the model's log and stop file
  git -c core.fsmonitor=false -C "$top" check-ignore -q --no-index -- "${prefix}.autopilot/log.md" 2>/dev/null; acirc=$?
  if [ "$acirc" != 0 ] && [ "$acirc" != 1 ] && grep -qxF -e "$aentry" -- "$exfile" 2>/dev/null; then acirc=0; fi
  sentry="${eprefix}.claude/settings.local.json"
  git -c core.fsmonitor=false -C "$top" check-ignore -q --no-index -- "${prefix}.claude/settings.local.json" 2>/dev/null; scirc=$?
  exadded=0; exhad=0; exsz=0
  if [ "$circ" != 0 ] || [ "$acirc" != 0 ] || [ "$scirc" = 1 ]; then
    exadded=1; [ -e "$exfile" ] && exhad=1; exsz="$(wc -c 2>/dev/null < "$exfile" | tr -d ' ')"; exsz="${exsz:-0}"
    mkdir -p "${exfile%/*}" 2>/dev/null
    { [ -s "$exfile" ] && [ -n "$(tail -c 1 "$exfile" 2>/dev/null)" ] && printf '\n'; [ "$circ" = 0 ] || printf '%s\n' "$entry"; [ "$acirc" = 0 ] || printf '%s\n' "$aentry"; [ "$scirc" != 1 ] || printf '%s\n' "$sentry"; } >> "$exfile" 2>/dev/null || die "cannot write '$exfile'"
    # a .gitignore negation (!.claude/autopilot/) beats the exclude file: then the state folder would be committed. Take
    # the entries back and refuse
    git -c core.fsmonitor=false -C "$top" check-ignore -q --no-index -- "${prefix}.claude/autopilot/on" 2>/dev/null; circ2=$?
    git -c core.fsmonitor=false -C "$top" check-ignore -q --no-index -- "${prefix}.autopilot/log.md" 2>/dev/null; acirc2=$?
    if [ "$circ2" = 1 ] || [ "$acirc2" = 1 ]; then
      if [ "$exhad" = 0 ]; then rm -f "$exfile"
      else head -c "$exsz" "$exfile" > "$d/.start-ex.$$" 2>/dev/null && cat "$d/.start-ex.$$" > "$exfile" 2>/dev/null; rm -f "$d/.start-ex.$$"; fi
      [ "$inited" = 1 ] && rm -rf "$root/.git"
      refuse "a .gitignore re-includes .claude/autopilot/ or .autopilot/" "A .gitignore in this repository re-includes .claude/autopilot/ or .autopilot/ (a line like !.claude/autopilot/), so autopilot's state would end up in your commits. Drop that negation line, then say \"enable autopilot\" again; autopilot did not start and changed nothing."
    fi
  fi
  unborn=0; git_ rev-parse -q --verify HEAD >/dev/null 2>&1 || unborn=1
  if [ "$unborn" = 1 ] && [ "$inited" = 1 ]; then   # a repository this script just created: snapshot of everything but secrets
    gicreated=0
    if [ ! -e "$root/.gitignore" ] && [ ! -L "$root/.gitignore" ]; then
      gicreated=1
      printf '%s\n' '# created by autopilot before the first commit' 'node_modules/' 'vendor/' '.venv/' 'venv/' '__pycache__/' '*.pyc' \
        'dist/' 'build/' 'target/' 'out/' '.next/' 'coverage/' '.DS_Store' '.env' '.env.*' '.claude/settings.local.json' > "$root/.gitignore" || { rm -f "$root/.gitignore"; rm -rf "$root/.git"; die "cannot write .gitignore"; }
    fi
    while IFS= read -r -d '' f; do case "$f" in */) f="${f%/}"; shopt -s nocasematch; is_secret_dir "$f" && secrets="$secrets$f"$'\n'; shopt -u nocasematch ;; *) is_secret "$f" && secrets="$secrets$f"$'\n' ;; esac; done < <(git_ ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null)
    # v1 state files (.claude/autopilot-log.md, .claude/autopilot.on) are never staged; they are moved/deleted after the
    # commit, at the end of the script. A failed snapshot undoes what this run created, so REFUSED changes nothing
    fresh_undo() { [ "$inited" = 1 ] && rm -rf "$root/.git"; [ "$gicreated" = 1 ] && rm -f "$root/.gitignore"; }
    # size guard before `git add -A`: a folder of assets or a build tree is not snapshotted by accident (cheap and bounded:
    # the file count is read through head, sizes only for a list that is under the cap)
    maxf="${AUTOPILOT_START_MAX_FILES:-20000}"; maxm="${AUTOPILOT_START_MAX_MB:-500}"
    lim() { local v="${1#"${1%%[! ]*}"}"; v="${v%"${v##*[! ]}"}"; case "$v" in ''|*[!0-9]*) R="$2" ;; *) v="${v#"${v%%[!0]*}"}"; v="${v:0:12}"; R="${v:-0}" ;; esac; }   # digits only (spaces around are fine); anything else: the default
    lim "$maxf" 20000; maxf="$R"; lim "$maxm" 500; maxm="$R"
    nfiles=0   # 0 for either limit means no limit
    [ "$maxf" = 0 ] || nfiles="$(git -c core.fsmonitor=false -C "$top" ls-files -z --others --exclude-standard 2>/dev/null | tr '\0' '\n' | head -n $((maxf + 1)) | wc -l | tr -d ' ')"
    tbytes=0
    if [ "$maxm" != 0 ] && { [ "$maxf" = 0 ] || [ "${nfiles:-0}" -le "$maxf" ]; }; then
      tbytes="$(cd "$top" 2>/dev/null && git -c core.fsmonitor=false ls-files -z --others --exclude-standard 2>/dev/null | xargs -0 ls -ld -- 2>/dev/null | awk '{s += $5} END {printf "%.0f", s}')"
    fi
    bigwhat=""
    if [ "$maxf" != 0 ] && [ "${nfiles:-0}" -gt "$maxf" ]; then bigwhat="$maxf files"
    elif [ "$maxm" != 0 ] && [ "${tbytes:-0}" -gt $((maxm * 1048576)) ]; then bigwhat="$maxm MB"; fi
    if [ -n "$bigwhat" ]; then
      fresh_undo
      refuse "the folder is too big for an automatic snapshot (over $bigwhat)" "This folder has more than $bigwhat that are not ignored, too much for the automatic snapshot. Add a .gitignore for build and asset folders (node_modules, dist, media, data) and say \"enable autopilot\" again, or set the project up as a git repository yourself (isolation=branch works in a repository you made). Autopilot did not start and changed nothing."
    fi
    ga="$(git -c core.fsmonitor=false -C "$top" add -A 2>&1)" || { fresh_undo; git_fail add "$ga"; }
    gtop rm -q --cached --ignore-unmatch -r -- .claude/autopilot-log.md .claude/autopilot.on "${prefix}.claude/autopilot" >/dev/null 2>&1
    unstage_secrets
    gl="$(gtop ls-files -s 2>/dev/null | awk '$1 == "160000" {sub(/^[^\t]*\t/, ""); print}' | head -n 20 | paste -sd, - | sed 's/,/, /g')"
    [ -n "$gl" ] && tell "nested repositories added only as a pointer, their uncommitted work is not in the rollback point: $gl"
    if git_ diff --cached --quiet 2>/dev/null; then ae="--allow-empty"; else ae=""; fi
    gc="$(gcommit $ae -m "State before autopilot" -m "$snaptrailer" 2>&1)" || { fresh_undo; printf 'REFUSED: the snapshot commit failed: %s\ntell user: git could not make the "State before autopilot" commit (signing, identity or a hook); fix that (git config user.name / user.email, or the signing setup) and say "enable autopilot" again.\n' "$(printf '%s' "$gc" | head -n 2 | tr '\n' ' ')"; exit 2; }
    unborn=0; snapok=1
  fi
  curref="$(git_ symbolic-ref -q HEAD 2>/dev/null)"; curbr="${curref#refs/heads/}"
  if [ "$mode" = worktree ]; then
    [ -f "$here/autopilot-worktree.sh" ] || die "autopilot-worktree.sh is missing next to this script"
    recbefore=""; [ -f "$d/worktree" ] && [ ! -L "$d/worktree" ] && recbefore="$(cat "$d/worktree" 2>/dev/null)"
    wt="$(AUTOPILOT_GIT_NOHOOKS="$nohooks" bash "$here/autopilot-worktree.sh" "$root" 2>"$d/.start-wt-err")"; rc=$?
    werr="$(head -c 600 "$d/.start-wt-err" 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]*$//')"; rm -f "$d/.start-wt-err"
    if ! { [ "$rc" = 0 ] && [ -n "$wt" ]; }; then
      created=" If the helper left a worktree: git worktree list, then git worktree remove --force <folder> (a sibling folder named <project>-autopilot-<stamp>), git branch -D autopilot/<stamp>, git tag -d autopilot-start-<stamp>."
      if [ "$inited" = 1 ]; then
        created="$created This run had created in the project folder: .git (a new repository)"
        [ "${gicreated:-0}" = 1 ] && created="$created, .gitignore (there was none)"
        created="$created and the commit \"State before autopilot\"; remove them with: delete .git"
        [ "${gicreated:-0}" = 1 ] && created="$created and .gitignore"
        created="$created."
      fi
      refuse "worktree isolation is not possible: ${werr:-the helper failed}" "isolation=worktree failed: ${werr:-the helper failed}.$created Set isolation=branch in autopilot.conf to work in your checkout, then say \"enable autopilot\" again."
    fi
    wt="$(printf '%s\n' "$wt" | tail -n 1)"
    recafter=""; [ -f "$d/worktree" ] && recafter="$(cat "$d/worktree" 2>/dev/null)"
    runtag=""; runmode=""
    while IFS= read -r ln || [ -n "$ln" ]; do
      ln="${ln%"$cr"}"; case "$ln" in tag=*) [ -z "$runtag" ] && runtag="${ln#tag=}" ;; esac
    done < "$runf"
    tag="$runtag"; mode=worktree; branch="autopilot/${tag#autopilot-start-}"; workin="$wt"
    if [ -n "$recbefore" ] && [ "$recbefore" = "$recafter" ]; then verdict=CONTINUED; fi
  else
    mode=branch
    if [ "$runmode" = branch ] && [ -n "$runtag" ] && [ "$curbr" = "autopilot/${runtag#autopilot-start-}" ]; then
      verdict=CONTINUED; tag="$runtag"; branch="$curbr"
    else
      ts0="$(date +%Y%m%d-%H%M)"; ts="$ts0"; k=1
      while gref "refs/heads/autopilot/$ts" || gref "refs/tags/autopilot-start-$ts"; do
        k=$((k + 1)); [ "$k" -le 99 ] || die "no free branch name near autopilot/$ts0"; ts="$ts0-$k"
      done
      branch="autopilot/$ts"; tag="autopilot-start-$ts"; snapwhat=""
      curdet=""; [ -z "$curbr" ] && curdet="$(git_ rev-parse -q --verify HEAD 2>/dev/null)"
      idxf=""; idxhad=0; idxexisted=0; idxsave="$d/.start-index.$$"   # the user's exact index file, copied back on failure
      if gpath index; then idxf="$R"; if [ -f "$idxf" ]; then idxexisted=1; cp -p "$idxf" "$idxsave" 2>/dev/null && idxhad=1; fi; fi
      save_staged() {   # save_staged <path from the repository top>: the staged blob into originals/<path>.staged, never through a link
        local sha cur="$d/originals" rest="$1" part
        sha="$(gtop ls-files -s -- "$1" 2>/dev/null | head -n 1 | cut -d' ' -f2)"; [ -n "$sha" ] || return 1
        [ -L "$cur" ] && return 1; mkdir -p "$cur" 2>/dev/null || return 1
        while :; do
          case "$rest" in */*) part="${rest%%/*}"; rest="${rest#*/}"; cur="$cur/$part"; [ -L "$cur" ] && return 1; mkdir -p "$cur" 2>/dev/null || return 1 ;; *) break ;; esac
        done
        local tgt="$cur/$rest.staged" k=1   # an earlier .staged file is never overwritten
        while [ -e "$tgt" ] || [ -L "$tgt" ]; do k=$((k + 1)); tgt="$cur/$rest.staged.$k"; [ "$k" -le 99 ] || return 1; done
        gtop cat-file blob "$sha" > "$tgt" 2>/dev/null || { rm -f "$tgt"; return 1; }
      }
      sgfilter() {   # files the user staged as NEW (never committed) with secret names stay out of the snapshot
        local sgl=() sgs f sgsaved="" sgx
        while IFS= read -r -d '' f; do is_secret "$f" && sgl+=("$f"); done < <(gtop diff --cached --no-renames --name-only --diff-filter=A -z 2>/dev/null)
        if [ "${#sgl[@]}" -gt 0 ]; then
          sgs=""
          for f in "${sgl[@]}"; do
            # staged one way, edited in the working tree after: the staged version would be lost by the reset, so it is kept
            if ! gtop diff --quiet -- "$f" 2>/dev/null; then
              if save_staged "$f"; then sgsaved="$sgsaved$f, "
              else snapwhat="the staged version of $f could not be saved under .claude/autopilot/originals"; snaphint="the folder .claude/autopilot/originals cannot be written"; snap_fail "nothing was reset"; fi
            fi
            gtop reset -q -- "$f" >/dev/null 2>&1 || gtop rm -q --cached --ignore-unmatch -- "$f" >/dev/null 2>&1
            sgs="$sgs$f, "
          done
          sgs="${sgs%, }"; sgx=""
          [ -z "$sgsaved" ] || sgx="; the staged version of ${sgsaved%, } is saved as .claude/autopilot/originals/<path>.staged (a number is added if that name is taken)"
          tell "staged but not committed: $sgs - left out of the snapshot, still in your working tree$sgx"
        fi
      }
      snap_fail() {   # snap_fail <git's message>: put the user's HEAD and exact index back, drop the new branch, refuse
        # HEAD only: the working tree is never touched (a checkout would throw away uncommitted edits)
        if [ -n "$curbr" ]; then git_ "${hk[@]}" symbolic-ref HEAD "$curref" >/dev/null 2>&1
        elif [ -n "$curdet" ]; then git_ "${hk[@]}" update-ref --no-deref HEAD "$curdet" >/dev/null 2>&1; fi
        local ixmsg="" lockhit=0   # the index goes back atomically: copy to index.lock (never over someone else's lock), then rename
        savecopy() {   # the original index next to the real one, for the user to copy back; says whether that worked
          if cp -p "$idxsave" "$idxf.autopilot-saved" 2>/dev/null; then ixmsg="$ixmsg your original index is saved as $idxf.autopilot-saved: copy that file over $idxf."
          else ixmsg="$ixmsg your original index could not be saved either: run git status and git reset to see where you are."; fi
        }
        if [ -n "$idxf" ]; then
          if [ "$idxhad" = 1 ]; then
            if [ -e "$idxf.lock" ]; then
              lockhit=1; ixmsg=" The index could not be put back because $idxf.lock exists (another git process?); remove the lock, then:"; savecopy
            elif cp -p "$idxsave" "$idxf.lock" 2>/dev/null && mv -f "$idxf.lock" "$idxf" 2>/dev/null; then :
            else rm -f "$idxf.lock"; ixmsg=" The index could not be put back;"; savecopy; fi
          elif [ "$idxexisted" = 1 ]; then ixmsg=" Your index could not be copied before the change, so it was not put back: check git status."
          else rm -f "$idxf"; fi
        fi
        rm -f "$idxsave"
        git_ "${hk[@]}" branch -D "$branch" >/dev/null 2>&1
        if [ "$exadded" = 1 ]; then   # take back the exclude entry this run appended
          if [ "$exhad" = 0 ]; then rm -f "$exfile"
          else head -c "$exsz" "$exfile" > "$d/.start-ex.$$" 2>/dev/null && cat "$d/.start-ex.$$" > "$exfile" 2>/dev/null; rm -f "$d/.start-ex.$$"; fi
        fi
        local m what tl; m="$(printf '%s' "$1" | head -n 2 | tr '\n' ' ')"; m="${m:-git exited with an error}"
        what="${snapwhat:-the snapshot commit failed}"; cause="${snaphint:-signing, identity, a hook or a ref problem}"
        case "$1" in *"commit signing did not finish"*) cause="commit signing waited for a hardware key or a passphrase; sign with a key that needs no touch here, or set sign=auto in autopilot.conf (the run's commits are then made unsigned when the key needs a person)" ;; esac
        tl="autopilot did not start and your branch and index are untouched."
        [ "${snapok:-0}" != 1 ] || tl="autopilot did not start; the \"State before autopilot\" commit of the repository this run created was kept."
        if [ "$lockhit" = 1 ]; then printf 'REFUSED: %s: %s (index.lock exists)\ntell user: git could not finish the snapshot on the new branch; autopilot did not start.%s\n' "$what" "$m" "$ixmsg"; exit 2; fi
        if [ -n "$ixmsg" ]; then printf 'REFUSED: %s: %s\ntell user: git could not finish the snapshot on the new branch; autopilot did not start.%s\n' "$what" "$m" "$ixmsg"; exit 2; fi
        printf 'REFUSED: %s: %s\ntell user: git could not finish the snapshot on the new branch (%s); %s\n' "$what" "$m" "$cause" "$tl"; exit 2
      }
      snapwhat="the new branch could not be created"; snaphint="a ref problem: a lock file, or a name that is taken"
      sw="$(git_ "${hk[@]}" checkout -q -b "$branch" 2>&1)" || snap_fail "$sw"
      snapwhat="the snapshot commit failed"; snaphint="signing, identity or a hook"
      if [ "$unborn" = 1 ] || [ -n "$(git_ status --porcelain --untracked-files=no 2>/dev/null)" ]; then
        ae=""; [ "$unborn" = 1 ] && ae="--allow-empty"
        # what the user staged but did not finish is committed as it is first, so `add -u` cannot overwrite it
        if ! git_ diff --cached --quiet 2>/dev/null && ! git_ diff --quiet 2>/dev/null; then
          if [ "$unborn" = 1 ]; then gtop rm -q --cached --ignore-unmatch -- .claude/autopilot-log.md .claude/autopilot.on >/dev/null 2>&1
          else gtop reset -q -- .claude/autopilot-log.md .claude/autopilot.on >/dev/null 2>&1; fi
          sgfilter
          if ! git_ diff --cached --quiet 2>/dev/null; then
            gc="$(gcommit $ae -m "Staged before autopilot" -m "$snaptrailer" 2>&1)" || snap_fail "$gc"
            if [ "$unborn" = 1 ]; then unborn=0; ae=""; fi   # the root commit exists now
          fi
        fi
        snapwhat="staging the tracked changes failed"; snaphint="a file git cannot read, or a lock file"
        ga="$(gtop add -u 2>&1)" || snap_fail "$ga"
        snapwhat="the snapshot commit failed"; snaphint="signing, identity or a hook"   # every tracked change, whatever its name: it is in the history already
        # the v1 state files are never part of the snapshot
        if [ "$unborn" = 1 ]; then gtop rm -q --cached --ignore-unmatch -- .claude/autopilot-log.md .claude/autopilot.on >/dev/null 2>&1
        else gtop reset -q -- .claude/autopilot-log.md .claude/autopilot.on >/dev/null 2>&1; fi
        sgfilter
        if [ "$unborn" = 1 ] || ! git_ diff --cached --quiet 2>/dev/null; then
          gc="$(gcommit $ae -m "State before autopilot" -m "$snaptrailer" 2>&1)" || snap_fail "$gc"
        fi
      fi
      gt="$(git_ "${hk[@]}" -c tag.gpgsign=false tag "$tag" 2>&1)" || { snapwhat="the rollback tag could not be created"; snaphint="a tag lock file, a tag signing setup or a name that is taken"; snap_fail "$gt"; }
      rm -f "$idxsave"
      rm -f "$runf"; printf 'tag=%s\nmode=branch\n' "$tag" > "$runf" || die "cannot write '$runf'"
      listuntracked=1
    fi
  fi
fi

# ---- the log moves to .autopilot/ (#93; only now, after every refusal) ----
# Claude Code protects .claude/: a headless acceptEdits run could not write .claude/autopilot/log.md. A log of an earlier
# run there moves to .autopilot/ (with its archive) at this start, which then prints the new path; the hooks still read
# the old place for a run that started before and was not restarted.
mkdir -p "$ad" 2>/dev/null || die "cannot create '$ad'"
if [ -f "$d/log.md" ] && [ ! -L "$d/log.md" ]; then
  if [ -e "$ad/log.md" ]; then tell ".claude/autopilot/log.md (from an earlier run) was left where it is: the log is .autopilot/log.md now; merge or delete the old one by hand"
  else
    mv "$d/log.md" "$ad/log.md" 2>/dev/null
    { [ -f "$d/archive.md" ] && [ ! -L "$d/archive.md" ] && [ ! -e "$ad/archive.md" ]; } && mv "$d/archive.md" "$ad/archive.md" 2>/dev/null
  fi
fi
log="$ad/log.md"
# ---- v1 leftovers (only now: every refusal above and in step 4 leaves the project exactly as it was) ----
if [ -f "$root/.claude/autopilot-log.md" ] && [ ! -L "$root/.claude/autopilot-log.md" ]; then
  if [ -e "$log" ]; then tell ".claude/autopilot-log.md (from an older autopilot) was left where it is: the new log already exists at $log; merge or delete the old one by hand"
  else mv "$root/.claude/autopilot-log.md" "$log" 2>/dev/null; fi
fi
[ -f "$root/.claude/autopilot.on" ] && rm -f "$root/.claude/autopilot.on"
[ -f "$log" ] && logexisted=1
if [ "${listuntracked:-0}" = 1 ]; then   # only now: the v1 log is moved, so it is not listed as untracked
  unl=()
  unl_secrets() {   # unl_secrets <folder/>: succeeds and prints its files when every untracked file in it is a secret
    local x any=0 out=""
    while IFS= read -r -d '' x; do any=1; is_secret "$x" || return 1; out="$out$x"$'\n'; done < <(git_ ls-files -z --others --exclude-standard -- "$1" 2>/dev/null)
    [ "$any" = 1 ] || return 1; printf '%s' "$out"
  }
  while IFS= read -r -d '' f; do
    if [ "${f%/}" != "$f" ] && is_secret_dir "$f" && sfl="$(unl_secrets "$f")"; then secrets="$secrets$sfl"$'\n'   # a secret-named folder: its files are named
    elif [ "${f%/}" = "$f" ] && is_secret "$f"; then secrets="$secrets${f%/}"$'\n'
    elif [ "${f%/}" != "$f" ] && sfl="$(unl_secrets "$f")"; then secrets="$secrets$sfl"$'\n'   # a folder holding only filtered secrets is not also listed as untracked
    else
      if [ "$f" = .claude/ ]; then   # git folds .claude/ when nothing in it is tracked: only autopilot's own files there are no news
        cx=""; while IFS= read -r -d '' x; do case "$x" in .claude/settings.local.json|.claude/autopilot/*) ;; *) cx=1; break ;; esac; done < <(git_ ls-files -z --others --exclude-standard -- .claude 2>/dev/null)
        [ -n "$cx" ] || continue
      fi
      unl+=("$f")
      if [ "${f%/}" != "$f" ]; then   # a mixed folder: the secret-looking files inside are named too (at most 10)
        sn=0; sx=0   # at most 2000 files examined per folder
        while IFS= read -r -d '' x && [ "$sn" -lt 10 ] && [ "$sx" -lt 2000 ]; do sx=$((sx + 1)); is_secret "$x" && { secrets="$secrets$x"$'\n'; sn=$((sn + 1)); }; done < <(git_ ls-files -z --others --exclude-standard -- "$f" 2>/dev/null)
      fi
    fi
  done < <(git_ ls-files -z --others --exclude-standard --directory --no-empty-directory 2>/dev/null)
  un=""; [ "${#unl[@]}" -gt 0 ] && un="$(printf '%s\n' "${unl[@]}")"
fi
  fmtn() { local u c; u="$(printf '%s\n' "$1" | grep . | grep -v '^\.claude/settings\.local\.json$' | sort -u)"; [ -n "$u" ] || return 1
    c="$(printf '%s\n' "$u" | wc -l | tr -d ' ')"; R="$(printf '%s\n' "$u" | head -n 10 | tr '\n' ',' | sed 's/,$//; s/,/, /g')"; [ "$c" -gt 10 ] && R="$R, and $((c - 10)) more"; return 0; }
  fmtn "$secrets" && tell "possible secrets were NOT committed (left untracked; check them and commit by hand only if they are safe): $R"
if [ "${listuntracked:-0}" = 1 ]; then
  fmtn "$un" && tell "untracked files were left out of the snapshot (may be scratch files; list them under \"Waiting for you\"): $R"
fi

# ---- 5. plugin-install chores ----
pyedit() {   # pyedit <config> <config word for the command> <project root>: prints capset / error lines
  "$PY" ${PYA:-} -I - "$1" "$2" "$3" "$4" 2>&1 <<'PYEOF'
import json, os, re, stat, sys, tempfile
cfg, cfgword, root, skiplocal = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] == "1"
cmd = 'bash "%s/hooks/autopilot-statusline.sh"' % cfgword
res = []
indents = {}

def load(p):
    if not os.path.exists(p):
        return {}
    with open(p, encoding="utf-8-sig") as f:
        t = f.read()
    m = re.search(r'^([ \t]+)"', t, re.M)
    if m:
        indents[os.path.realpath(p)] = m.group(1)
    return json.loads(t) if t.strip() else {}

def save(p, o):   # p is the final path (a linked global file is resolved by the caller); temp file + atomic replace
    d = os.path.dirname(p)
    os.makedirs(d, exist_ok=True)
    mode = None
    if os.path.exists(p):
        mode = stat.S_IMODE(os.stat(p).st_mode)
    fd, tmp = tempfile.mkstemp(prefix=os.path.basename(p) + ".", suffix=".autopilot-tmp", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            json.dump(o, f, indent=indents.get(os.path.realpath(p), 2), ensure_ascii=False); f.write("\n")
        os.replace(tmp, p)   # the temp file stays writable until it has replaced the target (Windows cannot delete a read-only one)
        if mode is not None:
            try:
                os.chmod(p, mode)
            except OSError:
                pass
    except BaseException:
        try:
            os.chmod(tmp, stat.S_IWRITE | stat.S_IREAD)
        except OSError:
            pass
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise

def wire_status(o, is_global):   # True when changed
    sl = o.get("statusLine")
    if isinstance(sl, dict) and "autopilot-statusline" in str(sl.get("command", "")):
        return False
    if isinstance(sl, dict) and sl.get("command"):
        if is_global:   # only the user's own global line is ever saved as the original
            orig = os.path.join(cfg, "hooks", "autopilot-statusline-orig.sh")
            os.makedirs(os.path.dirname(orig), exist_ok=True)
            with open(orig, "w", encoding="utf-8", newline="\n") as f:
                f.write(str(sl["command"]))
        else:   # the user's own project-local line: kept verbatim for them (never run, never orig.sh)
            od = os.path.join(root, ".claude", "autopilot", "originals")
            os.makedirs(od, exist_ok=True)
            with open(os.path.join(od, "statusline-local.txt"), "w", encoding="utf-8", newline="\n") as f:
                f.write(str(sl["command"]))
            res.append("localstatus")
        sl["command"] = cmd
        o["statusLine"] = sl
    else:
        o["statusLine"] = {"type": "command", "command": cmd}
    return True

def step(name, fn):
    try:
        fn()
    except Exception as e:
        res.append("error %s: %s" % (name, e))

def glob_():
    p = os.path.join(cfg, "settings.json")
    o = load(p); ch = wire_status(o, True)
    h = o.get("hooks")
    if isinstance(h, dict) and isinstance(h.get("Stop"), list):
        keep = []
        for ent in h["Stop"]:
            inner = ent.get("hooks") if isinstance(ent, dict) else None
            if isinstance(inner, list):
                n = [x for x in inner if not (isinstance(x, dict) and "autopilot-stop.sh" in str(x.get("command", "")))]
                if len(n) != len(inner):
                    ch = True
                    if not n:
                        continue
                    ent["hooks"] = n
            keep.append(ent)
        if keep:
            h["Stop"] = keep
        else:
            del h["Stop"]
            if not h:
                del o["hooks"]
    if ch:
        save(os.path.realpath(p), o)   # a stow/symlinked dotfile is updated in place, not replaced
step("settings.json", glob_)

def proj():
    if skiplocal:   # settings.local.json is tracked by git: never edited here
        res.append("trackedlocal")
        return
    ps = os.path.join(root, ".claude", "settings.json")
    pl = os.path.join(root, ".claude", "settings.local.json")
    shared = {}
    try:
        shared = load(ps) if os.path.exists(ps) else {}
    except Exception:
        shared = {}
    for q in (os.path.join(root, ".claude"), ps, pl):
        if os.path.islink(q):
            raise Exception("%s is a symbolic link" % q)
    if os.path.exists(pl) and os.stat(pl).st_nlink > 1:
        raise Exception("%s is a hard link" % pl)
    o = load(pl); ch = False; capnew = False
    if isinstance(shared, dict) and shared.get("statusLine") and wire_status(o, False):
        ch = True
    env = o.get("env")
    if not isinstance(env, dict):
        env = {}
    if "CLAUDE_CODE_STOP_HOOK_BLOCK_CAP" not in env:
        env["CLAUDE_CODE_STOP_HOOK_BLOCK_CAP"] = "1000"; o["env"] = env; ch = True; capnew = True
    if ch:
        save(pl, o)
    if capnew:   # only after the save worked
        os.makedirs(os.path.join(root, ".claude", "autopilot"), exist_ok=True)
        open(os.path.join(root, ".claude", "autopilot", "block-cap-set"), "a").close()
        res.append("capset")
step("settings.local.json", proj)
print("\n".join(res))
PYEOF
}
cap_set=0
pr="${CLAUDE_PLUGIN_ROOT:-}"
# Claude Code sets CLAUDE_PLUGIN_ROOT for hooks, not for the Bash tool the skill runs this script with, so in a
# plugin install it is usually unset here: then the plugin root is the folder above this script, if it is one
# (.claude-plugin/plugin.json next to scripts/). Without that the status line and the block cap were never set up
# on a first start. Set but empty (a standalone copy, the tests) keeps the old meaning: no plugin.
if [ -z "${CLAUDE_PLUGIN_ROOT+x}" ] && [ -f "$here/../.claude-plugin/plugin.json" ] && [ -f "$here/autopilot-statusline.sh" ]; then
  pr="$(cd "$here/.." 2>/dev/null && pwd)" || pr=""
fi
if [ -n "$pr" ] && [ -f "$pr/scripts/autopilot-statusline.sh" ]; then
  mkdir -p "$cfg/hooks" 2>/dev/null
  if ! cmp -s "$pr/scripts/autopilot-statusline.sh" "$cfg/hooks/autopilot-statusline.sh" 2>/dev/null; then
    cp -f "$pr/scripts/autopilot-statusline.sh" "$cfg/hooks/autopilot-statusline.sh" 2>/dev/null || tell "could not copy autopilot-statusline.sh to $cfg/hooks/"
  fi
  # the watchdog beside it: the status line marks another session's run whose session is gone (reporting only)
  if [ -f "$pr/scripts/autopilot-watchdog.sh" ] && ! cmp -s "$pr/scripts/autopilot-watchdog.sh" "$cfg/hooks/autopilot-watchdog.sh" 2>/dev/null; then
    cp -f "$pr/scripts/autopilot-watchdog.sh" "$cfg/hooks/autopilot-watchdog.sh" 2>/dev/null || :
  fi
  # The same probe list and check as the doctor and the installer: python3, python, py (run as "py -3": the Windows
  # launcher needs -3 to pick Python 3). A Windows Store stub fails when run, and a Python 2 fails the version test.
  PY=""; PYA=""
  for c in python3 python py; do
    command -v "$c" >/dev/null 2>&1 || continue
    a=""; [ "$c" = py ] && a="-3"
    # shellcheck disable=SC2086
    if "$c" $a -I -c 'import json, sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then PY="$c"; PYA="$a"; break; fi
  done
  if [ -z "$PY" ]; then
    # Python is only needed for these JSON edits (the status line and the hook are plain bash). Without it the status line is
    # never registered, so no ~/.claude/autopilot-usage is written and the limit rules have no data; the block cap is not set
    # either. Decision: START, but say so plainly (not refuse): the hook already works without limit data, a refusal would lock
    # out newcomers for a fixable chore, and a user who did the two edits by hand must not be blocked. The warning is skipped
    # when both entries are already there (done by hand earlier).
    hs=0; hc=0; hf=0
    [ -f "$cfg/settings.json" ] && grep -q 'autopilot-statusline' "$cfg/settings.json" 2>/dev/null && hs=1
    [ -n "$(find "$usage" -maxdepth 0 -mmin -30 2>/dev/null)" ] && hf=1   # limit data written in the last 30 minutes
    { [ -n "${CLAUDE_CODE_STOP_HOOK_BLOCK_CAP:-}" ] || { [ -f "$root/.claude/settings.local.json" ] && grep -q 'CLAUDE_CODE_STOP_HOOK_BLOCK_CAP' "$root/.claude/settings.local.json" 2>/dev/null; }; } && hc=1
    if [ "$hs" = 1 ] && [ "$hc" = 1 ]; then :
    else
      if [ "$hs" = 1 ] || [ "$hf" = 1 ]; then pm="the status line is already registered or limit data is arriving, so the subscription limits (five_hour_limit, weekly_limit) still work"
      else pm="the subscription limits (five_hour_limit, weekly_limit) are NOT enforced because the status line that records them is not registered"; limtold=1; fi
      [ "$hc" = 1 ] || pm="$pm, and the Stop-hook block cap is not raised (the run may end after about 8 rounds)"
      tell "Python 3 is missing or does not run, so settings were not edited: $pm. Install Python 3.9+ and run /autopilot:doctor, or by hand: set statusLine in $cfg/settings.json to {\"type\":\"command\",\"command\":\"bash \\\"$cfg/hooks/autopilot-statusline.sh\\\"\"} and env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP=\"1000\" in $root/.claude/settings.local.json"
    fi
  else
    cfgword="\$HOME/.claude"; [ -n "${CLAUDE_CONFIG_DIR:-}" ] && cfgword="$cfg"
    skl=0   # a settings.local.json that git tracks is the user's (and shared): not edited, the manual step is told
    if [ "$havegit" = 1 ] && [ -z "$skipgit" ] && git_ ls-files --error-unmatch -- .claude/settings.local.json >/dev/null 2>&1; then skl=1; fi
    pyout="$(pyedit "$cfg" "$cfgword" "$root" "$skl")"
    case "$pyout" in *trackedlocal*) tell ".claude/settings.local.json is tracked by git, so it was not edited: add env CLAUDE_CODE_STOP_HOOK_BLOCK_CAP=\"1000\" there by hand (and your project statusLine, if you want autopilot's status line in this project)" ;; esac
    case "$pyout" in *capset*) cap_set=1 ;; esac
    case "$pyout" in *localstatus*) tell "your own status line in .claude/settings.local.json was replaced by autopilot's; its command is saved as text in .claude/autopilot/originals/statusline-local.txt (never run): put it back by hand when you uninstall autopilot" ;; esac
    case "$pyout" in *error*|*Traceback*) tell "a settings file could not be edited ($(printf '%s' "$pyout" | grep -E "^(error|[A-Za-z]*Error)" | head -n 1 | cut -c1-160)); fix it by hand or run /autopilot:doctor" ;; esac
  fi
fi
[ "${nodata:-0}" = 1 ] && [ "${limtold:-0}" != 1 ] && tell "no limit data yet: the limit rules start as soon as limit data appears"
[ "$cap_set" = 1 ] && tell "this first run may end after about 8 rounds (the block cap takes effect in new sessions); resume with claude --continue"

# ---- 6. the flag, LAST ----
# the guards' denial counter and the breaker's marks (scripts/autopilot-denials.sh) count per run
for f in .stamp .idle .progress .paused .pace .bgwait .anchored api-error stop .denials .denials-trip .denials-told; do rm -f "$d/$f"; done
rm -f "$ad/stop"   # an earlier run's leftover stop file (#93)
# The loop detector's ring (autopilot-loop.sh, PostToolUse): every start begins it afresh, with loop_nudge= of now
rm -f "$d/.loop"; printf 'loop1 %s 0 - 0 0\n' "$loopn" > "$d/.loop" 2>/dev/null
# The unlock: the project marker, and the user's record turned into this run's (run.<nonce>), which the Stop hook requires
# under the plugin; run records older than 8 days are pruned
rm -f "$d/unlocked"
if [ "$unlocked" = 1 ] && [ -n "$ulr" ]; then
  find "$cfg/autopilot-unlockreq" -maxdepth 1 -type f -name 'run.*' -mtime +8 -exec rm -f {} + 2>/dev/null
  mv -f "$ulr" "$cfg/autopilot-unlockreq/run.$nonce" 2>/dev/null && : > "$d/unlocked"
fi
flag6="${nonce: -6}"
rm -f "$flag"
if [ -n "$tag" ]; then
  # from=: the branch the user was on when the run started (the review packet names it for merging back); a continued
  # run is already on its own branch, so it keeps the from= of its run file
  pfrom=""; ptag=""; i=0
  if [ -f "$runf" ] && [ ! -L "$runf" ]; then
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%$'\r'}"
      case "$ln" in tag=*) [ -z "$ptag" ] && ptag="${ln#tag=}" ;; from=*) [ -z "$pfrom" ] && pfrom="${ln#from=}" ;; esac
    done < "$runf"
    [ "$ptag" = "$tag" ] || pfrom=""
  fi
  case "${curbr0:-}" in ''|autopilot/*) fromv="$pfrom" ;; *) fromv="$curbr0" ;; esac
  case "$fromv" in -*|*[[:cntrl:]]*) fromv="" ;; esac
  # tagsha=: the commit the start tag marked when the run STARTED, read without replace refs; delivery
  # (autopilot-deliver.sh) refuses when the tag was moved since. A continued run carries the recorded value over
  # unchanged (reading the tag again would launder a tag moved during the run) and never gains one it lacked.
  # started=: when the run started (epoch seconds): delivery refuses commits it would publish that are older than
  # that (a merge or reset brought in someone's work); carried over like tagsha=
  if [ "$verdict" = CONTINUED ]; then
    tsha=""; tstart=""; [ "$runtag0" = "$tag" ] && { tsha="$runtagsha"; tstart="$runstarted"; }
  else
    tsha="$(git --no-replace-objects -c core.fsmonitor=false -C "$root" rev-parse -q --verify "refs/tags/$tag^{commit}" 2>/dev/null | tr -d '\r')"
    tstart="$t_start"
  fi
  rm -f "$runf"; printf 'tag=%s\nmode=%s\nflag=%s\nsign=%s\n' "$tag" "$mode" "$flag6" "$signdec" > "$runf" || die "cannot write '$runf'"
  [ "$signdec" != off ] || printf 'signwhy=%s\n' "${signwhy:-fails}" >> "$runf"
  case "$tsha" in ''|*[!0-9a-f]*) ;; *) printf 'tagsha=%s\n' "$tsha" >> "$runf" ;; esac
  case "$tstart" in ''|*[!0-9]*) ;; *) printf 'started=%s\n' "$tstart" >> "$runf" ;; esac
  [ -z "$fromv" ] || printf 'from=%s\n' "$fromv" >> "$runf"
fi
for ln in ${lognotes[@]+"${lognotes[@]}"}; do printf '%s\n' "$ln" >> "$log"; done
[ -n "$tag" ] && printf 'Run-start: %s %s\n' "$tag" "$flag6" >> "$log"
[ -e "$log" ] || : > "$log"
# Keep the log short (every compaction re-reads it): earlier runs' marker lines and Done items past the newest 12 move
# to archive.md. Never fails the start; a standalone install without the script skips it.
if [ -f "$here/autopilot-log-trim.sh" ]; then bash "$here/autopilot-log-trim.sh" "$root" >/dev/null 2>&1 || true; fi
# This project is now known to this computer's autopilot (section 2b): its later logs are continued.
if [ ! -L "$projrecs" ] && mkdir -p "$projrecs" 2>/dev/null; then
  rm -f "$projrec"; printf 'project=%s\n' "$d" > "$projrec" 2>/dev/null; chmod 600 "$projrec" 2>/dev/null
fi
# The run's record outside the project: the Stop hook binds an unowned flag to a session only when this record exists
# for this folder (a cloned repository can ship a flag, never a file in the user's config folder). Used once; records
# older than two days are pruned.
runs="$cfg/autopilot-runs"
if [ ! -L "$runs" ] && mkdir -p "$runs" 2>/dev/null; then
  find "$runs" -maxdepth 1 -type f -mmin +2880 -exec rm -f {} + 2>/dev/null
  rm -f "$runs/$nonce"; printf 'project=%s\n' "$d" > "$runs/$nonce" 2>/dev/null
  chmod 600 "$runs/$nonce" 2>/dev/null
fi
# The run's start and the Claude Code process it runs under, for the review packet's "Processes still running" (list
# only, issue #57): .claude/autopilot/procs. Best effort, a second at most; a failure changes nothing here.
[ -f "$here/autopilot-procs.sh" ] && "${BASH:-bash}" "$here/autopilot-procs.sh" record "$root" "$tag" >/dev/null 2>&1
tmpf="$d/.start-on.$$"
{ [ -z "$sid" ] || printf 'session=%s\n' "$sid"; printf 'nonce=%s\n' "$nonce"; [ -z "$until_" ] || printf 'until=%s\n' "$until_"; [ -z "$wstop" ] || printf 'weekstop=%s\n' "$wstop"; [ -z "$wsreset" ] || printf 'weekstopreset=%s\n' "$wsreset"; } > "$tmpf" \
  && mv -f "$tmpf" "$flag" || { rm -f "$tmpf"; die "cannot write the flag in '$d'"; }

rm -f "$wpf" 2>/dev/null   # the weekly stop record is used up by this start
# The spend cap's base (#87): this session's cost (the status line's <config>/autopilot-spend/<session>, saved only while
# spend_limit_usd or spend_per_hour_usd is set) when the run starts, so the Stop hook counts this run's spend only.
# No file: the Stop hook takes the base at the run's first stop.
rm -f "$d/.spendbase" "$d/.spendrate" 2>/dev/null
spf="$cfg/autopilot-spend/$sid"
if [ -n "$sid" ] && [ -f "$spf" ] && [ ! -L "$spf" ]; then
  spv=""; while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in cost=*) spv="${ln#cost=}"; spv="${spv%$'\r'}" ;; esac; done < "$spf"
  case "$spv" in ''|*[!0-9.]*|*.*.*) ;; *)
    spw="${spv%%.*}"; spf2=""; case "$spv" in *.*) spf2="${spv#*.}" ;; esac; spf2="${spf2}00"; spf2="${spf2:0:2}"
    digits "${spw:-0}"; spw="${R:-0}"
    [ "${#spw}" -le 9 ] && printf '%s %s %s\n' "$sid" "$nonce" "$(( spw * 100 + 10#$spf2 ))" > "$d/.spendbase" 2>/dev/null ;;
  esac
fi
# A stop request of this session from before this start (the prompt hook's <config>/autopilot-stopreq/<session>) is
# used up too: the user started again, so a "turn off autopilot" said after the last run ended (or at its end) must
# not end this one at its first stop (review 35: "enable autopilot again" was not a start command the prompt hook
# knows, so the record stayed). STARTED and CONTINUED alike; a linked folder or record is never followed (rm removes
# a link itself, not what it points to).
srq="$cfg/autopilot-stopreq"
if [ -n "$sid" ] && [ -d "$srq" ] && [ ! -L "$srq" ] && { [ -e "$srq/$sid" ] || [ -L "$srq/$sid" ]; }; then rm -f "$srq/$sid" 2>/dev/null; fi

# ---- output ----
printf '%s\n' "$verdict"
printf 'mode: %s\n' "$mode"
[ -n "$tag" ] && printf 'tag: %s\n' "$tag"
[ -n "$branch" ] && printf 'branch: %s\n' "$branch"
printf 'work in: %s\n' "$workin"
printf 'lanes: %s\n' "$lanes"   # the effective lanes= (autopilot.conf, else the family profile): references/parallel.md
printf 'sign: %s%s\n' "$signdec" "${signreason:+ ($signreason)}"   # off: every commit and tag of the run with -c commit.gpgsign=false -c tag.gpgsign=false
if [ "$signdec" = off ] && [ -n "$tag" ]; then
  case "$signwhy" in asks) sc="your key asks for confirmation" ;; never) sc="sign=never is set in autopilot.conf" ;; *) sc="signing did not work without you" ;; esac
  printf 'tell user: %s\n' "The run's commits are not signed: $sc. Sign them when you merge: a signed squash merge, or git rebase --exec \"git commit --amend --no-edit -S\" $tag"
fi
if [ "$logexisted" = 1 ]; then printf 'log: continue\n'; else printf 'log: new\n'; fi
if [ "$logexisted" != 1 ] && [ -n "$projkey" ] && [ -d "$cfg/autopilot-untrusted" ] && [ ! -L "$cfg/autopilot-untrusted" ]; then
  old=""; for x in "$cfg/autopilot-untrusted"/*-"$projkey"; do [ -d "$x" ] && [ -n "$(ls -A "$x" 2>/dev/null)" ] && old="$x"; done
  [ -n "$old" ] && printf 'tell user: %s\n' "this run starts fresh; the earlier state of this project that was set aside is still in $old (put it back by hand and start again if you want it continued)"
fi
for t in ${out_tells[@]+"${out_tells[@]}"}; do printf '%s\n' "$t"; done
exit 0
