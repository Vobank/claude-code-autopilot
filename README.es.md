# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [**Español**](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Sitio web:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/es/index.html) — todos los plugins de Vobank para Claude Code en un solo lugar

**Convierte Claude Code en un equipo de ingeniería sénior que trabaja hasta que lo apagues.** Autopilot planifica la arquitectura antes de escribir código, construye en rebanadas verticales verificadas, ejecuta tus quality gates en cada cambio, llama a un revisor independiente que desmonta el trabajo y sigue durante horas, sin un «¡Listo!» a los veinte minutos.

> Dos términos que aparecen más abajo. **Bar** = la definición de «terminado»: una lista escrita de criterios comprobables para tu proyecto. **Stop hook** = un hook de Claude Code que se ejecuta cuando Claude intenta terminar su turno; autopilot lo usa para devolver a Claude al trabajo.

## Antes de ejecutarlo

- **Seguridad de Git.** Autopilot crea y cambia a una rama nueva `autopilot/YYYYMMDD-HHMM`, confirma allí tus cambios sin confirmar en archivos *rastreados* como «State before autopilot» y etiqueta el inicio como `autopilot-start-YYYYMMDD-HHMM`; tu propia rama no se toca. Todo lo posterior son solo commits locales: nunca hace push. Di `roll everything back` para volver a la etiqueta. Si no hay repositorio, ejecuta `git init` en local (nunca en tu directorio personal ni en la raíz del sistema de archivos), crea un `.gitignore` si no existe y confirma los archivos del proyecto como punto de partida (los secretos quedan sin rastrear); sin git no hay punto de reversión. `.claude/autopilot/` (su estado) se añade a `.git/info/exclude`.
- **Ajustes que modifica.** `~/.claude/settings.json`: define `statusLine` (si ya había una, se guarda y se sigue mostrando); su script de línea de estado se copia a `~/.claude/hooks/`. El `.claude/settings.local.json` del proyecto: define `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` como `"1000"` (solo en este proyecto) y también `statusLine` cuando los ajustes compartidos del proyecto definen el suyo. Claude Code puede pedirte permiso. El `.claude/settings.json` compartido del proyecto nunca se edita. Lista completa y desinstalación: [README.md](docs/guide.md#uninstall).
- **Primera ejecución.** El ajuste del límite de bloqueos solo se aplica a las sesiones nuevas, así que la primera ejecución puede detenerse tras unas 8 rondas: escribe `claude --continue` y sigue.

## Instalación

En Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Desde una shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Actualizar desde 2.2.x o anterior:** el primer `enable autopilot` en un proyecto donde ya trabajaste se rechaza una vez: autopilot solo continúa el estado que él mismo registró al arrancar en este ordenador. Mueve los archivos antiguos de `.claude/autopilot`, sin leerlos, a `~/.claude/autopilot-untrusted/` y muestra un comando que los devuelve. Ejecútalo (o no, para empezar de cero) y vuelve a decir `enable autopilot`.

### Pruébalo

Abre cualquier proyecto en Claude Code y escribe:

```
enable autopilot for 1 hour
```

Se detiene solo al cabo de una hora; para terminar antes, di `turn off autopilot` (un simple `stop` solo pausa).

Opcional: `/plugin install autopilot-panel@vobank` añade un panel en vivo junto al chat (ver [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` añade un pequeño servidor local y una app para seguir la ejecución y controlarla desde el móvil (ver [remote/README.md](remote/README.md)).

**Requisitos:** Claude Code; bash (integrado en macOS/Linux; en Windows, [Git for Windows](https://git-scm.com/download/win)); git es opcional (punto de reversión). Las reglas de límites necesitan una sesión claude.ai Pro/Max: solo entonces Claude Code informa del uso de los límites. macOS: compatible desde la versión 2.2.0 (con /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Uso

| Di | Qué ocurre |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Arranca. Si existe un log, continúa donde lo dejó |
| `autopilot for 3 hours` · `autopilot until 8 am` | Arranca con fecha límite; el hook lo apaga a tiempo |
| Esc → `how much is left?` · `/autopilot:status` | Preparación en %, horas restantes como rango, bloques principales pendientes, lo que espera por ti, límites. El trabajo continúa |
| `turn off autopilot` · `/autopilot:stop` | Un simple `stop` solo pausa (el siguiente mensaje reanuda). Guarda, hace commit y resume: lo hecho, decisiones por revisar, lo que espera por ti |
| `roll everything back` | Muestra lo que se perdería y, tras tu confirmación, vuelve a la etiqueta `autopilot-start-…`. Tu propia rama no se toca |
| `remove autopilot completely` | Elimina el hook, restaura tu línea de estado y borra sus archivos |

Las frases de activación se mantienen en inglés. La palabra «autopilot» es obligatoria: frases sin ella («hazlo tú solo») no lo activan, para que nadie lance una ejecución interminable por accidente. Cambia el modo de permisos con Shift+Tab para que autopilot no se quede esperando aprobaciones.

## Cómo es una ejecución

1. **Discover:** lee el código, ejecuta build y tests, compara 2–3 proyectos similares, detecta los quality gates.
2. **Bar:** 10–30 criterios verificables de un producto profesional terminado.
3. **Arquitectura** a la medida del proyecto, con ADR y al menos dos opciones reales para cada decisión difícil de revertir.
4. **Pre-mortem:** cada respuesta se convierte en un elemento del plan.
5. **Walking skeleton** y después **rebanadas verticales**; cada una cumple la Definition of Done antes de su commit.
6. **Revisión estricta** cuando el plan se vacía y cada pocas horas. Si dos revisiones estrictas seguidas solo encuentran detalles menores, autopilot se apaga solo y lo dice con honestidad.

Todo queda en `.claude/autopilot/log.md`; el log sobrevive a la compactación del contexto y la siguiente ejecución continúa desde él.

## Límites de la suscripción

| Situación | Comportamiento |
|---|---|
| Límite de 5 horas ≥ 70 % | No arranca. Si se supera durante el trabajo: termina o revierte el cambio actual, hace commit e indica cuándo se restablece |
| Límite semanal ≥ 70 % | Pregunta antes; solo la respuesta `yes-yes-yes` (da igual mayúsculas, espacios y guiones) lo desbloquea, para una ejecución |
| Domingo, o el reinicio semanal está a < 24 h | La regla semanal no se aplica |
| Sin datos de límites (login con API key, primeros segundos de una sesión) | Reglas de límites inactivas; autopilot lo avisa al arrancar |

## Configuración

Archivo opcional `~/.claude/autopilot.conf` (se muestran los valores por defecto):

| Nombre | Por defecto | Significado |
|---|---|---|
| `five_hour_limit` | `70` | Umbral del límite de 5 horas, %; `0` desactiva la regla |
| `weekly_limit` | `70` | Umbral del límite semanal, %; `0` desactiva la regla |
| `weekly_free_days` | `7` | Días de la semana sin regla semanal, 1 = lun … 7 = dom, separados por espacios; vacío = ninguno |
| `idle_limit` | `3` | Intentos de parada sin progreso antes de que autopilot se apague; `0` lo desactiva |
| `stale_minutes` | `30` | Minutos de silencio tras los que la sesión propietaria se da por desaparecida (un nuevo «enable autopilot» puede tomar el relevo); `0` = nunca |
| `lang` | `en` | Idioma del panel (13 códigos: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; alias `zh`, `pt`); la barra de estado solo `en` o `ru` |

## Seguridad

- **Nada irreversible.** Ni push, ni despliegues, ni borrados fuera del proyecto, ni compras ni mensajes. Esos pasos van a «Waiting for you» en el log.
- **Reversión y rama.** Autopilot crea primero la rama `autopilot/YYYYMMDD-HHMM`, hace allí commit de tus cambios sin confirmar en archivos *rastreados* como «State before autopilot» y pone la etiqueta `autopilot-start-…`. Tu rama original no se toca. Cada paso es un commit local propio, solo de los archivos modificados (nunca `git add -A`).
- **Sin credenciales reales.** No usa tus cuentas reales, claves de API, APIs de pago ni sistemas de producción, y no instala nada globalmente. Para ejecuciones largas sin supervisión, lo más seguro es un contenedor o una VM.
- **Honestidad.** Está expresamente prohibido debilitar tests o gates, marcar casillas sin verificar e inflar la preparación.
- **Protección contra vueltas en vacío.** Tres intentos de parada seguidos sin progreso apagan autopilot.

Documentación completa: [README.md (inglés)](README.md).
