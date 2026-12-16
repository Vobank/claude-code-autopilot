#!/usr/bin/env bash
# claude-code-autopilot — UserPromptSubmit hook: a deterministic start of autopilot.
# https://github.com/Vobank/claude-code-autopilot
#
# Why: whether autopilot starts used to depend on the model reading the skill. Measured (Arena, 27.11): with a
# small, finite goal the model often decided by itself that "autopilot is not needed" and never wrote the flag,
# even after the user's own /autopilot command. The user's explicit command is the decision; the model only
# carries it out. This hook recognises the command in the user's own prompt and records it; the Stop hook then
# holds the turn (at most twice) until the run has really started or the model records that it declined.
#
# Input:  UserPromptSubmit JSON on stdin (session_id, cwd, prompt, ...).
# Output: nothing, or (only on an explicit command) one context line for the model on stdout. Always exits 0.
# Writes: on a prompt of the user's own naming autopilot: <config>/autopilot-startreq/<session id> (session=, at=; #85,
#         below); only on an explicit command: <config>/autopilot-pending/<session id> (session=, at=, until=, root=, weekstop=),
#         <config> = $CLAUDE_CONFIG_DIR or ~/.claude. Nothing in the project: a cloned repository cannot plant or
#         redirect it, and a prompt in another session cannot touch this session's file.
# Recognised (the first 300 bytes of the prompt; Cyrillic letters take two bytes each):
#   1. /autopilot, /autopilot:autopilot at the start (leading spaces/new lines allowed), typed or as Claude Code expands it
#      (<command-message>… <command-name>/autopilot:autopilot</command-name> <command-args>…), with any goal after it
#      — but not when its first argument switches off or asks, as a whole word (stop, off, disable, deactivate, pause, cancel,
#      halt, quit, exit, kill, abort, turn/switch (it) off, shut (it) down, optionally after "please"; status, help, end, enough only as the whole
#      argument; стоп, стой, пауза, выкл, отмена, хватит, выключ…, отключ…, останов…, заверш…, законч…, прекрат…, отмени…,
#      вимкн…, зупини…, lower case, capitalised or all caps, followed by punctuation or not; статус only as the
#      whole argument; optionally after «пожалуйста»/«будь ласка»), and never while a run is on in this project
#      (then nothing is recorded: an argument the off-words miss must not come back as "start autopilot" when that
#      run ends). A new line right after the command is fine. An argument that ends with "?" ("status?",
#      «сколько ещё осталось?») is not a start; nor is a zero duration ("for 0 hours"), nor a
#      name glued to the command ("/autopilot.sh fails"). Typographic signs (… « » “ ” „ — – no-break space) are read
#      as their ASCII forms first, so an off-word ends at "…" or "»" too.
#   2. Plain language only when the WHOLE first sentence of the prompt is the command (an optional leading
#      greeting/filler word and "please"; an optional duration; then the end of the prompt, "." or "!", or a new
#      line): "enable|turn on|switch on|start|launch|activate (the) autopilot", "aktiviere (den) Autopilot",
#      «включи|включай|запусти|запускай автопилот», «работай в автопилоте», «используй навык автопилот»,
#      «увімкни|запусти автопілот» (Cyrillic: lower case, capitalised or all caps); without a verb only with a duration:
#      "autopilot for 3 hours", «автопилот на 3 часа» / «автопілот на 2 години». So "Enable autopilot. Goal: …"
#      counts, while "Enable autopilot on the drone…", "Enable autopilot, nothing happens", «Включи автопилотный
#      режим…» or «Включи автопилот, доведи проект» do not (the last one is then left to the skill).
#   Everything else is left to the skill on purpose (the phrase later in the text, quoted, a question, negated,
#   other languages, typos): a missed command only means the skill decides as before. A false one costs one short
#   hold: the hold message tells the model to record "declined" when the prompt was not a request to start now.
# A prompt that is ONLY a stop word (стоп, стой, хватит, пауза, подожди, stop, pause, wait) PAUSES: it writes
# <project>/.claude/autopilot/paused-user (the Stop hook lets the turn end) and tells the model so; the next prompt
# removes it ("pause lifted"). Only a phrase naming autopilot ("turn off autopilot", «выключи автопилот», /autopilot
# stop) is a stop request. Writes there: that marker only, and only while a run is on. A stop request is recorded only
# while a run is on in the project, and neither it nor a pause ever comes from a scheduler fire or a notification.
# A prompt of this session that is not a command removes the session's record, so a command from an earlier turn
# (interrupted with Esc, superseded, or not started because another session's run was on) never holds a later one.
# Deadline: only right after the command — "/autopilot for 3 hours …", "Enable autopilot for the next 90 min",
# «Включи автопилот на 3 часа» -> until=<epoch> (at most 7 days). A duration inside the goal is not a deadline.
# Cost: runs on every prompt of every session. Builtins only on the hot path (no fork unless a command matched);
# keeps at most 256 KiB of input and reads the rest through without keeping it (Claude Code counts an unread
# stdin as a failed hook); a longer input is never a command. Parsing is bytewise (LC_ALL=C). No non-ASCII regex
# under nocasematch (bash 5.3 on Cygwin exits silently on one), so Cyrillic is matched by case patterns or by
# regexes evaluated with nocasematch off.
# Compat: bash 3.2+ (macOS), Git Bash on Windows.

LC_ALL=C
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 262144 x; do :; done; else cat >/dev/null 2>&1; fi; }
input=""; whole=1
if [ ! -t 0 ]; then
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then IFS= read -r -N 262144 input && { whole=0; drain; }
  else IFS= read -r -d '' -n 262144 input && { whole=0; drain; }; fi
fi
hd="${input:0:8192}"
re='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]{1,128})"'; sid=""; [[ $hd =~ $re ]] && sid="${BASH_REMATCH[1]}"
[ -n "$sid" ] || exit 0
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; pd="$cfg/autopilot-pending"; pf="$pd/$sid"
re='"cwd"[[:space:]]*:[[:space:]]*"([^"]*)"'; cwd=""; [[ $hd =~ $re ]] && cwd="${BASH_REMATCH[1]//\\\\//}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
pu="$root/.claude/autopilot/paused-user"   # the user paused the answer with a bare "stop" (see below)
ownrun() {   # this session owns the run in this project (the flag's session=), or the flag has no owner yet
  local l own="" f="$root/.claude/autopilot/on"
  [ -f "$f" ] && [ ! -L "$f" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do l="${l#$'\xef\xbb\xbf'}"; case "$l" in session=*) own="${l#session=}"; own="${own%$'\r'}"; break ;; esac; done < "$f"   # a BOM as the Stop hook reads it: never an unowned flag
  [ -z "$own" ] || [ "$own" = "$sid" ]
}
lift() {   # any prompt but a pause or an explicit stop ends a pause: say so (builtin test; rm only when there is one)
  # A subagent's report or a background-task notification arrives as a prompt too, but it is not the user: it never
  # lifts the user's pause (02.12: a hand-back quoting "switches autopilot off" reached this hook).
  case "$hd" in *'<agent-message'*|*'<task-notification'*|*'"prompt":"Another Claude session'*|*'[SYSTEM NOTIFICATION'*) return 0 ;; esac
  # Nor does a scheduler fire (CronCreate, /loop, a wake-up: a "source" field): autopilot's own pacing wake-up
  # ("continue autopilot: back on pace") must not end a pause the user asked for (14.12, review 35 follow-up).
  local re='"source"[[:space:]]*:[[:space:]]*[^[:space:]]'; [[ $input =~ $re ]] && return 0
  if [ -e "$pu" ] && [ ! -L "$pu" ] && ownrun; then   # another session in the same folder never lifts the owner's pause
    rm -f "$pu" 2>/dev/null
    printf '%s\n' "[autopilot] Pause lifted: do what the user asks, then continue the autopilot work."
  fi
}
miss() {   # not a command: forget an earlier command of this session; lift a pause
  lift
  if [ -e "$pf" ] || [ -L "$pf" ]; then rm -f "$pf" 2>/dev/null; fi
  exit 0
}
[ "$whole" = 1 ] || miss   # an input over 256 KiB is never a command, but it is a new prompt
case "$hd" in *'"prompt"'*) ;; *) miss ;; esac
# the start of the prompt value, without needing its closing quote (a long pasted goal may run past 8 KiB);
# a new line ends a sentence (". "), other escapes become spaces
rest="${hd#*\"prompt\"}"; re='^[[:space:]]*:[[:space:]]*"'; [[ $rest =~ $re ]] || miss
rest="${rest:${#BASH_REMATCH[0]}}"; rest="${rest:0:700}"
re='^((\\.|[^"\\])*)'; [[ $rest =~ $re ]]; p="${BASH_REMATCH[1]}"
pwhole=""; [ "${rest:${#BASH_REMATCH[0]}:1}" = '"' ] && pwhole=1   # the whole prompt was read (it ends within 700 bytes)
# Not the user: a scheduler fire (Claude Code adds "source"), a background-task notification, another agent's or
# session's message. Such a prompt never starts autopilot and never counts as the user's stop.
notuser=""; notstart=""
re='"source"[[:space:]]*:[[:space:]]*[^[:space:]]'; [[ $input =~ $re ]] && { notuser=1; notstart=1; }   # anywhere in the input
# a notification or an agent's message: for a start, anywhere in it (fail safe); for the user's stop, only when the
# message begins with one, below (a user who pastes such text later in the message still stops autopilot)
case "$hd" in *'<agent-message'*|*'<task-notification'*|*'"prompt":"Another Claude session'*|*'[SYSTEM NOTIFICATION'*) notstart=1 ;; esac
p="${p//\\r\\n/. }"; p="${p//\\n/. }"; p="${p//\\r/ }"; p="${p//\\t/ }"; p="${p//\\\"/\"}"; p="${p//\\\\/\\}"
p="${p#"${p%%[![:space:].]*}"}"; p="${p:0:300}"   # (a leading new line became ". ")
# (checked after the leading spaces and new lines are gone: " <task-notification>" is one too)
case "$p" in '<task-notification'*|'<agent-message'*|'Another Claude session'*|'[SYSTEM NOTIFICATION'*) notuser=1 ;; esac
p="${p//für/fuer}"; p="${p//Für/Fuer}"; p="${p//FÜR/FUER}"   # German "für" without a non-ASCII regex
# typographic signs as ASCII (smart punctuation on phones, Russian quotes): … « » “ ” „ — – ‑ and a no-break space
p="${p//…/...}"; p="${p//«/\"}"; p="${p//»/\"}"; p="${p//“/\"}"; p="${p//”/\"}"; p="${p//„/\"}"
p="${p//—/ - }"; p="${p//–/ - }"; p="${p//‑/-}"; p="${p//$'\xc2\xa0'/ }"
# The user's start record (#85): a prompt of the user's own (no scheduler fire, notification or agent message) that
# names autopilot anywhere (autopilot, /autopilot…, автопилот, автопілот; any case) writes <config>/autopilot-startreq/
# <session id> (at=). The Stop hook holds a run only with it (consumed by the run's first stop) or with the binding that
# made of it, so a flag the model writes on its own is never held. Loose on purpose: it only permits a hold, and the
# skill itself starts only on such a word. A recorded stop of the user's (below) removes an unconsumed one. Only this
# hook writes the folder; the flag guard denies commands and file tools that touch it.
if [ -z "$notstart" ] && [ -z "$notuser" ]; then
  pv="${input#*\"prompt\"}"; pe='"[,}]*'; pv="${pv#*\"}"; pv="${pv%%$pe}"   # the prompt's text: to the first " followed by , or }
  case "$pv" in *[Aa][Uu][Tt][Oo][Pp][Ii][Ll][Oo][Tt]*|*автопил*|*Автопил*|*АВТОПИЛ*|*автопіл*|*Автопіл*|*АВТОПІЛ*)
    srd="$cfg/autopilot-startreq"
    if [ ! -L "$srd" ] && mkdir -p "$srd" 2>/dev/null; then
      ut="$srd/.$sid.$$"; un="${EPOCHSECONDS:-}"; [ -n "$un" ] || un="$(date +%s)"
      rm -f "$ut" 2>/dev/null
      { printf 'session=%s\nat=%s\n' "$sid" "$un" > "$ut" && mv -f "$ut" "$srd/$sid"; } 2>/dev/null || rm -f "$ut" 2>/dev/null
    fi ;;
  esac
  pv=""
