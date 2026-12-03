# Worktree mode (section 1)

Read this when the start script prints `mode: worktree` (`isolation=worktree` in `autopilot.conf`; the run was started by
`autopilot-worktree.sh`). The rules hold for the whole run.

**Worktree mode** (`mode: worktree`, `isolation=worktree` in `autopilot.conf`; started by `autopilot-worktree.sh`): **all
work happens in the worktree** for the whole run; the state folder `.claude/autopilot/` stays in the original project
(the Stop hook looks there). Your shell starts in the original project on every call: `cd '<worktree>' && …` in each
command, or **absolute paths** under the worktree for every read, edit, test, run and commit; never edit, commit, check
out, stash or reset anything in the user's checkout. The worktree is a fresh checkout of the last commit, without the
user's uncommitted and untracked files (dependencies, build output, `.env`): install dependencies there, never copy
secrets (use fakes). If Claude Code asks permission for files outside the project, add the worktree to
`permissions.additionalDirectories` in the project's `.claude/settings.local.json` (or the user runs `/add-dir
<worktree>`). A run's mode never changes with `autopilot.conf` mid-run. Never merge the branch into theirs and never
remove the worktree: both are the user's decision after review (section 9).


With isolation, add `--in '<worktree>'` to every `autopilot-verify-bar.sh`, `autopilot-receipt.py gate` and
`autopilot-receipt.py review` command: the work is checked in the worktree, the log stays in the project.
