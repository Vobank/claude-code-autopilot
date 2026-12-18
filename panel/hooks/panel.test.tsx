import { expect, test } from 'claude-code/testing'

import type { Snapshot } from '../types'
import { parseConf, parseFlag, parseLog, parseUsage, setConf, span, usageFileText } from './parse'
import { noteFor } from './register'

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
  isUsageStale: false, usageAgeMin: null, usageStaleOnly: null,
  lim5: 70, limw: 70, idle: 6, freeDays: [7], weeklyOff: null, isConfLocked: false, lang: 'en',
  goal: 'Ship the API', next: '[large] Auth slice — ~2 h', lastDone: 'Walking skeleton — tests 12/12',
  readiness: '40% (8 of 20)', waiting: 2, pr: null, prState: null, logAgeMin: 3, at: 1_000_000,
}
const stored = (value: unknown) => ({ value: { value: { shape: 'snap-6', value }, version: 1 } })

test('the parsers read the files as the Stop hook does', async () => {
  expect(parseFlag('session=abc-1\r\nnonce=k3v9q2xw7m4p\nuntil=1795.0\n'))
    .toEqual({ owner: 'abc-1', until: 1795, isStopRequested: false, weekStop: null, weekStopReset: null })
  expect(parseFlag('session=${CLAUDE_SESSION_ID}\n').owner).toBe('')
  expect(parseFlag('﻿session=abc-1\nuntil=1795,118\nstop=1\n'))
    .toEqual({ owner: 'abc-1', until: 1795, isStopRequested: true, weekStop: null, weekStopReset: null })
  expect(parseFlag('session=a\nweekstop=14\nweekstopreset=1797271200\n').weekStopReset).toBe(1797271200)
  expect(parseFlag('session=a\nweekstop=14\n').weekStop).toBe(14)
  expect(parseFlag('session=a\nweekstop=0\n').weekStop).toBe(null)
  expect(parseFlag('session=a\nweekstop=abc\n').weekStop).toBe(null)
  expect(parseFlag('session=a\nweekstop=140\n').weekStop).toBe(null)
  expect(parseFlag('1795\n').until).toBe(1795)          // legacy bare deadline
  expect(parseFlag('until=0\n').until).toBe(0)
  expect(parseConf('five_hour_limit=85.5  # comment\nfive_hour_limit=50\nweekly_limit=\nidle_limit=08\nlang = ru\n'))
    .toEqual({ lim5: 85, limw: 70, idle: 8, freeDays: [7], lang: 'ru' })
  expect(parseConf('﻿five_hour_limit=40\nweekly_limit=85,5\nweekly_free_days=6,7\n'))
    .toEqual({ lim5: 40, limw: 85, idle: 3, freeDays: [6, 7], lang: 'en' })
  expect(parseConf('weekly_free_days=Sat Sun\nweekly_free_days=3\n').freeDays).toEqual([7])
  expect(parseConf('weekly_free_days=\n').freeDays).toEqual([])
  expect(parseUsage('five_pct=12.7\nfive_reset=99\nweek_pct=3\n'))
    .toEqual({ fivePct: 12, fiveReset: 99, weekPct: 3, weekReset: null })
  expect(setConf('# mine\nfive_hour_limit=70  # %\n', 'five_hour_limit', 75)).toBe('# mine\nfive_hour_limit=75  # %\n')
  expect(setConf('lang=ru', 'idle_limit', 4)).toBe('lang=ru\nidle_limit=4\n')
  expect(setConf('', 'weekly_limit', 60)).toBe('weekly_limit=60\n')
  const log = parseLog('# Цель\nСделать API\n\n# Планка готового продукта\n- [ ] критерий планки\n# План (самое ценное — сверху)\n- [x] old\n- [ ] [крупное] Авторизация\n# Сделано\n- [x] Каркас — тесты 12/12\nГотовность: 40% (8 из 20)\n# Ждёт тебя\n- push\n- ключ API\n(пусто)\n')
  expect(log).toEqual({ goal: 'Сделать API', next: '[крупное] Авторизация', lastDone: 'Каркас — тесты 12/12', readiness: '40% (8 из 20)', waiting: 2, pr: null, prState: null })
  // "Done" is newest first (templates.md): the first ticked item is the last one done.
  expect(parseLog('# Done (newest first)\n- [x] newest\n- [x] older\n').lastDone).toBe('newest')
  expect(parseLog('# Goal\nx\nPR: https://github.com/o/r/pull/7 (draft)\n').pr).toBe('https://github.com/o/r/pull/7')
  // the state as delivery wrote it, the last line winning; a line without one shows no state at all
  expect(parseLog('PR: https://github.com/o/r/pull/7 (draft)\nPR: https://github.com/o/r/pull/7 (ready)\n').prState).toBe('ready')
  expect(parseLog('PR: https://github.com/o/r/pull/7\n').prState).toBeNull()
  expect(parseLog('PR: https://evil.example/o/r/pull/7\nPR: not a link\n').pr).toBeNull()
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

test('lang= picks the labels: codes and aliases in any case, unknown falls back to English', async ($, on) => {
  expect(parseConf('lang=de\n').lang).toBe('de')
  expect(parseConf('lang = ZH\n').lang).toBe('zh-CN')
  expect(parseConf('lang=pt\n').lang).toBe('pt-BR')
  expect(parseConf('lang=PT-br\n').lang).toBe('pt-BR')
  expect(parseConf('lang=xx\n').lang).toBe('en')
  expect(span(2 * 3600 + 300, 'de')).toBe('2 Std 05 Min')
  let lang = 'de'
  on('state.get', () => stored({ ...SNAP, lang }))
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui.find({ type: 'Text', text: /Frist/ }))?.text).toContain('noch 2 Std 05 Min')
  expect((await ui.find({ type: 'Text', text: /Protokoll/ }))?.text).toBe('Protokoll aktualisiert vor 3 Min')
  await ui.unmount()
  lang = 'zh-CN'
  const ui2 = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui2.find({ type: 'Text', text: /截止时间/ }))?.text).toContain('剩余 2 小时 05 分钟')
  await ui2.unmount()
  lang = parseConf('lang=klingon\n').lang
  const ui3 = await $.ui.mount({ ...PANE, surface: 'desktop' })
  expect((await ui3.find({ type: 'Text', text: /Deadline/ }))?.text).toContain('2 h 05 min left')
  await ui3.unmount()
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

