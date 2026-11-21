/* Pairing page: a private local file the server writes into the Claude config folder (never served over HTTP). */
'use strict';

const RU = (navigator.language || '').toLowerCase().startsWith('ru');
if (RU) {
  document.documentElement.lang = 'ru';
  const set = (id, text) => { document.getElementById(id).textContent = text; };
  document.title = 'Подключение телефона — Autopilot Remote';
  set('h', 'Подключение телефона');
  set('intro', 'Отсканируй один из кодов телефоном. Телефон и компьютер должны быть в одной сети (или связаны через Tailscale). Эта страница — личный файл на этом компьютере: никому её не показывай.');
  set('hApp', 'Android-приложение');
  set('appNote', 'Сначала установи APK из GitHub Releases, затем отсканируй камерой телефона.');
  set('hWeb', 'Браузер / главный экран');
  set('webNote', 'Откроется в браузере; затем «Добавить на главный экран».');
  set('linkLabel', 'Ссылка сопряжения (никому не показывай — она даёт управление автопилотом):');
}

function draw(id, text) {
  const el = document.getElementById(id);
  el.replaceChildren();
  // eslint-disable-next-line no-undef
  new QRCode(el, { text, width: 220, height: 220, correctLevel: QRCode.CorrectLevel.M });
}

try {
  // Written into this private local file by the server; never served over the network.
  const info = JSON.parse(document.getElementById('pair-data').textContent);
  // The Android app registers the autopilotremote:// scheme; the browser code is a plain link.
  const appLink = `autopilotremote://pair?url=${encodeURIComponent(info.origin)}&token=${encodeURIComponent(info.token)}`;
  draw('qrWeb', info.url);
  draw('qrApp', appLink);
  document.getElementById('link').textContent = info.url;
} catch (err) {
  const e = document.getElementById('err');
  e.hidden = false;
  e.textContent = 'Pairing data missing: start the server again. (' + String(err.message || err) + ')';
}
