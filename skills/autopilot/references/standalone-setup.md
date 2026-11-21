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
# Input:  Stop-hook JSON on stdin (session_id, transcript_path, cwd, ...). Missing stdin is tolerated.
# Output: nothing (let Claude stop) or {"decision":"block","reason":"..."} (keep working). Always exit 0.
# State:  <project>/.claude/autopilot/{on,log.md,.stamp,.idle,unlocked}; limits from ~/.claude/autopilot-usage;
#         settings from ~/.claude/autopilot.conf. Reads only these files, never executes their content,
#         never touches the network.

input=""
[ -t 0 ] || input="$(cat)"
flat="$(printf '%s' "$input" | tr -d '\r\n')"
jstr() { printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1; }
sid="$(jstr session_id)"
cwd="$(jstr cwd | sed 's/\\\\/\//g')"

# A standalone copy (~/.claude/hooks) steps aside when the plugin is enabled: the plugin's own hook does the job.
settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -f "$settings" ] \
   && tr -d '\r\n' < "$settings" | grep -q '"autopilot@[^"]*"[[:space:]]*:[[:space:]]*true'; then
  exit 0
fi

root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"
flag="$d/on"; log="$d/log.md"; stamp="$d/.stamp"; idlef="$d/.idle"; unl="$d/unlocked"

if [ ! -f "$flag" ]; then
  rm -f "$stamp" "$idlef" "$unl" 2>/dev/null
  exit 0
fi

# Flag format: key=value lines (session=<id>, until=<epoch>). Legacy v1: empty, or a bare deadline number.
owner="$(sed -n 's/^session=//p' "$flag" | head -1 | tr -d '\r[:space:]')"
if grep -q '=' "$flag"; then
  deadline="$(sed -n 's/^until=//p' "$flag" | head -1 | tr -dc '0-9')"
else
  deadline="$(tr -dc '0-9' < "$flag")"
fi

# Session ownership: only the session that switched autopilot on is held. Others are released untouched.
if [ -n "$sid" ]; then
  if [ -n "$owner" ] && [ "$owner" != "$sid" ]; then
    exit 0
  fi
  if [ -z "$owner" ]; then
    printf 'session=%s\n' "$sid" >> "$flag"   # claim: the first session that tries to stop owns the run
  fi
fi

esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\000-\037'; }
block() { printf '{"decision":"block","reason":"%s"}\n' "$(esc "$1")"; exit 0; }
off() { rm -f "$flag" "$stamp" "$idlef"; }
now="$(date +%s)"
logref="the autopilot log ($log)"

# Settings: ~/.claude/autopilot.conf, key=value lines. Missing key -> default.
conf="$HOME/.claude/autopilot.conf"
cfg() {
  if [ -f "$conf" ] && grep -q "^[[:space:]]*$1[[:space:]]*=" "$conf"; then
    sed -n "s/^[[:space:]]*$1[[:space:]]*=//p" "$conf" | head -1 | tr -dc '0-9 '
  else
    printf '%s' "$2"
  fi
}
num() { v="$(printf '%s' "$1" | tr -dc '0-9')"; printf '%s' "${v:-0}"; }
lim5="$(num "$(cfg five_hour_limit 70)")"     # 5-hour limit threshold, %; 0 disables the rule
limw="$(num "$(cfg weekly_limit 70)")"        # weekly limit threshold, %; 0 disables the rule
free=" $(cfg weekly_free_days 7) "            # weekdays without the weekly rule: 1 = Mon ... 7 = Sun
idlemax="$(num "$(cfg idle_limit 6)")"        # stop attempts without a log change; 0 disables the check

# Deadline.
if [ -n "$deadline" ] && [ "$now" -ge "$deadline" ]; then
  off
  block "The autopilot deadline has passed and autopilot is now OFF. Finish the current step, update $logref and give the user the summary from section 9 (Stopping) of the autopilot skill, in their language."
fi

# Subscription limits, written by the status line (autopilot-statusline.sh).
u="$HOME/.claude/autopilot-usage"
if [ -f "$u" ]; then
  val() { sed -n "s/^$1=//p" "$u" | head -1 | tr -dc '0-9.'; }
  hm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
  fp="$(val five_pct)"; fr="$(val five_reset)"; wp="$(val week_pct)"; wr="$(val week_reset)"
  fr="${fr%%.*}"; wr="${wr%%.*}"
  if [ "$lim5" -gt 0 ] && [ -n "$fp" ] && [ -n "$fr" ] && [ "$now" -lt "$fr" ] && [ "$(num "${fp%%.*}")" -ge "$lim5" ]; then
    off
    block "The 5-hour limit is ${fp%%.*}% used (threshold ${lim5}%) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and give the user the summary from section 9 (Stopping) of the autopilot skill, in their language. Tell them the limit resets at $(hm "$fr") and that they can then say 'enable autopilot' again."
  fi
  case "$free" in *" $(date +%u) "*) freeday=1 ;; *) freeday=0 ;; esac
  if [ "$limw" -gt 0 ] && [ -n "$wp" ] && [ -n "$wr" ] && [ "$now" -lt "$wr" ] && [ "$(num "${wp%%.*}")" -ge "$limw" ] \
     && [ "$freeday" = 0 ] && [ $((wr - now)) -gt 86400 ] && [ ! -f "$unl" ]; then
    off
    block "The weekly limit is ${wp%%.*}% used (threshold ${limw}%) with no unlock, and autopilot is now OFF. Bring the current change to a working state or revert it, commit and note in $logref where you stopped. Then ask the user per section 2 (Limits) of the autopilot skill whether to continue at the risk of using up the rest of the weekly limit; only the reply 'yes-yes-yes' unlocks it."
  fi
