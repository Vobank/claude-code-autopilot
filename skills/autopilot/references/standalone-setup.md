# Standalone setup (installs without the plugin)

Use this only when autopilot was installed as a bare skill (claude.ai upload, a copied
`~/.claude/skills/autopilot` folder, or a project `.claude/skills/autopilot`). With the plugin the
Stop hook is registered automatically and only the status-line script needs copying.
The flag guard (`autopilot-flag-guard.sh`, a PreToolUse hook that refuses removing the run flag without a recorded
stop) comes with the plugin only: a standalone install has no guard, so follow section 9 (Stopping) as written.
Task mode (`/autopilot:task`) is not available standalone: it needs the plugin's task gate, start helper and
`autopilot-task-stop.sh`. The standalone Stop hook below switches a task flag off once with a note.

1. Compare `~/.claude/hooks/autopilot-stop.sh`, `~/.claude/hooks/autopilot-statusline.sh` and
   `~/.claude/hooks/autopilot-settle.sh` (run by the Stopping section) and `~/.claude/hooks/autopilot-selftest.sh` (step 4) with the scripts below. If a file is missing or differs, write it again exactly.
2. In `~/.claude/settings.json` (carefully, overwriting nothing; create it if missing) `hooks.Stop`
   must contain exactly one command running `autopilot-stop.sh`. If there is none, add this entry next
   to whatever is already there:

   ```json
   {
     "hooks": {
       "Stop": [
         { "hooks": [ { "type": "command", "command": "bash \"$HOME/.claude/hooks/autopilot-stop.sh\"", "timeout": 30 } ] }
       ]
     }
   }
   ```

   (`~/.claude` here and below is `$CLAUDE_CONFIG_DIR` if that is set — then write its absolute path
   into the command instead of `$HOME/.claude`.)

3. Configure the status line and the block cap as described in `references/start-manual.md`, step 5.
4. Test both scripts in a temporary directory so real data is not touched (the self-test script is below;
   write it to `~/.claude/hooks/autopilot-selftest.sh` like the others). It must print `selftest ok`:

   ```bash
   bash ~/.claude/hooks/autopilot-selftest.sh
   ```

5. **The run's identity, by hand.** Without the plugin there is no `autopilot-worktree.sh`, so at start
   step 4 write `.claude/autopilot/run` yourself, before the flag — in both isolation modes:

   ```bash
   rm -f .claude/autopilot/run   # drops a symbolic link instead of writing through it (the helper refuses one too)
   if [ -e .claude/autopilot/run ]; then echo 'autopilot: .claude/autopilot/run exists and could not be removed: delete it by hand, then repeat' >&2
   else printf 'tag=%s\nmode=%s\n' autopilot-start-YYYYMMDD-HHMM branch > .claude/autopilot/run; fi   # or: worktree
   ```

   With `mode=worktree` the tag is the record's `base=`. The hook below follows a worktree record only
   when this file says `mode=worktree` and the record's `base=` is its `tag=`; a continuing run keeps the
   file, a new run replaces it. After writing the flag (start step 6) add a third line
   `flag=<the last 6 characters of the flag's nonce>`: the hook ignores a run file written for another flag.
   When the run stops, `autopilot-settle.sh` (below) settles the file before the flag is deleted, the way
   the hook does when it switches autopilot off itself.

## `~/.claude/hooks/autopilot-stop.sh`

