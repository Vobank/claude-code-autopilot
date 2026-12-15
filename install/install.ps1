# Vobank Claude Code plugin family: interactive installer (Windows PowerShell 5.1 and PowerShell 7+).
# Same behaviour as install.sh. Only ever runs `claude plugin ...` (plus read-only version probes);
# needs no admin rights, never touches ~/.claude files and never downloads or runs remote code.
# Usage: powershell -ExecutionPolicy Bypass -File install.ps1 [--yes] [--plugins a,b] [--dry-run] [--uninstall] [--lang en|ru|de|uk] [--help]
# Options take one or two dashes (-yes, --yes). Exit codes: 0 ok, 1 a claude command failed, 2 bad usage,
# 3 Claude Code not found, 130 cancelled.

& {
$Z = @{}
$Z.Version = '1.0.0'
$Z.Market = 'vobank'
$Z.MarketSrc = 'Vobank/claude-code-autopilot'
$Z.ApkUrl = 'https://github.com/Vobank/claude-code-autopilot/releases/latest'
$Z.All = @('autopilot', 'autopilot-panel', 'autopilot-remote', 'fresh-web', 'arms', 'wake')
$Z.Recommended = @('autopilot', 'autopilot-panel', 'fresh-web')
$Z.PanelMin = [version]'2.1.330'
$Z.Rc = 0

$S = @{
    'en' = @{
        'sub' = 'Installer for the Vobank Claude Code plugin family'
        'pre' = 'Checking your system'
        'claude_ok' = 'Claude Code {0}'
        'claude_missing' = 'Claude Code was not found on PATH'
        'claude_fix' = 'Install it from https://docs.claude.com/en/docs/claude-code/setup and run this installer again'
        'claude_old' = 'Claude Code {0} is older than {1} (needed by autopilot-panel)'
        'claude_old_fix' = 'Update it with: claude update'
        'git_ok' = 'git {0}'
        'git_missing' = 'git not found (autopilot uses it for the rollback point; fresh-web, arms and wake are fetched from GitHub)'
        'git_fix' = 'Install git: https://git-scm.com/downloads'
        'py_ok' = 'Python {0} (needed by {1})'
        'py_missing' = 'Python 3.9+ not found (needed by {0})'
        'py_old' = 'Python {0} is older than 3.9 (needed by {1})'
        'py_fix' = 'Install Python 3 from https://www.python.org/downloads/ (the plugins still install, but those features will not run)'
        'bash_ok' = 'bash found (the autopilot hooks need it)'
        'bash_missing' = 'bash not found (the autopilot hooks need it)'
        'bash_fix' = 'On Windows install Git for Windows: https://git-scm.com/download/win'
        'sbx_ok' = 'Windows Sandbox is available (a world for arms)'
        'sbx_no' = 'Windows Sandbox not found (not enabled, or not in this Windows edition)'
        'sbx_fix' = 'Optional: enable it yourself in Windows Features (needs admin and a restart; this installer never does it)'
        'ctr_ok' = 'container runtime: {0} (a world for arms)'
        'ctr_no' = 'no docker or podman found (arms needs one for a Linux container world)'
        'ctr_fix' = 'Install Docker or Podman if you want a container world for arms'
        'preset_title' = 'Choose a preset'
        'preset_rec' = 'Recommended'
        'preset_rec_d' = 'autopilot + panel + fresh-web'
        'preset_all' = 'Everything'
        'preset_all_d' = 'all six plugins'
        'preset_custom' = 'Custom'
        'preset_custom_d' = 'pick plugins one by one'
        'list_title' = 'Choose plugins'
        'uninstall_title' = 'Choose plugins to remove'
        'hint_keys' = 'Up/Down move, Space toggle, Enter confirm, a all, r recommended, q quit'
        'hint_single' = 'Up/Down move, Enter choose, q quit'
        'hint_simple' = 'Type numbers to toggle (e.g. 1 3), a = all, r = recommended, Enter = continue, q = quit'
        'hint_simple_one' = 'Type a number and press Enter, q = quit'
        'legend' = '* recommended    + already installed'
        'd_autopilot' = 'Autonomous mode: works non-stop until you switch it off'
        'd_autopilot-panel' = 'Live panel: step, readiness, limits, stop button'
        'd_autopilot-remote' = 'Phone app: watch the run, send instructions (PWA + APK)'
        'd_fresh-web' = 'Keyless web search and page reading (Python)'
        'd_arms' = 'Screenshots, mouse, keyboard in a sandbox (Windows)'
        'd_wake' = 'Turn your PC on from anywhere: Wake-on-LAN, Remote Desktop only via Tailscale (Windows)'
        'plan' = 'Plan'
        'v_install' = 'install'
        'v_update' = 'update (already installed)'
        'v_remove' = 'remove'
        'confirm' = 'Proceed? [Y/n] '
        'nothing' = 'Nothing selected, nothing to do.'
        'mkt_present' = 'Marketplace ''{0}'' is already added, skipping'
        'mkt_add' = 'Add marketplace {0}'
        'mkt_update' = 'Refresh marketplace {0}'
        'mkt_foreign' = 'Marketplace ''{0}'' points at {1}, not at GitHub Vobank/claude-code-autopilot; installing from there'
        'mkt_manual' = 'Switching means removing the marketplace, which UNINSTALLS all its plugins and DELETES their saved options and data. Only if you want that, run by hand:'
        'managed_skip' = '{0} is managed by your organisation, not touched'
        'purge_note' = 'and delete its saved data'
        'mkt_choose' = 'What should happen with that marketplace?'
        'mkt_keep' = 'Keep it'
        'mkt_keep_d' = 'install from the existing source'
        'mkt_cancel' = 'Cancel'
        'mkt_cancel_d' = 'change nothing'
        'list_fail' = 'Could not read the installed plugins (''claude plugin list --json'' failed). Nothing was changed.'
        'run' = 'Running'
        'dry' = 'Dry run: nothing is changed. Commands that would run:'
        'ok' = 'ok'
        'failed' = 'FAILED'
        'skipped_not_installed' = '{0} is not installed, skipped'
        'none_installed' = 'None of the Vobank plugins is installed, nothing to remove.'
        'bad_plugin' = 'Unknown plugin ''{0}''. Valid: {1} (or all, recommended)'
        'bad_lang' = 'Unknown language ''{0}''. Valid: en, ru, de, uk'
        'bad_opt' = 'Unknown option ''{0}'' (see --help)'
        'need_plugins' = '--yes with --uninstall needs --plugins a,b,c'
        'noninteractive' = 'No terminal to ask questions. Use --yes (optionally with --plugins a,b,c), see --help'
        'cancelled' = 'Cancelled, nothing was changed.'
        'done_title' = 'Done'
        'done_dry' = 'Dry run finished, nothing was changed.'
        'done_fail' = '{0} command(s) failed. Fix the cause above and run the installer again, or run the failed command by hand.'
        'next_title' = 'Next steps'
        'next_restart' = 'Restart Claude Code first so it loads the new plugins, then run /autopilot:try (a check of what you installed, 2 minutes at most).'
        'next_autopilot' = 'In a project, say: enable autopilot   (it starts only on an explicit command)'
        'next_doctor' = 'Check the setup any time with: /autopilot:doctor   (add --family for the rest of the family)'
        'next_panel' = 'autopilot-panel: the live pane opens next to the chat after the restart.'
        'next_remote' = 'autopilot-remote: pair the phone as described in remote/README.md'
        'next_web' = 'fresh-web: ask Claude to search the web, no API key is needed.'
        'next_arms' = 'arms: see its guide (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md) to choose a world. Task mode (/autopilot:task) needs arms with Windows Sandbox (Windows Pro or Enterprise).'
        'next_wake' = 'wake: run /wake:setup to set up turning this PC on from anywhere (https://github.com/Vobank/vobank-wake).'
        'phone' = 'Phone app (Android APK, or any phone browser as a PWA): {0}'
        'phone_open' = 'Open the phone-app download page in your browser? [y/N] '
        'removed_note' = 'Per-project files stay in .claude/autopilot/ (see Uninstall in docs/guide.md).'
        'autostart_off' = 'Removed the phone server''s login autostart (autopilot-remote).'
        'autostart_would' = 'Would remove the phone server''s login autostart (autopilot-remote).'
        'sl_restored' = 'Status line: your original line is back in {0} (autopilot''s was replaced).'
        'sl_removed' = 'Status line: autopilot''s line removed from {0}.'
        'sl_would_restore' = 'Would put your original status line back in {0} (autopilot''s would be replaced).'
        'sl_would_remove' = 'Would remove autopilot''s status line from {0}.'
        'sl_manual' = 'Could not check the status line in {0} (no Python 3). If statusLine.command there runs autopilot-statusline.sh, restore it from {1} if that file exists, otherwise delete the statusLine key (references/uninstall.md in the autopilot plugin). Leave any other command alone.'
        'sl_bad' = '{0} is not valid JSON: the status line was not touched.'
        'srv_stop' = 'Stopping the phone server (autopilot-remote --stop).'
        'update_note' = 'Updated plugins apply after a restart.'
        'yes_chars' = 'yY'
    }
    'ru' = @{
        'sub' = 'Установщик семейства плагинов Vobank для Claude Code'
        'pre' = 'Проверка системы'
        'claude_ok' = 'Claude Code {0}'
        'claude_missing' = 'Claude Code не найден в PATH'
        'claude_fix' = 'Установите его: https://docs.claude.com/en/docs/claude-code/setup и запустите установщик снова'
        'claude_old' = 'Claude Code {0} старше {1} (нужен для autopilot-panel)'
        'claude_old_fix' = 'Обновите: claude update'
        'git_ok' = 'git {0}'
        'git_missing' = 'git не найден (autopilot делает с ним точку отката; fresh-web, arms и wake берутся с GitHub)'
        'git_fix' = 'Установите git: https://git-scm.com/downloads'
        'py_ok' = 'Python {0} (нужен для {1})'
        'py_missing' = 'Python 3.9+ не найден (нужен для {0})'
        'py_old' = 'Python {0} старше 3.9 (нужен для {1})'
        'py_fix' = 'Установите Python 3: https://www.python.org/downloads/ (плагины поставятся, но эти функции работать не будут)'
        'bash_ok' = 'bash найден (нужен хукам autopilot)'
        'bash_missing' = 'bash не найден (нужен хукам autopilot)'
        'bash_fix' = 'В Windows установите Git for Windows: https://git-scm.com/download/win'
        'sbx_ok' = 'Windows Sandbox доступна (мир для arms)'
        'sbx_no' = 'Windows Sandbox не найдена (не включена или нет в этой редакции Windows)'
        'sbx_fix' = 'По желанию включите её сами в «Компонентах Windows» (нужны права администратора и перезагрузка; установщик этого никогда не делает)'
        'ctr_ok' = 'среда контейнеров: {0} (мир для arms)'
        'ctr_no' = 'docker и podman не найдены (arms нужен один из них для мира в контейнере Linux)'
        'ctr_fix' = 'Установите Docker или Podman, если нужен мир в контейнере для arms'
        'preset_title' = 'Выберите набор'
        'preset_rec' = 'Рекомендуемый'
        'preset_rec_d' = 'autopilot + panel + fresh-web'
        'preset_all' = 'Всё'
        'preset_all_d' = 'все шесть плагинов'
        'preset_custom' = 'Свой выбор'
        'preset_custom_d' = 'отметить плагины по одному'
        'list_title' = 'Выберите плагины'
        'uninstall_title' = 'Выберите плагины для удаления'
        'hint_keys' = 'Вверх/вниз - движение, Пробел - отметить, Enter - дальше, a - все, r - рекомендуемые, q - выход'
        'hint_single' = 'Вверх/вниз - движение, Enter - выбрать, q - выход'
        'hint_simple' = 'Введите номера для переключения (например 1 3), a - все, r - рекомендуемые, Enter - дальше, q - выход'
        'hint_simple_one' = 'Введите номер и нажмите Enter, q - выход'
        'legend' = '* рекомендуется    + уже установлен'
        'd_autopilot' = 'Автономный режим: работает, пока вы его не выключите'
        'd_autopilot-panel' = 'Живая панель: шаг, готовность, лимиты, кнопка стоп'
        'd_autopilot-remote' = 'Приложение для телефона: следить и слать задачи (PWA + APK)'
        'd_fresh-web' = 'Поиск в вебе и чтение страниц без ключей (Python)'
        'd_arms' = 'Скриншоты, мышь и клавиатура в песочнице (Windows)'
        'd_wake' = 'Включайте ПК откуда угодно: Wake-on-LAN, Удалённый рабочий стол только через Tailscale (Windows)'
        'plan' = 'План'
        'v_install' = 'установить'
        'v_update' = 'обновить (уже установлен)'
        'v_remove' = 'удалить'
        'confirm' = 'Продолжить? [Y/n] '
        'nothing' = 'Ничего не выбрано, делать нечего.'
        'mkt_present' = 'Маркетплейс ''{0}'' уже добавлен, пропускаю'
        'mkt_add' = 'Добавить маркетплейс {0}'
        'mkt_update' = 'Обновить маркетплейс {0}'
        'mkt_foreign' = 'Маркетплейс ''{0}'' указывает на {1}, а не на GitHub Vobank/claude-code-autopilot; установка пойдёт оттуда'
        'mkt_manual' = 'Переход означает удаление маркетплейса: оно УДАЛЯЕТ все его плагины и их сохранённые настройки и данные. Только если это нужно, выполните вручную:'
        'managed_skip' = '{0} управляется вашей организацией, не затронут'
        'purge_note' = 'и удалить его сохранённые данные'
        'mkt_choose' = 'Что сделать с этим маркетплейсом?'
        'mkt_keep' = 'Оставить'
        'mkt_keep_d' = 'ставить из текущего источника'
        'mkt_cancel' = 'Отмена'
        'mkt_cancel_d' = 'ничего не менять'
        'list_fail' = 'Не удалось прочитать установленные плагины (''claude plugin list --json'' завершилась с ошибкой). Ничего не изменено.'
        'run' = 'Выполнение'
        'dry' = 'Пробный запуск: ничего не меняется. Команды, которые были бы выполнены:'
        'ok' = 'готово'
        'failed' = 'ОШИБКА'
        'skipped_not_installed' = '{0} не установлен, пропускаю'
        'none_installed' = 'Ни один плагин Vobank не установлен, удалять нечего.'
        'bad_plugin' = 'Неизвестный плагин ''{0}''. Допустимо: {1} (или all, recommended)'
        'bad_lang' = 'Неизвестный язык ''{0}''. Допустимо: en, ru, de, uk'
        'bad_opt' = 'Неизвестный параметр ''{0}'' (см. --help)'
        'need_plugins' = '--yes вместе с --uninstall требует --plugins a,b,c'
        'noninteractive' = 'Нет терминала для вопросов. Используйте --yes (и при желании --plugins a,b,c), см. --help'
        'cancelled' = 'Отменено, ничего не изменено.'
        'done_title' = 'Готово'
        'done_dry' = 'Пробный запуск завершён, ничего не изменено.'
        'done_fail' = 'Команд с ошибкой: {0}. Устраните причину выше и запустите установщик снова или выполните команду вручную.'
        'next_title' = 'Что дальше'
        'next_restart' = 'Сначала перезапустите Claude Code, чтобы он загрузил новые плагины, затем выполните /autopilot:try (проверка установленного, не дольше 2 минут).'
        'next_autopilot' = 'В проекте скажите: включи автопилот   (он стартует только по явной команде)'
        'next_doctor' = 'Проверка установки в любой момент: /autopilot:doctor   (с --family - всё семейство)'
        'next_panel' = 'autopilot-panel: живая панель появится рядом с чатом после перезапуска.'
        'next_remote' = 'autopilot-remote: свяжите телефон, как описано в remote/README.md'
        'next_web' = 'fresh-web: попросите Claude поискать в вебе, ключ API не нужен.'
        'next_arms' = 'arms: выбор мира - в руководстве (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Режим заданий (/autopilot:task) требует arms с Windows Sandbox (Windows Pro или Enterprise).'
        'next_wake' = 'wake: выполните /wake:setup, чтобы настроить включение этого ПК откуда угодно (https://github.com/Vobank/vobank-wake).'
        'phone' = 'Приложение для телефона (Android APK или любой браузер как PWA): {0}'
        'phone_open' = 'Открыть страницу загрузки приложения в браузере? [y/N] '
        'removed_note' = 'Файлы проектов остаются в .claude/autopilot/ (см. раздел «Удаление» в docs/guide.ru.md).'
        'autostart_off' = 'Автозапуск сервера для телефона при входе (autopilot-remote) удалён.'
        'autostart_would' = 'Был бы удалён автозапуск сервера для телефона при входе (autopilot-remote).'
        'sl_restored' = 'Строка состояния: ваша прежняя строка возвращена в {0} (строка автопилота заменена).'
        'sl_removed' = 'Строка состояния: строка автопилота удалена из {0}.'
        'sl_would_restore' = 'Ваша прежняя строка состояния была бы возвращена в {0} (строка автопилота заменена).'
        'sl_would_remove' = 'Строка состояния автопилота была бы удалена из {0}.'
        'sl_manual' = 'Не удалось проверить строку состояния в {0} (нет Python 3). Если statusLine.command там запускает autopilot-statusline.sh, верните её из {1}, если этот файл есть, иначе удалите ключ statusLine (references/uninstall.md в плагине autopilot). Любую другую команду не трогайте.'
        'sl_bad' = '{0} не является корректным JSON: строка состояния не тронута.'
        'srv_stop' = 'Останавливаю сервер для телефона (autopilot-remote --stop).'
        'update_note' = 'Обновлённые плагины заработают после перезапуска.'
        'yes_chars' = 'yYдД'
    }
    'de' = @{
        'sub' = 'Installer für die Vobank-Plugin-Familie für Claude Code'
        'pre' = 'Systemprüfung'
        'claude_ok' = 'Claude Code {0}'
        'claude_missing' = 'Claude Code wurde im PATH nicht gefunden'
        'claude_fix' = 'Installiere es von https://docs.claude.com/en/docs/claude-code/setup und starte den Installer erneut'
        'claude_old' = 'Claude Code {0} ist älter als {1} (nötig für autopilot-panel)'
        'claude_old_fix' = 'Aktualisiere mit: claude update'
        'git_ok' = 'git {0}'
        'git_missing' = 'git nicht gefunden (autopilot nutzt es für den Rücksetzpunkt; fresh-web, arms und wake kommen von GitHub)'
        'git_fix' = 'git installieren: https://git-scm.com/downloads'
        'py_ok' = 'Python {0} (nötig für {1})'
        'py_missing' = 'Python 3.9+ nicht gefunden (nötig für {0})'
        'py_old' = 'Python {0} ist älter als 3.9 (nötig für {1})'
        'py_fix' = 'Installiere Python 3: https://www.python.org/downloads/ (die Plugins werden trotzdem installiert, doch diese Funktionen laufen nicht)'
        'bash_ok' = 'bash gefunden (die autopilot-Hooks brauchen es)'
        'bash_missing' = 'bash nicht gefunden (die autopilot-Hooks brauchen es)'
        'bash_fix' = 'Unter Windows Git for Windows installieren: https://git-scm.com/download/win'
        'sbx_ok' = 'Windows Sandbox ist verfügbar (eine Welt für arms)'
        'sbx_no' = 'Windows Sandbox nicht gefunden (nicht aktiviert oder nicht in dieser Windows-Edition)'
        'sbx_fix' = 'Optional: selbst unter Windows-Features aktivieren (Admin und Neustart nötig; der Installer tut das nie)'
        'ctr_ok' = 'Container-Runtime: {0} (eine Welt für arms)'
        'ctr_no' = 'weder docker noch podman gefunden (arms braucht eines für eine Linux-Container-Welt)'
        'ctr_fix' = 'Installiere Docker oder Podman, wenn du eine Container-Welt für arms willst'
        'preset_title' = 'Voreinstellung wählen'
        'preset_rec' = 'Empfohlen'
        'preset_rec_d' = 'autopilot + panel + fresh-web'
        'preset_all' = 'Alles'
        'preset_all_d' = 'alle sechs Plugins'
        'preset_custom' = 'Eigene Auswahl'
        'preset_custom_d' = 'Plugins einzeln wählen'
        'list_title' = 'Plugins wählen'
        'uninstall_title' = 'Plugins zum Entfernen wählen'
        'hint_keys' = 'Auf/Ab bewegen, Leertaste umschalten, Enter weiter, a alle, r empfohlen, q Ende'
        'hint_single' = 'Auf/Ab bewegen, Enter wählen, q Ende'
        'hint_simple' = 'Nummern zum Umschalten eingeben (z. B. 1 3), a = alle, r = empfohlen, Enter = weiter, q = Ende'
        'hint_simple_one' = 'Nummer eingeben und Enter drücken, q = Ende'
        'legend' = '* empfohlen    + bereits installiert'
        'd_autopilot' = 'Autonomer Modus: arbeitet, bis du ihn abschaltest'
        'd_autopilot-panel' = 'Live-Panel: Schritt, Fortschritt, Limits, Stop-Knopf'
        'd_autopilot-remote' = 'Handy-App: Lauf beobachten, Anweisungen senden (PWA + APK)'
        'd_fresh-web' = 'Websuche und Seiten lesen ohne API-Schlüssel (Python)'
        'd_arms' = 'Screenshots, Maus, Tastatur in einer Sandbox (Windows)'
        'd_wake' = 'Schalte deinen PC von überall ein: Wake-on-LAN, Remotedesktop nur über Tailscale (Windows)'
        'plan' = 'Plan'
        'v_install' = 'installieren'
        'v_update' = 'aktualisieren (schon installiert)'
        'v_remove' = 'entfernen'
        'confirm' = 'Fortfahren? [J/n] '
        'nothing' = 'Nichts ausgewählt, nichts zu tun.'
        'mkt_present' = 'Marketplace ''{0}'' ist schon hinzugefügt, überspringe'
        'mkt_add' = 'Marketplace {0} hinzufügen'
        'mkt_update' = 'Marketplace {0} aktualisieren'
        'mkt_foreign' = 'Marketplace ''{0}'' zeigt auf {1}, nicht auf GitHub Vobank/claude-code-autopilot; es wird von dort installiert'
        'mkt_manual' = 'Ein Wechsel heißt, den Marketplace zu entfernen: das DEINSTALLIERT alle seine Plugins und LÖSCHT deren gespeicherte Optionen und Daten. Nur wenn du das willst, führe von Hand aus:'
        'managed_skip' = '{0} wird von deiner Organisation verwaltet, nicht angefasst'
        'purge_note' = 'und seine gespeicherten Daten löschen'
        'mkt_choose' = 'Was soll mit diesem Marketplace geschehen?'
        'mkt_keep' = 'Behalten'
        'mkt_keep_d' = 'aus der vorhandenen Quelle installieren'
        'mkt_cancel' = 'Abbrechen'
        'mkt_cancel_d' = 'nichts ändern'
        'list_fail' = 'Installierte Plugins konnten nicht gelesen werden (''claude plugin list --json'' schlug fehl). Nichts wurde geändert.'
        'run' = 'Ausführung'
        'dry' = 'Probelauf: nichts wird geändert. Diese Befehle würden laufen:'
        'ok' = 'ok'
        'failed' = 'FEHLER'
        'skipped_not_installed' = '{0} ist nicht installiert, übersprungen'
        'none_installed' = 'Kein Vobank-Plugin ist installiert, nichts zu entfernen.'
        'bad_plugin' = 'Unbekanntes Plugin ''{0}''. Gültig: {1} (oder all, recommended)'
        'bad_lang' = 'Unbekannte Sprache ''{0}''. Gültig: en, ru, de, uk'
        'bad_opt' = 'Unbekannte Option ''{0}'' (siehe --help)'
        'need_plugins' = '--yes mit --uninstall braucht --plugins a,b,c'
        'noninteractive' = 'Kein Terminal für Fragen. Nutze --yes (optional mit --plugins a,b,c), siehe --help'
        'cancelled' = 'Abgebrochen, nichts wurde geändert.'
        'done_title' = 'Fertig'
        'done_dry' = 'Probelauf beendet, nichts wurde geändert.'
        'done_fail' = '{0} Befehl(e) fehlgeschlagen. Behebe die Ursache oben und starte den Installer erneut oder führe den Befehl von Hand aus.'
        'next_title' = 'Nächste Schritte'
        'next_restart' = 'Starte zuerst Claude Code neu, damit es die neuen Plugins lädt, und führe dann /autopilot:try aus (prüft, was du installiert hast, höchstens 2 Minuten).'
        'next_autopilot' = 'Sage in einem Projekt: enable autopilot   (startet nur auf ausdrücklichen Befehl)'
        'next_doctor' = 'Prüfe die Einrichtung jederzeit mit: /autopilot:doctor   (mit --family die ganze Familie)'
        'next_panel' = 'autopilot-panel: das Live-Panel erscheint nach dem Neustart neben dem Chat.'
        'next_remote' = 'autopilot-remote: koppele das Handy wie in remote/README.md beschrieben'
        'next_web' = 'fresh-web: bitte Claude, im Web zu suchen, ein API-Schlüssel ist nicht nötig.'
        'next_arms' = 'arms: eine Welt wählst du laut Anleitung (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Der Aufgabenmodus (/autopilot:task) braucht arms mit Windows Sandbox (Windows Pro oder Enterprise).'
        'next_wake' = 'wake: führe /wake:setup aus, um das Einschalten dieses PCs von überall einzurichten (https://github.com/Vobank/vobank-wake).'
        'phone' = 'Handy-App (Android-APK oder jeder Handy-Browser als PWA): {0}'
        'phone_open' = 'Download-Seite der Handy-App im Browser öffnen? [j/N] '
        'removed_note' = 'Projektdateien bleiben in .claude/autopilot/ (siehe Abschnitt Uninstall in docs/guide.md).'
        'autostart_off' = 'Autostart des Telefon-Servers beim Anmelden (autopilot-remote) entfernt.'
        'autostart_would' = 'Würde den Autostart des Telefon-Servers beim Anmelden (autopilot-remote) entfernen.'
        'sl_restored' = 'Statuszeile: Ihre ursprüngliche Zeile ist in {0} wieder da (die von Autopilot wurde ersetzt).'
        'sl_removed' = 'Statuszeile: Zeile von Autopilot aus {0} entfernt.'
        'sl_would_restore' = 'Würde Ihre ursprüngliche Statuszeile in {0} wiederherstellen (die von Autopilot würde ersetzt).'
        'sl_would_remove' = 'Würde die Statuszeile von Autopilot aus {0} entfernen.'
        'sl_manual' = 'Die Statuszeile in {0} konnte nicht geprüft werden (kein Python 3). Wenn statusLine.command dort autopilot-statusline.sh startet, stellen Sie sie aus {1} wieder her, falls diese Datei existiert, sonst löschen Sie den Schlüssel statusLine (references/uninstall.md im Plugin autopilot). Jeden anderen Befehl lassen Sie unberührt.'
        'sl_bad' = '{0} ist kein gültiges JSON: die Statuszeile blieb unberührt.'
        'srv_stop' = 'Telefon-Server wird gestoppt (autopilot-remote --stop).'
        'update_note' = 'Aktualisierte Plugins gelten nach einem Neustart.'
        'yes_chars' = 'yYjJ'
    }
    'uk' = @{
        'sub' = 'Інсталятор родини плагінів Vobank для Claude Code'
        'pre' = 'Перевірка системи'
        'claude_ok' = 'Claude Code {0}'
        'claude_missing' = 'Claude Code не знайдено в PATH'
        'claude_fix' = 'Встановіть його: https://docs.claude.com/en/docs/claude-code/setup і запустіть інсталятор знову'
        'claude_old' = 'Claude Code {0} старіший за {1} (потрібен для autopilot-panel)'
        'claude_old_fix' = 'Оновіть: claude update'
        'git_ok' = 'git {0}'
        'git_missing' = 'git не знайдено (autopilot робить із ним точку відкату; fresh-web, arms і wake беруться з GitHub)'
        'git_fix' = 'Встановіть git: https://git-scm.com/downloads'
        'py_ok' = 'Python {0} (потрібен для {1})'
        'py_missing' = 'Python 3.9+ не знайдено (потрібен для {0})'
        'py_old' = 'Python {0} старіший за 3.9 (потрібен для {1})'
        'py_fix' = 'Встановіть Python 3: https://www.python.org/downloads/ (плагіни встановляться, але ці функції не працюватимуть)'
        'bash_ok' = 'bash знайдено (потрібен хукам autopilot)'
        'bash_missing' = 'bash не знайдено (потрібен хукам autopilot)'
        'bash_fix' = 'У Windows встановіть Git for Windows: https://git-scm.com/download/win'
        'sbx_ok' = 'Windows Sandbox доступна (світ для arms)'
        'sbx_no' = 'Windows Sandbox не знайдено (не ввімкнено або немає в цій редакції Windows)'
        'sbx_fix' = 'За бажанням увімкніть її самі в «Компонентах Windows» (потрібні права адміністратора й перезавантаження; інсталятор цього ніколи не робить)'
        'ctr_ok' = 'середовище контейнерів: {0} (світ для arms)'
        'ctr_no' = 'docker і podman не знайдено (arms потрібен один із них для світу в контейнері Linux)'
        'ctr_fix' = 'Встановіть Docker або Podman, якщо потрібен світ у контейнері для arms'
        'preset_title' = 'Виберіть набір'
        'preset_rec' = 'Рекомендований'
        'preset_rec_d' = 'autopilot + panel + fresh-web'
        'preset_all' = 'Усе'
        'preset_all_d' = 'усі шість плагінів'
        'preset_custom' = 'Свій вибір'
        'preset_custom_d' = 'позначити плагіни по одному'
        'list_title' = 'Виберіть плагіни'
        'uninstall_title' = 'Виберіть плагіни для видалення'
        'hint_keys' = 'Вгору/вниз - рух, Пробіл - позначити, Enter - далі, a - усі, r - рекомендовані, q - вихід'
        'hint_single' = 'Вгору/вниз - рух, Enter - вибрати, q - вихід'
        'hint_simple' = 'Введіть номери для перемикання (наприклад 1 3), a - усі, r - рекомендовані, Enter - далі, q - вихід'
        'hint_simple_one' = 'Введіть номер і натисніть Enter, q - вихід'
        'legend' = '* рекомендований    + уже встановлений'
        'd_autopilot' = 'Автономний режим: працює, доки ви його не вимкнете'
        'd_autopilot-panel' = 'Жива панель: крок, готовність, ліміти, кнопка стоп'
        'd_autopilot-remote' = 'Застосунок для телефона: стежити й надсилати завдання (PWA + APK)'
        'd_fresh-web' = 'Пошук у вебі й читання сторінок без ключів (Python)'
        'd_arms' = 'Знімки екрана, миша й клавіатура в пісочниці (Windows)'
        'd_wake' = 'Вмикайте ПК звідки завгодно: Wake-on-LAN, Віддалений робочий стіл лише через Tailscale (Windows)'
        'plan' = 'План'
        'v_install' = 'встановити'
        'v_update' = 'оновити (уже встановлений)'
        'v_remove' = 'видалити'
        'confirm' = 'Продовжити? [Y/n] '
        'nothing' = 'Нічого не вибрано, нема чого робити.'
        'mkt_present' = 'Маркетплейс ''{0}'' уже додано, пропускаю'
        'mkt_add' = 'Додати маркетплейс {0}'
        'mkt_update' = 'Оновити маркетплейс {0}'
        'mkt_foreign' = 'Маркетплейс ''{0}'' вказує на {1}, а не на GitHub Vobank/claude-code-autopilot; встановлення піде звідти'
        'mkt_manual' = 'Перехід означає видалення маркетплейсу: воно ВИДАЛЯЄ всі його плагіни та їхні збережені налаштування й дані. Лише якщо це потрібно, виконайте вручну:'
        'managed_skip' = '{0} під керуванням вашої організації, не зачеплено'
        'purge_note' = 'і видалити його збережені дані'
        'mkt_choose' = 'Що зробити з цим маркетплейсом?'
        'mkt_keep' = 'Залишити'
        'mkt_keep_d' = 'встановлювати з поточного джерела'
        'mkt_cancel' = 'Скасувати'
        'mkt_cancel_d' = 'нічого не змінювати'
        'list_fail' = 'Не вдалося прочитати встановлені плагіни (''claude plugin list --json'' завершилася з помилкою). Нічого не змінено.'
        'run' = 'Виконання'
        'dry' = 'Пробний запуск: нічого не змінюється. Команди, які було б виконано:'
        'ok' = 'готово'
        'failed' = 'ПОМИЛКА'
        'skipped_not_installed' = '{0} не встановлено, пропускаю'
        'none_installed' = 'Жодного плагіна Vobank не встановлено, нема чого видаляти.'
        'bad_plugin' = 'Невідомий плагін ''{0}''. Допустимо: {1} (або all, recommended)'
        'bad_lang' = 'Невідома мова ''{0}''. Допустимо: en, ru, de, uk'
        'bad_opt' = 'Невідомий параметр ''{0}'' (див. --help)'
        'need_plugins' = '--yes разом з --uninstall вимагає --plugins a,b,c'
        'noninteractive' = 'Немає термінала для запитань. Використайте --yes (і за бажанням --plugins a,b,c), див. --help'
        'cancelled' = 'Скасовано, нічого не змінено.'
        'done_title' = 'Готово'
        'done_dry' = 'Пробний запуск завершено, нічого не змінено.'
        'done_fail' = 'Команд із помилкою: {0}. Усуньте причину вище й запустіть інсталятор знову або виконайте команду вручну.'
        'next_title' = 'Що далі'
        'next_restart' = 'Спочатку перезапустіть Claude Code, щоб він завантажив нові плагіни, потім виконайте /autopilot:try (перевірка встановленого, не довше 2 хвилин).'
        'next_autopilot' = 'У проєкті скажіть: enable autopilot   (він запускається лише за явною командою)'
        'next_doctor' = 'Перевірка встановлення будь-коли: /autopilot:doctor   (з --family - уся родина)'
        'next_panel' = 'autopilot-panel: жива панель з''явиться поруч із чатом після перезапуску.'
        'next_remote' = 'autopilot-remote: з''єднайте телефон, як описано в remote/README.md'
        'next_web' = 'fresh-web: попросіть Claude пошукати у вебі, ключ API не потрібен.'
        'next_arms' = 'arms: вибір світу - у посібнику (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Режим завдань (/autopilot:task) потребує arms з Windows Sandbox (Windows Pro або Enterprise).'
        'next_wake' = 'wake: виконайте /wake:setup, щоб налаштувати вмикання цього ПК звідки завгодно (https://github.com/Vobank/vobank-wake).'
        'phone' = 'Застосунок для телефона (Android APK або будь-який браузер як PWA): {0}'
        'phone_open' = 'Відкрити сторінку завантаження застосунку в браузері? [y/N] '
        'removed_note' = 'Файли проєктів залишаються в .claude/autopilot/ (див. розділ Uninstall у docs/guide.md).'
        'autostart_off' = 'Автозапуск сервера для телефона під час входу (autopilot-remote) видалено.'
        'autostart_would' = 'Було б видалено автозапуск сервера для телефона під час входу (autopilot-remote).'
        'sl_restored' = 'Рядок стану: ваш попередній рядок повернуто в {0} (рядок автопілота замінено).'
        'sl_removed' = 'Рядок стану: рядок автопілота видалено з {0}.'
        'sl_would_restore' = 'Ваш попередній рядок стану було б повернуто в {0} (рядок автопілота замінено).'
        'sl_would_remove' = 'Рядок стану автопілота було б видалено з {0}.'
        'sl_manual' = 'Не вдалося перевірити рядок стану в {0} (немає Python 3). Якщо statusLine.command там запускає autopilot-statusline.sh, поверніть його з {1}, якщо цей файл є, інакше видаліть ключ statusLine (references/uninstall.md у плагіні autopilot). Будь-яку іншу команду не чіпайте.'
        'sl_bad' = '{0} не є коректним JSON: рядок стану не чіпали.'
        'srv_stop' = 'Зупиняю сервер для телефона (autopilot-remote --stop).'
        'update_note' = 'Оновлені плагіни запрацюють після перезапуску.'
        'yes_chars' = 'yY'
    }
}

function T([string]$k) {
    $v = $null
    if ($S.ContainsKey($Z.Lang) -and $S[$Z.Lang].ContainsKey($k)) { $v = $S[$Z.Lang][$k] }
    if ([string]::IsNullOrEmpty($v)) { $v = $S['en'][$k] }
    return $v
}
function TF {
    $k = [string]$args[0]
    $rest = @()
    for ($j = 1; $j -lt $args.Count; $j++) { $rest += [string]$args[$j] }
    return [string]::Format((T $k), [object[]]$rest)
}

function Fail([string]$msg, [int]$code) {
    [Console]::Error.WriteLine($msg)
    $Z.Rc = $code
    throw 'INSTALLER_EXIT'
}

function Show-Usage {
@"
Vobank Claude Code plugin installer $($Z.Version)

Usage: install.ps1 [options]     (one or two dashes: -yes or --yes)

  --yes, -y            do not ask; install --plugins (default: the Recommended preset)
  --plugins a,b,c      plugins to install or remove: autopilot, autopilot-panel, autopilot-remote,
                       fresh-web, arms, wake (also: all, recommended)
  --dry-run            print every command that would run; change nothing (read-only queries still run)
  --uninstall          remove plugins instead (choose them; with --yes: --plugins is required)
  --lang en|ru|de|uk   language (default: from the OS locale, else en)
  --purge              with --uninstall: also delete the plugins' saved data (default: it is kept)
  --simple             numbered prompts instead of arrow keys (also reads answers from a pipe)
  --no-color           no colour (also: NO_COLOR environment variable, or output that is not a terminal)
  --help, -h           this text

Exit codes: 0 ok / nothing to do, 1 a claude command failed, 2 bad usage or arguments,
            3 Claude Code not found, 130 cancelled.
Only 'claude plugin ...' commands change anything. No admin rights are needed.
"@ | Write-Host
}

# ---------------------------------------------------------------- output helpers
function W([string]$text, [string]$color, [switch]$nn) {
    if ($Z.Color -and $color) { Write-Host $text -ForegroundColor $color -NoNewline:$nn }
    else { Write-Host $text -NoNewline:$nn }
}
function Section([string]$title) { Write-Host ''; W $title 'White' }
function Good([string]$m) { W '  ' ''  -nn; W $Z.GOk 'Green' -nn; Write-Host " $m" }
function Warn([string]$m, [string]$fix) {
    W '  ' '' -nn; W $Z.GWarn 'Yellow' -nn; Write-Host " $m"
    if ($fix) { W "     $fix" 'DarkGray'; Write-Host '' -NoNewline }
}
function Bad([string]$m, [string]$fix) {
    W '  ' '' -nn; W $Z.GBad 'Red' -nn; Write-Host " $m"
    if ($fix) { W "     $fix" 'DarkGray'; Write-Host '' -NoNewline }
}

function Show-Header {
    $sub = T 'sub'
    if ($Z.Color) {
        $bar = [string][char]0x2500 * 49
        Write-Host ''
        W ("  " + [char]0x256D + $bar + [char]0x256E) 'Cyan'
        W ("  " + [char]0x2502) 'Cyan' -nn
        W '  Vobank ' 'White' -nn; W ([string][char]0x00B7 + ' Claude Code plugins') 'White' -nn
        W ((' ' * 12) + 'v' + $Z.Version + '  ') 'DarkGray' -nn
        W ([string][char]0x2502) 'Cyan'
        W ("  " + [char]0x2570 + $bar + [char]0x256F) 'Cyan'
        W "  $sub" 'DarkGray'
    } else {
        Write-Host ''
        Write-Host "== Vobank Claude Code plugins, installer v$($Z.Version) =="
        Write-Host $sub
    }
}

# ---------------------------------------------------------------- claude, state
function Get-Num([string]$s) {
    if ($s -match '(\d+)\.(\d+)\.(\d+)') { return [version]("$($Matches[1]).$($Matches[2]).$($Matches[3])") }
    return $null
}

$Z.ClaudeVer = $null
function Test-Claude {
    $c = Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $c) { Bad (T 'claude_missing') (T 'claude_fix'); return $false }
    $Z.ClaudeExe = $c.Source
    if (-not $Z.ClaudeExe) { $Z.ClaudeExe = $c.Name }
    $out = ''
    try { $out = (& $Z.ClaudeExe --version 2>$null | Out-String) } catch { }
    $Z.ClaudeVer = Get-Num $out
    $shown = '?'
    if ($Z.ClaudeVer) { $shown = $Z.ClaudeVer.ToString() }
    Good (TF 'claude_ok' $shown)
    return $true
}

