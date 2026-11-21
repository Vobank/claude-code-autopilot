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
  fivePct: number | null
  /** Epoch seconds. */
  fiveReset: number | null
  weekPct: number | null
  weekReset: number | null
  /** Thresholds from autopilot.conf (defaults when unset). */
  lim5: number
  limw: number
  idle: number
  lang: 'en' | 'ru'
  goal: string | null
  /** The first open plan item: what the run works on next. */
  next: string | null
  /** The newest done item. */
  lastDone: string | null
  /** The log's readiness line. */
  readiness: string | null
  /** Items under "Waiting for you" in the log. */
  waiting: number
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
