#!/usr/bin/env bash
# claude-code-autopilot v2.3.2 — commit signing check: does the user's signing work without a person at the keyboard?
# https://github.com/Vobank/claude-code-autopilot
#
# Usage:  bash autopilot-sign.sh [--setting auto|always|never] <project dir>
#         --setting is sign= of autopilot.conf as the caller read it (start script, doctor); default auto, anything
#         else counts as auto.
# Run by: autopilot-start.sh before the run's first commit (it then makes the snapshot commit with the decision) and by
#         autopilot-doctor.sh. Many users sign commits (commit.gpgsign=true: GPG, an SSH key, 1Password, a hardware
#         key) with a key that asks for a passphrase, a touch or an approval on every commit; an unattended run would
#         stop at its first commit and wait for a person all night.
# Check:  commit.gpgsign and tag.gpgsign in the project's effective git config, gpg.format (openpgp, ssh, x509). With
#         sign=auto and commit signing on, a trial signature: an empty commit in a NEW temporary repository with the
#         project's signing settings passed as -c options (user.signingkey, user.name, user.email, gpg.*), stdin closed,
#         no terminal prompt (GIT_TERMINAL_PROMPT=0, SSH_ASKPASS_REQUIRE=never) and a time limit of 10 s; OpenPGP and
#         X.509 signers are called with --batch --pinentry-mode error through a tiny wrapper, so a passphrase that is
#         not cached fails at once instead of opening a dialog. An SSH signer that asks (1Password, a key needing a
#         touch) is stopped at the time limit; on Windows its whole process tree (taskkill /T).
# Prints: signing=on|off          commit.gpgsign is true (tags: tag_signing=on|off; the run's own tags are always
#                                 lightweight, made with -c tag.gpgsign=false)
#         format=openpgp|ssh|x509
#         probe=ok|asks|fails|skipped
#         sign=on|off|none        on: the run commits as usual (signed); off: every commit and tag of the run gets
#                                 git -c commit.gpgsign=false -c tag.gpgsign=false; none: signing is off anyway
#         reason=<one line>       why, for the start message, the report and the doctor
# Safety: never changes any git config (the user's global one or the repository's): the trial runs in a temporary
#         repository that is deleted afterwards, and the decision is applied by the caller with -c per command.
# Exit:   0 (also when git is missing: signing=off); 2 on a usage error.
# Compat: bash 3.2+ (macOS), GNU and BSD userlands, Git Bash on Windows (Git for Windows, gpg4win, the 1Password SSH
#         agent).

set -u
setting=auto root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --setting) [ $# -ge 2 ] || { echo "usage: autopilot-sign.sh [--setting auto|always|never] <project dir>" >&2; exit 2; }
               setting="$2"; shift 2 ;;
    --setting=*) setting="${1#--setting=}"; shift ;;
    -*) echo "autopilot-sign.sh: unknown option $1" >&2; exit 2 ;;
    *) root="$1"; shift ;;
  esac
done
[ -n "$root" ] || { echo "usage: autopilot-sign.sh [--setting auto|always|never] <project dir>" >&2; exit 2; }
setting="$(printf '%s' "$setting" | tr 'A-Z' 'a-z' | tr -d '[:space:]')"
case "$setting" in auto|always|never) ;; *) setting=auto ;; esac

out() { printf 'signing=%s\ntag_signing=%s\nformat=%s\nprobe=%s\nsign=%s\nreason=%s\n' "$cs" "$ts" "$fmt" "$probe" "$sign" "$1"; exit 0; }
cs=off ts=off fmt=openpgp probe=skipped sign=none
git --version >/dev/null 2>&1 || out "git is not installed"
g() { git -c core.fsmonitor=false -C "$root" "$@" 2>/dev/null | tr -d '\r'; }
[ "$(g config --type=bool --get commit.gpgsign)" = true ] && cs=on
[ "$(g config --type=bool --get tag.gpgsign)" = true ] && ts=on
f="$(g config --get gpg.format | tr 'A-Z' 'a-z')"; case "$f" in ssh|x509) fmt="$f" ;; esac
[ "$cs" = on ] || out "commit signing is off in your git config"
case "$setting" in
  never)  sign=off; out "sign=never in autopilot.conf" ;;
  always) sign=on;  out "sign=always in autopilot.conf (a key that asks will wait for you at every commit)" ;;
