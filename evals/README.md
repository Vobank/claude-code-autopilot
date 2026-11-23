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

Each case is `evals/<case>/prompt.md` (the user message) plus graders. Activation cases use a
`tool_used` grader on the `Skill` tool with the `autopilot` skill (`min: 1` for activation cases,
`max: 0` for the negative ones). `architecture-first` uses `file_exists`, an LLM judge with
`focus: {source: file, path: docs/architecture.md}`, and a regex on the trace. Results land in
`evals/results/` (git-ignored).

On native Windows `--allow-tools Bash` is unavailable (there is no OS sandbox), so the quality case
there measures the method without the Stop hook. For a full-run measurement use Linux, macOS or WSL2
and add `Bash` to the case's allowed tools.

Add a case whenever you change the skill description or activation rules: write it so it fails before
your change and passes after.

For multi-hour, whole-task measurements (hidden acceptance tests, wall time, tokens, n>=5 per arm) see
the [Arena](../arena/README.md): `evals/` checks single behaviours, the Arena scores finished work.
