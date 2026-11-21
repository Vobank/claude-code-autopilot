#!/usr/bin/env bash
# Тесты claude-code-autopilot. Запуск: bash tests/run.sh
# Работают в Linux, macOS и Git Bash на Windows. Ничего не трогают за пределами временной папки.
# shellcheck disable=SC2015  # «условие && ok … || bad …» безопасно: ok всегда завершается успешно
set -u
cd "$(dirname "$0")/.." || exit 1
REPO="$PWD"
HOOK="$REPO/scripts/autopilot-stop.sh"
LINE="$REPO/scripts/autopilot-statusline.sh"
SKILL="$REPO/skills/autopilot/SKILL.md"
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT
NOW="$(date +%s)"
REAL_DATE="$(command -v date)"
pass=0; fails=0; n=0

ok()   { pass=$((pass + 1)); printf '  ✓ %s\n' "$1"; }
bad()  { fails=$((fails + 1)); printf '  ✗ %s\n      %s\n' "$1" "$2"; }

# Рабочий Python (на Windows вместо python3 бывает заглушка из Microsoft Store, поэтому проверяем запуском).
PY=""
for c in python3 python; do
  if "$c" -c 'import json' >/dev/null 2>&1; then PY="$c"; break; fi
done
utf8() { "$PY" -c "import sys; s = sys.stdin.buffer.read().decode('utf-8'); $1"; }

# Проверка JSON, если есть чем (Python или jq); иначе — только по виду.
json_ok() {
  if [ -n "$PY" ]; then printf '%s' "$1" | utf8 'import json; json.loads(s)' 2>/dev/null
  elif jq --version >/dev/null 2>&1; then printf '%s' "$1" | jq -e . >/dev/null 2>&1
  else case "$1" in '{"decision":"block","reason":"'*'"}') return 0 ;; *) return 1 ;; esac
  fi
}

# Подмена дня недели для проверки свободных дней: fakeday <1..7>
fakeday() {
  mkdir -p "$ROOT/day$1"
  # shellcheck disable=SC2016  # $1 и $@ должны попасть в файл как есть
  printf '#!/bin/sh\nif [ "$1" = "+%%u" ]; then echo %s; exit 0; fi\nexec "%s" "$@"\n' "$1" "$REAL_DATE" > "$ROOT/day$1/date"
  chmod +x "$ROOT/day$1/date"
  printf '%s' "$ROOT/day$1"
}
WED="$(fakeday 3)"; SUN="$(fakeday 7)"

# Новый сценарий: проект с включённым автопилотом и пустая «домашняя папка».
new_case() {
  n=$((n + 1)); C="$ROOT/case$n"; H="$C/home"; P="$C/proj"; A="$P/.claude/autopilot"
  mkdir -p "$H/.claude" "$A"; touch "$A/on"; echo "# журнал" > "$A/log.md"
}
usage() { printf 'five_pct=%s\nfive_reset=%s\nweek_pct=%s\nweek_reset=%s\n' "$1" $((NOW + $2)) "$3" $((NOW + $4)) > "$H/.claude/autopilot-usage"; }
hook() { OUT="$(HOME="$H" CLAUDE_PROJECT_DIR="$P" PATH="${DAYDIR:-$WED}:$PATH" bash "$HOOK")"; CODE=$?; }
flag_on() { [ -f "$A/on" ]; }

# expect <название> <ожидание: release|continue|warn|off> [фрагмент причины]
expect() {
  local name="$1" want="$2" frag="${3:-}"
  if [ "$CODE" != 0 ]; then bad "$name" "код выхода $CODE, ожидался 0"; return; fi
  case "$want" in
    release)
      if [ -z "$OUT" ]; then ok "$name"; else bad "$name" "хук не должен был ничего выводить: $OUT"; fi; return ;;
  esac
  if ! json_ok "$OUT"; then bad "$name" "невалидный JSON: $OUT"; return; fi
  case "$OUT" in *'"decision":"block"'*) ;; *) bad "$name" "нет decision=block: $OUT"; return ;; esac
  if [ -n "$frag" ]; then case "$OUT" in *"$frag"*) ;; *) bad "$name" "в причине нет «$frag»: $OUT"; return ;; esac; fi
  case "$want" in
    continue|warn) if flag_on; then ok "$name"; else bad "$name" "флаг не должен был сниматься"; fi ;;
    off)           if flag_on; then bad "$name" "флаг должен был сняться"; else ok "$name"; fi ;;
  esac
}

