import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Snapshot } from '../types'
import { CONF_DEFAULTS, parseConf, parseFlag, parseLog, parseUsage, setConf, span } from './parse'

const PANE = 'autopilot'
const POLL_MS = 5000
// Change the tag when Snapshot's fields change: values an older version stored outlive a reload.
const snap = atom({ plugin: 'autopilot-panel', key: 'snap' } as const, null, { shape: 'snap-2' })

const T = {
  en: {
    title: 'Autopilot', on: 'ON', mine: 'this session', other: 'another session', unowned: 'starting',
    off: 'OFF', offHint: 'Say "enable autopilot" in the chat to start a run here.',
    deadline: 'Deadline', left: 'left', noDeadline: 'no deadline',
    goal: 'Goal', next: 'Working on', last: 'Last done', ready: 'Readiness',
    logAge: 'Log updated', ago: 'ago', noLog: 'No autopilot log in this project yet.',
    limits: 'Subscription limits', five: '5-hour', week: 'Weekly', resets: 'resets in', noData: 'no data yet',
    stopsAt: 'stops at', thresholds: 'Thresholds', idle: 'Stops without progress', disabled: 'off',
    stop: 'Stop autopilot', stopText: 'stop autopilot', stopping: 'Asked autopilot to stop.',
    opened: 'Autopilot panel opened.', saved: 'Saved to autopilot.conf',
    waiting: 'Waiting for you', stoppedNote: 'Autopilot stopped', waitingNote: 'Autopilot needs you: a new item under "Waiting for you"',
  },
  ru: {
    title: 'Автопилот', on: 'ВКЛЮЧЁН', mine: 'эта сессия', other: 'другая сессия', unowned: 'запускается',
    off: 'ВЫКЛЮЧЕН', offHint: 'Скажи в чате «включи автопилот», чтобы запустить его здесь.',
    deadline: 'Срок', left: 'осталось', noDeadline: 'без срока',
    goal: 'Цель', next: 'Сейчас делает', last: 'Последнее сделанное', ready: 'Готовность',
    logAge: 'Журнал обновлён', ago: 'назад', noLog: 'В этом проекте ещё нет журнала автопилота.',
    limits: 'Лимиты подписки', five: '5 часов', week: 'Неделя', resets: 'сброс через', noData: 'данных пока нет',
    stopsAt: 'стоп на', thresholds: 'Пороги', idle: 'Стоп без прогресса после', disabled: 'выкл',
    stop: 'Остановить автопилот', stopText: 'стоп автопилот', stopping: 'Попросил автопилот остановиться.',
    opened: 'Панель автопилота открыта.', saved: 'Сохранено в autopilot.conf',
    waiting: 'Ждёт тебя', stoppedNote: 'Автопилот остановился', waitingNote: 'Автопилоту нужен ты: новый пункт в «Ждёт тебя»',
  },
} as const

// Paths, resolved once per load.
let dir = ''
let confPath = ''
let usagePath = ''

async function text($: EngineInterface, path: string): Promise<string | null> {
  try {
    const st = await $.fs.stat(path)
    if (st.isLink || st.kind !== 'file' || st.size > 1_000_000) return null   // never follow planted links
    return await $.fs.read(path)
  } catch {
    return null
  }
}

async function refresh($: EngineInterface): Promise<void> {
  if (dir === '') {
    const cwd = (await $.session.cwd()).replace(/\\/g, '/')
    dir = `${cwd}/.claude/autopilot`
    const cfg = (await $.env.get('CLAUDE_CONFIG_DIR'))
      ?? `${(await $.env.get('HOME')) ?? (await $.env.get('USERPROFILE')) ?? '~'}/.claude`
    confPath = `${cfg.replace(/\\/g, '/')}/autopilot.conf`
    usagePath = `${cfg.replace(/\\/g, '/')}/autopilot-usage`
  }
  const nowMs = await $.clock.now()
  const now = Math.floor(nowMs / 1000)
  const [flagText, confText, usageText, logText, me] = await Promise.all([
    text($, `${dir}/on`), text($, confPath), text($, usagePath), text($, `${dir}/log.md`),
    $.session.id().catch(() => ''),
  ])
  const flag = parseFlag(flagText ?? '')
  const conf = confText === null ? CONF_DEFAULTS : parseConf(confText)
  const usage = parseUsage(usageText ?? '')
  // Live figures from this session's last API response win over the status line's file.
  try {
    for (const r of (await $.session.usage()).rateLimits) {
      const reset = r.resetsAt ? Math.floor(Date.parse(r.resetsAt) / 1000) : null
      if (r.kind === 'five_hour') { usage.fivePct = Math.round(r.percentUsed); usage.fiveReset = reset }
      if (r.kind === 'seven_day') { usage.weekPct = Math.round(r.percentUsed); usage.weekReset = reset }
    }
  } catch { /* no live reading: keep the file's */ }
  // A window whose reset time has passed no longer counts (as in the hook).
  if (usage.fiveReset !== null && usage.fiveReset <= now) usage.fivePct = null
  if (usage.weekReset !== null && usage.weekReset <= now) usage.weekPct = null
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
    ...usage,
    ...conf,
    ...log,
    logAgeMin,
    at: Math.floor(now / 60) * 60,   // minute resolution: redraw once a minute for the countdowns
  }
  const prev = await read($, snap)
  await update($, snap, old => (JSON.stringify(old) === JSON.stringify(next) ? old : next))
  await notifyChanges($, prev, next)
}

