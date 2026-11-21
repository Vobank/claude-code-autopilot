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
