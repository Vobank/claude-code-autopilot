#!/usr/bin/env bash
# Vobank Claude Code plugin family: interactive installer (macOS, Linux, Git Bash).
# Same behaviour as install.ps1. Only ever runs `claude plugin ...` (plus read-only version probes);
# needs no admin rights, never touches ~/.claude files and never downloads or runs remote code.
# Usage: bash install.sh [--yes] [--plugins a,b] [--dry-run] [--uninstall] [--lang en|ru|de|uk] [--help]
set -u

VERSION="1.0.0"
MARKET="vobank"
MARKET_SRC="Vobank/claude-code-autopilot"
APK_URL="https://github.com/Vobank/claude-code-autopilot/releases/latest"
CLAUDE_URL="https://docs.claude.com/en/docs/claude-code/setup"
ALL="autopilot autopilot-panel autopilot-remote fresh-web arms wake"
RECOMMENDED="autopilot autopilot-panel fresh-web"
PANEL_MIN="2.1.330"

# Exit codes: 0 ok, 1 a claude command failed, 2 bad usage, 3 Claude Code missing, 130 cancelled.
E_FAIL=1; E_USAGE=2; E_PRE=3; E_CANCEL=130

# ---------------------------------------------------------------- strings (en, ru, de, uk)
m_en() {
  case $1 in
    sub) echo "Installer for the Vobank Claude Code plugin family" ;;
    pre) echo "Checking your system" ;;
    claude_ok) echo "Claude Code %s" ;;
    claude_missing) echo "Claude Code was not found on PATH" ;;
    claude_fix) echo "Install it from $CLAUDE_URL and run this installer again" ;;
    claude_old) echo "Claude Code %s is older than %s (needed by autopilot-panel)" ;;
    claude_old_fix) echo "Update it with: claude update" ;;
    git_ok) echo "git %s" ;;
    git_missing) echo "git not found (autopilot uses it for the rollback point; fresh-web, arms and wake are fetched from GitHub)" ;;
    git_fix) echo "Install git: https://git-scm.com/downloads" ;;
    py_ok) echo "Python %s (needed by %s)" ;;
    py_missing) echo "Python 3.9+ not found (needed by %s)" ;;
    py_old) echo "Python %s is older than 3.9 (needed by %s)" ;;
    py_fix) echo "Install Python 3 from https://www.python.org/downloads/ (the plugins still install, but those features will not run)" ;;
    bash_ok) echo "bash found (the autopilot hooks need it)" ;;
    bash_missing) echo "bash not found (the autopilot hooks need it)" ;;
    bash_fix) echo "On Windows install Git for Windows: https://git-scm.com/download/win" ;;
    sbx_ok) echo "Windows Sandbox is available (a world for arms)" ;;
    sbx_no) echo "Windows Sandbox not found (not enabled, or not in this Windows edition)" ;;
    sbx_fix) echo "Optional: enable it yourself in Windows Features (needs admin and a restart; this installer never does it)" ;;
    ctr_ok) echo "container runtime: %s (a world for arms)" ;;
    ctr_no) echo "no docker or podman found (arms needs one for a Linux container world)" ;;
    ctr_fix) echo "Install Docker or Podman if you want a container world for arms" ;;
    preset_title) echo "Choose a preset" ;;
    preset_rec) echo "Recommended" ;;
    preset_rec_d) echo "autopilot + panel + fresh-web" ;;
    preset_all) echo "Everything" ;;
    preset_all_d) echo "all six plugins" ;;
    preset_custom) echo "Custom" ;;
    preset_custom_d) echo "pick plugins one by one" ;;
    list_title) echo "Choose plugins" ;;
    uninstall_title) echo "Choose plugins to remove" ;;
    hint_keys) echo "Up/Down move, Space toggle, Enter confirm, a all, r recommended, q quit" ;;
    hint_single) echo "Up/Down move, Enter choose, q quit" ;;
    hint_simple) echo "Type numbers to toggle (e.g. 1 3), a = all, r = recommended, Enter = continue, q = quit" ;;
    hint_simple_one) echo "Type a number and press Enter, q = quit" ;;
    legend) echo "* recommended    + already installed" ;;
    d_autopilot) echo "Autonomous mode: works non-stop until you switch it off" ;;
    d_autopilot-panel) echo "Live panel: step, readiness, limits, stop button" ;;
    d_autopilot-remote) echo "Phone app: watch the run, send instructions (PWA + APK)" ;;
    d_fresh-web) echo "Keyless web search and page reading (Python)" ;;
    d_arms) echo "Screenshots, mouse, keyboard in a sandbox (Windows)" ;;
    d_wake) echo "Turn your PC on from anywhere: Wake-on-LAN, Remote Desktop only via Tailscale (Windows)" ;;
    plan) echo "Plan" ;;
    v_install) echo "install" ;;
    v_update) echo "update (already installed)" ;;
    v_remove) echo "remove" ;;
    confirm) echo "Proceed? [Y/n] " ;;
    nothing) echo "Nothing selected, nothing to do." ;;
    mkt_present) echo "Marketplace '%s' is already added, skipping" ;;
    mkt_add) echo "Add marketplace %s" ;;
    mkt_update) echo "Refresh marketplace %s" ;;
    mkt_foreign) echo "Marketplace '%s' points at %s, not at GitHub Vobank/claude-code-autopilot; installing from there" ;;
    mkt_manual) echo "Switching means removing the marketplace, which UNINSTALLS all its plugins and DELETES their saved options and data. Only if you want that, run by hand:" ;;
    managed_skip) echo "%s is managed by your organisation, not touched" ;;
    purge_note) echo "and delete its saved data" ;;
    mkt_choose) echo "What should happen with that marketplace?" ;;
    mkt_keep) echo "Keep it" ;;
    mkt_keep_d) echo "install from the existing source" ;;
    mkt_cancel) echo "Cancel" ;;
    mkt_cancel_d) echo "change nothing" ;;
    list_fail) echo "Could not read the installed plugins ('claude plugin list --json' failed). Nothing was changed." ;;
    run) echo "Running" ;;
    dry) echo "Dry run: nothing is changed. Commands that would run:" ;;
    ok) echo "ok" ;;
    failed) echo "FAILED" ;;
    skipped_not_installed) echo "%s is not installed, skipped" ;;
    none_installed) echo "None of the Vobank plugins is installed, nothing to remove." ;;
    bad_plugin) echo "Unknown plugin '%s'. Valid: %s (or all, recommended)" ;;
    bad_lang) echo "Unknown language '%s'. Valid: en, ru, de, uk" ;;
    bad_opt) echo "Unknown option '%s' (see --help)" ;;
    need_plugins) echo "--yes with --uninstall needs --plugins a,b,c" ;;
    noninteractive) echo "No terminal to ask questions. Use --yes (optionally with --plugins a,b,c), see --help" ;;
    cancelled) echo "Cancelled, nothing was changed." ;;
    done_title) echo "Done" ;;
    done_dry) echo "Dry run finished, nothing was changed." ;;
    done_fail) echo "%s command(s) failed. Fix the cause above and run the installer again, or run the failed command by hand." ;;
    next_title) echo "Next steps" ;;
    next_restart) echo "Restart Claude Code first so it loads the new plugins, then run /autopilot:try (a check of what you installed, 2 minutes at most)." ;;
    next_autopilot) echo "In a project, say: enable autopilot   (it starts only on an explicit command)" ;;
    next_doctor) echo "Check the setup any time with: /autopilot:doctor   (add --family for the rest of the family)" ;;
    next_panel) echo "autopilot-panel: the live pane opens next to the chat after the restart." ;;
    next_remote) echo "autopilot-remote: pair the phone as described in remote/README.md" ;;
    next_web) echo "fresh-web: ask Claude to search the web, no API key is needed." ;;
    next_arms) echo "arms: see its guide (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md) to choose a world. Task mode (/autopilot:task) needs arms with Windows Sandbox (Windows Pro or Enterprise)." ;;
    next_wake) echo "wake: run /wake:setup to set up turning this PC on from anywhere (https://github.com/Vobank/vobank-wake)." ;;
    phone) echo "Phone app (Android APK, or any phone browser as a PWA): %s" ;;
    phone_open) echo "Open the phone-app download page in your browser? [y/N] " ;;
    removed_note) echo "Per-project files stay in .claude/autopilot/ (see Uninstall in docs/guide.md)." ;;
    autostart_off) echo "Removed the phone server's login autostart (autopilot-remote)." ;;
    autostart_would) echo "Would remove the phone server's login autostart (autopilot-remote)." ;;
    sl_restored) echo "Status line: your original line is back in %s (autopilot's was replaced)." ;;
    sl_removed) echo "Status line: autopilot's line removed from %s." ;;
    sl_would_restore) echo "Would put your original status line back in %s (autopilot's would be replaced)." ;;
    sl_would_remove) echo "Would remove autopilot's status line from %s." ;;
    sl_manual) echo "Could not check the status line in %s (no Python 3). If statusLine.command there runs autopilot-statusline.sh, restore it from %s if that file exists, otherwise delete the statusLine key (references/uninstall.md in the autopilot plugin). Leave any other command alone." ;;
    sl_bad) echo "%s is not valid JSON: the status line was not touched." ;;
    srv_stop) echo "Stopping the phone server (autopilot-remote --stop)." ;;
    update_note) echo "Updated plugins apply after a restart." ;;
    yes_chars) echo "yY" ;;
  esac
}
m_ru() {
  case $1 in
    sub) echo "Установщик семейства плагинов Vobank для Claude Code" ;;
    pre) echo "Проверка системы" ;;
    claude_ok) echo "Claude Code %s" ;;
    claude_missing) echo "Claude Code не найден в PATH" ;;
    claude_fix) echo "Установите его: $CLAUDE_URL и запустите установщик снова" ;;
    claude_old) echo "Claude Code %s старше %s (нужен для autopilot-panel)" ;;
    claude_old_fix) echo "Обновите: claude update" ;;
    git_ok) echo "git %s" ;;
    git_missing) echo "git не найден (autopilot делает с ним точку отката; fresh-web, arms и wake берутся с GitHub)" ;;
    git_fix) echo "Установите git: https://git-scm.com/downloads" ;;
    py_ok) echo "Python %s (нужен для %s)" ;;
    py_missing) echo "Python 3.9+ не найден (нужен для %s)" ;;
    py_old) echo "Python %s старше 3.9 (нужен для %s)" ;;
    py_fix) echo "Установите Python 3: https://www.python.org/downloads/ (плагины поставятся, но эти функции работать не будут)" ;;
    bash_ok) echo "bash найден (нужен хукам autopilot)" ;;
    bash_missing) echo "bash не найден (нужен хукам autopilot)" ;;
    bash_fix) echo "В Windows установите Git for Windows: https://git-scm.com/download/win" ;;
    sbx_ok) echo "Windows Sandbox доступна (мир для arms)" ;;
    sbx_no) echo "Windows Sandbox не найдена (не включена или нет в этой редакции Windows)" ;;
    sbx_fix) echo "По желанию включите её сами в «Компонентах Windows» (нужны права администратора и перезагрузка; установщик этого никогда не делает)" ;;
    ctr_ok) echo "среда контейнеров: %s (мир для arms)" ;;
    ctr_no) echo "docker и podman не найдены (arms нужен один из них для мира в контейнере Linux)" ;;
    ctr_fix) echo "Установите Docker или Podman, если нужен мир в контейнере для arms" ;;
    preset_title) echo "Выберите набор" ;;
    preset_rec) echo "Рекомендуемый" ;;
    preset_rec_d) echo "autopilot + panel + fresh-web" ;;
    preset_all) echo "Всё" ;;
    preset_all_d) echo "все шесть плагинов" ;;
    preset_custom) echo "Свой выбор" ;;
    preset_custom_d) echo "отметить плагины по одному" ;;
    list_title) echo "Выберите плагины" ;;
    uninstall_title) echo "Выберите плагины для удаления" ;;
    hint_keys) echo "Вверх/вниз - движение, Пробел - отметить, Enter - дальше, a - все, r - рекомендуемые, q - выход" ;;
    hint_single) echo "Вверх/вниз - движение, Enter - выбрать, q - выход" ;;
    hint_simple) echo "Введите номера для переключения (например 1 3), a - все, r - рекомендуемые, Enter - дальше, q - выход" ;;
    hint_simple_one) echo "Введите номер и нажмите Enter, q - выход" ;;
    legend) echo "* рекомендуется    + уже установлен" ;;
    d_autopilot) echo "Автономный режим: работает, пока вы его не выключите" ;;
    d_autopilot-panel) echo "Живая панель: шаг, готовность, лимиты, кнопка стоп" ;;
    d_autopilot-remote) echo "Приложение для телефона: следить и слать задачи (PWA + APK)" ;;
    d_fresh-web) echo "Поиск в вебе и чтение страниц без ключей (Python)" ;;
    d_arms) echo "Скриншоты, мышь и клавиатура в песочнице (Windows)" ;;
    d_wake) echo "Включайте ПК откуда угодно: Wake-on-LAN, Удалённый рабочий стол только через Tailscale (Windows)" ;;
    plan) echo "План" ;;
    v_install) echo "установить" ;;
    v_update) echo "обновить (уже установлен)" ;;
    v_remove) echo "удалить" ;;
    confirm) echo "Продолжить? [Y/n] " ;;
    nothing) echo "Ничего не выбрано, делать нечего." ;;
    mkt_present) echo "Маркетплейс '%s' уже добавлен, пропускаю" ;;
    mkt_add) echo "Добавить маркетплейс %s" ;;
    mkt_update) echo "Обновить маркетплейс %s" ;;
    mkt_foreign) echo "Маркетплейс '%s' указывает на %s, а не на GitHub Vobank/claude-code-autopilot; установка пойдёт оттуда" ;;
    mkt_manual) echo "Переход означает удаление маркетплейса: оно УДАЛЯЕТ все его плагины и их сохранённые настройки и данные. Только если это нужно, выполните вручную:" ;;
    managed_skip) echo "%s управляется вашей организацией, не затронут" ;;
    purge_note) echo "и удалить его сохранённые данные" ;;
    mkt_choose) echo "Что сделать с этим маркетплейсом?" ;;
    mkt_keep) echo "Оставить" ;;
    mkt_keep_d) echo "ставить из текущего источника" ;;
    mkt_cancel) echo "Отмена" ;;
    mkt_cancel_d) echo "ничего не менять" ;;
    list_fail) echo "Не удалось прочитать установленные плагины ('claude plugin list --json' завершилась с ошибкой). Ничего не изменено." ;;
    run) echo "Выполнение" ;;
    dry) echo "Пробный запуск: ничего не меняется. Команды, которые были бы выполнены:" ;;
    ok) echo "готово" ;;
    failed) echo "ОШИБКА" ;;
    skipped_not_installed) echo "%s не установлен, пропускаю" ;;
    none_installed) echo "Ни один плагин Vobank не установлен, удалять нечего." ;;
    bad_plugin) echo "Неизвестный плагин '%s'. Допустимо: %s (или all, recommended)" ;;
    bad_lang) echo "Неизвестный язык '%s'. Допустимо: en, ru, de, uk" ;;
    bad_opt) echo "Неизвестный параметр '%s' (см. --help)" ;;
    need_plugins) echo "--yes вместе с --uninstall требует --plugins a,b,c" ;;
    noninteractive) echo "Нет терминала для вопросов. Используйте --yes (и при желании --plugins a,b,c), см. --help" ;;
    cancelled) echo "Отменено, ничего не изменено." ;;
    done_title) echo "Готово" ;;
    done_dry) echo "Пробный запуск завершён, ничего не изменено." ;;
    done_fail) echo "Команд с ошибкой: %s. Устраните причину выше и запустите установщик снова или выполните команду вручную." ;;
    next_title) echo "Что дальше" ;;
    next_restart) echo "Сначала перезапустите Claude Code, чтобы он загрузил новые плагины, затем выполните /autopilot:try (проверка установленного, не дольше 2 минут)." ;;
    next_autopilot) echo "В проекте скажите: включи автопилот   (он стартует только по явной команде)" ;;
    next_doctor) echo "Проверка установки в любой момент: /autopilot:doctor   (с --family - всё семейство)" ;;
    next_panel) echo "autopilot-panel: живая панель появится рядом с чатом после перезапуска." ;;
    next_remote) echo "autopilot-remote: свяжите телефон, как описано в remote/README.md" ;;
    next_web) echo "fresh-web: попросите Claude поискать в вебе, ключ API не нужен." ;;
    next_arms) echo "arms: выбор мира - в руководстве (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Режим заданий (/autopilot:task) требует arms с Windows Sandbox (Windows Pro или Enterprise)." ;;
    next_wake) echo "wake: выполните /wake:setup, чтобы настроить включение этого ПК откуда угодно (https://github.com/Vobank/vobank-wake)." ;;
    phone) echo "Приложение для телефона (Android APK или любой браузер как PWA): %s" ;;
    phone_open) echo "Открыть страницу загрузки приложения в браузере? [y/N] " ;;
    removed_note) echo "Файлы проектов остаются в .claude/autopilot/ (см. раздел «Удаление» в docs/guide.ru.md)." ;;
    autostart_off) echo "Автозапуск сервера для телефона при входе (autopilot-remote) удалён." ;;
    autostart_would) echo "Был бы удалён автозапуск сервера для телефона при входе (autopilot-remote)." ;;
    sl_restored) echo "Строка состояния: ваша прежняя строка возвращена в %s (строка автопилота заменена)." ;;
    sl_removed) echo "Строка состояния: строка автопилота удалена из %s." ;;
    sl_would_restore) echo "Ваша прежняя строка состояния была бы возвращена в %s (строка автопилота заменена)." ;;
    sl_would_remove) echo "Строка состояния автопилота была бы удалена из %s." ;;
    sl_manual) echo "Не удалось проверить строку состояния в %s (нет Python 3). Если statusLine.command там запускает autopilot-statusline.sh, верните её из %s, если этот файл есть, иначе удалите ключ statusLine (references/uninstall.md в плагине autopilot). Любую другую команду не трогайте." ;;
    sl_bad) echo "%s не является корректным JSON: строка состояния не тронута." ;;
    srv_stop) echo "Останавливаю сервер для телефона (autopilot-remote --stop)." ;;
    update_note) echo "Обновлённые плагины заработают после перезапуска." ;;
    yes_chars) echo "yYдД" ;;
  esac
}
m_de() {
  case $1 in
    sub) echo "Installer für die Vobank-Plugin-Familie für Claude Code" ;;
    pre) echo "Systemprüfung" ;;
    claude_ok) echo "Claude Code %s" ;;
    claude_missing) echo "Claude Code wurde im PATH nicht gefunden" ;;
    claude_fix) echo "Installiere es von $CLAUDE_URL und starte den Installer erneut" ;;
    claude_old) echo "Claude Code %s ist älter als %s (nötig für autopilot-panel)" ;;
    claude_old_fix) echo "Aktualisiere mit: claude update" ;;
    git_ok) echo "git %s" ;;
    git_missing) echo "git nicht gefunden (autopilot nutzt es für den Rücksetzpunkt; fresh-web, arms und wake kommen von GitHub)" ;;
    git_fix) echo "git installieren: https://git-scm.com/downloads" ;;
    py_ok) echo "Python %s (nötig für %s)" ;;
    py_missing) echo "Python 3.9+ nicht gefunden (nötig für %s)" ;;
    py_old) echo "Python %s ist älter als 3.9 (nötig für %s)" ;;
    py_fix) echo "Installiere Python 3: https://www.python.org/downloads/ (die Plugins werden trotzdem installiert, doch diese Funktionen laufen nicht)" ;;
    bash_ok) echo "bash gefunden (die autopilot-Hooks brauchen es)" ;;
    bash_missing) echo "bash nicht gefunden (die autopilot-Hooks brauchen es)" ;;
    bash_fix) echo "Unter Windows Git for Windows installieren: https://git-scm.com/download/win" ;;
    sbx_ok) echo "Windows Sandbox ist verfügbar (eine Welt für arms)" ;;
    sbx_no) echo "Windows Sandbox nicht gefunden (nicht aktiviert oder nicht in dieser Windows-Edition)" ;;
    sbx_fix) echo "Optional: selbst unter Windows-Features aktivieren (Admin und Neustart nötig; der Installer tut das nie)" ;;
    ctr_ok) echo "Container-Runtime: %s (eine Welt für arms)" ;;
    ctr_no) echo "weder docker noch podman gefunden (arms braucht eines für eine Linux-Container-Welt)" ;;
    ctr_fix) echo "Installiere Docker oder Podman, wenn du eine Container-Welt für arms willst" ;;
    preset_title) echo "Voreinstellung wählen" ;;
    preset_rec) echo "Empfohlen" ;;
    preset_rec_d) echo "autopilot + panel + fresh-web" ;;
    preset_all) echo "Alles" ;;
    preset_all_d) echo "alle sechs Plugins" ;;
    preset_custom) echo "Eigene Auswahl" ;;
    preset_custom_d) echo "Plugins einzeln wählen" ;;
    list_title) echo "Plugins wählen" ;;
    uninstall_title) echo "Plugins zum Entfernen wählen" ;;
    hint_keys) echo "Auf/Ab bewegen, Leertaste umschalten, Enter weiter, a alle, r empfohlen, q Ende" ;;
    hint_single) echo "Auf/Ab bewegen, Enter wählen, q Ende" ;;
    hint_simple) echo "Nummern zum Umschalten eingeben (z. B. 1 3), a = alle, r = empfohlen, Enter = weiter, q = Ende" ;;
    hint_simple_one) echo "Nummer eingeben und Enter drücken, q = Ende" ;;
    legend) echo "* empfohlen    + bereits installiert" ;;
    d_autopilot) echo "Autonomer Modus: arbeitet, bis du ihn abschaltest" ;;
    d_autopilot-panel) echo "Live-Panel: Schritt, Fortschritt, Limits, Stop-Knopf" ;;
    d_autopilot-remote) echo "Handy-App: Lauf beobachten, Anweisungen senden (PWA + APK)" ;;
    d_fresh-web) echo "Websuche und Seiten lesen ohne API-Schlüssel (Python)" ;;
    d_arms) echo "Screenshots, Maus, Tastatur in einer Sandbox (Windows)" ;;
    d_wake) echo "Schalte deinen PC von überall ein: Wake-on-LAN, Remotedesktop nur über Tailscale (Windows)" ;;
    plan) echo "Plan" ;;
    v_install) echo "installieren" ;;
    v_update) echo "aktualisieren (schon installiert)" ;;
    v_remove) echo "entfernen" ;;
    confirm) echo "Fortfahren? [J/n] " ;;
    nothing) echo "Nichts ausgewählt, nichts zu tun." ;;
    mkt_present) echo "Marketplace '%s' ist schon hinzugefügt, überspringe" ;;
    mkt_add) echo "Marketplace %s hinzufügen" ;;
    mkt_update) echo "Marketplace %s aktualisieren" ;;
    mkt_foreign) echo "Marketplace '%s' zeigt auf %s, nicht auf GitHub Vobank/claude-code-autopilot; es wird von dort installiert" ;;
    mkt_manual) echo "Ein Wechsel heißt, den Marketplace zu entfernen: das DEINSTALLIERT alle seine Plugins und LÖSCHT deren gespeicherte Optionen und Daten. Nur wenn du das willst, führe von Hand aus:" ;;
    managed_skip) echo "%s wird von deiner Organisation verwaltet, nicht angefasst" ;;
    purge_note) echo "und seine gespeicherten Daten löschen" ;;
    mkt_choose) echo "Was soll mit diesem Marketplace geschehen?" ;;
    mkt_keep) echo "Behalten" ;;
    mkt_keep_d) echo "aus der vorhandenen Quelle installieren" ;;
    mkt_cancel) echo "Abbrechen" ;;
    mkt_cancel_d) echo "nichts ändern" ;;
    list_fail) echo "Installierte Plugins konnten nicht gelesen werden ('claude plugin list --json' schlug fehl). Nichts wurde geändert." ;;
    run) echo "Ausführung" ;;
    dry) echo "Probelauf: nichts wird geändert. Diese Befehle würden laufen:" ;;
    ok) echo "ok" ;;
    failed) echo "FEHLER" ;;
    skipped_not_installed) echo "%s ist nicht installiert, übersprungen" ;;
    none_installed) echo "Kein Vobank-Plugin ist installiert, nichts zu entfernen." ;;
    bad_plugin) echo "Unbekanntes Plugin '%s'. Gültig: %s (oder all, recommended)" ;;
    bad_lang) echo "Unbekannte Sprache '%s'. Gültig: en, ru, de, uk" ;;
    bad_opt) echo "Unbekannte Option '%s' (siehe --help)" ;;
    need_plugins) echo "--yes mit --uninstall braucht --plugins a,b,c" ;;
    noninteractive) echo "Kein Terminal für Fragen. Nutze --yes (optional mit --plugins a,b,c), siehe --help" ;;
    cancelled) echo "Abgebrochen, nichts wurde geändert." ;;
    done_title) echo "Fertig" ;;
    done_dry) echo "Probelauf beendet, nichts wurde geändert." ;;
    done_fail) echo "%s Befehl(e) fehlgeschlagen. Behebe die Ursache oben und starte den Installer erneut oder führe den Befehl von Hand aus." ;;
    next_title) echo "Nächste Schritte" ;;
    next_restart) echo "Starte zuerst Claude Code neu, damit es die neuen Plugins lädt, und führe dann /autopilot:try aus (prüft, was du installiert hast, höchstens 2 Minuten)." ;;
    next_autopilot) echo "Sage in einem Projekt: enable autopilot   (startet nur auf ausdrücklichen Befehl)" ;;
    next_doctor) echo "Prüfe die Einrichtung jederzeit mit: /autopilot:doctor   (mit --family die ganze Familie)" ;;
    next_panel) echo "autopilot-panel: das Live-Panel erscheint nach dem Neustart neben dem Chat." ;;
    next_remote) echo "autopilot-remote: koppele das Handy wie in remote/README.md beschrieben" ;;
    next_web) echo "fresh-web: bitte Claude, im Web zu suchen, ein API-Schlüssel ist nicht nötig." ;;
    next_arms) echo "arms: eine Welt wählst du laut Anleitung (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Der Aufgabenmodus (/autopilot:task) braucht arms mit Windows Sandbox (Windows Pro oder Enterprise)." ;;
    next_wake) echo "wake: führe /wake:setup aus, um das Einschalten dieses PCs von überall einzurichten (https://github.com/Vobank/vobank-wake)." ;;
    phone) echo "Handy-App (Android-APK oder jeder Handy-Browser als PWA): %s" ;;
    phone_open) echo "Download-Seite der Handy-App im Browser öffnen? [j/N] " ;;
    removed_note) echo "Projektdateien bleiben in .claude/autopilot/ (siehe Abschnitt Uninstall in docs/guide.md)." ;;
    autostart_off) echo "Autostart des Telefon-Servers beim Anmelden (autopilot-remote) entfernt." ;;
    autostart_would) echo "Würde den Autostart des Telefon-Servers beim Anmelden (autopilot-remote) entfernen." ;;
    sl_restored) echo "Statuszeile: Ihre ursprüngliche Zeile ist in %s wieder da (die von Autopilot wurde ersetzt)." ;;
    sl_removed) echo "Statuszeile: Zeile von Autopilot aus %s entfernt." ;;
    sl_would_restore) echo "Würde Ihre ursprüngliche Statuszeile in %s wiederherstellen (die von Autopilot würde ersetzt)." ;;
    sl_would_remove) echo "Würde die Statuszeile von Autopilot aus %s entfernen." ;;
    sl_manual) echo "Die Statuszeile in %s konnte nicht geprüft werden (kein Python 3). Wenn statusLine.command dort autopilot-statusline.sh startet, stellen Sie sie aus %s wieder her, falls diese Datei existiert, sonst löschen Sie den Schlüssel statusLine (references/uninstall.md im Plugin autopilot). Jeden anderen Befehl lassen Sie unberührt." ;;
    sl_bad) echo "%s ist kein gültiges JSON: die Statuszeile blieb unberührt." ;;
    srv_stop) echo "Telefon-Server wird gestoppt (autopilot-remote --stop)." ;;
    update_note) echo "Aktualisierte Plugins gelten nach einem Neustart." ;;
    yes_chars) echo "yYjJ" ;;
  esac
}
m_uk() {
  case $1 in
    sub) echo "Інсталятор родини плагінів Vobank для Claude Code" ;;
    pre) echo "Перевірка системи" ;;
    claude_ok) echo "Claude Code %s" ;;
    claude_missing) echo "Claude Code не знайдено в PATH" ;;
    claude_fix) echo "Встановіть його: $CLAUDE_URL і запустіть інсталятор знову" ;;
    claude_old) echo "Claude Code %s старіший за %s (потрібен для autopilot-panel)" ;;
    claude_old_fix) echo "Оновіть: claude update" ;;
    git_ok) echo "git %s" ;;
    git_missing) echo "git не знайдено (autopilot робить із ним точку відкату; fresh-web, arms і wake беруться з GitHub)" ;;
    git_fix) echo "Встановіть git: https://git-scm.com/downloads" ;;
    py_ok) echo "Python %s (потрібен для %s)" ;;
    py_missing) echo "Python 3.9+ не знайдено (потрібен для %s)" ;;
    py_old) echo "Python %s старіший за 3.9 (потрібен для %s)" ;;
    py_fix) echo "Встановіть Python 3: https://www.python.org/downloads/ (плагіни встановляться, але ці функції не працюватимуть)" ;;
    bash_ok) echo "bash знайдено (потрібен хукам autopilot)" ;;
    bash_missing) echo "bash не знайдено (потрібен хукам autopilot)" ;;
    bash_fix) echo "У Windows встановіть Git for Windows: https://git-scm.com/download/win" ;;
    sbx_ok) echo "Windows Sandbox доступна (світ для arms)" ;;
    sbx_no) echo "Windows Sandbox не знайдено (не ввімкнено або немає в цій редакції Windows)" ;;
    sbx_fix) echo "За бажанням увімкніть її самі в «Компонентах Windows» (потрібні права адміністратора й перезавантаження; інсталятор цього ніколи не робить)" ;;
    ctr_ok) echo "середовище контейнерів: %s (світ для arms)" ;;
    ctr_no) echo "docker і podman не знайдено (arms потрібен один із них для світу в контейнері Linux)" ;;
    ctr_fix) echo "Встановіть Docker або Podman, якщо потрібен світ у контейнері для arms" ;;
    preset_title) echo "Виберіть набір" ;;
    preset_rec) echo "Рекомендований" ;;
    preset_rec_d) echo "autopilot + panel + fresh-web" ;;
    preset_all) echo "Усе" ;;
    preset_all_d) echo "усі шість плагінів" ;;
    preset_custom) echo "Свій вибір" ;;
    preset_custom_d) echo "позначити плагіни по одному" ;;
    list_title) echo "Виберіть плагіни" ;;
    uninstall_title) echo "Виберіть плагіни для видалення" ;;
    hint_keys) echo "Вгору/вниз - рух, Пробіл - позначити, Enter - далі, a - усі, r - рекомендовані, q - вихід" ;;
    hint_single) echo "Вгору/вниз - рух, Enter - вибрати, q - вихід" ;;
    hint_simple) echo "Введіть номери для перемикання (наприклад 1 3), a - усі, r - рекомендовані, Enter - далі, q - вихід" ;;
    hint_simple_one) echo "Введіть номер і натисніть Enter, q - вихід" ;;
    legend) echo "* рекомендований    + уже встановлений" ;;
    d_autopilot) echo "Автономний режим: працює, доки ви його не вимкнете" ;;
    d_autopilot-panel) echo "Жива панель: крок, готовність, ліміти, кнопка стоп" ;;
    d_autopilot-remote) echo "Застосунок для телефона: стежити й надсилати завдання (PWA + APK)" ;;
    d_fresh-web) echo "Пошук у вебі й читання сторінок без ключів (Python)" ;;
    d_arms) echo "Знімки екрана, миша й клавіатура в пісочниці (Windows)" ;;
    d_wake) echo "Вмикайте ПК звідки завгодно: Wake-on-LAN, Віддалений робочий стіл лише через Tailscale (Windows)" ;;
    plan) echo "План" ;;
    v_install) echo "встановити" ;;
    v_update) echo "оновити (уже встановлений)" ;;
    v_remove) echo "видалити" ;;
    confirm) echo "Продовжити? [Y/n] " ;;
    nothing) echo "Нічого не вибрано, нема чого робити." ;;
    mkt_present) echo "Маркетплейс '%s' уже додано, пропускаю" ;;
    mkt_add) echo "Додати маркетплейс %s" ;;
    mkt_update) echo "Оновити маркетплейс %s" ;;
    mkt_foreign) echo "Маркетплейс '%s' вказує на %s, а не на GitHub Vobank/claude-code-autopilot; встановлення піде звідти" ;;
    mkt_manual) echo "Перехід означає видалення маркетплейсу: воно ВИДАЛЯЄ всі його плагіни та їхні збережені налаштування й дані. Лише якщо це потрібно, виконайте вручну:" ;;
    managed_skip) echo "%s під керуванням вашої організації, не зачеплено" ;;
    purge_note) echo "і видалити його збережені дані" ;;
    mkt_choose) echo "Що зробити з цим маркетплейсом?" ;;
    mkt_keep) echo "Залишити" ;;
    mkt_keep_d) echo "встановлювати з поточного джерела" ;;
    mkt_cancel) echo "Скасувати" ;;
    mkt_cancel_d) echo "нічого не змінювати" ;;
    list_fail) echo "Не вдалося прочитати встановлені плагіни ('claude plugin list --json' завершилася з помилкою). Нічого не змінено." ;;
    run) echo "Виконання" ;;
    dry) echo "Пробний запуск: нічого не змінюється. Команди, які було б виконано:" ;;
    ok) echo "готово" ;;
    failed) echo "ПОМИЛКА" ;;
    skipped_not_installed) echo "%s не встановлено, пропускаю" ;;
    none_installed) echo "Жодного плагіна Vobank не встановлено, нема чого видаляти." ;;
    bad_plugin) echo "Невідомий плагін '%s'. Допустимо: %s (або all, recommended)" ;;
    bad_lang) echo "Невідома мова '%s'. Допустимо: en, ru, de, uk" ;;
    bad_opt) echo "Невідомий параметр '%s' (див. --help)" ;;
    need_plugins) echo "--yes разом з --uninstall вимагає --plugins a,b,c" ;;
    noninteractive) echo "Немає термінала для запитань. Використайте --yes (і за бажанням --plugins a,b,c), див. --help" ;;
    cancelled) echo "Скасовано, нічого не змінено." ;;
    done_title) echo "Готово" ;;
    done_dry) echo "Пробний запуск завершено, нічого не змінено." ;;
    done_fail) echo "Команд із помилкою: %s. Усуньте причину вище й запустіть інсталятор знову або виконайте команду вручну." ;;
    next_title) echo "Що далі" ;;
    next_restart) echo "Спочатку перезапустіть Claude Code, щоб він завантажив нові плагіни, потім виконайте /autopilot:try (перевірка встановленого, не довше 2 хвилин)." ;;
    next_autopilot) echo "У проєкті скажіть: enable autopilot   (він запускається лише за явною командою)" ;;
    next_doctor) echo "Перевірка встановлення будь-коли: /autopilot:doctor   (з --family - уся родина)" ;;
    next_panel) echo "autopilot-panel: жива панель з'явиться поруч із чатом після перезапуску." ;;
    next_remote) echo "autopilot-remote: з'єднайте телефон, як описано в remote/README.md" ;;
    next_web) echo "fresh-web: попросіть Claude пошукати у вебі, ключ API не потрібен." ;;
    next_arms) echo "arms: вибір світу - у посібнику (https://github.com/Vobank/claude-arms/blob/main/docs/guide.md). Режим завдань (/autopilot:task) потребує arms з Windows Sandbox (Windows Pro або Enterprise)." ;;
    next_wake) echo "wake: виконайте /wake:setup, щоб налаштувати вмикання цього ПК звідки завгодно (https://github.com/Vobank/vobank-wake)." ;;
    phone) echo "Застосунок для телефона (Android APK або будь-який браузер як PWA): %s" ;;
    phone_open) echo "Відкрити сторінку завантаження застосунку в браузері? [y/N] " ;;
    removed_note) echo "Файли проєктів залишаються в .claude/autopilot/ (див. розділ Uninstall у docs/guide.md)." ;;
    autostart_off) echo "Автозапуск сервера для телефона під час входу (autopilot-remote) видалено." ;;
    autostart_would) echo "Було б видалено автозапуск сервера для телефона під час входу (autopilot-remote)." ;;
    sl_restored) echo "Рядок стану: ваш попередній рядок повернуто в %s (рядок автопілота замінено)." ;;
    sl_removed) echo "Рядок стану: рядок автопілота видалено з %s." ;;
    sl_would_restore) echo "Ваш попередній рядок стану було б повернуто в %s (рядок автопілота замінено)." ;;
    sl_would_remove) echo "Рядок стану автопілота було б видалено з %s." ;;
    sl_manual) echo "Не вдалося перевірити рядок стану в %s (немає Python 3). Якщо statusLine.command там запускає autopilot-statusline.sh, поверніть його з %s, якщо цей файл є, інакше видаліть ключ statusLine (references/uninstall.md у плагіні autopilot). Будь-яку іншу команду не чіпайте." ;;
    sl_bad) echo "%s не є коректним JSON: рядок стану не чіпали." ;;
    srv_stop) echo "Зупиняю сервер для телефона (autopilot-remote --stop)." ;;
    update_note) echo "Оновлені плагіни запрацюють після перезапуску." ;;
    yes_chars) echo "yY" ;;
  esac
}
LANG_ID="en"
t() { local v; v="$("m_$LANG_ID" "$1")"; [ -n "$v" ] || v="$(m_en "$1")"; printf '%s' "$v"; }
tf() { local k="$1"; shift; # shellcheck disable=SC2059
  printf "$(t "$k")" "$@"; }

