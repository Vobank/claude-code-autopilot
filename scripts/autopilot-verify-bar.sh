#!/usr/bin/env bash
# claude-code-autopilot v2.4.0 — verified vs claimed readiness: runs the bar's `check:` commands from the log and
# records pass/fail, so readiness rests on proof, not on ticked boxes.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-verify-bar.sh [options] [project dir]   (default: $CLAUDE_PROJECT_DIR, else the current directory)
#   --in DIR      run the checks in DIR (under isolation=worktree: the run's worktree); default: the project dir
#   --timeout N   seconds per check (default 300, or $AUTOPILOT_CHECK_TIMEOUT); a check still running then is killed
#   --list        print each check and whether it would run or be refused, with a warning header and an origin hint
#                 (the criterion number, the log's modification time); runs nothing, writes nothing
#   --status      print "verified X/Y · claimed Z/Y" and the gap from the recorded results; runs nothing, writes nothing
#   --changes     print what changed in the bar since the run's ledger first saw it (criteria removed, reworded or with a
#                 changed check); nothing when nothing did; runs nothing, writes nothing
#   --base REF    the commit a differential: line compares against (default: the run's start tag, from the run file)
#   --lang en|ru  labels (default: Russian when the log's bar heading is Russian or autopilot.conf says lang=ru)
# Log:    the Bar section of .claude/autopilot/log.md (heading "Bar…", "Планка…" or "Критерии…"). Each checkbox line is
#         a criterion; the lines under it may say how it is proven:
#           - [x] <criterion>
#             check: <command>          runnable proof, exit 0 = met (several check: lines: all must pass)
#           - [x] <criterion>
#             differential: <command>   a refactor or migration keeps behaviour (#60): the command runs on the code at
#                                       the run's start (a `git archive` of the start tag, or --base, in a temporary
#                                       folder) and on the current code; met when both exit with the same code and
#                                       print the same output (each side's own folder path is replaced by <dir>).
#                                       A state fingerprint is a differential whose command prints the state
#                                       (a dump, a sorted listing, a hash). The base side has only committed files:
#                                       no installed dependencies, no build output, unless the command makes them.
#                                       AUTOPILOT_DIFF_SIDE=base|new tells the command which side it runs on.
#           - [x] <criterion>
#             judged by: review #N      not runnable: judged by a strict review
#           - [ ] <criterion> [parked: D-n]
#                                       parked by decision D-n (the criterion or its test looks wrong): counted as parked,
#                                       shown on its own, not met and not failing; its check: lines are not run
#         or inline, on the criterion line: `- [x] <criterion> — check: `<command>``.
# Writes: .claude/autopilot/bar-status (one header with the counts, then one line per check: result, time, duration,
#         exit code, command, criterion; the header also counts removed=, changed= and reworded= against the ledger) and
#         .claude/autopilot/bar-status.out (the output tail of each check that did not pass), and the ledger
#         .claude/autopilot/bar-ledger (each criterion's normalized text and check commands as first seen in this run,
#         at most 200 criteria; reset when the run's start tag, from the run file, differs from the one it records;
#         criteria gone, reworded or with other checks are reported, never blocked: raising the bar is fine),
#         each through a fresh temporary file renamed into place: never through a link. Nothing else.
# Safety: a check runs only when you run this script (never from the Stop hook or the status line), in the project dir
#         (or --in), with stdin from /dev/null and a timeout. A command that looks destructive or irreversible is
#         refused, not run: rm/rmdir/shred/dd/mkfs, mv/tee/chmod/chown, output redirection to a file (> other than
#         /dev/null), sed -i / perl -i, find -delete, kill/shutdown/sudo, push/publish/deploy/upload, and git commands
#         that change or send anything (reset, clean, checkout, switch, restore, stash, commit, merge, rebase, push,
#         pull, fetch, rm, mv, worktree, gc, …; branch/tag with -d/-D/-m/-f). The denylist catches accidents; it is
#         not a sandbox and is easily bypassed (python -c, curl | sh, ${r}m, git -c alias.x='!...'): a check: line is
#         arbitrary code that runs when this script runs; run only checks you wrote yourself. Output is bounded: each
#         check's output is cut at 1 MB (head -c), bar-status.out keeps the last 8 KB. Linked or git-tracked state (it came with the repository) is refused: its commands are not
#         this user's.
# Exit:   0 — every check passed (or --list / --status); 1 — a check failed, timed out or was refused;
#         2 — usage error, no log, or foreign state.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

nl=$'\n'; tab=$'\t'; cr=$'\r'; bom=$'\xef\xbb\xbf'
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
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
die() { printf 'autopilot-verify-bar: %s\n' "$1" >&2; exit 2; }

mode=run; wd=""; base=""; to="${AUTOPILOT_CHECK_TIMEOUT:-300}"; lang=""; root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --in) [ $# -ge 2 ] || die "--in needs a directory"; wd="$2"; shift 2 ;;
    --in=*) wd="${1#--in=}"; shift ;;
    --timeout) [ $# -ge 2 ] || die "--timeout needs seconds"; to="$2"; shift 2 ;;
    --timeout=*) to="${1#--timeout=}"; shift ;;
    --list) mode=list; shift ;;
    --status) mode=status; shift ;;
    --changes) mode=changes; shift ;;
    --base) [ $# -ge 2 ] || die "--base needs a commit"; base="$2"; shift 2 ;;
    --base=*) base="${1#--base=}"; shift ;;
    --lang) [ $# -ge 2 ] || die "--lang needs en or ru"; lang="$2"; shift 2 ;;
    --lang=*) lang="${1#--lang=}"; shift ;;
    -h|--help) sed -n '2,50p' "$0"; exit 0 ;;
    --) shift; [ $# -gt 0 ] && { root="$1"; shift; } ;;
    -*) die "unknown option $1" ;;
    *) [ -z "$root" ] || die "one project dir only"; root="$1"; shift ;;
  esac
