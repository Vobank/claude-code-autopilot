// Pure parsers for the autopilot state files. They mirror how scripts/autopilot-stop.sh reads the same files,
// so the panel shows the thresholds and rule exceptions the hook applies. The figures can differ from what
// the hook sees at its next stop: the panel prefers this session's live reading, the hook reads the usage
// file (which the status line and the panel refresh), and both change between a poll and a stop.

export const LANGS = ['en', 'ru', 'zh-CN', 'es', 'pt-BR', 'de', 'fr', 'it', 'ja', 'ko', 'tr', 'pl', 'uk'] as const
export type Lang = (typeof LANGS)[number]
const LANG_ALIASES: Record<string, Lang> = { zh: 'zh-CN', pt: 'pt-BR' }

/** A `lang=` value to a supported code: case-insensitive, `zh` / `pt` aliases, anything else is English. */
export const parseLang = (raw: string): Lang => {
  const v = raw.replace(/\s/g, '').toLowerCase().replace(/_/g, '-')
  return LANGS.find(l => l.toLowerCase() === v) ?? LANG_ALIASES[v] ?? 'en'
}

/** weekStop: the run's usage stop from the user's start command ("until 14% of the limit"), 1-100, else null;
 *  weekStopReset: the weekly reset it ends with (epoch seconds), else null. */
export type Flag = { owner: string; until: number | null; isStopRequested: boolean; weekStop: number | null; weekStopReset: number | null }
/** freeDays: weekdays without the weekly rule, 1 = Mon … 7 = Sun. */
export type Conf = { lim5: number; limw: number; idle: number; freeDays: number[]; lang: Lang }
export type Usage = {
  fivePct: number | null
  fiveReset: number | null
  weekPct: number | null
  weekReset: number | null
}
export type LogView = {
  goal: string | null
  next: string | null
  lastDone: string | null
  readiness: string | null
  /** Items under "Waiting for you": things only the user can do. */
  waiting: number
  /** deliver=pr: the pull request the run ended as (a "PR: <url> (<state>)" line autopilot-deliver.sh writes). */
  pr: string | null
  /** Its state as delivery last saw it: draft or ready; null when the line names none (never guessed). */
  prState: 'draft' | 'ready' | null
}

// A UTF-8 BOM (PowerShell 5.1 writes one) is dropped, as the hook drops it.
const lines = (text: string): string[] => text.replace(/^﻿/, '').replace(/\r/g, '').split('\n')

/** Integer part of a value ("85.5" and "85,5" -> 85), like the hook's `digits` (leading zeros dropped). */
export const intOf = (raw: string): number | null => {
  const digits = (raw.split(/[.,]/)[0] ?? '').replace(/\D/g, '')
  return digits === '' ? null : parseInt(digits.slice(0, 12), 10)
}

export const parseFlag = (text: string): Flag => {
  let owner = ''
  let until: number | null = null
  let isStopRequested = false
  let weekStop: number | null = null
  let weekStopReset: number | null = null
  let isKeyValue = false
  const all = lines(text).slice(0, 64)
  for (const ln of all) {
    if (ln.includes('=')) isKeyValue = true
    if (ln.startsWith('session=') && owner === '') owner = ln.slice(8)
    if (ln.startsWith('until=')) until = intOf(ln.slice(6))
    if (ln.startsWith('stop=')) isStopRequested = true
    if (ln.startsWith('weekstopreset=')) weekStopReset = intOf(ln.slice(14, 30))
    if (ln.startsWith('weekstop=')) { const n = intOf(ln.slice(9, 17)); weekStop = n !== null && n >= 1 && n <= 100 ? n : null }
  }
  if (!isKeyValue) until = intOf(all.join(''))   // legacy v1 flag: empty, or a bare deadline number
  if (!/^[A-Za-z0-9_-]+$/.test(owner)) owner = ''
  return { owner, until, isStopRequested, weekStop, weekStopReset }
}

export const CONF_DEFAULTS: Conf = { lim5: 70, limw: 70, idle: 3, freeDays: [7], lang: 'en' }