# ---------------------------------------------------------------- options
PURGE=0; YES=0; DRY=0; UNINSTALL=0; SIMPLE=0; NOCOLOR=0; HELP=0
PLUGINS_ARG=""; LANG_ARG=""

usage() {
  cat <<EOF
Vobank Claude Code plugin installer $VERSION

Usage: install.sh [options]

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
EOF
}

die() { printf '%s\n' "$1" >&2; exit "$2"; }

while [ $# -gt 0 ]; do
  case $1 in
    --yes|-y) YES=1 ;;
    --dry-run) DRY=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --simple) SIMPLE=1 ;;
    --purge) PURGE=1 ;;
    --no-color) NOCOLOR=1 ;;
    --help|-h) HELP=1 ;;
    --plugins) [ $# -ge 2 ] || die "--plugins needs a value" $E_USAGE; PLUGINS_ARG="$2"; shift ;;
    --plugins=*) PLUGINS_ARG="${1#*=}" ;;
    --lang) [ $# -ge 2 ] || die "--lang needs a value" $E_USAGE; LANG_ARG="$2"; shift ;;
    --lang=*) LANG_ARG="${1#*=}" ;;
    *) UNKNOWN_OPT="$1"; break ;;
  esac
  shift
done

# ---------------------------------------------------------------- language
detect_lang() {
  local raw="" v
  for v in "${LC_ALL:-}" "${LC_MESSAGES:-}" "${LANG:-}" "${LANGUAGE:-}"; do
    [ -n "$v" ] && { raw="$v"; break; }
  done
  if [ -z "$raw" ]; then
    case "$(uname -s 2>/dev/null)" in
      MINGW*|MSYS*|CYGWIN*)
        raw="$(powershell.exe -NoProfile -Command '(Get-UICulture).TwoLetterISOLanguageName' 2>/dev/null | tr -d '\r\n')" ;;
    esac
  fi
  raw="$(printf '%s' "$raw" | tr 'A-Z' 'a-z')"
  case "$raw" in ru*) echo ru ;; de*) echo de ;; uk*) echo uk ;; *) echo en ;; esac
}
if [ -n "$LANG_ARG" ]; then
  case "$(printf '%s' "$LANG_ARG" | tr 'A-Z' 'a-z')" in
    en|ru|de|uk) LANG_ID="$(printf '%s' "$LANG_ARG" | tr 'A-Z' 'a-z')" ;;
    *) die "$(tf bad_lang "$LANG_ARG")" $E_USAGE ;;
  esac
