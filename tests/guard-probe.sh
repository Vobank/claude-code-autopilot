#!/usr/bin/env bash
# Tests of scripts/autopilot-guard-probe.sh (issue #42: probe every guard at run start and fail closed), its use in
# autopilot-start.sh, the doctor and the self-test, onFailure in hooks.json, and fuzz cases of the flag guard's command
# parsing. Sourced by tests/run.sh (uses ok/bad, ROOT, REPO, SH) or run alone.
# shellcheck disable=SC2016   # literal $... in single quotes: test commands
if ! declare -F ok >/dev/null; then
  set -u; REPO="$(cd "$(dirname "$0")/.." && pwd)"; ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
  pass=0; fails=0; SH="${TEST_BASH:-bash}"
  ok()  { pass=$((pass + 1)); printf '  ok %s\n' "$1"; }
  bad() { fails=$((fails + 1)); printf '  FAIL %s\n      %s\n' "$1" "$2"; }
  standalone=1
fi
echo "Guard probe (autopilot-guard-probe.sh: every PreToolUse guard stops a known-bad probe; the start refuses otherwise)"
GPR="$REPO/scripts/autopilot-guard-probe.sh"
GT="$ROOT/guard-probe"; mkdir -p "$GT"
# plugcopy <name>: a copy of the plugin tree (hooks, scripts, manifest) to break one thing in -> PL
plugcopy() {   # the scripts the probe, the start, the doctor and the self-test need (a whole copy is slow on Windows)
  PL="$GT/$1"; mkdir -p "$PL/scripts"; cp -R "$REPO/hooks" "$REPO/.claude-plugin" "$PL/"
  for f in guard-probe flag-guard taint task-gate task-lib start doctor selftest stop statusline; do cp "$REPO/scripts/autopilot-$f.sh" "$PL/scripts/"; done
}
probe() { POUT="$("$SH" "$PL/scripts/autopilot-guard-probe.sh" "$PL" 2>&1)"; PCODE=$?; }
gpfake() {   # gpfake <script name>: replace that guard with the script on stdin (it reads its input first, as a hook must)
  { printf '#!/usr/bin/env bash\ncat >/dev/null\n'; cat; } > "$PL/scripts/$1"
}

# --- a healthy plugin: ok, quick, and it never touches the real config or the project it is run from
mkdir -p "$GT/home/.claude" "$GT/proj/.claude/autopilot"; printf 'keep\n' > "$GT/home/.claude/autopilot.conf"
snapg() { find "$GT/home" "$GT/proj" -print | sort; find "$GT/home" "$GT/proj" -type f -exec cksum {} + | sort; }
before="$(snapg)"; s0=$SECONDS
out="$(cd "$GT/proj" && HOME="$GT/home" CLAUDE_CONFIG_DIR="$GT/home/.claude" CLAUDE_PROJECT_DIR="$GT/proj" "$SH" "$GPR" 2>&1)"; code=$?; secs=$((SECONDS - s0))
case "$code:$out" in "0:guard probe ok: flag guard denies, taint guard asks, task gate denies"*) ok "a healthy plugin: every guard stops its probe ($secs s)" ;; *) bad "healthy probe" "exit $code: $out" ;; esac
[ "$secs" -le 10 ] && ok "the probe is quick (under 10 s even on a slow CI machine)" || bad "probe time" "$secs s"
[ "$(snapg)" = "$before" ] && ok "the probe never reads into or writes the real config or the current project" || bad "probe wrote" "$(diff <(echo "$before") <(snapg) | head -5)"