fi

# Spinning: how many times in a row you tried to stop while the log did not change.
idle=0
[ -f "$idlef" ] && idle="$(tr -dc '0-9' < "$idlef")"
idle="${idle:-0}"
if [ -f "$log" ] && { [ ! -f "$stamp" ] || [ -n "$(find "$log" -newer "$stamp" 2>/dev/null)" ]; }; then
  idle=0
else
  idle=$((idle + 1))
fi
touch "$stamp"; echo "$idle" > "$idlef"

if [ "$idlemax" -gt 0 ] && [ "$idle" -ge "$idlemax" ]; then
  off
  block "$idle stop attempts in a row without any change to the log: autopilot is spinning and is now OFF to save limits. Update $logref and briefly explain to the user, in their language, what blocks progress and what you need from them."
fi
if [ "$idlemax" -gt 0 ] && [ "$idle" -ge $(((idlemax + 1) / 2)) ]; then
  block "Autopilot is ON, but you are trying to stop without progress ($idle attempts in a row, log unchanged). Do not stop: take the most valuable plan item or run a strict review and find new work. If something depends on the user, put it under 'Waiting for you' and do what does not. After each step record it in $logref."
fi

block "AUTOPILOT IS ON: the user has not said stop, so you must not end your turn. If they wrote 'stop' (or 'стоп', 'хватит') — switch autopilot off per section 9 of the autopilot skill. If they asked a question (e.g. how much is left) — answer from the log and continue. Otherwise open $logref, take the most valuable unfinished plan item (empty plan: run a strict review and add items), write its micro-design, build it to professional level, verify it for real against the quality gates, record it in the log with the time spent and commit. Architecture first, vertical slices, no fake verification. Save tokens: subagents get the cheapest model that will certainly cope, never Fable. Forgot the rules? Reopen the autopilot skill and its references/engineering.md. No trivia, no questions, no final reports, never say 'done'."
```
<!-- end: scripts/autopilot-stop.sh -->

## `~/.claude/hooks/autopilot-statusline.sh`

<!-- begin: scripts/autopilot-statusline.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.0.0 — status line: saves subscription-limit percentages for the autopilot hook
# and shows the user's previous status line (if any) or the percentages, plus an "autopilot" marker while it runs.
# https://github.com/Vobank/claude-code-autopilot
input="$(cat)"
flat="$(printf '%s' "$input" | tr -d '\r\n')"
win() { printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p"; }
num() { printf '%s' "$1" | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p"; }
str() { printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -1; }
five="$(win five_hour)"; week="$(win seven_day)"
fp="$(num "$five" used_percentage)"; fr="$(num "$five" resets_at)"
wp="$(num "$week" used_percentage)"; wr="$(num "$week" resets_at)"
u="$HOME/.claude/autopilot-usage"
if [ -n "$fp$wp" ]; then
  printf 'five_pct=%s\nfive_reset=%s\nweek_pct=%s\nweek_reset=%s\nupdated=%s\n' \
    "$fp" "$fr" "$wp" "$wr" "$(date +%s)" > "$u.tmp" && mv -f "$u.tmp" "$u"
fi

# Labels: English by default, lang=ru in ~/.claude/autopilot.conf switches to Russian.
lang="$(sed -n 's/^[[:space:]]*lang[[:space:]]*=[[:space:]]*//p' "$HOME/.claude/autopilot.conf" 2>/dev/null | head -1 | tr -dc 'a-z')"
if [ "$lang" = ru ]; then l5="5ч"; lw="неделя"; lap="автопилот"; else l5="5h"; lw="week"; lap="autopilot"; fi

# Autopilot marker: the project directory has an active flag.
proj="$(str project_dir)"; [ -n "$proj" ] || proj="$(str current_dir)"
proj="$(printf '%s' "$proj" | sed 's/\\\\/\//g')"
mark=""
[ -n "$proj" ] && [ -f "$proj/.claude/autopilot/on" ] && mark="▶ $lap"

orig="$HOME/.claude/hooks/autopilot-statusline-orig.sh"
if [ -f "$orig" ]; then
  prev="$(printf '%s' "$input" | bash "$orig")"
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