else
  LANG_ID="$(detect_lang)"
fi

# Truncating a description by characters is safe in ASCII (English) or a UTF-8 locale; otherwise skip it.
TRUNC_OK=0
if [ "$LANG_ID" = en ] || locale charmap 2>/dev/null | grep -qi 'utf-8'; then TRUNC_OK=1; fi

# ---------------------------------------------------------------- colour and glyphs
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ] && [ "$NOCOLOR" = 0 ]; then
  COLOR=1
  C_B=$'\033[1m'; C_D=$'\033[2m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_C=$'\033[36m'; C_0=$'\033[0m'
  G_OK="✓"; G_WARN="!"; G_BAD="✗"
else
  COLOR=0; C_B=""; C_D=""; C_G=""; C_Y=""; C_R=""; C_C=""; C_0=""
  G_OK="OK"; G_WARN="!!"; G_BAD="XX"
fi

[ "$HELP" = 1 ] && { usage; exit 0; }
[ -n "${UNKNOWN_OPT:-}" ] && die "$(tf bad_opt "$UNKNOWN_OPT")" $E_USAGE

# ---------------------------------------------------------------- plugin list validation
SELECTED=""
if [ -n "$PLUGINS_ARG" ]; then
  want=""
  set -f
  for p in $(printf '%s' "$PLUGINS_ARG" | tr ',;' '  '); do
    p="${p%@$MARKET}"
    case "$p" in
      all|everything) want="$want $ALL" ;;
      recommended) want="$want $RECOMMENDED" ;;
      autopilot|autopilot-panel|autopilot-remote|fresh-web|arms|wake) want="$want $p" ;;
      *) die "$(tf bad_plugin "$p" "${ALL// /, }")" $E_USAGE ;;
    esac
  done
  set +f
  for p in $ALL; do case " $want " in *" $p "*) SELECTED="$SELECTED $p" ;; esac; done
  SELECTED="${SELECTED# }"
  [ -n "$SELECTED" ] || die "$(tf bad_plugin "" "${ALL// /, }")" $E_USAGE
fi
[ "$UNINSTALL" = 1 ] && [ "$YES" = 1 ] && [ -z "$SELECTED" ] && die "$(t need_plugins)" $E_USAGE

IS_TTY=0; [ -t 0 ] && [ -t 1 ] && IS_TTY=1
KEYS=0; [ "$IS_TTY" = 1 ] && [ "$SIMPLE" = 0 ] && [ "${TERM:-}" != "dumb" ] && KEYS=1
if [ "$YES" = 0 ] && [ ! -t 0 ] && [ "$SIMPLE" = 0 ]; then die "$(t noninteractive)" $E_USAGE; fi

IS_WIN=0
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) IS_WIN=1 ;; esac