export const parseConf = (text: string): Conf => {
  const conf = { ...CONF_DEFAULTS }
  const seen = new Set<string>()
  for (const raw of lines(text)) {
    const ln = raw.split('#')[0] ?? ''
    const eq = ln.indexOf('=')
    if (eq < 0) continue
    const key = ln.slice(0, eq).replace(/\s/g, '')
    const val = ln.slice(eq + 1)
    if (seen.has(key)) continue
    const n = intOf(val)
    if (key === 'five_hour_limit') { if (n !== null) conf.lim5 = n }
    else if (key === 'weekly_limit') { if (n !== null) conf.limw = n }
    else if (key === 'idle_limit') { if (n !== null) conf.idle = n }
    else if (key === 'weekly_free_days') {
      const list = val.replace(/,/g, ' ').trim()
      // Unparseable ("Sat Sun"): keep the default but still count the key as set, as the hook does.
      if (!/[^0-9\s]/.test(list)) conf.freeDays = list === '' ? [] : list.split(/\s+/).map(d => parseInt(d, 10))
    }
    else if (key === 'lang') conf.lang = parseLang(val)
    else continue
    seen.add(key)
  }
  return conf
}

/**
 * Sets `key=value` in autopilot.conf text: rewrites the first line that sets the key (keeping its
 * inline comment), or appends one. Everything else is kept as written.
 */
export const setConf = (text: string, key: string, value: number): string => {
  const out = text === '' ? [] : text.replace(/\r/g, '').split('\n')
  const re = new RegExp(`^(\\s*${key}\\s*=)[^#]*(.*)$`)
  const at = out.findIndex(l => re.test(l))
  if (at >= 0) {
    out[at] = out[at]!.replace(re, (_m, head: string, rest: string) => `${head}${value}${rest ? `  ${rest}` : ''}`)
  } else {
    if (out.length > 0 && out[out.length - 1] === '') out.pop()
    out.push(`${key}=${value}`, '')
  }
  return out.join('\n')
}

export const parseUsage = (text: string): Usage => {
  const u: Usage = { fivePct: null, fiveReset: null, weekPct: null, weekReset: null }
  for (const ln of lines(text)) {
    const eq = ln.indexOf('=')
    if (eq < 0) continue
    const k = ln.slice(0, eq)
    const v = intOf(ln.slice(eq + 1))
    if (k === 'five_pct') u.fivePct = v
    else if (k === 'five_reset') u.fiveReset = v
    else if (k === 'week_pct') u.weekPct = v
    else if (k === 'week_reset') u.weekReset = v
  }
  return u
}

/** One rate-limit window as Claude Code reports it: percent used (one decimal at most), reset in epoch seconds. */
export type LiveWindow = { pct: number; reset: number | null }

/** The status line writes at least once a minute; the panel keeps the same pace. */
export const USAGE_REFRESH_S = 60
/** Usage data older than this is stale: the hook says so in its reason (its `stalemax`), the panel shows it. */
export const USAGE_STALE_S = 900

/** The file's `updated=`: when its figures were last seen, epoch seconds; null when missing or unreadable. */
export const usageUpdated = (text: string): number | null => {
  const ln = lines(text).find(l => l.startsWith('updated='))
  return ln === undefined ? null : intOf(ln.slice(8))
}

/**
 * The autopilot-usage file after a live reading, in the status line's exact format (four keys, then
 * `updated=`), or null when nothing needs writing: same numbers, refreshed less than a minute ago.
 * `updated=` vouches for every figure in the file, so it never gets fresher than a figure the panel did not
 * see: a window the reading lacks keeps the file's values only while they are fresh, and then `updated=`
 * keeps its old time; once stale they are dropped (as the status line drops a window it does not get).
 */
export const usageFileText = (
  old: string,
  live: { five?: LiveWindow; week?: LiveWindow },
  now: number,
): string | null => {
  if (live.five === undefined && live.week === undefined) return null
  const was = new Map<string, string>()
  for (const ln of lines(old)) {
    const eq = ln.indexOf('=')
    if (eq > 0) was.set(ln.slice(0, eq), ln.slice(eq + 1))
  }
  const updated = intOf(was.get('updated') ?? '')
  const isOldFresh = updated !== null && now >= updated && now - updated <= USAGE_STALE_S
  const isUnseenKept = isOldFresh
    && ((live.five === undefined && (was.get('five_pct') ?? '') !== '')
      || (live.week === undefined && (was.get('week_pct') ?? '') !== ''))
  const val = (w: LiveWindow | undefined, key: 'pct' | 'reset', file: string): string =>
    w === undefined ? (isUnseenKept ? (was.get(file) ?? '') : '') : String(w[key] ?? '')
  const body = [
    `five_pct=${val(live.five, 'pct', 'five_pct')}`,
    `five_reset=${val(live.five, 'reset', 'five_reset')}`,
    `week_pct=${val(live.week, 'pct', 'week_pct')}`,
    `week_reset=${val(live.week, 'reset', 'week_reset')}`,
  ].join('\n')
  const stamp = isUnseenKept ? updated! : now
  const oldBody = lines(old).filter(l => l !== '' && !l.startsWith('updated=')).join('\n')
  if (oldBody === body && updated !== null
    && (stamp === updated || (now - updated < USAGE_REFRESH_S && now >= updated))) return null
  return `${body}\nupdated=${stamp}\n`
}