// A fake project and config directory behind the engine's fs/session/env calls, so the panel's own poll
// (readAll) and the stop button run end to end against files laid out as the Stop hook writes them.
const ROOT = '/work/proj'
const STATE = `${ROOT}/.claude/autopilot`
const FILES = `${ROOT}/.autopilot`   // the run's log and the model's stop request (#93)
const CFG = '/home/u/.claude'

type Fake = { files: Map<string, string>; links: Set<string>; writes: Array<{ path: string; text: string }>; toasts: string[] }

function fakeWorld(on: any, files: Record<string, string>): Fake {
  const fake: Fake = { files: new Map(Object.entries(files)), links: new Set(), writes: [], toasts: [] }
  const norm = (p: string) => p.replace(/\\/g, '/').replace(/^[A-Za-z]:/, '')   // the engine resolves paths (C:/ on Windows)
  // Until the panel's first write, the pane draws SNAP (so the stop button is there); the version comes from
  // the kit's own store underneath, so the panel's versioned write still lands.
  let written = false
  on('state.set', async (_: unknown, e: unknown, next: (e: unknown) => Promise<unknown>) => { written = true; return next(e) })
  on('state.get', async (_: unknown, e: unknown, next: (e: unknown) => Promise<any>) => {
    const real = await next(e)
    if (written) return real
    return { value: { value: { shape: 'snap-6', value: SNAP }, version: real?.value?.version ?? 0 } }
  })
  on('session.root', () => ({ value: ROOT }))
  on('session.cwd', () => ({ value: ROOT }))
  on('session.id', () => ({ value: 'abc-1' }))
  on('session.usage', () => ({ deny: 'no live reading in a test' }))
  on('env.get', (_: unknown, e: { name: string }) => ({ value: e.name === 'HOME' ? '/home/u' : undefined }))
  on('clock.now', () => ({ value: 1_000_000 * 1000 }))
  on('fs.stat', (_: unknown, e: { path: string; resolve: boolean }) => {
    const p = norm(e.path)
    // .autopilot exists only when something was put in it (a run started by an older plugin has none)
    const isDir = p === STATE || p === `${ROOT}/.claude` || (p === FILES && [...fake.files.keys()].some(k => k.startsWith(`${FILES}/`)))
    if (isDir) return { value: { kind: 'dir', isLink: fake.links.has(p), size: 0, mtimeMs: 0 } }
    if (!fake.files.has(p)) return { deny: `ENOENT: ${p}` }
    return { value: { kind: 'file', isLink: fake.links.has(p), size: fake.files.get(p)!.length, mtimeMs: 1_000_000 * 1000, realPath: p } }
  })
  on('fs.read', (_: unknown, e: { path: string }) => {
    const p = norm(e.path)
    return fake.files.has(p) ? { value: fake.files.get(p) } : { deny: `ENOENT: ${p}` }
  })
  on('fs.exists', (_: unknown, e: { path: string }) => ({ value: fake.files.has(norm(e.path)) }))
  on('fs.write', (_: unknown, e: { path: string; text: string }) => {
    fake.writes.push({ path: norm(e.path), text: e.text })
    fake.files.set(norm(e.path), e.text)
    return { value: undefined }
  })
  on('ui.toast', (_: unknown, e: { text: string }) => { fake.toasts.push(e.text); return { value: undefined } })
  on('ui.notify', () => ({ value: { isSent: false } }))
  return fake
}