fi
[ -n "$p" ] || miss
# The user's own weekly-limit unlock (SKILL.md section 2): the whole message is "yes-yes-yes" / «да-да-да» (case,
# spaces, hyphens and end punctuation ignored). Recorded per session in <config>/autopilot-unlockreq/<session id>
# (at=); autopilot-start.sh honours --unlocked only with a fresh record of its own session and turns it into the run's
# record (run.<nonce>), which the Stop hook requires beside .claude/autopilot/unlocked (#47: the model's word alone
# unlocked the week before). Only the prompt hook writes the folder; the flag guard denies commands that touch it.
if [ -z "$notuser" ] && [ -n "$pwhole" ]; then
  u="${p//[[:space:]-]/}"; u="${u%"${u##*[!.!]}"}"
  re='^(((y|Y)(e|E)(s|S)){3}|((Д|д)(А|а)){3})$'
  if [[ $u =~ $re ]]; then
    ud="$cfg/autopilot-unlockreq"
    if [ ! -L "$ud" ] && mkdir -p "$ud" 2>/dev/null; then
      ut="$ud/.$sid.$$"; un="${EPOCHSECONDS:-}"; [ -n "$un" ] || un="$(date +%s)"
      rm -f "$ut" 2>/dev/null
      { printf 'session=%s\nat=%s\n' "$sid" "$un" > "$ut" && mv -f "$ut" "$ud/$sid"; } 2>/dev/null || rm -f "$ut" 2>/dev/null
    fi
  fi
fi
# The take-over question (autopilot-start.sh, another live session owns the run): it leaves takeover.<session>.ask in
# the same folder; any later message of the user's own in this session is the reply, recorded as takeover.<session>.ok,
# and only then does --takeover pass (#47: the model's word alone took another session's run over before).
ud="$cfg/autopilot-unlockreq"
if [ -z "$notuser" ] && [ ! -L "$ud" ] && [ -f "$ud/takeover.$sid.ask" ] && [ ! -L "$ud/takeover.$sid.ask" ]; then
  ut="$ud/.t$sid.$$"; un="${EPOCHSECONDS:-}"; [ -n "$un" ] || un="$(date +%s)"
  rm -f "$ut" 2>/dev/null
  { printf 'session=%s\nat=%s\n' "$sid" "$un" > "$ut" && mv -f "$ut" "$ud/takeover.$sid.ok"; } 2>/dev/null || rm -f "$ut" 2>/dev/null
fi

hit=0; after=""   # after: the text right after the command (where a deadline may follow)
# Off-words: the first argument switches autopilot off or asks about it. Whole words only ("end-to-end tests",
# "status bar", «стопка задач», «выкладка» are goals); status/help/end only as the whole argument.
# A word ends at anything but a letter, digit, "_" or "-" (so "stop…", "stop»" end it; "stop-motion" does not).
offen='^[[:space:].'\''"(-]*((please|pls),?[[:space:]]+)?((stop|off|disable|deactivate|pause|cancel|halt|quit|exit|kill|abort|(turn|switch)[[:space:]]+(it[[:space:]]+)?off|shut[[:space:]]+(it[[:space:]]+)?down)([^[:alnum:]_-]|$)|(status|help|end|enough)[[:space:].!?]*$)'
offru() {   # offru <text>: does it start with a Russian/Ukrainian off-word? (case patterns, no regex)
  # Cyrillic has no case folding here (bytewise), so each word is listed lower case, capitalised and all caps.
  local t="${1#"${1%%[![:space:].]*}"}" w e
  while :; do case "$t" in [\"\'\(-]*|[[:space:]]*) t="${t:1}" ;; *) break ;; esac; done   # quotes, "(", "- "
  for w in "пожалуйста" "Пожалуйста" "ПОЖАЛУЙСТА" "будь ласка" "Будь ласка" "БУДЬ ЛАСКА"; do
    case "$t" in "$w"[[:space:][:punct:]]*) t="${t#"$w"}"; t="${t#"${t%%[![:space:][:punct:]]*}"}"; break ;; esac
  done
  # whole words: followed by the end, a space, punctuation or a non-Cyrillic sign («Пауза!», «пауза, потом…»,
  # «ВЫКЛ», «Стоп…», «стоп🛑»; typographic signs are ASCII by now; UTF-8 lead bytes C2 E2 E3 F0 never start a
  # Cyrillic letter)
  # A hyphen continues the word, as in English ("stop-motion"): «стоп-кран» is a goal, not «стоп» (review 35).
  for w in стоп Стоп СТОП стой Стой СТОЙ пауза Пауза ПАУЗА выкл Выкл ВЫКЛ отмена Отмена ОТМЕНА хватит Хватит ХВАТИТ; do
    case "$t" in "$w"-[![:space:][:punct:]]*) continue ;; esac
    case "$t" in "$w"|"$w"[[:space:][:punct:]]*|"$w"$'\xc2'*|"$w"$'\xe2'*|"$w"$'\xe3'*|"$w"$'\xf0'*) return 0 ;; esac
  done
  # English off-words followed by such a sign ("stop🛑", "stop。"): the off-word regex cannot see non-ASCII bytes
  for w in stop Stop STOP off Off OFF disable Disable pause Pause PAUSE cancel Cancel quit Quit exit Exit enough Enough; do
    case "$t" in "$w"$'\xc2'*|"$w"$'\xe2'*|"$w"$'\xe3'*|"$w"$'\xf0'*) return 0 ;; esac
  done
  # «статус» only as the whole argument («Статус!», «статус?»), like "status": «статус проекта» is a goal
  e="${t%"${t##*[![:space:][:punct:]]}"}"
  case "$e" in статус|Статус|СТАТУС) return 0 ;; esac
  # stems: every form of the verb (выключи, выключай, отключить, остановись, заверши, закончи, прекрати, отмени…)
  case "$t" in
    выключ*|Выключ*|ВЫКЛЮЧ*|отключ*|Отключ*|ОТКЛЮЧ*|останов*|Останов*|ОСТАНОВ*|заверш*|Заверш*|ЗАВЕРШ*|\
    законч*|Законч*|ЗАКОНЧ*|прекрат*|Прекрат*|ПРЕКРАТ*|отмени*|Отмени*|ОТМЕНИ*|\
    вимкн*|Вимкн*|ВИМКН*|зупини*|Зупини*|ЗУПИНИ*) return 0 ;;
  esac
  return 1
}
asks() {   # asks <text>: does the argument end with "?" ("/autopilot status?", «/autopilot сколько ещё осталось?»)?
  local t="${1%"${1##*[![:space:].]}"}"   # trailing spaces and the ". " a new line became
  case "$t" in *'?') return 0 ;; esac
  return 1
}
# The user's own stop (Arena, 01.12: the model wrote .claude/autopilot/stop itself and switched a run off "because
# the goal was met"): /autopilot stop|off|…, /autopilot:stop, or a whole short message that switches off naming the
# autopilot ("turn off autopilot", "disable the autopilot", "turn autopilot off", "stop/kill/end/quit autopilot", with
# "please" before or "thanks"/"now" after; «выключи/отключи/останови автопилот», «стоп автопилот», with «пожалуйста» or
# «спасибо»). Not a question ("turn off autopilot?"), and a bare "stop"/«стоп» only pauses. Recorded per session in <config>/autopilot-stopreq/<session id>; the flag guard and the
# Stop hook honour a stop file written by the model only with this record (the panel's and phone's stop=1 need none).
# These exact forms write kind=exact, and the Stop hook switches off on such a record by itself; the loose match further
# down writes kind=loose, which only permits the model's own stop file.
sd="$cfg/autopilot-stopreq"
# A later message of the user's own that is, as a whole, a take-back ("no wait, keep going", "don't stop",
# «нет, продолжай», «не выключай»), or that opens with a negated stop clause ("wait, don't stop, finish the parser
# first"), withdraws an earlier stop request: the model may not use it any more. Any other
# message leaves it: replies while the model is switching off ("wait, push the branch first", "continue with the
# summary") are not a take-back. A stop below writes it again.
if [ -z "$notuser" ] && { [ -f "$sd/$sid" ] || [ -L "$sd/$sid" ]; }; then
  sq_="'"; x="${p//$'\xe2\x80\x99'/$sq_}"; x="${x%"${x##*[![:space:][:punct:]]}"}"; wk=""
  kp='(keep[[:space:]]+(going|working|it[[:space:]]+on)|go[[:space:]]+on|carry[[:space:]]+on|resume|continue|don.?t[[:space:]]+stop|do[[:space:]]+not[[:space:]]+stop|(i[[:space:]]+)?changed[[:space:]]+my[[:space:]]+mind|just[[:space:]]+kidding)'
  re="^((no|sorry|oh|ok|okay|wait|actually)[[:space:],!.-]+)*${kp}([[:space:],!.-]+(${kp}|please|then|autopilot|working|going|it))*\$"
  shopt -s nocasematch; [[ $x =~ $re ]] && wk=1; shopt -u nocasematch
  rk='(продолжай|Продолжай|ПРОДОЛЖАЙ|работай[[:space:]]+дальше|Работай[[:space:]]+дальше|не[[:space:]]+выключай|Не[[:space:]]+выключай|не[[:space:]]+останавливай(ся)?|Не[[:space:]]+останавливай(ся)?|не[[:space:]]+отключай|Не[[:space:]]+отключай|я[[:space:]]+передумал|Я[[:space:]]+передумал|передумал|Передумал|шучу|Шучу)'
  re="^((нет|Нет|НЕТ|стой|Стой|ой|Ой|подожди|Подожди)[[:space:],!.-]+)*${rk}([[:space:],!.-]+(${rk}|работать|дальше|пожалуйста|автопилот|автопилота))*\$"
  [[ $x =~ $re ]] && wk=1
  # A message that OPENS with a negated stop as a clause of its own takes it back too, whatever follows (review 35:
  # "wait, don't stop, finish the parser first", «не выключай, сначала допиши парсер» kept the record). Only the off
  # verb itself, optionally with autopilot/it/yet, then a , ; : . ! or -: "don't stop the server, ..." is no take-back.
  if [ -z "$wk" ]; then
    re='^((no|sorry|oh|ok|okay|wait|actually|hold[[:space:]]+on|hang[[:space:]]+on)[[:space:],!.-]+)*(don.?t|do[[:space:]]+not)[[:space:]]+(stop|quit|end|disable|(turn|switch)[[:space:]]+(it[[:space:]]+|(the[[:space:]]+)?autopilot[[:space:]]+)?off|shut[[:space:]]+(it[[:space:]]+|(the[[:space:]]+)?autopilot[[:space:]]+)?down)([[:space:]]+((the[[:space:]]+)?autopilot|it|yet|now|just[[:space:]]+yet))*[[:space:]]*[,;:.!-]'
    shopt -s nocasematch; [[ $x =~ $re ]] && wk=1; shopt -u nocasematch
    re='^((нет|Нет|НЕТ|стой|Стой|ой|Ой|подожди|Подожди|ПОДОЖДИ|погоди|Погоди)[[:space:],!.-]+)*(не|Не|НЕ)[[:space:]]+(выключай|отключай|останавливай(ся)?|ВЫКЛЮЧАЙ|ОТКЛЮЧАЙ|ОСТАНАВЛИВАЙ(СЯ)?)([[:space:]]+(автопилот|АВТОПИЛОТ|его|пока|ещё|еще))*[[:space:]]*[,;:.!-]'
    [[ $x =~ $re ]] && wk=1
  fi
  [ -n "$wk" ] && rm -f "$sd/$sid" 2>/dev/null
fi
# stopreq [exact]: kind=exact for a whole message that is an exact switch-off (the Stop hook then switches off by
# itself); kind=loose (the default) for the loose match below, which only permits the model's own stop file.
stopreq() {
  [ -z "$notuser" ] || return 0   # a scheduler fire, a notification or an agent's message is never the user's stop
  [ -L "$sd" ] && return 0
  mkdir -p "$sd" 2>/dev/null || return 0
  local t="$sd/.$sid.$$" n="${EPOCHSECONDS:-}" k=loose; [ -n "$n" ] || n="$(date +%s)"
  [ "${1:-}" = exact ] && k=exact
  rm -f "$t" 2>/dev/null
  { printf 'session=%s\nat=%s\nkind=%s\n' "$sid" "$n" "$k" > "$t" && mv -f "$t" "$sd/$sid"; } 2>/dev/null || rm -f "$t" 2>/dev/null
  rm -f "$pu" 2>/dev/null   # switching off ends a pause (no "pause lifted" note)
  rm -f "$cfg/autopilot-startreq/$sid" 2>/dev/null   # a stop is no start (#85): an unconsumed start record goes
  return 0
}
# ustop exact|loose: the user's stop phrase, recorded only when there is a run to stop (review 35: a record written with
# no run on outlived it and ended the user's next run at its first stop). The run of this session (or an unowned flag)
# gets the given kind; a run of another session in this project a loose record (it only lets this session's model write
# the panel's stop=1, which the owner's Stop hook honours); no run, nothing.
ustop() {
  [ -z "$notuser" ] || return 0
  if ownrun; then stopreq "$1"
  elif [ -f "$root/.claude/autopilot/on" ] && [ ! -L "$root/.claude/autopilot/on" ]; then stopreq loose; fi
  return 0
}
# A prompt that is ONLY a stop word (стоп, стой, хватит, пауза, подожди, stop, pause, wait, enough, halt; any case,
# trailing punctuation/emoji ignored) is a PAUSE, not a stop (user's rule, 02.12): the current answer ends, autopilot
# stays on, the next message resumes. Marker: <project>/.claude/autopilot/paused-user (the Stop hook lets the turn
# end while it exists). Only when a run is on; it is not a stop request.
pause() {
  local ad="$root/.claude/autopilot"
  # only the session that owns the run pauses it: a bare "stop" typed in another session in the same folder is not
  # the owner's (review: it released the owner's Stop hook); a scheduler fire or a notification never pauses (review 35)
  if [ -z "$notuser" ] && [ -f "$ad/on" ] && [ ! -L "$ad/on" ] && [ ! -L "$ad" ] && [ ! -L "$root/.claude" ] && [ ! -L "$pu" ] && ownrun && : > "$pu" 2>/dev/null; then
    if [ -e "$pf" ] || [ -L "$pf" ]; then rm -f "$pf" 2>/dev/null; fi
    printf '%s\n' "[autopilot] The user wrote a bare stop word: this is a PAUSE, not a switch-off. Do not touch the autopilot flag. End this answer now with a one-line status (where you stopped); do not start anything new. Autopilot stays on; the user's next message resumes it (to switch it off the user says \"turn off autopilot\")."
    exit 0
  fi
  miss
}
isstop() {   # isstop <argument>: an off-word that switches off (not status, help or a question)
  local e="${1#"${1%%[![:space:]]*}"}"; e="${e%"${e##*[![:space:][:punct:]]}"}"
  asks "$1" && return 1
  case "$e" in [Ss]tatus|STATUS|[Hh]elp|HELP|статус|Статус|СТАТУС) return 1 ;; esac
  shopt -s nocasematch; if [[ $1 =~ $offen ]]; then shopt -u nocasematch; return 0; fi; shopt -u nocasematch
  offru "$1"
}
# exactoff <argument>: the WHOLE argument is one off command ("/autopilot stop", "/autopilot off, please", «/autopilot
# выключи»): an exact stop. A sentence that only starts with one ("/autopilot stop asking me questions") or a pause
# word ("/autopilot pause") is a loose one: it permits the model's stop file but never switches off by itself.
exactoff() {
  local t="${1#"${1%%[![:space:]]*}"}" re v
  t="${t%%[$'\xc2\xe2\xe3\xf0']*}"; t="${t%"${t##*[![:space:][:punct:]]}"}"
  re='^((please|pls),?[[:space:]]+)?(stop|off|disable|deactivate|cancel|halt|quit|exit|kill|abort|end|enough|(turn|switch)[[:space:]]+(it[[:space:]]+)?off|shut[[:space:]]+(it[[:space:]]+)?down)([[:space:],]+(please|pls|thanks|now))?$'
  shopt -s nocasematch; if [[ $t =~ $re ]]; then shopt -u nocasematch; return 0; fi; shopt -u nocasematch
  for v in "пожалуйста" "Пожалуйста" "ПОЖАЛУЙСТА" "спасибо" "Спасибо" "СПАСИБО"; do t="${t#"$v"}"; t="${t%"$v"}"; done
  t="${t#"${t%%[![:space:],]*}"}"; t="${t%"${t##*[![:space:],]}"}"
  case "$t" in ""|*[[:space:]]*|пауза|Пауза|ПАУЗА|стой|Стой|СТОЙ) return 1 ;; esac
  offru "$t"
}
e="${p%"${p##*[![:space:][:punct:]]}"}"
# Emoji / non-ASCII signs after the word ("стоп🛑", "stop。"): UTF-8 lead bytes C2 E2 E3 F0 never start a Cyrillic letter
w="${e%%[$'\xc2\xe2\xe3\xf0']*}"; w="${w%"${w##*[![:space:][:punct:]]}"}"
shopt -s nocasematch
# explicit: the WHOLE message is one short phrase naming the autopilot ("turn off autopilot", "disable the autopilot",
# "turn autopilot off, thanks", "please stop the autopilot", "Autopilot, stop.", with up to three short polite or address
# words before it: "okay, turn off autopilot", "Hey Claude, turn off autopilot"); a longer text that merely contains it
# never switches off by itself ("autopilot: don't stop until tests pass" is at most a loose record below)
xpre='^((please|pls|ok|okay|alright|so|now|hey|hi|hello|claude|thanks|thank[[:space:]]+you)[[:space:]]*[,!.:;-]*[[:space:]]+){0,3}'
xsuf='([[:space:]]*[,!.]*[[:space:]]+(please|pls|thanks|thx|thank[[:space:]]+you|now|claude)){0,2}$'
re="${xpre}((stop|disable|deactivate|end|kill|exit|quit)[[:space:]]+(the[[:space:]]+)?autopilot|(the[[:space:]]+)?autopilot([[:space:]]*[,:-])?[[:space:]]+(stop|off|(turn|switch)[[:space:]]+(it[[:space:]]+)?off|shut[[:space:]]+(it[[:space:]]+)?down)|(turn|switch|shut)[[:space:]]+off[[:space:]]+(the[[:space:]]+)?autopilot|(turn|switch|shut)[[:space:]]+(the[[:space:]]+)?autopilot[[:space:]]+off|shut[[:space:]]+(the[[:space:]]+)?autopilot[[:space:]]+down)${xsuf}"
# a question ("turn off autopilot?") asks about switching off; it is not the command
pq="${p%"${p##*[![:space:]]}"}"; isq=""; case "$pq" in *"?"|*$'\xef\xbc\x9f') isq=1 ;; esac   # "?" or the fullwidth "？"
if [ -z "$isq" ] && [[ $w =~ $re ]]; then shopt -u nocasematch; ustop exact; miss; fi
shopt -u nocasematch
# a polite word before or after the Russian phrase ("пожалуйста, выключи автопилот", "выключи автопилот, спасибо")
for pw in "пожалуйста" "Пожалуйста" "ПОЖАЛУЙСТА" "спасибо" "Спасибо" "СПАСИБО"; do
  case "$w" in "$pw"[,[:space:]]*) w="${w#"$pw"}"; w="${w#"${w%%[![:space:],]*}"}" ;; esac
  case "$w" in *[,[:space:]]"$pw") w="${w%"$pw"}"; w="${w%"${w##*[![:space:],]}"}" ;; esac
done
for pw in "автопилот" "Автопилот" "АВТОПИЛОТ"; do   # «Автопилот, стоп», «автопилот: выкл», «автопилот - стоп» as «автопилот стоп»
  case "$w" in "$pw, "*|"$pw: "*|"$pw - "*) w="$pw ${w#"$pw"*[,:-] }" ;; esac
done
case "$w" in   # explicit: the phrase names the autopilot (Cyrillic: lower case, capitalised, all caps)
  "стоп автопилот"|"Стоп автопилот"|"СТОП АВТОПИЛОТ"|"автопилот стоп"|"Автопилот стоп"|"АВТОПИЛОТ СТОП"|\
  "автопилот выкл"|"Автопилот выкл"|"АВТОПИЛОТ ВЫКЛ"|"выключи автопилот"|"Выключи автопилот"|"ВЫКЛЮЧИ АВТОПИЛОТ"|\
  "останови автопилот"|"Останови автопилот"|"ОСТАНОВИ АВТОПИЛОТ"|"отключи автопилот"|"Отключи автопилот"|"ОТКЛЮЧИ АВТОПИЛОТ"|\
  /autopilot:stop|"/autopilot:stop "*) [ -n "$isq" ] || { ustop exact; miss; } ;;
  # a bare stop word is only a pause
  [Ss]top|STOP|[Pp]ause|PAUSE|[Ww]ait|WAIT|[Ee]nough|ENOUGH|[Hh]alt|HALT|\
  стоп|Стоп|СТОП|стой|Стой|СТОЙ|хватит|Хватит|ХВАТИТ|пауза|Пауза|ПАУЗА|подожди|Подожди|ПОДОЖДИ) pause ;;
esac
case "$p" in "<command-"*"<command-name>/autopilot:stop</command-name>"*|"<command-"*"<command-name>autopilot:stop</command-name>"*) ustop exact; miss ;; esac
# Other README languages (de, es, fr, it, pl, pt-BR, tr, uk, ja, ko, zh-CN; English and Russian are above): a whole
# short message that is a common way to say "turn off autopilot" there writes a LOOSE record (review 35: «вимкни
# автопілот», "Schalte den Autopilot aus" recorded nothing, and the flag guard then denied the model's stop file). The
# lists are not exhaustive and the model still reads the message, so it never switches off by itself. ASCII letters are
# lowered first (a loop of builtins, only with a run on and a word for autopilot in the message); the regexes run with
# nocasematch off (non-ASCII, see the header), so a non-ASCII capital is listed as such.
if [ -z "$notuser" ] && [ -n "$pwhole" ] && [ -z "$isq" ] && [ "${#e}" -le 160 ] && [ -f "$root/.claude/autopilot/on" ]; then
  lo="$e"
  case "$lo" in *[Pp][Ii][Ll][Oo][Tt]*|*автопіл*|*Автопіл*|*АВТОПІЛ*|*オートパイロット*|*自動操縦*|*自动驾驶*|*오토파일럿*|*조종*) ;; *) lo="" ;; esac
  while [ -n "$lo" ]; do case "$lo" in *"。"|*"！"|*"．") lo="${lo%???}"; lo="${lo%"${lo##*[![:space:][:punct:]]}"}" ;; *) break ;; esac; done
  if [ -n "$lo" ]; then
    up_=ABCDEFGHIJKLMNOPQRSTUVWXYZ; lw_=abcdefghijklmnopqrstuvwxyz
    for ((i = 0; i < 26; i++)); do lo="${lo//${up_:i:1}/${lw_:i:1}}"; done
    lp='^((bitte|please|por[[:space:]]+favor|s.{1,3}il[[:space:]]+(te|vous)[[:space:]]+pla(i|î)t|stp|svp|per[[:space:]]+favore|prosz(ę|e)|l(ü|u)tfen|ok|okay|hey|hallo|hola|ol(á|a)|ciao|salut|claude)[[:space:]]*[,!.:;-]*[[:space:]]+){0,2}'
    ls_='([[:space:]]*[,!.]*[[:space:]]+(bitte|please|por[[:space:]]+favor|s.{1,3}il[[:space:]]+(te|vous)[[:space:]]+pla(i|î)t|stp|svp|per[[:space:]]+favore|prosz(ę|e)|l(ü|u)tfen|danke|gracias|merci|grazie|obrigad(o|a)|dzi(ę|e)kuj(ę|e)|te(ş|s)ekk(ü|u)rler|sofort|jetzt|ahora|maintenant|agora|adesso|teraz|(ş|s)imdi|claude)){0,2}$'
    ln_="((den|das|le|la|el|o|il|lo|the)[[:space:]]+|l('|’))?(autopilot(en|a|e|o|u)?|pilote[[:space:]]+automatique|piloto[[:space:]]+autom(á|a)tico|pilota[[:space:]]+automatico|otopilot(u)?|otomatik[[:space:]]+pilot(u)?|tryb[[:space:]]+autopilota)"
    lv1='(deaktiviere|deaktivier|stoppe|stopp|beende|d(é|e)sactive(z)?|arr(ê|e)te(z)?|(é|e|É)tein(s|dre|gnez)|coupe(z)?|stoppe(z)?|desactiva|apaga|det(é|e)n|detenga|para|desativ(e|a)|deslig(ue|a)|pare|disattiva|spegni|ferma|stoppa|interrompi|wy(ł|l)(ą|a)cz|zatrzymaj|zako(ń|n)cz)'
    lv2='(aus|ausschalten|abschalten|deaktivieren|stoppen|beenden|stop|off|d(é|e)sactiv(é|er)|arr(ê|e)t(é|er)|(é|e)teindre|couper|apagado|desactivado|desactivar|apagar|detener|parar|desligado|desativado|desligar|desativar|spento|disattivato|disattivare|spegnere|fermare|wy(ł|l)(ą|a)cz(ony|y(ć|c))?|zatrzymaj|kapat((ı|i)n)?|kapa|durdur(un)?)'
    lre="${lp}(${lv1}[[:space:]]+${ln_}|${ln_}([[:space:]]*[,:-])?[[:space:]]+${lv2}|(schalte|schalt|mach|mache)[[:space:]]+${ln_}[[:space:]]+(aus|ab))${ls_}"
    lu='(вимкни|Вимкни|ВИМКНИ|вимкніть|Вимкніть|вимкнути|Вимкнути|зупини|Зупини|ЗУПИНИ|зупиніть|Зупиніть|зупинити|Зупинити|відключи|Відключи|ВІДКЛЮЧИ|стоп|Стоп|СТОП)'
    lun='(автопілот|Автопілот|АВТОПІЛОТ)(а|А)?'
    lure="^((будь[[:space:]]+ласка|Будь[[:space:]]+ласка|БУДЬ[[:space:]]+ЛАСКА)[[:space:]]*[,!.:;-]*[[:space:]]+)?(${lu}[[:space:]]+${lun}|${lun}([[:space:]]*[,:-])?[[:space:]]+(${lu}|вимкнись|Вимкнись|зупинись|Зупинись))([[:space:]]*[,!.]*[[:space:]]+(будь[[:space:]]+ласка|дякую))?\$"
    lja='^(オートパイロット|自動操縦|autopilot)(を|は)?[[:space:]]*(止めて|とめて|停止して|停止|オフにして|オフ|切って|終了して|終了|やめて)(ください|下さい)?$'
    lko='^(오토파일럿|자동[[:space:]]*조종|autopilot)(을|를|은|는)?[[:space:]]*(꺼[[:space:]]*(줘|주세요|라)?|끄기|끄자|중지([[:space:]]*(해[[:space:]]*(줘|주세요)?|하기))?|멈춰[[:space:]]*(줘|주세요)?|정지([[:space:]]*해[[:space:]]*(줘|주세요)?)?|종료([[:space:]]*해[[:space:]]*(줘|주세요)?)?)$'
    lzh='^(请)?[[:space:]]*((关闭|关掉|停止|停掉|结束|退出)[[:space:]]*(自动驾驶(模式|仪)?|autopilot)|(自动驾驶(模式|仪)?|autopilot)[[:space:]]*(关闭|关掉|停止|停))(吧)?$'
    if [[ $lo =~ $lre ]] || [[ $lo =~ $lure ]] || [[ $lo =~ $lja ]] || [[ $lo =~ $lko ]] || [[ $lo =~ $lzh ]]; then ustop loose; miss; fi
  fi
fi
# Fail toward stopping: beyond the exact phrases above, a short message of the user's own that names autopilot together
# with an off word is a stop request ("great work, stop autopilot, I'm going to sleep", «выключи уже этот автопилот»,
# «пора выключать автопилот», "autopilot, enough"). This record is kind=loose: it only PERMITS the model to switch off
# (the flag guard and the Stop hook honour its stop file with it) and never switches off by itself, unlike the exact
# forms above (kind=exact); the model still reads the message and decides, so an unneeded record ("autopilot, stop
# asking questions", "autopilot: don't stop until all tests pass") costs little, while a missed stop keeps a run going
# that the user wants ended.
# Not when the off word is negated next to autopilot ("don't stop autopilot", "never, ever stop the autopilot", «не
# выключай автопилот»), the sentence with it is a question rather than a request ("autopilot off? no, keep it on",
# "how do I turn off autopilot?"; "can you stop autopilot please?" counts), the words name a part of autopilot
# (autopilot-stop.sh, "the autopilot stop hook", "the autopilot server", «стоп-хук», «сервер автопилота»), it tells how
# («как выключить автопилот»), the first sentence is a start command, it asks for a pause ("pause autopilot",
# «приостанови автопилот»: that pauses), it is a quote ("> stop autopilot"), the message is not the user's (a scheduler
# fire, a notification, another agent) or no run of this session is on.
if [ -z "$notuser" ] && [ -n "$pwhole" ] && ownrun; then
  sq_="'"; ps_="${p//$'\xe2\x80\x99'/$sq_}"; ps_="${ps_//$'\xe2\x80\x98'/$sq_}"   # phone apostrophes ’ ‘ as ' (variable: bash 3.2 too)
  # parts of autopilot are not autopilot: take them out first
  ap='(the[[:space:]]+|your[[:space:]]+|this[[:space:]]+)?autopilot'
  repart="${ap}([-.][[:alnum:]_][[:alnum:]_.-]*|[[:space:]]+(stop[[:space:]]+)?(hook|hooks|server|panel|script|scripts|code|repo|repository|tests?|command|commands|button|app|file|log|flag|feature|function|config|settings?|docs?|readme))([^[:alnum:]_]|\$)"
  y="$ps_"; i=0
  shopt -s nocasematch
  while [ "$i" -lt 8 ] && [[ $y =~ $repart ]]; do y="${y/"${BASH_REMATCH[0]}"/ }"; i=$((i + 1)); done
  shopt -u nocasematch
  for n in стоп-хук Стоп-хук "сервер автопилот" "Сервер автопилот" "панель автопилот" "Панель автопилот" "хук автопилот" "Хук автопилот"; do y="${y//"$n"/ }"; done
  nm=""; case "$y" in *[Aa]utopilot*|*AUTOPILOT*|*автопилот*|*Автопилот*|*АВТОПИЛОТ*) nm=1 ;; esac
  if [ -n "$nm" ]; then
    off=""; neg=""; st=""; pz=""
    ov='(stop|disable|deactivate|disengage|terminate|abort|kill|halt|quit|cancel|end|exit|(turn|switch)[[:space:]]+(it[[:space:]]+)?off|shut[[:space:]]+(it[[:space:]]+)?down)'
    reoff="(^|[^[:alnum:]_])(${ov}|off|enough|shut[[:space:]]+${ap}[[:space:]]+down)([^[:alnum:]_]|\$)"
    # the negation reaches autopilot: "don't stop (the) autopilot", "don't let the autopilot stop", "never, ever stop it"
    rn='(don.?t|dont|do[[:space:]]+not|never|nobody|no[[:space:]]+one|no[[:space:]]+need[[:space:]]+to|under[[:space:]]+no|no[[:space:]]+circumstances|mustn.?t|must[[:space:]]+not|shouldn.?t|should[[:space:]]+not|won.?t|can.?t|cannot|not)'
    reneg="(^|[^[:alnum:]_])${rn},?([[:space:]]+[[:alpha:]]+){0,5}[[:space:]]+(${ov}[[:space:]]+${ap}|${ap}([[:space:]]+[[:alpha:]]+){0,1}[[:space:]]+(stop|end|quit|halt))"
    rest_="(^|[^[:alnum:]_/])(enable|start|turn[[:space:]]+on|switch[[:space:]]+on|resume)[[:space:]]+${ap}([^[:alnum:]_]|\$)|^/(autopilot:)?autopilot([[:space:]]|\$)"
    rpz="(^|[^[:alnum:]_])pause[[:space:]]+${ap}"
    rpol="^((hey|ok|okay|so|claude|please)[[:space:],]+)*(((can|could|would|will)[[:space:]]+you)([[:space:]]+please)?[[:space:]]+(${ov}|shut)|please[[:space:]]+${ov})"
    re='^(([^.!?;]|\.[^[:space:].!?;])*)'; [[ $y =~ $re ]]; s1="${BASH_REMATCH[1]}"   # the first sentence
    shopt -s nocasematch
    [[ $y =~ $reneg ]] && neg=1
    [[ $s1 =~ $rest_ ]] && st=1
    [[ $y =~ $rpz ]] && pz=1
    shopt -u nocasematch
    # each sentence: one with an off word that is not a question (or is a polite request) makes it a stop
    rest2="$y"; k=0
    while [ -n "$rest2" ] && [ "$k" -lt 6 ] && [ -z "$off" ]; do
      k=$((k + 1)); re='^(([^.!?;]|\.[^[:space:].!?;])*)(.?)'; [[ $rest2 =~ $re ]] || break
      c="${BASH_REMATCH[1]}"; t="${BASH_REMATCH[3]}"; rest2="${rest2:${#BASH_REMATCH[0]}}"; rest2="${rest2#"${rest2%%[![:space:].!?;]*}"}"
      c="${c#"${c%%[![:space:]]*}"}"; [ -n "$c" ] || continue
      ho=""; po=""
      shopt -s nocasematch; [[ $c =~ $reoff ]] && ho=1; [[ $c =~ $rpol ]] && po=1; shopt -u nocasematch
      case "$c" in *выключ*|*Выключ*|*ВЫКЛЮЧ*|*отключ*|*Отключ*|*ОТКЛЮЧ*|*останов*|*Останов*|*ОСТАНОВ*|*выруб*|*Выруб*|*ВЫРУБ*|*стоп*|*Стоп*|*СТОП*|*хватит*|*Хватит*|*ХВАТИТ*|*прекрат*|*Прекрат*|*прекращ*|*Прекращ*|*заверш*|*Заверш*|*законч*|*Законч*) ho=1 ;; esac
      case "$c" in можешь*|Можешь*|сможешь*|Сможешь*|можно*|Можно*|пожалуйста*|Пожалуйста*) po=1 ;; esac
      [ -n "$ho" ] || continue
      { [ "$t" = "?" ] && [ -z "$po" ]; } && continue
      off=1
    done
    # Russian negation that reaches autopilot: «не выключай автопилот», «не надо автопилот выключать»; how-to: «как выключить»
    rrn='(не|Не|НЕ|нельзя|Нельзя|никто|Никто)'
    rrs='(выключ|Выключ|отключ|Отключ|останов|Останов|останав|Останав|выруб|Выруб|прекрат|прекращ|заверш|законч)'
    rrw='(автопилот|Автопилот|АВТОПИЛОТ)'
    rreneg="(^|[[:space:],])${rrn}[[:space:]]+([^[:space:]]+[[:space:]]+){0,2}(${rrs}[^[:space:]]*[[:space:]]+([^[:space:]]+[[:space:]]+){0,1}${rrw}|${rrw}[^[:space:]]*[[:space:]]+([^[:space:]]+[[:space:]]+){0,1}${rrs})"
    [[ $y =~ $rreneg ]] && neg=1
    case "$y" in *"как выключ"*|*"Как выключ"*|*"как отключ"*|*"Как отключ"*|*"как останов"*|*"Как останов"*) neg=1 ;; esac
    case " $s1" in *" включи автопилот"*|*" Включи автопилот"*|*" запусти автопилот"*|*" Запусти автопилот"*) st=1 ;; esac
    case "$ps_" in *приостанов*|*Приостанов*|*ПРИОСТАНОВ*|*"на паузу"*|*"На паузу"*) pz=1 ;; esac
    case "$ps_" in ">"*) st=1 ;; esac   # a quote ("> stop autopilot") is no request
    if [ -n "$pz" ] && [ -z "$neg" ] && [ -z "$st" ]; then pause; fi
    [ -n "$off" ] && [ -z "$neg" ] && [ -z "$st" ] && { stopreq; miss; }
  fi
