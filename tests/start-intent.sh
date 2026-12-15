# Sure start: scripts/autopilot-start-intent.sh (UserPromptSubmit) + the Stop hook's pending check.
# Sourced by tests/run.sh (uses its ok/bad/new_case/hook/expect helpers, $ROOT, $NOW, $SH, $HOOK).
# shellcheck shell=bash disable=SC2016
INTENT="$REPO/scripts/autopilot-start-intent.sh"
echo
echo "Sure start (prompt hook + Stop hook)"

# intent <prompt-json-string> : run the prompt hook for session $SID in project $P with config $H/.claude
intent() {
  IOUT="$(printf '{"session_id":"%s","transcript_path":"","cwd":"%s","hook_event_name":"UserPromptSubmit","prompt":"%s"}' \
    "$SID" "$P" "$1" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>>"$ERR")"; ICODE=$?
}
PEND() { printf '%s' "$H/.claude/autopilot-pending/$SID"; }
want_hit()  { intent "$2"; if [ "$ICODE" = 0 ] && [ -f "$(PEND)" ] && [ -n "$IOUT" ]; then ok "$1"; else bad "$1" "no pending/context (code $ICODE, out: $IOUT)"; fi; rm -f "$(PEND)"; }
want_miss() { intent "$2"; if [ "$ICODE" = 0 ] && [ ! -e "$(PEND)" ] && [ -z "$IOUT" ]; then ok "$1"; else bad "$1" "must not trigger (code $ICODE, out: $IOUT)"; fi; rm -f "$(PEND)"; }

new_case; rm -f "$A/on"; SID=s1
want_hit  "slash /autopilot"                    '/autopilot make the CLI production-ready'
want_hit  "slash /autopilot:autopilot"          '/autopilot:autopilot for 20 minutes. Goal: semver parser'
want_hit  "expanded command-name form"          '<command-message>autopilot</command-message>\n<command-name>/autopilot:autopilot</command-name>\n<command-args>goal</command-args>'
want_hit  "slash with a question mark still counts" '/autopilot why is the build slow? fix it'
want_hit  "English: the whole prompt"           'Enable autopilot.'
want_hit  "English: command sentence, then the goal" 'Enable autopilot. Goal: finish the parser'
want_hit  "English: command line, then the goal" 'Enable autopilot\nGoal: finish the parser'
want_hit  "English with a filler word and a duration" 'ok, turn on autopilot for 2 hours'
want_hit  "English: please start the autopilot" 'Please start the autopilot!'
want_hit  "German"                              'Bitte aktiviere den Autopilot'
want_hit  "Russian: the whole prompt"           'Включи автопилот'
want_hit  "Russian after a greeting, goal in the next sentence" 'Привет! Включи автопилот. Доведи проект до релиза'
want_hit  "Russian with a duration"             'запусти автопилот на 2 часа'
want_hit  "Russian: работай в автопилоте."      'Работай в автопилоте.'
want_hit  "Ukrainian"                           'Увімкни автопілот'
want_hit  "Ukrainian, all caps"                 'УВІМКНИ АВТОПІЛОТ'
want_miss "/autopilot:task is another skill"    '/autopilot:task open the site and screenshot it'
want_miss "/autopilot:stop is another skill"    '/autopilot:stop'
want_miss "/autopilot stop switches off, never on" '/autopilot stop'
want_miss "/autopilot off"                      '/autopilot off'
want_miss "/autopilot disable"                  '/autopilot disable'
want_miss "/autopilot pause"                    '/autopilot pause'
want_miss "/autopilot help"                     '/autopilot help'
want_miss "/autopilot стоп"                     '/autopilot стоп'
want_miss "/autopilot выключи"                  '/autopilot выключи'
want_miss "/autopilot статус"                   '/autopilot статус'
want_miss "expanded form with stop argument"    '<command-message>autopilot</command-message>\n<command-name>/autopilot</command-name>\n<command-args>stop</command-args>'
want_miss "expanded form with стоп argument"    '<command-message>autopilot</command-message>\n<command-name>/autopilot</command-name>\n<command-args>стоп</command-args>'
want_miss "/autopilotx is not the command"      '/autopilotx run'
want_miss "pasted command-name later in the text" 'look at this log: <command-name>/autopilot:autopilot</command-name>'
want_miss "negated English"                     'please do not enable autopilot, just fix the test'
want_miss "negated Russian"                     'не включай автопилот, просто поправь тест'
want_miss "a question about autopilot"          'how do I enable autopilot in another project?'
want_miss "bug report: autopilot mode"          'Autopilot mode has a bug: it does not stop after the deadline'
want_miss "bug report with a colon"             'Bug: enable autopilot does nothing'
want_miss "feature request"                     'Feature request: start autopilot from the phone app'
want_miss "button name at the start"            'Start autopilot button crashes'
want_miss "aviation project"                    'Implement the flight controller: enable autopilot after takeoff'
want_miss "systemd unit"                        'Activate autopilot.service on the server'
want_miss "German bug report"                   'Autopilot starten funktioniert nicht im Panel'
want_miss "past experience with a duration"     'Autopilot for 3 hours was too long, it kept going'
want_miss "drone feature"                       'Enable autopilot on the drone when altitude is above 100 m'
want_miss "game feature"                        'Activate autopilot in the game when the player presses F'
want_miss "car feature"                         'Turn on autopilot to keep the car in its lane'
want_miss "panel bug at the start"              'Start autopilot in the panel crashes on Windows'
want_miss "now leads to a crash"                'Enable autopilot now leads to a crash'
want_miss "steps to reproduce (comma)"          'Enable autopilot, nothing happens'
want_miss "steps to reproduce (colon)"          'Enable autopilot: nothing happens in the panel'
want_miss "Russian: a longer word"              'Включи автопилотный режим в настройках игры'
want_miss "Russian: plural"                     'Включи автопилоты на всех серверах'
want_miss "Russian: compound"                   'Запусти автопилот-тест в CI'
want_miss "Russian: a settings request"         'Включи автопилот в настройках по умолчанию для новых проектов'
want_miss "Russian: a bug with a dash"          'Включи автопилот — не стартует'
want_miss "Russian: a drone after a greeting"   'Привет, включи автопилот на дроне при взлёте'
want_miss "Russian: goal after a comma (left to the skill)" 'Включи автопилот, доведи проект'
want_miss "Russian: quoted button name"         'Кнопка «Включи автопилот» в приложении не реагирует, почини'
want_miss "Russian: the phrase later in the text" 'Когда я пишу включи автопилот, модель отвечает что не нужно. Почини это'
want_miss "Russian noun phrase"                 'посмотри, почему режим автопилота падает'
want_miss "Russian: code of autopilot"          'посмотри код автопилота'
want_miss "do it yourself never starts it"      'делай всё сам'
want_miss "do it yourself (English)"            'do it yourself'
# without a verb: only "autopilot" + a duration as the whole sentence
want_hit  "no verb: autopilot for 90 minutes"   'autopilot for 90 minutes'
want_hit  "no verb: Autopilot for 3 hours."     'Autopilot for 3 hours.'
want_hit  "no verb: автопилот на 3 часа"        'автопилот на 3 часа'
want_hit  "no verb: Автопілот на 2 години"      'Автопілот на 2 години'
want_miss "no verb, no duration"                'autopilot'
want_miss "no verb: for a thing, not a time"    'autopilot for the drone'
want_miss "no verb: a bug report"               'autopilot for 3 hours fails on CI'
want_miss "no verb: Russian bug report"         'автопилот на 3 часа сломался'
want_miss "no verb: a longer Russian word"      'автопилотный режим на 3 часа'
want_miss "no verb: a question"                 'what does autopilot for 3 hours do?'
want_miss "no verb: a story after the duration" 'Autopilot for 2 hours. Then it stopped at 70% and I do not know why.'
want_miss "no verb: more lines after it"        $'autopilot for 3 hours\nlog: it ran fine'