const FLAG = 'session=abc-1\nnonce=k3v9q2xw7m4p\n'

test('pressing stop writes the stop file next to the flag and says what happens next', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'stop' })
  await ui.unmount()
  expect(fake.writes.filter(w => w.path.endsWith('/stop'))).toEqual([{ path: `${STATE}/stop`, text: 'stop=1\n' }])
  expect(fake.files.get(`${STATE}/on`)).toBe(FLAG)   // the flag itself is never rewritten
  expect(fake.toasts).toEqual(['Stopping: autopilot finishes the current step, commits and gives a summary.'])
})

test('the poll reads the files the hook writes, and after stop the pane says it is stopping', async ($, on) => {
  const now = 999_960   // the pane counts from the poll's minute (1_000_000 s rounded down)
  fakeWorld(on, {
    [`${STATE}/on`]: `${FLAG}until=${now + 3600}\n`,
    [`${STATE}/log.md`]: '# Goal\nShip it\n\n# Plan (most valuable first)\n- [ ] [large] Payments — ~2 h\n\n# Waiting for you\n- push\n',
    [`${CFG}/autopilot.conf`]: 'five_hour_limit=80\n',
    [`${CFG}/autopilot-usage`]: `five_pct=12\nfive_reset=${now + 1800}\nweek_pct=30\nweek_reset=${now + 5 * 86400}\n`,
  })
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  await ui.press({ key: 'stop' })
  expect((await ui.find({ type: 'Text', text: /Stopping/ }))?.text).toContain('finishes the current step')
  expect((await ui.find({ type: 'Text', text: /Payments/ }))?.text).toContain('Working on')
  expect((await ui.find({ type: 'Text', text: /Log updated/ }))?.text).toContain('Log updated')
  expect((await ui.find({ type: 'Text', text: /Waiting for you/ }))?.text).toBe('Waiting for you: 1')
  expect((await ui.find({ text: /12%/ }))?.text).toContain('12% · stops at 80% · resets in 30 min')
  expect((await ui.find({ type: 'Text', text: /Deadline/ }))?.text).toContain('1 h 00 min left')
  // No live reading and no `updated=` in the file: the figures are of unknown age, and the pane says so.
  expect((await ui.find({ type: 'Text', text: /usage file/ }))?.text).toContain('of unknown age')
  await ui.unmount()
})