fi
# The user's word lifting pacing for one window (docs/adr/0006-pace-usage-over-windows.md): the WHOLE message of the
# user's own, in the session that owns the run here, is "use it all" / «выжми» or a close form, not a question. Phrases
# (ASCII any case; Cyrillic lower case, capitalised or all caps): use it all|up, use (up) the rest, spend it all, burn
# it (all), go all out, full speed, no pacing, stop pacing, don't pace, pace off; выжми (всё/все), выжимай, используй
# всё/все, трать всё/все, жги, не экономь, без экономии. Optional window word before or after it (5-hour|five-hour|5h,
# week|weekly, "for/of/in/on (the|this)", "window"/"limit"; пятичасов…, недел…) and an optional time clause (N min|h,
# "left"/"to the reset"; до сброса N минут, N минут до сброса, осталось N минут), separated by , — – : ; or a space.
# Window: the word decides; else with N minutes the week when its reset is within max(10 min, N/2) of now + N; else the
# 5-hour window. Record: <config>/autopilot-pace-override/<session id> = window=, until=<that window's reset>, at=; the
# Stop hook honours it for that window only (a week lifts both). Builtins until a phrase matched.
pacew() {   # pacew <text> -> PW_W (five|week|"" = none named), PW_S (seconds of the time clause, "" = none); 1 = no phrase
  local x="$1" i=0 cut cen tcl tcb ww tru wru u sep='([[:space:]]*[,:;.-]+[[:space:]]*|[[:space:]]+)' t=""
  PW_W=""; PW_S=""
  cen='(use[[:space:]]+it[[:space:]]+(all|up)|use[[:space:]]+(up[[:space:]]+)?the[[:space:]]+rest|spend[[:space:]]+it[[:space:]]+all|burn[[:space:]]+it([[:space:]]+all)?|go[[:space:]]+all[[:space:]]+out|full[[:space:]]+speed|use[[:space:]]+(the[[:space:]]+)?(full|whole|entire)[[:space:]]+limit|use[[:space:]]+the[[:space:]]+limit[[:space:]]+(to[[:space:]]+the[[:space:]]+max(imum)?|fully)|max[[:space:]]+out[[:space:]]+the[[:space:]]+limit|(don.?t|do[[:space:]]+not)[[:space:]]+save[[:space:]]+the[[:space:]]+limit|no[[:space:]]+pacing|stop[[:space:]]+pacing|(don.?t|do[[:space:]]+not)[[:space:]]+pace|pace[[:space:]]+off)'
  # a time clause with "left"/"to the reset" first: "5h left" is a time, a bare "5h" is the window word
  tcl='[0-9]{1,4}[[:space:]]*(minutes|minute|mins|min|m|hours|hour|hrs|hr|h)[[:space:]]+(left|remaining|(to|until|till|before)[[:space:]]+(the[[:space:]]+)?reset)'
  tcb='[0-9]{1,4}([[:space:]]*(minutes|minute|mins|min|m|hours|hour|hrs|hr)|[[:space:]]+h)'
  ww='((for|of|in|on)[[:space:]]+)?((the|this)[[:space:]]+)?(5-hour|five-hour|five[[:space:]]+hour|5h|weekly|week)([[:space:]]+(window|limit))?'
  local mu='(минут|минуты|минуту|мин|час|часа|часов|ч|МИНУТ|МИНУТЫ|МИНУТУ|МИН|ЧАС|ЧАСА|ЧАСОВ|Ч)'
  tru="((до|До|ДО)[[:space:]]+(сброса|СБРОСА)[[:space:]]+[0-9]{1,4}[[:space:]]*${mu}|[0-9]{1,4}[[:space:]]*${mu}[[:space:]]+((до|ДО)[[:space:]]+(сброса|СБРОСА)|осталось|ОСТАЛОСЬ)|(осталось|Осталось|ОСТАЛОСЬ)[[:space:]]+[0-9]{1,4}[[:space:]]*${mu}([[:space:]]+(до|ДО)[[:space:]]+(сброса|СБРОСА))?)"
  wru='((на|На|НА)[[:space:]]+)?((эту|этой|Эту|Этой|ЭТУ|ЭТОЙ)[[:space:]]+)?(пятичасов|Пятичасов|ПЯТИЧАСОВ|недел|Недел|НЕДЕЛ)[^[:space:],:;.!-]*([[:space:]]+(окно|лимит|ОКНО|ЛИМИТ))?'
  local rls="^(${tcl})${sep}" rlb="^(${tcb})${sep}" rts="${sep}(${tcl})\$" rtb="${sep}(${tcb})\$" rlw="^(${ww})${sep}" rtw="${sep}(${ww})\$"
  local rlr="^(${tru})${sep}" rtr="${sep}(${tru})\$" rlv="^(${wru})${sep}" rtv="${sep}(${wru})\$" rn='[0-9]+[[:space:]]*([^[:space:],:;.!0-9-]+)'
  while [ "$i" -lt 4 ]; do   # strip at most a window word and a time clause, from either end
    i=$((i + 1)); cut=""
    shopt -s nocasematch
    if [ -z "$PW_S" ] && { [[ $x =~ $rls ]] || [[ $x =~ $rlb ]]; }; then t="${BASH_REMATCH[1]}"; x="${x:${#BASH_REMATCH[0]}}"; cut=s
    elif [ -z "$PW_S" ] && { [[ $x =~ $rts ]] || [[ $x =~ $rtb ]]; }; then t="${BASH_REMATCH[2]}"; x="${x%"${BASH_REMATCH[0]}"}"; cut=s
    elif [ -z "$PW_W" ] && [[ $x =~ $rlw ]]; then t="${BASH_REMATCH[1]}"; x="${x:${#BASH_REMATCH[0]}}"; cut=w
    elif [ -z "$PW_W" ] && [[ $x =~ $rtw ]]; then t="${BASH_REMATCH[2]}"; x="${x%"${BASH_REMATCH[0]}"}"; cut=w
    fi
    shopt -u nocasematch
    if [ -z "$cut" ]; then   # Cyrillic regexes with nocasematch off (see the header)
      if [ -z "$PW_S" ] && [[ $x =~ $rlr ]]; then t="${BASH_REMATCH[1]}"; x="${x:${#BASH_REMATCH[0]}}"; cut=s
      elif [ -z "$PW_S" ] && [[ $x =~ $rtr ]]; then t="${BASH_REMATCH[2]}"; x="${x%"${BASH_REMATCH[0]}"}"; cut=s
      elif [ -z "$PW_W" ] && [[ $x =~ $rlv ]]; then t="${BASH_REMATCH[1]}"; x="${x:${#BASH_REMATCH[0]}}"; cut=w
      elif [ -z "$PW_W" ] && [[ $x =~ $rtv ]]; then t="${BASH_REMATCH[2]}"; x="${x%"${BASH_REMATCH[0]}"}"; cut=w
      fi
    fi
    case "$cut" in
      s) [[ $t =~ $rn ]] || break
         u="${BASH_REMATCH[1]}"; PW_S="${BASH_REMATCH[0]%%[!0-9]*}"; PW_S="${PW_S#"${PW_S%%[!0]*}"}"; PW_S=$(( ${PW_S:-0} * 60 ))
         case "$u" in [Mm]|[Mm][Ii][Nn]*|мин*|Мин*|МИН*) ;; *) PW_S=$((PW_S * 60)) ;; esac   # else hours
         [ "$PW_S" -gt 0 ] || PW_S="" ;;
      w) case "$t" in *[Ww][Ee][Ee][Kk]*|*недел*|*Недел*|*НЕДЕЛ*) PW_W=week ;; *) PW_W=five ;; esac ;;
      *) break ;;
    esac
  done
  local rc="^${cen}\$"
  shopt -s nocasematch; if [[ $x =~ $rc ]]; then shopt -u nocasematch; return 0; fi; shopt -u nocasematch
  case "$x" in
    выжми|Выжми|ВЫЖМИ|выжимай|Выжимай|ВЫЖИМАЙ|"выжми всё"|"выжми все"|"Выжми всё"|"Выжми все"|"ВЫЖМИ ВСЁ"|"ВЫЖМИ ВСЕ"|\
    "используй всё"|"используй все"|"Используй всё"|"Используй все"|"ИСПОЛЬЗУЙ ВСЁ"|"ИСПОЛЬЗУЙ ВСЕ"|\
    "трать всё"|"трать все"|"Трать всё"|"Трать все"|"ТРАТЬ ВСЁ"|"ТРАТЬ ВСЕ"|жги|Жги|ЖГИ|\
    "не экономь"|"Не экономь"|"НЕ ЭКОНОМЬ"|"без экономии"|"Без экономии"|"БЕЗ ЭКОНОМИИ"|\
    "используй лимит до максимума"|"Используй лимит до максимума"|"используй лимит по максимуму"|"Используй лимит по максимуму"|\
    "используй лимит полностью"|"Используй лимит полностью"|"используй весь лимит"|"Используй весь лимит"|\
    "используй лимит на максимум"|"Используй лимит на максимум"|"не экономь лимит"|"Не экономь лимит"|\
    "лимит не экономь"|"Лимит не экономь"|"трать лимит полностью"|"Трать лимит полностью"|\
    "трать весь лимит"|"Трать весь лимит") return 0 ;;
  esac
  return 1
}
if [ -z "$notuser" ] && [ -z "$notstart" ] && [ -n "$pwhole" ] && [ "${#p}" -le 240 ]; then   # bytes under LC_ALL=C: 240 = about 120 Cyrillic letters
  sq_="'"; x="${p//$'\xe2\x80\x99'/$sq_}"
  x="${x%"${x##*[![:space:].!\"]}"}"; x="${x#"${x%%[![:space:]\"]*}"}"   # the closing ". ! quotes" and opening quotes
  while [[ $x == *"  "* ]]; do x="${x//  / }"; done
  case "$x" in *'?'*|*$'\xef\xbc\x9f'*) x="" ;; esac   # a question ("use it all?") asks about it; it is not the word
  # A short lead-in ("ok,", «хорошо, главное») and a trailing purpose clause (", so we don't waste it", «, чтобы не
  # терять время») around the phrase keep it the word (14.12: «Хорошо, главное используй лимит до максимума, чтобы не
  # терять время и лимит зря» was not heard). A negation or anything else around it still is not the word.
  rl='^(хорошо|Хорошо|ок|Ок|окей|Окей|ладно|Ладно|давай|Давай|да|Да)[[:space:]]*[,.!]*[[:space:]]+'
  [[ $x =~ $rl ]] && x="${x:${#BASH_REMATCH[0]}}"
  rl='^(главное|Главное)[[:space:]]*[,:]?[[:space:]]+'; [[ $x =~ $rl ]] && x="${x:${#BASH_REMATCH[0]}}"
  rl=',?[[:space:]]+(чтобы|чтоб)[[:space:]].*$'; [[ $x =~ $rl ]] && x="${x%"${BASH_REMATCH[0]}"}"
  shopt -s nocasematch
  rl='^(ok|okay|alright|fine|yes)[[:space:]]*[,.!]*[[:space:]]+((the[[:space:]]+main[[:space:]]+thing[[:space:]]+is|just)[[:space:],:]+)?'
  [[ $x =~ $rl ]] && x="${x:${#BASH_REMATCH[0]}}"
  rl=',?[[:space:]]+(so([[:space:]]+that)?|in[[:space:]]+order[[:space:]]+to|to[[:space:]]+not)[[:space:]].*$'; [[ $x =~ $rl ]] && x="${x%"${BASH_REMATCH[0]}"}"
  shopt -u nocasematch
  if [ -n "$x" ] && pacew "$x" && ownrun; then
    now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
    case "${AUTOPILOT_TEST_NOW:-}" in ''|*[!0-9]*) ;; *) [ "${AUTOPILOT_TEST:-}" = 1 ] && now="$AUTOPILOT_TEST_NOW" ;; esac
    uf="$cfg/autopilot-usage"; ufr=0; uwr=0
    if [ -f "$uf" ] && [ ! -L "$uf" ]; then
      while IFS= read -r -n 128 ln || [ -n "$ln" ]; do
        ln="${ln%$'\r'}"; v="${ln#*=}"; v="${v%%.*}"; v="${v//[!0-9]/}"; v="${v:0:12}"; v="${v#"${v%%[!0]*}"}"
        case "$ln" in five_reset=*) ufr="${v:-0}" ;; week_reset=*) uwr="${v:-0}" ;; esac
      done < "$uf"
    fi
    # a reset is trusted while it is ahead (a window's reset does not move, even when the figures are old)
    { [ "$ufr" -gt "$now" ] && [ "$ufr" -le $((now + 18600)) ]; } || ufr=0
    { [ "$uwr" -gt "$now" ] && [ "$uwr" -le $((now + 608400)) ]; } || uwr=0
    win="$PW_W"
    if [ -z "$win" ] && [ -n "$PW_S" ] && [ "$uwr" -gt 0 ]; then
      dw=$((uwr - now - PW_S)); [ "$dw" -lt 0 ] && dw=$((-dw)); tw=$((PW_S / 2)); [ "$tw" -ge 600 ] || tw=600
      [ "$dw" -le "$tw" ] && win=week
    fi
    win="${win:-five}"; wr_="$ufr"; wn="the current 5-hour window"
    [ "$win" = week ] && { wr_="$uwr"; wn="the current week (both windows)"; }
    od="$cfg/autopilot-pace-override"; of="$od/$sid"; done_=""
    if [ "$wr_" -gt 0 ] && [ ! -L "$od" ] && mkdir -p "$od" 2>/dev/null && [ ! -L "$od" ] && [ ! -d "$of" ]; then
      tmp="$od/.$sid.$$"; rm -f "$tmp" 2>/dev/null
      { printf 'window=%s\nuntil=%s\nat=%s\n' "$win" "$wr_" "$now" > "$tmp" && mv -f "$tmp" "$of"; } 2>/dev/null && done_=1
      [ -n "$done_" ] || rm -f "$tmp" 2>/dev/null
    fi
    if [ -n "$done_" ]; then
      fm='+%H:%M'; [ "$win" = week ] && fm='+%a %H:%M'
      t="$(date -d "@$wr_" "$fm" 2>/dev/null || date -r "$wr_" "$fm" 2>/dev/null)"
      msg="[autopilot] The user lifted pacing for $wn until ${t:-its reset} (recognised by the plugin, not by you): use the rest of it — no economy, lanes up to the lanes limit; the limit thresholds still apply."
      fa=""; [ -f "$cfg/autopilot.conf" ] && while IFS= read -r ln || [ -n "$ln" ]; do
        ln="${ln%%#*}"; ln="${ln//[[:space:]]/}"; case "$ln" in five_hour_action=*) fa="${ln#*=}"; break ;; esac
      done < "$cfg/autopilot.conf"
      case "$fa" in [Pp][Aa][Uu][Ss][Ee]) ;; *) msg="$msg Under five_hour_action=off the 5-hour threshold still switches autopilot OFF when it is reached." ;; esac
    elif [ "$wr_" -gt 0 ]; then
      msg="[autopilot] The user asked to lift pacing for $wn, but the plugin could not record it ($od is not writable or is a link), so pacing still applies; tell the user in one line."
    else
      msg="[autopilot] The user asked to lift pacing for $wn, but there is no limit data with that window's reset (the autopilot status line or panel writes it), so nothing was recorded; pacing does not run without that data anyway. Tell the user so in one line."
    fi
    printf '%s\n' "$msg"
    miss
  fi