const clip = (s: string, n = 200): string => (s.length > n ? `${s.slice(0, n - 1)}…` : s)
const item = (ln: string): string => clip(ln.replace(/^\s*-\s*\[[ xX]\]\s*/, '').trim())

/**
 * What the log says: goal, next open plan item, newest done item (the first ticked one: the log template lists
 * "Done" newest first), readiness. Headings in EN or RU.
 */
export const parseLog = (text: string): LogView => {
  const view: LogView = { goal: null, next: null, lastDone: null, readiness: null, waiting: 0, pr: null, prState: null }
  let section = ''
  for (const ln of lines(text)) {
    const h = /^#\s+(.*)$/.exec(ln)
    if (h) {
      const t = h[1]!.toLowerCase()
      // Whole words (JS \b is ASCII-only, so the end is checked explicitly): "Планка" is not "План".
      const is = (re: RegExp) => { const m = re.exec(t); return m !== null && !/[\p{L}\p{N}]/u.test(t.charAt(m[0].length)) }
      section = is(/^(goal|цель)/) ? 'goal'
        : is(/^(plan|план)/) ? 'plan'
        : is(/^(done|сделано)/) ? 'done'
        : is(/^(waiting|ждёт|ждет)/) ? 'waiting'
        : 'other'
      continue
    }
    const r = /^(readiness|готовность)\s*:\s*(.+)$/i.exec(ln.trim())
    if (r && view.readiness === null) view.readiness = clip(r[2]!.trim(), 120)
    const p = /^PR:\s*(https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d{1,9})(?:\s+\((draft|ready)\))?(?:\s|$)/.exec(ln.trim())
    if (p) {   // the last one wins: a continued run keeps one PR (a new line when its state changed), a new run adds its own
      view.pr = p[1]!
      const st = p[2]
      view.prState = st === 'draft' || st === 'ready' ? st : null
    }
    if (section === 'goal' && view.goal === null && ln.trim() !== '') view.goal = clip(ln.trim())
    if (section === 'plan' && view.next === null && /^\s*-\s*\[ \]/.test(ln)) view.next = item(ln)
    if (section === 'waiting' && /^\s*-\s+\S/.test(ln)) view.waiting += 1
    if (section === 'done' && view.lastDone === null && /^\s*-\s*\[[xX]\]/.test(ln)) view.lastDone = item(ln)
  }
  return view
}

/** "2 h 05 min" / "2 ч 05 мин" for a span of seconds. */
const UNITS: Record<Lang, [string, string, string]> = {
  en: ['d', 'h', 'min'], ru: ['д', 'ч', 'мин'], 'zh-CN': ['天', '小时', '分钟'], es: ['d', 'h', 'min'],
  'pt-BR': ['d', 'h', 'min'], de: ['T', 'Std', 'Min'], fr: ['j', 'h', 'min'], it: ['g', 'h', 'min'], ja: ['日', '時間', '分'],
  ko: ['일', '시간', '분'], tr: ['g', 'sa', 'dk'], pl: ['d', 'godz.', 'min'], uk: ['д', 'год', 'хв'],
}
export const span = (sec: number, lang: Lang): string => {
  const m = Math.max(0, Math.round(sec / 60))
  const h = Math.floor(m / 60)
  const mm = String(m % 60).padStart(h > 0 ? 2 : 1, '0')
  const [du, hu, mu] = UNITS[lang]
  if (h >= 24) return `${Math.floor(h / 24)} ${du} ${h % 24} ${hu}`
  return h > 0 ? `${h} ${hu} ${mm} ${mu}` : `${mm} ${mu}`
}

// ---- The permissions profile (issue #120), read and written as scripts/autopilot-permit.sh reads and writes it.

export type PermPreset = 'careful' | 'normal' | 'full' | 'off' | 'custom'
export type PermWeb = 'off' | 'list' | 'all'
export type Perm = {
  preset: PermPreset
  edit: boolean
  tests: boolean
  install: boolean
  git: boolean
  shell: boolean
  web: PermWeb
  /** Comma list for web=list; empty = the hook's built-in docs and code hosts. */
  domains: string
  /** Comma list of MCP server names. */
  mcp: string
  outside: 'ask' | 'skip'
}
export const PERM_SWITCHES = ['edit', 'tests', 'install', 'git', 'shell'] as const
export type PermSwitch = (typeof PERM_SWITCHES)[number]

