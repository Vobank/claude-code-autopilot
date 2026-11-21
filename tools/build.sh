#!/usr/bin/env bash
# Вставляет scripts/*.sh в skills/autopilot/SKILL.md между маркерами
#   <!-- begin: scripts/имя.sh -->  …  <!-- end: scripts/имя.sh -->
# Скрипты живут внутри SKILL.md, чтобы навык работал одним файлом (в том числе после загрузки в claude.ai),
# а исходники лежат в scripts/, чтобы их было удобно править и тестировать.
#
#   bash tools/build.sh          обновить SKILL.md
#   bash tools/build.sh --check  только проверить, что SKILL.md актуален (для тестов и CI)
set -eu
cd "$(dirname "$0")/.."
skill="skills/autopilot/SKILL.md"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT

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
' "$skill" > "$out"

if [ "${1:-}" = "--check" ]; then
  if cmp -s "$out" "$skill"; then echo "SKILL.md актуален"; exit 0; fi
  echo "SKILL.md устарел: запусти bash tools/build.sh" >&2
  diff "$skill" "$out" >&2 || true
  exit 1
fi
cp "$out" "$skill"
echo "SKILL.md обновлён"
