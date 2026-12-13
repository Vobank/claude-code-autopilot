# Finding projects and work worth doing

## Where to look

Start with the helper, then widen by hand when it runs dry.

```
gs.py scan                                  # languages from PROFILE.md; people who asked for help in the last 30 days
gs.py scan --lang Python --lang Kotlin      # several languages
gs.py scan --query "topic:cli"              # narrow to a topic: cli, education, accessibility, privacy, science
gs.py scan --stars 2000..20000 --limit 5    # now and then a bigger project
gs.py scan --asked-days 45                  # a slightly wider window when the list is short
```

By hand, with the GitHub CLI:

```
gh search issues --label "help wanted" --language python --state open --no-assignee --created ">=<date 30 days ago>" --sort created --limit 30
gh search issues --label bug --language python --state open --no-assignee --comments="<5" --created ">=<date 30 days ago>" --sort created
gh search issues "is:issue is:open label:bug reproduction" --language kotlin --sort updated
```

Areas where a small fix helps many people: education, accessibility, privacy and security tooling, science and
data, local-first and offline tools, developer tooling, small libraries many projects depend on.

## What makes a good task

Best first, roughly:

1. A bug with a clear reproduction that affects users (crash, wrong result, broken install). Reproduce it before
   anything else; if you cannot, ask a precise question in the issue instead of guessing a fix.
2. A failing CI on the main branch: maintainers feel it every day, and the fix is often small.
3. Missing tests around important, fragile code, when the maintainer asked for them or the code just broke.
4. Documentation that is wrong (not just short) for a real feature: verify against the code.
5. A question in Discussions (Q&A) or an issue that you can answer completely, checked by reading the code or
   running it. Only questions from the last 30 days: the author still needs it, and only they can accept it.

Size each one before starting: small (about 15 minutes for a person), medium (about an hour), large (half a day or
more). Prefer small and medium. Take a large one only after the maintainer agreed to the plan.

## Red flags: skip, or answers only

- The README or a pinned issue says the project is not accepting contributions, is in maintenance mode, or the
  maintainer is burned out or away.
- `gs.py vet` says SKIP or ANSWERS. ANSWERS means maintainers are slow on outside PRs: help there with answers.
- Many outside PRs hanging for weeks, or long-open PRs that already fix the issue you looked at.
- Heated threads, or maintainers who closed recent AI-assisted PRs with complaints.
- Issues that need a design decision only the maintainer can make ("should we support X?"): comment, don't code.
- The fix needs hardware, accounts, paid services or secrets you do not have, and the project's CI cannot test it.
- You cannot run the project or its tests anywhere (here, WSL, Docker, or the fork's CI): then answer, don't PR.

## Being a good guest

- Read CONTRIBUTING, the PR template and recent merged PRs before writing anything: copy their style.
- One open PR per project. Follow-ups on open PRs before new work.
- Credit others: link the issue, mention who found the cause first, add `Co-authored-by` for code you took.
- If someone else sends a fix for the same issue while you work, stop, and review theirs if you can help.