fi
# 1. the slash command, typed or expanded by Claude Code (a new line after it became ". ")
shopt -s nocasematch
re='^/(autopilot:)?autopilot([[:space:]]|\.+([[:space:]]|$)|$)'   # "/autopilot.sh …" is not the command
if [[ $p =~ $re ]]; then
  after="${p:${#BASH_REMATCH[0]}}"; after=" $after"
  shopt -u nocasematch; isstop "$after" && { if exactoff "$after"; then ustop exact; else ustop loose; fi; }; shopt -s nocasematch
  if [[ $after =~ $offen ]]; then shopt -u nocasematch; miss; fi
  shopt -u nocasematch; offru "$after" && miss; asks "$after" && miss; shopt -s nocasematch
  hit=1
fi
case "$p" in
  "<command-"*)
    re='<command-name>/?(autopilot:)?autopilot</command-name>'
    if [[ $p =~ $re ]]; then
      after=""; are='<command-args>([^<]*)'; [[ $p =~ $are ]] && after=" ${BASH_REMATCH[1]}"
      shopt -u nocasematch; isstop "$after" && { if exactoff "$after"; then ustop exact; else ustop loose; fi; }; shopt -s nocasematch
      if [[ $after =~ $offen ]]; then shopt -u nocasematch; miss; fi
      shopt -u nocasematch; offru "$after" && miss; asks "$after" && miss; shopt -s nocasematch
      hit=1
    fi ;;
