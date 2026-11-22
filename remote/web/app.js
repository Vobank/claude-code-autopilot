/* Autopilot Remote — phone app. Talks only to the server it was loaded from. */
'use strict';

const POLL_MS = 5000;
const MAX_BACKOFF_MS = 60000;
// The Android app runs this page from its own files (file://) and passes the computer's address as ?api=;
// in a browser the page comes from the computer itself and calls it same-origin.
const API_BASE = location.protocol === 'file:' ? (new URLSearchParams(location.search).get('api') || '') : '';
// One token per computer in the Android app (all its pages share one file:// storage).
const TOKEN_KEY = 'autopilot-remote-token' + (API_BASE ? ':' + API_BASE : '');

const I18N = {
  en: {
    title: 'Autopilot', pairTitle: 'Connect to your computer',
    pairStep1: 'On the computer, run the autopilot remote server.',
    pairStep2: 'Open the pairing page it prints and scan the QR code with this phone.',
    pairOr: 'Or paste the pairing link here:', pairBtn: 'Connect', pairBad: 'This is not a pairing link (it ends with #pair=…).',
    five: '5-hour limit', week: 'Weekly limit', resets: 'resets {t}', readiness: 'Readiness', next: 'Working on',
    lastDone: 'Last done', deadline: 'Deadline', activity: 'Last log update', instruction: 'Instruction for Claude',
    instructionPh: 'Instruction for Claude…', send: 'Send', openLog: 'Open log', stop: 'Stop autopilot', close: 'Close',
    cancel: 'Cancel', stopConfirm: 'Stop', on: 'running', off: 'off', stopping: 'stopping…',
    confirmStop: 'Stop autopilot in “{p}”? Claude finishes the current step, commits and writes a summary.',
    sent: 'Sent. Claude gets it at the next step.', stopSent: 'Stop requested. Autopilot finishes the current step.',
    pending: '{n} message(s) waiting for the next step', waiting: 'Waiting for you ({n})',
    connected: 'connected', offline: 'no connection', unauthorized: 'pairing expired',
    updated: 'updated {t}', repairHint: 'This computer no longer accepts the app: scan its pairing code again.',
    restarting: 'The computer just restarted the server: try again in a few seconds.',
    pairOther: 'Pair with another computer', none: '—', noProjects: 'No projects. Start the server with --project <folder>.',
    offHint: 'Autopilot is off here. Use Remote Control in the Claude app to talk to an idle session.',
    ago: '{n} ago', in: 'in {n}', passed: 'passed', min: 'min', h: 'h', d: 'd', s: 's', repair: 'Pair again',
    notPaired: 'not connected',
    err_not_running: 'Autopilot is not running in this project.', err_starting: 'Autopilot is just starting: try again in a minute.',
    err_empty: 'The message is empty.', err_too_long: 'The message is too long (at most 2000 characters).',
    err_too_many: 'Too many messages are waiting: wait for the next step.', err_link: 'The computer refused to write through a link.',
    err_unknown_project: 'The computer no longer watches this project.', err_write_failed: 'The computer could not save it (disk or permissions).',
    err_throttled: 'Too many failed attempts: try again later.', err_network: 'The computer cannot be reached.',
  },
  ru: {
    title: 'Автопилот', pairTitle: 'Подключение к компьютеру',
    pairStep1: 'На компьютере запусти сервер autopilot remote.',
    pairStep2: 'Открой страницу сопряжения, которую он покажет, и отсканируй QR-код этим телефоном.',
    pairOr: 'Или вставь ссылку сопряжения:', pairBtn: 'Подключить', pairBad: 'Это не ссылка сопряжения (она заканчивается на #pair=…).',
    five: 'Лимит 5 часов', week: 'Недельный лимит', resets: 'сброс {t}', readiness: 'Готовность', next: 'Сейчас делает',
    lastDone: 'Последнее сделанное', deadline: 'Срок', activity: 'Журнал обновлён', instruction: 'Указание для Claude',
    instructionPh: 'Указание для Claude…', send: 'Отправить', openLog: 'Журнал', stop: 'Остановить автопилот', close: 'Закрыть',
    cancel: 'Отмена', stopConfirm: 'Остановить', on: 'работает', off: 'выключен', stopping: 'останавливается…',
    confirmStop: 'Остановить автопилот в «{p}»? Claude доделает текущий шаг, сделает коммит и напишет итог.',
    sent: 'Отправлено. Claude получит на следующем шаге.', stopSent: 'Остановка запрошена. Автопилот доделает текущий шаг.',
    pending: 'Ждут следующего шага: {n}', waiting: 'Ждёт тебя ({n})',
    connected: 'на связи', offline: 'нет связи', unauthorized: 'нужно заново подключить',
    updated: 'обновлено {t}', repairHint: 'Компьютер больше не принимает приложение: отсканируй его код сопряжения заново.',
    restarting: 'На компьютере только что перезапустился сервер: попробуй через несколько секунд.',
    pairOther: 'Подключить другой компьютер', none: '—', noProjects: 'Нет проектов. Запусти сервер с --project <папка>.',
    offHint: 'Здесь автопилот выключен. Чтобы поговорить с сессией, используй Remote Control в приложении Claude.',
    ago: '{n} назад', in: 'через {n}', passed: 'истёк', min: 'мин', h: 'ч', d: 'д', s: 'с', repair: 'Подключить заново',
    notPaired: 'не подключено',
    err_not_running: 'В этом проекте автопилот не запущен.', err_starting: 'Автопилот только запускается: попробуй через минуту.',
    err_empty: 'Сообщение пустое.', err_too_long: 'Сообщение слишком длинное (не больше 2000 символов).',
    err_too_many: 'Слишком много сообщений ждут доставки: дождись следующего шага.', err_link: 'Компьютер отказался писать через ссылку.',
    err_unknown_project: 'Компьютер больше не следит за этим проектом.', err_write_failed: 'Компьютер не смог сохранить (диск или права).',
    err_throttled: 'Слишком много неудачных попыток: попробуй позже.', err_network: 'Компьютер недоступен.',
  },
};
const lang = (navigator.language || 'en').toLowerCase().startsWith('ru') ? 'ru' : 'en';
const L = I18N[lang];
const t = (key, vars) => (L[key] || I18N.en[key] || key).replace(/\{(\w+)\}/g, (_, k) => (vars && k in vars ? vars[k] : ''));

