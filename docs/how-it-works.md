# Autopilot — how it works

Back to the [README](../README.md).

A single instruction "don't stop" is not enough: the model eventually decides it is finished. So
autopilot leans on Claude Code's own mechanisms:

| Part | Role |
|---|---|
| Skill `autopilot` | The method: discovery, bar, architecture, slices, gates, review, log, limits, stopping |
| Stop hook | A Claude Code hook that fires whenever Claude tries to end its turn. While `.claude/autopilot/on` exists it sends Claude back to work — only in the session that owns the flag (plus sure start: at most twice, a turn whose own prompt was the user's explicit autopilot command but which ended unstarted). Switches autopilot off on deadline, limits or spinning |
| Status line | Claude Code exposes limit usage only to the status line, so the script saves it for the hook and shows `● autopilot: on · 5h: 23% · week: 41% · ▶ autopilot` (with your own status line kept, that line in place of the percentages) |
| Agents | `autopilot:architect` (opus) drafts and critiques designs, `autopilot:reviewer` (sonnet; opus for the Convergence round) reviews unanchored, `autopilot:scout` (haiku) does cheap read-only searches and summaries, `autopilot:saboteur` (sonnet) plants known bugs into a throwaway copy for canary review rounds (`scripts/autopilot-canary.sh`) |
| Log | `.claude/autopilot/log.md` — memory between rounds |
| Proof | `scripts/autopilot-verify-bar.sh` runs each bar criterion's `check:` command ("verified X/Y · claimed Z/Y"); `scripts/autopilot-receipt.py` records gates and review verdicts into a hash chain over the run's commits (`receipt.json`, checked by `tools/verify.py`); a canary round tests the reviewer with planted bugs before a nits-only verdict counts |
| Record | The Stop hook appends one line per stop to `flight.jsonl` (`tools/replay.py` turns it into an offline replay page) and now and then runs `scripts/autopilot-churn.sh` to flag code that keeps flipping; at stop `scripts/autopilot-report.sh` writes the review packet `report.md` |
| Lessons | `scripts/autopilot-lessons.sh` keeps the lessons a run wrote, shows approved ones to later projects on the same stack — only after you approve each one in your own terminal |
| Doctor | `/autopilot:doctor` checks the whole installation read-only and prints a fix per problem |
| Worktree (opt-in) | With `isolation=worktree`, `scripts/autopilot-worktree.sh` gives the run its own git worktree next to the project (`<project>-autopilot-<time>`, branch `autopilot/<time>`); the state stays in the project, and the hook, report and doctor follow the path recorded in `.claude/autopilot/worktree` for the run whose identity file `.claude/autopilot/run` says `mode=worktree` with that record's `base=` tag (switching `isolation` in the global `autopilot.conf` mid-run does not move the run; nothing ever suggests a reset to the run's start tag, which sits on your branch), and you keep coding in your checkout; after you merge and remove it, the next start archives the record as `worktree.done-<time>` and makes a new worktree |

The "bar" is the definition of finished: a written list of checkable criteria for the project.

```mermaid
flowchart TD
    A["enable autopilot"] --> B{"Start checks"}
    B -- "Fable session / 5h limit ≥ 70% / another session owns the flag" --> X["Does not start, explains why"]
    B -- "weekly limit ≥ 70%" --> Q{"reply yes-yes-yes?"}
    Q -- "no" --> N["Normal mode: one task"]
    Q -- "yes" --> C
    B -- "ok" --> C["Status line, rollback tag, flag bound to this session"]
    C --> D["Discover → bar → architecture → pre-mortem → plan"]
    D --> E["Most valuable slice: micro-design → build → gates → real run → commit → log"]
    E --> F{"Claude tries to end the turn"}
    F --> G{"Stop hook"}
    G -- "flag present, limits fine, progress" --> E
    G -- "plan empty" --> R["Strict review → new plan items / raise the bar"] --> E
    G -- "stop, deadline, limit or spinning" --> H["Summary and stop"]
```

More detail: [architecture.md](architecture.md) and the [decision records](adr/).