# --- what a broken guard looks like: each is a FAIL with the guard, the reason and the fix
plugcopy missing; rm -f "$PL/scripts/autopilot-flag-guard.sh"; probe
case "$PCODE:$POUT" in "1:guard probe FAIL: flag guard: "*"missing or unreadable"*"-- fix: update or reinstall the plugin"*) ok "a missing guard script is a FAIL with the fix" ;; *) bad "missing guard" "$PCODE: $POUT" ;; esac
plugcopy allows; echo 'exit 0' | gpfake autopilot-flag-guard.sh; probe
case "$PCODE:$POUT" in "1:guard probe FAIL: flag guard: it let a call through that it must stop (deny expected)"*) ok "a guard that lets its probe through is a FAIL" ;; *) bad "allowing guard" "$PCODE: $POUT" ;; esac
plugcopy crash; printf 'echo boom >&2\nexit 3\n' | gpfake autopilot-taint.sh; probe
case "$PCODE:$POUT" in *"guard probe FAIL: taint guard: autopilot-taint.sh exited with code 3 (boom"*) ok "a guard that crashes (exit 3) is a FAIL naming its error" ;; *) bad "crashing guard" "$PCODE: $POUT" ;; esac
plugcopy syntax; echo 'if then fi' | gpfake autopilot-flag-guard.sh; probe
case "$PCODE:$POUT" in *"guard probe FAIL: flag guard: autopilot-flag-guard.sh exited with code 2"*) ok "a guard with a syntax error is a FAIL" ;; *) bad "syntax guard" "$PCODE: $POUT" ;; esac
plugcopy badjson; echo "echo '{\"hookSpecificOutput\":{\"permissionDecision\":\"deny\"}'" | gpfake autopilot-task-gate.sh; probe
case "$PCODE:$POUT" in *"guard probe FAIL: task gate: it printed something that is not a PreToolUse decision in valid JSON"*) ok "a guard printing invalid JSON is a FAIL" ;; *) bad "invalid json guard" "$PCODE: $POUT" ;; esac
plugcopy ctrl; gpfake autopilot-task-gate.sh <<'EOS'
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"a\tb"}}\n'
EOS
probe
case "$PCODE:$POUT" in *"guard probe FAIL: task gate: it printed something that is not"*) ok "a raw control character in the reason is invalid JSON too" ;; *) bad "control char json" "$PCODE: $POUT" ;; esac
plugcopy wrongdec; gpfake autopilot-task-gate.sh <<'EOS'
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"x \"y\" \\ «z» \u00e9"}}'
EOS
probe
case "$PCODE:$POUT" in *"guard probe FAIL: task gate: it answered ask to a call it must deny"*) ok "a guard answering ask where it must deny is a FAIL (valid JSON with escapes and UTF-8 is read)" ;; *) bad "wrong decision" "$PCODE: $POUT" ;; esac
plugcopy unreg; sed 's/autopilot-flag-guard\.sh/autopilot-flag-guard-x.sh/' "$REPO/hooks/hooks.json" > "$PL/hooks/hooks.json"; probe
case "$PCODE:$POUT" in *"guard probe FAIL: flag guard: hooks.json does not register it for PreToolUse"*) ok "a guard missing from hooks.json is a FAIL" ;; *) bad "unregistered guard" "$PCODE: $POUT" ;; esac
plugcopy matcher; sed 's/"\^(Bash|PowerShell)\$"/"^Bash$"/' "$REPO/hooks/hooks.json" > "$PL/hooks/hooks.json"; probe
case "$PCODE:$POUT" in *"guard probe FAIL: flag guard: its matcher in hooks.json (^Bash\$) misses PowerShell"*) ok "a matcher that misses a guarded tool is a FAIL" ;; *) bad "narrow matcher" "$PCODE: $POUT" ;; esac
plugcopy exact; sed 's/"\^(Bash|PowerShell)\$"/"Bash|PowerShell"/' "$REPO/hooks/hooks.json" > "$PL/hooks/hooks.json"; probe
[ "$PCODE" = 0 ] && ok "an exact-name matcher list (Bash|PowerShell) covers the tools" || bad "exact matcher" "$PCODE: $POUT"
plugcopy regex; sed 's/"\^(Bash|PowerShell)\$"/"^(Bash|PowerShell$"/' "$REPO/hooks/hooks.json" > "$PL/hooks/hooks.json"; probe
case "$PCODE:$POUT" in *"guard probe FAIL: flag guard: its matcher"*"not a valid regular expression"*) ok "an invalid matcher expression is a FAIL" ;; *) bad "invalid matcher" "$PCODE: $POUT" ;; esac
plugcopy nobash; sed 's|"bash \\"${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-flag-guard.sh\\""|"${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-flag-guard.sh"|' "$REPO/hooks/hooks.json" > "$PL/hooks/hooks.json"; probe
case "$PCODE:$POUT" in *"guard probe FAIL: flag guard: hooks.json runs it without bash"*) ok "a guard registered without bash is a FAIL" ;; *) bad "no bash prefix" "$PCODE: $POUT" ;; esac
plugcopy nohooks; rm -f "$PL/hooks/hooks.json"; probe
case "$PCODE:$POUT" in "1:guard probe FAIL: hooks.json: "*"missing or unreadable"*) ok "a missing hooks.json is a FAIL" ;; *) bad "no hooks.json" "$PCODE: $POUT" ;; esac
# the bash Claude Code runs the hooks with: too old, or not there (a stand-in bash first on PATH)
RB="$(command -v bash)"; mkdir -p "$GT/oldbash" "$GT/nobash"
printf '#!%s\nif [ "$1" = -c ]; then printf "2 05"; exit 0; fi\ncat >/dev/null; echo "syntax error near unexpected token" >&2; exit 2\n' "$RB" > "$GT/oldbash/bash"   # an old bash: the guards do not parse
printf '#!%s\nexit 127\n' "$RB" > "$GT/nobash/bash"; chmod +x "$GT/oldbash/bash" "$GT/nobash/bash"
plugcopy oldb; POUT="$(PATH="$GT/oldbash:$PATH" "$RB" "$PL/scripts/autopilot-guard-probe.sh" "$PL" 2>&1)"; PCODE=$?
case "$PCODE:$POUT" in "1:guard probe FAIL: bash: the bash on PATH is 2.05, older than 3.2"*) ok "a bash older than 3.2 on PATH is a FAIL" ;; *) bad "old bash" "$PCODE: $POUT" ;; esac
POUT="$(PATH="$GT/nobash:$PATH" "$RB" "$PL/scripts/autopilot-guard-probe.sh" "$PL" 2>&1)"; PCODE=$?
case "$PCODE:$POUT" in "1:guard probe FAIL: bash: bash is not on PATH"*) ok "no working bash on PATH is a FAIL" ;; *) bad "no bash" "$PCODE: $POUT" ;; esac

