#!/usr/bin/env bash
# Builds dist/autopilot.zip — the bare-skill package for claude.ai (Customize → Skills → Upload a skill)
# and for unzipping into ~/.claude/skills/. The archive must contain the skill folder itself: autopilot/SKILL.md.
# Uses `zip` when available, otherwise Python's zipfile (e.g. Git Bash on Windows has no zip).
set -eu
cd "$(dirname "$0")/.."
bash tools/build.sh --check
mkdir -p dist
rm -f dist/autopilot.zip
if command -v zip >/dev/null 2>&1; then
  (cd skills && zip -qr ../dist/autopilot.zip autopilot)
else
  py=""
  for c in python3 python; do "$c" -c 'import zipfile' >/dev/null 2>&1 && { py="$c"; break; }; done
  [ -n "$py" ] || { echo "Need zip or Python to build the archive" >&2; exit 1; }
  "$py" -I -c '
import os, sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for d, _, files in os.walk("skills/autopilot"):
        for f in sorted(files):
            p = os.path.join(d, f)
            z.write(p, os.path.relpath(p, "skills").replace(os.sep, "/"))
' dist/autopilot.zip
fi
echo "Built dist/autopilot.zip"