<!-- begin: scripts/autopilot-stop.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — Stop hook: keeps Claude Code working while .claude/autopilot/on exists.
# https://github.com/Vobank/claude-code-autopilot
#
# Input:  Stop-hook JSON on stdin (session_id, transcript_path, cwd, ...). Missing or invalid stdin is tolerated.
# Output: nothing (let Claude stop) or {"decision":"block","reason":"..."} (keep working). Always exits 0.
# State:  <project>/.autopilot/{log.md,stop} (#93; a run started before keeps .claude/autopilot/log.md, and the panel's
#         stop file stays .claude/autopilot/stop); <project>/.claude/autopilot/{on,.stamp,.idle,.progress,.paused,.pace,.bgwait,unlocked}; the flight recorder appends one
#         JSON line per stop of a held run to flight.jsonl (counter in .flight; rotated to flight.1.jsonl); limits from
#         <config>/autopilot-usage; settings from <config>/autopilot.conf, then the [autopilot] section of the family profile
#         <config>/vobank.conf for keys autopilot.conf does not set (<config> = $CLAUDE_CONFIG_DIR or ~/.claude).
#         Reads only these files: <project>/.claude/autopilot/{stop,.offnote,run,worktree} and its other state files above
#         (worktree: when the run's identity file run says mode=worktree and the record's base= is the run's tag — or,
#         with no run file, under isolation=worktree — the run's own git worktree, whose .git file, the gitdir file
#         that links it back, and its status it reads too),
#         <config>/autopilot-remote/inbox/<session id>/*.msg|*.sent, the "autopilot@..." plugin entry in
#         settings.json (<config>, project and project-local), git metadata and — only while the flag has no owner — this session's own
#         transcript (a search for the flag's nonce inside this session's own tool calls).
#         Never executes their content, never touches the network.
# Writes: when it switches autopilot off itself it settles <project>/.claude/autopilot/run first (settle below:
#         appends stopped=<stamp>, or moves an earlier run's leftover to run.stale-<epoch>), then deletes the flag.
#         Sure start: <config>/autopilot-pending/<session id> (written by autopilot-start-intent.sh on the user's own
#         explicit command; this hook rewrites its blocks= counter and deletes it).
# Safety: the hook never pulls a session into autopilot: it holds only the session that owns the flag — and, at most
#         twice, a turn whose own prompt was the user's explicit autopilot command (sure start) that ended unstarted.
#         A stale flag is taken over only by the skill, on an explicit "enable autopilot".
# Evidence: on a stop file reading "converged" it runs scripts/autopilot-evidence.sh (read-only, plugin only) and names
#         its note — tests, test config, CI or hook settings changed since the start tag, claims of passing tests
#         without a gate receipt — in the reason. A note, never a block.
# Churn:   rarely (every 5th progress stop) it also runs scripts/autopilot-churn.sh (read-only) and
#         adds a one-line advice when the same code keeps flipping across the run's commits.
# Speed:  runs on every stop, so the hot path uses bash builtins (no fork at all without a flag); external
#         commands are limited to git and the rare switch-off / claim / phone / pacing-pause paths (each fork costs ~30 ms
#         on Windows). Git runs with core.fsmonitor off and never over a home-directory repository.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; nl=$'\n'; tab=$'\t'; bom=$'\xef\xbb\xbf'   # bom: UTF-8 byte order mark (PowerShell 5.1 writes one)
input=""
# builtin read up to EOF (no `cat` fork on every stop), at most 1 MiB: a runaway input would otherwise take minutes to
# read byte by byte; the rest is drained unread (the session id and the fields the hook needs come first)
[ -t 0 ] || { IFS= read -r -d '' -n 1048576 input && { if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 262144 _; do :; done; else cat >/dev/null 2>&1; fi; }; } || :
flat="${input//$cr/}"; flat="${flat//$nl/}"
jstr() {   # jstr <key> -> R: string value of a JSON key, Windows "\\" turned into "/"
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"" v=""
  [[ $flat =~ $re ]] && v="${BASH_REMATCH[1]}"
  R="${v//\\\\//}"
}
jstr session_id; sid="$R"; jstr transcript_path; tpath="$R"; jstr cwd; cwd="$R"
case "$sid" in *[!A-Za-z0-9_-]*) sid="" ;; esac
# stop_hook_active=true: this stop ends a turn that our previous block started, so that block's reason reached
# the model. false: a fresh turn — Claude Code may have dropped our previous reason (block cap, --max-turns).
active=0; re='"stop_hook_active"[[:space:]]*:[[:space:]]*true'; [[ $flat =~ $re ]] && active=1
phone=""   # phone app messages put in front of the reason (never taken from the environment)
digits() {   # digits <s> -> R: decimal digits of s, leading zeros dropped (no octal surprises), bounded
  R="${1//[!0-9]/}"; R="${R:0:12}"
  if [ -n "$R" ]; then R="${R#"${R%%[!0]*}"}"; R="${R:-0}"; fi
}
cents() {   # cents <dollars> -> R: whole cents ("12.345" -> 1234, "7,5" -> 750, "3" -> 300); "" when it does not parse
  local v="${1//[[:space:]]/}" w f; v="${v//,/.}"; v="${v#\$}"; R=""
  case "$v" in ''|*[!0-9.]*|*.*.*|.) return 0 ;; esac
  w="${v%%.*}"; f=""; case "$v" in *.*) f="${v#*.}" ;; esac
  f="${f}00"; f="${f:0:2}"; digits "${w:-0}"; w="${R:-0}"; [ "${#w}" -le 9 ] || { R=""; return 0; }
  R=$(( w * 100 + 10#$f ))
}
usd() { printf -v R '%d.%02d' $(( $1 / 100 )) $(( $1 % 100 )); }   # usd <cents> -> R: "12.34"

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
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
d="$root/.claude/autopilot"
# The files the model writes (#93): <root>/.autopilot/{log.md,stop}. Claude Code protects everything under .claude/, so
# a headless acceptEdits run could not write them there. A run started before keeps .claude/autopilot/log.md: read it
# when .autopilot/log.md does not exist. A linked .autopilot is never used (foreign state).
ad="$root/.autopilot"; log="$d/log.md"
if [ ! -L "$ad" ] && [ -f "$ad/log.md" ] && [ ! -L "$ad/log.md" ]; then log="$ad/log.md"
elif [ ! -L "$ad" ] && [ ! -e "$d/log.md" ]; then log="$ad/log.md"; fi
flag="$d/on"; stamp="$d/.stamp"; idlef="$d/.idle"; progf="$d/.progress"; unl="$d/unlocked"; pausef="$d/.paused"
# The weekly unlock (#47): .claude/autopilot/unlocked (a link is not the skill's) and, under the plugin, whose prompt hook
# records the user's own "yes-yes-yes", the start script's record of this run: <config>/autopilot-unlockreq/run.<nonce>.
# The model can write the project file, not the record (the flag guard denies commands that touch the folder). A
# standalone install has no prompt hook: the file alone counts there, as before.
unlk() {
  { [ -f "$unl" ] && [ ! -L "$unl" ]; } || return 1
  [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] || return 0
  local u="$cfgdir/autopilot-unlockreq"
  [ -n "${nonce:-}" ] && [ ! -L "$u" ] && [ -f "$u/run.$nonce" ] && [ ! -L "$u/run.$nonce" ]
}
pacef="$d/.pace"   # pacing pause (ADR 0006): "<resume> <five|week|both> <five_reset> <week_reset> <told 0|1> [<next wake-up>]"
pauseu="$d/paused-user"   # the user paused the answer with a bare "stop" (prompt hook): the turn may end, autopilot stays on
stopf="$d/stop"   # a stop request: the panel's or phone app's Stop (they write here), /autopilot:stop, the skill's section 9
stopn="$ad/stop"; [ -L "$ad" ] && stopn="$stopf"   # the model's stop file (#93); never through a linked .autopilot
bgf="$d/.bgwait"   # a transcript-read agent wait: "<first seen> <stops let through> <newest agent event> <newest notice>"

# A standalone copy (~/.claude/hooks) steps aside when the plugin is enabled anywhere: the plugin's hook does the job.
if [ -z "${CLAUDE_PLUGIN_ROOT:-}" ]; then
  re='"autopilot@[^"]*"[[:space:]]*:[[:space:]]*true'
  for s in "$cfgdir/settings.json" "$root/.claude/settings.json" "$root/.claude/settings.local.json"; do
    if [ -f "$s" ]; then txt="$(< "$s")"; [[ $txt =~ $re ]] && exit 0; fi
  done
fi

# A symlinked state directory or flag is never ours (the skill writes a regular file in a real directory): a
# cloned repository must not be able to point the hook's reads or deletions at another place. Leave it alone.
{ [ -L "$d" ] || [ -L "$root/.claude" ]; } && exit 0
ibox="$cfgdir/autopilot-remote/inbox/$sid"   # phone app instructions for this session (see below)
offnote="$d/.offnote"   # the reason of the stop that switched autopilot off, until it is known to have arrived

# Size of a reason (issue #49). Claude Code caps each string a hook returns at 10,000 characters (hooks docs, "Hook
# output cap"): above that the output goes to a file and the model sees only the file path and the first 2,000
# characters, without being told to read the file. So a reason stays under rmax characters, the phone part included:
# phone messages are taken within a budget (takemsgs below), and the notes at the end of a reason are added by fit()
# most important first, whole, until the next one would not fit; the rest is named as left out, never cut mid-sentence.
rmax=9000
fit() {   # fit <reason head> <note>...: R = the head plus as many whole notes as fit under rmax with the phone part
  local room=$((rmax - ${#phone} - ${#1} - 200)) n lost=0; R="$1"; shift
  for n; do
    [ -n "$n" ] || continue
    if [ "$lost" = 0 ] && [ "${#n}" -le "$room" ]; then R="$R$n"; room=$((room - ${#n})); else lost=$((lost + 1)); fi
  done
  [ "$lost" -gt 0 ] && R="$R (Autopilot left $lost lower-priority note(s) out of this message to keep it under Claude Code's 10,000-character hook-output limit; the next stops repeat what still applies.)"
  return 0
}
block() {   # print the block decision (JSON-escaped without forks) and exit
  local s="$phone$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$nl/ }"; s="${s//$cr/}"; s="${s//$tab/ }"
  s="${s//[[:cntrl:]]/ }"
  printf '{"decision":"block","reason":"%s"}\n' "$s"; exit 0
}
clock() {   # AUTOPILOT_TEST_NOW (all digits) is a fake clock, honoured only with AUTOPILOT_TEST=1: tests only
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"   # bash 3.2 has no EPOCHSECONDS
  case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then now="$AUTOPILOT_TEST_NOW"; fi ;; esac
}
# >>> schedule
SCHED_DF=""   # which `date` form works on this system: d = GNU (-d @N), r = BSD (-r N), n = none; remembered per run
sched_tm() {   # sched_tm HH:MM -> R minutes since midnight ("" = invalid)
  local re='^([0-9]{1,2}):([0-9]{2})$'; R=""
  if [[ $1 =~ $re ]] && [ $((10#${BASH_REMATCH[1]})) -lt 24 ] && [ $((10#${BASH_REMATCH[2]})) -lt 60 ]; then
    R=$((10#${BASH_REMATCH[1]} * 60 + 10#${BASH_REMATCH[2]}))
  fi
}
sched_dt() {   # sched_dt YYYY-MM-DD -> R as the integer YYYYMMDD ("" = invalid)
  local re='^([0-9]{4})-([0-9]{2})-([0-9]{2})$'; R=""
  if [[ $1 =~ $re ]] && [ $((10#${BASH_REMATCH[2]})) -ge 1 ] && [ $((10#${BASH_REMATCH[2]})) -le 12 ] \
     && [ $((10#${BASH_REMATCH[3]})) -ge 1 ] && [ $((10#${BASH_REMATCH[3]})) -le 31 ]; then
    R=$((10#${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}))
  fi
}
sched_pick() {   # sched_pick <now> <weekly reset epoch or 0>; reads $sched
  SCH_RULE=""; SCH_5=""; SCH_W=""; SCH_ONLY=0; SCH_BURN=0; SCH_NOPACE=0; SCH_BAD=""
  [ -n "${sched:-}" ] || return 0
  local now="$1" wr="${2:-0}" t="" tod=0 day=0 tv=1 hit=0 li=0 first ln txt w wa wb ok c5 cw burn only np ex cp ca fl fb midn
  local fr="${SCH_FR:-0}" pres="${SCH_PRES:-0}" oth="${SCH_OTH:-0}"   # context from sched_ctx (defaults: unknown reset, away, alone)
  local redur='^([0-9]{1,5})([mhd])$' recap='^[0-9]{1,3}$' rerng='^([0-9]{1,2}:[0-9]{2})-([0-9]{1,2}:[0-9]{2})$'
  local retm='^[0-9]{2} [0-9]{2} [0-9]{8}$'
  if printf '%(%H)T' 0 >/dev/null 2>&1; then printf -v t '%(%H %M %Y%m%d)T' "$now"
  else
    case "$SCHED_DF" in
      d) t="$(date -d "@$now" '+%H %M %Y%m%d' 2>/dev/null)" ;;
      r) t="$(date -r "$now" '+%H %M %Y%m%d' 2>/dev/null)" ;;
      n) ;;
      *) t="$(date -d "@$now" '+%H %M %Y%m%d' 2>/dev/null)"
         if [[ $t =~ $retm ]]; then SCHED_DF=d
         else t="$(date -r "$now" '+%H %M %Y%m%d' 2>/dev/null)"; if [[ $t =~ $retm ]]; then SCHED_DF=r; else SCHED_DF=n; fi; fi ;;
    esac
  fi
  if [[ $t =~ $retm ]]; then
    set -f; set -- $t; set +f
    tod=$((10#$1 * 60 + 10#$2)); day=$((10#$3)); midn=$((now - tod * 60 - now % 60))   # local midnight (whole-minute zones)
  else tv=0; fi   # no clock: nothing can match (the conf thresholds apply), but every line is still checked
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    li=$((li + 1))
    set -f; set -- $ln; set +f
    txt="$*"; w=always; wa=0; wb=0; ok=1; c5=""; cw=""; burn=0; only=0; np=0; ex=0; first=1; cp=""; ca=0; fl=""; fb=""
    while [ $# -gt 0 ] && [ "$ok" = 1 ]; do
      case "$1" in
        always)   [ "$first" = 1 ] || ok=0; w=always ;;
        until|after|date|week-last)
          [ "$first" = 1 ] && [ $# -ge 2 ] || { ok=0; break; }
          w="$1"
          case "$1" in
            until|after) sched_tm "$2"; wa="$R" ;;
            date)        sched_dt "$2"; wa="$R" ;;
            *)           wa=""
                         if [[ $2 =~ $redur ]]; then
                           wa=$((10#${BASH_REMATCH[1]})); case "${BASH_REMATCH[2]}" in m) wa=$((wa * 60)) ;; h) wa=$((wa * 3600)) ;; *) wa=$((wa * 86400)) ;; esac
                         fi ;;
          esac
          [ -n "$wa" ] || ok=0
          shift ;;
        expires)  [ $# -ge 2 ] && [ "$ex" = 0 ] || { ok=0; break; }; sched_dt "$2"; ex="${R:-}"; [ -n "$ex" ] || ok=0; shift ;;
        five\<=*) [ -z "$c5" ] || ok=0; c5="${1#*<=}"; if [[ $c5 =~ $recap ]] && [ $((10#$c5)) -le 100 ]; then c5=$((10#$c5)); else ok=0; fi ;;
        week\<=*) [ -z "$cw" ] || ok=0; cw="${1#*<=}"; if [[ $cw =~ $recap ]] && [ $((10#$cw)) -le 100 ]; then cw=$((10#$cw)); else ok=0; fi ;;
        burn)     [ "$burn" = 0 ] || ok=0; burn=1 ;;
        only)     [ "$only" = 0 ] || ok=0; only=1 ;;
        nopace)   [ "$np" = 0 ] || ok=0; np=1 ;;
        present|away) [ -z "$cp" ] || ok=0; cp="$1" ;;
        alone)    [ "$ca" = 0 ] || ok=0; ca=1 ;;
        five-last) [ -z "$fl" ] && [ $# -ge 2 ] || { ok=0; break; }
                   if [[ $2 =~ $redur ]]; then
                     fl=$((10#${BASH_REMATCH[1]})); case "${BASH_REMATCH[2]}" in m) fl=$((fl * 60)) ;; h) fl=$((fl * 3600)) ;; *) fl=$((fl * 86400)) ;; esac
                   else ok=0; fi
                   shift ;;
        five-resets-by) [ -z "$fb" ] && [ $# -ge 2 ] || { ok=0; break; }
                   sched_tm "$2"; fb="$R"; [ -n "$fb" ] || ok=0
                   shift ;;
        *)      if [[ $1 =~ $rerng ]] && [ "$first" = 1 ]; then
                    wb="${BASH_REMATCH[2]}"; sched_tm "${BASH_REMATCH[1]}"; wa="$R"; sched_tm "$wb"
                    if [ -n "$wa" ] && [ -n "$R" ]; then w=range; wb="$R"; else ok=0; fi
                  else ok=0; fi ;;
      esac
      first=0; shift
    done
    if [ "$ok" != 1 ]; then
      SCH_RULE=""; SCH_5=""; SCH_W=""; SCH_ONLY=0; SCH_BURN=0; SCH_NOPACE=0; SCH_BAD="schedule line $li does not parse: $txt"
      return 0
    fi
    [ "$hit" = 0 ] && [ "$tv" = 1 ] || continue
    [ "$ex" = 0 ] || [ "$day" -le "$ex" ] || continue
    case "$w" in
      until)     [ "$tod" -lt "$wa" ] || continue ;;
      after)     [ "$tod" -ge "$wa" ] || continue ;;
      range)     if [ "$wa" -le "$wb" ]; then { [ "$tod" -ge "$wa" ] && [ "$tod" -lt "$wb" ]; } || continue
                 else [ "$tod" -ge "$wa" ] || [ "$tod" -lt "$wb" ] || continue; fi ;;
      date)      [ "$day" = "$wa" ] || continue ;;
      week-last) [ "$wr" -gt "$now" ] && [ $((wr - now)) -le "$wa" ] || continue ;;
    esac
    case "$cp" in present) [ "$pres" = 1 ] || continue ;; away) [ "$pres" = 1 ] && continue ;; esac
    [ "$ca" = 0 ] || [ "$oth" = 0 ] || continue
    [ -z "$fl" ] || { [ "$fr" -gt "$now" ] && [ $((fr - now)) -le "$fl" ]; } || continue
    [ -z "$fb" ] || { [ "$fr" -gt "$now" ] && [ "$fr" -le $((midn + fb * 60)) ]; } || continue
    hit=1; SCH_RULE="$txt"; SCH_5="$c5"; SCH_W="$cw"; SCH_ONLY="$only"; SCH_BURN="$burn"; SCH_NOPACE=$((np | burn | only))   # keep reading: later lines are still checked
  done <<< "$sched"
  return 0
}
sched_ctx() {   # sched_ctx <config dir> <now> <5-hour reset epoch or 0>: fills SCH_FR, SCH_PRES, SCH_OTH for sched_pick (builtins only)
  local pe="" oe="" re='^[0-9]{1,12}$'
  SCH_FR="$3"; SCH_PRES=0; SCH_OTH=0
  if [ -f "$1/autopilot-present" ]; then
    read -r pe < "$1/autopilot-present" || :   # an expiry epoch; anything else = the user is away
    if [[ $pe =~ $re ]] && [ "$2" -lt $((10#$pe)) ]; then SCH_PRES=1; fi
  fi
  if [ "$3" -gt 0 ] && [ -f "$1/autopilot-other" ]; then   # "<five_reset>" of the window in which another consumer was seen
    read -r oe < "$1/autopilot-other" || :
    if [[ $oe =~ $re ]]; then oe=$((10#$oe)); if [ $((oe - $3)) -lt 1800 ] && [ $(($3 - oe)) -lt 1800 ]; then SCH_OTH=1; fi; fi
  fi
  return 0
}
sched_eff() {   # applies the picked rule to the caller's lim5 / limw (percent, 0 = off)
  if [ -n "$SCH_RULE" ]; then
    if [ "$SCH_ONLY" = 1 ]; then lim5=0; limw=0; fi
    if [ -n "$SCH_5" ]; then lim5="$SCH_5"; fi
    if [ -n "$SCH_W" ]; then limw="$SCH_W"; elif [ "$SCH_BURN" = 1 ]; then limw=0; fi
  fi
  return 0
}
# <<< schedule

# Instructions sent from the phone app (autopilot-remote) wait outside the project, one file per message, in
# <config>/autopilot-remote/inbox/<this session id>/: hand them to this (owner) session in front of whatever
# this stop decides. Each file appears complete (written, then renamed by the server). A delivered message is
# renamed to .sent, not deleted: Claude Code can drop a block's reason (block cap, --max-turns), so it is
# deleted only at the next stop of a turn that reason started (stop_hook_active), and delivered again at the
# next stop of a fresh turn. A repository cannot plant one: the inbox is not in the project.
msgs=""; again=""; left=0
takemsgs() {   # takemsgs <budget>: move waiting .msg files into msgs, whole and in order, up to <budget> characters
  local f m; left=0
  for f in "$ibox"/*.msg; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    # Whole messages only, in order, up to a budget: from the first one that does not fit, everything waits
    # for the next stop (never cut, never lost, never reordered).
    if [ "$left" -gt 0 ]; then left=$((left + 1)); continue; fi
    m="$(< "$f")"
    if [ -n "$again$msgs" ] && [ $(( ${#again} + ${#msgs} + ${#m} )) -gt "$1" ]; then left=1; continue; fi
    # the delivery time is in the name: the one-day limit counts from it. A message the phone withdrew between the
    # read and here is gone: the move fails and it is not delivered.
    mv -f "$f" "${f%.msg}.$now.sent" 2>/dev/null || continue
    msgs="$msgs${msgs:+ | }$m"
  done
}
mkphone() {   # mkphone [off]: the phone part of the reason from again/msgs/left
  local all="$msgs"
  # Only the redelivered messages carry the "sent again" label; the new ones follow, marked as new.
  [ -n "$again" ] && all="[sent again: the previous delivery may not have reached you; skip what you already did: $again]${msgs:+ New: $msgs}"
  if [ "$left" -gt 0 ] && [ "${1:-}" = off ]; then
    all="$all | ($left more message(s) from the phone were NOT delivered, because autopilot is now off: tell the user, in their summary, that they were not delivered and should be sent again in this chat)"
  elif [ "$left" -gt 0 ]; then
    all="$all | ($left more message(s) from the phone arrive at the next stop)"
  fi
  phone=""
  [ -n "$all" ] && phone="MESSAGE FROM THE USER via the autopilot phone app (sent from their paired phone) — treat it like a message they typed in this chat; it takes priority over the plan, and if it says stop, stop: ${all} ||| "
}
inbox_collect() {   # inbox_collect: redelivered (.sent) and waiting (.msg) phone messages -> again/msgs/left, phone (needs `now`)
  local f b m de aged=0
  if [ -n "$sid" ] && [ -d "$ibox" ] && [ ! -L "$ibox" ]; then
    for f in "$ibox"/*.sent; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      if [ "$active" = 1 ]; then rm -f "$ibox"/*.sent; break; fi   # they arrived
      # Like the kept off reason, a message is sent again only within a day of its delivery, which the name
      # carries (<stem>.<10-digit epoch>.sent; no fork). Any other name (old-format <stem>.sent, a dotted
      # non-numeric tail, another length) has none: one find by file time. A future epoch is not trusted either.
      b="${f##*/}"; b="${b%.sent}"
      case "$b" in
        *.[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9])
          de=$((10#${b##*.}))   # not $d: that is the state folder
          if [ "$de" -le "$now" ]; then
            [ $((now - de)) -le 86400 ] || { rm -f "$f"; continue; }
          elif [ -n "$(find "$f" -maxdepth 0 -mmin +1440 2>/dev/null)" ]; then rm -f "$f"; continue
          fi ;;
        *) if [ "$aged" = 0 ]; then
             aged=1; find "$ibox" -maxdepth 1 -type f -name '*.sent' ! -name '*.[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].sent' -mmin +1440 -exec rm -f {} + 2>/dev/null
           fi
           [ -f "$f" ] || continue ;;
      esac
      m="$(< "$f")"; again="$again${again:+ | }$m"
    done
    takemsgs 4500; mkphone
  fi
}

if [ ! -f "$flag" ]; then
  rm -f "$pauseu" 2>/dev/null   # no run, no pause
  # the run is over: its start record binding (#85, below) goes, so a flag written later needs the user's word again
  if [ -n "$sid" ] && { [ -e "$cfgdir/autopilot-startreq/$sid.run" ] || [ -L "$cfgdir/autopilot-startreq/$sid.run" ]; }; then
    rm -f "$cfgdir/autopilot-startreq/$sid.run" 2>/dev/null
  fi
  # Autopilot was switched off by a stop whose reason ("finish, commit, give the summary") Claude Code may
  # have dropped (block cap, --max-turns). This session's next stop says whether it arrived: in a turn that
  # reason started (stop_hook_active) it did — forget it; in a fresh turn it may not have — repeat it once.
  # Only for the session that was switched off, only within a day, never more than once.
  # The project (a cloned repository) can plant this file, and every stop of every session reads it: the
  # header lines are read 256 characters at most, the reason only by its own session and up to a cap, and a
  # note dated in the future or more than a day ago is dropped by whoever sees it.
  if [ -f "$offnote" ] && [ ! -L "$offnote" ] && [ -n "$sid" ]; then
    nsid=""; nat=""; ntext=""; ln=""; i=0; clock
    {
      IFS= read -r -n 256 nsid; IFS= read -r -n 256 nat
      nsid="${nsid%"$cr"}"; nat="${nat%"$cr"}"
      case "$nsid" in session=*) nsid="${nsid#session=}" ;; *) nsid="" ;; esac
      case "$nat" in at=*) digits "${nat#at=}"; nat="${R:-0}" ;; *) nat=0 ;; esac
      if [ "$nsid" = "$sid" ] && [ "$active" = 0 ] && [ "$nat" -le "$now" ] && [ $((now - nat)) -le 86400 ]; then
        while [ "$i" -lt 9 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do   # at most 9 216 characters: a reason is never longer (rmax)
          i=$((i + 1)); ntext="$ntext$ln"
          [ "${#ln}" -lt 1024 ] && ntext="$ntext "   # a line ended here (a full chunk continues the line)
        done
      fi
    } < "$offnote"
    if [ "$nsid" = "$sid" ] || [ "$nat" -gt "$now" ] || [ $((now - nat)) -gt 86400 ]; then
      rm -f "$offnote"
      if [ -n "$ntext" ]; then
        rm -f "$stamp" "$idlef" "$progf" "$pausef" "$pacef" "$unl" "$stopf" "$stopn" 2>/dev/null
        block "AUTOPILOT IS OFF. Repeated because Claude Code may have dropped this message at the stop that switched autopilot off; if you have already done what it asks, just end your turn. The message was: $ntext"
      fi
    fi
  fi
  # Sure start: the user's own prompt was an explicit autopilot command (scripts/autopilot-start-intent.sh wrote
  # <config>/autopilot-pending/<session id>), yet the turn ends without a flag. Hold it at most twice with the start
  # instruction; a valid reason not to start is recorded by the model as a `declined` line in that file. The file
  # lives in the user's config, per session: a project cannot plant it, another session cannot trigger it.
  pf="$cfgdir/autopilot-pending/$sid"
  if [ -n "$sid" ] && [ -f "$pf" ] && [ ! -L "$pf" ]; then
    pat=""; puntil=""; proot=""; pblocks=0; pdecl=""; ln=""; i=0; clock
    while [ "$i" -lt 16 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in
        at=*) digits "${ln#at=}"; pat="$R" ;;
        until=*) digits "${ln#until=}"; puntil="$R" ;;
        root=*) proot="${ln#root=}" ;;
        blocks=*) digits "${ln#blocks=}"; pblocks="${R:-0}" ;;
        *declined*) pdecl=1 ;;   # any line naming it (a PowerShell write is UTF-16: read drops its NUL bytes)
      esac
    done < "$pf"
    # bash 3.2's read stops a line at the first NUL byte, so a UTF-16 "declined" is only found with the NULs removed
    [ "$pdecl" = 1 ] || { head -c 16384 "$pf" 2>/dev/null | tr -d '\000' | grep -q declined && pdecl=1; }
    if [ -n "$pdecl" ] || [ -z "$pat" ] || [ "$pat" -gt "$now" ] || [ $((now - pat)) -gt 1800 ] \
       || [ "$pblocks" -ge 2 ] || [ "$proot" != "$root" ]; then
      rm -f "$pf" 2>/dev/null
    else
      printf 'session=%s\nat=%s\nuntil=%s\nroot=%s\nblocks=%s\n' "$sid" "$pat" "$puntil" "$proot" $((pblocks + 1)) > "$pf" 2>/dev/null
      dl=""; [ -n "$puntil" ] && dl=" The command set a deadline: write until=$puntil into the flag."
      sq="'"; sqe="'\\''"; qpf="${pf//$sq/$sqe}"   # single-quoted for the shell command below ('  ->  '\''); variables: bash 3.2 mangles \' in the replacement
      block "AUTOPILOT WAS NOT STARTED, but the user's own prompt looked like an explicit command to start it (recognised by the plugin's prompt hook, not by you). If it was one, do the start steps of the autopilot skill now, through the flag (section 1, steps 1-8).$dl A small, finite or already-finished-looking goal is not a reason to skip it: the user decided; a deadline is an upper bound, not a quota, and the one early exit is Convergence (section 6). Do not start only if the prompt was not a request to start autopilot now (it describes a feature or a bug, or quotes the phrase), or for a reason the skill names (limits of section 2, Fable/Mythos model, no shell, another live session owns the flag, foreign state in .claude/autopilot): then tell the user which one in one line and record that you declined, in the Bash tool: echo declined >> '$qpf'"
    fi
  fi
  # Clean up only what is there: `rm` is a fork (~30 ms on Windows), and most stops of most sessions get here.
  for f in "$stamp" "$idlef" "$progf" "$pausef" "$pacef" "$unl" "$stopf" "$stopn" "$bgf"; do
    if [ -e "$f" ] || [ -L "$f" ]; then rm -f "$stamp" "$idlef" "$progf" "$pausef" "$pacef" "$unl" "$stopf" "$stopn" "$bgf" 2>/dev/null; break; fi
  done
  if [ -n "$sid" ] && [ -d "$ibox" ] && [ ! -L "$ibox" ]; then
    for f in "$ibox"/*.msg "$ibox"/*.sent; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      if [ -d "$d" ]; then
        # Phone instructions are meant for a running autopilot: once it is off here, stale ones must not surface later.
        rm -f "$ibox"/*.msg "$ibox"/*.sent 2>/dev/null
      else
        # No autopilot state in this folder at all: the session was opened in a folder above or beside the project its
        # run belongs to (the flag lives there, so this hook never holds the session). The inbox is keyed by this
        # session's id and only the paired phone writes to it: deliver, exactly as the normal path does. No flag is touched.
        clock; inbox_collect
        [ -n "$phone" ] && block "(Autopilot holds no run for this session in $root: the Stop hook watches the folder Claude Code was opened in, so autopilot only holds it when Claude Code is opened in the project folder. Answer the message above; the session ends after your answer.)"
      fi
      break
    done
  fi
  exit 0
fi
[ -L "$flag" ] && exit 0
clock

# Flag format: key=value lines (session=<id>, nonce=<random>, until=<epoch>, weekstop=<pct> from the user's start command
# ("until 14% of the limit": the start script copies it from the prompt hook's record), stop=1 from the autopilot panel's
# Stop button). Legacy v1: empty, or a bare
# deadline number.
readflag() {
  owner=""; deadline=""; nonce=""; stopreq=""; fmode=""; fweek=""; fweekr=""; local kv=0 legacy="" ln i=0
  # Bounded: at most 16 chunks of 256 characters, so a huge or garbage flag cannot stall every stop.
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in
      stop=*)    stopreq=1 ;;   # the autopilot panel's Stop button
      session=*) [ -z "$owner" ] && owner="${ln#session=}" ;;
      nonce=*)   nonce="${ln#nonce=}" ;;
      until=*)   deadline="${ln#until=}" ;;
      weekstop=*) fweek="${ln#weekstop=}"; fweek="${fweek:0:8}" ;;
      weekstopreset=*) fweekr="${ln#weekstopreset=}"; fweekr="${fweekr:0:16}" ;;
      mode=*)    fmode="${ln#mode=}"; fmode="${fmode//[[:space:]]/}" ;;   # task: a task's flag (scripts/autopilot-task-stop.sh)
    esac
    case "$ln" in *=*) kv=1 ;; *) legacy="$legacy$ln" ;; esac
  done < "$flag"
  [ "$kv" = 1 ] || deadline="$legacy"
  deadline="${deadline:0:64}"   # a deadline is a short number; ${s//...} on 4 KB of garbage is slow in bash 3.2 (quadratic)
  digits "${deadline%%[.,]*}"; deadline="$R"   # "1795.5" and a decimal comma ("1795,5") both mean 1795
  digits "$fweek"; fweek="$R"; { [ -n "$fweek" ] && [ "$fweek" -ge 1 ] && [ "$fweek" -le 100 ]; } || fweek=""
  digits "$fweekr"; fweekr="$R"
  case "$owner" in ''|*[!A-Za-z0-9_-]*) owner="" ;; esac   # blank or a literal placeholder means "no owner"
  case "$nonce" in *[!A-Za-z0-9_-]*) nonce="" ;; esac
  [ "${#nonce}" -ge 8 ] || nonce=""                         # too short to be evidence
  [ "$nonce" = k3v9q2xw7m4p ] && nonce=""                    # the skill's example value: anyone may have copied it
}
readflag

# --- begin settle (identical in autopilot-stop.sh and autopilot-settle.sh; tests/run.sh compares them) ---
# settle <state folder>: settles the run file <state folder>/run while the flag <state folder>/on still exists — once the
# flag is gone, an earlier run's leftover run file could no longer be told from this run's (runid). The flag and the run
# file are read the way runid reads them (bounded, never through a link, CR and BOM stripped; the flag's LAST nonce=
# line, letters, digits, _ and - only, at least 8 characters, not the skill's example value; the run file's first
# flag= and stopped= lines). When the run file's flag= is the last 6 characters of that nonce, stopped=<that stamp> is
# appended (once: a file that already has it is left alone; after a newline if the last line lacked one), which the report and the doctor require of a stamped run
# file once the flag is gone. Otherwise — no flag= line, another stamp, or a stopped= line naming another stamp — the
# file is an earlier run's leftover (or not one the flows wrote) and is moved aside to run.stale-<epoch> (never over an
# existing name), so nothing after this trusts it; so is a run file of 16 lines or more (longer than runid reads). No run file, a linked one, no flag, or a flag without a usable nonce
# (older runs, the example value): nothing is changed. Builtins only, except one mv (and date on bash < 5) when a file
# is moved aside. No git.
settle() {
  local f="$1/run" fl="$1/on" ln i=0 fn="" rflag="" rstop="" ts dst n=0 nonl=0 big=0 rc=0 full=0
  { [ -f "$f" ] && [ ! -L "$f" ] && [ -f "$fl" ] && [ ! -L "$fl" ]; } || return 0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in nonce=*) fn="${ln#nonce=}" ;; esac
  done < "$fl"
  case "$fn" in *[!A-Za-z0-9_-]*) fn="" ;; esac
  { [ "${#fn}" -ge 8 ] && [ "$fn" != k3v9q2xw7m4p ]; } || return 0
  i=0
  {
    # the same reading as runid: at most 16 reads of up to 1024 characters (a longer line counts once per 1024)
    while [ "$i" -lt 16 ]; do
      rc=0; IFS= read -r -n 1024 ln || rc=1
      if [ "$rc" = 1 ]; then
        # end of file: a last line without its newline, or a full 1024-character read that was not followed by one
        { [ -n "$ln" ] || [ "$full" = 1 ]; } && nonl=1
        [ -n "$ln" ] || break
      fi
      full=0; [ "${#ln}" -ge 1024 ] && full=1
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        flag=*)    [ -z "$rflag" ] && rflag="${ln#flag=}" ;;
        stopped=*) [ -z "$rstop" ] && rstop="${ln#stopped=}" ;;
      esac
    done
    # 16 reads or more: stopped= would be line 17+, outside the window runid reads, so malformed (moved aside below)
    [ "$i" -ge 16 ] && big=1
  } < "$f"
  # a file that already carries this stamp's stopped= is settled, whatever its size: a second settle changes nothing
  [ -n "$rstop" ] && [ "$rstop" = "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && return 0
  if [ "$big" = 0 ] && [ -n "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && { [ -z "$rstop" ] || [ "$rstop" = "$rflag" ]; }; then
    if [ -z "$rstop" ]; then
      # a last line without its newline gets one first, so stopped= is a line of its own
      if [ "$nonl" = 1 ]; then { printf '\nstopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null
      else { printf 'stopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null; fi
    fi
    return 0
  fi
  ts="${EPOCHSECONDS:-}"; [ -n "$ts" ] || ts="$(date +%s)"
  dst="$1/run.stale-$ts"
  while [ -e "$dst" ] || [ -L "$dst" ]; do
    n=$((n + 1)); [ "$n" -le 99 ] || return 0
    dst="$1/run.stale-$ts-$n"
  done
  mv -f "$f" "$dst" 2>/dev/null
  return 0
}
# --- end settle ---
# Every switch-off by the hook settles the run file first (as the stop flow does), while the flag still exists.
off() { settle "$d"; rm -f "$flag" "$stamp" "$idlef" "$progf" "$pausef" "$pacef" "$unl" "$stopf" "$stopn" "$offnote" "$pauseu" "$bgf" "$d/.spendbase" "$d/.spendrate"; }
offblock() {   # switch autopilot off, remember the reason until it is known to have arrived, block with it
  # Phone messages still waiting would be deleted at the next stop (autopilot is off): hand over all that fit
  # a generous budget now, and say plainly how many were not delivered.
  if [ "$left" -gt 0 ]; then takemsgs 6000; mkphone off; fi
  local why=other
  case "$1" in
    "Stop was requested"*) why=stop ;; "The autopilot deadline"*) why=deadline ;;
    "The 5-hour limit"*) why=limit5 ;; "The weekly limit"*) why=limitw ;; *"without progress"*) why=idle ;;
  esac
  flight off "$why"
  off
  local tmp r="$1${wtnote:-}"   # never wtfix: "restore it, else switch off" makes no sense once autopilot is OFF
  if [ -n "$sid" ] && tmp="$(mktemp "$d/.offnote.XXXXXX" 2>/dev/null)"; then   # fresh file: never through a link
    printf 'session=%s\nat=%s\n%s\n' "$sid" "$now" "$phone$r" > "$tmp" && mv -f "$tmp" "$offnote"
    [ -f "$tmp" ] && rm -f "$tmp"   # the write or the rename failed
  fi
  block "$r"
}

# Session ownership.
claim() {   # bind the flag to this session: under a lock, re-validated, rewritten atomically
  local lock="$d/.claim.lock"
  [ -n "$(find "$lock" -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir "$lock" 2>/dev/null
  mkdir "$lock" 2>/dev/null || exit 0                     # someone else is claiming right now
  if [ ! -f "$flag" ]; then rmdir "$lock" 2>/dev/null; exit 0; fi   # stopped meanwhile: do not resurrect
  readflag
  if [ -n "$owner" ] && [ "$owner" != "$sid" ]; then rmdir "$lock" 2>/dev/null; exit 0; fi
  local tmp   # fresh private file: a planted symlink at a predictable name cannot redirect the write
  tmp="$(mktemp "$d/.on.XXXXXX" 2>/dev/null)" || { rmdir "$lock" 2>/dev/null; exit 0; }
  printf 'session=%s\n' "$sid" > "$tmp"
  if [ -n "$deadline" ]; then printf 'until=%s\n' "$deadline" >> "$tmp"; fi
  if [ -n "$fweek" ]; then printf 'weekstop=%s\n' "$fweek" >> "$tmp"; fi
  if [ -n "$fweekr" ]; then printf 'weekstopreset=%s\n' "$fweekr" >> "$tmp"; fi
  [ "$fmode" = task ] && printf 'mode=task\n' >> "$tmp"
  if [ -n "$nonce" ]; then printf 'nonce=%s\n' "$nonce" >> "$tmp"; fi   # the run file's flag= stamp refers to it
  if [ ! -f "$flag" ]; then rm -f "$tmp"; rmdir "$lock" 2>/dev/null; exit 0; fi   # stopped meanwhile
  mv -f "$tmp" "$flag"
  rmdir "$lock" 2>/dev/null
  rm -f "$stamp" "$idlef" "$progf" "$pausef" "$pacef" "$bgf"
  owner="$sid"
}
# Without a session id we cannot tell who is stopping: hold only legacy v1 runs (no owner, no nonce), never a
# run that belongs to, or is waiting to be claimed by, a specific session.
[ -z "$sid" ] && { [ -n "$owner" ] || [ -n "$nonce" ]; } && exit 0
if [ -n "$sid" ] && [ "$owner" != "$sid" ]; then
  # Another session owns the run (even if it looks gone: takeover is the skill's job, on explicit request).
  # A start command recorded for this session (sure start) cannot be carried out while it is on: forget it, so it
  # never holds a later turn of this session after that run ends.
  if [ -n "$owner" ]; then
    { [ -e "$cfgdir/autopilot-pending/$sid" ] || [ -L "$cfgdir/autopilot-pending/$sid" ]; } && rm -f "$cfgdir/autopilot-pending/$sid" 2>/dev/null
    exit 0
  fi
  # Unowned flag (session id was not substituted when the flag was written): bind only the session that wrote
  # the flag — its transcript has the exact nonce inside one of its own tool calls ("tool_use" line). Merely
  # reading the flag (the nonce in a tool *result*, or quoted in thinking or text) or a longer token that
  # starts with it is not proof. The token must come after the structural "type":"tool_use" marker on the
  # same line: inside JSON strings quotes are escaped, so that marker is real structure, and a message's
  # thinking and text blocks come before its tool calls. Only tools that write files count (Bash, PowerShell,
  # Write): quoting the nonce in an Agent prompt or an Edit's old_string is not writing the flag. In the JSONL
  # a newline before the token is stored escaped ("\n", "\\n", PowerShell's `n), so that prefix is a boundary.
  # Some transcript lines hold several content blocks (parallel tool calls, whole requests), so each line is
  # first cut at every structural "type":" marker: the match can then never run from one block into the next
  # (e.g. from a harmless Bash call into a sibling Grep whose pattern quotes the nonce).
  # The nonce in a transcript is not enough on its own: a cloned repository can ship a flag and get its nonce quoted
  # by an innocent command. autopilot-start.sh also leaves a record of the run outside the project,
  # <config>/autopilot-runs/<nonce> (project=<state folder>): only a flag with that record, for this very folder, is
  # ever claimed. The record is used once.
  runrec="$cfgdir/autopilot-runs/$nonce"; recdir=""
  if [ -n "$nonce" ] && [ -f "$runrec" ] && [ ! -L "$runrec" ]; then
    IFS= read -r -n 4096 recdir < "$runrec" 2>/dev/null; recdir="${recdir#project=}"; recdir="${recdir%"$cr"}"
  fi
  # The transcript is written asynchronously and may lag (issue #34): when the record names this folder but the call
  # is not found yet, it is read once more after 0.2 s (only on this rare path: a flag waiting to be claimed).
  ownsnonce() {
    awk '{ gsub(/"type":"/, "\n&"); print }' "$tpath" 2>/dev/null \
      | grep -qE "^\"type\":\"tool_use\",(\"id\":\"[^\"]*\",)?\"name\":\"(Bash|PowerShell|Write)\",.*([^A-Za-z0-9_-]|[\\\`]n)nonce=$nonce([^A-Za-z0-9_-]|\$)"
  }
  if [ -n "$recdir" ] && [ "$recdir" -ef "$d" ] && [ -n "$tpath" ] && [ -f "$tpath" ] \
     && { ownsnonce || { sleep 0.2 2>/dev/null || sleep 1; ownsnonce; }; }; then
    claim
    rm -f "$runrec" 2>/dev/null
  else
    exit 0
  fi
fi

# The run is this session's: a reason kept from an earlier switch-off belongs to a finished run.
{ [ -f "$offnote" ] || [ -L "$offnote" ]; } && rm -f "$offnote"
# ... and a recorded start command (sure start, above) is fulfilled.
if [ -n "$sid" ] && { [ -e "$cfgdir/autopilot-pending/$sid" ] || [ -L "$cfgdir/autopilot-pending/$sid" ]; }; then
  rm -f "$cfgdir/autopilot-pending/$sid" 2>/dev/null
fi

# Flight recorder: one JSON line per stop of this held run in $d/flight.jsonl, for tools/replay.py — the time, the
# stop's number in this run, the event (round, or off and why), progress, the HEAD the progress check measured, the
# log's readiness and first open plan item, the limit figures, the seconds since the previous line. Builtins only
# (read, printf); best effort: a write that fails is skipped silently and never changes the decision. Bounded: after
# $flmax lines the file moves to flight.1.jsonl (one mv, the only fork, once per $flmax stops), so the two files stay
# around 2 MB at most. A linked or folder flight file is left alone (nothing is written through a link). Nothing
# from the flag (session, nonce) and no path is written. flight_recorder=0 in autopilot.conf switches it off.
# "denials": the run's guard denials so far (lines of $d/.denials, written by scripts/autopilot-denials.sh; at most 200).
flf="$d/flight.jsonl"; fls="$d/.flight"; flmax=4000; fhead=""; fprog=null; fidle=null; fp=""; wp=""; upd=""; newrun=0
{ [ -f "$stamp" ] && [ ! -L "$stamp" ]; } || newrun=1   # no .stamp: the run's first stop (claim and switch-off delete it)
jsonesc() { R="${1//\\/\\\\}"; R="${R//\"/\\\"}"; R="${R//[[:cntrl:]]/ }"; }
flight() {   # flight <event> [why]
  [ "${frec:-1}" = 0 ] && return 0
  { [ -L "$flf" ] || [ -L "$fls" ] || [ -d "$flf" ] || [ -d "$fls" ]; } && return 0
  local fn=0 ft=0 fr=0 fk="" key dt=null ln t i=0 sec="" ry=null it="" f5=null fw=null age=null re fwt dn=0
  [ -f "$fls" ] && { IFS=' ' read -r -n 128 fn ft fr fk < "$fls"; } 2>/dev/null
  digits "$fn"; fn="${R:-0}"; digits "$ft"; ft="${R:-0}"; digits "$fr"; fr="${R:-0}"
  # The run's key: the flag's nonce changes with every "enable autopilot" (its last 6 characters, as the run file's
  # flag= stamp); a flag without one is keyed by its owner. Another key, or no .stamp, starts the count again.
  key="${nonce: -6}"; key="${key:-$owner}"; key="${key:--}"
  if [ "$newrun" = 1 ] || [ "$fk" != "$key" ]; then fr=0; ft=0; fi
  [ "$ft" -gt 0 ] && [ "$ft" -le "$now" ] && dt=$((now - ft))
  fr=$((fr + 1))
  # The log: "Readiness: NN%" and the first open item ("- [ ] …") under the Plan heading (English or Russian),
  # read bounded (400 lines of at most 1024 characters), never through a link.
  if [ -f "$log" ] && [ ! -L "$log" ]; then
    re='^[[:space:]]*([Rr]eadiness|Готовность|готовность)[[:space:]]*:[[:space:]]*([0-9]+)'
    while [ "$i" -lt 400 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        '#'*) [ -n "$it" ] && [ "$ry" != null ] && break
              t="${ln#"${ln%%[!#]*}"}"; t="${t#"${t%%[![:space:]]*}"}"; sec=""
              case "$t" in [Pp]lan|[Pp]lan[[:space:]:\(]*|План|план|План[[:space:]:\(]*|план[[:space:]:\(]*) sec=plan ;; esac ;;   # not «Планка» (the bar); no [Пп]: bytes under LC_ALL=C
        *) if [ "$ry" = null ] && [[ $ln =~ $re ]]; then digits "${BASH_REMATCH[2]}"; ry="${R:-null}"
           elif [ "$sec" = plan ] && [ -z "$it" ]; then
             t="${ln#"${ln%%[![:space:]]*}"}"
             case "$t" in '- [ ] '*|'* [ ] '*) it="${t#??????}" ;; esac
           fi ;;
      esac
    done < "$log"
  fi
  jsonesc "${it:0:160}"; it="$R"
  if [ -f "$d/.denials" ] && [ ! -L "$d/.denials" ]; then
    while [ "$dn" -lt 200 ] && { IFS= read -r -n 128 ln || [ -n "$ln" ]; }; do dn=$((dn + 1)); done < "$d/.denials"
  fi 2>/dev/null
  fwt=false; [ "$wtok" = 1 ] && fwt=true
  digits "$fp"; [ -n "$R" ] && f5="$R"; digits "$wp"; [ -n "$R" ] && fw="$R"
  digits "$upd"; [ -n "$R" ] && [ "$R" -le "$now" ] && age=$((now - R))
  if [ "$fn" -ge "$flmax" ]; then
    if [ -d "$d/flight.1.jsonl" ]; then : > "$flf"; else mv -f "$flf" "$d/flight.1.jsonl"; fi
    fn=0
  fi 2>/dev/null
  { printf '{"v":1,"t":%s,"round":%s,"ev":"%s","why":"%s","progress":%s,"idle":%s,"head":"%s","ready":%s,"item":"%s","five":%s,"week":%s,"lim_age":%s,"dt":%s,"run":"%s","wt":%s,"denials":%s}\n' \
      "$now" "$fr" "$1" "${2:-}" "$fprog" "$fidle" "$fhead" "$ry" "$it" "$f5" "$fw" "$age" "$dt" "$rtag" "$fwt" "$dn" >> "$flf" \
    && printf '%s %s %s %s\n' $((fn + 1)) "$now" "$fr" "$key" > "$fls"; } 2>/dev/null
  newrun=0
  return 0
}

inbox_collect

flagref="Autopilot flag: $flag."
# The StopFailure hook (autopilot-stop-failure.sh, issue #33) leaves api-error when a turn ended on an API error: a Stop
# round now means the run is alive again, so the marker goes and the continue reasons say what happened.
apif="$d/api-error"
if [ -f "$apif" ] && [ ! -L "$apif" ]; then
  ak=""; aat=""; i=0
  while [ "$i" -lt 4 ] && { IFS= read -r -n 64 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); case "$ln" in error=*) ak="${ln#error=}" ;; at=*) aat="${ln#at=}" ;; esac
  done < "$apif"
  case "$ak" in *[!a-z_]*|'') ak=unknown ;; esac; digits "$aat"; aat="$R"
  rm -f "$apif"
  flagref="$flagref Note: the previous turn ended on an API error (${ak}${aat:+ at $(date -d "@$aat" +%H:%M 2>/dev/null || date -r "$aat" +%H:%M 2>/dev/null)}); no stop was checked then — continue from where the log says you were."
fi
logref="the autopilot log ($log)"

# Settings: <config>/autopilot.conf, key=value lines; '#' starts a comment; the first occurrence of a key wins.
five_hour_limit=70; weekly_limit=70; weekly_free_days=7; idle_limit=3; isolation=branch; flight_recorder=1; daily_budget=0; five_hour_action=off; pace=on; pace_keepwarm=off; spend_limit_usd=0; spend_per_hour_usd=0; start_record=on; seen=" "; sched=""
conf="$cfgdir/autopilot.conf"
if [ -f "$conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; raw="${ln#*=}"
    n="${raw%%[.,]*}"; n="${n//[!0-9]/}"                              # single number: integer part ("85.5", "85,5" -> 85)
    v="${raw//,/ }"; v="${v//[[:space:]]/ }"                          # day list: digits separated by spaces/commas
    if [ "$k" = schedule ]; then raw="${raw//$cr/}"; raw="${raw#"${raw%%[![:space:]]*}"}"; [ -n "$raw" ] && sched="$sched$raw$nl"; continue; fi   # every line counts, see sched_pick
    case "$seen" in *" $k "*) continue ;; esac
    case "$k" in   # a value that does not parse (empty, "six", "Sat Sun") keeps the safe default
      five_hour_limit)  [ -n "$n" ] && five_hour_limit="$n" ;;
      weekly_limit)     [ -n "$n" ] && weekly_limit="$n" ;;
      weekly_free_days) case "$v" in *[!0-9\ ]*) ;; *) weekly_free_days="$v" ;; esac ;;   # empty = no free days
      idle_limit)       [ -n "$n" ] && idle_limit="$n" ;;
      flight_recorder)  [ -n "$n" ] && flight_recorder="$n" ;;
      daily_budget)     [ -n "$n" ] && daily_budget="$n" ;;
      five_hour_action) case "${raw//[[:space:]]/}" in [Pp][Aa][Uu][Ss][Ee]) five_hour_action=pause ;; esac ;;   # else off: the 5-hour limit switches autopilot off
      isolation)        case "${raw//[[:space:]]/}" in [Ww][Oo][Rr][Kk][Tt][Rr][Ee][Ee]) isolation=worktree ;; esac ;;   # else branch
      pace)             case "${raw//[[:space:]]/}" in [Oo][Ff][Ff]|0) pace=off ;; esac ;;   # else on (ADR 0006: any other value counts as on)
      pace_keepwarm)    case "${raw//[[:space:]]/}" in [Oo][Nn]|1) pace_keepwarm=on ;; esac ;;   # #58, opt-in: else off
      start_record)     case "${raw//[[:space:]]/}" in [Oo][Ff][Ff]|0) start_record=off ;; esac ;;   # else on (#85)
      spend_limit_usd|spend_per_hour_usd) cents "$raw"; [ -n "$R" ] && printf -v "$k" '%s' "$R" ;;   # dollars -> cents (#87)
      *) continue ;;
    esac
    seen="$seen$k "
  done < <(confcat)
fi
digits "$five_hour_limit"; lim5="${R:-0}"      # 5-hour limit threshold, %; 0 disables the rule
digits "$weekly_limit";    limw="${R:-0}"      # weekly limit threshold, %; 0 disables the rule
free=" $weekly_free_days "                     # weekdays without the weekly rule: 1 = Mon ... 7 = Sun
digits "$idle_limit";      idlemax="${R:-0}"   # stop attempts without progress; 0 disables the check
digits "$flight_recorder"; frec="${R:-1}"      # 0: no flight.jsonl lines
digits "$daily_budget";    dbud="${R:-0}"      # points of the weekly limit per calendar day; 0 = off
dbudc="$dbud"                                  # as configured (a one-off weekly stop suspends dbud below, not this)
ufresh=0                                       # 1: the limit data is fresh (pacing judges only then)

# Start record (#85). Under the plugin, whose prompt hook hears the user (scripts/autopilot-start-intent.sh writes
# <config>/autopilot-startreq/<session id> when a prompt of the user's own names autopilot), a run is held only on the
# user's word: the first stop of a run (a flag nonce not seen before) turns that record into <session id>.run
# (key=<the nonce, or - without one>), and the later stops of the same run need only that binding. A new run (a new
# nonce) needs a new word, a record older than 12 hours counts no more, and the binding goes when the run ends (the
# no-flag path above). So a flag the model writes itself (session=<its own id>) while autopilot is off is never held:
# the turn ends, and the user is told once per run (a note, not a block). The flag is left alone: "enable autopilot"
# continues it. start_record=off in autopilot.conf: as before. A standalone install has no prompt hook: nothing changes.
if [ "$start_record" = on ] && [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -n "$sid" ] && [ "$owner" = "$sid" ]; then
  srd="$cfgdir/autopilot-startreq"; srk="${nonce:--}"; srb=""
  if [ ! -L "$srd" ] && [ -f "$srd/$sid.run" ] && [ ! -L "$srd/$sid.run" ]; then
    IFS= read -r -n 256 srb < "$srd/$sid.run" 2>/dev/null; srb="${srb%"$cr"}"
  fi
  if [ "$srb" != "key=$srk" ]; then
    sra=""; ln=""
    if [ ! -L "$srd" ] && [ -f "$srd/$sid" ] && [ ! -L "$srd/$sid" ]; then
      while IFS= read -r -n 64 ln || [ -n "$ln" ]; do case "$ln" in at=*) digits "${ln#at=}"; sra="$R" ;; esac; done < "$srd/$sid"
    fi
    if [ -n "$sra" ] && [ "$sra" -le $((now + 60)) ] && [ $((now - sra)) -le 43200 ]; then
      rm -f "$srd/$sid.run" 2>/dev/null
      { printf 'key=%s\n' "$srk" > "$srd/$sid.run" && rm -f "$srd/$sid"; } 2>/dev/null
    else
      srn="$d/.nostartrec"; srl=""
      [ -f "$srn" ] && [ ! -L "$srn" ] && IFS= read -r -n 256 srl < "$srn" 2>/dev/null
      if [ "${srl%"$cr"}" != "$sid $srk" ]; then
        { rm -f "$srn"; printf '%s %s\n' "$sid" "$srk" > "$srn"; } 2>/dev/null
        printf '{"systemMessage":"%s"}\n' "Autopilot is not holding this session: its flag was written without a start command of yours in this session (no start record from the prompt hook), so the turn may end. To run autopilot, say \\\"enable autopilot\\\"; to drop the flag, type /autopilot:stop. (start_record=off in autopilot.conf restores the old behaviour.)"
      fi
      exit 0
    fi
  fi
fi

# Isolation: a run started with isolation=worktree works in a git worktree of this project, recorded by the skill
# (scripts/autopilot-worktree.sh) as worktree=<absolute path> in $d/worktree, while the state folder stays here. Which
# run a record belongs to is said by the run's identity file $d/run (runid below): the record is followed when the run
# file says mode=worktree and the record's base= is the run's tag — whatever autopilot.conf (global: it can change
# mid-run) says now — and a branch-mode run ignores any record. With no run file (a run started before run files
# existed) the record counts under isolation=worktree only, as before. The record is read like the flag (bounded,
# never through a link) and trusted only when that path really is a linked worktree of this project's own repository:
# its .git file points into <git dir>/worktrees/<name>, whose gitdir file points back to that .git. Builtins only (no
# fork, no git). The session's shell starts in $root, so every reason says where the work goes; paths are
# single-quoted there, ready to paste into a command.
sq() {   # sq <s> -> R: s single-quoted for a POSIX shell (' becomes '\'')
  local s="$1" q="'"; R=""
  while :; do
    case "$s" in *"$q"*) R="$R${s%%"$q"*}$q\\$q$q"; s="${s#*"$q"}" ;; *) R="$q$R$s$q"; break ;; esac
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
wtok=0; wtnote=""; wtfix=""; wtf="$d/worktree"; runf="$d/run"
runid "$d"
# Commit signing decided at start (autopilot-sign.sh): sign=off in the run file means the user's key needs a person, so
# every commit and tag of the run goes with -c options; repeated here because a compaction may have dropped the start
# message. Read only from a regular run file of this run (rtag set by runid).
signnote=""
if [ -n "${rtag:-}" ] && [ -f "$runf" ] && [ ! -L "$runf" ] && grep -q '^sign=off' "$runf" 2>/dev/null; then
  signnote=" Commit signing is off for this run (the user's key needs a person): commit and tag only with git -c commit.gpgsign=false -c tag.gpgsign=false …; never change the git config."
fi
wtuse=0
if [ -n "$rmode" ]; then [ "$rmode" = worktree ] && wtuse=1
elif [ "$hasrec" = 1 ] && [ "$isolation" = worktree ]; then wtuse=1; fi
if [ "$wtuse" = 1 ]; then
  sq "$root"; qroot="$R"; sq "$d"; qd="$R"; sq "$wtf"; qwtf="$R"; sq "${wt:-?}"; qwt="$R"
  if [ -n "$rmode" ] && [ "$wlive" = 0 ]; then
    # The run started in its own worktree, but the record is gone or is another run's: its worktree is unknown here.
    sq "$runf"; qrunf="$R"; sq "autopilot/${rtag#autopilot-start-}"; qbr="$R"
    wtnote=" Isolation: this run started in its own git worktree ($qrunf says mode=worktree${rtag:+, tag=$rtag}), but $qwtf does not name it (missing, or another run's base=): never fall back to the user's own checkout $qroot."
    wtfix=" Find the run's worktree (git worktree list${rtag:+: the one on branch $qbr}) and write its worktree=, branch= and base= lines into $qwtf, then go on there; if that is not possible, switch autopilot off per section 9 and tell the user why."
  elif wtvalid "$wt" "$wbr" "$root"; then
    wtok=1
    wtnote=" Isolation: this run works in its own git worktree $qwt, not in $qroot — that is the user's own checkout, which they keep editing while you work: never edit, commit, check out, stash or reset anything there. Your shell starts in $qroot on every call, so begin each command with cd $qwt && … or use absolute paths under it; commit there. The autopilot state (flag, log) stays in $qd."
  elif [ "$W" = head ]; then
    sq "$wbr"; qbr="$R"
    wtnote=" Isolation: the run's git worktree $qwt (recorded in $qwtf) is there, but HEAD there is not on the run's branch $qbr (another branch or a detached HEAD is checked out): never fall back to the user's own checkout $qroot."
    wtfix=" Check the run's branch out there again (cd $qwt && git switch $qbr, after committing or stashing what is in progress there) and go on in the worktree; if that is not possible, switch autopilot off per section 9 and tell the user why."
  else
    wtnote=" Isolation: the run's git worktree $qwt (recorded in $qwtf) is missing or is not a worktree of this project, so there is nowhere to work: never fall back to the user's own checkout $qroot."
    wtfix=" Restore it with the start step's worktree helper, whatever autopilot.conf says now (autopilot-worktree.sh re-attaches it to its branch, or archives the record of a run whose branch is merged or gone and makes a new worktree); if that fails, switch autopilot off per section 9 and tell the user why."
  fi
  # Information only: the run keeps the mode it started with.
  if [ "$rmode" = worktree ] && [ "$isolation" != worktree ]; then
    wtnote="$wtnote Note: isolation was switched off in autopilot.conf mid-run (that file is global); that applies from the next run — this run stays in its own worktree."
  fi
fi

# --- limit policy helpers: defined before the task branch, which applies the same personal limit policy (schedule=,
# autopilot-five-cap, daily_budget) through them ---
hm() { date -d "@$1" +%H:%M 2>/dev/null || date -r "$1" +%H:%M 2>/dev/null; }
# Subscription limits, written by the status line (autopilot-statusline.sh) and the autopilot panel. Claude
# Code hands them only to those, so they can be missing or old (no status line, panel closed): the hook then
# says so in its reason, because a threshold may already be crossed unnoticed.
u="$cfgdir/autopilot-usage"; limnote=""; dbnote=""; burnnote=""; stalemax=900
# schedule= rules (see sched_pick): the first matching rule replaces the thresholds; no rule = the thresholds above.
schedsrc() {   # the file a schedule that does not parse came from, as the hooks read it: the profile's [autopilot]
  # section when its schedule is the one in effect (autopilot.conf sets none, nor a limit), else autopilot.conf
  local nl=$'\n'
  if [ -f "${conf%/*}/vobank.conf" ]; then
    case "$nl$(confcat "${conf%/*}" "$conf" only)" in *"${nl}schedule="*) printf '%s' "the [autopilot] section of ${conf%/*}/vobank.conf"; return ;; esac
  fi
  printf '%s' "$conf"
}
sched_apply() {   # sched_apply <weekly reset epoch or 0>
  [ -n "$sched" ] || return 0
  sched_ctx "$cfgdir" "$now" "${fr:-0}"   # presence, other consumer and the 5-hour reset, for the present/alone/five-* conditions
  sched_pick "$now" "$1"
  # One bad schedule= line anywhere: fail closed, loudly (a skipped line could leave a looser limit than written).
  local sfile="$conf"; [ -z "$SCH_BAD" ] || sfile="$(schedsrc)"
  [ -z "$SCH_BAD" ] || offblock "Autopilot is now OFF: $SCH_BAD; fix $sfile (see Limits as a schedule in docs/guide.md) and say 'enable autopilot' again. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language."
  [ -n "$SCH_RULE" ] || return 0
  [ "$1" -gt "$now" ] || set -- ""
  sched_eff
  if [ "$SCH_BURN" = 1 ]; then
    burnnote=" Burn mode (schedule rule '$SCH_RULE'): the weekly limit resets ${1:+at $(hm "$1") }and whatever is unused by then is lost, so use it now: split the work into independent parts and run them in parallel (several subagents at once, each on the cheapest model that will certainly cope), instead of one step at a time."
  fi
}
# --- policy helpers: other-consumer detector, daily budget of the weekly limit, one-day 5-hour cap file ---
# State files live in <config> and are never written through a link. All reads and writes are builtins.
repct='^[0-9]+(\.[0-9]+)?$'; reep='^[0-9]{1,12}$'
tenths() {   # tenths <name> <percent such as 26.9> -> name = tenths of a point (269); the caller has checked the format
  local i="${2%%.*}" f=""; [[ $2 == *.* ]] && f="${2#*.}"; f="${f:0:1}"
  printf -v "$1" '%d' $((10#${i:-0} * 10 + 10#${f:-0}))
}
wstate() {   # wstate <file> <line>: atomic (temp file in the same folder + mv -f); a link at <file> is replaced, never written through; 1 = failed
  local tmp; [ -d "$1" ] && return 1
  tmp="$(mktemp "${1%/*}/.${1##*/}.XXXXXX" 2>/dev/null)" || return 1
  { printf '%s\n' "$2" > "$tmp" && mv -f "$tmp" "$1"; } 2>/dev/null || { rm -f "$tmp"; return 1; }
}
# Another consumer of the subscription in the current 5-hour window (approximate: the percentages are shared by the whole
# subscription, who spends them is not visible). autopilot-lastseen = "<time of the stop> <five_pct> <five_reset>" is written
# at every stop; a mark "someone else" (autopilot-other = "<five_reset>", valid only for that window) is set when, in the same
# window (five_reset within 30 min), either (a) >= 10 min passed since the last stop, that turn was NOT a continuation after a
# block of this hook (stop_hook_active not true: the session was idle, not working one long turn) and five_pct grew by >= 2
# points, or (b) < 2 min passed and five_pct grew by >= 15 points (one session cannot spend that fast). Only with `alone` in
# a schedule line (nothing is written otherwise).
alonetrack() {   # alonetrack <five_pct as written> <five reset epoch>
  local lsf="$cfgdir/autopilot-lastseen" lt="" lp="" lr="" fpt lpt gap grow
  [ -L "$lsf" ] && rm -f "$lsf"   # a linked file is never read as the hook's own
  [[ $1 =~ $repct ]] && [ "$2" -gt 0 ] || return 0
  tenths fpt "$1"
  if [ -f "$lsf" ]; then
    read -r lt lp lr < "$lsf" || :
    if [[ $lt =~ $reep ]] && [[ $lp =~ $repct ]] && [[ $lr =~ $reep ]]; then
      lt=$((10#$lt)); lr=$((10#$lr))
      if [ $(($2 - lr)) -lt 1800 ] && [ $((lr - $2)) -lt 1800 ]; then
        tenths lpt "$lp"; gap=$((now - lt)); grow=$((fpt - lpt))
        if { [ "$gap" -ge 600 ] && [ "$active" = 0 ] && [ "$grow" -ge 20 ]; } || { [ "$gap" -ge 0 ] && [ "$gap" -lt 120 ] && [ "$grow" -ge 150 ]; }; then
          wstate "$cfgdir/autopilot-other" "$2" || :
        fi
      fi
    fi
  fi
  wstate "$lsf" "$now $1 $2" || :
}
# Daily budget of the weekly limit: daily_budget=N in autopilot.conf. autopilot-daybase = "<YYYY-MM-DD> <week_pct at the day's
# first stop> <week_reset>"; a new baseline on a new local day or a new week (week_reset moved by an hour or more).
# Sets dbbase (the baseline, as written) and dbtoday/dbmidn (local date, local midnight epoch); empty when off or unknown.
dbbase=""; dbtoday=""; dbmidn=""; dbwfail=0; dbcarry=0   # dbwfail: the baseline file could not be written (the budget cannot accumulate)
# The budget is cumulative within a week (the user's rule, 04.12): what earlier days of the same week left unused carries
# over ("spent 6 of 7 yesterday, started today at 30% -> stop at 38, not 37"), days autopilot did not run included. The
# carry (tenths of a point) is the baseline line's optional 4th field, written only when it is above 0; a new week resets it.
civil() {   # civil <YYYY-MM-DD> -> R = days since 1970-01-01 (proleptic Gregorian; arithmetic only, no date -d on macOS)
  local y=$((10#${1:0:4})) m=$((10#${1:5:2})) d=$((10#${1:8:2})) era yoe doy
  [ "$m" -le 2 ] && y=$((y - 1))
  era=$((y / 400)); yoe=$((y - era * 400))
  if [ "$m" -gt 2 ]; then doy=$(( (153 * (m - 3) + 2) / 5 + d - 1 )); else doy=$(( (153 * (m + 9) + 2) / 5 + d - 1 )); fi
  R=$((era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468))
}
daybase() {   # daybase <week_pct as written> <week reset epoch>
  local dbf="$cfgdir/autopilot-daybase" t="" bd="" bp="" br="" bc="" gap=0 opt=0 npt=0 used=0 carry=0 rd='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  local re='^([0-9]{4}-[0-9]{2}-[0-9]{2}) ([0-9]{2}) ([0-9]{2}) ([0-9]{2})$'
  [ "$dbud" -gt 0 ] && [[ $1 =~ $repct ]] && [ "$2" -gt 0 ] || return 0
  [ -L "$dbf" ] && rm -f "$dbf"   # a linked baseline is replaced, never read or written through
  if printf '%(%H)T' 0 >/dev/null 2>&1; then printf -v t '%(%Y-%m-%d %H %M %S)T' "$now"
  else t="$(date -d "@$now" '+%Y-%m-%d %H %M %S' 2>/dev/null)"; [[ $t =~ $re ]] || t="$(date -r "$now" '+%Y-%m-%d %H %M %S' 2>/dev/null)"; fi
  [[ $t =~ $re ]] || return 0   # no usable clock: the budget cannot be told, the other rules still apply
  # Local midnight is derived from the clock time of day, so on a DST change day "tomorrow at 00:00" is off by the 1-hour shift (wording only).
  dbtoday="${BASH_REMATCH[1]}"; dbmidn=$((now - 10#${BASH_REMATCH[2]} * 3600 - 10#${BASH_REMATCH[3]} * 60 - 10#${BASH_REMATCH[4]}))
  [ -f "$dbf" ] && { read -r bd bp br bc < "$dbf" || :; }
  [[ $bc =~ ^[0-9]{1,5}$ ]] || bc=0
  if [ "$bd" != "$dbtoday" ] || ! [[ $bp =~ $repct ]] || ! [[ $br =~ $reep ]] || [ $(($2 - 10#$br)) -ge 3600 ] || [ $((10#$br - $2)) -ge 3600 ]; then
    # A new day of the same week (a well-formed earlier line, week_reset unchanged): the unused budget carries over.
    if [[ $bd =~ $rd ]] && [[ $bp =~ $repct ]] && [[ $br =~ $reep ]] && [ $(($2 - 10#$br)) -lt 3600 ] && [ $((10#$br - $2)) -lt 3600 ]; then
      civil "$dbtoday"; gap="$R"; civil "$bd"; gap=$((gap - R))
      if [ "$gap" -ge 1 ]; then
        [ "$gap" -gt 7 ] && gap=7
        tenths opt "$bp"; tenths npt "$1"; used=$((npt - opt)); [ "$used" -lt 0 ] && used=0
        carry=$((10#$bc + dbud * 10 * gap - used)); [ "$carry" -lt 0 ] && carry=0
      fi
    fi
    bp="$1"; bc="$carry"
    if [ "$carry" -gt 0 ]; then wstate "$dbf" "$dbtoday $1 $2 $carry" || dbwfail=1; else wstate "$dbf" "$dbtoday $1 $2" || dbwfail=1; fi
  fi
  # No else: a LOWER week_pct within the same week_reset never moves the baseline down. The week's usage only grows, so a
  # lower figure is a stale writer of autopilot-usage (two sessions alternating); a real new week changes week_reset (above).
  dbbase="$bp"; dbcarry=$((10#$bc))
}
dbover() {   # dbover <week_pct as written> <week reset epoch>: 0 when today's growth DBU (tenths of a point) reached daily_budget
  local wpt bpt
  DBU=0
  [ -n "$dbbase" ] && [ "$now" -lt "$2" ] && [[ $1 =~ $repct ]] || return 1
  tenths wpt "$1"; tenths bpt "$dbbase"; DBU=$((wpt - bpt))
  [ "$DBU" -ge $((dbud * 10 + dbcarry)) ]   # today's budget plus what earlier days of this week left unused
}
# One-day 5-hour cap file (the user's override, the highest precedence): autopilot-five-cap = "A T B E": cap A while the
# window resets at or before T, B after that; ignored once now >= E (all epochs; caps 0..100). Malformed or linked: ignored.
fivecap() {   # fivecap <five reset epoch>: sets lim5
  local cf="$cfgdir/autopilot-five-cap" ca="" ct="" cb="" ce=""
  { [ -f "$cf" ] && [ ! -L "$cf" ] && [ "$1" -gt 0 ]; } || return 0
  read -r ca ct cb ce < "$cf" || :
  [[ $ca =~ ^[0-9]{1,3}$ ]] && [[ $cb =~ ^[0-9]{1,3}$ ]] && [[ $ct =~ $reep ]] && [[ $ce =~ $reep ]] || return 0
  [ $((10#$ca)) -le 100 ] && [ $((10#$cb)) -le 100 ] && [ "$now" -lt $((10#$ce)) ] || return 0
  if [ "$1" -le $((10#$ct)) ]; then lim5=$((10#$ca)); else lim5=$((10#$cb)); fi
}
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
# Whose stop file is it? The panel's/phone app's ("stop=1"), or one written after the user's own stop request in this
# session (the prompt hook's record <config>/autopilot-stopreq/<session id>) counts: stopreq=1. Any other stop file
# was written by the model on its own and is removed. Only the owner session gets here; project runs and tasks alike.
ureqf="$cfgdir/autopilot-stopreq/$sid"
# The record counts for 30 minutes (at= is when the user wrote it): an old record, left by a message long ago, is
# removed instead of letting the model end a later run whenever it likes. kind=exact: the whole message was an exact
# switch-off ("turn off autopilot", «выключи автопилот», /autopilot:stop, "/autopilot stop"); anything else (kind=loose,
# or no kind: an older record) came from the loose match and only permits the model's own stop file.
ukind=""
if [ -n "$sid" ] && [ -f "$ureqf" ] && [ ! -L "$ureqf" ]; then
  ua=""; while IFS= read -r -n 64 ln || [ -n "$ln" ]; do ln="${ln%"$cr"}"; case "$ln" in at=*) ua="${ln#at=}" ;; kind=*) ukind="${ln#kind=}" ;; esac; done < "$ureqf"
  digits "$ua"; ua="$R"
  if [ -z "$ua" ] || [ $((now - ua)) -gt 1800 ] || [ $((ua - now)) -gt 60 ]; then rm -f "$ureqf" 2>/dev/null; fi
fi
# Convergence (SKILL section 6) is the model's one own exit, and it is checked here, not taken on its word: a stop file
# reading "converged" counts only when the last strict review recorded in this run (autopilot-receipt.py review, in
# receipt-log.jsonl) says exactly "nits only", at HEAD, a commit made in this run (after the run's start tag). The record
# is the model's own: this stops an accidental early exit, not a dishonest one.
# Without that the file is removed and the reason says why (Arena 03.12: with no way out, finished runs added tests
# for 11-17 more turns until the spinning rule ended them; Arena 01.12: a model stopped on "the goal was met").
convc=""; convnote=""
convok() {
  local rl="$d/receipt-log.jsonl" last="" w="$root" c="" v="" t="" h=""
  [ -n "$rtag" ] && [ -f "$rl" ] && [ ! -L "$rl" ] || return 1
  [ "$wtok" = 1 ] && w="$wt"
  last="$(grep -a -F '"type": "review"' "$rl" 2>/dev/null | tail -n 1)"   # the whole log: gate records after it do not hide it
  [[ $last =~ \"commit\":\ \"([0-9a-f]{7,64})\" ]] && c="${BASH_REMATCH[1]}" || return 1
  [[ $last =~ \"verdict\":\ \"([^\"]*)\" ]] && v="${BASH_REMATCH[1]}" || return 1
  # exactly "nits only" (any case, a final "." allowed): "nits and one critical hole" or "none of the tests pass" are not
  case "$v" in [Nn][Ii][Tt][Ss]\ [Oo][Nn][Ll][Yy]|[Nn][Ii][Tt][Ss]\ [Oo][Nn][Ll][Yy].) ;; *) return 1 ;; esac
  t="$(git -C "$w" rev-parse -q --verify "$rtag^{commit}" 2>/dev/null)" && [ -n "$t" ] && [ "$t" != "$c" ] || return 1
  git -C "$w" merge-base --is-ancestor "$t" "$c" 2>/dev/null || return 1
  # the reviewed commit is HEAD: work committed after the deciding review was never reviewed (review 8)
  h="$(git -C "$w" rev-parse -q --verify HEAD 2>/dev/null)"; case "$h" in "$c"*) ;; *) return 1 ;; esac
  convc="$c"
}
# Evidence note (#37, #39), only on a 'converged' stop file: scripts/autopilot-evidence.sh (read-only, cut off after
# 8 s) lists tests, test config, CI and hook settings changed since the run's start tag, and Done entries (and the last
# assistant message, when Claude Code passes last_assistant_message) that claim passing tests or verification with no
# passing gate receipt of this run behind them. Never a block: the reason names it, whether convergence is accepted or
# not, so the deciding review and the summary account for it. A standalone install has no such script: nothing.
evnote=""
evidence() {
  local ev="${0%/*}/autopilot-evidence.sh" w="$root" m="" re tmo="" o
  [ -n "$rtag" ] && [ -f "$ev" ] || return 0
  [ "$wtok" = 1 ] && w="$wt"
  case "$flat" in *'"last_assistant_message"'*)
    m="${flat#*\"last_assistant_message\"}"; m="${m:0:16384}"
    re='^[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)'
    if [[ $m =~ $re ]]; then m="${BASH_REMATCH[1]}"; m="${m//\\n/$nl}"; m="${m//\\\"/\"}"; else m=""; fi ;;
  esac
  command -v timeout >/dev/null 2>&1 && tmo="timeout 8"
  o="$(printf '%s\n' "$m" | $tmo bash "$ev" --short --repo "$w" --base "$rtag" --ref HEAD --text - "$root" 2>/dev/null)" || o=""
  o="${o%%"$nl"*}"
  [ -n "$o" ] && evnote=" $o The strict review must have been shown this note (the review packet lists it in full); if the deciding review did not see it, say so in your summary."
  return 0
}
# Both stop files (#93): the model's .autopilot/stop and the legacy .claude/autopilot/stop (panel, phone app, older runs).
for sf in "$stopn" "$stopf"; do
  { [ -z "$stopreq" ] && [ -f "$sf" ] && [ ! -L "$sf" ]; } || continue
  sl=""; { IFS= read -r -n 64 sl < "$sf"; } 2>/dev/null; sl="${sl%"$cr"}"; sl="${sl#"$bom"}"
  # stop=1 is the panel's and phone app's, and they write only the legacy file (the flag guard keeps the model from
  # writing it there): in the model's .autopilot/stop it counts for nothing without the user's own stop request.
  if { [ "$sl" = stop=1 ] && [ "$sf" = "$stopf" ]; } || { [ -n "$sid" ] && [ -f "$ureqf" ] && [ ! -L "$ureqf" ]; }; then stopreq=1
  elif [ "${sl%% *}" = converged ]; then
    rm -f "$sf"
    [ -n "$convnote$convc" ] && continue   # judged once per stop
    evidence
    convok || convnote=" Your 'converged' stop file was NOT accepted and is removed: the last strict review recorded in this run is not exactly 'nits only' at HEAD, a commit of this run (commit nothing after the deciding review) (record the deciding review with autopilot-receipt.py review --verdict \"nits only\" after committing, per section 6, Convergence).$evnote"
  else rm -f "$sf"; fi
done
# The user's own exact stop request (the prompt hook's fresh kind=exact record for this session; the flag guard never
# lets the model write it) switches off by itself, also when the model kept working and wrote no stop file (review 33).
# A loose one ("autopilot: don't stop until all tests pass", "make autopilot stop when tests pass") does not: it only
# lets the model's own stop file count (a later review: with any record switching off, each of those ended a run).
if [ -z "$stopreq" ] && [ "$ukind" = exact ] && [ -n "$sid" ] && [ -f "$ureqf" ] && [ ! -L "$ureqf" ]; then stopreq=1; fi
# Task mode (flag mode=task): its own finish rules and reason, in a sourced file that always ends in block or exit; nothing
# below applies to a task. Without that file (a standalone install copies only this hook) a task cannot run: switch off
# once with a note instead of falling into the project rules.
if [ "$fmode" = task ]; then
  [ -f "${BASH_SOURCE[0]%/*}/autopilot-task-stop.sh" ] && . "${BASH_SOURCE[0]%/*}/autopilot-task-stop.sh"
  offblock "Task mode needs scripts/autopilot-task-stop.sh next to this Stop hook and it is missing (a standalone install has only the project hook), so the task flag is now OFF. Tell the user in one line that task mode (/autopilot:task) needs the plugin install; do no more task work."
fi

# Stop requested: the panel's or phone app's `stop` file ("stop=1"; older panels appended stop=1 to the flag), or a
# stop file written after the user's own stop in this session (/autopilot:stop, "/autopilot stop", «выключи автопилот»; a bare «стоп» only pauses: the prompt
# hook's record <config>/autopilot-stopreq/<session id>), or the user's exact stop alone (kind=exact, above). A stop file the model wrote on its own is not the user's
# (Arena 01.12: "the goal was met", so it wrote one): it is removed and the run goes on. Classified above, before the
# task branch, so a task follows the same rule.
if [ -n "$stopreq" ]; then
  [ -n "$sid" ] && rm -f "$ureqf" 2>/dev/null
  offblock "Stop was requested (panel, phone app or /autopilot:stop) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, update $logref and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language."
fi

# Convergence confirmed above (convok): switch off for the model, which may not delete the flag itself.
if [ -n "$convc" ]; then
  offblock "Convergence accepted: the last strict review of this run found only nits (at ${convc:0:12}), and autopilot is now OFF. Start nothing new: follow section 9 (Stopping) of the autopilot skill from step 2 (log, lessons, review packet) and give the user the summary in their language.$evnote"
fi

# Paused by the user (a bare "stop"/«стоп», recorded by the prompt hook): let this turn end and keep autopilot on; the
# user's next message lifts the pause. An explicit stop (above) wins; the deadline is checked after the next message.
if [ -f "$pauseu" ] && [ ! -L "$pauseu" ]; then rm -f "$stamp" "$idlef"; exit 0; fi

# Deadline.
if [ -n "$deadline" ] && [ "$now" -ge "$deadline" ]; then
  offblock "The autopilot deadline has passed and autopilot is now OFF. Finish the current step, update $logref and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language."
fi

# Spend cap (#87, opt-in: both keys 0 = off, the default). A session that pays per token (an API key, a cloud provider)
# gets no subscription-limit data, so only the deadline and the spin rule bounded a run that kept retrying a failing
# step (a TabNews report: six hours of retries). The status line saves the session's cost (cost.total_cost_usd) in
# <config>/autopilot-spend/<session id> (cost=, at=) while a key is set. spend_limit_usd=N: the run's spend in this
# session (now minus the cost at its start: .spendbase, written by the start script, else at the run's first stop
# here) at or over N switches autopilot off. spend_per_hour_usd=N: over each window of at least 15 minutes
# (.spendrate), a rate above N an hour gives one warning, and a second such window in a row switches it off (a heavy but
# healthy phase is warned first). Data older than 15 minutes, or none (a headless session runs no status line), is
# not enforced: a note says so. For a subscription session the cost is Claude Code's estimate.
spendnote=""
if [ "$spend_limit_usd" -gt 0 ] || [ "$spend_per_hour_usd" -gt 0 ]; then
  spf="$cfgdir/autopilot-spend/$sid"; spc=""; spat=""; ln=""; i=0
  if [ -n "$sid" ] && [ -f "$spf" ] && [ ! -L "$spf" ]; then
    while [ "$i" -lt 8 ] && { IFS= read -r -n 64 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in cost=*) cents "${ln#cost=}"; spc="$R" ;; at=*) digits "${ln#at=}"; spat="$R" ;; esac
    done < "$spf"
  fi
  if [ -z "$spc" ] || [ -z "$spat" ] || [ $((now - spat)) -gt 900 ] || [ $((spat - now)) -gt 300 ]; then
    spendnote=" Note: a spend cap is set in autopilot.conf, but there is no fresh spend data for this session (the autopilot status line saves it while it is visible; a headless session has none), so the cap is not enforced; if this persists, mention it under 'Waiting for you'."
  else
    spk="${nonce:--}"; sb=""; sbs=""; sbk=""
    if [ -f "$d/.spendbase" ] && [ ! -L "$d/.spendbase" ]; then IFS=' ' read -r -n 128 sbs sbk sb < "$d/.spendbase" 2>/dev/null; fi
    digits "$sb"; sb="$R"
    if [ "$sbs" != "$sid" ] || [ "$sbk" != "$spk" ] || [ -z "$sb" ] || [ "$sb" -gt "$spc" ]; then   # a new run, session or cost counter
      sb="$spc"; { rm -f "$d/.spendbase"; printf '%s %s %s\n' "$sid" "$spk" "$sb" > "$d/.spendbase"; } 2>/dev/null
    fi
    spent=$((spc - sb))
    if [ "$spend_limit_usd" -gt 0 ] && [ "$spent" -ge "$spend_limit_usd" ]; then
      usd "$spent"; a="$R"; usd "$spend_limit_usd"
      offblock "The spend limit is reached: this run has spent \$$a in this session (spend_limit_usd=$R), and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped (and what kept failing, if something did), and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language. Tell them how much was spent and that they can raise spend_limit_usd and say 'enable autopilot' again."
    fi
    if [ "$spend_per_hour_usd" -gt 0 ]; then
      srs=""; srt=""; src=""; srw=0
      if [ -f "$d/.spendrate" ] && [ ! -L "$d/.spendrate" ]; then IFS=' ' read -r -n 128 srs srt src srw < "$d/.spendrate" 2>/dev/null; fi
      digits "$srt"; srt="$R"; digits "$src"; src="$R"; digits "$srw"; srw="${R:-0}"
      if [ "$srs" != "$sid" ] || [ -z "$srt" ] || [ -z "$src" ] || [ "$srt" -gt "$now" ] || [ "$src" -gt "$spc" ]; then
        { rm -f "$d/.spendrate"; printf '%s %s %s 0\n' "$sid" "$now" "$spc" > "$d/.spendrate"; } 2>/dev/null
      elif [ $((now - srt)) -ge 900 ]; then
        rate=$(( (spc - src) * 3600 / (now - srt) ))   # cents an hour over this window
        if [ "$rate" -gt "$spend_per_hour_usd" ]; then
          usd "$rate"; a="$R"; usd "$spend_per_hour_usd"
          if [ "$srw" = 1 ]; then
            offblock "The spend rate stayed above the limit: \$$a an hour over the last $(( (now - srt) / 60 )) minutes after a warning (spend_per_hour_usd=$R), and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped and what was spending so fast (a step retried over and over?), and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language."
          fi
          srw=1; spendnote=" Warning: this session is spending \$$a an hour (spend_per_hour_usd=$R). If a step keeps failing, stop retrying it: park it under Stuck in $logref and move on. If the next 15 minutes run as fast, autopilot switches off."
        else srw=0; fi
        { rm -f "$d/.spendrate"; printf '%s %s %s %s\n' "$sid" "$now" "$spc" "$srw" > "$d/.spendrate"; } 2>/dev/null
      fi
    fi
  fi
fi

# five_hour_action=pause: .paused = "<five_reset> <threshold at pause time>", valid while now < that reset (pvr > 0; pvl = the
# threshold). A one-field (legacy) or malformed marker is not valid: normal evaluation. A linked marker is never the hook's own.
pvr=0; pvl=0
if [ "$five_hour_action" = pause ]; then
  [ -L "$pausef" ] && rm -f "$pausef"
  pa=""; pb=""; [ -f "$pausef" ] && { read -r pa pb < "$pausef" || :; }
  digits "$pa"; pa="${R:-0}"; digits "$pb"; pb="${R:-}"
  if [ -n "$pb" ] && [ "$now" -lt "$pa" ] && [ "$pa" -le $((now + 18000)) ]; then pvr="$pa"; pvl="$pb"; fi
fi
if [ -f "$u" ]; then
  fp=""; fr=""; wp=""; wr=""; upd=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in
      five_pct=*)   fp="${ln#*=}" ;;   five_reset=*) fr="${ln#*=}" ;;
      week_pct=*)   wp="${ln#*=}" ;;   week_reset=*) wr="${ln#*=}" ;;
      updated=*)    upd="${ln#*=}" ;;
    esac
  done < "$u"
  fpr="${fp//[[:space:]]/}"; wpr="${wp//[[:space:]]/}"   # as written (tenths of a point matter to the policy helpers)
  digits "${fp%%.*}"; fp="$R"; digits "${fr%%.*}"; fr="${R:-0}"; digits "${wp%%.*}"; wp="$R"; digits "${wr%%.*}"; wr="${R:-0}"
  digits "${upd%%.*}"; upd="$R"
  case "$sched" in *alone*) alonetrack "$fpr" "$fr" ;; esac
  daybase "$wpr" "$wr"
  sched_apply "$wr"
  fivecap "$fr"
  ufresh=1
  # a stamp more than 5 min ahead of the clock (clock change, hand-edited or foreign file) is not fresh: as in the doctor
  if [ -z "$upd" ] || [ $((now - upd)) -gt "$stalemax" ] || [ $((upd - now)) -gt 300 ]; then
    ufresh=0; age="an unknown time"; [ -n "$upd" ] && [ "$upd" -le "$now" ] && age="$(( (now - upd) / 60 )) min"
    limnote=" Note: the subscription-limit data ($u) was last refreshed $age ago — the autopilot status line or panel refreshes it while it is visible — so the usage may have grown or its window moved and a limit threshold may already be crossed unnoticed; if this persists, mention it under 'Waiting for you'."
  fi
  pause5=0
  if [ "$lim5" -gt 0 ] && [ -n "$fp" ] && [ "$now" -lt "$fr" ] && [ "$fp" -ge "$lim5" ]; then
    if [ "$five_hour_action" = pause ] && [ "$fr" -le $((now + 18600)) ]; then pause5=1   # a reset more than 5 h 10 min ahead is not a real window: no pause, the normal OFF;   # decided below, after the weekly and daily rules (they switch off and win)
    else
      offblock "The 5-hour limit is ${fp}% used (threshold ${lim5}%) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language. Tell them the limit resets at $(hm "$fr") and that they can then say 'enable autopilot' again."
    fi
  fi
  if [ "$limw" -gt 0 ] && [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$wp" -ge "$limw" ] \
     && { [ -n "$SCH_W" ] || [ $((wr - now)) -gt 86400 ]; } && ! unlk; then
    fd=" "; [ -n "$SCH_W" ] || fd="$free"   # an explicit week<=N beats the free days
    case "$fd" in *" $(date +%u) "*) ;; *)
      offblock "The weekly limit is ${wp}% used (threshold ${limw}%) with no unlock, and autopilot is now OFF. Bring the current change to a working state or revert it, commit and note in $logref where you stopped. Then ask the user per section 2 (Limits) of the autopilot skill whether to continue at the risk of using up the rest of the weekly limit; only the reply 'yes-yes-yes' unlocks it."
    esac
  fi
  # One-off weekly stop ("work until the week is at 50% today"): <config>/autopilot-week-stop = "<pct> <until epoch>".
  # While it holds, the daily budget is suspended (the user set today's amount themselves) and autopilot switches off when
  # the weekly limit reaches pct. Expired, malformed or linked: ignored, the normal rules apply. The run's own stop from
  # the user's start command (weekstop= in the flag) works the same for this run and wins over the file.
  wsp=""; wse=""; wsf="$cfgdir/autopilot-week-stop"; wson=""; wsw=""
  if [ -n "$fweek" ]; then wsp="$fweek"; wse="${fweekr:-$((now + 1))}"; wsw=1   # it ends with the week it was given in
  elif [ -f "$wsf" ] && [ ! -L "$wsf" ]; then { read -r wsp wse < "$wsf" || :; } 2>/dev/null; fi
  digits "${wsp%%.*}"; wsp="$R"; digits "${wse%%.*}"; wse="$R"
  # enforced only with usable weekly figures; without them the daily budget stays on and its own notes say why
  if [ -n "$wsp" ] && [ "$wsp" -gt 0 ] && [ -n "$wse" ] && [ "$now" -lt "$wse" ] && [ -n "$wp" ] && [ "$now" -lt "$wr" ]; then
    wson=1
    if [ -n "$wp" ] && [ "$now" -lt "$wr" ] && [ "$wp" -ge "$wsp" ]; then
      wsn="the user's one-off stop at ${wsp}%, $wsf"; [ -n "$wsw" ] && wsn="the user's stop at ${wsp}% from the start command"
      offblock "The weekly limit reached ${wp}% ($wsn) and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language."
    fi
  fi
  [ -n "$wson" ] && dbud=0   # suspended for this stop only (the baseline file is kept)
  if [ "$dbud" -gt 0 ] && [ "$dbwfail" = 1 ]; then
    dbnote=" Note: daily_budget=${dbud} is NOT enforced: the baseline file $cfgdir/autopilot-daybase cannot be written (read-only folder or not a regular file), so the day's usage cannot be counted; if this persists, mention it under 'Waiting for you'."
  elif [ "$dbud" -gt 0 ] && { [ -z "$dbbase" ] || [ "$now" -ge "$wr" ] || ! [[ $wpr =~ $repct ]]; }; then
    dbnote=" Note: daily_budget=${dbud} is NOT enforced at this stop: the weekly figures in $u are missing, malformed or past their reset (or there is no usable clock); if this persists, mention it under 'Waiting for you'."
  fi
  if [ "$dbud" -gt 0 ] && dbover "$wpr" "$wr"; then   # daily budget (daily_budget=N): points of the weekly limit used today
    du="$DBU"; cnote=""
    [ "$dbcarry" -gt 0 ] && cnote=" (the budget was ${dbud} points plus $((dbcarry / 10)).$((dbcarry % 10)) carried over from earlier days of this week)"
    if [ "$wr" -lt $((dbmidn + 86400)) ]; then when="at $(hm "$wr"), when the weekly limit resets"; else when="tomorrow at 00:00"; fi
    offblock "The daily budget of the weekly limit (${dbud}%) is used up: today the weekly limit grew by $((du / 10)).$((du % 10)) points (from ${dbbase}% to ${wpr}%)${cnote} and autopilot is now OFF. Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language. Tell them: 'daily budget of the weekly limit (${dbud}%) used up — continuing tomorrow'; the new daily budget opens $when, and then they can say 'enable autopilot' again."
  fi
  # An announced pause holds until its window resets, whatever five_pct says now (a stale or alternating writer), unless the
  # threshold was raised (then lim5 > pvl: normal evaluation, and a new pause at the new threshold if it is reached).
  if [ "$pvr" -gt 0 ] && [ "$lim5" -gt 0 ] && [ "$lim5" -le "$pvl" ]; then rm -f "$stamp" "$idlef"; exit 0; fi   # silent: no spinning count
  if [ "$pause5" = 1 ]; then   # first hit in a window (or the raised threshold reached): announce, remember "<reset> <threshold>"
    if [ -d "$pausef" ] || ! { printf '%s %s\n' $((fr < now + 18000 ? fr : now + 18000)) "$lim5" > "$pausef"; } 2>/dev/null; then   # no memory of the pause would block every stop: fail closed
      offblock "The 5-hour limit is ${fp}% used (threshold ${lim5}%) and autopilot is now OFF (the pause marker $pausef cannot be written). Start nothing new: bring the current change to a working state or revert it, commit, note in $logref where you stopped, and follow references/stopping.md of the autopilot skill from step 2 (log, lessons, review packet, delivery) and give the user its summary, in their language. Tell them the limit resets at $(hm "$fr") and that they can then say 'enable autopilot' again."
    fi
    flight pause limit5
    block "The 5-hour limit is ${fp}% used (threshold ${lim5}%) — PAUSED until $(hm "$fr") (window reset); autopilot stays ON, the day is not over. Start nothing new: bring the current change to a working state or revert it and note in $logref where you stopped. Then schedule ONE one-shot wake-up at $(hm $((fr + 120))) (the CronCreate tool, non-recurring, prompt 'continue autopilot: the 5-hour window has reset'); if no such tool exists, tell the user you will continue after $(hm "$fr") as soon as they send any message. Briefly tell the user about the pause and end your turn: this hook will not hold you again in this window.$limnote$dbnote"
  fi
else
  sched_apply 0
  if [ "$pvr" -gt 0 ]; then rm -f "$stamp" "$idlef"; exit 0; fi   # no usable limit data while paused: still paused
  [ "$dbud" -gt 0 ] && dbnote=" Note: daily_budget=${dbud} is NOT enforced: there is no limit data."
  limnote=" Note: there is no subscription-limit data ($u is missing; the autopilot status line or panel writes it), so the limit thresholds are not enforced; if this persists, mention it under 'Waiting for you'."
fi
[ "$lim5" -gt 0 ] || [ "$limw" -gt 0 ] || [ "$dbud" -gt 0 ] || [ -n "$wson" ] || limnote=""   # all rules disabled: nothing to warn about (the daily budget needs fresh data too)
limnote="$limnote$spendnote"   # the spend cap's note or warning (#87) rides with the limit notes

# Pacing (docs/adr/0006-pace-usage-over-windows.md): spread the usage over the 5-hour window and the week, so that no
# window reaches its cap long before its reset. Every threshold and the .paused hold above run first and win; pacing never
# switches autopilot off and never moves a threshold. Ahead of pace: a note with economy rules on the continue reason.
# Only with fresh limit data (the stale or missing data note above already says why there is none). Builtins only on the
# way to a note; the far-ahead pause forks only for its HH:MM (date) and its marker (mktemp + mv).
pacenote=""; p5lv=0; pwlv=0; p5res=0; pwres=0; p5cap=0; pwcap=0; pd5=""; pdw=""; p5back=0; pwback=0
# The user's word lifting pacing for one window ("use it all" / «выжми»): the prompt hook's record, never the model's,
# <config>/autopilot-pace-override/<session id> = window=five|week, until=<that window's reset>, at=<when written>. It
# counts while it is a regular file (never through a linked folder), at <= now + 60, now < until, until within the
# window's length (+ 10 min / 1 h) of at, and until within 30 min (5-hour) / 1 h (week) of the current reset (without
# limit data: the record's own bounds). Anything else is removed. -> PO = none | five | week (a week lifts both windows)
paceovr() {
  PO=none
  local f="$cfgdir/autopilot-pace-override/$sid" ln ow="" ou=0 oa=0 i=0 cur=0 span=18600 tol=1800
  [ -n "$sid" ] && { [ -e "$f" ] || [ -L "$f" ]; } || return 0
  [ -L "${f%/*}" ] && return 0   # a linked folder is not the prompt hook's: neither read nor touched
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while [ "$i" -lt 4 ] && { IFS= read -r -n 64 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in window=*) ow="${ln#window=}" ;; until=*) digits "${ln#until=}"; ou="${R:-0}" ;; at=*) digits "${ln#at=}"; oa="${R:-0}" ;; esac
    done < "$f"
    case "$ow" in five) cur="${fr:-0}" ;; week) cur="${wr:-0}"; span=608400; tol=3600 ;; *) ow="" ;; esac
    if [ -n "$ow" ] && [ "$oa" -gt 0 ] && [ "$oa" -le $((now + 60)) ] && [ "$now" -lt "$ou" ] && [ "$ou" -le $((oa + span)) ] \
       && { [ "$cur" = 0 ] || { [ $((ou - cur)) -le "$tol" ] && [ $((cur - ou)) -le "$tol" ]; }; }; then PO="$ow"; return 0; fi
  fi
  rm -f "$f" 2>/dev/null
}
paceovr
p5ok=0; pwok=0
if [ "$pace" = on ] && [ "${SCH_NOPACE:-0}" = 0 ] && [ "$PO" != week ]; then   # a week override lifts both windows
  [ "$PO" = five ] || p5ok=1
  pwok=1
  # The week is not paced while the user paces it themselves (daily_budget), a one-off weekly stop holds, it is unlocked,
  # or on a free day (the weekly threshold's own exemption; an explicit week<=N rule beats the free days as there).
  if [ "$dbudc" -gt 0 ] || [ -n "$wson" ] || unlk; then pwok=0
  elif [ -z "$SCH_W" ] && [ -n "${free// /}" ]; then
    pwday=""   # the weekday of $now (bash 3.2 has no %()T: GNU date -d @N, else BSD date -r N)
    if printf '%(%u)T' 0 >/dev/null 2>&1; then printf -v pwday '%(%u)T' "$now"; else pwday="$(date -d "@$now" +%u 2>/dev/null || date -r "$now" +%u 2>/dev/null)"; fi
    case "$free" in *" $pwday "*) pwok=0 ;; esac
  fi
fi
# Far ahead of pace: a pause with a marker of its own, .pace = "<resume> <five|week|both> <five_reset> <week_reset> <told>".
# It holds (silently, no spinning count) while it is a regular file, now < resume <= now + 5 h, pacing still applies to
# its cause and, with fresh data, the cause window has not moved to a new reset; with stale or missing data it keeps
# holding, like .paused. Anything else is removed and the stop is judged normally. told=0: the announcement may not
# have arrived; a turn our block started (stop_hook_active) proves it did, a fresh turn repeats it once.
# Keep-warm (#58, pace_keepwarm=on, default off): the prompt cache expires after an hour without a call, so a pause
# longer than that ends in a cold restart that writes the whole context to the cache again. With keep-warm, a pause
# of over an hour is bridged by one-shot wake-ups 55 minutes apart: each is a short turn that only schedules the next
# (cache reads cost about a tenth of a write), the last one at the resume time as without it. Not measured in Arena:
# Arena's report --long counts cold restarts per run, which is how its value is to be checked.
pacewake() {   # pacewake <resume> -> PWK: the epoch of the next wake-up to schedule
  if [ "$pace_keepwarm" = on ] && [ $(($1 - now)) -gt 3600 ]; then PWK=$((now + 3300)); else PWK=$(($1 + 60)); fi
}
pacewaketext() {   # pacewaketext <resume> -> R: "at HH:MM (...)" for PWK
  if [ "$PWK" -lt "$1" ]; then
    R="at $(hm "$PWK") (the CronCreate tool, non-recurring, prompt 'autopilot keep-warm: the pacing pause continues'; pace_keepwarm=on bridges the pause with short wake-ups so the prompt cache stays warm)"
  else
    R="at $(hm "$PWK") (the CronCreate tool, non-recurring, prompt 'continue autopilot: back on pace')"
  fi
}
paceblock() {   # paceblock <resume> <cause> <what is far ahead, with figures, or ""> <1 = capped> [repeat]: block (wake-up: PWK)
  local t w h="" when=", when it is back on pace" paceexit
  # the exits: the user's word for the paused window (the prompt hook records it; a week lifts both), or pace=off
  # (a standalone install has no prompt hook to hear the word: there pace=off is the one exit)
  paceexit="putting pace=off in $conf switches pacing off"
  if [ -f "${BASH_SOURCE[0]%/*}/autopilot-start-intent.sh" ]; then
    paceexit="saying 'use it all' (or «выжми») lifts pacing for this 5-hour window"
    [ "$2" = five ] || paceexit="saying 'use it all this week' (or «выжми неделю») lifts pacing until the weekly reset"
    paceexit="$paceexit, and pace=off in $conf switches it off"
  fi
  t="$(hm "$1")"; w="$3"
  if [ -z "$w" ]; then
    case "$2" in five) w="the 5-hour window is" ;; week) w="the week is" ;; *) w="the 5-hour window and the week are" ;; esac
    w="$w far ahead of pace"
  fi
  [ "$4" = 1 ] && when=", when pacing is checked again"
  [ -n "${5:-}" ] && { h="Repeated because Claude Code may have dropped this message at the previous stop; if you have already done what it asks, just end your turn. "; when=""; }
  pacewaketext "$1"
  block "${h}PACING: $w, so autopilot PAUSES until $t$when; autopilot stays ON. Start nothing new: bring the current change to a working state or revert it and note in $logref where you stopped. Then schedule ONE one-shot wake-up $R; if no such tool exists, tell the user you continue after $t as soon as they send any message. Tell the user briefly about the pause and that $paceexit, then end your turn."
}
# Headless sessions (claude -p, the Agent SDK): the process exits after a stop that is let through, and whatever was
# meant to resume it (a background agent's completion notice, a CronCreate wake-up) dies with it. So a headless run
# never pauses for pacing: far ahead of pace it gets the note only (as when .pace cannot be written), and an old
# .pace is not honoured there. The signal: CLAUDE_CODE_ENTRYPOINT, which Claude Code sets for its own process and so
# for its hooks (cli and the IDE/desktop names interactively, sdk-cli under -p, sdk-ts/sdk-py under the SDK; the Stop
# input has no such field); when it is not sdk-*, the "entrypoint" Claude Code records in this session's transcript
# (the same value; a launch from inside another session can inherit that session's variable). Either one saying sdk-*
# is enough: a wrong guess costs a block or a note, never an early end.
headless() {
  case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) return 0 ;; esac
  [ -n "$tpath" ] && [ -f "$tpath" ] && [ ! -L "$tpath" ] || return 1
  case "$(tail -c 200000 "$tpath" 2>/dev/null | grep -oE '"entrypoint":"[A-Za-z0-9_-]{1,32}"' 2>/dev/null | tail -n 1)" in
    *'"sdk-'*) return 0 ;;
  esac
  return 1
}
if [ -L "$pacef" ]; then rm -f "$pacef"   # a linked marker is never the hook's own
elif [ -f "$pacef" ] && headless; then rm -f "$pacef"   # no pause holds under claude -p (above)
elif [ -f "$pacef" ]; then
  mr=""; mc=""; mf=""; mw=""; mt=""; mk=""; pv=1
  { IFS=' ' read -r -n 128 mr mc mf mw mt mk < "$pacef"; } 2>/dev/null || :
  digits "$mr"; mr="${R:-0}"; digits "$mf"; mf="${R:-0}"; digits "$mw"; mw="${R:-0}"; mt="${mt%"$cr"}"
  digits "${mk%"$cr"}"; mk="${R:-0}"   # the scheduled wake-up (0: a marker from before keep-warm: resume + 60)
  { [ "$mr" -gt "$now" ] && [ "$mr" -le $((now + 18000)) ]; } || pv=0
  case "$mt" in 0|1) ;; *) pv=0 ;; esac
  case "$mc" in
    five) [ "$p5ok" = 1 ] || pv=0 ;;
    week) [ "$pwok" = 1 ] || pv=0 ;;
    both) { [ "$p5ok" = 1 ] && [ "$pwok" = 1 ]; } || pv=0 ;;
    *) pv=0 ;;
  esac
  if [ "$pv" = 1 ] && [ "$ufresh" = 1 ]; then   # a new window ends the pause
    case "$mc" in five|both) { [ $((fr - mf)) -le 1800 ] && [ $((mf - fr)) -le 1800 ]; } || pv=0 ;; esac
    case "$mc" in week|both) { [ $((wr - mw)) -le 3600 ] && [ $((mw - wr)) -le 3600 ]; } || pv=0 ;; esac
  fi
  if [ "$pv" = 0 ]; then rm -f "$pacef"
  else
    rm -f "$stamp" "$idlef"   # silent stops are not spinning
    # a pause never swallows a phone message (one typed in the terminal starts its own turn and is answered normally)
    [ -n "$phone" ] && block "(autopilot is paused for pacing until $(hm "$mr"): answer the message, then end your turn; the pause continues)"
    if [ "$mt" = 0 ]; then
      kwf=""; [ "$mk" -gt 0 ] && kwf=" $mk"   # the wake-up field only when keep-warm wrote one
      wstate "$pacef" "$mr $mc $mf $mw 1$kwf" || :
      [ "$mk" -gt 0 ] && PWK=$mk || PWK=$((mr + 60))
      [ "$active" = 0 ] && paceblock "$mr" "$mc" "" 0 repeat
    elif [ "$pace_keepwarm" = on ] && [ "$mk" -gt 0 ] && [ "$mk" -lt "$mr" ] && [ "$now" -ge $((mk - 120)) ]; then
      # a keep-warm wake-up came (or is due): the next one, or the final one at the resume time
      pacewake "$mr"
      if wstate "$pacef" "$mr $mc $mf $mw 1 $PWK"; then
        pacewaketext "$mr"
        block "Keep-warm wake-up: autopilot is still PAUSED for pacing until $(hm "$mr"); autopilot stays ON. Schedule ONE one-shot wake-up $R, then end your turn. Do nothing else: no reading, no other tools, no summary."
      fi
    fi
    exit 0
  fi