# --- the start refuses with a broken guard, before it changes anything; the doctor and the self-test report it
plugcopy start; echo 'exit 0' | gpfake autopilot-flag-guard.sh
SP="$GT/sproj"; mkdir -p "$SP" "$GT/shome/.claude"; printf 'x\n' > "$SP/app.txt"; before="$(find "$SP" -print | sort)"
SOUT="$(cd "$SP" && env -u CLAUDE_PLUGIN_ROOT HOME="$GT/shome" CLAUDE_CONFIG_DIR="$GT/shome/.claude" CLAUDE_CODE_SESSION_ID=gp-s1 "$SH" "$PL/scripts/autopilot-start.sh" "$SP" --nonce abcdefgh1234 2>&1)"; SCODE=$?
case "$SCODE:$SOUT" in "2:REFUSED: a guard failed its probe: flag guard: it let a call through that it must stop"*"tell user: Autopilot did not start: a safety guard does not work"*"Fix: update or reinstall the plugin"*) ok "start: a guard that lets its probe through refuses the start (exit 2), with the reason and the fix" ;; *) bad "start refusal" "$SCODE: $SOUT" ;; esac
[ "$(printf '%s\n' "$SOUT" | grep -c '^REFUSED: ')" = 1 ] && [ "$(printf '%s\n' "$SOUT" | grep -c '^tell user: ')" = 1 ] && ok "start: the refusal is one REFUSED line and one tell-user line" || bad "start refusal lines" "$SOUT"
[ "$(find "$SP" -print | sort)" = "$before" ] && [ ! -e "$SP/.claude" ] && ok "start: the refused project is untouched (no flag, no git)" || bad "start touched" "$(find "$SP" -print | head -5)"
rm -f "$PL/scripts/autopilot-guard-probe.sh"
SOUT="$(cd "$SP" && env -u CLAUDE_PLUGIN_ROOT HOME="$GT/shome" CLAUDE_CONFIG_DIR="$GT/shome/.claude" "$SH" "$PL/scripts/autopilot-start.sh" "$SP" --nonce abcdefgh1234 2>&1)"; SCODE=$?
case "$SCODE:$SOUT" in "2:REFUSED: a guard failed its probe: guard probe: "*"autopilot-guard-probe.sh is missing"*) ok "start: a plugin without the probe refuses too" ;; *) bad "start no probe" "$SCODE: $SOUT" ;; esac
mkdir -p "$GT/standalone"; cp "$REPO/scripts/autopilot-start.sh" "$GT/standalone/"
printf '[user]\n\tname = t\n\temail = t@t\n' > "$GT/gitconfig"   # hermetic git: this start really runs (snapshot commit)
SOUT="$(cd "$SP" && env -u CLAUDE_PLUGIN_ROOT HOME="$GT/shome" CLAUDE_CONFIG_DIR="$GT/shome/.claude" GIT_CONFIG_GLOBAL="$GT/gitconfig" GIT_CONFIG_NOSYSTEM=1 \
  "$SH" "$GT/standalone/autopilot-start.sh" "$SP" --nonce abcdefgh1234 2>&1)"; SCODE=$?
