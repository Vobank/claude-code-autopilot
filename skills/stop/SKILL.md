---
name: stop
description: Stop autopilot cleanly - switch off the Stop hook, save the log, make a final commit and give a short summary with readiness, decisions to review and how to roll back.
disable-model-invocation: true
---

# Stop autopilot

Answer in the user's language. The flag is `.claude/autopilot/on` in the project root (the directory
Claude Code was started in — the autopilot hook's messages show its absolute path; use that path, since
your shell may have changed directory — with isolation it is often inside the run's worktree, where
`.claude/autopilot` does not exist). So begin every command below that names `.claude/autopilot/…` with
`cd '<project root>' && …`. `<config>` is `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`.

0. **A task?** First look at the flag with the **Grep tool** (not the shell: during a task the task gate
   turns the shell off): pattern `^(session|mode)=`, path `<project root>/.claude/autopilot/on`, output
   mode content. No flag: go on with step 1. If it shows `mode=task`, this is a task (`/autopilot:task`),
   not a project run — skip steps 1–4 and:
   - **This session's task** (its `session=` is this session's id, or there is no `session=` line): edit
     the header of `<project root>/.claude/autopilot/task.md` with the Edit tool — its `status=` line
     (above the first `#` heading) becomes `status=stopped` — do nothing else, and end your turn. The
     Stop hook then ends the task: it writes the report skeleton `.claude/autopilot/task-report.md` and
     asks you to fill it in, call `world_stop` and present the result; follow it. Run no shell command
     (no settle, no `rm`, no review packet): the gate denies them in a task and the hook switches the
     flag off itself once the report is done.
   - **Another session's task, still alive** (its transcript modified within `stale_minutes`, as in step
     1; or its `task.md` says `status=waiting`/`blocked` — it waits for its user): write the stop request
     `printf 'stop=1\n' > '<project root>/.claude/autopilot/stop'`; that session's next stop ends the task
     with its report. Tell the user so and end your turn.
   - **Another session's task, gone**: record the stop and delete the flag
     (`touch '<project root>/.claude/autopilot/stop' && rm -f '<project root>/.claude/autopilot/on'`);
     the task's files stay as they are (`task.md`, `task-report.md` if one was written). Tell the user and
     end your turn.

1. **Whose run is it?** If there is no flag, say autopilot is not running here and stop. Otherwise read
   only its `session=` line (`cd '<project root>' && grep '^session=' .claude/autopilot/on` — never print the whole flag) and
   compare it with this session's id (`$CLAUDE_CODE_SESSION_ID` in the Bash tool, `${CLAUDE_SESSION_ID}`
   where substituted). If `.claude`, `.claude/autopilot` or the flag is a symbolic link (`test -L` on
   each), tell the user and touch nothing.
   - **This session's run** (or the flag has no `session=` owner): first settle the run file while the
     flag still exists — once the flag is gone, a leftover run file of an earlier run could no longer be
     told from this run's. Run (the absolute project root, whatever directory your shell is in; it
     prints nothing, never the nonce):
     `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-settle.sh" '<project root>'`
     (the same code the Stop hook runs when it switches autopilot off itself — stamp matches: the run
     file gets `stopped=<its stamp>`, once, which is what the report and the doctor require once the
     flag is gone; stamp missing or different: it is an earlier run's leftover and is moved aside to
     `run.stale-<epoch>`, so nothing after this trusts it — likewise a `stopped=` naming another stamp
     and a run file of 16 lines or more; no run file or a flag without a nonce: nothing changes, and
     a linked run file is left alone). Then record the user's request and delete the flag
     (`touch '<project root>/.claude/autopilot/stop' && rm -f '<project root>/.claude/autopilot/on'`; the guard refuses the
     removal without the stop file). This switches the
     Stop hook off; it cleans up its service files and the weekly unlock by itself. Go on with step 2.
   - **Another session's run, still alive** — its transcript was modified recently
     (`find "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" -name '<that id>.jsonl' -mmin -30`, using
     `stale_minutes` from `<config>/autopilot.conf` instead of 30 if set; `stale_minutes=0` means a run
     never goes stale: count that session as alive without running `find`, since `-mmin -0` matches
     nothing): do **not** delete the flag —
     that would end it mid-edit with no summary. Write the stop request the autopilot panel writes:
     `rm -f .claude/autopilot/stop && printf 'stop=1\n' > .claude/autopilot/stop` (absolute path). At
     that session's next stop the hook switches the run off and has it finish the current step, commit
     and summarise. Tell the user so, that the summary will appear in that session, and end your turn:
     skip steps 2–4 (the other session owns the log and the work tree).
   - **Another session's run, gone** (no recent transcript: crashed or closed): the user typed this
     command, so clear the run left behind — settle the run file with the same settle command as above, then record
     the stop and delete the flag in one command, as above
     (`touch '<project root>/.claude/autopilot/stop' && rm -f '<project root>/.claude/autopilot/on'`), and go on with step 2.
