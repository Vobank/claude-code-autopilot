import { expect, test } from 'claude-code/testing'

import type { Snapshot } from '../types'
import { parseConf, parseFlag, parseLog, parseUsage, setConf, span } from './parse'

const PANE = {
  plugin: 'autopilot-panel',
  component: 'Pane',
  requestId: 'autopilot',
  props: {
    title: 'Autopilot',
    isFocused: false,
    bodyColumns: 60,
    placement: 'dock',
    scroll: { offset: 0, bodyRows: 40 },
    view: {},
  },
} as const

const SNAP: Snapshot = {
  isOn: true, owner: 'abc-1', isMine: true, until: 1_000_000 + 2 * 3600 + 300, isStopRequested: false,
  fivePct: 41, fiveReset: 1_000_000 + 5400, weekPct: 72, weekReset: 1_000_000 + 86400 * 3,
  lim5: 70, limw: 70, idle: 6, freeDays: [7], weeklyOff: null, isConfLocked: false, lang: 'en',
  goal: 'Ship the API', next: '[large] Auth slice — ~2 h', lastDone: 'Walking skeleton — tests 12/12',
  readiness: '40% (8 of 20)', waiting: 2, logAgeMin: 3, at: 1_000_000,
}
const stored = (value: unknown) => ({ value: { value: { shape: 'snap-3', value }, version: 1 } })

test('the parsers read the files as the Stop hook does', async () => {
  expect(parseFlag('session=abc-1\r\nnonce=k3v9q2xw7m4p\nuntil=1795.0\n'))
    .toEqual({ owner: 'abc-1', until: 1795, isStopRequested: false })
  expect(parseFlag('session=${CLAUDE_SESSION_ID}\n').owner).toBe('')
  expect(parseFlag('﻿session=abc-1\nuntil=1795,118\nstop=1\n'))
    .toEqual({ owner: 'abc-1', until: 1795, isStopRequested: true })
  expect(parseFlag('1795\n').until).toBe(1795)          // legacy bare deadline
  expect(parseFlag('until=0\n').until).toBe(0)
  expect(parseConf('five_hour_limit=85.5  # comment\nfive_hour_limit=50\nweekly_limit=\nidle_limit=08\nlang = ru\n'))
    .toEqual({ lim5: 85, limw: 70, idle: 8, freeDays: [7], lang: 'ru' })
  expect(parseConf('﻿five_hour_limit=40\nweekly_limit=85,5\nweekly_free_days=6,7\n'))
    .toEqual({ lim5: 40, limw: 85, idle: 6, freeDays: [6, 7], lang: 'en' })
  expect(parseConf('weekly_free_days=Sat Sun\nweekly_free_days=3\n').freeDays).toEqual([7])
  expect(parseConf('weekly_free_days=\n').freeDays).toEqual([])
  expect(parseUsage('five_pct=12.7\nfive_reset=99\nweek_pct=3\n'))
    .toEqual({ fivePct: 12, fiveReset: 99, weekPct: 3, weekReset: null })
  expect(setConf('# mine\nfive_hour_limit=70  # %\n', 'five_hour_limit', 75)).toBe('# mine\nfive_hour_limit=75  # %\n')
  expect(setConf('lang=ru', 'idle_limit', 4)).toBe('lang=ru\nidle_limit=4\n')
  expect(setConf('', 'weekly_limit', 60)).toBe('weekly_limit=60\n')
  const log = parseLog('# Цель\nСделать API\n\n# Планка готового продукта\n- [ ] критерий планки\n# План (самое ценное — сверху)\n- [x] old\n- [ ] [крупное] Авторизация\n# Сделано\n- [x] Каркас — тесты 12/12\nГотовность: 40% (8 из 20)\n# Ждёт тебя\n- push\n- ключ API\n(пусто)\n')
  expect(log).toEqual({ goal: 'Сделать API', next: '[крупное] Авторизация', lastDone: 'Каркас — тесты 12/12', readiness: '40% (8 из 20)', waiting: 2 })
  expect(span(2 * 3600 + 300, 'en')).toBe('2 h 05 min')
  expect(span(59, 'ru')).toBe('1 мин')
})

test('the pane shows the run, its limits and its controls, on every surface', async ($, on) => {
  on('state.get', () => stored(SNAP))

  for (const surface of ['terminal', 'desktop', 'vscode', 'mobile'] as const) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await ui.find({ type: 'Text', text: /ON/ }))?.text).toContain('this session')
    expect((await ui.find({ type: 'Text', text: /Auth slice/ }))?.text).toContain('Working on')
    expect((await ui.find({ type: 'Text', text: /Deadline/ }))?.text).toContain('2 h 05 min left')
    expect((await ui.find({ text: /41%/ }))?.text).toContain('41% · stops at 70% · resets in 1 h 30 min')
    expect((await ui.find({ text: /72%/ }))?.text).toContain('72% · stops at 70% · resets in 3 d 0 h')
    expect((await ui.find({ type: 'Text', text: /Waiting for you/ }))?.text).toBe('Waiting for you: 2')
    expect(await ui.find({ type: 'Button', key: 'stop' })).toBeTruthy()
    expect(await ui.find({ type: 'Button', key: 'five_hour_limit-up' })).toBeTruthy()
    await ui.unmount()
  }
})

test('another session sees the run but gets no stop button', async ($, on) => {
  on('state.get', () => stored({ ...SNAP, isMine: false }))
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /ON/ }))?.text).toContain('another session')
  expect(await ui.find({ type: 'Button', key: 'stop' })).toBeUndefined()
  await ui.unmount()
})

test('the weekly bar says when its rule is off, and a locked config disables the buttons', async ($, on) => {
  on('state.get', () => stored({ ...SNAP, weeklyOff: 'free-day', isConfLocked: true }))
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  expect((await ui.find({ text: /72%/ }))?.text).toContain('72% · rule off today')
  expect(await ui.find({ type: 'Button', key: 'five_hour_limit-up' })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /cannot be read safely/ }))?.text).toContain('Edit it by hand')
  await ui.unmount()
})

test('a pressed stop shows that autopilot is stopping', async ($, on) => {
  on('state.get', () => stored({ ...SNAP, isStopRequested: true }))
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect(await ui.find({ type: 'Button', key: 'stop' })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /Stopping/ }))?.text).toContain('finishes the current step')
  await ui.unmount()
})

test('an older stored shape is declined: the pane waits for a fresh reading', async ($, on) => {
  on('state.get', () => ({ value: { value: { shape: 'snap-2', value: { isOn: true } }, version: 1 } }))
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text' }))?.text).toBe('…')
  await ui.unmount()
})