done
case "$to" in ''|*[!0-9]*) die "--timeout takes whole seconds" ;; esac
to=$((10#$to)); [ "$to" -ge 1 ] || to=1
root="${root:-${CLAUDE_PROJECT_DIR:-$PWD}}"; root="${root%/}"; [ -n "$root" ] || root="/"
# --- begin logpath (identical in the scripts that read the run's log; tests/run.sh compares them) ---
# logpath <project root> -> R: the run's log (#93). <root>/.autopilot/log.md when it exists (Claude Code protects
# .claude/, so the model writes its log there); else a run's older <root>/.claude/autopilot/log.md when that exists;
# else <root>/.autopilot/log.md (not there yet). A linked .autopilot is never used. Builtins only.
logpath() {
  local a="$1/.autopilot" o="$1/.claude/autopilot/log.md"
  R="$o"
  if [ ! -L "$a" ] && [ -f "$a/log.md" ] && [ ! -L "$a/log.md" ]; then R="$a/log.md"
  elif [ ! -L "$a" ] && [ ! -e "$o" ] && [ ! -L "$o" ]; then R="$a/log.md"; fi
}
# --- end logpath ---
d="$root/.claude/autopilot"; logpath "$root"; log="$R"; st="$d/bar-status"; so="$d/bar-status.out"
[ -n "$wd" ] || wd="$root"
[ -d "$wd" ] || die "--in: $wd is not a directory"

{ [ -L "$root/.claude" ] || [ -L "$d" ]; } && die "$d is reached through a symbolic link: foreign state, nothing run"
[ -L "$log" ] && die "$log is a symbolic link: foreign state, nothing run"
[ -f "$log" ] || die "no autopilot log at $log"
if git --version >/dev/null 2>&1 \
   && [ -n "$(git -c core.fsmonitor=false --no-optional-locks -C "$root" ls-files -- .claude/autopilot 2>/dev/null | head -n 1)" ]; then
  die "git tracks files in $d: they came with the repository, nothing run"
fi
{ [ -d "$st" ] || [ -d "$so" ]; } && die "$st is a directory"
# Only a log this computer's autopilot started runs its checks: autopilot-start.sh leaves
# <config>/autopilot-projects/<key> (project=<state folder>) and moves a log without one aside. A log that came with the
# folder (an archive, a shared drive) is refused here too, before any check: line can run.
known=0
for rec in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/autopilot-projects/*; do
  { [ -f "$rec" ] && [ ! -L "$rec" ]; } || continue
  rd=""; IFS= read -r -n 4096 rd < "$rec" 2>/dev/null; rd="${rd#project=}"; rd="${rd%$'\r'}"
  [ -n "$rd" ] && [ "$rd" -ef "$d" ] && { known=1; break; }
done
if [ "$known" = 0 ] && [ "$mode" = run ]; then
  die "$d was not started by autopilot on this computer (no record in <config>/autopilot-projects): its check: lines are not run. Start autopilot here first."
fi
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"

# --- the bar: "C<TAB>claimed(x|-)<TAB>text<TAB>judged" per criterion, then "K<TAB>index<TAB>command" per check --------
parsed="$(head -c 1048576 "$log" | LC_ALL=C awk '
  function w(t, s,   L, c) { L = length(s); c = substr(t, L + 1, 1); return substr(t, 1, L) == s && (c == "" || index(" \t:(,.;-", c) > 0) }
  function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
  function unq(s) { s = trim(s); if (s ~ /^`[^`]+`/) { s = substr(s, 2); s = substr(s, 1, index(s, "`") - 1) } return trim(s) }
  function tail(s,   e, again) {   # the criterion without a trailing separator (" — ", "-", ";", ",", "(", ":")
    s = trim(s)
    do {
      again = 0; e = substr(s, length(s) - 2)
      if (e == "—" || e == "–") { s = trim(substr(s, 1, length(s) - 3)); again = 1 }
      else if (s ~ /[-;,(:]$/) { s = trim(substr(s, 1, length(s) - 1)); again = 1 }
    } while (again && s != "")
    return s
  }
  NR == 1 && substr($0, 1, 3) == "\357\273\277" { $0 = substr($0, 4) }
  { sub(/\r$/, ""); gsub(/\t/, " ") }
  /^##?[ \t]/ {
    t = $0; sub(/^##?[ \t]+/, "", t); inbar = 0
    if (w(tolower(t), "bar")) inbar = 1
    else if (w(t, "Планка") || w(t, "планка") || w(t, "Критерии") || w(t, "критерии")) { inbar = 1; ru = 1 }
    next
  }
  !inbar { next }
  /^[ \t]*[-*+][ \t]+\[[ xX]\]/ {
    n++; l = $0; sub(/^[ \t]*[-*+][ \t]+/, "", l); cl[n] = (substr(l, 2, 1) == " ") ? "-" : "x"; l = substr(l, 4)
    if (match(tolower(l), /\[parked[ \t]*:[^]]*\]/)) {   # [parked: D-n]: the criterion is parked by a decision (not met, not failing)
      m = substr(l, RSTART + 1, RLENGTH - 2); sub(/^[Pp][Aa][Rr][Kk][Ee][Dd][ \t]*:[ \t]*/, "", m); pk[n] = trim(m); if (pk[n] == "") pk[n] = "?"
      l = substr(l, 1, RSTART - 1) substr(l, RSTART + RLENGTH)
    }
    lt = tolower(l); txt = l
    if (match(lt, /(^|[ (;])judged by[ \t]*:/)) { jd[n] = trim(substr(l, RSTART + RLENGTH)); sub(/\)$/, "", jd[n]); txt = substr(l, 1, RSTART) }
    if (match(lt, /(^|[ (;])check[ \t]*:[ \t]*`/)) {   # inline only with a backticked command
      c = substr(l, RSTART + RLENGTH - 1); if (RSTART <= length(txt)) txt = substr(l, 1, RSTART)
      c = unq(c); if (c != "") { k++; ki[k] = n; kc[k] = c }
    }
    tx[n] = tail(txt); if (tx[n] == "") tx[n] = "#" n   # never an empty field (tab-separated reads collapse them)
    next
  }
  n && /^[ \t]*([-*+][ \t]+)?[Cc]heck[ \t]*:/ { c = $0; sub(/^[ \t]*([-*+][ \t]+)?[Cc]heck[ \t]*:/, "", c); c = unq(c); if (c != "") { k++; ki[k] = n; kc[k] = c }; next }
  n && /^[ \t]*([-*+][ \t]+)?[Dd]ifferential[ \t]*:/ { c = $0; sub(/^[ \t]*([-*+][ \t]+)?[Dd]ifferential[ \t]*:/, "", c); c = unq(c); if (c != "") { k++; ki[k] = n; kc[k] = "differential: " c }; next }
  n && /^[ \t]*([-*+][ \t]+)?[Jj]udged [Bb]y[ \t]*:/ { c = $0; sub(/^[ \t]*([-*+][ \t]+)?[Jj]udged [Bb]y[ \t]*:/, "", c); if (jd[n] == "") jd[n] = trim(c); next }
  END {
    for (i = 1; i <= n && i <= 200; i++) print "C\t" cl[i] "\t" tx[i] "\t" (pk[i] == "" ? "-" : pk[i]) "\t" jd[i]
    for (i = 1; i <= k && i <= 100; i++) if (ki[i] <= 200) print "K\t" ki[i] "\t" kc[i]
    if (ru) print "L\tru"
  }
')"

ntot=0; nk=0
ccl=(); ctx=(); cjd=(); cpk=(); kix=(); kcm=()
while IFS="$tab" read -r a b c e f; do
  case "$a" in
    C) ntot=$((ntot + 1)); ccl[ntot]="$b"; ctx[ntot]="$c"; cpk[ntot]="$e"; [ "$e" = - ] && cpk[ntot]=""; cjd[ntot]="$f" ;;
    K) nk=$((nk + 1)); kix[nk]="$b"; kcm[nk]="$c" ;;
    L) [ -n "$lang" ] || lang=ru ;;
  esac
done <<< "$parsed"

if [ -z "$lang" ] && { [ -f "$cfgdir/autopilot.conf" ] || [ -f "$cfgdir/vobank.conf" ]; }; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln//[[:space:]]/}"; case "$ln" in lang=*) lang="${ln#lang=}"; break ;; esac
  done < <(confcat)
fi
case "$lang" in [Rr][Uu]) lang=ru ;; *) lang=en ;; esac
if [ "$lang" = ru ]; then
  L_head="Проверено %s/%s · заявлено %s/%s"; L_judged="по ревью %s"; L_asof="проверки от %s"; L_never="проверки ещё не запускались"
  L_gap="Разрыв — отмечено [x], но не подтверждено проверкой (%s):"; L_nogap="Разрыва нет: всё отмеченное подтверждено проверкой или ревью."
  L_fail="проверка не проходит (код %s, %s)"; L_tout="проверка прервана по таймауту (%s с, %s)"; L_ref="проверка отклонена (%s)"
  L_notrun="проверка ещё не запускалась"; L_none="нет проверки (check:) и нет ревью (judged by:)"
  L_jd="Оценено ревью (не запускается):"; L_unt="Проверка проходит, но не отмечено:"; L_out="Вывод непрошедших проверок: %s"
  L_run="запуск"; L_would="будет запущено"; L_refl="отклонено"; L_nochk="В планке нет строк check:."
  L_nobar="В логе нет критериев планки."
  L_warn="ВНИМАНИЕ: строка check: — произвольный код, он выполняется при запуске скрипта. Чёрный список ловит лишь очевидные разрушительные опечатки и легко обходится. Запускайте только проверки, которые написали сами."
  L_origin="Происхождение: строки check: взяты из лога; он изменён"
  L_cmark="планка изменена"; L_crm="удалено"; L_cchg="проверка изменена"; L_crw="переформулировано"; L_cchk="проверка"; L_cnone="без проверки"
  L_park="Отложено решением (не выполнено, не провалено; доказательство в решении):"
  L_dif="вывод отличается от кода на старте (%s)"; L_nobase="нет базы для сравнения: нет тега старта прогона, укажите --base"
else
  L_head="Verified %s/%s · claimed %s/%s"; L_judged="judged by review %s"; L_asof="checks run %s"; L_never="no checks run yet"
  L_gap="Gap — claimed [x] but not verified by a check (%s):"; L_nogap="No gap: everything claimed is verified by a check or a review."
  L_fail="check fails (exit %s, %s)"; L_tout="check timed out (%s s, %s)"; L_ref="check refused (%s)"
  L_notrun="check not run since it was written"; L_none="no check: line and no judged by: line"
  L_jd="Judged by review (not runnable):"; L_unt="Check passes but not ticked:"; L_out="Output of the checks that did not pass: %s"
  L_run="run"; L_would="would run"; L_refl="refused"; L_nochk="No check: lines in the bar."
  L_nobar="No bar criteria in the log."
  L_warn="WARNING: a check: line is arbitrary code that runs when this script runs. The denylist only catches obvious destructive typos and is easily bypassed. Run only checks you wrote yourself."
  L_origin="Origin: the check: lines come from the log, last modified"
  L_cmark="bar changed"; L_crm="removed"; L_cchg="check changed"; L_crw="reworded"; L_cchk="check"; L_cnone="no check"
  L_park="Parked by a decision (not met, not failing; the evidence is in the decision):"
  L_dif="output differs from the code at the start (%s)"; L_nobase="no base to compare with: no run start tag, give --base"
fi
fmt() { date -d "@$1" "+$2" 2>/dev/null || date -r "$1" "+$2" 2>/dev/null; }
clean() { R="${1//$tab/ }"; R="${R//$cr/}"; R="${R//$nl/ }"; }

# --- denylist: refused <command> -> 0 (and R = why) when the command must not run ------------------------------------
anyword() {   # a word that refuses the command wherever it stands (also as an argument: bash -c, xargs, …)
  case "$1" in
    rm|rmdir|shred|unlink|truncate|dd|mkfs|mkfs.*|wipefs|fdisk|sfdisk|parted|diskpart|shutdown|reboot|poweroff|halt|\
    kill|killall|pkill|taskkill|sudo|doas|su|runas|chmod|chown|chgrp|chattr|mv|tee|eval|crontab|\
    remove-item|clear-content|clear-recyclebin|stop-computer|restart-computer|format-volume|\
    rimraf|del-cli|trash|push|publish|deploy|upload) return 0 ;;
  esac
  return 1
}
cmdword() {   # refuses only as the command itself (format is also a harmless argument: dotnet format, cargo fmt)
  case "$1" in format|del|erase|rd|ri|move|ren|rename|scp|rsync|ssh) return 0 ;; esac
  return 1
}
gitsub() {    # git subcommands that change the repository or the work tree, or talk to a remote
  case "$1" in
    push|pull|fetch|clone|init|reset|clean|checkout|switch|restore|stash|commit|merge|rebase|cherry-pick|revert|am|\
    apply|rm|mv|gc|prune|repack|filter-branch|filter-repo|update-ref|update-index|symbolic-ref|reflog|worktree|\
    config|remote|submodule|notes|replace|read-tree|checkout-index|maintenance|lfs|send-email|request-pull|\
    bisect|sparse-checkout) return 0 ;;
  esac
  return 1
}
refused() {
  local s="$1" t w b cur="" pos=1 g=0 gsub="" skip=0 p
  R=""
  case "$s" in *[![:space:]]*) ;; *) R="empty"; return 0 ;; esac
  # Output redirection writes or truncates a file: only /dev/null and descriptor duplication are allowed.
  t="$s"
  for p in '&>/dev/null' '>>/dev/null' '>/dev/null' '> /dev/null' '>&1' '>&2'; do t="${t//"$p"/ }"; done
  case "$t" in *">"*) R="writes to a file (>)"; return 0 ;; esac
  # Words: quotes and backslashes dropped (so r''m and "rm" are still rm), separators made into ";".
  s="${s//\'/}"; s="${s//\"/}"; s="${s//\\/}"
  for p in ';' '&' '|' '(' ')' '`' '{' '}' "$nl" "$cr" "$tab"; do s="${s//"$p"/ ; }"; done
  shopt -s nocasematch
  set -f
  for w in $s; do
    if [ "$w" = ";" ]; then pos=1; g=0; cur=""; continue; fi
    b="${w##*/}"; b="${b%.[Ee][Xx][Ee]}"; b="${b%.[Cc][Mm][Dd]}"; b="${b%.[Bb][Aa][Tt]}"
    if anyword "$b"; then R="$b"; break; fi
    if [ "$g" = 1 ]; then   # git: options before the subcommand
      if [ "$skip" = 1 ]; then skip=0; continue; fi
      case "$w" in -C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env|--super-prefix) skip=1; continue ;; -*) continue ;; esac
      gsub="$b"; g=2
      if gitsub "$gsub"; then R="git $gsub"; break; fi
      continue
    fi
    if [ "$g" = 2 ]; then
      case "$gsub" in branch|tag)
        case "$w" in -d|-D|--delete|-m|-M|--move|-c|-C|--copy|-f|--force|-u|--set-upstream-to=*|--unset-upstream|--edit-description|-[a-zA-Z]*[dDmMf]*)
          R="git $gsub $w"; break ;;
        esac ;;
      esac
      continue
    fi
    if [ "$pos" = 1 ]; then
      case "$b" in
        env|command|builtin|exec|nohup|time|nice|ionice|xargs|timeout|gtimeout|stdbuf|then|do|else|elif|if|while|until|!|npx|bunx|call|start) continue ;;
        *=*|-*|[0-9]*) continue ;;   # VAR=value, a prefix command's options and numbers (timeout 10, nice -n 5)
      esac
      if cmdword "$b"; then R="$b"; break; fi
      cur="$b"; pos=0
      [ "$b" = git ] && g=1
      continue
    fi
    case "$cur" in
      sed|gsed|perl) case "$w" in -i*|--in-place*|-[a-zA-Z]*i*) R="$cur $w (edits files in place)"; break ;; esac ;;
      find|gfind) case "$w" in -delete) R="find -delete"; break ;; -exec|-execdir|-ok|-okdir) pos=1 ;; esac ;;
      bash|sh|zsh|dash|ksh|pwsh|powershell|cmd) case "$w" in -c|-command|/c|/k) pos=1 ;; esac ;;
    esac
  done
  set +f
  shopt -u nocasematch
  [ -n "$R" ]
}

