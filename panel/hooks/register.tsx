import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Snapshot } from '../types'
import type { Lang, Perm, PermSwitch } from './parse'
import {
  CONF_DEFAULTS, PERM_PRESETS, USAGE_STALE_S, countPermits, parseConf, parseFlag, parseLog, parsePerm, parseUsage, permPath,
  permText, setConf, span, usageFileText, usageUpdated,
} from './parse'

const PANE = 'autopilot'
const POLL_MS = 5000
const READ_CAP = 65536   // bytes read from a project file: the hook reads less than this
// Change the tag when Snapshot's fields change: values an older version stored outlive a reload.
const snap = atom({ plugin: 'autopilot-panel', key: 'snap' } as const, null, { shape: 'snap-7' })

const T = {
  en: {
    title: 'Autopilot', on: 'ON', mine: 'this session', other: 'another session', unowned: 'starting',
    off: 'OFF', offHint: 'Say "enable autopilot" in the chat to start a run here.',
    deadline: 'Deadline', left: '{n} left', noDeadline: 'no deadline', expired: 'passed',
    goal: 'Goal', next: 'Working on', last: 'Last done', ready: 'Readiness',
    logAge: 'Log updated', ago: '{n} ago', noLog: 'No autopilot log in this project yet.',
    limits: 'Subscription limits', five: '5-hour', week: 'Weekly', resets: 'resets in', noData: 'no data yet',
    usageStale: 'These figures come from the usage file, last refreshed {n} ago: they may be out of date and a threshold may already be crossed.',
    usageUnknown: 'These figures come from the usage file, of unknown age: they may be out of date.',
    usageOnly: 'from the file only:',
    stopsAt: 'stops at', freeDay: 'rule off today', resetsSoon: 'rule off: resets within a day', unlocked: 'unlocked for this run',
    thresholds: 'Thresholds', idle: 'Stops without progress', disabled: 'off',
    confLocked: 'autopilot.conf cannot be read safely, so the buttons are off. Edit it by hand.',
    stop: 'Stop autopilot', stopping: 'Stopping: autopilot finishes the current step, commits and gives a summary.',
    stopFailed: 'Could not ask autopilot to stop. Type /autopilot:stop or "turn off autopilot" in the chat.',
    opened: 'Autopilot panel opened.',
    waiting: 'Waiting for you', stoppedNote: 'Autopilot stopped', waitingNote: 'Autopilot needs you: a new item under "Waiting for you"',
    permTitle: 'Permissions', permHint: 'What Autopilot may do in this project without asking you.', back: 'Back', pCareful: 'Careful', pNormal: 'Normal', pFull: 'Full trust', pOff: 'Off', swEdit: 'Edit project files', swTests: 'Run tests and builds', swInstall: 'Install packages', swGit: 'Commit to git', swShell: 'Any other command', web: 'Websites', webOff: 'None', webList: 'Docs and code hosts', webAll: 'All websites', outside: 'Anything else', oAsk: 'Ask me', oSkip: 'Skip it and note it', approved: 'Approved for this run: {n}', never: 'Never approved: sudo, push, publish, deploys, secrets, .git and .claude, anything outside the project.', noProfile: 'No profile yet: Claude Code asks as usual. Pick a preset.', permLocked: 'The profile cannot be written safely. Use /autopilot:permissions in the chat.',
  },
  ru: {
    title: 'Автопилот', on: 'ВКЛЮЧЁН', mine: 'эта сессия', other: 'другая сессия', unowned: 'запускается',
    off: 'ВЫКЛЮЧЕН', offHint: 'Скажи в чате «включи автопилот», чтобы запустить его здесь.',
    deadline: 'Срок', left: 'осталось {n}', noDeadline: 'без срока', expired: 'истёк',
    goal: 'Цель', next: 'Сейчас делает', last: 'Последнее сделанное', ready: 'Готовность',
    logAge: 'Журнал обновлён', ago: '{n} назад', noLog: 'В этом проекте ещё нет журнала автопилота.',
    limits: 'Лимиты подписки', five: '5 часов', week: 'Неделя', resets: 'сброс через', noData: 'данных пока нет',
    usageStale: 'Эти цифры из файла лимитов, обновлённого {n} назад: они могли устареть, и порог уже мог быть пройден.',
    usageUnknown: 'Эти цифры из файла лимитов неизвестной давности: они могли устареть.',
    usageOnly: 'только из файла:',
    stopsAt: 'стоп на', freeDay: 'сегодня правило не действует', resetsSoon: 'правило не действует: сброс меньше чем через сутки', unlocked: 'разблокировано на этот запуск',
    thresholds: 'Пороги', idle: 'Стоп без прогресса после', disabled: 'выкл',
    confLocked: 'autopilot.conf нельзя безопасно прочитать, поэтому кнопки выключены. Правь его вручную.',
    stop: 'Остановить автопилот', stopping: 'Останавливаю: автопилот доделает текущий шаг, сделает коммит и даст итог.',
    stopFailed: 'Не удалось попросить автопилот остановиться. Напиши /autopilot:stop или «выключи автопилот» в чате.',
    opened: 'Панель автопилота открыта.',
    waiting: 'Ждёт тебя', stoppedNote: 'Автопилот остановился', waitingNote: 'Автопилоту нужен ты: новый пункт в «Ждёт тебя»',
    permTitle: 'Доступы', permHint: 'Что автопилоту можно делать в этом проекте без вопросов.', back: 'Назад', pCareful: 'Осторожно', pNormal: 'Обычно', pFull: 'Полное доверие', pOff: 'Выкл', swEdit: 'Менять файлы проекта', swTests: 'Запускать тесты и сборку', swInstall: 'Ставить пакеты', swGit: 'Делать коммиты', swShell: 'Любые другие команды', web: 'Сайты', webOff: 'Никакие', webList: 'Документация и хостинги кода', webAll: 'Все сайты', outside: 'Всё остальное', oAsk: 'Спросить меня', oSkip: 'Пропустить и записать', approved: 'Одобрено в этом прогоне: {n}', never: 'Никогда не одобряется: sudo, push, публикация, деплой, секреты, .git и .claude, всё вне проекта.', noProfile: 'Профиля пока нет: Claude Code спрашивает как обычно. Выбери набор.', permLocked: 'Профиль нельзя безопасно записать. Используй /autopilot:permissions в чате.',
  },
  'zh-CN': {
    title: '自动驾驶', on: '已开启', mine: '当前会话', other: '其他会话', unowned: '启动中',
    off: '已关闭', offHint: '在聊天中说“enable autopilot”，即可在此启动。',
    deadline: '截止时间', left: '剩余 {n}', noDeadline: '无截止时间', expired: '已过期',
    goal: '目标', next: '正在进行', last: '最近完成', ready: '完成度',
    logAge: '日志更新于', ago: '{n}前', noLog: '此项目还没有自动驾驶日志。',
    limits: '订阅额度', five: '5 小时', week: '每周', resets: '{n}后重置', noData: '暂无数据',
    usageStale: '这些数据来自用量文件，上次刷新于{n}前：可能已过时，阈值或许已被超出。',
    usageUnknown: '这些数据来自用量文件，刷新时间未知：可能已过时。',
    usageOnly: '仅来自文件：',
    stopsAt: '停止于', freeDay: '今天不适用此规则', resetsSoon: '规则不适用：一天内将重置', unlocked: '本次运行已解锁',
    thresholds: '阈值', idle: '无进展后停止', disabled: '关',
    confLocked: '无法安全读取 autopilot.conf，因此按钮已禁用。请手动编辑。',
    stop: '停止自动驾驶', stopping: '正在停止：自动驾驶将完成当前步骤、提交并给出总结。',
    stopFailed: '无法请求自动驾驶停止。请在聊天中输入 /autopilot:stop 或“turn off autopilot”。',
    opened: '自动驾驶面板已打开。',
    waiting: '等你处理', stoppedNote: '自动驾驶已停止', waitingNote: '自动驾驶需要你：“等你处理”中有新条目',
    permTitle: '权限', permHint: '自动驾驶无需询问即可在此项目中做的事。', back: '返回', pCareful: '谨慎', pNormal: '常规', pFull: '完全信任', pOff: '关闭', swEdit: '编辑项目文件', swTests: '运行测试和构建', swInstall: '安装依赖包', swGit: '提交到 git', swShell: '其他任何命令', web: '网站', webOff: '不允许', webList: '文档和代码托管站点', webAll: '所有网站', outside: '其他情况', oAsk: '询问我', oSkip: '跳过并记录', approved: '本次运行已批准：{n}', never: '永不自动批准：sudo、push、发布、部署、密钥、.git 和 .claude、项目之外的一切。', noProfile: '尚无配置：Claude Code 照常询问。请选择一个预设。', permLocked: '无法安全写入配置。请在聊天中使用 /autopilot:permissions。',
  },
  es: {
    title: 'Autopiloto', on: 'ACTIVO', mine: 'esta sesión', other: 'otra sesión', unowned: 'iniciando',
    off: 'INACTIVO', offHint: 'Escribe «enable autopilot» en el chat para iniciar una ejecución aquí.',
    deadline: 'Plazo', left: 'quedan {n}', noDeadline: 'sin plazo', expired: 'vencido',
    goal: 'Objetivo', next: 'En curso', last: 'Último hecho', ready: 'Avance',
    logAge: 'Registro actualizado', ago: 'hace {n}', noLog: 'Este proyecto aún no tiene registro del autopiloto.',
    limits: 'Límites de la suscripción', five: '5 horas', week: 'Semanal', resets: 'se restablece en', noData: 'aún sin datos',
    usageStale: 'Estas cifras vienen del archivo de uso, actualizado hace {n}: pueden estar desactualizadas y quizá ya se superó un umbral.',
    usageUnknown: 'Estas cifras vienen del archivo de uso, de antigüedad desconocida: pueden estar desactualizadas.',
    usageOnly: 'solo del archivo:',
    stopsAt: 'se detiene al', freeDay: 'regla desactivada hoy', resetsSoon: 'regla desactivada: se restablece en menos de un día', unlocked: 'desbloqueado para esta ejecución',
    thresholds: 'Umbrales', idle: 'Parar sin avance tras', disabled: 'desactivado',
    confLocked: 'autopilot.conf no se puede leer con seguridad, así que los botones están desactivados. Edítalo a mano.',
    stop: 'Detener autopiloto', stopping: 'Deteniendo: el autopiloto termina el paso actual, hace commit y da un resumen.',
    stopFailed: 'No se pudo pedir al autopiloto que se detenga. Escribe /autopilot:stop o "turn off autopilot" en el chat.',
    opened: 'Panel del autopiloto abierto.',
    waiting: 'Esperando por ti', stoppedNote: 'El autopiloto se detuvo', waitingNote: 'El autopiloto te necesita: hay un elemento nuevo en «Esperando por ti»',
    permTitle: 'Permisos', permHint: 'Lo que el autopiloto puede hacer en este proyecto sin preguntarte.', back: 'Volver', pCareful: 'Prudente', pNormal: 'Normal', pFull: 'Confianza total', pOff: 'Desactivado', swEdit: 'Editar archivos del proyecto', swTests: 'Ejecutar tests y builds', swInstall: 'Instalar paquetes', swGit: 'Hacer commits', swShell: 'Cualquier otro comando', web: 'Sitios web', webOff: 'Ninguno', webList: 'Docs y hosting de código', webAll: 'Todos los sitios', outside: 'Todo lo demás', oAsk: 'Preguntarme', oSkip: 'Omitirlo y anotarlo', approved: 'Aprobado en esta ejecución: {n}', never: 'Nunca se aprueba: sudo, push, publicación, despliegues, secretos, .git y .claude, nada fuera del proyecto.', noProfile: 'Aún no hay perfil: Claude Code pregunta como siempre. Elige un ajuste.', permLocked: 'El perfil no se puede escribir con seguridad. Usa /autopilot:permissions en el chat.',
  },
  'pt-BR': {
    title: 'Piloto automático', on: 'LIGADO', mine: 'esta sessão', other: 'outra sessão', unowned: 'iniciando',
    off: 'DESLIGADO', offHint: 'Diga «enable autopilot» no chat para iniciar uma execução aqui.',
    deadline: 'Prazo', left: 'restam {n}', noDeadline: 'sem prazo', expired: 'expirado',
    goal: 'Objetivo', next: 'Em andamento', last: 'Último concluído', ready: 'Progresso',
    logAge: 'Log atualizado', ago: 'há {n}', noLog: 'Este projeto ainda não tem log do piloto automático.',
    limits: 'Limites da assinatura', five: '5 horas', week: 'Semanal', resets: 'reinicia em', noData: 'ainda sem dados',
    usageStale: 'Estes números vêm do arquivo de uso, atualizado há {n}: podem estar desatualizados e um limite talvez já tenha sido ultrapassado.',
    usageUnknown: 'Estes números vêm do arquivo de uso, de idade desconhecida: podem estar desatualizados.',
    usageOnly: 'só do arquivo:',
    stopsAt: 'para em', freeDay: 'regra desativada hoje', resetsSoon: 'regra desativada: reinicia em menos de um dia', unlocked: 'liberado para esta execução',
    thresholds: 'Limites de parada', idle: 'Parar sem progresso após', disabled: 'off',
    confLocked: 'Não foi possível ler o autopilot.conf com segurança, então os botões estão desativados. Edite-o manualmente.',
    stop: 'Parar piloto automático', stopping: 'Parando: o piloto automático conclui a etapa atual, faz o commit e dá um resumo.',
    stopFailed: 'Não foi possível pedir ao piloto automático que pare. Digite /autopilot:stop ou "turn off autopilot" no chat.',
    opened: 'Painel do piloto automático aberto.',
    waiting: 'Aguardando você', stoppedNote: 'O piloto automático parou', waitingNote: 'O piloto automático precisa de você: novo item em «Aguardando você»',
    permTitle: 'Permissões', permHint: 'O que o piloto automático pode fazer neste projeto sem perguntar.', back: 'Voltar', pCareful: 'Cauteloso', pNormal: 'Normal', pFull: 'Confiança total', pOff: 'Desligado', swEdit: 'Editar arquivos do projeto', swTests: 'Rodar testes e builds', swInstall: 'Instalar pacotes', swGit: 'Fazer commits', swShell: 'Qualquer outro comando', web: 'Sites', webOff: 'Nenhum', webList: 'Docs e hospedagem de código', webAll: 'Todos os sites', outside: 'Todo o resto', oAsk: 'Perguntar a mim', oSkip: 'Pular e anotar', approved: 'Aprovado nesta execução: {n}', never: 'Nunca aprovado: sudo, push, publicação, deploys, segredos, .git e .claude, nada fora do projeto.', noProfile: 'Ainda sem perfil: o Claude Code pergunta como sempre. Escolha um ajuste.', permLocked: 'O perfil não pode ser gravado com segurança. Use /autopilot:permissions no chat.',
  },
  de: {
    title: 'Autopilot', on: 'AN', mine: 'diese Sitzung', other: 'andere Sitzung', unowned: 'startet',
    off: 'AUS', offHint: 'Sag im Chat „enable autopilot“, um hier einen Lauf zu starten.',
    deadline: 'Frist', left: 'noch {n}', noDeadline: 'keine Frist', expired: 'abgelaufen',
    goal: 'Ziel', next: 'In Arbeit', last: 'Zuletzt erledigt', ready: 'Fertigstellung',
    logAge: 'Protokoll aktualisiert', ago: 'vor {n}', noLog: 'In diesem Projekt gibt es noch kein Autopilot-Protokoll.',
    limits: 'Abo-Limits', five: '5 Stunden', week: 'Woche', resets: 'Reset in', noData: 'noch keine Daten',
    usageStale: 'Diese Werte stammen aus der Nutzungsdatei, zuletzt aktualisiert vor {n}: Sie sind womöglich veraltet, und ein Schwellenwert wurde eventuell schon überschritten.',
    usageUnknown: 'Diese Werte stammen aus der Nutzungsdatei, Alter unbekannt: Sie sind womöglich veraltet.',
    usageOnly: 'nur aus der Datei:',
    stopsAt: 'Stopp bei', freeDay: 'Regel heute aus', resetsSoon: 'Regel aus: Reset innerhalb eines Tages', unlocked: 'für diesen Lauf freigegeben',
    thresholds: 'Schwellenwerte', idle: 'Stopp ohne Fortschritt nach', disabled: 'aus',
    confLocked: 'autopilot.conf lässt sich nicht sicher lesen, daher sind die Schaltflächen deaktiviert. Bearbeite sie von Hand.',
    stop: 'Autopilot stoppen', stopping: 'Wird gestoppt: Der Autopilot beendet den aktuellen Schritt, committet und gibt eine Zusammenfassung.',
    stopFailed: 'Der Autopilot konnte nicht zum Stoppen aufgefordert werden. Gib im Chat /autopilot:stop oder "turn off autopilot" ein.',
    opened: 'Autopilot-Panel geöffnet.',
    waiting: 'Wartet auf dich', stoppedNote: 'Der Autopilot wurde gestoppt', waitingNote: 'Der Autopilot braucht dich: neuer Eintrag unter „Wartet auf dich“',
    permTitle: 'Berechtigungen', permHint: 'Was der Autopilot in diesem Projekt ohne Rückfrage tun darf.', back: 'Zurück', pCareful: 'Vorsichtig', pNormal: 'Normal', pFull: 'Volles Vertrauen', pOff: 'Aus', swEdit: 'Projektdateien bearbeiten', swTests: 'Tests und Builds ausführen', swInstall: 'Pakete installieren', swGit: 'Committen', swShell: 'Jeder andere Befehl', web: 'Websites', webOff: 'Keine', webList: 'Doku- und Code-Hosts', webAll: 'Alle Websites', outside: 'Alles andere', oAsk: 'Mich fragen', oSkip: 'Überspringen und notieren', approved: 'In diesem Lauf genehmigt: {n}', never: 'Nie genehmigt: sudo, push, Veröffentlichen, Deployments, Geheimnisse, .git und .claude, alles außerhalb des Projekts.', noProfile: 'Noch kein Profil: Claude Code fragt wie gewohnt. Wähle eine Vorgabe.', permLocked: 'Das Profil lässt sich nicht sicher schreiben. Nutze /autopilot:permissions im Chat.',
  },
  fr: {
    title: 'Pilote automatique', on: 'ACTIF', mine: 'cette session', other: 'autre session', unowned: 'démarrage',
    off: 'INACTIF', offHint: 'Dis « enable autopilot » dans le chat pour lancer une exécution ici.',
    deadline: 'Échéance', left: 'reste {n}', noDeadline: 'sans échéance', expired: 'dépassée',
    goal: 'Objectif', next: 'En cours', last: 'Dernier terminé', ready: 'Avancement',
    logAge: 'Journal mis à jour', ago: 'il y a {n}', noLog: 'Ce projet n’a pas encore de journal du pilote automatique.',
    limits: 'Limites de l’abonnement', five: '5 heures', week: 'Hebdo', resets: 'réinitialisation dans', noData: 'pas encore de données',
    usageStale: 'Ces chiffres viennent du fichier d’utilisation, actualisé il y a {n} : ils peuvent être périmés et un seuil a peut-être déjà été franchi.',
    usageUnknown: 'Ces chiffres viennent du fichier d’utilisation, d’âge inconnu : ils peuvent être périmés.',
    usageOnly: 'seulement du fichier :',
    stopsAt: 'arrêt à', freeDay: 'règle désactivée aujourd’hui', resetsSoon: 'règle désactivée : réinitialisation sous un jour', unlocked: 'déverrouillé pour cette exécution',
    thresholds: 'Seuils', idle: 'Arrêt sans progrès après', disabled: 'non',
    confLocked: 'autopilot.conf ne peut pas être lu en toute sécurité, les boutons sont donc désactivés. Modifie-le à la main.',
    stop: 'Arrêter le pilote automatique', stopping: 'Arrêt en cours : le pilote automatique termine l’étape actuelle, fait un commit et donne un bilan.',
    stopFailed: 'Impossible de demander l’arrêt du pilote automatique. Tape /autopilot:stop ou « turn off autopilot » dans le chat.',
    opened: 'Panneau du pilote automatique ouvert.',
    waiting: 'En attente de toi', stoppedNote: 'Le pilote automatique s’est arrêté', waitingNote: 'Le pilote automatique a besoin de toi : nouvel élément sous « En attente de toi »',
    permTitle: 'Autorisations', permHint: 'Ce que le pilote automatique peut faire dans ce projet sans te demander.', back: 'Retour', pCareful: 'Prudent', pNormal: 'Normal', pFull: 'Confiance totale', pOff: 'Désactivé', swEdit: 'Modifier les fichiers du projet', swTests: 'Lancer tests et builds', swInstall: 'Installer des paquets', swGit: 'Faire des commits', swShell: 'Toute autre commande', web: 'Sites web', webOff: 'Aucun', webList: 'Docs et hébergeurs de code', webAll: 'Tous les sites', outside: 'Tout le reste', oAsk: 'Me demander', oSkip: 'L’ignorer et le noter', approved: 'Approuvé pour cette exécution : {n}', never: 'Jamais approuvé : sudo, push, publication, déploiements, secrets, .git et .claude, rien hors du projet.', noProfile: 'Pas encore de profil : Claude Code demande comme d’habitude. Choisis un préréglage.', permLocked: 'Le profil ne peut pas être écrit en toute sécurité. Utilise /autopilot:permissions dans le chat.',
  },
  it: {
    title: 'Pilota automatico', on: 'ATTIVO', mine: 'questa sessione', other: 'altra sessione', unowned: 'in avvio',
    off: 'SPENTO', offHint: 'Scrivi «enable autopilot» nella chat per avviare un’esecuzione qui.',
    deadline: 'Scadenza', left: 'mancano {n}', noDeadline: 'nessuna scadenza', expired: 'scaduta',
    goal: 'Obiettivo', next: 'In corso', last: 'Ultimo completato', ready: 'Avanzamento',
    logAge: 'Registro aggiornato', ago: '{n} fa', noLog: 'Questo progetto non ha ancora un registro del pilota automatico.',
    limits: 'Limiti dell’abbonamento', five: '5 ore', week: 'Settimana', resets: 'si azzera tra', noData: 'ancora nessun dato',
    usageStale: 'Questi valori vengono dal file di utilizzo, aggiornato {n} fa: potrebbero essere superati e una soglia potrebbe essere già stata oltrepassata.',
    usageUnknown: 'Questi valori vengono dal file di utilizzo, di età sconosciuta: potrebbero essere superati.',
    usageOnly: 'solo dal file:',
    stopsAt: 'si ferma a', freeDay: 'regola disattivata oggi', resetsSoon: 'regola disattivata: azzeramento entro un giorno', unlocked: 'sbloccato per questa esecuzione',
    thresholds: 'Soglie', idle: 'Stop senza progressi dopo', disabled: 'no',
    confLocked: 'autopilot.conf non può essere letto in sicurezza, quindi i pulsanti sono disattivati. Modificalo a mano.',
    stop: 'Ferma il pilota automatico', stopping: 'Arresto in corso: il pilota automatico finisce il passo attuale, fa un commit e dà un riepilogo.',
    stopFailed: 'Impossibile chiedere al pilota automatico di fermarsi. Scrivi /autopilot:stop o "turn off autopilot" nella chat.',
    opened: 'Pannello del pilota automatico aperto.',
    waiting: 'In attesa di te', stoppedNote: 'Il pilota automatico si è fermato', waitingNote: 'Il pilota automatico ha bisogno di te: nuovo elemento in «In attesa di te»',
    permTitle: 'Permessi', permHint: 'Cosa può fare il pilota automatico in questo progetto senza chiederti.', back: 'Indietro', pCareful: 'Prudente', pNormal: 'Normale', pFull: 'Fiducia totale', pOff: 'Disattivato', swEdit: 'Modificare i file del progetto', swTests: 'Eseguire test e build', swInstall: 'Installare pacchetti', swGit: 'Fare commit', swShell: 'Qualsiasi altro comando', web: 'Siti web', webOff: 'Nessuno', webList: 'Documentazione e hosting di codice', webAll: 'Tutti i siti', outside: 'Tutto il resto', oAsk: 'Chiedimelo', oSkip: 'Saltarlo e annotarlo', approved: 'Approvati in questa esecuzione: {n}', never: 'Mai approvato: sudo, push, pubblicazione, deploy, segreti, .git e .claude, nulla fuori dal progetto.', noProfile: 'Nessun profilo ancora: Claude Code chiede come al solito. Scegli un preset.', permLocked: 'Il profilo non può essere scritto in sicurezza. Usa /autopilot:permissions nella chat.',
  },
  ja: {
    title: 'オートパイロット', on: '稼働中', mine: 'このセッション', other: '別のセッション', unowned: '起動中',
    off: 'オフ', offHint: 'チャットで「enable autopilot」と伝えると、ここで実行を開始します。',
    deadline: '期限', left: '残り {n}', noDeadline: '期限なし', expired: '期限切れ',
    goal: '目標', next: '作業中', last: '直近の完了', ready: '達成度',
    logAge: 'ログ更新', ago: '{n}前', noLog: 'このプロジェクトにはまだオートパイロットのログがありません。',
    limits: 'サブスクリプションの上限', five: '5 時間', week: '週間', resets: 'リセットまで', noData: 'データなし',
    usageStale: 'この数値は使用状況ファイルのもので、最終更新は{n}前です。古い可能性があり、しきい値をすでに超えている場合があります。',
    usageUnknown: 'この数値は使用状況ファイルのもので、更新時刻は不明です。古い可能性があります。',
    usageOnly: 'ファイル由来は：',
    stopsAt: '停止ライン', freeDay: '本日はルール無効', resetsSoon: 'ルール無効：1 日以内にリセット', unlocked: '今回の実行では解除済み',
    thresholds: 'しきい値', idle: '進捗なしで停止', disabled: 'オフ',
    confLocked: 'autopilot.conf を安全に読み取れないため、ボタンは無効です。手動で編集してください。',
    stop: 'オートパイロットを停止', stopping: '停止中：現在のステップを終え、コミットして要約を出します。',
    stopFailed: 'オートパイロットに停止を依頼できませんでした。チャットで /autopilot:stop または「turn off autopilot」と入力してください。',
    opened: 'オートパイロットのパネルを開きました。',
    waiting: 'あなたの対応待ち', stoppedNote: 'オートパイロットが停止しました', waitingNote: 'オートパイロットがあなたを待っています：「あなたの対応待ち」に新しい項目',
    permTitle: '権限', permHint: 'このプロジェクトでオートパイロットが確認なしにできること。', back: '戻る', pCareful: '慎重', pNormal: '標準', pFull: '完全に信頼', pOff: 'オフ', swEdit: 'プロジェクトのファイルを編集', swTests: 'テストとビルドを実行', swInstall: 'パッケージをインストール', swGit: 'git にコミット', swShell: 'その他のコマンド', web: 'ウェブサイト', webOff: 'なし', webList: 'ドキュメントとコードホスト', webAll: 'すべてのサイト', outside: 'それ以外', oAsk: '確認する', oSkip: 'スキップして記録', approved: 'この実行で承認: {n}', never: '常に承認しないもの: sudo、push、公開、デプロイ、秘密情報、.git と .claude、プロジェクト外のすべて。', noProfile: 'まだプロファイルがありません。Claude Code は通常どおり確認します。プリセットを選んでください。', permLocked: 'プロファイルを安全に書き込めません。チャットで /autopilot:permissions を使ってください。',
  },
  ko: {
    title: '오토파일럿', on: '실행 중', mine: '이 세션', other: '다른 세션', unowned: '시작 중',
    off: '꺼짐', offHint: '채팅에서 “enable autopilot”이라고 말하면 여기서 실행을 시작합니다.',
    deadline: '마감', left: '{n} 남음', noDeadline: '마감 없음', expired: '지남',
    goal: '목표', next: '진행 중', last: '최근 완료', ready: '완성도',
    logAge: '로그 갱신', ago: '{n} 전', noLog: '이 프로젝트에는 아직 오토파일럿 로그가 없습니다.',
    limits: '구독 한도', five: '5시간', week: '주간', resets: '초기화까지', noData: '데이터 없음',
    usageStale: '이 수치는 사용량 파일에서 가져왔으며 마지막 갱신은 {n} 전입니다. 오래된 값일 수 있고 임계값을 이미 넘었을 수도 있습니다.',
    usageUnknown: '이 수치는 사용량 파일에서 가져왔으며 갱신 시점을 알 수 없습니다. 오래된 값일 수 있습니다.',
    usageOnly: '파일에서 온 값:',
    stopsAt: '중지 기준', freeDay: '오늘은 규칙 해제', resetsSoon: '규칙 해제: 하루 안에 초기화', unlocked: '이번 실행에서 잠금 해제됨',
    thresholds: '임계값', idle: '진전 없을 때 중지', disabled: '끔',
    confLocked: 'autopilot.conf를 안전하게 읽을 수 없어 버튼이 꺼져 있습니다. 직접 수정하세요.',
    stop: '오토파일럿 중지', stopping: '중지하는 중: 현재 단계를 마치고 커밋한 뒤 요약을 남깁니다.',
    stopFailed: '오토파일럿에 중지를 요청하지 못했습니다. 채팅에서 /autopilot:stop 또는 “turn off autopilot”을 입력하세요.',
    opened: '오토파일럿 패널을 열었습니다.',
    waiting: '내 차례', stoppedNote: '오토파일럿이 중지되었습니다', waitingNote: '오토파일럿이 당신을 기다립니다: “내 차례”에 새 항목',
    permTitle: '권한', permHint: '이 프로젝트에서 자동 조종이 묻지 않고 할 수 있는 일.', back: '뒤로', pCareful: '신중', pNormal: '보통', pFull: '완전 신뢰', pOff: '끄기', swEdit: '프로젝트 파일 편집', swTests: '테스트와 빌드 실행', swInstall: '패키지 설치', swGit: 'git 커밋', swShell: '그 밖의 모든 명령', web: '웹사이트', webOff: '없음', webList: '문서와 코드 호스팅', webAll: '모든 웹사이트', outside: '그 밖의 경우', oAsk: '나에게 묻기', oSkip: '건너뛰고 기록', approved: '이번 실행에서 승인: {n}', never: '절대 승인하지 않음: sudo, push, 게시, 배포, 비밀 정보, .git과 .claude, 프로젝트 밖의 모든 것.', noProfile: '아직 프로필이 없습니다: Claude Code가 평소처럼 묻습니다. 프리셋을 고르세요.', permLocked: '프로필을 안전하게 쓸 수 없습니다. 채팅에서 /autopilot:permissions를 사용하세요.',
  },
  tr: {
    title: 'Otopilot', on: 'AÇIK', mine: 'bu oturum', other: 'başka oturum', unowned: 'başlıyor',
    off: 'KAPALI', offHint: 'Burada bir çalıştırma başlatmak için sohbette “enable autopilot” de.',
    deadline: 'Son tarih', left: '{n} kaldı', noDeadline: 'son tarih yok', expired: 'geçti',
    goal: 'Hedef', next: 'Üzerinde çalışılan', last: 'Son tamamlanan', ready: 'Hazırlık',
    logAge: 'Günlük güncellendi', ago: '{n} önce', noLog: 'Bu projede henüz otopilot günlüğü yok.',
    limits: 'Abonelik limitleri', five: '5 saat', week: 'Haftalık', resets: 'sıfırlanmaya', noData: 'henüz veri yok',
    usageStale: 'Bu değerler kullanım dosyasından geliyor, son yenileme {n} önce: güncel olmayabilir ve bir eşik şimdiden aşılmış olabilir.',
    usageUnknown: 'Bu değerler kullanım dosyasından geliyor, yaşı bilinmiyor: güncel olmayabilir.',
    usageOnly: 'yalnızca dosyadan:',
    stopsAt: 'durma eşiği', freeDay: 'kural bugün kapalı', resetsSoon: 'kural kapalı: bir günden kısa sürede sıfırlanıyor', unlocked: 'bu çalıştırma için kilidi açıldı',
    thresholds: 'Eşikler', idle: 'İlerleme olmadan durma sayısı', disabled: 'kapalı',
    confLocked: 'autopilot.conf güvenle okunamıyor, bu yüzden düğmeler kapalı. Elle düzenle.',
    stop: 'Otopilotu durdur', stopping: 'Durduruluyor: otopilot mevcut adımı bitirir, commit eder ve özet verir.',
    stopFailed: 'Otopilottan durması istenemedi. Sohbete /autopilot:stop veya “turn off autopilot” yaz.',
    opened: 'Otopilot paneli açıldı.',
    waiting: 'Seni bekleyenler', stoppedNote: 'Otopilot durdu', waitingNote: 'Otopilotun sana ihtiyacı var: “Seni bekleyenler” altında yeni bir öğe',
    permTitle: 'İzinler', permHint: 'Otopilotun bu projede sana sormadan yapabilecekleri.', back: 'Geri', pCareful: 'Temkinli', pNormal: 'Normal', pFull: 'Tam güven', pOff: 'Kapalı', swEdit: 'Proje dosyalarını düzenle', swTests: 'Test ve derleme çalıştır', swInstall: 'Paket kur', swGit: 'Git’e commit et', swShell: 'Diğer her komut', web: 'Web siteleri', webOff: 'Hiçbiri', webList: 'Belgeler ve kod barındırıcılar', webAll: 'Tüm siteler', outside: 'Diğer her şey', oAsk: 'Bana sor', oSkip: 'Atla ve not et', approved: 'Bu çalıştırmada onaylanan: {n}', never: 'Asla onaylanmaz: sudo, push, yayınlama, dağıtım, gizli bilgiler, .git ve .claude, proje dışındaki her şey.', noProfile: 'Henüz profil yok: Claude Code her zamanki gibi sorar. Bir ön ayar seç.', permLocked: 'Profil güvenle yazılamıyor. Sohbette /autopilot:permissions kullan.',
  },
  pl: {
    title: 'Autopilot', on: 'WŁĄCZONY', mine: 'ta sesja', other: 'inna sesja', unowned: 'uruchamianie',
    off: 'WYŁĄCZONY', offHint: 'Napisz na czacie „enable autopilot”, aby uruchomić go tutaj.',
    deadline: 'Termin', left: 'zostało {n}', noDeadline: 'bez terminu', expired: 'minął',
    goal: 'Cel', next: 'W toku', last: 'Ostatnio zrobione', ready: 'Gotowość',
    logAge: 'Dziennik zaktualizowano', ago: '{n} temu', noLog: 'Ten projekt nie ma jeszcze dziennika autopilota.',
    limits: 'Limity subskrypcji', five: '5 godzin', week: 'Tydzień', resets: 'reset za', noData: 'brak danych',
    usageStale: 'Te liczby pochodzą z pliku użycia, odświeżonego {n} temu: mogą być nieaktualne, a próg mógł już zostać przekroczony.',
    usageUnknown: 'Te liczby pochodzą z pliku użycia o nieznanym wieku: mogą być nieaktualne.',
    usageOnly: 'tylko z pliku:',
    stopsAt: 'stop przy', freeDay: 'reguła dziś wyłączona', resetsSoon: 'reguła wyłączona: reset w ciągu doby', unlocked: 'odblokowano na ten przebieg',
    thresholds: 'Progi', idle: 'Stop bez postępu po', disabled: 'wył.',
    confLocked: 'Nie można bezpiecznie odczytać autopilot.conf, więc przyciski są wyłączone. Edytuj plik ręcznie.',
    stop: 'Zatrzymaj autopilota', stopping: 'Zatrzymywanie: autopilot kończy bieżący krok, robi commit i podaje podsumowanie.',
    stopFailed: 'Nie udało się poprosić autopilota o zatrzymanie. Napisz na czacie /autopilot:stop lub „turn off autopilot”.',
    opened: 'Panel autopilota otwarty.',
    waiting: 'Czeka na ciebie', stoppedNote: 'Autopilot się zatrzymał', waitingNote: 'Autopilot cię potrzebuje: nowa pozycja w „Czeka na ciebie”',
    permTitle: 'Uprawnienia', permHint: 'Co autopilot może robić w tym projekcie bez pytania.', back: 'Wstecz', pCareful: 'Ostrożnie', pNormal: 'Normalnie', pFull: 'Pełne zaufanie', pOff: 'Wył.', swEdit: 'Edytować pliki projektu', swTests: 'Uruchamiać testy i buildy', swInstall: 'Instalować pakiety', swGit: 'Commitować', swShell: 'Dowolne inne polecenie', web: 'Strony', webOff: 'Żadne', webList: 'Dokumentacja i hosting kodu', webAll: 'Wszystkie strony', outside: 'Wszystko inne', oAsk: 'Zapytaj mnie', oSkip: 'Pomiń i zanotuj', approved: 'Zatwierdzone w tym przebiegu: {n}', never: 'Nigdy nie zatwierdzane: sudo, push, publikacja, wdrożenia, sekrety, .git i .claude, nic poza projektem.', noProfile: 'Brak profilu: Claude Code pyta jak zwykle. Wybierz ustawienie.', permLocked: 'Profilu nie da się bezpiecznie zapisać. Użyj /autopilot:permissions w czacie.',
  },
  uk: {
    title: 'Автопілот', on: 'УВІМКНЕНО', mine: 'ця сесія', other: 'інша сесія', unowned: 'запускається',
    off: 'ВИМКНЕНО', offHint: 'Скажи в чаті «enable autopilot», щоб запустити його тут.',
    deadline: 'Термін', left: 'залишилось {n}', noDeadline: 'без терміну', expired: 'минув',
    goal: 'Мета', next: 'Зараз робить', last: 'Останнє зроблене', ready: 'Готовність',
    logAge: 'Журнал оновлено', ago: '{n} тому', noLog: 'У цьому проєкті ще немає журналу автопілота.',
    limits: 'Ліміти підписки', five: '5 годин', week: 'Тиждень', resets: 'скидання через', noData: 'даних поки немає',
    usageStale: 'Ці цифри з файлу лімітів, оновленого {n} тому: вони могли застаріти, і поріг уже міг бути перевищений.',
    usageUnknown: 'Ці цифри з файлу лімітів невідомої давності: вони могли застаріти.',
    usageOnly: 'лише з файлу:',
    stopsAt: 'стоп на', freeDay: 'сьогодні правило не діє', resetsSoon: 'правило не діє: скидання менш ніж за добу', unlocked: 'розблоковано на цей запуск',
    thresholds: 'Пороги', idle: 'Стоп без прогресу після', disabled: 'вимк.',
    confLocked: 'autopilot.conf неможливо безпечно прочитати, тому кнопки вимкнено. Редагуй його вручну.',
    stop: 'Зупинити автопілот', stopping: 'Зупиняю: автопілот доробить поточний крок, зробить коміт і дасть підсумок.',
    stopFailed: 'Не вдалося попросити автопілот зупинитися. Напиши /autopilot:stop або «вимкни автопілот» у чаті.',
    opened: 'Панель автопілота відкрито.',
    waiting: 'Чекає на тебе', stoppedNote: 'Автопілот зупинився', waitingNote: 'Автопілоту потрібен ти: новий пункт у «Чекає на тебе»',
    permTitle: 'Доступи', permHint: 'Що автопілоту можна робити в цьому проєкті без запитань.', back: 'Назад', pCareful: 'Обережно', pNormal: 'Звичайно', pFull: 'Повна довіра', pOff: 'Вимк.', swEdit: 'Змінювати файли проєкту', swTests: 'Запускати тести й збірку', swInstall: 'Встановлювати пакети', swGit: 'Робити коміти', swShell: 'Будь-які інші команди', web: 'Сайти', webOff: 'Жодні', webList: 'Документація й хостинги коду', webAll: 'Усі сайти', outside: 'Усе інше', oAsk: 'Запитати мене', oSkip: 'Пропустити й записати', approved: 'Схвалено в цьому прогоні: {n}', never: 'Ніколи не схвалюється: sudo, push, публікація, деплой, секрети, .git і .claude, усе поза проєктом.', noProfile: 'Профілю ще немає: Claude Code питає як зазвичай. Обери набір.', permLocked: 'Профіль не можна безпечно записати. Використай /autopilot:permissions у чаті.',
  },
} as const