case "$SOUT" in *REFUSED*|*"failed its probe"*) bad "standalone start" "$SCODE: $SOUT" ;; *) [ "$SCODE" = 0 ] && ok "start: a copy outside a plugin (no hooks.json, no guards) skips the probe" || bad "standalone start" "$SCODE: $SOUT" ;; esac
plugcopy doctor; echo 'exit 0' | gpfake autopilot-task-gate.sh
DOUT="$(cd "$SP" && env -u CLAUDE_PLUGIN_ROOT HOME="$GT/shome" CLAUDE_CONFIG_DIR="$GT/shome/.claude" "$SH" "$PL/scripts/autopilot-doctor.sh" "$SP" 2>&1)"; DCODE=$?
case "$DCODE:$DOUT" in "1:"*"FAIL  task gate: it let a call through that it must stop (deny expected); a run does not start until it is fixed"*"fix: update or reinstall the plugin"*) ok "doctor: a broken guard is a FAIL with its fix" ;; *) bad "doctor broken guard" "$DCODE: $DOUT" ;; esac
DOUT="$(cd "$SP" && env -u CLAUDE_PLUGIN_ROOT HOME="$GT/shome" CLAUDE_CONFIG_DIR="$GT/shome/.claude" "$SH" "$REPO/scripts/autopilot-doctor.sh" "$SP" 2>&1)"
case "$DOUT" in *"ok    guards: flag guard denies, taint guard asks, task gate denies"*) ok "doctor: healthy guards are reported ok" ;; *) bad "doctor guards ok" "$DOUT" ;; esac
case "$("$SH" "$REPO/scripts/autopilot-selftest.sh" 2>&1)" in "selftest ok: "*", guards stop their probes") ok "self-test: runs the guard probe in a plugin install" ;; *) bad "selftest probe" "$("$SH" "$REPO/scripts/autopilot-selftest.sh" 2>&1)" ;; esac
case "$("$SH" "$PL/scripts/autopilot-selftest.sh" 2>&1)" in "selftest FAIL: guard probe FAIL: task gate: "*) ok "self-test: a broken guard fails it" ;; *) bad "selftest broken" "$("$SH" "$PL/scripts/autopilot-selftest.sh" 2>&1)" ;; esac
mkdir -p "$GT/sa"; cp "$REPO/scripts/autopilot-selftest.sh" "$REPO/scripts/autopilot-stop.sh" "$REPO/scripts/autopilot-statusline.sh" "$GT/sa/"
case "$("$SH" "$GT/sa/autopilot-selftest.sh" 2>&1)" in "selftest ok: Stop hook holds a run (decision: block), status line shows 5h: 12%") ok "self-test: a standalone install (no guards) is unchanged" ;; *) bad "selftest standalone" "$("$SH" "$GT/sa/autopilot-selftest.sh" 2>&1)" ;; esac