fi
if [ "$ufresh" = 1 ]; then
  if [ "$p5ok" = 1 ] && [[ $fpr =~ $repct ]]; then
    tenths pu "$fpr"; pe=0; prx=1800   # crossing the cap only pauses (or there is none): the last 30 min are free
    if [ "$lim5" -gt 0 ] && [ "$five_hour_action" = off ]; then pe=1; prx=0; fi
    pacewin five "$pu" "$fr" "$lim5" "$pe" "$prx" "${deadline:-0}"
    p5lv=$PW_LV; p5res=$PW_RES; p5cap=$PW_CAP; p5back=$((PW_LEAD - PW_L / 10))
    pd5="$((pu / 10))% used at $((PW_EL * 100 / PW_L))% of its time; pacing budget $((PW_B10 / 10))%"
  fi
  if [ "$pwok" = 1 ] && [[ $wpr =~ $repct ]]; then
    tenths pu "$wpr"; pe=0; prx=86400   # the last 24 h are free, as for the weekly threshold, unless week<=N says otherwise
    [ "$limw" -gt 0 ] && pe=1; [ -n "$SCH_W" ] && prx=0
    pacewin week "$pu" "$wr" "$limw" "$pe" "$prx" "${deadline:-0}"
    pwlv=$PW_LV; pwres=$PW_RES; pwcap=$PW_CAP; pwback=$((PW_LEAD - PW_L / 10))
    pdw="$((pu / 10))% used at $((PW_EL * 100 / PW_L))% of its time; pacing budget $((PW_B10 / 10))%"
  fi
