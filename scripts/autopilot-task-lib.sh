# claude-code-autopilot v2.3.0 — shared reading of task.md for task mode. SOURCED by autopilot-task-stop.sh (Stop hook),
# shellcheck shell=bash
# autopilot-task-gate.sh (PreToolUse gate), autopilot-task-report.sh and autopilot-task-start.sh, so all of them read the
# budget the same way. Builtins only; bash 3.2+.
# tk_read <task.md> sets: t_goal, t_status (running|waiting|blocked|done|stopped|unknown, "" when absent; case-insensitive),
# t_bud (the FIRST budget= line), t_started (the first started= line, unchecked), t_open (open "- [ ]" items under the
# Checklist/Plan heading only), t_strict (1 when the goal names credentials: password, login, token, пароль, ...),
# t_tmax (seconds, default 1800), t_smax (arm actions, default 200), t_lmax (percent of the 5-hour window, default 10);
# t_bt t_bs t_bl are 1 when task.md set that budget value itself (not the default).
# Header keys (goal=, status=, budget=, started=) count only before the first Markdown heading, first occurrence wins:
# text further down (findings, copied page text) cannot change them. A zero or malformed budget value means the default.
cr="${cr:-$'\r'}"; bom="${bom:-$'\xef\xbb\xbf'}"
tk_digits() { R="${1//[!0-9]/}"; R="${R:0:12}"; if [ -n "$R" ]; then R="${R#"${R%%[!0]*}"}"; R="${R:-0}"; fi; }
# tk_strict_of <goal text> -> R=1 when the goal hands over credentials (the same words for the start helper and the hooks).
# Anywhere in a word: password passwd passphrase passwort kennwort contraseña/contrasena login logon token credential
# secret парол логин токен учётн/учетн. Whole words (punctuation and spaces separate): log in, log on, sign in, signin,
# pass, pwd, pw, pin, api key, apikey, 2fa, mfa, otp, totp, one time code / one-time code, code (with a 4+ digit run
# anywhere), auth code, mot de passe, mdp, clave, senha, код, вход,
# войди, войти, авторизуйся, пин, пинкод, пин-код. Strict can also be asked for explicitly (strict=1, /autopilot:task --strict).
tk_strict_of() {
  local s=" $1 " w
  R=0
  shopt -s nocasematch
  case "$1" in
    *password*|*passwd*|*passphrase*|*passwort*|*kennwort*|*contraseña*|*contraseÑa*|*contrasena*|*login*|*logon*|*token*|*credential*|*secret*|*парол*|*Парол*|*ПАРОЛ*|*логин*|*Логин*|*ЛОГИН*|*токен*|*Токен*|*ТОКЕН*|*учётн*|*учетн*|*Учётн*|*Учетн*|*УЧЁТН*|*УЧЕТН*) R=1 ;;
  esac
  if [ "$R" = 0 ]; then
    s="${s//[[:punct:][:space:]]/ }"; while :; do case "$s" in *"  "*) s="${s//  / }" ;; *) break ;; esac; done
    for w in " log in " " log on " " sign in " " signin " " pass " " pwd " " pin " " api key " " apikey " " 2fa " " mfa " \
             " otp " " totp " " one time code " " auth code " " pw " " mdp " " mot de passe " " clave " " senha " " код " " Код " " КОД " " вход " " Вход " " ВХОД " " войди " " Войди " \
             " войти " " Войти " " авторизуйся " " Авторизуйся " " пин " " Пин " " ПИН " " пинкод " " Пинкод " " пин код " " Пин код "; do
      case "$s" in *"$w"*) R=1; break ;; esac
    done
    if [ "$R" = 0 ]; then case "$s" in *" code "*[0-9][0-9][0-9][0-9]*|*[0-9][0-9][0-9][0-9]*" code "*) R=1 ;; esac; fi
  fi
  shopt -u nocasematch
}
# tk_pathok <decoded path>: 0 for a local path only — relative, X:/... or /... — never a network or device path (//host,
# \\host, \\?\UNC, \\.\, //?/) or a URL (file:, x://): checked BEFORE any filesystem call, because even a stat of
# //host/share reaches that host (DNS, SMB with the user's NTLM hash) and can outlast the hook's timeout.
tk_pathok() {
  local p="${1//\\//}"
  case "$p" in //*|*://*|[Ff][Ii][Ll][Ee]:*|*[[:cntrl:]]*) return 1 ;; [A-Za-z]:/*) case "${p:2}" in *:*) return 1 ;; esac; return 0 ;; *:*) return 1 ;; esac
  return 0
}
# tk_helper_cmd <decoded shell command> -> R: start | report, and 0, when the command is EXACTLY one task helper in the form
# the task skill emits — bash <helper> <root> [args]: no other command, no control character, no escape, no expansion —
# naming THIS plugin's own helper (a sibling of this library) or "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-task-<x>.sh";
# start takes nonce= until= time= steps= limit= strict=1 goal='...', report takes --force. R="" and 1 otherwise. Used by
# the task gate (the only shell commands of a task; a restart also needs the start token) and by the taint guard (it does
# not ask about them during the caller's own task).
# shellcheck disable=SC2016  # a literal ${CLAUDE_PLUGIN_ROOT} and $ inside the patterns
tk_helper_cmd() {
  local cm="$1" bre sq_ dq bare hp sre rre
  R=""
  case "$cm" in ''|*[[:cntrl:]]*) return 1 ;; esac
  bre='\\([^A-Za-z0-9_.~-]|$)'; [[ $cm =~ $bre ]] && return 1   # a backslash only as a Windows path separator
  sq_="'[^']*'"; dq='"[^"$`]*"'; bare='[A-Za-z0-9_./:~\\-]+'
  hp='("\$\{CLAUDE_PLUGIN_ROOT\}/scripts/autopilot-task-(start|report)\.sh"|"[^"$`]*[/\\]autopilot-task-(start|report)\.sh"|'"'"'[^'"'"']*[/\\]autopilot-task-(start|report)\.sh'"'"'|[A-Za-z0-9_./:~\\-]*[/\\]autopilot-task-(start|report)\.sh)'
  sre="^[[:space:]]*bash[[:space:]]+${hp}[[:space:]]+($sq_|$dq|$bare)(([[:space:]]+(nonce=[A-Za-z0-9_-]+|until=[0-9]+|time=[0-9]+[smhSMH]?|steps=[0-9]+|limit=[0-9]+%?|strict=1|goal=$sq_))*)[[:space:]]*\$"
  rre="^[[:space:]]*bash[[:space:]]+${hp}[[:space:]]+($sq_|$dq|$bare)([[:space:]]+--force)?[[:space:]]*\$"
  if [[ $cm =~ $sre ]] && tk_helper_is "${BASH_REMATCH[1]}" start; then R=start; return 0; fi
  if [[ $cm =~ $rre ]] && tk_helper_is "${BASH_REMATCH[1]}" report; then R=report; return 0; fi
  return 1
}
# shellcheck disable=SC2016  # a literal ${CLAUDE_PLUGIN_ROOT} in the pattern
tk_helper_is() {   # tk_helper_is <quoted path as written> <start|report>: this plugin's own helper of that name
  local hp="$1"; hp="${hp#[\"\']}"; hp="${hp%[\"\']}"; hp="${hp//\\//}"
  case "$hp" in '${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-task-'"$2"'.sh') return 0 ;; */autopilot-task-"$2".sh) ;; *) return 1 ;; esac
  tk_pathok "$hp" || return 1
  [ -f "$hp" ] && [ "$hp" -ef "${BASH_SOURCE[0]%/*}/autopilot-task-$2.sh" ]
}
# tk_secs <30m|2h|90s|45> -> R: seconds ("" when not a positive number; a bare number is minutes)
tk_secs() {
  local w="$1"; tk_digits "$w"; [ -n "$R" ] && [ "$R" -gt 0 ] || { R=""; return 0; }
  case "$w" in *[hH]*) R=$((R * 3600)) ;; *[sS]*) ;; *) R=$((R * 60)) ;; esac
}
tk_read() {
  local f="$1" ln i=0 hdr=1 sec="" t w gs=0 ss=0 bs=0 st=0
  t_goal=""; t_status=""; t_bud=""; t_started=""; t_open=0; t_strict=0; t_tmax=1800; t_smax=200; t_lmax=10; t_bt=0; t_bs=0; t_bl=0
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while [ "$i" -lt 400 ] && { IFS= read -r -n 1024 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
      case "$ln" in
        '#'*) hdr=0; t="${ln#"${ln%%[!#]*}"}"; t="${t#"${t%%[![:space:]]*}"}"; sec=""
              shopt -s nocasematch
              case "$t" in checklist*|plan*|Чеклист*|чеклист*|План*|план*) sec=check ;; esac
              shopt -u nocasematch; continue ;;
      esac
      if [ "$hdr" = 1 ]; then
        case "$ln" in
          goal=*)    [ "$gs" = 0 ] && { t_goal="${ln#goal=}"; gs=1; } ;;
          status=*)  [ "$ss" = 0 ] && { t_status="${ln#status=}"; ss=1; } ;;
          budget=*)  [ "$bs" = 0 ] && { t_bud="${ln#budget=}"; bs=1; } ;;
          started=*) [ "$st" = 0 ] && { t_started="${ln#started=}"; st=1; } ;;
        esac
      elif [ "$sec" = check ]; then
        t="${ln#"${ln%%[![:space:]]*}"}"
        case "$t" in '- [ ]'*|'* [ ]'*) t_open=$((t_open + 1)) ;; esac
      fi
    done < "$f"
  fi
  t="${t_status%%#*}"; t="${t//[[:space:]]/}"
  shopt -s nocasematch
  case "$t" in
    '') t_status="" ;;
    running) t_status=running ;; waiting) t_status=waiting ;; blocked) t_status=blocked ;; done) t_status=done ;; stopped) t_status=stopped ;;
    *) t_status=unknown ;;
  esac
  shopt -u nocasematch
  tk_strict_of "$t_goal"; t_strict="$R"
  for w in ${t_bud//,/ }; do
    case "$w" in
      time=*)  tk_secs "${w#time=}"; [ -n "$R" ] && { t_tmax="$R"; t_bt=1; } ;;
      steps=*) tk_digits "${w#steps=}"; [ -n "$R" ] && [ "$R" -gt 0 ] && { t_smax="$R"; t_bs=1; } ;;
      limit=*) tk_digits "${w#limit=}"; [ -n "$R" ] && [ "$R" -gt 0 ] && { t_lmax="$R"; t_bl=1; } ;;
    esac
  done
  return 0
}
# tk_snap <state dir> [create]: strict and the budget are fixed when the task starts: autopilot-task-start.sh writes the
# hook-owned task-snap from its own arguments and the goal text. Afterwards task.md can only make them stricter: strict is
# the snapshot's OR task.md's, each budget the smaller of the snapshot's and a value task.md sets itself. Without a valid
# snapshot the values of tk_read stand; with "create" (the Stop hook only) a missing snapshot is written from task.md, but
# only when task.md has a goal — never from an empty or missing task.md.
tk_snap() {
  local f="$1/task-snap" ln i=0 a="" b="" c="" e=""
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    while [ "$i" -lt 8 ] && { IFS= read -r -n 64 ln || [ -n "$ln" ]; }; do
      i=$((i + 1)); ln="${ln%"$cr"}"
      case "$ln" in strict=*) a="${ln#strict=}" ;; time=*) b="${ln#time=}" ;; steps=*) c="${ln#steps=}" ;; limit=*) e="${ln#limit=}" ;; esac
    done < "$f"
    case "$a" in 0|1) tk_digits "$b"; b="$R"; tk_digits "$c"; c="$R"; tk_digits "$e"; e="$R"
      if [ -n "$b" ] && [ -n "$c" ] && [ -n "$e" ] && [ "$b" -gt 0 ] && [ "$c" -gt 0 ] && [ "$e" -gt 0 ]; then
        [ "$a" = 1 ] && t_strict=1
        { [ "$t_bt" = 1 ] && [ "$t_tmax" -lt "$b" ]; } || t_tmax="$b"
        { [ "$t_bs" = 1 ] && [ "$t_smax" -lt "$c" ]; } || t_smax="$c"
        { [ "$t_bl" = 1 ] && [ "$t_lmax" -lt "$e" ]; } || t_lmax="$e"
        return 0
      fi ;;
    esac
  fi
  [ "${2:-}" = create ] && [ -n "$t_goal" ] || return 0
  [ -L "$f" ] && rm -f "$f"
  printf 'strict=%s\ntime=%s\nsteps=%s\nlimit=%s\n' "$t_strict" "$t_tmax" "$t_smax" "$t_lmax" > "$f" 2>/dev/null
  return 0
}