# --- run one check: run1 <command> <output file> -> exit code (124 = timed out) ---------------------------------------
shbin="${BASH:-bash}"
cap=1048576   # bytes of output kept per check (head -c): a newline-free flood cannot grow the temp file
tobin=""
if [ -z "${AUTOPILOT_VERIFY_WATCHDOG:-}" ]; then   # (the variable is for the tests: the fallback used on macOS)
  for t in timeout gtimeout; do
    v="$("$t" --version 2>/dev/null | head -n 1)"; case "$v" in *GNU*|*coreutils*) tobin="$t"; break ;; esac
  done
fi
run1() {
  local rc pid wpid mark="$2.timedout"
  if [ -n "$tobin" ]; then
    # GNU timeout runs the check in a process group of its own and signals the whole group (-k: KILL 5 s later).
    ( ( cd "${rdir:-$wd}" && AUTOPILOT_VERIFY=1 AUTOPILOT_DIFF_SIDE="$rside" "$tobin" -k 5 "$to" "$shbin" -c "$1" ) < /dev/null 2>&1 | head -c "$cap" > "$2"
      exit "${PIPESTATUS[0]}" )
    rc=$?; [ "$rc" = 137 ] && [ $(( $(date +%s) - t0 )) -ge "$to" ] && rc=124
    return "$rc"
  fi
  rm -f "$mark"
  set -m 2>/dev/null   # its own process group, so the watchdog stops the check's children too
  ( ( cd "${rdir:-$wd}" && AUTOPILOT_VERIFY=1 AUTOPILOT_DIFF_SIDE="$rside" exec "$shbin" -c "$1" ) < /dev/null 2>&1 | head -c "$cap" > "$2"
    exit "${PIPESTATUS[0]}" ) &
  pid=$!
  set +m 2>/dev/null
  ( i=0; while [ "$i" -lt "$to" ]; do sleep 1; kill -0 "$pid" 2>/dev/null || exit 0; i=$((i + 1)); done
    : > "$mark"; kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
    sleep 2; kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null ) > /dev/null 2>&1 &
  wpid=$!
  wait "$pid"; rc=$?
  kill "$wpid" 2>/dev/null; wait "$wpid" 2>/dev/null
  [ -f "$mark" ] && { rm -f "$mark"; rc=124; }
  return "$rc"
}

