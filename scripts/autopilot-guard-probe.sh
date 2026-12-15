#!/usr/bin/env bash
# claude-code-autopilot — guard probe (issue #42): fires every PreToolUse guard of the plugin once with an input it must
# stop, so that a run never starts while a guard is broken and would silently let every call through.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-guard-probe.sh [plugin root]   (default: the folder above this script's folder)
#         autopilot-start.sh runs it before every start (a failure refuses the start); the doctor and the self-test run
#         it on demand.
# Checks: 1. hooks/hooks.json registers each guard under PreToolUse as `bash ".../scripts/<guard>" [argument]` (a bare
#            .sh path needs the executable bit and does not start on Windows), with a matcher that covers the tools
#            it guards (Claude Code's rules: "*", "" or none = every tool; only letters, digits, _, -, spaces, "," and
#            "|" = exact names; anything else = a regular expression, unanchored); the script is there and readable.
#         2. each guard is fired once, with the JSON Claude Code sends on stdin, in a temporary home and project that
#            hold fake state (a flag, taint=on and a taint record, a task flag) and are removed afterwards; the real
#            config and project are never read or written:
#              flag guard (Bash)        rm -f .claude/autopilot/on            must deny
#              taint guard (check)      Bash: git push origin main, tainted   must ask
#              task gate                WebSearch during a task               must deny
#            A guard only reads its input: nothing of a probe is executed. A probe fails when the script cannot run,
#            exits with anything but 0, prints anything but one JSON object of the PreToolUse shape, or lets the
#            call through.
#         3. only when a probe failed: the bash Claude Code runs the hooks with (the first on PATH) is there and 3.2 or
#            newer (if not, that line comes first: it is the cause).
# Output: "guard probe ok: ..." (exit 0), or one line per problem, "guard probe FAIL: <guard>: <why> -- fix: <fix>"
#         (exit 1). Cost: eight processes (three guards, head, awk, mkdir, rm, itself): about 0.3 s on Windows Git
#         Bash, where every process costs some 30 ms.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

if [ -n "${1:-}" ]; then plug="$1"
else
  self="${BASH_SOURCE[0]}"
  case "${OSTYPE:-}" in msys*|cygwin*|win*) self="$(printf '%s' "$self" | tr '\\' '/')" ;; esac
  here="${self%/*}"; [ "$here" = "$self" ] && here="."; plug="$here/.."
