#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — limit schedule: `schedule=` lines of autopilot.conf. Pure builtins, no forks
# unless the shell is older than bash 4.2 (then one `date` per evaluation).
# The Stop hook carries a byte-identical copy of the block between the markers (a test compares them), so it stays
# a single standalone file; the status line and the report source THIS file when it sits next to them and show
# no rule when it does not.
#
# Use:  sched="<the schedule= values, one per line>"; sched_pick <now epoch> <weekly reset epoch or 0>
# Out:  SCH_RULE  the matching rule, normalised ("" = none: the plain thresholds apply)
#       SCH_5 / SCH_W  five/week cap of the rule in % ("" = the rule does not name it)
#       SCH_ONLY=1  the rule has `only`; SCH_BURN=1  the rule has `burn`
#
# Grammar (whitespace-separated words, order free after the first; first valid matching line wins):
#   schedule = [WINDOW] [five<=N] [week<=N] [burn] [only] [expires YYYY-MM-DD]
#   WINDOW   always (default) | until HH:MM | after HH:MM | HH:MM-HH:MM (may wrap midnight)
#            | date YYYY-MM-DD | week-last <N>m|h|d   (the last N before the weekly limit resets)
#   Times are local 24 h. five<=N / week<=N: this rule's threshold (stop when usage reaches N%; 0 = no limit),
#   replacing five_hour_limit / weekly_limit; a cap the rule does not name keeps the conf value.
#   only: caps the rule does not name are off. burn: weekly limit off (unless week<=N) and the model is told to
#   parallelise, because unused weekly quota expires at the reset. A line that does not parse is ignored.
# >>> schedule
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
  SCH_RULE=""; SCH_5=""; SCH_W=""; SCH_ONLY=0; SCH_BURN=0
  [ -n "${sched:-}" ] || return 0
  local now="$1" wr="${2:-0}" t tod day ln txt w wa wset wb ok c5 cw burn only ex
  local redur='^([0-9]{1,5})([mhd])$' recap='^[0-9]{1,3}$' rerng='^([0-9]{1,2}:[0-9]{2})-([0-9]{1,2}:[0-9]{2})$'
  if printf '%(%H)T' 0 >/dev/null 2>&1; then printf -v t '%(%H %M %Y%m%d)T' "$now"
  else t="$(date -d "@$now" '+%H %M %Y%m%d' 2>/dev/null || date -r "$now" '+%H %M %Y%m%d' 2>/dev/null)"; fi
  set -f; set -- $t; set +f
  tod=$((10#${1:-0} * 60 + 10#${2:-0})); day=$((10#${3:-0}))
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    set -f; set -- $ln; set +f
    txt="$*"; w=always; wa=0; wset=0; ok=1; c5=""; cw=""; burn=0; only=0; ex=0
    while [ $# -gt 0 ] && [ "$ok" = 1 ]; do
      case "$1" in
        always)   [ "$wset" = 0 ] && wset=1 || ok=0; w=always ;;
        until|after|date|week-last)
          [ "$wset" = 0 ] && [ $# -ge 2 ] || { ok=0; break; }
          wset=1; w="$1"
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
        expires)  [ $# -ge 2 ] || { ok=0; break; }; sched_dt "$2"; ex="${R:-}"; [ -n "$ex" ] || ok=0; shift ;;
        five\<=*) c5="${1#*<=}"; if [[ $c5 =~ $recap ]]; then c5=$((10#$c5)); else ok=0; fi ;;
        week\<=*) cw="${1#*<=}"; if [[ $cw =~ $recap ]]; then cw=$((10#$cw)); else ok=0; fi ;;
        burn)     burn=1 ;;
        only)     only=1 ;;
        *)        if [[ $1 =~ $rerng ]] && [ "$wset" = 0 ]; then
                    wb="${BASH_REMATCH[2]}"; sched_tm "${BASH_REMATCH[1]}"; wa="$R"; sched_tm "$wb"
                    if [ -n "$wa" ] && [ -n "$R" ]; then wset=1; w=range; wb="$R"; else ok=0; fi
                  else ok=0; fi ;;
      esac
      shift
    done
    [ "$ok" = 1 ] || continue
    [ "$ex" = 0 ] || [ "$day" -le "$ex" ] || continue
    case "$w" in
      until)     [ "$tod" -lt "$wa" ] || continue ;;
      after)     [ "$tod" -ge "$wa" ] || continue ;;
      range)     if [ "$wa" -le "$wb" ]; then { [ "$tod" -ge "$wa" ] && [ "$tod" -lt "$wb" ]; } || continue
                 else [ "$tod" -ge "$wa" ] || [ "$tod" -lt "$wb" ] || continue; fi ;;
      date)      [ "$day" = "$wa" ] || continue ;;
      week-last) [ "$wr" -gt "$now" ] && [ $((wr - now)) -le "$wa" ] || continue ;;
    esac
    SCH_RULE="$txt"; SCH_5="$c5"; SCH_W="$cw"; SCH_ONLY="$only"; SCH_BURN="$burn"
    return 0
  done <<< "$sched"
  return 0
}
# <<< schedule
