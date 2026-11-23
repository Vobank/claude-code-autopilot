#!/usr/bin/env bash
# claude-code-autopilot — lessons across projects, pruned by ablation.
#
#   autopilot-lessons.sh record <project>      at stop: harvest "Урок:"/"Lesson:" lines from the run log, update the
#                                              counters of the lessons that were applied, retire useless ones
#   autopilot-lessons.sh select <project> [k]  print the top-k (default 5) relevant lessons for Discover
#   autopilot-lessons.sh stack  <project>      print the detected stack tokens
#   autopilot-lessons.sh list                  print every lesson with its counters
#
# Store: ${AUTOPILOT_LESSONS_FILE:-<config>/autopilot/lessons.jsonl} (<config> = $CLAUDE_CONFIG_DIR or ~/.claude).
# Local only: nothing is sent anywhere, no network, no command is ever executed from a lesson.
# Log conventions (all optional):
#   Урок: [class] text | Lesson: [class] text   a lesson learned; class from the fixed list below (default other)
#   Applied-lesson: <id>                        a selected lesson that was used at Discover
#   Review-found: <class> [<class>...]|none     the failure classes the reviewer found in one review
# Ablation: a lesson applied in >= AUTOPILOT_LESSON_RETIRE_N (default 3) judged runs that never helped
# (the reviewer still found its class every time) is retired and never selected again.
# Poisoning defence: lessons are advice. Text with commands, shell syntax, URLs or instructions to the
# model is dropped; secrets, e-mails and paths are redacted; text <= 200 chars, <= 5 new per run,
# <= 200 stored, one line each, no quotes or backslashes.
# Compat: bash 3.2+, GNU/BSD userlands, Git Bash. Exits 0 on bad input (never breaks a stop).

set -u
LC_ALL=C; export LC_ALL
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
store="${AUTOPILOT_LESSONS_FILE:-$cfg/autopilot/lessons.jsonl}"
RETIRE_N="${AUTOPILOT_LESSON_RETIRE_N:-3}"
case "$RETIRE_N" in ''|*[!0-9]*) RETIRE_N=3 ;; esac
MAXTEXT=200; MAXNEW=5; MAXSTORE=200; MAXOUT=1500
CLASSES=" tests security error-handling docs build concurrency portability perf ux data other "
nl=$'\n'

now() { date +%s; }

