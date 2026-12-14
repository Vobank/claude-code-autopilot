#!/usr/bin/env bash
# claude-code-autopilot — processes a run left running (dev servers, watchers, test runners). LIST ONLY: nothing is
# ever stopped, signalled or waited on here.
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-procs.sh record <project root> [run tag]       (autopilot-start.sh, at every start)
#         bash autopilot-procs.sh list <project root> [--lang en|ru]    (autopilot-report.sh, at the end of a run)
#         bash autopilot-procs.sh mask                                  (stdin -> stdout: the masking list applies; tests)
# record: finds the Claude Code process this command descends from and writes .claude/autopilot/procs (temp file +
#         rename): tag=<run tag>, since=<epoch of the run's first start with that tag>, and one line per session
#         (the newest four) anchor=<pid> <since> <session id or -> <start epoch of that pid>. Prints nothing. The
#         process list is read only under Claude Code (CLAUDECODE=1 or CLAUDE_PID set); elsewhere just tag= and since=.
# list:   prints the body of the review packet's "Processes still running" section: each process still alive that
#         the run started, with its PID, start time, command line (cut to 100 characters, token-like values masked)
#         and a command that stops that one process only while its start time still matches, so a reused PID is never
#         hit. "None" when there are none; "Not checked: <why>" when it cannot tell — never a guess.
# The Claude Code process ("anchor"): walking up the parent chain of this script, the nearest ancestor whose PID is
#         $CLAUDE_PID (Claude Code sets it for the commands it runs) or whose program is claude / claude.exe, or node /
#         bun with "claude" in its command line. A recorded anchor counts only while a process with its PID and the
#         same start time (±2 s) is alive.
# The run's processes: descendants of an anchor whose branch below it starts with a shell (bash, sh, zsh, cmd,
#         powershell, …: the Bash and PowerShell tools; MCP servers and Claude Code's helpers start without one),
#         started at or after that session's since, not in this command's own tree (the tool call running it), not a
#         zombie. A parent link counts only when the parent is not younger than the child (a reused parent PID breaks
#         the chain). On Linux also a process whose parent has ended (re-parented) when its environment carries a
#         recorded CLAUDE_CODE_SESSION_ID, or the CLAUDE_PID of a live anchor; on macOS and Windows such a detached
#         process is not seen (the section says so). A shell that only waits for a listed process is not listed; the
#         processes below a listed one are counted, not listed. At most 20 are listed.
# Process list: Linux/macOS `LC_ALL=C ps -A -ww -o pid= -o ppid= -o etime= -o lstart= -o args=` (start = now - etime);
#         Windows (Git Bash) `powershell.exe` Get-CimInstance Win32_Process (Windows PIDs, CreationDate). Bounded by
#         `timeout` where that command exists: 4 s (ps), 8 s (PowerShell: about 1 s, but its start alone can take 3 s
#         on a busy machine); a failure or timeout is "not checked". The rest is bash builtins (a few forks).
# Never:  stops a process (not even by PID), matches processes by name to act on them, writes anything but
#         .claude/autopilot/procs, follows a link there.
# Exit:   0 (list always; record when the file was written), 1 (usage, or the state folder is missing or a link).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

tab=$'\t'; nl=$'\n'; cr=$'\r'
mode="${1:-}"; root="${2:-}"; arg3="${3:-}"; lang=en
[ "$arg3" = --lang ] && { [ "${4:-}" = ru ] && lang=ru; arg3=""; }
case "$mode" in record|list|mask) ;; *) printf 'autopilot-procs: usage: record|list <project root>\n' >&2; exit 1 ;; esac
[ "$mode" = mask ] && root=.
[ -n "$root" ] && [ -d "$root" ] || { printf 'autopilot-procs: no project folder %s\n' "$root" >&2; exit 1; }
root="${root%/}"; d="$root/.claude/autopilot"; rec="$d/procs"
win=0; linux=0; TMO=4
case "${OSTYPE:-}" in msys*|cygwin*|win*) win=1; TMO=8 ;; linux*) linux=1 ;; esac   # PowerShell alone can take 3 s to start on a busy Windows
shopt -s nocasematch   # program names: Claude.exe, BASH.EXE
isnum() { case "$1" in ''|*[!0-9]*|0?*) return 1 ;; esac; [ "${#1}" -le 12 ]; }   # no leading zero: array indexes are arithmetic
isdig() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; [ "${#1}" -le 6 ]; }