esac
# 2. plain language: the whole first sentence is the command (+ optional duration)
# A weekly stop right after the command, before or after a duration ("enable autopilot until 14% of the limit",
# «включи автопилот на 3 часа, до 20% недельного лимита»); only with the word limit. Number: the 2nd group of cap_en
# and of cap_ru.
cap_en='[[:space:],]+(until|till|up[[:space:]]+to|to)[[:space:]]+([0-9]{1,3})[[:space:]]*(%|[[:space:]]?percent|[[:space:]]?per[[:space:]]+cent)[[:space:]]+(of[[:space:]]+)?((the|my|your|our)[[:space:]]+)?((weekly|week|usage|subscription)[[:space:]]+)*limit'
ru_pct='%|процентов|процента|процент|Процентов|Процента|Процент|ПРОЦЕНТОВ|ПРОЦЕНТА|ПРОЦЕНТ|відсотків|відсотка|відсоток'
ru_lim='лимита|лимит|Лимита|Лимит|ЛИМИТА|ЛИМИТ|ліміту|ліміт|Ліміту|Ліміт'
ru_wk='недельного|недельный|Недельного|НЕДЕЛЬНОГО|НЕДЕЛЬНЫЙ|тижневого|тижневий|Тижневого|ТИЖНЕВОГО|ТИЖНЕВИЙ'
cap_ru="[[:space:],]+(до|До|ДО)[[:space:]]+([0-9]{1,3})[[:space:]]*(${ru_pct})[[:space:]]+((от|из|від|з)[[:space:]]+)?((${ru_wk})[[:space:]]+)?(${ru_lim})"
dur_en='([[:space:],]+(for|fuer)[[:space:]]+(the[[:space:]]+next[[:space:]]+)?[0-9]{1,6}[[:space:]]*(hours|hour|hrs|hr|h|stunden|stunde|minutes|minute|mins|min|minuten))?'
send='[[:space:]]*([.!]+([[:space:]]|$)|$)'
if [ "$hit" = 0 ]; then
  case "$p" in *'?'*) shopt -u nocasematch; miss ;; esac
  lead='^((ok|okay|now|please|so|then|hi|hello|hey|alright|yes|go|bitte|jetzt|also)[,!.]?[[:space:]]+)?(please[[:space:]]+|bitte[[:space:]]+)?'
  re="${lead}((enable|turn on|switch on|start|launch|activate)[[:space:]]+(the[[:space:]]+)?autopilot|aktiviere[[:space:]]+(den[[:space:]]+)?autopilot)"
  if [[ $p =~ $re ]]; then
    after="${p:${#BASH_REMATCH[0]}}"
    re="^${dur_en}(${cap_en})?${send}"; [[ $after =~ $re ]] && hit=1
    re="^(${cap_en})${dur_en}${send}"; [[ $after =~ $re ]] && hit=1
  fi
  # "autopilot for 3 hours" without a verb: only with a duration, the whole sentence (a bare "autopilot." is no command)
  re="${lead}autopilot"
  if [ "$hit" = 0 ] && [[ $p =~ $re ]]; then
    after="${p:${#BASH_REMATCH[0]}}"
    # without a verb the duration must end the whole prompt: "Autopilot for 2 hours. Then it stopped…" is a story
    re="^${dur_en%\?}(${cap_en})?[[:space:]]*[.!]*[[:space:]]*$"; [[ $after =~ $re ]] && hit=1
  fi
