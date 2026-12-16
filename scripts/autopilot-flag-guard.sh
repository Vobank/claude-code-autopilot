#!/usr/bin/env bash
# claude-code-autopilot — PreToolUse guard (Bash, PowerShell): the model may not switch autopilot off by accident.
# Seen in a real run (arena, 27.11): the task looked finished inside the deadline, so the model ran
# `rm -f .claude/autopilot/on` itself and skipped review, report and lessons. A run ends when the USER switches it off
# (panel, phone app, /autopilot:stop, "turn off autopilot" as the whole message; a bare "stop" only pauses), the deadline
# passes, a limit rule fires, or the hook accepts a checked Convergence ('converged') — never because the work "looks done".
# Scope: literal, direct removals or moves of the flag, its folder or .claude, and (issue #85) literal writes to the flag;
# indirect forms are allowed on purpose. An accident guard, not a security boundary: a false deny costs more than a miss.
# Writes to the flag (#85): while it exists, a command that writes .claude/autopilot/on is denied (key flag-write):
# a redirection (> >> >| &> into it, also `: >`), tee, truncate, cp/install/ln/mv/Copy-Item/Move-Item onto it, dd of=,
# sed -i or perl -i on it, Set-Content/sc, Add-Content/ac, Clear-Content/clc, Out-File, New-Item/ni, [IO.File]::Write*,
# and a python/node/perl/ruby/php script (-c/-e) naming it beside open(…'w'/'a'/'x'), write or WriteAllText. Overwriting
# it without session= released the run; appending until=1 or stop=1 switched it off. Only the start, settle and stop
# scripts and the Stop hook write the flag, and their writes are not in the command text. touch (the time only) and
# reads (grep, cat) pass. The same applies to the Write, Edit, MultiEdit and NotebookEdit tools (hooks.json matches
# them too): their file_path (notebook_path) is the flag; the stop file with stop=1 in it, unless the user asked to
# stop; or a record folder of the user's (below). Those tools only get here with the flag present and a path naming
# .claude or a record folder; every other Write/Edit exits after one regex on the first 8 KiB.
# Also, while the flag exists: kills by image name or pattern (taskkill /IM, pkill, killall, Stop-Process -Name or from
# Get-Process, wmic process delete) are denied with the advice to stop one's own processes by PID (see below).
# Also, while the flag exists, a tripwire (issue #32) for commands that destroy work or publish it: any git push (but
# --dry-run), git reset --hard, git checkout/restore of the whole tree, git clean -f with no pathspec, and a recursive
# rm / Remove-Item of the project root, a folder holding it, its .git, the home folder or a drive root (see twcheck).
# Publishing past the local repository is the user's step too (rules audit, #47; twpub): gh pr merge, gh release
# create/upload/edit/delete, gh repo delete/archive, and a package or image publish (npm/pnpm/yarn/poetry/flit/uv/vsce
# publish, cargo publish, twine upload, gem push, docker/podman push, dotnet nuget push) and a deploy (terraform
# apply/destroy, kubectl apply/delete/..., helm install/upgrade, vercel --prod, netlify deploy --prod, fly/firebase
# deploy), except a --dry-run. And a sweeping stage: git add -A / --all / . / :/ at the root and git commit -a (commit
# only the run's files, by name); and deleting the run's start tag or an autopilot/* branch (its rollback point, work).
# Denied, while the flag exists: a simple command (the text split on ; & && || | ( ) and newlines, PowerShell also on
# { }; the script of bash/sh -c, powershell -Command and cmd /c is split the same way) that is rm, unlink, rmdir, rd,
# del, erase, ri, Remove-Item (any argument), mv (its sources), move, mi, Move-Item, Rename-Item, ren, rni (the source),
# git rm or git clean (the paths), or find <start> -delete with no test but -name/-iname matching "on" and -type f, when
# one of its literal arguments (quotes removed, \ or /, any case, a {a,b} list expanded) names this project's flag,
# .claude/autopilot or .claude: absolute under the root, or relative to the shell's directory (the input's "cwd", else
# the root; a leading `cd <literal dir>` moves it, any other cd makes it unknown), or a glob under a literal .claude
# component that matches them (.claude/autopilot/*, .claude/*); find also from the root with -name on. Quoted parts glued
# into one word count as the shell joins them (.clau""de); words before the verb: then/do/if/..., sudo, env, nohup,
# timeout, command, VAR=value, and in PowerShell an assignment target ($x = Remove-Item ..., $null=ri ...).
# Allowed on purpose (indirect): variables of any kind ($F, ${F}, $env:X, loop variables), ~, $( ) and backticks,
# extglob and @( ) words, xargs and anything fed through a pipe, eval/iex, .NET calls, ( ) arguments, heredoc and
# here-string bodies, comments (# and <# #>), -Include/-Filter/-Exclude/-WhatIf, git rm --cached, git rm/clean with a
# short-option cluster holding n or e (-n, -dn, -e: dry run or exclude), find with -path/-regex/-prune/-empty/!/-not
# or any other test, scripts (python, node), env -C, a glob ending in / (folders only: .claude/autopilot/*/).
# Let through even then: .claude/autopilot/stop exists or the same command writes it BEFORE the removal (touch, > or
# >>, tee, New-Item, Set-Content, Add-Content, Out-File: the stop flow `touch .../stop && rm -f .../on`); the flag has a
# stop= line or its until= deadline has passed (read as the Stop hook reads it). A removal followed by a new write of
# the flag in the same command (the manual start's `rm -f on && printf … > on`) is no longer let through (#85): with
# the plugin, which alone has this guard, the start script writes the flag.
# A denial in a session that does not own the run, when autopilot-watchdog.sh finds the owner's session dead or silent
# (crashed, closed, the computer restarted), says how the user gets back instead: claude --resume <owner>, or /autopilot:stop.
# Fails closed where the command cannot be read: one cut at the input cap, longer than the parsed part and naming .claude
# past it, or a "command" key only past the first 8 KiB is denied (Claude Code puts it far earlier). A "command" that is
# no JSON string runs nothing and is let through. hooks.json sets onFailure: block (Claude Code 2.1.295+): a guard that
# cannot start, times out or prints no valid JSON blocks the call instead of letting it through; the start probes
# this guard (autopilot-guard-probe.sh) and refuses while it does not deny.
# Cost: runs before every Bash/PowerShell call. No flag: stdin is drained (Claude Code counts an unread stdin as a
# failed hook) and the script exits. With a flag: at most 256 KiB of input is kept, the first 16 KiB of the command text
# (cut back to its last whole line) is parsed; a text without ".claude" or find (with the shell outside .claude), or
# without a removal verb, exits before any parsing. Bounded: 4000 quotes, escapes and #, 200 commands, 512 words per
# command and 1000 paths are examined; what lies beyond is never denied.
# Denials: each deny (keys unread, too-long, kill-by-name, user-records, stop-write, tripwire-push, tripwire-publish, tripwire-add, tripwire-git,
# tripwire-rm, flag-off, flag-write) is counted in .claude/autopilot/.denials by autopilot-denials.sh, sourced on the deny path
# only; with denial_breaker=on its breaker adds one sentence to the reason.
# Compat: bash 3.2+ (macOS: read -N only behind a version check; no ${x,,}, mapfile or associative arrays), Git Bash on
# Windows. External commands: head (bash < 4) and date (bash < 5) only.
LC_ALL=C
cr=$'\r'; bom=$'\xef\xbb\xbf'; bs='\'; dq='"'; sq="'"; bt='`'; sl=/; hs='#'
ws=$' \t'; B=$'\034'; N=$'\035'; Q=$'\036'; M=$'\037'; X=$'\030'; Y=$'\031'   # placeholders: \, newline, \", quoted text, splits
drain() { [ -t 0 ] && return 0; local x; if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then while IFS= read -r -N 65536 x; do :; done; else cat >/dev/null 2>&1; fi; } 2>/dev/null
root="${CLAUDE_PROJECT_DIR:-$PWD}"; root="${root//\\//}"
d="$root/.claude/autopilot"; flag="$d/on"
{ [ -f "$flag" ] && [ ! -L "$flag" ]; } || { drain; exit 0; }
cap=262144; input=""
# Every deny is counted (scripts/autopilot-denials.sh, sourced only here, on the deny path): R gets the denial
# breaker's sentence when denial_breaker=on and it tripped, else nothing. The deny itself never changes.
dnote() { R=""; local lib="${BASH_SOURCE[0]%/*}/autopilot-denials.sh"; [ -f "$lib" ] || return 0
  # shellcheck source=autopilot-denials.sh
  { . "$lib" && denial_note "$d" flag-guard "$1" run; } 2>/dev/null; return 0; }
# a closed stdin must not be read inside $(...): its pipe would take fd 0 and the reader wait on itself (bash 3.2 hung)
if [ ! -t 0 ] && { : 9<&0; } 2>/dev/null; then
  if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
    c=""
    while IFS= read -r -N 65536 c; do input+="$c"; c=""; [ "${#input}" -lt "$cap" ] || { drain; break; }; done 2>/dev/null
    input+="$c"; input="${input:0:$cap}"
  else
    input="$(head -c "$cap" 2>/dev/null)"; drain
  fi
fi
# The command text: the JSON string after the first "command" key in the first 8 KiB; at most 16 KiB of it is parsed
# (bash's pattern operations are quadratic on long strings), cut back to its last whole line; 4 KiB on bash 3.2, whose
# replacements are slower still (16 KiB of short commands took 15 s there, past the hook timeout).
lim=16384; [ "${BASH_VERSINFO[0]:-3}" -ge 4 ] || lim=4096; h="${input:0:8192}"
ps=0; re='"tool_name"[[:space:]]*:[[:space:]]*"PowerShell"'; [[ $h =~ $re ]] && ps=1
# The user's own stop of this session, recorded by the prompt hook (autopilot-start-intent.sh): only with it does a
# stop file the model writes count (Arena 01.12: the model wrote the stop file itself to switch a run off).
ureq=0; gsid=""; re='"session_id"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]{1,128})"'
if [[ $h =~ $re ]]; then
  gsid="${BASH_REMATCH[1]}"
  urf="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot-stopreq/${BASH_REMATCH[1]}"
  if [ -f "$urf" ] && [ ! -L "$urf" ]; then   # the user's record counts for 30 minutes (at=), as in the Stop hook
    ua=""; while IFS= read -r -n 64 ln || [ -n "$ln" ]; do case "$ln" in at=*) ua="${ln#at=}" ;; esac; done < "$urf"
    ua="${ua//[!0-9]/}"; ua="${ua:0:12}"; un="${EPOCHSECONDS:-}"; [ -n "$un" ] || un="$(date +%s)"
    [ -n "$ua" ] && [ $((un - 10#$ua)) -le 1800 ] && [ $((10#$ua - un)) -le 60 ] && ureq=1
  fi
fi
# the shell's directory: the input's "cwd" (absent or empty: the project root; an escape left in it: unknown)
cwd="$root"; re='"cwd"[[:space:]]*:[[:space:]]*"([^"]*)"'
if [[ $h =~ $re ]] && [ -n "${BASH_REMATCH[1]}" ]; then cwd="${BASH_REMATCH[1]//"$bs$bs"/$sl}"; case "$cwd" in *"$bs"*) cwd="" ;; esac; fi
gdeny() { shopt -u nocasematch; dnote "$2"; printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1$R"; exit 0; }   # gdeny <reason> <key>
recmsg="Autopilot flag guard: autopilot-stopreq, autopilot-task-tokens, autopilot-pace-override, autopilot-unlockreq and autopilot-startreq hold the user's own stop and task requests, the user's word lifting pacing, the user's weekly unlock and the user's start; only the prompt hook writes them. Leave them alone."
recnorm() {   # recnorm <path> -> R: lower case, / only, one slash, a drive as c:/ (also /c/ and /cygdrive/c/)
  R="$(printf '%s' "$1" | tr 'A-Z\\' 'a-z/')"
  while [[ $R == *//* ]]; do R="${R//\/\///}"; done
  case "$R" in /cygdrive/[a-z]/*) R="${R#/cygdrive/}"; R="${R:0:1}:${R:1}" ;; /[a-z]/*) R="${R:1:1}:${R:2}" ;; esac
}
hh=""; cc=""
rechome() {   # hh, cc: the real config folders, normalized (recword compares against them)
  local rh="${HOME:-}" rc="${CLAUDE_CONFIG_DIR:-}"
  if [ -n "$rh" ]; then recnorm "$rh"; hh="${R%/}/.claude/"; fi
  if [ -n "$rc" ]; then recnorm "$rc"; cc="${R%/}/"; fi
}
recword() {   # recword <word naming a record folder>: denied when ambiguous, relative, or under the real config folder
  local rw="$1"
  case "$rw" in *'$'*|*"$bt"*|*'*'*|*'?'*|*'~'*|*..*) gdeny "$recmsg" user-records ;; esac   # a substitution or expansion could build it
  recnorm "$rw"
  case "$R" in /*|[a-z]:/*) ;; *) gdeny "$recmsg" user-records ;; esac   # relative: it could resolve into the real folder
  if [ -n "$hh" ] && [[ $R == "$hh"* ]]; then gdeny "$recmsg" user-records; fi
  if [ -n "$cc" ] && [[ $R == "$cc"* ]]; then gdeny "$recmsg" user-records; fi
}
# decide: a removal (hit=1) or a write (wf=1) of the flag was found. The user's stop is recorded, the flag has a stop=
# line or its deadline has passed: let through; else the deny, with its reason.
wmsg="Autopilot flag guard: this writes the autopilot flag (.claude/autopilot/on) while a run is on. Only the start, settle and stop scripts and the Stop hook write it: a flag rewritten without session= releases the run, and an until= or stop= line switches it off, so it is never yours to write. To start, continue or take over a run, use the start script (the skill's section 1) on the user's word; to end one, the user switches it off. Reading it (grep) is fine."
decide() {
# the user's stop is recorded: theirs (with the prompt hook's record), or the panel's or phone app's (stop=1)
if [ -f "$d/stop" ] && [ ! -L "$d/stop" ]; then
  [ "$ureq" = 1 ] && exit 0
  IFS= read -r -n 64 ln < "$d/stop" 2>/dev/null; ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
  [ "$ln" = stop=1 ] && exit 0
fi
# the deadline has passed, or the flag carries a stop= line (read as the Stop hook reads the flag)
until=""; legacy=""; kv=0; i=0; ln=""; fown=""
while [ "$i" -lt 16 ] && { IFS= read -r -n 256 ln || [ -n "$ln" ]; }; do
  i=$((i + 1)); ln="${ln%"$cr"}"; ln="${ln#"$bom"}"
  case "$ln" in stop=*) exit 0 ;; until=*) until="${ln#until=}" ;; session=*) [ -n "$fown" ] || fown="${ln#session=}" ;; esac
  case "$ln" in *=*) kv=1 ;; *) legacy="$legacy$ln" ;; esac
done < "$flag"
[ "$kv" = 1 ] || until="$legacy"
until="${until:0:64}"   # a deadline is a short number; ${s//...} on 4 KB of garbage is slow in bash 3.2 (quadratic)
until="${until%%[.,]*}"; until="${until//[!0-9]/}"; until="${until:0:12}"
if [ -n "$until" ]; then until="${until#"${until%%[!0]*}"}"; until="${until:-0}"; fi
now="${EPOCHSECONDS:-}"; [ -n "$now" ] || now="$(date +%s)"
[ -n "$until" ] && [ "$now" -ge "$until" ] && exit 0
reason="Autopilot: you may not switch autopilot off yourself. A run ends only when the user switches it off (their own prompt, as the whole message: 'turn off autopilot', «выключи автопилот», /autopilot:stop, or Stop in the panel or phone app; a bare 'stop' only pauses), the deadline (until=) passes, or a limit rule fires - the Stop hook handles all of those. Writing the stop file yourself does not count, except 'converged' when the last recorded strict review of this run found only nits (section 6, Convergence: the Stop hook checks it and switches off). Work that looks finished is the cue to raise the bar (section 6, Convergence: strict review, edge cases, error handling, docs, polish), not to stop. If you believe the run should end, say so to the user (they can type /autopilot:stop or 'turn off autopilot') and keep working until they do."
# Another session's run whose session is gone (autopilot-watchdog.sh: dead, or silent in a recorded wait): the denial
# stands, but this session is not the run's, so the model is told the user's way back instead (one fork, on a denial only).
case "$fown" in *[!A-Za-z0-9_-]*) fown="" ;; esac
wdog="${BASH_SOURCE[0]%/*}/autopilot-watchdog.sh"
if [ "$hit" = 1 ] && [ -n "$fown" ] && [ "$fown" != "$gsid" ] && [ -f "$wdog" ]; then
  nlc=$'\n'; wds="$(bash "$wdog" "$root" 2>/dev/null)"; wds="${wds%%"$nlc"*}"; wds="${wds#state=}"; wds="${wds%% *}"
  case "$wds" in dead|silent)
    wroot="${root//"$dq"/$sq}"   # a " would end the JSON string
    reason="Autopilot: the flag belongs to the run of another session ($fown), and that session looks $wds: it has written nothing for longer than stale_minutes. Do not delete the flag yourself. Tell the user in one line how to recover: to continue that run, run claude --resume $fown in $wroot; to end it cleanly, type /autopilot:stop." ;;
  esac
fi
dk=flag-off
if [ "$hit" != 1 ]; then dk=flag-write; reason="$wmsg"; fi
dnote "$dk"
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$reason$R"
exit 0
}
# The Write, Edit, MultiEdit and NotebookEdit tools (#85): their path is checked, not a command. A path naming neither
# .claude nor a record folder exits here (one regex on the first 8 KiB; the rest of the input was read above).
ft=""; re='"tool_name"[[:space:]]*:[[:space:]]*"(Write|Edit|MultiEdit|NotebookEdit)"'; [[ $h =~ $re ]] && ft="${BASH_REMATCH[1]}"
if [ -n "$ft" ]; then
  hit=0; wf=0
  re='"(file_path|notebook_path)"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'; fp=""
  if [[ $h =~ $re ]]; then fp="${BASH_REMATCH[2]}"
  elif [ "${#input}" -gt 8192 ] && [[ $input =~ $re ]]; then fp="${BASH_REMATCH[2]}"; fi   # rare: the path after a long text
  fp="${fp//"$bs$bs"/$sl}"
  case "$fp" in *.[Cc][Ll][Aa][Uu][Dd][Ee]*|*autopilot-*) ;; *) exit 0 ;; esac
  case "$fp" in *autopilot-task-tokens*) gdeny "$recmsg" user-records ;; esac
  case "$fp" in *autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) rechome; recword "$fp" ;; esac
  # fnorm <path> -> R: / only, a drive as /c:/ (also /c/ and /cygdrive/c/), . and .. folded; compared case-blind
  fnorm() {
    local t="${1//"$bs"/$sl}" c out="" IFS=/
    case "$t" in /cygdrive/[A-Za-z]/*|/cygdrive/[A-Za-z]) t="${t#/cygdrive}" ;; esac
    case "$t" in /[A-Za-z]/*|/[A-Za-z]) t="${t:1:1}:${t:2}" ;; esac
    set -f; for c in $t; do case "$c" in ''|.) ;; ..) out="${out%/*}" ;; *) out="$out/$c" ;; esac; done; set +f
    R="$out"
  }
  case "$fp" in /*|[A-Za-z]:*) ;; *) [ -n "$cwd" ] || exit 0; fp="$cwd/$fp" ;; esac   # Claude Code passes absolute paths
  fnorm "$root"; fr="$R/.claude/autopilot"; fnorm "$fp"
  shopt -s nocasematch
  if [[ $R == "$fr/on" ]]; then wf=1
  elif [[ $R == "$fr/stop" ]] && [ "$ureq" != 1 ]; then
    t="${input//weekstop=/}"
    case "$t" in *stop=1*) gdeny "Autopilot flag guard: stop=1 is the panel's and phone app's stop; you may not write it yourself. A run ends when the user switches it off. If you believe it should end, say so to the user and keep working." stop-write ;; esac
  fi
  shopt -u nocasematch
  [ "$wf" = 1 ] || exit 0
  decide
fi
key='"command"'; t="${h%%$key*}"
if [ "$t" = "$h" ]; then   # no command in the head: none at all (nothing runs), or one further on that is never read
  case "${input:8192}" in *"$key"*)   # fail closed: it could remove the flag unseen (Claude Code puts it far earlier)
    dnote unread
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "Autopilot flag guard: the command of this call could not be read (it is not in the first 8 KB of the hook input), and it could remove the autopilot flag unseen. Retry it; if this repeats, run /autopilot:doctor and tell the user.$R"
    exit 0 ;;
  esac
  exit 0
fi
i=$(( ${#t} + ${#key} )); t="${input:i:lim+64}"; big=0; [ "${#input}" -gt $(( i + lim )) ] && big=1
# Fail closed past what is parsed: an input cut at the cap (nothing after it was seen), or a command longer than the
# parsed part whose rest names .claude, is refused (a flag removal hidden behind a long pad would pass unseen)
toolong=""
if [ "${#input}" -ge "$cap" ]; then toolong="over $((cap / 1024)) KB"
elif [ "$big" = 1 ]; then case "${input:i+lim}" in *.[Cc][Ll][Aa][Uu][Dd][Ee]*) toolong="longer than $((lim / 1024)) KB and naming .claude past that" ;; esac; fi
if [ -n "$toolong" ]; then
  dnote too-long
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "Autopilot flag guard: this command is too long to check ($toolong), and it could remove the autopilot flag unseen. Split it into shorter commands.$R"
  exit 0
fi
input=""; h=""
i=0; for c in ws : ws "$dq"; do
  if [ "$c" = ws ]; then
    while [ "$i" -lt 64 ]; do case "${t:i:1}" in ' '|"$cr"|$'\n'|$'\t') i=$((i + 1)) ;; *) break ;; esac; done
  else [ "${t:i:1}" = "$c" ] || exit 0; i=$((i + 1)); fi
done
t="${t:i:lim}"; t=${t//"$bs$bs"/$B}; t=${t//"$bs$dq"/$Q}; cmd=${t%%"$dq"*}   # \\ and \" first: then the end is the first "
if [ "$big" = 1 ] && [ "${#cmd}" = "${#t}" ]; then jn="${bs}n"; c="${cmd%"$jn"*}"; [ "$c" != "$cmd" ] || c="${cmd% *}"; cmd="$c"; fi
t=""
# Process guard (while the flag exists): stopping processes by image name or pattern kills the user's other programs
# too. Seen in the Arena (10.12.2026): a reviewer subagent ran `taskkill //F //IM python.exe` to clean up its test
# servers and killed every Python process on the machine. Denied: taskkill with /IM, pkill, killall, Stop-Process by
# -Name or fed from Get-Process (no -Id), wmic process ... delete/terminate. Stopping by PID stays allowed.
# Heredoc bodies are data here as in the flag guard below (a CHANGELOG line written through cat <<EOF that quotes
# `wmic process ... delete` was denied as a kill): newlines (JSON \n) to $N, each body cut, then back.
pg="${cmd//"$bs"n/$N}"
k=0; while [ "$k" -lt 8 ] && [[ $pg == *"$N "* ]]; do k=$((k + 1)); pg=${pg//"$N "/$N}; done
re="(^|[^<])<<-?[[:space:]]*[$sq$dq$Q$B]?([A-Za-z_][A-Za-z0-9_]*)[$sq$dq$Q]?"; k=0
while [ "$k" -lt 8 ] && [[ $pg =~ $re ]]; do
  k=$((k + 1)); w="${BASH_REMATCH[0]}"; c="${BASH_REMATCH[2]}"
  pre="${pg%%"$w"*}"; t="${pg:${#pre}+${#w}}"; pre="$pre${BASH_REMATCH[1]} "
  l1="${t%%"$N"*}"; [ "$l1" != "$t" ] || { pg="$pre$t"; continue; }
  t="${t:${#l1}}$N"; c2="${t%%"$N$c$N"*}"
  if [ "$c2" != "$t" ]; then t="${t:${#c2}+${#c}+1}"; else t=""; fi
  pg="$pre$l1$t"
done
pg=${pg//"$N"/"$bs"n}
lcmd="$(printf '%s' "$pg" | tr 'A-Z' 'a-z')"; pg=""
# at a command position: the start, or after ; & | ( ` or a JSON-escaped newline; sudo/command/exec/cmd /c may precede
cpos='(^|[&;|(`]|\\n|cmd(\.exe)?[[:space:]]+/c)[[:space:]]*((sudo|command|exec|start)[[:space:]]+)?'
kre="${cpos}(pkill|killall)([[:space:]]|\$)"; tre="${cpos}taskkill(\.exe)?[^&;|]*[[:space:]](/|//|-)im([[:space:]:\"']|\$)"
wre="${cpos}wmic(\.exe)?[^&;|]*[[:space:]]process[^&;|]*[[:space:]](delete|terminate)"   # at a command position, as the others
nre='(stop-process|spps|(^|[^a-z0-9_.-])kill)[^|&;]*[[:space:]]-(process)?name([[:space:]:]|$)'
gre='(get-process|(^|[^a-z0-9_.-])(gps|ps))([^|&;]*)[|][^&;]*(stop-process|spps|(^|[^a-z0-9_.-])kill)'
pkdeny=0
if [[ $lcmd =~ $kre ]] || [[ $lcmd =~ $tre ]] || [[ $lcmd =~ $wre ]] || [[ $lcmd =~ $nre ]]; then pkdeny=1
elif [[ $lcmd =~ $gre ]] && [[ ${BASH_REMATCH[4]} != *"-id"* ]]; then pkdeny=1; fi
if [ "$pkdeny" = 1 ]; then
  dnote kill-by-name
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "Autopilot process guard: this stops processes by name or pattern, so it would also kill programs the user is running (seen: taskkill /IM python.exe killed every Python process on the machine). Stop only what you started, by its PID: kill <pid>, taskkill /T /F /PID <pid>, Stop-Process -Id <pid>.$R"
  exit 0
fi
# tw: the text may hold a tripwire command (git push/reset/checkout/restore/clean, or rm/Remove-Item with a recursive
# option); recm: it names a record folder. Both on the heredoc-stripped text (heredoc bodies are data).
tw=0; recm=0; re='(^|[^a-z0-9_.-])git([^a-z0-9_-]|$)'; t='(push|reset|checkout|restore|clean|add|commit|branch|tag|update-ref)'
if [[ $lcmd =~ $re ]] && [[ $lcmd =~ $t ]]; then tw=1; else
  re='(^|[^a-z0-9_.-])(rm|ri|remove-item|del|erase|rd|rmdir)([^a-z0-9_-]|$)'; t='[[:space:]]-[a-z-]*r'
  [[ $lcmd =~ $re ]] && [[ $lcmd =~ $t ]] && tw=1
fi
re='(^|[^a-z0-9_.-])(terraform|tofu|kubectl|helm|vercel|netlify|fly|flyctl|firebase|gh|npx|pnpx|bunx|bun|python|python3|py|npm|pnpm|yarn|cargo|poetry|flit|uv|vsce|twine|gem|docker|podman|dotnet)([^a-z0-9_-]|$)'
t='(merge|release|repo|publish|upload|push|apply|destroy|delete|create|replace|patch|scale|rollout|install|upgrade|uninstall|rollback|deploy|prod)'
[ "$tw" = 1 ] || { [[ $lcmd =~ $re ]] && [[ $lcmd =~ $t ]] && tw=1; }
case "$lcmd" in *autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) recm=1 ;; esac
t=""
# Fast path: only a command text naming .claude or running find (or a shell inside .claude), a tripwire command or a
# record folder can matter; not the whole input: its transcript_path names the config folder, .claude, every time
# (quotes removed: .clau""de and '.cla'ude are .claude to the shell)
c="${cmd//$Q/}"; c="${c//$sq/}"
case "$c$cwd" in *.[Cc][Ll][Aa][Uu][Dd][Ee]*|*[Ff][Ii][Nn][Dd]*) ;; *) [ "$tw$recm" != 00 ] || exit 0 ;; esac
c=""
set -f   # no pathname expansion anywhere: words are split into arrays, never globbed
split() { local IFS="$1"; SPL=($2); }   # split <separators> <text> -> SPL (no here-strings: slow, even stuck, in Git Bash)
join() { local IFS=; J="${OUT[*]}"; }  # OUT -> J
jn="${bs}n"; t="${bs}r$jn"; cmd=${cmd//"$t"/$jn}
if [ "$ps" = 1 ]; then cmd=${cmd//"$bt$jn"/ }; else cmd=${cmd//"$B$jn"/ }; fi   # line continuations
cmd=${cmd//"$jn"/$N}; cmd=${cmd//"${bs}r"/ }; cmd=${cmd//"${bs}t"/ }; cmd=${cmd//"$bs$sl"/$sl}; cmd=${cmd//$Q/$dq}
# The user's own records (the prompt hook writes them: stop requests, task start tokens, the word lifting pacing) are
# never the model's to touch, and the panel's and phone app's stop=1 is never the model's to write unless the user asked
# to stop. A tripwire against mistakes and naive instructions like the rest of this guard, not a barrier (SECURITY.md).
shopt -s nocasematch
# autopilot-task-tokens: any mention is denied (the start tokens are secrets). autopilot-stopreq, autopilot-pace-override and autopilot-unlockreq (#47):
# only a write, delete or move aimed at the user's real record folder is denied. Reads (cat, ls, grep) pass, and so does a
# mutation whose every record path is absolute and clearly elsewhere (a scratch HOME under /tmp). Ambiguous = denied: a
# relative path, ~, $VAR, a backtick, a glob, "..", an interpreter or shell (python, bash -c, eval), or any path under
# the real $HOME/.claude or CLAUDE_CONFIG_DIR.
case "$cmd" in *autopilot-task-tokens*) gdeny "$recmsg" user-records ;; esac
# autopilot-stopreq / autopilot-pace-override are checked per simple command inside check() below (recpart), on the
# heredoc-stripped text with quotes parsed: a heredoc body or a commit message that names them is data (review 35, m2).
# A command that changes something (a write verb, an interpreter or shell, a redirection, sed -i, find -delete/-exec)
# has its words naming a record folder checked at once; words in the other commands count only when something in the
# same command text changes something (echo ~/.claude/autopilot-stopreq | xargs rm -rf). git and gh are never record
# mutations (their -m/--body text is a message). A substitution $( ) or backticks naming a folder is ambiguous.
mre='(^|[^a-z0-9_.-])(rm|rmdir|del|erase|rd|mv|move|cp|copy|ln|tee|touch|mkdir|md|truncate|dd|install|rsync|chmod|chown|python[0-9.]*|py|node|perl|ruby|php|bash|sh|zsh|eval|exec|source|xargs|powershell|pwsh|cmd|iex|invoke-expression|start-process|remove-item|ri|set-content|sc|add-content|ac|out-file|new-item|ni|move-item|mi|copy-item|cpi|rename-item|rni|clear-content|set-item)($|[^a-z0-9_.-])'
[ "$recm" = 1 ] && rechome
ws_="weekstop="; cmd_s="${cmd//$ws_/}"   # weekstop=1x (the run's usage stop) is not the panel's stop=1
if [ "$ureq" != 1 ]; then
  case "$cmd_s" in *stop=1*)
    case "$cmd" in *.claude*|*autopilot*)
      # the writers: redirections, tee, the cmdlets, cp/mv; also (issue #43) the aliases sc/ac/ni, set-item, dd, install
      # and a script (python, node, perl, ruby, php: open(), WriteAllText, writeFile) that writes the same text
      swre='(^|[^a-z0-9_.-])(sc|ac|ni|set-item|dd|install|python[0-9.]*|py|node|perl|ruby|php)($|[^a-z0-9_.-])|open\(|::(write|append)all|writefile|write_text'
      case "$cmd" in *">"*|*tee*|*set-content*|*add-content*|*out-file*|*new-item*|*cp\ *|*copy*|*mv\ *|*move*) swre='' ;; esac
      if [ -z "$swre" ] || [[ $lcmd =~ $swre ]]; then
        gdeny "Autopilot flag guard: stop=1 is the panel's and phone app's stop; you may not write it yourself. A run ends when the user switches it off. If you believe it should end, say so to the user and keep working." stop-write
      fi ;;
    esac ;;
  esac