# ---- the process table: PP[pid]=parent, EP[pid]=start epoch, KY[pid]=start key (POSIX lstart, Windows epoch),
# NM[pid]=program name, AR[pid]=command line; PIDS=" pid pid … "; SELF = this script's PID in the same namespace ----
PIDS=" "; TERR=""
# splitlines <text> -> LINES_: its lines, split in one go (a `read` loop over a here-string reads byte by byte, which
# takes seconds for a few hundred lines on a busy Windows); no globbing of the lines.
# shellcheck disable=SC2206  # the split on newlines is the point (globbing is off)
splitlines() { local o="$IFS"; set -f; IFS="$nl"; LINES_=($1); IFS="$o"; set +f; }
ptable() {
  local to=() out now l pid ppid et lst args a0 s n f w m x
  command -v timeout >/dev/null 2>&1 && to=(timeout "$TMO")
  if [ "$win" = 1 ]; then
    command -v powershell.exe >/dev/null 2>&1 || { TERR=nops; return 1; }
    # One string built in a foreach statement: PowerShell 5.1's ForEach-Object pipeline is 3-4 times slower on a busy machine.
    out="$(printf '%s\n' '[Console]::OutputEncoding = [Text.Encoding]::UTF8; $r = New-Object Text.StringBuilder; foreach ($p in (Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate, Name, CommandLine)) { $e = 0; if ($p.CreationDate) { $e = ([DateTimeOffset]$p.CreationDate).ToUnixTimeSeconds() }; [void]$r.Append($p.ProcessId).Append("`t").Append($p.ParentProcessId).Append("`t").Append($e).Append("`t").Append($p.Name).Append("`t").Append(("$($p.CommandLine)" -replace "[\r\n\t]", " ")).Append("`n") }; [Console]::Out.Write($r.ToString())' \
      | ${to[@]+"${to[@]}"} powershell.exe -NoProfile -NonInteractive -Command - 2>/dev/null)"; s=$?
    [ "$s" = 124 ] && { TERR=timeout; return 1; }
    n=0; splitlines "$out"
    for l in ${LINES_[@]+"${LINES_[@]}"}; do
      l="${l%"$cr"}"
      pid="${l%%"$tab"*}"; l="${l#*"$tab"}"; ppid="${l%%"$tab"*}"; l="${l#*"$tab"}"; et="${l%%"$tab"*}"; l="${l#*"$tab"}"
      a0="${l%%"$tab"*}"; args="${l#*"$tab"}"; [ "$args" = "$l" ] && args=""
      isnum "$pid" && isnum "$ppid" && isnum "$et" || continue
      PP[pid]="$ppid"; EP[pid]="$et"; KY[pid]="$et"; NM[pid]="$a0"; AR[pid]="$args"; PIDS="$PIDS$pid "; n=$((n + 1))
    done
    [ "$n" -gt 0 ] || { TERR=empty; return 1; }
    # Git Bash runs a program after fork() as a new Windows process whose recorded parent is the forked copy that has
    # already exited, so between its own processes Windows' parent links break. Its /proc (ppid, winpid) keeps the
    # real ones: they replace Windows' link for every process it knows.
    for f in /proc/[0-9]*; do
      w=""; m=""; x=""
      read -r w 2>/dev/null < "$f/winpid"; read -r m 2>/dev/null < "$f/ppid"
      isnum "$w" && isnum "$m" && [ "$m" != 1 ] && [ -n "${EP[$w]:-}" ] || continue
      read -r x 2>/dev/null < "/proc/$m/winpid"
      isnum "$x" && [ -n "${EP[$x]:-}" ] && PP[w]="$x"
    done
    SELF=""; [ -r "/proc/$$/winpid" ] && read -r SELF < "/proc/$$/winpid"
    isnum "$SELF" && [ -n "${EP[$SELF]:-}" ] || { TERR=self; return 1; }
    return 0
  fi
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  out="$(LC_ALL=C ${to[@]+"${to[@]}"} ps -A -ww -o pid= -o ppid= -o etime= -o lstart= -o args= 2>/dev/null)"; s=$?
  [ "$s" = 124 ] && { TERR=timeout; return 1; }
  [ "$s" = 0 ] || { TERR="ps"; return 1; }
  n=0; splitlines "$out"
  for l in ${LINES_[@]+"${LINES_[@]}"}; do
    l="${l#"${l%%[! ]*}"}"; pid="${l%% *}"; l="${l#* }"; l="${l#"${l%%[! ]*}"}"
    ppid="${l%% *}"; l="${l#* }"; l="${l#"${l%%[! ]*}"}"
    et="${l%% *}"; l="${l#* }"; l="${l#"${l%%[! ]*}"}"
    lst="${l:0:24}"; args="${l:24}"; args="${args#"${args%%[! ]*}"}"
    isnum "$pid" && isnum "$ppid" || continue
    case "$lst" in [A-Z][a-z][a-z]\ [A-Z][a-z][a-z]\ [\ 0-9][0-9]\ [0-9][0-9]:[0-9][0-9]:[0-9][0-9]\ [0-9][0-9][0-9][0-9]) ;; *) continue ;; esac
    # etime: [[dd-]hh:]mm:ss
    s=0; case "$et" in *-*) a0="${et%%-*}"; et="${et#*-}"; isdig "$a0" || continue; s=$((10#$a0 * 86400)) ;; esac
    case "$et" in *:*:*) a0="${et%%:*}"; et="${et#*:}" ;; *) a0=0 ;; esac
    l="${et%%:*}"; x="${et#*:}"
    isdig "$a0" && isdig "$l" && isdig "$x" || continue
    s=$((s + 10#$a0 * 3600 + 10#$l * 60 + 10#$x))
    a0="${args%% *}"; a0="${a0##*/}"; a0="${a0#-}"; [ -n "$a0" ] || a0="?"
    PP[pid]="$ppid"; EP[pid]=$((now - s)); KY[pid]="$lst"; NM[pid]="$a0"; AR[pid]="$args"; PIDS="$PIDS$pid "; n=$((n + 1))
  done
  [ "$n" -gt 0 ] || { TERR=empty; return 1; }
  SELF="$$"; [ -n "${EP[$SELF]:-}" ] || { TERR=self; return 1; }
  return 0
}
isclaude() {   # isclaude <pid>: Claude Code itself (native binary, or node/bun running its CLI)
  case "${NM[$1]}" in
    claude|claude.exe) return 0 ;;
    node|node.exe|bun|bun.exe) case "${AR[$1]}" in *claude*) return 0 ;; esac ;;
  esac
  return 1
}
isshell() {   # isshell <pid>: a command shell (the Bash and PowerShell tools run commands through one)
  case "${NM[$1]}" in
    bash|sh|zsh|dash|ksh|mksh|fish|ash|tcsh|csh|bash.exe|sh.exe|zsh.exe|dash.exe|cmd.exe|powershell.exe|pwsh|pwsh.exe) return 0 ;;
  esac
  return 1
}
parent() {   # parent <pid> -> R: its parent when that is known and not younger than it, else ""
  local q="${PP[$1]:-}"; R=""
  [ -n "$q" ] && [ "$q" != 0 ] && [ "$q" != "$1" ] && [ -n "${EP[$q]:-}" ] && [ "${EP[$q]}" -le $(( ${EP[$1]} + 1 )) ] && R="$q"
}
findanchor() {   # -> ANC: the nearest Claude Code ancestor of SELF ("" if none); SELFTOP: its child on our chain
  local p prev="$SELF" i=0 cp="${CLAUDE_PID:-}"
  isnum "$cp" || cp=x
  ANC=""; SELFTOP="$SELF"
  parent "$SELF"; p="$R"
  while [ -n "$p" ] && [ "$i" -lt 40 ]; do
    if [ "$p" = "$cp" ] || isclaude "$p"; then ANC="$p"; SELFTOP="$prev"; return 0; fi
    prev="$p"; parent "$p"; p="$R"; i=$((i + 1))
  done
  return 1
}
fmt() { date -d "@$1" "+$2" 2>/dev/null || date -r "$1" "+$2" 2>/dev/null; }

# maskcl: stdin -> stdout, one command line per line: secrets in arguments masked (key=value and key: value for
# password/token/secret/api key/auth/credential/private/access words, "--password value", "Bearer x", well-known token
# prefixes, URL credentials, any run of 32+ token characters). Keywords match in any case without GNU-only sed flags.
maskcl() {
  local kw='[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd]|[Pp][Aa][Ss][Ss][Ww][Dd]|[Pp][Ww][Dd]|[Tt][Oo][Kk][Ee][Nn]|[Ss][Ee][Cc][Rr][Ee][Tt]|[Aa][Pp][Ii][-_]?[Kk][Ee][Yy]|[Aa][Uu][Tt][Hh]|[Cc][Rr][Ee][Dd][Ee][Nn][Tt][Ii][Aa][Ll]|[Pp][Rr][Ii][Vv][Aa][Tt][Ee]|[Aa][Cc][Cc][Ee][Ss][Ss]'
  sed -E \
    -e 's/[[:cntrl:]]+/ /g' \
    -e 's#(://)[^/@[:space:]]+@#\1***@#g' \
    -e 's/([Bb][Ee][Aa][Rr][Ee][Rr][[:space:]]+)[^[:space:]]+/\1***/g' \
    -e 's/(sk|pk|rk|ghp|gho|ghs|ghu|ghr|github_pat|glpat|xox[abprs]|AKIA|ASIA|AIza|npm)[-_A-Za-z0-9]{12,}/***/g' \
    -e "s/(($kw)[A-Za-z_-]*[=:][[:space:]]*)[^[:space:]]+/\\1***/g" \
    -e "s/(--?($kw)[A-Za-z_-]*[[:space:]]+)[^-[:space:]][^[:space:]]*/\\1***/g" \
    -e 's/[A-Za-z0-9+=_-]{32,}/***/g'
}
[ "$mode" = mask ] && { maskcl; exit 0; }

# ---- record ----------------------------------------------------------------------------------------------------------
if [ "$mode" = record ]; then
  [ -d "$d" ] && [ ! -L "$d" ] && [ ! -L "$root/.claude" ] || exit 1
  tag="$arg3"; case "$tag" in *[!A-Za-z0-9._-]*) tag="" ;; esac
  sid="${CLAUDE_CODE_SESSION_ID:-${CLAUDE_SESSION_ID:-}}"; case "$sid" in ''|*[!A-Za-z0-9_-]*) sid=- ;; esac
  now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
  since="$now"; kept=""
  if [ -n "$tag" ] && [ -f "$rec" ] && [ ! -L "$rec" ]; then   # the same run again (CONTINUED): keep its start and sessions
    otag=""; osince=""; olines=""
    while IFS= read -r l || [ -n "$l" ]; do
      l="${l%"$cr"}"
      case "$l" in
        tag=*) otag="${l#tag=}" ;;
        since=*) osince="${l#since=}" ;;
        anchor=*) read -r a b c e x <<< "${l#anchor=}"
                  [ -z "$x" ] && isnum "$a" && isnum "$b" && isnum "$e" && [ -n "$c" ] && olines="$olines$a $b $c $e$nl" ;;
      esac
    done < "$rec"
    if [ "$otag" = "$tag" ] && isnum "$osince"; then since="$osince"; kept="$olines"; fi
  fi
  # The process list only under Claude Code (it sets CLAUDECODE=1, and CLAUDE_PID, for the commands it runs): a start
  # outside it (tests, by hand) has no anchor to find and skips the PowerShell second on Windows.
  new=""
  if { [ "${CLAUDECODE:-}" = 1 ] || [ -n "${CLAUDE_PID:-}" ]; } && ptable && findanchor; then new="$ANC $now $sid ${EP[$ANC]}"; fi
  [ -n "$new" ] && kept="$(printf '%s' "$kept" | grep -v "^${ANC} .* ${EP[$ANC]}\$")$nl"   # the same session again: once
  kept="$(printf '%s' "$kept" | grep . | tail -n 3)"
  tmp="$d/.procs.$$"
  { printf 'tag=%s\nsince=%s\n' "$tag" "$since"
    [ -z "$kept" ] || printf '%s\n' "$kept" | sed 's/^/anchor=/'
    [ -z "$new" ] || printf 'anchor=%s\n' "$new"
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$rec" 2>/dev/null || { rm -f "$tmp"; exit 1; }
  exit 0
fi

# ---- list ------------------------------------------------------------------------------------------------------------
if [ "$lang" = ru ]; then
  L_nc="Не проверено"; L_norec="нет записи о начале прогона (.claude/autopilot/procs: прогон начат не через autopilot-start.sh или до появления этой проверки)"
  L_nops="нет powershell.exe, список процессов Windows не прочитать"; L_timeout="список процессов не получен за $TMO с"
  L_ps="команда ps не сработала"; L_empty="список процессов пуст или не разобран"; L_self="эта команда не нашла себя в списке процессов"
  L_noanc="процесс Claude Code этого прогона не найден (сессия, начавшая прогон, завершилась, а эта команда запущена не из Claude Code)"
  L_none="Нет: ни один процесс, запущенный этим прогоном, больше не работает."
  L_head="Ещё работают, запущены во время прогона (ничего не остановлено; каждая команда ниже останавливает один процесс и только если время его запуска совпадает, так что чужой процесс с тем же PID не пострадает):"
  L_started="запущен"; L_stop="остановить"; L_kids="ещё дочерних процессов: %s"; L_orphan="родитель завершился; найден по переменным окружения сессии"
  L_more="… и ещё %s (не показаны)"; L_hand="остановить: вручную (время запуска не прочитано)"
  L_detached="Процессы, чей родительский shell уже завершился, на этой системе не видны."
  L_partial="Проверка оборвана по времени: список может быть неполным."
else
  L_nc="Not checked"; L_norec="no record of the run's start (.claude/autopilot/procs: the run was not started by autopilot-start.sh, or before this check existed)"
  L_nops="no powershell.exe to read the Windows process list"; L_timeout="the process list did not come within $TMO s"
  L_ps="ps failed"; L_empty="the process list was empty or could not be read"; L_self="this command could not find itself in the process list"
  L_noanc="this run's Claude Code process was not found (the session that started the run has ended, and this command does not run under Claude Code)"
  L_none="None: no process the run started is still running."
  L_head="Still running, started during the run (nothing was stopped; each command below stops that one process only while its start time still matches, so another process that got the same PID is never hit):"
  L_started="started"; L_stop="stop"; L_kids="%s more process(es) below it"; L_orphan="its parent has ended; found by the session's environment"
  L_more="… and %s more (not listed)"; L_hand="stop: by hand (start time not read)"
  L_detached="Processes whose parent shell has already ended are not seen on this system."
  L_partial="The check ran out of time: the list may be incomplete."
fi
nc() {   # nc <reason>: "Not checked: <why>." and exit
  local w
  case "$1" in norec) w="$L_norec" ;; nops) w="$L_nops" ;; timeout) w="$L_timeout" ;; ps) w="$L_ps" ;; self) w="$L_self" ;;
    noanc) w="$L_noanc" ;; *) w="$L_empty" ;; esac
  printf '%s: %s.\n' "$L_nc" "$w"; exit 0
}

[ -f "$rec" ] && [ ! -L "$rec" ] && [ ! -L "$d" ] || nc norec
since=""; RA=""; SIDS=" "
while IFS= read -r l || [ -n "$l" ]; do
  l="${l%"$cr"}"
  case "$l" in
    since=*) since="${l#since=}" ;;
    anchor=*) read -r a b c e x <<< "${l#anchor=}"
              if [ -z "$x" ] && isnum "$a" && isnum "$b" && isnum "$e" && [ -n "$c" ]; then
                RA="$RA$a $b $e$nl"; case "$c" in -|*[!A-Za-z0-9_-]*) ;; *) SIDS="$SIDS$c " ;; esac
              fi ;;
  esac
done < "$rec"
isnum "$since" || nc norec
ptable || nc "$TERR"
findanchor
# The anchors: recorded sessions whose process is still the same one (same PID, start ±2 s), then this command's own.
ANCS=" "
while read -r a s e; do
  [ -n "$a" ] && [ -n "${EP[$a]:-}" ] || continue
  x=$(( ${EP[$a]} - e )); [ "$x" -ge -2 ] && [ "$x" -le 2 ] || continue
  case "$ANCS" in *" $a "*) continue ;; esac
  ANCS="$ANCS$a "; AS[a]="$s"; [ "$s" -ge "$since" ] || AS[a]="$since"
done <<< "$RA"
if [ -n "$ANC" ]; then
  case "$ANCS" in *" $ANC "*) ;; *) ANCS="$ANCS$ANC "; AS[ANC]="$since" ;; esac
  case "${CLAUDE_CODE_SESSION_ID:-}" in ''|*[!A-Za-z0-9_-]*) ;; *) SIDS="$SIDS$CLAUDE_CODE_SESSION_ID " ;; esac
fi
[ "$ANCS" != " " ] || nc noanc

# classify <pid> -> R: the anchor it descends from through a shell; "-" (through no shell, or is an anchor); "own"
# (this command's tree); "." (none). Memoised along the walked path (all of it shares the answer).
classify() {
  local p="$1" prev="" path="" i=0 r="" q
  while [ -n "$p" ] && [ "$i" -lt 64 ]; do
    if [ -n "${MEMO[$p]:-}" ]; then r="${MEMO[$p]}"; break; fi
    if [ "$p" = "$SELFTOP" ]; then r=own; break; fi
    case "$ANCS" in *" $p "*) if [ -n "$prev" ] && isshell "$prev"; then r="$p"; else r="-"; fi; break ;; esac
    path="$path $p"; prev="$p"; parent "$p"; p="$R"; i=$((i + 1))
  done
  [ -n "$r" ] || r="."
  for q in $path; do MEMO[q]="$r"; done
  R="$r"
}
# envmatch <pid>: Linux, a detached process whose environment names this run's session or a live anchor
envmatch() {
  local e f="/proc/$1/environ"
  [ -r "$f" ] || return 1
  while IFS= read -r -d '' e; do
    case "$e" in
      CLAUDE_CODE_SESSION_ID=*) case "$SIDS" in *" ${e#*=} "*) return 0 ;; esac ;;
      CLAUDE_PID=*) case "$ANCS" in *" ${e#*=} "*) return 0 ;; esac ;;
    esac
  done 2>/dev/null < "$f"
  return 1
}
CL=""; partial=0; t0=$SECONDS
for p in $PIDS; do
  [ "${EP[$p]}" -ge "$since" ] || continue   # older than the run: never the run's (and most of the list)
  case "${AR[$p]}" in *"<defunct>"*) continue ;; esac
  classify "$p"
  case "$R" in
    own|-) continue ;;
    .) [ "$linux" = 1 ] || continue
       [ $((SECONDS - t0)) -le 2 ] || { partial=1; continue; }
       envmatch "$p" || continue
       CAND[p]=2 ;;
    *) [ "${EP[$p]}" -ge "${AS[$R]}" ] || continue
       CAND[p]=1 ;;
  esac
  CL="$CL $p"
done
for p in $CL; do HASC[${PP[$p]}]=1; done
LIST=""; nl_=0
for p in $CL; do
  top=""; parent "$p"; q="$R"; i=0
  while [ -n "$q" ] && [ -n "${CAND[$q]:-}" ] && [ "$i" -lt 64 ]; do isshell "$q" || top="$q"; parent "$q"; q="$R"; i=$((i + 1)); done
  if [ -n "$top" ]; then NCH[top]=$(( ${NCH[$top]:-0} + 1 )); continue; fi
  if isshell "$p" && [ -n "${HASC[$p]:-}" ]; then continue; fi
  LIST="$LIST $p"; nl_=$((nl_ + 1))
done
note=""; [ "$linux" = 1 ] || note=" $L_detached"
[ "$partial" = 1 ] && note="$note $L_partial"
if [ -z "$LIST" ]; then printf '%s%s\n' "$L_none" "$note"; exit 0; fi

# shellcheck disable=SC2086  # LIST holds PIDs (digits) only
set -- $LIST
masked="$(i=0; for p; do i=$((i + 1)); [ "$i" -le 20 ] && printf '%s\n' "${AR[$p]:-${NM[$p]}}"; done | maskcl)"
printf '%s\n\n' "$L_head"
i=0
while IFS= read -r m; do
  i=$((i + 1)); [ "$i" -le $# ] || break; p="${!i}"
  [ "${#m}" -le 100 ] || m="${m:0:100}…"
  m="${m//\`/\'}"
  extra=""
  # shellcheck disable=SC2059  # the format is a label above
  [ -n "${NCH[$p]:-}" ] && { printf -v extra "$L_kids" "${NCH[$p]}"; extra=" ($extra)"; }
  [ "${CAND[$p]}" = 2 ] && extra="$extra ($L_orphan)"
  k="${KY[$p]}"
  if [ "$win" = 1 ] && isnum "$k"; then
    stop="$L_stop: \`powershell.exe -NoProfile -Command 'Get-Process -Id $p -ErrorAction SilentlyContinue | Where-Object { ([DateTimeOffset]\$_.StartTime).ToUnixTimeSeconds() -eq $k } | Stop-Process'\`"
  elif [ "$win" = 0 ] && case "$k" in ''|*[!A-Za-z0-9:\ ]*) false ;; esac; then
    stop="$L_stop: \`LC_ALL=C ps -p $p -o lstart= | grep -qF '$k' && kill $p\`"
  else stop="$L_hand"; fi
  printf -- '- PID `%s` · %s %s · `%s`%s · %s\n' "$p" "$L_started" "$(fmt "${EP[$p]}" '%Y-%m-%d %H:%M:%S')" "$m" "$extra" "$stop"
done <<< "$masked"
# shellcheck disable=SC2059
[ "$nl_" -gt 20 ] && printf -- "- $L_more\n" $((nl_ - 20))
[ -n "$note" ] && printf '\n%s\n' "${note# }"
exit 0