function Find-Python {
    foreach ($c in @('python3', 'python', 'py')) {
        if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { continue }
        $a = @()
        if ($c -eq 'py') { $a = @('-3') }
        $a += @('-c', 'import sys;print(sys.version_info[0],sys.version_info[1])')
        $o = ''
        try { $o = (& $c @a 2>$null | Out-String).Trim() } catch { continue }
        if ($o -match '^(\d+) (\d+)$') { return [version]"$($Matches[1]).$($Matches[2])" }
    }
    return $null
}

function Test-GitBash {
    if ($env:CLAUDE_CODE_GIT_BASH_PATH -and (Test-Path $env:CLAUDE_CODE_GIT_BASH_PATH)) { return $true }
    $cands = @()
    foreach ($b in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'))) {
        if ($b) { $cands += (Join-Path $b 'Git\bin\bash.exe') }
    }
    $g = Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($g -and $g.Source) { $cands += (Join-Path (Split-Path (Split-Path $g.Source)) 'bin\bash.exe') }
    foreach ($p in $cands) { if (Test-Path $p) { return $true } }
    return $false
}

function Invoke-Preflight([string[]]$sel) {
    $needPy = @($sel | Where-Object { $_ -in @('autopilot-remote', 'fresh-web', 'arms') }) -join ', '
    if (($sel -contains 'autopilot-panel') -and $Z.ClaudeVer -and ($Z.ClaudeVer -lt $Z.PanelMin)) {
        Warn (TF 'claude_old' $Z.ClaudeVer.ToString() $Z.PanelMin.ToString()) (T 'claude_old_fix')
    }
    $g = Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($g) {
        $gv = ''
        try { $gv = (& git --version 2>$null | Out-String) } catch { }
        $shown = ''
        if ($gv -match '(\d+\.\d+(\.\d+)?)') { $shown = $Matches[1] }
        Good (TF 'git_ok' $shown)
    } else { Warn (T 'git_missing') (T 'git_fix') }
    if ($sel -contains 'autopilot') {
        $ok = $false
        if ($Z.IsWin) { $ok = Test-GitBash } else { $ok = [bool](Get-Command bash -ErrorAction SilentlyContinue) }
        if ($ok) { Good (T 'bash_ok') } else { Warn (T 'bash_missing') (T 'bash_fix') }
    }
    if ($needPy) {
        $pv = Find-Python
        if (-not $pv) { Warn (TF 'py_missing' $needPy) (T 'py_fix') }
        elseif ($pv -lt [version]'3.9') { Warn (TF 'py_old' $pv.ToString() $needPy) (T 'py_fix') }
        else { Good (TF 'py_ok' $pv.ToString() $needPy) }
    }
    if ($sel -contains 'arms') {
        if ($Z.IsWin) {
            $exe = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'
            if (Test-Path $exe) { Good (T 'sbx_ok') } else { Warn (T 'sbx_no') (T 'sbx_fix') }
        } else {
            $rt = ''
            if (Get-Command docker -ErrorAction SilentlyContinue) { $rt = 'docker' }
            elseif (Get-Command podman -ErrorAction SilentlyContinue) { $rt = 'podman' }
            if ($rt) { Good (TF 'ctr_ok' $rt) } else { Warn (T 'ctr_no') (T 'ctr_fix') }
        }
    }
}

