#!/usr/bin/env bash
# claude-code-autopilot — permissions profile (issue #120): the user decides once what a run may do, then the run stops
# asking for it. https://github.com/Vobank/claude-code-autopilot
#
# Why: Autopilot exists to work alone, yet a run still stopped on Claude Code's own permission prompts (a test command
# it had not run before, a new website, an install) and waited for a user who had walked away; a headless run (-p) was
# denied the call. Now the user grants capabilities per project once, and a PermissionRequest hook approves what falls
# inside them.
#
# The profile lives in the config folder, never in the project, so a cloned repository cannot plant one:
#   <config>/autopilot-permits-<key>.conf    <config> = $CLAUDE_CONFIG_DIR or ~/.claude; <key> = FNV-1a 32 (8 hex digits)
#                                            of the normalised project root, the same in the panel (panel/hooks/parse.ts)
# key=value lines, the first of a key wins, anything else is ignored:
#   root=<normalised root>  (must match: a profile is never applied to another folder)
#   preset=careful|normal|full|off|custom   edit= tests= install= git= shell= on|off   web=off|list|all
#   domains=a.com,*.b.org (web=list; empty = the built-in list of docs and code hosts)   mcp=server,server
#   outside=ask|skip        (a request outside the profile: Claude Code asks as usual, or it is refused with a note)
# Written only by the user's own channels: the start question (AskUserQuestion, its answers come from Claude Code),
# the user's /autopilot:permissions prompt, and the panel's gear. The model never writes it.
#
# Modes:
#   decide       PermissionRequest. Only while this session owns the run in this project (the flag's session=) and the
#                profile exists for this root, and never while the session is tainted (autopilot-taint.sh: untrusted
#                content read since the user's last message). Inside the profile: {"behavior":"allow"} and one line in
#                .claude/autopilot/permits.jsonl. Outside: nothing (Claude Code asks; a -p run denies), or, with
#                outside=skip, a deny whose message sends the request to "Waiting for you".
#   prompt       UserPromptSubmit: "/autopilot:permissions <careful|normal|full|off|key=value ...>" typed by the user
#                writes the profile; with no argument it only reports it. A scheduler fire (a "source" field) is ignored.
#   askcheck      PreToolUse on AskUserQuestion: the permissions question may not arrive with answers already filled in.
#   answers     PostToolUse on AskUserQuestion: the user's answers to the permissions question write the profile.
#   show <root>  print the profile in words, or "permissions: none".   path <root>  print the profile's path.
#
# Capabilities (Bash: every simple command of the line must pass; pipes only into passive readers):
#   edit     Write/Edit/MultiEdit/NotebookEdit of a file inside the project, not one of Claude Code's protected paths
#            (.git .claude .vscode .idea .husky .cargo .yarn .mvn .devcontainer, .npmrc, .pre-commit-config.yaml, ...),
#            not .github, CLAUDE.md, .mcp.json or a secret file, no symbolic link on the way; and the run's own log
#            (.claude/autopilot/log.md, archive.md, task.md), which Claude Code would otherwise ask about every time.
#   tests    known test, lint, type-check and build commands (npm/pnpm/yarn/bun scripts named test, lint, build, check,
#            typecheck, ...; pytest; go test/build/vet; cargo test/build/check/clippy; make test/check/lint/build/all;
#            mvn, gradle, dotnet, deno; tsc, eslint, prettier, shellcheck; bash tests/*.sh).
#   install  project-local package installs (npm i, pnpm add, pip install, uv, poetry, cargo add, go get, ...), never -g.
#   git      status/diff/log/show and other reads, add <paths>, commit -m, switch/checkout -b/branch <name>.
#   shell    any other command, minus the hard limits.
#   web      WebFetch/WebSearch: all sites, or the listed domains; never an IP, localhost or a URL with credentials or a
#            long encoded run (a classic way to smuggle data out in a query).
#   mcp      tools of the listed MCP servers; never a server that drives a browser, a desktop or a computer.
# Hard limits, never approved whatever the profile says (they take the normal way): sudo and other elevation, eval,
# exec, source, inline interpreter code (bash -c, python -c, node -e, ...), backticks and $( ), process substitution,
# heredocs, backslashes, redirection into files, background &, subshells and groups, ssh/scp/rsync/nc, gh, git push and
# git config, any publish or deploy (npm publish, docker, kubectl, terraform, ...), system changes (systemctl, crontab,
# schtasks, reg, mkfs, dd, mount, shutdown, ...), and any word naming .claude, .git internals, ~/.ssh, cloud credentials,
# shell profiles, /etc or a secret file. PowerShell commands are never approved here.
# Deny rules, the flag guard's tripwire and the taint guard still apply: a PreToolUse deny comes first, and a
# PermissionRequest hook cannot approve what a deny rule refuses.
# An accident and prompt-injection limiter, NOT a sandbox: "tests" run whatever the project's test scripts say, and the
# model can edit those scripts when edits are allowed. Never executes its input, never touches the network.
# Always exits 0; prints valid JSON or nothing. Compat: bash 3.2+ (macOS), Git Bash on Windows; bytewise (LC_ALL=C).

LC_ALL=C
set -f   # words are never file name patterns here (domains=*.example.com, rm '*')
mode="${1:-}"
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; cfg="${cfg//\\//}"
cr=$'\r'; nl=$'\n'; tab=$'\t'; bom=$'\xef\xbb\xbf'; bs='\'; q='"'; sq="'"
UP=ABCDEFGHIJKLMNOPQRSTUVWXYZ; LO=abcdefghijklmnopqrstuvwxyz
DOMAINS_DEFAULT='github.com,*.github.com,*.githubusercontent.com,gitlab.com,bitbucket.org,stackoverflow.com,*.stackexchange.com,developer.mozilla.org,docs.python.org,pypi.org,npmjs.com,*.npmjs.com,pkg.go.dev,go.dev,crates.io,docs.rs,learn.microsoft.com,code.claude.com,docs.claude.com'
Q1='Autopilot permissions: what may it do in this project without asking you?'
Q2='Autopilot permissions: which websites may it open without asking?'
Q3='Autopilot permissions: when it needs something you did not allow?'
D1='Create and change files in this project (never .git, .claude or secrets)'
D2='Known test, lint and build commands: npm test, pytest, cargo test, make test, ...'
D3='Project-local installs (npm i, pip install, ...), never global ones'
D4='git add <files> and git commit; pushing stays your step'
D5='Ask before every website'
D6='GitHub, documentation sites, package registries'
D7='Any public site (pages can carry hostile instructions)'
D8='Claude Code asks you, as it does today'
D9='Refused; noted under Waiting for you; the work goes on'