test('file-only limit figures older than 15 minutes carry a staleness note; fresh ones do not', async ($, on) => {
  const now = 1_000_000
  const usage = (updated: number) =>
    `five_pct=12\nfive_reset=${now + 1800}\nweek_pct=30\nweek_reset=${now + 5 * 86400}\nupdated=${updated}\n`
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${CFG}/autopilot-usage`]: usage(now - 20 * 60) })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  // A threshold button rewrites autopilot.conf (in the fake folder) and then reads every file again.
  const poll = () => ui.press({ key: 'idle_limit-up' })
  await poll()
  expect((await ui.find({ type: 'Text', text: /usage file/ }))?.text)
    .toBe('These figures come from the usage file, last refreshed 20 min ago: they may be out of date and a threshold may already be crossed.')
  fake.files.set(`${CFG}/autopilot-usage`, usage(now - 60))
  await poll()
  expect(await ui.find({ type: 'Text', text: /usage file/ })).toBeUndefined()
  // Only the 5-hour window in the file: the note says which window it is about.
  fake.files.set(`${CFG}/autopilot-usage`, ['five_pct=12', `five_reset=${now + 1800}`, `updated=${now - 20 * 60}`, ''].join('\n'))
  await poll()
  expect((await ui.find({ type: 'Text', text: /usage file/ }))?.text).toContain('(from the file only: 5-hour)')
  await ui.unmount()
})

test('stop writes nothing when the flag is gone', async ($, on) => {
  const fake = fakeWorld(on, {})
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  await ui.press({ key: 'stop' })
  await ui.unmount()
  expect(fake.writes).toEqual([])
  expect(fake.toasts).toEqual(['Could not ask autopilot to stop. Type /autopilot:stop or "turn off autopilot" in the chat.'])
})

test('stop writes nothing when the flag is a link (a cloned repository could plant one)', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG })
  fake.links.add(`${STATE}/on`)
  const ui = await $.ui.mount({ ...PANE, surface: 'mobile' })
  await ui.press({ key: 'stop' })
  await ui.unmount()
  expect(fake.writes).toEqual([])
  expect(fake.toasts.at(-1)).toBe('Could not ask autopilot to stop. Type /autopilot:stop or "turn off autopilot" in the chat.')
})

test('stop writes nothing when the stop file is a link', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${STATE}/stop`]: '' })
  fake.links.add(`${STATE}/stop`)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  await ui.press({ key: 'stop' })
  await ui.unmount()
  expect(fake.writes).toEqual([])
  expect(fake.toasts.at(-1)).toBe('Could not ask autopilot to stop. Type /autopilot:stop or "turn off autopilot" in the chat.')
})

