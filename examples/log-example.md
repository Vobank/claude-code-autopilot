<!--
Illustrative example of .claude/autopilot/log.md about two and a half hours into a run on a small
open-source CLI ("csvq": query CSV files with SQL). The project and numbers are made up to show the
format and the level of thinking autopilot is asked for; a real log is written in the user's language.
-->

# Goal
Turn `csvq` (prototype: one 900-line `main.py`) into a CLI that data people can `pipx install` and
trust: run SQL over CSV files, correct with messy real-world CSVs, fast on 1 GB files, pleasant errors.
Users: analysts and developers who live in the terminal.

# Bar (definition of a finished professional product)
- [x] `pipx install csvq` and `csvq "select …" data.csv` work on Linux/macOS/Windows (CI matrix)
- [x] Architecture documented: docs/architecture.md + ADRs for engine and parsing
  judged by: review #1
- [x] Core split: parsing / planning / execution / output; no I/O in the core
- [x] Messy CSV: BOM, `;` delimiter, quoted newlines, ragged rows → handled or a one-line error with row number
  check: pytest -q tests/test_dialects.py
- [ ] 1 GB file, simple filter: < 8 s, memory < 300 MB (streaming)
  check: python bench/filter_1gb.py --max-seconds 8 --max-mb 300
- [x] Errors: no tracebacks for user errors; exit codes 0/1/2 documented
  check: pytest -q tests/test_cli_errors.py
- [x] `--help` with examples; `--format table|csv|json`
- [ ] Type inference with override (`--types amount=decimal`)
- [x] Tests: 94% of core lines, golden files for output formats, property tests for the CSV dialect sniffer
- [x] ruff + mypy --strict clean, pre-commit, CI on 3 OS
  check: ruff check . && mypy --strict src
- [ ] README: 10-second pitch, GIF, install, cookbook (10 recipes), troubleshooting
  judged by: review #3
- [ ] Security: no `eval`, SQL limited to SELECT, path traversal impossible in `--out`
- [ ] Release: tag → PyPI via trusted publishing; CHANGELOG
… (22 criteria in total)

# Quality gates
`ruff format --check .` · `ruff check .` · `mypy --strict src` · `pytest -q -x` (fast) / `pytest -q --cov` (full) · `python -m build`
Baseline at start: 41 ruff warnings, mypy not configured → now 0 / 0.

# Architecture
Done: docs/architecture.md (quality attributes ranked: correctness > memory > speed > ergonomics).
ADR 0001 engine: DuckDB vs. SQLite in-memory vs. own evaluator → DuckDB (streams CSV, typed, 1 dependency).
ADR 0002 CSV dialect: let DuckDB sniff vs. own sniffer → own pre-sniffer for BOM/encoding + DuckDB options (DuckDB mis-sniffs `;` with quoted commas — reproduced in test).
Top risk: DuckDB wheel size on Windows ARM → checked, available.

# Estimate to finished product
Readiness: 59% (13 of 22)
Remaining: about 3–5 h
Pace: actual ×0.8 of estimates
Updated: 14.03 16:40

# Plan (most valuable first)
- [ ] [major] Streaming + memory budget for 1 GB files — ~1 h
  - Outcome: `csvq "select * where amount > 100" big.csv` streams rows as they come
  - Accept: 1 GB synthetic file < 8 s, RSS < 300 MB; Ctrl-C exits cleanly with code 130; `limit 10` returns in < 1 s
  - Approach: DuckDB `read_csv` with `parallel=true`, fetch in record batches, writer per format consumes an iterator
  - Rejected: materialise to a temp DuckDB file — simpler but doubles disk I/O and breaks `limit` latency
  - Risks: JSON output must stay valid when interrupted; Windows console encoding
  - Verify: benchmark script in `bench/`, test with a generated 50 MB file in CI, manual Ctrl-C test
- [ ] [major] Security hardening: read-only connection, statement allow-list, `--out` path checks — ~0.5 h
- [ ] [medium] Type overrides `--types` — ~0.5 h
- [ ] [medium] README cookbook + GIF (vhs) — ~1 h
- [ ] [small stuff] batch: consistent flag names, `--version`, shell completion — ~0.5 h

# Done (newest first; older items move to archive.md)
- [x] Messy CSV handling (BOM, `;`, quoted newlines, ragged rows) — 23 new tests incl. property tests on the sniffer; real files from data.gov — est 1 h, took 1.2 h (15:20–16:35)
- [x] Error model: `CsvqError` hierarchy → one-line messages, exit codes — e2e tests for 9 failure cases — est 0.5 h, took 0.4 h
- [x] Strict review #1 (opus): 1 blocker (SQL `COPY` could write files), 3 major, 6 minor → blocker fixed first, rest planned
- [x] Walking skeleton: src layout, pyproject, CI matrix, one e2e test — est 0.5 h, took 0.6 h

# Decisions to review
- D-1: Working on branch `autopilot/20260314-1410`; your uncommitted `main.py` edits are its first commit
  ("State before autopilot"); rollback point: tag `autopilot-start-20260314-1410`.
- D-2: Untracked files left alone (not committed): `scratch.ipynb`, `.env.local`.
- D-3 [approved]: Chose DuckDB (ADR 0001): +18 MB install size, in exchange for streaming and correct typing.
- D-4: Dropped the undocumented `--sheet` flag from the prototype (XLSX is a non-goal; noted in CHANGELOG).
  - Why: nothing documented or tested used it, and keeping it meant an XLSX dependency for one hidden flag.

# Waiting for you
- PyPI account / trusted-publishing setup for releases.
- Publish the repo and the v1.0.0 tag.

# Stuck
(nothing)