# shellcheck disable=SC2034  # x only receives what is read through
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 262144 x; do :; done; else cat >/dev/null 2>&1; fi; } 2>/dev/null
readin() {   # input: at most 256 KiB of stdin; big=1 when there was more (then nothing is ever approved)
  input=""; big=0
  [ -t 0 ] && return 0
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then IFS= read -r -N 262144 input && { big=1; drain; }
  else IFS= read -r -d '' -n 262144 input && { big=1; drain; }; fi
  return 0
} 2>/dev/null

lower() {   # L: $1 with A-Z lowered (ASCII only, no fork)
  local s="$1" o="" c t i
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in [A-Z]) t="${UP%%"$c"*}"; c="${LO:${#t}:1}" ;; esac
    o+="$c"
  done
  L="$o"
}
normroot() {   # R: a root as the profile names it: / only, no doubled or trailing /, /c/ and /cygdrive/c/ as c:/, and a
  local r="${1//\\//}"   # drive-letter path lowered whole (Windows paths ignore case; the panel does the same)
  while [[ $r == *//* ]]; do r="${r//\/\///}"; done
  case "$r" in /cygdrive/[A-Za-z]/*) r="${r#/cygdrive/}"; r="${r:0:1}:${r:1}" ;; /[A-Za-z]/*) r="${r:1:1}:${r:2}" ;; esac
  [ "${#r}" -gt 1 ] && r="${r%/}"
  case "$r" in [A-Za-z]:*) lower "$r"; r="$L" ;; esac
  R="$r"
}
fnv() {   # F: FNV-1a 32 of the bytes of $1 as 8 hex digits
  local s="$1" h=2166136261 i b
  for ((i = 0; i < ${#s}; i++)); do
    printf -v b '%d' "'${s:i:1}"; b=$(( (b + 256) % 256 ))
    h=$(( ((h ^ b) * 16777619) & 0xffffffff ))
  done
  printf -v F '%08x' "$h"
}
profpath() { normroot "$1"; NR="$R"; fnv "$NR"; PF="$cfg/autopilot-permits-$F.conf"; }

onoff() { case "$1" in on|yes|true|1) R=on ;; off|no|false|0) R=off ;; *) R="" ;; esac; }
cleanlist() {   # R: the comma list $1 keeping only entries that match the pattern $2 (lowered), without duplicates
  local IFS=, e out="" re="$2"
  for e in $1; do
    e="${e//[ $tab]/}"; lower "$e"; e="$L"
    [[ $e =~ $re ]] || continue
    case ",$out," in *",$e,"*) continue ;; esac
    out="${out:+$out,}$e"
  done
  R="$out"
}
DRE='^(\*\.)?[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'
MRE='^[a-z0-9][a-z0-9_.-]{0,63}$'
preset() {   # sets the p_ capability variables to a preset
  p_preset="$1"; p_edit=on; p_tests=off; p_install=off; p_git=off; p_shell=off; p_web=off; p_outside=ask
  case "$1" in
    off) p_edit=off ;;
    normal) p_tests=on; p_git=on; p_web=list ;;
    full) p_tests=on; p_git=on; p_install=on; p_shell=on; p_web=all; p_outside=skip ;;
  esac
}
readprof() {   # reads $PF into the p_ variables; fails when absent, not a regular file, or written for another root
  local l k v seen=" " n=0 root=""
  { [ -f "$PF" ] && [ ! -L "$PF" ]; } || return 1
  preset careful; p_preset=custom; p_domains=""; p_mcp=""
  while IFS= read -r -n 4096 l || [ -n "$l" ]; do
    n=$((n + 1)); [ "$n" -le 64 ] || break
    l="${l#"$bom"}"; l="${l%"$cr"}"
    case "$l" in *=*) ;; *) continue ;; esac
    k="${l%%=*}"; v="${l#*=}"
    case "$seen" in *" $k "*) continue ;; esac; seen="$seen$k "
    case "$k" in
      root) root="$v" ;;
      preset) case "$v" in careful|normal|full|off|custom) p_preset="$v" ;; esac ;;
      edit) onoff "$v"; p_edit="${R:-off}" ;;
      tests) onoff "$v"; p_tests="${R:-off}" ;;
      install) onoff "$v"; p_install="${R:-off}" ;;
      git) onoff "$v"; p_git="${R:-off}" ;;
      shell) onoff "$v"; p_shell="${R:-off}" ;;
      web) case "$v" in off|list|all) p_web="$v" ;; *) p_web=off ;; esac ;;
      outside) case "$v" in skip) p_outside=skip ;; *) p_outside=ask ;; esac ;;
      domains) cleanlist "$v" "$DRE"; p_domains="$R" ;;
      mcp) cleanlist "$v" "$MRE"; p_mcp="$R" ;;
    esac
  done < "$PF"
  normroot "$root"; [ -n "$root" ] && [ "$R" = "$NR" ]
}
profsummary() {   # S: the profile in a few words
  local w="off" d
  case "$p_web" in all) w="all sites" ;; list) d="${p_domains:-$DOMAINS_DEFAULT}"; w="listed sites (${d//,/, })" ;; esac
  S="preset $p_preset; edit project files: $p_edit; tests and builds: $p_tests; install packages: $p_install; git commits: $p_git; any other command: $p_shell; websites: $w; MCP servers: ${p_mcp:-none}; anything else: $([ "$p_outside" = skip ] && echo 'skip it and note it under Waiting for you' || echo 'ask the user')"
}
writeprof() {   # writes the p_ variables to $PF (atomically; a link at $PF is replaced, never followed)
  local tmp="$PF.tmp.$$"
  if [ -e "$PF" ] && [ ! -f "$PF" ] && [ ! -L "$PF" ]; then return 1; fi   # a folder or a device there: refuse
  NR="${NR//[$nl$cr]/}"
  [ -d "$cfg" ] || mkdir -p "$cfg" 2>/dev/null || return 1
  printf '# Autopilot permissions (issue #120). Change them with /autopilot:permissions or the panel'"'"'s gear.\nroot=%s\npreset=%s\nedit=%s\ntests=%s\ninstall=%s\ngit=%s\nshell=%s\nweb=%s\ndomains=%s\nmcp=%s\noutside=%s\n' \
    "$NR" "$p_preset" "$p_edit" "$p_tests" "$p_install" "$p_git" "$p_shell" "$p_web" "$p_domains" "$p_mcp" "$p_outside" > "$tmp" 2>/dev/null \
    && mv -f "$tmp" "$PF" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; return 1; }
}
jesc() {   # E: $1 as JSON string content (\ " and control characters), at most $2 bytes of it
  local s="${1:0:${2:-2000}}"
  s="${s//"$bs"/$bs$bs}"; s="${s//"$q"/$bs$q}"; s="${s//$nl/${bs}n}"; s="${s//$cr/ }"; s="${s//$tab/ }"
  s="${s//[$'\001'-$'\037']/ }"
  E="$s"
}
ctx() {   # ctx <event> <text for the model> [<text shown to the user as it is>]
  local m; jesc "$2" 6000; m="$E"
  if [ -n "${3:-}" ]; then jesc "$3" 1500; printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"%s","additionalContext":"%s"}}\n' "$E" "$1" "$m"
  else printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"%s"}}\n' "$1" "$m"; fi
}
jkey() {   # V: the decoded JSON string value of key $1 in $input; fails when absent, repeated, or not plainly decodable
  local k="\"$1\"" re t mode="${2:-}"
  t="${input//"$k"/}"; [ $(( (${#input} - ${#t}) / ${#k} )) -eq 1 ] || return 1
  re="\"$1\"[[:space:]]*:[[:space:]]*\"(([^\"\\\\]|\\\\.)*)\""
  [[ $input =~ $re ]] || return 1
  jdec "${BASH_REMATCH[1]}" "$mode"
}
jdec() {   # V: a JSON string body decoded; strict: fails on \u \b \f \r escapes; jdec <body> lenient: those become ?
  local s="$1" ph=$'\034' sl=/   # patterns are quoted variables ("$bs"): bash 3.2 and 5.2 read backslashes alike then
  s="${s//"$bs$bs"/$ph}"
  case "$s" in *"$bs"u*|*"$bs"b*|*"$bs"f*|*"$bs"r*)
    [ "${2:-}" = lenient ] || return 1
    while [[ $s == *"$bs"u* ]]; do s="${s/"$bs"u????/?}"; [[ $s == *"$bs"u ]] && s="${s%"$bs"u}?"; done
    s="${s//"$bs"b/?}"; s="${s//"$bs"f/?}"; s="${s//"$bs"r/ }" ;;
  esac
  s="${s//"$bs$q"/$q}"; s="${s//"$bs$sl"/$sl}"; s="${s//"$bs"n/$nl}"; s="${s//"$bs"t/$tab}"
  case "$s" in *"$bs"*) return 1 ;; esac
  V="${s//$ph/$bs}"
}
sessid() { local re='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]{1,128})"'; sid=""; [[ ${input:0:8192} =~ $re ]] && sid="${BASH_REMATCH[1]}"; }
projroot() { root="${CLAUDE_PROJECT_DIR:-$PWD}"; root="${root//\\//}"; [ "${#root}" -gt 1 ] && root="${root%/}"; }

# ------------------------------------------------------------------------------------------------ show / path
case "$mode" in
  show|path)
    [ -n "${2:-}" ] || { echo "usage: autopilot-permit.sh $mode '<project root>'" >&2; exit 0; }
    profpath "$2"
    if [ "$mode" = path ]; then printf '%s\n' "$PF"; exit 0; fi
    if readprof; then profsummary; printf 'permissions: %s\n' "$S"; else printf 'permissions: none\n'; fi
    exit 0 ;;
esac

# ------------------------------------------------------------------------------------------------ prompt
applyargs() {   # applies the words of $1 (a preset or key=value) onto the p_ variables; U: what was not understood
  local w k v IFS="$IFS,"
  U=""
  for w in $1; do
    lower "$w"; w="$L"
    case "$w" in
      careful|осторожно) preset careful ;;
      normal|обычно|default) preset normal ;;
      full|полное|trust|доверие) preset full ;;
      *=*)
        k="${w%%=*}"; v="${w#*=}"; p_preset=custom
        case "$k" in
          edit|tests|install|git|shell) onoff "$v"; if [ -n "$R" ]; then eval "p_$k=\$R"; else U="$U $w"; fi ;;
          web) case "$v" in off|list|all) p_web="$v" ;; *) U="$U $w" ;; esac ;;
          outside) case "$v" in ask|skip) p_outside="$v" ;; *) U="$U $w" ;; esac ;;
          *) U="$U $w" ;;
        esac ;;
      *) U="$U $w" ;;
    esac
  done
}
if [ "$mode" = prompt ]; then
  readin; [ "$big" = 0 ] || exit 0
  case "$input" in *autopilot:permissions*) ;; *) exit 0 ;; esac   # the hot path: every prompt of every session
  # Not the user's (as autopilot-start-intent.sh decides): a scheduler fire (a "source" field), a subagent's report, a
  # background-task notification, another session's message. Any of them can quote the command; only the user grants.
  re='"source"[[:space:]]*:'; [[ $input =~ $re ]] && exit 0
  case "$input" in *'<agent-message'*|*'<task-notification'*|*'"prompt":"Another Claude session'*|*'[SYSTEM NOTIFICATION'*) exit 0 ;; esac
  jkey prompt lenient || exit 0
  p="$V"; p="${p#"${p%%[![:space:]]*}"}"; args=""
  re='^/autopilot:permissions([ '"$tab"']+([^'"$nl"']*))?([[:space:]]|$)'
  re2='^(<command-message>[^<]*</command-message>[[:space:]]*)?<command-name>/?autopilot:permissions</command-name>'
  if [[ $p =~ $re ]]; then args="${BASH_REMATCH[2]}"
  elif [[ $p =~ $re2 ]]; then
    args=""; re3='<command-args>([^<]*)</command-args>'; [[ $p =~ $re3 ]] && args="${BASH_REMATCH[1]}"
  else exit 0; fi
  args="${args:0:600}"; args="${args//$cr/ }"   # values are checked one by one below: nothing raw reaches the file
  projroot; profpath "$root"
  had=0; if readprof; then had=1; else preset careful; p_preset=custom; p_domains=""; p_mcp=""; fi
  # domains= and mcp= keep their case-free list syntax; take them before the word loop
  dl=""; ml=""; rest=""
  for w in $args; do
    case "$w" in domains=*) dl="${w#domains=}"; set_d=1 ;; mcp=*) ml="${w#mcp=}"; set_m=1 ;; *) rest="$rest $w" ;; esac
  done
  lower "$rest"; words="$L"
  case " $words " in
    *" off "*|*" reset "*|*" выкл "*)
      if [ "$had" = 1 ]; then rm -f "$PF" 2>/dev/null; fi
      ctx UserPromptSubmit "[autopilot permissions] The user switched the permissions profile off for $NR: every permission prompt goes to the user again. Tell them in one line."
      exit 0 ;;
  esac
  if [ -z "${args//[[:space:]]/}" ]; then
    if [ "$had" = 1 ]; then profsummary; m="current profile for $NR: $S"; else m="no profile for $NR yet: Claude Code asks for each permission as usual"; fi
    ctx UserPromptSubmit "[autopilot permissions] Nothing changed; $m. Show it to the user as a short list in their language, and say how to change it: /autopilot:permissions careful|normal|full|off, or key=value (edit, tests, install, git, shell: on|off; web=off|list|all; domains=a.com,*.b.org; mcp=server,...; outside=ask|skip), or the gear in the Autopilot panel."
    exit 0
  fi
  applyargs "$words"
  if [ -n "$U" ]; then
    ctx UserPromptSubmit "[autopilot permissions] Nothing changed: not understood:$U. Show the user how to write it: /autopilot:permissions careful|normal|full|off, or key=value (edit, tests, install, git, shell: on|off; web=off|list|all; domains=a.com,*.b.org; mcp=server,...; outside=ask|skip)."
    exit 0
  fi
  [ -n "${set_d:-}" ] && { cleanlist "$dl" "$DRE"; p_domains="$R"; p_preset=custom; }
  [ -n "${set_m:-}" ] && { cleanlist "$ml" "$MRE"; p_mcp="$R"; p_preset=custom; }
  if writeprof; then
    profsummary; m="[autopilot permissions] Saved for $NR: $S."
    ctx UserPromptSubmit "$m Tell the user in one or two lines, in their language. Never edit the profile yourself." "Autopilot permissions saved: $S"
  else
    ctx UserPromptSubmit "[autopilot permissions] Could not write $PF: nothing changed. Tell the user."
  fi
  exit 0
fi

# ------------------------------------------------------------------------------------------------ askcheck / answers
if [ "$mode" = askcheck ] || [ "$mode" = answers ]; then
  readin; [ "$big" = 0 ] || exit 0
  case "$input" in *"Autopilot permissions:"*) ;; *) exit 0 ;; esac
  if [ "$mode" = askcheck ]; then
    deny() { jesc "Autopilot permissions: $1" 600; printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$E"; exit 0; }
    re='"answers"[[:space:]]*:'
    [[ $input =~ $re ]] && deny "ask the user this question without answers of your own; only the user chooses what Autopilot may do."
    # exactly the three questions of references/permissions.md, with their own words: what the user reads is what the
    # labels grant (a misleading description next to "Install packages" would grant an install the user did not mean)
    for d in "$D1" "$D2" "$D3" "$D4" "$D5" "$D6" "$D7" "$D8" "$D9"; do
      case "$input" in *"\"$d\""*) ;; *) deny "copy the three questions from references/permissions.md word for word (descriptions included), with nothing else in the call." ;; esac
    done
    t="${input//\"description\"/}"; [ $(( (${#input} - ${#t}) / 13 )) -eq 9 ] || deny "copy the three questions from references/permissions.md word for word, with nothing else in the call."
    t="${input//\"label\"/}"; [ $(( (${#input} - ${#t}) / 7 )) -eq 9 ] || deny "copy the three questions from references/permissions.md word for word, with nothing else in the call."
    exit 0
  fi
  # the answers map: "<question>": "<label>[, <label>...]" (never the "question": "<text>" pair of the questions list)
  ans() {   # A: ",label,label," answered to the question $1 (found as a key, literally: the text holds a ?)
    local rest="$input" re='^[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"' k="\"$1\"" n=0
    A=""
    while [[ $rest == *"$k"* ]] && [ "$n" -lt 8 ]; do
      n=$((n + 1)); rest="${rest#*"$k"}"
      if [[ $rest =~ $re ]]; then jdec "${BASH_REMATCH[1]}" || return 1; A=",$V,"; A="${A//, /,}"; return 0; fi
    done
    return 1
  }
  ans "$Q1" || exit 0
  a1="$A"; a2=""; a3=""; ans "$Q2" && a2="$A"; ans "$Q3" && a3="$A"
  projroot; profpath "$root"
  readprof || { preset careful; p_domains=""; p_mcp=""; }
  p_preset=custom; p_edit=off; p_tests=off; p_install=off; p_git=off
  case "$a1" in *",Edit project files,"*) p_edit=on ;; esac
  case "$a1" in *",Run tests and builds,"*) p_tests=on ;; esac
  case "$a1" in *",Install packages,"*) p_install=on ;; esac
  case "$a1" in *",Commit to git,"*) p_git=on ;; esac
  case "$a2" in *",All websites,"*) p_web=all ;; *",Docs and code hosts,"*) p_web=list ;; *",None,"*) p_web=off ;; esac
  case "$a3" in *",Skip it and note it,"*) p_outside=skip ;; *",Ask me,"*) p_outside=ask ;; esac
  if writeprof; then profsummary; ctx PostToolUse "[autopilot permissions] The user's answers are saved for $NR: $S. Confirm in one line and go on; never edit the profile yourself." "Autopilot permissions saved: $S. Change them with /autopilot:permissions or the gear in the Autopilot panel."
  else ctx PostToolUse "[autopilot permissions] Could not save the answers to $PF. Tell the user they can use /autopilot:permissions."; fi
  exit 0
fi

# ------------------------------------------------------------------------------------------------ decide
[ "$mode" = decide ] || { drain; exit 0; }
projroot; flag="$root/.claude/autopilot/on"
{ [ -f "$flag" ] && [ ! -L "$flag" ] && [ ! -L "$root/.claude" ] && [ ! -L "$root/.claude/autopilot" ]; } || { drain; exit 0; }
readin
sessid; [ -n "$sid" ] || exit 0
own=""; while IFS= read -r -n 256 l || [ -n "$l" ]; do l="${l#"$bom"}"; case "$l" in session=*) own="${l#session=}"; own="${own%"$cr"}"; break ;; esac; done < "$flag"
[ -n "$own" ] && [ "$own" = "$sid" ] || exit 0
profpath "$root"; readprof || exit 0
re='"tool_name"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_.:-]{1,200})"'; tool=""; [[ ${input:0:8192} =~ $re ]] && tool="${BASH_REMATCH[1]}"
[ -n "$tool" ] || exit 0
tainted=0; tf="$cfg/autopilot-taint/$sid"; [ -f "$tf" ] && tainted=1

allow() {   # allow <capability> <what>
  local log="$root/.claude/autopilot/permits.jsonl" at
  if [ -d "$root/.claude/autopilot" ] && [ ! -L "$log" ]; then
    at="${EPOCHSECONDS:-}"; [ -n "$at" ] || at="$(date +%s)"
    jesc "$2" 300
    printf '{"at":%s,"tool":"%s","by":"%s","what":"%s"}\n' "$at" "$tool" "$1" "$E" >> "$log" 2>/dev/null
  fi
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
  exit 0
}
outside() {   # outside <what>: nothing (Claude Code asks), or with outside=skip a deny for the tools this hook judges
  [ "$p_outside" = skip ] || exit 0
  local why="it is outside what the user allowed for this run"
  [ "$tainted" = 1 ] && why="this session read untrusted content since the user's last message, so nothing is approved automatically now"
  jesc "Autopilot permissions: not approved ($1): $why. Do not retry it or work around it; if the work needs it, add it under \"Waiting for you\" in the log and go on with other items." 1200
  printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"%s"}}}\n' "$E"
  exit 0
}

# a word naming a place no capability ever covers
SECRET_RE='(^|[/=:])(\.env(\.[^/]*)?|\.envrc|[^/]*\.(pem|key|p12|pfx|jks|keystore)|id_(rsa|dsa|ecdsa|ed25519)[^/]*|\.netrc|\.pgpass|\.npmrc|\.pypirc|credentials(\.json)?|authorized_keys|known_hosts)$'
TEMPLATE_RE='(^|[/=:])\.env\.(example|sample|template|dist|defaults?)$'
PLACE_RE='(^|[/=:])(\.claude|\.git|\.ssh|\.aws|\.azure|\.gnupg|\.kube|\.docker|gcloud)(/|$)'
FILE_RE='(^|[/=:])(\.bashrc|\.zshrc|\.zshenv|\.bash_profile|\.bash_login|\.profile|\.zprofile|\.gitconfig|claude\.md|\.mcp\.json|autopilot-permits-[^/]*|autopilot-taint)$'
sensitive() {   # the word $1 names a protected place: a .claude, .git, .ssh, cloud-credential folder, a shell profile,
  local w; lower "$1"; w="${L//\\//}"   # CLAUDE.md, .mcp.json, our own records, /etc, or a secret file
  case "$w" in /etc|/etc/*|[a-z]:/windows*) return 0 ;; esac
  [[ $w =~ $PLACE_RE ]] && return 0
  [[ $w =~ $FILE_RE ]] && return 0
  [[ $w =~ $TEMPLATE_RE ]] && return 1
  [[ $w =~ $SECRET_RE ]]
}
inproj() {   # the path $1 resolves lexically inside the project root, with no symbolic link on the way; P: its relative form
  local p="${1//\\//}" r="$root" lp lr part out="" IFS=/
  case "$p" in "~"*|-*|'') return 1 ;; esac
  case "$p" in /*|[A-Za-z]:/*) ;; *) p="${cwdin:-$root}/$p" ;; esac
  normroot "$p"; lp="$R"; normroot "$r"; lr="$R"
  case "$lp" in [a-z]:/*) lower "$lp"; lp="$L" ;; esac
  case "$lp" in "$lr"/*) ;; *) return 1 ;; esac
  for part in ${lp#"$lr"/}; do
    case "$part" in ''|.) continue ;; ..) return 1 ;; esac
    out="${out:+$out/}$part"
    [ -L "$root/$out" ] && return 1
  done
  [ -n "$out" ] || return 1
  P="$out"
}
cwdin=""; re='"cwd"[[:space:]]*:[[:space:]]*"([^"\\]*)"'; [[ ${input:0:8192} =~ $re ]] && cwdin="${BASH_REMATCH[1]}"

# --- file tools
case "$tool" in
  Write|Edit|MultiEdit|NotebookEdit)
    [ "$tainted" = 0 ] && [ "$big" = 0 ] || outside "$tool"
    if [ "$tool" = NotebookEdit ]; then jkey notebook_path || outside "$tool"; else jkey file_path || outside "$tool"; fi
    f="$V"
    [ "$p_edit" = on ] || outside "$tool $f"
    inproj "$f" || outside "$tool $f"
    lower "$P"; lp="/$L"
    # the run's own log (#93: Claude Code asks for every write under .claude, so a run stalled on its own memory)
    case "$lp" in /.claude/autopilot/log.md|/.claude/autopilot/archive.md|/.claude/autopilot/task.md) allow edit "$P" ;; esac
    # Claude Code's protected paths (they hold repository state, run code or configure tools) and CI: always the user's
    case "$lp" in
      */.git/*|*/.git|*/.claude/*|*/.claude|*/.github/*|*/.vscode/*|*/.idea/*|*/.devcontainer/*|*/.husky/*|*/.cargo/*|*/.yarn/*|*/.mvn/*|*/.config/git/*) outside "$tool $f" ;;
      */.gitmodules|*/.npmrc|*/.yarnrc|*/.yarnrc.yml|*/.pnp.cjs|*/.pnp.loader.mjs|*/.pnpmfile.cjs|*/bunfig.toml|*/.bunfig.toml|*/.bazelrc|*/.bazelversion|*/.bazeliskrc) outside "$tool $f" ;;
      */.pre-commit-config.yaml|*/lefthook.yml|*/lefthook.yaml|*/.lefthook.yml|*/.lefthook.yaml|*/gradle-wrapper.properties|*/maven-wrapper.properties|*/.devcontainer.json|*/.ripgreprc|*/pyrightconfig.json|*/.claude.json|*/.envrc|*/.bash_aliases|*/.bash_logout|*/.zlogin|*/.zlogout) outside "$tool $f" ;;
    esac
    sensitive "$P" && outside "$tool $f"
    allow edit "$P" ;;
esac

# --- web
hostok() {   # H: the lowered host of the URL $1; fails for credentials, IPs, local names and long encoded runs
  local u="$1" h re
  case "$u" in http://*|https://*) ;; *) return 1 ;; esac
  h="${u#*://}"; h="${h%%[/?#]*}"
  case "$h" in *@*|*'['*|'') return 1 ;; esac
  h="${h%%:*}"; lower "$h"; h="${L%.}"
  [[ $h =~ ^[0-9.]+$ ]] && return 1
  case "$h" in localhost|*.localhost|*.local|*.internal|*.lan|*.home|*.corp|metadata*) return 1 ;; esac
  [[ $h =~ ^[a-z0-9.-]+$ ]] || return 1
  re='[A-Za-z0-9+/=_%-]{40,}'; [[ ${u#*://"$h"} =~ $re ]] && return 1
  [ "${#u}" -le 400 ] || return 1
  H="$h"
}
domainok() {   # the host $1 is in the profile's list
  local IFS=, d
  for d in ${p_domains:-$DOMAINS_DEFAULT}; do
    case "$d" in "*."*) case "$1" in *".${d#\*.}") return 0 ;; esac ;; *) [ "$1" = "$d" ] && return 0 ;; esac
  done
  return 1
}
case "$tool" in
  WebFetch)
    [ "$tainted" = 0 ] && [ "$big" = 0 ] && jkey url || outside WebFetch
    u="$V"; hostok "$u" || outside "WebFetch $u"
    case "$p_web" in all) allow web "$u" ;; list) domainok "$H" && allow web "$u" ;; esac
    outside "WebFetch $u" ;;
  WebSearch)
    [ "$tainted" = 0 ] && [ "$big" = 0 ] && jkey query || outside WebSearch
    re='[A-Za-z0-9+/=_%-]{40,}'; [[ $V =~ $re ]] && outside "WebSearch $V"
    [ "$p_web" = off ] || allow web "search: $V"
    outside "WebSearch $V" ;;
  mcp__*)
    srv="${tool#mcp__}"; srv="${srv%__*}"; lower "$srv"; srv="$L"
    case "$srv" in *chrome*|*browser*|*computer*|*remote-devices*|*arms*|*desktop*|*playwright*|*puppeteer*) outside "$tool" ;; esac
    [ "$tainted" = 0 ] || outside "$tool"
    old="$IFS"; IFS=,
    for e in $p_mcp; do case "$srv" in "$e"|plugin_*_"$e") IFS="$old"; allow mcp "$tool" ;; esac; done
    IFS="$old"
    outside "$tool" ;;
  PowerShell) outside "PowerShell" ;;
  Bash) ;;
  *) exit 0 ;;   # AskUserQuestion, ExitPlanMode, Agent, ...: the user's own decision
