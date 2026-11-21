# 0004. English for model-facing text, the user's language for conversation

Status: accepted · Date: 2026-11-21

## Context
v1 was written entirely in Russian. The goal is broad adoption on GitHub, while keeping the original
Russian-speaking audience first-class.

## Options
1. **Russian only.** Cons: excludes most potential users and contributors.
2. **Two skills (EN and RU).** Cons: two copies drift; both may trigger.
3. **One English skill that tells Claude to talk in the user's language;** trigger words in both
   languages; README in English with a full Russian translation; status-line labels via `lang=`.

## Decision
Option 3. Models follow English instructions at least as reliably, contributors can read them, and
the user-visible behaviour stays in the user's language.

## Consequences
Hook reasons are English. Russian trigger phrases and the `да-да-да` unlock are kept explicitly.
Tests require both trigger words in the skill description.