# the run's start tag (the run file): the ledger's key and the differential: lines' default base
rtag=""
if [ -f "$d/run" ] && [ ! -L "$d/run" ]; then
  k=0
  while [ "$k" -lt 40 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
    k=$((k + 1)); ln="${ln%"$cr"}"; case "$ln" in tag=*) rtag="${ln#tag=}"; break ;; esac
  done < "$d/run"
  case "$rtag" in *[!A-Za-z0-9._-]*) rtag="" ;; esac
fi
rdir=""; rside=""
# --- differential: the base side is a `git archive` of the base commit in a temporary folder, made once per run --------
bdir=""; bwhy=""
mkbase() {
  [ -n "$bdir" ] && return 0
  [ -z "$bwhy" ] || return 1
  local ref="$base" t
  [ -n "$ref" ] || ref="$rtag"
  if [ -z "$ref" ]; then bwhy="$L_nobase"; return 1; fi
  case "$ref" in -*|*[!A-Za-z0-9._/@^~-]*) bwhy="--base: $ref"; return 1 ;; esac
  git -c core.fsmonitor=false --no-optional-locks -C "$root" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1 \
    || { bwhy="$ref: not a commit"; return 1; }
  t="$(mktemp -d "${TMPDIR:-/tmp}/autopilot-diff.XXXXXX" 2>/dev/null)" || { bwhy="cannot create a temporary folder"; return 1; }
  if ! git -c core.fsmonitor=false --no-optional-locks -C "$root" archive --format=tar "$ref" 2>/dev/null | tar -x -C "$t" 2>/dev/null; then
    rm -rf "$t"; bwhy="git archive $ref failed"; return 1
  fi
  bdir="$(cd "$t" && pwd)" || bdir="$t"; return 0
}
# dnorm <file> <folder>: the file's text with the folder's path replaced by <dir> (both spellings on Git Bash)
dnorm() {
  local x w; x="$(cat "$1" 2>/dev/null; printf .)"; x="${x%.}"
  # the path as given, as pwd prints it (a TMPDIR ending in / gives "//"), with links resolved (macOS /private/var)
  for w in "$2" "$(cd "$2" 2>/dev/null && pwd)" "$(cd "$2" 2>/dev/null && pwd -P)" "$(cd "$2" 2>/dev/null && pwd -W 2>/dev/null)"; do
    [ -n "$w" ] && x="${x//"$w"/<dir>}"
  done
  R="$x"
}

