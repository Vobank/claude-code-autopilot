#!/usr/bin/env bash
# claude-code-autopilot v2.3.2 — try: the "proof card", a 3-minute first-run check that turns "configured" into "works".
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-try.sh [--json] [--host-screenshot]
#         --json              machine-readable result instead of the card
#         --host-screenshot   arms: also take ONE screenshot of the real desktop (never done otherwise)
# Output: one card, a line per plugin: ✓ works, ✗ broken (with one "fix:" line), – not installed; total time.
# Exit:   0 every installed plugin works, 1 something installed does not, 2 bad usage.
# Checks: autopilot  the Stop hook and the status line, run in a temporary home by scripts/autopilot-selftest.sh
#                    (the script the standalone install embeds and calls in its step 4); the limit figures if known (<config>/autopilot-usage, read-only).
#         fresh-web  its MCP server over stdio (temporary cache): initialize, tools/list, ONE web_search (3 results);
#                    the backend that answered, the time; the only network use of this command.
#         arms       its MCP server: `doctor` (else `world_status`) only, read-only: sandbox, Docker, world state.
#                    Never world_start, never an input tool; the host desktop only with --host-screenshot.
#         panel, remote  read-only file checks (the remote server need not be running).
#         AUTOPILOT_TRY_PLUGIN_LIST (a file holding `claude plugin list --json` output) and AUTOPILOT_TRY_MAX_STEP (seconds)
#         are test hooks, not settings.
#         Plugins are found with `claude plugin list --json` (read-only), else <config>/plugins/installed_plugins.json.
# Limits: 120 s overall, a limit per step; every child process is killed with its tree on a timeout (taskkill /T /F on
#         Windows). Writes only inside a temporary directory it removes. <config> = $CLAUDE_CONFIG_DIR or ~/.claude.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows. fresh-web, arms and remote need Python 3.9+.

version=2.3.2
cr=$'\r'; tab=$'\t'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
json=0; host=0
for a in "$@"; do
  case "$a" in
    --json) json=1 ;;
    --host-screenshot) host=1 ;;
    *) echo "autopilot-try: unknown argument '$a' (usage: autopilot-try.sh [--json] [--host-screenshot])" >&2; exit 2 ;;
  esac
done
here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
helper="$here/autopilot-try.py"
work="$(mktemp -d 2>/dev/null)" || { echo "autopilot-try: cannot create a temporary directory" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT

nowms() { local t; t="$(date +%s%N 2>/dev/null)"; case "$t" in *[!0-9]*|'') R=$(( $(date +%s) * 1000 )) ;; *) [ "${#t}" -gt 14 ] && R=$((t / 1000000)) || R=$(( $(date +%s) * 1000 )) ;; esac; }
nowms; t0=$R
total=120   # seconds, hard
remaining() { nowms; R=$(( total - (R - t0) / 1000 )); }
secs() { local m="$1"; remaining; [ "$R" -lt "$m" ] && m="$R"; [ "$m" -gt 0 ] || m=0; R="$m"; }   # secs <max> -> R: min(max, time left)
sane() { printf '%s' "$1" | tr -d '\000-\010\013\014\016-\037\177' | tr '\n\t' '  '; }

# the results: names in order, then st_<n> (ok|fail|absent), dt_<n> detail, fx_<n> fix, ms_<n>, nt_<n> note
order="autopilot fresh-web arms panel remote"
setres() { eval "st_${1//-/_}=\$2; dt_${1//-/_}=\$3; fx_${1//-/_}=\$4; ms_${1//-/_}=\${5:-0}; nt_${1//-/_}=\${6:-}"; }
getres() { local k="${1//-/_}"; eval "S=\$st_$k; D=\$dt_$k; F=\$fx_$k; M=\$ms_$k; N=\$nt_$k"; }
parse_helper() {   # parse_helper <name> <helper output>
  local st="fail" dt="the check printed nothing" fx="" ms=0 nt="" k v
  while IFS="$tab" read -r k v; do
    v="${v%"$cr"}"
    case "$k" in status) st="$v" ;; detail) dt="$v" ;; fix) fx="$v" ;; ms) ms="$v" ;; note) nt="$v" ;; esac
  done <<< "$2"
  case "$ms" in *[!0-9]*|'') ms=0 ;; esac
  setres "$1" "$st" "$dt" "$fx" "$ms" "$nt"
}