# ---------------------------------------------------------------- output helpers
hr() { printf '%s\n' "${C_D}----------------------------------------------------------${C_0}"; }
section() { printf '\n%s%s%s\n' "${C_B}" "$1" "${C_0}"; }
good() { printf '  %s%s%s %s\n' "${C_G}" "$G_OK" "${C_0}" "$1"; }
warn() { printf '  %s%s%s %s\n' "${C_Y}" "$G_WARN" "${C_0}" "$1"; [ -n "${2:-}" ] && printf '     %s%s%s\n' "${C_D}" "$2" "${C_0}"; return 0; }
bad()  { printf '  %s%s%s %s\n' "${C_R}" "$G_BAD" "${C_0}" "$1"; [ -n "${2:-}" ] && printf '     %s%s%s\n' "${C_D}" "$2" "${C_0}"; return 0; }

header() {
  local sub; sub="$(t sub)"
  if [ "$COLOR" = 1 ]; then
    printf '\n  %s╭─────────────────────────────────────────────────╮%s\n' "$C_C" "$C_0"
    printf '  %s│%s  %sVobank · Claude Code plugins%s            %sv%s%s  %s│%s\n' "$C_C" "$C_0" "$C_B" "$C_0" "$C_D" "$VERSION" "$C_0" "$C_C" "$C_0"
    printf '  %s╰─────────────────────────────────────────────────╯%s\n' "$C_C" "$C_0"
    printf '  %s%s%s\n' "$C_D" "$sub" "$C_0"
  else
    printf '\n== Vobank Claude Code plugins, installer v%s ==\n%s\n' "$VERSION" "$sub"
  fi
}

