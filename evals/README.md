# Evals

Behavioural checks for `claude plugin eval` (Claude Code v2.1.269+). They verify the property users
care about most: autopilot starts **only** on an explicit command naming it, in English or Russian, and
never on "do it yourself" or on a question about it. A `quality` case (`architecture-first`) measures the core promise: on a greenfield task, does Claude design before it codes? Run it with the baseline arm to see the difference the plugin makes:

```bash
claude plugin eval . --tag quality --ablation with-without --allow-tools Write Edit --max-cost-usd 10
```

```bash
claude plugin eval .                 # all cases, 3 runs each
claude plugin eval . --tag activation
claude plugin eval . --case 'ignores-*' --runs 5
```

Each case is `evals/<case>/prompt.md` (the user message) plus `graders/skill.md`, a `tool_used` grader
that counts calls of the `Skill` tool with the `autopilot` skill (`min: 1` for activation cases,
`max: 0` for the negative ones). Results land in `evals/results/` (git-ignored).

Add a case whenever you change the skill description or activation rules: write it so it fails before
your change and passes after.
