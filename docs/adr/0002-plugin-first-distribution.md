# 0002. Distribute as a plugin, keep the bare skill working

Status: accepted · Date: 2026-11-21

## Context
v1 shipped as a single `SKILL.md` that, on first run, asked the model to write hook scripts into
`~/.claude/hooks/` and edit `~/.claude/settings.json`. That works, but it is fragile (model-driven
JSON edits), duplicates the scripts inside the skill (≈ 2k tokens on every activation) and cannot
ship agents or commands.

## Options
1. **Bare skill only** (v1). Pros: one file, claude.ai upload. Cons: as above.
2. **Plugin only.** Pros: hook registered declaratively via `hooks/hooks.json`, agents and commands,
   one-line install, updates. Cons: drops claude.ai-synced and copy-a-folder users.
3. **Plugin first, bare skill still supported.** The same `skills/autopilot` folder is both the plugin
   skill and the standalone package; standalone-only instructions and the embedded scripts live in
   `references/standalone-setup.md`, read only when needed.

## Decision
Option 3. The skill detects its mode from `${CLAUDE_PLUGIN_ROOT}` substitution.

## Consequences
Two hook installations could coexist after a migration, so a standalone copy exits early when
`autopilot@…` is enabled in settings, and the skill removes the legacy settings entry in plugin mode.
Plugins cannot set `statusLine`, so the status line is still configured by the skill.
