# Commit signing (sign=auto|always|never): scripts/autopilot-sign.sh and its use by the start, the report, the Stop hook
# and the doctor. Fake signing programs stand in for the user's key: one signs at once, one hangs (a key waiting for a
# passphrase, a touch or an approval), one fails. Sourced by tests/run.sh after tests/start.sh (uses scase, grepo, g,
# st, want, okif and the hermetic git config).
# shellcheck shell=bash disable=SC2016
[ -n "${ROOT:-}" ] || { echo "tests/sign.sh is sourced by tests/run.sh (bash tests/run.sh)" >&2; exit 1; }
SIGN="$REPO/scripts/autopilot-sign.sh"
echo
echo "Commit signing (autopilot-sign.sh, sign=auto|always|never)"
if ! git --version >/dev/null 2>&1; then ok "signing tests skipped (no git)"; else

SB="$ROOT/sign-bin"; mkdir -p "$SB"
# signs at once: a detached OpenPGP-looking signature on stdout and SIG_CREATED on the status fd (git checks both)
printf '#!/bin/sh\ncat > /dev/null\nprintf "\\n[GNUPG:] SIG_CREATED D 1 8 00 1 FAKE\\n" >&2\nprintf -- "-----BEGIN PGP SIGNATURE-----\\n\\nZmFrZQ==\\n-----END PGP SIGNATURE-----\\n"\n' > "$SB/ok"
# hangs: no exec (under Git for Windows a script that execs inside another script leaves the process tree that the time
# limit's taskkill /T follows; real signers - gpg, gpgsm, ssh-keygen, op-ssh-sign - are plain child processes)
printf '#!/bin/sh\necho $$ >> "%s/hang.pids"\nsleep 60\n' "$SB" > "$SB/hang"
printf '#!/bin/sh\necho "gpg: signing failed: No secret key" >&2\nexit 2\n' > "$SB/fail"
chmod +x "$SB/ok" "$SB/hang" "$SB/fail"
wpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# signer <ok|hang|fail>: the scenario's repository signs every commit with that fake program
signer() { g config commit.gpgsign true; g config gpg.format openpgp; g config user.signingkey FAKEKEY; g config gpg.program "$(wpath "$SB/$1")"; }
sg() { SGOUT="$(AUTOPILOT_TEST=1 AUTOPILOT_SIGN_PROBE_TIMEOUT=3 "$SH" "$SIGN" "$@" "$P" 2>&1)"; }
sv() { printf '%s\n' "$SGOUT" | sed -n "s/^$1=//p"; }
cfgsum() { { cat "$P/.git/config"; cat "$GIT_CONFIG_GLOBAL" 2>/dev/null; } | cksum; }

# 1. the trial signature and the decision, in all three modes
scase; grepo; sg
okif "signing off in git config: sign=none, no trial" '[ "$(sv sign)" = none ] && [ "$(sv probe)" = skipped ] && [ "$(sv signing)" = off ]'
scase; grepo; signer ok; c0="$(cfgsum)"; sg
okif "auto + a key that signs at once: sign=on (probe ok)" '[ "$(sv sign)" = on ] && [ "$(sv probe)" = ok ]'
scase; grepo; signer hang; c0="$(cfgsum)"; t0=$SECONDS; sg; took=$((SECONDS - t0))
okif "auto + a key that waits for a person: sign=off (probe asks) within the time limit" '[ "$(sv sign)" = off ] && [ "$(sv probe)" = asks ] && [ "$took" -lt 15 ]'
okif "...the waiting signer is stopped, not left running" 'sleep 1; ! { [ -s "$SB/hang.pids" ] && kill -0 "$(tail -n 1 "$SB/hang.pids")" 2>/dev/null; }'
okif "...the user's git config (repository and global) is unchanged" '[ "$(cfgsum)" = "$c0" ]'
scase; grepo; signer fail; sg
okif "auto + a key that fails: sign=off (probe fails), the signer's message in the reason" '[ "$(sv sign)" = off ] && [ "$(sv probe)" = fails ]'
scase; grepo; signer hang; t0=$SECONDS; sg --setting always; took=$((SECONDS - t0))
okif "always: sign=on with no trial (it may wait for the user)" '[ "$(sv sign)" = on ] && [ "$(sv probe)" = skipped ] && [ "$took" -lt 3 ]'
scase; grepo; signer ok; sg --setting never
okif "never: sign=off with no trial" '[ "$(sv sign)" = off ] && [ "$(sv probe)" = skipped ]'
scase; grepo; signer ok; sg --setting bogus
okif "an unknown setting counts as auto" '[ "$(sv sign)" = on ] && [ "$(sv probe)" = ok ]'

