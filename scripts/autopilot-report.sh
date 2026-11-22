#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — review packet: writes <project>/.claude/autopilot/report.md from the log and git and
# prints its path.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-report.sh [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
# Reads:  .claude/autopilot/{log.md,archive.md}; <config>/autopilot-usage and <config>/autopilot.conf (lang=);
#         git: the newest autopilot-start-* tag on HEAD, the commits since it, diff totals, uncommitted tracked changes.
# Writes: only .claude/autopilot/report.md (a fresh temporary file renamed into place: never through a link).
# Safety: never pushes, commits, tags, checks out or resets. Git is only read (--no-optional-locks, core.fsmonitor
#         off, no external diff or textconv) and never over a home-directory or filesystem-root repository. The log's
#         text is copied, never executed. <config> = $CLAUDE_CONFIG_DIR or ~/.claude.
# Exit:   0 and the report's path on stdout; 1 with the reason on stderr when there is no log or the state folder is
#         foreign (a link, or tracked by git: it came with the repository).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

nl=$'\n'; tab=$'\t'; cr=$'\r'; bom=$'\xef\xbb\xbf'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
root="${1:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
d="$root/.claude/autopilot"; log="$d/log.md"; arch="$d/archive.md"; out="$d/report.md"
die() { printf 'autopilot-report: %s\n' "$1" >&2; exit 1; }

{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state, not reported"
[ -L "$log" ] && die "$log is a symbolic link: foreign state, not reported"
[ -f "$log" ] || die "no autopilot log at $log: nothing to report"
[ -d "$out" ] && die "$out is a directory"

git_() { git -c core.fsmonitor=false --no-optional-locks -C "$root" "$@"; }
top=""
if git --version >/dev/null 2>&1 && top="$(git_ rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ]; then
  case "$top" in /|/[A-Za-z]|/[A-Za-z]/|[A-Za-z]:|[A-Za-z]:/) top="" ;; esac   # a filesystem or drive root
  if [ -n "$top" ] && [ -n "${HOME:-}" ] && [ "$top" -ef "$HOME" ]; then top=""; fi   # a dotfiles repository
fi
if [ -n "$top" ] && [ -n "$(git_ ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ]; then
  die "git tracks files in $d: they came with the repository, not reported"
fi
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"

# --- the log: "<section><TAB><line>" for the template's sections (headings in English or Russian) ---------------------
parsed="$(head -c 1048576 "$log" | LC_ALL=C awk '
  function w(t, s,   L, c) { L = length(s); c = substr(t, L + 1, 1); return substr(t, 1, L) == s && (c == "" || index(" \t:(,.;-", c) > 0) }
  function any(t, list,   n, a, i) { n = split(list, a, "|"); for (i = 1; i <= n; i++) if (w(t, a[i])) return 1; return 0 }
  NR == 1 && substr($0, 1, 3) == "\357\273\277" { $0 = substr($0, 4) }
  { sub(/\r$/, "") }
  !rd && match($0, /^[ \t]*([Rr]eadiness|Готовность|готовность)[ \t]*:[ \t]*/) { rd = 1; print "ready\t" substr($0, RSTART + RLENGTH) }
  /^##?[ \t]/ {
    t = $0; sub(/^##?[ \t]+/, "", t); lt = tolower(t); sec = "other"
    if      (any(lt, "goal"))                                  sec = "goal"
    else if (any(lt, "bar"))                                   sec = "bar"
    else if (any(lt, "quality gates|quality|gates|checks"))    sec = "gates"
    else if (any(lt, "estimate|estimates"))                    sec = "estimate"
    else if (any(lt, "plan"))                                  sec = "plan"
    else if (any(lt, "done"))                                  sec = "done"
    else if (any(lt, "decisions"))                             sec = "decisions"
    else if (any(lt, "waiting"))                               sec = "waiting"
    else if (any(lt, "stuck"))                                 sec = "stuck"
    else {
      if      (any(t, "Цель|цель"))                                          sec = "goal"
      else if (any(t, "Планка|планка|Критерии|критерии"))                     sec = "bar"
      else if (any(t, "Проверки|проверки|Гейты|гейты|Качество|качество"))     sec = "gates"
      else if (any(t, "Оценка|оценка|Прогноз|прогноз"))                       sec = "estimate"
      else if (any(t, "План|план"))                                          sec = "plan"
      else if (any(t, "Сделано|сделано|Выполнено|выполнено|Готово|готово"))   sec = "done"
      else if (any(t, "Решения|решения"))                                    sec = "decisions"
      else if (any(t, "Ждёт|ждёт|Ждет|ждет|Ожидает|ожидает"))                 sec = "waiting"
      else if (any(t, "Застряло|застряло|Тупик|тупик"))                       sec = "stuck"
      if (sec != "other") ru = 1
    }
    next
  }
  sec != "" && sec != "other" { print sec "\t" $0 }
  END { if (ru) print "lang\tru" }
')"

# sect <name> [max] -> R: the section's meaningful lines (no blanks, no template hints in parentheses), at most max
sect() {
  R=""; local s l t c=0 max="${2:-40}"
  while IFS="$tab" read -r s l; do
    [ "$s" = "$1" ] || continue
    t="${l//[[:space:]]/}"; [ -z "$t" ] && continue
    case "$t" in \(*\)) continue ;; esac
    c=$((c + 1)); [ "$c" -le "$max" ] && R="$R$l$nl"
  done <<< "$parsed"
  [ "$c" -gt "$max" ] && R="$R$(printf "$T_more" $((c - max)))$nl"
}
item() {   # item <list line> -> R: the text without the list marker and checkbox
  R="${1#"${1%%[![:space:]]*}"}"; R="${R#[-*+] }"; R="${R#\[[xX ]\] }"; R="${R#\[[xX ]\]}"
}
getval() { R=""; local s l; while IFS="$tab" read -r s l; do [ "$s" = "$1" ] && { R="$l"; return 0; }; done <<< "$parsed"; return 1; }