# ---------------------------------------------------------------- preflight
vnum() { printf '%s' "$1" | awk -F. '{printf "%d%03d%03d", $1, $2, $3}'; }

PREFLIGHT_BLOCK=0
CLAUDE_VER=""
check_claude() {
  if ! command -v claude >/dev/null 2>&1; then
    bad "$(t claude_missing)" "$(t claude_fix)"; return 1
  fi
  CLAUDE_VER="$(claude --version 2>/dev/null </dev/null | head -n 1 | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)"
  good "$(tf claude_ok "${CLAUDE_VER:-?}")"
  return 0
}

find_python() { # sets PY_VER (major.minor) or ""
  PY_VER=""
  local c a v
  for c in python3 python py; do
    command -v "$c" >/dev/null 2>&1 || continue
    a=""; [ "$c" = py ] && a="-3"
    # shellcheck disable=SC2086
    v="$("$c" $a -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null | tr -d '\r')"
    case "$v" in [0-9]*.[0-9]*) PY_VER="$v"; return 0 ;; esac
  done
  return 1
}

preflight_selected() { # $1 = selected plugins
  local sel="$1" need_py="" p
  for p in $sel; do case $p in autopilot-remote|fresh-web|arms) need_py="$need_py $p" ;; esac; done
  need_py="${need_py# }"; need_py="${need_py// /, }"
  case " $sel " in *" autopilot-panel "*)
    if [ -n "$CLAUDE_VER" ] && [ "$(vnum "$CLAUDE_VER")" -lt "$(vnum "$PANEL_MIN")" ]; then
      warn "$(tf claude_old "$CLAUDE_VER" "$PANEL_MIN")" "$(t claude_old_fix)"
    fi ;; esac
  if command -v git >/dev/null 2>&1; then
    good "$(tf git_ok "$(git --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n 1)")"
  else
    warn "$(t git_missing)" "$(t git_fix)"
  fi
  case " $sel " in *" autopilot "*)
    if command -v bash >/dev/null 2>&1; then good "$(t bash_ok)"; else warn "$(t bash_missing)" "$(t bash_fix)"; fi ;; esac
  if [ -n "$need_py" ]; then
    if find_python; then
      if [ "$(vnum "$PY_VER.0")" -ge "$(vnum 3.9.0)" ]; then good "$(tf py_ok "$PY_VER" "$need_py")"
      else warn "$(tf py_old "$PY_VER" "$need_py")" "$(t py_fix)"; fi
    else
      warn "$(tf py_missing "$need_py")" "$(t py_fix)"
    fi
  fi
  case " $sel " in *" arms "*)
    if [ "$IS_WIN" = 1 ]; then
      local root="${SYSTEMROOT:-${WINDIR:-C:/Windows}}"
      if command -v cygpath >/dev/null 2>&1; then root="$(cygpath -u "$root" 2>/dev/null || echo "$root")"; fi
      if [ -f "$root/System32/WindowsSandbox.exe" ]; then good "$(t sbx_ok)"; else warn "$(t sbx_no)" "$(t sbx_fix)"; fi
    else
      local rt=""
      command -v docker >/dev/null 2>&1 && rt="docker"
      [ -z "$rt" ] && command -v podman >/dev/null 2>&1 && rt="podman"
      if [ -n "$rt" ]; then good "$(tf ctr_ok "$rt")"; else warn "$(t ctr_no)" "$(t ctr_fix)"; fi
    fi ;; esac
  return 0
}

