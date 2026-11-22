import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Snapshot } from '../types'
import { CONF_DEFAULTS, USAGE_STALE_S, parseConf, parseFlag, parseLog, parseUsage, setConf, span, usageFileText, usageUpdated } from './parse'

const PANE = 'autopilot'
const POLL_MS = 5000
const READ_CAP = 65536   // bytes read from a project file: the hook reads less than this
// Change the tag when Snapshot's fields change: values an older version stored outlive a reload.
const snap = atom({ plugin: 'autopilot-panel', key: 'snap' } as const, null, { shape: 'snap-4' })

const T = {
  en: {
    title: 'Autopilot', on: 'ON', mine: 'this session', other: 'another session', unowned: 'starting',
    off: 'OFF', offHint: 'Say "enable autopilot" in the chat to start a run here.',
    deadline: 'Deadline', left: 'left', noDeadline: 'no deadline', expired: 'passed',
    goal: 'Goal', next: 'Working on', last: 'Last done', ready: 'Readiness',
    logAge: 'Log updated', ago: 'ago', noLog: 'No autopilot log in this project yet.',
    limits: 'Subscription limits', five: '5-hour', week: 'Weekly', resets: 'resets in', noData: 'no data yet',
    usageStale: 'These figures come from the usage file, last refreshed', usageStaleEnd: 'ago: they may be out of date and a threshold may already be crossed.',
    usageUnknown: 'These figures come from the usage file, of unknown age: they may be out of date.',
    stopsAt: 'stops at', freeDay: 'rule off today', resetsSoon: 'rule off: resets within a day', unlocked: 'unlocked for this run',
    thresholds: 'Thresholds', idle: 'Stops without progress', disabled: 'off',
    confLocked: 'autopilot.conf cannot be read safely, so the buttons are off. Edit it by hand.',
    stop: 'Stop autopilot', stopping: 'Stopping: autopilot finishes the current step, commits and gives a summary.',
    stopFailed: 'Could not ask autopilot to stop. Say "stop" in the chat.',
    opened: 'Autopilot panel opened.',
    waiting: 'Waiting for you', stoppedNote: 'Autopilot stopped', waitingNote: 'Autopilot needs you: a new item under "Waiting for you"',
  },
  ru: {
    title: 'Автопилот', on: 'ВКЛЮЧЁН', mine: 'эта сессия', other: 'другая сессия', unowned: 'запускается',
    off: 'ВЫКЛЮЧЕН', offHint: 'Скажи в чате «включи автопилот», чтобы запустить его здесь.',
    deadline: 'Срок', left: 'осталось', noDeadline: 'без срока', expired: 'истёк',
    goal: 'Цель', next: 'Сейчас делает', last: 'Последнее сделанное', ready: 'Готовность',
    logAge: 'Журнал обновлён', ago: 'назад', noLog: 'В этом проекте ещё нет журнала автопилота.',
    limits: 'Лимиты подписки', five: '5 часов', week: 'Неделя', resets: 'сброс через', noData: 'данных пока нет',
    usageStale: 'Эти цифры из файла лимитов, обновлённого', usageStaleEnd: 'назад: они могли устареть, и порог уже мог быть пройден.',
    usageUnknown: 'Эти цифры из файла лимитов неизвестной давности: они могли устареть.',
    stopsAt: 'стоп на', freeDay: 'сегодня правило не действует', resetsSoon: 'правило не действует: сброс меньше чем через сутки', unlocked: 'разблокировано на этот запуск',
    thresholds: 'Пороги', idle: 'Стоп без прогресса после', disabled: 'выкл',
    confLocked: 'autopilot.conf нельзя безопасно прочитать, поэтому кнопки выключены. Правь его вручную.',
    stop: 'Остановить автопилот', stopping: 'Останавливаю: автопилот доделает текущий шаг, сделает коммит и даст итог.',
    stopFailed: 'Не удалось попросить автопилот остановиться. Напиши «стоп» в чате.',
    opened: 'Панель автопилота открыта.',
    waiting: 'Ждёт тебя', stoppedNote: 'Автопилот остановился', waitingNote: 'Автопилоту нужен ты: новый пункт в «Ждёт тебя»',
  },
} as const

