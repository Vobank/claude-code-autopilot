#!/usr/bin/env bash
# claude-code-autopilot v2.1.0 — taint guard: confirm sensitive actions after the session read untrusted content.
# https://github.com/Vobank/claude-code-autopilot
#
# Opt-in: does nothing unless <config>/autopilot.conf says taint=on (<config> = $CLAUDE_CONFIG_DIR or ~/.claude).
#
#   autopilot-taint.sh mark    PostToolUse on web content (WebFetch, WebSearch, fresh-web) and screen text (arms
#                              screenshot, list_elements, list_windows): records <config>/autopilot-taint/<session id>
#                              (session=, at=<epoch>, when=<local time>, source=<tool and URL or query>). Prints nothing.
#   autopilot-taint.sh check   PreToolUse on Bash, PowerShell, Write, Edit, MultiEdit, NotebookEdit: while this session
#                              is tainted, a sensitive action gets {"hookSpecificOutput":{"permissionDecision":"ask",...}}
#                              with the reason; anything else prints nothing (the normal permission flow applies).
#   autopilot-taint.sh clear   UserPromptSubmit: a human sent a message, so this session's record is deleted. Prints
#                              nothing (UserPromptSubmit output would be added to the prompt). Works even with taint off.
#
# Sensitive: writes to .claude/** (except autopilot's own notes and state, and plans), CLAUDE.md, .mcp.json,
# settings*.json, hooks (.git/hooks, .husky, .githooks, hooks/hooks.json, pre-commit/lefthook configs), CI files
# (.github/workflows, .github/actions, .gitlab-ci.yml, .circleci, azure-pipelines.yml, bitbucket-pipelines.yml,
# Jenkinsfile), git config files, ~/.ssh, shell profiles and the taint record itself; shell commands that write to any
# of these, `git config` (except reads), `git push`, curl/wget/Invoke-WebRequest/Invoke-RestMethod uploading data,
# ssh/scp/sftp. A heuristic tripwire against prompt injection, not a sandbox: a determined script can get around it.
# Never blocks or denies by itself, never executes input, never touches the network. Always exits 0.
# Speed: with taint off, or no record at all, it exits after reading autopilot.conf with builtins (no fork).
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows.

mode="${1:-}"
cr=$'\r'; nl=$'\n'; tab=$'\t'; bom=$'\xef\xbb\xbf'; bs=$'\x5c'; q='"'; soh=$'\001'   # bs: one backslash; soh: a placeholder
cfgdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
tdir="$cfgdir/autopilot-taint"