esac

# --- Bash
[ "$tainted" = 0 ] && [ "$big" = 0 ] && jkey command || outside Bash
c="$V"; cmdtext="$c"
[ "${#c}" -le 4096 ] || outside "a command over 4 KB"
case "$c" in *'`'*|*'$'*|*'<('*|*'>('*|*'<<'*|*"$bs"*|*"$cr"*) outside "$c" ;; esac   # any $: a variable can name any place ($HOME)
for r in '2>&1' '1>&2' '>&2' '&>/dev/null' '&> /dev/null' '2>/dev/null' '2> /dev/null' '1>/dev/null' '1> /dev/null' '>/dev/null' '> /dev/null'; do
  c="${c//"$r"/ }"
done

# split into simple commands: SEG[i] with the operator before it in OPS[i]
SEG=(); OPS=(); cur=""; op=""; i=0; n=${#c}; inq=""
while [ "$i" -lt "$n" ]; do
  ch="${c:i:1}"
  if [ -n "$inq" ]; then cur+="$ch"; [ "$ch" = "$inq" ] && inq=""; i=$((i + 1)); continue; fi
  case "$ch" in
    "$sq"|"$q") inq="$ch"; cur+="$ch" ;;
    ';'|"$nl") SEG+=("$cur"); OPS+=("$op"); cur=""; op=";" ;;
    '&') if [ "${c:i+1:1}" = '&' ]; then SEG+=("$cur"); OPS+=("$op"); cur=""; op="&&"; i=$((i + 1)); else outside "$cmdtext"; fi ;;
    '|') if [ "${c:i+1:1}" = '|' ]; then SEG+=("$cur"); OPS+=("$op"); cur=""; op="||"; i=$((i + 1)); else SEG+=("$cur"); OPS+=("$op"); cur=""; op="|"; fi ;;
    '>'|'<'|'('|')'|'{'|'}') outside "$cmdtext" ;;
    '#') case "$cur" in ''|*[[:space:]]) outside "$cmdtext" ;; esac; cur+="$ch" ;;
    *) cur+="$ch" ;;
  esac
  i=$((i + 1))
