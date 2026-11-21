# Standalone setup (installs without the plugin)

Use this only when autopilot was installed as a bare skill (claude.ai upload, a copied
`~/.claude/skills/autopilot` folder, or a project `.claude/skills/autopilot`). With the plugin the
Stop hook is registered automatically and only the status-line script needs copying.

1. Compare `~/.claude/hooks/autopilot-stop.sh` and `~/.claude/hooks/autopilot-statusline.sh` with the
   scripts below. If a file is missing or differs, write it again exactly.
2. In `~/.claude/settings.json` (carefully, overwriting nothing; create it if missing) `hooks.Stop`
   must contain exactly one command running `autopilot-stop.sh`. If there is none, add this entry next
   to whatever is already there:

   ```json
   {
     "hooks": {
       "Stop": [
         { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/hooks/autopilot-stop.sh\"" } ] }
       ]
     }
   }
   ```

3. Configure the status line and the block cap as described in SKILL.md, section 1, step 3.
4. Test both scripts in a temporary directory so real data is not touched. The first command must
   print JSON with `"decision":"block"`, the second `5h: 12%`:

   ```bash
   T=$(mktemp -d); mkdir -p "$T/.claude/autopilot"; touch "$T/.claude/autopilot/on"
   echo '{"session_id":"t"}' | HOME="$T" CLAUDE_PROJECT_DIR="$T" bash ~/.claude/hooks/autopilot-stop.sh
   echo '{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":9999999999}}}' | HOME="$T" bash ~/.claude/hooks/autopilot-statusline.sh
   ```

## `~/.claude/hooks/autopilot-stop.sh`

<!-- begin: scripts/autopilot-stop.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.0.0 — Stop hook: keeps Claude Code working while .claude/autopilot/on exists.
# https://github.com/Vobank/claude-code-autopilot
#
# Input:  Stop-hook JSON on stdin (session_id, transcript_path, cwd, ...). Missing or invalid stdin is tolerated.
# Output: nothing (let Claude stop) or {"decision":"block","reason":"..."} (keep working). Always exits 0.
# State:  <project>/.claude/autopilot/{on,log.md,.stamp,.idle,.progress,unlocked}; limits from
#         <config>/autopilot-usage; settings from <config>/autopilot.conf (<config> = $CLAUDE_CONFIG_DIR or ~/.claude).
#         Reads only these files and git metadata, never executes their content, never touches the network.
# Speed:  runs on every stop, so the hot path uses bash builtins only (each fork costs ~30 ms on Windows);
#         external commands are limited to one `git status` and the rare switch-off / takeover paths.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

input=""
[ -t 0 ] || input="$(cat)"
flat="${input//$'\r'/}"; flat="${flat//$'\n'/}"
jstr() {   # jstr <key> -> R: string value of a JSON key, Windows "\\" turned into "/"
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  R="${v//\\\\//}"
}
jstr session_id; sid="$R"; jstr transcript_path; tpath="$R"; jstr cwd; cwd="$R"
case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac
digits() { R="${1//[!0-9]/}"; R="${R:0:12}"; }   # digits() -> R: digits only, bounded (no overflow)

cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"
flag="$d/on"; log="$d/log.md"; stamp="$d/.stamp"; idlef="$d/.idle"; progf="$d/.progress"; unl="$d/unlocked"

# A standalone copy (~/.claude/hooks) steps aside when the plugin is enabled anywhere: the plugin's hook does the job.
if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ]; then
  re='"autopilot@[^"]*"[[:space:]]*:[[:space:]]*true'
  for s in "$cfgdir/settings.json" "$root/.claude/settings.json" "$root/.claude/settings.local.json"; do
    if [ -f "$s" ]; then txt="$(< "$s")"; [[ $txt =~ $re ]] && exit 0; fi
  done
fi

if [ ! -f "$flag" ]; then
  rm -f "$stamp" "$idlef" "$progf" "$unl" 2>/dev/null
  exit 0
fi

# Flag format: key=value lines (session=<id>, until=<epoch>). Legacy v1: empty, or a bare deadline number.
owner=""; deadline=""; kv=0; legacy=""
while IFS= read -r ln || [ -n "$ln" ]; do
  ln="${ln%$'\r'}"
  case "$ln" in
    session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
    until=*)   deadline="${ln#until=}" ;;
  esac
  case "$ln" in *=*) kv=1 ;; *) legacy="$legacy$ln" ;; esac
done < "$flag"
[ "$kv" = 1 ] || deadline="$legacy"
digits "$deadline"; deadline="$R"
case "$owner" in ''|*[!A-Za-z0-9_-]*) owner="" ;; esac   # blank or a literal placeholder means "no owner"

