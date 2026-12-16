# Issue #87: an opt-in spend cap for sessions that pay per token (status line -> <config>/autopilot-spend/<session>,
# start script -> .spendbase, Stop hook -> spend_limit_usd and spend_per_hour_usd).
# Sourced by tests/run.sh (uses new_case, usage, hook, expect, flag_on, json_ok, mklink, ok, bad, SH, LINE, REPO, NOW).
# shellcheck shell=bash disable=SC2016
echo
echo "Spend cap (#87, opt-in): status line, start base, Stop hook"
spd() { printf '%s' "$H/.claude/autopilot-spend/sp1"; }
spline() {   # spline <cost JSON value>: one status line refresh of session sp1
  printf '{"session_id":"sp1","cost":{"total_cost_usd":%s,"total_duration_ms":5}}' "$1" | HOME="$H" "$SH" "$LINE" >/dev/null 2>>"$ERR"
}
new_case; spline 1.25
[ ! -e "$(spd)" ] && [ ! -e "$H/.claude/autopilot-spend" ] && ok "status line: no spend key set, no spend file (default unchanged)" || bad "spend default" "written"
printf 'spend_limit_usd=0\nspend_per_hour_usd=0\n' > "$H/.claude/autopilot.conf"; spline 1.25
[ ! -e "$(spd)" ] && ok "status line: keys at 0 write nothing" || bad "spend zero keys" "written"
printf 'spend_limit_usd=5\n' > "$H/.claude/autopilot.conf"; spline 1.25
grep -qx 'cost=1.25' "$(spd)" 2>/dev/null && grep -q '^at=[0-9]' "$(spd)" && ok "status line: with spend_limit_usd set, the session's cost is saved (cost=, at=)" || bad "spend file" "$(cat "$(spd)" 2>&1)"
spline 1e-7; grep -qx 'cost=0' "$(spd)" && ok "status line: an exponent cost (1e-7) is read as under a cent" || bad "spend exponent" "$(cat "$(spd)")"
spline 3.5E+2; grep -qx 'cost=0' "$(spd)" && ok "status line: a positive exponent is refused (file left as it was)" || bad "spend exponent+" "$(cat "$(spd)")"
new_case; printf 'spend_per_hour_usd=2\n' > "$H/.claude/autopilot.conf"; mkdir -p "$C/elsewhere"; mklink "$C/elsewhere" "$H/.claude/autopilot-spend" && {
  spline 1; [ -z "$(ls -A "$C/elsewhere")" ] && ok "status line: never writes through a linked spend folder" || bad "spend link" "$(ls -A "$C/elsewhere")"; }

