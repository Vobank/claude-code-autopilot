#!/usr/bin/env bash
# claude-code-autopilot v2.0.0 — Stop hook: keeps Claude Code working while .claude/autopilot/on exists.
# https://github.com/Vobank/claude-code-autopilot
#
# Input:  Stop-hook JSON on stdin (session_id, transcript_path, cwd, ...). Missing or invalid stdin is tolerated.
# Output: nothing (let Claude stop) or {"decision":"block","reason":"..."} (keep working). Always exits 0.
# State:  <project>/.claude/autopilot/{on,log.md,.stamp,.idle,.progress,unlocked}; limits from
#         <config>/autopilot-usage; settings from <config>/autopilot.conf (<config> = $CLAUDE_CONFIG_DIR or ~/.claude).
#         Reads only these files and git metadata, never executes their content, never touches the network.

input=""
[ -t 0 ] || input="$(cat)"
flat="${input//$'\r'/}"; flat="${flat//$'\n'/}"
jstr() {   # jstr <key>: string value of a top-level-ish JSON key, Windows "\\" turned into "/"
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  printf '%s' "${v//\\\\//}"
}
sid="$(jstr session_id)"; tpath="$(jstr transcript_path)"; cwd="$(jstr cwd)"
case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac

cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"
flag="$d/on"; log="$d/log.md"; stamp="$d/.stamp"; idlef="$d/.idle"; progf="$d/.progress"; unl="$d/unlocked"

# A standalone copy (~/.claude/hooks) steps aside when the plugin is enabled anywhere: the plugin's hook does the job.
if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ]; then
  for s in "$cfgdir/settings.json" "$root/.claude/settings.json" "$root/.claude/settings.local.json"; do
    [ -f "$s" ] && tr -d '\r\n' < "$s" | grep -q '"autopilot@[^"]*"[[:space:]]*:[[:space:]]*true' && exit 0
  done
fi

if [ ! -f "$flag" ]; then
  rm -f "$stamp" "$idlef" "$progf" "$unl" 2>/dev/null
  exit 0
fi

# Flag format: key=value lines (session=<id>, until=<epoch>). Legacy v1: empty, or a bare deadline number.
flagtxt="$(cat "$flag" 2>/dev/null)"; flagtxt="${flagtxt//$'\r'/}"
owner=""; deadline=""; kv=0
while IFS= read -r ln; do
  case "$ln" in
    session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
    until=*)   deadline="${ln#until=}" ;;
  esac
  case "$ln" in *=*) kv=1 ;; esac
done <<< "$flagtxt"
[ "$kv" = 1 ] || deadline="$flagtxt"
deadline="$(printf '%s' "$deadline" | tr -dc '0-9' | cut -c1-12)"
case "$owner" in ''|*[!A-Za-z0-9_-]*) owner="" ;; esac   # blank or a literal placeholder means "no owner"

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\000-\037'; }
block() { printf '{"decision":"block","reason":"%s"}\n' "$(esc "$1")"; exit 0; }
off() { rm -f "$flag" "$stamp" "$idlef" "$progf" "$unl"; }
now="$(date +%s)"

conf="$cfgdir/autopilot.conf"
cfg() {
  if [ -f "$conf" ] && grep -q "^[[:space:]]*$1[[:space:]]*=" "$conf"; then
    sed -n "s/^[[:space:]]*$1[[:space:]]*=//p" "$conf" | head -1 | tr -dc '0-9 '
  else
    printf '%s' "$2"
  fi
}
num() { local v; v="$(printf '%s' "$1" | tr -dc '0-9' | cut -c1-12)"; printf '%s' "${v:-0}"; }   # digits only, bounded
lim5="$(num "$(cfg five_hour_limit 70)")"     # 5-hour limit threshold, %; 0 disables the rule
limw="$(num "$(cfg weekly_limit 70)")"        # weekly limit threshold, %; 0 disables the rule
free=" $(cfg weekly_free_days 7) "            # weekdays without the weekly rule: 1 = Mon ... 7 = Sun
idlemax="$(num "$(cfg idle_limit 6)")"        # stop attempts without progress; 0 disables the check
stalemin="$(num "$(cfg stale_minutes 30)")"   # owner session idle this long (transcript untouched) may be taken over

