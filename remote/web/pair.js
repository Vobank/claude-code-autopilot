/* Pairing page: a private local file the server writes into the Claude config folder (never served over HTTP). */
'use strict';

const SUPPORTED = ['en', 'ru', 'zh-CN', 'es', 'pt-BR', 'de', 'fr', 'ja', 'ko', 'tr', 'pl', 'uk'];
function pickLang() {
  const tags = (navigator.languages && navigator.languages.length) ? navigator.languages : [navigator.language || 'en'];
  for (const tag of tags) {
    const p = String(tag).toLowerCase().split(/[-_]/)[0];
    if (p === 'zh') return 'zh-CN';   // zh, zh-Hans, zh-CN, zh-SG, ...
    if (p === 'pt') return 'pt-BR';
    const hit = SUPPORTED.find(l => l.toLowerCase() === p);
    if (hit) return hit;
  }
  return 'en';
}

const PAIR = {
  ru: {
    docTitle: 'Подключение телефона — Autopilot Remote',
    h: 'Подключение телефона',
    intro: 'Отсканируй один из кодов телефоном. Телефон и компьютер должны быть в одной сети (или связаны через Tailscale). Эта страница — личный файл на этом компьютере: никому её не показывай.',
    hApp: 'Android-приложение',
    appNote: 'Сначала установи APK из GitHub Releases, затем отсканируй камерой телефона.',
    hWeb: 'Браузер / главный экран',
    webNote: 'Откроется в браузере; затем «Добавить на главный экран».',
    linkLabel: 'Ссылка сопряжения (никому не показывай — она даёт управление автопилотом):',
    missing: 'Нет данных сопряжения: запусти сервер заново.',
  },
  'zh-CN': {
    docTitle: '手机配对 — Autopilot Remote',
    h: '手机配对',
    intro: '用手机扫描其中一个二维码。手机和电脑必须在同一网络中(或通过 Tailscale 连接)。此页面是这台电脑上的私人文件:请勿分享。',
    hApp: 'Android 应用',
    appNote: '请先从 GitHub Releases 安装 APK,然后用手机相机扫描。',
    hWeb: '浏览器 / 主屏幕',
    webNote: '在浏览器中打开,然后选择“添加到主屏幕”。',
    linkLabel: '配对链接(请保密,它可控制 Autopilot):',
    missing: '缺少配对数据:请重新启动服务器。',
  },
  es: {
    docTitle: 'Emparejar el teléfono — Autopilot Remote',
    h: 'Emparejar el teléfono',
    intro: 'Escanea uno de los códigos con el teléfono. El teléfono y el ordenador deben estar en la misma red (o conectados mediante Tailscale). Esta página es un archivo privado de este ordenador: no la compartas.',
    hApp: 'App de Android',
    appNote: 'Primero instala el APK desde GitHub Releases y luego escanea con la cámara del teléfono.',
    hWeb: 'Navegador / pantalla de inicio',
    webNote: 'Se abre en el navegador; luego usa «Añadir a la pantalla de inicio».',
    linkLabel: 'Enlace de emparejamiento (mantenlo en privado: da control sobre autopilot):',
    missing: 'Faltan los datos de emparejamiento: vuelve a iniciar el servidor.',
  },
  'pt-BR': {
    docTitle: 'Parear o celular — Autopilot Remote',
    h: 'Parear o celular',
    intro: 'Escaneie um dos códigos com o celular. O celular e o computador precisam estar na mesma rede (ou conectados pelo Tailscale). Esta página é um arquivo privado deste computador: não a compartilhe.',
    hApp: 'App Android',
    appNote: 'Primeiro instale o APK do GitHub Releases e depois escaneie com a câmera do celular.',
    hWeb: 'Navegador / tela inicial',
    webNote: 'Abre no navegador; depois use “Adicionar à tela inicial”.',
    linkLabel: 'Link de pareamento (mantenha em sigilo: ele dá controle do autopilot):',
    missing: 'Dados de pareamento ausentes: inicie o servidor novamente.',
  },
  de: {
    docTitle: 'Handy koppeln — Autopilot Remote',
    h: 'Handy koppeln',
    intro: 'Scanne einen der Codes mit dem Handy. Handy und Computer müssen im selben Netzwerk sein (oder über Tailscale verbunden). Diese Seite ist eine private Datei auf diesem Computer: Gib sie nicht weiter.',
    hApp: 'Android-App',
    appNote: 'Installiere zuerst die APK von GitHub Releases und scanne dann mit der Handykamera.',
    hWeb: 'Browser / Startbildschirm',
    webNote: 'Öffnet sich im Browser; wähle dann „Zum Startbildschirm hinzufügen“.',
    linkLabel: 'Kopplungslink (geheim halten, er gewährt Kontrolle über Autopilot):',
    missing: 'Kopplungsdaten fehlen: Starte den Server neu.',
  },
  fr: {
    docTitle: 'Appairer le téléphone — Autopilot Remote',
    h: 'Appairer le téléphone',
    intro: 'Scannez l’un des codes avec le téléphone. Le téléphone et l’ordinateur doivent être sur le même réseau (ou reliés via Tailscale). Cette page est un fichier privé sur cet ordinateur : ne la partagez pas.',
    hApp: 'Appli Android',
    appNote: 'Installez d’abord l’APK depuis GitHub Releases, puis scannez avec l’appareil photo du téléphone.',
    hWeb: 'Navigateur / écran d’accueil',
    webNote: 'S’ouvre dans le navigateur ; utilisez ensuite « Ajouter à l’écran d’accueil ».',
    linkLabel: 'Lien d’appairage (gardez-le privé : il donne le contrôle de l’autopilot) :',
    missing: 'Données d’appairage manquantes : redémarrez le serveur.',
  },
  ja: {
    docTitle: 'スマートフォンのペアリング — Autopilot Remote',
    h: 'スマートフォンのペアリング',
    intro: 'どちらかのコードをスマートフォンでスキャンしてください。スマートフォンとパソコンは同じネットワーク(または Tailscale 経由)に接続されている必要があります。このページはこのパソコン上の非公開ファイルです。他の人に見せないでください。',
    hApp: 'Android アプリ',
    appNote: '先に GitHub Releases から APK をインストールし、スマートフォンのカメラでスキャンします。',
    hWeb: 'ブラウザ / ホーム画面',
    webNote: 'ブラウザで開き、「ホーム画面に追加」を選びます。',
    linkLabel: 'ペアリングリンク(Autopilot を操作できるため、他人に見せないでください):',
    missing: 'ペアリングデータがありません。サーバーを起動し直してください。',
  },
  ko: {
    docTitle: '휴대폰 페어링 — Autopilot Remote',
    h: '휴대폰 페어링',
    intro: '코드 중 하나를 휴대폰으로 스캔하세요. 휴대폰과 컴퓨터가 같은 네트워크(또는 Tailscale)에 있어야 합니다. 이 페이지는 이 컴퓨터의 비공개 파일이므로 공유하지 마세요.',
    hApp: 'Android 앱',
    appNote: '먼저 GitHub Releases에서 APK를 설치한 뒤 휴대폰 카메라로 스캔하세요.',
    hWeb: '브라우저 / 홈 화면',
    webNote: '브라우저에서 열린 뒤 “홈 화면에 추가”를 사용하세요.',
    linkLabel: '페어링 링크 (Autopilot을 제어할 수 있으니 공개하지 마세요):',
    missing: '페어링 데이터가 없습니다. 서버를 다시 시작하세요.',
  },
  tr: {
    docTitle: 'Telefonu eşleştir — Autopilot Remote',
    h: 'Telefonu eşleştir',
    intro: 'Kodlardan birini telefonunla tara. Telefon ve bilgisayar aynı ağda olmalı (veya Tailscale ile bağlı). Bu sayfa bu bilgisayardaki özel bir dosyadır: kimseyle paylaşma.',
    hApp: 'Android uygulaması',
    appNote: 'Önce GitHub Releases’ten APK’yı kur, sonra telefon kamerasıyla tara.',
    hWeb: 'Tarayıcı / ana ekran',
    webNote: 'Tarayıcıda açılır; ardından “Ana ekrana ekle”yi kullan.',
    linkLabel: 'Eşleştirme bağlantısı (gizli tut: autopilot’un kontrolünü verir):',
    missing: 'Eşleştirme verisi yok: sunucuyu yeniden başlat.',
  },
  pl: {
    docTitle: 'Parowanie telefonu — Autopilot Remote',
    h: 'Parowanie telefonu',
    intro: 'Zeskanuj telefonem jeden z kodów. Telefon i komputer muszą być w tej samej sieci (lub połączone przez Tailscale). Ta strona to prywatny plik na tym komputerze: nikomu jej nie udostępniaj.',
    hApp: 'Aplikacja na Androida',
    appNote: 'Najpierw zainstaluj plik APK z GitHub Releases, potem zeskanuj aparatem telefonu.',
    hWeb: 'Przeglądarka / ekran główny',
    webNote: 'Otworzy się w przeglądarce; potem wybierz „Dodaj do ekranu głównego”.',
    linkLabel: 'Link parowania (nie udostępniaj: daje kontrolę nad autopilotem):',
    missing: 'Brak danych parowania: uruchom serwer ponownie.',
  },
  uk: {
    docTitle: 'Підключення телефона — Autopilot Remote',
    h: 'Підключення телефона',
    intro: 'Скануй телефоном один із кодів. Телефон і комп’ютер мають бути в одній мережі (або з’єднані через Tailscale). Ця сторінка — особистий файл на цьому комп’ютері: нікому її не показуй.',
    hApp: 'Android-застосунок',
    appNote: 'Спершу встанови APK з GitHub Releases, потім скануй камерою телефона.',
    hWeb: 'Браузер / головний екран',
    webNote: 'Відкриється в браузері; потім обери «Додати на головний екран».',
    linkLabel: 'Посилання сполучення (нікому не показуй — воно дає керування автопілотом):',
    missing: 'Немає даних сполучення: запусти сервер знову.',
  },
};
const lang = pickLang();
if (PAIR[lang]) {   // English is the page's own text
  const P = PAIR[lang];
  document.documentElement.lang = lang;
  const set = (id, text) => { document.getElementById(id).textContent = text; };
  document.title = P.docTitle;
  ['h', 'intro', 'hApp', 'appNote', 'hWeb', 'webNote', 'linkLabel'].forEach(id => set(id, P[id]));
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
  const missing = (PAIR[lang] && PAIR[lang].missing) || 'Pairing data missing: start the server again.';
  e.textContent = missing + ' (' + String(err.message || err) + ')';
}
