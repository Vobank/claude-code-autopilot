---
name: permissions
description: Show or change what autopilot may do in this project without asking - presets careful, normal, full, off, or key=value switches.
disable-model-invocation: true
---

# Autopilot permissions

Answer in the user's language. A prompt hook (`scripts/autopilot-permit.sh prompt`) has already applied the user's
command before you read this; its line starting `[autopilot permissions]` says what is set now, or why nothing changed.
Never write the profile file yourself: only the user's command, the start question and the panel's gear write it.

1. Show the result as a short list: edit project files, tests and builds, install packages, git commits, any other
   command, websites, MCP servers, and what happens to anything else (ask the user, or skip it and note it).
2. If nothing changed, say how to change it, with examples:
   - `/autopilot:permissions careful`: only edits; everything else asks.
   - `/autopilot:permissions normal`: edits, tests and builds, git commits, docs and code hosts.
   - `/autopilot:permissions full`: everything except the hard limits; anything else is skipped and noted.
   - `/autopilot:permissions off`: no automatic approvals at all.
   - `key=value`: `edit`, `tests`, `install`, `git`, `shell` = `on|off`; `web=off|list|all`; `domains=a.com,*.b.org`;
     `mcp=server,...`; `outside=ask|skip`.
   - The gear in the Autopilot panel (`/autopilot-panel`) changes the same switches.
3. One line on the hard limits: whatever the profile says, Autopilot never gets automatic approval for elevation
   (sudo), pushing or publishing, deploys, system changes, secrets, `.git` and `.claude` internals, inline code or
   anything outside the project.
