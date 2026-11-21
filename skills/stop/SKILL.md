---
name: stop
description: Stop autopilot cleanly - switch off the Stop hook, save the log, make a final commit and give a short summary with readiness, decisions to review and how to roll back.
disable-model-invocation: true
---

# Stop autopilot

Answer in the user's language.

1. Delete `.claude/autopilot/on` in the project root (the directory Claude Code was started in — the
   autopilot hook's messages show its absolute path; use that path, since your shell may have changed
   directory). This switches the Stop hook off; it cleans up its service files and the weekly unlock by
   itself. If there is no flag, say autopilot is not running here and stop. This deliberately works
   whichever session owns the run: the user typed this command, so it also clears a run left behind by
   a crashed or closed session.
2. Bring the current change to a working state or revert it. Update `.claude/autopilot/log.md`
   (Done, Estimate, Decisions to review, Waiting for you). If there is git — a final commit (no push).
3. Give a short summary:
   - what was done (the essentials, not everything);
   - readiness in percent (bar criteria met / total) and roughly how many hours are left to a
     finished product;
   - decisions worth reviewing;
   - what waits for the user;
   - what would come next;
   - how to roll everything back at once if needed: `git reset --hard autopilot-start-…` (show the
     actual tag name from `git tag -l 'autopilot-start-*'`) — only after the user confirms, and with
     the warning that files added to git after the tag (`git diff --name-only --diff-filter=A
     <tag> HEAD`) disappear from disk; name them.
4. Mention that "enable autopilot" continues from the log next time.
