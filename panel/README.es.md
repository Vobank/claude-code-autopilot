# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [**Español**](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Un panel en vivo para el plugin [autopilot](../README.md), dibujado por Claude Code junto al chat: en el terminal, la app de escritorio, VS Code y la app móvil de Claude (mediante Remote Control).

Muestra:

- si autopilot está activo en este proyecto, qué sesión es propietaria de la ejecución y el tiempo que queda hasta la fecha límite;
- el objetivo, en qué trabaja ahora la ejecución, el último paso terminado y la preparación, leídos de `.autopilot/log.md` (en una ejecución iniciada por una versión anterior del plugin, de `.claude/autopilot/log.md`);
- los límites de suscripción de 5 horas y semanal como barras, con el umbral en que autopilot se detiene y el tiempo hasta el reinicio;
- botones para cambiar los umbrales (`five_hour_limit`, `weekly_limit`, `idle_limit`), guardados directamente en `~/.claude/autopilot.conf` (se conservan los comentarios y las demás líneas);
- un botón **Stop autopilot** (solo en la sesión propietaria): escribe un archivo aparte `.claude/autopilot/stop` (`stop=1`). En la siguiente parada de la sesión, el Stop hook apaga la ejecución; esta termina el paso actual, hace commit y resume. Nada se corta a mitad de una edición;
- una notificación cuando la ejecución se detiene sola o añade un elemento en «Waiting for you» (con Remote Control llega a tu móvil).

El panel se abre solo cuando empieza una sesión en un proyecto con autopilot activo. Ábrelo cuando quieras con `/autopilot-panel`. Las etiquetas siguen `lang=` en `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; alias `zh`, `pt`; cualquier otro valor da `en`).

## Instalación

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Requiere una versión de Claude Code con plugins de function hooks (2.1.330 o posterior); funciona junto al plugin `autopilot` o con una instalación independiente de autopilot. Solo lee los archivos de `.claude/autopilot/` y `.autopilot/` del proyecto y escribe exactamente tres cosas: `autopilot.conf` cuando pulsas un botón de umbral; `.claude/autopilot/stop` cuando pulsas Stop; y `~/.claude/autopilot-usage` tras cada turno, a partir de las cifras de límites que Claude Code informa para esta sesión. Así los datos de límites del hook se mantienen al día donde no hay línea de estado en terminal (app de escritorio, VS Code, móvil). No hace llamadas de red.

## Desarrollo

```
claude plugin validate panel
claude plugin test panel
```

Documentación completa: [README.md (inglés)](README.md).