# --- --list -------------------------------------------------------------------------------------------------------------
if [ "$mode" = list ]; then
  [ "$nk" -gt 0 ] || { printf '%s\n' "$L_nochk"; exit 0; }
  printf '%s\n' "$L_warn"
  printf '%s %s\n\n' "$L_origin" "$(fmt "$(stat -c %Y "$log" 2>/dev/null || stat -f %m "$log" 2>/dev/null)" '%Y-%m-%d %H:%M')"
  j=1
  while [ "$j" -le "$nk" ]; do
    i="${kix[j]}"
    if refused "${kcm[j]#differential: }"; then printf '%s (%s): %s — %s [criterion #%s]\n' "$L_refl" "$R" "${kcm[j]}" "${ctx[i]}" "$i"
    else printf '%s: %s — %s [criterion #%s]\n' "$L_would" "${kcm[j]}" "${ctx[i]}" "$i"; fi
    j=$((j + 1))
  done
  exit 0
fi

# --- run: every check, then bar-status and bar-status.out ---------------------------------------------------------------
if [ "$mode" = run ]; then
  tmp="$(mktemp "$d/.bar-status.XXXXXX" 2>/dev/null)" || die "cannot create a file in $d"
  otmp="$(mktemp "$d/.bar-status-out.XXXXXX" 2>/dev/null)" || { rm -f "$tmp"; die "cannot create a file in $d"; }
  out="$(mktemp "$d/.verify.XXXXXX" 2>/dev/null)" || { rm -f "$tmp" "$otmp"; die "cannot create a file in $d"; }
  trap 'rm -f "$tmp" "$otmp" "$otmp.cut" "$out" "$out.timedout" "$out.base" "$out.base.timedout"; [ -z "$bdir" ] || rm -rf "$bdir"' EXIT
  trap 'exit 130' INT TERM
  recs=""; j=1
  while [ "$j" -le "$nk" ]; do
    i="${kix[j]}"; cmd="${kcm[j]}"
    if [ -n "${cpk[i]}" ]; then j=$((j + 1)); continue; fi   # a parked criterion's checks are not run: the decision holds the evidence
    t0="$(date +%s)"; dc=""; case "$cmd" in "differential: "*) dc="${cmd#differential: }" ;; esac
    if refused "${dc:-$cmd}"; then res=refused; clean "$R"; rc="$R"; secs=0
      printf '## %s\n$ %s\n(%s: %s)\n\n' "${ctx[i]}" "$cmd" "$L_refl" "$rc" >> "$otmp"
    elif [ -n "$dc" ] && ! mkbase; then res=refused; clean "$bwhy"; rc="$R"; secs=0
      printf '## %s\n$ %s\n(%s: %s)\n\n' "${ctx[i]}" "$cmd" "$L_refl" "$rc" >> "$otmp"
    elif [ -n "$dc" ]; then
      rdir="$bdir"; rside=base; run1 "$dc" "$out.base"; brc=$?
      rdir=""; rside=new; run1 "$dc" "$out"; rc=$?; nrc=$rc; rside=""
      secs=$(( $(date +%s) - t0 ))
      dnorm "$out.base" "$bdir"; bo="$R"; dnorm "$out" "$wd"; no="$R"
      if [ "$brc" = 124 ] || [ "$rc" = 124 ]; then res=timeout
      elif [ "$brc" = "$rc" ] && [ "$bo" = "$no" ]; then res=pass
      else res=fail; [ "$brc" = "$rc" ] && rc=diff || rc="$brc->$rc"; fi
      if [ "$res" != pass ]; then
        printf '## %s\n$ %s\n(base exit %s, new exit %s, after %s s)\n' "${ctx[i]}" "$cmd" "$brc" "$nrc" "$secs" >> "$otmp"
        diff <(printf '%s\n' "$bo") <(printf '%s\n' "$no") 2>/dev/null | head -n 30 | tail -c 4096 >> "$otmp"; printf '\n' >> "$otmp"
      fi
      rm -f "$out.base"
    else
      run1 "$cmd" "$out"; rc=$?
      secs=$(( $(date +%s) - t0 ))
      if [ "$rc" = 0 ]; then res=pass; elif [ "$rc" = 124 ]; then res=timeout; else res=fail; fi
      if [ "$res" != pass ]; then
        printf '## %s\n$ %s\n(exit %s after %s s)\n' "${ctx[i]}" "$cmd" "$rc" "$secs" >> "$otmp"
        tail -n 30 "$out" 2>/dev/null | tail -c 4096 >> "$otmp"; printf '\n' >> "$otmp"
      fi
    fi
    printf '%s %-7s %s\n' "$L_run" "$res" "$cmd" >&2
    clean "$cmd"; c1="$R"; clean "${ctx[i]}"
    recs="${recs}check$tab$res$tab$t0$tab$secs$tab$rc$tab$c1$tab$R$nl"
    j=$((j + 1))
  done
  st_recs="$recs"