const $ = (sel, root = document) => root.querySelector(sel);
const storage = {
  get() { try { return localStorage.getItem(TOKEN_KEY) || ''; } catch { return ''; } },
  set(v) { try { localStorage.setItem(TOKEN_KEY, v); } catch { /* private mode: token lives in memory */ } memToken = v; },
  clear() { try { localStorage.removeItem(TOKEN_KEY); } catch { /* ignore */ } memToken = ''; },
};
let memToken = '';
const token = () => storage.get() || memToken;

let timer = null;
let backoff = POLL_MS;
let lastState = null;

function applyI18n(root = document) {
  document.documentElement.lang = lang;
  root.querySelectorAll('[data-i18n]').forEach(el => { el.textContent = t(el.dataset.i18n); });
  root.querySelectorAll('[data-i18n-placeholder]').forEach(el => { el.placeholder = t(el.dataset.i18nPlaceholder); });
}

function toast(msg) {
  const el = $('#toast');
  el.textContent = msg;
  el.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { el.hidden = true; }, 3500);
}

function setConn(kind, text) {
  const el = $('#conn');
  el.className = 'conn ' + kind;
  $('#connText').textContent = text;
}

function span(sec) {
  sec = Math.max(0, Math.round(sec));
  if (sec < 60) return `${sec} ${t('s')}`;
  const m = Math.round(sec / 60);
  if (m < 60) return `${m} ${t('min')}`;
  const h = Math.floor(m / 60);
  if (h < 24) return `${h} ${t('h')} ${String(m % 60).padStart(2, '0')} ${t('min')}`;
  return `${Math.floor(h / 24)} ${t('d')} ${h % 24} ${t('h')}`;
}
const clock = epoch => new Date(epoch * 1000).toLocaleString(lang, { weekday: 'short', hour: '2-digit', minute: '2-digit' });

