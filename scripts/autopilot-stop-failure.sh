#!/usr/bin/env bash
# claude-code-autopilot — StopFailure hook: record a turn that ended on an API error (issue #33).
# https://github.com/Vobank/claude-code-autopilot
#
# Claude Code runs StopFailure INSTEAD of Stop when a turn ends on an API error (rate_limit, server_error,
# authentication_failed, billing_error, …; https://code.claude.com/docs/en/hooks). Its output and exit code are ignored:
# it cannot continue the session. Before this hook such a run just went quiet: no Stop round, no flight line, nothing on
# the phone or the panel (seen: "3 patterns broke when I ran Claude Code unattended for 7 days", mjmirza, dev.to).
# What it does, only in the session that owns a live run (the flag's session= is this session; never through a link):
#   - writes .claude/autopilot/api-error ("at=<epoch>", "error=<kind>", "details=<short text>"): the status line shows
#     "autopilot: stalled (API error)" while it exists; the Stop hook removes it at the next stop it sees and tells the
#     model the previous turn was cut;
#   - appends one line to log.md the first time (not again while the marker exists), so the phone app and the panel,
#     which show the log, say why the run went quiet;
#   - appends an "ev":"stopfailure" line to flight.jsonl (unless flight_recorder=0 is the user's choice: the line is
#     still cheap, so it is written whenever the recorder file exists or can be created).
# Never writes anything else, never prints, always exits 0. Bash 3.2+, no external programs except date on bash < 4.2.
LC_ALL=C
cr=$'\r'; bom=$'\xef\xbb\xbf'
input=""; IFS= read -r -d '' -n 65536 input || :   # bounded; Claude Code counts an unread stdin as a failed hook
cat >/dev/null 2>&1 || :
flat="${input//$'\n'/ }"
str() {   # str <key> -> R: the first string value of key (JSON-escaped text kept as is, bounded)
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"(([^\"\\\\]|\\\\.)*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  R="$v"
}
str session_id; sid="$R"
case "$sid" in ''|*[!A-Za-z0-9_-]*) exit 0 ;; esac
str error; kind="$R"
case "$kind" in ''|*[!a-z_]*) kind=unknown ;; esac
kind="${kind:0:40}"
str error_details; det="$R"
det="${det//\\\"/\'}"; det="${det//\\n/ }"; det="${det//\\/}"; det="${det//[[:cntrl:]]/ }"; det="${det//\"/\'}"
det="${det//[!\ -~]/}"; det="${det:0:160}"   # printable ASCII only: a cut never splits a character
str cwd; cwd="${R//\\\\//}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"; flag="$d/on"
{ [ -L "$root/.claude" ] || [ -L "$d" ] || [ -L "$flag" ] || [ ! -f "$flag" ]; } && exit 0
owner=""; i=0
while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"   # read as the Stop hook reads the flag (a BOM from a Windows editor)
  case "$ln" in session=*) owner="${ln#session=}"; break ;; esac
done < "$flag"
[ "$owner" = "$sid" ] || exit 0   # only the owner session's run (an unowned flag has no session to blame)

now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
case "$now" in ''|*[!0-9]*) exit 0 ;; esac
hm="$(printf '%(%H:%M)T' "$now" 2>/dev/null)" || hm=""
case "$hm" in [0-9][0-9]:[0-9][0-9]) ;; *) hm="$(date +%H:%M 2>/dev/null)" ;; esac

mk="$d/api-error"; first=1
[ -L "$mk" ] && exit 0
[ -f "$mk" ] && first=0
t="$d/.api-error.$$"
rm -f "$t" 2>/dev/null
{ printf 'at=%s\nerror=%s\ndetails=%s\n' "$now" "$kind" "$det" > "$t" && mv -f "$t" "$mk"; } 2>/dev/null || rm -f "$t" 2>/dev/null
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

logpath "$root"; log="$R"
if [ "$first" = 1 ] && [ -f "$log" ] && [ ! -L "$log" ]; then
  lang=en; i=0
  while [ "$i" -lt 40 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do   # the log's own language, from its headings
    i=$((i + 1)); case "$ln" in '# Цель'*|'# Планка'*|'# План'*|'# Сделано'*) lang=ru; break ;; esac
  done < "$log"
  if [ "$lang" = ru ]; then
    line="- ${hm} ⚠ Ход оборвался ошибкой API (${kind}${det:+: $det}); Stop-хук не сработал, прогон стоит до следующего сообщения пользователя."
  else
    line="- ${hm} ⚠ The turn ended on an API error (${kind}${det:+: $det}); no Stop hook ran, so the run waits for the user's next message."
  fi
  printf '\n%s\n' "$line" >> "$log" 2>/dev/null
fi

fl="$d/flight.jsonl"
if [ ! -L "$fl" ] && [ ! -d "$fl" ]; then
  printf '{"v":1,"t":%s,"ev":"stopfailure","error":"%s","details":"%s"}\n' "$now" "$kind" "$det" >> "$fl" 2>/dev/null
fi
exit 0
