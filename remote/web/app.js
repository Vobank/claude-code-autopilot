/* Autopilot Remote — phone app. Talks only to the server it was loaded from. */
'use strict';

const POLL_MS = 5000;
const MAX_BACKOFF_MS = 60000;
// The Stop hook acts on a stop request only when the owner session next stops; after this long the app says
// so instead of showing "stopping…" forever (an idle session may not stop again until someone uses it).
const STOP_WAIT_S = 120;
const stopSeen = new Map();   // project id -> when this page first saw its stop request (for stops with no age)
// The Android app runs this page from its own files (file://) and passes the computer's address as ?api=;
// in a browser the page comes from the computer itself and calls it same-origin.
const API_BASE = location.protocol === 'file:' ? (new URLSearchParams(location.search).get('api') || '') : '';
// One token per computer in the Android app (all its pages share one file:// storage).
const TOKEN_KEY = 'autopilot-remote-token' + (API_BASE ? ':' + API_BASE : '');

const I18N = {
  en: {
    unauthentic: 'reply not authentic',
    err_unauthentic: 'The reply is not authentic: your computer did not sign it, so it is not shown. Someone on this network may be tampering with it.',
    outdated: 'server out of date',
    err_outdated: 'The PC server is out of date: update autopilot-remote on the computer. Its reply is not shown.',
    retry: 'Retry',
    lastOk: 'Last updated {t}',
    retryIn: 'Retrying in {n}',
    delivered: '✓ Delivered to Claude',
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
    stopQueued: 'stop requested', stopWait: 'Stop requested {n} ago: it takes effect when the Claude session next stops. If that session is idle, it applies when the session runs again.',
    pacedBadge: 'pacing until {t}', pacedHint: 'Pacing pause until {t} (usage is far ahead of the window). A message sent from here is answered at the wake-up, which can be hours away; autopilot stays on.',
    pause: 'Pause', resume: 'Resume', pausedBadge: 'paused', stWorking: 'working', stWaiting: 'waiting', stBlocked: 'blocked', stFinished: 'finished', stFinishedBar: 'finished · {v}/{n} verified', pausedHint: 'Paused. Resume here or type any message at the computer.', pauseSent: 'Pause requested. Autopilot finishes the current step and waits.', resumeSent: 'Pause lifted. If Claude is idle, type any message at the computer.', withdraw: 'Withdraw', withdrawn: 'Message withdrawn.', err_delivered: 'Too late: Claude already has this message.', settings: 'Settings', notifyLabel: 'Notify me when a project is blocked, finished or waits for a usage limit (only while this app is open)', notifyDenied: 'Notifications are blocked in this browser. Allow them in the site settings.', notifyUnsupported: 'This browser cannot show notifications.', notifyBlocked: '{p}: blocked, needs you', notifyFinished: '{p}: finished', notifyLimit: '{p}: waiting for the usage limit to reset',
    perms: 'Permissions', permsHint: 'What autopilot may do in this project without asking you. The same switches as /autopilot:permissions and the panel’s gear.', pCareful: 'Careful', pNormal: 'Normal', pFull: 'Full trust', pOff: 'Off', swEdit: 'Edit project files', swTests: 'Run tests and builds', swInstall: 'Install packages', swGit: 'Commit to git', swShell: 'Any other command', permWeb: 'Websites', webOff: 'None', webList: 'Docs and code hosts', webAll: 'All websites', permOutside: 'Anything else', oAsk: 'Ask me', oSkip: 'Skip it and note it', permApproved: 'Approved for this run: {n}', permNever: 'Never approved: sudo, push, publish, deploys, secrets, .git and .claude, anything outside the project.', permNoProfile: 'No profile yet: Claude Code asks as usual. Pick a preset.', permsLocked: 'The profile cannot be written safely. Use /autopilot:permissions in the chat.', permsSaved: 'Saved.',
    pending: '{n} message(s) waiting for the next step', waiting: 'Waiting for you ({n})',
    connected: 'connected', offline: 'no connection', unauthorized: 'pairing expired',
    updated: 'updated {t}', repairHint: 'This computer no longer accepts the app: scan its pairing code again.',
    pairReplace: 'This link pairs the app with a computer again and replaces the current pairing. Only accept it if you just scanned or copied this computer\'s pairing code yourself.',
    restarting: 'The computer just restarted the server: try again in a few seconds.',
    pairOther: 'Pair with another computer', wakeInfo: 'Turn on PC from anywhere: vobank-wake', wakeOpen: 'Computer off? Turn it on', none: '—', noProjects: 'No projects. Start the server with --project <folder>.',
    offHint: 'Autopilot is off here. Use Remote Control in the Claude app to talk to an idle session.',
    ago: '{n} ago', in: 'in {n}', passed: 'passed', min: 'min', h: 'h', d: 'd', s: 's', repair: 'Pair again',
    notPaired: 'not connected',
    err_not_running: 'Autopilot is not running in this project.', err_starting: 'Autopilot is just starting: try again in a minute.',
    err_empty: 'The message is empty.', err_too_long: 'The message is too long (at most 2000 characters).',
    err_too_many: 'Too many messages are waiting: wait for the next step.', err_link: 'The computer refused to write through a link.',
    err_unknown_project: 'The computer no longer watches this project.', err_write_failed: 'The computer could not save it (disk or permissions).',
    err_throttled: 'Too many failed attempts: try again later.', err_network: 'The computer cannot be reached.',
    decisions: 'Decisions to review ({n} open)',
    session: 'Session (live)', sessionEmpty: 'Nothing to show yet: autopilot is off or its session transcript was not found.',
    sessionSkipped: '(earlier entries skipped)',
    sessionNote: 'Read-only: your messages, Claude’s replies and one line per command. Command outputs, file contents and tool results are left out and obvious secrets are masked — best effort: Claude’s own replies can quote file contents.', sessionYou: 'You', sessionClaude: 'Claude',
    approve: 'Approve',
    veto: 'Veto',
    explain: 'Explain',
    decApproved: 'approved',
    decVetoed: 'vetoed',
    decSent_approve: 'approval sent',
    decSent_veto: 'veto sent',
    decSent_explain: 'question sent',
    decDelivered: 'Claude has it',
    vetoAsk: 'Veto {d}? Claude undoes that choice: it reverts or redoes the part of the work it shaped.',
    vetoPh: 'What to do instead (optional)…',
    explainAsk: 'Ask Claude why it chose {d}. The answer appears under the decision.',
    explainPh: 'Your question (optional)…',
    err_decision_unknown: 'This decision is no longer in the log.',
    err_decision_changed: 'This decision changed in the log after you opened it. Nothing was sent; check it and tap again.',
  },
  ru: {
    unauthentic: 'ответ не подлинный',
    err_unauthentic: 'Ответ не подлинный: ваш компьютер его не подписал, поэтому он не показан. Возможно, кто-то в этой сети подменяет данные.',
    outdated: 'сервер устарел',
    err_outdated: 'Сервер на компьютере устарел: обновите autopilot-remote на компьютере. Его ответ не показан.',
    retry: 'Повторить',
    lastOk: 'Обновлено {t}',
    retryIn: 'Повтор через {n}',
    delivered: '✓ Доставлено Claude',
    title: 'Автопилот', pairTitle: 'Подключение к компьютеру',
    pairStep1: 'На компьютере запустите сервер autopilot remote.',
    pairStep2: 'Откройте страницу сопряжения, которую он покажет, и отсканируйте QR-код этим телефоном.',
    pairOr: 'Или вставьте ссылку сопряжения:', pairBtn: 'Подключить', pairBad: 'Это не ссылка сопряжения (она заканчивается на #pair=…).',
    five: 'Лимит 5 часов', week: 'Недельный лимит', resets: 'сброс {t}', readiness: 'Готовность', next: 'Сейчас делает',
    lastDone: 'Последнее сделанное', deadline: 'Срок', activity: 'Журнал обновлён', instruction: 'Указание для Claude',
    instructionPh: 'Указание для Claude…', send: 'Отправить', openLog: 'Журнал', stop: 'Остановить автопилот', close: 'Закрыть',
    cancel: 'Отмена', stopConfirm: 'Остановить', on: 'работает', off: 'выключен', stopping: 'останавливается…',
    confirmStop: 'Остановить автопилот в «{p}»? Claude доделает текущий шаг, сделает коммит и напишет итог.',
    sent: 'Отправлено. Claude получит на следующем шаге.', stopSent: 'Остановка запрошена. Автопилот доделает текущий шаг.',
    stopQueued: 'остановка запрошена', stopWait: 'Остановка запрошена {n} назад: сработает, когда сессия Claude в следующий раз остановится. Если сессия простаивает — когда она снова заработает.',
    pacedBadge: 'пауза до {t}', pacedHint: 'Пауза по темпу до {t} (расход лимита сильно опережает окно). Сообщение отсюда получит ответ после пробуждения, до нескольких часов; автопилот остаётся включён.',
    pause: 'Пауза', resume: 'Продолжить', pausedBadge: 'на паузе', stWorking: 'работает', stWaiting: 'ждёт', stBlocked: 'заблокирован', stFinished: 'завершён', stFinishedBar: 'завершён · проверено {v}/{n}', pausedHint: 'На паузе. Продолжить можно здесь или любым сообщением на компьютере.', pauseSent: 'Пауза запрошена. Автопилот доделает текущий шаг и будет ждать.', resumeSent: 'Пауза снята. Если Claude простаивает, напишите любое сообщение на компьютере.', withdraw: 'Отозвать', withdrawn: 'Сообщение отозвано.', err_delivered: 'Поздно: Claude уже получил это сообщение.', settings: 'Настройки', notifyLabel: 'Уведомлять, когда проект заблокирован, завершён или ждёт сброса лимита (только пока приложение открыто)', notifyDenied: 'Уведомления в этом браузере запрещены. Разрешите их в настройках сайта.', notifyUnsupported: 'Этот браузер не умеет показывать уведомления.', notifyBlocked: '{p}: заблокирован, нужна ваша помощь', notifyFinished: '{p}: завершён', notifyLimit: '{p}: ждёт сброса лимита',
    perms: 'Доступы', permsHint: 'Что автопилоту можно делать в этом проекте без вопросов. Те же переключатели, что у /autopilot:permissions и шестерёнки в панели.', pCareful: 'Осторожно', pNormal: 'Обычно', pFull: 'Полное доверие', pOff: 'Выкл', swEdit: 'Менять файлы проекта', swTests: 'Запускать тесты и сборку', swInstall: 'Ставить пакеты', swGit: 'Делать коммиты', swShell: 'Любые другие команды', permWeb: 'Сайты', webOff: 'Никакие', webList: 'Документация и хостинги кода', webAll: 'Все сайты', permOutside: 'Всё остальное', oAsk: 'Спросить меня', oSkip: 'Пропустить и записать', permApproved: 'Одобрено в этом прогоне: {n}', permNever: 'Никогда не одобряется: sudo, push, публикация, деплой, секреты, .git и .claude, всё вне проекта.', permNoProfile: 'Профиля пока нет: Claude Code спрашивает как обычно. Выбери набор.', permsLocked: 'Профиль нельзя безопасно записать. Используй /autopilot:permissions в чате.', permsSaved: 'Сохранено.',
    pending: 'Ждут следующего шага: {n}', waiting: 'Ждёт вас ({n})',
    connected: 'на связи', offline: 'нет связи', unauthorized: 'нужно заново подключить',
    pairReplace: 'Эта ссылка заново подключает приложение к компьютеру и заменяет текущее подключение. Соглашайтесь, только если вы сами только что отсканировали или скопировали код подключения этого компьютера.',
    updated: 'обновлено {t}', repairHint: 'Компьютер больше не принимает приложение: отсканируйте его код сопряжения заново.',
    restarting: 'На компьютере только что перезапустился сервер: попробуйте через несколько секунд.',
    pairOther: 'Подключить другой компьютер', wakeInfo: 'Включить ПК откуда угодно: vobank-wake', wakeOpen: 'Компьютер выключен? Включить', none: '—', noProjects: 'Нет проектов. Запустите сервер с --project <папка>.',
    offHint: 'Здесь автопилот выключен. Чтобы поговорить с сессией, используйте Remote Control в приложении Claude.',
    ago: '{n} назад', in: 'через {n}', passed: 'истёк', min: 'мин', h: 'ч', d: 'д', s: 'с', repair: 'Подключить заново',
    notPaired: 'не подключено',
    err_not_running: 'В этом проекте автопилот не запущен.', err_starting: 'Автопилот только запускается: попробуйте через минуту.',
    err_empty: 'Сообщение пустое.', err_too_long: 'Сообщение слишком длинное (не больше 2000 символов).',
    err_too_many: 'Слишком много сообщений ждут доставки: дождитесь следующего шага.', err_link: 'Компьютер отказался писать через ссылку.',
    err_unknown_project: 'Компьютер больше не следит за этим проектом.', err_write_failed: 'Компьютер не смог сохранить (диск или права).',
    err_throttled: 'Слишком много неудачных попыток: попробуйте позже.', err_network: 'Компьютер недоступен.',
    decisions: 'Решения на проверку (открыто: {n})',
    session: 'Сессия (вживую)', sessionEmpty: 'Пока нечего показать: автопилот выключен или запись сессии не найдена.',
    sessionSkipped: '(более ранние записи пропущены)',
    sessionNote: 'Только чтение: ваши сообщения, ответы Claude и по одной строке на команду. Вывод команд, содержимое файлов и результаты инструментов не показываются, очевидные секреты маскируются — по возможности: ответы самого Claude могут цитировать содержимое файлов.', sessionYou: 'Вы', sessionClaude: 'Claude',
    approve: 'Одобрить',
    veto: 'Вето',
    explain: 'Объяснить',
    decApproved: 'одобрено',
    decVetoed: 'вето',
    decSent_approve: 'одобрение отправлено',
    decSent_veto: 'вето отправлено',
    decSent_explain: 'вопрос отправлен',
    decDelivered: 'Claude получил',
    vetoAsk: 'Наложить вето на {d}? Claude отменит это решение: откатит или переделает часть работы, которую оно определило.',
    vetoPh: 'Как сделать вместо этого (необязательно)…',
    explainAsk: 'Спросить Claude, почему он выбрал {d}. Ответ появится под решением.',
    explainPh: 'Ваш вопрос (необязательно)…',
    err_decision_unknown: 'Этого решения больше нет в журнале.',
    err_decision_changed: 'Это решение изменилось в журнале после того, как вы его открыли. Ничего не отправлено; проверьте и нажмите снова.',
  },
  'zh-CN': {
    unauthentic: '回复不可信',
    err_unauthentic: '回复不可信:它不是由你的电脑签名的,因此不予显示。此网络中可能有人在篡改。',
    outdated: '服务器版本过旧',
    err_outdated: '电脑上的服务器版本过旧:请在电脑上更新 autopilot-remote。其回复不予显示。',
    retry: '重试',
    lastOk: '上次更新 {t}',
    retryIn: '{n} 后重试',
    delivered: '✓ 已送达 Claude',
    title: 'Autopilot',
    pairTitle: '连接到你的电脑',
    pairStep1: '在电脑上运行 autopilot remote 服务器。',
    pairStep2: '打开它显示的配对页面,然后用这部手机扫描二维码。',
    pairOr: '或在此粘贴配对链接:',
    pairBtn: '连接',
    pairBad: '这不是配对链接(应以 #pair=… 结尾)。',
    five: '5 小时限额',
    week: '每周限额',
    resets: '{t} 重置',
    readiness: '完成度',
    next: '正在处理',
    lastDone: '最近完成',
    deadline: '截止时间',
    activity: '日志更新于',
    instruction: '给 Claude 的指令',
    instructionPh: '给 Claude 的指令…',
    send: '发送',
    openLog: '查看日志',
    stop: '停止 Autopilot',
    close: '关闭',
    cancel: '取消',
    stopConfirm: '停止',
    on: '运行中',
    off: '已关闭',
    stopping: '正在停止…',
    confirmStop: '停止“{p}”中的 Autopilot?Claude 会完成当前步骤、提交并写出总结。',
    sent: '已发送。Claude 将在下一步收到。',
    stopSent: '已请求停止。Autopilot 将完成当前步骤。',
    stopQueued: '已请求停止', stopWait: '{n}前已请求停止:Claude 会话下次停下时生效。如果该会话处于空闲状态,则在它再次运行时生效。',
    pacedBadge: '按节奏暂停至 {t}', pacedHint: '按节奏暂停至 {t}(用量远超窗口进度)。此处发送的消息将在唤醒后回复,可能要数小时;autopilot 保持开启。',
    pause: '暂停', resume: '继续', pausedBadge: '已暂停', stWorking: '运行中', stWaiting: '等待中', stBlocked: '受阻', stFinished: '已完成', stFinishedBar: '已完成 · 已验证 {v}/{n}', pausedHint: '已暂停。可在此继续,或在电脑上输入任意消息。', pauseSent: '已请求暂停。Autopilot 将完成当前步骤后等待。', resumeSent: '已解除暂停。如果 Claude 处于空闲状态,请在电脑上输入任意消息。', withdraw: '撤回', withdrawn: '消息已撤回。', err_delivered: '来不及了:Claude 已收到这条消息。', settings: '设置', notifyLabel: '项目受阻、完成或在等待用量限额时通知我(仅在此应用打开时)', notifyDenied: '此浏览器已禁止通知。请在网站设置中允许。', notifyUnsupported: '此浏览器无法显示通知。', notifyBlocked: '{p}:受阻,需要你处理', notifyFinished: '{p}:已完成', notifyLimit: '{p}:等待用量限额重置',
    perms: '权限', permsHint: '自动驾驶无需询问即可在此项目中做的事。', pCareful: '谨慎', pNormal: '常规', pFull: '完全信任', pOff: '关闭', swEdit: '编辑项目文件', swTests: '运行测试和构建', swInstall: '安装依赖包', swGit: '提交到 git', swShell: '其他任何命令', permWeb: '网站', webOff: '不允许', webList: '文档和代码托管站点', webAll: '所有网站', permOutside: '其他情况', oAsk: '询问我', oSkip: '跳过并记录', permApproved: '本次运行已批准：{n}', permNever: '永不自动批准：sudo、push、发布、部署、密钥、.git 和 .claude、项目之外的一切。', permNoProfile: '尚无配置：Claude Code 照常询问。请选择一个预设。', permsLocked: '无法安全写入配置。请在聊天中使用 /autopilot:permissions。', permsSaved: '已保存。',
    pending: '{n} 条消息等待下一步',
    waiting: '等待你处理({n})',
    connected: '已连接',
    offline: '无连接',
    unauthorized: '配对已过期',
    updated: '更新于 {t}',
    pairReplace: '此链接会让应用重新与一台电脑配对，并替换当前的配对。只有当你刚刚亲自扫描或复制了这台电脑的配对码时才接受。',
    repairHint: '这台电脑不再接受此应用:请重新扫描它的配对码。',
    restarting: '电脑刚刚重启了服务器:请几秒后重试。',
    pairOther: '配对另一台电脑', wakeInfo: '随时随地开启电脑:vobank-wake', wakeOpen: '电脑已关机?开机',
    none: '—',
    noProjects: '没有项目。请使用 --project <文件夹> 启动服务器。',
    offHint: '此处 Autopilot 已关闭。要与空闲会话对话,请使用 Claude 应用中的“远程控制”。',
    ago: '{n}前',
    in: '{n}后',
    passed: '已过期',
    min: '分钟',
    h: '小时',
    d: '天',
    s: '秒',
    repair: '重新配对',
    notPaired: '未连接',
    err_not_running: '此项目中 Autopilot 未运行。',
    err_starting: 'Autopilot 正在启动:请一分钟后重试。',
    err_empty: '消息为空。',
    err_too_long: '消息过长(最多 2000 个字符)。',
    err_too_many: '等待发送的消息过多:请等待下一步。',
    err_link: '电脑拒绝通过链接写入。',
    err_unknown_project: '电脑已不再监视此项目。',
    err_write_failed: '电脑无法保存(磁盘或权限问题)。',
    err_throttled: '失败次数过多:请稍后再试。',
    err_network: '无法连接到电脑。',
    decisions: '待审查的决定(未处理 {n} 个)',
    session: '会话(实时)', sessionEmpty: '暂无内容:autopilot 未运行,或找不到其会话记录。',
    sessionSkipped: '(较早的条目已跳过)',
    sessionNote: '只读:你的消息、Claude 的回复,以及每条命令一行。命令输出、文件内容和工具结果不会显示,明显的机密会被遮盖——尽力而为:Claude 自己的回复可能引用文件内容。', sessionYou: '你', sessionClaude: 'Claude',
    approve: '批准',
    veto: '否决',
    explain: '解释',
    decApproved: '已批准',
    decVetoed: '已否决',
    decSent_approve: '批准已发送',
    decSent_veto: '否决已发送',
    decSent_explain: '问题已发送',
    decDelivered: 'Claude 已收到',
    vetoAsk: '否决 {d}?Claude 会撤销这个决定:回滚或重做受它影响的那部分工作。',
    vetoPh: '改为怎么做(可选)…',
    explainAsk: '询问 Claude 为什么选择 {d}。答案会显示在该决定下方。',
    explainPh: '你的问题(可选)…',
    err_decision_unknown: '日志中已没有这个决定。',
    err_decision_changed: '这个决定在你打开后已在日志中更改。未发送任何内容;请检查后再点一次。',
  },
  es: {
    unauthentic: 'respuesta no auténtica',
    err_unauthentic: 'La respuesta no es auténtica: tu ordenador no la firmó, así que no se muestra. Alguien en esta red podría estar manipulándola.',
    outdated: 'servidor desactualizado',
    err_outdated: 'El servidor del PC está desactualizado: actualiza autopilot-remote en el ordenador. Su respuesta no se muestra.',
    retry: 'Reintentar',
    lastOk: 'Última actualización {t}',
    retryIn: 'Reintento en {n}',
    delivered: '✓ Entregado a Claude',
    title: 'Autopilot',
    pairTitle: 'Conecta con tu ordenador',
    pairStep1: 'En el ordenador, ejecuta el servidor de autopilot remote.',
    pairStep2: 'Abre la página de emparejamiento que muestra y escanea el código QR con este teléfono.',
    pairOr: 'O pega aquí el enlace de emparejamiento:',
    pairBtn: 'Conectar',
    pairBad: 'Esto no es un enlace de emparejamiento (termina en #pair=…).',
    five: 'Límite de 5 horas',
    week: 'Límite semanal',
    resets: 'se restablece {t}',
    readiness: 'Progreso',
    next: 'Trabajando en',
    lastDone: 'Lo último hecho',
    deadline: 'Fecha límite',
    activity: 'Registro actualizado',
    instruction: 'Instrucción para Claude',
    instructionPh: 'Instrucción para Claude…',
    send: 'Enviar',
    openLog: 'Abrir registro',
    stop: 'Detener autopilot',
    close: 'Cerrar',
    cancel: 'Cancelar',
    stopConfirm: 'Detener',
    on: 'en marcha',
    off: 'apagado',
    stopping: 'deteniéndose…',
    confirmStop: '¿Detener autopilot en «{p}»? Claude termina el paso actual, hace commit y escribe un resumen.',
    sent: 'Enviado. Claude lo recibirá en el próximo paso.',
    stopSent: 'Parada solicitada. Autopilot termina el paso actual.',
    stopQueued: 'parada solicitada', stopWait: 'Parada solicitada hace {n}: se aplica cuando la sesión de Claude se detenga la próxima vez. Si esa sesión está inactiva, se aplicará cuando vuelva a funcionar.',
    pacedBadge: 'pausa de ritmo hasta {t}', pacedHint: 'Pausa de ritmo hasta {t} (el uso va muy por delante de la ventana). Un mensaje enviado desde aquí se responde al despertar, que puede tardar horas; autopilot sigue activo.',
    pause: 'Pausa', resume: 'Reanudar', pausedBadge: 'en pausa', stWorking: 'trabajando', stWaiting: 'esperando', stBlocked: 'bloqueado', stFinished: 'terminado', stFinishedBar: 'terminado · {v}/{n} verificados', pausedHint: 'En pausa. Reanuda aquí o escribe cualquier mensaje en el ordenador.', pauseSent: 'Pausa solicitada. Autopilot termina el paso actual y espera.', resumeSent: 'Pausa levantada. Si Claude está inactivo, escribe cualquier mensaje en el ordenador.', withdraw: 'Retirar', withdrawn: 'Mensaje retirado.', err_delivered: 'Demasiado tarde: Claude ya tiene este mensaje.', settings: 'Ajustes', notifyLabel: 'Avisarme cuando un proyecto se bloquee, termine o espere un límite de uso (solo con la app abierta)', notifyDenied: 'Las notificaciones están bloqueadas en este navegador. Permítelas en los ajustes del sitio.', notifyUnsupported: 'Este navegador no puede mostrar notificaciones.', notifyBlocked: '{p}: bloqueado, te necesita', notifyFinished: '{p}: terminado', notifyLimit: '{p}: esperando que se restablezca el límite de uso',
    perms: 'Permisos', permsHint: 'Lo que el autopiloto puede hacer en este proyecto sin preguntarte.', pCareful: 'Prudente', pNormal: 'Normal', pFull: 'Confianza total', pOff: 'Desactivado', swEdit: 'Editar archivos del proyecto', swTests: 'Ejecutar tests y builds', swInstall: 'Instalar paquetes', swGit: 'Hacer commits', swShell: 'Cualquier otro comando', permWeb: 'Sitios web', webOff: 'Ninguno', webList: 'Docs y hosting de código', webAll: 'Todos los sitios', permOutside: 'Todo lo demás', oAsk: 'Preguntarme', oSkip: 'Omitirlo y anotarlo', permApproved: 'Aprobado en esta ejecución: {n}', permNever: 'Nunca se aprueba: sudo, push, publicación, despliegues, secretos, .git y .claude, nada fuera del proyecto.', permNoProfile: 'Aún no hay perfil: Claude Code pregunta como siempre. Elige un ajuste.', permsLocked: 'El perfil no se puede escribir con seguridad. Usa /autopilot:permissions en el chat.', permsSaved: 'Guardado.',
    pending: '{n} mensaje(s) esperando al próximo paso',
    waiting: 'Te está esperando ({n})',
    connected: 'conectado',
    offline: 'sin conexión',
    unauthorized: 'emparejamiento caducado',
    updated: 'actualizado {t}',
    pairReplace: 'Este enlace vuelve a emparejar la app con un ordenador y reemplaza el emparejamiento actual. Acéptalo solo si acabas de escanear o copiar tú mismo el código de emparejamiento de este ordenador.',
    repairHint: 'Este ordenador ya no acepta la app: escanea de nuevo su código de emparejamiento.',
    restarting: 'El ordenador acaba de reiniciar el servidor: inténtalo de nuevo en unos segundos.',
    pairOther: 'Emparejar con otro ordenador', wakeInfo: 'Enciende el PC desde cualquier lugar: vobank-wake', wakeOpen: '¿Ordenador apagado? Enciéndelo',
    none: '—',
    noProjects: 'No hay proyectos. Inicia el servidor con --project <carpeta>.',
    offHint: 'Autopilot está apagado aquí. Usa Control remoto en la app de Claude para hablar con una sesión inactiva.',
    ago: 'hace {n}',
    in: 'en {n}',
    passed: 'vencido',
    min: 'min',
    h: 'h',
    d: 'd',
    s: 's',
    repair: 'Emparejar de nuevo',
    notPaired: 'sin conectar',
    err_not_running: 'Autopilot no se está ejecutando en este proyecto.',
    err_starting: 'Autopilot se está iniciando: inténtalo de nuevo en un minuto.',
    err_empty: 'El mensaje está vacío.',
    err_too_long: 'El mensaje es demasiado largo (máximo 2000 caracteres).',
    err_too_many: 'Hay demasiados mensajes en espera: espera al próximo paso.',
    err_link: 'El ordenador se negó a escribir a través de un enlace.',
    err_unknown_project: 'El ordenador ya no vigila este proyecto.',
    err_write_failed: 'El ordenador no pudo guardarlo (disco o permisos).',
    err_throttled: 'Demasiados intentos fallidos: inténtalo más tarde.',
    err_network: 'No se puede acceder al ordenador.',
    decisions: 'Decisiones por revisar ({n} abiertas)',
    session: 'Sesión (en vivo)', sessionEmpty: 'Aún no hay nada: autopilot está apagado o no se encontró la transcripción de su sesión.',
    sessionSkipped: '(entradas anteriores omitidas)',
    sessionNote: 'Solo lectura: tus mensajes, las respuestas de Claude y una línea por comando. Se omiten las salidas de comandos, el contenido de archivos y los resultados de herramientas, y se enmascaran los secretos evidentes; es un esfuerzo razonable: las propias respuestas de Claude pueden citar contenido de archivos.', sessionYou: 'Tú', sessionClaude: 'Claude',
    approve: 'Aprobar',
    veto: 'Vetar',
    explain: 'Explicar',
    decApproved: 'aprobada',
    decVetoed: 'vetada',
    decSent_approve: 'aprobación enviada',
    decSent_veto: 'veto enviado',
    decSent_explain: 'pregunta enviada',
    decDelivered: 'Claude la recibió',
    vetoAsk: '¿Vetar {d}? Claude deshace esa decisión: revierte o rehace la parte del trabajo que dependía de ella.',
    vetoPh: 'Qué hacer en su lugar (opcional)…',
    explainAsk: 'Pregunta a Claude por qué eligió {d}. La respuesta aparecerá bajo la decisión.',
    explainPh: 'Tu pregunta (opcional)…',
    err_decision_unknown: 'Esta decisión ya no está en el registro.',
    err_decision_changed: 'Esta decisión cambió en el registro después de que la abrieras. No se envió nada; revísala y pulsa de nuevo.',
  },
  'pt-BR': {
    unauthentic: 'resposta não autêntica',
    err_unauthentic: 'A resposta não é autêntica: seu computador não a assinou, por isso ela não é mostrada. Alguém nesta rede pode estar adulterando.',
    outdated: 'servidor desatualizado',
    err_outdated: 'O servidor do PC está desatualizado: atualize o autopilot-remote no computador. A resposta dele não é mostrada.',
    retry: 'Tentar de novo',
    lastOk: 'Atualizado {t}',
    retryIn: 'Nova tentativa em {n}',
    delivered: '✓ Entregue ao Claude',
    title: 'Autopilot',
    pairTitle: 'Conectar ao seu computador',
    pairStep1: 'No computador, execute o servidor do autopilot remote.',
    pairStep2: 'Abra a página de pareamento exibida e escaneie o QR code com este celular.',
    pairOr: 'Ou cole aqui o link de pareamento:',
    pairBtn: 'Conectar',
    pairBad: 'Este não é um link de pareamento (ele termina com #pair=…).',
    five: 'Limite de 5 horas',
    week: 'Limite semanal',
    resets: 'reinicia {t}',
    readiness: 'Progresso',
    next: 'Trabalhando em',
    lastDone: 'Último concluído',
    deadline: 'Prazo',
    activity: 'Log atualizado',
    instruction: 'Instrução para o Claude',
    instructionPh: 'Instrução para o Claude…',
    send: 'Enviar',
    openLog: 'Abrir log',
    stop: 'Parar o autopilot',
    close: 'Fechar',
    cancel: 'Cancelar',
    stopConfirm: 'Parar',
    on: 'em execução',
    off: 'desligado',
    stopping: 'parando…',
    confirmStop: 'Parar o autopilot em “{p}”? O Claude termina a etapa atual, faz o commit e escreve um resumo.',
    sent: 'Enviado. O Claude recebe na próxima etapa.',
    stopSent: 'Parada solicitada. O autopilot termina a etapa atual.',
    stopQueued: 'parada solicitada', stopWait: 'Parada solicitada há {n}: vale quando a sessão do Claude parar da próxima vez. Se essa sessão estiver ociosa, vale quando ela voltar a rodar.',
    pacedBadge: 'pausa de ritmo até {t}', pacedHint: 'Pausa de ritmo até {t} (o uso está bem à frente da janela). Uma mensagem enviada daqui é respondida ao despertar, o que pode levar horas; o autopilot continua ativo.',
    pause: 'Pausar', resume: 'Retomar', pausedBadge: 'em pausa', stWorking: 'trabalhando', stWaiting: 'aguardando', stBlocked: 'bloqueado', stFinished: 'concluído', stFinishedBar: 'concluído · {v}/{n} verificados', pausedHint: 'Em pausa. Retome aqui ou digite qualquer mensagem no computador.', pauseSent: 'Pausa solicitada. O autopilot termina a etapa atual e espera.', resumeSent: 'Pausa removida. Se o Claude estiver ocioso, digite qualquer mensagem no computador.', withdraw: 'Retirar', withdrawn: 'Mensagem retirada.', err_delivered: 'Tarde demais: o Claude já recebeu esta mensagem.', settings: 'Configurações', notifyLabel: 'Avisar quando um projeto ficar bloqueado, terminar ou aguardar um limite de uso (só com o app aberto)', notifyDenied: 'As notificações estão bloqueadas neste navegador. Permita-as nas configurações do site.', notifyUnsupported: 'Este navegador não consegue mostrar notificações.', notifyBlocked: '{p}: bloqueado, precisa de você', notifyFinished: '{p}: concluído', notifyLimit: '{p}: aguardando a renovação do limite de uso',
    perms: 'Permissões', permsHint: 'O que o piloto automático pode fazer neste projeto sem perguntar.', pCareful: 'Cauteloso', pNormal: 'Normal', pFull: 'Confiança total', pOff: 'Desligado', swEdit: 'Editar arquivos do projeto', swTests: 'Rodar testes e builds', swInstall: 'Instalar pacotes', swGit: 'Fazer commits', swShell: 'Qualquer outro comando', permWeb: 'Sites', webOff: 'Nenhum', webList: 'Docs e hospedagem de código', webAll: 'Todos os sites', permOutside: 'Todo o resto', oAsk: 'Perguntar a mim', oSkip: 'Pular e anotar', permApproved: 'Aprovado nesta execução: {n}', permNever: 'Nunca aprovado: sudo, push, publicação, deploys, segredos, .git e .claude, nada fora do projeto.', permNoProfile: 'Ainda sem perfil: o Claude Code pergunta como sempre. Escolha um ajuste.', permsLocked: 'O perfil não pode ser gravado com segurança. Use /autopilot:permissions no chat.', permsSaved: 'Salvo.',
    pending: '{n} mensagem(ns) aguardando a próxima etapa',
    waiting: 'Aguardando você ({n})',
    connected: 'conectado',
    offline: 'sem conexão',
    unauthorized: 'pareamento expirado',
    updated: 'atualizado {t}',
    pairReplace: 'Este link pareia o app com um computador de novo e substitui o pareamento atual. Aceite só se você mesmo acabou de escanear ou copiar o código de pareamento deste computador.',
    repairHint: 'Este computador não aceita mais o app: escaneie o código de pareamento dele novamente.',
    restarting: 'O computador acabou de reiniciar o servidor: tente novamente em alguns segundos.',
    pairOther: 'Parear com outro computador', wakeInfo: 'Ligue o PC de qualquer lugar: vobank-wake', wakeOpen: 'Computador desligado? Ligue-o',
    none: '—',
    noProjects: 'Nenhum projeto. Inicie o servidor com --project <pasta>.',
    offHint: 'O autopilot está desligado aqui. Use o Controle remoto no app do Claude para falar com uma sessão ociosa.',
    ago: 'há {n}',
    in: 'em {n}',
    passed: 'expirado',
    min: 'min',
    h: 'h',
    d: 'd',
    s: 's',
    repair: 'Parear novamente',
    notPaired: 'não conectado',
    err_not_running: 'O autopilot não está em execução neste projeto.',
    err_starting: 'O autopilot está iniciando: tente novamente em um minuto.',
    err_empty: 'A mensagem está vazia.',
    err_too_long: 'A mensagem é muito longa (no máximo 2000 caracteres).',
    err_too_many: 'Há mensagens demais na fila: aguarde a próxima etapa.',
    err_link: 'O computador recusou gravar através de um link.',
    err_unknown_project: 'O computador não monitora mais este projeto.',
    err_write_failed: 'O computador não conseguiu salvar (disco ou permissões).',
    err_throttled: 'Muitas tentativas malsucedidas: tente novamente mais tarde.',
    err_network: 'Não foi possível alcançar o computador.',
    decisions: 'Decisões para revisar ({n} em aberto)',
    session: 'Sessão (ao vivo)', sessionEmpty: 'Nada para mostrar ainda: o autopilot está desligado ou a transcrição da sessão não foi encontrada.',
    sessionSkipped: '(entradas anteriores ignoradas)',
    sessionNote: 'Somente leitura: suas mensagens, as respostas do Claude e uma linha por comando. Saídas de comandos, conteúdo de arquivos e resultados de ferramentas ficam de fora e segredos óbvios são mascarados; é o melhor esforço: as próprias respostas do Claude podem citar conteúdo de arquivos.', sessionYou: 'Você', sessionClaude: 'Claude',
    approve: 'Aprovar',
    veto: 'Vetar',
    explain: 'Explicar',
    decApproved: 'aprovada',
    decVetoed: 'vetada',
    decSent_approve: 'aprovação enviada',
    decSent_veto: 'veto enviado',
    decSent_explain: 'pergunta enviada',
    decDelivered: 'o Claude recebeu',
    vetoAsk: 'Vetar {d}? O Claude desfaz essa decisão: reverte ou refaz a parte do trabalho que dependia dela.',
    vetoPh: 'O que fazer no lugar (opcional)…',
    explainAsk: 'Pergunte ao Claude por que ele escolheu {d}. A resposta aparece abaixo da decisão.',
    explainPh: 'Sua pergunta (opcional)…',
    err_decision_unknown: 'Esta decisão não está mais no log.',
    err_decision_changed: 'Esta decisão mudou no log depois que você a abriu. Nada foi enviado; confira e toque de novo.',
  },
  de: {
    unauthentic: 'Antwort nicht authentisch',
    err_unauthentic: 'Die Antwort ist nicht authentisch: Dein Computer hat sie nicht signiert, daher wird sie nicht angezeigt. Möglicherweise manipuliert jemand in diesem Netzwerk.',
    outdated: 'Server veraltet',
    err_outdated: 'Der Server auf dem PC ist veraltet: Aktualisiere autopilot-remote auf dem Computer. Seine Antwort wird nicht angezeigt.',
    retry: 'Erneut versuchen',
    lastOk: 'Zuletzt aktualisiert {t}',
    retryIn: 'Neuer Versuch in {n}',
    delivered: '✓ An Claude zugestellt',
    title: 'Autopilot',
    pairTitle: 'Mit dem Computer verbinden',
    pairStep1: 'Starte auf dem Computer den Autopilot-Remote-Server.',
    pairStep2: 'Öffne die angezeigte Kopplungsseite und scanne den QR-Code mit diesem Handy.',
    pairOr: 'Oder füge hier den Kopplungslink ein:',
    pairBtn: 'Verbinden',
    pairBad: 'Das ist kein Kopplungslink (er endet auf #pair=…).',
    five: '5-Stunden-Limit',
    week: 'Wochenlimit',
    resets: 'Reset {t}',
    readiness: 'Fortschritt',
    next: 'Arbeitet an',
    lastDone: 'Zuletzt erledigt',
    deadline: 'Frist',
    activity: 'Log aktualisiert',
    instruction: 'Anweisung für Claude',
    instructionPh: 'Anweisung für Claude…',
    send: 'Senden',
    openLog: 'Log öffnen',
    stop: 'Autopilot stoppen',
    close: 'Schließen',
    cancel: 'Abbrechen',
    stopConfirm: 'Stoppen',
    on: 'läuft',
    off: 'aus',
    stopping: 'stoppt…',
    confirmStop: 'Autopilot in „{p}“ stoppen? Claude beendet den aktuellen Schritt, committet und schreibt eine Zusammenfassung.',
    sent: 'Gesendet. Claude erhält es im nächsten Schritt.',
    stopSent: 'Stopp angefordert. Autopilot beendet den aktuellen Schritt.',
    stopQueued: 'Stopp angefordert', stopWait: 'Stopp vor {n} angefordert: Er greift, wenn die Claude-Sitzung das nächste Mal anhält. Ist die Sitzung untätig, greift er, sobald sie wieder läuft.',
    pacedBadge: 'Tempo-Pause bis {t}', pacedHint: 'Tempo-Pause bis {t} (der Verbrauch liegt weit vor dem Fenster). Eine Nachricht von hier wird erst beim Aufwecken beantwortet, das kann Stunden dauern; Autopilot bleibt an.',
    pause: 'Pause', resume: 'Fortsetzen', pausedBadge: 'pausiert', stWorking: 'arbeitet', stWaiting: 'wartet', stBlocked: 'blockiert', stFinished: 'fertig', stFinishedBar: 'fertig · {v}/{n} geprüft', pausedHint: 'Pausiert. Hier fortsetzen oder eine beliebige Nachricht am Computer eingeben.', pauseSent: 'Pause angefordert. Autopilot beendet den aktuellen Schritt und wartet.', resumeSent: 'Pause aufgehoben. Ist Claude untätig, gib am Computer eine beliebige Nachricht ein.', withdraw: 'Zurückziehen', withdrawn: 'Nachricht zurückgezogen.', err_delivered: 'Zu spät: Claude hat diese Nachricht schon.', settings: 'Einstellungen', notifyLabel: 'Benachrichtigen, wenn ein Projekt blockiert, fertig ist oder auf ein Nutzungslimit wartet (nur solange die App offen ist)', notifyDenied: 'Benachrichtigungen sind in diesem Browser blockiert. Erlaube sie in den Website-Einstellungen.', notifyUnsupported: 'Dieser Browser kann keine Benachrichtigungen anzeigen.', notifyBlocked: '{p}: blockiert, braucht dich', notifyFinished: '{p}: fertig', notifyLimit: '{p}: wartet auf das Zurücksetzen des Nutzungslimits',
    perms: 'Berechtigungen', permsHint: 'Was der Autopilot in diesem Projekt ohne Rückfrage tun darf.', pCareful: 'Vorsichtig', pNormal: 'Normal', pFull: 'Volles Vertrauen', pOff: 'Aus', swEdit: 'Projektdateien bearbeiten', swTests: 'Tests und Builds ausführen', swInstall: 'Pakete installieren', swGit: 'Committen', swShell: 'Jeder andere Befehl', permWeb: 'Websites', webOff: 'Keine', webList: 'Doku- und Code-Hosts', webAll: 'Alle Websites', permOutside: 'Alles andere', oAsk: 'Mich fragen', oSkip: 'Überspringen und notieren', permApproved: 'In diesem Lauf genehmigt: {n}', permNever: 'Nie genehmigt: sudo, push, Veröffentlichen, Deployments, Geheimnisse, .git und .claude, alles außerhalb des Projekts.', permNoProfile: 'Noch kein Profil: Claude Code fragt wie gewohnt. Wähle eine Vorgabe.', permsLocked: 'Das Profil lässt sich nicht sicher schreiben. Nutze /autopilot:permissions im Chat.', permsSaved: 'Gespeichert.',
    pending: '{n} Nachricht(en) warten auf den nächsten Schritt',
    waiting: 'Wartet auf dich ({n})',
    connected: 'verbunden',
    offline: 'keine Verbindung',
    unauthorized: 'Kopplung abgelaufen',
    updated: 'aktualisiert {t}',
    pairReplace: 'Dieser Link koppelt die App erneut mit einem Computer und ersetzt die aktuelle Kopplung. Nur annehmen, wenn du den Kopplungscode dieses Computers gerade selbst gescannt oder kopiert hast.',
    repairHint: 'Dieser Computer akzeptiert die App nicht mehr: Scanne seinen Kopplungscode erneut.',
    restarting: 'Der Computer hat den Server gerade neu gestartet: Versuche es in ein paar Sekunden erneut.',
    pairOther: 'Mit anderem Computer koppeln', wakeInfo: 'PC von überall einschalten: vobank-wake', wakeOpen: 'Computer aus? Einschalten',
    none: '—',
    noProjects: 'Keine Projekte. Starte den Server mit --project <Ordner>.',
    offHint: 'Autopilot ist hier aus. Nutze Remote Control in der Claude-App, um mit einer inaktiven Sitzung zu sprechen.',
    ago: 'vor {n}',
    in: 'in {n}',
    passed: 'abgelaufen',
    min: 'Min.',
    h: 'Std.',
    d: 'T',
    s: 'Sek.',
    repair: 'Neu koppeln',
    notPaired: 'nicht verbunden',
    err_not_running: 'Autopilot läuft in diesem Projekt nicht.',
    err_starting: 'Autopilot startet gerade: Versuche es in einer Minute erneut.',
    err_empty: 'Die Nachricht ist leer.',
    err_too_long: 'Die Nachricht ist zu lang (höchstens 2000 Zeichen).',
    err_too_many: 'Zu viele Nachrichten warten: Warte auf den nächsten Schritt.',
    err_link: 'Der Computer weigert sich, über einen Link zu schreiben.',
    err_unknown_project: 'Der Computer überwacht dieses Projekt nicht mehr.',
    err_write_failed: 'Der Computer konnte es nicht speichern (Datenträger oder Berechtigungen).',
    err_throttled: 'Zu viele fehlgeschlagene Versuche: Versuche es später erneut.',
    err_network: 'Der Computer ist nicht erreichbar.',
    decisions: 'Entscheidungen zur Prüfung ({n} offen)',
    session: 'Sitzung (live)', sessionEmpty: 'Noch nichts zu zeigen: Autopilot ist aus oder das Protokoll seiner Sitzung wurde nicht gefunden.',
    sessionSkipped: '(frühere Einträge übersprungen)',
    sessionNote: 'Nur lesend: deine Nachrichten, Claudes Antworten und eine Zeile pro Befehl. Befehlsausgaben, Dateiinhalte und Werkzeugergebnisse bleiben draußen, offensichtliche Geheimnisse werden maskiert – nach bestem Bemühen: Claudes eigene Antworten können Dateiinhalte zitieren.', sessionYou: 'Du', sessionClaude: 'Claude',
    approve: 'Annehmen',
    veto: 'Veto',
    explain: 'Erklären',
    decApproved: 'angenommen',
    decVetoed: 'abgelehnt',
    decSent_approve: 'Zustimmung gesendet',
    decSent_veto: 'Veto gesendet',
    decSent_explain: 'Frage gesendet',
    decDelivered: 'Claude hat es erhalten',
    vetoAsk: 'Veto gegen {d} einlegen? Claude macht diese Entscheidung rückgängig und setzt den betroffenen Teil der Arbeit zurück oder baut ihn neu.',
    vetoPh: 'Was stattdessen tun (optional)…',
    explainAsk: 'Frag Claude nach den Gründen für {d}. Die Antwort erscheint unter der Entscheidung.',
    explainPh: 'Deine Frage (optional)…',
    err_decision_unknown: 'Diese Entscheidung steht nicht mehr im Log.',
    err_decision_changed: 'Diese Entscheidung hat sich im Log geändert, seit du sie geöffnet hast. Es wurde nichts gesendet; prüfe sie und tippe erneut.',
  },
  fr: {
    unauthentic: 'réponse non authentique',
    err_unauthentic: 'La réponse n’est pas authentique : ton ordinateur ne l’a pas signée, elle n’est donc pas affichée. Quelqu’un sur ce réseau la modifie peut-être.',
    outdated: 'serveur obsolète',
    err_outdated: 'Le serveur du PC est obsolète : mets à jour autopilot-remote sur l’ordinateur. Sa réponse n’est pas affichée.',
    retry: 'Réessayer',
    lastOk: 'Dernière mise à jour {t}',
    retryIn: 'Nouvel essai dans {n}',
    delivered: '✓ Remis à Claude',
    title: 'Autopilot',
    pairTitle: 'Connexion à votre ordinateur',
    pairStep1: 'Sur l’ordinateur, lancez le serveur autopilot remote.',
    pairStep2: 'Ouvrez la page d’appairage qu’il affiche et scannez le QR code avec ce téléphone.',
    pairOr: 'Ou collez ici le lien d’appairage :',
    pairBtn: 'Connecter',
    pairBad: 'Ce n’est pas un lien d’appairage (il se termine par #pair=…).',
    five: 'Limite de 5 heures',
    week: 'Limite hebdomadaire',
    resets: 'réinitialisation {t}',
    readiness: 'Avancement',
    next: 'En cours',
    lastDone: 'Dernière tâche faite',
    deadline: 'Échéance',
    activity: 'Journal mis à jour',
    instruction: 'Instruction pour Claude',
    instructionPh: 'Instruction pour Claude…',
    send: 'Envoyer',
    openLog: 'Ouvrir le journal',
    stop: 'Arrêter l’autopilot',
    close: 'Fermer',
    cancel: 'Annuler',
    stopConfirm: 'Arrêter',
    on: 'en marche',
    off: 'désactivé',
    stopping: 'arrêt en cours…',
    confirmStop: 'Arrêter l’autopilot dans « {p} » ? Claude termine l’étape en cours, fait un commit et rédige un résumé.',
    sent: 'Envoyé. Claude le recevra à la prochaine étape.',
    stopSent: 'Arrêt demandé. L’autopilot termine l’étape en cours.',
    stopQueued: 'arrêt demandé', stopWait: 'Arrêt demandé il y a {n} : il prend effet au prochain arrêt de la session Claude. Si cette session est inactive, il s’applique quand elle reprend.',
    pacedBadge: 'pause de rythme jusqu’à {t}', pacedHint: 'Pause de rythme jusqu’à {t} (la consommation devance largement la fenêtre). Un message envoyé d’ici reçoit une réponse au réveil, parfois des heures plus tard ; l’autopilot reste actif.',
    pause: 'Pause', resume: 'Reprendre', pausedBadge: 'en pause', stWorking: 'en cours', stWaiting: 'en attente', stBlocked: 'bloqué', stFinished: 'terminé', stFinishedBar: 'terminé · {v}/{n} vérifiés', pausedHint: 'En pause. Reprenez ici ou tapez n’importe quel message sur l’ordinateur.', pauseSent: 'Pause demandée. L’autopilot termine l’étape en cours et attend.', resumeSent: 'Pause levée. Si Claude est inactif, tapez n’importe quel message sur l’ordinateur.', withdraw: 'Retirer', withdrawn: 'Message retiré.', err_delivered: 'Trop tard : Claude a déjà ce message.', settings: 'Réglages', notifyLabel: 'Me prévenir quand un projet est bloqué, terminé ou attend une limite d’usage (seulement app ouverte)', notifyDenied: 'Les notifications sont bloquées dans ce navigateur. Autorisez-les dans les réglages du site.', notifyUnsupported: 'Ce navigateur ne peut pas afficher de notifications.', notifyBlocked: '{p} : bloqué, a besoin de vous', notifyFinished: '{p} : terminé', notifyLimit: '{p} : attend la réinitialisation de la limite d’usage',
    perms: 'Autorisations', permsHint: 'Ce que le pilote automatique peut faire dans ce projet sans te demander.', pCareful: 'Prudent', pNormal: 'Normal', pFull: 'Confiance totale', pOff: 'Désactivé', swEdit: 'Modifier les fichiers du projet', swTests: 'Lancer tests et builds', swInstall: 'Installer des paquets', swGit: 'Faire des commits', swShell: 'Toute autre commande', permWeb: 'Sites web', webOff: 'Aucun', webList: 'Docs et hébergeurs de code', webAll: 'Tous les sites', permOutside: 'Tout le reste', oAsk: 'Me demander', oSkip: 'L’ignorer et le noter', permApproved: 'Approuvé pour cette exécution : {n}', permNever: 'Jamais approuvé : sudo, push, publication, déploiements, secrets, .git et .claude, rien hors du projet.', permNoProfile: 'Pas encore de profil : Claude Code demande comme d’habitude. Choisis un préréglage.', permsLocked: 'Le profil ne peut pas être écrit en toute sécurité. Utilise /autopilot:permissions dans le chat.', permsSaved: 'Enregistré.',
    pending: '{n} message(s) en attente de la prochaine étape',
    waiting: 'Vous attend ({n})',
    connected: 'connecté',
    offline: 'hors connexion',
    unauthorized: 'appairage expiré',
    updated: 'mis à jour {t}',
    pairReplace: 'Ce lien associe à nouveau l\'app à un ordinateur et remplace l\'association actuelle. N\'acceptez que si vous venez de scanner ou de copier vous-même le code d\'association de cet ordinateur.',
    repairHint: 'Cet ordinateur n’accepte plus l’appli : scannez à nouveau son code d’appairage.',
    restarting: 'L’ordinateur vient de redémarrer le serveur : réessayez dans quelques secondes.',
    pairOther: 'Appairer un autre ordinateur', wakeInfo: 'Allumez le PC de n’importe où : vobank-wake', wakeOpen: 'Ordinateur éteint ? Allumez-le',
    none: '—',
    noProjects: 'Aucun projet. Lancez le serveur avec --project <dossier>.',
    offHint: 'L’autopilot est désactivé ici. Utilisez Remote Control dans l’appli Claude pour parler à une session inactive.',
    ago: 'il y a {n}',
    in: 'dans {n}',
    passed: 'dépassé',
    min: 'min',
    h: 'h',
    d: 'j',
    s: 's',
    repair: 'Appairer à nouveau',
    notPaired: 'non connecté',
    err_not_running: 'L’autopilot n’est pas lancé dans ce projet.',
    err_starting: 'L’autopilot démarre : réessayez dans une minute.',
    err_empty: 'Le message est vide.',
    err_too_long: 'Le message est trop long (2000 caractères maximum).',
    err_too_many: 'Trop de messages en attente : attendez la prochaine étape.',
    err_link: 'L’ordinateur refuse d’écrire via un lien.',
    err_unknown_project: 'L’ordinateur ne surveille plus ce projet.',
    err_write_failed: 'L’ordinateur n’a pas pu enregistrer (disque ou autorisations).',
    err_throttled: 'Trop de tentatives échouées : réessayez plus tard.',
    err_network: 'L’ordinateur est injoignable.',
    decisions: 'Décisions à revoir ({n} ouvertes)',
    session: 'Session (en direct)', sessionEmpty: 'Rien à afficher pour l’instant : autopilot est arrêté ou la transcription de sa session est introuvable.',
    sessionSkipped: '(entrées antérieures ignorées)',
    sessionNote: 'Lecture seule : vos messages, les réponses de Claude et une ligne par commande. Les sorties de commandes, le contenu des fichiers et les résultats des outils sont omis, et les secrets évidents sont masqués ; au mieux : les réponses de Claude peuvent citer le contenu de fichiers.', sessionYou: 'Vous', sessionClaude: 'Claude',
    approve: 'Approuver',
    veto: 'Veto',
    explain: 'Expliquer',
    decApproved: 'approuvée',
    decVetoed: 'rejetée',
    decSent_approve: 'approbation envoyée',
    decSent_veto: 'veto envoyé',
    decSent_explain: 'question envoyée',
    decDelivered: 'Claude l’a reçu',
    vetoAsk: 'Opposer un veto à {d} ? Claude annule ce choix : il revient sur la partie du travail concernée ou la refait.',
    vetoPh: 'Que faire à la place (facultatif)…',
    explainAsk: 'Demandez à Claude pourquoi il a choisi {d}. La réponse apparaîtra sous la décision.',
    explainPh: 'Votre question (facultatif)…',
    err_decision_unknown: 'Cette décision n’est plus dans le journal.',
    err_decision_changed: 'Cette décision a changé dans le journal depuis que vous l’avez ouverte. Rien n’a été envoyé ; vérifiez-la et appuyez de nouveau.',
  },
  it: {
    unauthentic: 'risposta non autentica',
    err_unauthentic: 'La risposta non è autentica: il tuo computer non l’ha firmata, quindi non viene mostrata. Qualcuno su questa rete potrebbe star manomettendo il traffico.',
    outdated: 'server obsoleto',
    err_outdated: 'Il server sul PC è obsoleto: aggiorna autopilot-remote sul computer. La sua risposta non viene mostrata.',
    retry: 'Riprova',
    lastOk: 'Ultimo aggiornamento {t}',
    retryIn: 'Nuovo tentativo tra {n}',
    delivered: '✓ Consegnato a Claude',
    title: 'Autopilot',
    pairTitle: 'Collegati al computer',
    pairStep1: 'Sul computer, avvia il server di Autopilot Remote.',
    pairStep2: 'Apri la pagina di abbinamento mostrata e inquadra il codice QR con questo telefono.',
    pairOr: 'Oppure incolla qui il link di abbinamento:',
    pairBtn: 'Collega',
    pairBad: 'Questo non è un link di abbinamento (finisce con #pair=…).',
    five: 'Limite di 5 ore',
    week: 'Limite settimanale',
    resets: 'reset {t}',
    readiness: 'Avanzamento',
    next: 'In lavorazione',
    lastDone: 'Ultimo completato',
    deadline: 'Scadenza',
    activity: 'Log aggiornato',
    instruction: 'Istruzione per Claude',
    instructionPh: 'Istruzione per Claude…',
    send: 'Invia',
    openLog: 'Apri il log',
    stop: 'Ferma Autopilot',
    close: 'Chiudi',
    cancel: 'Annulla',
    stopConfirm: 'Ferma',
    on: 'attivo',
    off: 'spento',
    stopping: 'arresto in corso…',
    confirmStop: 'Fermare Autopilot in «{p}»? Claude termina il passo in corso, fa il commit e scrive un riepilogo.',
    sent: 'Inviato. Claude lo riceverà al passo successivo.',
    stopSent: 'Arresto richiesto. Autopilot termina il passo in corso.',
    stopQueued: 'arresto richiesto', stopWait: 'Arresto richiesto {n} fa: avrà effetto alla prossima pausa della sessione di Claude. Se la sessione è inattiva, avrà effetto non appena riparte.',
    pacedBadge: 'pausa di ritmo fino alle {t}', pacedHint: 'Pausa di ritmo fino alle {t} (il consumo è molto in anticipo sulla finestra). Un messaggio inviato da qui riceve risposta al risveglio, anche dopo ore; autopilot resta attivo.',
    pause: 'Pausa', resume: 'Riprendi', pausedBadge: 'in pausa', stWorking: 'al lavoro', stWaiting: 'in attesa', stBlocked: 'bloccato', stFinished: 'finito', stFinishedBar: 'finito · {v}/{n} verificati', pausedHint: 'In pausa. Riprendi da qui oppure scrivi un messaggio qualsiasi sul computer.', pauseSent: 'Pausa richiesta. Autopilot termina il passo in corso e attende.', resumeSent: 'Pausa tolta. Se Claude è inattivo, scrivi un messaggio qualsiasi sul computer.', withdraw: 'Ritira', withdrawn: 'Messaggio ritirato.', err_delivered: 'Troppo tardi: Claude ha già questo messaggio.', settings: 'Impostazioni', notifyLabel: 'Avvisami quando un progetto è bloccato, finito o attende un limite d’uso (solo con l’app aperta)', notifyDenied: 'Le notifiche sono bloccate in questo browser. Consentile nelle impostazioni del sito.', notifyUnsupported: 'Questo browser non può mostrare notifiche.', notifyBlocked: '{p}: bloccato, serve il tuo intervento', notifyFinished: '{p}: finito', notifyLimit: '{p}: in attesa del ripristino del limite d’uso',
    perms: 'Permessi', permsHint: 'Cosa può fare il pilota automatico in questo progetto senza chiederti.', pCareful: 'Prudente', pNormal: 'Normale', pFull: 'Fiducia totale', pOff: 'Disattivato', swEdit: 'Modificare i file del progetto', swTests: 'Eseguire test e build', swInstall: 'Installare pacchetti', swGit: 'Fare commit', swShell: 'Qualsiasi altro comando', permWeb: 'Siti web', webOff: 'Nessuno', webList: 'Documentazione e hosting di codice', webAll: 'Tutti i siti', permOutside: 'Tutto il resto', oAsk: 'Chiedimelo', oSkip: 'Saltarlo e annotarlo', permApproved: 'Approvati in questa esecuzione: {n}', permNever: 'Mai approvato: sudo, push, pubblicazione, deploy, segreti, .git e .claude, nulla fuori dal progetto.', permNoProfile: 'Nessun profilo ancora: Claude Code chiede come al solito. Scegli un preset.', permsLocked: 'Il profilo non può essere scritto in sicurezza. Usa /autopilot:permissions nella chat.', permsSaved: 'Salvato.',
    pending: '{n} messaggio/i in attesa del prossimo passo',
    waiting: 'In attesa di te ({n})',
    connected: 'connesso',
    offline: 'senza connessione',
    unauthorized: 'abbinamento scaduto',
    updated: 'aggiornato {t}',
    pairReplace: 'Questo link associa di nuovo l\'app a un computer e sostituisce l\'associazione attuale. Accetta solo se hai appena scansionato o copiato tu stesso il codice di associazione di questo computer.',
    repairHint: 'Questo computer non accetta più l’app: scansiona di nuovo il suo codice di abbinamento.',
    restarting: 'Il computer ha appena riavviato il server: riprova tra qualche secondo.',
    pairOther: 'Abbina un altro computer', wakeInfo: 'Accendi il PC da ovunque: vobank-wake', wakeOpen: 'Computer spento? Accendilo',
    none: '—',
    noProjects: 'Nessun progetto. Avvia il server con --project <cartella>.',
    offHint: 'Qui Autopilot è spento. Usa Remote Control nell’app Claude per parlare con una sessione inattiva.',
    ago: '{n} fa',
    in: 'tra {n}',
    passed: 'scaduto',
    min: 'min',
    h: 'h',
    d: 'g',
    s: 's',
    repair: 'Abbina di nuovo',
    notPaired: 'non abbinato',
    err_not_running: 'Autopilot non è in esecuzione in questo progetto.',
    err_starting: 'Autopilot si sta avviando: riprova tra un minuto.',
    err_empty: 'Il messaggio è vuoto.',
    err_too_long: 'Il messaggio è troppo lungo (massimo 2000 caratteri).',
    err_too_many: 'Troppi messaggi in attesa: aspetta il prossimo passo.',
    err_link: 'Il computer rifiuta di scrivere attraverso un link.',
    err_unknown_project: 'Il computer non monitora più questo progetto.',
    err_write_failed: 'Il computer non è riuscito a salvarlo (disco o permessi).',
    err_throttled: 'Troppi tentativi falliti: riprova più tardi.',
    err_network: 'Il computer non è raggiungibile.',
    decisions: 'Decisioni da rivedere ({n} aperte)',
    session: 'Sessione (live)', sessionEmpty: 'Ancora niente da mostrare: Autopilot è spento oppure il registro della sua sessione non è stato trovato.',
    sessionSkipped: '(voci precedenti saltate)',
    sessionNote: 'Sola lettura: i tuoi messaggi, le risposte di Claude e una riga per comando. Output dei comandi, contenuto dei file e risultati degli strumenti restano fuori, i segreti evidenti vengono mascherati – al meglio delle possibilità: le risposte di Claude possono citare il contenuto dei file.', sessionYou: 'Tu', sessionClaude: 'Claude',
    approve: 'Approva',
    veto: 'Veto',
    explain: 'Spiega',
    decApproved: 'approvata',
    decVetoed: 'respinta',
    decSent_approve: 'Approvazione inviata',
    decSent_veto: 'Veto inviato',
    decSent_explain: 'Domanda inviata',
    decDelivered: 'Claude l’ha ricevuto',
    vetoAsk: 'Porre il veto su {d}? Claude annullerà questa decisione e ripristinerà o rifarà la parte di lavoro interessata.',
    vetoPh: 'Cosa fare invece (facoltativo)…',
    explainAsk: 'Chiedi a Claude i motivi di {d}. La risposta comparirà sotto la decisione.',
    explainPh: 'La tua domanda (facoltativa)…',
    err_decision_unknown: 'Questa decisione non è più nel log.',
    err_decision_changed: 'Questa decisione è cambiata nel log da quando l’hai aperta. Non è stato inviato nulla; controllala e tocca di nuovo.',
  },
  ja: {
    unauthentic: '応答が正規のものではありません',
    err_unauthentic: '応答が正規のものではありません。お使いのコンピューターが署名していないため表示しません。このネットワーク上で改ざんされている可能性があります。',
    outdated: 'サーバーが古い',
    err_outdated: 'PC のサーバーが古いです。パソコンの autopilot-remote を更新してください。その応答は表示されません。',
    retry: '再試行',
    lastOk: '最終更新 {t}',
    retryIn: '{n}後に再試行',
    delivered: '✓ Claude に配信済み',
    title: 'Autopilot',
    pairTitle: 'パソコンに接続',
    pairStep1: 'パソコンで autopilot remote サーバーを起動します。',
    pairStep2: '表示されたペアリングページを開き、このスマートフォンで QR コードをスキャンします。',
    pairOr: 'または、ペアリングリンクをここに貼り付けます:',
    pairBtn: '接続',
    pairBad: 'ペアリングリンクではありません(末尾が #pair=… になります)。',
    five: '5時間の上限',
    week: '週間の上限',
    resets: '{t} にリセット',
    readiness: '進捗',
    next: '作業中',
    lastDone: '直近の完了',
    deadline: '期限',
    activity: 'ログの更新',
    instruction: 'Claude への指示',
    instructionPh: 'Claude への指示…',
    send: '送信',
    openLog: 'ログを開く',
    stop: 'Autopilot を停止',
    close: '閉じる',
    cancel: 'キャンセル',
    stopConfirm: '停止',
    on: '実行中',
    off: 'オフ',
    stopping: '停止中…',
    confirmStop: '「{p}」の Autopilot を停止しますか?Claude は現在のステップを終えてコミットし、まとめを書きます。',
    sent: '送信しました。Claude は次のステップで受け取ります。',
    stopSent: '停止をリクエストしました。Autopilot は現在のステップを終えます。',
    stopQueued: '停止をリクエスト済み', stopWait: '{n}前に停止をリクエストしました。Claude セッションが次に止まったときに有効になります。セッションが待機中の場合は、次に動き出したときに適用されます。',
    pacedBadge: '{t} までペース調整', pacedHint: '{t} までペース調整のため一時停止中(使用量がウィンドウより大幅に先行)。ここから送ったメッセージは再開時に応答され、数時間かかることがあります。Autopilot はオンのままです。',
    pause: '一時停止', resume: '再開', pausedBadge: '一時停止中', stWorking: '作業中', stWaiting: '待機中', stBlocked: '停止中(要対応)', stFinished: '完了', stFinishedBar: '完了 · 検証済み {v}/{n}', pausedHint: '一時停止中です。ここで再開するか、パソコンで何かメッセージを入力してください。', pauseSent: '一時停止をリクエストしました。Autopilot は現在のステップを終えて待機します。', resumeSent: '一時停止を解除しました。Claude が待機中の場合は、パソコンで何かメッセージを入力してください。', withdraw: '取り消し', withdrawn: 'メッセージを取り消しました。', err_delivered: '間に合いませんでした。Claude はすでにこのメッセージを受け取っています。', settings: '設定', notifyLabel: 'プロジェクトが停止中(要対応)・完了・利用上限待ちになったら通知(アプリを開いている間のみ)', notifyDenied: 'このブラウザでは通知がブロックされています。サイトの設定で許可してください。', notifyUnsupported: 'このブラウザは通知を表示できません。', notifyBlocked: '{p}: 停止中(要対応)', notifyFinished: '{p}: 完了', notifyLimit: '{p}: 利用上限のリセット待ち',
    perms: '権限', permsHint: 'このプロジェクトでオートパイロットが確認なしにできること。', pCareful: '慎重', pNormal: '標準', pFull: '完全に信頼', pOff: 'オフ', swEdit: 'プロジェクトのファイルを編集', swTests: 'テストとビルドを実行', swInstall: 'パッケージをインストール', swGit: 'git にコミット', swShell: 'その他のコマンド', permWeb: 'ウェブサイト', webOff: 'なし', webList: 'ドキュメントとコードホスト', webAll: 'すべてのサイト', permOutside: 'それ以外', oAsk: '確認する', oSkip: 'スキップして記録', permApproved: 'この実行で承認: {n}', permNever: '常に承認しないもの: sudo、push、公開、デプロイ、秘密情報、.git と .claude、プロジェクト外のすべて。', permNoProfile: 'まだプロファイルがありません。Claude Code は通常どおり確認します。プリセットを選んでください。', permsLocked: 'プロファイルを安全に書き込めません。チャットで /autopilot:permissions を使ってください。', permsSaved: '保存しました。',
    pending: '次のステップ待ちのメッセージ: {n} 件',
    waiting: 'あなたの対応待ち({n})',
    connected: '接続中',
    offline: '接続なし',
    unauthorized: 'ペアリングの期限切れ',
    updated: '{t} に更新',
    pairReplace: 'このリンクはアプリをコンピューターと再びペアリングし、現在のペアリングを置き換えます。このコンピューターのペアリングコードを自分で今スキャンまたはコピーした場合にだけ承認してください。',
    repairHint: 'このパソコンはアプリを受け付けなくなりました。ペアリングコードをもう一度スキャンしてください。',
    restarting: 'パソコンがサーバーを再起動したところです。数秒後にもう一度お試しください。',
    pairOther: '別のパソコンとペアリング', wakeInfo: 'どこからでも PC の電源を入れる: vobank-wake', wakeOpen: 'PC の電源が切れていますか?電源を入れる',
    none: '—',
    noProjects: 'プロジェクトがありません。--project <フォルダ> を付けてサーバーを起動してください。',
    offHint: 'ここでは Autopilot がオフです。待機中のセッションと話すには、Claude アプリのリモートコントロールを使ってください。',
    ago: '{n}前',
    in: '{n}後',
    passed: '期限切れ',
    min: '分',
    h: '時間',
    d: '日',
    s: '秒',
    repair: '再ペアリング',
    notPaired: '未接続',
    err_not_running: 'このプロジェクトでは Autopilot が動いていません。',
    err_starting: 'Autopilot を起動中です。1分後にもう一度お試しください。',
    err_empty: 'メッセージが空です。',
    err_too_long: 'メッセージが長すぎます(最大 2000 文字)。',
    err_too_many: '待機中のメッセージが多すぎます。次のステップまでお待ちください。',
    err_link: 'パソコンがリンク経由の書き込みを拒否しました。',
    err_unknown_project: 'パソコンはこのプロジェクトを監視していません。',
    err_write_failed: 'パソコンが保存できませんでした(ディスクまたは権限)。',
    err_throttled: '失敗が多すぎます。しばらくしてからお試しください。',
    err_network: 'パソコンに接続できません。',
    decisions: '確認待ちの判断(未対応 {n} 件)',
    session: 'セッション(ライブ)', sessionEmpty: 'まだ表示できるものがありません。autopilot がオフか、セッションの記録が見つかりません。',
    sessionSkipped: '(以前のエントリは省略されました)',
    sessionNote: '読み取り専用:あなたのメッセージ、Claude の返答、コマンドごとに 1 行を表示します。コマンドの出力、ファイルの内容、ツールの結果は表示せず、明らかな秘密情報はマスクします。ただし努力目標です:Claude 自身の返答がファイルの内容を引用することがあります。', sessionYou: 'あなた', sessionClaude: 'Claude',
    approve: '承認',
    veto: '却下',
    explain: '説明を求める',
    decApproved: '承認済み',
    decVetoed: '却下済み',
    decSent_approve: '承認を送信済み',
    decSent_veto: '却下を送信済み',
    decSent_explain: '質問を送信済み',
    decDelivered: 'Claude が受信済み',
    vetoAsk: '{d} を却下しますか?Claude はこの判断を取り消し、影響を受けた作業部分を元に戻すか作り直します。',
    vetoPh: '代わりにどうするか(任意)…',
    explainAsk: '{d} を選んだ理由を Claude に尋ねます。回答はこの判断の下に表示されます。',
    explainPh: '質問(任意)…',
    err_decision_unknown: 'この判断はもうログにありません。',
    err_decision_changed: 'この判断は開いた後にログで変更されました。何も送信していません。確認してもう一度タップしてください。',
  },
  ko: {
    unauthentic: '응답이 진짜가 아님',
    err_unauthentic: '응답이 진짜가 아닙니다. 컴퓨터가 서명하지 않아 표시하지 않습니다. 이 네트워크에서 누군가 변조하고 있을 수 있습니다.',
    outdated: '서버가 오래됨',
    err_outdated: 'PC의 서버가 오래되었습니다. 컴퓨터에서 autopilot-remote를 업데이트하세요. 그 응답은 표시되지 않습니다.',
    retry: '다시 시도',
    lastOk: '마지막 업데이트 {t}',
    retryIn: '{n} 후 다시 시도',
    delivered: '✓ Claude에게 전달됨',
    title: 'Autopilot',
    pairTitle: '컴퓨터에 연결',
    pairStep1: '컴퓨터에서 autopilot remote 서버를 실행하세요.',
    pairStep2: '표시되는 페어링 페이지를 열고 이 휴대폰으로 QR 코드를 스캔하세요.',
    pairOr: '또는 페어링 링크를 여기에 붙여넣으세요:',
    pairBtn: '연결',
    pairBad: '페어링 링크가 아닙니다(#pair=…로 끝나야 합니다).',
    five: '5시간 한도',
    week: '주간 한도',
    resets: '{t} 초기화',
    readiness: '진행률',
    next: '작업 중',
    lastDone: '최근 완료',
    deadline: '마감',
    activity: '로그 업데이트',
    instruction: 'Claude에게 보낼 지시',
    instructionPh: 'Claude에게 보낼 지시…',
    send: '보내기',
    openLog: '로그 열기',
    stop: 'Autopilot 중지',
    close: '닫기',
    cancel: '취소',
    stopConfirm: '중지',
    on: '실행 중',
    off: '꺼짐',
    stopping: '중지하는 중…',
    confirmStop: '“{p}”의 Autopilot을 중지할까요? Claude가 현재 단계를 마치고 커밋한 뒤 요약을 작성합니다.',
    sent: '전송했습니다. Claude가 다음 단계에서 받습니다.',
    stopSent: '중지를 요청했습니다. Autopilot이 현재 단계를 마칩니다.',
    stopQueued: '중지 요청됨', stopWait: '{n} 전에 중지를 요청했습니다. Claude 세션이 다음에 멈출 때 적용됩니다. 세션이 유휴 상태라면 다시 실행될 때 적용됩니다.',
    pacedBadge: '{t}까지 속도 조절', pacedHint: '{t}까지 속도 조절을 위해 일시정지(사용량이 창보다 크게 앞섬). 여기서 보낸 메시지는 재개 시 응답되며 몇 시간 걸릴 수 있습니다. Autopilot은 켜진 상태입니다.',
    pause: '일시정지', resume: '재개', pausedBadge: '일시정지됨', stWorking: '작업 중', stWaiting: '대기 중', stBlocked: '막힘', stFinished: '완료', stFinishedBar: '완료 · 검증 {v}/{n}', pausedHint: '일시정지됨. 여기서 재개하거나 컴퓨터에서 아무 메시지나 입력하세요.', pauseSent: '일시정지를 요청했습니다. Autopilot이 현재 단계를 마치고 대기합니다.', resumeSent: '일시정지를 해제했습니다. Claude가 유휴 상태라면 컴퓨터에서 아무 메시지나 입력하세요.', withdraw: '철회', withdrawn: '메시지를 철회했습니다.', err_delivered: '늦었습니다. Claude가 이미 이 메시지를 받았습니다.', settings: '설정', notifyLabel: '프로젝트가 막히거나 완료되거나 사용 한도를 기다릴 때 알림(앱이 열려 있는 동안만)', notifyDenied: '이 브라우저에서 알림이 차단되어 있습니다. 사이트 설정에서 허용하세요.', notifyUnsupported: '이 브라우저는 알림을 표시할 수 없습니다.', notifyBlocked: '{p}: 막힘, 확인 필요', notifyFinished: '{p}: 완료', notifyLimit: '{p}: 사용 한도 초기화 대기 중',
    perms: '권한', permsHint: '이 프로젝트에서 자동 조종이 묻지 않고 할 수 있는 일.', pCareful: '신중', pNormal: '보통', pFull: '완전 신뢰', pOff: '끄기', swEdit: '프로젝트 파일 편집', swTests: '테스트와 빌드 실행', swInstall: '패키지 설치', swGit: 'git 커밋', swShell: '그 밖의 모든 명령', permWeb: '웹사이트', webOff: '없음', webList: '문서와 코드 호스팅', webAll: '모든 웹사이트', permOutside: '그 밖의 경우', oAsk: '나에게 묻기', oSkip: '건너뛰고 기록', permApproved: '이번 실행에서 승인: {n}', permNever: '절대 승인하지 않음: sudo, push, 게시, 배포, 비밀 정보, .git과 .claude, 프로젝트 밖의 모든 것.', permNoProfile: '아직 프로필이 없습니다: Claude Code가 평소처럼 묻습니다. 프리셋을 고르세요.', permsLocked: '프로필을 안전하게 쓸 수 없습니다. 채팅에서 /autopilot:permissions를 사용하세요.', permsSaved: '저장했습니다.',
    pending: '다음 단계를 기다리는 메시지 {n}개',
    waiting: '응답 대기 중 ({n})',
    connected: '연결됨',
    offline: '연결 없음',
    unauthorized: '페어링 만료',
    updated: '{t} 업데이트',
    pairReplace: '이 링크는 앱을 컴퓨터와 다시 페어링하고 현재 페어링을 바꿉니다. 이 컴퓨터의 페어링 코드를 방금 직접 스캔하거나 복사한 경우에만 수락하세요.',
    repairHint: '이 컴퓨터가 더 이상 앱을 받아들이지 않습니다. 페어링 코드를 다시 스캔하세요.',
    restarting: '컴퓨터가 방금 서버를 다시 시작했습니다. 몇 초 후 다시 시도하세요.',
    pairOther: '다른 컴퓨터와 페어링', wakeInfo: '어디서나 PC 켜기: vobank-wake', wakeOpen: '컴퓨터가 꺼져 있나요? 켜기',
    none: '—',
    noProjects: '프로젝트가 없습니다. --project <폴더> 옵션으로 서버를 시작하세요.',
    offHint: '여기서는 Autopilot이 꺼져 있습니다. 대기 중인 세션과 대화하려면 Claude 앱의 원격 제어를 사용하세요.',
    ago: '{n} 전',
    in: '{n} 후',
    passed: '지남',
    min: '분',
    h: '시간',
    d: '일',
    s: '초',
    repair: '다시 페어링',
    notPaired: '연결 안 됨',
    err_not_running: '이 프로젝트에서는 Autopilot이 실행 중이 아닙니다.',
    err_starting: 'Autopilot을 시작하는 중입니다. 1분 후 다시 시도하세요.',
    err_empty: '메시지가 비어 있습니다.',
    err_too_long: '메시지가 너무 깁니다(최대 2000자).',
    err_too_many: '대기 중인 메시지가 너무 많습니다. 다음 단계까지 기다리세요.',
    err_link: '컴퓨터가 링크를 통한 쓰기를 거부했습니다.',
    err_unknown_project: '컴퓨터가 더 이상 이 프로젝트를 감시하지 않습니다.',
    err_write_failed: '컴퓨터가 저장하지 못했습니다(디스크 또는 권한).',
    err_throttled: '실패한 시도가 너무 많습니다. 나중에 다시 시도하세요.',
    err_network: '컴퓨터에 연결할 수 없습니다.',
    decisions: '검토할 결정 (미처리 {n}개)',
    session: '세션 (실시간)', sessionEmpty: '아직 표시할 내용이 없습니다. autopilot이 꺼져 있거나 세션 기록을 찾을 수 없습니다.',
    sessionSkipped: '(이전 항목 건너뜀)',
    sessionNote: '읽기 전용: 내 메시지, Claude의 답변, 명령당 한 줄을 보여 줍니다. 명령 출력, 파일 내용, 도구 결과는 제외하고 명백한 비밀은 가립니다. 최선의 노력일 뿐입니다. Claude 자신의 답변이 파일 내용을 인용할 수 있습니다.', sessionYou: '나', sessionClaude: 'Claude',
    approve: '승인',
    veto: '거부',
    explain: '설명 요청',
    decApproved: '승인됨',
    decVetoed: '거부됨',
    decSent_approve: '승인 전송됨',
    decSent_veto: '거부 전송됨',
    decSent_explain: '질문 전송됨',
    decDelivered: 'Claude가 받음',
    vetoAsk: '{d}을(를) 거부할까요? Claude가 이 결정을 취소하고, 영향을 받은 작업 부분을 되돌리거나 다시 만듭니다.',
    vetoPh: '대신 어떻게 할지 (선택)…',
    explainAsk: 'Claude에게 {d}을(를) 선택한 이유를 묻습니다. 답변은 결정 아래에 표시됩니다.',
    explainPh: '질문 (선택)…',
    err_decision_unknown: '이 결정은 더 이상 로그에 없습니다.',
    err_decision_changed: '이 결정은 연 뒤에 로그에서 바뀌었습니다. 아무것도 전송되지 않았습니다. 확인한 뒤 다시 누르세요.',
  },
  tr: {
    unauthentic: 'yanıt gerçek değil',
    err_unauthentic: 'Yanıt gerçek değil: bilgisayarın imzalamadı, bu yüzden gösterilmiyor. Bu ağdaki biri müdahale ediyor olabilir.',
    outdated: 'sunucu eski',
    err_outdated: 'Bilgisayardaki sunucu eski: bilgisayarda autopilot-remote’u güncelle. Yanıtı gösterilmiyor.',
    retry: 'Yeniden dene',
    lastOk: 'Son güncelleme {t}',
    retryIn: '{n} sonra yeniden denenecek',
    delivered: '✓ Claude’a iletildi',
    title: 'Autopilot',
    pairTitle: 'Bilgisayarına bağlan',
    pairStep1: 'Bilgisayarda autopilot remote sunucusunu çalıştır.',
    pairStep2: 'Gösterdiği eşleştirme sayfasını aç ve QR kodunu bu telefonla tara.',
    pairOr: 'Veya eşleştirme bağlantısını buraya yapıştır:',
    pairBtn: 'Bağlan',
    pairBad: 'Bu bir eşleştirme bağlantısı değil (#pair=… ile bitmeli).',
    five: '5 saatlik limit',
    week: 'Haftalık limit',
    resets: 'sıfırlanma {t}',
    readiness: 'İlerleme',
    next: 'Üzerinde çalışılan',
    lastDone: 'Son yapılan',
    deadline: 'Son tarih',
    activity: 'Günlük güncellendi',
    instruction: 'Claude için talimat',
    instructionPh: 'Claude için talimat…',
    send: 'Gönder',
    openLog: 'Günlüğü aç',
    stop: 'Autopilot’u durdur',
    close: 'Kapat',
    cancel: 'İptal',
    stopConfirm: 'Durdur',
    on: 'çalışıyor',
    off: 'kapalı',
    stopping: 'durduruluyor…',
    confirmStop: '“{p}” içindeki autopilot durdurulsun mu? Claude mevcut adımı bitirir, commit yapar ve bir özet yazar.',
    sent: 'Gönderildi. Claude bir sonraki adımda alacak.',
    stopSent: 'Durdurma istendi. Autopilot mevcut adımı bitirecek.',
    stopQueued: 'durdurma istendi', stopWait: 'Durdurma {n} önce istendi: Claude oturumu bir sonraki durduğunda uygulanır. Oturum boştaysa yeniden çalıştığında uygulanır.',
    pacedBadge: '{t} saatine kadar hız ayarı', pacedHint: '{t} saatine kadar hız ayarı duraklaması (kullanım pencerenin çok önünde). Buradan gönderilen mesaj uyanınca yanıtlanır, saatler sürebilir; Autopilot açık kalır.',
    pause: 'Duraklat', resume: 'Sürdür', pausedBadge: 'duraklatıldı', stWorking: 'çalışıyor', stWaiting: 'bekliyor', stBlocked: 'engellendi', stFinished: 'bitti', stFinishedBar: 'bitti · {v}/{n} doğrulandı', pausedHint: 'Duraklatıldı. Buradan sürdürün veya bilgisayarda herhangi bir mesaj yazın.', pauseSent: 'Duraklatma istendi. Autopilot mevcut adımı bitirip bekleyecek.', resumeSent: 'Duraklatma kaldırıldı. Claude boştaysa bilgisayarda herhangi bir mesaj yazın.', withdraw: 'Geri çek', withdrawn: 'Mesaj geri çekildi.', err_delivered: 'Çok geç: Claude bu mesajı zaten aldı.', settings: 'Ayarlar', notifyLabel: 'Bir proje engellendiğinde, bittiğinde veya kullanım sınırını beklediğinde bildir (yalnızca uygulama açıkken)', notifyDenied: 'Bildirimler bu tarayıcıda engellenmiş. Site ayarlarından izin verin.', notifyUnsupported: 'Bu tarayıcı bildirim gösteremiyor.', notifyBlocked: '{p}: engellendi, size ihtiyacı var', notifyFinished: '{p}: bitti', notifyLimit: '{p}: kullanım sınırının sıfırlanmasını bekliyor',
    perms: 'İzinler', permsHint: 'Otopilotun bu projede sana sormadan yapabilecekleri.', pCareful: 'Temkinli', pNormal: 'Normal', pFull: 'Tam güven', pOff: 'Kapalı', swEdit: 'Proje dosyalarını düzenle', swTests: 'Test ve derleme çalıştır', swInstall: 'Paket kur', swGit: 'Git’e commit et', swShell: 'Diğer her komut', permWeb: 'Web siteleri', webOff: 'Hiçbiri', webList: 'Belgeler ve kod barındırıcılar', webAll: 'Tüm siteler', permOutside: 'Diğer her şey', oAsk: 'Bana sor', oSkip: 'Atla ve not et', permApproved: 'Bu çalıştırmada onaylanan: {n}', permNever: 'Asla onaylanmaz: sudo, push, yayınlama, dağıtım, gizli bilgiler, .git ve .claude, proje dışındaki her şey.', permNoProfile: 'Henüz profil yok: Claude Code her zamanki gibi sorar. Bir ön ayar seç.', permsLocked: 'Profil güvenle yazılamıyor. Sohbette /autopilot:permissions kullan.', permsSaved: 'Kaydedildi.',
    pending: 'Sonraki adımı bekleyen {n} mesaj',
    waiting: 'Seni bekliyor ({n})',
    connected: 'bağlı',
    offline: 'bağlantı yok',
    unauthorized: 'eşleştirme süresi doldu',
    updated: 'güncellendi {t}',
    pairReplace: 'Bu bağlantı uygulamayı bir bilgisayarla yeniden eşler ve mevcut eşleşmenin yerini alır. Yalnızca bu bilgisayarın eşleme kodunu az önce kendiniz taradıysanız veya kopyaladıysanız kabul edin.',
    repairHint: 'Bu bilgisayar artık uygulamayı kabul etmiyor: eşleştirme kodunu yeniden tara.',
    restarting: 'Bilgisayar sunucuyu az önce yeniden başlattı: birkaç saniye sonra tekrar dene.',
    pairOther: 'Başka bir bilgisayarla eşleştir', wakeInfo: 'PC’yi her yerden aç: vobank-wake', wakeOpen: 'Bilgisayar kapalı mı? Aç',
    none: '—',
    noProjects: 'Proje yok. Sunucuyu --project <klasör> ile başlat.',
    offHint: 'Autopilot burada kapalı. Boştaki bir oturumla konuşmak için Claude uygulamasındaki Uzaktan Kontrol’ü kullan.',
    ago: '{n} önce',
    in: '{n} sonra',
    passed: 'geçti',
    min: 'dk',
    h: 'sa',
    d: 'g',
    s: 'sn',
    repair: 'Yeniden eşleştir',
    notPaired: 'bağlı değil',
    err_not_running: 'Bu projede autopilot çalışmıyor.',
    err_starting: 'Autopilot yeni başlıyor: bir dakika sonra tekrar dene.',
    err_empty: 'Mesaj boş.',
    err_too_long: 'Mesaj çok uzun (en fazla 2000 karakter).',
    err_too_many: 'Çok fazla mesaj bekliyor: sonraki adımı bekle.',
    err_link: 'Bilgisayar bağlantı üzerinden yazmayı reddetti.',
    err_unknown_project: 'Bilgisayar artık bu projeyi izlemiyor.',
    err_write_failed: 'Bilgisayar kaydedemedi (disk veya izinler).',
    err_throttled: 'Çok fazla başarısız deneme: daha sonra tekrar dene.',
    err_network: 'Bilgisayara ulaşılamıyor.',
    decisions: 'İncelenecek kararlar ({n} açık)',
    session: 'Oturum (canlı)', sessionEmpty: 'Henüz gösterilecek bir şey yok: autopilot kapalı veya oturum kaydı bulunamadı.',
    sessionSkipped: '(önceki girdiler atlandı)',
    sessionNote: 'Salt okunur: mesajların, Claude’un yanıtları ve her komut için bir satır. Komut çıktıları, dosya içerikleri ve araç sonuçları gösterilmez, belirgin sırlar maskelenir; elden geleni yapılır: Claude’un kendi yanıtları dosya içeriklerinden alıntı yapabilir.', sessionYou: 'Sen', sessionClaude: 'Claude',
    approve: 'Onayla',
    veto: 'Veto et',
    explain: 'Açıkla',
    decApproved: 'onaylandı',
    decVetoed: 'veto edildi',
    decSent_approve: 'onay gönderildi',
    decSent_veto: 'veto gönderildi',
    decSent_explain: 'soru gönderildi',
    decDelivered: 'Claude aldı',
    vetoAsk: '{d} veto edilsin mi? Claude bu kararı geri alır: etkilediği iş bölümünü geri alır ya da yeniden yapar.',
    vetoPh: 'Bunun yerine ne yapılsın (isteğe bağlı)…',
    explainAsk: 'Claude’a {d} kararını neden verdiğini sor. Yanıt kararın altında görünür.',
    explainPh: 'Sorun (isteğe bağlı)…',
    err_decision_unknown: 'Bu karar artık günlükte yok.',
    err_decision_changed: 'Bu karar, açtığınızdan beri günlükte değişti. Hiçbir şey gönderilmedi; kontrol edip tekrar dokunun.',
  },
  pl: {
    unauthentic: 'odpowiedź nieautentyczna',
    err_unauthentic: 'Odpowiedź jest nieautentyczna: Twój komputer jej nie podpisał, więc nie jest pokazywana. Ktoś w tej sieci może ją podmieniać.',
    outdated: 'serwer jest nieaktualny',
    err_outdated: 'Serwer na komputerze jest nieaktualny: zaktualizuj autopilot-remote na komputerze. Jego odpowiedź nie jest pokazywana.',
    retry: 'Ponów',
    lastOk: 'Ostatnia aktualizacja {t}',
    retryIn: 'Ponowna próba za {n}',
    delivered: '✓ Dostarczono do Claude',
    title: 'Autopilot',
    pairTitle: 'Połącz z komputerem',
    pairStep1: 'Na komputerze uruchom serwer autopilot remote.',
    pairStep2: 'Otwórz wyświetloną stronę parowania i zeskanuj kod QR tym telefonem.',
    pairOr: 'Albo wklej tutaj link parowania:',
    pairBtn: 'Połącz',
    pairBad: 'To nie jest link parowania (kończy się na #pair=…).',
    five: 'Limit 5-godzinny',
    week: 'Limit tygodniowy',
    resets: 'reset {t}',
    readiness: 'Postęp',
    next: 'W toku',
    lastDone: 'Ostatnio zrobione',
    deadline: 'Termin',
    activity: 'Dziennik zaktualizowany',
    instruction: 'Polecenie dla Claude',
    instructionPh: 'Polecenie dla Claude…',
    send: 'Wyślij',
    openLog: 'Otwórz dziennik',
    stop: 'Zatrzymaj autopilota',
    close: 'Zamknij',
    cancel: 'Anuluj',
    stopConfirm: 'Zatrzymaj',
    on: 'działa',
    off: 'wyłączony',
    stopping: 'zatrzymywanie…',
    confirmStop: 'Zatrzymać autopilota w „{p}”? Claude dokończy bieżący krok, zrobi commit i napisze podsumowanie.',
    sent: 'Wysłano. Claude odbierze to w następnym kroku.',
    stopSent: 'Zażądano zatrzymania. Autopilot dokończy bieżący krok.',
    stopQueued: 'zażądano zatrzymania', stopWait: 'Zatrzymanie zażądane {n} temu: zadziała, gdy sesja Claude następnym razem się zatrzyma. Jeśli sesja jest bezczynna — gdy znów zacznie działać.',
    pacedBadge: 'pauza tempa do {t}', pacedHint: 'Pauza tempa do {t} (zużycie mocno wyprzedza okno). Wiadomość stąd dostanie odpowiedź po wznowieniu, nawet po kilku godzinach; autopilot pozostaje włączony.',
    pause: 'Pauza', resume: 'Wznów', pausedBadge: 'wstrzymano', stWorking: 'pracuje', stWaiting: 'czeka', stBlocked: 'zablokowany', stFinished: 'zakończony', stFinishedBar: 'zakończony · zweryfikowano {v}/{n}', pausedHint: 'Wstrzymano. Wznów tutaj lub wpisz dowolną wiadomość na komputerze.', pauseSent: 'Zażądano pauzy. Autopilot dokończy bieżący krok i będzie czekać.', resumeSent: 'Pauza zdjęta. Jeśli Claude jest bezczynny, wpisz dowolną wiadomość na komputerze.', withdraw: 'Wycofaj', withdrawn: 'Wiadomość wycofana.', err_delivered: 'Za późno: Claude już ma tę wiadomość.', settings: 'Ustawienia', notifyLabel: 'Powiadamiaj, gdy projekt jest zablokowany, zakończony lub czeka na limit użycia (tylko gdy aplikacja jest otwarta)', notifyDenied: 'Powiadomienia są zablokowane w tej przeglądarce. Zezwól na nie w ustawieniach witryny.', notifyUnsupported: 'Ta przeglądarka nie potrafi pokazywać powiadomień.', notifyBlocked: '{p}: zablokowany, potrzebuje Ciebie', notifyFinished: '{p}: zakończony', notifyLimit: '{p}: czeka na reset limitu użycia',
    perms: 'Uprawnienia', permsHint: 'Co autopilot może robić w tym projekcie bez pytania.', pCareful: 'Ostrożnie', pNormal: 'Normalnie', pFull: 'Pełne zaufanie', pOff: 'Wył.', swEdit: 'Edytować pliki projektu', swTests: 'Uruchamiać testy i buildy', swInstall: 'Instalować pakiety', swGit: 'Commitować', swShell: 'Dowolne inne polecenie', permWeb: 'Strony', webOff: 'Żadne', webList: 'Dokumentacja i hosting kodu', webAll: 'Wszystkie strony', permOutside: 'Wszystko inne', oAsk: 'Zapytaj mnie', oSkip: 'Pomiń i zanotuj', permApproved: 'Zatwierdzone w tym przebiegu: {n}', permNever: 'Nigdy nie zatwierdzane: sudo, push, publikacja, wdrożenia, sekrety, .git i .claude, nic poza projektem.', permNoProfile: 'Brak profilu: Claude Code pyta jak zwykle. Wybierz ustawienie.', permsLocked: 'Profilu nie da się bezpiecznie zapisać. Użyj /autopilot:permissions w czacie.', permsSaved: 'Zapisano.',
    pending: 'Wiadomości czekające na następny krok: {n}',
    waiting: 'Czeka na ciebie ({n})',
    connected: 'połączono',
    offline: 'brak połączenia',
    unauthorized: 'parowanie wygasło',
    updated: 'zaktualizowano {t}',
    pairReplace: 'Ten link ponownie paruje aplikację z komputerem i zastępuje obecne parowanie. Zaakceptuj tylko, jeśli przed chwilą sam zeskanowałeś lub skopiowałeś kod parowania tego komputera.',
    repairHint: 'Ten komputer już nie akceptuje aplikacji: zeskanuj jego kod parowania ponownie.',
    restarting: 'Komputer właśnie zrestartował serwer: spróbuj ponownie za kilka sekund.',
    pairOther: 'Sparuj z innym komputerem', wakeInfo: 'Włącz komputer z dowolnego miejsca: vobank-wake', wakeOpen: 'Komputer wyłączony? Włącz go',
    none: '—',
    noProjects: 'Brak projektów. Uruchom serwer z --project <folder>.',
    offHint: 'Autopilot jest tu wyłączony. Użyj Remote Control w aplikacji Claude, aby porozmawiać z bezczynną sesją.',
    ago: '{n} temu',
    in: 'za {n}',
    passed: 'minęło',
    min: 'min',
    h: 'godz.',
    d: 'd',
    s: 's',
    repair: 'Sparuj ponownie',
    notPaired: 'niepołączony',
    err_not_running: 'Autopilot nie działa w tym projekcie.',
    err_starting: 'Autopilot dopiero się uruchamia: spróbuj ponownie za minutę.',
    err_empty: 'Wiadomość jest pusta.',
    err_too_long: 'Wiadomość jest za długa (maksymalnie 2000 znaków).',
    err_too_many: 'Zbyt wiele wiadomości czeka: poczekaj na następny krok.',
    err_link: 'Komputer odmówił zapisu przez dowiązanie.',
    err_unknown_project: 'Komputer już nie obserwuje tego projektu.',
    err_write_failed: 'Komputer nie mógł tego zapisać (dysk lub uprawnienia).',
    err_throttled: 'Zbyt wiele nieudanych prób: spróbuj później.',
    err_network: 'Nie można połączyć się z komputerem.',
    decisions: 'Decyzje do przejrzenia (otwarte: {n})',
    session: 'Sesja (na żywo)', sessionEmpty: 'Na razie nic do pokazania: autopilot jest wyłączony lub nie znaleziono zapisu sesji.',
    sessionSkipped: '(wcześniejsze wpisy pominięto)',
    sessionNote: 'Tylko do odczytu: twoje wiadomości, odpowiedzi Claude i jedna linia na polecenie. Wyniki poleceń, zawartość plików i wyniki narzędzi są pomijane, a oczywiste sekrety maskowane – w miarę możliwości: własne odpowiedzi Claude mogą cytować zawartość plików.', sessionYou: 'Ty', sessionClaude: 'Claude',
    approve: 'Zatwierdź',
    veto: 'Weto',
    explain: 'Wyjaśnij',
    decApproved: 'zatwierdzona',
    decVetoed: 'zawetowana',
    decSent_approve: 'zatwierdzenie wysłane',
    decSent_veto: 'weto wysłane',
    decSent_explain: 'pytanie wysłane',
    decDelivered: 'Claude otrzymał',
    vetoAsk: 'Zawetować {d}? Claude cofnie tę decyzję: wycofa albo przerobi część pracy, której dotyczyła.',
    vetoPh: 'Co zrobić zamiast tego (opcjonalnie)…',
    explainAsk: 'Zapytaj Claude, dlaczego wybrał {d}. Odpowiedź pojawi się pod decyzją.',
    explainPh: 'Twoje pytanie (opcjonalnie)…',
    err_decision_unknown: 'Tej decyzji nie ma już w dzienniku.',
    err_decision_changed: 'Ta decyzja zmieniła się w dzienniku po jej otwarciu. Nic nie wysłano; sprawdź ją i dotknij ponownie.',
  },
  uk: {
    unauthentic: 'відповідь не автентична',
    err_unauthentic: 'Відповідь не автентична: твій комп’ютер її не підписав, тому її не показано. Хтось у цій мережі може її підміняти.',
    outdated: 'сервер застарів',
    err_outdated: 'Сервер на комп’ютері застарів: онови autopilot-remote на комп’ютері. Його відповідь не показано.',
    retry: 'Повторити',
    lastOk: 'Оновлено {t}',
    retryIn: 'Повтор через {n}',
    delivered: '✓ Доставлено Claude',
    title: 'Автопілот',
    pairTitle: 'Підключення до комп’ютера',
    pairStep1: 'На комп’ютері запусти сервер autopilot remote.',
    pairStep2: 'Відкрий сторінку сполучення, яку він покаже, і скануй QR-код цим телефоном.',
    pairOr: 'Або встав посилання сполучення:',
    pairBtn: 'Підключити',
    pairBad: 'Це не посилання сполучення (воно закінчується на #pair=…).',
    five: 'Ліміт 5 годин',
    week: 'Тижневий ліміт',
    resets: 'скидання {t}',
    readiness: 'Готовність',
    next: 'Зараз робить',
    lastDone: 'Останнє зроблене',
    deadline: 'Термін',
    activity: 'Журнал оновлено',
    instruction: 'Вказівка для Claude',
    instructionPh: 'Вказівка для Claude…',
    send: 'Надіслати',
    openLog: 'Журнал',
    stop: 'Зупинити автопілот',
    close: 'Закрити',
    cancel: 'Скасувати',
    stopConfirm: 'Зупинити',
    on: 'працює',
    off: 'вимкнено',
    stopping: 'зупиняється…',
    confirmStop: 'Зупинити автопілот у «{p}»? Claude завершить поточний крок, зробить коміт і напише підсумок.',
    sent: 'Надіслано. Claude отримає на наступному кроці.',
    stopSent: 'Запит на зупинку надіслано. Автопілот завершить поточний крок.',
    stopQueued: 'запит на зупинку', stopWait: 'Запит на зупинку надіслано {n} тому: спрацює, коли сесія Claude наступного разу зупиниться. Якщо сесія простоює — коли вона знову запрацює.',
    pacedBadge: 'пауза до {t}', pacedHint: 'Пауза за темпом до {t} (витрата ліміту сильно випереджає вікно). Повідомлення звідси отримає відповідь після пробудження, до кількох годин; автопілот лишається увімкненим.',
    pause: 'Пауза', resume: 'Продовжити', pausedBadge: 'на паузі', stWorking: 'працює', stWaiting: 'чекає', stBlocked: 'заблоковано', stFinished: 'завершено', stFinishedBar: 'завершено · перевірено {v}/{n}', pausedHint: 'На паузі. Продовжити можна тут або будь-яким повідомленням на комп’ютері.', pauseSent: 'Паузу запитано. Автопілот завершить поточний крок і чекатиме.', resumeSent: 'Паузу знято. Якщо Claude простоює, напишіть будь-яке повідомлення на комп’ютері.', withdraw: 'Відкликати', withdrawn: 'Повідомлення відкликано.', err_delivered: 'Запізно: Claude вже отримав це повідомлення.', settings: 'Налаштування', notifyLabel: 'Сповіщати, коли проєкт заблоковано, завершено або він чекає на ліміт (лише поки застосунок відкритий)', notifyDenied: 'Сповіщення в цьому браузері заборонено. Дозвольте їх у налаштуваннях сайту.', notifyUnsupported: 'Цей браузер не вміє показувати сповіщення.', notifyBlocked: '{p}: заблоковано, потрібна ваша допомога', notifyFinished: '{p}: завершено', notifyLimit: '{p}: чекає на скидання ліміту',
    perms: 'Доступи', permsHint: 'Що автопілоту можна робити в цьому проєкті без запитань.', pCareful: 'Обережно', pNormal: 'Звичайно', pFull: 'Повна довіра', pOff: 'Вимк.', swEdit: 'Змінювати файли проєкту', swTests: 'Запускати тести й збірку', swInstall: 'Встановлювати пакети', swGit: 'Робити коміти', swShell: 'Будь-які інші команди', permWeb: 'Сайти', webOff: 'Жодні', webList: 'Документація й хостинги коду', webAll: 'Усі сайти', permOutside: 'Усе інше', oAsk: 'Запитати мене', oSkip: 'Пропустити й записати', permApproved: 'Схвалено в цьому прогоні: {n}', permNever: 'Ніколи не схвалюється: sudo, push, публікація, деплой, секрети, .git і .claude, усе поза проєктом.', permNoProfile: 'Профілю ще немає: Claude Code питає як зазвичай. Обери набір.', permsLocked: 'Профіль не можна безпечно записати. Використай /autopilot:permissions у чаті.', permsSaved: 'Збережено.',
    pending: 'Чекають наступного кроку: {n}',
    waiting: 'Чекає на тебе ({n})',
    connected: 'на зв’язку',
    offline: 'немає зв’язку',
    unauthorized: 'потрібно підключити знову',
    updated: 'оновлено {t}',
    pairReplace: 'Це посилання знову під\'єднує застосунок до комп\'ютера і замінює поточне під\'єднання. Погоджуйтеся, лише якщо ви самі щойно відсканували або скопіювали код під\'єднання цього комп\'ютера.',
    repairHint: 'Комп’ютер більше не приймає застосунок: скануй його код сполучення ще раз.',
    restarting: 'На комп’ютері щойно перезапустився сервер: спробуй за кілька секунд.',
    pairOther: 'Підключити інший комп’ютер', wakeInfo: 'Увімкнути ПК звідки завгодно: vobank-wake', wakeOpen: 'Комп’ютер вимкнено? Увімкнути',
    none: '—',
    noProjects: 'Немає проєктів. Запусти сервер із --project <тека>.',
    offHint: 'Тут автопілот вимкнено. Щоб поговорити з неактивною сесією, використай Remote Control у застосунку Claude.',
    ago: '{n} тому',
    in: 'через {n}',
    passed: 'минув',
    min: 'хв',
    h: 'год',
    d: 'д',
    s: 'с',
    repair: 'Підключити знову',
    notPaired: 'не підключено',
    err_not_running: 'У цьому проєкті автопілот не запущено.',
    err_starting: 'Автопілот лише запускається: спробуй за хвилину.',
    err_empty: 'Повідомлення порожнє.',
    err_too_long: 'Повідомлення задовге (не більше 2000 символів).',
    err_too_many: 'Забагато повідомлень чекають на доставку: дочекайся наступного кроку.',
    err_link: 'Комп’ютер відмовився писати через посилання.',
    err_unknown_project: 'Комп’ютер більше не стежить за цим проєктом.',
    err_write_failed: 'Комп’ютер не зміг зберегти (диск або права).',
    err_throttled: 'Забагато невдалих спроб: спробуй пізніше.',
    err_network: 'Комп’ютер недоступний.',
    decisions: 'Рішення на перевірку (відкрито: {n})',
    session: 'Сесія (наживо)', sessionEmpty: 'Поки нічого показувати: автопілот вимкнено або запис сесії не знайдено.',
    sessionSkipped: '(попередні записи пропущено)',
    sessionNote: 'Лише читання: твої повідомлення, відповіді Claude і по одному рядку на команду. Вивід команд, вміст файлів і результати інструментів не показуються, очевидні секрети маскуються — наскільки можливо: власні відповіді Claude можуть цитувати вміст файлів.', sessionYou: 'Ти', sessionClaude: 'Claude',
    approve: 'Схвалити',
    veto: 'Вето',
    explain: 'Пояснити',
    decApproved: 'схвалено',
    decVetoed: 'вето',
    decSent_approve: 'схвалення надіслано',
    decSent_veto: 'вето надіслано',
    decSent_explain: 'запитання надіслано',
    decDelivered: 'Claude отримав',
    vetoAsk: 'Накласти вето на {d}? Claude скасує це рішення: відкотить або переробить частину роботи, яку воно визначило.',
    vetoPh: 'Як зробити натомість (необов’язково)…',
    explainAsk: 'Запитати Claude, чому він обрав {d}. Відповідь з’явиться під рішенням.',
    explainPh: 'Твоє запитання (необов’язково)…',
    err_decision_unknown: 'Цього рішення більше немає в журналі.',
    err_decision_changed: 'Це рішення змінилося в журналі після того, як ви його відкрили. Нічого не надіслано; перевірте і натисніть ще раз.',
  },
};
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
const lang = pickLang();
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
  // A link with another token would silently replace the pairing (login CSRF: any page can link here). With a
  // pairing already saved, ask first; the first pairing needs no question (the user just scanned the code).
  const cur = token();
  if (cur && cur !== m[1] && !window.confirm(t('pairReplace'))) {
    history.replaceState(null, '', location.pathname + location.search);   // drop the offered token, keep ?api=
    return false;
  }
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
  let res, buf;
  try {
    res = await fetch(API_BASE + path, opts);
    buf = new Uint8Array(await res.arrayBuffer());
  } catch (cause) {   // "Failed to fetch" and friends: say it in the app's language
    const e = new Error(cause && cause.message || 'network'); e.code = 'network'; throw e;
  }
  // Every reply is signed by the computer over our nonce, the status and the body. Without that a listener on
  // plain-HTTP Wi-Fi could rewrite what is shown (a made-up "Waiting for you" item). A 401 is judged by its
  // own signed clock below, so a forged one can at worst show "pairing expired".
  // 401 and 429 come before the request is verified, so the server does not sign them (round 29): they only ever
  // make the app show an error, never data, so they are taken unsigned.
  if (res.status !== 401 && res.status !== 429 && !ArSign.verifyReply(token(), headers['X-AR-Nonce'], res.status, buf, res.headers.get('X-AR-Reply-Sig'))) {
    // No signature header at all, from a server that names no version or an older one: it predates signed
    // replies, so say "update the server" instead of "tampering". A signature that is present but wrong
    // (or a header stripped from a current server's reply) stays the tampering message. Either way nothing is shown.
    const e = new Error('reply not authentic');
    e.code = !res.headers.get('X-AR-Reply-Sig') && ArSign.serverPredatesReplySigs(buf) ? 'outdated' : 'unauthentic';
    throw e;
  }
  let data = null;
  try { data = JSON.parse(new TextDecoder().decode(buf)); } catch { /* not JSON */ }
  if (res.status === 401) {
    if (!retried) {
      // A wrong phone clock fails the signature: adopt the computer's time only if it is signed with our
      // token over our nonce (a man in the middle cannot fake it), then try once more before unpairing.
      const n = data && data.now;
      if (typeof n === 'number' && typeof data.now_sig === 'string'
          && ArSign.equal(data.now_sig, ArSign.hmacHex(token(), `clock\n${headers['X-AR-Nonce']}\n${n}`))) {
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
  area.setAttribute('aria-label', t('instruction'));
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
      card._awaiting = true;   // queued now; the next status says whether Claude has it yet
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
  $('.pauseBtn', card).addEventListener('click', async () => {
    const p = projects.get(id);
    if (!p) return;
    const pause = !p.paused;
    try {
      await api('/api/pause', { id, pause });
      toast(t(pause ? 'pauseSent' : 'resumeSent'));
      refresh();
    } catch (err) {
      handleError(err, true);
    }
  });
  $('.logBtn', card).addEventListener('click', () => { const p = projects.get(id); if (p) openLog(p); });
  const dec = $('.decisions', card);
  dec.addEventListener('toggle', () => { if (dec.open) loadDecisions(card, id); });
  const perms = $('.perms', card);
  perms.addEventListener('toggle', () => { if (perms.open) loadPerms(card, id); });
  const ses = $('.session', card);
  ses.addEventListener('toggle', () => { if (ses.open) pollSession(ses, id); else clearTimeout(ses._timer); });
  return card;
}

// ---------------------------------------------------------------- session feed
// Read-only: what Claude says and which tools it calls (name + description), never command output or file contents.
// Polled every 3 s while the section is open and the page is visible; texts are only ever set as text.
const SESSION_KEEP = 400;   // rows the page keeps; the server sends at most this many after a skip (SESSION_KEEP)
async function pollSession(ses, id) {
  clearTimeout(ses._timer);
  if (!ses.open || ses._busy) return;
  ses._busy = true;
  let more = false;
  try {
    const feed = $('.feed', ses);
    const q = ses._cursor ? '&after=' + encodeURIComponent(ses._cursor) : '';
    const data = await api('/api/session?id=' + encodeURIComponent(id) + q);
    if (data.reset) feed.replaceChildren();
    const stick = feed.scrollHeight - feed.scrollTop - feed.clientHeight < 40;   // the reader is at the bottom
    const top0 = feed.scrollTop;
    more = data.more === true;
    if (typeof data.cursor === 'string') ses._cursor = data.cursor;
    const items = (data.entries || []).map(e => {
      const row = el('div', 'fe ' + e.role);
      const who = e.role === 'user' ? t('sessionYou') : e.role === 'assistant' ? t('sessionClaude') : '';
      const time = e.t ? new Date(e.t).toLocaleTimeString(lang, { hour: '2-digit', minute: '2-digit', second: '2-digit' }) : '';
      row.append(el('span', 'ft', time), el('span', 'fx', (who ? who + ': ' : '') + e.text));
      return row;
    });
    feed.append(...items);
    let cut = 0;
    const gap = parseFloat(getComputedStyle(feed).rowGap) || 0;   // the grid gap moves the anchor too
    while (feed.children.length > SESSION_KEEP) { cut += feed.firstChild.offsetHeight + gap; feed.firstChild.remove(); }
    if (data.skipped) {   // after trimming, so the marker is never the row that gets removed
      feed.querySelectorAll('.fe.skipped').forEach(x => x.remove());
      feed.prepend(el('div', 'fe skipped', t('sessionSkipped')));
    }
    if (!stick && !data.reset && cut) feed.scrollTop = Math.max(0, top0 - cut);   // keep the scroll anchor of a reader who scrolled up
    if (!feed.children.length) feed.append(el('p', 'muted small fempty', t('sessionEmpty')));
    else if (items.length) feed.querySelectorAll('.fempty').forEach(x => x.remove());
    if (items.length && stick) feed.scrollTop = feed.scrollHeight;
  } catch (err) {
    handleError(err, false);
  } finally {
    ses._busy = false;
    if (ses.open && !document.hidden) ses._timer = setTimeout(() => pollSession(ses, id), more ? 0 : 3000);
  }
}
document.addEventListener('visibilitychange', () => {
  if (document.hidden) return;
  for (const [id, card] of cards) { const s = $('.session', card); if (s && s.open) pollSession(s, id); }
});

// ---------------------------------------------------------------- decisions
// The log's "Decisions to review" (D-1, D-2...) as cards. Approve / veto / explain go to the run's inbox like a
// typed instruction; the text comes from the log, so it is only ever set as text, never as HTML.
function updateDecisions(card, p) {
  const box = $('.decisions', card);
  const total = p.decisions_total || 0;
  box.hidden = total === 0;
  $('summary', box).textContent = t('decisions', { n: p.decisions_open || 0 });
  // Reload an open list only when something on it changed (or autopilot went on / off: the buttons depend on it).
  const rev = (p.decisions_rev || '') + '|' + (p.on ? 1 : 0);
  if (box.open && box.dataset.rev !== rev) loadDecisions(card, p.id);
}

async function loadDecisions(card, id) {
  const box = $('.decisions', card);
  if (box.dataset.loading) { box.dataset.again = '1'; return; }
  box.dataset.loading = '1';
  try {
    const data = await api('/api/decisions?id=' + encodeURIComponent(id));
    const p = projects.get(id);
    box.dataset.rev = (p && p.decisions_rev || '') + '|' + (data.on ? 1 : 0);
    renderDecisions(card, id, data.decisions || [], !!data.on);
  } catch (err) {
    handleError(err, false);
  } finally {
    delete box.dataset.loading;
    if (box.dataset.again) { delete box.dataset.again; loadDecisions(card, id); }
  }
}

// ---------------------------------------------------------------- permissions (#120)
// What autopilot may do in this project without asking: the same profile as /autopilot:permissions and the panel's
// gear. Every change is one signed request; the computer checks each value again and never writes through a link.
const PERM_ROWS = [['edit', 'swEdit'], ['tests', 'swTests'], ['install', 'swInstall'], ['git', 'swGit'], ['shell', 'swShell']];
async function loadPerms(card, id) {
  try { renderPerms(card, id, await api('/api/permissions?id=' + encodeURIComponent(id))); } catch (err) { handleError(err, false); }
}
async function setPerms(card, id, change) {
  const box = $('.perms', card);
  if (box.dataset.busy) return;   // one change at a time
  box.dataset.busy = '1';
  try {
    renderPerms(card, id, await api('/api/permissions', Object.assign({ id }, change)));
    toast(t('permsSaved'));
  } catch (err) {
    handleError(err, true);
  } finally {
    delete box.dataset.busy;
  }
}
// A row of choices, the chosen one marked (radio semantics for screen readers).
function choices(label, options, current, disabled, pick) {
  const row = el('div', 'seg ' + (options.length === 3 ? 'cols-1' : 'cols-2'));   // even rows: 2×2, a stack of 3, a pair
  row.setAttribute('role', 'radiogroup');
  row.setAttribute('aria-label', label);
  for (const [value, key] of options) {
    const b = el('button', value === current ? 'on' : '', t(key));
    b.type = 'button';
    b.disabled = disabled;
    b.setAttribute('role', 'radio');
    b.setAttribute('aria-checked', String(value === current));
    b.addEventListener('click', () => { if (value !== current) pick(value); });
    row.append(b);
  }
  return row;
}
function renderPerms(card, id, data) {
  const p = data.profile;
  const locked = !!data.locked;
  const parts = [el('p', 'muted small', t('permsHint'))];
  parts.push(choices(t('perms'), [['careful', 'pCareful'], ['normal', 'pNormal'], ['full', 'pFull'], ['off', 'pOff']],
    p ? p.preset : null, locked, v => setPerms(card, id, { preset: v })));
  if (!p) parts.push(el('p', 'muted small', t('permNoProfile')));
  const list = el('div', 'switches');
  for (const [key, label] of PERM_ROWS) {
    const on = !!(p && p[key]);
    const row = el('button', 'switch');   // the whole row is the switch: a big target, no second control to aim at
    row.type = 'button';
    row.disabled = locked;
    row.setAttribute('role', 'switch');
    row.setAttribute('aria-checked', String(on));
    row.append(el('span', 'slabel', t(label)), el('span', 'knob'));
    row.addEventListener('click', () => setPerms(card, id, { set: { [key]: !on } }));
    list.append(row);
  }
  parts.push(list);
  parts.push(el('h4', 'ptitle', t('permWeb')),
    choices(t('permWeb'), [['off', 'webOff'], ['list', 'webList'], ['all', 'webAll']], p ? p.web : null, locked,
      v => setPerms(card, id, { set: { web: v } })));
  parts.push(el('h4', 'ptitle', t('permOutside')),
    choices(t('permOutside'), [['ask', 'oAsk'], ['skip', 'oSkip']], p ? p.outside : null, locked,
      v => setPerms(card, id, { set: { outside: v } })));
  if (data.approved) parts.push(el('p', 'muted small', t('permApproved', { n: data.approved })));
  parts.push(el('p', 'muted small', t('permNever')));
  if (locked) parts.push(el('p', 'small pwarn', t('permsLocked')));
  $('.pbody', card).replaceChildren(...parts);
}

function el(tag, cls, text) {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
}

function renderDecisions(card, id, list, on) {
  const items = list.map(d => {
    const item = el('div', 'decision ' + d.status);
    const head = el('div', 'dtop');
    head.append(el('b', 'did', d.id));
    let chip = '';
    if (d.request && d.request_state === 'sent') chip = t('decSent_' + d.request);
    else if (d.request && d.request_state === 'delivered') chip = t('decDelivered');
    else if (d.status === 'approved') chip = t('decApproved');
    else if (d.status === 'vetoed') chip = t('decVetoed');
    if (chip) head.append(el('span', 'chip ' + (d.request ? 'req' : d.status), chip));
    item.append(head, el('p', 'dtext', d.text || t('none')));
    if (d.details && d.details.length) {
      const ul = el('ul', 'ddetails');
      ul.append(...d.details.map(x => el('li', '', x)));
      item.append(ul);
    }
    const waiting = d.request && d.request_state === 'sent';   // one request at a time per decision
    if (on && !waiting) {
      const row = el('div', 'dactions');
      const actions = d.status === 'open' ? ['approve', 'veto', 'explain'] : ['explain'];
      for (const a of actions) {
        const b = el('button', a === 'veto' ? 'danger' : a === 'approve' ? 'primary' : 'ghost', t(a));
        b.type = 'button';
        b.addEventListener('click', () => decide(card, id, d, a, b));
        row.append(b);
      }
      item.append(row);
    }
    return item;
  });
  $('.dlist', card).replaceChildren(...items);
}

function askDecision(d, action) {
  const dlg = $('#decisionDialog');
  $('#decisionText').textContent = t(action === 'veto' ? 'vetoAsk' : 'explainAsk', { d: d.id });
  const note = $('#decisionNote');
  note.value = '';
  note.placeholder = t(action === 'veto' ? 'vetoPh' : 'explainPh');
  const ok = $('#decisionOk');
  ok.textContent = t(action);
  ok.className = action === 'veto' ? 'danger' : 'primary';
  return new Promise(resolve => {
    dlg.returnValue = '';   // Back / Esc closes without a value: never reuse an earlier "yes"
    dlg.addEventListener('close', () => resolve(dlg.returnValue === 'yes' ? note.value.trim() : null), { once: true });
    dlg.showModal();
  });
}

async function decide(card, id, d, action, btn) {
  let note = '';
  if (action !== 'approve') {
    note = await askDecision(d, action);
    if (note === null) return;
  }
  btn.disabled = true;
  try {
    await api('/api/decisions', { id, decision: d.id, fp: d.fp, action, note });
    toast(t('sent'));
    refresh();
    loadDecisions(card, id);
  } catch (err) {
    handleError(err, true);
    if (err && err.code === 'decision_changed') loadDecisions(card, id);   // show what the log says now
    btn.disabled = false;
  }
}

/** Updates a card in place: the text box, its cursor and an open "Waiting for you" section are left alone. */
function updateCard(card, p, now) {
  $('.pname', card).textContent = p.name;
  const badge = $('.badge', card);
  // An old-style stop (stop=1 only) has no age from the server: count from when this page first saw it.
  let stopAge = typeof p.stop_age_s === 'number' ? p.stop_age_s : null;
  if (p.on && p.stop_requested) {
    if (!stopSeen.has(p.id)) stopSeen.set(p.id, Date.now() / 1000);
    if (stopAge === null) stopAge = Math.max(0, Date.now() / 1000 - stopSeen.get(p.id));
  } else {
    stopSeen.delete(p.id);
  }
  const stopWaits = stopAge !== null && stopAge >= STOP_WAIT_S;
  const paused = !!(p.on && !p.stop_requested && p.paused);
  const paced = !!(p.on && !p.stop_requested && !paused && p.paused_state === 'paused-pace' && p.pace_resume);
  const paceAt = paced ? new Date(p.pace_resume * 1000).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : '';
  // #59: one word from the server's state (working, waiting, blocked, finished); older servers send none
  const word = p.state === 'blocked' ? t('stBlocked') : (p.state === 'waiting' ? t('stWaiting') : (p.state === 'working' ? t('stWorking') : t('on')));
  const bar = p.bar && Number.isInteger(p.bar.verified) && Number.isInteger(p.bar.total) && p.bar.total > 0 ? p.bar : null;
  const offWord = p.state === 'finished' ? (bar ? t('stFinishedBar', { v: bar.verified, n: bar.total }) : t('stFinished')) : t('off');
  badge.textContent = p.on ? (p.stop_requested ? t(stopWaits ? 'stopQueued' : 'stopping') : (paused ? t('pausedBadge') : (paced ? t('pacedBadge', { t: paceAt }) : word))) : offWord;
  badge.className = 'badge ' + (p.on ? (p.stop_requested ? 'stopping' : ((paused || paced) ? 'paused' : (p.state === 'blocked' ? 'blocked' : (p.state === 'waiting' ? 'paused' : 'on')))) : (p.state === 'finished' ? 'finished' : ''));
  card.dataset.state = p.on ? (p.stop_requested ? 'stopping' : ((paused || paced) ? 'paused' : 'on')) : 'off';
  const pauseHint = $('.pausehint', card);
  pauseHint.hidden = !(paused || paced);
  pauseHint.textContent = paced ? t('pacedHint', { t: paceAt }) : t('pausedHint');
  const pauseBtn = $('.pauseBtn', card);
  pauseBtn.hidden = !p.on || p.stop_requested;
  pauseBtn.textContent = t(paused ? 'resume' : 'pause');
  pauseBtn.classList.toggle('warn', !paused);
  pauseBtn.classList.toggle('ghost', paused);
  const stopHint = $('.stophint', card);
  stopHint.hidden = !stopWaits;
  stopHint.textContent = stopWaits ? t('stopWait', { n: span(stopAge) }) : '';
  const goal = $('.goal', card);
  goal.textContent = p.goal || '';
  goal.hidden = !p.goal;
  fact(card, 'readiness', p.readiness);
  const pm = /(\d{1,3})\s*%/.exec(p.readiness || '');
  const pbar = $('.pbar', card);
  pbar.hidden = !pm;
  if (pm) $('i', pbar).style.width = Math.min(100, +pm[1]) + '%';
  fact(card, 'next', p.next);
  fact(card, 'done', p.last_done);
  fact(card, 'deadline', p.on && p.until ? (p.until > now ? t('in', { n: span(p.until - now) }) + ' · ' + clock(p.until) : t('passed')) : '');
  fact(card, 'activity', p.log_age_s != null ? t('ago', { n: span(p.log_age_s) }) : '');
  // deliver=pr: the pull request the run ended as (only a github.com pull request link is shown), with its state as
  // delivery last saw it (draft or ready; no word when the server names none)
  const prEl = $('.pr', card);
  const pr = /^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/pull\/\d{1,9}$/.test(p.pr || '') ? p.pr : '';
  prEl.hidden = !pr;
  const prState = p.pr_state === 'draft' || p.pr_state === 'ready' ? ' (' + p.pr_state + ')' : '';
  if (pr) { const a = $('dd a', prEl); a.href = pr; a.textContent = '#' + pr.split('/').pop() + prState; }
  const waiting = $('.waiting', card);
  const items = p.waiting || [];
  waiting.hidden = items.length === 0;
  $('summary', waiting).textContent = t('waiting', { n: items.length });
  const ul = $('ul', waiting);
  if (ul.dataset.items !== JSON.stringify(items)) {
    ul.dataset.items = JSON.stringify(items);
    ul.replaceChildren(...items.map(x => { const li = document.createElement('li'); li.textContent = x; return li; }));
  }
  updateDecisions(card, p);
  const form = $('.send', card);
  // Visible confirmation: queued while the file waits in the inbox, delivered once the Stop hook took it.
  const hint = $('.hint', form);
  if (p.inbox_pending) {
    card._awaiting = true;
    card._deliveredAt = 0;
    hint.textContent = '⏳ ' + t('pending', { n: p.inbox_pending });
    hint.className = 'muted small hint queued';
  } else if (card._awaiting) {
    card._awaiting = false;
    card._deliveredAt = Date.now();
    hint.textContent = t('delivered');
    hint.className = 'small hint delivered';
  } else if (!(card._deliveredAt && Date.now() - card._deliveredAt < 20000)) {
    hint.textContent = '';
    hint.className = 'muted small hint';
  }
  updateQueued(card, p);
  form.hidden = !p.on;                       // instructions reach Claude only through a running autopilot
  $('.offhint', card).hidden = p.on;
  $('.stopBtn', card).hidden = !p.on || p.stop_requested;
}

// Queued messages, each with a button to take it back while the Stop hook has not delivered it.
function updateQueued(card, p) {
  const list = $('.qlist', card);
  const items = p.inbox || [];   // older servers send none: no buttons
  const key = JSON.stringify(items);
  if (list.dataset.items !== key) {
    list.dataset.items = key;
    list.replaceChildren(...items.map(m => {
      const li = document.createElement('li');
      const text = document.createElement('span');
      text.className = 'qtext muted small';
      text.textContent = m.text;
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'ghost';
      btn.textContent = t('withdraw');
      btn.addEventListener('click', () => withdraw(card, p.id, m.id, btn));
      li.append(text, btn);
      return li;
    }));
  }
  list.hidden = !items.length;
}

async function withdraw(card, id, msg, btn) {
  btn.disabled = true;
  try {
    await api('/api/withdraw', { id, msg });
    card._awaiting = false;   // taken back, not delivered: the next status must not say "Delivered"
    toast(t('withdrawn'));
  } catch (err) {
    handleError(err, true);   // 409 "delivered": the hook was faster
  }
  refresh();
}

// ---------------------------------------------------------------- notifications
// Local, not push: they come from this page while the app (or its tab/PWA) keeps running and polling.
// Only a project's change INTO blocked or finished, or into a usage-limit hold, speaks; nothing for what was
// already there on the first status, at most one per project per change.
const NOTIFY_KEY = 'autopilot-remote-notify';
const notified = new Map();   // project id -> { state, limit } of the previous status
function notifyOn() {
  try { return localStorage.getItem(NOTIFY_KEY) === '1' && 'Notification' in window && Notification.permission === 'granted'; } catch { return false; }
}
function limitHold(p) {
  return !!(p.on && (p.paused_state === 'paused-pace' || (p.watch && p.watch.wait === 'paused')));
}
function notifyChanges(projectsList) {
  const first = !notifyChanges.seeded;   // the first status only records what is already there
  notifyChanges.seeded = true;
  for (const p of projectsList) {
    const prev = notified.get(p.id);
    const now = { state: p.state || '', limit: limitHold(p) };
    notified.set(p.id, now);
    if (first || !prev || !notifyOn()) continue;   // the first poll (and a project new to it) only records
    let kind = '';
    if (now.state !== prev.state && (now.state === 'blocked' || now.state === 'finished')) kind = now.state;
    else if (now.limit && !prev.limit) kind = 'limit';
    if (kind) showNotice(p, kind);
  }
}
async function showNotice(p, kind) {
  const body = t(kind === 'blocked' ? 'notifyBlocked' : (kind === 'finished' ? 'notifyFinished' : 'notifyLimit'), { p: p.name });
  const opts = { body, tag: 'autopilot-' + p.id + '-' + kind, icon: 'icon-192.png' };   // one per project and kind
  try {
    const reg = 'serviceWorker' in navigator ? await navigator.serviceWorker.getRegistration() : null;
    if (reg && reg.showNotification) { await reg.showNotification('Autopilot', opts); return; }
    new Notification('Autopilot', opts);
  } catch { /* a notification is a courtesy: never break the poll */ }
}
const notifyBox = $('#notifyToggle');
try { notifyBox.checked = notifyOn(); } catch { /* no storage */ }
notifyBox.addEventListener('change', async () => {
  if (!notifyBox.checked) { try { localStorage.removeItem(NOTIFY_KEY); } catch { /* ignore */ } return; }
  if (!('Notification' in window)) { notifyBox.checked = false; toast(t('notifyUnsupported')); return; }
  // Asked only now, because the user turned it on.
  const perm = Notification.permission === 'default' ? await Notification.requestPermission() : Notification.permission;
  if (perm !== 'granted') { notifyBox.checked = false; toast(t('notifyDenied')); return; }
  try { localStorage.setItem(NOTIFY_KEY, '1'); } catch { /* private mode: lasts until the page closes */ }
  startPolling(0);
});

function render(state) {
  lastState = state;
  notifyChanges(state.projects || []);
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
    if (!ids.includes(id)) {
      const ses = $('.session', cards.get(id));   // a removed card must not keep polling its feed
      if (ses) { clearTimeout(ses._timer); ses.open = false; }
      cards.get(id).remove(); cards.delete(id); projects.delete(id);
    }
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
let lastOkAt = 0;        // when the computer last answered (phone clock)
let nextTryAt = 0;       // when the next automatic attempt happens
let bannerTimer = null;

function tickBanner() {
  const parts = [];
  if (lastOkAt) parts.push(t('lastOk', { t: new Date(lastOkAt).toLocaleTimeString(lang, { hour: '2-digit', minute: '2-digit', second: '2-digit' }) }));
  if (nextTryAt > Date.now()) parts.push(t('retryIn', { n: span((nextTryAt - Date.now()) / 1000) }));
  $('#offlineMeta').textContent = parts.join(' · ');
}
function showBanner(text) {
  const box = $('#offline');
  if (box.hidden || $('#offlineText').textContent !== text) $('#offlineText').textContent = text;   // a live region speaks changes only
  box.hidden = false;
  tickBanner();
  if (!bannerTimer) bannerTimer = setInterval(tickBanner, 1000);
}
function hideBanner() {
  $('#offline').hidden = true;
  clearInterval(bannerTimer);
  bannerTimer = null;
}
$('#retryBtn').addEventListener('click', () => { backoff = POLL_MS; startPolling(0); });

function handleError(err, loud) {
  // A reply that fails its signature is never rendered: say so instead of showing something planted.
  if (err && err.code === 'outdated') { setConn('bad', t('outdated')); showBanner(t('err_outdated')); if (loud) toast(t('err_outdated')); return; }
  if (err && err.code === 'unauthentic') { setConn('bad', t('unauthentic')); showBanner(t('err_unauthentic')); if (loud) toast(t('err_unauthentic')); return; }
  // A rejected signature does not unpair: it may be a server restart or a clock being corrected. The user
  // re-pairs when the computer's token really changed (scanning a new code replaces this one).
  if (err && err.status === 401) { setConn('bad', t('unauthorized')); if (loud) toast(t('repairHint')); return; }
  if (err && err.status === 503) { setConn('bad', t('offline')); showBanner(t('restarting')); if (loud) toast(t('restarting')); return; }
  setConn('bad', t('offline'));
  if (!err || !err.status || err.status >= 500) showBanner(t('err_network'));   // unreachable: keep the old data, say so, retry
  if (loud) toast(errText(err));
}

async function refresh() {
  if (!token()) { showPair(); return; }
  try {
    render(await api('/api/status'));
    lastOkAt = Date.now();
    hideBanner();
    backoff = POLL_MS;
  } catch (err) {
    handleError(err, false);
    backoff = Math.min(MAX_BACKOFF_MS, backoff * 2);
  }
  schedule();
}

function schedule() {
  clearTimeout(timer);
  nextTryAt = Date.now() + backoff;
  if (!document.hidden || notifyOn()) timer = setTimeout(refresh, backoff);   // notifications need the poll to go on
}
function stopPolling() { clearTimeout(timer); timer = null; hideBanner(); }
function startPolling(delay) { clearTimeout(timer); nextTryAt = Date.now() + delay; timer = setTimeout(refresh, delay); }

document.addEventListener('visibilitychange', () => { if (document.hidden && !notifyOn()) stopPolling(); else startPolling(0); });
window.addEventListener('online', () => startPolling(0));

// ---------------------------------------------------------------- start
applyI18n();
if (API_BASE) {   // Android app: a way to re-pair from inside, even when the computer is unreachable
  const a = $('#pairOther');
  a.hidden = false;
  a.textContent = t('pairOther');
  if (new URLSearchParams(location.search).get('wake') === '1') $('#wakeLink').hidden = false;   // a wake relay is saved in the app
}
takePairingFromUrl();
window.addEventListener('hashchange', () => { if (takePairingFromUrl()) { $('#pairView').hidden = true; startPolling(0); } });
setConn('', '…');
if (token()) startPolling(0); else showPair();
if ('serviceWorker' in navigator && window.isSecureContext) {
  navigator.serviceWorker.register('sw.js').catch(() => { /* optional: offline shell only */ });
}