block() {   # print the block decision (JSON-escaped without forks) and exit
  local s="${1//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/ }"; s="${s//$'\r'/}"; s="${s//$'\t'/ }"
  printf '{"decision":"block","reason":"%s"}\n' "$s"; exit 0
}
off() { rm -f "$flag" "$stamp" "$idlef" "$progf" "$unl"; }
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"

# Settings: <config>/autopilot.conf, key=value lines; the first occurrence of a key wins; missing -> default.
five_hour_limit=70; weekly_limit=70; weekly_free_days=7; idle_limit=6; stale_minutes=30; seen=" "
conf="$cfgdir/autopilot.conf"
if [ -f "$conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"; v="${v//[!0-9 ]/}"
    case "$seen" in *" $k "*) continue ;; esac
    case "$k" in
      five_hour_limit)  five_hour_limit="$v" ;;
      weekly_limit)     weekly_limit="$v" ;;
      weekly_free_days) weekly_free_days="$v" ;;
      idle_limit)       idle_limit="$v" ;;
      stale_minutes)    stale_minutes="$v" ;;
      *) continue ;;
    esac
    seen="$seen$k "
  done < "$conf"
fi
digits "$five_hour_limit"; lim5="${R:-0}"      # 5-hour limit threshold, %; 0 disables the rule
digits "$weekly_limit";    limw="${R:-0}"      # weekly limit threshold, %; 0 disables the rule
free=" $weekly_free_days "                     # weekdays without the weekly rule: 1 = Mon ... 7 = Sun
digits "$idle_limit";      idlemax="${R:-0}"   # stop attempts without progress; 0 disables the check
digits "$stale_minutes";   stalemin="${R:-0}"  # owner idle this long (transcript untouched) may be taken over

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
    otr=""; [ -n "$tpath" ] && otr="${tpath%/*}/$owner.jsonl"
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
  fp=""; fr=""; wp=""; wr=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%$'\r'}"
    case "$ln" in
      five_pct=*)   fp="${ln#*=}" ;;   five_reset=*) fr="${ln#*=}" ;;
      week_pct=*)   wp="${ln#*=}" ;;   week_reset=*) wr="${ln#*=}" ;;
    esac
  done < "$u"
  hm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
  digits "${fp%%.*}"; fp="$R"; digits "$fr"; fr="${R:-0}"; digits "${wp%%.*}"; wp="$R"; digits "$wr"; wr="${R:-0}"
  if [ "$lim5" -gt 0 ] && [ -n "$fp" ] && [ "$now" -lt "$fr" ] && [ "$fp" -ge "$lim5" ]; then
    off
    block "The 5-hour limit is ${fp}% used (threshold ${lim5}%) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and give the user the summary from section 9 (Stopping) of the autopilot skill, in their language. Tell them the limit resets at $(hm "$fr") and that they can then say 'enable autopilot' again."
  fi
  if [ "$limw" -gt 0 ] && [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$wp" -ge "$limw" ] \
     && [ $((wr - now)) -gt 86400 ] && [ ! -f "$unl" ]; then
    case "$free" in *" $(date +%u) "*) ;; *)
      off
      block "The weekly limit is ${wp}% used (threshold ${limw}%) with no unlock, and autopilot is now OFF. Bring the current change to a working state or revert it, commit and note in $logref where you stopped. Then ask the user per section 2 (Limits) of the autopilot skill whether to continue at the risk of using up the rest of the weekly limit; only the reply 'yes-yes-yes' unlocks it."
    esac
  fi
fi

# Spinning: stop attempts in a row without progress. Progress = the log changed and, in a git repository,
# the repository state changed too (a new commit or different working-tree changes) — log edits alone do not count.
gitst=""
if st="$(git -C "$root" status --porcelain=v2 --branch 2>/dev/null)"; then gitst="git:$st"; fi
logmoved=0
if [ -f "$log" ] && { [ ! -f "$stamp" ] || [ "$log" -nt "$stamp" ]; }; then logmoved=1; fi
gitmoved=1
if [ -n "$gitst" ] && [ -f "$progf" ]; then
  prev="$(< "$progf")"; [ "$prev" = "$gitst" ] && gitmoved=0
fi
idle=0
[ -f "$idlef" ] && read -r idle < "$idlef"
digits "$idle"; idle="${R:-0}"
if [ "$logmoved" = 1 ] && [ "$gitmoved" = 1 ]; then idle=0; else idle=$((idle + 1)); fi
: > "$stamp"; echo "$idle" > "$idlef"; [ -n "$gitst" ] && printf '%s' "$gitst" > "$progf"

if [ "$idlemax" -gt 0 ] && [ "$idle" -ge "$idlemax" ]; then
  off
  block "$idle stop attempts in a row without progress (log and repository unchanged): autopilot is spinning and is now OFF to save limits. Update $logref and briefly explain to the user, in their language, what blocks progress and what you need from them."
