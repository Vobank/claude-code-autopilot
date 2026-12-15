# Spec: scripts/autopilot-start.sh — deterministic start of an autopilot run

## Why
Section 1 "Start" of skills/autopilot/SKILL.md is ~17 KB of prose describing deterministic git/file steps. It rides
in the context of EVERY call of every autopilot session (~4k tokens per call), and the model spends 5–8 calls
performing it. Arena 01.12: time to solve with autopilot 100–112 s vs 41–44 s without. A script does the same
in one call, identically every time, and the skill keeps only a short "run the script, act on its output".

## Interface
    bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-start.sh" '<project root>' --nonce <literal 12+ [A-Za-z0-9]> \
         [--until <epoch>] [--unlocked] [--takeover]
- Session id: from $CLAUDE_CODE_SESSION_ID (may be empty; then the flag gets no session= line, nonce binds).
- --nonce is REQUIRED and must appear literally in the model's command (the Stop hook binds an unowned flag to the
  session whose own tool call contains the nonce). Reject the documented example nonce `k3v9q2xw7m4p` and < 12 chars.
- --until: deadline epoch (the `[autopilot]` context line may give it; pass it through). Must be in the future.
- --unlocked: the user just answered "yes-yes-yes" (weekly limit unlock): create .claude/autopilot/unlocked.
- --takeover: the user confirmed that the other session owning the flag is closed (see step 2).
- Config dir: ${CLAUDE_CONFIG_DIR:-$HOME/.claude}; settings from <config>/autopilot.conf, first line of a key wins,
  same parsing as scripts/autopilot-stop.sh (isolation=, stale_minutes=). Reuse code by copying the small helpers
  (digits, conf reading) — do not source the Stop hook.

## Output contract (stdout; the model reads it — keep it short, ≤ 15 lines)
- Exit 0: first line `STARTED` or `CONTINUED`, then `key: value` lines: `mode: branch|worktree|none` (`none` = git was skipped: home directory, filesystem root or no git; then there is no `tag:` or `branch:` line),
  `tag: autopilot-start-…`, `branch: autopilot/…`, `work in: <abs path>` (worktree mode; else the project root),
  `log: new|continue`, and zero or more `tell user: <one line>` notes (untracked files left out, git skipped and
  why, block cap set → "this first run may end after about 8 rounds; resume with claude --continue",
  no limit data yet → "limit rules start as soon as limit data appears").
- Exit 2: `REFUSED: <reason in one line>` + `tell user: <what they must do>`: foreign state, another live
  session, .claude/autopilot is a symlink, worktree isolation impossible, limits (see step 3).
  Also refused (nothing changed): a git operation in progress (merge, cherry-pick, revert, rebase, bisect, unmerged files)
  and a repository git will not open (dubious ownership: a `safe.directory` hint; only "not a git repository" runs `git init`).
- Exit 1: unexpected error, message on stderr; nothing half-done must remain (create the flag LAST).

## Steps (port the semantics of SKILL.md section 1 exactly; the prose there is the source of truth — read it whole)
1. Foreign state: `.claude` or `.claude/autopilot` is a symlink, anything under .claude/autopilot (maxdepth 2) is a
   symlink, or `git ls-files .claude/autopilot` prints anything → REFUSED (never read those files).
   v1 leftovers (.claude/autopilot.on, .claude/autopilot-log.md): move the log to .claude/autopilot/log.md (if
   none there), delete the old flag.