# Labels: Russian when the conf says lang=ru or the log's headings are Russian, English otherwise.
lang=""
if [ -f "$cfgdir/autopilot.conf" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln//[[:space:]]/}"; case "$ln" in lang=*) lang="${ln#lang=}"; break ;; esac
  done < "$cfgdir/autopilot.conf"
fi
case "$lang" in [Rr][Uu]) lang=ru ;; *) getval lang && lang=ru || lang=en ;; esac
if [ "$lang" = ru ]; then
  T_title="Отчёт автопилота для проверки"; T_project="Проект"; T_branch="Ветка"; T_generated="Создан"
  H_goal="Цель"; H_ready="Готовность и планка"; H_done="Что сделано (сначала новое)"; H_commits="Коммиты с"
  H_tests="Тесты и проверки качества"; H_dec="Решения на проверку"; H_wait="Ждёт вас"; H_stuck="Не получилось"
  H_limits="Лимиты (на момент отчёта)"; H_time="Время работы"; H_rollback="Откат"; H_pr="Описание для PR"
  T_readylog="Готовность (по логу)"; T_bar="Планка: выполнено %s из %s критериев."; T_open="Ещё открыто:"; T_nobar="В логе нет критериев планки."
  T_none="В логе ничего не записано."; T_older="Ещё %s старых пунктов в archive.md."; T_more="… и ещё %s строк в логе"
  T_nogit="Нет git-репозитория: коммитов нет."; T_notag="На этой ветке нет тега autopilot-start-*: коммиты с начала прогона неизвестны."
  T_ncommits="Коммитов: %s"; T_dirty="Незакоммиченные изменения в %s отслеживаемых файлах: закоммитьте или откатите их перед слиянием."
  T_nolimits="Неизвестны (нет данных о лимитах)."; T_five="5 часов"; T_week="неделя"; T_resets="сброс"; T_asof="данные от"; T_stale="могли устареть"
  T_started="Начало"; T_now="сейчас"; T_total="итого"; T_notime="Неизвестно (нет тега autopilot-start-*)."
  T_reset="Откатить весь прогон: \`git reset --hard %s\` — только после проверки."; T_added="Файлы, добавленные после тега (сброс удалит их с диска):"
  T_paste="Готово к вставке:"; P_sum="## Кратко"; P_chg="## Изменения"; P_test="## Проверка"; P_notes="## На что посмотреть"
  P_nogates="Команды проверок — в разделе «Проверки качества» лога."; T_readiness="Готовность"
  U_d="д"; U_h="ч"; U_min="мин"