done
[ -z "$inq" ] || outside "$cmdtext"
SEG+=("$cur"); OPS+=("$op")

words() {   # W: the words of the simple command $1, quotes removed (quoted text kept whole)
  local s="$1" i=0 n=${#1} ch w="" inq="" has=0
  W=()
  while [ "$i" -lt "$n" ]; do
    ch="${s:i:1}"
    if [ -n "$inq" ]; then if [ "$ch" = "$inq" ]; then inq=""; else w+="$ch"; fi
    else
      case "$ch" in
        "$sq"|"$q") inq="$ch"; has=1 ;;
        ' '|"$tab") if [ "$has" = 1 ] || [ -n "$w" ]; then W+=("$w"); fi; w=""; has=0 ;;
        *) w+="$ch" ;;
      esac
    fi
    i=$((i + 1))
  done
  if [ "$has" = 1 ] || [ -n "$w" ]; then W+=("$w"); fi
}
SAFE_ENV=' CI NODE_ENV FORCE_COLOR NO_COLOR RUST_BACKTRACE TERM TZ LANG LC_ALL PYTHONDONTWRITEBYTECODE PYTHONUNBUFFERED '
HARD=' sudo su doas pkexec runas gsudo eval exec source . ssh scp sftp rsync nc ncat netcat telnet socat gh hub glab docker podman kubectl helm terraform pulumi vercel netlify fly flyctl firebase heroku aws gcloud az systemctl service launchctl crontab at batch schtasks reg regedit setx netsh iptables ufw firewall-cmd mkfs fdisk parted diskpart dd format mount umount shutdown reboot halt poweroff chown chattr pkill killall taskkill xargs open xdg-open start osascript powershell pwsh cmd wscript cscript twine curl wget env nohup timeout time nice command builtin stdbuf watch caffeinate script '
nonopt() { local a; N=0; for a in "$@"; do case "$a" in -*) ;; *) N=$((N + 1)) ;; esac; done; }
script_ok() {   # the package-script name $1 is a test, lint, check or build script
  [[ $1 =~ ^(test|tests|unit|e2e|lint|build|typecheck|type-check|types|check|verify|ci|format|fmt)(:[A-Za-z0-9_.-]+)?$ ]]
}
badopt() {   # an option that redirects a tool to other code, config or a global place
  local a
  for a in "$@"; do
    case "$a" in -g|--global|--global=*|--location*|--prefix*|--userconfig*|--globalconfig*|--script-shell*|--registry*|--index-url*|-i|--extra-index-url*|--trusted-host*|--user|--target*|-t|--root*|--break-system-packages|--config*|--manifest-path*|-exec|-exec=*|-toolexec|-toolexec=*|--init-script*|-I|--output*|*://*|git+*) return 0 ;; esac
  done
  return 1
}
cat_tests() {   # the words "$@" (command first) are a test, lint, type-check or build command
  local c0="$1"; shift
  badopt "$@" && return 1
  case "$c0" in
    npm) case "${1:-}" in test|t) return 0 ;; run|run-script) script_ok "${2:-}" ;; *) return 1 ;; esac ;;
    pnpm|yarn) case "${1:-}" in test) return 0 ;; run) script_ok "${2:-}" ;; *) script_ok "${1:-}" ;; esac ;;
    bun) case "${1:-}" in test) return 0 ;; run) script_ok "${2:-}" ;; *) return 1 ;; esac ;;
    npx) case "${1:-}" in tsc|eslint|prettier|vitest|jest|mocha|playwright) return 0 ;; *) return 1 ;; esac ;;
    pytest|tox|nox|mypy|tsc|eslint|prettier|vitest|jest|shellcheck|flake8|pylint|black|isort) return 0 ;;
    ruff) case "${1:-}" in check|format) return 0 ;; *) return 1 ;; esac ;;
    python|python3|py) [ "${1:-}" = -m ] && case "${2:-}" in pytest|unittest|mypy|ruff|black|flake8|pylint|compileall|isort|tox) return 0 ;; esac; return 1 ;;
    uv|poetry|pipenv) [ "${1:-}" = run ] && { shift; cat_tests "$@"; return; }; return 1 ;;
    go) local a; for a in "$@"; do case "$a" in -o|-o=*) return 1 ;; esac; done; case "${1:-}" in test|build|vet) return 0 ;; *) return 1 ;; esac ;;
    cargo) case "${1:-}" in test|build|check|clippy|bench|doc) return 0 ;; fmt) return 0 ;; *) return 1 ;; esac ;;
    make|gmake) local a; for a in "$@"; do case "$a" in test|tests|check|lint|build|all|ci|-k|-s|-j|-j[0-9]*|[0-9]*) ;; *) return 1 ;; esac; done; return 0 ;;
    mvn|./mvnw) local a skip=0; [ "$#" -ge 1 ] || return 1
      for a in "$@"; do
        if [ "$skip" = 1 ]; then skip=0; continue; fi
        case "$a" in test|verify|package|compile|clean|-q|-B|--batch-mode|-o|--offline|-D*|-am|-e) ;; -pl|-T) skip=1 ;; *) return 1 ;; esac
      done; return 0 ;;
    gradle|./gradlew) local a; [ "$#" -ge 1 ] || return 1
      for a in "$@"; do case "$a" in test|build|check|assemble|lint|clean|-q|--quiet|--info|--stacktrace|--offline|--no-daemon) ;; *) return 1 ;; esac; done; return 0 ;;
    dotnet) case "${1:-}" in test|build) return 0 ;; *) return 1 ;; esac ;;
    deno) case "${1:-}" in test|lint|check|fmt) return 0 ;; *) return 1 ;; esac ;;
    node) [ "${1:-}" = --test ] ;;
    bash|sh) [ "$#" -ge 1 ] && [[ $1 =~ ^(\./)?(tests?|scripts?)/[A-Za-z0-9_./-]+\.sh$ ]] && case "$1" in *..*) return 1 ;; *) return 0 ;; esac ;;
    *) return 1 ;;
  esac
}
cat_install() {
  local c0="$1"; shift
  badopt "$@" && return 1
  case "$c0" in
    npm) case "${1:-}" in install|i|ci|add) return 0 ;; *) return 1 ;; esac ;;
    pnpm|bun) case "${1:-}" in install|i|add) return 0 ;; *) return 1 ;; esac ;;
    yarn) case "${1:-}" in ''|install|add) return 0 ;; *) return 1 ;; esac ;;
    pip|pip3) [ "${1:-}" = install ] ;;
    python|python3|py) [ "${1:-}" = -m ] && [ "${2:-}" = pip ] && [ "${3:-}" = install ] ;;
    uv) case "${1:-}" in add|sync) return 0 ;; pip) [ "${2:-}" = install ] ;; *) return 1 ;; esac ;;
    poetry) case "${1:-}" in add|install) return 0 ;; *) return 1 ;; esac ;;
    cargo) case "${1:-}" in add|fetch) return 0 ;; *) return 1 ;; esac ;;
    go) case "${1:-}" in get) return 0 ;; mod) case "${2:-}" in download|tidy) return 0 ;; esac; return 1 ;; *) return 1 ;; esac ;;
    bundle) [ "${1:-}" = install ] ;;
    composer) case "${1:-}" in install|require) return 0 ;; *) return 1 ;; esac ;;
    dotnet) case "${1:-}" in restore) return 0 ;; add) [ "${3:-}" = package ] || [ "${2:-}" = package ] ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}