2. Bring the current change to a working state or revert it. Update `.autopilot/log.md` (an earlier run's: `.claude/autopilot/log.md`)
   (Done, Estimate, Decisions to review, Waiting for you). If there is git — a final commit (no push).
   **Isolation — which run is this?** The run's identity is `.claude/autopilot/run` (a regular file;
   `grep -E '^(tag|mode)=' .claude/autopilot/run`): its `tag=` start tag and its `mode=`, fixed when the
   run started — `autopilot.conf` is global and may have changed since, so it does not decide this.
   - `mode=worktree`: the isolation case. Its worktree is the one in `.claude/autopilot/worktree` whose
     `base=` equals that tag (a record without a `base=` line counts through its `branch=autopilot/<ts>`:
     its base is `autopilot-start-<ts>`): the run's work is in the git worktree its `worktree=` line names — commit
     there (`cd '<worktree>' && …` or absolute paths), never in the user's own checkout, and leave the
     worktree and its branch in place: never merge or remove them yourself. If the record is missing or
     names another `base=`, the run's branch is still `autopilot/<ts>` for `autopilot-start-<ts>`
     (`git worktree list` shows where it is checked out); tell the user, and never fall back to their
     checkout. If the run's record is already finished — its worktree folder is gone and its branch is
     merged into the user's branch or gone — move it to `.claude/autopilot/worktree.done-<YYYYMMDD-HHMMSS>`
     (archived, never deleted) after writing the review packet; the next start with isolation does the
     same by itself. Never move or archive a record whose run is not finished.
   - `mode=branch`: the run is in the user's checkout, on its own `autopilot/…` branch; a worktree record
     is a leftover of an earlier run: ignore it and do not archive, merge or remove anything for it.
   - No run file (a run started before it existed): the isolation case only when `autopilot.conf` says
     `isolation=worktree` (`grep -i '^[[:space:]]*isolation' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/autopilot.conf"`;
     the first `isolation=` line counts) and `.claude/autopilot/worktree` exists; otherwise ignore the record.
   Then run the bar's checks once more:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-verify-bar.sh" "<project root>"` (with isolation add
   `--in '<worktree>'`): it runs each `check:` line of the bar (timeout, destructive commands refused) and
   records pass/fail in `.claude/autopilot/bar-status`; a failing check is a result, not an error.
   Then write the review packet:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-report.sh" "<project root>"` (absolute path). It writes
   `.claude/autopilot/report.md` from the log and git — goal, readiness and bar, what was done, the commits
   since the `autopilot-start-…` tag with diff totals, tests and gates, decisions to review, what waits for
   the user, processes the run left running, limits, wall time and a ready-to-paste PR description — prints
   its path, and changes nothing in git. If it fails, say why in one line and go on.
   Then: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-deliver.sh" "<project root>"`. With `deliver=pr` in
   autopilot.conf it pushes only the run's branch and opens (or updates) a **draft** pull request with the packet's
   PR description; otherwise it prints `deliver: off`. Relay every `tell user:` line it prints (up to three) and put
   the PR link into the summary; `unknown` means the push or `gh pr create` hit its time limit and may or may not have
   happened. Never merge, mark ready, request reviewers or close anything; never push by hand after a `skipped`.
3. Give a short summary, with the path of the review packet first:
   - what was done (the essentials, not everything);
   - readiness in percent (bar criteria met / total), how many are verified by a passing check vs. only
     claimed, with the gap if any, and roughly how many hours are left to a
     finished product;
   - decisions worth reviewing;
   - what waits for the user;
   - processes still running: the packet's "Processes still running" section lists what the run started
     and left alive (dev servers, watchers), each with a command that stops only that PID while its start
     time matches. Name them with those commands; never stop them yourself unless the user asks, and
     never by name. "Not checked" is said as such, never guessed;
   - what would come next;
   - how to roll everything back at once if needed: `git reset --hard autopilot-start-…` (the actual
     tag: `tag=` in `.claude/autopilot/run`; without that file, the newest of
     `git tag -l 'autopilot-start-*' --merged HEAD`) — only when the checkout is on
     the run's own `autopilot/…` branch (`git symbolic-ref --short HEAD` is `autopilot/<ts>` for that
     tag `autopilot-start-<ts>`; without a run file, any `autopilot/…` branch) and no record
     (`.claude/autopilot/worktree` or a `worktree.done-*`) names that tag as `base=`; only after the user
     confirms, and with the warning that files added to git after the tag (`git diff --name-only
     --diff-filter=A <tag> HEAD`) disappear from disk; name them. Otherwise suggest no reset and say
     why: the tag sits on the user's own branch, where a reset would wipe their commits and uncommitted
     files. Offer only safe commands: `git log '<tag>..HEAD'` to see the range, `git revert <commit>` for
     single commits, or switching back to the run's branch (`git switch autopilot/…`). The review
     packet's Rollback section already applies these rules;
   - with isolation instead (the isolation case of step 2, even with a finished or missing record;
     otherwise the record is ignored and this is the normal case above): never suggest a reset — the user's
     checkout was never touched and holds their own commits. Give the worktree path and its
     branch and how to review and merge: `git diff <their branch>...autopilot/<ts>` (the `from=` line of
     the record names their branch), then in their checkout `git merge autopilot/<ts>` (their own
     uncommitted changes committed or stashed first), and after merging `git worktree remove <worktree>`
     and `git branch -d autopilot/<ts>`. To discard the run instead: `git worktree remove <worktree>` and
     `git branch -D autopilot/<ts>` — only if the user asks, since it deletes the run's work.
4. Mention that "enable autopilot" continues from the log next time.
