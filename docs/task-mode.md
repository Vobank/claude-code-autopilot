# Task mode: what is promised and how the gate enforces it

The full policy of task mode (`/autopilot:task`), moved out of the [guide](guide.md#tasks-let-autopilot-do-a-job-for-you).

**What is promised (P1).** During a task Claude acts **only in a fresh parallel world that has none of your accounts
or logins**, and actions on your real computer are impossible. The task gate enforces this for the task's session while
the task runs:

- **Tools (default deny):** the gate sees every tool call of the task's session. Allowed: the arms tools, fresh-web
  (reading the web; known tool names only), the todo list, ToolSearch, AskUserQuestion (it only asks you in the chat),
  Skill only for the task skill itself (other skills can run commands when they load), plus the reading, file and shell
  rules below. Everything else is refused: every other MCP tool (claude.ai
  connectors such as Gmail, Slack or Docs, your own browser, computer-use, any other server), WebFetch, WebSearch,
  subagents (Agent), Monitor, SendMessage, PushNotification, NotebookEdit, Artifact, the worktree, plan-mode and
  scheduling tools, and any tool not on the list.
- **Reading:** Read and Glob only inside the project folder, never secret files (`.env*`, keys, `id_*`, `.netrc`,
  `credentials*`, `*.tfstate`, `.mcp.json`, `.claude/*.json`, `*.db`, `*.sqlite`, ...) or credential folders (`.ssh`,
  `.aws`, `.gnupg`, `.config`, `.git`, ...), no links, no network paths (`//host`, `\\host`, `file:`; refused before any
  file access); Grep one such file. Whatever a task can read may leave through the web or the world; a task can read only the project
  folder minus secret files.
- **Files:** Write/Edit only `.claude/autopilot/task.md` and `.claude/autopilot/task-report.md`.
- **Shell: off.** Bash runs only the two task helpers (start, report) in the exact form the skill writes; any other
  command and all PowerShell are refused.
- **arms:** only its known tools; `set_target` to anything but `world`, `on_host`, a host-pointing environment and
  `world_start` with any arguments (`project` or others) are refused; acting is refused until a `world_start` result in
  this task shows a running Windows Sandbox world **this task launched**, and again after any result shows the host or
  after `world_stop`; acting goes only through the arms server that started the world. A world that was already open
  (kept from an earlier task, perhaps with your sign-ins, or opened by hand or by another session) does not count: each
  task starts with `world_stop`, then `world_start`. A remote world (`ARMS_WORLD_URL`: a VM, another PC or a Linux
  container, where `world_stop` only disconnects and the machine keeps its sign-ins) and a world with a project folder
  mapped (`ARMS_WORLD_PROJECT`) are refused in task mode. Clicks and drags by coordinates are refused, and
  `click_element` must name its element exactly (`id` or `index` with `expected_name`, which arms checks); recipes are
  off.
- **Budgets:** time, actions and the limit share are fixed when the task starts (`task.md` can only lower them); the
  gate refuses acting once the time or the actions are spent. A task starts or restarts only after **your own**
  message `/autopilot:task <goal>` (the prompt hook writes a one-shot start token in your config folder,
  `autopilot-task-tokens/<session id>`, which the start helper needs), never because of text on a screen or page. The token also records what you typed (strict mode from
  your words or `--strict`, and `--time`, `--steps-max`, `--budget`, else the defaults): the task gets at most that.

On top of that sits a best-effort tripwire, not a lock: a `click_element` on an element whose *name* holds an outward
or irreversible verb (send, submit, reply, share, buy, pay, delete, post, confirm, sign up, install and more, also in
German, French, Spanish, Portuguese, Italian, Polish, Russian and Ukrainian) is paused. With `--strict`, or when the goal text hands over sign-in
details (password, passwd, passphrase, login/logon, token, credential, secret (anywhere in a word); the whole words log in, sign in, signin, pass, pwd, pin, api key, apikey, 2fa, mfa, otp, totp, one-time code, auth code, "code" next to a 4+ digit number; and the same words in Russian), it runs in **strict mode**: every `click_element`, all typing and every key except navigation (arrows, Home/End,
PageUp/PageDown, Esc, Tab) is paused. Outside strict mode keys and typed text are **not** checked: typing a search and
pressing Enter is ordinary. A pause stops the step, shows what it was (the element name or the keys; typed text only by
length) and a code; only **your own message** `confirm <code>` lets that one step through (once, 10 minutes, the
identical input). The confirmation is written by a UserPromptSubmit hook from a message in the task's own session; a
prompt that carries a `source` (a scheduler fire) never counts. A pause does not end the task: it waits
(`status=waiting`), the flag and the gate stay. Every arms action is counted and logged in
`.claude/autopilot/task-actions.log` (typed text is not logged). The taint guard is unchanged. Honest limit: these
checks stop accidents and injected steps of a cooperating model, not a determined adversary; the world, which holds
none of your identity, is the boundary. Task mode needs the plugin install (a standalone hook switches a task off with a
note).

A task also honours the usual limits of the Stop hook: the 5-hour and weekly thresholds, `daily_budget` and the thresholds
of the `schedule=` rule that is active. `/autopilot:status` and `/autopilot:stop` handle a task too: status shows it,
stop ends it and builds the report. A task that is paused or waiting for you counts as alive (it is not treated as
finished or abandoned until you answer or 12 hours pass).

The task ends by itself when its checklist (`.claude/autopilot/task.md`) is done, the time, action, limit or the usual
5-hour/weekly budget is spent, nothing changes for several stops, or you switch it off. The hook then writes a report skeleton
`.claude/autopilot/task-report.md` from its own records (end state, times, action counts), Claude fills in the narrative
(result, what was done, findings with screenshot paths, what it could not do, next steps), and the task finishes only when no
`TODO` is left. `scripts/autopilot-task-report.sh` builds the skeleton. Claude closes the world with `world_stop` (always
allowed) unless you asked to keep it for questions; if the gate allowed a `world_start` after the last `world_stop`,
the hook reminds it once. A kept world is never reused by the next task.