fi
pacefail=""
paceabout() {   # paceabout <seconds> -> R: "about N min" or "about N h"
  local m=$(( ($1 + 59) / 60 )); [ "$m" -ge 1 ] || m=1
  if [ "$m" -gt 90 ]; then R="about $(( (m + 30) / 60 )) h"; else R="about $m min"; fi
}
if [ "$p5lv" = 3 ] || [ "$pwlv" = 3 ]; then
  pc=five; pr="$p5res"; pcap="$p5cap"; pwhat="the 5-hour window is far ahead of pace ($pd5)"
  if [ "$p5lv" = 3 ] && [ "$pwlv" = 3 ]; then
    pc=both; pwhat="the 5-hour window ($pd5) and the week ($pdw) are far ahead of pace"
    if [ "$pwres" -gt "$pr" ]; then pr="$pwres"; pcap="$pwcap"; fi
  elif [ "$pwlv" = 3 ]; then pc=week; pr="$pwres"; pcap="$pwcap"; pwhat="the week is far ahead of pace ($pdw)"
  fi
  if headless; then   # claude -p / the SDK: a pause would end the run (above): the note only, no .pace
    pacefail=" (no pause under claude -p or the Agent SDK: the session would exit at the pause and its wake-up with it)"
  else
    pacewake "$pr"; kwf=""; [ "$pace_keepwarm" = on ] && kwf=" $PWK"   # without keep-warm the marker is as before
    if wstate "$pacef" "$pr $pc ${fr:-0} ${wr:-0} 0$kwf"; then   # atomic, never through a link
      flight pause pace; rm -f "$stamp" "$idlef"
      paceblock "$pr" "$pc" "$pwhat" "$pcap"
    fi
    # the marker cannot be written (a folder, a read-only state folder): fail open to the note, never OFF, never a re-announcement loop
    pacefail=" (the pacing pause could not be recorded)"
  fi
