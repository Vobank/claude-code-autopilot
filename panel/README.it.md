# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**Italiano**](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Un pannello live per il plugin [autopilot](../README.md), che Claude Code disegna accanto alla chat: nel terminale, nell'app desktop, in VS Code e nell'app mobile di Claude (tramite Remote Control).

Mostra:

- se Autopilot è in esecuzione in questo progetto, quale sessione possiede l'esecuzione e il tempo mancante alla scadenza;
- l'obiettivo, a cosa sta lavorando adesso l'esecuzione, l'ultimo passo completato e l'avanzamento, letti da `.autopilot/log.md` (per un'esecuzione avviata da una versione precedente del plugin, da `.claude/autopilot/log.md`);
- il limite di 5 ore e quello settimanale come barre, con la soglia a cui Autopilot si ferma e il tempo mancante al reset;
- pulsanti per modificare le soglie (`five_hour_limit`, `weekly_limit`, `idle_limit`), salvate direttamente in `~/.claude/autopilot.conf` (commenti e altre righe restano intatti);
- un pulsante **Stop autopilot** (solo nella sessione che possiede l'esecuzione): scrive il file separato `.claude/autopilot/stop` (`stop=1`). Al prossimo arresto della sessione, lo stop hook spegne l'esecuzione; il passo in corso viene concluso, committato e riassunto. Nulla viene interrotto a metà di una modifica;
- una notifica quando l'esecuzione termina da sola o aggiunge una voce sotto «Waiting for you» (con Remote Control arriva sul tuo telefono).

Il pannello si apre da solo quando parte una sessione in un progetto con Autopilot attivo. Aprilo in qualsiasi momento con `/autopilot-panel`. Le etichette seguono `lang=` in `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; alias `zh`, `pt`; qualsiasi altro valore dà `en`).

## Installazione

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Serve una versione di Claude Code con plugin a hook funzionali (2.1.330 o successiva); il pannello funziona insieme al plugin `autopilot` o a un'installazione autonoma di Autopilot. Legge soltanto i file in `.claude/autopilot/` e `.autopilot/` del progetto e scrive esattamente tre cose: `autopilot.conf`, quando premi un pulsante di soglia; `.claude/autopilot/stop`, quando premi Stop; e `~/.claude/autopilot-usage` dopo ogni turno, a partire dai valori dei limiti che Claude Code segnala per quella sessione. In questo modo i dati sui limiti dell'hook restano aggiornati dove non c'è una barra di stato del terminale (app desktop, VS Code, mobile). Non effettua alcuna chiamata di rete.

## Sviluppo

```
claude plugin validate panel
claude plugin test panel
```

Documentazione completa: [README.md (inglese)](README.md).