# deadline parsing: only right after the command (each check takes its own clock: the block may run late in a suite)
untilof() { sed -n 's/^until=//p' "$(PEND)" 2>/dev/null; }
near() { [ -n "$1" ] && [ "$1" -ge $(($2 + $3 - 10)) ] && [ "$1" -le $(($(date +%s) + $3 + 10)) ]; }
t=$(date +%s); intent '/autopilot:autopilot for 20 minutes. Goal: x'; u="$(untilof)"
near "$u" "$t" 1200 && ok "for 20 minutes -> until now+20 min" || bad "until 20 min" "got '$u' (t=$t)"
case "$IOUT" in *"until=$u"*) ok "context names the deadline" ;; *) bad "context deadline" "$IOUT" ;; esac
rm -f "$(PEND)"
t=$(date +%s); intent 'Запусти автопилот на 3 часа'; u="$(untilof)"
near "$u" "$t" 10800 && ok "на 3 часа -> until now+3 h" || bad "until 3 h" "got '$u'"
rm -f "$(PEND)"
t=$(date +%s); intent 'автопилот на 2 часа'; u="$(untilof)"
near "$u" "$t" 7200 && ok "no verb: на 2 часа -> until now+2 h" || bad "until 2 h (no verb)" "got '$u'"
rm -f "$(PEND)"
t=$(date +%s); intent 'Please enable autopilot for the next 90 min'; u="$(untilof)"
near "$u" "$t" 5400 && ok "for the next 90 min -> until now+90 min" || bad "until 90 min" "got '$u'"
rm -f "$(PEND)"
intent '/autopilot make the cache keep entries for 10 minutes'; u="$(untilof)"
[ -f "$(PEND)" ] && [ -z "$u" ] && ok "a duration inside the goal is not a deadline" || bad "goal duration" "got '$u'"
rm -f "$(PEND)"
intent '/autopilot сделай кэш на 10 минут'; u="$(untilof)"
[ -f "$(PEND)" ] && [ -z "$u" ] && ok "«на 10 минут» inside the goal is not a deadline" || bad "goal duration ru" "got '$u'"
rm -f "$(PEND)"
intent 'Включи автопилот. Цель: парсер на 5 человек'; u="$(untilof)"
[ -f "$(PEND)" ] && [ -z "$u" ] && ok "«на 5 человек» is not a deadline" || bad "на 5 человек" "got '$u'"
rm -f "$(PEND)"
# weekly stop from the command ("until 14% of the limit"): right after it, with the word limit, 1-100; the context
# names it; the start script reads it from the record
wsof() { sed -n 's/^weekstop=//p' "$(PEND).weekstop" 2>/dev/null; }
for c in '14|Enable autopilot until 14% of the weekly limit' '14|Включи автопилот до 14% лимита' \
         '30|enable autopilot up to 30 percent of my usage limit' '20|Включи автопилот на 3 часа, до 20% недельного лимита' \
         '20|Увімкни автопілот до 20% ліміту' '10|/autopilot until 10% of the weekly limit. Goal: x' \
         '12|Запусти автопилот до 12 процентов лимита на 2 часа' '7|enable autopilot until 007% of the limit' \
         '14|enable autopilot until 14% of the limit, for 2 hours' '14|ВКЛЮЧИ АВТОПИЛОТ ДО 14% НЕДЕЛЬНОГО ЛИМИТА'; do
  intent "${c#*|}"; w="$(wsof)"
  if [ "$w" = "${c%%|*}" ] && case "$IOUT" in *"reaches ${w}%"*) true ;; *) false ;; esac; then ok "weekly stop ${c%%|*}%: ${c#*|}"
  else bad "weekly stop: ${c#*|}" "got '$w', out: $IOUT"; fi
  rm -f "$(PEND)" "$(PEND).weekstop"
done
for pr in '/autopilot raise coverage up to 80%' 'Включи автопилот до 150% лимита' 'enable autopilot until 0% of the limit' \
          '/autopilot make the rate limiter allow up to 50% of the limit' 'Включи автопилот на 3 часа' \
          '/autopilot until 50% of the limit is used, refactor the cache'; do
  intent "$pr"; w="$(wsof)"
  if [ -f "$(PEND)" ] && [ -z "$w" ] && case "$IOUT" in *"Weekly stop"*) false ;; *) true ;; esac; then ok "no weekly stop: $pr"
  else bad "no weekly stop: $pr" "got '$w', out: $IOUT"; fi
  rm -f "$(PEND)" "$(PEND).weekstop"
done
intent 'Включи автопилот до 150% лимита'
case "$IOUT" in *"weekly stop of 150%, outside 1-100: it was ignored"*) ok "weekly stop out of range: the context says it was ignored" ;; *) bad "stop out of range note" "$IOUT" ;; esac
rm -f "$(PEND)" "$(PEND).weekstop"
# the stop survives a later prompt of the session (the user answers yes-yes-yes before the start); a new command
# without a stop drops it
intent 'enable autopilot until 90% of the limit'; intent 'yes-yes-yes'
[ ! -e "$(PEND)" ] && [ "$(wsof)" = 90 ] && ok "weekly stop record survives a later prompt (yes-yes-yes)" || bad "stop lost on a later prompt" "weekstop '$(wsof)'"
intent 'enable autopilot'
[ -z "$(wsof)" ] && ok "a new command without a stop drops the earlier stop" || bad "old stop kept" "weekstop '$(wsof)'"
rm -f "$(PEND)" "$(PEND).weekstop"
t=$(date +%s); intent 'enable autopilot until 14% of the limit for 2 hours'; u="$(untilof)"
near "$u" "$t" 7200 && [ "$(wsof)" = 14 ] && ok "weekly stop before a duration: both are read" || bad "stop + duration" "until '$u', weekstop '$(wsof)'"
rm -f "$(PEND)"
t=$(date +%s); intent 'enable autopilot for 3 hours until 14% of the limit'; u="$(untilof)"
near "$u" "$t" 10800 && [ "$(wsof)" = 14 ] && ok "weekly stop after a duration: both are read" || bad "duration + stop" "until '$u', weekstop '$(wsof)'"
rm -f "$(PEND)"
t=$(date +%s); intent '/autopilot for 99999 hours polish'; u="$(untilof)"
[ -n "$u" ] && [ "$u" -le $(($(date +%s) + 604810)) ] && ok "deadline capped at 7 days" || bad "cap" "got '$u'"
rm -f "$(PEND)"
intent 'enable autopilot'; u="$(untilof)"
[ -f "$(PEND)" ] && [ -z "$u" ] && ok "no duration -> empty until" || bad "no duration" "got '$u'"
rm -f "$(PEND)"


# robustness of the prompt hook
SID=""; intent '/autopilot go'; [ "$ICODE" = 0 ] && [ -z "$IOUT" ] && ok "no session id -> nothing" || bad "no sid" "$IOUT"
SID='bad/id'; intent '/autopilot go'; [ -z "$IOUT" ] && [ ! -e "$H/.claude/autopilot-pending/bad" ] && ok "session id with a slash is refused" || bad "bad sid" "$IOUT"
SID=s1
big="$(head -c 300000 /dev/zero | tr '\0' 'a')"
IOUT="$(printf '{"session_id":"s1","cwd":"x","prompt":"/autopilot %s"}' "$big" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>>"$ERR")"; ICODE=$?
[ "$ICODE" = 0 ] && [ -z "$IOUT" ] && [ ! -e "$(PEND)" ] && ok "input over 256 KiB is never a command (read through)" || bad "huge input" "code $ICODE"
long="$(head -c 9000 /dev/zero | tr '\0' 'b')"
intent "/autopilot:autopilot goal $long"; [ -f "$(PEND)" ] && ok "a slash command with a 9 KB goal still counts" || bad "long goal" "missed"
rm -f "$(PEND)"
t0="$(date +%s%N 2>/dev/null)"; intent 'just a normal prompt about the parser'; t1="$(date +%s%N 2>/dev/null)"
case "$t0$t1" in *N*|"") ok "timing skipped (no %N)" ;; *) ms=$(( (t1 - t0) / 1000000 )); [ "$ms" -lt 1500 ] && ok "ordinary prompt handled fast (${ms} ms incl. bash start)" || bad "slow" "${ms} ms" ;; esac
mkdir -p "$C/elsewhere"; rm -rf "$H/.claude/autopilot-pending"; mklink "$C/elsewhere" "$H/.claude/autopilot-pending" \
  && { intent '/autopilot go'; [ -z "$(ls -A "$C/elsewhere")" ] && ok "linked pending folder is never written through" || bad "link" "wrote into the link target"; rm -f "$H/.claude/autopilot-pending"; } \
  || ok "symlink test skipped (no symlinks here)"
[ ! -s "$ERR" ] && ok "prompt hook writes nothing to stderr" || bad "stderr" "$(head -c 300 "$ERR")"

# a later prompt that is not a command forgets an earlier command of the session
new_case; rm -f "$A/on"; SID=s9
intent '/autopilot polish'; intent 'never mind, just fix the typo in README'
[ ! -e "$(PEND)" ] && ok "Esc then another prompt: the earlier command is forgotten" || bad "stale pending" "kept after a non-command prompt"
hook; expect "that later turn is not held" release
intent 'enable autopilot'; intent 'do not enable autopilot, sorry'
[ ! -e "$(PEND)" ] && ok "a negation in the next prompt forgets the command" || bad "negation" "pending kept"

