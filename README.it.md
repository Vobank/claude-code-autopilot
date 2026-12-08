# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**Italiano**](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Sito web:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/it/index.html) — tutti i plugin Vobank per Claude Code in un unico posto

**Trasforma Claude Code in un team di ingegneri esperti che lavora finché non lo spegni.** Autopilot pianifica l'architettura prima di scrivere codice, costruisce in slice verticali verificate, esegue i tuoi quality gate a ogni modifica, chiama un revisore indipendente che smonta il lavoro e va avanti per ore, invece di dichiarare «Fatto!» dopo venti minuti.

> Due termini che compaiono più avanti. **Bar** = la definizione di «finito»: un elenco scritto di criteri verificabili per il tuo progetto. **Stop hook** = un hook di Claude Code che scatta quando Claude vuole chiudere il suo turno; Autopilot lo usa per rimandare Claude al lavoro.

## Prima di iniziare

- **Sicurezza di git.** Autopilot crea un nuovo branch `autopilot/YYYYMMDD-HHMM` e vi passa, lì fa il commit delle tue modifiche non committate ai file *tracciati* come «State before autopilot» e imposta il tag di partenza `autopilot-start-YYYYMMDD-HHMM`; il tuo branch resta intatto. Tutto ciò che segue sono soltanto commit locali, non viene mai fatto alcun push. Con `roll everything back` torni al tag. Senza repository esegue `git init` in locale (mai nella home né nella radice di un file system), crea un `.gitignore` se manca e fa il commit dei file del progetto come punto di partenza (i segreti restano non tracciati); senza git non c'è un punto di ripristino. `.claude/autopilot/` (il suo stato) viene aggiunto a `.git/info/exclude`.
- **Impostazioni che vengono modificate.** `~/.claude/settings.json`: imposta `statusLine` (quella esistente viene salvata e continua a essere mostrata); il suo script della barra di stato viene copiato in `~/.claude/hooks/`. Il `.claude/settings.local.json` del progetto: imposta `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` su `"1000"` (solo per questo progetto) e inoltre `statusLine`, se le impostazioni condivise del progetto ne definiscono una propria. Claude Code potrebbe chiederti il permesso. Il `.claude/settings.json` condiviso di un progetto non viene mai modificato. Elenco completo e disinstallazione: [README.md](docs/guide.md#uninstall).
- **Prima esecuzione.** L'impostazione del block cap vale solo per le nuove sessioni, quindi la primissima esecuzione può fermarsi dopo circa 8 giri: digita `claude --continue` e si riparte.

## Installazione

**Installer guidato** (controlla il sistema, plugin a scelta, prova a vuoto con `--dry-run`): da scaricare da `https://github.com/Vobank/claude-code-autopilot/releases/latest/download/install.sh` (Windows: `install.ps1`); leggilo, poi esegui `bash install.sh`. Dettagli in [install/README.md](install/README.md). Esegue soltanto i comandi `claude plugin ...` qui sotto.

**Oppure a mano.** In Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Da una shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Aggiornamento da 2.2.x o precedenti:** il primo `enable autopilot` in un progetto in cui hai già lavorato viene rifiutato una volta: autopilot continua solo lo stato che ha registrato lui stesso avviandosi su questo computer. Sposta i vecchi file di `.claude/autopilot`, senza leggerli, in `~/.claude/autopilot-untrusted/` e mostra un comando che li rimette a posto. Eseguilo (oppure no, per ricominciare da zero) e di' di nuovo `enable autopilot`.

### Provalo

Apri un progetto qualsiasi in Claude Code e scrivi:

```
enable autopilot for 1 hour
```

Dopo un'ora si ferma da solo; per terminare prima, di' `turn off autopilot` (un semplice `stop` mette solo in pausa).

Facoltativo: `/plugin install autopilot-panel@vobank` aggiunge un pannello live accanto alla chat (vedi [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` aggiunge un piccolo server locale e un'app per seguire e controllare l'esecuzione dal telefono (vedi [remote/README.md](remote/README.md)).

**Requisiti:** Claude Code; bash (integrato su macOS/Linux, su Windows [Git for Windows](https://git-scm.com/download/win)); git è facoltativo (punto di ripristino). Le regole sui limiti richiedono un login claude.ai Pro/Max: solo così Claude Code segnala il consumo dei limiti. macOS: supportato dalla versione 2.2.0 (con /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Uso

| Di' | Cosa succede |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Si avvia. Se esiste un log, riprende da dove si era fermato |
| `autopilot for 3 hours` · `autopilot until 8 am` | Si avvia con una scadenza; l'hook si spegne puntuale |
| Esc → `how much is left?` · `/autopilot:status` | Avanzamento in %, tempo rimasto come intervallo, i blocchi aperti più grandi, cosa aspetta te, limiti. Il lavoro continua |
| `turn off autopilot` · `/autopilot:stop` | Un semplice `stop` mette solo in pausa (il messaggio successivo riprende). Salva, fa il commit e riassume: cosa è fatto, decisioni da verificare, cosa aspetta te |
| `roll everything back` | Mostra cosa andrebbe perso e, dopo la tua conferma, torna al tag `autopilot-start-…`. Il tuo branch resta intatto |
| `remove autopilot completely` | Rimuove l'hook, ripristina la tua barra di stato ed elimina i file |

Le frasi di attivazione restano in inglese. La parola «autopilot» è obbligatoria: formulazioni senza di essa («fai da solo») non lo avviano, così nessuno innesca per sbaglio un'esecuzione senza fine. Con Shift+Tab cambia la modalità dei permessi, così Autopilot non resta in attesa di conferme.

## Come si svolge un'esecuzione

1. **Discover:** legge il codice, esegue build e test, confronta 2–3 progetti simili, individua i quality gate.
2. **Bar:** 10–30 criteri verificabili per un prodotto professionale finito.
3. **Architettura:** proporzionata alla dimensione del progetto, con ADR e almeno due opzioni reali per le decisioni difficili da annullare.
4. **Pre-mortem:** ogni risposta diventa una voce del piano.
5. **Walking skeleton**, poi **slice verticali**; ogni slice soddisfa la Definition of Done prima del commit.
6. **Review rigorosa** quando il piano si svuota e ogni poche ore. Se due review rigorose di fila trovano solo bagatelle, Autopilot si spegne da solo e lo dice con onestà.

Tutto è in `.claude/autopilot/log.md`; il log sopravvive alla compattazione del contesto e l'esecuzione successiva riparte da lì.

## Risultati di Arena

<!-- ARENA:TABLE -->

Arena è un benchmark di Autopilot contro Claude Code puro su 5 compiti; i risultati vengono pubblicati dopo la prima esecuzione completa: [arena/README.md](arena/README.md). Metodo e limiti: [docs/arena-report.md](docs/arena-report.md).

## Limiti dell'abbonamento

| Situazione | Comportamento |
|---|---|
| Limite di 5 ore ≥ 70 % | Non parte. Se viene superato durante il lavoro: Autopilot termina o scarta la modifica in corso, fa il commit e indica l'ora del reset |
| Limite settimanale ≥ 70 % | Chiede prima; solo la risposta `yes-yes-yes` (maiuscole/minuscole, spazi e trattini non contano) lo sblocca per un'esecuzione |
| Domenica o reset settimanale tra < 24 h | La regola settimanale non si applica |
| Nessun dato sui limiti (login con chiave API, primi secondi di una sessione) | Regole sui limiti inattive; Autopilot lo dice all'avvio |

## Configurazione

File facoltativo `~/.claude/autopilot.conf` (valori predefiniti indicati):

| Nome | Predefinito | Significato |
|---|---|---|
| `five_hour_limit` | `70` | Soglia del limite di 5 ore in %; `0` disattiva la regola |
| `weekly_limit` | `70` | Soglia del limite settimanale in %; `0` disattiva la regola |
| `weekly_free_days` | `7` | Giorni della settimana senza regola settimanale, 1 = lun … 7 = dom, separati da spazi; vuoto = nessuno |
| `idle_limit` | `3` | Tentativi di stop senza progressi prima che Autopilot si spenga; `0` disattiva |
| `stale_minutes` | `30` | Minuti dopo i quali una sessione proprietaria silenziosa è considerata scomparsa (allora un nuovo «enable autopilot» può subentrare); `0` = mai |
| `lang` | `en` | Lingua del pannello (13 codici: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; alias `zh`, `pt`); la barra di stato conosce solo `en` e `ru` |

## Sicurezza

- **Niente di irreversibile.** Nessun push, deploy, eliminazione fuori dal progetto, acquisto o messaggio. Questi passi finiscono nel log sotto «Waiting for you».
- **Ripristino e branch.** Autopilot crea per prima cosa il branch `autopilot/YYYYMMDD-HHMM`, vi fa il commit delle tue modifiche non committate ai file *tracciati* come «State before autopilot» e imposta il tag `autopilot-start-…`. Il tuo branch originale resta intatto. Ogni passo è un commit locale a sé, solo dei file modificati (mai `git add -A`).
- **Nessuna credenziale reale.** Nessun account reale, chiave API, API a pagamento o sistema di produzione; nulla viene installato globalmente. Per esecuzioni lunghe senza supervisione, un container o una VM è la scelta più sicura.
- **Onestà.** Allentare test o gate, spuntare caselle senza verificare e gonfiare l'avanzamento sono espressamente vietati.
- **Protezione dall'inattività.** Tre tentativi di stop di fila senza progressi spengono Autopilot.

Documentazione completa: [README.md (inglese)](README.md).