# --- python 3.9+ (fresh-web, arms, remote and the plugin detection need it; a Windows Store stub fails when run) -----
py=""; pya=""
for c in python3 python py; do
  command -v "$c" >/dev/null 2>&1 || continue
  a=""; [ "$c" = py ] && a="-3"   # the Windows launcher needs -3 to pick Python 3
  # shellcheck disable=SC2086
  "$c" $a -I -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' >/dev/null 2>&1 && { py="$c"; pya="$a"; break; }
done
tmo="$(command -v timeout 2>/dev/null)"
[ -z "$tmo" ] || "$tmo" --version >/dev/null 2>&1 || tmo=""   # coreutils only: Windows' timeout.exe is a pause command

# --- 1. autopilot: Stop hook + status line, run by scripts/autopilot-selftest.sh in a temporary home ------------------
nowms; s0=$R
st="$here/autopilot-selftest.sh"
if [ ! -f "$st" ]; then
  setres autopilot fail "autopilot-selftest.sh is missing in $here" "reinstall the plugin: claude plugin install autopilot@vobank"
else
  secs 20; lim="$R"
  # GNU timeout runs the command in its own process group and kills the whole group on expiry (-k: SIGKILL after 2 s)
  sout="$(TMPDIR="$work" ${tmo:+"$tmo" -k 2 "$lim"} bash "$st" "$here" 2>&1 </dev/null)"; rc=$?
  case "$sout" in
    "selftest ok"*) setres autopilot ok "${sout#selftest ok: }" ;;
    "selftest FAIL"*) setres autopilot fail "$(sane "${sout#selftest FAIL: }")" "run /autopilot:doctor: it names the broken piece; reinstall the plugin if a script is missing" ;;
    *) if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then setres autopilot fail "the hook self-test did not finish within $lim s" "check that bash and git run normally on this machine (antivirus scanning?), then retry"
       else setres autopilot fail "the self-test printed no result: $(sane "${sout:0:120}")" "run /autopilot:doctor"; fi ;;
  esac
fi
# limit figures, if known (read-only): five_pct, week_pct, updated
lim_txt=""; u="$cfgdir/autopilot-usage"
if [ -f "$u" ]; then
  fp=""; wp=""; upd=""
  while IFS='=' read -r k v || [ -n "$k" ]; do v="${v%"$cr"}"; v="${v//[!0-9.]/}"; case "$k" in five_pct) fp="${v%%.*}" ;; week_pct) wp="${v%%.*}" ;; updated) upd="${v%%.*}" ;; esac; done < "$u"
  now="${EPOCHSECONDS:-$(date +%s)}"
  age=""; [ -n "$upd" ] && age=" (data $(( (now - upd) / 60 )) min old$([ $((now - upd)) -gt 900 ] && echo ", stale"))"
  [ -n "$fp$wp" ] && lim_txt="limits: 5h ${fp:-?}% · week ${wp:-?}%$age"
fi
[ -n "$lim_txt" ] || lim_txt="limits: not known yet (the status line writes them in a claude.ai Pro/Max session; API-key sessions get none)"
nowms; ms_autopilot=$((R - s0)); nt_autopilot="$lim_txt"

# --- 2..5. the family: found read-only, then each one checked ----------------------------------------------------------
fw=""; ar=""; pn=""; rm_=""
if [ -z "$py" ]; then
  for n in fresh-web arms panel remote; do setres "$n" absent "cannot tell: Python 3.9+ is needed to look for it" ""; done
  setres python fail "no Python 3.9 or newer found: fresh-web, arms and remote need it, and this card cannot find them without it" "install Python 3.9+ from python.org (Windows: also turn off the Microsoft Store python alias), then rerun"
  order="$order python"