# review round 3: off-words in other words, whole words only, a run already on, new lines, oversize, units
new_case; rm -f "$A/on"; SID=s12
want_miss "/autopilot turn off"                 '/autopilot turn off'
want_miss "/autopilot please stop"              '/autopilot please stop'
want_miss "/autopilot quit"                     '/autopilot quit'
want_miss "/autopilot отключи"                  '/autopilot отключи'
want_miss "/autopilot останови"                 '/autopilot останови'
want_miss "/autopilot заверши"                  '/autopilot заверши'
want_miss "/autopilot пожалуйста стоп"          '/autopilot пожалуйста стоп'
want_miss "/autopilot вимкнути"                 '/autopilot вимкнути'
want_miss "expanded form: turn off"             '<command-message>autopilot</command-message>\n<command-name>/autopilot</command-name>\n<command-args>turn off</command-args>'
want_hit  "goal starting like an off-word: end-to-end" '/autopilot end-to-end tests for the API'
want_hit  "goal: help me finish"                '/autopilot help me finish the parser'
want_hit  "goal: off-by-one"                    '/autopilot off-by-one bugs in the pager'
want_hit  "goal: status bar"                    '/autopilot status bar for the app'
want_hit  "goal: выкладка"                      '/autopilot выкладка релиза'
want_hit  "goal: стопка задач"                  '/autopilot стопка задач'
want_hit  "slash command, goal on the next line" '/autopilot\nGoal: finish the parser'
want_hit  "slash command after a leading new line" '\n/autopilot fix it'
want_hit  "Russian: на 1 минуту"                'Включи автопилот на 1 минуту'
t=$(date +%s); intent 'Включи автопилот на 1 минуту'; u="$(untilof)"
near "$u" "$t" 60 && ok "на 1 минуту -> until now+1 min" || bad "until 1 min" "got '$u'"
rm -f "$(PEND)"
case "$IOUT" in *"echo declined >> '"*) ok "the context line already shows how to decline" ;; *) bad "context declined" "$IOUT" ;; esac
# a run is on in this project: nothing is recorded, an earlier record is forgotten
printf 'session=%s\nnonce=abcdefghijkn\n' "$SID" > "$A/on"
intent '/autopilot отключи и покажи итог'; [ ! -e "$(PEND)" ] && [ -z "$IOUT" ] && ok "run on: an argument is never recorded as a start" || bad "run on" "$IOUT"
rm -f "$A/on"; hook; expect "run on, user stops it in other words: the next stop is not held" release
# an oversized prompt forgets an earlier command
intent '/autopilot polish'; [ -f "$(PEND)" ] || bad "setup" "no pending"
big="$(head -c 300000 /dev/zero | tr '\0' 'a')"
printf '{"session_id":"%s","cwd":"x","prompt":"%s"}' "$SID" "$big" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" >/dev/null 2>>"$ERR"
[ ! -e "$(PEND)" ] && ok "a prompt over 256 KiB forgets the earlier command" || bad "oversize stale" "pending kept"

# review round 4: questions, more off-words, zero durations, greeting boundaries, a decline in another encoding
new_case; rm -f "$A/on"; SID=s13
want_miss "/autopilot status?"                  '/autopilot status?'
want_miss "/autopilot help?"                    '/autopilot help?'
want_miss "/autopilot: a whole question"        '/autopilot сколько ещё осталось?'
want_miss "/autopilot: a whole question (English)" '/autopilot how ready is it?'
want_miss "/autopilot статус?"                  '/autopilot статус?'
want_miss "/autopilot СТОП."                    '/autopilot СТОП.'
want_miss "/autopilot прекрати"                 '/autopilot прекрати'
want_miss "/autopilot отмена"                   '/autopilot отмена'
want_miss "/autopilot please, stop"             '/autopilot please, stop'
want_miss "/autopilot пожалуйста, стоп"         '/autopilot пожалуйста, стоп'
want_miss "zero duration (English)"             'enable autopilot for 0 hours'
want_miss "zero duration (Russian)"             'Включи автопилот на 0 минут'
want_miss "greeting only as a whole word"       'Приветствие включи автопилот.'
want_hit  "a question inside a longer goal still counts" '/autopilot why is the build slow? fix it'
# review round 5: Russian off-words with punctuation and in all caps, «пожалуйста,» without a space
for w in 'Пауза!' 'пауза, потом продолжим' 'ВЫКЛ' 'ПАУЗА' 'Статус!' 'СТАТУС.' 'ЗАКОНЧИ' 'Пожалуйста,стоп' \
         'ПОЖАЛУЙСТА, СТОП' 'Хватит!' 'отмени запуск' 'Прекрати.' 'ЗУПИНИ' 'будь ласка, зупини'; do
  want_miss "/autopilot $w" "/autopilot $w"
done
want_hit  "goal: статус проекта"                '/autopilot статус проекта довести до релиза'
want_hit  "goal: паузы в плеере"                '/autopilot паузы в плеере'
want_hit  "goal: стопка задач (again, after the rewrite)" '/autopilot стопка задач'
want_hit  "all caps: РАБОТАЙ В АВТОПИЛОТЕ"      'РАБОТАЙ В АВТОПИЛОТЕ'
want_hit  "all caps: ИСПОЛЬЗУЙ НАВЫК АВТОПИЛОТ" 'ИСПОЛЬЗУЙ НАВЫК АВТОПИЛОТ.'
want_hit  "greeting «Ну,»"                       'Ну, включи автопилот'
want_hit  "greeting «Так,»"                      'Так, запусти автопилот на 2 часа.'
# review round 6: more off-words, a sign right after the word, a dot glued to the command, units in caps, "für"
for w in 'enough' 'deactivate' 'turn it off' 'shut down' 'shut it down' 'стой' 'Стой!' 'stop…' 'Стоп…' \
         '«стоп»' '- stop' '\"stop\"'; do
  want_miss "/autopilot $w" "/autopilot $w"
done
want_miss "expanded form: Стоп…"                 '<command-message>autopilot</command-message>\n<command-name>/autopilot</command-name>\n<command-args>Стоп…</command-args>'
want_miss "a file name is not the command"      '/autopilot.sh fails on Windows, fix it'
want_miss "a file name is not the command (md)" '/autopilot.md is outdated'
want_hit  "goal: stop-motion"                   '/autopilot stop-motion preview for the editor'
want_hit  "goal: enough tests"                  '/autopilot enough tests for the parser'
want_hit  "goal: стойка регистрации"            '/autopilot стойка регистрации'
want_hit  "caps unit: НА 5 МИНУТЫ"              'ЗАПУСТИ АВТОПИЛОТ НА 5 МИНУТЫ'
want_hit  "caps unit: НА 2 ГОДИНИ"              'УВІМКНИ АВТОПІЛОТ НА 2 ГОДИНИ'
want_hit  "capitalised unit: на 2 Часа"         'Включи автопилот на 2 Часа'
want_hit  "German für"                          'Bitte aktiviere den Autopilot für 2 Stunden'
# review round 7: typographic signs read as ASCII, any leading quotes, signs after the word, repeated dots
for w in 'please stop…' 'halt…' 'turn off…' 'статус…' 'STATUS…' '“stop”' '„stop“' '“стоп”' '« стоп »' '(стоп)' \
         "'стоп'" 'стоп🛑' 'stop🛑' 'stop。' 'kill—'; do
  want_miss "/autopilot $w" "/autopilot $w"
done
want_hit  "/autopilot... (dots)"                '/autopilot...'
want_hit  "/autopilot. then a goal on the next line" '/autopilot.\nGoal: fix the parser'
want_hit  "plain language with …"               'Enable autopilot…'
new_case; rm -f "$A/on"; SID=s16
t=$(date +%s); intent 'Включи автопилот на 2 Ч'; u="$(untilof)"
near "$u" "$t" 7200 && ok "на 2 Ч -> until now+2 h" || bad "until 2 Ч" "got '$u'"
rm -f "$(PEND)"
t=$(date +%s); intent 'Bitte aktiviere den Autopilot für 90 Minuten'; u="$(untilof)"
near "$u" "$t" 5400 && ok "für 90 Minuten -> until now+90 min" || bad "until für" "got '$u'"
rm -f "$(PEND)"
# a decline written from PowerShell is UTF-16 (NUL bytes between letters): still a decline
new_case; rm -f "$A/on"; SID=s14
intent 'Enable autopilot'; hook
printf 'd\0e\0c\0l\0i\0n\0e\0d\0\n' >> "$(PEND)"
ACTIVE=true hook; expect "a UTF-16 decline releases at once" release
# a linked pending file is never followed by the Stop hook
new_case; rm -f "$A/on"; SID=s15; mkdir -p "$H/.claude/autopilot-pending"
printf 'session=s15\nat=%s\nuntil=\nroot=%s\nblocks=0\n' "$(date +%s)" "$P" > "$C/elsewhere-pending"
mklink "$C/elsewhere-pending" "$H/.claude/autopilot-pending/s15" \
  && { hook; expect "a linked pending file never holds" release; } || ok "symlink test skipped (no symlinks here)"