esac

# ---- the trial signature ------------------------------------------------------------------------------------------
lim=10
case "${AUTOPILOT_TEST:-}:${AUTOPILOT_SIGN_PROBE_TIMEOUT:-}" in 1:[1-9]|1:[1-9][0-9]) lim="$AUTOPILOT_SIGN_PROBE_TIMEOUT" ;; esac
tmp="$(mktemp -d 2>/dev/null)" || { probe=fails; sign=off; out "no temporary folder for the trial signature"; }
trap 'rm -rf "$tmp"' EXIT
git init -q "$tmp/r" >/dev/null 2>&1 || { probe=fails; sign=off; out "git init failed in a temporary folder"; }
# the project's signing settings, as -c options (git config -z: "key\nvalue\0")
cargs=()
while IFS= read -r -d '' kv; do
  k="${kv%%$'\n'*}"; v="${kv#*$'\n'}"; [ "$k" = "$kv" ] && v=true
  cargs+=(-c "$k=$v")
done < <(git -c core.fsmonitor=false -C "$root" config -z --get-regexp '^(user\.(signingkey|name|email)|gpg\..*)$' 2>/dev/null)
# OpenPGP / X.509: the signer runs with --batch --pinentry-mode error (no dialog; an uncached passphrase fails at once)
if [ "$fmt" != ssh ]; then
  real="$(g config --get "gpg.$fmt.program")"; [ -n "$real" ] || real="$(g config --get gpg.program)"
  [ -n "$real" ] || { [ "$fmt" = x509 ] && real=gpgsm || real=gpg; }
  q="'$(printf '%s' "$real" | sed "s/'/'\\\\''/g")'"
  printf '#!/bin/sh\nexec %s --batch --pinentry-mode error "$@"\n' "$q" > "$tmp/signer"
  chmod +x "$tmp/signer"
  wp="$tmp/signer"; command -v cygpath >/dev/null 2>&1 && wp="$(cygpath -m "$wp")"
  cargs+=(-c "gpg.$fmt.program=$wp")
fi
errf="$tmp/err"
set -m
# exec: the background pid IS git (as in the start script's gcommit; an env in between would break the process tree
# taskkill /T follows on Windows), so a timeout stops git and the signer it started
( export GIT_TERMINAL_PROMPT=0 SSH_ASKPASS_REQUIRE=never; unset GPG_TTY
  exec git -c core.fsmonitor=false -C "$tmp/r" -c user.name=autopilot -c user.email=autopilot@localhost "${cargs[@]}" \
    -c commit.gpgsign=true commit -q --no-verify --allow-empty -m "autopilot signing probe" > "$errf" 2>&1 < /dev/null ) &
pid=$!
set +m
t0="$SECONDS" timedout=0
while kill -0 "$pid" 2>/dev/null; do
  if [ $((SECONDS - t0)) -ge "$lim" ]; then
    if [ -r "/proc/$pid/winpid" ] && command -v taskkill >/dev/null 2>&1; then taskkill //F //T //PID "$(cat "/proc/$pid/winpid")" >/dev/null 2>&1; fi
    { kill -TERM -- "-$pid" || kill -TERM "$pid"; } 2>/dev/null
    sleep 1; { kill -KILL -- "-$pid" || kill -KILL "$pid"; } 2>/dev/null
    timedout=1; break
  fi
  sleep 0.2 2>/dev/null || sleep 1
done
wait "$pid" 2>/dev/null; rc=$?
if [ "$timedout" = 1 ]; then
  probe=asks; sign=off; out "your signing key waited for a person (no signature within ${lim} s: a passphrase, a touch or an approval)"
fi
if [ "$rc" = 0 ] && git -C "$tmp/r" cat-file commit HEAD 2>/dev/null | grep -q '^gpgsig'; then
  probe=ok; sign=on; out "your key signs without a person"
fi
e="$(tr -d '\r' < "$errf" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 1 | tr -d '\000-\037' | cut -c1-160)"
probe=fails; sign=off; out "signing did not work without a person${e:+ ($e)}"