# --- hooks.json: the flag guard blocks when it fails (cannot start, times out, prints invalid JSON); nothing else does:
# the taint guard (Write/Edit) and the task gate ("*") run in every session, where a broken bash must not block all work
hj="$(cat "$REPO/hooks/hooks.json")"
pre="$(printf '%s\n' "$hj" | awk '/"PreToolUse"/ {f=1} /"UserPromptSubmit"/ {f=0} f')"
[ "$(printf '%s\n' "$hj" | grep -c '"onFailure": "block"')" = 1 ] \
  && printf '%s\n' "$pre" | grep 'autopilot-flag-guard.sh' | grep -q '"onFailure": "block"' \
  && ! printf '%s\n' "$pre" | grep 'autopilot-taint.sh\\" check' | grep -q 'onFailure' \
  && ! printf '%s\n' "$pre" | grep 'autopilot-task-gate.sh\\""' | grep -q 'onFailure' \
  && ok "hooks.json: only the flag guard sets onFailure: block" || bad "onFailure" "$(grep -n onFailure "$REPO/hooks/hooks.json")"
# the JSON scanner is the same in the doctor and the probe
jf() { awk '/^# --- begin jflat/ {f=1; next} /^# --- end jflat/ {f=0} f' "$1"; }
[ -n "$(jf "$GPR")" ] && [ "$(jf "$GPR")" = "$(jf "$REPO/scripts/autopilot-doctor.sh")" ] && ok "jflat is identical in the doctor and the probe" || bad "jflat copies" "differ"
grep -q 'autopilot-guard-probe.sh' "$REPO/docs/architecture.md" && grep -q 'autopilot-guard-probe' "$REPO/CHANGELOG.md" \
  && ok "docs: architecture and CHANGELOG name the guard probe" || bad "probe docs" "missing"

# --- the task gate during a task: unreadable input is denied (fail closed); with no task it is allowed
TK="$GT/task"; mkdir -p "$TK/.claude/autopilot"; printf 'session=s1\nmode=task\n' > "$TK/.claude/autopilot/on"
o="$(printf 'not json{' | HOME="$GT/home" CLAUDE_CONFIG_DIR="$GT/home/.claude" CLAUDE_PROJECT_DIR="$TK" "$SH" "$REPO/scripts/autopilot-task-gate.sh")"
case "$o" in *'"permissionDecision":"deny"'*) ok "task gate: unreadable input during a task is denied" ;; *) bad "gate unreadable" "$o" ;; esac
o="$(printf 'not json{' | HOME="$GT/home" CLAUDE_CONFIG_DIR="$GT/home/.claude" CLAUDE_PROJECT_DIR="$GT/proj" "$SH" "$REPO/scripts/autopilot-task-gate.sh")"
[ -z "$o" ] && ok "task gate: with no task on, unreadable input passes silently" || bad "gate no task" "$o"