// ---------------------------------------------------------------- pairing
function takePairingFromUrl() {
  const m = /[#&]pair=([A-Za-z0-9_-]{32,128})/.exec(location.hash);
  if (!m) return false;
  storage.set(m[1]);
  history.replaceState(null, '', location.pathname + location.search);   // drop the token, keep ?api=
  return true;
}

function showPair(message) {
  stopPolling();
  $('#pairView').hidden = false;
  $('#limits').hidden = true;
  $('#projects').replaceChildren();
  $('#footer').textContent = '';
  const err = $('#pairError');
  err.hidden = !message;
  err.textContent = message || '';
  if (token()) setConn('bad', t('unauthorized')); else setConn('', t('notPaired'));   // a first visit is not an error
}

$('#pairForm').addEventListener('submit', e => {
  e.preventDefault();
  const raw = $('#pairInput').value.trim();
  let url;
  try { url = new URL(raw); } catch { url = null; }
  const m = url && /[#&]pair=([A-Za-z0-9_-]{32,128})/.exec(url.hash);
  if (!m) { $('#pairError').hidden = false; $('#pairError').textContent = t('pairBad'); return; }
  if (location.protocol === 'file:') {   // inside the Android app: let the app store the computer and confirm it
    location.href = `autopilotremote://pair?url=${encodeURIComponent(url.origin)}&token=${encodeURIComponent(m[1])}`;
    return;
  }
  if (url.origin !== location.origin) { location.href = url.href; return; }   // pairing for another server: go there
  storage.set(m[1]);
  $('#pairView').hidden = true;
  startPolling(0);
});

// ---------------------------------------------------------------- API
// Every call is signed (sign.js): the token itself never leaves the phone.
let clockOffsetMs = 0;   // computer's clock minus the phone's, learned from a signed 401 reply
async function api(path, body, retried) {
  const method = body === undefined ? 'GET' : 'POST';
  const payload = body === undefined ? '' : JSON.stringify(body);
  const headers = ArSign.headers(token(), method, path, payload, Date.now() + clockOffsetMs);
  const opts = { method, headers, cache: 'no-store' };
  if (body !== undefined) {
    opts.headers['Content-Type'] = 'application/json';
    opts.body = payload;
  }
  let res;
  try {
    res = await fetch(API_BASE + path, opts);
  } catch (cause) {   // "Failed to fetch" and friends: say it in the app's language
    const e = new Error(cause && cause.message || 'network'); e.code = 'network'; throw e;
  }
  let data = null;
  try { data = await res.json(); } catch { /* not JSON */ }
  if (res.status === 401) {
    if (!retried) {
      // A wrong phone clock fails the signature: adopt the computer's time only if it is signed with our
      // token over our nonce (a man in the middle cannot fake it), then try once more before unpairing.
      const n = data && data.now;
      if (typeof n === 'number' && typeof data.now_sig === 'string'
          && data.now_sig === ArSign.hmacHex(token(), `clock\n${headers['X-AR-Nonce']}\n${n}`)) {
        clockOffsetMs = n * 1000 - Date.now();
      }
      return api(path, body, true);
    }
    const e = new Error('unauthorized'); e.status = 401; throw e;
  }
  if (!res.ok) {
    const e = new Error((data && data.error) || `HTTP ${res.status}`);
    e.status = res.status;
    e.code = data && typeof data.code === 'string' ? data.code : '';
    throw e;
  }
  return data;
}

// ---------------------------------------------------------------- rendering
function setBar(id, pct, limitPct) {
  const bar = $(id);
  bar.style.width = (pct == null ? 0 : Math.min(100, pct)) + '%';
  bar.className = pct == null ? '' : pct >= limitPct ? 'bad' : pct >= limitPct - 15 ? 'warn' : '';
}

function renderLimits(l, now) {
  $('#limits').hidden = false;
  $('#fiveVal').textContent = l.five_pct == null ? t('none') : l.five_pct + '%';
  $('#weekVal').textContent = l.week_pct == null ? t('none') : l.week_pct + '%';
  setBar('#fiveBar', l.five_pct, l.lim5 || 70);   // thresholds from autopilot.conf, as the Stop hook uses them
  setBar('#weekBar', l.week_pct, l.limw || 70);
  $('#fiveReset').textContent = l.five_pct != null && l.five_reset ? t('resets', { t: clock(l.five_reset) }) : '';
  $('#weekReset').textContent = l.week_pct != null && l.week_reset ? t('resets', { t: clock(l.week_reset) }) : '';
}

function fact(card, cls, value) {
  const el = $('.' + cls, card);
  el.hidden = !value;
  if (value) $('dd', el).textContent = value;
}

const cards = new Map();      // project id -> its card, kept across refreshes: typing and open sections survive
const projects = new Map();   // project id -> latest data from the computer

function draftKey(id) { return 'draft:' + API_BASE + ':' + id; }
function loadDraft(id) { try { return sessionStorage.getItem(draftKey(id)) || ''; } catch { return ''; } }
function saveDraft(id, text) {
  try { if (text) sessionStorage.setItem(draftKey(id), text); else sessionStorage.removeItem(draftKey(id)); } catch { /* no storage */ }
}

function createCard(id) {
  const card = $('#projectTpl').content.firstElementChild.cloneNode(true);
  applyI18n(card);
  card.dataset.id = id;
  const form = $('.send', card);
  const area = $('textarea', form);
  const btn = $('button', form);
  area.value = loadDraft(id);   // unsent text survives reloads and the app being killed in the background
  area.addEventListener('input', () => saveDraft(id, area.value));
  form.addEventListener('submit', async e => {
    e.preventDefault();
    const raw = area.value;
    const text = raw.trim();
    if (!text || form.dataset.busy) return;   // one send at a time
    form.dataset.busy = '1';
    btn.disabled = true;
    try {
      await api('/api/message', { id, text });
      // Keep whatever was typed while the message was on its way.
      area.value = area.value.startsWith(raw) ? area.value.slice(raw.length).trimStart() : area.value;
      saveDraft(id, area.value);
      toast(t('sent'));
      refresh();
    } catch (err) {
      handleError(err, true);
    } finally {
      delete form.dataset.busy;
      btn.disabled = false;
    }
  });
  $('.stopBtn', card).addEventListener('click', async () => {
    const p = projects.get(id);
    if (!p || !(await confirmStop(p.name))) return;
    try {
      await api('/api/stop', { id });
      toast(t('stopSent'));
      refresh();
    } catch (err) {
      handleError(err, true);
    }
  });
  $('.logBtn', card).addEventListener('click', () => { const p = projects.get(id); if (p) openLog(p); });
  return card;
}

/** Updates a card in place: the text box, its cursor and an open "Waiting for you" section are left alone. */
function updateCard(card, p, now) {
  $('.pname', card).textContent = p.name;
  const badge = $('.badge', card);
  badge.textContent = p.on ? (p.stop_requested ? t('stopping') : t('on')) : t('off');
  badge.className = 'badge ' + (p.on ? (p.stop_requested ? 'stopping' : 'on') : '');
  const goal = $('.goal', card);
  goal.textContent = p.goal || '';
  goal.hidden = !p.goal;
  fact(card, 'readiness', p.readiness);
  fact(card, 'next', p.next);
  fact(card, 'done', p.last_done);
  fact(card, 'deadline', p.on && p.until ? (p.until > now ? t('in', { n: span(p.until - now) }) + ' · ' + clock(p.until) : t('passed')) : '');
  fact(card, 'activity', p.log_age_s != null ? t('ago', { n: span(p.log_age_s) }) : '');
  const waiting = $('.waiting', card);
  const items = p.waiting || [];
  waiting.hidden = items.length === 0;
  $('summary', waiting).textContent = t('waiting', { n: items.length });
  const ul = $('ul', waiting);
  if (ul.dataset.items !== JSON.stringify(items)) {
    ul.dataset.items = JSON.stringify(items);
    ul.replaceChildren(...items.map(x => { const li = document.createElement('li'); li.textContent = x; return li; }));
  }
  const form = $('.send', card);
  $('.hint', form).textContent = p.inbox_pending ? t('pending', { n: p.inbox_pending }) : '';
  form.hidden = !p.on;                       // instructions reach Claude only through a running autopilot
  $('.offhint', card).hidden = p.on;
  $('.stopBtn', card).hidden = !p.on || p.stop_requested;
}

function render(state) {
  lastState = state;
  $('#pairView').hidden = true;
  renderLimits(state.limits || {}, state.now);
  const list = $('#projects');
  const ids = (state.projects || []).map(p => p.id);
  for (const p of state.projects || []) {
    projects.set(p.id, p);
    if (!cards.has(p.id)) cards.set(p.id, createCard(p.id));
    updateCard(cards.get(p.id), p, state.now);
  }
  for (const id of [...cards.keys()]) {
    if (!ids.includes(id)) { cards.get(id).remove(); cards.delete(id); projects.delete(id); }
  }
  const shown = [...list.children].map(el => el.dataset.id || '');
  if (shown.join('|') !== ids.join('|')) {   // re-order only when needed: moving a node would drop the focus
    if (ids.length) {
      list.replaceChildren(...ids.map(id => cards.get(id)));
    } else {
      const empty = document.createElement('p');
      empty.className = 'muted center';
      empty.textContent = t('noProjects');
      list.replaceChildren(empty);
    }
  }
  $('#footer').textContent = t('updated', { t: new Date(state.now * 1000).toLocaleTimeString(lang, { hour: '2-digit', minute: '2-digit', second: '2-digit' }) }) + ' · v' + state.version;
  setConn('ok', t('connected'));
}

function confirmStop(name) {
  const dlg = $('#confirmDialog');
  $('#confirmText').textContent = t('confirmStop', { p: name });
  return new Promise(resolve => {
    // returnValue survives a closed dialog: a close without a value (Android Back, Esc) must not reuse
    // the "yes" of an earlier confirmation and send a second stop.
    dlg.returnValue = '';
    dlg.addEventListener('close', () => resolve(dlg.returnValue === 'yes'), { once: true });
    dlg.showModal();
  });
}

async function openLog(p) {
  $('#logTitle').textContent = p.name;
  $('#logText').textContent = '…';
  $('#logDialog').showModal();
  try {
    const data = await api('/api/log?id=' + encodeURIComponent(p.id));
    $('#logText').textContent = data.log || t('none');
  } catch (err) {
    $('#logText').textContent = errText(err);
  }
}

// The server sends an error code next to its English text: show the code's translation when there is one.
function errText(err) {
  if (err && err.status === 401) return t('repairHint');
  const key = err && err.code ? 'err_' + err.code : '';
  if (key && (L[key] || I18N.en[key])) return t(key);
  return (err && err.message) || String(err);
}

// ---------------------------------------------------------------- polling
function handleError(err, loud) {
  // A rejected signature does not unpair: it may be a server restart or a clock being corrected. The user
  // re-pairs when the computer's token really changed (scanning a new code replaces this one).
  if (err && err.status === 401) { setConn('bad', t('unauthorized')); if (loud) toast(t('repairHint')); return; }
  if (err && err.status === 503) { setConn('bad', t('offline')); if (loud) toast(t('restarting')); return; }
  setConn('bad', t('offline'));
  if (loud) toast(errText(err));
}

async function refresh() {
  if (!token()) { showPair(); return; }
  try {
    render(await api('/api/status'));
    backoff = POLL_MS;
  } catch (err) {
    handleError(err, false);
    backoff = Math.min(MAX_BACKOFF_MS, backoff * 2);
  }
  schedule();
}

function schedule() {
  clearTimeout(timer);
  if (!document.hidden) timer = setTimeout(refresh, backoff);
}
function stopPolling() { clearTimeout(timer); timer = null; }
function startPolling(delay) { clearTimeout(timer); timer = setTimeout(refresh, delay); }

document.addEventListener('visibilitychange', () => { if (document.hidden) stopPolling(); else startPolling(0); });
window.addEventListener('online', () => startPolling(0));

// ---------------------------------------------------------------- start
applyI18n();
if (API_BASE) {   // Android app: a way to re-pair from inside, even when the computer is unreachable
  const a = $('#pairOther');
  a.hidden = false;
  a.textContent = t('pairOther');
}
takePairingFromUrl();
window.addEventListener('hashchange', () => { if (takePairingFromUrl()) { $('#pairView').hidden = true; startPolling(0); } });
setConn('', '…');
if (token()) startPolling(0); else showPair();
if ('serviceWorker' in navigator && window.isSecureContext) {
  navigator.serviceWorker.register('sw.js').catch(() => { /* optional: offline shell only */ });
}
