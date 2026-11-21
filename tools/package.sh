#!/usr/bin/env bash
# Собирает dist/autopilot.zip для загрузки в claude.ai (Customize → Skills → Upload a skill).
# Внутри архива должна быть сама папка навыка: autopilot/SKILL.md.
set -eu
cd "$(dirname "$0")/.."
bash tools/build.sh --check
mkdir -p dist
rm -f dist/autopilot.zip
(cd skills && zip -qr ../dist/autopilot.zip autopilot)
echo "Готово: dist/autopilot.zip"