# The Stop hook. sp_case: an owned run, fresh usage under every limit; sp_cost <dollars> [age s]: the status line's file
sp_case() { new_case; printf 'session=sp1\nnonce=spnonce123456\n' > "$A/on"; SID=sp1; TP=""; usage 10 3600 10 259200; mkdir -p "$H/.claude/autopilot-spend"; }
sp_cost() { printf 'cost=%s\nat=%s\n' "$1" $(( $(date +%s) - ${2:-0} )) > "$H/.claude/autopilot-spend/sp1"; }
sp_case; sp_cost 50; hook
expect "Stop hook: no spend key, any cost: held as before" continue
case "$OUT" in *spend*) bad "spend default note" "$OUT" ;; *) ok "Stop hook: no spend key, no spend note" ;; esac
sp_case; printf 'spend_limit_usd=10\n' > "$H/.claude/autopilot.conf"; sp_cost 3; hook
expect "Stop hook: first stop under the cap: held (the base is taken now)" continue
[ "$(cat "$A/.spendbase" 2>/dev/null)" = "sp1 spnonce123456 300" ] && ok "Stop hook: the base is this session's cost at the run's first stop, in cents" || bad "spend base" "$(cat "$A/.spendbase" 2>&1)"
sp_cost 12.99; hook
expect "Stop hook: \$9.99 spent of a \$10 cap: held" continue
sp_cost 13.00; hook
expect "Stop hook: \$10.00 spent of a \$10 cap: switched off with the amount" off 'spent $10.00 in this session (spend_limit_usd=10.00)'
sp_case; printf 'spend_limit_usd=7,5\n' > "$H/.claude/autopilot.conf"; printf 'sp1 spnonce123456 100\n' > "$A/.spendbase"; sp_cost 8.60; hook
expect "Stop hook: the start script's base counts and a decimal comma parses (\$7.60 of \$7.50)" off 'spend_limit_usd=7.50'
sp_case; printf 'spend_limit_usd=5\n' > "$H/.claude/autopilot.conf"; printf 'sp1 othernonce99 0\n' > "$A/.spendbase"; sp_cost 20; hook
expect "Stop hook: another run's base is not this run's (a new base is taken)" continue
sp_case; printf 'spend_limit_usd=5\n' > "$H/.claude/autopilot.conf"; sp_cost 20 1200; hook
expect "Stop hook: spend data older than 15 minutes is not enforced, and the hold says so" continue "no fresh spend data"
sp_case; printf 'spend_limit_usd=5\n' > "$H/.claude/autopilot.conf"; rm -f "$H/.claude/autopilot-spend/sp1"; hook
expect "Stop hook: no spend data at all (headless): the hold says the cap is not enforced" continue "no fresh spend data"
# the rate: one warning, then off
sp_case; printf 'spend_per_hour_usd=4\n' > "$H/.claude/autopilot.conf"; sp_cost 1; hook
[ -f "$A/.spendrate" ] && ok "Stop hook: the rate window starts at the first stop" || bad "spend rate start" "no .spendrate"
printf 'sp1 %s 100 0\n' $(( $(date +%s) - 1200 )) > "$A/.spendrate"; sp_cost 3; hook
expect "Stop hook: \$2 in 20 minutes (\$6/h over a \$4/h cap): a warning, still on" continue 'an hour (spend_per_hour_usd=4.00)'
printf 'sp1 %s 300 1\n' $(( $(date +%s) - 900 )) > "$A/.spendrate"; sp_cost 4.5; hook
expect "Stop hook: a second fast window right after the warning switches off" off 'spend rate stayed above the limit'
sp_case; printf 'spend_per_hour_usd=4\n' > "$H/.claude/autopilot.conf"; printf 'sp1 %s 100 1\n' $(( $(date +%s) - 1800 )) > "$A/.spendrate"; sp_cost 2; hook
expect "Stop hook: a calm window after a warning clears it" continue
case "$(cat "$A/.spendrate")" in *" 0") ok "Stop hook: the warned mark is reset by a calm window" ;; *) bad "spend rate reset" "$(cat "$A/.spendrate")" ;; esac
sp_case; printf 'spend_per_hour_usd=4\n' > "$H/.claude/autopilot.conf"; printf 'sp1 %s 100 0\n' $(( $(date +%s) - 300 )) > "$A/.spendrate"; sp_cost 9; hook
expect "Stop hook: a window shorter than 15 minutes is not judged" continue
case "$OUT" in *"an hour"*) bad "spend short window" "$OUT" ;; *) ok "Stop hook: no warning inside a short window" ;; esac
# the start script takes the base
if [ -n "${PY:-}" ]; then
  sp_case; rm -rf "$A"; printf 'spend_limit_usd=5\n' > "$H/.claude/autopilot.conf"; sp_cost 2.5
  git -C "$P" init -q 2>/dev/null; gitq commit -q --allow-empty -m init
  so="$(HOME="$H" CLAUDE_CODE_SESSION_ID=sp1 CLAUDE_PLUGIN_ROOT="" "$SH" "$REPO/scripts/autopilot-start.sh" "$P" --nonce spnonce654321 2>&1)"
  case "$so" in STARTED*) [ "$(cat "$A/.spendbase" 2>/dev/null)" = "sp1 spnonce654321 250" ] && ok "start: the session's cost at the start is the run's spend base" || bad "spend start base" "$(cat "$A/.spendbase" 2>&1)" ;;
    *) bad "spend start" "${so:0:300}" ;; esac
fi
grep -q '^spend_limit_usd=0' docs/guide.md && grep -q '^spend_per_hour_usd=0' docs/guide.ru.md \
  && ok "docs: the guide's config blocks document the spend keys" || bad "docs spend keys" "missing"