$Z.ListJson = ''
$Z.MktJson = ''
function Update-State {
    $Z.ListJson = ''; $Z.MktJson = ''
    $ok = $true
    try { $Z.ListJson = (& $Z.ClaudeExe plugin list --json 2>$null | Out-String); if ($LASTEXITCODE -ne 0) { $ok = $false } } catch { $ok = $false }
    try { $Z.MktJson = (& $Z.ClaudeExe plugin marketplace list --json 2>$null | Out-String) } catch { }
    return $ok
}
function Get-Scope([string]$p) {
    $flat = $Z.ListJson -replace '[\r\n]+', ' '
    $scopes = @()
    foreach ($x in ($flat -split '(?="id")')) {
        if ($x -match ('^"id"\s*:\s*"' + [regex]::Escape($p) + '@' + $Z.Market + '"')) {
            if ($x -match '"scope"\s*:\s*"([a-z]+)"') { $scopes += $Matches[1] }
        }
    }
    $u = @($scopes | Select-Object -Unique)
    if ($u.Count -eq 0) { return @('user') }
    return $u
}
# --scope arguments for one scope (user is the default and needs none)
function Get-ScopeFlag([string]$sc) {
    if ($sc -eq 'project' -or $sc -eq 'local') { return @('--scope', $sc) }
    return @()
}
function Get-ScopeNote([string]$p) {
    $l = (Get-Scope $p) -join ', '
    if ($l -eq 'user') { return '' }
    return " [$l]"
}
# Does the existing marketplace point somewhere other than GitHub Vobank/claude-code-autopilot?
function Test-MarketForeign {
    $flat = $Z.MktJson -replace '[\r\n]+', ' '
    foreach ($m in [regex]::Matches($flat, '\{[^{}]*\}')) {
        $e = $m.Value
        if ($e -notmatch ('"name"\s*:\s*"' + [regex]::Escape($Z.Market) + '"')) { continue }
        $d = ''; $key = ''
        foreach ($k in @('repo', 'url', 'path', 'installLocation')) {
            if ($e -match ('"' + $k + '"\s*:\s*"([^"]*)"')) { $d = $Matches[1]; $key = $k; break }
        }
        if (-not $d) { return }
        if ($key -eq 'repo' -or $key -eq 'url') {
            $norm = $d -replace '^https?://github\.com/', '' -replace '\.git$', '' -replace '/$', ''
            if ($norm -ieq $Z.MarketSrc) { return }
        }
        $Z.MktForeign = $true
        $d = $d -replace '\\\\', '\'
        Warn (TF 'mkt_foreign' $Z.Market $d) (T 'mkt_manual')
        W ('     $ claude plugin marketplace remove ' + $Z.Market) 'DarkGray'
        W ('     $ claude plugin marketplace add ' + $Z.MarketSrc) 'DarkGray'
        return
    }
}
function Test-Installed([string]$p) { return [bool]($Z.ListJson -match ('"id"\s*:\s*"' + [regex]::Escape($p) + '@' + $Z.Market + '"')) }
function Test-Market { return [bool]($Z.MktJson -match ('"name"\s*:\s*"' + [regex]::Escape($Z.Market) + '"')) }

