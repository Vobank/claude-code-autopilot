# One profile for the Vobank family (`vobank.conf`) — design

Status: design 26.11.2026; v1 implemented 03.12.2026 in fresh-web (49a1b5c) and arms (22abc4b) with a shared,
byte-identical loader, and listed by `/autopilot:doctor --family`. Not yet: autopilot reading `[autopilot]` (its
settings stay in `autopilot.conf`), strict review rounds beyond the first (one opus review and two verification rounds done 04.12). Instead of
`install --profile` (the installer only ever runs `claude plugin` commands, a tested promise) the template ships as
`docs/vobank.conf.example`.

## Problem

An unattended setup is spread over ~60 environment variables in three products
(`FRESH_WEB_*` 22, `ARMS_*` 31, `AUTOPILOT_*` 7, plus `autopilot.conf`). They have to be put into `.mcp.json`
`env` blocks or the user's shell profile, differ per OS, and nothing shows the effective result in one place.
A reviewer of the family (25.11, idea #3) called this the main gap between "five strong products" and "a family".

## Decision

1. **One file**: `~/.claude/vobank.conf` (with `CLAUDE_CONFIG_DIR` set: `$CLAUDE_CONFIG_DIR/vobank.conf`).
   INI, UTF-8, `#`/`;` comments, one section per product: `[autopilot]`, `[fresh-web]`, `[arms]`.
   Keys are the environment variable names without the prefix, lower case: `FRESH_WEB_REGION` → `[fresh-web] region`.
   `autopilot.conf` keeps working; `[autopilot]` keys mirror it (autopilot.conf wins when both set a key, so
   nobody's existing setup changes).
2. **Precedence**: environment variable > `vobank.conf` > built-in default. An env var in `.mcp.json` still wins,
   so the file can never silently override what a user set explicitly.
3. **No project-level file** in v1. A cloned repository must not be able to loosen safety (allow host, private
   networks, secrets, taint off). If a project file comes later, it may only tighten.
4. **Safety-weakening keys** (`arms allow_host`, `allow_host_shell`, `allow_secrets`, `world_allow_public`;
   `fresh-web allow_private`; anything that turns autopilot's taint guard off) are honoured from the file, but:
   - on POSIX the file must belong to the user and not be group/world-writable, otherwise these keys are ignored
     with a warning (the rest still applies);
   - every product prints them in its doctor as WEAKENED, with the source (`vobank.conf:12` or `env`).
5. **Unknown keys and bad values**: warning in doctor, ignored at runtime (never a crash, never a fallback to a
   *less* safe value). A typo in a safety key keeps the safe default.
6. **One view**: `/autopilot:doctor --family` (and each product's own doctor) prints the effective configuration
   per product: key, value, source. `/autopilot:try` links to it.
7. **Parsing**: Python products use `configparser` (stdlib, `interpolation=None`); autopilot's bash scripts reuse
   the line parser that already reads `autopilot.conf` (bounded line length and count, no `eval`, no sourcing).

## Not in v1 (on purpose)

- Presets (`preset = unattended`): tempting, but they change several safety defaults at once from a single word.
  Revisit once the explicit keys are in use.
- Secrets in the file (API keys for Brave/Tavily, the world token): stay in env vars or the existing token file;
  the doctor flags a key that looks like a secret in `vobank.conf`.
- Windows ACL checks (the POSIX ownership rule has no cheap stdlib equivalent; documented as a limit).

## Work items

1. Small shared loader per language (Python: `vobank_conf.py` copied into fresh-web and arms with an identical
   test file — no cross-package dependency; bash: a function in `autopilot-lib`).
2. Each product: read the section once at start, map keys → the existing env-var names, apply precedence.
3. Doctors: effective-config table, WEAKENED lines, unknown keys.
4. Tests: precedence, unknown keys, bad values keep the safe default, unsafe file permissions, CRLF/BOM,
   huge file (bounded), `CLAUDE_CONFIG_DIR`.
5. Docs: one "Configuration" page in the autopilot README linking each product's key list; installer may write a
   commented template (`install --profile`).
6. Strict review until two rounds are nits only.