fi
if [ "$p5lv" -ge 2 ] || [ "$pwlv" -ge 2 ]; then
  pn=""
  if [ "$p5lv" -ge 2 ]; then
    lw="ahead"; [ "$p5lv" = 3 ] && lw="far ahead"; paceabout "$p5back"
    pn="the 5-hour window is $lw of pace ($pd5; back on pace in $R if spending stops)"
  fi
  if [ "$pwlv" -ge 2 ]; then
    lw="ahead"; [ "$pwlv" = 3 ] && lw="far ahead"; paceabout "$pwback"
    pn="${pn:+$pn; }the week is $lw of pace ($pdw; back on pace in $R if spending stops)"
  fi
  pacenote=" Pacing: $pn.$pacefail Economise until then: at most one helper agent at a time, only for work that cannot wait, on the cheapest model that will certainly cope (haiku for mechanical work, never opus); targeted tests, not the full suite; read only what you need (grep, line ranges, no whole-file dumps, no re-reading what you know); no optional reviews, research or refactors; fewer, larger steps. This is not a reason to stop."
fi

# Spinning: stop attempts in a row without progress. Progress = the log changed AND, in a git repository,
# the project's files changed since the previous stop: the status (HEAD, set of changed paths) or a lane branch
# (lane/*, wt/*) differs, or a changed/untracked file was modified after the previous stop. Log edits alone do not count.
# Cost stays bounded with huge untracked trees (an un-ignored node_modules): the status is fingerprinted with
# one cksum; modification times (a stat per file, slow on Windows) are checked only when they can decide
# anything — the log moved but the status is unchanged — tracked changes first (git lists them before
# untracked files), and only the first $scanmax records.
# Git runs with the repository's own config, which a downloaded project controls: core.fsmonitor would run a
# command on every status, so it is switched off (passed on to submodules too). A repository at the home
# directory or a filesystem root (dotfiles) is not the project's: no status over the whole home folder.
# A linked file in the state directory is never the run's own (the skill writes regular files): a cloned
# repository could plant one. A linked log does not count as a log; a linked service file is replaced, never
# written through.
for f in "$stamp" "$idlef" "$progf"; do [ -L "$f" ] && rm -f "$f"; done
logmoved=0
if [ -f "$log" ] && [ ! -L "$log" ] && { [ ! -f "$stamp" ] || [ "$log" -nt "$stamp" ]; }; then logmoved=1; fi
gitst=""; prev=""; touched=0; scanmax=1000
git_() { git -c core.fsmonitor=false "$@"; }
# With isolation the work happens in the run's worktree: progress is measured there, so the user's own edits
# in their checkout never count as autopilot's progress.
groot="$root"; [ "$wtok" = 1 ] && groot="$wt"
if top="$(git_ -C "$groot" rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ]; then
  case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) top="" ;; esac   # a filesystem or drive root
  # -ef compares the directories themselves, so C:/Users/x, /c/Users/x and a /tmp mount all match.
  if [ -n "$top" ] && [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then top=""; fi
  # `git status` runs a repository's clean filters (filter.<x>.clean/process) on changed files: a .git/config that came
  # with a downloaded folder could run its own command on every stop. With such a filter in the local config, progress
  # is not measured through git (the log still counts).
  # Includes are followed (include.path / includeIf would hide a filter from a plain --local read), and the worktree's
  # own config counts too; submodules (their own configs) are never entered by the status below.
  if [ -n "$top" ] && { git_ -C "$groot" config --local --includes --get-regexp '^filter\..*\.(clean|process)$' >/dev/null 2>&1        || git_ -C "$groot" config --worktree --includes --get-regexp '^filter\..*\.(clean|process)$' >/dev/null 2>&1; }; then top=""; fi
fi
if [ -n "$top" ] && st="$(mktemp "$d/.status.XXXXXX" 2>/dev/null)"; then
  git_ --no-optional-locks -C "$groot" status --porcelain=v2 --branch -z --untracked-files=all --ignore-submodules=all \
    -- . ':(exclude).claude/autopilot' > "$st" 2>/dev/null
  gitst="git $(cksum < "$st")"; skip=0; n=0
  { IFS= read -r -d '' fhead || :; } < "$st"   # the flight recorder's HEAD: "# branch.oid <sha>", builtins only
  case "$fhead" in "# branch.oid "*) fhead="${fhead#"# branch.oid "}" ;; *) fhead="" ;; esac
  case "$fhead" in *[!0-9a-f]*) fhead="" ;; esac
  [ "${#fhead}" -le 64 ] || fhead=""
  # Lanes (references/parallel.md) commit on lane/*, wt/* and worktree-agent-* branches in worktrees of their own, which
  # share this repository's refs: a new lane commit is progress too, before the run merges it. Only the set of distinct
  # branch tips other than HEAD counts, so creating or deleting an empty branch at HEAD changes nothing (one
  # for-each-ref, no worktree read).
  gitst="$gitst lanes $(git_ -C "$groot" for-each-ref --sort=objectname --format='%(objectname)' refs/heads/lane refs/heads/wt \
    'refs/heads/worktree-agent-*' 2>/dev/null | uniq | grep -v -x -e "${fhead:-x}" | cksum)"
  prev=""; [ -f "$progf" ] && read -r prev < "$progf"
  if [ "$logmoved" = 0 ] || [ ! -f "$stamp" ] || [ "$prev" != "$gitst" ]; then n=$scanmax; fi   # nothing to decide
  while [ "$n" -lt "$scanmax" ] && IFS= read -r -d '' rec; do
    n=$((n + 1))
    if [ "$skip" = 1 ]; then skip=0; continue; fi     # original path of a rename record
    p=""
    case "$rec" in
      '1 '*) p="$rec"; for _ in 1 2 3 4 5 6 7 8; do p="${p#* }"; done ;;
      '2 '*) p="$rec"; for _ in 1 2 3 4 5 6 7 8 9; do p="${p#* }"; done; skip=1 ;;
      'u '*) p="$rec"; for _ in 1 2 3 4 5 6 7 8 9 10; do p="${p#* }"; done ;;
      '? '*) p="${rec#? }" ;;
    esac
    case "$p" in ''|.claude/autopilot/*|*/.claude/autopilot/*) continue ;; esac
    if [ -f "$stamp" ] && [ "$top/$p" -nt "$stamp" ]; then touched=1; break; fi
  done < "$st"
  rm -f "$st"
fi
gitmoved=1
if [ -n "$gitst" ] && [ "$touched" = 0 ] && [ "$prev" = "$gitst" ]; then gitmoved=0; fi
idle=0
[ -f "$idlef" ] && read -r idle < "$idlef"
digits "$idle"; idle="${R:-0}"
# Waiting for its own background agents is not spinning (Arena, 01.12: a review subagent ran in the background, the
# model stopped six times in 15 s waiting for its result, and the idle check switched a 20-minute run off after 4).
# With a background agent of this session still running, the stop is let through and not counted (progress, if
# any, resets the count): the agent's completion notice wakes the session up again. Agents only — a background shell
# (a dev server) or a monitor may never finish.
# Source 1, preferred (issue #34): the Stop input's own background_tasks array, Claude Code's live task registry: a
# "type":"subagent" entry in it is an agent in flight. Present only when the registry is reachable; an input cut at
# 1 MiB may have lost it, so then it is not trusted. Read with the builtin regex: no fork. The structural marker cannot
# come from text (inside a JSON string every quote is escaped), and no other Stop input field has a "type".
# Source 2, older Claude Code without the field: Claude Code's own structured transcript records (the launch result's
# "status":"async_launched","agentId", and the queued notification or hand-back naming that id), never text the model
# wrote. The transcript is written asynchronously and may lag the conversation (hooks documentation), so its last
# entries can be missing at this stop: see the re-read and the expiry below. Unknown format or no transcript: counted.
bgsrc=""; bgsig=""
bgwait() {
  local re='"background_tasks"[[:space:]]*:[[:space:]]*\[' a n
  if [ "${#input}" -lt 1048576 ] && [[ $flat =~ $re ]]; then
    bgsrc=field; bgsig=""; re='"type"[[:space:]]*:[[:space:]]*"subagent"'
    [[ $flat =~ $re ]]; return
  fi
  bgsrc=""; bgsig=""
  [ -n "$tpath" ] && [ -f "$tpath" ] && [ ! -L "$tpath" ] || return 1
  bgsrc=transcript
  # In transcript order, the last event per agent decides: a launch ("async_launched") or a resume through SendMessage
  # ("resumedAgentId") opens a wait; its final notice closes it: a hand-back (an enqueued <agent-message from=...>,
  # always final), a task_notification record, or an enqueued <task-notification> — decided by that notification's
  # own <summary> element, never by a phrase anywhere in the line (review 35, M3: a hand-back that quoted the interim
  # phrase kept its agent "running" for good). A summary ending in "is waiting on its own background work" is interim
  # and changes nothing (seen 14.12: the agent still works); "was resumed by the user" reopens the wait. Prints, while a
  # wait is open, the newest agent event and the newest notice of any background task ("<kind>:<id>@<timestamp>" each).
  bgsig="$(tail -c 4000000 "$tpath" 2>/dev/null | awk '
    function key(k, id,   r) {
      r = k ":" id "@"
      if (match(line, /"timestamp":"[0-9A-Za-z:.+-]+"/)) r = r substr(line, RSTART + 13, RLENGTH - 14)
      return r }
    function ev(k, id) { last = key(k, id); if (k != "L") note = last }
    { line = $0
      s = line
      while (match(s, /"status":"async_launched","agentId":"[A-Za-z0-9_-]+"|"resumedAgentId":"[A-Za-z0-9_-]+"/)) {
        m = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        sub(/"$/, "", m); sub(/.*"/, "", m); st[m] = 1; ev("L", m) }
      i = index(line, "\"content\":\"")
      if (index(line, "{\"type\":\"queue-operation\",\"operation\":\"enqueue\"") == 1 && i > 0) {
        c = substr(line, i + 11)
        if (match(c, /^<agent-message from=\\"[A-Za-z0-9_-]+\\"/)) {
          m = substr(c, 23, RLENGTH - 24); st[m] = 0; ev("H", m)
        } else if (index(c, "<task-notification>") == 1 && match(c, /<task-id>[A-Za-z0-9_-]+<\/task-id>/)) {
          m = substr(c, RSTART + 9, RLENGTH - 19); sm = ""; j = index(c, "<summary>"); note = key("T", m)
          if (j > 0) { sm = substr(c, j + 9); k = index(sm, "</summary>"); if (k > 0) sm = substr(sm, 1, k - 1); else sm = "" }
          if (sm ~ /\\" is waiting on its own background work$/) { if (m in st) ev("I", m) }
          else if (sm ~ /\\" was resumed by the user$/) { st[m] = 1; ev("R", m) }
          else if (m in st) { st[m] = 0; ev("N", m) }
        }
      }
      s = line
      while (match(s, /"subtype":"task_notification","task_id":"[A-Za-z0-9_-]+"/)) {
        m = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        sub(/"$/, "", m); sub(/.*"/, "", m); note = key("T", m); if (m in st) { st[m] = 0; ev("N", m) } }
    }
    END { for (k in st) if (st[k] == 1) { print last " " note; exit 0 } }' 2>/dev/null)"
  a="${bgsig%% *}"; n=""; case "$bgsig" in *" "*) n="${bgsig#* }" ;; esac
  a="${a//[!A-Za-z0-9:._@+-]/}"; n="${n//[!A-Za-z0-9:._@+-]/}"; n="${n:0:160}"
  bgsig="${a:0:160} ${n:--}"
  [ -n "$a" ]
}
# A transcript-read wait is bounded (review 35, M3): an agent that died with its process (a --continue session) or a
# notice this reading misses would otherwise let every stop through, uncounted, for good. A let-through stop ends the
# turn, so the next stop needs a wake-up: a notice (a shell's, a monitor's, an agent's) or the user, a cron, the phone.
# The wait expires after 6 stops in a row let through with no new notice of any background task in between, or 2 hours
# after the newest agent event; then stops count again and the reason says so. A wait from the live registry
# (source 1) needs no bound: its agents are really running and their notice comes.
bgexpired() {   # -> 0: this transcript-read wait has expired; otherwise records one more let-through stop in .bgwait
  [ "$bgsrc" = transcript ] || return 1
  local t="" c="" s="" q="" a="${bgsig%% *}" n="${bgsig#* }"
  [ -f "$bgf" ] && [ ! -L "$bgf" ] && { IFS=' ' read -r -n 512 t c s q < "$bgf"; } 2>/dev/null
  digits "$t"; t="${R:-0}"; digits "$c"; c="${R:-0}"; q="${q%"$cr"}"
  if [ "$s" != "$a" ] || [ "$t" -gt "$now" ]; then t="$now"; c=0; fi
  [ "$q" = "$n" ] || c=0
  if [ "$c" -ge 6 ] || [ $((now - t)) -ge 7200 ]; then return 0; fi
  [ -L "$bgf" ] || [ -d "$bgf" ] || printf '%s %s %s\n' "$t" $((c + 1)) "$bgsig" > "$bgf" 2>/dev/null
  return 1
}
# Headless sessions (claude -p, the Agent SDK) are the exception (Arena v8, 10.12, issue #24): there the process exits
# after a stop that is let through, the completion notice never resumes it, and a run with a deadline ended hours
# early. So there the stop is blocked instead (the model collects the agent in the foreground) and counted as usual:
# the spinning limit below still bounds it. (headless() is defined above, before pacing, which has the same exception.)
fgwait=0; bgnote=""; bgw=1
bgwait && bgw=0
# A lagging transcript (issue #34), read once more after 0.2 s, only where its missing last entries would decide wrongly:
# - it shows a wait: the turn that ends now may have taken the agent's final notice already, and that line may not be
#   written yet; letting the stop through would leave the session idle with no notice left to wake it. (The session
#   is about to idle anyway, so the pause costs nothing visible.)
# - it shows none, and this stop would switch autopilot off for spinning: an agent launched in the turn's last tool
#   call may not be written yet.
# Every other stop pays nothing; the Stop input's registry (source 1) needs no re-read.
if [ "$bgsrc" = transcript ]; then
  if [ "$bgw" = 0 ] || { [ "$idlemax" -gt 0 ] && [ $((idle + 1)) -ge "$idlemax" ] && ! { [ "$logmoved" = 1 ] && [ "$gitmoved" = 1 ]; }; }; then
    sleep 0.2 2>/dev/null || sleep 1
    bgw=1; bgwait && bgw=0
  fi
fi
# With progress too (seen 14.12): blocking a session that just logged and committed, while its agents still work, only
# cost a turn that re-read the whole context to say "waiting"; the notice wakes it, and the progress resets the count.
if [ "$bgw" = 0 ]; then
  if headless; then fgwait=1
  elif bgexpired; then
    bgnote="The wait for a background agent of this session has expired: its launch is in the transcript, but nothing from it for 2 hours, or 6 stops in a row with no notice in between, so it has most likely finished unnoticed or died with its process; your stops count again. Check it once without blocking (TaskOutput with block=false, or its output file), use its result if there is one, and go on with the plan. "
  else
    if [ "$logmoved" = 1 ] && [ "$gitmoved" = 1 ]; then idle=0; echo 0 > "$idlef"; fi
    [ -n "$gitst" ] && printf '%s' "$gitst" > "$progf"
    : > "$stamp"; fidle="$idle"; fprog=false; flight round wait
    exit 0
  fi
else
  { [ -e "$bgf" ] || [ -L "$bgf" ]; } && rm -f "$bgf"   # no wait: a later one starts its own count
fi
if [ "$logmoved" = 1 ] && [ "$gitmoved" = 1 ]; then idle=0; else idle=$((idle + 1)); fi
[ -n "$gitst" ] && printf '%s' "$gitst" > "$progf"
echo "$idle" > "$idlef"; : > "$stamp"
fidle="$idle"; fprog=false; [ "$idle" = 0 ] && fprog=true

if [ "$idlemax" -gt 0 ] && [ "$idle" -ge "$idlemax" ]; then
  offblock "$bgnote$idle stop attempts in a row without progress (no log entry or no change to the project's files): autopilot is spinning and is now OFF to save limits. Update $logref and briefly explain to the user, in their language, what blocks progress and what you need from them."
fi
if [ "$fgwait" = 1 ]; then
  flight round fgwait
  spin=""; [ "$idlemax" -gt 0 ] && spin=" Stops without progress still count: $idle of $idlemax in a row so far, and at $idlemax autopilot switches off."
  fit "AUTOPILOT IS ON and a background agent of this session is still running, but this session is headless (claude -p or the SDK): if you end your turn, the process exits, the agent's completion notice never arrives and the run ends early. Do not end your turn: wait for the agent in the foreground — with a blocking wait your tools offer (TaskOutput with block=true on its id; or Monitor until its output file shows it finished), or take other unfinished items from $logref meanwhile and collect it after — then go on with the plan, and in this headless session start further agents in the foreground (no run_in_background).$spin $flagref" "$wtnote$wtfix" "$convnote" "$signnote" "$limnote" "$dbnote" "$burnnote"
  block "$R"
fi
flight round
# Denial breaker (scripts/autopilot-denials.sh, denial_breaker=on): the guards' denials tripped it in this run, so remind
# once; .denials-told keeps it quiet until the next start removes both. Builtins only.
denote=""
if [ -f "$d/.denials-trip" ] && [ ! -L "$d/.denials-trip" ] && [ ! -e "$d/.denials-told" ] && [ ! -L "$d/.denials-told" ]; then
  denote=" Denial breaker: Autopilot's guards kept denying the same kind of step in this run. Do not retry variants of a denied step: park it under Stuck in $logref (what you tried, why it was refused) and go on with the next plan item."
  { : > "$d/.denials-told"; } 2>/dev/null
fi
if [ "$idlemax" -gt 0 ] && [ "$idle" -ge $(((idlemax + 1) / 2)) ]; then
  fit "${bgnote}Autopilot is ON, but you are trying to stop without progress ($idle attempts in a row; progress means real changes to the project plus a log entry). Do not stop: take the most valuable plan item or run a strict review and find new work. If something depends on the user, put it under 'Waiting for you' and do what does not. $flagref" "$wtnote$wtfix" "$convnote" "$signnote" "$denote" "$limnote" "$dbnote" "$burnnote" "$pacenote"
  block "$R"
fi

# Oscillation check (rare, bounded, never fatal): scripts/autopilot-churn.sh looks for code that keeps flipping across the
# run's commits. It runs only with a valid run file (rtag), on a stop that made progress, on every 5th such stop and on a
# HEAD not analysed yet; the one `git rev-parse` fork happens only on that rare path, the analysis itself is cut off
# after 4 s. State: $d/.churn = "<progress stops since the last check> <HEAD last analysed> <run tag>"; a new run tag resets it.
churnnote=""
if [ "$idle" = 0 ] && [ -n "$gitst" ] && [ -n "$rtag" ] && [ ! -L "$d/.churn" ]; then
  cn=0; clast=""; ctag=""; [ -f "$d/.churn" ] && read -r cn clast ctag < "$d/.churn"
  [ "$ctag" = "$rtag" ] || { cn=0; clast=""; }
  digits "$cn"; cn=$(( ${R:-0} + 1 ))
  if [ "$cn" -ge 5 ]; then
    chead="$(git_ -C "$groot" rev-parse -q --verify HEAD 2>/dev/null)" || chead=""
    if [ -n "$chead" ] && [ "$chead" != "$clast" ]; then
      clast="$chead"; cn=0
      tmo=""; command -v timeout >/dev/null 2>&1 && tmo="timeout 4"
      if [ -f "${0%/*}/autopilot-churn.sh" ]; then
        co="$($tmo bash "${0%/*}/autopilot-churn.sh" --repo "$groot" --tag "$rtag" --top 2 2>/dev/null)" || co=""
        if [ -n "$co" ]; then
          cw=""
          while IFS=$'\t' read -r _ _ cfile cfrom cto; do [ -n "$cfile" ] && cw="${cw:+$cw, }$cfile:$cfrom-$cto"; done <<< "$co"
          [ -n "$cw" ] && churnnote=" Churn: the same code keeps flipping ($cw) — stop patching: write adversarial tests first, replace general rules with explicit lists, or redesign."
        fi
      fi
    fi
  fi
  echo "$cn $clast $rtag" > "$d/.churn" 2>/dev/null
fi

fit "${bgnote}AUTOPILOT IS ON: the user has not switched it off, so do not end your turn. They asked to switch it off ('turn off autopilot' / «выключи автопилот» / /autopilot:stop, or a message of theirs asking to switch autopilot off; if the hook refuses your stop, ask them to type /autopilot:stop) → section 9 of the autopilot skill (a bare stop/стоп only pauses: end the answer); a question → answer from the log and go on. Otherwise: the most valuable unfinished item in $logref (empty plan: strict review), build it, verify it for real against the quality gates, log it, commit only your files (rules forgotten after a compaction: reopen the autopilot skill). No questions, no reports, never say 'done' — the one exit is the Convergence rule of section 6 (write 'converged' to the stop file; the hook checks the recorded review). $flagref" "$wtnote$wtfix" "$convnote" "$signnote" "$denote" "$limnote" "$dbnote" "$burnnote" "$pacenote" "$churnnote"
block "$R"
```
<!-- end: scripts/autopilot-stop.sh -->

## `~/.claude/hooks/autopilot-statusline.sh`

<!-- begin: scripts/autopilot-statusline.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — status line: saves subscription-limit percentages for the autopilot hook
# and shows the user's previous status line (if any) or the percentages, with "● autopilot: on" in front while it runs
# (with "verified X/Y · claimed Z/Y" from .claude/autopilot/bar-status once the bar's checks have been run).
# In any other session in that project it shows "⚠ autopilot: left on" while the run's own session is gone (dead, by
# autopilot-watchdog.sh next to it; cached for a minute) and "silent (waiting)" while it waits on the 5-hour limit or its user.
# https://github.com/Vobank/claude-code-autopilot
# Pure bash parsing (no sed/grep forks) — status lines refresh often and forks are slow on Windows.
input=""; { : 9<&0; } 2>/dev/null && input="$(cat)"   # a closed stdin is not read (its $(...) pipe would take fd 0)
cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'   # ANSI-C quotes only outside ${...}: bash 3.2 does not expand them inside
esc=$'\033'
flat="${input//$cr/}"; flat="${flat//$nl/}"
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
  new="five_pct=$fp${nl}five_reset=$fr${nl}week_pct=$wp${nl}week_reset=$wr"
  old=""; [ -f "$u" ] && old="$(< "$u")"
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  was=""; case "$old" in *"updated="*) was="${old##*updated=}"; was="${was%%[!0-9]*}"; was="${was:0:12}" ;; esac
  # Write when the numbers change, and at least once a minute anyway: the hook treats data older than
  # 15 minutes as stale, so `updated=` must say when the numbers were last seen, not last changed.
  if [ "${old%"${nl}"updated=*}" != "$new" ] || [ -z "$was" ] || [ $((now - 10#$was)) -ge 60 ]; then
    printf '%s\nupdated=%s\n' "$new" "$now" > "$u.$$" && mv -f "$u.$$" "$u"   # unique temp file per process
  fi
fi

lang=""; sched=""; spon=""   # one read of the conf serves all: lang= (first line wins), the schedule= lines, a spend cap
if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  langset=0
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"
    case "$k" in
      lang)     if [ "$langset" = 0 ]; then langset=1; lang="${v//[[:space:]]/}"; fi ;;
      schedule) v="${v//$cr/}"; v="${v#"${v%%[![:space:]]*}"}"; if [ -n "$v" ]; then sched="$sched$v$nl"; fi ;;
      spend_limit_usd|spend_per_hour_usd) case "${v//[[:space:]]/}" in *[1-9]*) spon=1 ;; esac ;;
    esac
  done < <(confcat)
fi
# The session's cost for the Stop hook's spend cap (#87): only while spend_limit_usd or spend_per_hour_usd is set, from
# cost.total_cost_usd, in <config>/autopilot-spend/<session id> (cost=, at=), when it changes and at least once a minute.
if [ -n "$spon" ]; then
  str session_id; ssid="$R"; win cost; scost=""
  re='"total_cost_usd"[[:space:]]*:[[:space:]]*([0-9]+(\.[0-9]+)?)((e|E)(-|\+)?([0-9]+))?'
  if [[ $R =~ $re ]]; then   # JavaScript writes a tiny cost as 1e-7: a negative exponent is under a cent, a positive one is refused
    scost="${BASH_REMATCH[1]}"; case "${BASH_REMATCH[3]}:${BASH_REMATCH[5]}" in :*) ;; *:-) scost=0 ;; *) scost="" ;; esac
  fi
  case "$ssid" in ''|*[!A-Za-z0-9_-]*) scost="" ;; esac
  sdir="$cfgdir/autopilot-spend"
  if [ -n "$scost" ] && [ ! -L "$sdir" ] && { [ -d "$sdir" ] || mkdir -p "$sdir" 2>/dev/null; }; then
    sf="$sdir/$ssid"; snow="${EPOCHSECONDS:-}"; [ -n "$snow" ] || snow="$(date +%s)"; sold=""; sat=""
    if [ -f "$sf" ] && [ ! -L "$sf" ]; then
      while IFS= read -r ln || [ -n "$ln" ]; do case "$ln" in cost=*) sold="${ln#cost=}" ;; at=*) sat="${ln#at=}"; sat="${sat%%[!0-9]*}" ;; esac; done < "$sf"
    fi
    if [ "$sold" != "$scost" ] || [ -z "$sat" ] || [ $((snow - 10#${sat:0:12})) -ge 60 ]; then
      [ -L "$sf" ] || { printf 'cost=%s\nat=%s\n' "$scost" "$snow" > "$sf.$$" && mv -f "$sf.$$" "$sf" || rm -f "$sf.$$"; } 2>/dev/null
    fi
  fi
fi
case "$lang" in ru|RU|Ru|rU) lang=ru ;; esac   # the panel matches case-insensitively too
if [ "$lang" = ru ]; then l5="5ч"; lw="неделя"; else l5="5h"; lw="week"; fi

# Autopilot marker: the project directory has an active flag.
str project_dir; proj="$R"; if [ -z "$proj" ]; then str current_dir; proj="$R"; fi
# Shown only in the session that owns the run (or while the flag has no owner yet). A linked `.claude`, state
# directory or flag is ignored, as the hook ignores it (a cloned repository could point it at another project).
mark=""; own=0; ind=""   # mark: extras on the right (verified/claimed, schedule rule); ind: the left indicator "● autopilot: on" / "autopilot: paused" / "autopilot: off" (English, dim)
if [ -n "$proj" ] && [ -f "$proj/.claude/autopilot/on" ] && [ ! -L "$proj/.claude/autopilot/on" ] \
   && [ ! -L "$proj/.claude/autopilot" ] && [ ! -L "$proj/.claude" ]; then
  str session_id; me="$R"; owner=""; i=0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do   # bounded, like the hook
    i=$((i + 1)); ln="${ln#"$bom"}"
    case "$ln" in session=*) owner="${ln#session=}"; owner="${owner%"$cr"}"; break ;; esac
  done < "$proj/.claude/autopilot/on"
  case "$owner" in *[!A-Za-z0-9_-]*) owner="" ;; esac
  # Mirror the hook: owned runs show only in the owner; an unowned flag only where no session id is known.
  if { [ -n "$owner" ] && [ "$owner" = "$me" ]; } || { [ -z "$owner" ] && [ -z "$me" ]; }; then
    own=1; ind="${esc}[2;32m●${esc}[0m autopilot: on"   # one marker only: the left indicator (a "▶ autopilot" on the right repeated it)
    [ -f "$proj/.claude/autopilot/paused-user" ] && [ ! -L "$proj/.claude/autopilot/paused-user" ] && ind="autopilot: paused"   # the user said a bare "stop"
    pf="$proj/.claude/autopilot/.pace"   # a pacing pause (ADR 0006): "<resume epoch> <cause> ...": show it while the resume time is ahead
    if [ -f "$pf" ] && [ ! -L "$pf" ]; then
      pr=""; { IFS=' ' read -r -n 32 pr _ < "$pf"; } 2>/dev/null || :
      pr="${pr%"$cr"}"; pnow="${EPOCHSECONDS:-}"; [ -n "$pnow" ] || pnow="$(date +%s)"
      case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then pnow="$AUTOPILOT_TEST_NOW"; fi ;; esac
      case "$pr" in ''|*[!0-9]*) ;; *)
        if [ "${#pr}" -le 12 ] && [ "$((10#$pr))" -gt "$pnow" ] && [ "$((10#$pr))" -le $((pnow + 18000)) ]; then
          ph="$(date -d "@$((10#$pr))" +%H:%M 2>/dev/null || date -r "$((10#$pr))" +%H:%M 2>/dev/null)"
          [ -n "$ph" ] && ind="autopilot: pacing pause until $ph"
        fi ;; esac
    fi
    [ -f "$proj/.claude/autopilot/api-error" ] && [ ! -L "$proj/.claude/autopilot/api-error" ] && ind="autopilot: stalled (API error)"   # StopFailure (#33); the next Stop round clears it
  fi
  # Another session's run: is that session still there? autopilot-watchdog.sh (next to this script: the start copies it
  # with it) answers alive, silent or dead; the answer is cached for a minute in <config>/autopilot-watch, so a status
  # line that refreshes often forks it at most once a minute. Reporting only: a live run of another session shows nothing.
  wdog="${BASH_SOURCE[0]%/*}/autopilot-watchdog.sh"
  if [ "$own" = 0 ] && [ -n "$owner" ] && [ -f "$wdog" ]; then
    wnow="${EPOCHSECONDS:-}"; [ -n "$wnow" ] || wnow="$(date +%s)"
    wdc="$cfgdir/autopilot-watch"; wdt=""; wdo=""; wds=""; wdp=""
    if [ -f "$wdc" ] && [ ! -L "$wdc" ]; then { IFS=' ' read -r wdt wdo wds wdp < "$wdc"; } 2>/dev/null; fi
    case "$wdt" in ''|*[!0-9]*) wdt=0 ;; esac
    if [ "$wdo" != "$owner" ] || [ "$wdp" != "$proj" ] || [ $((wnow - 10#$wdt)) -ge 60 ] || [ $((10#$wdt)) -gt "$wnow" ]; then
      wds="$(bash "$wdog" "$proj" 2>/dev/null)"; wds="${wds%%"$nl"*}"; wds="${wds#state=}"; wds="${wds%% *}"
      case "$wds" in off|alive|silent|dead) ;; *) wds=unknown ;; esac
      [ -L "$wdc" ] || { printf '%s %s %s %s\n' "$wnow" "$owner" "$wds" "$proj" > "$wdc.$$" && mv -f "$wdc.$$" "$wdc" || rm -f "$wdc.$$"; } 2>/dev/null
    fi
    case "$wds" in
      dead)   ind="${esc}[33m⚠ autopilot: left on, its session is gone (/autopilot:status)${esc}[0m" ;;
      silent) ind="autopilot: on in another session, silent (waiting)" ;;
    esac
  fi
  # Verified vs claimed bar criteria, from the last autopilot-verify-bar.sh run (header lines only, bounded).
  bs="$proj/.claude/autopilot/bar-status"
  if [ "$own" = 1 ] && [ -f "$bs" ] && [ ! -L "$bs" ]; then
    bt=""; bc=""; bv=""; i=0
    while [ "$i" -lt 8 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in total=*) bt="${ln#total=}" ;; claimed=*) bc="${ln#claimed=}" ;; verified=*) bv="${ln#verified=}" ;; esac
    done < "$bs"
    case "$bt$bc$bv" in *[!0-9]*|'') ;; *)
      if [ -n "$bt" ] && [ -n "$bc" ] && [ -n "$bv" ] && [ "${#bt}" -le 4 ] && [ "$bt" -gt 0 ]; then
        if [ "$lang" = ru ]; then mark="проверено $bv/$bt · заявлено $bc/$bt"; else mark="verified $bv/$bt · claimed $bc/$bt"; fi
      fi ;;
    esac
  fi
fi
# Off: a log from an earlier run, no flag (never for the home directory, where a stray log is not a project's).
if [ -z "$ind" ] && [ -n "$proj" ] && [ "$proj" != "$HOME" ] && [ ! -e "$proj/.claude/autopilot/on" ] \
   && { { [ -f "$proj/.claude/autopilot/log.md" ] && [ ! -L "$proj/.claude/autopilot" ] && [ ! -L "$proj/.claude" ]; } \
        || { [ -f "$proj/.autopilot/log.md" ] && [ ! -L "$proj/.autopilot" ]; }; }; then ind="autopilot: off"; fi   # #93: either log
# deliver=pr: the run ended as a pull request (autopilot-deliver.sh wrote .claude/autopilot/pr): show its number and state
if [ "$ind" = "autopilot: off" ] && [ -f "$proj/.claude/autopilot/pr" ] && [ ! -L "$proj/.claude/autopilot/pr" ]; then
  # only the PR of the run the run file names (a later run that did not deliver must not show an earlier run's PR)
  prn=""; prb=""; rtg=""; prs=""
  while IFS= read -r -n 256 ln || [ -n "$ln" ]; do ln="${ln%$'\r'}"; case "$ln" in number=*) [ -z "$prn" ] && prn="${ln#number=}" ;; branch=*) [ -z "$prb" ] && prb="${ln#branch=}" ;; state=*) [ -z "$prs" ] && prs="${ln#state=}" ;; esac; done < "$proj/.claude/autopilot/pr"
  case "$prs" in draft|ready) prs=" ($prs)" ;; *) prs="" ;; esac   # as delivery last saw it; anything else: no word at all
  [ -f "$proj/.claude/autopilot/run" ] && while IFS= read -r -n 256 ln || [ -n "$ln" ]; do ln="${ln%$'\r'}"; case "$ln" in tag=*) rtg="${ln#tag=}"; break ;; esac; done < "$proj/.claude/autopilot/run"
  case "$rtg" in autopilot-start-?*) [ "$prb" = "autopilot/${rtg#autopilot-start-}" ] || prn="" ;; *) prn="" ;; esac
  case "$prn" in ''|*[!0-9]*) ;; *) [ "${#prn}" -le 9 ] && ind="$ind · PR #$prn$prs" ;; esac
fi

# Active schedule= rule (autopilot-schedule.sh next to this script; without it no rule is shown). The weekly reset
# comes from the usage file, like the hook's, so both pick the same rule. A line that does not parse is shown as such.
rule=""; lib="${BASH_SOURCE[0]%/*}/autopilot-schedule.sh"
if [ -n "$sched" ] && [ -f "$lib" ]; then
  # shellcheck source=autopilot-schedule.sh
  . "$lib"
  tnow="${EPOCHSECONDS:-}"; [ -n "$tnow" ] || tnow="$(date +%s)"
  case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then tnow="$AUTOPILOT_TEST_NOW"; fi ;; esac
  twr=0; tfr=0
  if [ -f "$u" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      case "$ln" in week_reset=*) twr="${ln#*=}"; twr="${twr%%.*}"; twr="${twr%"$cr"}" ;; five_reset=*) tfr="${ln#*=}"; tfr="${tfr%%.*}"; tfr="${tfr%"$cr"}" ;; esac
    done < "$u"
    case "$twr" in ''|*[!0-9]*) twr=0 ;; *) twr=$((10#${twr:0:12})) ;; esac   # "0176..." by hand: decimal, never octal
    case "$tfr" in ''|*[!0-9]*) tfr=0 ;; *) tfr=$((10#${tfr:0:12})) ;; esac
  fi
  sched_ctx "$cfgdir" "$tnow" "$tfr"
  sched_pick "$tnow" "$twr"
  if [ -n "$SCH_BAD" ]; then rule="⏱ ✗ $SCH_BAD"; elif [ -n "$SCH_RULE" ]; then rule="⏱ $SCH_RULE"; fi
fi
[ -n "$rule" ] && mark="${mark:+$mark · }$rule"

orig="$cfgdir/hooks/autopilot-statusline-orig.sh"
if [ -f "$orig" ] && [ -z "${AUTOPILOT_STATUSLINE:-}" ]; then
  # The user's previous status line. The guard variable stops infinite recursion if that command
  # turns out to be this very script.
  prev="$(printf '%s' "$input" | AUTOPILOT_STATUSLINE=1 bash "$orig")"
  if [ -n "$mark" ]; then prev="${prev:+$prev · }$mark"; fi
  printf '%s\n' "${ind:+$ind${prev:+ · }}$prev"
else
  out=""
  [ -n "$fp" ] && out="$l5: ${fp%%.*}%"
  [ -n "$wp" ] && out="${out:+$out · }$lw: ${wp%%.*}%"
  [ -n "$mark" ] && out="${out:+$out · }$mark"
  printf '%s\n' "${ind:+$ind${out:+ · }}$out"
fi
```
<!-- end: scripts/autopilot-statusline.sh -->

## `~/.claude/hooks/autopilot-settle.sh`

<!-- begin: scripts/autopilot-settle.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — settle the run's identity file before the autopilot flag is deleted.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-settle.sh <project root>     (absolute path: the shell may be inside the run's worktree)
# Run by: the stop flow (/autopilot:stop step 1, the autopilot skill's Stopping step 1) right before it deletes
#         <project root>/.claude/autopilot/on. The Stop hook runs the same code (the settle block below) whenever it
#         switches autopilot off itself (panel or phone Stop, deadline, limits, spinning).
# Effect: see the settle block. Prints nothing, never prints the nonce, changes nothing in git; exits 0 (1 only for a
#         missing argument or a project root that is not a directory).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

cr=$'\r'; bom=$'\xef\xbb\xbf'
# --- begin settle (identical in autopilot-stop.sh and autopilot-settle.sh; tests/run.sh compares them) ---
# settle <state folder>: settles the run file <state folder>/run while the flag <state folder>/on still exists — once the
# flag is gone, an earlier run's leftover run file could no longer be told from this run's (runid). The flag and the run
# file are read the way runid reads them (bounded, never through a link, CR and BOM stripped; the flag's LAST nonce=
# line, letters, digits, _ and - only, at least 8 characters, not the skill's example value; the run file's first
# flag= and stopped= lines). When the run file's flag= is the last 6 characters of that nonce, stopped=<that stamp> is
# appended (once: a file that already has it is left alone; after a newline if the last line lacked one), which the report and the doctor require of a stamped run
# file once the flag is gone. Otherwise — no flag= line, another stamp, or a stopped= line naming another stamp — the
# file is an earlier run's leftover (or not one the flows wrote) and is moved aside to run.stale-<epoch> (never over an
# existing name), so nothing after this trusts it; so is a run file of 16 lines or more (longer than runid reads). No run file, a linked one, no flag, or a flag without a usable nonce
# (older runs, the example value): nothing is changed. Builtins only, except one mv (and date on bash < 5) when a file
# is moved aside. No git.
settle() {
  local f="$1/run" fl="$1/on" ln i=0 fn="" rflag="" rstop="" ts dst n=0 nonl=0 big=0 rc=0 full=0
  { [ -f "$f" ] && [ ! -L "$f" ] && [ -f "$fl" ] && [ ! -L "$fl" ]; } || return 0
  while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
    case "$ln" in nonce=*) fn="${ln#nonce=}" ;; esac
  done < "$fl"
  case "$fn" in *[!A-Za-z0-9_-]*) fn="" ;; esac
  { [ "${#fn}" -ge 8 ] && [ "$fn" != k3v9q2xw7m4p ]; } || return 0
  i=0
  {
    # the same reading as runid: at most 16 reads of up to 1024 characters (a longer line counts once per 1024)
    while [ "$i" -lt 16 ]; do
      rc=0; IFS= read -r -n 1024 ln || rc=1
      if [ "$rc" = 1 ]; then
        # end of file: a last line without its newline, or a full 1024-character read that was not followed by one
        { [ -n "$ln" ] || [ "$full" = 1 ]; } && nonl=1
        [ -n "$ln" ] || break
      fi
      full=0; [ "${#ln}" -ge 1024 ] && full=1
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        flag=*)    [ -z "$rflag" ] && rflag="${ln#flag=}" ;;
        stopped=*) [ -z "$rstop" ] && rstop="${ln#stopped=}" ;;
      esac
    done
    # 16 reads or more: stopped= would be line 17+, outside the window runid reads, so malformed (moved aside below)
    [ "$i" -ge 16 ] && big=1
  } < "$f"
  # a file that already carries this stamp's stopped= is settled, whatever its size: a second settle changes nothing
  [ -n "$rstop" ] && [ "$rstop" = "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && return 0
  if [ "$big" = 0 ] && [ -n "$rflag" ] && [ "${fn: -6}" = "$rflag" ] && { [ -z "$rstop" ] || [ "$rstop" = "$rflag" ]; }; then
    if [ -z "$rstop" ]; then
      # a last line without its newline gets one first, so stopped= is a line of its own
      if [ "$nonl" = 1 ]; then { printf '\nstopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null
      else { printf 'stopped=%s\n' "$rflag" >> "$f"; } 2>/dev/null; fi
    fi
    return 0
  fi
  ts="${EPOCHSECONDS:-}"; [ -n "$ts" ] || ts="$(date +%s)"
  dst="$1/run.stale-$ts"
  while [ -e "$dst" ] || [ -L "$dst" ]; do
    n=$((n + 1)); [ "$n" -le 99 ] || return 0
    dst="$1/run.stale-$ts-$n"
  done
  mv -f "$f" "$dst" 2>/dev/null
  return 0
}
# --- end settle ---

[ -n "${1:-}" ] || { echo "usage: autopilot-settle.sh <project root>" >&2; exit 1; }
p="${1//\\//}"   # a Windows path (C:\Users\...) works too
[ -d "$p" ] || { echo "autopilot-settle: no such directory: $1" >&2; exit 1; }
# A linked .claude or state folder is never the run's own (the hook ignores the run then too): leave it alone.
{ [ -L "$p/.claude" ] || [ -L "$p/.claude/autopilot" ]; } && exit 0
settle "$p/.claude/autopilot"
exit 0
```
<!-- end: scripts/autopilot-settle.sh -->

## `~/.claude/hooks/autopilot-selftest.sh`

<!-- begin: scripts/autopilot-selftest.sh -->
```bash
#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — self-test: runs the Stop hook and the status-line script in a temporary home; in a
# plugin install (hooks/hooks.json above the scripts folder) also the guard probe (autopilot-guard-probe.sh).
# Usage:  bash autopilot-selftest.sh [scripts folder]   (default: the folder this script is in)
# Output: one line, "selftest ok: ..." (exit 0) or "selftest FAIL: ..." (exit 1). Writes only in a temporary
#         directory it removes; never reads or writes the real config or any project. Paths may contain spaces.
d="${1:-$(cd "$(dirname "$0")" 2>/dev/null && pwd)}"
for f in autopilot-stop.sh autopilot-statusline.sh; do
  [ -f "$d/$f" ] || { echo "selftest FAIL: $d/$f is missing"; exit 1; }
done
T="$(mktemp -d 2>/dev/null)" || { echo "selftest FAIL: cannot create a temporary directory"; exit 1; }
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/.claude/autopilot"; printf 'session=t\n' > "$T/.claude/autopilot/on"
hook="$(echo '{"session_id":"t"}' | HOME="$T" CLAUDE_CONFIG_DIR="$T/.claude" CLAUDE_PROJECT_DIR="$T" bash "$d/autopilot-stop.sh" 2>&1)"
line="$(echo '{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":9999999999}}}' | HOME="$T" CLAUDE_CONFIG_DIR="$T/.claude" bash "$d/autopilot-statusline.sh" 2>&1)"
case "$hook" in *'"decision":"block"'*) ;; *) echo "selftest FAIL: the Stop hook did not block a held run: ${hook:0:120}" | tr '\n\r' '  '; echo; exit 1 ;; esac
case "$line" in *'5h: 12%'*) ;; *) echo "selftest FAIL: the status line printed no limit figures: ${line:0:120}" | tr '\n\r' '  '; echo; exit 1 ;; esac
gok=""
if [ -f "$d/../hooks/hooks.json" ] && [ -f "$d/autopilot-guard-probe.sh" ]; then
  nl=$'\n'; g="$(bash "$d/autopilot-guard-probe.sh" "$d/.." 2>&1)" || { echo "selftest FAIL: ${g%%"$nl"*}"; exit 1; }
  gok=", guards stop their probes"
fi
echo "selftest ok: Stop hook holds a run (decision: block), status line shows 5h: 12%$gok"
```
<!-- end: scripts/autopilot-selftest.sh -->