enabled() {   # taint=on|1|yes|true in autopilot.conf ('#' comments, first occurrence wins); anything else is off
  local conf="$cfgdir/autopilot.conf" ln k v i=0
  [ -f "$conf" ] || return 1
  while [ "$i" -lt 500 ] && { IFS= read -r ln || [ -n "$ln" ]; }; do
    i=$((i + 1)); ln="${ln#"$bom"}"; ln="${ln%%#*}"; ln="${ln%"$cr"}"
    case "$ln" in *=*) ;; *) continue ;; esac
    k="${ln%%=*}"; k="${k//[[:space:]]/}"
    [ "$k" = taint ] || continue
    v="${ln#*=}"; v="${v//[[:space:]]/}"
    case "$v" in [Oo][Nn]|1|[Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]) return 0 ;; *) return 1 ;; esac
  done < "$conf"
  return 1
}
anyrecord() {   # any taint record at all (builtin glob: no fork)
  local f; for f in "$tdir"/*; do [ -f "$f" ] && return 0; done; return 1
}
readin() { input=""; [ -t 0 ] || input="$(cat)"; }
jraw() {   # jraw <key> -> R: the first JSON string value of <key>, escapes kept ("" if absent)
  local re='"'"$1"'"[[:space:]]*:[[:space:]]*"(([^"\]|\\.)*)"'
  R=""; [[ $input =~ $re ]] && R="${BASH_REMATCH[1]}"
}
jstr() {   # jstr <key> -> R: the JSON string value, unescaped (\n, \t, \r become spaces)
  local s; jraw "$1"; s="$R"
  case "$s" in *"$bs"*) ;; *) return ;; esac
  s="${s//"$bs$bs"/$soh}"; s="${s//"$bs$q"/$q}"; s="${s//"$bs/"//}"
  s="${s//"${bs}n"/ }"; s="${s//"${bs}t"/ }"; s="${s//"${bs}r"/ }"
  R="${s//$soh/$bs}"
}
lower() {   # lower <s> -> R (ASCII); bash 3.2 has no ${s,,}
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then eval 'R="${1,,}"'
  else R="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"; fi
}
clean() {   # clean <s> <max> -> R: control characters to spaces, cut to <max> characters
  R="${1//[[:cntrl:]]/ }"; R="${R:0:$2}"
}
sidof() {   # -> sid: this session's id, only if it is a plain id (it names a file)
  jstr session_id; sid="$R"
  case "$sid" in ''|*[!A-Za-z0-9_-]*) sid="" ;; esac
}

case "$mode" in
# --------------------------------------------------------------------------------------------------------------------
clear)
  anyrecord || exit 0
  readin; sidof; [ -n "$sid" ] || exit 0
  f="$tdir/$sid"
  if [ -e "$f" ] || [ -L "$f" ]; then rm -f "$f" 2>/dev/null; fi
  exit 0 ;;
# --------------------------------------------------------------------------------------------------------------------
mark)
  enabled || exit 0
  readin; sidof; [ -n "$sid" ] || exit 0
  jstr tool_name; tool="$R"
  case "$tool" in   # the hooks.json matcher picks these; checked again so another matcher cannot widen it
    WebFetch|WebSearch) kind="web content" ;;
    mcp__fresh-web__*|mcp__plugin_fresh-web_fresh-web__*) kind="web content" ;;
    mcp__arms__screenshot|mcp__arms__list_elements|mcp__arms__list_windows) kind="screen text" ;;
    mcp__plugin_arms_arms__screenshot|mcp__plugin_arms_arms__list_elements|mcp__plugin_arms_arms__list_windows) kind="screen text" ;;
    *) exit 0 ;;
  esac
  f="$tdir/$sid"
  [ -f "$f" ] && [ ! -L "$f" ] && exit 0   # already tainted: the first source stays on record until a human looks
  what=""
  for k in url query; do jstr "$k"; [ -n "$R" ] && { what="$R"; break; }; done
  clean "$tool${what:+ $what}" 300; src="$R"
  [ -d "$tdir" ] || mkdir -p "$tdir" 2>/dev/null || exit 0
  [ -L "$tdir" ] && exit 0
  t="$(date '+%s %Y-%m-%d %H:%M' 2>/dev/null)"; now="${t%% *}"; when="${t#* }"
  tmp="$(mktemp "$tdir/.taint.XXXXXX" 2>/dev/null)" || exit 0
  if ! { printf 'session=%s\nat=%s\nwhen=%s\nkind=%s\nsource=%s\n' "$sid" "$now" "$when" "$kind" "$src" > "$tmp" \
    && mv -f "$tmp" "$f" 2>/dev/null; }; then rm -f "$tmp" 2>/dev/null; fi
  # Records of sessions that never got another prompt: drop them after a week (only here, on a new record).
  find "$tdir" -maxdepth 1 -type f -mtime +7 -exec rm -f {} + 2>/dev/null
  exit 0 ;;
# --------------------------------------------------------------------------------------------------------------------
check) ;;
*) exit 0 ;;
esac

enabled || exit 0
anyrecord || exit 0
readin; sidof; [ -n "$sid" ] || exit 0
f="$tdir/$sid"
[ -f "$f" ] || exit 0

# This session is tainted: what does the tool call want to do?
jstr tool_name; tool="$R"
hit=""   # what makes it sensitive, in words

pathhit() {   # pathhit <path> -> R: why writing this path is sensitive, "" if it is not
  local p; R=""; p="${1//"$bs"//}"; lower "/$p"; p="$R"; R=""
  case "$p" in */../*|*/..) p="${p//\/..\//\/@up@\/}" ;; esac   # no exemption below once a path climbs out
  case "$p" in
    */autopilot-taint/*|*/autopilot-taint) R="the taint record itself" ;;
    */.claude/autopilot/on) R="autopilot's start flag" ;;
    */.claude/autopilot/unlocked) R="autopilot's weekly-limit unlock" ;;
    */.claude/autopilot/*@up@*|*/.claude/plans/*@up@*) R="Claude Code configuration (.claude/)" ;;
    */.claude/autopilot/*|*/.claude/plans/*) ;;   # autopilot's own notes and state, plan files
    */.claude/*|*/.claude) R="Claude Code configuration (.claude/)" ;;
    */settings*.json) R="a settings file" ;;
    */claude.md|*/claude.local.md|*/.mcp.json) R="Claude Code instructions or MCP servers" ;;
    */.github/workflows/*|*/.github/actions/*|*/.gitlab-ci.yml|*/.circleci/*|*/azure-pipelines.yml|*/bitbucket-pipelines.yml|*/jenkinsfile)
      R="CI configuration" ;;
    */.git/hooks/*|*/.husky/*|*/.githooks/*|*/hooks/hooks.json|*/.pre-commit-config.yaml|*/lefthook.yml|*/.lefthook.yml)
      R="hooks" ;;
    */.git/config|*/.gitconfig|*/.config/git/config) R="git configuration" ;;
    */.ssh/*) R="SSH keys or configuration" ;;
    */.bashrc|*/.bash_profile|*/.bash_login|*/.bash_logout|*/.profile|*/.zshrc|*/.zprofile|*/.zshenv|*/.zlogin|*/.zlogout|*/.config/fish/config.fish|*profile.ps1)
      R="a shell profile" ;;
  esac
}