else
  secs 30; dl="$R"
  found="$(${tmo:+"$tmo" -k 2 "$((dl + 5))"} "$py" ${pya:-} -I "$helper" discover 2>/dev/null </dev/null)"
  while IFS="$tab" read -r n p dis; do
    p="${p%"$cr"}"; dis="${dis%"$cr"}"
    [ -n "$n" ] || continue
    [ -z "$dis" ] || { setres "${n#autopilot-}" absent "installed but disabled" "" ; continue; }
    case "$n" in fresh-web) fw="$p" ;; arms) ar="$p" ;; autopilot-panel) pn="$p" ;; autopilot-remote) rm_="$p" ;; esac
  done <<< "$found"
  mcp_run() {   # mcp_run <name> <dir> <max secs> [extra]
    nowms; local s="$R" out m="$3"
    case "${AUTOPILOT_TRY_MAX_STEP:-}" in ''|*[!0-9]*) ;; *) m="$AUTOPILOT_TRY_MAX_STEP" ;; esac   # test hook: shorter step limit
    secs "$m"
    if [ "$R" -le 0 ]; then setres "$1" fail "skipped: the 120 s limit of the whole check was used up" "rerun $(basename "$0") for this plugin alone later"; return; fi
    out="$(${tmo:+"$tmo" -k 2 "$((R + 6))"} "$py" ${pya:-} -I "$helper" mcp "$1" "$2" "$R" $4 2>/dev/null </dev/null)"
    parse_helper "$1" "$out"; nowms; eval "ms_${1//-/_}=\$((R - s))"
  }
  if [ -n "$fw" ]; then mcp_run fresh-web "$fw" 45; elif [ -z "${st_fresh_web:-}" ]; then setres fresh-web absent "not installed" "claude plugin install fresh-web@vobank (optional: current web search)"; fi
  if [ -n "$ar" ]; then mcp_run arms "$ar" 30 "$([ "$host" = 1 ] && echo --host-screenshot)"; elif [ -z "${st_arms:-}" ]; then setres arms absent "not installed" "claude plugin install arms@vobank (optional: screenshots, mouse, keyboard)"; fi
  if [ -n "$pn" ]; then out="$("$py" ${pya:-} -I "$helper" files panel "$pn" 2>/dev/null </dev/null)"; parse_helper panel "$out"; elif [ -z "${st_panel:-}" ]; then setres panel absent "not installed" "claude plugin install autopilot-panel@vobank (optional: live panel)"; fi
  if [ -n "$rm_" ]; then out="$("$py" ${pya:-} -I "$helper" files remote "$rm_" 2>/dev/null </dev/null)"; parse_helper remote "$out"; elif [ -z "${st_remote:-}" ]; then setres remote absent "not installed" "claude plugin install autopilot-remote@vobank (optional: phone app)"; fi
fi
nowms; total_ms=$((R - t0))

# --- the card ----------------------------------------------------------------------------------------------------------
ok_n=0; bad_n=0; abs_n=0
for n in $order; do getres "$n"; case "$S" in ok) ok_n=$((ok_n + 1)) ;; fail) bad_n=$((bad_n + 1)) ;; *) abs_n=$((abs_n + 1)) ;; esac; done
tsec() { printf '%s.%s' "$(($1 / 1000))" "$(( ($1 % 1000) / 100 ))"; }

if [ "$json" = 1 ]; then
  jstr() { local s; s="$(sane "$1")"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '"%s"' "$s"; }
  printf '{"version":1,"ok":%s,"total_ms":%s,"plugins":{' "$([ "$bad_n" = 0 ] && echo true || echo false)" "$total_ms"
  first=1
  for n in $order; do
    getres "$n"; [ "$first" = 1 ] || printf ','; first=0
    case "$S" in ok) js=ok ;; fail) js=fail ;; *) js=absent ;; esac
    printf '"%s":{"status":"%s","detail":%s,"ms":%s' "$n" "$js" "$(jstr "$D")" "${M:-0}"
    [ "$js" = ok ] || printf ',"fix":%s' "$(jstr "$F")"
    [ -z "$N" ] || printf ',"note":%s' "$(jstr "$N")"
    printf '}'
  done
  printf '}}\n'
else
  gc=""; rc_=""; dc=""; zc=""
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then gc=$'\033[32m'; rc_=$'\033[31m'; dc=$'\033[90m'; zc=$'\033[0m'; fi
  printf 'autopilot try v%s — proof card\n' "$version"
  for n in $order; do
    getres "$n"
    case "$S" in
      ok)   printf '  %s✓%s %-10s %s (%s s)\n' "$gc" "$zc" "$n" "$(sane "$D")" "$(tsec "${M:-0}")"
            [ -z "$N" ] || printf '      %s\n' "$(sane "$N")" ;;
      fail) printf '  %s✗%s %-10s %s (%s s)\n      fix: %s\n' "$rc_" "$zc" "$n" "$(sane "$D")" "$(tsec "${M:-0}")" "$(sane "$F")" ;;
      *)    printf '  %s–%s %-10s %s%s\n' "$dc" "$zc" "$n" "$(sane "$D")" "$([ "$D" = "not installed" ] && [ -n "$F" ] && printf ' — %s' "$(sane "$F")")" ;;
    esac
  done
  printf '%s works, %s broken, %s not installed — %s s\n' "$ok_n" "$bad_n" "$abs_n" "$(tsec "$total_ms")"
fi
[ "$bad_n" = 0 ]