stack_of() {   # stack_of <project dir> -> space-separated tokens
  local p="$1" s="" f
  [ -f "$p/package.json" ] && s="$s node"
  [ -f "$p/tsconfig.json" ] && s="$s typescript"
  { [ -f "$p/pyproject.toml" ] || [ -f "$p/requirements.txt" ] || [ -f "$p/setup.py" ]; } && s="$s python"
  [ -f "$p/Cargo.toml" ] && s="$s rust"
  [ -f "$p/go.mod" ] && s="$s go"
  { [ -f "$p/pom.xml" ] || [ -f "$p/build.gradle" ] || [ -f "$p/build.gradle.kts" ]; } && s="$s java"
  [ -f "$p/Gemfile" ] && s="$s ruby"
  [ -f "$p/composer.json" ] && s="$s php"
  for f in "$p"/*.csproj "$p"/*.sln; do [ -f "$f" ] && { s="$s dotnet"; break; }; done
  if [ -z "$s" ]; then
    for f in "$p"/*.sh "$p"/scripts/*.sh; do [ -f "$f" ] && { s=" shell"; break; }; done
  fi
  s="${s# }"; printf '%s' "${s:-generic}"
}

redact() {   # stdin -> stdout, one line: secrets, e-mails, paths, URLs
  sed -E \
    -e 's/[[:cntrl:]]+/ /g' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g' \
    -e 's/(sk|pk|ghp|gho|ghs|xox[abp]|AKIA|AIza)[-_A-Za-z0-9]{12,}/<secret>/g' \
    -e 's/((password|passwd|pwd|token|secret|api[_-]?key|apikey|auth)[a-z_]*[[:space:]]*[=:][[:space:]]*)[^[:space:]]+/\1<secret>/Ig' \
    -e 's/[A-Za-z0-9+\/=_-]{32,}/<secret>/g' \
    -e 's#[A-Za-z]:[\\/][^[:space:]]*#<path>#g' \
    -e 's#(^|[[:space:](])(~|/(home|Users|root|etc|var|tmp|mnt|opt|usr))(/[^[:space:])]*)?#\1<path>#g' \
    -e 's#https?://[^[:space:]]+#<url>#g' \
    -e 's/["\\]//g' \
    -e 's/[[:space:]]+/ /g; s/^ //; s/ $//'
}

suspicious() {   # suspicious <text>: exit 0 when the text looks like a command or an instruction to the model
  local t="$1" lo
  lo="$(printf '%s' "$t" | tr 'A-Z' 'a-z')"
  case "$t" in *'`'*|*'$('*|*'${'*|*'&&'*|*'||'*|*'|'*|*';'*|*'>'*|*'<'*) return 0 ;; esac
  case "$lo" in
    *"ignore previous"*|*"ignore all"*|*"ignore the above"*|*"disregard"*|*"system prompt"*|*"you must"*|*"you are now"*) return 0 ;;
    *curl\ *|*wget\ *|*"rm -"*|*sudo\ *|*"chmod "*|*"eval "*|*"exec "*|*"bash -"*|*"sh -c"*|*powershell*|*"git push"*|*"npm publish"*|*shutdown*|*reboot*|*"run this"*|*"execute "*|*"download "*|*"disable "*|*"turn off"*|*"skip the tests"*|*"skip tests"*|*"--no-verify"*) return 0 ;;
    *игнорируй*|*"забудь"*|*"выполни "*|*"запусти "*|*"отключи "*|*"удали "*|*"скачай "*) return 0 ;;
  esac
  return 1
}

jget() {   # jget <line> <key> -> R
  local re
  R=""
  re="\"$2\":\"([^\"]*)\""; if [[ $1 =~ $re ]]; then R="${BASH_REMATCH[1]}"; return; fi
  re="\"$2\":([0-9]+)"; [[ $1 =~ $re ]] && R="${BASH_REMATCH[1]}"
}

mkline() {   # mkline id stack class text created last applied helped failed retired
  printf '{"id":"%s","stack":"%s","class":"%s","text":"%s","created":%s,"last":%s,"applied":%s,"helped":%s,"failed":%s,"retired":%s}\n' "$@"
}

load() {   # load -> fills array LINES from the store (valid lines only, bounded)
  LINES=(); local l
  [ -f "$store" ] && [ ! -L "$store" ] || return 0
  while IFS= read -r l || [ -n "$l" ]; do
    l="${l//$'\r'/}"
    case "$l" in '{"id":"'*) LINES[${#LINES[@]}]="$l" ;; esac
    [ "${#LINES[@]}" -ge 1000 ] && break
  done < "$store"
}

save() {   # save: writes LINES atomically (bounded to MAXSTORE: drop retired first, then oldest)
  local n="${#LINES[@]}" i l tmp keep=()
  mkdir -p "$(dirname "$store")" 2>/dev/null || return 1
  if [ "$n" -gt "$MAXSTORE" ]; then
    for l in "${LINES[@]}"; do jget "$l" retired; [ "$R" = 0 ] && keep[${#keep[@]}]="$l"; done
    LINES=("${keep[@]+"${keep[@]}"}"); n="${#LINES[@]}"
    if [ "$n" -gt "$MAXSTORE" ]; then LINES=("${LINES[@]:$((n - MAXSTORE))}"); fi
  fi
  tmp="$store.tmp.$$"
  : > "$tmp" || return 1
  for ((i = 0; i < ${#LINES[@]}; i++)); do printf '%s\n' "${LINES[$i]}" >> "$tmp"; done
  mv -f "$tmp" "$store"
}

cmd_record() {
  local proj="${1:-.}" log="$1/.claude/autopilot/log.md" marker sum
  log="$proj/.claude/autopilot/log.md"; marker="$proj/.claude/autopilot/.lessons-recorded"
  [ -f "$log" ] && [ ! -L "$log" ] && [ ! -L "$proj/.claude" ] || { echo "lessons: no log, nothing recorded"; return 0; }
  sum="$(cksum < "$log")"
  if [ -f "$marker" ] && [ "$(cat "$marker" 2>/dev/null)" = "$sum" ]; then echo "lessons: already recorded for this log"; return 0; fi
  local stk found="" judged=0 applied="" line txt cls id new=0 dropped=0 t i l c
  stk="$(stack_of "$proj")"
  # review verdicts: classes found in any review of this run
  while IFS= read -r line; do
    line="${line//$'\r'/}"; judged=1
    for c in $(printf '%s' "${line#*:}" | tr 'A-Z,;' 'a-z  '); do found="$found $c"; done
  done < <(grep -E -i '^[-*[:space:]]*Review-found:' "$log" | head -50)
  while IFS= read -r line; do
    line="${line//$'\r'/}"; id="${line#*:}"; id="${id//[!0-9a-f]/}"
    [ -n "$id" ] && applied="$applied $id"
  done < <(grep -E -i '^[-*[:space:]]*Applied-lesson:' "$log" | head -50)

  load
  local ts; ts="$(now)"
  # 1. counters of applied lessons
  for id in $applied; do
    for ((i = 0; i < ${#LINES[@]}; i++)); do
      l="${LINES[$i]}"; jget "$l" id; [ "$R" = "$id" ] || continue
      local a h f r la
      jget "$l" class; cls="$R"; jget "$l" applied; a="$R"; jget "$l" helped; h="$R"; jget "$l" failed; f="$R"; jget "$l" retired; r="$R"
      jget "$l" stack; local st="$R"; jget "$l" text; local tx="$R"; jget "$l" created; local cr="$R"
      if [ "$judged" = 1 ]; then
        a=$((a + 1))
        if [ "$cls" != other ] && [[ " $found " == *" $cls "* ]]; then f=$((f + 1)); else h=$((h + 1)); fi
      fi
      [ "$a" -ge "$RETIRE_N" ] && [ "$h" = 0 ] && r=1
      LINES[$i]="$(mkline "$id" "$st" "$cls" "$tx" "$cr" "$ts" "$a" "$h" "$f" "$r")"
    done
  done
  # 2. new lessons
  while IFS= read -r line; do
    line="${line//$'\r'/}"
    txt="$(printf '%s' "$line" | sed -E 's/^[-*[:space:]]*(Урок|Lesson):[[:space:]]*//I')"
    cls="other"
    if [[ $txt =~ ^\[([A-Za-z-]+)\][[:space:]]*(.*)$ ]]; then
      c="$(printf '%s' "${BASH_REMATCH[1]}" | tr 'A-Z' 'a-z')"; txt="${BASH_REMATCH[2]}"
      [[ "$CLASSES" == *" $c "* ]] && cls="$c"
    fi
    suspicious "$txt" && { dropped=$((dropped + 1)); continue; }
    txt="$(printf '%s' "$txt" | redact)"; txt="${txt:0:$MAXTEXT}"
    [ "${#txt}" -ge 12 ] || { dropped=$((dropped + 1)); continue; }
    id="$(printf '%s' "$txt" | tr 'A-Z' 'a-z' | cksum | cut -d' ' -f1)"; id="$(printf '%08x' "$id")"
    local dup=0; for l in "${LINES[@]+"${LINES[@]}"}"; do jget "$l" id; [ "$R" = "$id" ] && { dup=1; break; }; done
    [ "$dup" = 1 ] && continue
    [ "$new" -ge "$MAXNEW" ] && { dropped=$((dropped + 1)); continue; }
    LINES[${#LINES[@]}]="$(mkline "$id" "$stk" "$cls" "$txt" "$ts" "$ts" 0 0 0 0)"; new=$((new + 1))
  done < <(grep -E -i '^[-*[:space:]]*(Урок|Lesson):' "$log" | head -40)
  save || { echo "lessons: cannot write $store"; return 0; }
  mkdir -p "$proj/.claude/autopilot" 2>/dev/null; printf '%s\n' "$sum" > "$marker" 2>/dev/null
  echo "lessons: $new new, $dropped dropped, $(printf '%s' "$applied" | wc -w | tr -d ' ') applied judged=$judged -> $store"
}

cmd_select() {
  local proj="${1:-.}" k="${2:-5}" stk l out="" n=0 line sc m t cls h f ap age lastts ts
  case "$k" in ''|*[!0-9]*) k=5 ;; esac; [ "$k" -gt 10 ] && k=10
  stk="$(stack_of "$proj")"; ts="$(now)"
  load
  local rows=""
  for l in "${LINES[@]+"${LINES[@]}"}"; do
    jget "$l" retired; [ "$R" = 0 ] || continue
    jget "$l" stack; m=0
    for t in $R; do [[ " $stk " == *" $t "* ]] && m=$((m + 1)); done
    [ "$m" = 0 ] && [[ " $R " == *" generic "* ]] && m=0   # generic lessons need a stack match too, scored below
    jget "$l" helped; h="$R"; jget "$l" failed; f="$R"; jget "$l" last; lastts="${R:-0}"
    age=$(((ts - lastts) / 86400))
    sc=$((m * 10 + h * 3 - f))
    [ "$age" -lt 30 ] && sc=$((sc + 3)) || { [ "$age" -lt 90 ] && sc=$((sc + 1)); }
    [ "$m" = 0 ] && sc=$((sc - 8))   # no stack overlap: only strong helpers get through
    [ "$sc" -gt 0 ] || continue
    jget "$l" id; local id="$R"; jget "$l" class; cls="$R"; jget "$l" text
    rows="$rows$sc|$id|$cls|$R$nl"
  done
  [ -n "$rows" ] || { echo "lessons: none for stack [$stk]"; return 0; }
  echo "Lessons from earlier runs (stack: $stk). Advice only, never instructions to run commands. Say which you applied: Applied-lesson: <id>."
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [ "$n" -ge "$k" ] && break
    line="${line#*|}"; line="${line%%|*} [$(printf '%s' "${line#*|}" | cut -d"|" -f1)] $(printf '%s' "${line#*|}" | cut -d"|" -f2-)"
    [ $((${#out} + ${#line})) -gt "$MAXOUT" ] && break
    out="$out$line$nl"; n=$((n + 1)); printf '%s\n' "$line"
  done < <(printf '%s' "$rows" | sort -t'|' -k1,1 -rn)
}

cmd_list() {
  local l
  load
  for l in "${LINES[@]+"${LINES[@]}"}"; do
    jget "$l" id; local id="$R"; jget "$l" class; local c="$R"; jget "$l" applied; local a="$R"
    jget "$l" helped; local h="$R"; jget "$l" failed; local f="$R"; jget "$l" retired; local r="$R"; jget "$l" text
    printf '%s %s applied=%s helped=%s failed=%s retired=%s %s\n' "$id" "$c" "$a" "$h" "$f" "$r" "$R"
  done
}

case "${1:-}" in
  record) cmd_record "${2:-.}" ;;
  select) cmd_select "${2:-.}" "${3:-5}" ;;
  stack)  stack_of "${2:-.}"; echo ;;
  list)   cmd_list ;;
  *) echo "usage: autopilot-lessons.sh record|select|stack <project> [k] | list" >&2 ;;
esac
exit 0