type ConfRead = { kind: 'file'; text: string; path: string } | { kind: 'missing' } | { kind: 'locked' }

// Paths of the last reading (the project root can move with /cd, so they are recomputed on every poll).
let dir = ''
let confPath = ''
// A refresh already running: concurrent callers share it, so one change is seen (and notified) once.
let inFlight: Promise<void> | null = null

async function configDir($: EngineInterface): Promise<string> {
  const cfg = (await $.env.get('CLAUDE_CONFIG_DIR'))
    ?? `${(await $.env.get('HOME')) ?? (await $.env.get('USERPROFILE')) ?? '~'}/.claude`
  return cfg.replace(/\\/g, '/')
}

// A file inside the project's state directory: the project (a cloned repository) controls it, so links are
// never followed and only the head of the file is read, as the hook does.
async function readOwn($: EngineInterface, path: string): Promise<string | null> {
  try {
    const st = await $.fs.stat(path)
    if (st.isLink || st.kind !== 'file') return null
    return await $.fs.read(path, { length: READ_CAP })
  } catch {
    return null
  }
}

// The user's own config: followed through links like the hook follows it. A file that exists but cannot be
// read whole is "locked": the panel then never rewrites it.
async function readConf($: EngineInterface): Promise<ConfRead> {
  try {
    const st = await $.fs.stat(confPath, { resolve: true })
    if (st.kind !== 'file' || st.size > 1_000_000 || !st.realPath) return { kind: 'locked' }
    return { kind: 'file', text: await $.fs.read(st.realPath), path: st.realPath }
  } catch {
    const exists = await $.fs.exists(confPath).catch(() => true)
    return exists ? { kind: 'locked' } : { kind: 'missing' }
  }
}

type RateLimit = { kind: string; percentUsed: number; resetsAt?: string }

// Claude Code hands limit figures only to the status line and to plugins. The hook reads them from
// <config>/autopilot-usage, which the terminal status line writes, so in the desktop app, VS Code or the mobile
// app (no status line) it would go stale: the panel writes the same file from its own live readings, in the
// same format, only the windows it saw. Called from `session.measure`, i.e. right after a turn's API response,
// so the figures are fresh (an idle session's older figures never overwrite another session's newer ones).
// The engine has no rename, so the file is written whole in one call; the hook treats a key it cannot read
// as "no data" for that window. A linked or non-regular file is left alone.
async function writeUsage($: EngineInterface, rateLimits: readonly RateLimit[]): Promise<void> {
  const pick = (kind: string) => {
    const r = rateLimits.find(x => x.kind === kind)
    if (r === undefined || !Number.isFinite(r.percentUsed)) return undefined
    const t = r.resetsAt ? Date.parse(r.resetsAt) : NaN
    return { pct: r.percentUsed, reset: Number.isFinite(t) ? Math.floor(t / 1000) : null }
  }
  const live = { five: pick('five_hour'), week: pick('seven_day') }
  if (live.five === undefined && live.week === undefined) return
  try {
    const path = `${await configDir($)}/autopilot-usage`
    const st = await $.fs.stat(path).catch(() => null)
    if (st !== null && (st.isLink || st.kind !== 'file')) return
    const old = st === null ? '' : await $.fs.read(path, { length: READ_CAP })
    const text = usageFileText(old, live, Math.floor((await $.clock.now()) / 1000))
    if (text !== null) await $.fs.write(path, text)
  } catch { /* a missing config folder or a refused write: the status line may still provide the data */ }
}

function refresh($: EngineInterface): Promise<void> {
  if (inFlight === null) {
    inFlight = readAll($).finally(() => { inFlight = null })
  }
  return inFlight
}

// A linked state directory, or a linked `.claude` above it (a cloned repository: `.claude -> ../other/.claude`),
// is ignored entirely, as the hook ignores it: a stat of the path itself does not see a link higher up.
async function isStateDirOk($: EngineInterface): Promise<boolean> {
  const isRealDir = async (path: string) => {
    const st = await $.fs.stat(path).catch(() => null)
    return st !== null && !st.isLink && st.kind === 'dir'
  }
  return dir !== '' && await isRealDir(dir.replace(/\/autopilot$/, '')) && await isRealDir(dir)
}