# Stop hook: holds a turn that ends without a flag, at most twice
new_case; rm -f "$A/on"; SID=s2
intent '/autopilot:autopilot for 20 minutes. Goal: x'
hook; case "$OUT" in *"AUTOPILOT WAS NOT STARTED"*"until="*) ok "no flag after the command: Stop hook holds with the start instruction" ;; *) bad "hold 1" "$OUT" ;; esac
json_ok "$OUT" && ok "hold reason is valid JSON" || bad "hold JSON" "$OUT"
ACTIVE=true hook; case "$OUT" in *"AUTOPILOT WAS NOT STARTED"*) ok "held a second time" ;; *) bad "hold 2" "$OUT" ;; esac
ACTIVE=true hook; expect "never a third time: released, pending removed" release; [ ! -e "$(PEND)" ] || bad "pending left" "after 3 stops"
new_case; rm -f "$A/on"; SID=s3
intent 'Enable autopilot'; hook
echo declined >> "$(PEND)"
ACTIVE=true hook; expect "declined releases at once" release; [ ! -e "$(PEND)" ] && ok "declined pending removed" || bad "declined left" ""
# the declined command in the reason survives a config path with a quote and a space
new_case; rm -f "$A/on"; SID=s10; H2="$C/O'Brien cfg"; mkdir -p "$H2"
printf '{"session_id":"s10","cwd":"%s","prompt":"enable autopilot"}' "$P" | CLAUDE_CONFIG_DIR="$H2" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" >/dev/null 2>>"$ERR"
OUT="$(printf '{"session_id":"s10","hook_event_name":"Stop","stop_hook_active":false}' | CLAUDE_CONFIG_DIR="$H2" HOME="$H" CLAUDE_PROJECT_DIR="$P" PATH="$WED:$PATH" "$SH" "$HOOK" 2>>"$ERR")"
cmd="$(printf '%s' "$OUT" | utf8 'import json; print(json.loads(s)["reason"].split("record that you declined, in the Bash tool: ",1)[1])' 2>/dev/null)"
if [ -n "$cmd" ] && "$SH" -c "$cmd" 2>>"$ERR" && grep -q '^declined' "$H2/autopilot-pending/s10"; then ok "declined command works with a quote and a space in the config path"; else bad "declined quoting" "cmd: $cmd"; fi
new_case; rm -f "$A/on"; SID=s4
intent 'Enable autopilot'; printf 'session=s4\nnonce=abcdefghijkl\n' > "$A/on"
hook; expect "flag written by this session: normal run" continue "$ON"
[ ! -e "$(PEND)" ] && ok "pending removed once the run is this session's" || bad "pending after start" "still there"
new_case; rm -f "$A/on"; SID=s5
intent 'Enable autopilot'; SID=other; hook; expect "another session's stop is never held by s5's command" release
SID=s5; [ -e "$(PEND)" ] && ok "s5's pending untouched by another session" || bad "foreign stop removed pending" ""
# another session's run is on: the command cannot be carried out now and must not hold a later turn
new_case; SID=s11; printf 'session=owner1\nnonce=abcdefghijkm\n' > "$A/on"
intent '/autopilot fix the parser'; hook; expect "another session owns the run: not held" release
[ ! -e "$(PEND)" ] && ok "...and the command is forgotten" || bad "pending kept under a foreign run" ""
rm -f "$A/on"; hook; expect "after that run ends, a later stop is not held" release
new_case; rm -f "$A/on"; SID=s6
intent 'Enable autopilot'; sed -i.bak "s/^at=.*/at=$((NOW - 3600))/" "$(PEND)"; rm -f "$(PEND).bak"; hook
expect "a command older than 30 min is forgotten" release; [ ! -e "$(PEND)" ] || bad "old pending left" ""
new_case; rm -f "$A/on"; SID=s7
intent 'Enable autopilot'; P0="$P"; P="$C/otherproj"; mkdir -p "$P/.claude/autopilot"; hook
expect "a stop in another project does not hold" release; P="$P0"
new_case; rm -f "$A/on"; SID=s8; hook; expect "no command, no flag: releases as before" release

# Stop requests: the prompt hook records <config>/autopilot-stopreq/<session> when the user's whole prompt is a stop
# command; only then may the model's own stop file end the run (the Stop hook and the flag guard check the record).
SREQ() { printf '%s' "$H/.claude/autopilot-stopreq/$SID"; }
want_stop()   { rm -f "$(SREQ)"; intent "$2"; if [ "$ICODE" = 0 ] && [ -f "$(SREQ)" ] && [ ! -e "$(PEND)" ]; then ok "$1"; else bad "$1" "no stop record (code $ICODE, out: $IOUT)"; fi; rm -f "$(SREQ)" "$(PEND)"; }
want_nostop() { rm -f "$(SREQ)"; intent "$2"; if [ "$ICODE" = 0 ] && [ ! -e "$(SREQ)" ]; then ok "$1"; else bad "$1" "stop recorded by mistake"; fi; rm -f "$(SREQ)" "$(PEND)"; }
new_case; SID=sq1
want_stop   "stop request: stop autopilot"       'stop autopilot'
want_stop   "stop request: Stop Autopilot, any case"  'STOP AUTOPILOT!'
want_stop   "stop request: автопилот стоп"     'автопилот стоп'
want_stop   "stop request: turn off autopilot" 'Turn off autopilot.'
want_stop   "stop request: autopilot off"      'autopilot off'
want_stop   "stop request: отключи автопилот"  'Отключи автопилот!'
want_stop   "stop request: выключи автопилот"    'выключи автопилот'
want_stop   "stop request: /autopilot:stop"      '/autopilot:stop'
want_stop   "stop request: /autopilot стоп"      '/autopilot стоп'
want_stop   "stop request: expanded stop command" '<command-message>autopilot:stop</command-message>\n<command-name>/autopilot:stop</command-name>'
want_stop   "stop request: disable autopilot"   'disable autopilot'
want_stop   "stop request: turn autopilot off"  'Turn autopilot off'
want_stop   "stop request: please turn off autopilot" 'please turn off autopilot'
want_stop   "stop request: stop the autopilot"  'Stop the autopilot.'
want_stop   "stop request: ..., thanks"         'Turn off autopilot, thanks'
want_stop   "stop request: deactivate the autopilot now" 'deactivate the autopilot now'
want_stop   "stop request: пожалуйста, выключи автопилот" 'Пожалуйста, выключи автопилот'
want_stop   "stop request: выключи автопилот, пожалуйста" 'выключи автопилот, пожалуйста'
want_nostop "no stop request: a sentence that mentions turning it off" 'how do I turn off autopilot later?'
want_nostop "no stop request: a question 'turn off autopilot?'" 'turn off autopilot?'
want_nostop "no stop request: a question «выключи автопилот?»" 'выключи автопилот?'
want_stop   "stop request: выключи автопилот, спасибо" 'выключи автопилот, спасибо'
# Fail toward stopping: the user's own short message naming autopilot with an off word is a stop request too.
want_stop   "stop request (fail toward stopping): disable autopilot in the config file" 'disable autopilot in the config file for the tests'
want_stop   "stop request: Stop the autopilot now please" 'Stop the autopilot now please'
want_stop   "stop request: I want you to stop autopilot" 'I want you to stop autopilot'
want_stop   "stop request: stop autopilot immediately" 'stop autopilot immediately'
want_stop   "stop request: автопилот, хватит" 'автопилот, хватит'
want_nostop "no stop request: don't stop the autopilot" "don't stop the autopilot"
want_nostop "no stop request: не выключай автопилот" 'не выключай автопилот'
want_nostop "no stop request: a start command mentioning stop" '/autopilot for 3 hours, stop when done'
# the off verb right next to "autopilot"; polite questions are requests; parts of autopilot and negations are not
want_stop   "stop request: please stop the autopilot, keep the changes" 'please stop the autopilot, keep the changes'
want_stop   "stop request: can you turn off autopilot?" 'can you turn off autopilot?'
want_stop   "stop request: autopilot, enough" 'autopilot, enough'
want_stop   "stop request: выключи автопилот, не продолжай" 'выключи автопилот, не продолжай'
want_stop   "stop request: можешь выключить автопилот?" 'можешь выключить автопилот?'
want_stop   "stop request: a pasted <agent-message> later in the user's own message" 'stop autopilot, it printed <agent-message> junk'
want_nostop "no stop request: the autopilot stop hook" 'the autopilot stop hook fires twice, fix it'
want_nostop "no stop request: autopilot-stop.sh" 'stop autopilot-stop.sh from printing twice'
want_nostop "no stop request: стоп-хук" 'автопилот, стоп-хук не срабатывает'
want_nostop "no stop request: why did you stop autopilot?" 'why did you stop autopilot?'
want_nostop "no stop request: never stop the autopilot" 'never stop the autopilot'
want_nostop "no stop request: a notification that says stop autopilot" '<task-notification>stop autopilot</task-notification>'
# review (07.12, round 2): ordinary stop sentences, other word orders and casings; inverted or instructional ones
for pr in 'Stop autopilot. Commit what you have.' 'Turn off autopilot. Thanks' 'Stop the autopilot.\nCommit first' 'disable autopilot... now' \
          'autopilot, turn it off' 'автопилот выключи' 'выключи уже автопилот' 'Выключай автопилот' 'Отключай автопилот' 'Autopilot, стоп' \
          'АВТОПИЛОТ, ХВАТИТ' 'I said stop autopilot' 'stop autopilot and send me the autopilot log' 'turn off the autopilot plugin'; do
  want_stop "stop request: «${pr}»" "$pr"
