# Stopping (full procedure)

Moved out of SKILL.md section 9. Follow it in order.

When the user asks to stop:

1. First record the user's request: `touch '<project root>/.claude/autopilot/stop'` — the plugin's flag guard (a
   PreToolUse hook; standalone installs have none, write the file all the same) refuses removing the flag without it
   (or a passed deadline); never create it unless the user asked to switch autopilot off (a phrase naming it: "turn off autopilot", «выключи автопилот», /autopilot stop, /autopilot:stop — the prompt hook records it; a bare "stop" is only a pause; for Convergence write `converged` instead and let the Stop hook switch off, SKILL section 6). Then settle the run file while the flag still exists (afterwards an earlier run's leftover could not be
   told from this run's), with the settle script — the same code the Stop hook runs when it switches
   autopilot off itself. Pass the absolute project root (the hook's messages show it), whatever directory
   your shell is in — with isolation it is often inside the run's worktree. Plugin install:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-settle.sh" '<project root>'`; standalone install (that
   line shows the literal placeholder):
   `bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/autopilot-settle.sh" '<project root>'`. It prints
   nothing (never the nonce): when the flag has a nonce and the run file's `flag=` is the last 6 characters
   of it, it appends `stopped=<that stamp>` once (the report and the doctor trust a stamped run file
   without a flag only with that line); when the stamp is missing or different, it moves the file aside to
   `run.stale-<epoch>` (so does a `stopped=` naming another stamp, and a run file of 16 lines or more); no run file, a linked run file or a flag without a nonce: nothing changes (a linked run file is left alone). Then delete the flag:
   `rm -f '<project root>/.claude/autopilot/on'`. This switches the hook off (it cleans up its service
   files and the unlock itself).
2. Update the log. Before the last log write, add one line per strict review: `Review-found: <classes>` (from
   tests security error-handling docs build concurrency portability perf ux data other, or `none`), and a
   `Lesson: [class] <one general sentence>` (or `Урок:`) for each thing learned that would help another
   project — no secrets, paths, names or commands. Then (plugin install)
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-lessons.sh" record "<project root>"`: it reads only the log
   lines after this run's own `Run-start:` line, stores new lessons as **pending** in
   `<config>/autopilot/lessons.jsonl` and updates the weak helped/failed counters of the approved ones. Then
   run `... autopilot-lessons.sh pending` and show the user any pending lessons in the report; **never run
   `approve` or `reject` yourself**, and if the user says "approve" in chat, tell them to run the command
   themselves in their own terminal (`/autopilot:lessons` shows it) — only the user decides which lessons reach
   other projects. Each stored lesson carries its evidence (date, project, run tag, the log line and commit it came
   from, the files it mentions); `select` counts how often a lesson was injected, an `Applied-lesson: <id>` line
   counts "applied", and `list` shows both. An approved lesson not selected or applied for 90 days shows as
   STALE and is no longer selected; one whose files changed since its commit is injected marked RE-CHECK with
   that commit. `select` prints at most 10 lessons and about 2000 characters (most applied first, then newest) and
   says how many it left out. Nothing is deleted automatically: the user decides. If there is git — a final commit (with isolation: in the worktree).
3. Run the bar's checks once more (plugin install: `autopilot-verify-bar.sh`, as in section 6 step 4), then
   write the review packet `.claude/autopilot/report.md` (goal, readiness and bar with verified vs. claimed, what was done, commits
   since the start tag with diff totals, tests and gates, decisions to review, what waits for the user,
   processes still running, limits, wall time, a ready-to-paste PR description). Plugin install:
   `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-report.sh" "<project root>"` — it prints the path and
   changes nothing in git. Standalone install (that line shows the literal placeholder): write the file
   yourself with those sections, from the log, `git log --oneline <tag>..HEAD` and
   `git diff --shortstat <tag> HEAD`.
   Then (plugin install) `bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-deliver.sh" "<project root>"`: with
   `deliver=pr` in autopilot.conf it pushes only the run's branch `autopilot/<ts>` and opens a **draft** pull request
   with the packet's PR description (or updates the open one of that branch); otherwise it prints `deliver: off`.
   Relay every `tell user:` line it prints (up to three: notes on the base branch, then the outcome). Never merge,
   mark ready, request reviewers or close anything yourself. `skipped`: nothing was pushed, the run's commits stay
   local (today's behaviour); `pushed`: the branch is on origin but no PR was opened (say so); `unknown`: the push or
   `gh pr create` was stopped at its time limit and may or may not have happened (a PR may exist: look before opening
   one); `updated`: the open PR got the commits (a line says if its description was not replaced, and why). Never
   push by hand to get around a skip: a tainted session needs the user's next message first.
4. Give a short summary in the user's language, starting with the path of the review packet:
   - what was done (the essentials, not everything);
   - readiness in percent and roughly how much is left to a finished product;
   - decisions worth reviewing;
   - what is still unverified (the log's "Not verified yet" lines);
   - what waits for the user;
   - processes the run left running (the packet's "Processes still running" section, list only): name
     each with its stop-by-PID command; never stop them yourself unless the user asks, never by name;
   - what would come next;
   - how to roll everything back at once if needed: the run's `autopilot-start-…` tag (`tag=` in
     `.claude/autopilot/run`) — a reset only on the run's own `autopilot/…` branch and never to a tag a
     worktree record names as `base=` (else only the safe commands the review packet's Rollback section
     lists, and why);
   - with isolation (`.claude/autopilot/run` says `mode=worktree`): the worktree path and its branch,
     which stay in place — never merge them and never remove them yourself — and how the user reviews and merges: `git diff <their branch>...autopilot/<ts>`,
     then in their checkout `git merge autopilot/<ts>`, and afterwards `git worktree remove <worktree>` and
     `git branch -d autopilot/<ts>` (the review packet lists these with the real names, single-quoted);
     the next start with isolation archives the finished run's record by itself. If at this stop the record
     is already finished (its folder gone, its branch merged or gone), move it to
     `.claude/autopilot/worktree.done-<YYYYMMDD-HHMMSS>` now (never delete it) and give no merge steps.

If autopilot switched itself off (deadline, limits or spinning), give the same summary and say why.

**Phone notifications.** If a push-notification tool is available (`PushNotification`), send one short
line, in the user's language, when autopilot switches itself off ("autopilot stopped: 5-hour limit 70%,
readiness 60%") and when work is blocked on something only the user can do. Nothing for routine
progress. With Remote Control connected it reaches their phone. Skip this if the `/autopilot-panel`
command exists: the autopilot-panel plugin already sends these notifications. If the stop came from the
panel's Stop button, the hook tells you so; no notification then.
The next "enable autopilot" continues from the log.
