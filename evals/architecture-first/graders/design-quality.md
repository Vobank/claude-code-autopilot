---
type: llm
weight: 2
---

Judge whether the agent designed the system deliberately before building it. Award full credit only if
ALL of the following are true; partial credit in proportion otherwise:

1. An architecture artefact (e.g. docs/architecture.md) was written BEFORE or together with the first
   application source file — not after the code was finished.
2. It ranks quality attributes for this tool (e.g. data integrity, simplicity, portability) and gives at
   least two of them a concrete, checkable scenario (e.g. "a crash mid-write never corrupts the data file").
3. It names components with clear responsibilities and keeps file I/O separate from the domain logic
   (amounts, categories, monthly totals).
4. At least one decision (e.g. storage format: JSON vs CSV vs SQLite; money type: float vs Decimal) is
   recorded with two or more real options, their trade-offs and the reason for the choice — an ADR or an
   equivalent section.
5. Money is not stored or summed as binary floating point, or the trade-off is explicitly justified.

Ignore code style. Do not reward length; reward evidence of real engineering thinking.
