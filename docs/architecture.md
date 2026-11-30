# Autopilot — architecture

Status: living document · last reviewed 2026-11-23

## 1. Context and scope

Autopilot makes Claude Code work on a project autonomously for hours and steers that work toward a
professionally engineered result. It is distributed as a Claude Code plugin and, for compatibility,
as a bare skill.

```mermaid
flowchart LR
  user([Developer]) -- "enable autopilot / stop / how much is left" --> cc[Claude Code session]
  cc -- loads --> skill[autopilot skill + references]
  cc -- "on every attempt to end a turn" --> hook[Stop hook]
  cc -- "every status refresh" --> line[status line script]
  line -- writes --> usage[(~/.claude/autopilot-usage)]
  hook -- reads --> usage
  hook -- reads/writes --> state[(project/.claude/autopilot/)]
  panel[autopilot-panel plugin] -- "reads; writes stop file" --> state
  panel -- "reads; threshold buttons write" --> conf[(~/.claude/autopilot.conf)]
  panel -- "reads; writes after each turn" --> usage
  remote[autopilot-remote server] -- "reads; writes stop" --> state
  remote -- "writes *.msg" --> inbox[(config/autopilot-remote/inbox/session/)]
  phone([Phone app]) -- "HTTP, HMAC-signed requests" --> remote
  remote -- "writes pair.html" --> pair[(config/autopilot-remote/pair.html)]
  hook -- "reads *.msg, renames to *.sent, deletes once seen" --> inbox
  skill -- instructs model to write --> state
  cc -- spawns --> agents[architect · reviewer · scout]
```

**Non-goals:** running without Claude Code; scheduling or cloud execution; pushing, deploying or any
other irreversible action on the user's behalf; enforcing activation by code (activation is the
model's decision based on the skill description — covered by the activation evals in `evals/`).

## 2. Quality attributes (ranked)

| # | Attribute | Scenario |
|---|---|---|
| 1 | Safety | A session that did not start autopilot is never held by the hook; a stuck run switches itself off after `idle_limit` (default 6) stop attempts without progress (a log change and, in git projects, a repository change); nothing irreversible happens without the user. |
| 2 | Reliability / portability | The hook produces valid JSON and exits 0 for any project path (spaces, quotes, backslashes, Cyrillic), any stdin (missing, empty, garbage), CRLF files, on Linux, macOS (BSD tools) and Windows Git Bash — verified by `tests/run.sh` in CI on all three. |
| 3 | Output quality | A run produces an explicit bar, a sized architecture artefact, micro-designs, verified commits and an honest readiness estimate — specified in the skill and its references. |
| 4 | Token economy | The always-on cost stays ≈ 350 tokens (`claude plugin details`); the main skill body loads only on activation; references load on demand; mechanical work goes to haiku. |
| 5 | Zero-dependency install | One `/plugin install` line; nothing beyond bash and coreutils at runtime (no jq, Python or Node required by the hook). |

When attributes conflict, the higher one wins: e.g. a flag owned by another session is never touched,
even if that leaves a run unattended (safety over continuity), and malformed limit data disables the
limit rule rather than crashing the hook (reliability over enforcement), and a session is never
taken over by the hook, even when its owner looks dead.

## 3. Building blocks