fi
shopt -u nocasematch
# Russian/Ukrainian duration units, lower case, capitalised and all caps (no case folding for Cyrillic here)
ru_h='часов|часа|час|ч|Часов|Часа|Час|Ч|ЧАСОВ|ЧАСА|ЧАС|годин|години|годину|Годин|Години|Годину|ГОДИН|ГОДИНИ|ГОДИНУ'
ru_m='минуты|минуту|минут|мин|Минуты|Минуту|Минут|Мин|МИНУТЫ|МИНУТУ|МИНУТ|МИН|хвилин|хвилини|хвилину|хв|Хвилин|Хвилини|Хвилину|Хв|ХВИЛИН|ХВИЛИНИ|ХВИЛИНУ|ХВ'
dur_ru="([[:space:],]+(на|НА|На)[[:space:]]+[0-9]{1,6}[[:space:]]*(${ru_h}|${ru_m}))?"
if [ "$hit" = 0 ]; then
  q="$p"
  case "$q" in   # one leading greeting or filler word
    "Привет"[[:space:][:punct:]]*|"привет"[[:space:][:punct:]]*|"Ну "*|"ну "*|"Ну, "*|"ну, "*|"Так "*|"так "*|"Так, "*|\
    "так, "*|"Теперь"[[:space:][:punct:]]*|\
    "теперь"[[:space:][:punct:]]*|"Давай"[[:space:][:punct:]]*|"давай"[[:space:][:punct:]]*|"Пожалуйста"[[:space:][:punct:]]*|\
    "пожалуйста"[[:space:][:punct:]]*|"Слушай"[[:space:][:punct:]]*|"слушай"[[:space:][:punct:]]*|"Окей"[[:space:][:punct:]]*|\
    "окей"[[:space:][:punct:]]*|"Ок "*|"ок "*|"Ок,"*|"ок,"*|"Привіт"[[:space:][:punct:]]*|"привіт"[[:space:][:punct:]]*)
      q="${q#* }"; q="${q#"${q%%[![:space:][:punct:]]*}"}" ;;
  esac
  ph=""
  for x in "включи автопилот" "Включи автопилот" "ВКЛЮЧИ АВТОПИЛОТ" "включай автопилот" "Включай автопилот" \
           "ВКЛЮЧАЙ АВТОПИЛОТ" "запусти автопилот" "Запусти автопилот" "ЗАПУСТИ АВТОПИЛОТ" "запускай автопилот" \
           "Запускай автопилот" "ЗАПУСКАЙ АВТОПИЛОТ" "работай в автопилоте" "Работай в автопилоте" \
           "РАБОТАЙ В АВТОПИЛОТЕ" "используй навык автопилот" "Используй навык автопилот" \
           "ИСПОЛЬЗУЙ НАВЫК АВТОПИЛОТ" "увімкни автопілот" "Увімкни автопілот" "УВІМКНИ АВТОПІЛОТ" \
           "запусти автопілот" "Запусти автопілот" "ЗАПУСТИ АВТОПІЛОТ"; do
    case "$q" in "$x"*) ph="$x"; break ;; esac
  done
  if [ -n "$ph" ]; then
    after="${q:${#ph}}"
    # non-ASCII regex, evaluated with nocasematch OFF (see the header)
    re="^${dur_ru}(${cap_ru})?[[:space:]]*([.!]+([[:space:]]|\$)|\$)"
    [[ $after =~ $re ]] && hit=1
    re="^(${cap_ru})${dur_ru}[[:space:]]*([.!]+([[:space:]]|\$)|\$)"
    [[ $after =~ $re ]] && hit=1
  fi
  # «автопилот на 3 часа» without a verb: only with a duration, the whole sentence
  if [ "$hit" = 0 ]; then
    ph=""
    for x in "автопилот" "Автопилот" "АВТОПИЛОТ" "автопілот" "Автопілот" "АВТОПІЛОТ"; do
      case "$q" in "$x"[[:space:],]*) ph="$x"; break ;; esac
    done
    if [ -n "$ph" ]; then
      after="${q:${#ph}}"
      re="^${dur_ru%\?}(${cap_ru})?[[:space:]]*[.!]*[[:space:]]*\$"   # the duration ends the whole prompt
      [[ $after =~ $re ]] && hit=1
    fi
  fi