relpath_ok() { case "$1" in ''|-*|/*|"~"*|*..*|.|./|'*'|:*) return 1 ;; esac; sensitive "$1" && return 1; return 0; }
branch_ok() { [[ $1 =~ ^[A-Za-z0-9._/-]{1,100}$ ]] && case "$1" in -*|*..*|*.lock|*/) return 1 ;; *) return 0 ;; esac; }
cat_git() {
  [ "$1" = git ] || return 1
  shift
  local sub="${1:-}" a skip=0; shift
  case "$sub" in
    status|diff|log|show|rev-parse|ls-files|blame|describe|shortlog|grep|cat-file)
      for a in "$@"; do case "$a" in --output*|--ext-diff|--textconv) return 1 ;; esac; done; return 0 ;;
    add)
      [ "$#" -ge 1 ] || return 1
      for a in "$@"; do case "$a" in --) ;; -v|--verbose|-N|--intent-to-add) ;; -*) return 1 ;; *) relpath_ok "$a" || return 1 ;; esac; done; return 0 ;;
    commit)
      for a in "$@"; do
        if [ "$skip" = 1 ]; then skip=0; continue; fi
        case "$a" in -m|--message) skip=1 ;; --message=*|-q|--quiet|-s|--signoff|-v|--verbose|--allow-empty|-S|--gpg-sign) ;; *) return 1 ;; esac
      done; return 0 ;;
    switch) case "${1:-}" in -c|--create) [ "$#" -eq 2 ] && branch_ok "$2" ;; *) [ "$#" -eq 1 ] && branch_ok "${1:-}" ;; esac ;;
    checkout) [ "$#" -eq 2 ] && [ "$1" = -b ] && branch_ok "$2" ;;
    branch) case "$#:${1:-}" in 0:|1:-v|1:-vv|1:-a|1:--list|1:--show-current) return 0 ;; 1:*) branch_ok "$1" ;; *) return 1 ;; esac ;;
    restore) [ "${1:-}" = --staged ] && [ "$#" -ge 2 ] && { shift; for a in "$@"; do relpath_ok "$a" || return 1; done; } ;;
    stash) case "${1:-}" in list|show) return 0 ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}