fi

# --- status: join the current bar with the recorded results (by criterion text and command) ---------------------------
if [ "$mode" = status ]; then
  st_recs=""
  if [ -f "$st" ] && [ ! -L "$st" ]; then
    k=0
    while [ "$k" -lt 400 ] && { IFS= read -r -n 4096 ln || [ -n "$ln" ]; }; do
      k=$((k + 1)); ln="${ln%"$cr"}"
      case "$ln" in check"$tab"*) st_recs="$st_recs$ln$nl" ;; esac
    done < "$st"
  fi
fi
ran=""; ver=0; cla=0; jud=0; gapn=0; gap=""; jl=""; unt=""; newest=0; park=0; pl=""
i=1
while [ "$i" -le "$ntot" ]; do
  [ "${ccl[i]}" = x ] && cla=$((cla + 1))
  if [ -n "${cpk[i]}" ]; then park=$((park + 1)); pl="$pl- ${ctx[i]} — ${cpk[i]}$nl"; i=$((i + 1)); continue; fi
  clean "${ctx[i]}"; tx="$R"; has=0; allp=1; why=""; whyf=0; j=1
  while [ "$j" -le "$nk" ]; do
    if [ "${kix[j]}" = "$i" ]; then
      has=1; clean "${kcm[j]}"; cm="$R"; found=""
      while IFS="$tab" read -r kk res at secs rc rcm rtx; do
        [ "$kk" = check ] && [ "$rcm" = "$cm" ] && [ "$rtx" = "$tx" ] && { found="$res"; break; }
      done <<< "$st_recs"
      if [ -n "$found" ]; then
        case "$at" in ''|*[!0-9]*) at=0 ;; esac
        [ "$at" -gt "$newest" ] && newest="$at"
        ran=1
      fi
      if [ "$found" != pass ]; then
        allp=0; w=""
        # shellcheck disable=SC2059  # the formats are the label strings above
        case "$found" in
          fail) if [ "$rc" = diff ]; then printf -v w "$L_dif" "$(fmt "$at" '%d.%m %H:%M')"
                else printf -v w "$L_fail" "$rc" "$(fmt "$at" '%d.%m %H:%M')"; fi ;;
          timeout) printf -v w "$L_tout" "$secs" "$(fmt "$at" '%d.%m %H:%M')" ;;
          refused) printf -v w "$L_ref" "$rc" ;;
        esac
        # The first failing check is the reason; "not run yet" only while nothing failed.
        if [ -n "$w" ] && [ "$whyf" = 0 ]; then why="$w: \`${kcm[j]}\`"; whyf=1
        elif [ -z "$w" ] && [ -z "$why" ]; then why="$L_notrun: \`${kcm[j]}\`"; fi
      fi
    fi
    j=$((j + 1))
  done
  if [ "$has" = 1 ] && [ "$allp" = 1 ]; then
    ver=$((ver + 1))
    [ "${ccl[i]}" = x ] || unt="$unt- [ ] ${ctx[i]}$nl"
  elif [ "$has" = 0 ] && [ -n "${cjd[i]}" ]; then
    jud=$((jud + 1)); [ "${ccl[i]}" = x ] && jl="$jl- [x] ${ctx[i]} — ${cjd[i]}$nl"
  elif [ "${ccl[i]}" = x ]; then
    gapn=$((gapn + 1)); [ "$has" = 0 ] && why="$L_none"
    gap="$gap- [x] ${ctx[i]} — $why$nl"
  fi
  i=$((i + 1))
