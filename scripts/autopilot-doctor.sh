#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — doctor: checks the installation and prints a short report with a fix for each problem.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-doctor.sh [--family] [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
#         --family adds a read-only section for the Vobank family: old v1 hooks registered next to the plugin,
#         Python 3.9+, Chrome/Edge (fresh-web), Windows Sandbox (arms), fresh-web/arms configured, and the family
#         profile vobank.conf (what it sets; a file that does not parse, secret-looking or safety-weakening keys).
#         Set CLAUDE_PLUGIN_ROOT when the plugin itself runs it (the /autopilot:doctor skill does): the plugin's
#         Stop hook then counts as registered even without an enabledPlugins entry (e.g. --plugin-dir).
# Output: one line per check on stdout: "ok", "warn" (worth knowing, nothing broken yet) or "FAIL" (broken, with a
#         "fix:" line). Exit 0 when nothing FAILed, 1 otherwise.
# Checks: bash; the Stop hook registered exactly once (plugin and/or hooks.Stop in the user, project and local
#         settings); the status line and the limit data it writes (<config>/autopilot-usage, fresh = under 15 min);
#         CLAUDE_CODE_STOP_HOOK_BLOCK_CAP for the project; git and the rollback tag of an existing run; foreign
#         (linked or git-tracked) state in .claude/autopilot; autopilot.conf errors; a flag left by a dead session;
#         the worktree record (.claude/autopilot/worktree) of a run that started in its own worktree (its identity
#         file .claude/autopilot/run says mode=worktree and the record's base= is its tag; with no run file: under
#         isolation=worktree): still there and really the run's own (not your checkout, another repository's or another
#         branch's worktree; HEAD on its branch), missing (restored by the helper), or a finished run (folder gone,
#         branch merged or gone) whose record the next start archives; a run that is on in worktree mode whose record
#         is missing or another run's is a FAIL; isolation switched off in the global autopilot.conf while such a run
#         is on is only a warning (the run keeps its worktree). Any other record is a leftover, ignored; archiving it is
#         advised only once its run is finished and never while a run is on. Plugin installs: every PreToolUse guard
#         (flag guard, taint guard, task gate) stops a known-bad probe (autopilot-guard-probe.sh).
# Safety: read-only. Never writes, moves or deletes a file (the guard probe writes only in a temporary folder),
#         never changes git state (git runs with --no-optional-locks and core.fsmonitor off, never over a
#         home-directory repository), never prints the flag's nonce, never executes anything it reads.
#         <config> = $CLAUDE_CONFIG_DIR or ~/.claude.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

version=2.4.0
tab=$'\t'; cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
family=0; arg1=""
for a in "$@"; do case "$a" in --family) family=1 ;; -*) echo "autopilot-doctor: unknown option (usage: autopilot-doctor.sh [--family] [project dir])" >&2; exit 2 ;; *) [ -n "$arg1" ] || arg1="$a" ;; esac; done
root="${arg1:-${CLAUDE_PROJECT_DIR:-$PWD}}"
root="${root%/}"; [ -n "$root" ] || root="/"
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
d="$root/.claude/autopilot"; flag="$d/on"; logpath "$root"; log="$R"
here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
usr="$cfgdir/settings.json"; prj="$root/.claude/settings.json"; loc="$root/.claude/settings.local.json"
fails=0; warns=0

ok()   { printf '  ok    %s\n' "$1"; }
warn() { warns=$((warns + 1)); printf '  warn  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; }
fail() { fails=$((fails + 1)); printf '  FAIL  %s\n' "$1"; printf '        fix: %s\n' "$2"; }

# --- begin jflat (identical in autopilot-doctor.sh and autopilot-guard-probe.sh; tests/guard-probe.sh compares them) ---
# jflat <file>: one "/path/to/key<TAB>value" line per scalar of a JSON file (string values without their quotes,
# escapes kept as written; array items are numbered from 0). A tolerant scanner, not a validator: it only has to
# find a few known keys in Claude Code's settings files. At most 1 MB is read.
jflat() {
  [ -f "$1" ] || return 0
  head -c 1048576 "$1" 2>/dev/null | LC_ALL=C awk '
    function emit(v,   p, x) { p = ""; for (x = 1; x <= d; x++) p = p "/" k[x]; print p "\t" v }
    { s = s $0 "\n" }
    END {
      if (substr(s, 1, 3) == "\357\273\277") s = substr(s, 4)
      n = length(s); d = 0; i = 1
      while (i <= n) {
        c = substr(s, i, 1)
        if (c == "\"") {
          j = i + 1
          while (j <= n) { ch = substr(s, j, 1); if (ch == "\\") { j += 2; continue }; if (ch == "\"") break; j++ }
          v = substr(s, i + 1, j - i - 1); i = j + 1
          if (d > 0 && t[d] == "o" && wk[d]) { k[d] = v; wk[d] = 0 } else emit(v)
          continue
        }
        if (c == "{") { d++; t[d] = "o"; wk[d] = 1; k[d] = ""; i++; continue }
        if (c == "[") { d++; t[d] = "a"; k[d] = 0; i++; continue }
        if (c == "}" || c == "]") { if (d > 0) d--; i++; continue }
        if (c == ",") { if (t[d] == "o") wk[d] = 1; else k[d]++; i++; continue }
        if (index(": \t\r\n", c) > 0) { i++; continue }
        j = i; while (j <= n && index(",}] \t\r\n", substr(s, j, 1)) == 0) j++
        emit(substr(s, i, j - i)); i = j
      }
    }'
}
# --- end jflat ---
jget() {   # jget <flattened> <path> -> R: the first value at exactly that path (status 1 if none)
  R=""; local p v
  while IFS="$tab" read -r p v; do [ "$p" = "$2" ] && { R="$v"; return 0; }; done <<< "$1"
  return 1
}
stopcount() {   # stopcount <flattened> -> R: hooks.Stop commands that run autopilot-stop.sh
  R=0; local p v
  while IFS="$tab" read -r p v; do
    case "$p" in /hooks/Stop/*/command) case "$v" in *autopilot-stop.sh*) R=$((R + 1)) ;; esac ;; esac
  done <<< "$1"
}
pluginstate() {   # pluginstate <flattened> -> R: true / false / "" for the autopilot plugin in enabledPlugins
  R=""; local p v
  while IFS="$tab" read -r p v; do
    case "$p" in /enabledPlugins/autopilot@*) R="$v"; return 0 ;; esac
  done <<< "$1"
}
unjson() {   # unjson <string as written in JSON> -> R: \" -> ", \\ -> / (Windows paths), $HOME expanded
  R="${1//\\\"/\"}"; R="${R//\\\\//}"
  R="${R//\$\{HOME\}/$HOME}"; R="${R//\$HOME/$HOME}"
  [ -n "${CLAUDE_CONFIG_DIR:-}" ] && { R="${R//\$\{CLAUDE_CONFIG_DIR\}/$CLAUDE_CONFIG_DIR}"; R="${R//\$CLAUDE_CONFIG_DIR/$CLAUDE_CONFIG_DIR}"; }
}
scriptpath() {   # scriptpath <command> <script name> -> R: the path of that script named in the command, expanded
  # A quoted path is taken whole (it may hold spaces: "C:/Users/John Doe/.claude/hooks/..."), else up to a space.
  local dq="\"([^\"]*$2)\"" sq="'([^']*$2)'" re="([^\"' ]*$2)"; R=""
  if [[ $1 =~ $dq ]] || [[ $1 =~ $sq ]] || [[ $1 =~ $re ]]; then R="${BASH_REMATCH[1]}"; else return 1; fi
  case "$R" in \~/*) R="$HOME/${R#\~/}" ;; esac   # a literal ~/ in the command
}
hdrver() {   # hdrver <script> -> R: the version in its header line
  R=""; local ln re='autopilot v([0-9.]+)'
  { IFS= read -r ln; IFS= read -r ln; } < "$1" 2>/dev/null
  [[ $ln =~ $re ]] && R="${BASH_REMATCH[1]}"
}
nowsec() { now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"; }
nowsec

printf 'autopilot doctor v%s\n  project: %s\n  config:  %s\n' "$version" "$root" "$cfgdir"
[ -d "$root" ] || { fail "project folder $root does not exist" "run the doctor from the project root or pass the folder as its argument"; printf '\n1 problem.\n'; exit 1; }

# --- bash -----------------------------------------------------------------------------------------------------------
if bp="$(command -v bash 2>/dev/null)" && [ -n "$bp" ]; then
  if [ "${BASH_VERSINFO[0]:-0}" -gt 3 ] || { [ "${BASH_VERSINFO[0]:-0}" = 3 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 2 ]; }; then
    ok "bash ${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]} ($bp)"
  else
    fail "bash ${BASH_VERSION:-?} is too old (3.2 or newer is needed)" "install a current bash (Windows: Git for Windows)"
  fi
else
  fail "bash is not on PATH: Claude Code cannot run the hook (\"bash ...\")" "install bash (Windows: Git for Windows, which provides Git Bash) and restart Claude Code"
fi

# --- settings -------------------------------------------------------------------------------------------------------
FU="$(jflat "$usr")"; FP="$(jflat "$prj")"; FL="$(jflat "$loc")"

# --- Stop hook: exactly once ----------------------------------------------------------------------------------------
pl=""; for F in "$FL" "$FP" "$FU"; do pluginstate "$F"; [ -n "$R" ] && { pl="$R"; break; }; done
plugin=0; plugwhy=""
[ "$pl" = true ] && { plugin=1; plugwhy="enabled in settings"; }
if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -f "$CLAUDE_PLUGIN_ROOT/hooks/hooks.json" ]; then plugin=1; plugwhy="${plugwhy:-loaded in this session}"; fi
total=$plugin; where=""; standalone=0
for f in "$usr" "$prj" "$loc"; do
  case "$f" in "$usr") F="$FU" ;; "$prj") F="$FP" ;; *) F="$FL" ;; esac
  stopcount "$F"
  if [ "$R" -gt 0 ]; then standalone=$((standalone + R)); total=$((total + R)); where="$where${where:+, }$f ($R)"; fi
done
if [ "$total" = 0 ]; then
  fail "the Stop hook is not registered: autopilot cannot hold the session" "install the plugin (claude plugin install autopilot@vobank), or for a bare-skill install say \"enable autopilot\" (it follows references/standalone-setup.md)"
elif [ "$total" -gt 1 ]; then
  if [ "$plugin" = 1 ]; then
    fail "the Stop hook is registered $total times: the plugin ($plugwhy) plus hooks.Stop in $where" "the plugin registers the hook itself: remove every hooks.Stop entry running autopilot-stop.sh from $where"
  else
    fail "the Stop hook is registered $total times: hooks.Stop in $where" "keep exactly one hooks.Stop entry running autopilot-stop.sh (in $usr) and remove the others"
  fi
elif [ "$plugin" = 1 ]; then
  ok "Stop hook registered once (plugin, $plugwhy)"
else
  ok "Stop hook registered once (standalone: $where)"
fi
if [ "$standalone" -gt 0 ]; then
  sp="$cfgdir/hooks/autopilot-stop.sh"
  for F in "$FU" "$FP" "$FL"; do
    while IFS="$tab" read -r p v; do
      case "$p" in /hooks/Stop/*/command) case "$v" in *autopilot-stop.sh*) unjson "$v"; scriptpath "$R" autopilot-stop.sh && sp="$R"; break 2 ;; esac ;; esac
    done <<< "$F"
  done
  if [ ! -f "$sp" ]; then
    fail "hooks.Stop runs $sp, which does not exist" "write the script per references/standalone-setup.md (say \"enable autopilot\"), or remove the entry if you use the plugin"
  else
    hdrver "$sp"
    if [ -n "$R" ] && [ "$R" != "$version" ]; then
      warn "the standalone hook $sp is v$R, this doctor is v$version" "refresh it per references/standalone-setup.md step 1 (the next \"enable autopilot\" does it)"
    fi
  fi