# ---------------------------------------------------------------- selection UI
$Z.Pk = @()
$Z.PkCur = 0

function New-Item2([string]$id, [string]$lbl, [string]$desc, [string]$tag, [int]$sel) {
    return [pscustomobject]@{ Id = $id; Lbl = $lbl; Desc = $desc; Tag = $tag; Sel = $sel }
}

function Write-PickLine([string]$mode, [int]$i, [int]$w) {
    $it = $Z.Pk[$i]
    $cur = ($i -eq $Z.PkCur)
    $ptr = '  '
    if ($cur) { $ptr = '> ' }
    $mark = '[ ]'
    if ($mode -eq 'multi') { if ($it.Sel -eq 1) { $mark = '[x]' } }
    else { if ($cur) { $mark = '(o)' } else { $mark = '( )' } }
    $desc = $it.Desc
    if ($desc.Length -gt $w) { $desc = $desc.Substring(0, $w) }
    $line = '  ' + $ptr + $mark + ' ' + $it.Lbl.PadRight(17) + ' ' + $it.Tag.PadRight(2) + ' ' + $desc
    $pad = [Math]::Max(0, [Console]::BufferWidth - 1 - $line.Length)
    W '  ' '' -nn
    if ($cur) { W $ptr 'Cyan' -nn } else { W $ptr '' -nn }
    if ($mark -eq '[x]' -or $mark -eq '(o)') { W $mark 'Green' -nn } else { W $mark '' -nn }
    W (' ' + $it.Lbl.PadRight(17) + ' ') 'White' -nn
    W ($it.Tag.PadRight(2) + ' ') '' -nn
    W ($desc + (' ' * $pad)) 'DarkGray'
}