test('a linked .claude folder is ignored: nothing read, stop writes nothing', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${STATE}/log.md`]: '# Goal\nPlanted\n' })
  fake.links.add(`${ROOT}/.claude`)
  const ui = await $.ui.mount({ ...PANE, surface: 'terminal' })
  await ui.press({ key: 'stop' })
  expect(fake.writes).toEqual([])
  expect((await ui.find({ type: 'Text', text: /OFF/ }))?.text).toContain('OFF')
  expect(await ui.find({ type: 'Text', text: /Planted/ })).toBeUndefined()
  await ui.unmount()
})

const NEW_LOG = '# Goal\nShip it\n\n# Plan (most valuable first)\n- [ ] [small] From the new folder\n\n# Waiting for you\n- push\n- key\n'
const OLD_LOG = '# Goal\nShip it\n\n# Plan (most valuable first)\n- [ ] [large] From the legacy folder\n'

test('the log is read from .autopilot when it is there, else from the legacy folder', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${FILES}/log.md`]: NEW_LOG })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const poll = () => ui.press({ key: 'idle_limit-up' })   // a threshold button reads every file again
  await poll()
  expect((await ui.find({ type: 'Text', text: /From the new folder/ }))?.text).toContain('Working on')
  expect((await ui.find({ type: 'Text', text: /Waiting for you/ }))?.text).toBe('Waiting for you: 2')
  expect((await ui.find({ type: 'Text', text: /Log updated/ }))?.text).toContain('Log updated')
  // both present: .autopilot wins
  fake.files.set(`${STATE}/log.md`, OLD_LOG)
  await poll()
  expect((await ui.find({ type: 'Text', text: /From the new folder/ }))?.text).toContain('Working on')
  expect(await ui.find({ type: 'Text', text: /From the legacy folder/ })).toBeUndefined()
  // only the legacy log (a run started by an older plugin): it is read
  fake.files.delete(`${FILES}/log.md`)
  await poll()
  expect((await ui.find({ type: 'Text', text: /From the legacy folder/ }))?.text).toContain('Working on')
  await ui.unmount()
})