done

# --- the ledger: the bar as this run first saw it, so a criterion deleted or reworded, or a check changed, is noticed ----
# bar-ledger: "tag=<run start tag>", "rev=<n>", then per criterion "C<TAB>rev<TAB>position<TAB>text" and one
# "K<TAB>command" per check. Entries are only ever appended (a criterion first seen in a later run gets a later rev), so
# what was removed stays reported. Report only: nothing here blocks or refuses.
ld="$d/bar-ledger"; US=$'\037'
norm() { local IFS=$' \t\r\n'; set -f; set -- $1; set +f; R="$*"; }   # trim, collapse runs of white space
shw() { R="${1//$US/; }"; R="${R%; }"; [ -n "$R" ] || R="$L_cnone"; }
ntx=(); nck=(); i=1
while [ "$i" -le "$ntot" ]; do
  norm "${ctx[i]}"; ntx[i]="${R:0:500}"; v=""; j=1
  while [ "$j" -le "$nk" ]; do
    if [ "${kix[j]}" = "$i" ]; then norm "${kcm[j]}"; v="$v${R:0:1000}$US"; fi
    j=$((j + 1))
  done
  nck[i]="$v"; i=$((i + 1))
done
lcount=0; lrev=0; ltg=""; lhave=0; lcur=0; ltx=(); lrv=(); lps=(); lck=()
if [ -f "$ld" ] && [ ! -L "$ld" ]; then
  while IFS= read -r ln || [ -n "$ln" ]; do
    ln="${ln%"$cr"}"
    case "$ln" in
      tag=*) ltg="${ln#tag=}"; lhave=1 ;;
      rev=*) lrev="${ln#rev=}"; case "$lrev" in ''|*[!0-9]*) lrev=0 ;; *) lrev=$((10#${lrev:0:9})) ;; esac ;;   # "08": decimal, never octal
      "C$tab"*)
        lcur=0
        if [ "$lcount" -lt 200 ]; then
          lcount=$((lcount + 1)); lcur="$lcount"; rest="${ln#C"$tab"}"
          lrv[lcur]="${rest%%"$tab"*}"; rest="${rest#*"$tab"}"; lps[lcur]="${rest%%"$tab"*}"; ltx[lcur]="${rest#*"$tab"}"; lck[lcur]=""
          case "${lrv[lcur]}" in ''|*[!0-9]*) lrv[lcur]=0 ;; *) lrv[lcur]=$((10#${lrv[lcur]:0:9})) ;; esac
        fi ;;
      "K$tab"*) [ "$lcur" -gt 0 ] && lck[lcur]="${lck[lcur]}${ln#K"$tab"}$US" ;;
    esac
  done < <(head -c 262144 "$ld" 2>/dev/null)
fi
if [ "$lhave" = 0 ] || [ "$ltg" != "$rtag" ]; then lcount=0; lrev=0; fi   # a new run: the ledger starts again
cmat=(); lst=(); used=(); chg=0; rem=0; rwd=0; bl=""
i=1
while [ "$i" -le "$lcount" ]; do
  lst[i]=gone; j=1
  while [ "$j" -le "$ntot" ]; do
    if [ -z "${cmat[j]:-}" ] && [ "${ntx[j]}" = "${ltx[i]}" ]; then
      cmat[j]="$i"; lst[i]=same
      if [ "${nck[j]}" != "${lck[i]}" ]; then
        lst[i]=chg; chg=$((chg + 1)); shw "${lck[i]}"; o="$R"; shw "${nck[j]}"
        bl="$bl- $L_cchg: \"${ltx[i]}\" ($L_cchk: $o -> $R)$nl"
      fi
      break
    fi
    j=$((j + 1))
  done
  i=$((i + 1))
done
i=1   # the rest: removed, or reworded when a criterion first seen later has the same checks (and, with none, the same place)
while [ "$i" -le "$lcount" ]; do
  if [ "${lst[i]}" = gone ]; then
    j=1; pj=0
    while [ "$j" -le "$ntot" ]; do
      e="${cmat[j]:-}"
      if [ -z "${used[j]:-}" ] && { [ -z "$e" ] || [ "${lrv[e]}" -gt "${lrv[i]}" ]; } && [ "${nck[j]}" = "${lck[i]}" ] \
         && { [ -n "${lck[i]}" ] || [ "${lps[i]}" = "$j" ]; }; then pj="$j"; break; fi
      j=$((j + 1))
    done
    shw "${lck[i]}"
    if [ "$pj" -gt 0 ]; then
      used[pj]=1; rwd=$((rwd + 1)); bl="$bl- $L_crw: \"${ltx[i]}\" -> \"${ntx[pj]}\" ($L_cchk: $R)$nl"
    else
      rem=$((rem + 1)); bl="$bl- $L_crm: \"${ltx[i]}\" ($L_cchk: $R)$nl"
    fi
  fi
  i=$((i + 1))
done
nchg=$((rem + chg + rwd))
if [ "$mode" = changes ]; then printf '%s' "$bl"; exit 0; fi
if [ "$mode" = run ] && { [ "$ntot" -gt 0 ] || [ "$lcount" -gt 0 ]; }; then
  lnum=$lcount; newrev=$((lrev + 1)); lw=""; i=1
  while [ "$i" -le "$lcount" ]; do
    lw="${lw}C$tab${lrv[i]}$tab${lps[i]}$tab${ltx[i]}$nl"; v="${lck[i]}"
    while [ -n "$v" ]; do lw="${lw}K$tab${v%%"$US"*}$nl"; v="${v#*"$US"}"; done
    i=$((i + 1))
  done
  j=1
  while [ "$j" -le "$ntot" ] && [ "$lnum" -lt 200 ]; do
    if [ -z "${cmat[j]:-}" ]; then
      lnum=$((lnum + 1)); lrev="$newrev"; lw="${lw}C$tab$newrev$tab$j$tab${ntx[j]}$nl"; v="${nck[j]}"
      while [ -n "$v" ]; do lw="${lw}K$tab${v%%"$US"*}$nl"; v="${v#*"$US"}"; done
    fi
    j=$((j + 1))
  done
  ltmp="$(mktemp "$d/.bar-ledger.XXXXXX" 2>/dev/null)" && {
    printf '# autopilot bar-ledger: the bar as this run first saw it; written by autopilot-verify-bar.sh\ntag=%s\nrev=%s\n%s' "$rtag" "$lrev" "$lw" > "$ltmp" 2>/dev/null \
      && [ ! -d "$ld" ] && { [ -L "$ld" ] && rm -f "$ld"; mv -f "$ltmp" "$ld" 2>/dev/null; }
    rm -f "$ltmp" 2>/dev/null
  }
fi

if [ "$mode" = run ]; then
  {
    printf '# autopilot bar-status: written by autopilot-verify-bar.sh; read by the status line and the review packet\n'
    printf 'updated=%s\ntotal=%s\nclaimed=%s\nverified=%s\njudged=%s\ngap=%s\n' "$now" "$ntot" "$cla" "$ver" "$jud" "$gapn"
    printf 'removed=%s\nchanged=%s\nreworded=%s\nparked=%s\n' "$rem" "$chg" "$rwd" "$park"
    printf '%s' "$st_recs"
  } > "$tmp" || die "cannot write $tmp"
  [ -L "$st" ] && rm -f "$st"; [ -L "$so" ] && rm -f "$so"
  mv -f "$tmp" "$st" || die "cannot write $st"
  if [ -s "$otmp" ]; then tail -c 8192 "$otmp" > "$otmp.cut" 2>/dev/null && mv -f "$otmp.cut" "$otmp"; mv -f "$otmp" "$so" || die "cannot write $so"; else rm -f "$so" "$otmp"; fi
fi

# --- the summary (stdout; the review packet embeds it) -------------------------------------------------------------------
if [ "$ntot" -eq 0 ]; then printf '%s\n' "$L_nobar"
else
  # shellcheck disable=SC2059  # the formats are the label strings above
  printf "$L_head" "$ver" "$ntot" "$cla" "$ntot"
  # shellcheck disable=SC2059
  [ "$jud" -gt 0 ] && printf " · $L_judged" "$jud"
  # shellcheck disable=SC2059
  if [ -n "$ran" ]; then printf " ($L_asof)\n" "$(fmt "$newest" '%d.%m %H:%M')"
  elif [ "$nk" -gt 0 ]; then printf ' (%s)\n' "$L_never"
  else printf '\n'; fi
  # shellcheck disable=SC2059
  if [ "$gapn" -gt 0 ]; then printf "\n$L_gap\n\n" "$gapn"; printf '%s' "$gap"; else printf '\n%s\n' "$L_nogap"; fi
  [ -n "$jl" ] && printf '\n%s\n\n%s' "$L_jd" "$jl"
  [ -n "$unt" ] && printf '\n%s\n\n%s' "$L_unt" "$unt"
  [ -n "$pl" ] && printf '\n%s\n\n%s' "$L_park" "$pl"
  # shellcheck disable=SC2059
  [ -f "$so" ] && [ ! -L "$so" ] && [ "$gapn" -gt 0 ] && printf "\n$L_out\n" "\`$so\`"
fi
if [ "$nchg" -gt 0 ]; then
  printf '\n%s: %s (%s %s, %s %s' "$L_cmark" "$nchg" "$L_crm" "$rem" "$L_cchg" "$chg"
  [ "$rwd" -gt 0 ] && printf ', %s %s' "$L_crw" "$rwd"
  printf ')\n'
fi
if [ "$mode" = run ]; then
  case "$st_recs" in *"${tab}fail${tab}"*|*"${tab}timeout${tab}"*|*"${tab}refused${tab}"*) exit 1 ;; esac
fi
exit 0