function Show-Pick([string]$mode, [string]$hint, [int]$top) {
    [Console]::SetCursorPosition(0, $top)
    $pad = [Math]::Max(0, [Console]::BufferWidth - 1 - $hint.Length - 2)
    W ('  ' + $hint + (' ' * $pad)) 'DarkGray'
    $w = [Math]::Max(20, [Console]::BufferWidth - 32)
    for ($i = 0; $i -lt $Z.Pk.Count; $i++) { Write-PickLine $mode $i $w }
}

function Read-Pick-Keys([string]$mode) {
    $n = $Z.Pk.Count
    $hint = T 'hint_keys'
    if ($mode -eq 'single') { $hint = T 'hint_single' }
    for ($i = 0; $i -le $n; $i++) { Write-Host '' }
    $top = [Console]::CursorTop - ($n + 1)
    $vis = $true
    $ctl = $false
    try { $vis = [Console]::CursorVisible; [Console]::CursorVisible = $false } catch { }
    try { $ctl = [Console]::TreatControlCAsInput; [Console]::TreatControlCAsInput = $true } catch { }
    try {
        while ($true) {
            Show-Pick $mode $hint $top
            $k = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
            $ch = [string]$k.Character
            if ($k.Character -eq [char]3) { return $false }
            switch ($k.VirtualKeyCode) {
                38 { $Z.PkCur = ($Z.PkCur + $n - 1) % $n; continue }
                40 { $Z.PkCur = ($Z.PkCur + 1) % $n; continue }
                32 { if ($mode -eq 'multi') { $Z.Pk[$Z.PkCur].Sel = 1 - $Z.Pk[$Z.PkCur].Sel }; continue }
                13 { return $true }
                27 { return $false }
            }
            switch -CaseSensitive ($ch) {
                'k' { $Z.PkCur = ($Z.PkCur + $n - 1) % $n }
                'j' { $Z.PkCur = ($Z.PkCur + 1) % $n }
                'a' { if ($mode -eq 'multi') { foreach ($it in $Z.Pk) { $it.Sel = 1 } } }
                'r' { if ($mode -eq 'multi') { foreach ($it in $Z.Pk) { if ($Z.Recommended -contains $it.Id) { $it.Sel = 1 } else { $it.Sel = 0 } } } }
                'q' { return $false }
            }
        }
    } finally {
        try { [Console]::CursorVisible = $vis } catch { }
        try { [Console]::TreatControlCAsInput = $ctl } catch { }
    }
}