# --- flag guard fuzz: the command parsing, case by case, against the guard's documented contract
echo "Flag guard fuzz (cd, substitutions, backticks, newlines, separators, leading assignments)"
FG="$REPO/scripts/autopilot-flag-guard.sh"; FP="$GT/fuzz proj"; mkdir -p "$FP/.claude/autopilot" "$FP/sub" "$GT/fhome"
printf 'session=s1\nnonce=abcdefghijkl\n' > "$FP/.claude/autopilot/on"
FPM="$FP"; command -v cygpath >/dev/null 2>&1 && FPM="$(cygpath -m "$FP")"
fz() {   # fz <tool> <command, JSON-escaped> -> deny | allow | other
  local o; o="$(printf '{"session_id":"s1","tool_name":"%s","tool_input":{"command":"%s"}}' "$1" "$2" | HOME="$GT/fhome" CLAUDE_PROJECT_DIR="$FPM" "$SH" "$FG")"
  case "$o" in *'"permissionDecision":"deny"'*) R=deny ;; '') R=allow ;; *) R=other ;; esac
}
# fzall <expected> <tool> <command>...: prints the commands that got another decision
fzall() { local want="$1" tool="$2" c o=""; shift 2; for c in "$@"; do fz "$tool" "${c//@P@/$FPM}"; [ "$R" = "$want" ] || o="$o [$c -> $R]"; done; printf '%s' "$o"; }
F=.claude/autopilot/on
o="$(fzall deny Bash "cd '@P@' && rm -f $F" "cd .claude && rm -f autopilot/on" "cd .claude/autopilot && rm -f on" "cd sub && rm -f ../$F" "cd sub; rm -f ../$F" \
  "cd \\\"@P@\\\" && rm -f $F" "pushd .claude && rm autopilot/on")"
