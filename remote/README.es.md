# Autopilot Remote — la app de autopilot para el móvil

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [**Español**](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Українська](README.uk.md)

Mira qué está haciendo [autopilot](../README.md) y contrólalo desde el móvil: paso actual, avance, plazo, límites de la suscripción, lo que espera tu intervención, el registro completo, y además **envía una instrucción a Claude** o **detén la ejecución**.

- **App Android** (APK en [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) o **cualquier navegador del móvil** (se puede añadir a la pantalla de inicio; en iPhone el icono de inicio tiene su propio almacenamiento, así que pega el enlace de emparejamiento en él una vez).
- **Sin nube, sin cuenta:** un pequeño servidor en tu ordenador (Python 3.9+, solo biblioteca estándar) sirve la app y responde únicamente a móviles emparejados.
- **Consciente de la conexión:** si no se puede llegar al ordenador, la app conserva los últimos datos, indica cuándo se actualizaron por última vez, reintenta con pausas crecientes (el botón Reintentar lo hace al instante) y un mensaje enviado figura como «en cola» hasta que Claude lo recibe, y luego como «entregado».
- Cada respuesta del ordenador también va firmada; una respuesta que no pasa la comprobación no se muestra («respuesta no auténtica»).
- Interfaz en **13 idiomas**, tema claro y oscuro.

## Instalación

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Después, en el proyecto donde corre autopilot, pide a Claude **«start the autopilot phone app»** (o ejecuta `/autopilot-remote:start`). Claude inicia el servidor en segundo plano.

Sin plugins de Claude Code: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Emparejar el móvil

1. El servidor abre solo una **página de emparejamiento** en el navegador del ordenador. Es un archivo local privado, `<config>/autopilot-remote/pair.html`, no una dirección web: el servidor no tiene URL de emparejamiento. Usa `--no-browser` para no abrirla. Con `--local` y sin `--host`, los códigos QR apuntan a 127.0.0.1, así que define `--host` si el móvil debe escanearlos.
2. Escanea el código QR del **navegador** (el primero) con la cámara del móvil y abre el enlace en el navegador (no lo busques); usa *Añadir a la pantalla de inicio* para tener un icono. El código de la **app Android** está plegado bajo «Tengo la app de Android instalada»: instala antes el APK (página de Releases → `autopilot-remote-<version>.apk`); sin él abre una búsqueda web.
3. El móvil y el ordenador deben estar en la misma red. En Windows, permite Python en el cortafuegos para **redes privadas** cuando se te pida.

Para desemparejar todos los móviles, detén el servidor e inícialo de nuevo con `--new-token`.

## Qué puedes hacer

| En el móvil | Qué ocurre en el ordenador |
|---|---|
| Ver el estado | Lee `.claude/autopilot/on` y `log.md`; los límites salen de `~/.claude/autopilot-usage`, frente a `five_hour_limit` / `weekly_limit` de `autopilot.conf` |
| Enviar una instrucción | Escribe un archivo, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (fuera del proyecto, escrito de forma atómica; como máximo 20 sin entregar, de 2000 caracteres cada una). En su siguiente parada, el hook Stop de la sesión propietaria se las entrega a Claude, en orden y completas, como un mensaje tuyo, las renombra a `.sent` y las borra en la siguiente parada del turno que iniciaron (si ese motivo se perdió, un turno nuevo las recibe otra vez, marcadas como «reenviado», dentro del día siguiente a la entrega). |
| Detener | Escribe `.claude/autopilot/stop` (el mismo archivo que usa el Stop del panel de autopilot). Claude termina el paso actual, hace commit y resume. |
| Pausa / Reanudar | Escribe o borra `.claude/autopilot/paused-user`. Claude termina el paso actual y espera; Reanudar borra el archivo. Si Claude ya está inactivo, escribe cualquier mensaje en el ordenador. |
| Abrir el registro | Muestra `log.md` (hasta los últimos 64 KB) |

Para hablar con una sesión que **no** está en autopilot, usa Remote Control en la app oficial de Claude. Autopilot Remote lo complementa con un panel de un vistazo y funciona sin cuenta de Claude en el móvil.

## Fuera de casa

El servidor habla HTTP simple en tu red local. Para llegar a él desde cualquier lugar, pon ambos dispositivos en [Tailscale](https://tailscale.com) (gratis para uso personal, cifrado de extremo a extremo):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` escucha solo en este ordenador (Tailscale serve reenvía hacia él). `--host` se recuerda y pone esa dirección en los códigos QR de emparejamiento. **No** expongas el servidor a internet público con redirección de puertos; si usas un túnel (p. ej. Cloudflare Tunnel), protégelo además con el control de acceso del túnel.

## Encender el PC cuando está apagado (opcional, vobank-wake)

Un ordenador apagado no puede responder al teléfono. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) es un programa aparte: un pequeño ayudante siempre encendido en casa (Raspberry Pi, móvil Android viejo, NAS) envía el paquete Wake-on-LAN. Abre su enlace de emparejamiento (`vobank-wake://pair?...`, imprime un código QR) en la app de Android y la pantalla «No se puede acceder al ordenador» muestra un botón **Encender el PC** que abre la página propia del relé, donde se hace la petición firmada; **Olvidar el relé de activación** lo quita. La PWA solo lo menciona (el PC sirve la PWA); si no lo usas, nada cambia. Mientras haya un relé guardado, el aviso que muestra la página principal cuando el ordenador no responde muestra también **¿Ordenador apagado? Enciéndelo**, que abre esa pantalla. ¿Sin un dispositivo siempre encendido en casa? El modo check-in de vobank-wake (el PC se suspende en vez de apagarse) no lo necesita; su propio botón para el móvil lo da `checkin enable`.

## Opciones del servidor

| Opción | Significado |
|---|---|
| `--project DIR` | Proyecto a vigilar; repetible. **Reemplaza** la lista recordada en `~/.claude/autopilot-remote.json`. Por defecto: la lista recordada o, si no, la carpeta actual |
| `--add-project DIR` | Añade un proyecto a la lista recordada sin quitar los demás (lo usa la skill de inicio) |
| `--port N` | Puerto (por defecto 8787, se recuerda) |
| `--local` | Escucha solo en 127.0.0.1 (tras Tailscale serve o un túnel; se recuerda); sin `--host`, los QR apuntan a 127.0.0.1 |
| `--lan` | Vuelve a escuchar en la red local (deshace un `--local` recordado) |
| `--stop` | Detiene el servidor que corre en este ordenador; vuelve a iniciarlo para añadir un proyecto |
| `--host NAME` | Dirección para los enlaces de emparejamiento: un nombre/IP o un origen completo como `https://pc.tailnet.ts.net` (se recuerda) |
| `--new-token` | Emite un token nuevo; todos los móviles emparejados deben emparejarse otra vez |
| `--no-browser` | No abre la página de emparejamiento automáticamente (el archivo se escribe igualmente) |
| `--autostart on\|off\|status` | Iniciar el servidor al iniciar sesión, para que la página del teléfono funcione siempre que el PC esté encendido (`on`, sin permisos de administrador); `off` lo quita, `status` lo muestra. Requiere haber iniciado un proyecto una vez (`/autopilot-remote:start`) |

## Seguridad

- **El token nunca viaja por la red.** Un token aleatorio de 256 bits (`~/.claude/autopilot-remote.json`, modo 600) se comparte una sola vez mediante el QR de emparejamiento (en el fragmento de la URL, que los navegadores nunca envían ni registran). Después, cada llamada a la API se firma: cabeceras `X-AR-Time`, `X-AR-Nonce` y `X-AR-Sig` (HMAC-SHA256). Una petición es válida 120 s tras firmarse y cada nonce se acepta una sola vez, así que quien escuche el Wi-Fi ve firmas, no el token, y no puede repetir ni alterar peticiones.
- **No está cifrado: ten en cuenta.** El estado, el texto del registro y tus instrucciones viajan en HTTP simple por la LAN y pueden ser leídos por alguien que espíe el Wi-Fi. En redes de las que no te fías, usa Tailscale (cifrado).
- **Usa la app Android en lugar del navegador en redes que no controlas.** La app Android lleva su propia copia de la app web y guarda el token en su almacenamiento privado; el navegador/pantalla de inicio carga su código desde la dirección del ordenador y guarda el token en el almacenamiento del navegador de esa dirección: si el móvil se une luego a otra red donde otra máquina responde en la misma dirección (el Wi-Fi de un hotel), o alguien suplanta tu ordenador, esa máquina puede servir su propia página y leer el token. Para la versión de navegador fuera de casa, usa HTTPS mediante `tailscale serve`; en redes no fiables, revoca con `--new-token` si tienes dudas.
- **Sin endpoint de emparejamiento.** El servidor escribe `<config>/autopilot-remote/pair.html` como archivo local privado y lo abre; `/pair` y `/pair/info` no existen, así que un proxy inverso o un túnel no pueden filtrar el token.
- **Limitación:** solo se cuentan las firmas fallidas (20 por dirección cada 10 minutos); una firma válida nunca se bloquea. Máximo 32 conexiones (8 por dirección), cuerpo de petición de hasta 16 KB.
- **Las instrucciones viven fuera del proyecto:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, un archivo por mensaje, escrito de forma atómica; como máximo 20 sin entregar, de 2000 caracteres. Nada dentro del proyecto se trata como mensaje del móvil, así que un repositorio clonado no puede plantar uno.
- **Superficie de escritura estrecha:** el servidor solo escribe esos archivos de mensaje y `stop`, `paused-user` (en los proyectos que indicaste, solo mientras autopilot funciona). Nunca ejecuta comandos ni lee otros archivos.
- **Las instrucciones son entrada de confianza por diseño:** quien tenga el token puede decirle a Claude qué hacer, igual que escribiendo en el chat. Trata la página de emparejamiento y `~/.claude/autopilot-remote.json` como una contraseña; `--new-token` revoca todos los móviles.

Documentación completa: [README.md (inglés)](README.md)

**Vista de sesión**: la sección de solo lectura «Sesión (en vivo)» de cada proyecto (`GET /api/session`, se actualiza cada 3 s) muestra lo que Claude hace en la terminal: tus mensajes, sus respuestas y una línea por llamada a herramienta (nombre y descripción). A propósito no muestra salidas de comandos, contenido de archivos ni entradas de herramientas, porque ahí viven los secretos; las claves evidentes se enmascaran. Es un esfuerzo razonable: las propias respuestas de Claude pueden citar contenido de archivos. Con un atraso grande (más de 400 entradas nuevas) el servidor devuelve solo las 400 más recientes, sin más páginas, y la página muestra la línea «(entradas anteriores omitidas)».
