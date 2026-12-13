# Autopilot Remote — la app de autopilot para el móvil

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [**Español**](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Mira qué está haciendo [autopilot](../README.md) y contrólalo desde el móvil: paso actual, avance, plazo, límites de la suscripción, lo que espera tu intervención, el registro completo, y además **envía una instrucción a Claude** o **detén la ejecución**.

## Inicio rápido

1. Instala, en Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. En el proyecto donde corre autopilot, di **«inicia la app de autopilot para el teléfono»** (o ejecuta `/autopilot-remote:start`).
3. En el ordenador se abre una página de emparejamiento. Escanea su código QR con la cámara del teléfono.

El teléfono debe estar en la misma red Wi-Fi que el ordenador, o ambos en [Tailscale](https://tailscale.com) cuando estés fuera de casa.
Usa la app de Android (APK en [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) o cualquier navegador del teléfono.

## Qué puedes hacer

- **Ver** el paso actual, el avance, el plazo, los límites, lo que te espera, el registro y la sesión en vivo (`/api/session`).
- **Dirigir:** enviar una instrucción a Claude, pausar, reanudar o detener la ejecución.
- **Decidir:** aprobar, vetar o preguntar por las decisiones que autopilot tomó por su cuenta.
- **Encender el PC** cuando está apagado, con el opcional [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interfaz en **13 idiomas**, tema claro y oscuro. Sin nube, sin cuenta: un pequeño servidor en tu ordenador.

## Seguridad

El servidor habla HTTP plano (sin TLS) y por defecto escucha en todas las interfaces de red (`0.0.0.0`), así que cualquiera en la misma red puede alcanzarlo. Cada petición va firmada con un token que solo se muestra en tu ordenador (código QR) y nunca viaja por la red, por lo que alguien en la red no puede enviar órdenes ni repetir o alterar peticiones. Pero **nada está cifrado**: el estado, el texto del registro, la sesión en vivo y tus instrucciones pueden ser leídos por quien espíe la red, y en el navegador del teléfono (no en la app de Android) el código de la página no está autenticado, así que un atacante intermedio podría sustituirlo y robar el token. Configuraciones seguras: una red doméstica de confianza, o `--local` (solo 127.0.0.1) detrás de [Tailscale](https://tailscale.com) (`tailscale serve`) u otro túnel/VPN. No expongas nunca el servidor a internet. Detalles: [docs/security.md](docs/security.md).

## Documentación

- [Guía](docs/guide.md) (inglés): emparejamiento, todas las funciones, fuera de casa, opciones del servidor, compilar la app de Android, pruebas
- [Seguridad](docs/security.md) (inglés): modelo de amenazas, flujo de datos, todas las reglas

Documentación completa: [README.md (inglés)](README.md)