echo "Stop-хук: основное"
new_case; rm "$A/on"; touch "$A/.stamp" "$A/.idle" "$A/unlocked"; hook
expect "без флага отпускает" release
if [ ! -e "$A/.stamp" ] && [ ! -e "$A/.idle" ] && [ ! -e "$A/unlocked" ]; then ok "без флага убирает служебные файлы и разблокировку"; else bad "без флага убирает служебные файлы" "остались: $(ls -A "$A")"; fi
new_case; hook; expect "с флагом не отпускает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; echo $((NOW - 5)) > "$A/on"; hook; expect "срок вышел — выключает" off "Срок автопилота вышел"
new_case; echo $((NOW + 3600)) > "$A/on"; hook; expect "срок не вышел — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; P="$C/Мой проект"; A="$P/.claude/autopilot"; mkdir -p "$A"; touch "$A/on"; hook
expect "путь с пробелами и кириллицей" continue "АВТОПИЛОТ ВКЛЮЧЁН"

echo "Stop-хук: буксование"
new_case; res=""
for _ in 1 2 3 4 5 6 7; do sleep 0.05; hook; case "$OUT" in *"АВТОПИЛОТ ВКЛЮЧЁН"*) res="$res N" ;; *"без продвижения"*) res="$res W" ;; *"буксует"*) res="$res X" ;; *) res="$res ?" ;; esac; done
# 1-й вызов: журнал есть, отметки нет — это прогресс; дальше счётчик растёт: 1,2 — норма, 3..5 — предупреждение, 6 — выключение
if [ "$res" = " N N N W W W X" ] && ! flag_on; then ok "предупреждает с 3-й попытки, выключает на 6-й"; else bad "буксование" "получено:$res"; fi
new_case; hook; hook; sleep 1.1; echo "шаг" >> "$A/log.md"; hook
if [ "$(cat "$A/.idle")" = 0 ]; then ok "запись в журнал сбрасывает счётчик"; else bad "сброс счётчика" "idle=$(cat "$A/.idle")"; fi

echo "Stop-хук: лимиты"
new_case; usage 45 3600 30 432000; hook; expect "5ч 45%, неделя 30% — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 70 5400 30 432000; hook; expect "5ч ровно 70% — выключает" off "5-часовой лимит занят на 70%"
case "$OUT" in *"обновится в "[0-9][0-9]:[0-9][0-9]*) ok "в сообщении есть время сброса";; *) bad "время сброса" "$OUT";; esac
new_case; usage 95 -60 30 432000; hook; expect "5ч 95%, но окно уже сбросилось — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 10 3600 80 259200; hook; expect "[ср] неделя 80%, без «да-да-да» — выключает" off "Недельный лимит занят на 80%"
new_case; usage 10 3600 80 259200; touch "$A/unlocked"; hook; expect "[ср] неделя 80% с «да-да-да» — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 10 3600 80 36000; hook; expect "[ср] неделя 80%, до сброса 10 ч — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 10 3600 85 259200; DAYDIR="$SUN" hook; expect "[вс] неделя 85% — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 75 3600 80 259200; touch "$A/unlocked"; hook; expect "5ч 75% останавливает даже с «да-да-да»" off "5-часовой лимит"
new_case; hook; expect "нет данных о лимитах — работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"

