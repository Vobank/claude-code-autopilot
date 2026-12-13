# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [**Українська**](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Сайт:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/uk/index.html) — усі плагіни Vobank для Claude Code в одному місці

**Перетворіть Claude Code на команду досвідчених інженерів, яка працює, доки ви її не вимкнете.**
Autopilot планує архітектуру до написання коду, будує перевіреними вертикальними зрізами,
запускає ваші перевірки якості на кожну зміну, залучає незалежного рецензента, який розбирає роботу
по частинах, і триває годинами, не оголошуючи «Готово!» за двадцять хвилин.

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="Мобільний застосунок autopilot під час демонстраційного запуску: готовність зростає з 30% до 100%, а поточний крок і останній завершений пункт змінюються" width="300"></p>
<p align="center"><sub>Стежте за запуском із телефона; <a href="remote/README.md">мобільний застосунок</a> також надсилає інструкції та може його зупинити (демонстраційний проєкт).</sub></p>

## Що він робить

- **Працює, доки ви його не зупините.** Хук Stop повертає Claude до роботи. Запуск завершується за вашим словом, у встановлений термін, на ліміті використання або коли дві незалежні рецензії поспіль знаходять лише дрібниці.
- **Планує перед тим, як будувати.** Спершу архітектура й записана планка перевірюваних критеріїв, потім перевірені вертикальні зрізи.
- **Доводить свою роботу.** Ваші перевірки якості на кожну зміну, незалежний рецензент і квитанція про те, що було запущено насправді.
- **Береже ваш код.** Власна гілка з тегом для відкоту, лише локальні коміти, жодного push. Ключ підпису, що просить пароль чи дотик, його не зупиняє: із `sign=auto` (за замовчуванням) коміти прогону робляться без підпису, ваш git config не змінюється, і він підкаже, як підписати їх під час злиття.
- **Поважає ваші ліміти.** Зупиняється на заданих вами порогах 5 годин і тижня (за замовчуванням 70%; тижневий за замовчуванням не діє в неділю та в останні 24 години перед скиданням тижня) або на значенні, яке ви назвете для одного запуску.

## Встановлення

У Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Потім перезапустіть Claude Code і виконайте `/autopilot:try`: двохвилинна перевірка, що все працює. Також
доступний інсталятор із підказками ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [докладніше](install/README.md)).

Після першого «увімкни автопілот» виконайте `/autopilot:doctor`: він перевірить, що дані про ліміти та Stop-хук налаштовані, і для кожної проблеми назве виправлення. Попередження «даних про ліміти ще немає» нормальне, доки рядок стану не спрацював хоча б раз.

**Вимоги:** Claude Code з підтримкою плагінів, bash (у Windows: [Git for Windows](https://git-scm.com/download/win)),
git для точки відкоту, Python 3 (старт використовує його, щоб зареєструвати рядок стану, який записує ваші ліміти, і встановити стелю блокувань; без нього ліміти не застосовуються) та вхід claude.ai Pro або Max для правил лімітів. Windows, Linux і macOS. Основна сесія — на Opus (Sonnet і Haiku працюють, але гірше); на Fable чи Mythos він не стартує — перемкніться `/model opus`.

**Оновлення з 2.2.x:** перший запуск у проєкті, з яким ви працювали раніше, один раз відхиляється. Autopilot відкладає
старий стан убік і друкує одну команду, яка повертає його на місце.

## Використання

| Скажіть | Що відбувається |
|---|---|
| `enable autopilot` | Запускається або продовжує за своїм журналом |
| `enable autopilot for 3 hours` | Запускається з терміном |
| `enable autopilot until 14% of the weekly limit` | Зупиняється, коли тижневий ліміт досягне 14% |
| Esc, потім `how much is left?` | Готовність, залишок часу, що чекає на вас |
| `turn off autopilot` · `/autopilot:stop` | Робить коміт, пише звіт і підсумок. Просто `stop` лише ставить на паузу |
| `/autopilot:task <goal>` | Одне завдання в ізольованому паралельному світі, потім звіт ([режим завдання](docs/task-mode.md)) |
| `/autopilot:doctor` | Перевіряє встановлення й називає виправлення для кожної проблеми |

Стежте за запуском із телефона через [мобільний застосунок](remote/README.md) або поряд із чатом через [панель](panel/README.md).

Дозвольте звичайні команди або перемкніть режим дозволів (Shift+Tab), інакше автопілот чекатиме ваших підтверджень. Довгі прогони витрачають багато токенів: для цього й існують правила лімітів. Видалення: [Uninstall](docs/guide.md#uninstall).

## FAQ

**Що він робить, коли тест постійно падає?**
Пробує інший підхід і відкочує те, що не допомогло. Після 3 невдалих спроб записує пункт у розділ «Stuck» із причиною та переходить до іншої роботи. Він ніколи не послаблює і не видаляє тест чи перевірку якості заради зеленого результату. Застряглі пункти потрапляють у журнал і в підсумковий звіт. Якщо кілька зупинок поспіль немає прогресу (`idle_limit`, типово 3), хук Stop вимикає автопілот.

## Документація

- [Посібник](docs/guide.md) (англійською): налаштування, ліміти, уроки, безпека, усунення несправностей, видалення, розробка
- [Як це працює](docs/how-it-works.md) · [Архітектура](docs/architecture.md) · [Режим завдання](docs/task-mode.md)
- [Безпека](SECURITY.md) · [Журнал змін](CHANGELOG.md) · [Участь у розробці](CONTRIBUTING.md)

## Ліцензія

[MIT](LICENSE)
