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