cmdhit() {   # cmdhit <command> -> R: why this shell command is sensitive, "" if it is not
  local c="$1" lc seg oseg w words ro rest re up="a network upload (curl/wget/Invoke-WebRequest sending data)"
  c="${c//"$bs"//}"; c="${c//$nl/ ; }"; c="${c//$tab/ }"; c="${c//$cr/ }"
  lower "$c"; lc="$R"; R=""
  # Per command segment (split at ; & | ( ) $( and backticks; quotes count as spaces): git push / git config,
  # network uploads, ssh. Case is kept for curl's short flags (-d -F -T upload; -f and -t do not).
  rest="$c"; rest="${rest//&&/;}"; rest="${rest//||/;}"; rest="${rest//|/;}"; rest="${rest//&/;}"
  rest="${rest//\$(/;}"; rest="${rest//\`/;}"; rest="${rest//(/;}"; rest="${rest//)/;}"
  while [ -n "$rest" ]; do
    oseg=" ${rest%%;*} "; case "$rest" in *";"*) rest="${rest#*;}" ;; *) rest="" ;; esac
    oseg="${oseg//\"/ }"; oseg="${oseg//\'/ }"
    while [ "${oseg/  /}" != "$oseg" ]; do oseg="${oseg//  / }"; done   # one space between words
    case "$oseg" in *[![:space:]]*) ;; *) continue ;; esac
    lower "$oseg"; seg="$R"; R=""
    case "$seg" in
      *[[:space:]/]git[[:space:]]*|*[[:space:]/]git.exe[[:space:]]*)
        case "$seg" in *" push "*) R="git push"; return ;; esac
        case "$seg" in
          *" config "*)
            ro=0
            case "$seg" in *" --get"*|*" --list "*|*" -l "*|*" --show-origin "*|*" --show-scope "*) ro=1 ;; esac
            [ "$ro" = 1 ] || { R="git config"; return; } ;;
        esac ;;
    esac
    case "$seg" in
      *[[:space:]/]ssh[[:space:]]*|*[[:space:]/]ssh.exe[[:space:]]*|*[[:space:]/]scp[[:space:]]*|*[[:space:]/]scp.exe[[:space:]]*|*[[:space:]/]sftp[[:space:]]*|*[[:space:]/]sftp.exe[[:space:]]*)
        R="ssh/scp (remote access or copy)"; return ;;
    esac
    case "$seg" in
      *[[:space:]/]curl[[:space:]]*|*[[:space:]/]curl.exe[[:space:]]*|*[[:space:]/]wget[[:space:]]*|*[[:space:]/]wget.exe[[:space:]]*|*invoke-webrequest*|*invoke-restmethod*|*" iwr "*|*" irm "*)
        # Upload flags: curl -d/--data*/-F/--form*/-T/--upload-file/--json/-X POST|PUT|PATCH|DELETE, wget --post-*/
        # --body-*/--method, PowerShell -Body/-InFile/-Form/-Method <not get>.
        case "$seg" in
          *" --data"*|*" --form"*|*" --upload-file"*|*" --json"*|*" --post-"*|*" --body-"*|*" --method"*|*" -body"*|*" -infile"*|*" -form"*)
            R="$up"; return ;;
        esac
        case "$seg" in
          *[[:space:]/]curl[[:space:]]*|*[[:space:]/]curl.exe[[:space:]]*)
            re='[[:space:]]-[A-Za-z]*([dFT][[:space:]]|d@)'   # a short-flag cluster ending in d, F or T: -d, -sSd, -F, -T
            [[ $oseg =~ $re ]] && { R="$up"; return; }
            case "$oseg" in
              *" -X POST"*|*" -X PUT"*|*" -X PATCH"*|*" -X DELETE"*|*" -XPOST"*|*" -XPUT"*|*" -XPATCH"*|*" -XDELETE"*) R="$up"; return ;;
            esac ;;
        esac
        case "$seg" in
          *" --request post"*|*" --request put"*|*" --request patch"*|*" --request delete"*|*" --request=post"*|*" --request=put"*|*" --request=patch"*|*" --request=delete"*|*" -method "*|*" -method:"*)
            case "$seg" in *" -method get "*|*" -method:get "*|*" -method head "*) ;; *) R="$up"; return ;; esac ;;
        esac ;;
    esac
    case "$seg" in *".uploadstring"*|*".uploadfile"*|*".uploaddata"*|*".uploadvalues"*) R="a network upload (WebClient)"; return ;; esac
  done
  # Shell profiles: any mention (they run in every new shell; reading them is rare). $profile is PowerShell's.
  # shellcheck disable=SC2016
  case " $lc " in
    *.bashrc*|*.bash_profile*|*.bash_login*|*.zshrc*|*.zprofile*|*.zshenv*|*.zlogin*|*config.fish*|*profile.ps1*|*'$profile'*)
      R="a shell profile"; return ;;
    *[[:space:]/~\"\']".profile"[[:space:]\"\'\;]*) R="a shell profile"; return ;;
  esac
  # Sensitive paths named together with a command that can write. Harmless redirections are dropped first, and
  # autopilot's own notes and state (but not its start flag or unlock) and plan files do not count.
  w="$lc"
  w="${w//2>\/dev\/null/ }"; w="${w//>\/dev\/null/ }"; w="${w//2>&1/ }"; w="${w//>&2/ }"; w="${w//2>\$null/ }"; w="${w//>\$null/ }"; w="${w//>nul/ }"
  w="${w//.claude\/autopilot\/unlocked/@unlock@}"; w="${w//.claude\/autopilot\/on/@flag@}"
  case "$w" in *"/.."*) ;; *) w="${w//.claude\/autopilot\//@state@/}"; w="${w//.claude\/plans\//@state@/}" ;; esac
  words=""
  case "$w" in
    *autopilot-taint*) words="the taint record itself" ;;
    *@unlock@*) words="autopilot's weekly-limit unlock" ;;
    *@flag@*) words="autopilot's start flag" ;;
    *.claude/*|*.claude[[:space:]]*|*.claude) words="Claude Code configuration (.claude/)" ;;
    *settings*.json*) words="a settings file" ;;
    *claude.md*|*claude.local.md*|*.mcp.json*) words="Claude Code instructions or MCP servers" ;;
    *.github/workflows*|*.github/actions*|*.gitlab-ci.yml*|*.circleci*|*azure-pipelines.yml*|*bitbucket-pipelines.yml*|*jenkinsfile*) words="CI configuration" ;;
    *.git/hooks*|*.husky*|*.githooks*|*hooks/hooks.json*|*.pre-commit-config.yaml*|*lefthook.yml*) words="hooks" ;;
    *.git/config*|*.gitconfig*|*.config/git/config*) words="git configuration" ;;
    *.ssh/*) words="SSH keys or configuration" ;;
  esac
  [ -n "$words" ] || return
  # Deleting the start flag is how a run switches itself off (often unattended); creating or copying it is not.
  if [ "$words" = "autopilot's start flag" ]; then
    w=" $w "; w="${w//;/ ; }"; w="${w// rm / }"; w="${w// del / }"; w="${w//remove-item/ }"; w="${w// ri / }"
  fi
  case " $w " in
    *">"*|*[[:space:]\;]tee[[:space:]]*|*"sed -i"*|*"sed --in-place"*|*[[:space:]\;]cp[[:space:]]*|*[[:space:]\;]mv[[:space:]]*|*[[:space:]\;]rm[[:space:]]*|*[[:space:]\;]ln[[:space:]]*|*[[:space:]\;]install[[:space:]]*|*[[:space:]\;]touch[[:space:]]*|*[[:space:]\;]mkdir[[:space:]]*|*[[:space:]\;]chmod[[:space:]]*|*[[:space:]\;]truncate[[:space:]]*|*[[:space:]\;]dd[[:space:]]*|*[[:space:]\;]rsync[[:space:]]*|*[[:space:]\;]tar[[:space:]]*|*[[:space:]\;]unzip[[:space:]]*|*"git checkout"*|*"git restore"*|*set-content*|*add-content*|*out-file*|*copy-item*|*move-item*|*new-item*|*rename-item*|*" del "*|*" copy "*|*" move "*|*" ren "*|*writeall*|*appendall*|*python*|*[[:space:]\;]node[[:space:]]*|*[[:space:]\;]ruby[[:space:]]*|*[[:space:]\;]perl[[:space:]]*|*pwsh*|*powershell*)
      R="a command that can write to $words" ;;
  esac
}

case "$tool" in
  Write|Edit|MultiEdit) jstr file_path; target="$R"; pathhit "$target"; [ -n "$R" ] && hit="a write to $R (${target})" ;;
  NotebookEdit)         jstr notebook_path; target="$R"; pathhit "$target"; [ -n "$R" ] && hit="a write to $R (${target})" ;;
  Bash|PowerShell)      jstr command; cmdhit "$R"; hit="$R" ;;
  *) exit 0 ;;
esac
[ -n "$hit" ] || exit 0

# The record: written by this script in the config folder; read bounded all the same.
when=""; src=""; kind=""; i=0
while [ "$i" -lt 8 ] && { IFS= read -r -n 512 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"
  case "$ln" in when=*) when="${ln#when=}" ;; source=*) src="${ln#source=}" ;; kind=*) kind="${ln#kind=}" ;; esac
done < "$f"
clean "$hit" 400; hit="$R"; clean "$src" 300; src="$R"
msg="Taint guard (autopilot): since your last message this session read ${kind:-untrusted content} (${src:-unknown source}${when:+, at $when}), which can carry prompt-injection instructions. The next step is $hit. Allow it only if you expected this step; any message you send marks the session clean again."
msg="${msg//\\/\\\\}"; msg="${msg//\"/\\\"}"; msg="${msg//[[:cntrl:]]/ }"
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$msg"
exit 0