fi
shopt -u nocasematch
shopt -s nocasematch
re='(^|[^A-Za-z0-9_.-])(rm|unlink|rmdir|rd|del|erase|ri|remove-item|mv|move|mi|move-item|rename-item|ren|rni|find|git)([^A-Za-z0-9_-]|$)'
# a write of the flag (#85): a redirection, or a verb that writes a named file
wvre='>|(^|[^A-Za-z0-9_.-])(tee|tee-object|truncate|cp|copy|install|ln|dd|sed|perl|python[0-9.]*|py|node|ruby|php|set-content|sc|add-content|ac|clear-content|clc|out-file|new-item|ni|copy-item|cpi)([^A-Za-z0-9_-]|$)|::(write|append)all'
[[ $cmd =~ $re ]] || [[ $cmd =~ $wvre ]] || [ "$recm" = 1 ] || [ "$tw" = 1 ] || exit 0

scan() {   # scan <text> -> J: quoted text replaced by M<n>M (Mc<n>M when it names .claude; QS[n] holds it), comments
  local t="$1" e c st="" qa="" esc=0 pv="" i=0   # dropped. An escape (\ bash, ` PowerShell) works outside '...' only.
  t=${t//$sq/$X$sq}; t=${t//$dq/$X$dq}; t=${t//"$hs"/$X$hs}; [ -z "$E" ] || t=${t//"$E"/$X$E}
  split "$X" "$t"; t=""; OUT=()
  for e in "${SPL[@]}"; do
    if [ "$i" = 0 ]; then i=1; c=""
    else
      segs=$((segs + 1))
      if [ "$segs" -gt 4000 ]; then join; c="${J%"$N"*}"; [ "$c" != "$J" ] || c=""; OUT=("$c"); st=""; break; fi
      c="${e:0:1}"; e="${e:1}"
    fi
    if [ "$esc" = 1 ]; then esc=0   # an escaped character is a plain one
    elif [ -n "$c" ]; then
      case "$st" in
        "$hs") case "$e" in *"$N"*) st=""; c=""; e="$N${e#*"$N"}" ;; *) continue ;; esac ;;   # a comment ends with its line
        "$sq") [ "$c" != "$sq" ] || { qend; st=""; c=""; } ;;
        "$dq") case "$c" in "$dq") qend; st=""; c="" ;; "$E") [ -n "$e" ] || { esc=1; qa="$qa$c"; continue; } ;; esac ;;
        *)
          case "$c" in
            "$sq"|"$dq") st="$c"; c="" ;;
            "$E") if [ -z "$e" ]; then esc=1; continue; fi; [ "$ps" = 0 ] || c="" ;;   # bash keeps \ (C:\x, \rm)
            "$hs") case "$pv" in ''|[[:space:]]|"$N"|[\;\&\|\(\)\<\>])
                     case "$e" in *"$N"*) c=""; e="$N${e#*"$N"}" ;; *) st="$hs"; continue ;; esac ;;
                   esac ;;
          esac ;;
      esac
    fi
    if [ "$st" = "$sq" ] || [ "$st" = "$dq" ]; then qa="$qa$c$e"
    else e="$c$e"; OUT+=("$e"); [ -z "$e" ] || pv="${e:${#e}-1}"; fi
  done
  { [ "$st" = "$sq" ] || [ "$st" = "$dq" ]; } && qend
  join; OUT=(); SPL=()
}
qend() {   # the quoted text qa becomes a placeholder
  local k=${#QS[@]}; QS[k]="$qa"
  # c: it names .claude or a record folder, or holds a tripwire verb (a bash -c script): its command is examined
  if [[ $qa == *.claude* ]] || [[ $qa == *autopilot-stopreq* ]] || [[ $qa == *autopilot-pace-override* ]] || [[ $qa == *autopilot-unlockreq* ]] || [[ $qa == *autopilot-startreq* ]] \
    || { [ "$tw" = 1 ] && [[ $qa =~ $twre ]]; }; then OUT+=("${M}c$k$M"); else OUT+=("$M$k$M"); fi
  qa=""; pv=_
}
unq() {   # unq <word> -> U: placeholders replaced by their quoted text
  local w="$1" a b x k=0
  while [ "$k" -lt 64 ] && [[ $w == *"$M"*"$M"* ]]; do
    k=$((k + 1)); a="${w%%"$M"*}"; b="${w#*"$M"}"; x="${b%%"$M"*}"; b="${b#*"$M"}"; x="${x#c}"
    case "$x" in ''|*[!0-9]*) break ;; esac
    w="$a${QS[x]}$b"
  done
  U="$w"
}
npath() {   # npath <path> -> NC[0..nn-1]: components (. and empty dropped, x/.. folded); na=1: absolute
  local t="$1" c
  if [[ $t =~ $drv ]]; then t="/${BASH_REMATCH[1]}${BASH_REMATCH[2]}"; fi
  na=0; case "$t" in /*) na=1 ;; esac
  NC=(); nn=0
  split / "$t"
  for c in "${SPL[@]}"; do
    case "$c" in
      ''|.) ;;
      ..) if [ "$nn" -gt 0 ] && [ "${NC[nn-1]}" != .. ]; then nn=$((nn - 1)); elif [ "$na" = 0 ]; then NC[nn]=..; nn=$((nn + 1)); fi ;;
      *) NC[nn]="$c"; nn=$((nn + 1)) ;;
    esac
  done
}
drv='^([A-Za-z]):(/.*)?$'
setcwd() {   # setcwd <path>: the shell's directory ("" or not absolute: unknown)
  cwd=""; [ -n "$1" ] || return 0
  npath "$1"; [ "$na" = 1 ] || return 0
  local IFS=/; cwd="/${NC[*]:0:nn}"
}
classify() {   # classify <word> -> R: flag | dir | claude (globs after a literal .claude match); X: on | stop (exact
  R=""; X=""; P0=0   # names, for writes); P0=1: the project root. Variables, ~ and substitutions never match.
  cb=$((cb - 1)); [ "$cb" -ge 0 ] || return 0
  local t="${1//"$B"/$sl}" i dw=0
  t="${t//"$bs"/$sl}"
  case "$t" in *'$'*|'~'*|*"$bt"*) return 0 ;; */) dw=1 ;; esac   # dw: a trailing / names folders only
  npath "$t"
  if [ "$na" = 0 ]; then [ -n "$cwd" ] || return 0; npath "$cwd/$t"; fi
  [ "$nn" -ge "$rn" ] || return 0
  i=0; while [ "$i" -lt "$rn" ]; do [[ ${NC[i]} == "${RC[i]}" ]] || return 0; i=$((i + 1)); done
  [ "$nn" -gt "$rn" ] || { P0=1; return 0; }
  [ "$nn" -le $((rn + 3)) ] && [[ ${NC[rn]} == .claude ]] || return 0
  case $((nn - rn)) in
    1) R=claude ;;
    2) [[ autopilot == ${NC[rn+1]} ]] && R=dir ;;
    3) [ "$dw" = 0 ] && [[ autopilot == ${NC[rn+1]} ]] && [[ on == ${NC[rn+2]} ]] && R=flag
       if [[ ${NC[rn+1]} == autopilot ]]; then case "${NC[rn+2]}" in on) X=on ;; stop) X=stop ;; esac; fi ;;
  esac
  return 0
}
expand() {   # expand <word> -> CANDS: brace lists expanded (at most 16 words)
  CANDS=("$1")
  case "$1" in *"{"*,*"}"*) ;; *) return 0 ;; esac
  local k=0 t pre rest body post a ch out
  while [ "$k" -lt 4 ]; do
    k=$((k + 1)); ch=0; out=()
    for t in "${CANDS[@]}"; do
      case "$t" in
        *"{"*,*"}"*)
          pre="${t%%"{"*}"; rest="${t#*"{"}"; body="${rest%%"}"*}"; post="${rest#*"}"}"
          case "$body" in *,*) split , "$body"; for a in "${SPL[@]}"; do out+=("$pre$a$post"); done; ch=1; continue ;; esac ;;
      esac
      out+=("$t")
    done
    CANDS=("${out[@]}"); [ "$ch" = 1 ] && [ "${#CANDS[@]}" -le 16 ] || break
  done
}
near() {   # near <unquoted word>: it can name .claude (it says so, or the shell is inside .claude)
  case "$1" in *.claude*) return 0 ;; esac
  case "$cwd/" in "$rp/.claude/"*) return 0 ;; esac
  return 1
}
guarded() {   # guarded <word>: it names the flag, the state folder or .claude
  local c; unq "$1"; near "$U" || return 1
  expand "$U"; for c in "${CANDS[@]}"; do classify "$c"; [ -n "$R" ] && return 0; done
  return 1
}
wr() {   # wr <word>: a write — of the stop file (a recorded stop) or of the flag (denied, #85; touch changes only its time)
  local c; unq "$1"; near "$U" || return 0
  expand "$U"; for c in "${CANDS[@]}"; do classify "$c"; case "$X" in stop) [ "$ureq" = 1 ] && stopped=1 ;; on) [ "$wtouch" = 1 ] || wf=1 ;; esac; done
}
# wscript: a script word of W[j+1..] (python -c, node -e, perl -e, …) that calls a write (open(…, 'w'/'a'/'x'), write,
# writeFile, file_put_contents, perl's '>' mode) and names the flag: a write of the flag (#85). A read passes.
wsre="open[[:space:]]*[(][^)]*[$sq$dq][wax][bt+]*[$sq$dq]|write|truncate|file_put_contents|[$sq$dq][+]?>>?[$sq$dq]"
wscript() {
  local k=$((j + 1)) x s
  while [ "$k" -lt "$n" ]; do
    unq "${W[k]}"; x="$U"; k=$((k + 1))
    [[ $x =~ $wsre ]] || continue
    x="${x//"$B"/$sl}"
    for s in "$dq" "$sq" '(' ')' ',' ';' '=' '[' ']' '{' '}' '+' "$bt" '<' '>'; do x="${x//"$s"/ }"; done
    split "$ws$N" "$x"
    for s in "${SPL[@]}"; do [ -n "$s" ] && wr "$s"; done
  done
}
words() {   # words <text> -> W: words; RT: redirection targets (> and >>)
  local x="$1" w r=0
  x=${x//">"/ > }; x=${x//"<"/ < }
  [ "$ps" = 0 ] || x=${x//,/ }
  W=(); RT=()
  split "$ws" "$x"
  [ "${#SPL[@]}" -le 512 ] || SPL=("${SPL[@]:0:512}")   # at most 512 words of one command
  for w in "${SPL[@]}"; do
    case "$w" in '>') r=2; continue ;; '<') r=1; continue ;; esac
    if [ "$r" = 2 ]; then RT+=("$w"); r=0; continue; fi
    if [ "$r" = 1 ]; then r=0; continue; fi
    W+=("$w")
  done
}
asg='^[A-Za-z_][A-Za-z0-9_]*='
psv='^\$[A-Za-z_][A-Za-z0-9_:]*([-+*/]?=)?(.*)$'; pseq='^[-+*/]?=$'   # a PowerShell assignment: $x = / $x += / $x=
cdre='(^|[[:space:]])(cd|chdir|pushd|popd|sl|set-location|push-location|pop-location)([[:space:]]|$)'
resub="\\\$\\(\\([^()]*\\)\\)|\\\$\\([^()]*\\)|[!@+*?]\\([^()]*\\)"   # $(( )), $( ), extglob !( ) @( ) +( ) *( ) ?( )
rebt="${bt}[^${bt}]*$bt"; renet='::([A-Za-z]+)\('; sep='[|&;()]'; brc='[{}]'; dl='$_'
twre='(^|[^A-Za-z0-9_.-])(git|rm|ri|remove-item|del|erase|rd|rmdir|terraform|tofu|kubectl|helm|vercel|netlify|fly|flyctl|firebase|gh|npx|pnpx|bunx|bun|python|python3|py|npm|pnpm|yarn|cargo|poetry|flit|uv|vsce|twine|gem|docker|podman|dotnet)([^A-Za-z0-9_-]|$)'
recpart() {   # recpart <mode>: the record folders in this simple command (W, RT), see the note at recword
  local w x s vb="" mut=0 i
  local -a rw=()
  for w in "${RT[@]}"; do case "$w" in /dev/null|1|2|nul|'$null') ;; *) mut=1 ;; esac; done
  for w in "${W[@]}"; do   # the verb: the first word that is no prefix, option, assignment or number
    case "$w" in then|do|else|elif|if|while|until|'!'|'{'|'}'|time|exec|nohup|builtin|command|nice|doas|sudo|env|timeout|-*|*=*|[0-9]*) ;;
      *) unq "$w"; vb="${U//"$B"/$sl}"; vb="${vb//"$bs"/$sl}"; vb="${vb##*/}"; case "$vb" in *.exe) vb="${vb:0:${#vb}-4}" ;; esac; break ;;
    esac
  done
  case "$vb" in git|gh) return 0 ;; esac
  x=" $vb "; [[ $x =~ $mre ]] && mut=1
  for w in "${W[@]}"; do
    case "$vb:$w" in sed:--in-place*|sed:-[!-]*i*|find:-delete|find:-exec|find:-execdir|find:-ok|find:-okdir) mut=1 ;; esac
  done
  for w in "${W[@]}" "${RT[@]}"; do
    unq "$w"; case "$U" in *autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) ;; *) continue ;; esac
    x="${U//"$B"/$sl}"; x="${x//"$N"/ }"
    for s in "$dq" "$sq" ';' '|' '&' '(' ')' '<' '>' '=' ','; do x="${x//"$s"/ }"; done
    for s in $x; do case "$s" in *autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) rw+=("$s") ;; esac; done
  done
  [ "${#rw[@]}" -gt 0 ] || { [ "$mut" = 0 ] || recmut=1; return 0; }
  if [ "$mut" = 1 ]; then recmut=1; for s in "${rw[@]}"; do recword "$s"; done
  else RECP+=("${rw[@]}"); fi
}
# Tripwire (issue #32; yurukusa's "108 hours unattended" reported rm -rf src/ and a push to main in unattended runs).
# While the flag exists, each simple command (the same parse as the flag guard: quotes, comments and heredoc bodies are
# data; ; && || | split; bash -c, powershell -Command, cmd /c scripts too; subagents pass this hook as well) is denied
# with its reason and the safe way when it is:
#   git push, any form, but --dry-run/-n: a run never pushes (SKILL.md: no push); pushing is the user's step
#   git reset --hard; git checkout/restore with a whole-tree pathspec (. ./ * :/ :(top) or a path at or above the
#   project root; restore --staged alone only unstages); git clean -f/--force with no pathspec or a whole-tree one
#   rm with -r/-R/--recursive (with or without -f: with no terminal rm asks nothing), Remove-Item (ri, rm, del, erase,
#   rd, rmdir in PowerShell) with -Recurse, aimed at: the project root, a folder holding it (.., /, C:\, ~ as a path
#   above it), the contents of one of those (*, ./*, .*), the root's .git, the home folder (~, $HOME, ${HOME},
#   $env:USERPROFILE, $env:HOME) or a drive root
# Allowed on purpose (a false deny costs more than a miss): git push --dry-run; git reset --soft/--mixed;
#   git checkout/restore of named paths, git checkout <branch>, git restore --staged .; git clean -n, git clean -f
#   <named paths> (build/, a scratch folder); rm -rf of anything else: node_modules, dist, build, __pycache__,
#   .pytest_cache, src/*, a temp or scratch path, "$TMPDIR/x" and every other variable, $( ) or glob word; rm without
#   -r; Remove-Item with -Include/-Filter/-WhatIf; . or * when the shell's directory is elsewhere or unknown (after a
#   cd to a variable); xargs/find -delete/eval/scripts; cmd's rd /s and del.
twpush="Autopilot tripwire: no git push while a run is on. Pushing is the user's step: list it in the report under 'Waiting for you' (branch and remote) and keep committing locally. git push --dry-run is allowed."
twforce="Autopilot tripwire: a force or deleting push (--force, -f, --force-with-lease, +refspec, --delete, --mirror) rewrites the remote's history, and no push happens while a run is on. Pushing is the user's step: list it in the report under 'Waiting for you'."
twgitm="Autopilot tripwire: this throws away uncommitted work, yours and the user's (git reset --hard, checkout or restore of the whole tree, git clean -f). Use git stash (git stash pop brings it back), or revert one file: git restore <file> or git checkout -- <file>; for untracked files run git clean -n and remove the named paths."
twpubm="Autopilot tripwire: this publishes or merges beyond the local repository (a PR merge, a release, a package or image upload), and nothing is published while a run is on. It is the user's step: list it in the log under 'Waiting for you' (what and where) and go on locally. A --dry-run is allowed."
twaddm="Autopilot tripwire: this stages every change in the tree (git add -A / --all / . / :/, git commit -a), and that sweeps in files that are not this run's: the user's untracked or unrelated work. Stage what you changed by name (git add <paths>), then commit."
twrefm="Autopilot tripwire: the run's start tag (autopilot-start-*) is its rollback point and its autopilot/* branch holds its work; neither is yours to delete. If one should go, list it under 'Waiting for you' for the user."
twrmm="Autopilot tripwire: this recursive removal would delete the project root (or a folder holding it), its .git, the home folder or a drive root. Remove only what you mean by name (build output, node_modules, a scratch or temp folder); to undo changes use git stash or git restore <file>."
twroot() {   # twroot <path>: it names the project root, a folder holding it, or (x/*, *, .*) the contents of one
  local t="$1" i
  case "$t" in *'$'*|'~'*|*"$bt"*) return 1 ;; esac
  case "$t" in '*'|'.*') t=. ;; */'*'|*/'.*') t="${t%/*}"; [ -n "$t" ] || t=/ ;; esac
  npath "$t"
  if [ "$na" = 0 ]; then [ -n "$cwd" ] || return 1; npath "$cwd/$t"; fi
  [ "$nn" -le "$rn" ] || return 1
  i=0; while [ "$i" -lt "$nn" ]; do [[ ${NC[i]} == "${RC[i]}" ]] || return 1; i=$((i + 1)); done
  return 0
}
twtree() {   # twtree <pathspec>: git's whole tree (or the root, or above it)
  local t="${1//"$B"/$sl}"; t="${t//"$bs"/$sl}"
  case "$t" in .|./|'*'|./'*'|:/|:/.|:/'*'|':(top)'|':(top).'|':(top)*') return 0 ;; esac
  twroot "$t"
}
twdel() {   # twdel <word>: removing it recursively takes the root (or above), the root's .git, or the home folder
  local t="${1//"$B"/$sl}" i
  t="${t//"$bs"/$sl}"
  case "$t" in '~'|'~/'|'~/*'|'$HOME'|'$HOME/'|'$HOME/*'|'${HOME}'|'${HOME}/'|'${HOME}/*'|'$env:USERPROFILE'|'$env:USERPROFILE/'|'$env:USERPROFILE/*'|'$env:HOME'|'$env:HOME/'|'$env:HOME/*') return 0 ;; esac
  # a drive root (C:\, D:/*) is one whatever drive the project is on (twroot below only sees the project's own drive)
  case "$t" in [A-Za-z]:/|[A-Za-z]:/'*'|[A-Za-z]:/'.*') return 0 ;; esac
  twroot "$t" && return 0
  case "$t" in *'$'*|'~'*|*"$bt"*) return 1 ;; esac
  npath "$t"; if [ "$na" = 0 ]; then [ -n "$cwd" ] || return 1; npath "$cwd/$t"; fi
  [ "$nn" = $((rn + 1)) ] && [[ ${NC[rn]} == .git ]] || return 1
  i=0; while [ "$i" -lt "$rn" ]; do [[ ${NC[i]} == "${RC[i]}" ]] || return 1; i=$((i + 1)); done
  return 0
}
twpub() {   # twpub: W[j] is gh, a package tool or a Python running one; which words decide depends on the tool
  local k=$((j + 1)) a w1="" w2="" v="${v%.cmd}" pubw=0 pushw=0 prodw=0 pw=""
  v="${v%.ps1}"
  case "$v" in
    npx|pnpx|bunx)   # npx vsce publish: the tool is the first word that is not an option (@scope/tool@1 is tool)
      while [ "$k" -lt "$n" ]; do unq "${W[k]}"; k=$((k + 1)); case "$U" in -*) ;; *) v="${U##*/}"; v="${v%%@*}"; break ;; esac; done ;;
    python|python3|py)   # python -m twine upload
      unq "${W[k]:-}"; [ "$U" = -m ] || return 0
      unq "${W[k+1]:-}"; [ "$U" = twine ] || return 0
      v=twine; k=$((k + 2)) ;;
  esac
  while [ "$k" -lt "$n" ]; do
    unq "${W[k]}"; a="$U"; k=$((k + 1))
    case "$a" in
      --dry-run) return 0 ;;
      --push|--push=true) pushw=1 ;;
      --prod|--production|--prod=true) prodw=1 ;;
      --dry-run=*|--dry-run) return 0 ;;
      -*) case "$v:$a" in   # options that take a value, where the value could be read as the verb
            gh:-R|gh:--repo|cargo:--manifest-path|cargo:--registry|twine:-r|twine:--repository|twine:--repository-url) k=$((k + 1)) ;;
            kubectl:-n|kubectl:--namespace|kubectl:--context|kubectl:-f|kubectl:--filename|helm:-n|helm:--namespace|terraform:-chdir|fly:-a|flyctl:-a|fly:--app|flyctl:--app|firebase:--project) k=$((k + 1)) ;;
          esac ;;
      *) if [ -z "$w1" ]; then w1="$a"; elif [ -z "$w2" ]; then w2="$a"; fi
         if [ "$a" = publish ]; then   # npm -w web run publish runs a script; view/info read about the package
           case "$pw" in run|run-script|exec|x|dlx|view|info|show|install|i|add|why|help|docs) ;; *) pubw=1 ;; esac
         fi
         [ "$a" = push ] && pushw=1; pw="$a" ;;
    esac
  done
  case "$v" in
    # npm -w web publish, pnpm --filter web publish, pnpm -r publish: an option's value can come before the verb, so
    # "publish" anywhere counts, unless the first word runs or reads something (npm run publish runs a script)
    npm|pnpm|yarn|poetry|flit|uv|vsce|bun)
      case "$w1" in run|run-script|exec|x|dlx|install|i|add|ci|view|info|show|search|ls|list|docs|pack|why|help) return 0 ;; esac
      [ "$pubw" = 1 ] || return 0 ;;
    docker|podman)   # docker push, docker image push, docker compose push, docker buildx build --push
      [ "$pushw" = 1 ] || return 0 ;;
    # deploys: they change a live system (P3 of the rules audit); plans, diffs, gets and --dry-run pass
    terraform|tofu) case "$w1" in apply|destroy|import|taint|untaint) ;; state) case "$w2" in rm|mv|push|replace-provider) ;; *) return 0 ;; esac ;; *) return 0 ;; esac ;;
    kubectl) case "$w1" in apply|delete|create|replace|patch|scale|edit|annotate|label|drain|cordon|set) ;; rollout) case "$w2" in restart|undo|resume) ;; *) return 0 ;; esac ;; *) return 0 ;; esac ;;
    helm) case "$w1" in install|upgrade|uninstall|delete|rollback) ;; *) return 0 ;; esac ;;
    vercel) [ "$prodw" = 1 ] || [ "$w1" = promote ] || return 0 ;;   # a preview deploy is not production
    netlify) [ "$w1" = deploy ] && [ "$prodw" = 1 ] || return 0 ;;
    fly|flyctl|firebase) [ "$w1" = deploy ] || return 0 ;;
    *) case "$v:$w1:$w2" in
         gh:pr:merge|gh:release:create|gh:release:upload|gh:release:edit|gh:release:delete|gh:repo:delete|gh:repo:archive) ;;
         cargo:publish:*|twine:upload:*|gem:push:*|dotnet:nuget:push) ;;
         *) return 0 ;;
       esac ;;
  esac
  gdeny "$twpubm" tripwire-publish
}
twgit() {   # twgit: W[j] is git
  local k sub="" a force=0 dry=0 stg=0 wt=0 pos=0 whole=0 eo=0 i all=0 upd=0
  k=$((j + 1))
  while [ "$k" -lt "$n" ]; do   # global options, then the subcommand
    unq "${W[k]}"; k=$((k + 1))
    case "$U" in -C|-c|--git-dir|--work-tree|--namespace|--super-prefix|--config-env|--exec-path) k=$((k + 1)) ;; -*) ;; *) sub="$U"; break ;; esac
  done
  case "$sub" in
    branch|tag|update-ref)   # deleting the run's rollback point or branches (rules audit #47, S16)
      local del=0 w
      while [ "$k" -lt "$n" ]; do
        unq "${W[k]}"; w="$U"; k=$((k + 1))
        case "$sub:$w" in
          branch:-d|branch:-D|branch:--delete|tag:-d|tag:--delete|update-ref:-d) del=1 ;;
          branch:-[a-zA-Z]*[dD]*) case "$w" in --*) ;; *) del=1 ;; esac ;;
          *:-*) ;;
          *) [ "$del" = 1 ] || continue
             case "$sub:$w" in
               branch:autopilot/*|branch:refs/heads/autopilot/*|tag:autopilot-start-*|tag:refs/tags/autopilot-start-*|update-ref:refs/tags/autopilot-start-*|update-ref:refs/heads/autopilot/*)
                 gdeny "$twrefm" tripwire-git ;;
             esac ;;
        esac
      done
      return 0 ;;
    push|reset|checkout|restore|clean|add|commit) ;;
    *) return 0 ;;
  esac
  while [ "$k" -lt "$n" ]; do
    unq "${W[k]}"; a="$U"; k=$((k + 1))
    if [ "$eo" = 0 ]; then
      case "$sub:$a" in
        *:--) eo=1; continue ;;
        push:--dry-run|clean:--dry-run) dry=1; continue ;;
        push:--force|push:--force=*|push:--force-with-lease|push:--force-with-lease=*|push:--force-if-includes|push:--mirror|push:--delete|clean:--force) force=1; continue ;;
        push:-o|push:--push-option|push:--repo|push:--receive-pack|push:--exec|clean:--exclude|checkout:--orphan|checkout:-b|restore:--source) k=$((k + 1)); continue ;;
        reset:--hard) gdeny "$twgitm" tripwire-git ;;
        add:--all|add:-A) all=1; continue ;;   # sweeping only without a pathspec (rules audit #47)
        commit:--all) gdeny "$twaddm" tripwire-add ;;
        add:--update|add:-u) upd=1; continue ;;
        add:--dry-run|add:-n) return 0 ;;
        commit:-m|commit:-F|commit:-c|commit:-C|commit:--file|commit:--author|commit:--date|commit:--fixup|commit:--squash|commit:--cleanup|commit:-t|commit:--template|commit:--trailer) k=$((k + 1)); continue ;;
        restore:--staged) stg=1; continue ;;
        restore:--worktree) wt=1; continue ;;
        *:--*) continue ;;
        *:-?*)   # a short-option cluster (case matters here: restore -s <tree> but -S staged)
          i=1; while [ "$i" -lt "${#a}" ]; do
            case "$sub" in
              push) [ "${a:i:1}" = n ] && dry=1; [ "${a:i:1}" = f ] && force=1; [ "${a:i:1}" = d ] && force=1 ;;
              clean) [ "${a:i:1}" = n ] && dry=1; [ "${a:i:1}" = f ] && force=1; [ "${a:i:1}" = e ] && [ "$i" = $(( ${#a} - 1 )) ] && k=$((k + 1)) ;;
              restore) [ "${a:i:1}" = S ] && stg=1; [ "${a:i:1}" = W ] && wt=1; [ "${a:i:1}" = s ] && [ "$i" = $(( ${#a} - 1 )) ] && k=$((k + 1)) ;;
              checkout) case "${a:i:1}" in b|B) [ "$i" = $(( ${#a} - 1 )) ] && k=$((k + 1)) ;; esac ;;
              add) case "${a:i:1}" in A) all=1 ;; u) upd=1 ;; n) return 0 ;; esac ;;
              # -S<keyid>, -u<mode>: the rest of the cluster is the value; -m/-F/-c/-C/-t at the end take the next word
              commit) case "${a:i:1}" in a) gdeny "$twaddm" tripwire-add ;; S|u) break ;; m|F|c|C|t) [ "$i" = $(( ${#a} - 1 )) ] && k=$((k + 1)); break ;; esac ;;
            esac
            i=$((i + 1))
          done
          continue ;;
      esac
    fi
    case "$sub" in push) case "$a" in +*) force=1 ;; esac ;; esac
    pos=1
    if [ "$sub" = add ]; then   # git add . is the whole tree only at the root (from a sub-folder it is that folder)
      case "$a" in :/|:/.|:/'*'|':(top)'|':(top).'|':(top)*') whole=1 ;; *) twroot "$a" && whole=1 ;; esac
    else twtree "$a" && whole=1; fi
  done
  case "$sub" in
    push) [ "$dry" = 1 ] && return 0; [ "$force" = 1 ] && gdeny "$twforce" tripwire-push; gdeny "$twpush" tripwire-push ;;
    checkout) [ "$whole" = 1 ] && gdeny "$twgitm" tripwire-git ;;
    add) { [ "$all" = 1 ] && [ "$pos" = 0 ]; } && gdeny "$twaddm" tripwire-add   # -A with no pathspec, or . / :/ / *
         [ "$whole" = 1 ] && [ "$upd" = 0 ] && gdeny "$twaddm" tripwire-add ;;   # at the root (-u: tracked files only)
    restore) [ "$whole" = 1 ] && { [ "$stg" = 0 ] || [ "$wt" = 1 ]; } && gdeny "$twgitm" tripwire-git ;;
    clean) [ "$force" = 1 ] && [ "$dry" = 0 ] && { [ "$pos" = 0 ] || [ "$whole" = 1 ]; } && gdeny "$twgitm" tripwire-git ;;
  esac
  return 0
}
twrm() {   # twrm <ps>: W[j] is rm (bash) or Remove-Item or one of its aliases (PowerShell)
  local k w o rec=0 eo=0 nar=0
  local -a tg=()
  k=$((j + 1))
  while [ "$k" -lt "$n" ]; do
    w="${W[k]}"; k=$((k + 1))
    if [ "$eo" = 0 ]; then
      case "$w" in
        --) eo=1; continue ;;
        -?*)
          if [ "$1" = 1 ]; then
            o="${w#-}"; o="${o%%:*}"
            case "$o" in
              r|re|rec|recu|recur|recurs|recurse) rec=1 ;;
              path|literalpath|lp|pspath) tg+=("${W[k]:-}"); k=$((k + 1)) ;;
              filter|include) nar=1; k=$((k + 1)) ;;
              whatif|wi) nar=1 ;;
              exclude|credential|stream|erroraction|ea|warningaction|wa|errorvariable|ev|outvariable|ov|informationaction|infa) k=$((k + 1)) ;;
            esac
          else
            case "$w" in --recursive) rec=1 ;; --*) ;; *[rR]*) rec=1 ;; esac
          fi
          continue ;;
      esac
    fi
    tg+=("$w")
  done
  [ "$rec" = 1 ] && [ "$nar" = 0 ] || return 0
  for w in "${tg[@]}"; do unq "$w"; twdel "$U" && gdeny "$twrmm" tripwire-rm; done
  return 0
}
check() {   # check <text> <mode: b bash, p PowerShell, c cmd> <depth>: every simple command of the text
  local m="$1" ps=0 E="$B" cwd="$cwd" first=1 lead p t pre c c2 l1 w k q re sx
  local -a parts
  case "$2" in p) ps=1; E="$bt" ;; c) ps=1; E="" ;; esac
  if [ "$ps" = 1 ]; then   # here-string bodies and <# #> comments are data
    for q in "$sq" "$dq"; do
      k=0
      while [ "$k" -lt 8 ] && [[ $m == *"@$q$N"* ]]; do
        k=$((k + 1)); pre="${m%%"@$q$N"*}"; t="${m:${#pre}+3}"
        c="${t%%"$N$q@"*}"; if [ "$c" != "$t" ]; then t="${t:${#c}+3}"; else t=""; fi
        m="$pre$q$q$t"
      done
    done
    k=0; while [ "$k" -lt 64 ] && [[ $m == *"<#"* ]]; do
      k=$((k + 1)); pre="${m%%"<#"*}"; t="${m#*"<#"}"
      case "$t" in *"#>"*) m="$pre ${t#*"#>"}" ;; *) m="$pre" ;; esac
    done
  else   # heredoc bodies are data (<<EOF, <<'EOF', <<"EOF", <<\EOF, <<-EOF with an indented end)
    k=0; while [ "$k" -lt 8 ] && [[ $m == *"$N "* ]]; do k=$((k + 1)); m=${m//"$N "/$N}; done
    re="(^|[^<])<<-?[[:space:]]*[$sq$dq$B]?([A-Za-z_][A-Za-z0-9_]*)[$sq$dq]?"; k=0
    while [ "$k" -lt 8 ] && [[ $m =~ $re ]]; do
      k=$((k + 1)); w="${BASH_REMATCH[0]}"; c="${BASH_REMATCH[2]}"
      pre="${m%%"$w"*}"; t="${m:${#pre}+${#w}}"; pre="$pre${BASH_REMATCH[1]} "
      l1="${t%%"$N"*}"; [ "$l1" != "$t" ] || { m="$pre$t"; continue; }
      t="${t:${#l1}}$N"; c2="${t%%"$N$c$N"*}"
      if [ "$c2" != "$t" ]; then t="${t:${#c2}+${#c}+1}"; else t=""; fi
      m="$pre$l1$t"
    done
  fi
  scan "$m"; m="$J"; J=""
  m=${m//"$B"/$sl}   # Windows separators become /
  if [ "$ps" = 1 ]; then   # a .NET call: [IO.File]::WriteAllText(x, y) reads as a command with its arguments
    k=0; while [ "$k" -lt 16 ] && [[ $m =~ $renet ]]; do k=$((k + 1)); m="${m/"${BASH_REMATCH[0]}"/::${BASH_REMATCH[1]} }"; done
    re="$resub"
  else re="$resub|$rebt"; fi
  k=0; while [ "$k" -lt 64 ] && [[ $m =~ $re ]]; do   # never a literal path
    k=$((k + 1)); sx="${BASH_REMATCH[0]}"; m="${m/"$sx"/$dl}"
    if [ "$recm" = 1 ]; then   # a substitution naming a record folder: ambiguous; one that changes something counts
      unq "$sx"; case "$U" in *autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) RECP+=("$U"); [[ $U =~ $mre ]] && recmut=1 ;; esac
    fi
  done
  m=${m//">|"/>}; m=${m//">&"/>}; m=${m//"&>"/>}; m=${m//"|&"/|}
  m=${m//"&&"/$Y}; m=${m//"||"/$Y}; m=${m//$sep/$Y}; m=${m//$N/$Y}; [ "$ps" = 0 ] || m=${m//$brc/$Y}
  split "$Y" "$m"; parts=("${SPL[@]}"); m=""; SPL=()
  for p in "${parts[@]}"; do
    case "$p" in *[![:space:]]*) ;; *) continue ;; esac
    lead=$first; first=0
    case "$p" in *.claude*|*"$M"c*|*find*|*autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) ;; *)   # only a command naming
      U=""; case "$p" in *"$M"*) unq "$p" ;; esac   # .claude or a record folder (quoted parts glued into a word: .clau""de),
      case "$U" in *.claude*|*autopilot-stopreq*|*autopilot-pace-override*|*autopilot-unlockreq*|*autopilot-startreq*) ;; *)   # running find or cd, or a tripwire verb can matter
        case "$cwd/" in "$rp/.claude/"*) ;; *)
          [[ $p =~ $cdre ]] || { [ "$tw" = 1 ] && [[ $p =~ $twre ]]; } || continue ;; esac ;; esac ;;
    esac
    budget=$((budget - 1)); [ "$budget" -ge 0 ] || return 0   # at most 200 such commands are examined
    words "$p"; n=${#W[@]}; j=0
    [ "$recm" = 1 ] && recpart
    while [ "$j" -lt "$n" ]; do   # words before the verb
      w="${W[j]}"
      if [ "$ps" = 1 ] && [[ $w =~ $psv ]]; then   # PowerShell: $x = <command>, $x=<command> (the target is no verb)
        if [ -n "${BASH_REMATCH[1]}" ]; then
          if [ -n "${BASH_REMATCH[2]}" ]; then W[j]="${BASH_REMATCH[2]}"; else j=$((j + 1)); fi
          continue
        fi
        [ -z "${BASH_REMATCH[2]}" ] && [[ ${W[j+1]:-} =~ $pseq ]] && { j=$((j + 2)); continue; }
        break
      fi
      case "$w" in
        then|do|else|elif|if|while|until|'!'|'{'|'}'|time|exec|nohup|builtin|command|nice|doas|sudo|env|timeout)
          j=$((j + 1))
          while [ "$j" -lt "$n" ]; do
            o="${W[j]}"
            case "$o" in
              -?*) j=$((j + 1)); case "$w:$o" in env:-C|env:-C?*|env:--chdir*) for w in "${RT[@]}"; do wr "$w"; done; continue 3 ;; esac   # env -C: another directory, this command only (its redirections still open here)
                   case "$w:$o" in sudo:-[ughpCUrtD]|env:-[uCS]|nice:-n|timeout:-[sk]) j=$((j + 1)) ;; esac ;;
              *=*) [ "$w" = env ] || break; j=$((j + 1)) ;;
              *) break ;;
            esac
          done
          [[ $w == timeout ]] && [ "$j" -lt "$n" ] && j=$((j + 1)) ;;
        *=*) [[ $w =~ $asg ]] || break; j=$((j + 1)) ;;
        *) break ;;
      esac
    done
    [ "$j" -lt "$n" ] || { for w in "${RT[@]}"; do wr "$w"; done; continue; }
    unq "${W[j]}"; v="${U//"$B"/$sl}"; v="${v//"$bs"/$sl}"; v="${v##*/}"; case "$v" in *.exe) v="${v:0:${#v}-4}" ;; esac
    k=$((j + 1)); sc=""
    case "$v" in   # bash -c, powershell -Command, cmd /c: their script is checked the same way
      bash|sh|zsh|dash|ksh)
        while [ "$k" -lt "$n" ]; do
          o="${W[k]}"; k=$((k + 1))
          case "$o" in -c|-[a-z]c|-[a-z][a-z]c) [ "$k" -lt "$n" ] && { unq "${W[k]}"; sc="b$U"; }; break ;; -o|+o) k=$((k + 1)) ;; [-+]?*) ;; *) break ;; esac
        done ;;
      powershell|pwsh|cmd)
        while [ "$k" -lt "$n" ]; do
          o="${W[k]}"; k=$((k + 1))
          case "$v:$o" in
            cmd:/c|cmd:/k|cmd://c|cmd://k) sc=c; break ;; cmd:/?|cmd://?) ;;
            *:-c|*:-command) sc=p; break ;;
            *:-executionpolicy|*:-ep|*:-ex|*:-windowstyle|*:-workingdirectory|*:-wd|*:-outputformat|*:-inputformat|*:-version) k=$((k + 1)) ;;
            *:-?*) [ "$v" != cmd ] || break ;;
            *) break ;;
          esac
        done
        if [ -n "$sc" ]; then while [ "$k" -lt "$n" ]; do unq "${W[k]}"; sc="$sc $U"; k=$((k + 1)); done; fi ;;
      cd|chdir|pushd|popd|sl|set-location|push-location|pop-location)   # the shell's directory: only a leading literal cd
        o=""; case "$v" in popd|pop-location) k=$n ;; esac
        while [ "$k" -lt "$n" ]; do
          w="${W[k]}"; k=$((k + 1))
          case "$w" in -path|-literalpath|-lp) o="${W[k]:-}"; break ;; -?*) ;; *) o="$w"; break ;; esac
        done
        unq "$o"; t="${U//"$B"/$sl}"; t="${t//"$bs"/$sl}"
        case "$lead:$t" in 1:|1:-|*'$'*|1:'~'*|*"$bt"*|0:*) setcwd "" ;; *)
          npath "$t"; if [ "$na" = 1 ]; then setcwd "$t"; elif [ -n "$cwd" ]; then setcwd "$cwd/$t"; else setcwd ""; fi ;;
        esac
        continue ;;
    esac
    if [ -n "$sc" ]; then [ "$3" -lt 3 ] && check "${sc:1}" "${sc:0:1}" $(( $3 + 1 )); continue; fi
    if [ "$tw" = 1 ]; then   # the tripwire (issue #32)
      case "$v" in
        git) twgit ;;
        terraform|tofu|kubectl|helm|vercel|netlify|fly|flyctl|firebase|gh|npx|pnpx|bunx|npm|npm.cmd|pnpm|pnpm.cmd|yarn|yarn.cmd|bun|cargo|poetry|flit|uv|vsce|twine|gem|docker|podman|dotnet|python|python3|py) twpub ;;
        rm) [ "$2" = c ] || twrm "$ps" ;;
        ri|remove-item|del|erase|rd|rmdir) [ "$2" = p ] && twrm 1 ;;
      esac
    fi
    case "$v" in
      rm|unlink|rmdir|rd|del|erase|ri|remove-item) kind=del ;;
      mv) kind=mv ;;
      move|mi|move-item|rename-item|ren|rni) kind=psmv ;;
      cp|copy|cpi|copy-item|install|ln) kind=cp ;;
      touch|tee|tee-object|truncate) kind=wall ;;
      new-item|ni|set-content|add-content|out-file|clear-content|clc|*::writeall*|*::appendall*) kind=w1 ;;
      sc|ac) kind=""; [ "$ps" = 1 ] && kind=w1 ;;   # PowerShell's Set-Content and Add-Content
      dd) kind=dd ;;
      sed|perl) kind=inpl ;;   # with -i (in place) the named files are written; perl -e scripts below too
      python|python3|python[0-9]*|py|node|ruby|php) kind=script ;;
      find) kind=find ;;
      git) kind=""; unq "${W[j+1]:-}"; case "$U" in rm|clean) kind=git; j=$((j + 1)) ;; esac ;;
      *) kind="" ;;
    esac
    if [ "$kind" = find ]; then   # find <start>... -delete with no test but -name on and -type f
      del=0; ok=1; nm=0; starts=(); ins=1; k=$((j + 1))
      while [ "$k" -lt "$n" ]; do
        w="${W[k]}"; k=$((k + 1))
        case "$w" in
          -delete) del=1; ins=0 ;;
          -name|-iname) unq "${W[k]:-}"; k=$((k + 1)); nm=1; ins=0; [[ on == $U ]] || ok=0 ;;
          -type) unq "${W[k]:-}"; k=$((k + 1)); ins=0; [ "$U" = f ] || ok=0 ;;
          -depth|-print|-print0) ins=0 ;;
          *) if [ "$ins" = 1 ] && [ "${w:0:1}" != - ] && [ "$w" != '!' ]; then starts+=("$w"); else ok=0; ins=0; fi ;;
        esac
      done
      [ "$del" = 1 ] && [ "$ok" = 1 ] && [ "$stopped" = 0 ] || continue
      [ "${#starts[@]}" -gt 0 ] || starts=(.)
      for w in "${starts[@]}"; do
        unq "$w"; classify "$U"; if [ -n "$R" ] || { [ "$P0" = 1 ] && [ "$nm" = 1 ]; }; then hit=1; break; fi
      done
      continue
    fi
    SRC=(); POS=(); DST=""; NM=""; tmode=0; nar=0; eo=0; k=$((j + 1))
    while [ "$k" -lt "$n" ]; do   # arguments: named paths, a destination, positional words
      w="${W[k]}"; k=$((k + 1))
      if [ "$eo" = 0 ]; then
        case "$w" in
          --) eo=1; continue ;;
          /[A-Za-z]) continue ;;   # cmd switches: del /q, rd /s
          -?*)
            o="${w#-}"; o="${o#-}"; av=""; hv=0
            case "$o" in *[:=]*) av="${o#*[:=]}"; o="${o%%[:=]*}"; hv=1 ;; esac
            if [ "$hv" = 0 ]; then
              case "$o" in
                path|literalpath|lp|pspath|destination|target-directory|name|newname|filter|include|exclude|erroraction|ea|warningaction|wa|informationaction|infa|errorvariable|ev|outvariable|ov|credential|stream|itemtype|type|value|encoding|suffix)
                  av="${W[k]:-}"; k=$((k + 1)) ;;
                *) if [ "$o" = t ] || [ "$o" = S ]; then av="${W[k]:-}"; k=$((k + 1)); fi ;;
              esac
            fi
            case "$o" in
              path|literalpath|lp|pspath) SRC+=("$av") ;;
              destination) DST="$av" ;;
              target-directory) DST="$av"; tmode=1 ;;
              name|newname) NM="$av" ;;
              filter|include|exclude|whatif|cached|dry-run) nar=1 ;;   # narrowed or not a removal: allowed
              *) [ "$o" = t ] && { DST="$av"; tmode=1; }
                 [ "$kind" = git ] && case "$w" in --*) ;; -*[ne]*) nar=1 ;; esac ;;   # -n, -dn, -ndx: a dry run; -e: excluded
            esac
            continue ;;
        esac
      fi
      POS+=("$w")
    done
    # writes first: a redirection opens before the command runs; a write of the flag after a removal is a rewrite
    for w in "${RT[@]}"; do wr "$w"; done
    np=${#POS[@]}
    case "$kind" in
      wall) [ "$v" = touch ] && wtouch=1; for w in "${SRC[@]}" "${POS[@]}"; do wr "$w"; done; wtouch=0 ;;
      dd) for w in "${POS[@]}"; do case "$w" in of=*) wr "${w#of=}" ;; esac; done ;;
      inpl) for w in "${W[@]:j+1}"; do case "$v:$w" in sed:--in-place*|sed:-i*|sed:-[!-]*i*|perl:-i*|perl:-[!-]*i*) for w in "${POS[@]}"; do wr "$w"; done; break ;; esac; done
            [ "$v" = perl ] && wscript ;;
      script) wscript ;;
      w1) w="${SRC[0]:-${POS[0]:-}}"; [ -n "$w" ] && [ -n "$NM" ] && w="$w/$NM"; [ -n "$w" ] && wr "$w" ;;
      cp|mv) if [ -n "$DST" ]; then wr "$DST"; elif [ "$np" -ge 2 ]; then wr "${POS[np-1]}"; fi ;;
      psmv) if [ -n "$DST" ]; then wr "$DST"; elif [ "${#SRC[@]}" -eq 0 ] && [ "$np" -ge 2 ]; then wr "${POS[1]}"; elif [ "${#SRC[@]}" -gt 0 ] && [ "$np" -ge 1 ]; then wr "${POS[0]}"; fi ;;
    esac
    [ "$stopped" = 0 ] && [ "$nar" = 0 ] || continue
    srcs=()
    case "$kind" in
      del|git) srcs=("${SRC[@]}" "${POS[@]}") ;;
      mv) if [ "$tmode" = 1 ]; then srcs=("${SRC[@]}" "${POS[@]}"); elif [ "$np" -ge 2 ]; then srcs=("${SRC[@]}" "${POS[@]:0:np-1}"); fi ;;
      psmv) srcs=("${SRC[@]}"); [ "${#SRC[@]}" -eq 0 ] && [ "$np" -ge 1 ] && srcs=("${POS[0]}") ;;
    esac
    for w in "${srcs[@]}"; do guarded "$w" && { hit=1; break; }; done
  done
}
t="$cwd"; setcwd "$root"; rp="$cwd"; RC=("${NC[@]:0:nn}"); rn=$nn; setcwd "$t"   # rp: the root, normalized
QS=(); segs=0; budget=200; cb=1000; stopped=0; hit=0; wf=0; wtouch=0; RECP=(); recmut=0
mode=b; [ "$ps" = 1 ] && mode=p
check "$cmd" "$mode" 0
if [ "$recmut" = 1 ]; then for w in "${RECP[@]}"; do recword "$w"; done; fi   # record folders named beside a change
shopt -u nocasematch
[ "$hit" = 1 ] || [ "$wf" = 1 ] || exit 0
decide
