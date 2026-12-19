# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [**Español**](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Sitio web:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/es/index.html) — todos los plugins de Vobank para Claude Code en un solo lugar

**Haz que Claude Code siga trabajando en tu proyecto hasta que lo apagues.**
Autopilot planifica la arquitectura antes de escribir código, construye en porciones verticales verificadas,
ejecuta tus controles de calidad en cada cambio, llama a un revisor independiente que desmenuza el trabajo
y sigue durante horas, sin decir «¡Listo!» a los veinte minutos.

[Cómo se construyó](docs/how-it-was-built.md) (en inglés): quién hizo qué y qué salió mal.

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

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="La app móvil de autopilot durante una ejecución de demostración: el avance sube del 30 % al 100 % mientras cambian el paso actual y el último elemento terminado" width="300"></p>
<p align="center"><sub>Sigue la ejecución desde el móvil; la <a href="remote/README.md">app móvil</a> también envía instrucciones y puede detenerla (proyecto de demostración).</sub></p>

## Qué hace

- **Trabaja hasta que lo detengas.** Un hook Stop devuelve a Claude al trabajo. La ejecución termina cuando tú lo dices, en una fecha límite, en un límite de uso o cuando dos revisiones independientes seguidas solo encuentran detalles menores. Si su sesión muere (un fallo, un reinicio), la línea de estado lo indica y dice cómo reanudarla.
- **Planifica antes de construir.** Primero la arquitectura y un listón escrito de criterios comprobables, después porciones verticales verificadas.
- **Demuestra su trabajo.** Tus controles de calidad en cada cambio, un revisor independiente y un recibo de lo que realmente se ejecutó.
- **Mantiene tu código a salvo.** Su propia rama con una etiqueta de reversión, solo commits locales, nunca un push, salvo que actives `deliver=pr`: entonces sube solo esa rama y abre un pull request en borrador para que lo revises. Una clave de firma que pide frase de contraseña o un toque no lo detiene: con `sign=auto` (por defecto) los commits de la ejecución se hacen sin firmar, sin tocar tu configuración de git, y te indica cómo firmarlos al fusionar. Cada inicio comprueba primero que sus protecciones funcionan.
- **Respeta tus límites.** Se detiene en los umbrales de 5 horas y semanal que fijes (70 % por defecto; el semanal no se aplica los domingos por defecto ni en las 24 horas previas al reinicio semanal), o en una cifra que indiques para una ejecución; además reparte el consumo para que una ventana no se agote mucho antes de su reinicio (el mensaje "use it all" lo levanta para la ventana actual).

## Instalación

En Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Luego reinicia Claude Code y ejecuta `/autopilot:try`: una comprobación de dos minutos de que todo funciona. También hay un instalador
guiado ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [detalles](install/README.md)).

Después del primer `enable autopilot`, ejecuta `/autopilot:doctor`: comprueba que los datos de límites y el hook Stop están configurados e indica una solución para cada problema. Un aviso de que aún no hay datos de límites es normal hasta que la línea de estado se haya ejecutado una vez.

**Requisitos:** Claude Code con soporte de plugins, bash (en Windows: [Git for Windows](https://git-scm.com/download/win)),
git para el punto de reversión, Python 3 (el inicio lo usa para registrar la línea de estado que anota tus límites y para fijar el tope de bloqueos; sin él los límites no se aplican) y un inicio de sesión de claude.ai Pro o Max para las reglas de límites. Windows, Linux y macOS. La sesión principal usa Opus (Sonnet y Haiku funcionan, peor); no arranca en Fable ni Mythos: cambia con `/model opus`.

**Actualización desde 2.2.x:** el primer arranque en un proyecto que ya usaste se rechaza una vez. Autopilot aparta el estado
antiguo e imprime un comando que lo devuelve a su sitio.

## Uso

| Di | Qué ocurre |
|---|---|
| `enable autopilot` | Empieza, o continúa desde su registro |
| `enable autopilot for 3 hours` | Empieza con una fecha límite |
| `enable autopilot until 14% of the weekly limit` | Se detiene cuando el límite semanal llega al 14 % |
| Esc, luego `how much is left?` | Avance, tiempo restante, qué te espera a ti |
| `turn off autopilot` · `/autopilot:stop` | Hace commit, escribe un informe y un resumen. Un simple `stop` solo pausa |
| `/autopilot:task <goal>` | Un trabajo en un mundo paralelo aislado, luego un informe ([modo tarea](docs/task-mode.md)) |
| `/autopilot:doctor` | Comprueba la instalación y propone una solución para cada problema |

Sigue una ejecución desde el móvil con la [app móvil](remote/README.md), o junto al chat con el [panel](panel/README.md).

Permite los comandos habituales o cambia el modo de permisos (Shift+Tab); si no, autopilot esperará tus aprobaciones. Las ejecuciones largas consumen muchos tokens: para eso están las reglas de límites. Para quitarlo: [Uninstall](docs/guide.md#uninstall).

## FAQ

**¿Qué hace cuando una prueba sigue fallando?**
Prueba otro enfoque y revierte lo que no ayudó. Tras 3 intentos fallidos anota el elemento en "Stuck" con el motivo y pasa a otro trabajo. Nunca debilita ni elimina una prueba o una puerta de calidad para ponerse en verde. Los elementos atascados aparecen en el registro y en el informe final. Si no avanza durante varias paradas seguidas (`idle_limit`, 3 por defecto), el hook Stop apaga el autopilot.

## Documentación

- [Guía](docs/guide.md) (en inglés): configuración, límites, lecciones, seguridad, resolución de problemas, desinstalación, desarrollo
- [Cómo funciona](docs/how-it-works.md) · [Arquitectura](docs/architecture.md) · [Modo tarea](docs/task-mode.md)
- [Seguridad](SECURITY.md) · [Registro de cambios](CHANGELOG.md) · [Contribuir](CONTRIBUTING.md)

## Licencia

[MIT](LICENSE)