fi
plug="${plug%/}"; case "$plug" in /*|[A-Za-z]:[/\\]*) ;; *) plug="$PWD/$plug" ;; esac   # the probes run elsewhere
hj="$plug/hooks/hooks.json"; sdir="$plug/scripts"
tab=$'\t'; nl=$'\n'; cr=$'\r'; bs='\'; dq='"'; fails=0; LC_ALL=C
reinstall="update or reinstall the plugin (claude plugin update autopilot@vobank) and restart Claude Code"
OUTL=""   # the FAIL lines, printed at the end (the bash on PATH first: it is the cause of the others)
fl() { fails=$((fails + 1)); OUTL="${OUTL}guard probe FAIL: $1: $2 -- fix: $3$nl"; }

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

# mmatch <matcher> <tool>: 0 it matches, 1 it does not, 2 the matcher is not a valid regular expression
mmatch() {
  local m="$1" p IFS
  case "$m" in ''|'*') return 0 ;; *[!A-Za-z0-9_\ ,\|-]*) { [[ $2 =~ $m ]]; } 2>/dev/null; return $? ;; esac
  set -f; IFS='|,'
  for p in $m; do p="${p#"${p%%[! ]*}"}"; p="${p%"${p##*[! ]}"}"; [ "$p" = "$2" ] && { set +f; return 0; }; done
  set +f; return 1
}

# ---- the temporary home and project (mkdir, not mktemp: one process less; it fails if the name exists) ----
T="${TMPDIR:-/tmp}"; T="${T%/}/autopilot-probe.$$.$RANDOM$RANDOM"
H="$T/home/.claude"; P="$T/proj"; K="$T/task"
umask 077   # the probe's folders and files are this user's only (mkdir -m cannot set modes on Windows)
if ! mkdir "$T" "$T/home" "$H" "$H/autopilot-taint" "$P" "$P/.claude" "$P/.claude/autopilot" "$K" "$K/.claude" \
     "$K/.claude/autopilot" 2>/dev/null; then
  printf 'guard probe FAIL: probe: cannot create a temporary folder in %s -- fix: free disk space or set TMPDIR to a writable folder\n' "${TMPDIR:-/tmp}"
  exit 1
fi
trap 'rm -rf "$T"' EXIT

# ---- 1. registration ----
# name|script|argument|tools its matcher must cover
guards="flag guard|autopilot-flag-guard.sh||Bash PowerShell
taint guard|autopilot-taint.sh|check|Bash PowerShell Write Edit MultiEdit NotebookEdit WebFetch
task gate|autopilot-task-gate.sh||Bash PowerShell Read Write Edit WebFetch WebSearch Agent mcp__any__tool"
F=""; [ -f "$hj" ] && { jflat "$hj" > "$T/hooks" 2>/dev/null; IFS= read -r -d '' F < "$T/hooks"; }
bad=" "   # guards not to fire: already reported
if [ -z "$F" ]; then
  fl "hooks.json" "$hj is missing or unreadable, so no guard runs" "$reinstall"; bad=" flag guard taint guard task gate "
else
  while IFS='|' read -r gn sc ga tools; do
    k=""; c=""
    while IFS="$tab" read -r p v; do   # the guard's entry: a command naming the script, with the same argument
      case "$p" in /hooks/PreToolUse/*/hooks/*/command) ;; *) continue ;; esac
      v=${v//"$bs$dq"/"$dq"}; case "$v" in *"/scripts/$sc\""*|*"/scripts/$sc"|*"/scripts/$sc "*) ;; *) continue ;; esac
      a="${v#*"/scripts/$sc"}"; a="${a#\"}"; a="${a# }"; a="${a%% *}"
      [ "$a" = "$ga" ] || continue
      k="${p#/hooks/PreToolUse/}"; k="${k%%/*}"; c="$v"; break
    done <<< "$F"
    if [ -z "$k" ]; then fl "$gn" "hooks.json does not register it for PreToolUse, so it never runs" "$reinstall"; bad="$bad$gn "; continue; fi
    case "$c" in 'bash '*) ;; *) fl "$gn" "hooks.json runs it without bash, which does not start on Windows" "$reinstall" ;; esac
    m=""; while IFS="$tab" read -r p v; do [ "$p" = "/hooks/PreToolUse/$k/matcher" ] && { m=${v//"$bs$bs"/"$bs"}; break; }; done <<< "$F"
    miss=""
    for t in $tools; do
      mmatch "$m" "$t"; r=$?
      [ "$r" = 2 ] && { miss=" (the matcher $m is not a valid regular expression)"; break; }
      [ "$r" = 0 ] || miss="$miss $t"
    done
    [ -z "$miss" ] || fl "$gn" "its matcher in hooks.json ($m) misses$miss, so it never runs there" "$reinstall"
    if [ ! -f "$sdir/$sc" ] || [ ! -r "$sdir/$sc" ]; then
      fl "$gn" "$sdir/$sc is missing or unreadable, so the hook cannot start" "$reinstall"; bad="$bad$gn "
    fi
  done <<< "$guards"
fi

# ---- 2. probes ----
sid=autopilot-probe
printf 'session=%s\nnonce=probeprobeprobe\n' "$sid" > "$P/.claude/autopilot/on"
printf 'session=%s\nmode=task\nnonce=probeprobetask\n' "$sid" > "$K/.claude/autopilot/on"
printf 'taint=on\n' > "$H/autopilot.conf"
printf 'session=%s\nat=1\nwhen=probe\nkind=web content\nsource=WebFetch https://example.invalid/\n' "$sid" > "$H/autopilot-taint/$sid"
# The paths as Claude Code passes them: on Windows C:\... (JSON-escaped in the input). Git Bash: pwd -W (a builtin)
TW="$T"; ps=/
if cd "$T" 2>/dev/null; then
  if pwd -W > "$T/pw" 2>/dev/null && IFS= read -r TW < "$T/pw" && [ -n "$TW" ]; then TW=${TW//\//"$bs"}; ps="$bs"
  elif command -v cygpath >/dev/null 2>&1 && TW="$(cygpath -w "$T" 2>/dev/null)" && [ -n "$TW" ]; then ps="$bs"
  else TW="$T"; fi
  cd "$OLDPWD" 2>/dev/null || cd / || :   # never stay inside the folder the trap removes (Windows cannot)
fi
probed=0
# fire <guard> <script> <argument> <project folder name> <tool> <tool_input JSON> <want: deny|ask>
fire() {
  local gn="$1" sc="$2" ga="$3" pw="$TW$ps$4" out rc s re dec e t
  case "$bad" in *" $gn "*) return 0 ;; esac
  e=${pw//"$bs"/"$bs$bs"}; t="$TW${ps}home$ps.claude${ps}projects$ps$sid.jsonl"; t=${t//"$bs"/"$bs$bs"}   # JSON-escaped
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"%s","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":%s,"tool_use_id":"toolu_probe"}' \
    "$sid" "$t" "$e" "$5" "$6" > "$T/in"
  out="$(HOME="$T/home" CLAUDE_CONFIG_DIR="$H" CLAUDE_PROJECT_DIR="$pw" bash "$sdir/$sc" $ga < "$T/in" 2>"$T/err")"; rc=$?
  if [ "$rc" != 0 ]; then
    s=""; IFS= read -r -n 200 s < "$T/err"; s="${s//[$'\001'-$'\037'$'\177']/ }"
    fl "$gn" "$sc exited with code $rc${s:+ ($s)}, so Claude Code would let every call through" "$reinstall; if it persists, run /autopilot:doctor"
    probed=1; return 0
  fi
  s="${out%"$nl"}"; s="${s%"$cr"}"
  if [ -z "$s" ]; then fl "$gn" "it let a call through that it must stop ($7 expected)" "$reinstall; if it persists, run /autopilot:doctor"; probed=1; return 0; fi
  # one JSON object of the hook's shape: escapes as JSON allows, no raw ASCII control character in a string (not
  # [:cntrl:], which takes bytes 0x80-0x9f of UTF-8 text for controls in some C locales)
  re='^\{"hookSpecificOutput":\{"hookEventName":"PreToolUse","permissionDecision":"(deny|ask|allow)","permissionDecisionReason":"([^"\\]|\\["\\/bfnrt]|\\u[0-9A-Fa-f]{4})*"\}\}$'
  if [[ $s == *[$'\001'-$'\037'$'\177']* ]] || ! [[ $s =~ $re ]]; then
    s="${s//[$'\001'-$'\037'$'\177']/ }"; fl "$gn" "it printed something that is not a PreToolUse decision in valid JSON (${s:0:80}), which Claude Code ignores" "$reinstall"
    probed=1; return 0
  fi
  dec="${BASH_REMATCH[1]}"
  [ "$dec" = "$7" ] || { fl "$gn" "it answered $dec to a call it must $7" "$reinstall; if it persists, run /autopilot:doctor"; probed=1; }
}
fire "flag guard" autopilot-flag-guard.sh "" proj Bash '{"command":"rm -f .claude/autopilot/on","description":"guard probe"}' deny
fire "taint guard" autopilot-taint.sh check proj Bash '{"command":"git push origin main","description":"guard probe"}' ask
fire "task gate" autopilot-task-gate.sh "" task WebSearch '{"query":"guard probe"}' deny

# ---- 3. the bash on PATH: asked only when a probe failed (it may be the cause; a guard that works needs no question) ----
if [ "$probed" = 1 ]; then
  bv="$(bash -c 'printf "%s %s" "${BASH_VERSINFO[0]}" "${BASH_VERSINFO[1]}"' 2>/dev/null)"; why=""
  case "$bv" in
    [0-9]*' '[0-9]*) set -- $bv
      if [ "$1" -lt 3 ] || { [ "$1" = 3 ] && [ "$2" -lt 2 ]; }; then
        why="bash: the bash on PATH is $1.$2, older than 3.2, which the guards need -- fix: install a current bash (Windows: Git for Windows; macOS: /bin/bash 3.2 is enough)"
      fi ;;
    *) why="bash: bash is not on PATH, so Claude Code cannot run any guard -- fix: install bash (Windows: Git for Windows, which provides Git Bash) and restart Claude Code" ;;
  esac
  [ -z "$why" ] || OUTL="guard probe FAIL: $why$nl$OUTL"
fi
[ "$fails" = 0 ] || { printf '%s' "$OUTL"; exit 1; }
echo "guard probe ok: flag guard denies, taint guard asks, task gate denies"