fi

# --- guards (issue #42): each PreToolUse guard of the plugin stops a known-bad probe ------------------------------------
# autopilot-guard-probe.sh fires each guard once in a temporary folder (writes only there, executes nothing); the
# start refuses on the same failures. A standalone install has no guards (no hooks/hooks.json beside the scripts).
gpr=""; if [ -f "$here/../hooks/hooks.json" ]; then gpr="$here/.."
elif [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -f "$CLAUDE_PLUGIN_ROOT/hooks/hooks.json" ]; then gpr="$CLAUDE_PLUGIN_ROOT"; fi
if [ -n "$gpr" ]; then
  if [ -f "$gpr/scripts/autopilot-guard-probe.sh" ]; then
    while IFS= read -r ln; do
      case "$ln" in
        "guard probe ok: "*) ok "guards: ${ln#guard probe ok: }" ;;
        "guard probe FAIL: "*) ln="${ln#guard probe FAIL: }"; fail "${ln%% -- fix: *}; a run does not start until it is fixed" "${ln#* -- fix: }" ;;
      esac
    done <<< "$(bash "$gpr/scripts/autopilot-guard-probe.sh" "$gpr" 2>&1)"
  else
    fail "the guard probe $gpr/scripts/autopilot-guard-probe.sh is missing, so no run can start" "update or reinstall the plugin (claude plugin update autopilot@vobank) and restart Claude Code"
  fi
fi

# --- status line and limit data -------------------------------------------------------------------------------------
slsrc=""; slcmd=""
for f in "$loc" "$prj" "$usr"; do
  case "$f" in "$usr") F="$FU" ;; "$prj") F="$FP" ;; *) F="$FL" ;; esac
  if jget "$F" /statusLine/command; then slsrc="$f"; slcmd="$R"; break; fi
done
slok=0
# Without Python the start cannot edit settings, so "enable autopilot" cannot set the status line either.
slfixhow="say \"enable autopilot\" (start step 5 sets it)"
slpy=""; for c in python3 python py; do pa=""; [ "$c" = py ] && pa="-3"; command -v "$c" >/dev/null 2>&1 || continue
  # shellcheck disable=SC2086
  "$c" $pa -I -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1 && { slpy=1; break; }; done
[ -n "$slpy" ] || slfixhow="install Python 3 (the start cannot edit settings without it)"
if [ -z "$slsrc" ]; then
  fail "no status line is configured: nothing writes the subscription-limit data the hook enforces" "$slfixhow, or set statusLine to {\"type\": \"command\", \"command\": \"bash \\\"$cfgdir/hooks/autopilot-statusline.sh\\\"\"} in $usr"
else
  case "$slcmd" in
    *autopilot-statusline*)
      unjson "$slcmd"; c="$R"
      if scriptpath "$c" autopilot-statusline.sh && [ ! -f "$R" ]; then
        fail "the status line runs $R, which does not exist" "copy scripts/autopilot-statusline.sh there (the next \"enable autopilot\" does it)"
      else
        slok=1; ok "status line runs autopilot-statusline.sh (from $slsrc)"
        if [ -n "$R" ] && [ -f "$R" ] && [ -f "$here/autopilot-statusline.sh" ] && ! cmp -s "$R" "$here/autopilot-statusline.sh"; then
          warn "the status-line copy $R differs from this version's script" "the next \"enable autopilot\" refreshes it (or copy $here/autopilot-statusline.sh over it)"
        fi
      fi ;;
    *)
      if [ "$slsrc" = "$usr" ]; then
        fail "the status line in $slsrc runs another command, so no limit data is written" "say \"enable autopilot\": it keeps your line (saved to $cfgdir/hooks/autopilot-statusline-orig.sh and still shown) and wires autopilot-statusline.sh"
      else
        fail "$slsrc sets its own status line, which overrides the autopilot one" "put the autopilot statusLine in $loc (personal; the next \"enable autopilot\" does it), keeping the shared file untouched"
      fi ;;
  esac
fi
u="$cfgdir/autopilot-usage"
if [ -f "$u" ]; then
  upd=""; while IFS= read -r ln || [ -n "$ln" ]; do ln="${ln%"$cr"}"; case "$ln" in updated=*) upd="${ln#updated=}" ;; esac; done < "$u"
  upd="${upd%%.*}"; upd="${upd//[!0-9]/}"; upd="${upd:0:12}"
  if [ -n "$upd" ] && [ $((now - 10#$upd)) -le 900 ] && [ $((10#$upd - now)) -le 300 ]; then
    ok "limit data is fresh ($u, $(( (now - 10#$upd) / 60 )) min old)"
  else
    age="an unknown time"; [ -n "$upd" ] && age="$(( (now - 10#$upd) / 60 )) min"
    warn "limit data is stale: $u was last refreshed $age ago (fresh = under 15 min)" "the status line refreshes it while a Claude Code session shows it; with no session open this is expected. In an open session: check the status line above and that you are logged in with a claude.ai Pro/Max account"
  fi
else
  why="the autopilot status line writes it on its first refresh in a claude.ai Pro/Max session"
  [ "$slok" = 1 ] || why="nothing writes it until the status line above is fixed"
  warn "no limit data yet ($u is missing): the 5-hour and weekly thresholds are not enforced" "$why; API-key sessions get no limit data at all: there, set spend_limit_usd= (and spend_per_hour_usd=) in autopilot.conf to cap a run's spend"
fi

# --- block cap ------------------------------------------------------------------------------------------------------
cap=""; capsrc=""
for f in "$loc" "$prj" "$usr"; do
  case "$f" in "$usr") F="$FU" ;; "$prj") F="$FP" ;; *) F="$FL" ;; esac
  if jget "$F" /env/CLAUDE_CODE_STOP_HOOK_BLOCK_CAP; then cap="$R"; capsrc="$f"; break; fi
done
if [ -z "$capsrc" ] && [ -n "${CLAUDE_CODE_STOP_HOOK_BLOCK_CAP:-}" ]; then cap="$CLAUDE_CODE_STOP_HOOK_BLOCK_CAP"; capsrc="the environment"; fi
capfix="add {\"env\": {\"CLAUDE_CODE_STOP_HOOK_BLOCK_CAP\": \"1000\"}} to $loc (or let \"enable autopilot\" do it); it takes effect in new sessions: resume a cut run with claude --continue"
if [ -z "$capsrc" ]; then
  if [ -f "$flag" ]; then
    fail "CLAUDE_CODE_STOP_HOOK_BLOCK_CAP is not set for this project while a run is on: Claude Code ends the turn after 8 Stop-hook blocks (~8 rounds)" "$capfix"
  else
    warn "CLAUDE_CODE_STOP_HOOK_BLOCK_CAP is not set for this project: the first run ends after about 8 rounds" "autopilot sets it to \"1000\" in $loc at start (new sessions pick it up: resume with claude --continue); to avoid the short first run, add {\"env\": {\"CLAUDE_CODE_STOP_HOOK_BLOCK_CAP\": \"1000\"}} there now and start a new session"
  fi
else
  cv="${cap//[!0-9]/}"
  if [ -z "$cv" ] || [ "${#cv}" -lt 3 ]; then
    warn "CLAUDE_CODE_STOP_HOOK_BLOCK_CAP is \"$cap\" (in $capsrc): too low for a long run" "set it to \"1000\" in $loc"
  else
    ok "block cap $cap (from $capsrc)"
  fi
fi

# --- foreign state --------------------------------------------------------------------------------------------------
git_() { git -c core.fsmonitor=false --no-optional-locks -C "$root" "$@"; }
hasgit=0; git --version >/dev/null 2>&1 && hasgit=1
top=""
if [ "$hasgit" = 1 ] && top="$(git_ rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ]; then
  case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) top="!root" ;; esac
  if [ "$top" != "!root" ] && [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then top="!home"; fi
fi
foreign=0
if [ -L "$root/.claude" ] || [ -L "$d" ]; then
  foreign=1
  lk="$root/.claude"; [ -L "$lk" ] || lk="$d"; lt="$(readlink "$lk" 2>/dev/null || :)"; lt="${lt%/}"
  lpj="${lt%/.claude/autopilot}"; lrm="rm '$lk'"   # on Windows: paths cmd and PowerShell understand, and rmdir (removes a junction, never its target)
  if command -v cygpath >/dev/null 2>&1; then lpj="$(cygpath -w "$lpj" 2>/dev/null || printf '%s' "$lpj")"; lrm="in cmd: rmdir \"$(cygpath -w "$lk" 2>/dev/null || printf '%s' "$lk")\""; fi
  case "$lt" in
    */.claude/autopilot)   # the v1 shared-folder layout: one project's state linked into a parent folder
      fail ".claude/autopilot is a link (symbolic link or junction) to the state of the project '$lpj' (the old v1 shared-folder layout); autopilot never works through a link"         "open Claude Code in '$lpj' and enable autopilot there, or remove only the link ($lrm; the files it points to stay); see docs/migrate-to-plugin.md" ;;
    *) fail "$( [ -L "$root/.claude" ] && echo ".claude" || echo ".claude/autopilot" ) is a symbolic link: it may have come with the repository, and autopilot refuses to start from it"         "if the link is yours, remove only the link ($lrm; the files it points to stay), then say \"enable autopilot\" again" ;;
  esac
