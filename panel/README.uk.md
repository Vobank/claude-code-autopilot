# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [**Українська**](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Жива панель для плагіна [autopilot](../README.md), яку Claude Code малює поруч із чатом: у терміналі, настільному застосунку, VS Code і мобільному застосунку Claude (через Remote Control).

Вона показує:

- чи ввімкнено autopilot у цьому проєкті, яка сесія володіє запуском і скільки часу лишилося до дедлайну;
- мету, над чим запуск працює зараз, останній завершений крок і готовність — із `.autopilot/log.md` (у запуску, розпочатому старішою версією плагіна, — `.claude/autopilot/log.md`);
- 5-годинний і тижневий ліміти підписки смугами, з порогом, на якому autopilot зупиняється, і часом до скидання;
- кнопки зміни порогів (`five_hour_limit`, `weekly_limit`, `idle_limit`), що зберігаються прямо в `~/.claude/autopilot.conf` (коментарі й інші рядки зберігаються);
- кнопку **Stop autopilot** (лише в сесії-власниці запуску): вона пише окремий файл `.claude/autopilot/stop` (`stop=1`). Під час наступної зупинки сесії Stop-хук вимикає запуск; він завершує поточний крок, робить коміт і підсумовує. Нічого не обривається посеред редагування;
- сповіщення, коли запуск зупиняється сам або додає пункт у «Waiting for you» (із підключеним Remote Control воно доходить на телефон).

Панель відкривається сама, коли стартує сесія в проєкті з увімкненим autopilot. Відкрийте її будь-коли командою `/autopilot-panel`. Підписи залежать від `lang=` в `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; синоніми `zh`, `pt`; інше дає `en`).

## Встановлення

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Потрібна версія Claude Code з плагінами function hooks (2.1.330 або новіша); працює разом із плагіном `autopilot` або з окремим встановленням autopilot. Вона лише читає файли `.claude/autopilot/` і `.autopilot/` проєкту й пише рівно три речі: `autopilot.conf`, коли ви натискаєте кнопку порогу; `.claude/autopilot/stop`, коли натискаєте Stop; і `~/.claude/autopilot-usage` після кожного ходу — з цифр лімітів, які Claude Code повідомляє для цієї сесії. Так дані лімітів для хука лишаються свіжими там, де немає рядка стану термінала (настільний застосунок, VS Code, мобільний). Мережевих викликів вона не робить.

## Розробка

```
claude plugin validate panel
claude plugin test panel
```

Повна документація: [README.md (англійською)](README.md).
