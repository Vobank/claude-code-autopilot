/* Pairing page: a private local file the server writes into the Claude config folder (never served over HTTP). */
'use strict';

const SUPPORTED = ['en', 'ru', 'zh-CN', 'es', 'pt-BR', 'de', 'fr', 'it', 'ja', 'ko', 'tr', 'pl', 'uk'];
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
    intro: 'Отсканируйте один из кодов телефоном. Телефон и компьютер должны быть в одной сети (или связаны через Tailscale). Эта страница — личный файл на этом компьютере: никому её не показывайте.',
    hApp: 'Android-приложение',
    scanTip: 'Сканируйте камерой телефона или сканером QR и откройте ссылку в браузере — не ищите её в поиске.',
    appToggle: 'У меня установлено Android-приложение',
    appNote: 'Сначала установите APK из GitHub Releases — без него этот код откроет поиск в интернете.',
    hWeb: 'Браузер / главный экран',
    webNote: 'Откроется в браузере; затем «Добавить на главный экран».',
    linkLabel: 'Ссылка сопряжения (никому не показывайте — она даёт управление автопилотом):',
    missing: 'Нет данных сопряжения: запустите сервер заново.',
  },
  'zh-CN': {
    docTitle: '手机配对 — Autopilot Remote',
    h: '手机配对',
    intro: '用手机扫描其中一个二维码。手机和电脑必须在同一网络中(或通过 Tailscale 连接)。此页面是这台电脑上的私人文件:请勿分享。',
    hApp: 'Android 应用',
    scanTip: '用手机相机或二维码扫描器扫描,并在浏览器中打开链接,不要去搜索它。',
    appToggle: '我已安装 Android 应用',
    appNote: '请先从 GitHub Releases 安装 APK,否则此二维码会打开网页搜索。',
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
    scanTip: 'Escanea con la cámara del teléfono o un lector de QR y abre el enlace en el navegador: no lo busques.',
    appToggle: 'Tengo la app de Android instalada',
    appNote: 'Primero instala el APK desde GitHub Releases: sin él este código abre una búsqueda web.',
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
    scanTip: 'Escaneie com a câmera do celular ou um leitor de QR e abra o link no navegador — não o pesquise.',
    appToggle: 'Tenho o app Android instalado',
    appNote: 'Primeiro instale o APK do GitHub Releases — sem ele este código abre uma busca na web.',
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
    scanTip: 'Mit der Handykamera oder einem QR-Scanner scannen und den Link im Browser öffnen — nicht danach suchen.',
    appToggle: 'Ich habe die Android-App installiert',
    appNote: 'Installiere zuerst die APK von GitHub Releases — ohne sie öffnet dieser Code eine Websuche.',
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
    scanTip: 'Scannez avec l’appareil photo du téléphone ou un lecteur de QR et ouvrez le lien dans le navigateur — ne le recherchez pas.',
    appToggle: 'J’ai installé l’appli Android',
    appNote: 'Installez d’abord l’APK depuis GitHub Releases — sans lui, ce code ouvre une recherche web.',
    hWeb: 'Navigateur / écran d’accueil',
    webNote: 'S’ouvre dans le navigateur ; utilisez ensuite « Ajouter à l’écran d’accueil ».',
    linkLabel: 'Lien d’appairage (gardez-le privé : il donne le contrôle de l’autopilot) :',
    missing: 'Données d’appairage manquantes : redémarrez le serveur.',
  },
  it: {
    docTitle: 'Abbina il telefono — Autopilot Remote',
    h: 'Abbina il telefono',
    intro: 'Inquadra uno dei codici con il telefono. Telefono e computer devono essere sulla stessa rete (oppure collegati tramite Tailscale). Questa pagina è un file privato su questo computer: non condividerla.',
    hApp: 'App Android',
    scanTip: 'Inquadra con la fotocamera del telefono o con un lettore di codici QR e apri il link nel browser — non cercarlo.',
    appToggle: 'Ho installato l’app Android',
    appNote: 'Installa prima l’APK da GitHub Releases — senza, questo codice apre una ricerca sul web.',
    hWeb: 'Browser / schermata Home',
    webNote: 'Si apre nel browser; poi scegli «Aggiungi alla schermata Home».',
    linkLabel: 'Link di abbinamento (tienilo segreto, dà il controllo di Autopilot):',
    missing: 'Dati di abbinamento mancanti: riavvia il server.',
  },
  ja: {
    docTitle: 'スマートフォンのペアリング — Autopilot Remote',
    h: 'スマートフォンのペアリング',
    intro: 'どちらかのコードをスマートフォンでスキャンしてください。スマートフォンとパソコンは同じネットワーク(または Tailscale 経由)に接続されている必要があります。このページはこのパソコン上の非公開ファイルです。他の人に見せないでください。',
    hApp: 'Android アプリ',
    scanTip: 'スマートフォンのカメラまたは QR スキャナーでスキャンし、リンクはブラウザで開いてください(検索しないでください)。',
    appToggle: 'Android アプリをインストール済み',
    appNote: '先に GitHub Releases から APK をインストールしてください。インストールしていないと、このコードはウェブ検索を開きます。',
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
    scanTip: '휴대폰 카메라나 QR 스캐너로 스캔하고 링크를 브라우저에서 여세요. 검색하지 마세요.',
    appToggle: 'Android 앱을 설치했습니다',
    appNote: '먼저 GitHub Releases에서 APK를 설치하세요. 설치하지 않으면 이 코드는 웹 검색을 엽니다.',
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
    scanTip: 'Telefon kamerası veya QR tarayıcıyla tara ve bağlantıyı tarayıcıda aç — aratma.',
    appToggle: 'Android uygulaması kurulu',
    appNote: 'Önce GitHub Releases’ten APK’yı kur — kurmazsan bu kod web araması açar.',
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
    scanTip: 'Zeskanuj aparatem telefonu lub skanerem QR i otwórz link w przeglądarce — nie wyszukuj go.',
    appToggle: 'Mam zainstalowaną aplikację na Androida',
    appNote: 'Najpierw zainstaluj plik APK z GitHub Releases — bez niego ten kod otworzy wyszukiwanie w sieci.',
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
    scanTip: 'Скануй камерою телефона або сканером QR і відкрий посилання в браузері — не шукай його в пошуку.',
    appToggle: 'Android-застосунок установлено',
    appNote: 'Спершу встанови APK з GitHub Releases — без нього цей код відкриє пошук в інтернеті.',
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
  ['h', 'intro', 'scanTip', 'hApp', 'appToggle', 'appNote', 'hWeb', 'webNote', 'linkLabel'].forEach(id => set(id, P[id]));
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
