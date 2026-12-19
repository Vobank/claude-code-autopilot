# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**Italiano**](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Sito web:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/it/index.html) — tutti i plugin Vobank per Claude Code in un unico posto

**Fai lavorare Claude Code sul tuo progetto finché non lo spegni.**
Autopilot pianifica l'architettura prima di scrivere codice, costruisce per fette verticali verificate,
esegue i tuoi controlli di qualità a ogni modifica, chiama un revisore indipendente che smonta il lavoro
pezzo per pezzo, e va avanti per ore, senza dire «Fatto!» dopo venti minuti.

[Come è stato costruito](docs/how-it-was-built.md) (in inglese): chi ha fatto cosa e cosa è andato storto.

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

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="L'app per telefono di autopilot durante un'esecuzione dimostrativa: l'avanzamento sale dal 30% al 100% mentre cambiano il passo corrente e l'ultimo elemento completato" width="300"></p>
<p align="center"><sub>Segui l'esecuzione dal telefono; l'<a href="remote/README.md">app per telefono</a> invia anche istruzioni e può fermarla (progetto dimostrativo).</sub></p>

## Cosa fa

- **Lavora finché non lo fermi.** Un hook Stop rimanda Claude al lavoro. L'esecuzione termina a tua parola, a una scadenza, a un limite di utilizzo, o quando due revisioni indipendenti di fila trovano solo dettagli. Se la sua sessione muore (un crash, un riavvio), la riga di stato lo segnala e dice come riprenderla.
- **Pianifica prima di costruire.** Prima l'architettura e una soglia scritta di criteri verificabili, poi fette verticali verificate.
- **Dimostra il proprio lavoro.** I tuoi controlli di qualità a ogni modifica, un revisore indipendente e una ricevuta di ciò che è stato davvero eseguito.
- **Tiene al sicuro il tuo codice.** Un branch dedicato con tag di rollback, solo commit locali, mai un push, a meno che tu attivi `deliver=pr`: allora pubblica solo quel branch e apre una pull request in bozza da rivedere. Una chiave di firma che chiede una passphrase o un tocco non lo blocca: con `sign=auto` (predefinito) i commit dell'esecuzione vengono creati senza firma, la tua configurazione git resta intatta, e ti dice come firmarli al merge. Ogni avvio verifica prima che le sue protezioni funzionino.
- **Rispetta i tuoi limiti.** Si ferma alle soglie delle 5 ore e settimanale che imposti (70% di default; quella settimanale non vale di domenica per default né nelle 24 ore prima del reset settimanale), o a una cifra che indichi per una singola esecuzione; inoltre distribuisce il consumo perché una finestra non si esaurisca molto prima del reset (il messaggio "use it all" lo toglie per la finestra corrente).

## Installazione

In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Poi riavvia Claude Code ed esegui `/autopilot:try`: un controllo di due minuti per verificare che tutto funzioni. È disponibile anche un
installer guidato ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [dettagli](install/README.md)).

Dopo il primo `enable autopilot`, esegui `/autopilot:doctor`: controlla che i dati sui limiti e l'hook Stop siano configurati e indica una soluzione per ogni problema. Un avviso che i dati sui limiti non ci sono ancora è normale finché la riga di stato non è stata eseguita una volta.

**Requisiti:** Claude Code con supporto ai plugin, bash (su Windows: [Git for Windows](https://git-scm.com/download/win)),
git per il punto di rollback, Python 3 (l'avvio lo usa per registrare la riga di stato che rileva i tuoi limiti e per impostare il tetto dei blocchi; senza di esso i limiti non vengono applicati) e un login claude.ai Pro o Max per le regole sui limiti. Windows, Linux e macOS. La sessione principale usa Opus (Sonnet e Haiku funzionano, peggio); su Fable o Mythos non parte: passa con `/model opus`.

**Aggiornamento da 2.2.x:** il primo avvio in un progetto usato in precedenza viene rifiutato una volta. Autopilot mette da parte
il vecchio stato e stampa un comando che lo rimette a posto.

## Uso

| Di' | Cosa succede |
|---|---|
| `enable autopilot` | Parte, o riprende dal suo registro |
| `enable autopilot for 3 hours` | Parte con una scadenza |
| `enable autopilot until 14% of the weekly limit` | Si ferma quando il limite settimanale arriva al 14% |
| Esc, poi `how much is left?` | Avanzamento, tempo rimasto, cosa aspetta te |
| `turn off autopilot` · `/autopilot:stop` | Fa il commit, scrive un report e un riepilogo. Un semplice `stop` mette solo in pausa |
| `/autopilot:task <goal>` | Un lavoro in un mondo parallelo isolato, poi un report ([modalità task](docs/task-mode.md)) |
| `/autopilot:doctor` | Controlla l'installazione e indica una soluzione per ogni problema |

Segui un'esecuzione dal telefono con l'[app per telefono](remote/README.md), oppure accanto alla chat con il [pannello](panel/README.md).

Consenti i comandi di routine o cambia la modalità dei permessi (Shift+Tab), altrimenti autopilot resta in attesa delle tue approvazioni. Le esecuzioni lunghe consumano molti token: per questo ci sono le regole sui limiti. Per rimuoverlo: [Uninstall](docs/guide.md#uninstall).

## FAQ

**Cosa fa quando un test continua a fallire?**
Prova un approccio diverso e annulla ciò che non è servito. Dopo 3 tentativi falliti registra la voce sotto "Stuck" con il motivo e passa ad altro lavoro. Non indebolisce né elimina mai un test o un controllo di qualità per ottenere il verde. Le voci bloccate compaiono nel log e nel rapporto finale. Se non progredisce per diversi stop di fila (`idle_limit`, 3 per impostazione predefinita), l'hook Stop spegne l'autopilot.

## Documentazione

- [Guida](docs/guide.md) (in inglese): configurazione, limiti, lezioni, sicurezza, risoluzione dei problemi, disinstallazione, sviluppo
- [Come funziona](docs/how-it-works.md) · [Architettura](docs/architecture.md) · [Modalità task](docs/task-mode.md)
- [Sicurezza](SECURITY.md) · [Changelog](CHANGELOG.md) · [Contribuire](CONTRIBUTING.md)

## Licenza

[MIT](LICENSE)