# 2. the start: the snapshot commit follows the decision, the run file and the message say so, the config stays
snapstart() {   # snapstart <signer> [sign= line]: a repository with an uncommitted change (so the start makes a snapshot commit)
  scase; grepo; signer "$1"; [ -z "${2:-}" ] || printf '%s\n' "$2" >> "$CF/autopilot.conf"
  printf 'more\n' >> "$P/f.txt"; c0="$(cfgsum)"; AUTOPILOT_TEST=1 AUTOPILOT_SIGN_PROBE_TIMEOUT=3 st
}
signed() { g cat-file commit "$1" 2>/dev/null | grep -q '^gpgsig'; }
snapstart hang
want "auto + a waiting key: STARTED (not stuck at the first commit)" 0 STARTED
okif "...the snapshot commit is unsigned, made with -c only; the git config is unchanged" '! signed HEAD && [ "$(g log -1 --format=%s)" = "State before autopilot" ] && [ "$(cfgsum)" = "$c0" ]'
okif "...sign: off and the run file records it (sign=off, signwhy=asks)" 'printf "%s\n" "$SOUT" | grep -q "^sign: off" && grep -qx "sign=off" "$A/run" && grep -qx "signwhy=asks" "$A/run"'
okif "...the user is told: unsigned, the key asks, how to sign them when merging" 'printf "%s\n" "$SOUT" | grep -q "^tell user: The run.s commits are not signed: your key asks for confirmation.*squash merge.*git rebase --exec \"git commit --amend --no-edit -S\" autopilot-start-"'
TAGP="$(sed -n 's/^tag=//p' "$A/run")"
okif "...the rollback tag exists and is a plain (unsigned) tag" '[ "$(g cat-file -t "$TAGP")" = commit ]'
# the report and its PR description carry the line
RPT="$("$SH" "$REPO/scripts/autopilot-report.sh" "$P" 2>&1)"
okif "report: the unsigned line in the packet and in the PR description" '[ "$(grep -c "commits are not signed: your key asks for confirmation" "$A/report.md")" -ge 2 ] && sed -n "/^~~~markdown$/,/^~~~$/p" "$A/report.md" | grep -q "not signed"'
printf 'lang=ru\n' >> "$CF/autopilot.conf"; HOME="$H" "$SH" "$REPO/scripts/autopilot-report.sh" "$P" >/dev/null 2>&1
okif "report in Russian: the user's own wording" 'grep -q "Коммиты прогона не подписаны: ваш ключ просит подтверждения" "$A/report.md"'

snapstart ok
want "auto + a key that signs at once: STARTED" 0 STARTED
okif "...the snapshot commit is signed as usual, sign: on" 'signed HEAD && printf "%s\n" "$SOUT" | grep -q "^sign: on" && grep -qx "sign=on" "$A/run" && ! printf "%s\n" "$SOUT" | grep -q "not signed"'
snapstart ok "sign=always"
okif "always: the commit really is signed" 'signed HEAD && grep -qx "sign=on" "$A/run"'
snapstart ok "sign=never"
okif "never: the snapshot commit is unsigned and the message names sign=never; config unchanged" '! signed HEAD && printf "%s\n" "$SOUT" | grep -q "not signed: sign=never" && [ "$(cfgsum)" = "$c0" ]'
snapstart fail
okif "auto + a failing key: STARTED, unsigned, the message says signing did not work without you" '[ "$SCODE" = 0 ] && ! signed HEAD && printf "%s\n" "$SOUT" | grep -q "not signed: signing did not work without you"'

# 3. the Stop hook repeats the rule every round (a compaction may have dropped the start message)
snapstart hang
SR="$(printf '{"session_id":"%s","cwd":"%s","hook_event_name":"Stop","stop_hook_active":false}' "$SID" "$P" | HOME="$H" CLAUDE_PROJECT_DIR="$P" CLAUDE_CODE_SESSION_ID="$SID" "$SH" "$REPO/scripts/autopilot-stop.sh" 2>/dev/null)"
okif "Stop hook: the reason tells to commit with -c commit.gpgsign=false" 'case "$SR" in *"Commit signing is off for this run"*"commit.gpgsign=false"*) true ;; *) false ;; esac' "reason: ${SR:0:300}"

# 4. the doctor names it and knows the key
snapstart hang
DR="$(HOME="$H" AUTOPILOT_TEST=1 AUTOPILOT_SIGN_PROBE_TIMEOUT=3 "$SH" "$REPO/scripts/autopilot-doctor.sh" "$P" 2>&1)"
okif "doctor: a warning that the run's commits will not be signed, and the fix" 'printf "%s\n" "$DR" | grep -q "warn  commit signing: your signing key waited for a person.*will NOT be signed"'
printf 'sign=sometimes\n' > "$CF/autopilot.conf"; DR="$(HOME="$H" AUTOPILOT_TEST=1 AUTOPILOT_SIGN_PROBE_TIMEOUT=3 "$SH" "$REPO/scripts/autopilot-doctor.sh" "$P" 2>&1)"
okif "doctor: sign= is a known key; a bad value is named" 'printf "%s\n" "$DR" | grep -q "sign=sometimes is not auto, always or never" && ! printf "%s\n" "$DR" | grep -q "unknown key \"sign\""'
fi