fi
[ "$hit" = 1 ] || miss
[ -z "$notstart" ] || miss   # a scheduler fire or a notification is not the user's own start command

# Deadline: only right after the command
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
until=""; n=""; mul=0
# the weekly stop first: read it, and let the deadline parser see what follows it ("until 14% of the limit for 3 hours")
wstop=""; dafter="$after"
shopt -s nocasematch
capok() {   # capok <text after a stop phrase>: 0 when the sentence ends there or after a duration
  local r="$1" re
  shopt -s nocasematch; re="^${dur_en}${send}|^${dur_en}[[:space:]]*[,;:]"; if [[ $r =~ $re ]]; then shopt -u nocasematch; return 0; fi
  shopt -u nocasematch; re="^${dur_ru}[[:space:]]*([.!,;:]|\$)"; [[ $r =~ $re ]]
}
re="^${cap_en}"; if [[ $after =~ $re ]]; then wstop="${BASH_REMATCH[2]}"; dafter="${after:${#BASH_REMATCH[0]}}"; capok "$dafter" || { wstop=""; dafter="$after"; }; shopt -s nocasematch; fi
shopt -u nocasematch
re="^${cap_ru}"; if [ -z "$wstop" ] && [[ $after =~ $re ]]; then wstop="${BASH_REMATCH[2]}"; dafter="${after:${#BASH_REMATCH[0]}}"; capok "$dafter" || { wstop=""; dafter="$after"; }; fi
shopt -s nocasematch
re='^[[:space:],]+(for|fuer)[[:space:]]+(the[[:space:]]+next[[:space:]]+)?([0-9]{1,6})[[:space:]]*(hours|hour|hrs|hr|h|stunden|stunde|minutes|minute|mins|min|minuten)([^[:alnum:]]|$)'
if [[ $dafter =~ $re ]]; then
  n="${BASH_REMATCH[3]}"
  case "${BASH_REMATCH[4]}" in h|hr|hrs|hour|hours|stunde|stunden) mul=3600 ;; *) mul=60 ;; esac