elif [ -d "$d" ]; then
  links="$(find "$d" -maxdepth 2 -type l 2>/dev/null | head -n 5)"
  tracked=""; case "$top" in ''|'!root'|'!home') ;; *) tracked="$(git_ ls-files -- .claude/autopilot 2>/dev/null | head -n 5)" ;; esac
  if [ -n "$links" ]; then
    foreign=1; links="$(printf '%s' "$links" | tr '\n' ' ')"
    fail "linked files in .claude/autopilot ($links): planted state, autopilot refuses to start" "delete them (or confirm they are yours), then say \"enable autopilot\" again"
  fi
  if [ -n "$tracked" ]; then
    foreign=1; tracked="$(printf '%s' "$tracked" | tr '\n' ' ')"
    fail "git tracks files in .claude/autopilot ($tracked): they came with the repository, autopilot refuses to start" "if they are not yours: git rm -r --cached .claude/autopilot and delete them; then say \"enable autopilot\" again"
  fi
  [ "$foreign" = 0 ] && ok "state folder .claude/autopilot is a plain local folder"
  # 2.3.0: state in a project this computer's autopilot never recorded is set aside (unread) at the next start
  if [ "$foreign" = 0 ] && [ -n "$(ls -A "$d" 2>/dev/null)" ]; then
    known=0
    for rec in "$cfgdir/autopilot-projects"/*; do
      { [ -f "$rec" ] && [ ! -L "$rec" ]; } || continue
      rd=""; IFS= read -r -n 4096 rd < "$rec" 2>/dev/null; rd="${rd#project=}"; rd="${rd%$'\r'}"
      [ -n "$rd" ] && [ "$rd" -ef "$d" ] && { known=1; break; }
    done
    [ "$known" = 1 ] || warn "this project has autopilot state but no record of a start on this computer (an older version's log, or one that came with the folder)" "the next \"enable autopilot\" moves it aside, unread, to $cfgdir/autopilot-untrusted/ and prints the command that puts it back"
  fi
else
  ok "no autopilot state in this project yet"
fi
if [ -d "$cfgdir/autopilot-untrusted" ] && [ ! -L "$cfgdir/autopilot-untrusted" ]; then
  nq=0; for x in "$cfgdir/autopilot-untrusted"/*; do [ -d "$x" ] && [ -n "$(ls -A "$x" 2>/dev/null)" ] && nq=$((nq + 1)); done
  [ "$nq" -gt 0 ] && ok "$nq folder(s) of state set aside in $cfgdir/autopilot-untrusted (old logs moved out of projects, unread; put one back by hand or delete it when you no longer need it)"
fi
[ -e "$root/.claude/autopilot.on" ] && warn "a v1 flag .claude/autopilot.on is left over" "the next \"enable autopilot\" migrates it; or delete it"

# --- Python 3 (needed by the start for the settings edits: status line + block cap; without it no limit data) --------------
# A Windows Store stub fails when run, so each candidate is probed like the start script does. With no Python and no limit
# data at all the limits are unenforced: a problem. With limit data already there (set up by hand) it is a warning.
pyok=""
for c in python3 python py; do
  pa=""; [ "$c" = py ] && pa="-3"   # the Windows launcher needs -3 to pick Python 3
  command -v "$c" >/dev/null 2>&1 || continue
  # shellcheck disable=SC2086
  "$c" $pa -I -c 'import json, sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1 && { pyok="$c"; [ -z "$pa" ] || pyok="$c $pa"; break; }
done
if [ -n "$pyok" ]; then ok "python 3 found ($pyok): autopilot's start can register the status line and set the block cap"
else
  pyfix="install Python 3.9+ from python.org (Windows: also turn off the Microsoft Store python alias if it shadows it), or brew/apt install python3; then run /autopilot:doctor again (or edit settings by hand, see the start's tell lines)"
  # Decide from what is registered, as the start does: status line ours (slok) or limit data under 30 min old = the limits
  # still work; block cap set (capsrc) = no short run. Both = nothing to report beyond this ok line.
  hf=0; [ -n "$(find "$cfgdir/autopilot-usage" -maxdepth 0 -mmin -30 2>/dev/null)" ] && hf=1
  nopy="no working Python 3: autopilot's start cannot edit settings, and the run receipt is skipped"
  if { [ "$slok" = 1 ] || [ "$hf" = 1 ]; } && [ -n "$capsrc" ]; then
    ok "$nopy; the status line and block cap are already set, so nothing needs editing"
  elif [ "$slok" = 1 ] || [ "$hf" = 1 ]; then
    warn "$nopy; the status line is registered or limit data is arriving (the limits work), but the block cap is not set (a run may end after about 8 rounds)" "fix: $pyfix"
  else
    capsmsg=""; [ -n "$capsrc" ] || capsmsg=" and the block cap is not raised (a run may end after about 8 rounds)"
    fail "no working Python 3 and the status line is not registered (no fresh limit data): the subscription limits (five_hour_limit, weekly_limit) are NOT enforced${capsmsg}" "$pyfix"
  fi
fi

# --- autopilot.conf -------------------------------------------------------------------------------------------------
stale=30; isov=branch; signv=auto; deliverv=local   # isov: the isolation the hook applies; signv: sign= as the start script reads it; deliverv: deliver= (pr or local)
conf="$cfgdir/autopilot.conf"
# hooknum <value> -> HN: the number the Stop hook reads from a value (autopilot-stop.sh: n="${raw%%[.,]*}"; n="${n//[!0-9]/}",
# then digits(): at most 12 digits, leading zeros dropped); empty = no number, the default applies. "70%", "07 0", "-5", "7x" -> 70, 70, 5, 7.
hooknum() {
  HN="${1%%[.,]*}"; HN="${HN//[!0-9]/}"; HN="${HN:0:12}"
  if [ -n "$HN" ]; then HN="${HN#"${HN%%[!0]*}"}"; HN="${HN:-0}"; fi
}
# confcheck <label>: checks settings lines on stdin (autopilot.conf, or the keys autopilot takes from the family
# profile) and reports each problem with that label; sets stale and isov as the hook will read them.
confcheck() {
  local lbl="$1" lw="${2:-line}"
  sched=""; i=0; seen=" "; bad0=$fails; warn0=$warns; redigits='^[0-9]+$'; refrac='^[0-9]*$'
  while [ "$i" -lt 500 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; [ "$i" = 1 ] && ln="${ln#"$bom"}"
    ln="${ln%%#*}"; t="${ln#"${ln%%[![:space:]]*}"}"; t="${t%"${t##*[![:space:]]}"}"; [ -z "$t" ] && continue
    case "$ln" in *=*) ;; *) fail "$lbl $lw $i is not key=value: \"${t:0:60}\"" "write it as key=value (# starts a comment) or delete it"; continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"
    v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
    if [ "$k" = schedule ]; then [ -z "$v" ] || sched="$sched$v$nl"; continue; fi   # many lines are allowed; checked below by the schedule library
    case "$seen" in *" $k "*) warn "$lbl $lw $i sets $k again: the first value wins, this one is ignored" "delete one of them"; continue ;; esac
    seen="$seen$k "
    case "$k" in
      five_hour_limit|weekly_limit|idle_limit|stale_minutes)
        hooknum "$v"   # the hook's own rule: integer part before ./, , every non-digit dropped, leading zeros dropped
        if [ -z "$HN" ]; then
          def=70; [ "$k" = idle_limit ] && def=3; [ "$k" = stale_minutes ] && def=30
          fail "$lbl $lw $i: $k=\"$v\" is not a number, so the default ($def) is used" "write a whole number, e.g. $k=$def (0 disables the rule)"
        else
          [ "$HN" = "$v" ] || warn "$lbl $lw $i: $k=$v is read as $HN$([ "$HN" = 0 ] && [ "$k" != stale_minutes ] && echo " (0 turns the rule off)")" "write a whole number"
          [ "$k" = stale_minutes ] && stale=$((10#${HN:0:9}))
        fi ;;
      weekly_free_days)
        w="${v//,/ }"
        case "$w" in
          *[!0-9\ ]*) fail "$lbl $lw $i: weekly_free_days=\"$v\" is not a list of weekday numbers, so the default (7 = Sunday) is used" "use numbers 1 = Mon … 7 = Sun separated by spaces, e.g. weekly_free_days=6 7 (empty = no free days)" ;;
          *) for x in $w; do case "$x" in [1-7]) ;; *) warn "$lbl $lw $i: weekly_free_days has \"$x\", which is no weekday (1 = Mon … 7 = Sun)" "remove it"; break ;; esac; done ;;
        esac ;;
      lang)
        lc="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
        case "$lc" in en|ru|zh-cn|zh|es|pt-br|pt|de|fr|it|ja|ko|tr|pl|uk|'') ;;
          *) warn "$lbl $lw $i: lang=$v is not a known label language, so English is used" "one of: en ru zh-CN es pt-BR de fr it ja ko tr pl uk" ;;
        esac ;;
      sign)
        lc="$(printf '%s' "${v//[[:space:]]/}" | tr 'A-Z' 'a-z')"
        case "$lc" in auto|always|never) [ "$signv" = auto ] && signv="$lc" ;; '') ;;
          *) warn "$lbl $lw $i: sign=$v is not auto, always or never, so auto is used" "sign=auto (the default) signs the run's commits only when your key signs without a person; always = sign as your git config says even if the key waits for you; never = the run's commits are never signed" ;;
        esac ;;
      isolation)
        lc="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
        case "$lc" in worktree) isov=worktree ;; branch|'') ;;
          *) warn "$lbl $lw $i: isolation=$v is neither worktree nor branch, so branch is used" "isolation=worktree runs autopilot in its own git worktree next to the project; isolation=branch (the default) works in the project folder" ;;
        esac ;;
      five_hour_action)
        lc="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
        case "$lc" in pause|off) ;;
          *) warn "$lbl $lw $i: five_hour_action=$v is neither pause nor off, so off is used" "five_hour_action=off (the default) switches autopilot off at the 5-hour threshold; pause keeps it on and waits for the window reset" ;;
        esac ;;
      pace_keepwarm)   # the Stop hook's rule (#58): on or 1 switches keep-warm on, any other value counts as off
        lc="$(printf '%s' "${v//[[:space:]]/}" | tr 'A-Z' 'a-z')"
        case "$lc" in on|off|0|1) ;;
          *) warn "$lbl $lw $i: pace_keepwarm=$v is neither on nor off, so off is used" "pace_keepwarm=on bridges a pacing pause of over an hour with short wake-ups 55 minutes apart, so the prompt cache stays warm; off (the default) wakes once at the resume time" ;;
        esac ;;
      pace)   # the Stop hook's rule: off or 0 switches pacing off, any other value counts as on (ADR 0006)
        lc="$(printf '%s' "${v//[[:space:]]/}" | tr 'A-Z' 'a-z')"
        case "$lc" in on|off|0) ;;
          *) warn "$lbl $lw $i: pace=$v is neither on nor off, so on is used" "pace=on (the default) spreads usage over the 5-hour window and the week (a note when ahead of pace, a pause when far ahead); pace=off switches pacing off" ;;
        esac ;;
      taint)   # read as the taint guard and autopilot-deliver.sh read it: every space dropped ("o n" is on)
        lc="$(printf '%s' "${v//[[:space:]]/}" | tr 'A-Z' 'a-z')"
        case "$lc" in on|off|1|0|yes|no|true|false|'') ;;
          *) warn "$lbl $lw $i: taint=$v is neither on nor off, so off is used" "taint=on asks you to confirm sensitive actions (settings, hooks, CI files, git push, uploads, ssh) after the session read web pages or screen text; taint=off (the default) never asks" ;;
        esac ;;
      deliver)   # read as autopilot-deliver.sh reads it: every space dropped ("p r" is pr)
        lc="$(printf '%s' "${v//[[:space:]]/}" | tr 'A-Z' 'a-z')"
        case "$lc" in pr) deliverv=pr ;; local|'') ;;
          *) warn "$lbl $lw $i: deliver=$v is neither pr nor local, so local is used" "deliver=local (the default) leaves the run's commits on its branch; deliver=pr pushes only that branch at the end and opens a draft pull request (needs gh, logged in, and a GitHub origin)" ;;
        esac ;;
      denial_breaker)
        lc="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
        case "$lc" in on|off|1|0|yes|no|true|false|'') ;;
          *) warn "$lbl $lw $i: denial_breaker=$v is neither on nor off, so off is used" "denial_breaker=on adds one sentence to a guard's deny after 3 denials in a row for the same reason or 20 in a run (stop retrying, park the item); off (the default) only counts them" ;;
        esac ;;
      lanes)
        if [[ $v =~ $redigits ]] && [ "$((10#$v))" -ge 1 ] && [ "$((10#$v))" -le 6 ]; then :
        else warn "$lbl $lw $i: lanes=$v is not a number from 1 to 6, so 3 is used" "lanes=3 (the default) is how many helper agents autopilot may run at once (1-6; 1 = one at a time); it is advice for the model, the hook does not enforce it" ; fi ;;
      loop_nudge)
        lc="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
        case "$lc" in on|off|1|0|yes|no|true|false|'') ;;
          *) warn "$lbl $lw $i: loop_nudge=$v is neither on nor off, so off is used" "loop_nudge=on lets the loop detector tell the model when it repeats the same tool call (8 and 16 times in its last 20 calls); off (the default) only records it for the review packet" ;;
        esac ;;
      flight_recorder)
        case "$v" in 0|1) ;;
          *) warn "$lbl $lw $i: flight_recorder=$v is neither 0 nor 1" "flight_recorder=1 (the default) records one line per stop in .claude/autopilot/flight.jsonl for tools/replay.py; 0 switches it off" ;;
        esac ;;
      daily_budget)
        hooknum "$v"
        if [ -z "$HN" ]; then fail "$lbl $lw $i: daily_budget=\"$v\" is not a number, so the budget is off" "write the points of the weekly limit per day, e.g. daily_budget=7 (0 = off)"
        elif [ "$HN" != "$v" ]; then warn "$lbl $lw $i: daily_budget=$v is read as $HN" "write a whole number"; fi ;;
      agents_inflight|agent_depth)   # read by the agent guard (autopilot-agent-guard.sh) with the Stop hook's number rule
        def=12; [ "$k" = agent_depth ] && def=2
        hooknum "$v"
        if [ -z "$HN" ]; then warn "$lbl $lw $i: $k=\"$v\" is not a number, so the default ($def) is used" "write a whole number, e.g. $k=$def (0 switches the cap off)"
        elif [ "$HN" != "$v" ]; then warn "$lbl $lw $i: $k=$v is read as $HN$([ "$HN" = 0 ] && echo " (0 switches the cap off)")" "write a whole number"; fi ;;
      start_record)   # the Stop hook's rule (#85): off or 0 switches the start record check off, any other value counts as on
        case "${v//[[:space:]]/}" in [Oo][Ff][Ff]|0) warn "$lbl $lw $i: start_record=off: a run is held without the user's start record" "start_record=on (the default) holds a plugin run only when a prompt of the user's own in that session named autopilot, so a flag the model writes on its own is not held" ;; esac ;;
      spend_limit_usd|spend_per_hour_usd)   # read by the Stop hook as dollars and cents (#87); 0 = off
        case "${v//[[:space:]]/}" in
          ''|*[!0-9.,\$]*|*[.,]*[.,]*) warn "$lbl $lw $i: $k=\"$v\" is not an amount in dollars, so the cap is off" "write dollars, e.g. $k=20 or $k=7.50 (0 = off)" ;;
        esac ;;
      block_cap_set_by_autopilot) ;;
      *) warn "$lbl $lw $i: unknown key \"$k\" is ignored (a typo?)" "known keys: five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes sign pace pace_keepwarm deliver denial_breaker loop_nudge agents_inflight agent_depth spend_limit_usd spend_per_hour_usd start_record" ;;
    esac
  done
  if [ -n "$sched" ]; then
    slib="${BASH_SOURCE[0]%/*}/autopilot-schedule.sh"
    if [ -f "$slib" ]; then
      # shellcheck source=autopilot-schedule.sh
      . "$slib"; snow="${EPOCHSECONDS:-}"; [ -n "$snow" ] || snow="$(date +%s)"
      sched_pick "$snow" 0
      [ -z "$SCH_BAD" ] || fail "$lbl: $SCH_BAD, so the Stop hook switches autopilot OFF at its next stop (a schedule line is never skipped or guessed: that could loosen your limits)" "fix or delete that schedule= line (grammar: "Limits as a schedule" in docs/guide.md); check with: bash $slib --show $conf"
    else warn "$lbl has schedule= lines but autopilot-schedule.sh is not next to the doctor, so they are not checked here" "reinstall the plugin"; fi
  fi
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
if [ -f "$conf" ]; then
  bad0=$fails; warn0=$warns
  confcheck autopilot.conf < "$conf"
  [ "$fails" = "$bad0" ] && [ "$warns" = "$warn0" ] && ok "autopilot.conf parses cleanly"
else
  ok "no autopilot.conf (defaults: 70% limits, Sunday free, idle_limit 3, stale_minutes 30)"
fi
# the keys autopilot takes from the family profile ([autopilot] in vobank.conf, where autopilot.conf has none): the same checks
pkeys="$(confcat "$cfgdir" "$conf" only)"
[ -z "$pkeys" ] || confcheck "vobank.conf [autopilot]" "taken key" <<< "$pkeys"
# deliver=pr: what autopilot-deliver.sh needs at the end of a run, from delivery's own checks (its --check mode: origin,
# the repository's config, gh installed and logged in, GitHub reachable; read-only; two steps can be slow (gh auth
# status, then one API call), each stopped after 15 s plus up to 2 s, so the doctor waits at most about 34 s here),
# so the doctor can never promise a pull request that delivery would refuse
if [ "$deliverv" = pr ]; then
  dsh="${BASH_SOURCE[0]%/*}/autopilot-deliver.sh"
  if [ ! -f "$dsh" ]; then
    warn "deliver=pr but autopilot-deliver.sh is not next to the doctor, so delivery could not be checked" "reinstall the plugin"
  else
    dck="$("${BASH:-bash}" "$dsh" --check "$root" 2>/dev/null | tr -d '\r' | grep -m 1 '^deliver: check: ')"
    case "$dck" in
      "deliver: check: ok: "*) ok "deliver=pr: origin is ${dck#deliver: check: ok: } on GitHub and gh is logged in (delivery's own checks pass; each run's commits are checked at its end)" ;;
      "deliver: check: gh: "*) fail "deliver=pr but runs end without a pull request: ${dck#deliver: check: gh: }" "fix that in your own terminal (gh auth login, the network), or set deliver=local" ;;
      "deliver: check: repo: "*) warn "deliver=pr but runs here end without a pull request: ${dck#deliver: check: repo: }" "delivery opens pull requests only for a GitHub origin with a plain address and no push-rerouting config in the repository (docs/guide.md, Deliver a run as a draft pull request)" ;;
      *) warn "deliver=pr but delivery's own check gave no answer, so it could not be checked" "run: bash $dsh --check \"$root\"" ;;
    esac
  fi
fi

# --- the run: orphaned flag -----------------------------------------------------------------------------------------
run=0; { [ -f "$log" ] || [ -f "$flag" ]; } && [ "$foreign" = 0 ] && run=1
if [ "$foreign" = 0 ] && [ -f "$flag" ] && [ ! -L "$flag" ]; then
  owner=""; deadline=""; fmode=""; i=0   # only session=, until= and mode= are read: the nonce is private to the run's session
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in
      session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
      until=*)   deadline="${ln#until=}" ;;
      mode=*)    fmode="${ln#mode=}"; fmode="${fmode//[[:space:]]/}" ;;
    esac
  done < "$flag"
  case "$owner" in *[!A-Za-z0-9_-]*) owner="" ;; esac
  deadline="${deadline%%[.,]*}"; deadline="${deadline//[!0-9]/}"; deadline="${deadline:0:12}"
  past=""; [ -n "$deadline" ] && [ "$now" -ge $((10#$deadline)) ] && past=" (its deadline has passed)"
  orphanfix="say \"enable autopilot\" to take the run over, /autopilot:stop to end it with a summary, or delete $flag"
  what="flag"
  if [ "$fmode" = task ]; then
    what="task flag"
    orphanfix="its task cannot be continued from another session: start a new /autopilot:task (it replaces this task) or delete $flag"
  fi
  # Alive although its session has been quiet for a while: a run paused by the 5-hour limit (five_hour_action=pause:
  # .paused = "<window reset> <threshold>", the reset still ahead and at most 5 hours away, as the hook reads it — the run
  # resumes by itself after the reset), or a task waiting for its user (status=waiting/blocked in task.md, or a pending
  # confirmation; not ended; the wait began under 12 hours ago — then the hooks end it as abandoned).
  hhmm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
  idle=""; pf="$d/.paused"; reep='^[0-9]{1,12}$'
  if [ "$fmode" != task ] && [ -f "$pf" ] && [ ! -L "$pf" ]; then
    pa=""; pb=""; read -r pa pb < "$pf" 2>/dev/null || :
    if [[ $pa =~ $reep ]] && [[ $pb =~ $reep ]] && [ $((10#$pa)) -gt "$now" ] && [ $((10#$pa)) -le $((now + 18000)) ]; then
      idle="paused by the 5-hour limit until $(hhmm $((10#$pa))) (it resumes by itself after the window resets)"
    fi
  fi
  # ... or paused for pacing (ADR 0006: .pace = "<resume> <cause> ...", the resume still ahead and at most 5 hours away)
  pf="$d/.pace"
  if [ -z "$idle" ] && [ "$fmode" != task ] && [ -f "$pf" ] && [ ! -L "$pf" ]; then
    pa=""; read -r pa _ < "$pf" 2>/dev/null || :
    if [[ $pa =~ $reep ]] && [ $((10#$pa)) -gt "$now" ] && [ $((10#$pa)) -le $((now + 18000)) ]; then
      idle="paused for pacing until $(hhmm $((10#$pa))) (it resumes by itself)"
    fi
  fi
  tlib="${BASH_SOURCE[0]%/*}/autopilot-task-lib.sh"
  if [ "$fmode" = task ] && [ -f "$tlib" ]; then
    # shellcheck source=autopilot-task-lib.sh
    . "$tlib"; tk_read "$d/task.md"
    twait=0; case "$t_status" in waiting|blocked) twait=1 ;; esac
    [ -f "$d/task-pending" ] && [ ! -L "$d/task-pending" ] && twait=1
    tend=""; twat=0; i=0
    if [ -f "$d/task-state" ] && [ ! -L "$d/task-state" ]; then
      while [ "$i" -lt 30 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
        i=$((i + 1)); ln="${ln%"$cr"}"
        case "$ln" in ended=*) tend="${ln#ended=}" ;; wait_at=*) tk_digits "${ln#wait_at=}"; twat="${R:-0}" ;; esac
      done < "$d/task-state"
    fi
    if [ "$twait" = 1 ] && [ -z "$tend" ]; then
      if [ "$twat" -gt 0 ]; then
        [ "$twat" -le "$now" ] && [ $((now - twat)) -le 43200 ] && idle="a task waiting for its user since $(hhmm "$twat") (after 12 hours of waiting it ends as abandoned)"
      elif [ -n "$(find "$d/task.md" -mmin -720 2>/dev/null)" ]; then
        idle="a task waiting for its user (after 12 hours of waiting it ends as abandoned)"
      fi
    fi
  fi
  if [ -n "$owner" ]; then
    # the way back into the run's own session (the user runs it; the doctor never resumes or stops anything)
    resume="claude --resume $owner (run in $root) continues it in its own session"
    orphanfix="$resume; or $orphanfix"
    if [ "$stale" = 0 ]; then
      ok "autopilot is on, owned by session $owner (stale_minutes=0: a run never counts as abandoned)$past"
    elif [ -n "$(find "$cfgdir/projects" -name "$owner.jsonl" -mmin "-$stale" 2>/dev/null | head -n 1)" ]; then
      ok "autopilot is on, owned by live session $owner$past"
      [ -n "$past" ] && warn "the run's deadline has passed" "the hook switches it off at that session's next stop"
    elif [ -n "$idle" ]; then
      ok "autopilot is on, owned by session $owner: $idle — not orphaned$past (if that session was closed: $resume)"
    elif [ -z "$(find "$cfgdir/projects" -name "$owner.jsonl" 2>/dev/null | head -n 1)" ]; then
      # no transcript at all: the owner is not a session of this config folder (another CLAUDE_CONFIG_DIR, or gone)
      fail "orphaned $what: the owner session $owner has no transcript under $cfgdir/projects (another config folder, or the session is gone)$past" "$orphanfix"
    else
      fail "orphaned $what: the owner session $owner has written nothing for over $stale min (crashed, closed or /clear)$past" "$orphanfix"
    fi
  else
    if [ -f "$log" ] && [ -n "$(find "$log" -mmin "-$stale" 2>/dev/null)" ]; then
      warn "autopilot is on but no session has claimed the flag yet" "normal for a run that has just started; the hook binds it to the session that wrote it"
    elif [ -n "$idle" ]; then
      ok "autopilot is on, not claimed by a session yet: $idle — not orphaned$past"
    else
      fail "orphaned $what without an owner session, and the log has not changed for over $stale min$past" "$orphanfix"
    fi
  fi
fi

# --- pacing (docs/adr/0006-pace-usage-over-windows.md): how the Stop hook would judge the usage now ------------------
# >>> pacewin
# Pacing (docs/adr/0006-pace-usage-over-windows.md): how far one window's usage runs ahead of an even spend that reaches the
# pacing budget at the reset. Integer arithmetic, builtins only (no fork); reads $now.
# pacewin <five|week> <used, tenths of a point> <reset epoch> <cap %, 0 = none> <1 = crossing the cap ends the run>
#         <relax span s before the reset, 0 = none> [<latest resume epoch, 0 = none: the deadline>]
# -> PW_LV   0 = not judged (window unknown, in the floor at its start, or in the relax span), 1 = on pace, 2 = ahead,
#            3 = far ahead (a pause of 10 min or more)
#    PW_L / PW_EL  the window's length and elapsed seconds; PW_B10  the pacing budget in tenths of a point
#    PW_LEAD seconds ahead of the clock; PW_RES  the resume epoch (levels 2-3 when far ahead by the lead, else 0);
#    PW_CAP=1  the resume epoch was capped (by the reset, the deadline or now + 5 h): not yet back on pace then
pacewin() {
  local L=18000 tol=600 flo=900 U="$2" R="$3" C="$4" rx="$6" left el b a res
  if [ "$1" = week ]; then L=604800; tol=3600; flo=28800; fi
  PW_LV=0; PW_L=$L; PW_EL=0; PW_B10=1000; PW_LEAD=0; PW_RES=0; PW_CAP=0
  left=$((R - now))
  { [ "$left" -gt 0 ] && [ "$left" -le $((L + tol)) ]; } || return 0   # a reset in the past or too far ahead: no window
  [ "$rx" -gt 0 ] && [ "$left" -le "$rx" ] && return 0                   # relaxation near the reset
  el=$((L - left)); [ "$el" -lt 0 ] && el=0; PW_EL=$el
  [ "$el" -ge "$flo" ] || return 0                                       # the floor: noise at the start of a window
  if [ "$C" -le 0 ]; then b=1000; elif [ "$5" = 1 ]; then b=$((C * 50 / 6)); else b=$((C * 10)); fi   # 5/6: see the ADR
  [ "$b" -gt 0 ] || b=1
  PW_B10=$b; PW_LEAD=$((U * L / b - el)); a=$((L / 10))
  if [ "$PW_LEAD" -le "$a" ]; then PW_LV=1; return 0; fi
  PW_LV=2
  [ "$PW_LEAD" -gt $((L / 5)) ] || return 0
  res=$((now + PW_LEAD - a))                                             # back on pace if spending stops
  [ "$res" -le $((R - rx)) ] || res=$((R - rx))
  [ "${7:-0}" -gt 0 ] && [ "$res" -gt "$7" ] && res="$7"
  [ "$res" -le $((now + 18000)) ] || res=$((now + 18000))                # a long pause is taken in chunks of 5 h at most
  [ "$res" = $((now + PW_LEAD - a)) ] || PW_CAP=1
  PW_RES=$res
  [ $((res - now)) -lt 600 ] || PW_LV=3                                  # a pause under 10 min is not worth a turn
  return 0
}
# <<< pacewin
phm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
# the settings as the hook reads them (the first value of a key wins; the schedule's caps through --show)
pacev=on; p5l=70; pwl=70; pfa=off; pdb=0; pfree=" 7 "; pseen=" "; pexp=0
while IFS= read -r ln || [ -n "$ln" ]; do
  ln="${ln#"$bom"}"; ln="${ln%"$cr"}"; ln="${ln%%#*}"; case "$ln" in *=*) ;; *) continue ;; esac
  k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"; [ "$k" = schedule ] && continue
  case "$pseen" in *" $k "*) continue ;; esac
  pseen="$pseen$k "; hooknum "$v"
  case "$k" in
    pace)             case "${v//[[:space:]]/}" in [Oo][Ff][Ff]|0) pacev=off ;; esac ;;
    five_hour_limit)  [ -n "$HN" ] && p5l="${HN:0:9}" ;;
    weekly_limit)     [ -n "$HN" ] && pwl="${HN:0:9}" ;;
    five_hour_action) case "${v//[[:space:]]/}" in [Pp][Aa][Uu][Ss][Ee]) pfa=pause ;; esac ;;
    daily_budget)     [ -n "$HN" ] && pdb="${HN:0:9}" ;;
    weekly_free_days) v="${v//,/ }"; v="${v//[[:space:]]/ }"; case "$v" in *[!0-9\ ]*) ;; *) pfree=" $v " ;; esac ;;
  esac
done < <(confcat "$cfgdir" "$conf")
pnop=""; slib="${BASH_SOURCE[0]%/*}/autopilot-schedule.sh"
if [ "$pacev" = on ] && [ -f "$slib" ] && pshow="$(bash "$slib" --show "$conf" 2>/dev/null)"; then
  while IFS= read -r ln; do
    case "$ln" in five_limit=*) hooknum "${ln#*=}"; [ -n "$HN" ] && p5l="$HN" ;; week_limit=*) hooknum "${ln#*=}"; [ -n "$HN" ] && pwl="$HN" ;;
      pace=off) pnop=1 ;; week_explicit=1) pexp=1 ;; esac
  done <<< "$pshow"
fi
# pct <percent as written> -> R: tenths of a point ("" when it is no percentage)
ptenths() { R=""; local re='^([0-9]{1,3})(\.([0-9]))?[0-9]*$'; [[ $1 =~ $re ]] && R=$((10#${BASH_REMATCH[1]} * 10 + 10#${BASH_REMATCH[3]:-0})); }
if [ "$pacev" = off ]; then ok "pacing: off (pace=off)"
elif [ -n "$pnop" ]; then ok "pacing: off for now (a schedule rule with nopace, burn or only matches)"
else
  pfp=""; pfr=0; pwp=""; pwr=0; pupd=""
  if [ -f "$u" ] && [ ! -L "$u" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      ln="${ln%"$cr"}"; v="${ln#*=}"; v="${v//[[:space:]]/}"
      case "$ln" in five_pct=*) pfp="$v" ;; week_pct=*) pwp="$v" ;; five_reset=*) hooknum "$v"; pfr="${HN:-0}" ;; week_reset=*) hooknum "$v"; pwr="${HN:-0}" ;; updated=*) hooknum "$v"; pupd="$HN" ;; esac
    done < "$u"
  fi
  if [ -z "$pupd" ] || [ $((now - pupd)) -gt 900 ] || [ $((pupd - now)) -gt 300 ]; then ok "pacing waits for fresh limit data"
  else
    pline=""; pl=("not judged (start of the window, near its reset, or no window)" "on pace" "ahead" "far ahead")
    ptenths "$pfp"
    if [ -n "$R" ]; then
      pe=0; prx=1800; if [ "$p5l" -gt 0 ] && [ "$pfa" = off ]; then pe=1; prx=0; fi
      pacewin five "$R" "$pfr" "$p5l" "$pe" "$prx"
      pline="5-hour $((R / 10))% at $((PW_EL * 100 / PW_L))% of the window (budget $((PW_B10 / 10))%): ${pl[$PW_LV]}"
    fi
    ptenths "$pwp"
    if [ -n "$R" ]; then
      pwhy=""
      [ "$pdb" -gt 0 ] && pwhy="daily_budget=$pdb paces it"
      # the plugin's Stop hook counts the unlock only with the start script's run record of the user's yes-yes-yes (#47)
      if [ -f "$d/unlocked" ] && [ ! -L "$d/unlocked" ]; then
        if ls "$cfgdir/autopilot-unlockreq"/run.* >/dev/null 2>&1; then pwhy="unlocked"; else pline="${pline:+$pline; }an unlocked file without the user's yes-yes-yes record (the plugin's Stop hook ignores it)"; fi
      fi
      if [ -z "$pwhy" ] && [ "$pexp" = 0 ]; then case "$pfree" in *" $(date +%u) "*) pwhy="a free day" ;; esac; fi
      if [ -n "$pwhy" ]; then pline="${pline:+$pline; }week: not paced ($pwhy)"
      else
        pe=0; prx=86400; [ "$pwl" -gt 0 ] && pe=1; [ "$pexp" = 1 ] && prx=0
        pacewin week "$R" "$pwr" "$pwl" "$pe" "$prx"
        pline="${pline:+$pline; }week $((R / 10))% at $((PW_EL * 100 / PW_L))% (budget $((PW_B10 / 10))%): ${pl[$PW_LV]}"
      fi
    fi
    ok "pacing: on — ${pline:-no usable figures in $u}"
  fi
fi
# a pace-paused run, and the user's word lifting pacing (the owner session's record, written by the prompt hook)
pf="$d/.pace"
if [ "$foreign" = 0 ] && [ -f "$pf" ] && [ ! -L "$pf" ]; then
  pa=""; read -r pa _ < "$pf" 2>/dev/null || :; hooknum "$pa"
  [ -n "$HN" ] && [ "$HN" -gt "$now" ] && [ "$HN" -le $((now + 18000)) ] && ok "paused for pacing until $(phm "$HN") (resumes by itself)"
fi
if [ -n "${owner:-}" ]; then
  po="$cfgdir/autopilot-pace-override/$owner"
  if [ -f "$po" ] && [ ! -L "$po" ] && [ ! -L "${po%/*}" ]; then
    pw_=""; pu_=""; while IFS= read -r -n 64 ln || [ -n "$ln" ]; do ln="${ln%"$cr"}"; case "$ln" in window=*) pw_="${ln#window=}" ;; until=*) hooknum "${ln#until=}"; pu_="$HN" ;; esac; done < "$po"
    if [ -n "$pu_" ] && [ "$pu_" -gt "$now" ]; then
      case "$pw_" in five) ok "pacing lifted by your word for the 5-hour window until $(phm "$pu_")" ;; week) ok "pacing lifted by your word for the week (both windows) until $(phm "$pu_")" ;; esac
    fi
  fi
fi

# --- log size: the log is read again on every round, so each extra kilobyte is paid for over and over --------------
if [ "$foreign" = 0 ] && [ -f "$log" ] && [ ! -L "$log" ]; then
  lb="$(wc -c < "$log" 2>/dev/null | tr -dc '0-9')"
  if [ -n "$lb" ] && [ "$lb" -gt 12288 ]; then
    warn "the log is $((lb / 1024)) KB (keep it under ~8 KB): it is re-read every round and costs tokens each time" "move old Done items and settled decisions to archive.md next to the log (bash scripts/autopilot-log-trim.sh does it); one or two lines per entry"
  fi
fi

# --- isolation=worktree: the run's own worktree, recorded in .claude/autopilot/worktree --------------------------------
q() {   # q <s> -> stdout: s single-quoted for a POSIX shell (' becomes '\''), for the commands a fix prints
  local s="$1" a="'" r=""
  while :; do
    case "$s" in *"$a"*) r="$r${s%%"$a"*}$a\\$a$a"; s="${s#*"$a"}" ;; *) printf '%s' "$a$r$s$a"; return ;; esac
  done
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
rec="$d/worktree"; runf="$d/run"
if [ "$foreign" = 0 ]; then runid "$d"; else rtag=""; rmode=""; wt=""; wbr=""; wbase=""; wfrom=""; hasrec=0; wlive=0; fi
runbr=""; [ -n "$rtag" ] && runbr="autopilot/${rtag#autopilot-start-}"   # the run's own branch (named as a pair with its tag)
# Whose record is it? The run file decides — the rule of the Stop hook, the report and the skills (shared runid):
# autopilot.conf is global and may have changed since the run started. Without a run file (a run started before run
# files existed) the record counts under isolation=worktree only.
wmine=0
if [ -n "$rmode" ]; then [ "$wlive" = 1 ] && wmine=1
elif [ "$hasrec" = 1 ] && [ "$isov" = worktree ]; then wmine=1; fi
mode="${rmode:-$isov}"
if [ "$rstale" = 2 ]; then
  warn "$runf (tag=${stag:-?}, mode=$smode) is stamped for a flag, but no stopped= line confirms that the stop flow ended that run: the report and the skills ignore it (this warning is only advice, nothing is wrong with a branch-only run)" "if that run is finished, append stopped=<its flag= stamp> to $runf (the stop flow and the hook's own switch-off do it while the flag exists); otherwise ignore it"
fi
if [ "$rstale" = 1 ]; then
  warn "$runf (tag=${stag:-?}, mode=$smode) was written for an earlier flag, not for the run that is on: the hook, the report and the skills ignore it" "the run's start step 4 was skipped or not finished: write $runf for this run — tag=autopilot-start-<the start tag of this run's branch>, mode=branch (or worktree), flag=<the last 6 characters of the nonce= in $flag>"
fi
if [ "$rmode" = worktree ] && [ "$wlive" = 0 ] && [ -f "$flag" ]; then
  # The run that is on started in its own worktree, but the record does not name it: the hook has nowhere to send it.
  if [ "$hasrec" = 1 ]; then what="names another run (base=${wbase:-none})"; else what="is missing"; fi
  fail "the run that is on started in its own worktree ($runf: tag=${rtag:-?}, mode=worktree), but its record $rec $what: the Stop hook has no worktree to send it to (it never falls back to your checkout)" \
    "find the run's worktree with git worktree list${runbr:+ (on branch $runbr)} and write its worktree=<path>, branch=${runbr:-autopilot/...} and base=${rtag:-autopilot-start-...} lines into $rec; or stop the run (/autopilot:stop)"
  wbr="$runbr"   # the run's commits are on its branch
elif [ "$hasrec" = 1 ]; then
  gitok=0; [ "$hasgit" = 1 ] && [ -n "$top" ] && [ "${top#!}" = "$top" ] && gitok=1
  # The helper's own decision (shared wtrestore, compared by a test): finished = the folder is gone and the helper would
  # not restore it — its branch is merged with commits, or gone. A run whose folder was lost before its first commit is
  # not finished (the helper re-attaches it).
  hasbr=0; merged_=0; restore=0
  [ -n "$wbr" ] && [ "$gitok" = 1 ] && wtrestore "$wbr" "$wfrom" "$wbase"
  wfin=0; [ -n "$wt" ] && [ ! -d "$wt" ] && [ "$restore" = 0 ] && wfin=1
  arch="mv $(q "$rec") $(q "$rec.done-$(date +%Y%m%d-%H%M%S)")"
  done_fix="the next \"enable autopilot\" with isolation=worktree archives this record as worktree.done-<time> (nothing is deleted) and makes a new worktree"
  # A record is never to be moved while a run is on, nor while its run is not finished.
  if [ -f "$flag" ]; then
    fixrec="stop the run first (/autopilot:stop), then put the run's worktree path in the worktree= line (git worktree list shows it on its autopilot/... branch)"
  else
    fixrec="put the run's worktree path in the worktree= line (git worktree list shows it on its autopilot/... branch); only if that run is finished (its branch merged or discarded), archive the record instead: $arch"
  fi
  if [ "$wmine" = 0 ]; then
    # A leftover of an earlier run: ignored by the hook, the report and the skills. Archiving is advised only for a
    # finished run, and never while a run is on.
    if [ "$wfin" = 1 ]; then
      if [ -f "$flag" ]; then ok "isolation: $mode (an earlier worktree run's record, $rec, is ignored: its worktree is gone and its branch merged or gone)"
      else ok "isolation: $mode (an earlier worktree run's record, $rec, is ignored: to archive it, $arch)"; fi
    else
      ok "isolation: $mode (an earlier worktree run's record, $rec, is ignored; that run is not finished — ${wbr:-its branch} is not merged yet or its worktree ${wt:-?} is still there: review it, then merge or discard it)"
    fi
    wbr=""   # nor is its branch the run's below
  elif [ -z "$wt" ]; then
    warn "$rec has no worktree= line: the run's worktree is unknown" "$fixrec"
  elif [ ! -d "$wt" ]; then
    if [ "$restore" = 1 ]; then
      warn "the run's worktree $wt (recorded in $rec) is missing; its branch $wbr still holds the run's commits$( [ -f "$flag" ] && echo ': the Stop hook tells the run so and never falls back to your checkout')" "restore it with the start step's worktree helper (the next \"enable autopilot\" runs it; or: git worktree add -f $(q "$wt") $(q "$wbr"))"
    elif [ -f "$flag" ] && [ "$rmode" = worktree ]; then
      warn "the run that is on has no worktree: $wt (recorded in $rec) is gone and its branch ${wbr:-?} $( [ "$hasbr" = 1 ] && echo merged || echo gone)" "stop the run (/autopilot:stop); $done_fix"
    else
      ok "isolation: the previous run is finished (its worktree $wt is gone, its branch ${wbr:-?} $( [ "$hasbr" = 1 ] && echo merged || echo gone)); $done_fix"
    fi
  elif [ "$wt" -ef "$root" ]; then
    warn "$wt (recorded in $rec) is your own checkout, not the run's worktree" "$fixrec"
  elif ! wtvalid "$wt" "$wbr" "$root"; then
    if [ "$W" = head ]; then
      warn "the run's worktree $wt (recorded in $rec) is there, but HEAD there is not on the run's branch $wbr (another branch or a detached HEAD is checked out)" "check the branch out there again: cd $(q "$wt") && git switch $(q "$wbr") (commit or stash what is in progress there first)"
    else
      warn "$wt (recorded in $rec) is not a git worktree of this project with the recorded branch ${wbr:-(none: no autopilot/... branch= line)} checked out (another repository's, or another branch's, worktree?)" "$fixrec"
    fi
  else
    ok "isolation: the run works in worktree $wt${wbr:+ (branch $wbr)}; your checkout stays yours"
  fi
fi
# Information only: a run keeps the mode it started with, whatever autopilot.conf says now.
if [ -f "$flag" ] && [ "$rmode" = worktree ] && [ "$isov" != worktree ]; then
  warn "autopilot.conf no longer says isolation=worktree, but the run that is on started in its own worktree: it stays there until it stops (the Stop hook follows the run, not the setting); the setting applies from the next run" "nothing to do for this run; to keep isolation for later runs, put isolation=worktree back in $conf"
fi

# --- git ------------------------------------------------------------------------------------------------------------
if [ "$hasgit" = 0 ]; then
  warn "git is not installed: no branch, no commits, no rollback point" "install git; autopilot then works on an autopilot/... branch and tags autopilot-start-... for one-step rollback"
elif [ -z "$top" ]; then
  if [ "$run" = 1 ]; then
    warn "a run exists here but the project is not a git repository: it has no rollback point" "the next \"enable autopilot\" runs git init (local only) and commits the current state first"
  else
    warn "not a git repository yet" "autopilot runs git init (local only) at start and commits the current state, so everything can be rolled back"
  fi
elif [ "$top" = "!home" ] || [ "$top" = "!root" ]; then
  warn "the enclosing git repository is at the $( [ "$top" = '!home' ] && echo 'home directory' || echo 'filesystem root' ): autopilot will not branch, commit or reset in it" "work in a project folder of its own (git init there) to get a rollback point"
else
  br="$(git_ symbolic-ref --short -q HEAD 2>/dev/null)"; [ -n "$br" ] || br="detached HEAD"
  case "$br" in *[[:cntrl:]]*) br="(branch name with control characters)" ;; esac
  href=HEAD   # isolation=worktree: the run's commits are on its own branch, not on what this checkout has out
  if [ -n "$wbr" ] && git_ show-ref --verify -q "refs/heads/$wbr" 2>/dev/null; then href="refs/heads/$wbr"; br="$wbr (the run's worktree branch)"; fi
  if [ "$run" = 1 ]; then
    # The run's own start tag (its run file) when it is there; else the newest start tag on the branch.
    tag=""; rtok=0; [ -n "$rtag" ] && git_ show-ref --verify -q "refs/tags/$rtag" 2>/dev/null && rtok=1
    if [ "$rtok" = 1 ]; then git_ merge-base --is-ancestor "refs/tags/$rtag" "$href" 2>/dev/null && tag="$rtag"
    else tag="$(git_ tag -l 'autopilot-start-*' --merged "$href" 2>/dev/null | newest)"; fi
    if [ "$rtok" = 1 ] && [ -z "$tag" ]; then
      warn "git: branch $br does not contain the run's start tag $rtag (from $runf)" "switch back to the run's branch${runbr:+ ($runbr)} before continuing or rolling back: git switch ${runbr:-autopilot/...}"
    elif [ -n "$tag" ]; then
      nc="$(git_ rev-list --count "$tag..$href" 2>/dev/null)"
      if [ -n "$runbr" ] && [ "$href" = HEAD ] && [ "$br" != "$runbr" ]; then
        ok "git: branch $br; the run file's start tag $tag (the run's branch $runbr) is reachable from it, but this checkout is not on that branch (${nc:-?} commits since)"
      else
        ok "git: branch $br, rollback tag $tag (${nc:-?} commits since)"
      fi
    else
      any="$(git_ tag -l 'autopilot-start-*' 2>/dev/null | newest)"
      if [ -n "$any" ]; then
        warn "git: branch $br does not contain the run's rollback tag ($any is on another branch)" "switch back to the run's autopilot/... branch (git switch) before continuing or rolling back"
      else
        fail "git: a run exists but there is no autopilot-start-* tag: nothing to roll back to in one step" "tag the last commit before the run: git -c tag.gpgsign=false tag autopilot-start-YYYYMMDD-HHMM <commit> (see git log)"
      fi
    fi
  else
    ok "git: repository at $top, branch $br"
  fi
  # HEAD is on an autopilot/<ts> branch with a start tag newer than the run file's: the run file is an earlier run's.
  if [ "$run" = 1 ] && [ "$href" = HEAD ] && [ -n "${rtag}${stag}" ]; then
    case "$br" in autopilot/*)
      hts="${br#autopilot/}"; rts="${rtag:-$stag}"; rts="${rts#autopilot-start-}"
      if [ "$hts" != "$rts" ] && [[ "$hts" > "$rts" ]] && git_ show-ref --verify -q "refs/tags/autopilot-start-$hts" 2>/dev/null; then
        warn "git: HEAD is on $br, whose start tag autopilot-start-$hts is newer than the run file's tag autopilot-start-$rts ($runf): the run file is an earlier run's" "write $runf for this run: tag=autopilot-start-$hts, mode=branch, flag=<the last 6 characters of the nonce= in $flag>"
      fi ;;
    esac
  fi
  if [ -d "$d" ] && [ "$foreign" = 0 ] && ! git_ check-ignore -q .claude/autopilot/log.md 2>/dev/null; then
    ex="$(git_ rev-parse --git-path info/exclude 2>/dev/null)"
    warn "git does not ignore .claude/autopilot/: the run's state could be committed by accident" "add the line .claude/autopilot/ (from the repository root) to ${ex:-.git/info/exclude}"
  fi
  if [ -d "$root/.autopilot" ] && [ "$foreign" = 0 ] && ! git_ check-ignore -q .autopilot/log.md 2>/dev/null; then
    ex="$(git_ rev-parse --git-path info/exclude 2>/dev/null)"
    warn "git does not ignore .autopilot/ (the run's log and stop file, #93): they could be committed by accident" "add the line .autopilot/ (from the repository root) to ${ex:-.git/info/exclude}"
  fi
fi


# --- commit signing: would the run's first commit wait for a person? (autopilot-sign.sh, the start's own check) ----
if [ "$hasgit" = 1 ] && [ -f "$here/autopilot-sign.sh" ]; then
  sres="$(bash "$here/autopilot-sign.sh" --setting "$signv" "$root" 2>/dev/null)"
  sdec="$(printf '%s\n' "$sres" | sed -n 's/^sign=//p')"; srea="$(printf '%s\n' "$sres" | sed -n 's/^reason=//p')"
  case "$sdec" in
    none) ok "commit signing: off in your git config, nothing to wait for" ;;
    on)   if [ "$signv" = always ]; then warn "commit signing: sign=always: ${srea}" "a key that asks waits for you at every commit of the run; sign=auto (the default) makes the run's commits unsigned instead"
          else ok "commit signing: ${srea}; the run's commits will be signed"; fi ;;
    off)  warn "commit signing: ${srea}: the run's commits will NOT be signed (sign=$signv)" "autopilot commits with git -c commit.gpgsign=false and never changes your git config; sign them when you merge (a signed squash merge, or git rebase --exec \"git commit --amend --no-edit -S\" <start tag>), or cache the passphrase / use a key that signs without a person" ;;
  esac
fi

# --- family (--family): the rest of the Vobank family around the plugin ----------------------------------------------
if [ "$family" = 1 ]; then
  printf '\nfamily (fresh-web, arms, remote, wake; read-only)\n'
  # AUTOPILOT_DOCTOR_OS is a test hook (tests/run.sh sets it to fake the OS name instead of uname -s); not a user setting.
  fos="${AUTOPILOT_DOCTOR_OS:-$(uname -s 2>/dev/null)}"
  case "$fos" in MINGW*|MSYS*|CYGWIN*|Windows*) fwin=1 ;; *) fwin=0 ;; esac
  # sane <s>: s for printing; a string with control characters (it came from a file or a command) is replaced, never echoed
  sane() { case "$1" in *[[:cntrl:]]*) R="(text with control characters)" ;; *) R="$1" ;; esac; }

  # 1. old v1 hooks: a hooks entry in settings that runs an autopilot-*.sh script (the plugin registers its own, so
  #    next to the plugin that is a double hook). A script file that nothing registers does nothing and is not reported.
  v1=""; v1where=""
  for F in "$FU" "$FP" "$FL"; do
    case "$F" in "$FU") sf="$usr" ;; "$FP") sf="$prj" ;; *) sf="$loc" ;; esac
    while IFS="$tab" read -r p v; do
      case "$p" in /hooks/*) ;; *) continue ;; esac
      case "$v" in *autopilot-*.sh*) ;; *) continue ;; esac
      v="${v##*autopilot-}"; v="autopilot-${v%%.sh*}.sh"
      case "$v" in autopilot-statusline.sh|autopilot-statusline-orig.sh) continue ;; esac
      sane "$v"; case "$v1" in *"$R"*) continue ;; esac
      v1="$v1${v1:+, }$R"; sane "$sf"; v1where="${v1where:-$R}"
    done <<< "$F"
  done
  if [ -z "$v1" ]; then ok "no old v1 hook registered in settings"
  elif [ "$plugin" = 1 ]; then
    warn "old v1 hook registered in $v1where ($v1) next to the plugin: it would run the hooks twice" "fix: remove that hooks entry (the plugin registers its own hooks)"
  else
    ok "v1 hook registered in settings ($v1): the standalone install (no plugin to double it)"
  fi

  # 3. Python >= 3.9 (remote, fresh-web, arms; autopilot's start itself works with any Python 3, see the check above).
  #    A Windows Store stub fails when run, so each candidate is probed.
  pyv=""; pyany=""
  for c in python3 python py; do
    command -v "$c" >/dev/null 2>&1 || continue
    a=""; [ "$c" = py ] && a="-3"
    # shellcheck disable=SC2086
    v="$("$c" $a -I -c 'import sys; print("%d.%d" % sys.version_info[:2]); sys.exit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null)"; rc=$?
    case "$v" in 3.*) ;; *) continue ;; esac
    [ -n "$pyany" ] || pyany="$v ($c${a:+ $a})"
    [ "$rc" = 0 ] && { pyv="$v ($c${a:+ $a})"; break; }
  done
  if [ -n "$pyv" ]; then ok "python $pyv (3.9 or newer, for remote, fresh-web and arms)"
  elif [ -n "$pyany" ]; then warn "python $pyany is older than 3.9: remote, fresh-web and arms need 3.9 or newer (autopilot's start itself works with it)" "fix: install Python 3.9+ from python.org, or brew/apt install python3"
  else warn "no Python 3 found: remote, fresh-web and arms need Python 3.9 or newer (the start's own Python check is reported above)" "fix: install Python 3.9+ from python.org (Windows: also turn off the Microsoft Store python alias if it shadows it), or brew/apt install python3"; fi

  # 4. a local Chrome or Edge for fresh-web's JavaScript rendering
  br=""
  for c in google-chrome google-chrome-stable chromium chromium-browser chrome microsoft-edge microsoft-edge-stable msedge; do
    p="$(command -v "$c" 2>/dev/null)" && [ -n "$p" ] && { br="$p"; break; }
  done
  if [ -z "$br" ]; then
    pf="${ProgramFiles:-${PROGRAMFILES:-}}"; pf86="$(printenv 'ProgramFiles(x86)' 2>/dev/null)"; la="${LOCALAPPDATA:-}"
    for p in "$pf/Google/Chrome/Application/chrome.exe" "$pf/Microsoft/Edge/Application/msedge.exe" \
             "$pf86/Google/Chrome/Application/chrome.exe" "$pf86/Microsoft/Edge/Application/msedge.exe" "$la/Google/Chrome/Application/chrome.exe" \
             "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"; do
      case "$p" in /Google*|/Microsoft*|"") continue ;; esac
      [ -f "$p" ] && { br="$p"; break; }
    done
  fi
  [ -n "$br" ] && ok "browser for fresh-web's JavaScript rendering: $br" \
    || warn "no Chrome, Chromium or Edge found: fresh-web cannot render JavaScript pages (plain pages still work)" "fix: install Google Chrome or Microsoft Edge (Windows has Edge built in: check it was not removed)"

  # 5. arms: Windows Sandbox, a read-only look. Needs Windows; the feature query may need admin, so the
  #    sandbox program itself is checked too (it is only installed when the feature is on). Nothing is enabled.
  if [ "$fwin" = 1 ]; then
    sbx="${SystemRoot:-${SYSTEMROOT:-/c/Windows}}/System32/WindowsSandbox.exe"; fs=""
    ps="$(command -v powershell.exe 2>/dev/null || command -v powershell 2>/dev/null || command -v pwsh 2>/dev/null)"
    tmo="$(command -v timeout 2>/dev/null)"
    # coreutils timeout only: Windows' own timeout.exe (a pause command) fails --version, then no time limit is used
    [ -z "$tmo" ] || "$tmo" --version >/dev/null 2>&1 || tmo=""
    if [ -n "$ps" ]; then
      fs="$(${tmo:+"$tmo" 15} "$ps" -NoProfile -NonInteractive -Command 'try { (Get-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -ErrorAction Stop).State } catch { "unknown" }' 2>/dev/null </dev/null | tr -d '\r' | head -1)"
    fi
    case "$fs" in
      Enabled) ok "arms: Windows Sandbox feature is enabled" ;;
      Disabled) warn "arms: the Windows Sandbox feature (Containers-DisposableClientVM) is disabled" "fix: in an administrator PowerShell: Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM (then restart; the doctor never does this itself)" ;;
      EnablePending|DisablePending) warn "arms: the Windows Sandbox feature is $fs" "a restart is needed to finish the change" ;;
      *) sane "${fs:-no answer}"
         if [ -f "$sbx" ]; then warn "arms: WindowsSandbox.exe present, state not confirmed (the feature query needs admin or failed: $R)" "if arms cannot start a sandbox: check \"Windows Sandbox\" in Windows Features"
         else warn "arms: Windows Sandbox not found (the feature query needs admin: $R; $sbx is missing)" "fix: turn on \"Windows Sandbox\" in Windows Features (Pro/Enterprise/Education only), then restart"; fi ;;
    esac
  else ok "arms: Windows Sandbox check skipped (not Windows)"; fi

  # 7. the family profile <config>/vobank.conf: which product sections set which keys (each product's own doctor shows
  #    what it took and why it ignored the rest). Read with builtins, bounded (64 KiB, 2000 lines); never a link.
  vb="$cfgdir/vobank.conf"
  case "$cfgdir" in /*|[A-Za-z]:[/\\]*|\\\\*|"~"|"~/"*) vrel=0 ;; *) vrel=1 ;; esac   # as the products' profile_path: UNC and ~ count
  case "$cfgdir" in "~"|"~/"*) vb="$HOME${cfgdir#"~"}/vobank.conf" ;; esac
  if [ "$vrel" = 1 ]; then warn "CLAUDE_CONFIG_DIR is a relative path ($cfgdir): autopilot, fresh-web and arms read no family profile" "fix: set CLAUDE_CONFIG_DIR to an absolute path"
  elif [ -L "$vb" ]; then warn "family profile $vb is a symbolic link: every product ignores it" "fix: make it a regular file"
  elif [ ! -f "$vb" ]; then ok "family profile: none ($vb is optional; environment variables and autopilot.conf work without it; a commented template: docs/vobank.conf.example in the autopilot repository)"
  elif [ "$(wc -c < "$vb" 2>/dev/null | tr -d ' ')" -gt 65536 ]; then warn "family profile $vb is larger than 64 KiB: every product ignores it" "fix: keep only the settings you need"
  else
    sec=""; pfw=""; par=""; pap=""; punk=""; pother=""; n=0; armsafe=" max_side settle_ms draw_cursor auto_screenshot world_start_timeout world_idle_stop_min sandbox_memory_mb "; armweak=""
    fwweak=""; psecret=""; pbad=""; insec=0; prevkey=0; ki=0
    while IFS= read -r ln || [ -n "$ln" ]; do
      n=$((n + 1)); [ "$n" -le 2000 ] || break
      ln="${ln%$'\r'}"; ln="${ln#$'\xef\xbb\xbf'}"
      pt="${ln#"${ln%%[![:space:]]*}"}"; pind=$(( ${#ln} - ${#pt} )); ln="$pt"
      case "$ln" in ""|"#"*|";"*) continue ;; esac   # blank and comment lines, indented or not
      [ "$prevkey" = 1 ] && [ "$pind" -gt "$ki" ] && continue   # indented deeper than its key: the value goes on, not a key
      case "$ln" in
        "["*) h="${ln%%[[:space:]][#;]*}"; case "$h" in "["?*"]"*) ;; *) pbad="${pbad:-line $n: a section header without ] or without a name}"; continue ;; esac   # configparser: comment out, then [name] up to the last ]
          insec=1; prevkey=0; ki=0
          sec="${h#[}"; sec="${sec%]*}"; sec="${sec#"${sec%%[![:space:]]*}"}"; sec="${sec%"${sec##*[![:space:]]}"}"   # any case, as the products read it
          case "$sec" in [Ff][Rr][Ee][Ss][Hh]-[Ww][Ee][Bb]) sec=fresh-web ;; [Aa][Rr][Mm][Ss]) sec=arms ;; [Aa][Uu][Tt][Oo][Pp][Ii][Ll][Oo][Tt]) sec=autopilot ;;
            *) sane "$sec"; pother="$pother${pother:+, }[$R]"; sec="" ;; esac; continue ;;
      esac
      k="${ln%%[=:]*}"; k="${k%"${k##*[![:space:]]}"}"
      if [ "$insec" = 0 ] || [ "$k" = "$ln" ]; then pbad="${pbad:-line $n: not a section header nor a key = value line}"; continue; fi
      [ -n "$k" ] || { pbad="${pbad:-line $n: a value without a key}"; continue; }
      prevkey=1; ki="$pind"
      case "$k" in *[!A-Za-z0-9_-]*|"") k="(odd key)" ;; *[A-Z]*) k="$(printf '%s' "$k" | tr 'A-Z' 'a-z')" ;; esac
      case "$k" in *key|*token|*secret|*password|*passwd) [ -n "$sec" ] && psecret="$psecret${psecret:+, }$k" ;; esac
      case "$sec" in
        fresh-web) pfw="$pfw${pfw:+, }$k"; case " allow_private robots flag_injection browser searxng_url " in *" $k "*) fwweak="$fwweak${fwweak:+, }$k" ;; esac ;;
        arms) par="$par${par:+, }$k"; case "$armsafe" in *" $k "*) ;; *) armweak="$armweak${armweak:+, }$k" ;; esac ;;
        autopilot) case " five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes sign pace pace_keepwarm deliver loop_nudge " in
            *" ${k//-/_} "*) ;; *) punk="$punk${punk:+, }$k" ;; esac ;;   # listed below from what autopilot actually takes
      esac
    done < "$vb"
    if [ -n "$pbad" ]; then
      warn "family profile $vb does not parse ($pbad): autopilot, fresh-web and arms ignore the whole file" "fix: every line is a [section] header, key = value, a comment (# or ;) or a continuation; check with: fresh-web doctor"
    else
      ok "family profile $vb: [fresh-web] ${pfw:-nothing}; [arms] ${par:-nothing} (each product's doctor shows what it took)"
    fi
    [ -z "$psecret" ] || warn "family profile has keys that look like secrets ($psecret): the products never take them" "fix: keep API keys and tokens in the environment, and delete them from $vb"
    [ -z "$fwweak" ] || warn "family profile sets fresh-web keys that can weaken safety: $fwweak" "check you want them: fresh-web takes them only from a file no other user can write (POSIX)"
    [ -z "$armweak" ] || warn "family profile sets arms keys that can weaken host safety: $armweak" "check you want them: arms takes them only from a file no other user can write (POSIX), and host control still needs Allow"
    [ -z "$punk" ] || warn "family profile [autopilot] has unknown keys: $punk (a typo? autopilot ignores them)" "known keys: five_hour_limit weekly_limit weekly_free_days idle_limit stale_minutes lang isolation flight_recorder daily_budget five_hour_action schedule taint lanes sign pace pace_keepwarm deliver loop_nudge"
    pap=""; while IFS= read -r ln; do [ -n "$ln" ] && pap="$pap${pap:+, }${ln%%=*}"; done <<< "$pkeys"
    [ -z "$pap" ] || warn "family profile sets autopilot keys: $pap (autopilot.conf wins for every key it sets; on Linux/macOS only from a file no other user can write)" "check you want them: they can change limits and guards (see $cfgdir/autopilot.conf for what wins)"
    [ -z "$pother" ] || warn "family profile has sections no product reads: $pother" "fix: use [autopilot], [fresh-web], [arms]"
  fi

  # 6. fresh-web and arms: configured where the user, not a repository, decides. MCP server names come from the user
  #    scope and this project's own entry in ~/.claude.json, plus .mcp.json servers the user enabled
  #    (enabledMcpjsonServers, or enableAllProjectMcpServers in the user's own files),
  #    minus disabledMcpServers and disabledMcpjsonServers; plugins count when enabled in settings AND listed in
  #    installed_plugins.json. Names are exact. Another project's servers and an unlisted .mcp.json never count.
  #    "Configured" is not "connected": nothing is started or contacted.
  cj="$cfgdir/.claude.json"; [ -f "$cj" ] || cj="$HOME/.claude.json"
  CJ="$(jflat "$cj")"; MJ="$(jflat "$root/.mcp.json")"; IP="$(jflat "$cfgdir/plugins/installed_plugins.json")"
  rks="$root"
  if command -v cygpath >/dev/null 2>&1; then
    rk="$(cygpath -m "$root" 2>/dev/null)"; [ -z "$rk" ] || rks="$rks
$rk"
    rk="$(cygpath -w "$root" 2>/dev/null)"; [ -z "$rk" ] || rks="$rks
${rk//\\/\\\\}"
  fi
  names=""; off=""; en=""; inst=""; pen=""; enall=0
  addname() { case "$1" in ''|*"|"*|*[[:cntrl:]]*|*[\*\?\[]*) ;; *) eval "$2=\"\$$2|\$1|\"" ;; esac; }
  while IFS="$tab" read -r p v; do
    case "$p" in
      /mcpServers/*) n="${p#/mcpServers/}"; addname "${n%%/*}" names ;;
      /projects/*)
        while IFS= read -r rk; do
          [ -n "$rk" ] || continue
          pre="/projects/$rk/"
          case "$p" in
            "$pre"mcpServers/*) n="${p#"$pre"mcpServers/}"; addname "${n%%/*}" names ;;
            "$pre"enabledMcpjsonServers/*) addname "$v" en ;;
            "$pre"disabledMcpServers/*|"$pre"disabledMcpjsonServers/*) addname "$v" off ;;
            "$pre"enableAllProjectMcpServers) [ "$v" = true ] && enall=1 ;;
          esac
        done <<< "$rks" ;;
    esac
  done <<< "$CJ"
  for t in U P L; do   # by file, not by content: identical user and repo files must still count as the user's
    case $t in U) F="$FU" ;; P) F="$FP" ;; *) F="$FL" ;; esac
    while IFS="$tab" read -r p v; do
      case "$p" in
        /disabledMcpServers/*|/disabledMcpjsonServers/*) addname "$v" off ;;
        # a repository's own settings (P) never approve its servers: only the user's files do
        /enabledMcpjsonServers/*) [ "$t" = P ] || addname "$v" en ;;
        /enableAllProjectMcpServers) [ "$t" = P ] || [ "$v" != true ] || enall=1 ;;
      esac
    done <<< "$F"
  done
  while IFS="$tab" read -r p v; do   # .mcp.json servers: only the enabled ones
    case "$p" in /mcpServers/*) n="${p#/mcpServers/}"; n="${n%%/*}"; if [ "$enall" = 1 ]; then addname "$n" names; else case "$en" in *"|$n|"*) addname "$n" names ;; esac; fi ;; esac
  done <<< "$MJ"
  while IFS="$tab" read -r p v; do case "$p" in /plugins/*@*) n="${p#/plugins/}"; addname "${n%%/*}" inst ;; esac; done <<< "$IP"
  for F in "$FL" "$FP" "$FU"; do   # the first settings file that mentions a plugin decides, as for autopilot itself
    while IFS="$tab" read -r p v; do
      case "$p" in
        /enabledPlugins/*@*) n="${p#/enabledPlugins/}"; case "$pen" in *"|$n=|"*|*"|$n!|"*) continue ;; esac
          if [ "$v" = true ]; then pen="$pen|$n=|"; else pen="$pen|$n!|"; fi ;;
      esac
    done <<< "$F"
  done
  famhas() {   # famhas <fresh-web|arms>: an enabled MCP server of exactly that name, or an enabled and installed plugin
    case "$names" in *"|$1|"*) case "$off" in *"|$1|"*) ;; *) return 0 ;; esac ;; esac
    local m
    while IFS= read -r m; do   # a line per plugin key: never word-split or globbed
      [ -n "$m" ] || continue
      case "$inst" in *"|$m|"*) return 0 ;; esac
    done <<< "$(printf '%s' "$pen" | tr '|' '\n' | sed -n "s/^\\($1@[^=!]*\\)=\$/\\1/p")"
    return 1
  }
  famhas fresh-web && ok "fresh-web: configured (not verified connected)" \
    || warn "fresh-web is not configured (no plugin, no MCP server): current web search and page reading are not available" "fix: claude plugin install fresh-web@vobank (optional)"
  famhas arms && ok "arms: configured (not verified connected)" \
    || warn "arms is not configured (no plugin, no MCP server): no screenshots, mouse or keyboard control" "fix: claude plugin install arms@vobank (optional)"
  # wake: a separate program (turn the PC on from anywhere); a plugin only. Check-in mode is set up when its file exists;
  # the file's content (topic, word) is never read or printed.
  if famhas wake; then
    if [ -f "${LOCALAPPDATA:-/nonexistent}/vobank-wake/checkin.json" ]; then ok "wake: check-in mode set up"
    else ok "wake: installed, not set up - /wake:setup"; fi
  else ok "wake (optional): turn this PC on from anywhere - claude plugin install wake@vobank"; fi
fi

echo
if [ "$fails" = 0 ]; then
  if [ "$warns" = 0 ]; then echo "All checks passed."; else echo "No problems ($warns warning(s))."; fi
  exit 0
fi
echo "$fails problem(s), $warns warning(s)."
exit 1