fi
if [ "$idlemax" -gt 0 ] && [ "$idle" -ge $(((idlemax + 1) / 2)) ]; then
  block "Autopilot is ON, but you are trying to stop without progress ($idle attempts in a row; progress means real changes to the project plus a log entry). Do not stop: take the most valuable plan item or run a strict review and find new work. If something depends on the user, put it under 'Waiting for you' and do what does not. $flagref"
fi

block "AUTOPILOT IS ON: the user has not said stop, so you must not end your turn. If they wrote 'stop' (or 'стоп', 'хватит') — switch autopilot off per section 9 of the autopilot skill. If they asked a question (e.g. how much is left) — answer from the log and continue. Otherwise open $logref, take the most valuable unfinished plan item (empty plan: run a strict review and add items), write its micro-design, build it to professional level, verify it for real against the quality gates, record it in the log with the time spent and commit. Architecture first, vertical slices, no fake verification. Save tokens: subagents get the cheapest model that will certainly cope, never Fable. Forgot the rules? Reopen the autopilot skill and its references/engineering.md. No trivia, no questions, no final reports, never say 'done'. $flagref"
```
<!-- end: scripts/autopilot-stop.sh -->

## `~/.claude/hooks/autopilot-statusline.sh`

<!-- begin: scripts/autopilot-statusline.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.0.0 — status line: saves subscription-limit percentages for the autopilot hook
# and shows the user's previous status line (if any) or the percentages, plus an "autopilot" marker while it runs.
# https://github.com/Vobank/claude-code-autopilot
# Pure bash parsing (no sed/grep forks) — status lines refresh often and forks are slow on Windows.
input="$(cat)"
flat="${input//$'\r'/}"; flat="${flat//$'\n'/}"
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# Helpers return their result in R: no command substitution, since every $(...) is a fork (slow on Windows).
win() {   # win <name> -> R: body of the JSON object "name": { ... } (rate-limit windows have no nested objects)
  local re="\"$1\"[[:space:]]*:[[:space:]]*\\{([^}]*)\\}"
  R=""; [[ $flat =~ $re ]] && R="${BASH_REMATCH[1]}"
}
num() {   # num <object body> <key> -> R: numeric value
  local re="\"$2\"[[:space:]]*:[[:space:]]*([0-9.]+)"
  R=""; [[ $1 =~ $re ]] && R="${BASH_REMATCH[1]}"
}
str() {   # str <key> -> R: first string value of key, Windows "\\" turned into "/"
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  R="${v//\\\\//}"
}
win five_hour; five="$R"; win seven_day; week="$R"
num "$five" used_percentage; fp="$R"; num "$five" resets_at; fr="$R"
num "$week" used_percentage; wp="$R"; num "$week" resets_at; wr="$R"

u="$cfgdir/autopilot-usage"
if [ -n "$fp$wp" ]; then
  new="five_pct=$fp"$'\n'"five_reset=$fr"$'\n'"week_pct=$wp"$'\n'"week_reset=$wr"
  old=""; [ -f "$u" ] && old="$(< "$u")"
  if [ "${old%$'\n'updated=*}" != "$new" ]; then   # write only when the numbers change; unique temp file per process
    printf '%s\nupdated=%s\n' "$new" "$(date +%s)" > "$u.$$" && mv -f "$u.$$" "$u"
  fi
fi

lang=""
if [ -f "$cfgdir/autopilot.conf" ]; then
  while IFS= read -r ln; do
    ln="${ln//[[:space:]]/}"; case "$ln" in lang=*) lang="${ln#lang=}"; break ;; esac
  done < "$cfgdir/autopilot.conf"
fi
if [ "$lang" = ru ]; then l5="5ч"; lw="неделя"; lap="автопилот"; else l5="5h"; lw="week"; lap="autopilot"; fi

# Autopilot marker: the project directory has an active flag.
str project_dir; proj="$R"; if [ -z "$proj" ]; then str current_dir; proj="$R"; fi
mark=""
[ -n "$proj" ] && [ -f "$proj/.claude/autopilot/on" ] && mark="▶ $lap"

orig="$cfgdir/hooks/autopilot-statusline-orig.sh"
if [ -f "$orig" ] && [ -z "${AUTOPILOT_STATUSLINE:-}" ]; then
  # The user's previous status line. The guard variable stops infinite recursion if that command
  # turns out to be this very script.
  prev="$(printf '%s' "$input" | AUTOPILOT_STATUSLINE=1 bash "$orig")"
  if [ -n "$mark" ]; then printf '%s\n' "${prev:+$prev · }$mark"; else printf '%s\n' "$prev"; fi
else
  out=""
  [ -n "$fp" ] && out="$l5: ${fp%%.*}%"
  [ -n "$wp" ] && out="${out:+$out · }$lw: ${wp%%.*}%"
  [ -n "$mark" ] && out="${out:+$out · }$mark"
  printf '%s\n' "$out"
fi
```
<!-- end: scripts/autopilot-statusline.sh -->
