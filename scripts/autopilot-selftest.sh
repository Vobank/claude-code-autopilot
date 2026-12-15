#!/usr/bin/env bash
# claude-code-autopilot v2.3.2 — self-test: runs the Stop hook and the status-line script in a temporary home; in a
# plugin install (hooks/hooks.json above the scripts folder) also the guard probe (autopilot-guard-probe.sh).
# Usage:  bash autopilot-selftest.sh [scripts folder]   (default: the folder this script is in)
# Output: one line, "selftest ok: ..." (exit 0) or "selftest FAIL: ..." (exit 1). Writes only in a temporary
#         directory it removes; never reads or writes the real config or any project. Paths may contain spaces.
d="${1:-$(cd "$(dirname "$0")" 2>/dev/null && pwd)}"
for f in autopilot-stop.sh autopilot-statusline.sh; do
  [ -f "$d/$f" ] || { echo "selftest FAIL: $d/$f is missing"; exit 1; }
done
T="$(mktemp -d 2>/dev/null)" || { echo "selftest FAIL: cannot create a temporary directory"; exit 1; }
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/.claude/autopilot"; printf 'session=t\n' > "$T/.claude/autopilot/on"
hook="$(echo '{"session_id":"t"}' | HOME="$T" CLAUDE_CONFIG_DIR="$T/.claude" CLAUDE_PROJECT_DIR="$T" bash "$d/autopilot-stop.sh" 2>&1)"
line="$(echo '{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":9999999999}}}' | HOME="$T" CLAUDE_CONFIG_DIR="$T/.claude" bash "$d/autopilot-statusline.sh" 2>&1)"
case "$hook" in *'"decision":"block"'*) ;; *) echo "selftest FAIL: the Stop hook did not block a held run: ${hook:0:120}" | tr '\n\r' '  '; echo; exit 1 ;; esac
case "$line" in *'5h: 12%'*) ;; *) echo "selftest FAIL: the status line printed no limit figures: ${line:0:120}" | tr '\n\r' '  '; echo; exit 1 ;; esac
gok=""
if [ -f "$d/../hooks/hooks.json" ] && [ -f "$d/autopilot-guard-probe.sh" ]; then
  nl=$'\n'; g="$(bash "$d/autopilot-guard-probe.sh" "$d/.." 2>&1)" || { echo "selftest FAIL: ${g%%"$nl"*}"; exit 1; }
  gok=", guards stop their probes"
fi
echo "selftest ok: Stop hook holds a run (decision: block), status line shows 5h: 12%$gok"