type ConfRead = { kind: 'file'; text: string; path: string } | { kind: 'missing' } | { kind: 'locked' }

// Paths of the last reading (the project root can move with /cd, so they are recomputed on every poll).
let dir = ''
let confPath = ''
let root = ''
let permFile = ''
// Which view the pane shows: the run, or the permissions (the gear switches). Per session, never stored.
let view: 'main' | 'perm' = 'main'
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

// The permissions profile (issue #120) lives in the user's config folder, named after the project root, never in the
// project. It is never written through a link or over something that is not a regular file ("locked").
type PermRead = { kind: 'file'; text: string } | { kind: 'missing' } | { kind: 'locked' }
async function readPerm($: EngineInterface): Promise<PermRead> {
  const st = await $.fs.stat(permFile).catch(() => null)
  if (st === null) return { kind: 'missing' }
  if (st.isLink || st.kind !== 'file' || st.size > 65536) return { kind: 'locked' }
  try { return { kind: 'file', text: await $.fs.read(permFile, { length: READ_CAP }) } } catch { return { kind: 'locked' } }
}

export async function savePerm($: EngineInterface, next: Perm, lang: Lang): Promise<void> {
  if (permFile === '') await refresh($)
  const now = await readPerm($)
  if (now.kind === 'locked' || root === '') { $.ui.toast(T[lang].permLocked); return }
  try { await $.fs.write(permFile, permText(next, root)) } catch { $.ui.toast(T[lang].permLocked) }
  await refresh($)
}

