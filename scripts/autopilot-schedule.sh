#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — limit schedule: `schedule=` lines of autopilot.conf. Pure builtins, no forks
# unless the shell is older than bash 4.2 (then one `date` per run, a second one only if its first form is unknown).
# The Stop hook carries a byte-identical copy of the block between the markers (a test compares them), so it stays
# a single standalone file; the status line and the report source THIS file when it sits next to them and show
# no rule when it does not.
#
# Use:  sched="<the schedule= values, one per line>"; sched_pick <now epoch> <weekly reset epoch or 0>
# Out:  SCH_RULE  the matching rule, normalised ("" = none: the plain thresholds apply)
#       SCH_5 / SCH_W  five/week cap of the rule in % ("" = the rule does not name it)
#       SCH_ONLY=1  the rule has `only`; SCH_BURN=1  the rule has `burn`
#       SCH_BAD  "" or "schedule line N does not parse: <line>": EVERY line is checked, matching or not, and one
#                bad line anywhere makes the callers fail closed (the hook switches autopilot off): no rule applies.
#       sched_eff  applies the rule to the caller's lim5 / limw.
# Read-only view for the skill:  bash autopilot-schedule.sh --show <autopilot.conf>
#
# Grammar (whitespace-separated words, first valid matching line wins; the window, if any, comes FIRST):
#   schedule = [WINDOW] [five<=N] [week<=N] [burn] [only] [expires YYYY-MM-DD]
#   WINDOW   always (default) | until HH:MM | after HH:MM | HH:MM-HH:MM (may wrap midnight)
#            | date YYYY-MM-DD | week-last <N>m|h|d   (the last N before the weekly limit resets)
#   Times are local 24 h. five<=N / week<=N: this rule's threshold (stop when usage reaches N%, N = 0..100, 0 = no
#   limit), replacing five_hour_limit / weekly_limit; a cap the rule does not name keeps the conf value. An
#   explicit week<=N also applies on free days and in the last 24 h before the reset. Each word at most once.
#   only: caps the rule does not name are off. burn: weekly limit off (unless week<=N) and the model is told to
#   parallelise, because unused weekly quota expires at the reset. A line that does not parse is an ERROR, not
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
  SCH_RULE=""; SCH_5=""; SCH_W=""; SCH_ONLY=0; SCH_BURN=0; SCH_BAD=""
  [ -n "${sched:-}" ] || return 0
  local now="$1" wr="${2:-0}" t="" tod=0 day=0 tv=1 hit=0 li=0 first ln txt w wa wb ok c5 cw burn only ex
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
    tod=$((10#$1 * 60 + 10#$2)); day=$((10#$3))
  else tv=0; fi   # no clock: nothing can match (the conf thresholds apply), but every line is still checked
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    li=$((li + 1))
    set -f; set -- $ln; set +f
    txt="$*"; w=always; wa=0; wb=0; ok=1; c5=""; cw=""; burn=0; only=0; ex=0; first=1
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
        *)        if [[ $1 =~ $rerng ]] && [ "$first" = 1 ]; then
                    wb="${BASH_REMATCH[2]}"; sched_tm "${BASH_REMATCH[1]}"; wa="$R"; sched_tm "$wb"
                    if [ -n "$wa" ] && [ -n "$R" ]; then w=range; wb="$R"; else ok=0; fi
                  else ok=0; fi ;;
      esac
      first=0; shift
    done
    if [ "$ok" != 1 ]; then
      SCH_RULE=""; SCH_5=""; SCH_W=""; SCH_ONLY=0; SCH_BURN=0; SCH_BAD="schedule line $li does not parse: $txt"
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
    hit=1; SCH_RULE="$txt"; SCH_5="$c5"; SCH_W="$cw"; SCH_ONLY="$only"; SCH_BURN="$burn"   # keep reading: later lines are still checked
  done <<< "$sched"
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
  conf="$2"; cdir="."; case "$conf" in */*) cdir="${conf%/*}" ;; esac
  nl=$'\n'; cr=$'\r'; bom=$'\xef\xbb\xbf'; sched=""; lim5=70; limw=70; seen=" "; wr=0
  if [ -f "$conf" ]; then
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
    done < "$conf"
  fi
  if [ -f "$cdir/autopilot-usage" ]; then
    while IFS= read -r ln || [ -n "$ln" ]; do
      ln="${ln%"$cr"}"; case "$ln" in week_reset=*) wr="${ln#*=}"; wr="${wr%%.*}" ;; esac
    done < "$cdir/autopilot-usage"
    case "$wr" in ''|*[!0-9]*) wr=0 ;; esac
  fi
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) if [ "${AUTOPILOT_TEST:-}" = 1 ]; then now="$AUTOPILOT_TEST_NOW"; fi ;; esac
  sched_pick "$now" "$wr"
  if [ -n "$SCH_BAD" ]; then echo "invalid: $SCH_BAD; the autopilot hook switches autopilot off until autopilot.conf is fixed"; exit 1; fi
  sched_eff
  echo "rule=${SCH_RULE:-none}"
  echo "five_limit=$lim5"
  echo "week_limit=$limw"
  echo "burn=$SCH_BURN"
  # an explicit week<=N is enforced also on free days and in the last 24 h before the weekly reset
  if [ -n "$SCH_W" ]; then echo "week_explicit=1"; else echo "week_explicit=0"; fi
  echo "(percent; 0 = that limit is off)"
fi
