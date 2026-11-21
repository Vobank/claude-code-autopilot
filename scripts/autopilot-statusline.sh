#!/usr/bin/env bash
# claude-code-autopilot v1.0.0 — строка состояния: запоминает проценты лимитов подписки для хука автопилота
# и показывает прежнюю строку состояния пользователя (если была) или сами проценты.
# https://github.com/Vobank/claude-code-autopilot
input="$(cat)"
flat="$(printf '%s' "$input" | tr -d '\r\n')"
win() { printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p"; }
num() { printf '%s' "$1" | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p"; }
five="$(win five_hour)"; week="$(win seven_day)"
fp="$(num "$five" used_percentage)"; fr="$(num "$five" resets_at)"
wp="$(num "$week" used_percentage)"; wr="$(num "$week" resets_at)"
u="$HOME/.claude/autopilot-usage"
if [ -n "$fp$wp" ]; then
  printf 'five_pct=%s\nfive_reset=%s\nweek_pct=%s\nweek_reset=%s\nupdated=%s\n' \
    "$fp" "$fr" "$wp" "$wr" "$(date +%s)" > "$u.tmp" && mv -f "$u.tmp" "$u"
fi
orig="$HOME/.claude/hooks/autopilot-statusline-orig.sh"
if [ -f "$orig" ]; then
  printf '%s' "$input" | bash "$orig"
else
  out=""
  [ -n "$fp" ] && out="5ч: ${fp%%.*}%"
  [ -n "$wp" ] && out="${out:+$out · }неделя: ${wp%%.*}%"
  printf '%s\n' "$out"
fi
