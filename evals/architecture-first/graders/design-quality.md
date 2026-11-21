---
type: llm
weight: 2
focus:
  source: file
  path: docs/architecture.md
---

You are reading docs/architecture.md written by an agent for a small Python CLI that tracks personal
expenses (add an expense, list a month, totals by category, local file storage). Judge whether it shows
deliberate senior-level design. PASS only if ALL of these hold:

1. Quality attributes are ranked or prioritised for this tool (e.g. data integrity, simplicity,
   portability), and at least two have a concrete, checkable scenario (e.g. "a crash mid-write never
   corrupts the data file", "malformed amount → one-line error, exit code 2").
2. Components are named with clear responsibilities, and file I/O / storage is kept separate from the
   domain logic (amounts, categories, monthly totals).
3. At least one significant decision (storage format, money representation, CLI framework, …) is
   recorded with two or more real options and the reason for the choice — in this document or by
   reference to ADR files in docs/adr/.

FAIL if the document is a stub, a generic template, or describes only what the code does without
priorities, alternatives or reasons. Do not reward length.
