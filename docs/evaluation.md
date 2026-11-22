# Autopilot — early evaluation

Back to the [README](../README.md).

The `architecture-first` eval gives Claude a greenfield task ("build a personal-expenses CLI in Python")
with and without the plugin; an LLM judge reads the resulting `docs/architecture.md`. All runs so far,
unfiltered (the graders were being fixed between them):

| Run | With autopilot | Without |
|---|---|---|
| 1 | 0.00 | 0.00 |
| 2 | 0.33 | 0.00 |
| 3 (final graders) | **0.80** | 0.20 |

In run 3 the plugin arm passed: architecture doc ✓, judge ✓ (3/3 votes), ADR files ✗, exact money
arithmetic ✓; the arm without the plugin passed only the money check. Since then the ADR-file grader was
removed (the method lets a small tool record decisions inside the architecture doc), and no recomputed
score is claimed. Limitations: n=1 per configuration, and the eval sandbox on Windows had no Bash, so this
measures autopilot's method applied without the Stop hook (the no-shell fallback), not a full multi-hour
run. An early signal, not a benchmark. Reproduce:
`claude plugin eval . --tag quality --ablation with-without --allow-tools Write Edit`.