else
  T_title="Autopilot review packet"; T_project="Project"; T_branch="Branch"; T_generated="Generated"
  H_goal="Goal"; H_ready="Readiness and bar"; H_done="What was done (newest first)"; H_commits="Commits since"
  H_tests="Tests and quality gates"; H_dec="Decisions to review"; H_wait="Waiting for you"; H_stuck="Stuck"
  H_limits="Limits (at report time)"; H_time="Wall time"; H_rollback="Rollback"; H_pr="PR description"
  T_readylog="Readiness (from the log)"; T_bar="Bar: %s of %s criteria met."; T_open="Still open:"; T_nobar="No bar criteria in the log."
  T_none="Nothing recorded in the log."; T_older="%s older item(s) in archive.md."; T_more="… and %s more line(s) in the log"
  T_nogit="No git repository: no commits to show."; T_notag="No autopilot-start-* tag on this branch: the commits since the run started are unknown."
  T_ncommits="%s commit(s)"; T_dirty="Uncommitted changes to %s tracked file(s): commit or revert them before merging."
  T_nolimits="Not known (no limit data)."; T_five="5-hour"; T_week="weekly"; T_resets="resets"; T_asof="as of"; T_stale="may be out of date"
  T_started="Started"; T_now="now"; T_total="total"; T_notime="Unknown (no autopilot-start-* tag)."
  T_reset="To undo the whole run: \`git reset --hard %s\` — only after review."; T_added="Files added since the tag (a reset deletes them from disk):"
  T_paste="Ready to paste:"; P_sum="## Summary"; P_chg="## Changes"; P_test="## Testing"; P_notes="## Notes for reviewers"
  P_nogates="The gate commands are in the log's Quality gates section."; T_readiness="Readiness"
  U_d="d"; U_h="h"; U_min="min"
fi
fmt() { date -d "@$1" "+$2" 2>/dev/null || date -r "$1" "+$2" 2>/dev/null; }
dur() {   # dur <seconds> -> R: "2 h 05 min" / "1 d 3 h" / "7 min"
  local m=$(($1 / 60)) h; h=$((m / 60)); m=$((m % 60))
  if [ "$h" -ge 24 ]; then R="$((h / 24)) $U_d $((h % 24)) $U_h"
  elif [ "$h" -gt 0 ]; then R="$h $U_h $(printf '%02d' "$m") $U_min"
  else R="$m $U_min"; fi
}
digits() { R="${1%%[.,]*}"; R="${R//[!0-9]/}"; R="${R:0:12}"; [ -n "$R" ] && R=$((10#$R)); }

# --- log sections -------------------------------------------------------------------------------------------------------
sect goal 8; goal="$R"
getval ready; ready="$R"
met=0; total=0; openl=""
while IFS="$tab" read -r s l; do
  [ "$s" = bar ] || continue
  case "$l" in
    *[-*+]\ \[[xX]\]*) met=$((met + 1)); total=$((total + 1)) ;;
    *[-*+]\ \[\ \]*)   total=$((total + 1)); openl="$openl$l$nl" ;;
  esac
done <<< "$parsed"
done_items=""; ndone=0
while IFS="$tab" read -r s l; do
  [ "$s" = done ] || continue
  case "$l" in [-*+]\ *) ndone=$((ndone + 1)); [ "$ndone" -le 15 ] && done_items="$done_items$l$nl" ;; esac
done <<< "$parsed"
older=0
if [ -f "$arch" ] && [ ! -L "$arch" ]; then
  older="$(grep -c '^[-*+] \[[xX]\]' "$arch" 2>/dev/null)"; older="${older:-0}"
fi
older=$((older + (ndone > 15 ? ndone - 15 : 0)))
sect gates 15; gates="$R"
sect decisions 20; decisions="$R"
sect waiting 20; waiting="$R"
sect stuck 10; stuck="$R"

# --- git ------------------------------------------------------------------------------------------------------------------
tag=""; br=""; ncommits=0; commits=""; short=""; added=""; dirty=0
if [ -n "$top" ]; then
  br="$(git_ symbolic-ref --short -q HEAD 2>/dev/null)"
  [ -n "$br" ] || br="$(git_ rev-parse --short HEAD 2>/dev/null) (detached)"
  tag="$(git_ tag -l 'autopilot-start-*' --merged HEAD 2>/dev/null | sort | tail -n 1)"
  if [ -n "$tag" ]; then
    ncommits="$(git_ rev-list --count "$tag..HEAD" 2>/dev/null)"; ncommits="${ncommits:-0}"
    commits="$(git_ log --oneline --no-decorate --no-color -n 60 "$tag..HEAD" 2>/dev/null)"
    short="$(git_ diff --no-ext-diff --no-textconv --shortstat "$tag" HEAD 2>/dev/null)"; short="${short# }"
    added="$(git_ diff --no-ext-diff --no-textconv --name-only --diff-filter=A "$tag" HEAD 2>/dev/null | head -n 21)"
  fi
  dirty="$(git_ status --porcelain --untracked-files=no -- . ':(exclude).claude/autopilot' 2>/dev/null | wc -l | tr -d ' ')"