// The profile in force, or the careful preset when there is none yet (what a first switch builds on).
const permOf = (s: Snapshot): Perm => s.perm ?? PERM_PRESETS.careful

// A label with {n} puts the duration where the language wants it; one without gets it appended.
const fill = (tpl: string, n: string): string => tpl.includes('{n}') ? tpl.replace('{n}', n) : `${tpl} ${n}`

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
  root = (await $.session.root().catch(() => $.session.cwd())).replace(/\\/g, '/')
  dir = `${root}/.claude/autopilot`
  const cfg = await configDir($)
  confPath = `${cfg}/autopilot.conf`
  permFile = permPath(cfg, root)
  const nowMs = await $.clock.now()
  const now = Math.floor(nowMs / 1000)
  const isDirOk = await isStateDirOk($)
  const own = (name: string) => (isDirOk ? readOwn($, `${dir}/${name}`) : Promise.resolve(null))
  const [flagText, logText, unlockedText, usageText, conf, me, stopText, permRead, permitsText] = await Promise.all([
    own('on'), own('log.md'), own('unlocked'), readOwn($, `${cfg}/autopilot-usage`), readConf($),
    $.session.id().catch(() => ''), own('stop'), readPerm($), own('permits.jsonl'),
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
  // Only one window from the file: say which one, so the other (live) figure is not taken for stale.
  const fileFive = usage.fivePct !== null && !isFiveLive
  const fileWeek = usage.weekPct !== null && !isWeekLive
  const usageStaleOnly = isUsageStale && fileFive !== fileWeek ? (fileFive ? 'five' as const : 'week' as const) : null
  const usageAgeMin = isUsageStale && updated !== null ? Math.max(0, Math.floor((now - updated) / 60)) : null
  // The weekly rule's exceptions, in the hook's order: unlocked, resets within a day, a free weekday.
  const weekday = ((new Date(nowMs).getDay() + 6) % 7) + 1   // 1 = Mon ... 7 = Sun, local time like `date +%u`
  // the run's own usage stop (weekstop= in the flag) applies on free days and after an unlock too, like the Stop hook,
  // until the weekly reset it was given before
  const weekStop = flagText !== null && flag.weekStop !== null && (flag.weekStopReset === null || now < flag.weekStopReset)
    ? flag.weekStop : null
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
    usageStaleOnly,
    ...settings,
    weeklyOff,
    // the mark the hook will stop at: the stop alone when the weekly rule is off (unlock, free day, reset soon)
    ...(weekStop !== null ? { limw: weeklyOff !== null || settings.limw <= 0 ? weekStop : Math.min(settings.limw, weekStop) } : {}),
    isConfLocked: conf.kind === 'locked',
    perm: permRead.kind === 'file' ? parsePerm(permRead.text, root) : null,
    isPermLocked: permRead.kind === 'locked',
    permApproved: countPermits(permitsText ?? ''),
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
export async function requestStop($: EngineInterface, lang: Lang): Promise<void> {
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
    const redraw = () => { void $.ui.invalidate('ui.render') }
    const gear = (
      <Button key="gear" plain dimColor={view === 'main'} label={view === 'main' ? '⚙' : `← ${t.back}`}
        onPress={() => { view = view === 'main' ? 'perm' : 'main'; redraw() }} />
    )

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
          valueText={`${pct}%${rule}${reset ? ` · ${fill(t.resets, span(reset - now, s.lang))}` : ''}`}
          color={isActive && pct >= lim ? 'error' : isActive && pct >= lim - 10 ? 'warning' : 'success'}
        />
      )
    }

    if (!isWidget && view === 'perm') {
      const p = permOf(s)
      const has = s.perm !== null
      // One row per switch: the row itself is the toggle (● on, ○ off and dimmed), no second control to aim at.
      const toggle = (k: PermSwitch, label: string) => (
        <Button key={`perm-${k}`} plain dimColor={!(has && p[k])} label={`${has && p[k] ? '●' : '○'}  ${label}`}
          onPress={() => savePerm($, { ...p, preset: 'custom', [k]: !(has && p[k]) }, s.lang)} />
      )
      // A choice among a few: the chosen one is marked, the others dimmed.
      const choice = <V extends string>(key: string, value: V, options: readonly (readonly [V, string])[], set: (v: V) => Perm) => (
        <Box flexDirection="column">
          {options.map(([v, label]) => (
            <Button key={`${key}-${v}`} plain dimColor={!(has && value === v)} label={`${has && value === v ? '●' : '○'}  ${label}`}
              onPress={() => savePerm($, set(v), s.lang)} />
          ))}
        </Box>
      )
      const presets = [['careful', t.pCareful], ['normal', t.pNormal], ['full', t.pFull], ['off', t.pOff]] as const
      return (
        <Box flexDirection="column" gap={1}>
          <Box flexDirection="row" columnGap={2}>
            <Text bold>{t.permTitle}</Text>
            {gear}
          </Box>
          <Text dimColor>{t.permHint}</Text>

          <Box flexDirection="row" columnGap={1}>
            {presets.map(([k, label]) => (
              <Button key={`preset-${k}`} label={label} {...(has && p.preset === k ? { variant: 'primary' as const } : { plain: true })}
                onPress={() => savePerm($, { ...PERM_PRESETS[k], domains: p.domains, mcp: p.mcp }, s.lang)} />
            ))}
          </Box>
          {!has && <Text dimColor>{t.noProfile}</Text>}

          <Box flexDirection="column">
            {toggle('edit', t.swEdit)}
            {toggle('tests', t.swTests)}
            {toggle('install', t.swInstall)}
            {toggle('git', t.swGit)}
            {toggle('shell', t.swShell)}
          </Box>

          <Box flexDirection="column">
            <Text bold>{t.web}</Text>
            {choice('web', p.web, [['off', t.webOff], ['list', t.webList], ['all', t.webAll]] as const, v => ({ ...p, preset: 'custom', web: v }))}
          </Box>

          <Box flexDirection="column">
            <Text bold>{t.outside}</Text>
            {choice('outside', p.outside, [['ask', t.oAsk], ['skip', t.oSkip]] as const, v => ({ ...p, preset: 'custom', outside: v }))}
          </Box>

          <Box flexDirection="column">
            {s.permApproved > 0 && <Text dimColor>{fill(t.approved, String(s.permApproved))}</Text>}
            <Text dimColor>{t.never}</Text>
            {s.isPermLocked && <Text color="warning">{t.permLocked}</Text>}
          </Box>
        </Box>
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
      : fill(t.left, span(s.until - now, s.lang))

    return (
      <Box flexDirection="column" gap={1}>
        <Box flexDirection="column">
          <Box flexDirection="row" columnGap={2}>
            {status}
            {gear}
          </Box>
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
              {s.pr && <Text><Text bold>PR:</Text> {s.pr}{s.prState ? ` (${s.prState})` : ''}</Text>}
              {s.waiting > 0 && <Text color="warning">{t.waiting}: {s.waiting}</Text>}
              <Text dimColor>{t.logAge} {fill(t.ago, span(s.logAgeMin * 60, s.lang))}</Text>
            </Box>
          )}

        <Box flexDirection="column">
          <Text bold>{t.limits}</Text>
          {meter(t.five, s.fivePct, s.fiveReset, s.lim5, null)}
          {meter(t.week, s.weekPct, s.weekReset, s.limw, weeklyNote)}
          {s.isUsageStale && (
            <Text color="warning">
              {s.usageAgeMin === null ? t.usageUnknown : fill(t.usageStale, span(s.usageAgeMin * 60, s.lang))}
              {s.usageStaleOnly !== null && ` (${t.usageOnly}${t.usageOnly.endsWith('：') ? '' : ' '}${s.usageStaleOnly === 'five' ? t.five : t.week})`}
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
