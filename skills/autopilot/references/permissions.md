# Permissions profile: decided once per project, then the run stops asking

The user grants Autopilot capabilities once per project. A `PermissionRequest` hook then approves every permission
prompt that falls inside them, so the run keeps working while the user is away. Issue #120.

## At the start (plugin install)

Right after `STARTED` / `CONTINUED`, run:

`bash "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-permit.sh" show '<project root>'`

- **`permissions: none`**, and the user can answer (an interactive session, not `-p` or a scheduled run): ask **once**,
  with the AskUserQuestion tool, exactly these three questions. Copy the question texts and labels verbatim: a hook
  reads the user's answers by them. Never fill in `answers` yourself (a hook denies it), never ask again later.

  ```json
  {"questions": [
    {"question": "Autopilot permissions: what may it do in this project without asking you?", "header": "Allowed", "multiSelect": true,
     "options": [
       {"label": "Edit project files", "description": "Create and change files in this project (never .git, .claude or secrets)"},
       {"label": "Run tests and builds", "description": "Known test, lint and build commands: npm test, pytest, cargo test, make test, ..."},
       {"label": "Install packages", "description": "Project-local installs (npm i, pip install, ...), never global ones"},
       {"label": "Commit to git", "description": "git add <files> and git commit; pushing stays your step"}]},
    {"question": "Autopilot permissions: which websites may it open without asking?", "header": "Websites", "multiSelect": false,
     "options": [
       {"label": "None", "description": "Ask before every website"},
       {"label": "Docs and code hosts", "description": "GitHub, documentation sites, package registries"},
       {"label": "All websites", "description": "Any public site (pages can carry hostile instructions)"}]},
    {"question": "Autopilot permissions: when it needs something you did not allow?", "header": "Otherwise", "multiSelect": false,
     "options": [
       {"label": "Ask me", "description": "Claude Code asks you, as it does today"},
       {"label": "Skip it and note it", "description": "Refused; noted under Waiting for you; the work goes on"}]}
  ]}
  ```

  A line starting `[autopilot permissions]` confirms what was saved. If the user dismisses the questions, go on:
  Claude Code asks per command, as before.
- **`permissions: …`**: one line of it goes into the start message ("Permissions: …"). Do not ask.
- The user changes the profile any time with `/autopilot:permissions careful|normal|full|off` (or `key=value`), or with
  the gear in the Autopilot panel.

## During the run

- Inside the profile Claude Code no longer asks. Outside it, it either asks the user, or (the user chose "Skip it and
  note it") refuses with a message: put the need under "Waiting for you" and go on with other items. **Never route
  around a refusal** (another command, a script, a different tool doing the same thing).
- Never write the profile file (`<config>/autopilot-permits-*.conf`) or `.claude/autopilot/permits.jsonl` yourself, by
  any tool. Only the user's own channels write the profile.
- Every approval is logged in `.claude/autopilot/permits.jsonl`. In the handover, say how many approvals it holds and
  which capabilities they used.
- After reading untrusted content (web pages, issues, screenshots) with `taint=on`, nothing is approved automatically
  until the user's next message.