# ---------------------------------------------------------------- installed state (read-only queries)
LIST_JSON=""; MKT_JSON=""
refresh_state() {
  LIST_JSON="$(claude plugin list --json 2>/dev/null </dev/null)" || return 1
  MKT_JSON="$(claude plugin marketplace list --json 2>/dev/null </dev/null)" || MKT_JSON=""
}
is_installed() { printf '%s' "$LIST_JSON" | grep -Eq "\"id\"[[:space:]]*:[[:space:]]*\"$1@$MARKET\""; }
# scope of an installed plugin: user if installed there, else the first one listed
installed_scope() {
  local sc
  sc="$(printf '%s' "$LIST_JSON" | tr -d '\n\r' | awk '{ gsub(/"id"/, "\n&"); print }' \
    | grep -E "^\"id\"[[:space:]]*:[[:space:]]*\"$1@$MARKET\"" \
    | sed -n 's/.*"scope"[[:space:]]*:[[:space:]]*"\([a-z]*\)".*/\1/p')"
  printf '%s\n' "$sc" | awk 'NF && !seen[$0]++'
}
# --scope argument for one scope (user is the default and needs none)
scope_flag() { case "$1" in project|local) echo "--scope $1" ;; esac; }
# the scopes a plugin is installed in (a plugin may be in several), one per line
plugin_scopes() { local l; l="$(installed_scope "$1")"; [ -n "$l" ] && printf '%s' "$l" || echo user; }
scope_note() { local l; l="$(scopes_label "$1")"; [ "$l" = user ] || printf ' [%s]' "$l"; }
scopes_label() { plugin_scopes "$1" | tr '\n' ',' | sed 's/,$//; s/,/, /g'; }

# Does the existing marketplace point somewhere other than GitHub Vobank/claude-code-autopilot?
MKT_FOREIGN=0; MKT_DESC=""
mkt_check() {
  local entry k key="" norm want
  entry="$(printf '%s' "$MKT_JSON" | tr -d '\n\r' | grep -o '{[^{}]*}' | grep -E "\"name\"[[:space:]]*:[[:space:]]*\"$MARKET\"" | head -n 1)"
  [ -n "$entry" ] || return 0
  for k in repo url path installLocation; do
    MKT_DESC="$(printf '%s' "$entry" | sed -n 's/.*"'"$k"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    [ -n "$MKT_DESC" ] && { key="$k"; break; }
  done
  # no source information at all: cannot tell, so no warning
  [ -n "$MKT_DESC" ] || return 0
  case "$key" in
    repo|url)
      norm="$(printf '%s' "$MKT_DESC" | sed -e 's#^https://github.com/##' -e 's#^http://github.com/##' -e 's#\.git$##' -e 's#/$##' | tr 'A-Z' 'a-z')"
      want="$(printf '%s' "$MARKET_SRC" | tr 'A-Z' 'a-z')"
      if [ "$norm" = "$want" ]; then MKT_DESC=""; return 0; fi ;;
  esac
  MKT_FOREIGN=1
  MKT_DESC="$(printf '%s' "$MKT_DESC" | sed 's/\\\\/\\/g')"
  warn "$(tf mkt_foreign "$MARKET" "$MKT_DESC")" "$(t mkt_manual)"
  printf '     %s$ claude plugin marketplace remove %s%s\n     %s$ claude plugin marketplace add %s%s\n' "$C_D" "$MARKET" "$C_0" "$C_D" "$MARKET_SRC" "$C_0"
}
has_market() { printf '%s' "$MKT_JSON" | grep -Eq "\"name\"[[:space:]]*:[[:space:]]*\"$MARKET\""; }

# ---------------------------------------------------------------- selection UI
PK_N=0; PK_CUR=0
pk_reset() { PK_N=0; PK_CUR=0; PK_ID=(); PK_LBL=(); PK_DESC=(); PK_TAG=(); PK_SEL=(); }
pk_add() { PK_ID[PK_N]="$1"; PK_LBL[PK_N]="$2"; PK_DESC[PK_N]="$3"; PK_TAG[PK_N]="$4"; PK_SEL[PK_N]="$5"; PK_N=$((PK_N + 1)); }
cols() { local c="${COLUMNS:-}"; [ -n "$c" ] || c="$(tput cols 2>/dev/null)"; case "$c" in ''|*[!0-9]*) c=80 ;; esac; echo "$c"; }

restore_cursor() { [ "${CURSOR_HIDDEN:-0}" = 1 ] && printf '\033[?25h'; CURSOR_HIDDEN=0; }
trap 'restore_cursor' EXIT
trap 'restore_cursor; printf "\n"; exit 130' INT TERM

draw_pick() { # $1 = mode (multi|single), $2 = hint
  local i mark ptr w desc c
  c="$(cols)"; w=$((c - 32)); [ "$w" -lt 20 ] && w=20
  printf '\r\033[K  %s%s%s\n' "$C_D" "$2" "$C_0"
  i=0
  while [ "$i" -lt "$PK_N" ]; do
    ptr="  "; [ "$i" -eq "$PK_CUR" ] && ptr="${C_C}>${C_0} "
    if [ "$1" = multi ]; then mark="[ ]"; [ "${PK_SEL[i]}" = 1 ] && mark="${C_G}[x]${C_0}"
    else mark="( )"; [ "$i" -eq "$PK_CUR" ] && mark="${C_G}(o)${C_0}"; fi
    desc="${PK_DESC[i]}"; [ "$TRUNC_OK" = 1 ] && desc="${desc:0:w}"
    printf '\r\033[K  %s%s %s%-17s%s %-2s %s%s%s\n' "$ptr" "$mark" "$C_B" "${PK_LBL[i]}" "$C_0" "${PK_TAG[i]}" "$C_D" "$desc" "$C_0"
    i=$((i + 1))
  done
}

read_key() { # sets KEY: up down space enter esc or the literal character
  local k r=""
  IFS= read -rsn1 k || { KEY="eof"; return; }
  if [ "$k" = $'\033' ]; then
    IFS= read -rsn2 -t 1 r || true
    case "$r" in '[A') KEY=up ;; '[B') KEY=down ;; *) KEY=esc ;; esac
  elif [ -z "$k" ]; then KEY=enter
  elif [ "$k" = " " ]; then KEY=space
  else KEY="$k"; fi
}

pick_keys() { # $1 = mode; result in PK_SEL / PK_CUR; returns 1 when cancelled
  local mode="$1" hint lines first=1 i
  [ "$mode" = multi ] && hint="$(t hint_keys)" || hint="$(t hint_single)"
  lines=$((PK_N + 1))
  printf '\033[?25l'; CURSOR_HIDDEN=1
  while :; do
    [ "$first" = 0 ] && printf '\033[%dA' "$lines"
    first=0
    draw_pick "$mode" "$hint"
    read_key
    case "$KEY" in
      up|k) PK_CUR=$(( (PK_CUR + PK_N - 1) % PK_N )) ;;
      down|j) PK_CUR=$(( (PK_CUR + 1) % PK_N )) ;;
      space) [ "$mode" = multi ] && PK_SEL[PK_CUR]=$(( 1 - PK_SEL[PK_CUR] )) ;;
      a) if [ "$mode" = multi ]; then for ((i = 0; i < PK_N; i++)); do PK_SEL[i]=1; done; fi ;;
      r) if [ "$mode" = multi ]; then for ((i = 0; i < PK_N; i++)); do case " $RECOMMENDED " in *" ${PK_ID[i]} "*) PK_SEL[i]=1 ;; *) PK_SEL[i]=0 ;; esac; done; fi ;;
      enter) restore_cursor; return 0 ;;
      q|esc|eof) restore_cursor; return 1 ;;
    esac
  done
}