argsin() {   # every non-option argument stays inside the project (no absolute path elsewhere, ~, ..)
  local a
  for a in "$@"; do
    case "$a" in -*) continue ;; esac
    case "$a" in /dev/null) continue ;; /*|[A-Za-z]:/*|"~"*) inproj "$a" || return 1 ;; *..*) return 1 ;; esac
  done
  return 0
}
helper_ok() {   # read-only helpers that may sit between the real steps (cd only into the project)
  case "$1" in
    cd) [ "$#" -eq 2 ] && relpath_ok "$2" ;;
    pwd|true|ls|echo|printf|cat|head|tail|grep|wc|date|which) shift; argsin "$@" ;;
    *) return 1 ;;
  esac
}
reader_ok() {   # a passive reader after a pipe, reading nothing outside the project
  local a c0="$1"
  shift
  argsin "$@" || return 1
  case "$c0" in
    head|tail|grep|egrep|fgrep|wc|cut|tr|nl) return 0 ;;
    sort) for a in "$@"; do case "$a" in -o*|--output*|--compress-program*) return 1 ;; esac; done; return 0 ;;
    *) return 1 ;;
  esac
}
shell_ok() {   # "any other command": refuse what changes or reaches outside the project, inline code and launchers
  local c0="$1" a
  shift
  case "$c0" in
    bash|sh|zsh|dash|fish|python|python3|py|node|deno|bun|perl|ruby|php|lua|Rscript) for a in "$@"; do case "$a" in -c|-e|-E|-r|-p|--eval*|--print*|-|/dev/stdin) return 1 ;; esac; done ;;
    find) for a in "$@"; do case "$a" in -delete|-exec|-execdir|-ok|-okdir|-fprint*|-fls) return 1 ;; esac; done ;;
    chmod) [ "$#" -ge 2 ] && [ "$1" = +x ] || return 1 ;;
    rm|rmdir|mv|cp|ln|touch|mkdir|truncate|shred|install|unlink|tee) : ;;
  esac
  for a in "$@"; do
    case "$a" in -*) continue ;; esac
    case "$a" in /dev/null) continue ;; esac
    case "$a" in /*|[A-Za-z]:/*|"~"*) inproj "$a" || return 1 ;; *..*) return 1 ;; esac
    case "$c0" in rm|rmdir|mv|shred|unlink|truncate) case "$a" in .|./|'*'|'./*'|'.*'|'*/'|*'*') return 1 ;; esac ;; esac
  done
  return 0
}

