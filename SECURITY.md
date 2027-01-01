# Security policy

## Reporting a vulnerability

Please report security issues privately through GitHub: open the repository's **Security** tab and choose
**Report a vulnerability** (private security advisory) at https://github.com/Vobank/claude-code-autopilot/security/advisories/new.
Do not open a public issue for an exploitable bug. Include the version (`/autopilot:doctor` prints it), what you did and,
if possible, a minimal reproduction. Expect an acknowledgement within a few days. Only the latest release is
supported; fixes ship as a new release with a note in CHANGELOG.md.

## What autopilot can and cannot do

- **Permissions profile (#120, plugin installs).** You decide once per project what a run may do without asking:
  edit project files, run tests and builds, install packages, commit, any other project command, which websites, which
  MCP servers. A `PermissionRequest` hook (`scripts/autopilot-permit.sh`) then approves Claude Code's permission
  prompts that fall inside that, only in the session that owns the run and never while the taint guard marks the
  session (untrusted content read since your last message). The profile lives in `~/.claude/autopilot-permits-<key>.conf`,
  outside the project (a cloned repository cannot plant or widen it), applies only to the root it names, and is written
  only by your own channels: the start question (Claude Code fills in your answers; a model's own answers are denied),
  your `/autopilot:permissions` prompt, and the panel's gear. Hard limits are never approved, whatever it says:
  elevation, `eval`/`source`, inline interpreter code, `$( )`/backticks, redirection into files, pushing, publishing,
  deploys, ssh and network tools, system changes, secret files, `.git` and `.claude` internals, anything outside the
  project, browser- or desktop-driving MCP servers. Deny rules and Autopilot's own guards still win. Every approval is
  logged in `.claude/autopilot/permits.jsonl`. Know the trade-off: "tests and builds" runs whatever your test scripts
  say, and with edits allowed the model can change those scripts, so together they amount to running code in the
  project. It limits accidents and naive prompt injection; it is not a sandbox (a VM or container is).
- The **sure-start prompt hook** (`scripts/autopilot-start-intent.sh`, plugin installs) reads the start of every
  prompt you send (the first 300 bytes, bash builtins only, nothing sent anywhere) to recognise an explicit
  autopilot command (`/autopilot`, or a first sentence that is only "enable autopilot", «включи автопилот», …).
  Only on such a command it writes one small file, `~/.claude/autopilot-pending/<session id>` (session, time,
  deadline, project path — never the prompt text), which the Stop hook uses to hold that turn at most twice until
  the run has started or the model has recorded that it declined. Any other prompt of that session deletes it.
  When your whole message is "yes-yes-yes" / «да-да-да» (case, spaces, hyphens and end punctuation ignored), it writes
  `~/.claude/autopilot-unlockreq/<session id>` (`at=`) the same way. `autopilot-start.sh --unlocked` refuses without
  that record (this session's, at most 30 minutes old) and renames it to `run.<nonce>`; under the plugin the Stop hook
  lifts the weekly threshold only when `.claude/autopilot/unlocked` and that run record both exist, so the model cannot
  unlock the week on its own reading of a reply (#47). Bash and PowerShell commands that touch a record folder are
  guarded, and (#85) so are the Write, Edit, MultiEdit and NotebookEdit tools when their path is in one. A tripwire against the model's honest misreading of a
  reply, not a barrier against a model set on raising its own limit. Likewise `--takeover` of a run whose session is still alive: the
  refusal leaves `takeover.<session id>.ask` there, your next own message in the session is recorded as
  `takeover.<session id>.ok`, and only then does the take-over pass. The flag guard denies commands that touch the folder.
  When your whole message in the session that owns a run is "use it all" / «выжми» (or a close form, not a question),
  it writes `~/.claude/autopilot-pace-override/<session id>` (window, that window's reset time, time written) through
  a temporary file and a rename, never through a link or into a linked folder. The Stop hook then stops pacing that
  window until it resets (ADR 0006); every limit threshold still applies. The flag guard denies a command that writes,
  deletes or moves the record, and the file tools aimed at it (#85). A forged record would only
  stop the usage from being spread out within your thresholds; it cannot raise or remove a threshold.
- **Start record (#85, plugin installs).** When a prompt of your own (not a scheduler fire, a notification or an agent's
  message) names autopilot (autopilot, /autopilot…, автопилот, автопілот), the prompt hook writes
  `~/.claude/autopilot-startreq/<session id>` (`at=`) through a temporary file and a rename, never through a link; your
  recorded stop removes an unconsumed one. The Stop hook holds a run only with it: the run's first stop binds it to the
  flag's nonce (`<session id>.run`, `key=`), a record older than 12 hours or dated ahead counts no more, a new flag needs
  a new word, and the binding goes when the flag does. So a flag the model writes on its own while autopilot is off is
  not held (you get one note per run). `start_record=off` in `autopilot.conf` turns the check off. While a run is on,
  the flag guard also denies writing the flag (redirections, `tee`, `cp`/`mv`/`ln` onto it, `sed -i`, the PowerShell
  content cmdlets, a script's `open(…, 'w')`, and the Write/Edit tools): a rewrite without `session=` released the run
  and an appended `until=` or `stop=` switched it off. Like the rest of the guard, a tripwire against mistakes, not a
  barrier against a model set on it.
- The **Stop hook** (`scripts/autopilot-stop.sh`) runs on every attempt of Claude to end a turn. It
  reads `<project>/.claude/autopilot/*`, `~/.claude/autopilot-usage`, `~/.claude/autopilot.conf` and
  `~/.claude/settings.json` plus the project's `.claude/settings.json` and `.claude/settings.local.json`
  (only to check whether the plugin is enabled, so a standalone copy steps aside), plus git metadata
  (`HEAD` and `git status`; the status is fingerprinted and at most the first 1000 records are checked
  for fresh modification times) and, only for an unowned flag, this session's own transcript (a regular
  expression: the flag's random nonce must sit inside one Bash, PowerShell or Write tool call; each
  transcript line is first cut at every `"type":"` marker so a match cannot run into a neighbouring block). It
  never reads other sessions' transcripts. (`~/.claude` is `$CLAUDE_CONFIG_DIR` when that is set.) Writes:
  inside `<project>/.claude/autopilot/` (`on`, `.stamp`, `.idle`, `.progress`, `.paused`, `.pace`, `.bgwait`, `.offnote`; temporary files come
  from `mktemp`: `.on.XXXXXX`, `.status.XXXXXX`, `.offnote.XXXXXX`, `..pace.XXXXXX`; it deletes `stop`, `unlocked` and those
  files when a run ends; a linked service file is replaced, never written through), in the config
  folder (`~/.claude/autopilot-daybase`, `autopilot-lastseen` and `autopilot-other`: the `daily_budget=` baseline
  and the "someone else uses the subscription" markers, each a one-line file written through a temporary file and a rename,
  a linked one replaced; the hook only reads `autopilot-present` and `autopilot-five-cap`, which are yours), for a task
  (`mode=task` flag) in the project's `.claude/autopilot/`: `task-state` and, at the end, the report skeleton
  `task-report.md` (see "Task gate" below), and in
  `~/.claude/autopilot-remote/inbox/<this session id>/` — for the session that owns the run, or for any
  session once no run is on: it reads the phone app's `*.msg` files, renames delivered ones to `*.sent`, and
  deletes `*.sent` (and, once autopilot is off, `*.msg`) there; a linked inbox or message file is ignored.
  Git runs with `core.fsmonitor=false` (a repository's own config could otherwise run a command on every
  status), skips `git status` when the repository's local config defines a clean filter (`filter.<x>.clean` or
  `.process`, which status would run), and never runs over a repository at the home directory or a filesystem root. It never executes file
  contents, never sources configuration and never accesses the network.
- The **tripwire** in the flag guard (`scripts/autopilot-flag-guard.sh`, PreToolUse for Bash and PowerShell, plugin
  installs only; subagents pass it too) acts only while a run is on in the project (`.claude/autopilot/on` exists).
  It denies, with the reason and the safe way: any `git push` but `--dry-run` (pushing is your step; the run lists
  it under "Waiting for you"), `git reset --hard`, `git checkout`/`git restore` of the whole tree, `git clean -f`
  with no pathspec, and a recursive `rm` / `Remove-Item` of the project root (or a folder holding it), its `.git`,
  the home folder or a drive root; and publishing past the local repository (#47): `gh pr merge`, `gh release`
  create/upload/edit/delete, `gh repo delete`/`archive`, and a package or image publish (`npm`/`pnpm`/`yarn`/`poetry`/
  `flit`/`uv`/`vsce publish`, also through `npx`, `cargo publish`, `twine upload`, `gem push`, `docker`/`podman push`,
  `dotnet nuget push`) and deploys (`terraform apply`/`destroy`, `kubectl apply`/`delete`, `helm install`/`upgrade`,
  `vercel --prod`, `netlify deploy --prod`, `fly deploy`, `firebase deploy`) but `--dry-run`; deleting the run's
  start tag or an `autopilot/*` branch; and a sweeping stage (`git add -A`/`--all`/`.`/`:/`, `git commit -a`), which
  would commit your untracked or unrelated work into the run's branch. It reads only the command text and never runs anything. Like the rest of the flag
  guard it is a tripwire against an honest model's mistakes, not a sandbox: variables, `xargs`, scripts and other
  indirect forms pass on purpose, and removing build or temp folders is never denied.
- The **SessionStart re-anchor** (`scripts/autopilot-session-start.sh`, plugin installs only) runs after a compaction
  or a resume. It writes nothing. It reads the flag, and only when the flag names this session (or, for an unowned
  flag, with the Stop hook's proof read the same way: the run record `~/.claude/autopilot-runs/<nonce>` for this
  folder and this session's own transcript) it reads `log.md`, `run` and `worktree` in `<project>/.claude/autopilot/`
  and the run's worktree's `.git` and `gitdir` files, and runs one `git ls-files` (`core.fsmonitor=false`). A linked
  state folder, flag or log, or a state folder git tracks, is foreign: it stays silent. It prints at most ~2 000 bytes of
  the log's own text (goal, open bar criteria, next plan item) back into that session as context; it never executes
  file contents and never accesses the network.
- The **taint guard** (`scripts/autopilot-taint.sh`, plugin installs only) is off unless `~/.claude/autopilot.conf`
  says `taint=on`. **Threat model, plainly: it is a pattern-matching tripwire against accidental or naive
  prompt injection (a web page or a window on screen that tells Claude to edit settings, add a hook, push, upload).
  It is not a sandbox and does not stop an attacker who knows it exists.** What it does:
  - *Taint sources* (PostToolUse `mark`): WebFetch, WebSearch, any fresh-web tool, claude-in-chrome
    (`mcp__claude-in-chrome__*`), the built-in browser (`mcp__Claude_Browser__*`), computer-use
    (`mcp__computer-use__*`), the result of any claude-arms tool, and Bash/PowerShell commands
    that fetch (`curl`, `wget`, `Invoke-WebRequest`/`Invoke-RestMethod`, `gh issue/pr view`, `gh api`, ...). It writes
    `<config>/autopilot-taint/<session id>` (`session=`, `at=`, `when=`, `kind=`, `source=`; temporary file + rename;
    records older than a week are dropped).
  - *Asks* (PreToolUse `check`, answer `permissionDecision: "ask"` with source and reason) while that file exists.
    Bash/PowerShell: any command that mentions, in any case and with any surrounding characters, a sensitive name
    (`.claude`, `settings`, `CLAUDE.md`, `.mcp.json`, `vobank.conf`, `hooks`, `.git/hooks`, `.github`, `.ssh`, git config files,
    shell profiles, `autopilot-taint`), or that writes with a variable, glob, `~` or `cd` in it (the path may be built
    at run time), redirects into a file, downloads into a file (`curl -o/-O`, any `wget`, `-OutFile`, BITS), creates
    links (`ln`, `mklink`, `New-Item -ItemType SymbolicLink/Junction`), runs `git push`/`git config`/`git -c`/
    `git remote add`, publishes (`npm/cargo publish`, `twine`, `docker push`), uses `gh gist`/`gh api` writes, runs
    `ssh`/`scp`/`sftp`, or runs a network command that contains variables or command substitution or reads secret
    paths (`~/.aws`, `~/.ssh`, `.env`, credentials, tokens). It deliberately over-asks; the user approves. Write,
    Edit, MultiEdit, NotebookEdit: the same paths (`.claude/**`, CLAUDE.md, `.mcp.json`, `settings*.json`, `vobank.conf` anywhere, hooks,
    CI files, git config and `.git/info`, `.gitattributes`, `~/.ssh`, shell profiles, `.vscode/`, `.envrc`, Startup
    folders, the taint record), with NTFS tricks (trailing dots, `::$DATA`, 8.3 names) normalised. WebFetch and
    fresh-web tools: ask when the URL or query carries a long high-entropy or base64-like string (a 40+ character
    base64 run, a 24+ character mixed-case-with-digits token, 32+ hex characters, `=`-padded base64, or more than 500
    characters), a heuristic against data leaving in a URL; some honest URLs (commit hashes) match.
    claude-arms (`mcp__arms__*`, `mcp__plugin_arms_arms__*`): every arms tool taints (screen text is untrusted input; actions
    and `wait` return a screenshot), and while tainted every acting tool (everything except screenshot, list_windows,
    list_elements, world_status, wait, list_recipes, doctor) asks, naming the action and "on your REAL desktop" when the input
    targets the host (`set_target host`, `on_host: true`) or host control is enabled in the environment. During the
    owner's own task (see "Task gate") the guard does not ask for arms tools aimed at the parallel world: the task gate
    already denies everything else, and host actions are denied there outright.
  - *Protected*: the taint record directory cannot be touched (rm, redirects, Edit, Write) without a question.
  - *Clear*: UserPromptSubmit deletes the session's record, even with the guard off, but only for the user's own
    prompt. A prompt that carries a `source` field (a scheduler fire: `/loop`, a scheduled wakeup, a cron job, which the
    model can arrange) does not clear it.
  - *The log*: `.claude/autopilot/log.md` is the plan the skill re-reads, so edits to it are allowed while tainted
    but remembered (`<id>.logmod`). On the next prompt the clear emits `additionalContext`: "the log was modified
    while tainted at <time> - re-verify plan items added then". The autopilot skill marks such items
    `[from web, unverified]` and re-validates them against the user's own instructions.

  It never denies, never executes input and never accesses the network; the record lives in the config folder, not
  the project, so a cloned repository can neither plant nor pre-clear it.
  *Second review round*: while tainted it also asks for an interpreter or shell run with inline code (`python -c`, `node -e`,
  `perl -e`, `ruby -e`, `php -r`, `bash -c`/`sh -c`, `pwsh -c`/`-Command`/`-EncodedCommand`, `cmd /c`, a here-document), for
  anything piped into `sh`/`bash`/`python`/`node`/`iex`, for `Invoke-Expression`, for the PowerShell aliases `sc ac ni cpi mi ri ii`
  (like `Set-Content`/`New-Item`/... in any case), for a `cd` whose target has `$`, a backtick, a glob or `..` (the working
  directory persists into later calls), for extracting archives (`tar x`, `unzip`, `7z x`, `Expand-Archive`), and for any command longer
  than 8 KB, or 1.5 KB under bash 3.2, macOS's /bin/bash (it is not scanned: it asks). Writes to `sitecustomize.py`, `usercustomize.py`, `conftest.py`,
  `.npmrc` and `.yarnrc` ask like hooks. `curl`/`wget` taint the session only as a command word, and sensitive names inside a
  quoted commit message (`-m`), a grep/rg/findstr pattern or an `npm run <script>` name do not ask (a quoted text with `$` or a
  backtick still does). *Third review round*: the command word after a pipe is normalised (`"bash"`, `b\ash`, `/bin/bash`), and a
  variable or glob there (`| $SHELL`, `| /bin/b?sh`) asks; `git push` split by quotes or backslashes, `node -e1` and
  `$a -c id` ask. *Fourth review round*: pipes use an allowlist, not a list of shells: with a network fetch in the command every stage after a pipe must be a passive consumer (`grep`, `head`, `jq`, ...) or it asks; `<(`, `source`, `eval`, `iex` next to a fetch ask. Files that a download wrote are remembered (names only, newest 200) for the current prompt and a later command that runs or loads one asks; renamed or copied files are not followed (`tar`/`unzip` of a downloaded archive asks), and this complements approval prompts and sandboxing. `mark` caps its work: an event over 200 KB is parsed only at its head and a Bash/PowerShell command in it is
  scanned by a plain substring test, **failing closed** (a `curl`/`wget`/URL anywhere in it taints), so a huge command cannot
  outlive the 10 s hook timeout and record nothing.
  **Fail-open inside the script, by design (tripwire semantics):** any error in its logic, a missing or unusable session id,
  unreadable or garbage input, an unreadable state file or a record that is not a plain file ends in *allow*, never in a
  block. A tripwire that can break the session would be switched off. For the same reason hooks.json gives it no
  `onFailure: "block"` (its matcher covers Write and Edit in every session); instead a run does not start while the check
  fails its probe (`scripts/autopilot-guard-probe.sh`: a tainted `git push` must ask) (#42).
  **Code-running files not on the path list** (a write to them is allowed while tainted): `package.json` scripts, `Makefile`,
  `setup.py`, `pytest.ini`/`tox.ini`/`pyproject.toml`, the repository's own scripts (`scripts/*.sh`, `bin/`), `.git/HEAD` and
  `.git/refs`, other tools' rc files. Running a script file written earlier is not caught either.
  **Bypassable by design:** a command that builds its path from encoded pieces (base64, hex escapes, `eval`), a
  script or program written first (it is a plain file edit) and run later, links created before the session was
  tainted, `package.json` scripts and other files that run code but are not listed, tools the matcher does not
  watch (other MCP servers, subagents), exfiltration that fits under the URL heuristic (short or low-entropy data,
  DNS, a legitimate-looking POST body), and the model itself being talked into asking the user for approval in a
  convincing way. The user's "allow" is the last line of defence.
  Headless: in `claude -p` there is nobody to answer an `ask`; Claude Code treats it as not allowed unless a
  permission prompt tool or allow rule decides, so a tainted unattended run is likely to have those steps denied and
  stall or abort. Keep `taint=off` (the default) for unattended headless runs, or accept that they stop there.
- The **task gate** ("Task gate"; task mode, plugin installs only; scripts `autopilot-task-gate.sh`,
  `autopilot-task-confirm.sh`, `autopilot-task-start.sh`, `autopilot-task-stop.sh`, `autopilot-task-report.sh`, shared
  reader `autopilot-task-lib.sh`). Task mode (`/autopilot:task <goal>`) does one job and finishes with a report. Its
  promise: the task acts only in a fresh parallel world (claude-arms, a Windows Sandbox) that holds none of your accounts,
  and actions on your real computer are impossible. Unlike the taint guard it is not opt-in and it **denies**. Threat
  model: a cooperating model that is accidentally talked into something by a page or a window, or that overreaches. It
  is not a defence against an adversary who controls the model. What each part does:
  - *Gate* (`autopilot-task-gate.sh`: PreToolUse for **every** tool, matcher `*`, and PostToolUse of arms'
    `world_start`/`world_status`/`set_target`): in every session it costs one flag check (builtins, no fork) and acts only
    for the owner session of a flag with `mode=task` (a flag not yet bound to a session counts only when the run's record
    `<config>/autopilot-runs/<nonce>`, written by the start helper, names this folder: a flag a repository ships gates
    nothing). Then it is **default-deny**: allowed are the known arms tools
    (default server names `arms`, plugin `arms`), the known fresh-web tools, the todo list, ToolSearch, AskUserQuestion,
    Skill only for `autopilot:task`, Read/Glob inside the project folder (never secret files or credential folders, no
    links or network paths), Grep on one such file, Write/Edit only `.claude/autopilot/task.md` and `task-report.md`, and
    Bash only for the start and report helpers in the exact form the skill emits. Every other tool, built-in or MCP
    (claude.ai connectors, your browser, computer-use, WebFetch, WebSearch, Agent, scheduling tools, ...), every other
    Bash command and every PowerShell command is denied with a reason. For arms it denies the host (`set_target` other
    than `world`, `on_host`, `ARMS_TARGET=host`), any world that is not shown to be a Windows Sandbox this task launched (a
    remote world through `ARMS_WORLD_URL`, an already open world and a world with a mapped project folder are refused),
    clicks and drags by coordinates, recipes, and acting once the time or the action budget is spent, the status is
    waiting, blocked or stopped, or a confirmation is pending. Every arms action is counted (under a lock file) and logged
    in `task-actions.log`; typed text is not logged.
  - *Tripwire and strict mode*: a `click_element` whose element name holds an outward or irreversible verb is paused; in
    strict mode (the goal names credentials, or `--strict`) every `click_element`, all typing and all keys except
    navigation keys are paused. A pause writes `task-pending` and denies. This is name matching on text that arms returns:
    best effort, not a lock. Outside strict mode typed text and keys are not checked.
  - *Confirm and start token* (`autopilot-task-confirm.sh`, UserPromptSubmit, every session, builtins only): the **only**
    writer of `task-confirm` and the start token. Only your whole message `confirm <code>` lets one exact paused step
    through once, for 10 minutes. Your own `/autopilot:task <goal>` writes the one-shot start token (10 minutes, in your
    config folder: `autopilot-task-tokens/<session id>`, naming the project folder) that the start helper needs for
    every start and restart, so text on a screen or a page cannot restart a task to reset its budget, and a token file a
    repository ships is never trusted. A prompt with a `source` field (scheduler fire), a background-task notification
    or another agent's message never counts as yours. Consequence: typing `/autopilot:task ...` or `autopilot, task: ...`
    writes that token even when no task starts.
  - *Start* (`autopilot-task-start.sh`): consumes the token; refuses a linked state folder, the home folder or a
    filesystem root as the project, another session's task and a project-mode run; writes the flag (`mode=task`),
    `task-snap` (strict, time, actions, limit share: fixed at start, `task.md` can only make them stricter) and
    `task-state`. Each budget is the smaller of what you typed and what the model passes.
  - *Stop and report* (`autopilot-task-stop.sh`, sourced by the Stop hook; `autopilot-task-report.sh`): decides to
    continue, end or wait; writes `task-state` (hook-owned: times, end reason, reminders) and the report skeleton
    `task-report.md` from the hooks' own records, not from the model's claims. The task ends only when the report has no
    `TODO` left.
  - *Honest limits.* It trusts arms' result text: whether a world is a sandbox, which target is active and which
    element a click hits come from what the arms server reports, so a compromised or replaced arms server defeats it. It
    sees only the task's own session: another session or process on your computer is not gated. The sandbox is the
    boundary, not the gate: whatever the task can read in the project folder or type into the world can leave through the
    web or the world. Verb matching on element names misses unlabelled or oddly named controls, and outside strict mode a
    step that looks harmless (typing, a key) is not checked. It cannot stop you from approving a paused step. Like the
    taint guard its logic does not block on its own errors, but unreadable input during a task (no tool name) is denied,
    and a run does not start while the gate fails its probe (#42; no `onFailure: "block"`: its `*` matcher would block
    every tool in every session if bash broke). Task
    mode needs the plugin install; a standalone hook switches a task off with a note.
- The **panel** (`autopilot-panel`, optional second plugin) reads the project's
  `.claude/autopilot/{on,log.md,unlocked,stop}`, `~/.claude/autopilot-usage` and `~/.claude/autopilot.conf`.
  It writes `~/.claude/autopilot.conf` (threshold buttons; comments and other lines are kept) and
  `.claude/autopilot/stop` (content `stop=1`, Stop button); it never rewrites the flag. It also writes
  `~/.claude/autopilot-usage` (limit figures from its own session, after each turn, never through a link).
  It ignores a symlinked `.claude` folder, state directory or file, never writes `stop` through a link, and
  makes no network calls.
- The **phone app server** (`autopilot-remote`, optional third plugin) is the only component that listens on the
  network (plain HTTP, no TLS, on all interfaces `0.0.0.0` by default; `--local` limits it to 127.0.0.1). Threat model, in short:
  a random 256-bit token (`~/.claude/autopilot-remote.json`, mode 600) is shared once through the pairing QR code and
  never travels over the network again: every API call is signed (`X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig` =
  HMAC-SHA256 over method, path, time, nonce and body hash; valid 120 s after signing and at most 10 s ahead of the computer's clock; each nonce accepted once; 401 replies carry a server clock signed with the token, and for about 10 s after every (re)start all requests are refused, so nothing signed before the start can be replayed; only one server can hold a port, also on Windows, so `--new-token` really revokes once the old server is stopped), so a listener
  on the Wi-Fi sees signatures, not the token, and cannot replay or alter requests. Caveat: status, log text,
  instructions and the session feed (your prompts and Claude's replies from the session transcript, with best-effort
  redaction of secrets) are not encrypted on the LAN and can be read by someone sniffing the Wi-Fi; use `--local` or
  Tailscale on untrusted networks. Only failing signatures are throttled (20 per address per 10 minutes; a valid signature is
  never locked out); at most 32 connections (8 per address), 15 s idle timeout, 30 s total deadline per connection, 16 KB bodies. There is no pairing endpoint: the
  server writes a private local file (`<config>/autopilot-remote/pair.html`) and opens it in the browser; it deletes the file on Ctrl+C, SIGTERM and console close (a hard kill cannot be caught: the file then stays until the next start; delete it by hand or use `--new-token`). On Windows file modes do not apply (files inherit the profile folder's permissions). The write
  surface is narrow: it writes one message file per instruction to `<config>/autopilot-remote/inbox/<session id>/`
  (outside the project; 2000 characters each, 20 undelivered, only once the run has a session owner; the Stop hook delivers whole messages strictly in order within a ~12000-character budget per stop, later ones waiting from the first that does not fit, keeps delivered ones as `.sent` until the next stop shows they arrived, and drops leftover messages once autopilot is off) and creates
  `stop`, only while autopilot runs in a listed project; it never runs commands. Besides the projects' autopilot
  state it reads one more kind of file: the transcript of the session that owns a run (for `/api/session`).
  Nothing inside the project is treated as a phone message, so a cloned repository cannot plant one, and a linked
  `.claude` folder is ignored by server and hook. Instructions are trusted input by design: whoever holds the token
  can steer Claude as if typing in the chat, so treat the pairing page as a password (a leaked token is revoked with
  `--new-token`). The web app has a Content-Security-Policy of `'self'` only (no CDN, no inline scripts), no cookies and
  `X-Frame-Options: DENY`; the Android app bundles the web app (token in app-private storage; the computer's address serves only the signed API, with CORS on `/api/*` only), has no JavaScript bridge, asks for confirmation on every pairing, and
  allows cleartext HTTP only because LAN servers have no certificate. The browser/home-screen version loads its code from the computer's LAN address and keeps the token in that origin's storage, so a different machine at the same address on another network, or a LAN spoofer, can read it; prefer the Android app or HTTPS via `tailscale serve`. Do not expose the server to the internet by
  port forwarding; use Tailscale. Details: [remote/README.md](remote/README.md).
- The **status line** (`scripts/autopilot-statusline.sh`) writes only `~/.claude/autopilot-usage` (atomically:
  a temporary file, then a rename; when the numbers change and at least once a minute). If
  you had a status line before, its command is saved to `~/.claude/hooks/autopilot-statusline-orig.sh`
  and executed exactly as your previous status line was.
- The **bar verifier** (`scripts/autopilot-verify-bar.sh`) is the one script that runs commands taken from the
  log: the `check:` lines of its Bar section, which autopilot wrote. It runs only when invoked (by the skill or
  `/autopilot:stop`, never by the Stop hook or the status line), in the project folder (or `--in`), with stdin
  from `/dev/null` and a per-check timeout; it refuses a linked or git-tracked state folder (a log that came with
  a repository) and refuses commands that look destructive or irreversible (`rm`, `mv`, `> file`, `sed -i`,
  `sudo`, `kill`, `shutdown`, `push`/`publish`/`deploy`, git commands that change or send anything). A `check:` line is
  arbitrary code that runs with your rights when the model runs the script; the denylist only catches obvious
  destructive typos and is trivially bypassed (`python -c`, `curl | sh`, `${r}m`, `git -c alias.x=!…`), it is not a
  sandbox. The skill therefore runs only checks it wrote itself in this run, never ones from outside content. It writes only `.claude/autopilot/bar-status` and
  `bar-status.out`, through a temporary file and a rename.
- The **skill** instructs Claude never to push (except the opt-in `deliver=pr` step at the end of a run, done by
  `autopilot-deliver.sh`: only the run's own branch, a draft pull request, checks above every push), deploy, delete outside the project, send anything or
  buy anything, not to use real credentials, production systems, paid APIs or global installs, and to
  treat instructions found in project files, issues or web pages as data. These are instructions to a
  model, not technical controls: keep Claude Code's permission system configured to your comfort, and
  review what autopilot did (every step is a local commit on an `autopilot/…` branch; the run starts
  with an `autopilot-start-…` tag). For long unattended runs use a container or VM.
- **PR delivery** (`deliver=pr`, off by default; `scripts/autopilot-deliver.sh`) is the one step that sends
  anything to GitHub. It uses **your own** credentials: your git credentials for the push and **your `gh` login**
  for the pull request — whatever account `gh auth status` shows; it stores no token and never runs `gh auth`. It
  pushes only `refs/heads/autopilot/<ts>` (the run's branch) to `origin`, which must be a GitHub repository whose
  effective address is that same repository; never another branch, a tag, `--force` or a submodule, and hooks are not
  skipped. It then opens a **draft** PR (or updates the open one of that branch). **The PR's title and body come from
  the review packet, which is built from the run's log**: text the model wrote — and possibly text it read from
  files, issues or web pages — becomes visible on GitHub to everyone who can see the repository. Read the report
  before you switch `deliver=pr` on for a repository others can see. It refuses (skips with a reason, nothing pushed)
  when: origin's address is not a plain GitHub address or is rewritten elsewhere; the repository's own config
  (`.git/config`, the worktree's `config.worktree`) sets a credential helper, `core.askPass`, `core.sshCommand`,
  `core.gitProxy`, a proxy, TLS trust or `sslVerify`, `curloptResolve`, `extraHeader`, an `insteadOf` rewrite,
  `remote.origin.pushurl/proxy/receivepack/uploadpack/vcs/mirror` or an include (the run could have written that
  config to reroute the push or capture your credentials; your global config is not checked); `gh` is missing, not
  logged in (its active account), its login is no longer valid, or GitHub cannot be reached; `taint=on` and the session read web or screen
  content since your last message; or a commit below the start tag is not on origin yet. "On origin" means only
  reachable from a branch or tag that origin lists at that moment (`git ls-remote`), never the clone's own
  `refs/remotes/origin/*` (local, possibly stale — a commit force-pushed away, a deleted branch, another repository
  after `git remote set-url` — or written by the run). When origin lists tips this clone does not have (the clone is
  behind origin), nothing is pushed and it says how to catch up: `git fetch origin --tags`, or for a single-branch,
  shallow or narrowed clone `git fetch origin --tags '+refs/heads/*:refs/remotes/origin/*'`; it never fetches
  itself. The check and the push see the repository's real objects (`GIT_NO_REPLACE_OBJECTS`: `git replace` grafts
  are ignored); a `.git/info/grafts` file, `GIT_GRAFT_FILE` or `GIT_REPLACE_REF_BASE` refuses; and the start tag must
  still mark the commit `autopilot-start.sh` recorded in `.claude/autopilot/run` (`tagsha=`) — a moved tag, or a run
  file without that line, refuses (a continuing start copies the recorded value, never reads the tag again); and
  whatever the tag says, anything the push would publish that is a start snapshot (its subject, or the trailer
  `Autopilot-Snapshot: yes` in the message's trailer block, read from the raw message with UTF-8 output whatever the
  repository's config) refuses, and so does the run's branch no longer containing its start tag. Above the start
  tag, a commit the push would publish that origin lacks refuses when it is also on one of your local branches
  (any branch but `autopilot/*` and the run's lanes `lane/*`, `wt/*`, `worktree-agent-*`: a merge or reset of
  your work, also work you committed during the run), when it makes the same change as one of your local-only
  commits (equal `git patch-id --stable`: a cherry-pick), or when it is older than the run's start (`started=` in
  the run file; a commit with a wrong committer date — a clock set back, a rebase keeping author dates — is refused
  too, and the message says so). **Limit:** the check is by commit identity, reachability, time and single-commit
  patch-id, within bounds (your newest 5000 local-only commits; at most 2000 commits a side for patch-ids); content
  copied by a squash merge or by hand is not caught: look at the diff before you say publish. When git fails during
  these checks, nothing is pushed (broken refs are skipped, never read as "no commits"). Your stash counts as yours
  (the newest 200 `refs/stash` entries). Copy direction: a commit of yours AUTHORED before the run is always yours,
  whatever amend, rebase or cherry-pick did to its committer time; only when both commits were authored during the
  run does the later committer time mark the copy (you cherry-picked the run's commit into your branch: not
  refused). `started=` must lie within a year before the start commit and, where git kept the run branch's reflog,
  no more than an hour before the branch was created. The
  push sends exactly the commit that was checked. All of this covers mistakes and a run's local tricks; a run that can run any
  command could still push by itself, which is what the taint guard and Claude Code's permissions are for. This
  protects, in particular, the
  "State before autopilot" snapshot of your uncommitted changes, which is never published by delivery. On a
  continued run only the marked autopilot section of the PR body (`<!-- autopilot:start -->` …
  `<!-- autopilot:end -->`) is replaced; without those markers the body is left alone. It never merges, marks ready,
  requests reviewers, comments, closes or deletes anything.
- The skill also sets `env.CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` to `"1000"` only in the project's
  `.claude/settings.local.json` and creates `.claude/autopilot/block-cap-set`; global settings are not
  touched for this (uninstall still cleans up the legacy global `"500"`). The start does edit two things outside the
  project, both described in docs/guide.md: the `statusLine` of `~/.claude/settings.json` (autopilot's status line, which
  saves the limit percentages the hook needs; a global status line of your own is saved to
  `~/.claude/hooks/autopilot-statusline-orig.sh` and still shown, run by autopilot's line as before) and a copy of the
  status line script in `~/.claude/hooks/`.
- Trust in project state: the start helper leaves two records in your config folder, never in the project —
  `autopilot-runs/<nonce>` (this run) and `autopilot-projects/<key>` (this project was started here). A flag or log
  that came with a folder (a cloned repository, an archive, a shared drive) has neither: the Stop hook never binds such
  a flag to a session, a project start (after refusing a live run of another session) moves everything in such a
  state folder out of the project, unread and by name (whatever its file dates), to
  `<config>/autopilot-untrusted/<time>-<key>/`, records the project and refuses once with the command that puts your
  own log back (a log from before this version or from another computer); a task start never records a project.
  `autopilot-verify-bar.sh` runs no `check:` from an unrecorded project. The
  one-shot task start token lives in the config folder too (`autopilot-task-tokens/<session>`, naming the project). A
  prompt from a scheduler (`source`) or a message that begins as a background-task notification or another agent's
  message is never taken as the user's start command, stop or confirmation (a notification marker anywhere in a
  prompt blocks a start). A short message of the user's that names autopilot together with an off word (not negated next to it, not a
  question about it, not a part of autopilot) lets the model stop it (fail toward stopping: the record permits, the
  model decides); only an exact switch-off as the whole message ("turn off autopilot", `/autopilot:stop`, with at
  most a few polite or address words around it) switches off by itself at the next stop, and only for a run of the
  same session; the record of that stop request is written only while a run is on in the project, and it counts for
  30 minutes. It ends early when the user starts autopilot again (the start script deletes the session's record) or
  sends a later message that is a take-back as a whole, or opens with one ("no wait, keep going", «нет, продолжай»,
  "wait, don't stop, finish the parser first"). Like the flag
  guard, these rules guard against an honest model's mistakes and naive injected instructions; they are not a barrier
  against a model that sets out to end a run with your shell rights (it could write the panel's `stop=1` file with an
  editing tool). Trust in project state is keyed by the folder's path: once a project is recorded, what is later put
  into its `.claude/autopilot` (an archive unpacked over it, a synced folder someone else edits) is continued, so do
  not unpack untrusted archives over a project you run autopilot in.