pick_simple() { # numbered fallback
  local mode="$1" i line n
  while :; do
    printf '\n'
    for ((i = 0; i < PK_N; i++)); do
      if [ "$mode" = multi ]; then
        printf '  %d) %s %-17s %-2s %s\n' "$((i + 1))" "$([ "${PK_SEL[i]}" = 1 ] && echo '[x]' || echo '[ ]')" "${PK_LBL[i]}" "${PK_TAG[i]}" "${PK_DESC[i]}"
      else
        printf '  %d) %-17s %s\n' "$((i + 1))" "${PK_LBL[i]}" "${PK_DESC[i]}"
      fi
    done
    [ "$mode" = multi ] && { printf '  %s%s%s\n' "$C_D" "$(t legend)" "$C_0"; printf '  %s%s%s\n> ' "$C_D" "$(t hint_simple)" "$C_0"; } \
                        || printf '  %s%s%s\n> ' "$C_D" "$(t hint_simple_one)" "$C_0"
    IFS= read -r line || return 1
    case "$line" in
      q|Q) return 1 ;;
      a|A) [ "$mode" = multi ] && for ((i = 0; i < PK_N; i++)); do PK_SEL[i]=1; done ;;
      r|R) [ "$mode" = multi ] && for ((i = 0; i < PK_N; i++)); do case " $RECOMMENDED " in *" ${PK_ID[i]} "*) PK_SEL[i]=1 ;; *) PK_SEL[i]=0 ;; esac; done ;;
      '') [ "$mode" = multi ] && return 0 ;;
      *) for n in $(printf '%s' "$line" | tr ',' ' '); do
           case "$n" in ''|*[!0-9]*) continue ;; esac
           if [ "$n" -ge 1 ] && [ "$n" -le "$PK_N" ]; then
             if [ "$mode" = multi ]; then PK_SEL[n-1]=$(( 1 - PK_SEL[n-1] ))
             else PK_CUR=$((n - 1)); return 0; fi
           fi
         done ;;
    esac
  done
}

pick() { if [ "$KEYS" = 1 ]; then pick_keys "$1"; else pick_simple "$1"; fi; }

# Presets and the plugin checklist. Sets SELECTED.
choose_install() {
  local i p preset
  pk_reset
  pk_add recommended "$(t preset_rec)" "$(t preset_rec_d)" "" 0
  pk_add everything "$(t preset_all)" "$(t preset_all_d)" "" 0
  pk_add custom "$(t preset_custom)" "$(t preset_custom_d)" "" 0
  section "$(t preset_title)"
  pick single || return 1
  preset="${PK_ID[PK_CUR]}"
  case "$preset" in
    recommended) SELECTED="$RECOMMENDED" ;;
    everything) SELECTED="$ALL" ;;
    custom)
      pk_reset
      for p in $ALL; do
        local tag="" sel=0
        case " $RECOMMENDED " in *" $p "*) tag="*"; sel=1 ;; esac
        is_installed "$p" && tag="${tag}+"
        pk_add "$p" "$p" "$(t "d_$p")" "$tag" "$sel"
      done
      section "$(t list_title)"
      [ "$KEYS" = 1 ] && printf '  %s%s%s\n' "$C_D" "$(t legend)" "$C_0"
      pick multi || return 1
      SELECTED=""
      for ((i = 0; i < PK_N; i++)); do [ "${PK_SEL[i]}" = 1 ] && SELECTED="$SELECTED ${PK_ID[i]}"; done
      SELECTED="${SELECTED# }" ;;
  esac
  return 0
}

choose_uninstall() {
  local p i
  pk_reset
  for p in $ALL; do is_installed "$p" && pk_add "$p" "$p" "$(t "d_$p")" "+" 0; done
  if [ "$PK_N" -eq 0 ]; then SELECTED=""; return 0; fi
  section "$(t uninstall_title)"
  pick multi || return 1
  SELECTED=""
  for ((i = 0; i < PK_N; i++)); do [ "${PK_SEL[i]}" = 1 ] && SELECTED="$SELECTED ${PK_ID[i]}"; done
  SELECTED="${SELECTED# }"
  return 0
}

confirm() { # $1 = prompt; returns 0 for yes
  local a
  printf '\n%s' "$1"
  IFS= read -r a || return 1
  case "$a" in '') return 0 ;; esac
  case "$(t yes_chars)" in *"${a:0:1}"*) return 0 ;; esac
  return 1
}
confirm_no_default() { # default no
  local a
  printf '%s' "$1"
  IFS= read -r a || return 1
  [ -n "$a" ] && case "$(t yes_chars)" in *"${a:0:1}"*) return 0 ;; esac
  return 1
}

# ---------------------------------------------------------------- running claude
FAILS=0
STEP_OUT=""
run_claude() { # $1 = label, rest = arguments
  local label="$1" rc; shift
  if [ "$DRY" = 1 ]; then
    printf '  %s$ claude %s%s   %s# %s%s\n' "$C_C" "$*" "$C_0" "$C_D" "$label" "$C_0"
    return 0
  fi
  printf '  %s ... ' "$label"
  STEP_OUT="$(claude "$@" 2>&1 </dev/null)"; rc=$?
  if [ "$rc" -eq 0 ]; then printf '%s%s%s\n' "$C_G" "$(t ok)" "$C_0"; return 0; fi
  printf '%s%s%s\n' "$C_R" "$(t failed)" "$C_0"
  printf '%s\n' "$STEP_OUT" | head -n 8 | sed 's/^/     /'
  FAILS=$((FAILS + 1))
  return 1
}

# autopilot-remote can register itself to start at login (its --autostart on). Its uninstall must not leave that entry
# pointing into the deleted plugin cache. Names and paths are exactly those of remote/server/autopilot_remote.py
# (autostart()): Windows HKCU Run value VobankAutopilotRemote, macOS LaunchAgent com.vobank.autopilot-remote.plist,
# Linux systemd user unit autopilot-remote.service or XDG autostart autopilot-remote.desktop. An entry is removed only
# when it runs autopilot_remote.py; anything else of the user's is left alone, and a missing entry is not an error.
# AUTOPILOT_INSTALL_OS (windows|macos|linux) overrides the detected platform; the tests use it.
step() { # $1 = label, rest = a command; prints it with --dry-run, else runs it quietly (failure is not an error)
  local label="$1"; shift
  if [ "$DRY" = 1 ]; then
    printf '  %s$ %s%s   %s# %s%s\n' "$C_C" "$*" "$C_0" "$C_D" "$label" "$C_0"
    return 0
  fi
  "$@" >/dev/null 2>&1 </dev/null || true
}
remove_remote_autostart() {
  local os="${AUTOPILOT_INSTALL_OS:-}" found=0 f q
  local rkey='HKCU\Software\Microsoft\Windows\CurrentVersion\Run' rname=VobankAutopilotRemote
  if [ -z "$os" ]; then
    case "$(uname -s 2>/dev/null)" in Darwin) os=macos ;; MINGW*|MSYS*|CYGWIN*) os=windows ;; *) os=linux ;; esac
  fi
  case "$os" in
    windows)
      export MSYS2_ARG_CONV_EXCL='*'   # Git Bash must not rewrite /v and /f
      if command -v reg >/dev/null 2>&1 && q="$(reg query "$rkey" /v "$rname" 2>/dev/null)" \
         && printf '%s' "$q" | grep -qF autopilot_remote.py; then
        step "autopilot-remote autostart" reg delete "$rkey" /v "$rname" /f; found=1
      fi ;;
    macos)
      f="$HOME/Library/LaunchAgents/com.vobank.autopilot-remote.plist"
      if [ -f "$f" ] && grep -qF autopilot_remote.py "$f"; then
        step "autopilot-remote autostart" launchctl unload -w "$f"
        step "autopilot-remote autostart" rm -f "$f"; found=1
      fi ;;
    *)
      f="$HOME/.config/systemd/user/autopilot-remote.service"
      if [ -f "$f" ] && grep -qF autopilot_remote.py "$f"; then
        step "autopilot-remote autostart" systemctl --user disable autopilot-remote.service
        step "autopilot-remote autostart" rm -f "$f"; found=1
      fi
      f="$HOME/.config/autostart/autopilot-remote.desktop"
      if [ -f "$f" ] && grep -qF autopilot_remote.py "$f"; then
        step "autopilot-remote autostart" rm -f "$f"; found=1
      fi ;;
  esac
  if [ "$found" = 1 ]; then
    if [ "$DRY" = 1 ]; then printf '  %s\n' "$(t autostart_would)"; else printf '  %s\n' "$(t autostart_off)"; fi
  fi
  return 0
}

