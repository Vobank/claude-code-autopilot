#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — limit schedule: `schedule=` lines of autopilot.conf. Pure builtins, no forks
# unless the shell is older than bash 4.2 (then one `date` per run, a second one only if its first form is unknown).
# The Stop hook carries a byte-identical copy of the block between the markers (a test compares them), so it stays
# a single standalone file; the status line and the report source THIS file when it sits next to them and show
# no rule when it does not.
#
# Use:  sched="<the schedule= values, one per line>"; sched_pick <now epoch> <weekly reset epoch or 0>
# Out:  SCH_RULE  the matching rule, normalised ("" = none: the plain thresholds apply)
#       SCH_5 / SCH_W  five/week cap of the rule in % ("" = the rule does not name it)
#       SCH_ONLY=1  the rule has `only`; SCH_BURN=1  the rule has `burn`
#       SCH_NOPACE=1  the rule lifts pacing (ADR 0006): it has `nopace`, `burn` or `only`
#       SCH_BAD  "" or "schedule line N does not parse: <line>": EVERY line is checked, matching or not, and one
#                bad line anywhere makes the callers fail closed (the hook switches autopilot off): no rule applies.
#       sched_eff  applies the rule to the caller's lim5 / limw.
# Read-only view for the skill:  bash autopilot-schedule.sh --show <autopilot.conf>
#
# Grammar (whitespace-separated words, first valid matching line wins; the window, if any, comes FIRST):
#   schedule = [WINDOW] [CONDITION...] [five<=N] [week<=N] [burn] [only] [nopace] [expires YYYY-MM-DD]
#   WINDOW   always (default) | until HH:MM | after HH:MM | HH:MM-HH:MM (may wrap midnight)
#            | date YYYY-MM-DD | week-last <N>m|h|d   (the last N before the weekly limit resets)
#   CONDITION (each at most once, any order after the window; ALL named conditions must hold for the line to match)
#            present | away          the user is nearby: <config>/autopilot-present holds an expiry epoch, present =
#                                    the file exists and now < that epoch (away = not present; garbage = away)
#            alone                   no other consumer of the subscription seen in the current 5-hour window (the hook's
#                                    detector writes <config>/autopilot-other, see the README)
#            five-last <N>m|h|d      the current 5-hour window resets within N
#            five-resets-by HH:MM    the current 5-hour window resets at or before HH:MM today (local)
#            The five-* conditions are false while the 5-hour reset is unknown (no usage data).
#   Times are local 24 h. five<=N / week<=N: this rule's threshold (stop when usage reaches N%, N = 0..100, 0 = no
#   limit), replacing five_hour_limit / weekly_limit; a cap the rule does not name keeps the conf value. An
#   explicit week<=N also applies on free days and in the last 24 h before the reset. Each word at most once.
#   only: caps the rule does not name are off. burn: weekly limit off (unless week<=N) and the model is told to
#   parallelise, because unused weekly quota expires at the reset. nopace: no pacing (both windows) while the rule
#   matches; burn and only imply it. A line that does not parse is an ERROR, not
#   a skipped line. Without a working `date` (bash 3.2 and neither date form) no rule matches.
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

# `bash autopilot-schedule.sh --show <autopilot.conf>`: what applies right now. Read-only; the usage file next to
# the conf supplies the weekly reset (for week-last), the clock is the real one.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  [ "${1:-}" = "--show" ] && [ -n "${2:-}" ] || { echo "usage: autopilot-schedule.sh --show <autopilot.conf>" >&2; exit 2; }
  conf="$2"; cdir="."; case "$conf" in */*) cdir="${conf%/*}" ;; *\\*) cdir="${conf%\\*}" ;; esac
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
  nl=$'\n'; cr=$'\r'; bom=$'\xef\xbb\xbf'; sched=""; lim5=70; limw=70; seen=" "; wr=0; fr=0
  if [ -f "$conf" ] || [ -f "$cdir/vobank.conf" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      ln="${ln#"$bom"}"; ln="${ln%%#*}"
      case "$ln" in *=*) ;; *) continue ;; esac
      k="${ln%%=*}"; k="${k//[[:space:]]/}"; raw="${ln#*=}"
      if [ "$k" = schedule ]; then raw="${raw//$cr/}"; raw="${raw#"${raw%%[![:space:]]*}"}"; [ -n "$raw" ] && sched="$sched$raw$nl"; continue; fi
      case "$seen" in *" $k "*) continue ;; esac
      n="${raw%%[.,]*}"; n="${n//[!0-9]/}"
      case "$k" in
        five_hour_limit) [ -n "$n" ] && lim5=$((10#$n)) ;;
        weekly_limit)    [ -n "$n" ] && limw=$((10#$n)) ;;
        *) continue ;;
      esac
      seen="$seen$k "
    done < <(confcat "$cdir" "$conf")
  fi
  if [ -f "$cdir/autopilot-usage" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      ln="${ln%"$cr"}"; case "$ln" in week_reset=*) wr="${ln#*=}"; wr="${wr%%.*}" ;; five_reset=*) fr="${ln#*=}"; fr="${fr%%.*}" ;; esac
    done < "$cdir/autopilot-usage"
    case "$wr" in ''|*[!0-9]*) wr=0 ;; *) wr=$((10#${wr:0:12})) ;; esac   # "0176..." by hand: decimal, never octal
    case "$fr" in ''|*[!0-9]*) fr=0 ;; *) fr=$((10#${fr:0:12})) ;; esac
  fi
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then now="$AUTOPILOT_TEST_NOW"; fi ;; esac
  sched_ctx "$cdir" "$now" "$fr"
  sched_pick "$now" "$wr"
  if [ -n "$SCH_BAD" ]; then echo "invalid: $SCH_BAD; the autopilot hook switches autopilot off until it is fixed (in autopilot.conf, or in the [autopilot] section of vobank.conf when autopilot.conf sets no schedule or limit)"; exit 1; fi
  sched_eff
  echo "rule=${SCH_RULE:-none}"
  echo "five_limit=$lim5"
  echo "week_limit=$limw"
  echo "burn=$SCH_BURN"
  [ "$SCH_NOPACE" = 1 ] && echo "pace=off"   # the active rule lifts pacing (nopace, burn or only)
  # an explicit week<=N is enforced also on free days and in the last 24 h before the weekly reset
  if [ -n "$SCH_W" ]; then echo "week_explicit=1"; else echo "week_explicit=0"; fi
  echo "(percent; 0 = that limit is off)"
fi