done
for pr in "Don't let the autopilot stop." 'never let autopilot stop' "please don't let autopilot stop" 'Can you make sure nobody can stop autopilot?' \
          'Could you tell me how to turn off autopilot?' ' <task-notification>stop autopilot</task-notification>' '\n<task-notification>stop autopilot</task-notification>' \
          'stop the autopilot server' 'не надо выключать автопилот' 'останови сервер автопилота' 'как выключить автопилот' \
          'I do not want you to ever stop autopilot' 'Never, ever stop the autopilot' 'You must not stop autopilot.' 'Under no circumstances stop autopilot.' \
          'Autopilot off? No, keep it on.' 'Stop autopilot? No way, keep going.' \
          'Could you explain what happens when I stop autopilot?' 'Make the stop autopilot command idempotent' \
          '> Stop autopilot.' 'Не надо автопилот выключать' 'Не стоит выключать автопилот' 'Не смей выключать автопилот' \
          \
          'stop autopilot.sh from running' 'what does stop autopilot do?'; do
  want_nostop "no stop request: «${pr}»" "$pr"
done
# D-22: the record only permits the model to switch off; the model decides. Conditional, instructional or
# off-topic sentences that name autopilot with an off word ("if tests fail, stop autopilot", "you can say stop
# autopilot", «автопилот, хватит спрашивать») may write it; the tests pin only the vetoes that stay.
# the first sentence decides, whatever follows it
for pr in 'Stop autopilot now. What did you finish?' 'Turn off autopilot, then tell me how to run the tests' "Stop autopilot and don't cancel the deploy" \
          'Turn off autopilot; I will start autopilot again tomorrow' 'stop autopilot, no need to stop the dev server' 'Выключи автопилот. Что успел сделать?' \
          'Выключи автопилот и не останавливай сервер' 'Прекрати автопилот' 'Завершай автопилот' 'could you please stop autopilot' 'всё, выключай автопилот' \
          'Stop autopilot!' 'Okay, turn autopilot off now.'; do
  want_stop "stop request: «${pr}»" "$pr"
done
# review 8: filler sentences before it, more Russian forms, long tails; conditional or taken-back tails are no stop
for pr in 'Выключи, пожалуйста, автопилот' 'Хватит, выключи автопилот' 'Спасибо! Выключи автопилот' 'Отлично, выключи автопилот' 'Автопилот, остановись' \
          'Автопилот, отключись' 'Автопилот: стоп' 'Автопилот - стоп' 'ВЫКЛЮЧИТЬ АВТОПИЛОТ' 'Thanks! Stop autopilot now' 'Great work. Now stop autopilot' \
          'Good job, stop autopilot' 'okay. stop autopilot' 'shut autopilot down' 'Disengage autopilot' 'Please stop autopilot?' \
          'Turn off autopilot now, then give me a short summary of what you finished today and what is left to do on this project, with the open risks and the next steps'; do
  want_stop "stop request: «${pr}»" "$pr"
done
# the user takes a stop back explicitly; another message in between leaves it
rm -f "$(SREQ)"; intent 'Stop autopilot.'; [ -f "$(SREQ)" ] && intent 'No wait, sorry - keep going.' && [ ! -e "$(SREQ)" ] \
  && ok "«no wait, keep going» withdraws the stop request" || bad "stop withdrawn" "record left"
rm -f "$(SREQ)"; intent 'Выключи автопилот'; [ -f "$(SREQ)" ] && intent 'Нет, продолжай работать' && [ ! -e "$(SREQ)" ] \
  && ok "«продолжай» withdraws the stop request" || bad "stop withdrawn ru" "record left"
rm -f "$(SREQ)"; intent 'Stop autopilot.'; intent 'and tell me what you finished'; [ -f "$(SREQ)" ] \
  && ok "a second message that does not take it back leaves the stop request" || bad "stop kept" "record gone"
# review 9: a firmer second message keeps the stop; ordinary stops that earlier versions caught
for pr in "I said stop. Don't continue." 'Не продолжай' 'Не надо, просто выключись' 'Хватит, не работай больше' 'Отмена, всё, выключайся' \
          'forget it, just stop' "never mind, I'll finish it myself"; do
  rm -f "$(SREQ)"; intent 'Stop autopilot.'; intent "$pr"; [ -f "$(SREQ)" ] && ok "«${pr}» after a stop keeps it" || bad "stop kept «${pr}»" "record gone"
done
for pr in "OK that's enough, stop autopilot" 'Great work, stop autopilot' 'Looks good, turn off autopilot' 'Okay, you can stop autopilot now' \
          'you can turn off autopilot' 'stop autopilot thx' 'Stop autopilot after this commit' 'Хватит работать, выключай автопилот' 'Ок, выключаем автопилот' \
          'Давай выключим автопилот' 'Отключи автопилот пж' 'выключи автопилот, нет смысла продолжать' 'All tests pass, stop autopilot' 'No, stop autopilot'; do
  want_stop "stop request: «${pr}»" "$pr"
done
want_nostop "no stop request: «No need to stop autopilot»" 'No need to stop autopilot'
# review 10: any tail that is not conditional; the negation must govern the verb in its own clause; phone apostrophes
for pr in 'Stop autopilot im going to sleep' 'Autopilot, stop working' 'Not bad, stop autopilot' "I won't be around tonight, stop autopilot" \
          "I can't watch it anymore, turn off autopilot" "Thanks, that's what I needed, stop autopilot" 'Stop autopilot, wait for my review' \
          'Stop the autopilot session' 'Автопилот, хватит работать' 'Отключи автопилот я спать' 'Выключи автопилот я ухожу' 'Hey Claude: stop autopilot' \
          'kill autopilot asap' 'Stop autopilot when you are done with this task' 'To end it: stop autopilot.'; do
  want_stop "stop request: «${pr}»" "$pr"
done
for pr in 'Don’t stop autopilot' 'You mustn’t stop autopilot' 'I don’t want you to stop autopilot' \
          'Make sure the autopilot stop command works'; do
  want_nostop "no stop request: «${pr}»" "$pr"
done
# review 11 (D-22): stops fa19192 caught; replies while switching off are no take-back
for pr in 'Выключи режим автопилота' 'Пора выключать автопилот' 'Выключи уже этот автопилот' 'Хватит автопилота' 'Выключи автопилот когда закончишь' \
          'stop autopilot, and if anything is uncommitted, commit it' 'stop running autopilot' 'when you can, stop autopilot' \
          'Can you stop autopilot please?' 'Could you stop autopilot now?' 'Hey, can you please stop autopilot?'; do
  want_stop "stop request: «${pr}»" "$pr"
done
for pr in 'Wait, push the branch first' 'Continue with the summary please' 'Ok, resume the report in English' 'Продолжай отчёт на русском' \
          'Changed my mind about the colour: use blue'; do
  rm -f "$(SREQ)"; intent 'stop autopilot'; intent "$pr"; [ -f "$(SREQ)" ] && ok "«${pr}» after a stop is no take-back" || bad "no take-back «${pr}»" "record gone"
done
rm -f "$(SREQ)"; intent 'turn off autopilot'; intent 'and write in the log where to continue next time'; [ -f "$(SREQ)" ] \
  && ok "a follow-up that mentions continuing later keeps the stop request" || bad "stop kept follow-up" "record gone"
rm -f "$(SREQ)"; intent 'Stop autopilot'; intent 'No wait, don’t stop'; [ ! -e "$(SREQ)" ] \
  && ok "«No wait, don’t stop» (phone apostrophe) withdraws the stop request" || bad "stop withdrawn apostrophe" "record left"