# Uninstalling the autopilot plugin: the status line it registered in settings.json would otherwise point at a script that
# stays behind. The rule is that of skills/autopilot/references/uninstall.md: touch statusLine only if its command contains
# autopilot-statusline.sh; put the text of <config>/hooks/autopilot-statusline-orig.sh back as the command when that file
# exists, else remove the key; everything else in the file is kept (same key order, indent, line endings; written only when
# ours). Needs Python 3 for the JSON edit (-I: no stray modules); without it the exact steps are printed instead.
# CLAUDE_CONFIG_DIR is honoured; --dry-run only reports.
SL_PY='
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
'
find_py3() { # sets PYC and PYA to a working Python 3 (python3, python, py -3: the start script and the doctor probe the same list)
  local c a
  for c in python3 python py; do
    command -v "$c" >/dev/null 2>&1 || continue
    a=""; [ "$c" = py ] && a="-3"
    # shellcheck disable=SC2086
    if "$c" $a -I -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then PYC="$c"; PYA="$a"; return 0; fi
  done
  return 1
}
restore_statusline() {
  local cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" res
  cfg="${cfg%/}"
  [ -f "$cfg/settings.json" ] || return 0
  if ! find_py3; then printf '  %s\n' "$(tf sl_manual "$cfg/settings.json" "$cfg/hooks/autopilot-statusline-orig.sh")"; return 0; fi
  # shellcheck disable=SC2086
  if [ "$DRY" = 1 ]; then res="$("$PYC" $PYA -I -c "$SL_PY" "$cfg" dry 2>/dev/null </dev/null | tr -d '\r')"
  else res="$("$PYC" $PYA -I -c "$SL_PY" "$cfg" 2>/dev/null </dev/null | tr -d '\r')"; fi
  case "$res" in
    restored) if [ "$DRY" = 1 ]; then printf '  %s\n' "$(tf sl_would_restore "$cfg/settings.json")"; else printf '  %s\n' "$(tf sl_restored "$cfg/settings.json")"; fi ;;
    removed) if [ "$DRY" = 1 ]; then printf '  %s\n' "$(tf sl_would_remove "$cfg/settings.json")"; else printf '  %s\n' "$(tf sl_removed "$cfg/settings.json")"; fi ;;
    badjson) printf '  %s\n' "$(tf sl_bad "$cfg/settings.json")" ;;
  esac
  return 0
}
# The phone server that autopilot-remote itself started is stopped through its own --stop (its pid file and token, never a
# process name). The launcher is found in the plugin's install path from the plugin list; no path or no launcher = nothing.
stop_remote_server() {
  local ip launcher
  ip="$(printf '%s' "$LIST_JSON" | tr -d '\n\r' | awk '{ gsub(/"id"/, "\n&"); print }' \
    | grep -E "^\"id\"[[:space:]]*:[[:space:]]*\"autopilot-remote@$MARKET\"" \
    | sed -n 's/.*"installPath"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  [ -n "$ip" ] || return 0
  ip="${ip//\\\\/\/}"
  launcher="$ip/launcher/autopilot-remote"
  [ -f "$launcher" ] || return 0
  printf '  %s\n' "$(t srv_stop)"
  step "autopilot-remote server" sh "$launcher" --stop
}

open_url() {
  if command -v xdg-open >/dev/null 2>&1; then xdg-open "$1" >/dev/null 2>&1
  elif command -v open >/dev/null 2>&1; then open "$1" >/dev/null 2>&1
  elif [ "$IS_WIN" = 1 ]; then cmd.exe /c start "" "$1" >/dev/null 2>&1
  fi
}

# ---------------------------------------------------------------- main
header
section "$(t pre)"
check_claude || { PREFLIGHT_BLOCK=1; }
[ "$PREFLIGHT_BLOCK" = 1 ] && exit $E_PRE
refresh_state || die "$(t list_fail)" $E_FAIL
[ "$UNINSTALL" = 1 ] || mkt_check

if [ "$UNINSTALL" = 1 ]; then
  if [ -z "$SELECTED" ]; then
    choose_uninstall || die "$(t cancelled)" $E_CANCEL
    [ -z "$SELECTED" ] && [ "$PK_N" -eq 0 ] && { printf '\n%s\n' "$(t none_installed)"; exit 0; }
  fi
else
  if [ -z "$SELECTED" ]; then
    if [ "$YES" = 1 ]; then SELECTED="$RECOMMENDED"
    else choose_install || die "$(t cancelled)" $E_CANCEL; fi
  fi
fi
if [ -z "$SELECTED" ]; then printf '\n%s\n' "$(t nothing)"; exit 0; fi

[ "$UNINSTALL" = 0 ] && preflight_selected "$SELECTED"

section "$(t plan)"
TODO=""; HAS_UPDATE=0
for p in $SELECTED; do
  if [ "$UNINSTALL" = 1 ]; then
    if is_installed "$p"; then printf '  - %-17s %s%s\n' "$p" "$(t v_remove)" "$(scope_note "$p")$([ "$PURGE" = 1 ] && printf ' %s' "$(t purge_note)")"; TODO="$TODO $p"
    else printf '  - %-17s %s\n' "$p" "$(tf skipped_not_installed "$p")"; fi
  elif is_installed "$p"; then printf '  - %-17s %s%s\n' "$p" "$(t v_update)" "$(scope_note "$p")"; TODO="$TODO $p"; HAS_UPDATE=1
  else printf '  - %-17s %s\n' "$p" "$(t v_install)"; TODO="$TODO $p"; fi
done
TODO="${TODO# }"
[ -n "$TODO" ] || { printf '\n%s\n' "$(t nothing)"; exit 0; }

if [ "$UNINSTALL" = 0 ] && [ "$MKT_FOREIGN" = 1 ] && [ "$YES" = 0 ] && [ "$DRY" = 0 ]; then
  pk_reset
  pk_add keep "$(t mkt_keep)" "$(t mkt_keep_d)" "" 0
  pk_add cancel "$(t mkt_cancel)" "$(t mkt_cancel_d)" "" 0
  section "$(t mkt_choose)"
  pick single || die "$(t cancelled)" $E_CANCEL
  [ "${PK_ID[PK_CUR]}" = cancel ] && die "$(t cancelled)" $E_CANCEL
fi

if [ "$YES" = 0 ] && [ "$DRY" = 0 ]; then
  confirm "$(t confirm)" || die "$(t cancelled)" $E_CANCEL
fi

section "$([ "$DRY" = 1 ] && t dry || t run)"
if [ "$UNINSTALL" = 1 ]; then
  # shellcheck disable=SC2046
  for p in $TODO; do
    FAILS_BEFORE="$FAILS"
    [ "$p" = autopilot-remote ] && stop_remote_server
    for sc in $(plugin_scopes "$p"); do
      if [ "$sc" = managed ]; then printf '  %s\n' "$(tf managed_skip "$p")"; continue; fi
      if [ "$PURGE" = 1 ]; then run_claude "$p ($sc)" plugin uninstall "$p@$MARKET" $(scope_flag "$sc")
      else run_claude "$p ($sc)" plugin uninstall "$p@$MARKET" $(scope_flag "$sc") --keep-data; fi
    done
    if [ "$p" = autopilot-remote ] && [ "$FAILS" = "$FAILS_BEFORE" ]; then remove_remote_autostart; fi
    if [ "$p" = autopilot ] && [ "$FAILS" = "$FAILS_BEFORE" ]; then restore_statusline; fi
  done
else
  if has_market; then
    printf '  %s%s%s\n' "$C_D" "$(tf mkt_present "$MARKET")" "$C_0"
    [ "$HAS_UPDATE" = 1 ] && run_claude "$(tf mkt_update "$MARKET")" plugin marketplace update "$MARKET"
  else
    run_claude "$(tf mkt_add "$MARKET_SRC")" plugin marketplace add "$MARKET_SRC"
  fi
  # shellcheck disable=SC2046
  for p in $TODO; do
    if is_installed "$p"; then
      for sc in $(plugin_scopes "$p"); do
        if [ "$sc" = managed ]; then printf '  %s\n' "$(tf managed_skip "$p")"; continue; fi
        run_claude "$p ($sc)" plugin update "$p@$MARKET" $(scope_flag "$sc")
      done
    else run_claude "$p" plugin install "$p@$MARKET"; fi
  done
fi

# ---------------------------------------------------------------- summary
section "$(t done_title)"
if [ "$DRY" = 1 ]; then
  printf '  %s\n' "$(t done_dry)"
elif [ "$FAILS" -gt 0 ]; then
  bad "$(tf done_fail "$FAILS")"
else
  good "$(t done_title)"
fi
if [ "$UNINSTALL" = 0 ]; then
  section "$(t next_title)"
  printf '  1. %s\n' "$(t next_restart)"
  [ "$HAS_UPDATE" = 1 ] && printf '     %s\n' "$(t update_note)"
  n=2
  for p in $TODO; do
    case $p in
      autopilot) printf '  %d. %s\n' "$n" "$(t next_autopilot)"; n=$((n + 1))
                 printf '  %d. %s\n' "$n" "$(t next_doctor)"; n=$((n + 1)) ;;
      autopilot-panel) printf '  %d. %s\n' "$n" "$(t next_panel)"; n=$((n + 1)) ;;
      autopilot-remote) printf '  %d. %s\n' "$n" "$(t next_remote)"; n=$((n + 1)) ;;
      fresh-web) printf '  %d. %s\n' "$n" "$(t next_web)"; n=$((n + 1)) ;;
      arms) printf '  %d. %s\n' "$n" "$(t next_arms)"; n=$((n + 1)) ;;
      wake) printf '  %d. %s\n' "$n" "$(t next_wake)"; n=$((n + 1)) ;;
    esac
  done
  case " $TODO " in *" autopilot-remote "*)
    printf '\n  %s\n' "$(tf phone "$APK_URL")"
    if [ "$YES" = 0 ] && [ "$DRY" = 0 ] && [ "$IS_TTY" = 1 ]; then
      printf '\n'
      confirm_no_default "  $(t phone_open)" && open_url "$APK_URL"
    fi ;; esac
else
  printf '\n  %s\n' "$(t removed_note)"
fi
printf '\n'
[ "$FAILS" -gt 0 ] && exit $E_FAIL
exit 0
