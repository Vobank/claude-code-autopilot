# 0001. Keep the session alive with a Stop hook

Status: accepted · Date: 2026-11-21

## Context
The product's core promise is "works until you say stop". Language models end their turn when they
judge the task complete, and instructions alone ("never stop") erode over long contexts.

## Options
1. **Prompt only** — strong wording in the skill. Pros: zero setup. Cons: the model still stops; no
   way to enforce limits or deadlines.
2. **External driver** — a script that re-invokes `claude -p` in a loop. Pros: total control.
   Cons: loses the interactive session, the user's context and the permissions UX; a separate process
   to install and babysit; harder on Windows.
3. **Stop hook** — Claude Code calls a command whenever the model tries to end its turn; returning
   `{"decision":"block","reason":…}` sends it back to work with a reason. Pros: native, interactive,
   per-project state, the reason re-anchors the model each round. Cons: depends on Claude Code's hook
   contract; Claude Code caps consecutive blocks (8 by default).

## Decision
Option 3. It keeps the user in their normal session and gives a deterministic place to enforce
deadlines, limits and spin protection.

## Consequences
The block cap must be raised (the skill sets `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` to a finite `"1000"`,
not `"0"`, only in the project's `.claude/settings.local.json` and creates `.claude/autopilot/block-cap-set`;
global settings are untouched; uninstall still handles the legacy global `"500"` with
`block_cap_set_by_autopilot=1`). Autopilot provides its own loop protection (`idle_limit`, with progress meaning a
log change plus, in git projects, a real file change since the previous stop). The variable takes effect in new sessions, so
the first run may still end after ~8 rounds; the user resumes it with `claude --continue`. The hook
must be fast, dependency-free and never crash.
