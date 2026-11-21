#!/usr/bin/env bash
# Embeds scripts/*.sh into the skill's Markdown files between markers
#   <!-- begin: scripts/name.sh -->  …  <!-- end: scripts/name.sh -->
# The scripts live inside the skill so a bare-skill install (claude.ai upload, copied folder) works
# without the plugin; the sources live in scripts/ so they are easy to edit, lint and test.
#
#   bash tools/build.sh          update the embedded copies
#   bash tools/build.sh --check  only verify they are current (tests and CI)
set -eu
cd "$(dirname "$0")/.."
targets="skills/autopilot/references/standalone-setup.md"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
status=0

for f in $targets; do
  awk '
    /^<!-- begin: .* -->$/ {
      file = $3; print
      print "```bash"
      while ((getline line < file) > 0) print line
      close(file)
      print "```"
      skip = 1; next
    }
    /^<!-- end: .* -->$/ { skip = 0 }
    !skip { print }
  ' "$f" > "$out"
  if [ "${1:-}" = "--check" ]; then
    if cmp -s "$out" "$f"; then echo "$f is current"
    else echo "$f is stale: run bash tools/build.sh" >&2; diff "$f" "$out" >&2 || true; status=1; fi
  else
    cp "$out" "$f"; echo "$f updated"
  fi
done
exit "$status"
