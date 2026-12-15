# Parallel lanes

Goal: the same work in less wall-clock time for about the same tokens. A lane is one helper agent (subagent) with its own
brief. You, the main session, are the only integrator: you brief, verify and merge.

## How many

lanes = min(the `lanes:` line `autopilot-start.sh` printed (`lanes=` from `autopilot.conf`, else from the `[autopilot]`
section of the family profile `vobank.conf`; default 3, 1–6; the hook does not enforce it), what the 5-hour window allows).
Window above 50% used: at most 2; above 70%: 1. Read the numbers as in `references/limits.md`. `lanes=1` = sequential.
The agent guard (a hook) does enforce a tripwire far above that: `agents_inflight` (default 12 in flight per session) and
`agent_depth` (default 2: main → agent → agent) in `autopilot.conf`; its deny means wait for an agent to finish or do the
step yourself (an agent: do it yourself and say in your answer what should be launched), never a retry or a workaround.
Pacing (`references/limits.md`): while the hook's reason carries a "Pacing: … ahead of pace" note, lanes = 1, on the
cheapest model that will cope; while paused for pacing, 0. When the user lifts pacing with their word, the configured
lanes apply again, and the window rule above still applies.

## What may fan out

Only independent work with **disjoint file sets**: different repos or worktrees, translations, docs, reviews of separate
parts, research. Never two writers on the same files. Work that needs another lane's result waits for it.
Lanes editing the same repo each get their own worktree, branched from the run branch's HEAD
(`git worktree add -b <lane> <path> HEAD`; give the lane its absolute path); you merge them one by one. Not the Agent
tool's `isolation: "worktree"`: it branches from the default branch (origin's main), so a lane would build on code
without this run's commits.
Name lane branches `lane/<name>` (or `wt/<name>`; Claude Code's isolated agents make `worktree-agent-*`): PR delivery
counts only these and `autopilot/*` as the run's own, and refuses commits that are also on any other local branch.
Review lanes per dimension (security, tests, docs, performance) may run in parallel; they only read.

## Scout once

Before the first fan-out in a project a cheap scout (`autopilot:scout`, haiku) maps it once: layout, entry points, how to
build and test, conventions. Pass that map into every lane brief; no lane re-reads the project to find its way.

## The brief (tight)

Goal; files in scope; what not to touch; how to verify (the targeted test, not the full suite); return format (short
conclusions, changed paths, no dumps); "return once, nothing left running". Set the model per lane (haiku mechanical,
sonnet building, opus only hard design).

## Long runs

Full suite, builds, long benchmarks: only in the main session, in the background, at most one at a time. Lanes run
targeted tests only. Never poll a lane: its completion wakes you.

**Headless (`claude -p`, the SDK):** a finished background task does not wake an ended turn there — the process exits.
Run lanes and long commands in the foreground, or keep working and collect each one with a blocking wait before ending
the turn (the Stop hook blocks a stop while one runs and says so).

## Integrating

Verify each return yourself (diff, targeted test) before merging; run the gates once on the merged result, then commit
your own files. A lane that overstepped its files is reverted, not patched.

## Is it worth it

Judge "same tokens, faster": total tokens should stay about what a sequential run would cost, so no duplicated reading
(the scout map is the cure) and briefs stay short. Stop fanning out, and go sequential for that kind of work, if lanes
keep needing rework, collide on files, or you re-read what they already read. Note the decision in the log.
