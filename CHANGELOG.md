# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [SemVer](https://semver.org/).

## [Unreleased]

Next release: autopilot 2.1.0 (the Stop hook's behaviour changed), autopilot-panel 0.2.0.

### Added
- Flight recorder and replay. At every stop of a held run the Stop hook appends one JSON line to `.claude/autopilot/flight.jsonl`: time, the stop's number in this run (a new flag nonce starts again at 1), round or switch-off and why (`stop`, `deadline`, `limit5`, `limitw`, `idle`), progress and the idle count, the HEAD of the checkout whose progress it measured (read from the status snapshot it already takes: no extra git call), readiness and the first open plan item from the log, the 5-hour and weekly limit figures with their age, the seconds since the previous line, the run's start tag. Builtins only (the one fork is a `mv` every 4000 lines, when the file rotates to `flight.1.jsonl`); a failed write is skipped silently and never changes the decision; a linked or folder flight file is never written; no path, session id or nonce is recorded; `flight_recorder=0` in `autopilot.conf` switches it off (the doctor knows the key). `tools/replay.py` (standard library) reads the flight files and git history and writes one self-contained, offline `replay.html` (no external assets, a CSP without network access): the run played back in 90 seconds (`--seconds`) on a scrubbable timeline, the readiness curve, commits over time, the limit burn, every slice of work with its commits and `--numstat` diff stats, a table view, light and dark. By default the page has no absolute paths, user name, e-mail addresses or commit authors (`--include-paths` keeps them); the latest run by default, `--all` for every run. Fixture tests: `tests/test_replay.py` (synthetic flight file and throwaway repository) and hook tests in `tests/run.sh`.
- Opt-in worktree isolation: `isolation=worktree` in `autopilot.conf` (default `branch`) keeps the user's checkout untouched — no branch switch, no commit of their changes — while autopilot works in a git worktree of its own. The new `scripts/autopilot-worktree.sh` (start step 4) tags HEAD `autopilot-start-<ts>`, runs `git worktree add <parent>/<project>-autopilot-<ts> -b autopilot/<ts>`, records `worktree=`, `branch=`, `base=`, `from=` in `.claude/autopilot/worktree` and prints the path; a continuing run reuses it, or re-attaches it to its branch when the folder is gone. The state folder stays in the original project (the Stop hook is keyed by `CLAUDE_PROJECT_DIR`): the hook names the worktree in every reason (the session's shell starts in the user's checkout, so the model works by absolute path) and measures progress there, so the user's own edits never count; the review packet reads the run's branch and lists how to review, merge and remove the worktree (`git diff <branch>...autopilot/<ts>`, `git merge`, `git worktree remove`) instead of a reset; the doctor warns when the recorded worktree is missing and knows the `isolation` key. Nothing is ever merged or removed for the user; a project in a repository subfolder is refused rather than worked on in place. Isolation is a property of the run, not of the global config: every run records its identity in `.claude/autopilot/run` (`tag=` its start tag, `mode=branch|worktree`) at start step 4, before the flag — the skill in branch mode, the helper in worktree mode — and keeps it to the end. The record is followed only when that file says `mode=worktree` and the record's `base=` is the run's tag — by the hook, the review packet, the doctor and the stop/status skills alike (one shared `runid` function, compared by a test); switching `isolation` in `autopilot.conf` mid-run changes nothing for the live run (the hook adds a note, the doctor a warning), any other record is a leftover of an earlier run and is ignored, and without a run file (a run started before it existed) a record counts under `isolation=worktree` only, as before. A record is trusted only if it names a real linked worktree of this repository, not the user's own checkout or another of their worktrees, with the recorded `autopilot/…` branch checked out (one validation, identical in the helper, hook, report and doctor). The doctor uses the helper's own finished/restore decision (one shared `wtrestore` code, compared by a test): a run whose worktree folder was deleted before its first commit is "missing", not "finished", and archiving is advised only for a finished run and never while the flag is on. A worktree folder deleted before the run's first commit is re-attached rather than archived as merged; a finished run's record is archived only after the new worktree exists, and a name taken in the same minute gets a numeric suffix.
- `/autopilot:doctor` (`scripts/autopilot-doctor.sh`): a read-only installation check that prints one line per check and a fix for each problem — bash on PATH; the Stop hook registered exactly once (the plugin vs. `hooks.Stop` entries in the user, project and project-local settings, so a leftover standalone entry next to the plugin is reported); the status line wired and its script present; the usage file present and under 15 minutes old (or why it is missing); `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` for the project; git, the branch and the run's `autopilot-start-*` tag; linked or git-tracked `.claude/autopilot/` state (which the skill refuses); `autopilot.conf` errors by line (non-numbers, junk lines, bad weekdays, unknown keys and languages, duplicates); a flag left by a dead session. Exit 0 with no problems, 1 otherwise; it never writes anything or prints the flag's nonce.
- Review packet at the end of a run (`scripts/autopilot-report.sh`, run by `/autopilot:stop` and the skill's Stopping section): writes `.claude/autopilot/report.md` and prints its path — goal, readiness and bar status (met / total, open criteria), what was done (newest first, plus the archive count), the commits since the `autopilot-start-*` tag (`git log --oneline` and `git diff --shortstat` totals), uncommitted tracked changes, tests and quality gates from the log, decisions to review, what waits for you, limits at report time, wall time from the tag to now, the rollback command with the files a reset would delete, and a ready-to-paste PR description. English or Russian labels. It never pushes or changes git state, refuses linked or git-tracked state, and replaces a linked `report.md` instead of writing through it.
- `autopilot-panel`: labels in 12 languages (`lang=` in `autopilot.conf`: en, ru, zh-CN, es, pt-BR, de, fr, ja, ko, tr, pl, uk; aliases `zh`, `pt`; case-insensitive, unknown falls back to en).
- `autopilot-remote`, a third plugin in the marketplace (`remote/`): the autopilot phone app. A local Python server (standard library only) with token pairing, an installable PWA and an Android app built by CI and attached to releases. It shows the step, readiness, deadline, limits and log; phone instructions are written to the config folder's inbox and delivered to the owner session by the Stop hook; Stop writes the `stop` file.

### Changed
- `autopilot-remote` 0.2.0: phone instructions are stored outside the project, in `<config>/autopilot-remote/inbox/<session id>/<time>-<rand>.msg` (one atomic file per message, at most 20 undelivered, 2000 characters each, accepted only once the run has a session owner) instead of `<project>/.claude/autopilot/inbox.md`; the Stop hook delivers all of them in order and whole and renames them to `.sent`; it deletes them once that stop's reason is known to have arrived and sends them again, on each fresh turn within a day of delivery, if Claude Code may have dropped it (see Fixed). The Stop reason now says "pressed Stop (autopilot panel or phone app)". Limit bars use `five_hour_limit` / `weekly_limit` from `autopilot.conf`.
- The pairing page is a private local file (`<config>/autopilot-remote/pair.html`) opened in the browser; the `/pair` and `/pair/info` endpoints and `--print-pairing` are gone, `--no-browser` is new. With `--local` and no `--host` the QR codes point to 127.0.0.1.
- The Android app asks for confirmation before switching to a different computer when a pairing link arrives; Russian strings added.
- The phone app and the pairing page speak 12 languages (English, Russian, Chinese, Spanish, Portuguese, German,
  French, Japanese, Korean, Turkish, Polish, Ukrainian), picked from the phone's language; server errors carry a
  code the app translates.
- `autopilot-remote`: new `--add-project DIR` adds to the remembered project list (`--project` replaces it); the start skill uses it. A 401 no longer unpairs the app ("pairing expired", it keeps trying; a new code replaces the token). Android app: one token per computer, Back on the app page closes the app, a pairing link reopened from Recents is ignored, a "Pair with another computer" link. The Stop hook delivers phone messages strictly in order (from the first that does not fit the ~12000-character budget, later ones wait).

### Security
- `autopilot-remote`: one server per port, also on Windows (exclusive bind; a second start fails with "cannot listen on port"), so `--new-token` really revokes. Requests may be dated at most 10 s ahead of the computer; for ~10 s after every (re)start all requests are refused, so nothing signed before the start can be replayed. The pairing page is also deleted on SIGTERM and console close (a hard kill cannot be caught).
- `autopilot-remote`: the token never travels over the network. Every API call is signed (`X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig` = HMAC-SHA256 over method, path, time, nonce and body hash; ±120 s window; each nonce accepted once), computed in plain JavaScript because WebCrypto is unavailable on http LAN pages. A listener on the Wi-Fi sees signatures, not the token, and cannot replay or alter requests; status, log and instructions are still unencrypted on the LAN (use Tailscale on untrusted networks).
- Nothing inside the project is treated as a phone message (a cloned repository cannot plant one); a linked `.claude` folder is ignored by server and hook.
- Only failing signatures are throttled (20 per address per 10 minutes; a valid signature is never locked out); connection cap 32, idle timeout 15 s, body up to 16 KB, negative Content-Length refused. The Content-Security-Policy is `'self'` only (no CDN).

### Fixed
- Settle is idempotent at the 15/16-line boundary: a run file already carrying its stamp's `stopped=` line is left alone whatever its size (a 15-line file stamped to 16 lines was moved aside by a second settle), and settle counts lines exactly like `runid` (reads of up to 1024 characters; a 1024-character line counts twice) instead of peeking past a full buffer. Same code in the hook, the script and the standalone copy.
- Settle, review round 19: a run file of exactly 16 lines (with or without a final newline) no longer gets `stopped=` as line 17, which runid, the report and the doctor never read: 16 lines or more is malformed and moved aside (15 lines still get `stopped=` as line 16; same code in the hook, the settle script and the standalone setup). A last line of exactly 1024 bytes without a newline is now detected (a one-character peek after a full read buffer, builtins only) and gets its newline before `stopped=`. The status skill's stamp command answers `no-stamp` for a flag without a usable nonce (legacy, short, or the example value) instead of `stamp-differs`, with prose for each answer, and strips a byte order mark only at the start of the first line.
- Settle, review round 18: a run file whose last line has no newline (`flag=ABCDEF` written without one) gets a newline before `stopped=`, instead of becoming `flag=ABCDEFstopped=ABCDEF` and losing trust after stop; a run file of more than 16 lines (longer than runid reads, so `stopped=` could land out of sight and be appended again) is malformed and moved aside; a read-only run file no longer prints an error (exit 0 as before). The status skill's stamp check validates the nonce like runid (BOM stripped, 8+ characters, letters/digits/`_`/`-`, not the example value); the autopilot and stop skills say that a linked run file is left alone and a `stopped=` naming another stamp is moved aside.
- Run-file settling, review round 7: the Stop hook's own switch-offs (panel or phone Stop, deadline, 5-hour and weekly limits, spinning) now settle the run file before deleting the flag, exactly as the stop flow does — before, they deleted it unsettled, so a correctly stamped run file lost its trust: a worktree run's review packet dropped its "Review and merge" section, and a branch run's packet could offer `git worktree remove` / `git branch -D` for an earlier run's worktree. Settling is one shared `settle` function, in the hook and in the new `scripts/autopilot-settle.sh <project root>` (identical code, compared by a test; embedded in the standalone setup as `~/.claude/hooks/autopilot-settle.sh`), which `/autopilot:stop` and the skill's section 9 now run instead of inline one-liners — with the absolute project root, so it works from inside the run's worktree. It reads the flag and run file like `runid` (CR and BOM stripped, the last `nonce=` line, the nonce's character set checked), appends `stopped=` only once, and moves a leftover aside without overwriting an existing `run.stale-*`. Without a run file or with a nonce-less flag nothing changes. The status skill's stamp check also uses the last `nonce=` line. Tests: every hook switch-off path, the r16/r17 regressions, settling from another directory, the settle edge cases.
- Run-file trust after the flag is gone (review round 6): a stamped run file (`flag=`) is trusted without a flag only if it carries `stopped=<its stamp>`, which the stop flow (`/autopilot:stop` step 1, the skill's Stopping step 1) appends while the flag still exists; a stale run file (stamp missing or different while the flag has a nonce) is moved aside to `run.stale-<ts>` before the flag is deleted. So the review packet and the doctor no longer offer `git worktree remove` / `git branch -D` for another run's worktree after the stop flow deletes the flag. The doctor says so as a warning (never a FAIL). Run files without `flag=` and flags without a nonce behave as before. The status skill gets a command that compares the stamp without printing the nonce; the standalone run-file step prints a message when it refuses. Tests: the stop order, a claim keeping the nonce, pid-less helper locks.
- Run identity, round 5: a stopped worktree run followed by an `isolation=branch` run no longer counts as "continuing" — the skill treats a run as continuing only when `.claude/autopilot/run` says `mode=branch` and the checkout is on `autopilot/<ts>` for its tag, otherwise it does the full start order (1)–(4) and never writes a run file for a tag whose branch is not the current one, so the run cannot end up committing on the user's own branch. A run file is now stamped with `flag=<last 6 characters of the flag's nonce>` (start step 6; the worktree helper keeps the stamp); while the flag has a nonce, the hook, report and doctor ignore a run file with another or no stamp (an earlier run's leftover when step 4 was skipped) — builtins only, no git in the hook — and the unowned-flag claim keeps the nonce. The doctor warns about such a run file and about HEAD on an `autopilot/<ts>` whose start tag is newer than the run file's, and no longer presents the run file's tag as this checkout's rollback tag when the checkout is on another branch. The worktree step says "replace steps (1)–(4); the helper writes `mode=worktree`"; the status/stop skills match a record without `base=` through its `branch=autopilot/<ts>` like `runid`; the standalone setup does not write the run file through a symlink; the worktree helper gives back a just-created, pid-less lock it moved aside instead of deleting it.
- Stop hook: a delivered phone message whose `.sent` name carries its delivery time no longer overwrites the state-folder variable while it is checked, which could make that stop's status snapshot and kept switch-off reason land in the wrong place (now covered by a regression test).
- Worktree isolation, after review: the Stop hook follows `.claude/autopilot/worktree` only while `autopilot.conf` says `isolation=worktree`, so a finished worktree run no longer makes every stop of a later `isolation=branch` run say "nowhere to work… switch off". A finished run's record (its worktree folder gone, its branch merged into the user's branch or HEAD, or gone) is archived as `worktree.done-<YYYYMMDD-HHMMSS>` — never deleted — by `autopilot-worktree.sh` at the next start (which then makes a new worktree instead of refusing) or by the stop skill; the doctor reports such a run as finished instead of asking you to delete the record.
- Review packet: with any worktree record it never advises `git reset --hard` (which would have reset the user's checkout and their parallel commits); a gone branch is reported as "branch gone (merged or deleted?)" and no commits are read from HEAD. Wall time counts from the latest run's start (the record's `base=`, else the newest `autopilot-start-*` tag).
- Printed commands single-quote every path and branch (`'\''` for a quote) in the review packet, the hook's isolation reasons and the worktree helper's messages, so a space or `$(…)` in a path is inert when pasted.
- A worktree is trusted only when it is a real linked worktree of the project (git's `gitdir` file in `<git dir>/worktrees/<name>` points back to its `.git`: a copied folder is not), and a missing one is restored only at `<parent>/<project>-autopilot-*`. Backslashes in a hand-written record path are read as `/`.
- A switch-off reason with a missing worktree no longer adds "restore it… else switch autopilot off".
- Worktree isolation, after a second review: `autopilot.conf` is global, so isolation can be switched off while a worktree run is on. The review packet no longer takes such a run for a branch run: it is reported as the worktree run it is (its commits, not the user's). `git reset --hard <tag>` is suggested only when HEAD is on an `autopilot/*` branch and no record (current, ignored or `worktree.done-*`) names the tag as `base=` — a worktree run's start tag sits on the user's own branch, where the reset would have wiped their commits and uncommitted files; otherwise the packet shows the range, `git revert` and switching back, and says why. Neither the doctor nor the helper advises archiving (moving) a record unless that run is finished, and then as `worktree.done-*`, so its tag stays protected. The stop skill and section 9 follow the same rules.
- Worktree helper: the finished run's stale registration is removed with `git worktree remove <its path>` (that entry only) instead of a global `git worktree prune`, which also dropped the user's other worktrees whose folders were briefly away (an unplugged drive), with their index and detached commits; the review packet's clean-up step is scoped the same way.
- A rebase or bisect in progress in the run's worktree (detached HEAD; `rebase-merge/head-name`, `rebase-apply/head-name` or `BISECT_START` names the run's branch) no longer makes the helper, the hook, the report and the doctor call it missing; a run's worktree with another branch checked out is reported as "HEAD is not on the run's branch", with how to switch back, never as missing and never with advice to move it.
- Worktree helper: one at a time per project (lock folder `.claude/autopilot/.wtlock`; a dead helper's lock is taken over), so two sessions starting together never overwrite each other's record, and a tag that a record names is never deleted. The report labels an existing but foreign worktree accurately (not "missing") and picks the newest start tag numerically (`-10` after `-2`); the doctor too. A garbled helper message (`checked outautopilot/…`) is fixed.
- Worktree isolation, after a fourth review: which record belongs to the live run is no longer guessed from "the record's `base=` is the newest `autopilot-start-*` tag on HEAD", which failed when the checkout was switched to another branch mid-run (a later branch-mode run was then told to commit in an earlier run's kept worktree, and the doctor FAILed) or when a re-enabled branch run made no new tag, and cost a `git tag --merged HEAD` on every stop (~0.6 s on a 200k-commit repository without a commit-graph) once a worktree had been tried. The run's identity file `.claude/autopilot/run` decides instead, with no git call in the hook for it. A run's worktree folder lost mid-run is reported the same way by the hook and the doctor, whatever `autopilot.conf` says: missing, restore it with the helper, never fall back to the user's checkout. A reset is suggested only to the run's own tag on its own `autopilot/<ts>` branch. The helper's stale-lock takeover never moves a folder back onto the lock's name (with three or more helpers that could nest it inside a new lock): the stale lock goes to a name of its own and is deleted, a live lock caught by mistake is given back with `mkdir`, a helper checks before its first change that the lock is still its own, and it releases only its own lock.
- Doctor: a hook or status-line path quoted in settings is read whole, so `"C:/Users/John Doe/.claude/hooks/autopilot-stop.sh"` no longer gives a false "does not exist".
- Stop hook: phone instructions are no longer lost when Claude Code drops a block's reason (block cap,
  `--max-turns`). A delivered message is renamed to `.sent` and deleted only at the next stop of the turn it
  started (`stop_hook_active: true`); at the next stop of a fresh turn it is delivered again, marked "sent again".
  The same for the one-shot reasons that switch autopilot off (Stop pressed, deadline, limits, spinning): the
  reason is kept in `.claude/autopilot/.offnote` and repeated once, only to that session, within a day.
- Stop hook: a `.offnote` planted by a repository can no longer slow every stop or live forever: its header is
  read 256 characters at most, the reason only by its own session and capped at 128K characters, and a note dated in
  the future is dropped. A `.sent` message is sent again only within a day of its delivery (the time is in the file name).
- Stop hook: at a switch-off, phone messages still waiting are handed over in the off reason instead of being
  promised for a next stop that deletes them; any beyond a 48000-character budget are reported as not
  delivered. Only redelivered messages carry the "sent again" label.
- Stop skill: `stale_minutes=0` (never stale) no longer reads as "session gone" (`find -mmin -0` matches
  nothing); a linked `.claude` is refused. Status line: no autopilot marker through a linked `.claude` or
  state directory.
- Panel: `updated=` in the usage file never vouches for a window the panel did not see; file-only figures
  older than 15 minutes carry a staleness note.
- `autopilot-remote`: inboxes of sessions gone for a week are removed (bounded, at start and hourly); a bare
  IPv6 `--host` is refused (the server listens on IPv4 only); the service worker caches only good answers; a
  Stop waiting for an idle owner session says it applies at that session's next stop; the pairing page's
  error is translated.
- Stop hook: a `phone` variable in the environment no longer leaks into the reason.
- Stop hook speed on Windows: no external command at all on a stop without a flag (builtin stdin read, `rm`
  only when there is something to remove; 113 → 56 ms), and the per-file modification-time scan runs only
  when it can decide anything (log moved, status unchanged): with 1000+ untracked files a typical stop
  went from ~650 to ~290 ms.
- Stop hook: git runs with `core.fsmonitor=false` (a downloaded repository's config could otherwise run a
  command on every stop), never over a repository at the home directory or a filesystem root, and the
  plugin's hook has a 30 s timeout in `hooks.json` (also in the standalone setup).
- A cloned repository can no longer plant the run's memory: the skill treats a linked `.claude`,
  `.claude/autopilot` or file in it (`log.md`, `archive.md`, `originals/`, `block-cap-set`, …) and any file
  git tracks there as foreign — it tells the user and does not read, continue from it or start. The hook
  ignores a linked `log.md` (no progress from it) and a linked `unlocked`, and replaces a linked `.stamp`,
  `.idle` or `.progress` instead of writing through it.
- `/autopilot:status` no longer contradicts itself: it updates the log's estimate (and keeps working) only
  for this session's own run, otherwise it only answers; its commands honour `CLAUDE_CONFIG_DIR` instead of
  a literal `~/.claude`, it flags limit data older than 15 minutes and refuses to report foreign state.
- `/autopilot:stop` no longer silently ends another live session's run by deleting its flag: it writes the
  `stop` file (as the panel does), so that session finishes its step, commits and summarises; it still clears
  the flag of a session that is gone (no transcript activity within `stale_minutes`).
- The log template, the skill and the example now say "Done" lists the newest item first, which is how the
  panel picks "Last done" (the first ticked item).
- The every-stop reason and the skill's "never say done" rule now name the one exit, the Convergence rule
  (two strict reviews with only nits and no new user-visible criterion: switch off, then say so). The
  skill's example nonce `k3v9q2xw7m4p` is no longer accepted as proof of authorship (anyone may have
  copied it); a test runs the skill's example command, JSON-encoded as in a transcript, through the claim.
- Docs: SECURITY.md and docs/architecture.md now list exactly what the hook writes and deletes (including
  `.offnote` and the phone inbox outside the project) and how the usage file is written; uninstall also
  removes `<config>/autopilot-remote/`; CI validates the panel with `--strict`.
- Panel: Stop never writes through a linked `stop` file, and a linked `.claude` folder above the state
  directory is ignored like a linked state directory (as the hook does).
- Stale or missing limit data is no longer silent. The status line refreshes `updated=` in
  `autopilot-usage` at least once a minute even when the numbers are unchanged; the panel writes the same
  file (same format, only the windows it saw) after each turn from the session's live figures, so the hook
  has data on every surface; when the data is missing or older than 15 minutes, the hook says so in its
  reason. The panel's parser no longer claims to show "exactly what the hook will enforce".
- `autopilot-remote`: closing the Stop confirmation with Android Back (or Esc) after an earlier confirmed Stop no
  longer sends a second Stop; the message limit counts what was typed (a line break is one character, as in the app);
  a malformed request line no longer prints a traceback, and logged request lines are escaped (no raw terminal
  escapes); the app shows server errors and "cannot reach the computer" in its own language (errors carry a `code`);
  a first visit says "not connected" instead of "pairing expired"; "Forget" in the Android app also deletes the
  forgotten computer's token; two messages sent within one clock tick keep their order.
- `autopilot-remote`: `--local` is remembered (`--lan` undoes it), so a later `--add-project` start cannot silently
  reopen the server to the LAN; new `--stop` stops the server on this computer (a signed request to 127.0.0.1) — the
  start skill uses it to add a project to a running server; bad `--port`/`--host` values (and a bad saved port) get a
  clear error instead of a traceback; a bare IPv6 `--host` is bracketed.
- Panel: Stop pressed before the panel's first poll (right after a load or reload) no longer answers "could not stop".
- The log parser in the panel no longer treats the Russian "Планка" (Bar) heading as "План" (Plan).

### Changed
- Stop hook spin check is bounded: `.progress` holds a fingerprint (`git <cksum>` of the porcelain v2 status) and only the first 1000 records are checked for fresh modification times; the snapshot is a `mktemp` file `.status.XXXXXX`, removed after use (20k untracked files: 105 s to 0.8 s).
- Unowned-flag claim: transcript lines are cut at every `"type":"` marker, so the nonce must appear inside the same Bash, PowerShell or Write tool call; the new flag is written through `mktemp .on.XXXXXX` then `mv`.
- Panel Stop button writes a separate file `.claude/autopilot/stop` (`stop=1`) instead of appending to the flag; the hook honours both and removes `stop` when the flag is gone or the run is switched off. The panel never rewrites the flag.
- Panel ignores a limit window whose reset time is unknown, like the hook.
- Skill: rollback point in a fresh repository (commit after `.gitignore` and a secrets check, `--allow-empty` if nothing), originals of untracked user files committed before editing, no git use in an enclosing repository rooted at `~` or `/`; rollback warns that files added after the tag are deleted by the reset. `/autopilot:status` continues only if the run's `session=` is this session.

### Documentation
- SECURITY.md and `docs/architecture.md` describe the panel plugin, the project settings files the hook reads, the `stop` file and the `.progress` format; uninstall steps now include `autopilot-panel`.

## [2.0.0] — 2026-11-21

Autopilot now works like a senior engineering team, not just a tireless one.

### Added
- `autopilot-panel`, a second plugin in the same marketplace (`panel/`): a live pane with the current step, readiness, limit bars, deadline, threshold buttons and a stop button, on every Claude Code surface including mobile.
- Engineering playbook (`references/engineering.md`): discover → architecture → walking skeleton → vertical slices → hardening → polish, scaled to project size; pre-mortem, two-options rule, reversibility test, anti-pattern list, safe changes to existing codebases.
- Architecture artefacts: `docs/architecture.md` with ranked, measurable quality attributes and ADRs with real alternatives (`references/templates.md`).
- Micro-design and Definition of Done for every plan item.
- Quality gates per ecosystem (`references/quality-gates.md`): detection table, no-new-warnings policy, never weakening gates.
- Strict-review protocol with a rubric and a ready reviewer brief (`references/review.md`).
- Claude Code plugin: `.claude-plugin/plugin.json`, own marketplace (`/plugin marketplace add Vobank/claude-code-autopilot`), Stop hook registered by the plugin — no manual `settings.json` edits for the hook.
- Agents with pinned models: `autopilot:architect` (opus), `autopilot:reviewer` (opus), `autopilot:scout` (haiku).
- Commands `/autopilot:status` and `/autopilot:stop`.
- Session ownership: the hook holds only the session that switched autopilot on; other sessions in the same folder are free.
- Status-line marker `▶ autopilot` while a run is active; `lang=ru` setting for Russian labels.
- Guidance to lift Claude Code's consecutive Stop-block cap (`CLAUDE_CODE_STOP_HOOK_BLOCK_CAP`).
- Behavioural evals for `claude plugin eval`: activation (EN/RU/deadline; "do it yourself" and questions must not start it) and an `architecture-first` quality case with a no-plugin baseline.
- `docs/architecture.md` and ADRs for autopilot itself; SECURITY.md, CONTRIBUTING.md, issue/PR templates; an illustrative log in `examples/`; plugin icon.
- Block cap set to a finite `"1000"` only in the project's `.claude/settings.local.json` (marker `.claude/autopilot/block-cap-set`); global settings are untouched, and uninstall still handles the legacy global `"500"`. Autopilot warns that the first run may end after ~8 rounds (resume with `claude --continue`).
- Git safety: snapshot of tracked changes only (`git add -u`), untracked files listed under "Waiting for you", `autopilot-start-…` tag and a new `autopilot/YYYYMMDD-HHMM` branch; never `git init` in the home directory or a filesystem root.
- Stale-run takeover only by the skill on an explicit "enable autopilot": if the owner's transcript has been silent for `stale_minutes` (new `autopilot.conf` key, default 30, 0 = never) the new session rewrites the flag. The hook never takes over a run and never pulls an unrelated session in; an unowned flag is bound only to a session whose own tool call (in its transcript) contains the flag's random `nonce=`. Claims are atomic (mkdir lock, re-validation, temp file + rename).
- Convergence rule: after two strict reviews in a row with only nits and no new user-noticeable criterion, autopilot switches itself off and reports.
- No-shell fallback: without shell access autopilot does not start but still applies the method.
- Safety rule: no real credentials, production systems, paid APIs or global installs; a container or VM is recommended for long unattended runs.
- Uninstall steps moved to `references/uninstall.md`; project tags and branches are left alone unless the user asks.
- CI: `claude plugin validate --strict`; releases check that the tag matches the plugin version and take notes from this changelog.

### Changed
- An unowned flag (session id not substituted) is bound only to the session whose own tool call contains the flag's random `nonce=` (a session that merely read the flag, or loaded autopilot's skill text, is not); a stop without a valid session id never touches an owned run; the status-line marker mirrors the hook (owner only; an unowned flag only where no session id is known).
- Start order: limits → branch and snapshot → settings → flag, so autopilot's own settings edits never land in "State before autopilot"; a project `statusLine` override goes to `.claude/settings.local.json`, never the shared `settings.json`.
- Config values without digits keep the safe defaults; leading zeros are decimal; commas may separate free days.
- Skill and hook messages are in English; Claude still talks to the user in their language. Trigger words in English and Russian.
- Flag file format is now `key=value` (`session=`, `nonce=`, `until=`, and `stop=1`, written by the panel's Stop button); v1 flags (empty or a bare deadline) are still parsed, but such a run is held only for stops without a session id — restart autopilot to bind it to a session.
- Hook reasons carry the absolute log path and are JSON-escaped for any path (quotes, backslashes, Cyrillic).
- Spin protection counts progress only when the log changed and, in git projects, the repository changed too (`git status` records differ, or a changed file has a newer mtime, so re-editing counts); the hook also clears the weekly unlock when it switches off.
- Status line: recursion guard for a wrapped previous status line, per-process temp file, write only on change, pure-bash parsing (~160 ms per refresh on Git Bash, was ~860 ms); `CLAUDE_CONFIG_DIR` is honoured for usage and conf in the status line and the hook.
- A standalone hook copy steps aside when the plugin is enabled, so the hook never runs twice.
- Hook and status-line scripts are embedded in `references/standalone-setup.md` instead of `SKILL.md`, keeping the skill lean.

### Fixed
- Inline `#` comments in `autopilot.conf` were misparsed as digits; `#` now starts a comment anywhere on a line.
  The README config blocks are now regression-tested verbatim.
- Repository hygiene: ShellCheck-clean scripts, `.editorconfig`, Dependabot for GitHub Actions.

## [1.0.0] — 2026-11-21

First version (distributed privately as a bare skill; never tagged on GitHub).

### Added
- `autopilot` skill: continuous work until "stop", a written quality bar, value-first prioritisation, a strict reviewer and the `.claude/autopilot/log.md` log.
- Stop hook `autopilot-stop.sh`: keeps Claude working; switches autopilot off on deadline, subscription limits and spinning.
- Status line `autopilot-statusline.sh`: saves 5-hour and weekly limit usage for the hook, keeps the user's previous status line.
- Limit rules: stop at ≥ 70% of the 5-hour limit; at ≥ 70% of the weekly limit start only after the reply "да-да-да".
- Token economy: Opus for the main work, Haiku and Sonnet for subagents, never Fable.
- Activation only on an explicit command with the word "автопилот" or `/autopilot`.
- "How much is left" estimates corrected by actual pace; `autopilot-start-…` git tag as a rollback point.
- Settings in `~/.claude/autopilot.conf`; tests on Linux, macOS and Windows (Git Bash); ShellCheck.

[2.0.0]: https://github.com/Vobank/claude-code-autopilot/releases/tag/v2.0.0
