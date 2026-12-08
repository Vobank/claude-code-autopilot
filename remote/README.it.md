# Autopilot Remote — l'app di autopilot per il telefono

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**Italiano**](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Guarda cosa sta facendo [autopilot](../README.md) in questo momento e controllalo dal telefono: passo corrente, avanzamento, scadenza, limiti dell'abbonamento, cosa aspetta te, il log completo, e inoltre **invia un'istruzione a Claude** o **ferma l'esecuzione**.

## Avvio rapido

1. Installa, in Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. Nel progetto in cui gira autopilot, di’ **«avvia l’app per telefono di autopilot»** (oppure esegui `/autopilot-remote:start`).
3. Sul computer si apre una pagina di abbinamento. Inquadra il suo codice QR con la fotocamera del telefono.

Il telefono deve essere sulla stessa rete Wi-Fi del computer, oppure entrambi su [Tailscale](https://tailscale.com) quando sei fuori casa.
Usa l’app Android (APK dalle [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) o qualsiasi browser del telefono.

## Cosa puoi fare

- **Osservare** il passaggio corrente, l’avanzamento, la scadenza, i limiti, ciò che aspetta te, il log e la sessione in diretta (`/api/session`).
- **Guidare:** inviare un’istruzione a Claude, mettere in pausa, riprendere o fermare l’esecuzione.
- **Decidere:** approvare, porre il veto o fare domande sulle scelte che autopilot ha fatto da solo.
- **Accendere il PC** quando è spento, con l’opzionale [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interfaccia in **13 lingue**, tema chiaro e scuro. Nessun cloud, nessun account: un piccolo server sul tuo computer.

## Sicurezza

Ogni richiesta è firmata con un token che non viaggia mai in rete, quindi non può essere riprodotta né alterata. Sulla
rete locale il traffico in sé non è cifrato; fuori casa usa Tailscale. Dettagli: [docs/security.md](docs/security.md).

## Documentazione

- [Guida](docs/guide.md) (inglese): abbinamento, tutte le funzioni, fuori casa, opzioni del server, compilazione dell’app Android, test
- [Sicurezza](docs/security.md) (inglese): modello delle minacce, flusso dei dati, tutte le regole

Documentazione completa: [README.md (inglese)](README.md)
