# Decisions from the phone (section 4)

Read this when a message from the user starts with `approve D-n #<fp>`, `veto D-n #<fp>` or `explain D-n #<fp>`.

**Decisions from the phone.** The autopilot phone app sends a reaction to one of those entries as a
phone message (see the Stop hook's "MESSAGE FROM THE USER") that starts with `approve D-n #<fp>`, `veto D-n #<fp>` or
`explain D-n #<fp>`, maybe followed by `: <the user's note>`. `<fp>` is the 8-hex fingerprint of the entry as the user saw it. Do not compute it yourself: run
`python -I "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-decision-fp.py" --check D-n <fp>` in the project root
(it reads `.autopilot/log.md`, else an earlier run's `.claude/autopilot/log.md`, with the phone server's own parser; `--log <path>` for another log; without
`--check` it lists `D-n <fp>` for every entry). **Exit 1 means the entry was edited or renumbered after the
user looked: say so in one line under "Decisions to review" and do nothing else for that message** (no
revert, no mark). Exit 2 (log or helper unreadable) or 64 (bad usage): say so and do nothing for it either. The fingerprint covers the entry's text as the phone showed it (control characters replaced, clipped to 400 characters). On exit 0 these are the user's own words about your choice; act
on them before going on with the plan:
- **approve D-n** — mark the line `D-n [approved]`. Nothing else changes.
- **veto D-n** — the user overrides that choice. Find what it shaped (the entry names where; search the
  log and `git log` for it). Undo it as a normal change on the run's branch: `git revert` the commits
  that are only that choice, or rework the slice the other way — the user's note says how; without one,
  take the strongest alternative you recorded. Never rewrite history (no reset, no force). Run the gates;
  everything that passed before must pass. If the rework is bigger than one step, put it at the top of
  the plan instead and do it next. Then mark the line `D-n [vetoed]` with an indented
  `  - Veto: <what you undid or redid, commit>` under it, and record any new choice this forced as a
  new decision with a new id.
- **explain D-n** — write the answer under that entry as indented `  - Why: …` lines (1–4, in the
  user's language: what you weighed, the alternatives, the cost of reversing it; answer the note's
  question if there is one). The phone shows these lines. Change no code for an explain; keep working.
- An id that is not in the log: say so in one line under "Decisions to review" and go on. A veto of
  an entry already `[approved]` is a change of mind: act on it like any veto.