// Native notifications (with Remote Control connected they reach the phone): only for the session that owns
// the run, and only for what someone who walked away would come back for.
async function notifyChanges($: EngineInterface, prev: Snapshot | null, next: Snapshot): Promise<void> {
  if (prev === null || !(prev.isMine || prev.owner === '')) return
  const t = T[next.lang]
  let msg = ''
  if (prev.isOn && !next.isOn) msg = `${t.stoppedNote}${next.readiness ? ` · ${t.ready}: ${next.readiness}` : ''}`
  else if (next.isOn && next.waiting > prev.waiting) msg = t.waitingNote
  if (msg === '') return
  try { await $.ui.notify(msg, { title: t.title, key: 'autopilot' }) } catch { /* turned off or refused */ }
}

async function adjust($: EngineInterface, key: string, value: number): Promise<void> {
  const before = (await text($, confPath)) ?? ''
  await $.fs.write(confPath, setConf(before, key, value))
  await refresh($)
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'autopilot-panel', description: 'Show the autopilot panel: status, current step, limits, thresholds' })
    await refresh($)
    $.clock.every(POLL_MS, () => { void refresh($) })
    const s = await read($, snap)
    if (s?.isOn) void $.ui.open({ id: PANE, title: T[s.lang].title })
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    void refresh($)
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

    const meter = (label: string, pct: number | null, reset: number | null, lim: number) => (
      pct === null
        ? <Text dimColor>{label}: {t.noData}</Text>
        : <Progress
            label={label}
            value={Math.min(pct, 100)}
            max={100}
            valueText={`${pct}%${lim > 0 ? ` · ${t.stopsAt} ${lim}%` : ''}${reset ? ` · ${t.resets} ${span(reset - now, s.lang)}` : ''}`}
            color={lim > 0 && pct >= lim ? 'error' : lim > 0 && pct >= lim - 10 ? 'warning' : 'success'}
          />
    )

    if (isWidget) {
      return (
        <Box flexDirection="column">
          {status}
          {s.next && <Text maxLines={2}>{s.next}</Text>}
          {meter(t.five, s.fivePct, s.fiveReset, s.lim5)}
        </Box>
      )
    }

    const stepper = (key: string, label: string, value: number, step: number, max: number, unit: string) => (
      <Box flexDirection="row" gap={1}>
        <Text>{label}: <Text bold>{value > 0 ? `${value}${unit}` : t.disabled}</Text></Text>
        <Button key={`${key}-down`} label={`−${step}`} onPress={() => adjust($, key, Math.max(0, value - step))} />
        <Button key={`${key}-up`} label={`+${step}`} onPress={() => adjust($, key, Math.min(max, value + step))} />
      </Box>
    )

    return (
      <Box flexDirection="column" gap={1}>
        <Box flexDirection="column">
          {status}
          {s.isOn
            ? <Text dimColor>{t.deadline}: {s.until ? `${span(s.until - now, s.lang)} ${t.left}` : t.noDeadline}</Text>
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
          {meter(t.five, s.fivePct, s.fiveReset, s.lim5)}
          {meter(t.week, s.weekPct, s.weekReset, s.limw)}
        </Box>

        <Box flexDirection="column">
          <Text bold>{t.thresholds}</Text>
          {stepper('five_hour_limit', t.five, s.lim5, 5, 100, '%')}
          {stepper('weekly_limit', t.week, s.limw, 5, 100, '%')}
          {stepper('idle_limit', t.idle, s.idle, 1, 50, '')}
        </Box>

        {s.isOn && (
          <Button
            key="stop"
            variant="primary"
            label={t.stop}
            onPress={async () => {
              await $.prompt.submit({ text: t.stopText })
              $.ui.toast(t.stopping)
            }}
          />
        )}
      </Box>
    )
  })
}