fi

# --- wall time: from the tag's name (the local time the run started), else the tag's date ---------------------------------
start=""
re='^autopilot-start-([0-9]{4})([0-9]{2})([0-9]{2})-([0-9]{2})([0-9]{2})'
if [[ $tag =~ $re ]]; then
  b=("${BASH_REMATCH[@]}")
  start="$(date -d "${b[1]}-${b[2]}-${b[3]} ${b[4]}:${b[5]}" +%s 2>/dev/null || date -j -f '%Y%m%d%H%M%S' "${b[1]}${b[2]}${b[3]}${b[4]}${b[5]}00" +%s 2>/dev/null)"
fi
if [ -z "$start" ] && [ -n "$tag" ]; then
  start="$(git_ for-each-ref --format='%(creatordate:raw)' "refs/tags/$tag" 2>/dev/null)"; start="${start%% *}"
fi
digits "$start"; start="$R"

# --- limits ---------------------------------------------------------------------------------------------------------------
limits=""; u="$cfgdir/autopilot-usage"
if [ -f "$u" ]; then
  fp=""; fr=""; wp=""; wr=""; upd=""
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in five_pct=*) fp="${ln#*=}" ;; five_reset=*) fr="${ln#*=}" ;; week_pct=*) wp="${ln#*=}" ;; week_reset=*) wr="${ln#*=}" ;; updated=*) upd="${ln#*=}" ;; esac
  done < "$u"
  digits "$fp"; fp="$R"; digits "$fr"; fr="${R:-0}"; digits "$wp"; wp="$R"; digits "$wr"; wr="${R:-0}"; digits "$upd"; upd="$R"
  [ -n "$fp" ] && [ "$now" -lt "$fr" ] && limits="$T_five: $fp% ($T_resets $(fmt "$fr" '%H:%M'))"
  [ -n "$wp" ] && [ "$now" -lt "$wr" ] && limits="${limits:+$limits · }$T_week: $wp% ($T_resets $(fmt "$wr" '%d.%m %H:%M'))"
  if [ -n "$limits" ] && [ -n "$upd" ]; then
    limits="$limits · $T_asof $(fmt "$upd" '%d.%m %H:%M')"
    [ $((now - upd)) -gt 900 ] && limits="$limits ($T_stale)"
  fi
fi

# --- write ----------------------------------------------------------------------------------------------------------------
bullets() {   # bullets <lines> -> the lines as a Markdown list (list lines kept as they are)
  local l
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    case "$l" in [-*+]\ *|' '*[-*+]\ *|[0-9]*.\ *) printf '%s\n' "$l" ;; *) printf -- '- %s\n' "$l" ;; esac
  done <<< "$1"
}
section() { printf '\n## %s\n\n' "$1"; if [ -n "$2" ]; then bullets "$2"; else printf '%s\n' "$T_none"; fi; }