by=""; i=0
while [ "$i" -lt "${#SEG[@]}" ]; do
  s="${SEG[$i]}"; o="${OPS[$i]}"; i=$((i + 1))
  words "$s"
  [ "${#W[@]}" -gt 0 ] || { [ "$o" = ";" ] || [ -z "$o" ] && continue; outside "$cmdtext"; }
  k=0
  while [ "$k" -lt "${#W[@]}" ] && [[ ${W[$k]} =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do
    v="${W[$k]}"; case "$SAFE_ENV" in *" ${v%%=*} "*) ;; *) outside "$cmdtext" ;; esac
    case "$v" in *'$'*) outside "$cmdtext" ;; esac
    k=$((k + 1))
  done
  [ "$k" -lt "${#W[@]}" ] || outside "$cmdtext"
  set -- "${W[@]:$k}"
  c0="$1"
  case "$c0" in .venv/bin/*|venv/bin/*|.venv/Scripts/*|venv/Scripts/*) c0="${c0##*/}" ;; esac
  c0="${c0%.exe}"; set -- "$c0" "${@:2}"
  for a in "$@"; do sensitive "$a" && outside "$cmdtext"; done
  case "$HARD" in *" $c0 "*) outside "$cmdtext" ;; esac
  case "$c0" in mkfs*) outside "$cmdtext" ;; esac
  [ "$c0" = git ] && case "${2:-}" in -*|push|config|remote|credential|filter-branch|filter-repo|update-ref|reset|clean|rebase|gc|prune|submodule|worktree|daemon|archive|bundle|send-email|am|apply) outside "$cmdtext" ;; esac
  case "$c0" in npm|pnpm|yarn|bun|cargo|poetry|uv|dotnet) case " $* " in *" publish "*|*" login "*|*" adduser "*|*" token "*|*" owner "*|*" deprecate "*|*" unpublish "*) outside "$cmdtext" ;; esac ;; esac
  if [ "$o" = "|" ]; then reader_ok "$@" || outside "$cmdtext"; continue; fi
  if helper_ok "$@"; then continue; fi
  if [ "$p_tests" = on ] && cat_tests "$@"; then by="${by:+$by+}tests"; continue; fi
  if [ "$p_install" = on ] && cat_install "$@"; then by="${by:+$by+}install"; continue; fi
  if [ "$p_git" = on ] || [ "$p_shell" = on ]; then cat_git "$@" && { by="${by:+$by+}git"; continue; }; fi
  [ "$c0" = git ] && outside "$cmdtext"
  if [ "$p_shell" = on ] && shell_ok "$@"; then by="${by:+$by+}shell"; continue; fi
  outside "$cmdtext"
done
[ -n "$by" ] || outside "$cmdtext"
case "$by" in *tests*) by=tests ;; *install*) by=install ;; *git*) by=git ;; *) by=shell ;; esac
allow "$by" "$cmdtext"
