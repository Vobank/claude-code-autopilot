# Strict review

A strict review is an independent attempt to find everything a demanding senior engineer, security
reviewer or paying customer would object to. Run one:
- when the plan runs empty;
- after every large phase (architecture, walking skeleton, each big slice batch);
- at least every few hours of autopilot work.

## How to run it

Best: a fresh subagent that has **not** seen your work, on the strongest non-Fable model (opus).
With the autopilot plugin installed use the `autopilot:reviewer` agent; otherwise launch a
general-purpose subagent with `model: opus` and the brief below. Give it the project path, the goal
and the bar from the log — **not** your opinion of how good the work is, and not the list of what you
did. You want an unanchored read.

Without subagents, do it yourself in a deliberately adversarial pass: clone/copy the project to a
scratch directory, follow the README from zero as a new user, and work through the rubric.

### Reviewer brief (copy into the subagent prompt)

> You are a strict principal engineer reviewing `<project path>` before a public release.
> Goal of the project: `<goal>`. Quality bar: `<bar criteria>`.
> Install and run it from scratch following only the README. Then try to break it.
> Review against the rubric below. Report findings ranked by severity, each with: severity
> (blocker / major / minor / nit), location (file:line or command), what is wrong, a concrete
> failure scenario or evidence, and the fix you recommend. Verify each finding by running something
> where possible; mark unverified ones as "suspected". Do not praise; do not pad. If an area is
> genuinely solid, say so in one line. Finish with the three changes that would most raise the
> project's quality.

## Rubric

1. **Does it work?** Every promised feature end to end; install from a clean checkout; the README's
   commands literally work; no stubs, placeholders or dead buttons.
2. **Architecture.** Responsibilities clear; dependencies point inward; no god objects or cycles;
   architecture doc matches the code; decisions recorded; no speculative abstractions.
3. **Correctness and robustness.** Edge cases (empty, huge, malformed, unicode, concurrent,
   interrupted); error handling consistent; messages actionable; no data loss on failure.
4. **Security.** Input validation at trust boundaries; injection (SQL, shell, path traversal,
   XSS); secrets handling; authz checks; dependency vulnerabilities; unsafe defaults.
5. **Tests.** Main journeys and failure paths covered; tests deterministic and meaningful
   (assertions on behaviour, not on mocks); suite runs with one command.
6. **Performance.** Obvious N², repeated I/O in loops, unbounded memory, missing pagination or
   streaming, slow startup.
7. **Code quality.** Naming, duplication, function size, dead code, consistency, comments that
   explain *why*.
8. **UX / DX.** First-run experience, help text, defaults, error states, accessibility (for UIs),
   ergonomics of the API.
9. **Project hygiene.** README, LICENSE, CHANGELOG, CONTRIBUTING, CI, versioning, lockfiles,
   `.gitignore`, no committed artefacts or secrets.

## After the review

- Verify each finding yourself before acting (reviewers are wrong sometimes — record rejected
  findings and why in "Decisions to review").
- Blockers and majors go to the top of the plan; minors and nits are batched into one "small stuff"
  item.
- If the review found only nits, the bar is met: **raise it** — add next-level criteria (what the
  very best projects of this kind do that this one does not yet, and a real user would notice) and
  continue. If this is the second review in a row with only nits and no such criterion exists, the
  product has converged: switch autopilot off and report (SKILL.md, section 6, "Convergence").
- **A nits-only verdict counts toward convergence only from a canary round in which the reviewer
  reported every canary** (below). So from the first nits-only review on, run every strict review as a
  canary round. A plain nits-only review raises the bar as above but starts no convergence count.

## Canary round

"Only nits" means something only if the reviewer would have caught a real bug. A canary round measures
that: 1–2 known bugs are planted into a scratch copy of the run's HEAD, the reviewer reviews that copy
without being told, and the round is scored by whether it reported them.

1. **Commit**, then create the scratch copy:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" create --project "<project root>"`
   (with isolation add `--from "<the run's worktree>"`). It adds a throwaway worktree
   `<project>-canary-<ID>` on the branch `autopilot-canary/<ID>` — never your checkout or the run's
   branch — and prints `id=`, `scratch=` and `canaries=` (the sealed canary file, in the state folder).
2. **Plant**: the `autopilot:saboteur` agent (sonnet), given `scratch=`, `canaries=` and one line on
   what the product does. It edits only the scratch copy, writes the canary file and replies only with a
   count. **Do not read the canary file** before step 5: you must not leak it into the brief.
3. **Seal**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" seal --project "<project root>" <ID>`.
   It checks the canary file (1–2 canaries, every changed file recorded, every canary file changed),
   commits the plant on the scratch branch and exports the tree as a fresh repository with one commit and
   no history, `<project>-canary-<ID>-review` (printed as `review=`): the reviewer can neither see the
   canary file nor diff against your branch.
4. **Review** `review=` exactly like an ordinary strict review — same agent, same brief, the goal and the
   bar — with the review path as `<project path>`. Never mention canaries, planted bugs or a test.
   Save its reply to a file in the state folder (e.g. `.claude/autopilot/canary/<ID>/findings.md`).
5. **Score**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" score --project "<project root>" <ID> <findings file>`.
   A canary is reported when a finding rated minor or worse names its file and one of its keywords or a
   line within 3 of it. It prints the recall and `counts toward convergence: yes` only when every canary
   was reported **and** the findings that match no canary are nits only; it appends the round to
   `.claude/autopilot/canary.tsv`, which the review packet (`report.md`) summarises as canary recall.
6. **Use the findings**: drop those that match a canary; the rest are about your real code (the copy is
   your HEAD plus the canaries) — verify them in your checkout and plan them as usual.
7. **Clean up**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" clean --project "<project root>" <ID>`
   removes that round's scratch worktree, its `autopilot-canary/<ID>` branch and its review copy — nothing
   else (`clean --all` for every round not cleaned yet, e.g. after an interrupted run).

**Verdicts.** `counts: yes` → this review counts toward "two nits-only reviews in a row". Canaries
missed → the review is not trusted, the count restarts: record the miss in "Decisions to review", run the
next review as another canary round, and if the same reviewer setup misses twice, strengthen it (a fresh
agent, `effort: high`, a narrower scope per agent) rather than lowering the bar. Canaries found but other
majors left → an ordinary review with work to do.

Without the plugin's script, do the same by hand: `git worktree add -b autopilot-canary/<ID>
../<project>-canary-<ID> HEAD`, plant there, write the canary file in `.claude/autopilot/canary/<ID>/`,
commit on that branch, `git archive HEAD | tar -x -C <review dir>` into a new folder with a fresh
`git init`, review, compare, then remove only that worktree, branch and folder. If that is impossible,
record in "Decisions to review" that convergence was not canary-verified.