rm -f "$(SREQ)"; intent 'Stop autopilot.'; IOUT="$(printf '{"session_id":"%s","cwd":"%s","prompt":"<task-notification>done</task-notification>"}' "$SID" "$P" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>/dev/null)"
[ -f "$(SREQ)" ] && ok "a notification does not withdraw the user's stop request" || bad "stop withdrawn by notification" "record gone"
rm -f "$(SREQ)" "$(PEND)"
new_case; printf 'session=someone-else\n' > "$A/on"; SID=sq3
want_nostop "no stop request (fail toward stopping) when another session owns the run" 'I want you to stop autopilot'
want_stop   "...but the exact phrase still records the user's stop" 'turn off autopilot'
new_case; SID=sq1
SRC_PROMPT() { printf '{"session_id":"%s","cwd":"%s","hook_event_name":"UserPromptSubmit","source":"cron","prompt":"%s"}' "$SID" "$P" "$1"; }
rm -f "$(SREQ)" "$(PEND)"; IOUT="$(SRC_PROMPT '/autopilot for 168 hours' | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>/dev/null)"
[ ! -e "$(PEND)" ] && ok "a scheduler fire (source) never records a start command" || bad "cron start" "pending written"
rm -f "$(SREQ)" "$(PEND)"; IOUT="$(printf '{"session_id":"%s","cwd":"%s","prompt":"<task-notification>done</task-notification> /autopilot"}' "$SID" "$P" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>/dev/null)"
[ ! -e "$(PEND)" ] && ok "a background-task notification never records a start command" || bad "notification start" "pending written"
want_nostop "no stop request: /autopilot status" '/autopilot status'
want_nostop "no stop request: stop the server"   'stop the server and restart it on port 8080'
want_nostop "no stop request: Стоп, а почему"    'Стоп, а почему тест падает?'
want_nostop "no stop request: start"             'Enable autopilot'
new_case; rm -f "$A/on"; SID=sq2; mkdir -p "$H/.claude/autopilot-stopreq"; printf 'session=sq2\n' > "$(SREQ)"
intent 'Enable autopilot'
[ ! -e "$(SREQ)" ] && ok "a new start clears an old stop request" || bad "stopreq after start" "still there"
rm -f "$(PEND)"
# Exact and loose records (review: with any record switching off by itself, ordinary instructions to autopilot ended
# the run): only an exact switch-off writes kind=exact and ends the run at the next stop without the model's stop file;
# a loose match writes kind=loose and only permits the model's own stop file.
want_kind() {   # want_kind <name> <exact|loose> <prompt>
  rm -f "$(SREQ)"; intent "$3"
  if grep -qx "kind=$2" "$(SREQ)" 2>/dev/null; then ok "$1"; else bad "$1" "record: $(cat "$(SREQ)" 2>/dev/null || printf none)"; fi
  rm -f "$(SREQ)" "$(PEND)"
}
new_case; SID=sk1; printf 'session=sk1\n' > "$A/on"
for pr in 'turn off autopilot' 'Turn off autopilot, thanks' 'выключи автопилот' 'Пожалуйста, выключи автопилот' '/autopilot:stop' \
          '<command-message>autopilot:stop</command-message>\n<command-name>/autopilot:stop</command-name>' '/autopilot stop' \
          '/autopilot off, please' '/autopilot стоп' '/autopilot выключи' '/autopilot:autopilot stop'; do
  want_kind "exact stop «${pr}»: kind=exact" exact "$pr"
done
for pr in "autopilot: don't stop until all tests pass" 'autopilot, stop asking me questions and just work' 'make autopilot stop when tests pass' \
          'autopilot: end each step with a commit' 'I want you to stop autopilot' '/autopilot stop asking me questions' '/autopilot pause'; do
  want_kind "loose stop «${pr}»: kind=loose" loose "$pr"
done
# end to end, the owner session: the prompt hook, then the Stop hook
for pr in "autopilot: don't stop until all tests pass" 'autopilot, stop asking me questions and just work' 'make autopilot stop when tests pass' \
          'autopilot: end each step with a commit'; do
  new_case; SID=sk2; printf 'session=sk2\n' > "$A/on"; intent "$pr"; hook
  expect "«${pr}» alone does not switch autopilot off" continue "$ON"
done
for pr in 'turn off autopilot' 'выключи автопилот' '/autopilot:stop' '<command-message>autopilot:stop</command-message>\n<command-name>/autopilot:stop</command-name>'; do
  new_case; SID=sk3; printf 'session=sk3\n' > "$A/on"; intent "$pr"; hook
  expect "«${pr}» switches autopilot off with no stop file from the model" off "Stop was requested"
done
new_case; SID=sk4; printf 'session=sk4\n' > "$A/on"; intent 'make autopilot stop when tests pass'; : > "$A/stop"; hook
expect "a loose stop request plus the model's own stop file still stops" off "Stop was requested"
new_case; SID=sk5; printf 'session=sk5\n' > "$A/on"; intent 'make autopilot stop when tests pass'; hook; hook
expect "a loose stop request stays usable at later stops (the model may still decide to stop)" continue "$ON"
[ -f "$(SREQ)" ] && ok "...and the loose record is kept" || bad "loose record kept" "gone"
rm -f "$(SREQ)" "$(PEND)"

# Review 35, M1: a scheduler fire (a "source" field: CronCreate, /loop, a scheduled wake-up) is never the user's stop or
# pause, whatever its text: no record of either kind, no pause marker, and the run stays on at the next stop.
srcint() { IOUT="$(SRC_PROMPT "$1" | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>>"$ERR")"; ICODE=$?; }
new_case; SID=sc1; printf 'session=sc1\n' > "$A/on"
for pr in 'turn off autopilot' '/autopilot stop' '/autopilot:stop' '/autopilot:autopilot off' 'выключи автопилот' 'Autopilot, stop.' \
          'I want you to stop autopilot' 'вимкни автопілот' '<command-message>autopilot:stop</command-message>\n<command-name>/autopilot:stop</command-name>'; do
  rm -f "$(SREQ)"; srcint "$pr"
  [ "$ICODE" = 0 ] && [ ! -e "$(SREQ)" ] && ok "scheduler fire «${pr}»: no stop record" || bad "scheduler stop «${pr}»" "record: $(cat "$(SREQ)" 2>/dev/null)"
done
for pr in 'stop' 'Стоп!' 'pause' 'pause autopilot' 'хватит'; do
  rm -f "$A/paused-user"; srcint "$pr"
  [ ! -e "$A/paused-user" ] && case "$IOUT" in *"bare stop word"*|*PAUSE*) false ;; *) true ;; esac \
    && ok "scheduler fire «${pr}»: no pause and no pause message" || bad "scheduler pause «${pr}»" "marker or message: $IOUT"
done
new_case; SID=sc2; printf 'session=sc2\n' > "$A/on"; srcint 'turn off autopilot'; hook
expect "a scheduled «turn off autopilot» does not switch the run off" continue "$ON"
rm -f "$(SREQ)" "$(PEND)"
# M2 (b): an exact stop is recorded only for a run of this session (or an unowned flag); another session's run gets a
# loose record (its model may write the panel's stop=1); with no run on, nothing is recorded, so nothing outlives it
new_case; rm -f "$A/on"; SID=sn1
for pr in 'turn off autopilot' '/autopilot stop' '/autopilot:stop' 'выключи автопилот' 'Autopilot, stop.' \
          '<command-message>autopilot:stop</command-message>\n<command-name>/autopilot:stop</command-name>' 'Schalte den Autopilot aus'; do
  want_nostop "no run on: «${pr}» records nothing" "$pr"
done
new_case; printf 'session=someone-else\n' > "$A/on"; SID=sn2
want_kind "another session's run: «turn off autopilot» is only loose here" loose 'turn off autopilot'
want_kind "another session's run: «/autopilot:stop» is only loose here" loose '/autopilot:stop'
# M2 (c): a message that OPENS with a negated stop clause takes the stop back, whatever follows; one that only starts
# with "don't stop <something else>" does not
new_case; SID=sn3; printf 'session=sn3\n' > "$A/on"
for pr in "wait, don't stop, finish the parser first" "Don't turn off autopilot yet - finish the parser" 'no, do not stop. Fix the build first' \
          "Hold on, don't switch it off, one more test" 'не выключай, сначала допиши парсер' 'Подожди, не выключай - сначала тесты' \
          'Не останавливайся, допиши парсер' 'нет, не выключай автопилот, ещё рано'; do
  rm -f "$(SREQ)"; intent 'turn off autopilot'; intent "$pr"
  [ ! -e "$(SREQ)" ] && ok "«${pr}» after an exact stop takes it back" || bad "take-back «${pr}»" "record left"
