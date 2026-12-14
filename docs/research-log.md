# Research log

What outside sources were read for ideas, and what became of each idea (see "Research loop" in CLAUDE.md).
Numbers are the authors' own unless marked measured by us.

| Date | Source | Idea | Decision |
|---|---|---|---|
| 2026-12-14 | Samir Eldirini, "Replacing compaction with a handover" (dev.to), comment by Nilesh Sharma | `SessionStart` hook on `compact`/`resume` re-injects the run's state; `PreCompact` can block compaction | #29 (re-anchor): implemented in fd1f929, arena pending; blocking compaction belongs to #27 |
| 2026-12-14 | same article, comment by Harpreet Arneja | the handover lists what was *not* verified | #30, implemented in c8d0584 |
| 2026-12-14 | same article (Samir Eldirini) | rotate at 38% of context at a turn end, 60 s countdown, never while background work runs | already #27; the status line's `context_window.used_percentage` (docs) answers its first open question. 38% is not shown to be tuned: no numbers |
| 2026-12-14 | Anthropic, "Effective harnesses for long-running agents" | flip-only feature list: agents may only flip `passes`, never edit or remove items | #31 (bar ledger) |
| 2026-12-14 | Anthropic, same post | start each session with a smoke test before new work | folded into #29 (baseline check after a compaction) |
| 2026-12-14 | yurukusa, "108 hours unattended" (dev.to) | PreToolUse tripwire for `rm -rf`, `git reset --hard`, `git push --force` (author estimates ~70% of accidents prevented; no measurement) | #32, implemented in b350794 |
| 2026-12-14 | mjmirza, "3 patterns broke… 7 days" (dev.to) + Claude Code hooks docs (`StopFailure`) | a turn that ends on an API error fires no Stop hook: record it, tell the user | #33 |
| 2026-12-14 | mjmirza, same post | commit small batches; release locks of dead PIDs | rejected: Autopilot commits per item and its locks expire (mkdir locks, 60 s staleness) |
| 2026-12-14 | Claude Code hooks docs | `transcript_path` is written asynchronously and may lag; use `last_assistant_message` | #34 |
| 2026-12-14 | Claude Code hooks docs (Stop input) | the Stop input carries `background_tasks` (the live task registry) and `session_crons`; the transcript may miss its last lines at stop time | #34 implemented in bb2e8fa: the background-agent wait reads `background_tasks` first; the transcript fallback is re-read once after 0.2 s only where a missing line would switch autopilot off or let a stop through for good (the nonce claim also re-reads once). `headless()` needs no change: every transcript line carries the entrypoint, and the environment variable comes first |
| 2026-12-14 | thebasedcapital, "episodic execution" (dev.to) | fresh `claude -p` per episode, check HANDOFF.md against git; stop on diminishing returns (< 0.5 tasks/episode × 3) | rotation → #27; diminishing returns rejected: covered by spinning, Convergence and "every round must pay for itself" |
| 2026-12-14 | futureagi, "Ralph loop production failure modes" | halt after identical actions; detect files flip-flopping | rejected: `autopilot-churn.sh` (oscillation) and the spinning rule exist |
| 2026-12-14 | developersdigest, pass/fail oracle | reviewers need objective acceptance criteria | rejected: the bar already demands `check:` or `judged by: review #N` per criterion |
| 2026-12-14 | futureagi; claudeissues 78133 | stubs pass a shallow read; false "done" from a proxy check on the wrong layer | rejected as new work: the reviewer runs the project from scratch; receipts record gates really run (process identity in receipts: no failure seen yet, revisit if one is) |
| 2026-12-14 | Claude Code changelog 2.1.336–2.1.346 | auto mode ignores approvals from skill/command/agent hooks (plugin hooks still count); `claude -p` timeouts over 10 min fixed | noted; no change needed (our guards deny, they do not approve) |
