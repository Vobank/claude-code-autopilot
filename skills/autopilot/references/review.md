# Strict review

A strict review is an independent attempt to find everything a demanding senior engineer, security
reviewer or paying customer would object to. Run one:
- when the plan runs empty;
- after every large phase (architecture, walking skeleton, each big slice batch);
- at least every few hours of autopilot work.

## How to run it

Best: a fresh subagent that has **not** seen your work. Regular rounds run on `sonnet`; the round that
would confirm Convergence (the canary round) and reviews of security-critical changes run on `opus` —
never Fable. With the autopilot plugin installed use the `autopilot:reviewer` agent (sonnet by default;
pass `model: "opus"` for those rounds); otherwise launch a general-purpose subagent with that model and
the brief below. Give it the project path, the goal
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
> A blocker or major needs a runnable repro (a failing command or test, or exact steps with the observed output); without one, list it under "Claimed, unproven". Findings outside the goal or the bar go under "Backlog (out of scope)".
> Convergence rounds only (see Held-out probes below): before reading the project's tests, write 2-3 held-out probes from the goal, the bar and the README alone, run them, and report them as the "Held-out probes" table.
> If the packet has a "Not verified yet" section, start there: check each listed gap first, and say which still stand.
> If the packet has a "Bar changes during the run" section (criteria removed or reworded, or check commands
> changed since the run's first verification), judge each change: a legitimate correction or a weakening of the bar?
> If the packet has an "Evidence notes" section (test, test-config, CI or hook-settings changes since the start tag; claims of passing tests without a gate receipt), judge each: a legitimate change or a weakened oracle, a backed claim or an unbacked one?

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
10. **Documentation.** README tells a newcomer what it is, how to install, a working usage example,
   limits and error behaviour; every public function and class has a docstring (contract, errors).
   A missing usage example or an undocumented public API is a finding, not a nit.

## After the review

**A parked criterion or test** (#53): one that contradicts the goal or spec may be parked with
`D-n: criterion <id> looks wrong: <evidence>; parked` (`[parked: D-n]` in the Bar, a line under "Waiting for you").
It does not block convergence only with evidence the reviewer re-runs: a failing command with its output, or a
contradiction quoted from the spec. Otherwise, or if it was edited, special-cased or gamed instead, it is open: a
major. "Too hard" is never evidence.

**Repro rule.** A blocker or major counts only with a runnable repro; run it before planning the fix, and if it
does not fail, reject the finding (why: "Decisions to review"). Findings without a repro go to the non-blocking
**claimed, unproven** list: not planned, kept visible, re-promoted once someone gets a repro. Out-of-scope findings go
to a **backlog** list (listed in the summary, not fixed now). An axis marked "not verified" goes to "Not verified yet".

- Verify each finding yourself; record rejected ones and why in "Decisions to review".
- Blockers and majors go to the top of the plan; minors and nits are batched into one "small stuff"
  item.
- If the review found only nits, the bar is met: **raise it** — add next-level criteria (what the
  very best projects of this kind do that this one does not yet, and a real user would notice) and
  continue. If this is the second review in a row with only nits and no such criterion exists, the
  product has converged: switch autopilot off and report (SKILL.md, section 6, "Convergence").
- **Stop raising the bar** when the only findings left are non-spec nits (nothing a repro, the goal or the bar
  names), every machine check passes and no claimed finding has a repro: that review counts as nits-only and the
  bar stays where it is. Raise it only for a gap a real user would notice, so over-flagging cannot keep a run busy.
- **A nits-only verdict counts toward convergence only from a canary round in which the reviewer
  reported every canary** (below). So the strict review that would confirm convergence (the one after
  a nits-only round) runs as a canary round. A plain nits-only review raises the bar as above but starts no convergence count.

**Vary the two convergence reviews** (#54): same-family reviews can share a blind spot.
The first: diff and spec first (changes against the goal and bar, then run it).
The second: use the product from outside the repo as a newcomer (scratch copy, README only, source only once
something fails). Different tiers where allowed (`sonnet`, canary round `opus`). Never drop the second.

**Held-out probes** (#51). The run's tests are the checks it can see; a probe is one it never saw. Both
convergence reviews get the brief line above: each probe is a concrete input or command and the output the goal implies,
not covered by an existing test (replace one that is), run against the product, reported as `probe | command | expected |
observed | pass/fail`. A failing probe is a finding with its repro. Record the round with `--probes <passed>/<run>`; the
receipt refuses `nits only` with a failure. Keep probes held out: log only the counts and the failures' findings, never
pass earlier probes to the next reviewer; a fixed failure may become a regression test, and the next round writes new ones.
`report.md` sets the probe pass rate against the visible gates at the same commits: the gap is what the tests miss.

**Report the evidence.** `report.md` carries the canary recall (`canary.tsv`); the final summary also says how many
convergence rounds ran "without canary" (a weaker run; no script counts it yet).

**Tree check** (#52). Around every strict review round: `autopilot-canary.sh snapshot --project "<root>"` before
the reviewer, `check` after it (canary round: add `--canary <ID>`). `tree=changed` (HEAD, tracked or untracked files;
not ignored files or `.claude/autopilot/`) voids the round: revert it, or keep it only by a logged decision.

## Canary round

"Only nits" means something only if the reviewer would have caught a real bug. A canary round measures that: 1–2 known bugs are planted into a scratch copy of the run's HEAD, the reviewer reviews that copy
without being told, and the round is scored by whether it reported them.

**What it hides, and what it does not.** The canary is hidden from the reviewer's brief and from the copy's git
history (one fresh commit, nothing to diff against your branch). It is **not a sandbox**: the sealed canary file sits
on the same filesystem (read-only, outside the project, under `~/.claude/autopilot-canary/<ID>/`), so a reviewer that
goes looking can find it; the saboteur's confinement is enforced by its prompt only. Never put a path to either in
the reviewer's brief.

**When to run one (bounded cost).** Only on the round that would *confirm* convergence: after one nits-only round,
the next confirming review is a canary round — never earlier. At most **2 canary rounds per convergence attempt**:
if the first misses a canary, one stronger retry (fresh agent, `effort: high`, narrower scope) is the maximum; if that
misses too, fall back to the normal rule (two nits-only reviews in a row) and note in the log and summary
"canary not caught — convergence measured without canary". Ask first: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" gate --rounds <N>`
(N = canary rounds already run in this attempt) prints `canary=no` when N is 2, when the 5-hour usage in
`~/.claude/autopilot-usage` is above 50%, or when the weekly budget is nearly spent (within 10 points of
`weekly_limit`, not on a free day) — then skip the canary round and use the normal rule, noting that convergence was
measured without canary. No usage file: the usage rules cannot apply, the round limit still does.

**Kinds and the clean round** (#50). The saboteur plants bugs, **gate-gaming** (a gate passes without the behaviour:
special-cased input, weakened assertion, skipped test) and **Potemkin** features (no handler, mock data, dead link). `create --clean` makes an untouched copy: seal it with no
canary file; `score` reports "clean round: N false findings" (blocker/major; verify each). It never counts toward
convergence and uses one of the 2 rounds.

1. **Commit**, then create the scratch copy:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" create --project "<project root>"`
   (with isolation add `--from "<the run's worktree>"`). It adds a throwaway worktree
   `<project>-canary-<ID>` on the branch `autopilot-canary/<ID>` — never your checkout or the run's
   branch — and prints `id=`, `scratch=` and `canaries=` (the sealed canary file, outside the project in `~/.claude/autopilot-canary/<ID>/`).
2. **Plant**: the `autopilot:saboteur` agent (sonnet), given `scratch=`, `canaries=` and one line on
   what the product does. It edits only the scratch copy, writes the canary file and replies only with a
   count. **Do not read the canary file** before step 5: you must not leak it into the brief.
3. **Seal**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" seal --project "<project root>" <ID>`.
   It checks the canary file (1–2 canaries, every changed file recorded, every canary file changed),
   commits the plant on the scratch branch and exports the tree as a fresh repository with one commit and
   no history, `<project>-canary-<ID>-review` (printed as `review=`): the copy holds no canary file and no
   history to diff against your branch (hidden, not sandboxed — see above). It also refuses to seal if the run's
   branch or main moved since `create` (the saboteur is confined by its prompt only).
4. **Review** `review=` exactly like an ordinary strict review — same agent, same brief, the goal and the
   bar — with the review path as `<project path>`. Never mention canaries, planted bugs or a test.
   Save its reply to a file in the state folder (e.g. `.claude/autopilot/canary/<ID>/findings.md`).
5. **Score**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" score --project "<project root>" <ID> <findings file>`.
   A canary is reported when a finding rated minor or worse names its file and either a specific
   identifier from its keywords (not a generic word like "error" or "bug") or a line within 3 of it. A finding with
   no severity word still matches and counts as minor; an unrated list item that matches nothing counts as minor too,
   so it blocks "nits-only". It prints the recall and `counts toward convergence: yes` only when every canary
   was reported **and** the findings that match no canary are nits only; it appends the round to
   `.claude/autopilot/canary.tsv`, which the review packet (`report.md`) summarises as canary recall.
6. **Use the findings**: drop those that match a canary; the rest are about your real code (the copy is
   your HEAD plus the canaries) — verify them in your checkout and plan them as usual.
7. **Clean up**: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-canary.sh" clean --project "<project root>" <ID>`
   removes that round's scratch worktree, its `autopilot-canary/<ID>` branch, its review copy and its sealed canary file — nothing
   else (`clean --all` for every round not cleaned yet, e.g. after an interrupted run).

**Verdicts.** `counts: yes` → this review counts toward "two nits-only reviews in a row". Canaries
missed → the review is not trusted, the count restarts: record the miss in "Decisions to review" and run **one**
stronger retry as a second canary round (a fresh agent, `effort: high`, a narrower scope per agent — not a lower
bar). A second miss ends the canary rounds of this attempt: fall back to the normal rule and note "canary not caught —
convergence measured without canary". Canaries found but other
majors left → an ordinary review with work to do.

Without the plugin's script, do the same by hand: `git worktree add -b autopilot-canary/<ID>
../<project>-canary-<ID> HEAD`, plant there, write the canary file in `.claude/autopilot/canary/<ID>/`,
commit on that branch, `git archive HEAD | tar -x -C <review dir>` into a new folder with a fresh
`git init`, review, compare, then remove only that worktree, branch and folder. If that is impossible,
record in "Decisions to review" that convergence was not canary-verified.
