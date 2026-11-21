# 0003. Bind a run to the session that started it

Status: accepted · Date: 2026-11-21

## Context
The hook is registered globally and state is per project folder. In v1 every session opened in that
folder was held by the hook — a second terminal could not finish a simple question, and two runs
shared one spin counter.

## Options
1. **Document "one session per folder"** (v1). Cons: users hit it anyway; silent misbehaviour.
2. **Token in the transcript** — write a random token into the flag and look for it in
   `transcript_path`. Cons: grepping a transcript of tens of megabytes on every stop; the token must
   reach the transcript via tool output.
3. **Session id in the flag** — the skill writes `session=<id>`, taking the id from
   `$CLAUDE_CODE_SESSION_ID` in the Bash tool or from `${CLAUDE_SESSION_ID}` (substituted by Claude Code
   inside skill bodies, though not for skills uploaded to claude.ai); the hook compares it with `session_id` from its stdin. If the flag has
   an owner that is not this session, the hook releases untouched. If it has no valid owner, the hook
   binds only a session whose own transcript contains the flag's random `nonce=` value — the skill writes it literally in the command that creates the flag, so only the creating session has it (autopilot's own skill text mentions the flag path, which is why the path itself is not evidence); others are released.

## Decision
Option 3: exact and O(1). For hosts where substitution does not happen, a narrow fallback greps this
session's own transcript for the flag's nonce, and only while the flag has no owner.

## Consequences
The flag becomes `key=value` lines; v1 flags (empty or a bare deadline) still parse, but are held only for stops without a session id. Sessions that do
not own the flag are released without touching any state. A second autopilot in the same folder is
refused by the skill rather than silently sharing state.

Hardening: a blank or placeholder owner (anything but `[A-Za-z0-9_-]`) counts as no owner. Claims are
atomic: the claimer takes a `.claim.lock` directory (`mkdir`, a lock older than a minute is broken),
re-reads and re-validates the flag (aborts if it was deleted meanwhile or got another owner), rewrites
it through a temp file and renames it, never appends; a session that loses the race stays out of the
way. The hook never takes over a run and never pulls an unrelated session in: a flag owned by another
session is released untouched even if that owner looks dead. Takeover of a stale run happens only in
the skill, on an explicit "enable autopilot": if the owner's transcript has been silent for
`stale_minutes` (autopilot.conf, default 30, 0 = never), the new session rewrites the flag.