# Session ownership: only the session that switched autopilot on is held; other sessions are released untouched.
claim() {   # rewrite the flag with this session as owner, atomically and under a lock
  local lock="$d/.claim.lock"
  [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$lock" 2>/dev/null
  mkdir "$lock" 2>/dev/null || exit 0           # someone else is claiming right now: stay out of the way
  printf 'session=%s\n' "$sid" > "$flag.$$"
  if [ -n "$deadline" ]; then printf 'until=%s\n' "$deadline" >> "$flag.$$"; fi
  mv -f "$flag.$$" "$flag"
  rmdir "$lock" 2>/dev/null
  rm -f "$stamp" "$idlef" "$progf"
  owner="$sid"
}
if [ -n "$sid" ] && [ "$owner" != "$sid" ]; then
  if [ -z "$owner" ]; then
    claim                                       # unowned flag: the first session that tries to stop owns the run
  else
    otr=""; [ -n "$tpath" ] && otr="$(dirname "$tpath")/$owner.jsonl"
    if [ -n "$otr" ] && [ -f "$otr" ] && [ "$stalemin" -gt 0 ] && [ -n "$(find "$otr" -mmin +"$stalemin" 2>/dev/null)" ]; then
      claim                                     # the owner's transcript has been silent for long: its session is gone
    else
      exit 0                                    # another live session owns this run
    fi
  fi
fi

flagref="Autopilot flag: $flag."
logref="the autopilot log ($log)"

# Deadline.
if [ -n "$deadline" ] && [ "$now" -ge "$deadline" ]; then
  off
  block "The autopilot deadline has passed and autopilot is now OFF. Finish the current step, update $logref and give the user the summary from section 9 (Stopping) of the autopilot skill, in their language."
fi

# Subscription limits, written by the status line (autopilot-statusline.sh).
u="$cfgdir/autopilot-usage"
if [ -f "$u" ]; then
  val() { sed -n "s/^$1=//p" "$u" | head -1 | tr -dc '0-9.'; }
  hm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
  fp="$(val five_pct)"; fr="$(num "$(val five_reset)")"; wp="$(val week_pct)"; wr="$(num "$(val week_reset)")"
  if [ "$lim5" -gt 0 ] && [ -n "$fp" ] && [ "$now" -lt "$fr" ] && [ "$(num "${fp%%.*}")" -ge "$lim5" ]; then
    off
    block "The 5-hour limit is ${fp%%.*}% used (threshold ${lim5}%) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and give the user the summary from section 9 (Stopping) of the autopilot skill, in their language. Tell them the limit resets at $(hm "$fr") and that they can then say 'enable autopilot' again."
  fi
  case "$free" in *" $(date +%u) "*) freeday=1 ;; *) freeday=0 ;; esac
  if [ "$limw" -gt 0 ] && [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$(num "${wp%%.*}")" -ge "$limw" ] \
     && [ "$freeday" = 0 ] && [ $((wr - now)) -gt 86400 ] && [ ! -f "$unl" ]; then
    off
    block "The weekly limit is ${wp%%.*}% used (threshold ${limw}%) with no unlock, and autopilot is now OFF. Bring the current change to a working state or revert it, commit and note in $logref where you stopped. Then ask the user per section 2 (Limits) of the autopilot skill whether to continue at the risk of using up the rest of the weekly limit; only the reply 'yes-yes-yes' unlocks it."
  fi
fi

# Spinning: stop attempts in a row without progress. Progress = the log changed and, in a git repository,
# the repository state changed too (a new commit or different working-tree changes) — log edits alone do not count.
gitfp=""
if git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  gitfp="$(git -C "$root" rev-parse -q --verify HEAD 2>/dev/null)/$(git -C "$root" status --porcelain 2>/dev/null | cksum)"
fi
logmoved=0
if [ -f "$log" ] && { [ ! -f "$stamp" ] || [ -n "$(find "$log" -newer "$stamp" 2>/dev/null)" ]; }; then logmoved=1; fi
gitmoved=1
if [ -n "$gitfp" ] && [ -f "$progf" ] && [ "$(cat "$progf")" = "$gitfp" ]; then gitmoved=0; fi
idle=0
[ -f "$idlef" ] && idle="$(num "$(cat "$idlef")")"
if [ "$logmoved" = 1 ] && [ "$gitmoved" = 1 ]; then idle=0; else idle=$((idle + 1)); fi
touch "$stamp"; echo "$idle" > "$idlef"; [ -n "$gitfp" ] && printf '%s' "$gitfp" > "$progf"

if [ "$idlemax" -gt 0 ] && [ "$idle" -ge "$idlemax" ]; then
  off
  block "$idle stop attempts in a row without progress (log and repository unchanged): autopilot is spinning and is now OFF to save limits. Update $logref and briefly explain to the user, in their language, what blocks progress and what you need from them."
fi
if [ "$idlemax" -gt 0 ] && [ "$idle" -ge $(((idlemax + 1) / 2)) ]; then
  block "Autopilot is ON, but you are trying to stop without progress ($idle attempts in a row; progress means real changes to the project plus a log entry). Do not stop: take the most valuable plan item or run a strict review and find new work. If something depends on the user, put it under 'Waiting for you' and do what does not. $flagref"
fi

block "AUTOPILOT IS ON: the user has not said stop, so you must not end your turn. If they wrote 'stop' (or 'стоп', 'хватит') — switch autopilot off per section 9 of the autopilot skill. If they asked a question (e.g. how much is left) — answer from the log and continue. Otherwise open $logref, take the most valuable unfinished plan item (empty plan: run a strict review and add items), write its micro-design, build it to professional level, verify it for real against the quality gates, record it in the log with the time spent and commit. Architecture first, vertical slices, no fake verification. Save tokens: subagents get the cheapest model that will certainly cope, never Fable. Forgot the rules? Reopen the autopilot skill and its references/engineering.md. No trivia, no questions, no final reports, never say 'done'. $flagref"