done
for pr in "Don't stop the dev server, just switch off" 'не останавливай сервер, только выключись'; do
  rm -f "$(SREQ)"; intent 'turn off autopilot'; intent "$pr"
  [ -f "$(SREQ)" ] && ok "«${pr}» after a stop is no take-back" || bad "no take-back «${pr}»" "record gone"
done
rm -f "$(SREQ)" "$(PEND)"
# m3: a hyphen continues a word: «стоп-кран» is a goal like "stop-motion", not a stop
new_case; rm -f "$A/on"; SID=sh1
want_hit    "/autopilot стоп-кран is a goal (start)" '/autopilot стоп-кран'
want_hit    "/autopilot stop-motion is a goal (start)" '/autopilot stop-motion'
new_case; SID=sh2; printf 'session=sh2\n' > "$A/on"
want_nostop "/autopilot стоп-кран records no stop" '/autopilot стоп-кран'
want_nostop "/autopilot СТОП-КРАН records no stop" '/autopilot СТОП-КРАН'
want_nostop "/autopilot stop-motion records no stop" '/autopilot stop-motion'
want_kind   "/autopilot стоп - still a stop" exact '/autopilot стоп'
# m4: short polite or address words around the exact phrase keep it exact; the other README languages record a loose stop
for pr in 'Autopilot, stop.' 'okay, turn off autopilot' 'Hey Claude, turn off autopilot' 'Ok. Turn off autopilot, please' 'autopilot: off' \
          'Thanks, stop the autopilot now' 'Автопилот, стоп' 'автопилот: выкл'; do
  want_kind "exact stop «${pr}»: kind=exact" exact "$pr"
done
for pr in "autopilot: don't stop until all tests pass" 'Hey Claude, stop autopilot asking me questions' 'okay, autopilot, stop asking me questions'; do
  want_kind "never exact: «${pr}»" loose "$pr"
done
want_nostop "a question stays no stop: «Hey Claude, turn off autopilot?»" 'Hey Claude, turn off autopilot?'
for pr in 'вимкни автопілот' 'Зупини автопілот!' 'Будь ласка, вимкни автопілот' 'Schalte den Autopilot aus' 'Autopilot ausschalten, bitte' \
          'Stoppe den Autopilot' 'Désactive le pilote automatique' "Arrête l'autopilote" 'Apaga el piloto automático' 'Desactiva el autopilot, por favor' \
          'Desligue o piloto automático' 'Spegni il pilota automatico' "Disattiva l'autopilota" 'Wyłącz autopilota' 'Otopilotu kapat' \
          'オートパイロットを止めてください。' 'オートパイロットをオフにして' '오토파일럿 꺼줘' '오토파일럿 중지' '关闭自动驾驶' '停止 autopilot'; do
  want_kind "localized stop «${pr}»: kind=loose" loose "$pr"
done
for pr in 'Schalte den Autopilot nicht aus' 'Spegni il pilota automatico quando i test passano' 'Wie schalte ich den Autopilot aus?' \
          'Desactiva el piloto automático del dron' '自动驾驶怎么关闭'; do
  want_nostop "localized, not a stop: «${pr}»" "$pr"
done
new_case; SID=sl9; printf 'session=sl9\n' > "$A/on"; intent 'вимкни автопілот'; hook
expect "a localized (loose) stop alone does not switch off" continue "$ON"
: > "$A/stop"; hook
expect "...but it lets the model's own stop file through" off "Stop was requested"
rm -f "$(SREQ)" "$(PEND)"

# A bare stop word PAUSES (user's rule, 02.12): <project>/.claude/autopilot/paused-user, the answer ends, autopilot stays
# on; it is not a stop request. Any other prompt lifts the pause. Only an explicit phrase naming autopilot switches off.
PU() { printf '%s' "$A/paused-user"; }
want_pause() {   # want_pause <name> <prompt>
  rm -f "$(PU)" "$(SREQ)"; intent "$2"
  if [ "$ICODE" = 0 ] && [ -f "$(PU)" ] && [ ! -e "$(SREQ)" ] && [ -f "$A/on" ] && [ -n "$IOUT" ]; then ok "$1"; else bad "$1" "no pause (code $ICODE, out: $IOUT)"; fi
  rm -f "$(PU)" "$(SREQ)" "$(PEND)"
}
want_nopause() {
  rm -f "$(PU)" "$(SREQ)"; intent "$2"
  if [ "$ICODE" = 0 ] && [ ! -e "$(PU)" ]; then ok "$1"; else bad "$1" "paused by mistake"; fi
  rm -f "$(PU)" "$(SREQ)" "$(PEND)"
}
new_case; SID=pz1
for w in 'стоп' 'Стоп!' 'СТОЙ' 'хватит.' 'Пауза' 'подожди...' 'stop' 'STOP!' 'Stop.' 'pause' 'wait' '  стоп  ' 'стоп🛑'; do
  want_pause "bare stop word pauses: $w" "$w"