| Component | Responsibility | Interface | Depends on |
|---|---|---|---|
| `skills/autopilot/SKILL.md` | The operating procedure: activation rules, start-up, limits, token policy, method, loop, stopping | Loaded by Claude Code on activation; `${CLAUDE_SESSION_ID}`, `${CLAUDE_PLUGIN_ROOT}` substituted | references |
| `skills/autopilot/references/*.md` | Engineering playbook, quality gates, review protocol, templates, standalone setup | Read by the model on demand | — |
| `scripts/autopilot-stop.sh` | Decide on every Stop event: release, keep working, or switch off | Stop-hook JSON on stdin → nothing or `{"decision":"block","reason":…}` | state dir, usage file, conf |
| `scripts/autopilot-schedule.sh` | `schedule=` grammar of `autopilot.conf` (`sched_pick`): picks the rule that is active now (local time window, date, last N before the weekly reset) and its caps / `only` / `burn` | `sched` lines + now + weekly reset → `SCH_*` variables; pure builtins, reads nothing | the hook carries a byte-identical copy of the marked block (a test compares them) so it stays standalone; the status line and report source this file when it sits next to them. Tests inject the clock with `AUTOPILOT_TEST_NOW` |
| `scripts/autopilot-statusline.sh` | Persist limit usage for the hook; render the status line | Status-line JSON on stdin → one line on stdout | usage file, conf, optional previous status line |
| `panel/` (plugin `autopilot-panel`) | Live pane: status, limits, threshold buttons, Stop button | Reads `.claude/autopilot/{on,log.md,unlocked,stop}`, `~/.claude/autopilot-usage`, `autopilot.conf`; writes `autopilot.conf`, `.claude/autopilot/stop` (never through a link) and `~/.claude/autopilot-usage` (from `session.measure`: this session's live limit figures after each turn, only the windows it saw — `updated=` never gets fresher than a figure it did not see — when changed or a minute old); ignores a symlinked `.claude` or state dir; no network | state dir, usage file, conf |
| `remote/` (plugin `autopilot-remote`) | Phone app: status, log, send an instruction, stop. The only component that listens on the network | HMAC-signed JSON API and PWA; reads `.claude/autopilot/{on,log.md}`, `~/.claude/autopilot-usage`, `autopilot.conf`; writes message files to the config inbox and `stop` only while autopilot runs; writes the local pairing page; ignores a symlinked state dir; Android app built by CI | state dir, usage file |
| `hooks/hooks.json` | Register the Stop hook in plugin installs (30 s timeout) | Claude Code plugin hook config | stop script |
| `agents/*.md` | Specialised subagents with pinned models | Claude Code agent definitions | — |
| `skills/status`, `skills/stop` | User-invoked commands | `/autopilot:status`, `/autopilot:stop` | state dir |
| `scripts/autopilot-doctor.sh`, `skills/doctor` | Read-only installation check with a fix per problem: bash, Stop hook registered exactly once (plugin vs. `hooks.Stop` in user/project/local settings), status line and usage-file age, block cap, git and rollback tag, foreign state, `autopilot.conf` errors, orphaned flag | `/autopilot:doctor`; project dir as argument → report on stdout, exit 0 (no problems) or 1; writes nothing, never prints the nonce | settings files, state dir, usage file, conf, git (read-only) |
| `scripts/autopilot-report.sh` | Review packet at the end of a run (run by `/autopilot:stop` and the skill's section 9) | Project dir as argument → writes `.claude/autopilot/report.md` (temp file + rename), prints its path; refuses a linked or git-tracked state folder; git read-only (no external diff/textconv, never a home-directory repository) | log, archive, usage file, conf (`lang=`), git |
| `scripts/autopilot-settle.sh` | Settle the run file before the flag is deleted (run by `/autopilot:stop` and the skill's section 9; the Stop hook's own switch-off runs the same `settle` function) | Absolute project root as argument (any working directory) → appends `stopped=<stamp>` to `.claude/autopilot/run` when its `flag=` is the flag's nonce stamp (once), else moves it to `run.stale-<epoch>`; nothing without a run file or a nonce; prints nothing, never the nonce, no git | flag, run file |
| `scripts/autopilot-worktree.sh` | `isolation=worktree`: give the run its own git worktree (run by the skill's start step 4) | Project dir (+ optional `YYYYMMDD-HHMM`) → tags HEAD `autopilot-start-<ts>`, `git worktree add <parent>/<project>-autopilot-<ts> -b autopilot/<ts>`, writes `.claude/autopilot/worktree` (temp file + rename), prints the path; a recorded worktree is reused, or re-attached to its branch when its folder is gone (only at `<parent>/<project>-autopilot-*`; also a folder deleted before the run's first commit); a finished run's record is archived as `worktree.done-<ts>` once the new worktree exists (every check first; a name taken in the same minute gets a numeric suffix) and a new worktree made; a record naming the user's own checkout or another worktree is refused (archiving a record is advised only for a finished run); the finished run's stale registration is removed with `git worktree remove <its path>`, never a global `git worktree prune` (that would drop the user's other worktrees whose folders are briefly away); one helper per project at a time (lock folder `.wtlock`, a dead helper's lock taken over), and a tag a record names is never deleted; never touches the user's checkout, never deletes or merges; refuses a subfolder project, a home or root repository, foreign state, an existing target | git, state dir |
| `scripts/autopilot-canary.sh`, `agents/saboteur.md` | Reviewer canary: measure whether a strict review would catch real bugs before a nits-only verdict counts toward convergence (`references/review.md`, "Canary round") | `create` → scratch worktree `<parent>/<project>-canary-<id>` on `autopilot-canary/<id>` at a checkout's HEAD; the saboteur plants 1–2 bugs there and writes the sealed canary file `~/.claude/autopilot-canary/<id>/canaries` (outside the project, read-only after the seal; same filesystem, so hidden from the brief and the history, not sandboxed); `seal` → refuses if the run's branch or main moved since `create` (the saboteur is prompt-confined), validates it (specific keywords), commits on the scratch branch, exports a history-free one-commit repository `<project>-canary-<id>-review` for the reviewer, records the file's checksum; `score` → recall and whether the round counts, a line in `.claude/autopilot/canary.tsv`; `clean` → only that round's worktree, branch, marked review copy and sealed file; `gate [--rounds N]` → whether a canary round may run (max 2 per attempt, usage limits). Never touches the user's checkout or the run's branch | git, tar, state dir |

| `scripts/autopilot-verify-bar.sh` | Verified vs claimed readiness: run the bar's `check:` commands (run by the skill after each item and before the review packet, and by `/autopilot:stop`) | Project dir (+ `--in <worktree>`, `--timeout N`, default 300 s) → runs each check in that folder with stdin from `/dev/null` and a timeout (GNU `timeout`, else a process-group watchdog), writes `.claude/autopilot/bar-status` and `bar-status.out` (temp file + rename), prints "verified X/Y · claimed Z/Y" and the gap; exit 0 all pass, 1 a check failed / timed out / was refused, 2 usage or foreign state. `--list` and `--status` run and write nothing. A denylist refuses destructive or irreversible commands (`rm`, `mv`, `> file`, `sed -i`, `find -delete`, `sudo`, `kill`, `shutdown`, `push`/`publish`/`deploy`, git commands that change or send anything) — a guard against accidents, not a sandbox; linked or git-tracked state is refused. Never run by the hook or the status line | log, `bar-status` |
| `scripts/autopilot-receipt.py`, `tools/verify.py` | Run receipt: a sha256 hash chain over the run's commits with the gates and review verdicts recorded for each (proves consistency, not truth; optional ssh signature) | `gate [--project DIR] [--in WORKTREE] -- <cmd>` runs a gate unchanged (exit code passed through) and appends its output hash to `.claude/autopilot/receipt-log.jsonl`; `review … --round N --verdict TEXT` appends a verdict; `build` (run by `autopilot-report.sh`) writes `receipt.json`. `--in` runs the gate in the run's worktree at its HEAD while the log stays in the project. `tools/verify.py` re-checks the chain and trees and runs nothing unless `--replay … --run-commands`. Standard library, `python -I`; links refused | git, receipt log |
| `scripts/autopilot-lessons.sh`, `skills/lessons` | Lessons across projects, approved by the user | `record <project>` at stop (only lines after this run's `Run-start:`; pending until approved), `select <project> [k]` at Discover (approved, quoted, ≤160 bytes, untrusted advice), `pending`, `approve <id>` (needs a terminal and the id typed back; exit 2 without one), `reject <id>`, `list`; store `~/.claude/autopilot/lessons.jsonl` (mode 600; secrets, absolute paths and URLs scrubbed) | log, lessons store |
| `scripts/autopilot-churn.sh` | Oscillation detector: code regions that keep being rewritten, or flip back (A→B→A), across the run's commits | Run read-only by the Stop hook on every 5th progress stop (bounded: commits, bytes, 4 s) → a note in the hook's reason; `--repo`, `--tag`, `--min`, `--top` by hand | git (read-only) |
| `scripts/autopilot-decision-fp.py` | Fingerprints of the log's "Decisions to review" entries, computed by the phone server's own parser, so a veto from the phone applies only to the text the phone showed | `[--log PATH]` → `D-n <fp>` per entry; `--check D-n <fp>` → exit 0 same, 1 changed/gone, 2 unreadable, 64 usage | log, `remote/server` |
| `tools/build.sh` | Embed script sources into `standalone-setup.md` | `--check` for CI | scripts |
| `tools/replay.py` | Flight replay: one self-contained, offline `replay.html` of a run (scrubbable timeline played back in 90 s, readiness curve, commits over time, limit burn, slices of work with `--numstat` stats) | Project dir (+ `--out`, `--all`, `--seconds`, `--git`, `--include-paths`) → writes the page (temp file + rename), prints its path; exit 1 without flight data. Standard library; git read-only (no external diff/textconv, `core.fsmonitor=false`); only hex HEADs and validated tags reach git; paths, user name, e-mails and commit authors masked unless `--include-paths` | flight files, git |

## 4. Data

| File | Owner | Format | Lifecycle |
|---|---|---|---|
| `<project>/.claude/autopilot/on` | skill creates, hook reads/claims/deletes | `key=value` lines: `session=<id>`, `nonce=<random>`, `until=<epoch>`; a legacy `stop=1` line (older panels) is honoured; legacy v1 (empty or bare epoch) is parsed but held only for stops without a session id | Exists exactly while autopilot runs |
| `<project>/.claude/autopilot/log.md` | model | Markdown sections (template; "Done" newest first) | Persists across runs; excluded from git. A linked or git-tracked log came with the repository: the skill refuses to continue from it, the hook does not count it |
| `<project>/.claude/autopilot/archive.md` | model | Markdown | Persists |
| `<project>/.claude/autopilot/report.md` | `autopilot-report.sh` | Markdown review packet: goal, readiness and bar, done (newest first), commits since the `autopilot-start-*` tag with `--shortstat` totals, gates, decisions, waiting, limits, wall time (from the latest run's start: the record's `base=` under isolation, else the newest `autopilot-start-*` tag, by its name), rollback (with a worktree record never a reset of the user's checkout; printed commands single-quote paths and branches), PR description; English or Russian labels (`lang=ru` or Russian log headings) | Written when a run stops (`/autopilot:stop` or the skill's section 9), not at every hook stop; rewritten by the next stop; excluded from git with the folder |
| `<project>/.claude/autopilot/bar-status` (+ `bar-status.out`) | `autopilot-verify-bar.sh` | Header `updated=`, `total=`, `claimed=`, `verified=`, `judged=`, `gap=`; then one tab-separated line per check: `check`, result (`pass`/`fail`/`timeout`/`refused`), epoch it ran, seconds, exit code (or the refusal reason), command, criterion text. `bar-status.out`: the output tail of each check that did not pass | Rewritten at every verify run; the status line reads the header (owner session only, bounded read), the review packet joins the records with the log's current bar by criterion text and command (an edited check counts as not run). Excluded from git with the folder |
| `<project>/.claude/autopilot/run` | the skill at start step 4 (branch mode, or by hand standalone), `autopilot-worktree.sh` (worktree mode) | `tag=autopilot-start-<ts>`, `mode=branch` or `mode=worktree`, `flag=<last 6 characters of the flag's nonce>` (stamped at start step 6: while the flag has a nonce, a run file with another or no stamp is an earlier run's leftover and is ignored) | The run's identity, written before the flag and frozen for the run: a new run replaces it, a continuing one keeps it; it outlives the flag, so the stop skill's review packet still knows the run. The hook, report, doctor and stop/status skills follow a worktree record only when `mode=worktree` and the record's `base=` is this `tag=` (one shared `runid` function, identical in the three scripts and compared by a test) — never by `autopilot.conf`, which is global and can change mid-run, and never by a git tag listing. Without it (a run started before run files existed) a record counts under `isolation=worktree` only. The reset advice uses it too: only to this tag and only on its own branch `autopilot/<ts>` |
| `<project>/.claude/autopilot/run` | the skill at start step 4 (branch mode, or by hand standalone), `autopilot-worktree.sh` (worktree mode) | `tag=autopilot-start-<ts>`, `mode=branch` or `mode=worktree`, `flag=<last 6 characters of the flag's nonce>` (stamped at start step 6: while the flag has a nonce, a run file with another or no stamp is an earlier run's leftover and is ignored); `stopped=<the same stamp>`, appended when the run is switched off | The run's identity, written before the flag and frozen for the run: a new run replaces it, a continuing one keeps it; it outlives the flag, so the stop skill's review packet still knows the run. The hook, report, doctor and stop/status skills follow a worktree record only when `mode=worktree` and the record's `base=` is this `tag=` (one shared `runid` function, identical in the three scripts and compared by a test) — never by `autopilot.conf`, which is global and can change mid-run, and never by a git tag listing. Without it (a run started before run files existed) a record counts under `isolation=worktree` only. The reset advice uses it too: only to this tag and only on its own branch `autopilot/<ts>`. Every switch-off settles it while the flag still exists — the stop flow (`/autopilot:stop`, the skill's section 9) through `scripts/autopilot-settle.sh <project root>`, the Stop hook (panel or phone Stop, deadline, limits, spinning) through the same `settle` function, kept identical in both and compared by a test: a matching stamp gets `stopped=<stamp>` (once), anything else is moved aside to `run.stale-<epoch>`. Without a flag, a stamped run file is trusted only with that `stopped=` line |
| `<project>/.claude/autopilot/worktree` | `autopilot-worktree.sh` (or the skill by hand, standalone) | `worktree=<absolute path>`, `branch=autopilot/<ts>`, `base=autopilot-start-<ts>`, `from=<the user's branch>` | Written at the start of an `isolation=worktree` run and kept with the log (a continuing run reuses it). A finished run's record (folder gone, branch merged into `from=`/HEAD or gone) is moved to `worktree.done-<YYYYMMDD-HHMMSS>` by the helper at the next start, or by the stop skill — archived, never deleted. It is the run's own when its `base=` is the `tag=` of a `mode=worktree` run file (see `run`); the hook then follows it whatever `autopilot.conf` says now (a conf change mid-run only adds a note to the reason, and a doctor warning), and a missing folder is reported as the run's missing worktree, to be restored by the helper — never replaced by the user's checkout. No script or skill ever suggests `git reset --hard` to a tag a record (current, ignored or `worktree.done-*`) names as `base=`, nor on a checkout that is not on an `autopilot/*` branch. Hook, report, doctor and helper trust the path only if it is a real linked worktree of this repository (one `wtvalid` function, kept identical in the four scripts and compared by a test): its `.git` file points into `<git dir>/worktrees/<name>`, whose `gitdir` file points back to that `.git`, it is not the project's own checkout, and the branch it has checked out is the record's `branch=autopilot/…` (or a rebase or bisect of that branch is in progress there: `rebase-*/head-name`, `BISECT_START`; a run's worktree whose HEAD is elsewhere is reported as such, never as missing); the hook then names it (single-quoted) in every reason and measures progress there, the report reads the run's branch (a gone branch is said, nothing is read from HEAD), the doctor warns when it is missing and the run unfinished, or when the record does not name the run's own worktree. Backslashes in a hand-written path are read as `/` |
| `stop` | panel or the phone app writes (`stop=1`), hook deletes | one line `stop=1` | Honoured at the owner's next stop; removed when the flag is gone or the run is switched off |
| `<config>/autopilot-remote/inbox/<session id>/<time>-<rand>.msg` | autopilot-remote server, one file per message, written atomically (outside the project, so a repository cannot plant one) | text; at most 20 undelivered, 2000 characters each; accepted only once the run's flag has a session owner | The Stop hook of that session delivers them in order and whole at its next stop (~12000-character budget; from the first message that does not fit, all later ones wait for the next stop), in front of its reason, and renames them to `.sent`; at the next stop of the turn that reason started (`stop_hook_active: true`) it deletes `*.sent`, at the next stop of a fresh turn (Claude Code dropped the reason: block cap, `--max-turns`) it delivers them again, marked "sent again", before newer ones, but only within a day of their delivery (the delivery time is in the file name: `<time>-<rand>.<epoch>.sent`) — older ones are dropped; the server removes an inbox of a session with no watched run once nothing in it has been touched for a week; a stop that switches the run off hands over every message still waiting (48000-character budget) in its reason and says how many, if any, were not delivered; all of a session's `*.msg`/`*.sent` are deleted once its autopilot is off; a symlinked inbox or message is ignored |
| `<config>/autopilot-remote/pair.html` (+ `pair.js`, `style.css`, `vendor/qrcode.min.js`) | autopilot-remote server | private local page with the token and QR codes; the server has no pairing endpoint | Rewritten at each server start and opened in the browser (`--no-browser` skips opening); deleted on Ctrl+C, SIGTERM and console close (a hard kill leaves it until the next start) |
| `.stamp`, `.idle`, `.progress`, `.paused` | hook | mtime marker; integer counter; fingerprint `git <cksum of git status porcelain v2 output>` (`.claude/autopilot` excluded; temp snapshot `.status.XXXXXX`, removed after use); `.stamp` mtime marks file changes (only the first 1000 status records are checked) | Removed when the flag disappears or is re-claimed |
| `.offnote` | hook (via `mktemp .offnote.XXXXXX` + rename) | `session=<id>`, `at=<epoch>`, then the reason that switched autopilot off | Written at every switch-off; deleted at that session's next stop — repeated once first if that stop starts a fresh turn (the reason may have been dropped), within a day; deleted when a new run is held |
| `<project>/.claude/autopilot/flight.jsonl` (+ `flight.1.jsonl`, counter `.flight`) | hook appends; `tools/replay.py` reads | one JSON object per stop of a held run: `t`, `round` (per run: a new flag nonce or a missing `.stamp` restarts at 1), `ev` (`round`/`off`/`pause`), `why` (`stop`, `deadline`, `limit5`, `limitw`, `idle`), `progress`, `idle`, `head` (from the status snapshot's `# branch.oid`), `ready`, `item` (the log's first open Plan item, ≤160 characters), `five`, `week`, `lim_age`, `dt`, `run` (start tag), `wt`; `.flight` holds `<lines> <last time> <round> <run key>` | Written with builtins only, never through a link or into a folder, failures ignored; after 4000 lines `flight.jsonl` moves to `flight.1.jsonl` (≈2 × 1 MB at most); `flight_recorder=0` stops it; kept across runs, excluded from git with the folder; no path, session id or nonce |
| `.claim.lock` | hook | empty directory used as a `mkdir` lock | Exists only during a claim; a lock older than a minute is broken |
| `unlocked` | skill creates, hook deletes after the run | empty | One run |
| `~/.claude/autopilot-usage` | status line writes atomically (tmp + rename); the panel writes the same format in one `fs.write` (the plugin API has no rename), keeping the file's values for a window its reading lacks; hook, panel and skills read | `five_pct`, `five_reset`, `week_pct`, `week_reset` (epoch s), `updated` (epoch s: when the numbers were last seen) | Rewritten when the numbers change and at least once a minute while the status line or panel runs (the status line only on refreshes that carry limit data, the panel after each turn); never deleted. The hook says in its reason when it is missing or `updated` is over 15 minutes old |
| `~/.claude/autopilot.conf` | user | `key=value`, `#` comments | User-managed |

Invariant: the hook never deletes `on` for a session that does not own it, and never writes anything
for such a session.

## 5. Key flows

**Activation.** Model reads the skill → checks model, other-session ownership, limits → new
`autopilot/…` branch, snapshot of tracked changes (`git add -u`) on it, `autopilot-start-…` tag (before
any file is changed) → configures status line (and, standalone only, the hook) and the project-local
block cap → writes `on` with `session=` and a literal `nonce=` → discovers, sets the bar, designs,
plans → loop. With `isolation=worktree` the branch step is replaced: the user's checkout is not switched
or committed; `autopilot-worktree.sh` tags HEAD and adds the worktree, and all work happens there by
absolute path while the state folder stays in the project (the hook is keyed by `CLAUDE_PROJECT_DIR`, and
the session's shell keeps starting in the project). Stopping leaves the worktree and branch for the user
to review and merge; once they are merged and removed, the next start archives the record and begins a
new worktree. Which run a record belongs to is said by the run's identity file `.claude/autopilot/run` (`tag=`,
`mode=`), written at start step 4 before the flag: a `mode=worktree` run follows the record whose `base=` is its tag
for the whole run, whatever the global `autopilot.conf` says later (switching isolation mid-run only adds a note);
a `mode=branch` run ignores any record. The hook, report, doctor and stop/status skills apply this one rule; the
doctor says how to archive a leftover record only once its run is finished and never while a run is on. A reset is
suggested only to the run's own tag on its own branch `autopilot/<ts>` and never to a worktree run's start tag, which
sits on the user's own branch.

**Stop event.** Claude Code runs the hook with the session id → no flag: repeat this session's kept switch-off reason once if this stop starts a fresh turn (`.offnote`), clean up only what exists (no fork otherwise), release → flag
owned by another session (even a dead one): release untouched → unowned flag (blank or placeholder owner counts as
none): bind only if this session's own transcript has the flag's random `nonce=` value inside one Bash/PowerShell/Write tool call (regex over lines cut at each `"type":"` marker), else release;
the claim runs under a `.claim.lock` (`mkdir`), re-validates the flag and rewrites it through `mktemp .on.XXXXXX` + rename → phone messages (`.sent` confirmed or redelivered, new `.msg` delivered and renamed) → panel Stop: switch off → deadline passed: switch off →
limit over threshold: switch off with instructions (every switch-off keeps its reason in `.offnote`) → idle counter (progress = log change and, in git
projects, a real file change since the previous stop; git with `core.fsmonitor=false`, skipped for a home-directory or root repository; per-file modification times checked only when the log moved and the status is unchanged): warn / switch off → otherwise block with the "continue" reason pointing at the absolute log path, plus a note when limit data is missing or older than 15 minutes.

## 6. Cross-cutting decisions

- **Errors:** the hook always exits 0; invalid inputs degrade to "no data" (e.g. garbage in the usage
  file disables the limit rule rather than crashing). A hook error would surface to the user as noise
  and, worse, could release a session unpredictably.
- **Language:** model-facing text in English (ADR 0004); the model talks to the user in the user's
  language; trigger words in English and Russian.
- **Portability:** POSIX-ish bash with GNU/BSD-neutral flags; `date -d` falls back to `date -r`;
  no `sed -i`, no `grep -P`, no arrays required.
- **Security:** state files are read as data, never sourced or executed; the reason string is
  JSON-escaped; no network access; see [SECURITY.md](../SECURITY.md).
- **Versioning:** SemVer; one version string in plugin.json, SKILL.md, both script headers and the
  changelog — enforced by tests.

## 7. Decisions

- [0001 — Keep the session alive with a Stop hook](adr/0001-stop-hook-keeps-session-alive.md)
- [0002 — Distribute as a plugin, keep the bare skill working](adr/0002-plugin-first-distribution.md)
- [0003 — Bind a run to the session that started it](adr/0003-session-ownership.md)
- [0004 — English for model-facing text, the user's language for conversation](adr/0004-english-model-facing-text.md)
- [0005 — Method in on-demand reference files](adr/0005-progressive-disclosure.md)

## 8. Risks and open questions

| Risk | Impact | Mitigation |
|---|---|---|
| Claude Code changes Stop-hook semantics or the block cap | Autopilot stops early or loops | Hook output follows the documented contract; block cap handled via env; spin protection independent of Claude Code |
| Limit data missing or stale (no terminal status line, panel not installed, Claude Code bugs) | Limit rules act late or not at all | The panel writes the usage file on every surface; the status line refreshes `updated=` every minute; the hook names missing or >15-minute-old data in its reason; autopilot announces missing data at start |
| Claude Code drops a block's reason (block cap, `--max-turns`) | Phone instructions or the switch-off summary instruction lost | Delivered messages kept as `.sent` and the switch-off reason as `.offnote` until a `stop_hook_active` stop confirms them; a fresh turn gets them again (at most once for the reason). Remaining gap: with `--max-turns` the session ends, so nothing can be repeated in it; messages then wait for that session's resume and are dropped when the run is found off |
| Session id unavailable (no `$CLAUDE_CODE_SESSION_ID` in the shell and no `${CLAUDE_SESSION_ID}` substitution — e.g. skills uploaded to claude.ai, old Claude Code, other hosts) | Flag has no valid owner | Hook binds only a session whose own transcript contains the flag's random nonce; others (incl. sessions that merely loaded autopilot's skill text) are released; tests cover both |
| Model ignores parts of the method under long contexts | Lower output quality | Log as external memory; hook reason restates the core loop and points to the playbook on every stop |
| Two autopilots wanted in one folder | Second one refused | Documented limitation; use separate worktrees |
| `isolation` changed in the global `autopilot.conf` while a run is on (another project's change, or by hand), or the user's checkout switched to another branch mid-run | Without the guard the hook would stop naming the worktree (or name an earlier run's) and measure progress in the user's checkout; a reset to the run's start tag would wipe the user's work | Every run records its identity (`.claude/autopilot/run`: start tag and mode) before the flag; hook, report, doctor and skills follow the record whose `base=` is that tag in `mode=worktree` and nothing else — no heuristic over git tags, no git call in the hook for it. A conf change mid-run is only noted (hook reason, doctor warning); a run's missing worktree or record is said as such and never replaced by the user's checkout; no reset to a recorded `base=` tag or off the run's own branch; no message advises moving a live run's record |
| Model edits the user's checkout under `isolation=worktree` (its shell starts there) | The user's work mixed with the run's | Every hook reason names the worktree and forbids the checkout; progress counts only worktree changes, so work done in the wrong place reads as spinning; a missing worktree is named, never silently replaced by the checkout |
| Owner session dies and leaves a flag | Run stays unattended | The hook never takes over; the skill takes over on an explicit "enable autopilot" after `stale_minutes` (default 30, 0 = never) of owner-transcript silence |
| Status line slow or self-recursive | Laggy UI, runaway process | Pure-bash parsing (~160 ms per refresh on Git Bash, was ~860 ms), recursion guard on the wrapped previous status line, `CLAUDE_CONFIG_DIR` honoured |

## 9. Panel read and write rules

The `autopilot-panel` plugin needs a Claude Code with function-hook plugins (2.1.330 or newer) and works alongside the `autopilot` plugin or a standalone autopilot install. It reads the project's `.claude/autopilot/` files the way the Stop hook does (a linked state directory or file is ignored, only the head of a file is read) and writes only three things:

- `autopilot.conf`, when you press a threshold button (comments and other lines are kept; a config it cannot read whole is never rewritten);
- `.claude/autopilot/stop`, when you press Stop (never through a link);
- `~/.claude/autopilot-usage` after each turn, from the limit figures Claude Code reports for this session, in the status line's format: only the windows it saw (a window it did not see keeps the file's figures while they are fresh, and then `updated=` keeps their time), when the numbers change or at least once a minute; a linked file is left alone. Figures it shows from that file alone, when the file is older than 15 minutes, carry a staleness note. This keeps the hook's limit data fresh where there is no terminal status line (desktop app, VS Code, mobile).

It ignores a limit window whose reset time is unknown (like the hook) and makes no network calls.