function Read-Pick-Simple([string]$mode) {
    while ($true) {
        Write-Host ''
        for ($i = 0; $i -lt $Z.Pk.Count; $i++) {
            $it = $Z.Pk[$i]
            if ($mode -eq 'multi') {
                $m = '[ ]'; if ($it.Sel -eq 1) { $m = '[x]' }
                Write-Host ('  {0}) {1} {2} {3}  {4}' -f ($i + 1), $m, $it.Lbl.PadRight(17), $it.Tag.PadRight(2), $it.Desc)
            } else {
                Write-Host ('  {0}) {1} {2}' -f ($i + 1), $it.Lbl.PadRight(17), $it.Desc)
            }
        }
        if ($mode -eq 'multi') { W ('  ' + (T 'legend')) 'DarkGray'; W ('  ' + (T 'hint_simple')) 'DarkGray' }
        else { W ('  ' + (T 'hint_simple_one')) 'DarkGray' }
        Write-Host '> ' -NoNewline
        $line = [Console]::In.ReadLine()
        if ($null -eq $line) { return $false }
        $line = $line.Trim()
        if ($line -ceq 'q' -or $line -ceq 'Q') { return $false }
        if ($line -ceq 'a' -or $line -ceq 'A') { if ($mode -eq 'multi') { foreach ($it in $Z.Pk) { $it.Sel = 1 } }; continue }
        if ($line -ceq 'r' -or $line -ceq 'R') {
            if ($mode -eq 'multi') { foreach ($it in $Z.Pk) { if ($Z.Recommended -contains $it.Id) { $it.Sel = 1 } else { $it.Sel = 0 } } }
            continue
        }
        if ($line -eq '') { if ($mode -eq 'multi') { return $true }; continue }
        foreach ($tok in ($line -split '[,\s]+')) {
            if ($tok -notmatch '^\d+$') { continue }
            $num = [int]$tok
            if ($num -ge 1 -and $num -le $Z.Pk.Count) {
                if ($mode -eq 'multi') { $Z.Pk[$num - 1].Sel = 1 - $Z.Pk[$num - 1].Sel }
                else { $Z.PkCur = $num - 1; return $true }
            }
        }
    }
}

function Read-Pick([string]$mode) {
    if ($Z.Keys) { return (Read-Pick-Keys $mode) } else { return (Read-Pick-Simple $mode) }
}

function Select-Install {
    $Z.Pk = @(
        (New-Item2 'recommended' (T 'preset_rec') (T 'preset_rec_d') '' 0),
        (New-Item2 'everything' (T 'preset_all') (T 'preset_all_d') '' 0),
        (New-Item2 'custom' (T 'preset_custom') (T 'preset_custom_d') '' 0))
    $Z.PkCur = 0
    Section (T 'preset_title')
    if (-not (Read-Pick 'single')) { return $null }
    $preset = $Z.Pk[$Z.PkCur].Id
    if ($preset -eq 'recommended') { return $Z.Recommended }
    if ($preset -eq 'everything') { return $Z.All }
    $items = @()
    foreach ($p in $Z.All) {
        $tag = ''; $sel = 0
        if ($Z.Recommended -contains $p) { $tag = '*'; $sel = 1 }
        if (Test-Installed $p) { $tag += '+' }
        $items += (New-Item2 $p $p (T "d_$p") $tag $sel)
    }
    $Z.Pk = $items
    $Z.PkCur = 0
    Section (T 'list_title')
    if ($Z.Keys) { W ('  ' + (T 'legend')) 'DarkGray' }
    if (-not (Read-Pick 'multi')) { return $null }
    return @($Z.Pk | Where-Object { $_.Sel -eq 1 } | ForEach-Object { $_.Id })
}

function Select-Uninstall {
    $items = @()
    foreach ($p in $Z.All) { if (Test-Installed $p) { $items += (New-Item2 $p $p (T "d_$p") '+' 0) } }
    $Z.Pk = $items
    $Z.PkCur = 0
    if ($items.Count -eq 0) { return @() }
    Section (T 'uninstall_title')
    if (-not (Read-Pick 'multi')) { return $null }
    return @($Z.Pk | Where-Object { $_.Sel -eq 1 } | ForEach-Object { $_.Id })
}

function Confirm-Yes([string]$prompt, [bool]$defaultYes) {
    Write-Host ''
    Write-Host $prompt -NoNewline
    $a = [Console]::In.ReadLine()
    if ($null -eq $a) { return $false }
    if ($a -eq '') { return $defaultYes }
    return ((T 'yes_chars').Contains($a.Substring(0, 1)))
}