2. Another session: if .claude/autopilot/on exists, read only session=/until=/mode= lines. Alive per the SKILL rules
   (transcript <config>/projects/*/<id>.jsonl modified within stale_minutes; paused run with .paused reset ahead
   ≤ 5 h; a run paused for pacing with its .pace resume ahead ≤ 5 h; task waiting for its user < 12 h) and not ours → REFUSED unless --takeover. stale_minutes=0 → never take
   over. A stale task flag (mode=task) → note "old task left behind", start a project run.
3. Limits: run scripts/autopilot-schedule.sh --show (existing helper) or read <config>/autopilot-usage the same way
   the Stop hook does; 5-hour ≥ threshold → REFUSED with reset time; weekly ≥ threshold without --unlocked and not a
   free day / last 24 h → REFUSED with `tell user: answer "yes-yes-yes" to unlock`. Reuse existing logic; if
   porting is large, call the Stop hook's functions are NOT available — then keep this step in the skill and
   say so in the report (do not guess thresholds).
4. Git (skip with a note when git is missing; never in $HOME or a filesystem root, nor when the enclosing toplevel is
   $HOME or a root): no repo → git init, .gitignore if missing (deps, build output, .env*), commit the project
   as "State before autopilot" WITHOUT secrets (.env*, *.pem, *.key, id_*, credentials*, *token* → leave untracked,
   list in `tell user:`), --allow-empty if nothing. Exclude .claude/autopilot/ via `git rev-parse --git-path
   info/exclude` (path relative to the repo root for a subdirectory project).
   - isolation=branch: continuing iff .claude/autopilot/run says mode=branch AND HEAD is on autopilot/<ts> for that
     file's tag=autopilot-start-<ts>. Else new run: (1) `git switch -c autopilot/<ts>`; (2) uncommitted TRACKED
     changes → `git add -u` + commit "State before autopilot"; never untracked (list them in `tell user:`);
     (3) `git -c tag.gpgsign=false tag autopilot-start-<ts>`; (4) rm -f + write .claude/autopilot/run
     (tag=, mode=branch; at step 6 also flag=, tagsha=<the tag's commit> and started=<epoch>, which a continuing
     start copies unchanged and never adds). The snapshot commits carry the trailer `Autopilot-Snapshot: yes`. <ts>=YYYYMMDD-HHMM; on a name clash in the same minute add -2, -3 … to both.
   - isolation=worktree: call scripts/autopilot-worktree.sh '<root>' and use its stdout path; on failure REFUSED
     with its reason (+ "set isolation=branch to work in your checkout").
   - Commits use `-c commit.gpgsign=false` ONLY if signing would need an interactive key? NO — never change the
     user's signing; if a commit fails because of signing, REFUSED with the git message (the user decides).
5. Plugin-install chores (when CLAUDE_PLUGIN_ROOT is a real path, or when it is unset and the script sits in a plugin
   tree — `.claude-plugin/plugin.json` next to `scripts/`; set but empty means no plugin): copy scripts/autopilot-statusline.sh to
   <config>/hooks/ if missing or different; status line + block cap edits of settings JSON are done with python3 if
   available (json load/dump preserving other keys, 2-space indent); without python3 print `tell user:` with the
   exact manual step. Port the exact rules from SKILL step 5 (orig status line saved verbatim unless it mentions
   autopilot-statusline; project .claude/settings.json statusLine → write to settings.local.json; block cap
   env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP="1000" in the project's settings.local.json + marker block-cap-set).
   A leftover standalone hooks.Stop entry running autopilot-stop.sh in <config>/settings.json → remove it.
6. Flag (LAST): rm -f .stamp .idle .progress .paused .pace stop (+ unlocked unless --unlocked); rm -f on; write
   `session=<id>\nnonce=<nonce>\n[until=<epoch>\n]`; rewrite run file with tag=, mode=, flag=<last 6 of nonce>;
   append `Run-start: <tag> <flag6>` to log.md (create if needed). Never print the flag.

## Skill change
Replace section 1's procedure (keep: foreign-state warning in one sentence, Model/tools step, Goal, Tell the user)
with: "Plugin install: run the script; act on its output (REFUSED → tell the user its `tell user:` lines and do not
start; STARTED/CONTINUED → relay `tell user:` lines in the user's language, work in `work in:`)". Move the full
manual procedure verbatim to skills/autopilot/references/start-manual.md for standalone installs (the line shows the
literal placeholder) and point to it. Update tests/run.sh greps that look for moved phrases in "$SKILL" to look in the
manual file instead (keep the assertions themselves). The skill's isolation rules for the WHOLE run (work only in the
worktree, cd/absolute paths, never merge/remove) stay in the skill, shortened.

## Tests (new file tests/start.sh, wired into tests/run.sh like tests/lessons.sh / tests/start-intent.sh)
Hermetic temp HOME/config/project; git with signing off via env (GIT_CONFIG_GLOBAL=/dev/null style as the suite
does). Cases: fresh dir (git init, .gitignore, secrets left untracked + listed), repo with tracked changes (committed on
the new branch, user's branch untouched), untracked files listed not committed, continuing run (same branch, run file
kept → CONTINUED), run file mode=worktree + user branch → new run, isolation=worktree (delegates; refuses subfolder
project), symlinked .claude → REFUSED and nothing written, tracked file under .claude/autopilot → REFUSED, live other
session → REFUSED / --takeover → STARTED, stale other session → STARTED, example nonce / short nonce → exit 2,
until in the past → exit 2, flag written last and contains session/nonce/until, run file flag= = last 6, Run-start line
appended, home-directory project → git skipped note, name clash in the same minute → -2 suffix, output ≤ 15 lines.
