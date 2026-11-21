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