async function readAll($: EngineInterface): Promise<void> {
  const root = (await $.session.root().catch(() => $.session.cwd())).replace(/\\/g, '/')
  dir = `${root}/.claude/autopilot`
  const cfg = await configDir($)
  confPath = `${cfg}/autopilot.conf`
  const nowMs = await $.clock.now()
  const now = Math.floor(nowMs / 1000)
  const isDirOk = await isStateDirOk($)
  const own = (name: string) => (isDirOk ? readOwn($, `${dir}/${name}`) : Promise.resolve(null))
  const [flagText, logText, unlockedText, usageText, conf, me, stopText] = await Promise.all([
    own('on'), own('log.md'), own('unlocked'), readOwn($, `${cfg}/autopilot-usage`), readConf($),
    $.session.id().catch(() => ''), own('stop'),
  ])
  const flag = parseFlag(flagText ?? '')
  const settings = conf.kind === 'file' ? parseConf(conf.text) : CONF_DEFAULTS
  const usage = parseUsage(usageText ?? '')
  // Live figures from this session's last API response win over the status line's file. Truncated, like
  // the hook: 69.9% is still under a 70% threshold.
  let isFiveLive = false
  let isWeekLive = false
  try {
    for (const r of (await $.session.usage()).rateLimits) {
      const reset = r.resetsAt ? Math.floor(Date.parse(r.resetsAt) / 1000) : null
      if (r.kind === 'five_hour') { usage.fivePct = Math.floor(r.percentUsed); usage.fiveReset = reset; isFiveLive = true }
      if (r.kind === 'seven_day') { usage.weekPct = Math.floor(r.percentUsed); usage.weekReset = reset; isWeekLive = true }
    }
  } catch { /* no live reading: keep the file's */ }
  // A window whose reset time has passed, or is unknown, does not count (as in the hook).
  if (usage.fiveReset === null || usage.fiveReset <= now) usage.fivePct = null
  if (usage.weekReset === null || usage.weekReset <= now) usage.weekPct = null
  // A figure shown from the file is only as fresh as its `updated=`: say so past the hook's stale limit.
  const updated = usageUpdated(usageText ?? '')
  const isFromFile = (usage.fivePct !== null && !isFiveLive) || (usage.weekPct !== null && !isWeekLive)
  const isUsageStale = isFromFile && (updated === null || now - updated > USAGE_STALE_S)
  const usageAgeMin = isUsageStale && updated !== null ? Math.max(0, Math.floor((now - updated) / 60)) : null
  // The weekly rule's exceptions, in the hook's order: unlocked, resets within a day, a free weekday.
  const weekday = ((new Date(nowMs).getDay() + 6) % 7) + 1   // 1 = Mon ... 7 = Sun, local time like `date +%u`
  const weeklyOff = unlockedText !== null ? 'unlocked' as const
    : usage.weekReset !== null && usage.weekReset - now <= 86400 ? 'resets-soon' as const
    : settings.freeDays.includes(weekday) ? 'free-day' as const
    : null
  const log = parseLog(logText ?? '')
  let logAgeMin: number | null = null
  if (logText !== null) {
    try { logAgeMin = Math.max(0, Math.floor((nowMs - (await $.fs.stat(`${dir}/log.md`)).mtimeMs) / 60000)) } catch { /* gone */ }
  }
  const next: Snapshot = {
    isOn: flagText !== null,
    owner: flag.owner,
    isMine: flag.owner !== '' && flag.owner === me,
    until: flag.until,
    isStopRequested: flag.isStopRequested || (flagText !== null && stopText !== null),
    ...usage,
    isUsageStale,
    usageAgeMin,
    ...settings,
    weeklyOff,
    isConfLocked: conf.kind === 'locked',
    ...log,
    logAgeMin,
    at: Math.floor(now / 60) * 60,   // minute resolution: redraw once a minute for the countdowns
  }
  // The transition is decided inside the versioned write, so two overlapping readings never both see it.
  let note = ''
  await update($, snap, old => {
    note = old === null ? '' : noteFor(old, next)
    return JSON.stringify(old) === JSON.stringify(next) ? old : next
  })
  if (note !== '') {
    try { await $.ui.notify(note, { title: T[next.lang].title, key: 'autopilot' }) } catch { /* turned off or refused */ }
  }
}

