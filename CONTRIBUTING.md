# Contributing

Thanks for helping! Bug reports, ideas and pull requests are welcome.

## Ground rules
- Read [docs/architecture.md](docs/architecture.md) first; significant changes need an ADR in
  `docs/adr/` (template: `skills/autopilot/references/templates.md`).
- The hook must stay dependency-free bash that works on Linux, macOS (BSD tools) and Windows Git Bash,
  always exits 0 and always prints valid JSON or nothing.
- Every behaviour change comes with a test in `tests/run.sh`.

## Workflow
```bash
bash tools/build.sh        # after editing scripts/ — embeds them into references/standalone-setup.md
bash tests/run.sh          # must end with "failed: 0"; ~5000 checks: about 10-15 min on Linux, 50+ min on Windows Git Bash
TEST_PART=b bash tests/run.sh   # only the slow files (start, signing, PR delivery, installer); TEST_PART=a: all the rest
shellcheck scripts/*.sh tools/*.sh $(ls tests/*.sh | grep -vx tests/run.sh)   # no shellcheck? python -m venv .venv && .venv/bin/pip install shellcheck-py
shellcheck --extended-analysis=false tests/run.sh   # 0.10+; with the full analysis this file needs ~9.5 GB of memory
TEST_BASH=/bin/bash bash tests/run.sh             # macOS: also run the hook under the system bash 3.2
claude plugin validate .   # if you have Claude Code
claude plugin eval .       # optional: behavioural evals (see evals/README.md)
```

## Changing the skill
The skill is a prompt: small wording changes can change behaviour. Describe in the PR what problem
you observed in a real run, and prefer adding an eval case in `evals/` that fails before and passes
after.

## Releases
Bump the version in `.claude-plugin/plugin.json`, `skills/autopilot/SKILL.md`, both script headers and
`CHANGELOG.md` (tests enforce they agree), then `git tag vX.Y.Z && git push origin vX.Y.Z` (push only that tag: `--tags` would also publish the local `autopilot-start-*` rollback tags).