fi
shopt -u nocasematch
if [ -z "$n" ]; then
  re="^[[:space:],]+(на|НА|На)[[:space:]]+([0-9]{1,6})[[:space:]]*(${ru_h}|${ru_m})([[:space:][:punct:]]|\$)"
  if [[ $dafter =~ $re ]]; then
    n="${BASH_REMATCH[2]}"; mul=60; u="${BASH_REMATCH[3]}"
    re="^(${ru_h})\$"; [[ $u =~ $re ]] && mul=3600
  fi
fi
if [ -n "$n" ]; then
  n="${n#"${n%%[!0]*}"}"; n="${n:-0}"
  s=$((n * mul)); [ "$s" -gt 604800 ] && s=604800
  [ "$s" -gt 0 ] || miss   # "for 0 hours" is no request for an (endless) run
  until=$((now + s))
fi

# Weekly stop after a duration ("for 3 hours, until 20% of the limit"; one before it was read above). The start script
# reads it from this record itself, never from the model; the run switches off when the weekly limit reaches it.
if [ -z "$wstop" ]; then
  wa="$after"
  shopt -s nocasematch
  re="^${dur_en}"; [[ $wa =~ $re ]] && wa="${wa:${#BASH_REMATCH[0]}}"
  re="^${cap_en}"; if [[ $wa =~ $re ]]; then wstop="${BASH_REMATCH[2]}"; capok "${wa:${#BASH_REMATCH[0]}}" || wstop=""; shopt -s nocasematch; fi
  shopt -u nocasematch
fi
if [ -z "$wstop" ]; then
  wa="$after"; re="^${dur_ru}"; [[ $wa =~ $re ]] && wa="${wa:${#BASH_REMATCH[0]}}"
  re="^${cap_ru}"; if [[ $wa =~ $re ]]; then wstop="${BASH_REMATCH[2]}"; capok "${wa:${#BASH_REMATCH[0]}}" || wstop=""; fi
fi
wsraw="$wstop"
if [ -n "$wstop" ]; then
  wstop="${wstop#"${wstop%%[!0]*}"}"
  { [ -n "$wstop" ] && [ "$wstop" -ge 1 ] && [ "$wstop" -le 100 ]; } || wstop=""
fi

# Record it (atomically; never through a link)
re='"cwd"[[:space:]]*:[[:space:]]*"([^"]*)"'; cwd=""; [[ $hd =~ $re ]] && cwd="${BASH_REMATCH[1]//\\\\//}"
root="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
# A run is already on in this project (this session's or another's): nothing to start; an argument the off-words
# missed ("/autopilot wrap up") must never come back as "start autopilot" once that run ends.
{ [ -e "$root/.claude/autopilot/on" ] || [ -L "$root/.claude/autopilot/on" ]; } && miss
[ -L "$pd" ] && exit 0
mkdir -p "$pd" 2>/dev/null || exit 0
find "$pd" -maxdepth 1 -type f -mmin +1440 -delete 2>/dev/null   # other sessions' leftovers, a day old
tmp="$pd/.$sid.$$"
rm -f "$tmp" 2>/dev/null
printf 'session=%s\nat=%s\nuntil=%s\nroot=%s\nblocks=0\n' "$sid" "$now" "$until" "$root" > "$tmp" 2>/dev/null || exit 0
mv -f "$tmp" "$pf" 2>/dev/null || { rm -f "$tmp"; exit 0; }
# The weekly stop of this command, in a record of its own that a later prompt ("yes-yes-yes", an answer to a
# question before the start) does not erase; the start script consumes it within 2 hours. A command without one
# drops an older one.
wsf="$pd/$sid.weekstop"
if [ -n "$wstop" ] && [ ! -L "$wsf" ]; then
  printf 'weekstop=%s\nat=%s\n' "$wstop" "$now" > "$tmp" 2>/dev/null && mv -f "$tmp" "$wsf" 2>/dev/null || rm -f "$tmp" 2>/dev/null
else rm -f "$wsf" 2>/dev/null; fi
[ -f "$sd/$sid" ] && [ ! -L "$sd" ] && rm -f "$sd/$sid" 2>/dev/null   # a new start: an earlier stop of this session is used up

msg="[autopilot] The user's own prompt looks like an explicit autopilot command (recognised by the plugin, not by you). If it is one, start autopilot now with the start steps of the autopilot skill. The user decided: a small, finite or already-finished-looking goal is NOT a reason to skip the start; a deadline is an upper bound, not a quota, and the one early exit is Convergence (section 6). Valid reasons not to start are only those the skill names (limits, model, no shell, another live session, foreign state) - or that the prompt was not a request to start autopilot now (it describes a feature or a bug, or quotes the phrase)."
[ -n "$until" ] && msg="$msg Deadline from the command: write until=$until into the flag."
[ -z "$wstop" ] && [ -n "$wsraw" ] && msg="$msg The command named a weekly stop of ${wsraw}%, outside 1-100: it was ignored; tell the user."
[ -n "$wstop" ] && msg="$msg Weekly stop from the command: autopilot switches off when the weekly limit reaches ${wstop}% (the start script reads it from the plugin's record; pass nothing for it)."
sq="'"; sqe="'\\''"; qpf="${pf//$sq/$sqe}"   # single-quoted for the shell command below ('  ->  '\''); variables: bash 3.2 mangles \' in the replacement
msg="$msg If you do not start, tell the user why in one line and record it in the Bash tool: echo declined >> '$qpf' (if you cannot run commands, just say so)."
printf '%s\n' "$msg"
exit 0
