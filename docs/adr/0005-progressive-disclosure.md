# 0005. Method in on-demand reference files

Status: accepted · Date: 2026-11-21

## Context
The engineering method (architecture, gates, review, templates) is long. Everything in `SKILL.md` is
loaded on activation and then rides along in the context for hours.

## Options
1. **Everything in `SKILL.md`.** Pros: the model cannot miss it. Cons: ≈ 12k tokens per activation,
   most of it irrelevant at any given moment.
2. **Short `SKILL.md` + `references/*.md` read at the step that needs them.** Pros: lean core, deep
   detail on demand. Cons: the model might skip a reference.

## Decision
Option 2, with explicit "read X now" pointers at the steps that need each file, and the hook's
continue-reason reminding the model to reopen the playbook.

## Consequences
`SKILL.md` stays ≈ 5k tokens. Tests verify that every referenced file exists.