# ---------------------------------------------------------------- running claude
$Z.Fails = 0
function Invoke-Claude([string]$label, [string[]]$cargs) {
    if ($Z.Dry) {
        W ('  $ claude ' + ($cargs -join ' ')) 'Cyan' -nn
        W ('   # ' + $label) 'DarkGray'
        return
    }
    Write-Host "  $label ... " -NoNewline
    $out = ''
    $ErrorActionPreference = 'Continue'
    try { $out = (& $Z.ClaudeExe @cargs 2>&1 | ForEach-Object { "$_" } | Out-String) } catch { $out = $_.Exception.Message; $global:LASTEXITCODE = 1 }
    $rc = $LASTEXITCODE
    if ($rc -eq 0) { W (T 'ok') 'Green'; return }
    W (T 'failed') 'Red'
    foreach ($l in (($out -split "`r?`n") | Where-Object { $_ } | Select-Object -First 8)) { Write-Host "     $l" }
    $Z.Fails++
}

# autopilot-remote can register itself to start at login (its --autostart on). Its uninstall must not leave that entry
# pointing into the deleted plugin cache. The name is exactly the one remote/server/autopilot_remote.py writes (HKCU Run
# value VobankAutopilotRemote); it is removed only when its command runs autopilot_remote.py. Anything else of the
# user's is left alone, and a missing entry is not an error. Windows only (the other platforms are install.sh's).
function Remove-RemoteAutostart {
    $key = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run'; $name = 'VobankAutopilotRemote'
    if (-not (Get-Command reg -ErrorAction SilentlyContinue)) { return }
    $ErrorActionPreference = 'Continue'
    $q = ''
    try { $q = (& reg query $key /v $name 2>$null | Out-String) } catch { return }
    if ($LASTEXITCODE -ne 0 -or $q -notmatch 'autopilot_remote\.py') { return }
    if ($Z.Dry) {
        W ('  $ reg delete ' + $key + ' /v ' + $name + ' /f') 'Cyan' -nn
        W '   # autopilot-remote autostart' 'DarkGray'
    } else {
        try { & reg delete $key /v $name /f 2>$null | Out-Null } catch { }
    }
    if ($Z.Dry) { Write-Host "  $(T 'autostart_would')" } else { Write-Host "  $(T 'autostart_off')" }
}

# Uninstalling the autopilot plugin: the status line it registered in settings.json would otherwise point at a script that
# stays behind. The rule is that of skills/autopilot/references/uninstall.md: touch statusLine only if its command contains
# autopilot-statusline.sh; put the text of <config>/hooks/autopilot-statusline-orig.sh back as the command when that file
# exists, else remove the key; everything else in the file is kept. Needs Python 3 for the JSON edit (-I: no stray
# modules; the script goes in on stdin); without it the exact steps are printed instead. CLAUDE_CONFIG_DIR is honoured;
# --dry-run only reports. The same script as install.sh's SL_PY.
$Z.SlPy = @'
import json, os, re, sys
c, dry = sys.argv[1], len(sys.argv) > 2
p = os.path.join(c, "settings.json")
try:
    raw = open(p, encoding="utf-8", newline="").read()
except OSError:
    print("none"); sys.exit(0)
try:
    o = json.loads(raw)
except ValueError:
    print("badjson"); sys.exit(0)
s = o.get("statusLine") if isinstance(o, dict) else None
if not isinstance(s, dict):
    print("none"); sys.exit(0)
if "autopilot-statusline.sh" not in str(s.get("command")):
    print("foreign"); sys.exit(0)
f = os.path.join(c, "hooks", "autopilot-statusline-orig.sh")
if os.path.isfile(f):
    cmd = open(f, encoding="utf-8").read(); res = "restored"
else:
    cmd = None; res = "removed"
if dry:
    print(res); sys.exit(0)
if cmd is None:
    del o["statusLine"]
else:
    s["command"] = cmd
m = re.search(r"\n([ \t]+)\"", raw)
out = json.dumps(o, indent=m.group(1) if m else 2, ensure_ascii=False)
if "\r\n" in raw:
    out = out.replace("\n", "\r\n")
if raw.endswith("\n"):
    out += "\r\n" if "\r\n" in raw else "\n"
tmp = p + ".autopilot-tmp"
open(tmp, "w", encoding="utf-8", newline="").write(out)
os.replace(tmp, p)
print(res)
'@