done
intent 'стоп'; case "$IOUT" in *"PAUSE"*"one-line status"*"not"*"switch"*) ok "pause: the model is told to end the answer with a status and not to switch off" ;; *) bad "pause message" "$IOUT" ;; esac
rm -f "$(PU)"
want_pause "pause autopilot pauses (not a stop)" 'pause autopilot'
want_pause "Please pause the autopilot. pauses" 'Please pause the autopilot.'
want_pause "pause the autopilot please pauses" 'pause the autopilot please'
want_pause "Pause autopilot for a minute pauses" 'Pause autopilot for a minute'
want_pause "«Приостанови автопилот» pauses (no stop)" 'Приостанови автопилот'
want_stop   "explicit phrase is a stop request: выключи автопилот" 'выключи автопилот'
[ ! -e "$(PU)" ] && ok "explicit off phrase: no pause" || bad "off phrase paused" "marker exists"
want_nopause "stop word inside a sentence: Стоп, а почему тест падает?" 'Стоп, а почему тест падает?'
want_nopause "stop word inside a sentence: stop the server" 'stop the server and restart it'
want_nopause "stop word inside a sentence: подожди, сначала тесты" 'подожди, сначала запусти тесты'
new_case; rm -f "$A/on"; SID=pz2
want_nopause "no run on: a bare stop word pauses nothing" 'стоп'
new_case; SID=pz3; : > "$(PU)"
intent 'Another Claude session sent a message: <agent-message from="x">done</agent-message>'
[ -z "$IOUT" ] && [ -e "$(PU)" ] && ok "a subagent report is not the user: the pause stays" || bad "agent message lifted the pause" "$IOUT"
intent '<task-notification><task-id>b1</task-id><status>completed</status></task-notification>'
[ -z "$IOUT" ] && [ -e "$(PU)" ] && ok "a task notification is not the user: the pause stays" || bad "notification lifted the pause" "$IOUT"
IOUT="$(SRC_PROMPT 'continue autopilot: back on pace' | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>/dev/null)"
[ -z "$IOUT" ] && [ -e "$(PU)" ] && ok "a scheduler fire (pacing wake-up) is not the user: the pause stays" || bad "scheduler lifted the pause" "$IOUT"
intent 'сделай ещё тест'
case "$IOUT" in *"Pause lifted"*"continue the autopilot work"*) ok "next prompt while paused: pause lifted message" ;; *) bad "pause lifted message" "$IOUT" ;; esac
[ ! -e "$(PU)" ] && ok "next prompt while paused: the marker is removed" || bad "pause marker" "left behind"
intent 'ещё одно сообщение'; [ -z "$IOUT" ] && ok "after the pause is lifted: no more messages" || bad "lift once" "$IOUT"
: > "$(PU)"; intent 'выключи автопилот'
[ ! -e "$(PU)" ] && [ -f "$(SREQ)" ] && ok "explicit off while paused: marker removed, stop recorded" || bad "off while paused" "pu/req wrong"
rm -f "$(SREQ)"
# Stop hook: paused -> the turn may end, autopilot stays on; no flag -> the marker is removed; the model is not forced on
# Only the session that owns the run pauses or lifts it: another session in the same folder does neither (review 8)
new_case; printf 'session=owner-s\nnonce=abcdefabcdef12\n' > "$A/on"; SID=other-s
rm -f "$(PU)"; intent 'stop'
[ ! -e "$(PU)" ] && ok "another session's bare stop does not pause the owner's run" || bad "cross-session pause" "paused-user written"
: > "$(PU)"; intent 'how are you'
[ -e "$(PU)" ] && ! case "$IOUT" in *"Pause lifted"*) true ;; *) false ;; esac && ok "another session's prompt does not lift the owner's pause (and says nothing)" || bad "cross-session lift" "$IOUT"
SID=owner-s; intent 'go on'
[ ! -e "$(PU)" ] && ok "the owner's next prompt lifts its own pause" || bad "owner lift" "still paused"
rm -f "$(PU)" "$(PEND)"
new_case; SID=pz4; printf 'session=pz4\n' > "$A/on"; : > "$A/paused-user"; touch "$A/.stamp" "$A/.idle"; hook
expect "paused: the Stop hook lets the turn end" release
[ -f "$A/on" ] && [ -f "$A/paused-user" ] && [ ! -e "$A/.stamp" ] && [ ! -e "$A/.idle" ] && ok "paused: flag and marker stay, stamp and idle are cleaned" || bad "paused state" "$(ls -A "$A")"
rm -f "$A/paused-user"; hook; expect "pause lifted: the Stop hook holds the run again" continue "$ON"
new_case; SID=pz5; rm -f "$A/on"; : > "$A/paused-user"; hook
[ ! -e "$A/paused-user" ] && ok "no flag: the Stop hook removes a stale pause marker" || bad "stale pause" "left behind"
new_case; SID=pz6; printf 'session=pz6\n' > "$A/on"; : > "$A/paused-user"; : > "$A/stop"; mkdir -p "$H/.claude/autopilot-stopreq"; printf 'session=pz6\nat=%s\n' "$(date +%s)" > "$(SREQ)"; hook
expect "explicit stop while paused: still switched off" off "Stop was requested"
# Status line: ● autopilot: on / autopilot: paused / autopilot: off, on the left
sl() { OUT="$(printf '{"session_id":"%s","workspace":{"project_dir":"%s"},"rate_limits":{"five_hour":{"used_percentage":7,"resets_at":%s}}}' "$SID" "$P" $((NOW + 60)) | HOME="$H" "$SH" "$LINE")"; }
new_case; SID=sl1; printf 'session=sl1\n' > "$A/on"; sl
[ "$OUT" = $'\033[2;32m●\033[0m autopilot: on · 5h: 7%' ] && ok "status line: on (one marker)" || bad "status line on" "$OUT"
: > "$A/paused-user"; sl
[ "$OUT" = "autopilot: paused · 5h: 7%" ] && ok "status line: paused (no ▶ marker contradicting it)" || bad "status line paused" "$OUT"
rm -f "$A/on" "$A/paused-user"; sl
[ "$OUT" = "autopilot: off · 5h: 7%" ] && ok "status line: off (a log, no flag)" || bad "status line off" "$OUT"
rm -f "$A/log.md"; sl
[ "$OUT" = "5h: 7%" ] && ok "status line: no log, no flag: no indicator" || bad "status line none" "$OUT"
# The user's word lifting pacing (ADR 0006): the whole message of the run's own session, never a question; the record
# <config>/autopilot-pace-override/<session> carries that window's reset (the Stop hook side is tested with pacing)
OVR() { printf '%s' "$H/.claude/autopilot-pace-override/$SID"; }
povr() {   # povr <name> <prompt> <expected record without at=, "" = none> [context fragment]
  rm -f "$(OVR)"; intent "$2"
  if [ -z "$3" ]; then
    if [ ! -e "$(OVR)" ]; then ok "$1"; else bad "$1" "record written: $(cat "$(OVR)")"; fi
  elif [ "$(grep -v '^at=' "$(OVR)" 2>/dev/null | tr '\n' ' ')" = "$3" ] && grep -q '^at=[0-9]' "$(OVR)"; then
    case "$IOUT" in *"${4:-lifted pacing}"*) ok "$1" ;; *) bad "$1" "context: $IOUT" ;; esac
  else bad "$1" "record: '$(cat "$(OVR)" 2>/dev/null)' != '$3'"; fi
}
new_case; SID=po1; printf 'session=po1\n' > "$A/on"; usage 30 3600 20 400000; F5=$((NOW + 3600)); FW=$((NOW + 400000))
povr "pacing word: 'use it all' records the 5-hour window with its reset" 'use it all' "window=five until=$F5 " "The user lifted pacing for the current 5-hour window until"
case "$IOUT" in *"the limit thresholds still apply."*"Under five_hour_action=off the 5-hour threshold still switches autopilot OFF"*) ok "pacing word: ... the context names what still applies" ;; *) bad "pacing word context" "$IOUT" ;; esac
[ ! -e "$(PEND)" ] && ok "pacing word: ... and it is no start command" || bad "pacing word pending" "written"
povr "pacing word: «Выжми!»" 'Выжми!' "window=five until=$F5 "
povr "pacing word: 'Use it all.' (any case, a full stop)" 'Use it all.' "window=five until=$F5 "
povr "pacing word: 'no pacing'" 'no pacing' "window=five until=$F5 "
povr "pacing word: 'use it all this week' records the week" 'use it all this week' "window=week until=$FW " "for the current week (both windows)"
povr "pacing word: «выжми неделю» records the week" 'выжми неделю' "window=week until=$FW "
povr "pacing word: 'weekly: burn it all'" 'weekly: burn it all' "window=week until=$FW "
povr "pacing word: '5h: use it all' (the window word)" '5h: use it all' "window=five until=$F5 "
povr "pacing word: 'use it all, 50 min to the reset' (the 5-hour reset is nearer)" 'use it all, 50 min to the reset' "window=five until=$F5 "
usage 30 3600 20 1500; FW=$((NOW + 1500))
povr "pacing word: «до сброса 20 минут — выжми» with the week resetting in 25 min selects the week" 'до сброса 20 минут — выжми' "window=week until=$FW "
povr "pacing word: '20 min left, use it all' too" '20 min left, use it all' "window=week until=$FW "
usage 30 3600 20 400000
printf 'five_hour_action=pause\n' > "$H/.claude/autopilot.conf"
povr "pacing word: under five_hour_action=pause" 'use it all' "window=five until=$F5 "
case "$IOUT" in *"switches autopilot OFF"*) bad "pacing word pause context" "$IOUT" ;; *) ok "pacing word: ... no OFF line under five_hour_action=pause" ;; esac
rm -f "$H/.claude/autopilot.conf"
povr "pacing word: the user's own 14.12 phrasing (lead-in, purpose clause)" 'Хорошо, главное используй лимит до максимума, чтобы не терять время и лимит зря.' "window=five until=$F5 "
povr "pacing word: «Используй весь лимит»" 'Используй весь лимит' "window=five until=$F5 "
povr "pacing word: 'ok, use the full limit so we don't waste it'" "ok, use the full limit so we don't waste it" "window=five until=$F5 "
povr "pacing word: 'max out the limit'" 'max out the limit' "window=five until=$F5 "
for pq in 'не используй лимит до максимума' 'Хорошо, главное почини тесты, чтобы не терять время' 'используй лимит до максимума?' 'ok, use the full limit for the tests'; do
  povr "pacing word: not the word: «${pq}»" "$pq" ""
done
for pq in 'use it all?' 'use it all and fix the tests' 'please check why use it all fails' 'выжми максимум из тестов' 'burn it all?!' 'stop pacing please'; do
  povr "pacing word: not the whole message or a question: «${pq}»" "$pq" ""
done
rm -f "$(OVR)"; IOUT="$(SRC_PROMPT 'use it all' | HOME="$H" CLAUDE_PROJECT_DIR="$P" "$SH" "$INTENT" 2>/dev/null)"
[ ! -e "$(OVR)" ] && [ -z "$IOUT" ] && ok "pacing word: a scheduler fire (source) records nothing" || bad "pacing word source" "$IOUT"
povr "pacing word: a task notification records nothing" '<task-notification>use it all</task-notification>' ""
printf 'session=other\n' > "$A/on"; povr "pacing word: another session's run: nothing" 'use it all' ""
rm -f "$A/on"; povr "pacing word: no run on: nothing" 'use it all' ""
printf 'session=po1\n' > "$A/on"; rm -f "$H/.claude/autopilot-usage"; povr "pacing word: no limit data: nothing recorded" 'use it all' ""
case "$IOUT" in *"there is no limit data"*) ok "pacing word: ... and the model is told so in one line" ;; *) bad "pacing word no data" "$IOUT" ;; esac
usage 30 -60 20 400000; povr "pacing word: a 5-hour reset in the past is unknown: nothing" 'use it all' ""
usage 30 3600 20 400000; rm -rf "$H/.claude/autopilot-pace-override"; mkdir -p "$C/elsewhere"
if mklink "$C/elsewhere" "$H/.claude/autopilot-pace-override"; then
  intent 'use it all'
  [ -z "$(ls -A "$C/elsewhere")" ] && ok "pacing word: never written into a linked folder" || bad "pacing word link" "$(ls -A "$C/elsewhere")"
fi
