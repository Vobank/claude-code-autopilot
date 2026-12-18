# Templates

Copy, then delete every section that does not apply. Empty headings are noise.

## `docs/architecture.md`

~~~markdown
# <Project> — architecture

Status: living document · last reviewed <YYYY-MM-DD>

## 1. Context and scope
<What the system does in two or three sentences, and for whom.>

```mermaid
flowchart LR
  user([User]) --> app[<Project>]
  app --> ext1[(External system / store)]
```

**Non-goals:** <what this deliberately does not do>

## 2. Quality attributes (ranked)
| # | Attribute | Scenario (measurable) |
|---|---|---|
| 1 | Reliability | <stimulus> → <expected response, with a number or exact behaviour> |
| 2 | Security | … |
| 3 | Maintainability | … |

When attributes conflict, the higher-ranked one wins.

## 3. Building blocks
```mermaid
flowchart TD
  cli[CLI / UI] --> core[Core domain]
  core --> port{{Storage port}}
  adapter[File / DB adapter] --> port
```
| Component | Responsibility | Public interface | Depends on |
|---|---|---|---|
| core | … | … | nothing outside core |

## 4. Data
<Entities, invariants, ownership, persistence format, migrations.>

## 5. Key flows
<The 1–3 most important runtime flows, as numbered steps or a sequence diagram.>

## 6. Cross-cutting decisions
- **Errors:** <recoverable vs. fatal; what the user sees; what is logged>
- **Configuration & secrets:** <sources and precedence; where secrets live>
- **Observability:** <logs, levels, metrics>
- **Concurrency:** <model>
- **Dependencies:** <policy>

## 7. Decisions
See `docs/adr/`. Index: <list of ADR titles>.

## 8. Risks and open questions
| Risk | Impact | Mitigation / plan item |
|---|---|---|

## 9. Current state (existing codebases only)
<As-is map, hot spots, known debt, and the to-be delta.>
~~~

## ADR — `docs/adr/NNNN-short-title.md`

```markdown
# NNNN. <Decision title in imperative form>

Status: accepted · Date: <YYYY-MM-DD>

## Context
<The forces at play: requirements, quality attributes, constraints. Neutral, factual.>

## Options
1. **<Option A>** — <how it works>. Pros: … Cons: …
2. **<Option B>** — … Pros: … Cons: …
3. **<Option C / do nothing>** — …

## Decision
<Chosen option and the one or two reasons that decided it, tied to ranked quality attributes.>

## Consequences
<What becomes easier, what becomes harder, what we must now do, when to revisit.>
```

## Micro-design (in the log, under a plan item)

```markdown
- [ ] [major] <Slice title> — ~N h
  - Outcome: <what the user can do afterwards>
  - Accept: <criterion 1>; <criterion 2>; <failure case behaves like …>
  - Approach: <one or two sentences, where it sits in the architecture>
  - Rejected: <strongest alternative> — <why not>
  - Risks: <edge cases to handle>
  - Verify: <tests to add; how to observe it working>
```

## Autopilot log — `.claude/autopilot/log.md`

```markdown
# Goal
> <the user's request, quoted verbatim: their own words, never edited; at most ~5 lines>
(what the user wants, in your own words, at most 4 lines; who the product is for)

# Non-goals
(what this run deliberately does not do, one line each, at most 5; the re-anchor after a compaction repeats them)
- ...

# Bar (definition of a finished professional product)
(10–30 verifiable criteria — what a strong professional team would ship; under each, `check: <command>`
when a command can prove it — exit 0 = met, read-only, minutes at most — else `judged by: review #N`; keep both
keys in English, literally, whatever the log's language: the verify script parses them)
- [ ] Every CLI error names the bad input and exits non-zero
  check: bash tests/cli-errors.sh
- [ ] The README quick start works on a clean checkout
  check: npm run build && node dist/cli.js --help
- [ ] The UI reads clearly on a phone-width screen
  judged by: review #2
- [ ] The parser refactor keeps every sample's output
  differential: for f in samples/*.csv; do python -m csvtool "$f"; done
  (a refactor or migration: `differential:` runs the command on the code at the run's start and on the current code
  and is met only when both print the same and exit alike; for state, print a fingerprint: a sorted dump or a hash)
- [ ] Exports are sorted by date [parked: D-5]
  (a parked criterion, see the log's D-5 line below: `autopilot-verify-bar.sh` counts it as parked, shows it
  on its own and does not run its checks; keep the marker exactly `[parked: D-n]`)

# Quality gates
(exact commands: format, lint, types, tests, build; baseline warning count)

# Architecture
(phase status; links to docs/architecture.md and ADRs; top risks)

# Estimate to finished product
Readiness: NN% (N of M bar criteria met; verified X/M by checks)
Remaining: about X–Y h of autopilot work
Pace: actual time runs ×K of estimates
Updated: DD.MM HH:MM

# Plan (most valuable first)
- [ ] [major] ... — ~N h   (micro-design underneath when started)
- [ ] [medium] ... — ~N h
- [ ] [small stuff] batch: ... — ~N h

# Done (newest first; older items move to archive.md)
(over ~8 KB: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-log-trim.sh" "<project root>"` moves Done items past the
newest 12 and earlier runs' marker lines to archive.md; every start does it too)
- [x] ... — how verified — estimate N h, took M h (HH:MM–HH:MM)

# Not verified yet
(only real gaps: a Done entry that skipped a check — a platform not run, a live path only read, a test run on a
stale snapshot — adds one line: what, why not checked, how to check it; the round that verifies it deletes the line;
section empty: leave it out; "Не проверено" in a Russian log)
- <what> — <why not checked> — <how to check>

# Decisions to review
(where you chose without the user, and what you chose; one line each, numbered D-1, D-2… in order —
never renumber or reuse an id; the phone app approves, vetoes or asks about them by id. A recorded decision is
settled: reopen it only with new evidence, as a new D-n that names the old one; the re-anchor repeats the newest five)
- D-1: <what you chose> — <why; the strongest alternative> (<where: file, ADR, plan item or commit>)
- D-2 [approved]: …
- D-3 [vetoed]: …
  - Veto: <what you undid or redid, commit>
- D-4: …
  - Why: <the answer to an "explain D-4" from the phone, 1–4 lines>
- D-5: criterion <id or text> looks wrong: <evidence: the failing command and its output, or the contradiction
  quoted from the spec with its source>; parked
  (the "criterion or test is wrong" outcome: stop working on it, never game, special-case or silently edit it;
  mark the criterion `[parked: D-5]` in the Bar and add one line under "Waiting for you" naming D-5 with a
  proposed default; same form for a test: `test <path> looks wrong: …; parked`)

# Waiting for you
(what needs a human: push, deploy, payments, access, passwords, taste calls; also every parked criterion or test,
as one line "D-n parked: <question> (default: <what happens if you say nothing>)")

# Stuck
(what failed after 3 attempts, and why; also dead ends: an approach tried and dropped — what, why it failed — so a
later session does not retry it; the re-anchor repeats the first four)
```

Decision ids (`D-n`) and the status markers `[approved]` / `[vetoed]` stay in this exact form whatever language
the log is written in: the autopilot phone app reads them. Explanations and veto notes go on indented lines under
their decision.