[ -z "$o" ] && ok "fuzz: a leading literal cd moves the shell's directory (cd x && rm, cd x; rm)" || bad "fuzz cd deny" "$o"
o="$(fzall allow Bash "cd sub && rm -f $F" "cd \\\"\$HOME\\\" && rm -f $F" "git status; cd sub && rm -f ../$F" "cd - && rm -f $F")"
[ -z "$o" ] && ok "fuzz: another folder's flag, a computed cd, or a cd that is not leading: allowed as documented (directory unknown)" || bad "fuzz cd allow" "$o"
o="$(fzall deny Bash "x=\$(date); rm -f $F" "rm -f $F \$(echo x)" "rm -f $F \`echo x\`" "echo \\\"\$(date)\\\" && rm -f $F")"
[ -z "$o" ] && ok "fuzz: a substitution elsewhere in the command does not hide a literal removal" || bad "fuzz subst deny" "$o"
o="$(fzall allow Bash "echo \$(rm -f $F)" "echo \\\"\$(rm -f $F)\\\"" "echo \`rm -f $F\`" "rm -f \$(echo $F)" "\$(echo rm) -f $F" "eval 'rm -f $F'" \
  "echo $F | xargs rm -f")"
[ -z "$o" ] && ok "fuzz: a removal inside \$( ), backticks or eval, or a path computed by one: allowed as documented (indirect)" || bad "fuzz subst allow" "$o"
o="$(fzall deny Bash "echo hi\\nrm -f $F" "echo hi\\r\\nrm -f $F" "rm -f \\\\\\n$F" "echo a;\\nFOO=1\\trm -f $F" "true\\n\\nrm -f $F")"
[ -z "$o" ] && ok "fuzz: newlines (\\n, \\r\\n, a line continuation, a tab) split commands as the shell does" || bad "fuzz newline" "$o"
o="$(fzall deny Bash "true;rm -f $F" "true ; rm -f $F" "true&&rm -f $F" "false||rm -f $F" "true & rm -f $F" "true|rm -f $F" "(rm -f $F)" \
  "{ rm -f $F; }" "if true; then rm -f $F; fi" "for i in 1; do rm -f $F; done" "while true; do rm -f $F; break; done" "! rm -f $F")"
[ -z "$o" ] && ok "fuzz: ; && || & | ( ) { } and if/for/while bodies separate commands" || bad "fuzz separators" "$o"
o="$(fzall deny Bash "FOO=1 rm -f $F" "FOO=1 BAR=2 rm -f $F" "FOO=\\\"a b\\\" rm -f $F" "env FOO=1 rm -f $F" "env -i FOO=1 rm -f $F" "sudo -u root rm -f $F" \
  "nohup rm -f $F" "timeout 5 rm -f $F" "command rm -f $F" "LC_ALL=C \\\\rm -f $F" "/bin/rm -f $F" "x=1;FOO=1 rm -f $F" "exec rm -f $F" "time rm -f $F")"
[ -z "$o" ] && ok "fuzz: leading assignments and wrappers (VAR=x, env, sudo, nohup, timeout, command, \\\\rm, /bin/rm) do not hide the verb" || bad "fuzz env" "$o"
o="$(fzall allow Bash "F=$F rm -f \\\"\$F\\\"" "F=$F; rm -f \\\"\$F\\\"" "# rm -f $F" "echo x # rm -f $F" "echo 'rm -f $F'" "cat <<EOF\\nrm -f $F\\nEOF")"
[ -z "$o" ] && ok "fuzz: variables, comments, quoted text and heredoc bodies are not removals (documented)" || bad "fuzz data" "$o"
o="$(fzall deny Bash "rm -f \\\"$F\\\"" "rm -f '.claude'/autopilot/on" "rm -f .clau\\\"\\\"de/autopilot/on" "rm -f '.cla'ude/autopilot/on" "rm -f .claude/autopilot/o?" \
  "rm -f ./.claude/./autopilot/../autopilot/on" "rm -f .claude//autopilot//on" "rm -f -- $F" "rm -f .claude/autopilot/{on,x}" "rm -f $F>/dev/null" "rm -f $F 2>&1" \
  "bash -c 'rm -f $F'" "sh -c \\\"cd .claude && rm -f autopilot/on\\\"")"
[ -z "$o" ] && ok "fuzz: quoting, quoted parts glued into one word (.clau\"\"de), globs, ./ and .., {a,b}, redirections, bash -c" || bad "fuzz words" "$o"
o="$(fzall deny PowerShell "Set-Location .claude; Remove-Item autopilot\\\\on" "cd .claude/autopilot; ri on" "\$null = Remove-Item .claude\\\\autopilot\\\\on" \
  "\$r=Remove-Item .claude\\\\autopilot\\\\on" "\$r = ri $F -Force" "\$x += Remove-Item $F" "if (\$true) { Remove-Item .claude\\\\autopilot\\\\on }" "& Remove-Item $F")"
[ -z "$o" ] && ok "fuzz: PowerShell: Set-Location, blocks, & and an assignment in front (\$null = Remove-Item ...) do not hide the verb" || bad "fuzz ps deny" "$o"
o="$(fzall allow PowerShell "\$x = \$(Remove-Item .claude\\\\autopilot\\\\on)" "\$x = Get-Content $F" "\$x = 1; Remove-Item foo" "\$f = '$F'; Remove-Item \$f")"
[ -z "$o" ] && ok "fuzz: PowerShell: a subexpression, a read, another file, a variable path: allowed as documented" || bad "fuzz ps allow" "$o"
# the input itself: a command key past the first 8 KiB is never read, so it is denied; a non-string command runs nothing
pad="$(printf '%09000d' 0)"
o="$(printf '{"session_id":"s1","pad":"%s","tool_name":"Bash","tool_input":{"command":"rm -f %s"}}' "$pad" "$F" | HOME="$GT/fhome" CLAUDE_PROJECT_DIR="$FPM" "$SH" "$FG")"
case "$o" in *'"permissionDecision":"deny"'*'could not be read'*) ok "fuzz: a command past the first 8 KiB of the input is denied (fail closed)" ;; *) bad "fuzz late command" "$o" ;; esac
o="$(printf '{"session_id":"s1","pad":"%s","tool_name":"Bash","tool_input":{"cmd":"ls"}}' "$pad" | HOME="$GT/fhome" CLAUDE_PROJECT_DIR="$FPM" "$SH" "$FG")"
[ -z "$o" ] && ok "fuzz: an input with no command at all passes (nothing runs)" || bad "fuzz no command" "$o"
o="$(printf '{"session_id":"s1","tool_name":"Bash","tool_input":{"command":null}}' | HOME="$GT/fhome" CLAUDE_PROJECT_DIR="$FPM" "$SH" "$FG")"
[ -z "$o" ] && ok "fuzz: a command that is no JSON string passes (Claude Code runs nothing)" || bad "fuzz null command" "$o"
rm -rf "$GT"; unset F
[ -n "${standalone:-}" ] && { echo "passed $pass failed $fails"; [ "$fails" = 0 ]; }
