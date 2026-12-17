# Панель автопилота

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [**Русский**](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Живая панель для плагина [autopilot](../README.ru.md). Claude Code рисует её рядом с чатом: в терминале,
в приложении для компьютера, в VS Code и в мобильном приложении Claude (через Remote Control).

Что на ней:

- включён ли автопилот в этом проекте, какой сессии принадлежит запуск и сколько осталось до срока;
- цель, над чем запуск работает сейчас, последний завершённый шаг и готовность — из
  `.autopilot/log.md` (у прогона, начатого старой версией плагина, —
  `.claude/autopilot/log.md`);
- 5-часовой и недельный лимиты подписки в виде полос, с порогом, на котором автопилот остановится, и
  временем до сброса;
- кнопки для порогов (`five_hour_limit`, `weekly_limit`, `idle_limit`); они сохраняются прямо в
  `~/.claude/autopilot.conf` (комментарии и другие строки остаются на месте);
- кнопка **Остановить автопилот** (только в сессии, которой принадлежит запуск). Она пишет отдельный файл
  `.claude/autopilot/stop` (`stop=1`) и никогда не переписывает флаг; на следующей остановке сессии
  Stop-хук автопилота выключает запуск, а Claude доделывает текущий шаг, делает коммит и пишет итог.
  Ничего не обрывается на полуслове.
- уведомление, когда запуск остановился сам или добавил пункт в «Ждёт тебя» (если подключён Remote
  Control, оно приходит на телефон).

Панель открывается сама, когда сессия стартует в проекте с включённым автопилотом. Открыть её в любой
момент: `/autopilot-panel`. Язык подписей задаёт `lang=` в `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; синонимы `zh`, `pt`; иначе `en`).

## Установка

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Нужен Claude Code 2.1.330 или новее (плагины на функциональных хуках); панель работает вместе с плагином
`autopilot` или с автономной установкой автопилота. Сетевых запросов она не делает.

Пишет только: `autopilot.conf` (кнопки порогов), `.claude/autopilot/stop` (кнопка «Стоп»),
`~/.claude/autopilot-usage` (цифры лимитов). Подробности о том, что она читает и как пишет:
[docs/architecture.md](../docs/architecture.md#9-panel-read-and-write-rules) (на английском).

## Разработка

```
claude plugin validate panel
claude plugin test panel
```