function Find-Py3 {
    foreach ($c in @('python3', 'python', 'py')) {
        if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { continue }
        $a = @()
        if ($c -eq 'py') { $a = @('-3') }
        $a += @('-I', '-c', 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)')
        try { & $c @a 2>$null | Out-Null } catch { continue }
        if ($LASTEXITCODE -eq 0) { $r = @($c); if ($c -eq 'py') { $r += '-3' }; return $r }
    }
    return $null
}
function Restore-StatusLine {
    $cfg = $env:CLAUDE_CONFIG_DIR
    if (-not $cfg) { $cfg = Join-Path $HOME '.claude' }
    $cfg = $cfg.TrimEnd('\', '/')
    $sj = Join-Path $cfg 'settings.json'
    if (-not (Test-Path -LiteralPath $sj)) { return }
    $py = @(Find-Py3)
    if ($py.Count -eq 0) { Write-Host ('  ' + (TF 'sl_manual' $sj (Join-Path (Join-Path $cfg 'hooks') 'autopilot-statusline-orig.sh'))); return }
    $pa = @(); if ($py.Count -gt 1) { $pa = @($py[1..($py.Count - 1)]) }
    $pa += @('-I', '-', $cfg); if ($Z.Dry) { $pa += 'dry' }
    $res = ''
    try { $res = ($Z.SlPy | & $py[0] @pa 2>$null | Out-String).Trim() } catch { return }
    switch ($res) {
        'restored' { if ($Z.Dry) { Write-Host ('  ' + (TF 'sl_would_restore' $sj)) } else { Write-Host ('  ' + (TF 'sl_restored' $sj)) } }
        'removed' { if ($Z.Dry) { Write-Host ('  ' + (TF 'sl_would_remove' $sj)) } else { Write-Host ('  ' + (TF 'sl_removed' $sj)) } }
        'badjson' { Write-Host ('  ' + (TF 'sl_bad' $sj)) }
    }
}
# The phone server that autopilot-remote itself started is stopped through its own --stop (its pid file and token, never a
# process name). The launcher is found in the plugin's install path from the plugin list; no path or no launcher = nothing.
function Stop-RemoteServer {
    $flat = $Z.ListJson -replace '[\r\n]+', ' '
    $ip = ''
    foreach ($x in ($flat -split '(?="id")')) {
        if ($x -match ('^"id"\s*:\s*"autopilot-remote@' + [regex]::Escape($Z.Market) + '"') -and $x -match '"installPath"\s*:\s*"([^"]*)"') { $ip = $Matches[1] -replace '\\\\', '\'; break }
    }
    if (-not $ip) { return }
    $launcher = Join-Path (Join-Path $ip 'launcher') 'autopilot-remote.cmd'
    if (-not (Test-Path -LiteralPath $launcher)) { return }
    Write-Host ('  ' + (T 'srv_stop'))
    if ($Z.Dry) {
        W ('  $ "' + $launcher + '" --stop') 'Cyan' -nn
        W '   # autopilot-remote server' 'DarkGray'
    } else {
        try { & cmd.exe /c "`"$launcher`" --stop" 2>$null | Out-Null } catch { }
    }
}

# ---------------------------------------------------------------- main
function Invoke-Installer([object[]]$argv) {
    $purge = $false; $yes = $false; $Z.Dry = $false; $uninstall = $false; $simple = $false; $noColor = $false; $help = $false
    $pluginsArg = $null; $langArg = $null; $unknown = $null
    $Z.Lang = 'en'
    $i = 0
    $list = @($argv)
    while ($i -lt $list.Count) {
        $a = [string]$list[$i]
        $val = $null
        $name = $a.ToLowerInvariant()
        if ($name -match '^--?([a-z-]+)=(.*)$') { $name = $Matches[1]; $val = $a.Substring($a.IndexOf('=') + 1) }
        elseif ($name -match '^--?([a-z-]+)$') { $name = $Matches[1] }
        else { $unknown = $a; break }
        if ($name -eq 'dryrun') { $name = 'dry-run' } elseif ($name -eq 'nocolor') { $name = 'no-color' }
        switch ($name) {
            { $_ -in 'yes', 'y' } { $yes = $true }
            'dry-run' { $Z.Dry = $true }
            'uninstall' { $uninstall = $true }
            'simple' { $simple = $true }
            'purge' { $purge = $true }
            'no-color' { $noColor = $true }
            { $_ -in 'help', 'h', '?' } { $help = $true }
            'plugins' {
                if ($null -eq $val) {
                    if ($i + 1 -ge $list.Count) { Fail '--plugins needs a value' 2 }
                    $i++; $val = $list[$i]
                }
                $pluginsArg = (@($val) | ForEach-Object { [string]$_ }) -join ','
            }
            'lang' {
                if ($null -eq $val) {
                    if ($i + 1 -ge $list.Count) { Fail '--lang needs a value' 2 }
                    $i++; $val = [string]$list[$i]
                }
                $langArg = $val
            }
            default { $unknown = $a }
        }
        if ($unknown) { break }
        $i++
    }

    # language
    if ($langArg) {
        $l = $langArg.ToLowerInvariant()
        if ($l -in 'en', 'ru', 'de', 'uk') { $Z.Lang = $l } else { Fail (TF 'bad_lang' $langArg) 2 }
    } else {
        $raw = ''
        try { $raw = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName } catch { }
        if (-not $raw) { try { $raw = (Get-Culture).TwoLetterISOLanguageName } catch { } }
        $raw = ([string]$raw).ToLowerInvariant()
        if ($raw -in 'ru', 'de', 'uk') { $Z.Lang = $raw }
    }

    # colour and glyphs
    $Z.IsWin = $true
    if (Test-Path variable:IsWindows) { $Z.IsWin = [bool]$IsWindows }
    $outRedir = $true
    try { $outRedir = [Console]::IsOutputRedirected } catch { }
    $inRedir = $true
    try { $inRedir = [Console]::IsInputRedirected } catch { }
    $Z.Color = (-not $outRedir) -and [string]::IsNullOrEmpty($env:NO_COLOR) -and ($env:TERM -ne 'dumb') -and (-not $noColor)
    if ($Z.Color) { $Z.GOk = [string][char]0x2713; $Z.GWarn = '!'; $Z.GBad = [string][char]0x2717 }
    else { $Z.GOk = 'OK'; $Z.GWarn = '!!'; $Z.GBad = 'XX' }

    if ($help) { Show-Usage; return }
    if ($unknown) { Fail (TF 'bad_opt' $unknown) 2 }

    # plugin list
    $selected = @()
    if ($pluginsArg) {
        $want = @()
        foreach ($p in ($pluginsArg -split '[,;\s]+')) {
            if (-not $p) { continue }
            $q = $p.ToLowerInvariant()
            if ($q.EndsWith('@' + $Z.Market)) { $q = $q.Substring(0, $q.Length - $Z.Market.Length - 1) }
            if ($q -eq 'all' -or $q -eq 'everything') { $want += $Z.All }
            elseif ($q -eq 'recommended') { $want += $Z.Recommended }
            elseif ($Z.All -contains $q) { $want += $q }
            else { Fail (TF 'bad_plugin' $p ($Z.All -join ', ')) 2 }
        }
        $selected = @($Z.All | Where-Object { $want -contains $_ })
        if ($selected.Count -eq 0) { Fail (TF 'bad_plugin' '' ($Z.All -join ', ')) 2 }
    }
    if ($uninstall -and $yes -and $selected.Count -eq 0) { Fail (T 'need_plugins') 2 }

    $isTty = (-not $inRedir) -and (-not $outRedir)
    $Z.Keys = $isTty -and (-not $simple) -and ($env:TERM -ne 'dumb')
    if ($Z.Keys) { try { [void]$Host.UI.RawUI.KeyAvailable } catch { $Z.Keys = $false } }
    if ((-not $yes) -and $inRedir -and (-not $simple)) { Fail (T 'noninteractive') 2 }

    Show-Header
    Section (T 'pre')
    if (-not (Test-Claude)) { $Z.Rc = 3; return }
    if (-not (Update-State)) { Fail (T 'list_fail') 1 }
    $Z.MktForeign = $false
    if (-not $uninstall) { Test-MarketForeign }

    if ($uninstall) {
        if ($selected.Count -eq 0) {
            $r = Select-Uninstall
            if ($null -eq $r) { Fail (T 'cancelled') 130 }
            if ($Z.Pk.Count -eq 0) { Write-Host ''; Write-Host (T 'none_installed'); return }
            $selected = @($r)
        }
    } elseif ($selected.Count -eq 0) {
        if ($yes) { $selected = $Z.Recommended }
        else {
            $r = Select-Install
            if ($null -eq $r) { Fail (T 'cancelled') 130 }
            $selected = @($r)
        }
    }
    if ($selected.Count -eq 0) { Write-Host ''; Write-Host (T 'nothing'); return }

    if (-not $uninstall) { Invoke-Preflight $selected }

    Section (T 'plan')
    $todo = @(); $hasUpdate = $false
    foreach ($p in $selected) {
        $name = $p.PadRight(17)
        if ($uninstall) {
            if (Test-Installed $p) { $pn = ''; if ($purge) { $pn = ' ' + (T 'purge_note') }; Write-Host "  - $name $(T 'v_remove')$(Get-ScopeNote $p)$pn"; $todo += $p }
            else { Write-Host "  - $name $(TF 'skipped_not_installed' $p)" }
        } elseif (Test-Installed $p) { Write-Host "  - $name $(T 'v_update')$(Get-ScopeNote $p)"; $todo += $p; $hasUpdate = $true }
        else { Write-Host "  - $name $(T 'v_install')"; $todo += $p }
    }
    if ($todo.Count -eq 0) { Write-Host ''; Write-Host (T 'nothing'); return }

    if ((-not $uninstall) -and $Z.MktForeign -and (-not $yes) -and (-not $Z.Dry)) {
        $Z.Pk = @(
            (New-Item2 'keep' (T 'mkt_keep') (T 'mkt_keep_d') '' 0),
            (New-Item2 'cancel' (T 'mkt_cancel') (T 'mkt_cancel_d') '' 0))
        $Z.PkCur = 0
        Section (T 'mkt_choose')
        if (-not (Read-Pick 'single')) { Fail (T 'cancelled') 130 }
        $choice = $Z.Pk[$Z.PkCur].Id
        if ($choice -eq 'cancel') { Fail (T 'cancelled') 130 }
    }

    if ((-not $yes) -and (-not $Z.Dry)) {
        if (-not (Confirm-Yes (T 'confirm') $true)) { Fail (T 'cancelled') 130 }
    }

    if ($Z.Dry) { Section (T 'dry') } else { Section (T 'run') }
    if ($uninstall) {
        foreach ($p in $todo) {
            $failsBefore = $Z.Fails
            if ($p -eq 'autopilot-remote') { Stop-RemoteServer }
            foreach ($sc in (Get-Scope $p)) {
                if ($sc -eq 'managed') { Write-Host ('  ' + (TF 'managed_skip' $p)); continue }
                $ua = @('plugin', 'uninstall', "$p@$($Z.Market)") + @(Get-ScopeFlag $sc)
                if (-not $purge) { $ua += '--keep-data' }
                Invoke-Claude "$p ($sc)" $ua
            }
            if (($p -eq 'autopilot-remote') -and ($Z.Fails -eq $failsBefore)) { Remove-RemoteAutostart }
            if (($p -eq 'autopilot') -and ($Z.Fails -eq $failsBefore)) { Restore-StatusLine }
        }
    } else {
        if (Test-Market) {
            W ('  ' + (TF 'mkt_present' $Z.Market)) 'DarkGray'
            if ($hasUpdate) { Invoke-Claude (TF 'mkt_update' $Z.Market) @('plugin', 'marketplace', 'update', $Z.Market) }
        } else {
            Invoke-Claude (TF 'mkt_add' $Z.MarketSrc) @('plugin', 'marketplace', 'add', $Z.MarketSrc)
        }
        foreach ($p in $todo) {
            if (Test-Installed $p) {
                foreach ($sc in (Get-Scope $p)) {
                    if ($sc -eq 'managed') { Write-Host ('  ' + (TF 'managed_skip' $p)); continue }
                    Invoke-Claude "$p ($sc)" (@('plugin', 'update', "$p@$($Z.Market)") + @(Get-ScopeFlag $sc))
                }
            }
            else { Invoke-Claude $p @('plugin', 'install', "$p@$($Z.Market)") }
        }
    }

    # summary
    Section (T 'done_title')
    if ($Z.Dry) { Write-Host "  $(T 'done_dry')" }
    elseif ($Z.Fails -gt 0) { Bad (TF 'done_fail' $Z.Fails) '' }
    else { Good (T 'done_title') }
    if (-not $uninstall) {
        Section (T 'next_title')
        Write-Host "  1. $(T 'next_restart')"
        if ($hasUpdate) { Write-Host "     $(T 'update_note')" }
        $n = 2
        foreach ($p in $todo) {
            switch ($p) {
                'autopilot' {
                    Write-Host "  $n. $(T 'next_autopilot')"; $n++
                    Write-Host "  $n. $(T 'next_doctor')"; $n++
                }
                'autopilot-panel' { Write-Host "  $n. $(T 'next_panel')"; $n++ }
                'autopilot-remote' { Write-Host "  $n. $(T 'next_remote')"; $n++ }
                'fresh-web' { Write-Host "  $n. $(T 'next_web')"; $n++ }
                'arms' { Write-Host "  $n. $(T 'next_arms')"; $n++ }
                'wake' { Write-Host "  $n. $(T 'next_wake')"; $n++ }
            }
        }
        if ($todo -contains 'autopilot-remote') {
            Write-Host ''
            Write-Host "  $(TF 'phone' $Z.ApkUrl)"
            if ((-not $yes) -and (-not $Z.Dry) -and $isTty) {
                if (Confirm-Yes ('  ' + (T 'phone_open')) $false) { try { Start-Process $Z.ApkUrl } catch { } }
            }
        }
    } else {
        Write-Host ''
        Write-Host "  $(T 'removed_note')"
    }
    Write-Host ''
    if ($Z.Fails -gt 0) { $Z.Rc = 1 }
}

try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
try { Invoke-Installer $args } catch { if ($_.Exception.Message -ne 'INSTALLER_EXIT') { throw } }
# `exit` only when run as a script file; pasted or piped into a session it must not close the window.
if ($PSCommandPath) { exit $Z.Rc }
} @args