tmp="$(mktemp "$d/.report.XXXXXX" 2>/dev/null)" || die "cannot create a file in $d"
{
  printf '# %s\n\n' "$T_title"
  printf '%s: `%s`' "$T_project" "$root"
  [ -n "$br" ] && printf ' · %s: `%s`' "$T_branch" "$br"
  printf ' · %s: %s\n' "$T_generated" "$(fmt "$now" '%Y-%m-%d %H:%M')"

  printf '\n## %s\n\n' "$H_goal"
  if [ -n "$goal" ]; then printf '%s' "$goal"; else printf '%s\n' "$T_none"; fi

  printf '\n## %s\n\n' "$H_ready"
  [ -n "$ready" ] && printf '%s: %s\n\n' "$T_readylog" "$ready"
  if [ "$total" -gt 0 ]; then
    # shellcheck disable=SC2059  # the format is one of the label strings above
    printf "$T_bar\n" "$met" "$total"
    [ -n "$openl" ] && { printf '\n%s\n\n' "$T_open"; printf '%s' "$openl"; }
  else printf '%s\n' "$T_nobar"; fi

  printf '\n## %s\n\n' "$H_done"
  if [ -n "$done_items" ]; then printf '%s' "$done_items"; else printf '%s\n' "$T_none"; fi
  # shellcheck disable=SC2059
  [ "$older" -gt 0 ] && printf "\n$T_older\n" "$older"

  if [ -z "$top" ]; then printf '\n## %s\n\n%s\n' "${H_commits% *}" "$T_nogit"
  elif [ -z "$tag" ]; then printf '\n## %s\n\n%s\n' "${H_commits% *}" "$T_notag"
  else
    printf '\n## %s `%s`\n\n' "$H_commits" "$tag"
    # shellcheck disable=SC2059
    printf "$T_ncommits" "$ncommits"; [ -n "$short" ] && printf ' · %s' "$short"; printf '\n'
    if [ -n "$commits" ]; then
      printf '\n```text\n%s\n' "$commits"
      [ "$ncommits" -gt 60 ] && printf '… (+%s)\n' $((ncommits - 60))
      printf '```\n'
    fi
  fi
  # shellcheck disable=SC2059
  [ "${dirty:-0}" -gt 0 ] && printf "\n$T_dirty\n" "$dirty"

  section "$H_tests" "$gates"
  section "$H_dec" "$decisions"
  section "$H_wait" "$waiting"
  [ -n "$stuck" ] && section "$H_stuck" "$stuck"

  printf '\n## %s\n\n%s\n' "$H_limits" "${limits:-$T_nolimits}"

  printf '\n## %s\n\n' "$H_time"
  if [ -n "$start" ] && [ "$start" -le "$now" ]; then
    dur $((now - start)); printf '%s %s · %s %s · %s: %s\n' "$T_started" "$(fmt "$start" '%Y-%m-%d %H:%M')" "$T_now" "$(fmt "$now" '%Y-%m-%d %H:%M')" "$T_total" "$R"
  else printf '%s\n' "$T_notime"; fi

  if [ -n "$tag" ]; then
    printf '\n## %s\n\n' "$H_rollback"
    # shellcheck disable=SC2059
    printf "$T_reset\n" "$tag"
    if [ -n "$added" ]; then
      printf '\n%s\n\n' "$T_added"
      i=0; while IFS= read -r f; do i=$((i + 1)); [ "$i" -le 20 ] && printf -- '- `%s`\n' "$f"; done <<< "$added"
      [ "$i" -gt 20 ] && printf -- '- …\n'
    fi
  fi

  printf '\n## %s\n\n%s\n\n~~~markdown\n' "$H_pr" "$T_paste"
  printf '%s\n\n' "$P_sum"
  if [ -n "$goal" ]; then
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 3 ] && { item "$l"; printf '%s\n' "$R"; }; done <<< "$goal"
  else printf '%s\n' "$T_none"; fi
  printf '\n%s\n\n' "$P_chg"
  if [ -n "$done_items" ]; then
    # The log's time bookkeeping ("— estimate 1 h, took 2 h") is not for reviewers.
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 10 ] && { item "$l"; R="${R%% — estimate *}"; R="${R%% — оценка *}"; printf -- '- %s\n' "$R"; }; done <<< "$done_items"
  else printf '%s\n' "$T_none"; fi
  printf '\n%s\n\n' "$P_test"
  if [ -n "$gates" ]; then
    i=0; while IFS= read -r l; do [ -n "$l" ] || continue; i=$((i + 1)); [ "$i" -le 8 ] && { item "$l"; printf -- '- %s\n' "$R"; }; done <<< "$gates"
  else printf -- '- %s\n' "$P_nogates"; fi
  printf '\n%s\n\n' "$P_notes"
  if [ -n "$decisions" ]; then
    while IFS= read -r l; do [ -n "$l" ] || continue; item "$l"; printf -- '- %s\n' "$R"; done <<< "$decisions"
  fi
  if [ -n "$ready" ]; then printf -- '- %s: %s\n' "$T_readiness" "$ready"
  elif [ "$total" -gt 0 ]; then printf -- '- %s: %s/%s\n' "$T_readiness" "$met" "$total"; fi
  if [ -n "$tag" ]; then
    # shellcheck disable=SC2059
    printf -- "- $T_ncommits" "$ncommits"; [ -n "$short" ] && printf ' · %s' "$short"; printf '\n'
  fi
  printf '~~~\n'
} > "$tmp" || { rm -f "$tmp"; die "cannot write $tmp"; }
[ -L "$out" ] && rm -f "$out"   # a planted link goes away (rename replaces it too, but not Cygwin-style links)
mv -f "$tmp" "$out" || { rm -f "$tmp"; die "cannot write $out"; }
printf '%s\n' "$out"