// Native notifications (with Remote Control connected they reach the phone): only in the session that owns
// the run, only for what someone who walked away would come back for, never for a stop they pressed here.
export function noteFor(prev: Snapshot, next: Snapshot): string {
  if (!prev.isMine) return ''
  const t = T[next.lang]
  if (prev.isOn && !next.isOn && !prev.isStopRequested) {
    return `${t.stoppedNote}${next.readiness ? ` · ${t.ready}: ${next.readiness}` : ''}`
  }
  if (next.isOn && next.waiting > prev.waiting) return t.waitingNote
  return ''
}

async function adjust($: EngineInterface, key: string, value: number): Promise<void> {
  const conf = await readConf($)
  if (conf.kind === 'locked') { await refresh($); return }   // never rewrite a file we could not read
  await $.fs.write(conf.kind === 'file' ? conf.path : confPath, setConf(conf.kind === 'file' ? conf.text : '', key, value))
  await refresh($)
}

// Stop: a separate `stop` file next to the flag; the Stop hook switches autopilot off at the owner's next stop,
// telling it to finish the current step and summarise. The flag itself is never rewritten, so a run that ends
// meanwhile cannot be resurrected (a stray `stop` without a flag is removed by the hook). A prompt would wait
// until the session is idle, which a running autopilot never is.
export async function requestStop($: EngineInterface, lang: 'en' | 'ru'): Promise<void> {
  const t = T[lang]
  if (dir === '') await refresh($)   // pressed before the first poll (right after a load or reload)
  // Never written through a link: a `stop` (or `.claude`) planted as a link by a cloned repository would
  // redirect the write; a stop file that is already a regular file is simply rewritten.
  const stopStat = await $.fs.stat(`${dir}/stop`).catch(() => null)
  const isStopOk = stopStat === null || (!stopStat.isLink && stopStat.kind === 'file')
  if (!isStopOk || !(await isStateDirOk($)) || await readOwn($, `${dir}/on`) === null) {
    $.ui.toast(t.stopFailed)
    return
  }
  try {
    await $.fs.write(`${dir}/stop`, 'stop=1\n')
    $.ui.toast(t.stopping)
  } catch {
    $.ui.toast(t.stopFailed)
  }
  await refresh($)
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'autopilot-panel', description: 'Show the autopilot panel: status, current step, limits, thresholds' })
    await refresh($)
    $.clock.every(POLL_MS, () => { void refresh($) })
    const s = await read($, snap)
    if (s?.isOn && s.isMine) void $.ui.open({ id: PANE, title: T[s.lang].title })
    return next(e)
  })

  on('session.measure', async ($, e, next) => {
    const r = await next(e)
    await writeUsage($, e.rateLimits)
    return r
  })

  on('turn.complete', async ($, e, next) => {
    if (e.agentId === undefined) void refresh($)   // the main loop's turns; subagents change nothing here
    return next(e)
  })

  on('command.run', { command: 'autopilot-panel' }, async $ => {
    await refresh($)
    const s = await read($, snap)
    const t = T[s?.lang ?? 'en']
    await $.ui.open({ id: PANE, title: t.title })
    return { text: t.opened }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button, Progress } = $.ui.resolve(e)
    const s = await read($, snap)
    if (s === null) return <Text dimColor>…</Text>
    const t = T[s.lang]
    const now = s.at
    const isWidget = e.props.placement === 'widget'

    const status = s.isOn
      ? <Text bold color="success">● {t.on} <Text dimColor>({s.isMine ? t.mine : s.owner ? t.other : t.unowned})</Text></Text>
      : <Text bold color="inactive">○ {t.off}</Text>

    const weeklyNote = s.weeklyOff === 'unlocked' ? t.unlocked
      : s.weeklyOff === 'resets-soon' ? t.resetsSoon
      : s.weeklyOff === 'free-day' ? t.freeDay
      : null
    const meter = (label: string, pct: number | null, reset: number | null, lim: number, off: string | null) => {
      if (pct === null) return <Text dimColor>{label}: {t.noData}</Text>
      const isActive = lim > 0 && off === null
      const rule = isActive ? ` · ${t.stopsAt} ${lim}%` : off !== null && lim > 0 ? ` · ${off}` : ''
      return (
        <Progress
          label={label}
          value={Math.min(pct, 100)}
          max={100}
          valueText={`${pct}%${rule}${reset ? ` · ${t.resets} ${span(reset - now, s.lang)}` : ''}`}
          color={isActive && pct >= lim ? 'error' : isActive && pct >= lim - 10 ? 'warning' : 'success'}
        />
      )
    }

    if (isWidget) {
      return (
        <Box flexDirection="column">
          {status}
          {s.next && <Text maxLines={2}>{s.next}</Text>}
          {meter(t.five, s.fivePct, s.fiveReset, s.lim5, null)}
        </Box>
      )
    }

    const stepper = (key: string, label: string, value: number, step: number, max: number, unit: string) => (
      <Box flexDirection="row" gap={1}>
        <Text>{label}: <Text bold>{value > 0 ? `${value}${unit}` : t.disabled}</Text></Text>
        {!s.isConfLocked && (
          <Button key={`${key}-down`} label={`−${step}`} onPress={() => adjust($, key, Math.max(0, value - step))} />
        )}
        {!s.isConfLocked && (
          <Button key={`${key}-up`} label={`+${step}`} onPress={() => adjust($, key, Math.min(max, value + step))} />
        )}
      </Box>
    )

    const deadline = s.until === null ? t.noDeadline
      : s.until <= now ? t.expired
      : `${span(s.until - now, s.lang)} ${t.left}`

    return (
      <Box flexDirection="column" gap={1}>
        <Box flexDirection="column">
          {status}
          {s.isOn
            ? <Text dimColor>{t.deadline}: {deadline}</Text>
            : <Text dimColor>{t.offHint}</Text>}
        </Box>

        {s.logAgeMin === null
          ? <Text dimColor>{t.noLog}</Text>
          : (
            <Box flexDirection="column">
              {s.goal && <Text maxLines={3}><Text bold>{t.goal}:</Text> {s.goal}</Text>}
              {s.next && <Text maxLines={3}><Text bold>{t.next}:</Text> {s.next}</Text>}
              {s.lastDone && <Text maxLines={3} dimColor>{t.last}: {s.lastDone}</Text>}
              {s.readiness && <Text><Text bold>{t.ready}:</Text> {s.readiness}</Text>}
              {s.waiting > 0 && <Text color="warning">{t.waiting}: {s.waiting}</Text>}
              <Text dimColor>{t.logAge} {span(s.logAgeMin * 60, s.lang)} {t.ago}</Text>
            </Box>
          )}

        <Box flexDirection="column">
          <Text bold>{t.limits}</Text>
          {meter(t.five, s.fivePct, s.fiveReset, s.lim5, null)}
          {meter(t.week, s.weekPct, s.weekReset, s.limw, weeklyNote)}
          {s.isUsageStale && (
            <Text color="warning">
              {s.usageAgeMin === null ? t.usageUnknown : `${t.usageStale} ${span(s.usageAgeMin * 60, s.lang)} ${t.usageStaleEnd}`}
            </Text>
          )}
        </Box>

        <Box flexDirection="column">
          <Text bold>{t.thresholds}</Text>
          {stepper('five_hour_limit', t.five, s.lim5, 5, 100, '%')}
          {stepper('weekly_limit', t.week, s.limw, 5, 100, '%')}
          {stepper('idle_limit', t.idle, s.idle, 1, 50, '')}
          {s.isConfLocked && <Text color="warning">{t.confLocked}</Text>}
        </Box>

        {s.isOn && s.isMine && !s.isStopRequested && (
          <Button key="stop" variant="primary" label={t.stop} onPress={() => requestStop($, s.lang)} />
        )}
        {s.isOn && s.isStopRequested && <Text color="warning">{t.stopping}</Text>}
      </Box>
    )
  })
}
