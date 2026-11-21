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
3. **Session id in the flag** — the skill writes `session=${CLAUDE_SESSION_ID}` (substituted by Claude
   Code inside skill bodies); the hook compares it with `session_id` from its stdin. If the flag has
   no owner, the first session that tries to stop claims it.

## Decision
Option 3: exact, O(1), no transcript parsing. The claim fallback covers hosts where substitution does
not happen.

## Consequences
The flag becomes `key=value` lines; v1 flags (empty or a bare deadline) still parse. Sessions that do
not own the flag are released without touching any state. A second autopilot in the same folder is
refused by the skill rather than silently sharing state.

Hardening: a blank or placeholder owner (anything but `[A-Za-z0-9_-]`) counts as no owner. Claims are
atomic: the claimer takes a `.claim.lock` directory (`mkdir`, a lock older than a minute is broken),
rewrites the flag through a temp file and renames it, never appends; a session that loses the race
stays out of the way. A dead owner is taken over: if the owner's transcript
(`<transcripts dir>/<id>.jsonl`, next to the caller's own `transcript_path`) has not been modified for
`stale_minutes` (default 30, 0 disables takeover), the next session that tries to stop claims the run.
A missing owner transcript is **not** taken over: absence of evidence is not death, so safety wins
over continuity.