test('a linked .autopilot, or a linked log in it, is never read', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${FILES}/log.md`]: '# Goal\nPlanted\n', [`${FILES}/stop`]: 'stop=1\n' })
  fake.links.add(FILES)
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const poll = () => ui.press({ key: 'idle_limit-up' })
  await poll()
  expect(await ui.find({ type: 'Text', text: /Planted/ })).toBeUndefined()
  expect(await ui.find({ type: 'Button', key: 'stop' })).toBeTruthy()             // its stop file does not count
  fake.files.set(`${STATE}/log.md`, OLD_LOG)
  await poll()
  expect((await ui.find({ type: 'Text', text: /From the legacy folder/ }))?.text).toContain('Working on')
  fake.links.delete(FILES)
  fake.files.delete(`${FILES}/stop`)
  fake.links.add(`${FILES}/log.md`)
  await poll()
  expect(await ui.find({ type: 'Text', text: /Planted/ })).toBeUndefined()
  expect((await ui.find({ type: 'Text', text: /From the legacy folder/ }))?.text).toContain('Working on')
  await ui.unmount()
})

test('a stop request in either folder counts; the Stop button still writes the legacy file', async ($, on) => {
  const fake = fakeWorld(on, { [`${STATE}/on`]: FLAG, [`${FILES}/log.md`]: NEW_LOG })
  const ui = await $.ui.mount({ ...PANE, surface: 'desktop' })
  const poll = () => ui.press({ key: 'idle_limit-up' })
  await poll()
  expect(await ui.find({ type: 'Button', key: 'stop' })).toBeTruthy()
  fake.files.set(`${FILES}/stop`, 'stop=1\n')                                     // the model's own request
  await poll()
  expect((await ui.find({ type: 'Text', text: /Stopping/ }))?.text).toContain('finishes the current step')
  fake.files.delete(`${FILES}/stop`)
  await poll()
  await ui.press({ key: 'stop' })
  expect(fake.writes.filter(w => w.path.endsWith('/stop'))).toEqual([{ path: `${STATE}/stop`, text: 'stop=1\n' }])
  expect((await ui.find({ type: 'Text', text: /Stopping/ }))?.text).toContain('finishes the current step')
  await ui.unmount()
})

test('usage file: the status line format, only the windows seen, rewritten when changed or a minute old', () => {
  const live = { five: { pct: 23.5, reset: 2000 }, week: { pct: 41, reset: 9000 } }
  expect(usageFileText('', live, 100)).toBe('five_pct=23.5\nfive_reset=2000\nweek_pct=41\nweek_reset=9000\nupdated=100\n')
  const file = 'five_pct=23.5\nfive_reset=2000\nweek_pct=41\nweek_reset=9000\nupdated=100\n'
  expect(usageFileText(file, live, 159)).toBeNull()                            // same numbers, fresh
  expect(usageFileText(file, live, 160)).toContain('updated=160')              // same numbers, a minute old
  expect(usageFileText(file, { ...live, five: { pct: 24, reset: 2000 } }, 101)).toContain('five_pct=24\n')
  // A window the reading lacks keeps the file's values (written by the status line) while they are fresh,
  // and `updated=` keeps the time they were seen: it never vouches for figures the panel did not see.
  expect(usageFileText(file, { five: { pct: 30, reset: null } }, 101))
    .toBe('five_pct=30\nfive_reset=\nweek_pct=41\nweek_reset=9000\nupdated=100\n')
  const kept = usageFileText(file, { five: { pct: 30, reset: null } }, 101)!
  expect(usageFileText(kept, { five: { pct: 30, reset: null } }, 700)).toBeNull()   // no creeping refresh
  // Once stale, the unseen window is dropped and the figures the panel saw get a fresh `updated=`.
  expect(usageFileText(kept, { five: { pct: 31, reset: null } }, 1001))
    .toBe('five_pct=31\nfive_reset=\nweek_pct=\nweek_reset=\nupdated=1001\n')
  expect(usageFileText(file, {}, 500)).toBeNull()
  expect(usageFileText('five_pct=1\r\nupdated=x\r\n', live, 100)).toContain('updated=100')   // garbage updated=
})

test('a live reading writes the usage file the hook reads; a linked file is left alone', async ($, on) => {
  const fake = fakeWorld(on, {})
  const limits = [
    { kind: 'five_hour', percentUsed: 12.5, resetsAt: new Date(1_001_800 * 1000).toISOString() },
    { kind: 'seven_day', percentUsed: 30 },
  ]
  on('session.measure', () => ({ changed: [] }))   // the engine's own echo beneath the plugin
  const measure = (rateLimits: unknown[]) => ($.session as any).measure({ context: {}, rateLimits })
  await measure(limits)
  expect(fake.writes).toEqual([{ path: `${CFG}/autopilot-usage`, text: 'five_pct=12.5\nfive_reset=1001800\nweek_pct=30\nweek_reset=\nupdated=1000000\n' }])
  await measure(limits)
  expect(fake.writes.length).toBe(1)                                             // unchanged and fresh
  await measure([{ kind: 'spend_limit', percentUsed: 5 }])
  expect(fake.writes.length).toBe(1)                                             // nothing it knows
  fake.links.add(`${CFG}/autopilot-usage`)
  await measure([{ kind: 'five_hour', percentUsed: 99 }])
  expect(fake.writes.length).toBe(1)
})

test('notifications: only the owner, only for an unrequested stop or something new waiting', () => {
  const off = { ...SNAP, isOn: false }
  expect(noteFor(SNAP, off)).toBe('Autopilot stopped · Readiness: 40% (8 of 20)')
  expect(noteFor(SNAP, { ...off, readiness: null })).toBe('Autopilot stopped')
  expect(noteFor({ ...SNAP, isStopRequested: true }, off)).toBe('')        // stop pressed here
  expect(noteFor({ ...SNAP, isMine: false }, off)).toBe('')                // another session's run
  expect(noteFor(SNAP, { ...SNAP, waiting: 3 })).toBe('Autopilot needs you: a new item under "Waiting for you"')
  expect(noteFor(SNAP, { ...SNAP, waiting: 1 })).toBe('')
  expect(noteFor(SNAP, { ...SNAP, lang: 'ru', isOn: false, readiness: null })).toBe('Автопилот остановился')
  expect(noteFor(SNAP, SNAP)).toBe('')
})