echo "Stop-хук: настройки ~/.claude/autopilot.conf"
new_case; usage 75 3600 10 432000; printf 'five_hour_limit=90\n' > "$H/.claude/autopilot.conf"; hook
expect "порог 5ч 90%: при 75% работает" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 99 3600 99 432000; printf 'five_hour_limit = 0\nweekly_limit=0\n' > "$H/.claude/autopilot.conf"; hook
expect "пороги 0 — правила выключены" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 10 3600 80 259200; printf '# среда свободна\nweekly_free_days=3 6\n' > "$H/.claude/autopilot.conf"; hook
expect "свой свободный день (среда)" continue "АВТОПИЛОТ ВКЛЮЧЁН"
new_case; usage 10 3600 80 259200; printf 'weekly_free_days=\n' > "$H/.claude/autopilot.conf"; DAYDIR="$SUN" hook
expect "без свободных дней воскресенье не спасает" off "Недельный лимит"
new_case; usage 50 3600 10 432000; printf 'five_hour_limit=50\n' > "$H/.claude/autopilot.conf"; hook
expect "свой порог 5ч в сообщении" off "(порог 50%)"
new_case; printf 'idle_limit=2\n' > "$H/.claude/autopilot.conf"; hook; sleep 0.05; hook; sleep 0.05; hook
expect "idle_limit=2 — выключает раньше" off "буксует"
new_case; printf 'idle_limit=0\n' > "$H/.claude/autopilot.conf"; for _ in 1 2 3 4 5 6 7 8; do hook; done
expect "idle_limit=0 — проверка буксования выключена" continue "АВТОПИЛОТ ВКЛЮЧЁН"

echo "Строка состояния"
new_case
line() { OUT="$(printf '%s' "$1" | HOME="$H" bash "$LINE")"; }
line "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":23.5,\"resets_at\":$((NOW + 3600))},\"seven_day\":{\"used_percentage\":41.2,\"resets_at\":$((NOW + 86400))}}}"
[ "$OUT" = "5ч: 23% · неделя: 41%" ] && ok "компактный JSON: показывает проценты" || bad "компактный JSON" "вывод: $OUT"
grep -q '^five_pct=23.5$' "$H/.claude/autopilot-usage" && grep -q '^week_pct=41.2$' "$H/.claude/autopilot-usage" \
  && ok "записывает проценты в autopilot-usage" || bad "запись процентов" "$(cat "$H/.claude/autopilot-usage" 2>&1)"
line "$(printf '{\n  "rate_limits": {\n    "five_hour": {\n      "used_percentage": 71,\n      "resets_at": %s\n    }\n  }\n}' $((NOW + 60)))"
[ "$OUT" = "5ч: 71%" ] && ok "JSON с переносами строк" || bad "JSON с переносами" "вывод: $OUT"
line '{"model":{"id":"x"},"context_window":{"used_percentage":5}}'
[ -z "$OUT" ] && grep -q '^five_pct=71$' "$H/.claude/autopilot-usage" && ok "нет rate_limits — файл не трогает" || bad "нет rate_limits" "вывод: $OUT"
line "{\"workspace\":{\"current_dir\":\"C:\\\\Users\\\\Иван\\\\{proj}\"},\"rate_limits\":{\"seven_day\":{\"used_percentage\":88,\"resets_at\":$((NOW + 60))}}}"
[ "$OUT" = "неделя: 88%" ] && ok "путь Windows и скобки в JSON" || bad "путь Windows" "вывод: $OUT"
mkdir -p "$H/.claude/hooks"; printf 'echo "своя строка"\n' > "$H/.claude/hooks/autopilot-statusline-orig.sh"
line "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":5,\"resets_at\":$((NOW + 60))}}}"
[ "$OUT" = "своя строка" ] && grep -q '^five_pct=5$' "$H/.claude/autopilot-usage" \
  && ok "прежняя строка пользователя сохраняется" || bad "прежняя строка" "вывод: $OUT"

echo "SKILL.md"
if bash tools/build.sh --check >/dev/null 2>&1; then ok "скрипты в SKILL.md совпадают с scripts/"; else bad "SKILL.md устарел" "запусти: bash tools/build.sh"; fi
desc="$(sed -n 's/^description:[[:space:]]*//p' "$SKILL" | head -1)"
if [ -n "$PY" ]; then len="$(printf '%s' "$desc" | utf8 'print(len(s))' | tr -d '\r')"
else len="$(printf '%s' "$desc" | LC_ALL=C.UTF-8 wc -m | tr -d ' ')"; fi
[ "$len" -le 200 ] && ok "описание ≤ 200 символов ($len)" || bad "описание длиннее 200 символов" "$len"
case "$desc" in *'<'*|*'>'*) bad "в описании угловые скобки" "$desc" ;; *) ok "в описании нет угловых скобок" ;; esac
grep -q '^name: autopilot$' "$SKILL" && ok "имя навыка совпадает с папкой" || bad "имя навыка" "ожидалось name: autopilot"

echo
echo "Пройдено: $pass, ошибок: $fails"
[ "$fails" = 0 ]
