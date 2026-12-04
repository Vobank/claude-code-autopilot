#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — status line: saves subscription-limit percentages for the autopilot hook
# and shows the user's previous status line (if any) or the percentages, plus an "autopilot" marker while it runs
# (with "verified X/Y · claimed Z/Y" from .claude/autopilot/bar-status once the bar's checks have been run).
# https://github.com/Vobank/claude-code-autopilot
# Pure bash parsing (no sed/grep forks) — status lines refresh often and forks are slow on Windows.
input="$(cat)"
cr=$'\r'; nl=$'\n'; bom=$'\xef\xbb\xbf'   # ANSI-C quotes only outside ${...}: bash 3.2 does not expand them inside
esc=$'\033'
flat="${input//$cr/}"; flat="${flat//$nl/}"
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
# confcat: the effective autopilot.conf, one setting per line: autopilot.conf itself, then the [autopilot] section of the
# family profile <config>/vobank.conf as key=value lines for the keys autopilot.conf does not set (schedule= counts as
# one key) — autopilot.conf always wins, whatever order a reader resolves. The profile is read the way fresh-web and arms
# read theirs: not a link, at most 64 KiB, the section name in any case, "key = value" or "key: value", # and ; comments,
# continuation lines skipped. Every autopilot key can loosen a limit or a guard, so on POSIX the section counts only when
# the file and its folder are the user's own and not group- or world-writable (Windows has no cheap check).
confcat() {   # confcat [config folder, default $cfgdir]
  local cd="${1:-$cfgdir}" ln k val sec=0 prev=0 have=" " n=0 h
  local f="$cd/autopilot.conf" v="$cd/vobank.conf"
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      printf '%s\n' "$ln"
      ln="${ln#$'\xef\xbb\xbf'}"; ln="${ln%%#*}"; k="${ln%%=*}"; k="${k//[[:space:]]/}"
      case "$ln" in *=*) [ -n "$k" ] && have="$have$k " ;; esac
    done < "$f"
  fi
  [ -f "$v" ] && [ ! -L "$v" ] || return 0
  n="$(wc -c < "$v" 2>/dev/null)"; n="${n//[!0-9]/}"; [ -n "$n" ] && [ "$n" -le 65536 ] || return 0
  case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ;; *)
    [ -z "$(find "$v" "$cd" -maxdepth 0 \( ! -uid "$(id -u 2>/dev/null)" -o -perm -020 -o -perm -002 \) 2>/dev/null)" ] || return 0 ;;
  esac
  n=0
  while IFS= read -r ln || [ -n "$ln" ]; do
    n=$((n + 1)); [ "$n" -le 2000 ] || break
    ln="${ln%$'\r'}"; ln="${ln#$'\xef\xbb\xbf'}"
    case "$ln" in [[:space:]]*) [ "$prev" = 1 ] && continue ;; esac   # a continuation of the previous value
    ln="${ln#"${ln%%[![:space:]]*}"}"
    case "$ln" in ""|"#"*|";"*) continue ;; esac
    if [ "${ln:0:1}" = "[" ]; then
      h="${ln%%[[:space:]][#;]*}"; h="${h#[}"; h="${h%]*}"; h="${h#"${h%%[![:space:]]*}"}"; h="${h%"${h##*[![:space:]]}"}"
      case "$h" in [Aa][Uu][Tt][Oo][Pp][Ii][Ll][Oo][Tt]) sec=1 ;; *) sec=0 ;; esac
      prev=0; continue
    fi
    prev=1
    [ "$sec" = 1 ] || continue
    k="${ln%%[=:]*}"; [ "$k" = "$ln" ] && continue
    val="${ln#"$k"}"; val="${val#?}"; k="${k%"${k##*[![:space:]]}"}"
    case "$k" in *[!a-z0-9_]*|"") continue ;; esac   # lower-case ASCII keys only, as in autopilot.conf
    val="${val%%[[:space:]][#;]*}"; val="${val#"${val%%[![:space:]]*}"}"; val="${val%"${val##*[![:space:]]}"}"
    case "$have" in *" $k "*) continue ;; esac
    printf '%s=%s\n' "$k" "$val"
  done < "$v"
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

lang=""; sched=""   # one read of the conf serves both: lang= (first line wins) and the schedule= lines
if [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; then
  langset=0
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"; v="${ln#*=}"
    case "$k" in
      lang)     if [ "$langset" = 0 ]; then langset=1; lang="${v//[[:space:]]/}"; fi ;;
      schedule) v="${v//$cr/}"; v="${v#"${v%%[![:space:]]*}"}"; if [ -n "$v" ]; then sched="$sched$v$nl"; fi ;;
    esac
  done < <(confcat)
fi
case "$lang" in ru|RU|Ru|rU) lang=ru ;; esac   # the panel matches case-insensitively too
if [ "$lang" = ru ]; then l5="5ч"; lw="неделя"; lap="автопилот"; else l5="5h"; lw="week"; lap="autopilot"; fi

# Autopilot marker: the project directory has an active flag.
str project_dir; proj="$R"; if [ -z "$proj" ]; then str current_dir; proj="$R"; fi
# Shown only in the session that owns the run (or while the flag has no owner yet). A linked `.claude`, state
# directory or flag is ignored, as the hook ignores it (a cloned repository could point it at another project).
mark=""; ind=""   # ind: the left indicator "● autopilot: on" / "autopilot: paused" / "autopilot: off" (English, dim)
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
    mark="▶ $lap"; ind="${esc}[2;32m●${esc}[0m autopilot: on"
    [ -f "$proj/.claude/autopilot/paused-user" ] && [ ! -L "$proj/.claude/autopilot/paused-user" ] && ind="autopilot: paused"   # the user said a bare "stop"
  fi
  # Verified vs claimed bar criteria, from the last autopilot-verify-bar.sh run (header lines only, bounded).
  bs="$proj/.claude/autopilot/bar-status"
  if [ -n "$mark" ] && [ -f "$bs" ] && [ ! -L "$bs" ]; then
    bt=""; bc=""; bv=""; i=0
    while [ "$i" -lt 8 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in total=*) bt="${ln#total=}" ;; claimed=*) bc="${ln#claimed=}" ;; verified=*) bv="${ln#verified=}" ;; esac
    done < "$bs"
    case "$bt$bc$bv" in *[!0-9]*|'') ;; *)
      if [ -n "$bt" ] && [ -n "$bc" ] && [ -n "$bv" ] && [ "${#bt}" -le 4 ] && [ "$bt" -gt 0 ]; then
        if [ "$lang" = ru ]; then mark="$mark · проверено $bv/$bt · заявлено $bc/$bt"; else mark="$mark · verified $bv/$bt · claimed $bc/$bt"; fi
      fi ;;
    esac
  fi
fi
# Off: a log from an earlier run, no flag (never for the home directory, where a stray log is not a project's).
if [ -z "$ind" ] && [ -n "$proj" ] && [ "$proj" != "$HOME" ] && [ ! -e "$proj/.claude/autopilot/on" ] \
   && [ -f "$proj/.claude/autopilot/log.md" ] && [ ! -L "$proj/.claude/autopilot" ] && [ ! -L "$proj/.claude" ]; then ind="autopilot: off"; fi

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
    case "$twr" in ''|*[!0-9]*) twr=0 ;; esac
    case "$tfr" in ''|*[!0-9]*) tfr=0 ;; esac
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
