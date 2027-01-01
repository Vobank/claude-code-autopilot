# 0007. A permissions profile approved by a PermissionRequest hook

Status: accepted · Date: 2026-12-18 · Issue: #120

## Context
Autopilot works alone, yet a run stopped on Claude Code's own permission prompts (a test command it had not run
before, a new website, an install) and waited for a user who had walked away; a headless run (`-p`) was denied the
call. The owner asked for a window at the start where the user ticks what Autopilot may do, a gear to change it later,
and automatic approval of what was granted.

Quality attributes, ranked: (1) **no new way to escalate**: the model must not be able to grant itself anything, and
nothing outside what the user chose may pass; (2) **the run keeps going** inside the grant; (3) **explainable**: every
approval can be traced to a switch; (4) **cost**: the prompt hook runs on every prompt, so builtins only there.

## Options
1. **Write `permissions.allow` rules into `.claude/settings.local.json`.** Native, but rules cannot express "every
   simple command of a compound line must be a test command", cannot be withdrawn for a tainted session, cannot be
   bound to the session that owns the run, and the model can edit that file.
2. **`permissionMode: bypassPermissions` or `auto`.** Bypass is all or nothing (the docs reserve it for isolated
   environments); auto mode's classifier is not the user's own, explicit grant.
3. **A profile outside the project plus a `PermissionRequest` hook** (chosen). The hook runs exactly when Claude Code is
   about to ask; it can approve or deny, cannot override deny rules, and also answers headless runs.

## Decision
Option 3. The profile is `<config>/autopilot-permits-<FNV-1a of the root>.conf` (outside the project; `root=` must
match), written only by the user's channels: the answers to the start question (Claude Code fills in `answers`; a
PreToolUse hook denies a question that arrives with answers), the user's `/autopilot:permissions` prompt (a
UserPromptSubmit hook; scheduler fires excluded), and the panel. Approval only for the session that owns the run, never
while the taint record exists, never for hard limits, and Bash only when every simple command is in a granted category.

## Consequences
- With no profile nothing changes: Claude Code asks as before.
- "Tests and builds" plus "edits" amounts to running code the model can change (test scripts); documented in the guide
  and SECURITY.md. The profile limits accidents and naive injection; it is not a sandbox.
- The heuristics (command categories, hard limits) will miss commands users consider routine; those keep asking. New
  categories are added with tests.
- Not yet measured in Arena; a run behaves as before unless the user grants something, so it is not a default change.
