/** One reading of the autopilot state files, taken by the panel's poll. */
export type Snapshot = {
  /** `.claude/autopilot/on` exists in the project. */
  isOn: boolean
  /** The flag's `session=` owner; empty when unowned. */
  owner: string
  /** The owner is this session. */
  isMine: boolean
  /** Deadline from `until=`, epoch seconds; null without one. */
  until: number | null
  /** Stop was pressed: the flag carries `stop=1` until the hook acts on it. */
  isStopRequested: boolean
  fivePct: number | null
  /** Epoch seconds. */
  fiveReset: number | null
  weekPct: number | null
  weekReset: number | null
  /** A limit figure shown comes from the usage file (no live reading for it) and that file is stale. */
  isUsageStale: boolean
  /** Minutes since the usage file was last refreshed, when stale; null when fresh or of unknown age. */
  usageAgeMin: number | null
  /** When stale and only one window's figure comes from the file: which one (the other is live). */
  usageStaleOnly: 'five' | 'week' | null
  /** Thresholds from autopilot.conf (defaults when unset). */
  lim5: number
  limw: number
  idle: number
  freeDays: number[]
  /** Why the weekly rule does not apply right now; null when it does (as the hook decides). */
  weeklyOff: 'free-day' | 'resets-soon' | 'unlocked' | null
  /** The config file exists but cannot be read safely: threshold buttons are disabled. */
  isConfLocked: boolean
  /** The permissions profile for this project root (issue #120); null when there is none (Claude Code asks as usual). */
  perm: {
    preset: 'careful' | 'normal' | 'full' | 'off' | 'custom'
    edit: boolean
    tests: boolean
    install: boolean
    git: boolean
    shell: boolean
    web: 'off' | 'list' | 'all'
    /** Comma list for web=list; empty = the hook's built-in docs and code hosts. */
    domains: string
    /** Comma list of MCP server names. */
    mcp: string
    outside: 'ask' | 'skip'
  } | null
  /** The profile path holds a link or something else than a regular file: the panel never writes it. */
  isPermLocked: boolean
  /** Approvals logged in .claude/autopilot/permits.jsonl for this project (a lower bound past the read cap). */
  permApproved: number
  lang: 'en' | 'ru' | 'zh-CN' | 'es' | 'pt-BR' | 'de' | 'fr' | 'it' | 'ja' | 'ko' | 'tr' | 'pl' | 'uk'
  goal: string | null
  /** The first open plan item: what the run works on next. */
  next: string | null
  /** The newest done item. */
  lastDone: string | null
  /** The log's readiness line. */
  readiness: string | null
  /** Items under "Waiting for you" in the log. */
  waiting: number
  /** deliver=pr: the pull request the run ended as (the log's "PR: <url> (<state>)" line), or null. */
  pr: string | null
  /** Its state as delivery last saw it ('draft' or 'ready'), or null when the line names none. */
  prState: 'draft' | 'ready' | null
  /** Minutes since the log last changed; null without a log. */
  logAgeMin: number | null
  /** Epoch seconds of this reading. */
  at: number
}

declare module 'claude-code' {
  interface PluginState {
    'autopilot-panel': { snap: Shaped<Snapshot | null> }
  }
}
