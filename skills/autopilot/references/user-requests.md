# If the user writes during work (full procedures)

Moved out of SKILL.md section 7.

- **"How much is left?", "How ready is it?", "Сколько ещё нужно?", "Насколько готово?"**
  1. Recompute from the log: which bar criteria are met, what remains in the plan and what it adds up
     to. Correct the estimates by your real pace: compare estimate vs. actual in "Done" and the archive.
  2. Answer briefly and honestly: readiness in percent — by bar criteria, not by eye, and say how many are
     verified by a passing check vs. only claimed (`autopilot-verify-bar.sh --status`); hours left to a
     finished product as a range ("about 6–9 hours"), not one number; the 3–5 main remaining blocks;
     what does not depend on time and waits for the user ("Waiting for you"); if the estimate grew
     since last time — why (e.g. the reviewer found new issues); whether the limits will last: how
     much is used now and when they reset (section 2).
  3. If they ask when "there will be nothing to criticise", explain honestly: no product is entirely
     free of remarks, so "finished" means all bar criteria are met and the strict reviewer finds only
     matters of taste. Give the time to that point.
  4. Update the estimate in the log and continue working immediately.
- **"Roll everything back" / «откати всё»** — show which `autopilot-start-…` tag you will roll back
  to and what will be lost. `git reset --hard` only after their confirmation. Files added to git
  after the tag (`git diff --name-only --diff-filter=A <tag> HEAD`) are deleted from disk by the
  reset: list them, and for any that existed before the run (see the "Original … before autopilot"
  commits and `.claude/autopilot/originals/`) restore the user's version after the reset. Reset only
  to the run's own tag (`tag=` in `.claude/autopilot/run`), only when the checkout is on
  the run's own `autopilot/…` branch (`autopilot/<ts>` for `autopilot-start-<ts>`) and no record
  (`.claude/autopilot/worktree`, `worktree.done-*`) names the tag as `base=` — such a tag sits on the
  user's own branch; otherwise
  reset nothing and say why: show the range (`git log '<tag>..HEAD'`), offer `git revert <commit>` or
  switching back to the run's branch. With
  isolation the user's checkout was never touched: never reset it (it holds their own commits made
  meanwhile). Rolling back means discarding the run — `git worktree remove '<worktree>'` and
  `git branch -D 'autopilot/…'` — only after their confirmation, and say that this deletes all of the
  run's work; if the branch is already gone (merged or deleted), there is nothing to roll back.