const base = { domains: '', mcp: '' }
export const PERM_PRESETS: Record<'careful' | 'normal' | 'full' | 'off', Perm> = {
  careful: { ...base, preset: 'careful', edit: true, tests: false, install: false, git: false, shell: false, web: 'off', outside: 'ask' },
  normal: { ...base, preset: 'normal', edit: true, tests: true, install: false, git: true, shell: false, web: 'list', outside: 'ask' },
  full: { ...base, preset: 'full', edit: true, tests: true, install: true, git: true, shell: true, web: 'all', outside: 'skip' },
  off: { ...base, preset: 'off', edit: false, tests: false, install: false, git: false, shell: false, web: 'off', outside: 'ask' },
}

/** A root as the profile names it: / only, no doubled or trailing /, /c/ and /cygdrive/c/ as c:/, and a drive-letter
 *  path lowered whole, ASCII only (Windows paths ignore case). The same steps as `normroot` in the hook. */
export const normRoot = (raw: string): string => {
  let r = raw.replace(/\\/g, '/').replace(/\/{2,}/g, '/')
  const cyg = /^\/cygdrive\/([A-Za-z])\//.exec(r)
  if (cyg) r = `${cyg[1]}:${r.slice(11)}`
  else if (/^\/[A-Za-z]\//.test(r)) r = `${r[1]}:${r.slice(2)}`
  if (r.length > 1) r = r.replace(/\/$/, '')
  if (/^[A-Za-z]:/.test(r)) r = r.replace(/[A-Z]/g, c => c.toLowerCase())
  return r
}

/** FNV-1a 32 over the UTF-8 bytes of the text, as 8 hex digits. */
export const fnv1a = (text: string): string => {
  let h = 0x811c9dc5
  for (const b of new TextEncoder().encode(text)) h = Math.imul(h ^ b, 0x01000193) >>> 0
  return h.toString(16).padStart(8, '0')
}

export const permPath = (configDir: string, root: string): string =>
  `${configDir.replace(/\\/g, '/')}/autopilot-permits-${fnv1a(normRoot(root))}.conf`

const onOff = (v: string): boolean | null => (/^(on|yes|true|1)$/.test(v) ? true : /^(off|no|false|0)$/.test(v) ? false : null)

/** The profile for this root, or null when there is none, or it names another root (then the hook ignores it too). */
export const parsePerm = (text: string, root: string): Perm | null => {
  const p: Perm = { ...PERM_PRESETS.careful, preset: 'custom' }
  const seen = new Set<string>()
  let fileRoot = ''
  for (const ln of lines(text).slice(0, 64)) {
    const i = ln.indexOf('=')
    if (i < 0) continue
    const k = ln.slice(0, i)
    const v = ln.slice(i + 1)
    if (seen.has(k)) continue
    seen.add(k)
    if (k === 'root') fileRoot = v
    else if (k === 'preset' && /^(careful|normal|full|off|custom)$/.test(v)) p.preset = v as PermPreset
    else if ((PERM_SWITCHES as readonly string[]).includes(k)) p[k as PermSwitch] = onOff(v) ?? false
    else if (k === 'web') p.web = v === 'list' || v === 'all' ? v : 'off'
    else if (k === 'outside') p.outside = v === 'skip' ? 'skip' : 'ask'
    else if (k === 'domains') p.domains = v
    else if (k === 'mcp') p.mcp = v
  }
  return fileRoot !== '' && normRoot(fileRoot) === normRoot(root) ? p : null
}

const flat = (v: string): string => v.replace(/[\r\n]/g, '')
const yes = (b: boolean): string => (b ? 'on' : 'off')

/** The profile file, in the hook's format and key order. */
export const permText = (p: Perm, root: string): string =>
  [
    "# Autopilot permissions (issue #120). Change them with /autopilot:permissions or the panel's gear.",
    `root=${normRoot(flat(root))}`,
    `preset=${p.preset}`,
    ...PERM_SWITCHES.map(k => `${k}=${yes(p[k])}`),
    `web=${p.web}`,
    `domains=${flat(p.domains)}`,
    `mcp=${flat(p.mcp)}`,
    `outside=${p.outside}`,
    '',
  ].join('\n')

/** Approvals in .claude/autopilot/permits.jsonl (one JSON line each); a cut read gives a lower bound. */
export const countPermits = (text: string): number => text.split('\n').filter(l => l.startsWith('{')).length
