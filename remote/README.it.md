# Autopilot Remote — l'app di autopilot per il telefono

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [**Italiano**](README.it.md) | [Español](README.es.md) | [Português (Brasil)](README.pt-BR.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Українська](README.uk.md)

Guarda cosa sta facendo [autopilot](../README.md) in questo momento e controllalo dal telefono: passo corrente, avanzamento, scadenza, limiti dell'abbonamento, cosa aspetta te, il log completo, e inoltre **invia un'istruzione a Claude** o **ferma l'esecuzione**.

- **App Android** (APK da [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) oppure **qualsiasi browser del telefono** (si può aggiungere alla schermata Home; su iPhone l'icona della schermata Home ha un proprio spazio di archiviazione, quindi incolla lì una volta il link di abbinamento).
- **Nessun cloud, nessun account:** un piccolo server sul tuo computer (Python 3.9+, solo libreria standard) serve l'app e risponde soltanto ai telefoni abbinati.
- **Funziona anche offline:** se il computer non è raggiungibile, l'app conserva gli ultimi dati, mostra quando sono stati aggiornati l'ultima volta, riprova con pause crescenti (il pulsante «Riprova» subito), e un messaggio inviato resta «in coda» finché Claude non lo riceve, poi «consegnato».
- Anche ogni risposta del computer è firmata; una risposta che non supera il controllo non viene mostrata («risposta non autentica»).
- Interfaccia in **13 lingue**, tema chiaro e scuro.

## Installazione

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Poi, nel progetto in cui gira autopilot, chiedi a Claude: **«start the autopilot phone app»** (oppure esegui `/autopilot-remote:start`). Claude avvia il server in background.

Senza i plugin di Claude Code: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Abbinare il telefono

1. Il server apre da solo, nel browser del computer, una **pagina di abbinamento**. È un file locale privato, `<config>/autopilot-remote/pair.html`, non un indirizzo web: il server non ha un URL di abbinamento. Con `--no-browser` non viene aperta. Con `--local` e senza `--host` i codici QR puntano a 127.0.0.1; imposta quindi `--host` se vuoi che il telefono li scansioni.
2. Inquadra con la fotocamera del telefono il codice QR **Browser** (in alto) e apri il link nel browser (non cercarlo); con *Aggiungi alla schermata Home* ottieni un'icona. Il codice **App Android** è chiuso sotto «Ho installato l'app Android»: installa prima l'APK (pagina Releases → `autopilot-remote-<version>.apk`), altrimenti apre una ricerca sul web.
3. Telefono e computer devono essere sulla stessa rete. Su Windows, se richiesto, consenti Python nel firewall per le **reti private**.

Per scollegare tutti i telefoni, ferma il server e riavvialo con `--new-token`.

## Cosa puoi fare

| Sul telefono | Cosa succede sul computer |
|---|---|
| Guardare lo stato | Legge `.claude/autopilot/on` e `log.md`; limiti da `~/.claude/autopilot-usage`, confrontati con `five_hour_limit` / `weekly_limit` di `autopilot.conf` |
| Inviare un'istruzione | Scrive un file, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (fuori dal progetto, scritto in modo atomico; al massimo 20 non consegnati, di 2000 caratteri ciascuno). Al prossimo arresto, lo stop hook della sessione proprietaria le passa tutte, in ordine e per intero, come messaggio da parte tua a Claude, le rinomina in `.sent` e le elimina al successivo arresto del turno che hanno provocato (se quel motivo va perso, un nuovo turno le riceve di nuovo entro un giorno dalla consegna, contrassegnate come «reinviate»). |
| Stop | Scrive `.claude/autopilot/stop` (lo stesso file usato dallo Stop del pannello di autopilot). Claude termina il passo in corso, fa il commit e riassume. |
| Pausa / Riprendi | Scrive o elimina `.claude/autopilot/paused-user`. Claude termina il passo in corso e attende; Riprendi elimina il file. Se Claude è già inattivo, digita un messaggio qualsiasi sul computer. |
| Aprire il log | Mostra `log.md` (fino agli ultimi 64 KB) |

Per parlare con una sessione che **non** gira in autopilot, usa Remote Control nell'app ufficiale di Claude. Autopilot Remote lo completa con una dashboard a colpo d'occhio e funziona senza un account Claude sul telefono.

## In giro

Il server parla HTTP semplice sulla rete locale. Per raggiungerlo da qualsiasi luogo, aggiungi entrambi i dispositivi a [Tailscale](https://tailscale.com) (gratuito per uso personale, cifrato end-to-end):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` ascolta solo su questo computer (Tailscale serve inoltra lì). `--host` viene ricordato e inserisce questo indirizzo nei codici QR di abbinamento. **Non** esporre il server a Internet con il port forwarding; se usi un tunnel (ad es. Cloudflare Tunnel), proteggilo anche con il controllo degli accessi del tunnel.

## Accendere il PC quando è spento (facoltativo, vobank-wake)

Un computer spento non può rispondere al telefono. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) è un programma a sé: un piccolo aiutante sempre acceso a casa (Raspberry Pi, vecchio telefono Android, NAS) invia il pacchetto Wake-on-LAN. Apri il suo link di abbinamento (`vobank-wake://pair?...`, stampa un codice QR) nell'app Android: la schermata «Computer non raggiungibile» avrà un pulsante **Accendi il PC**, che apre la pagina del relay stesso, dove viene fatta la richiesta firmata; **Dimentica il relay di riattivazione** lo rimuove di nuovo. La PWA lo menziona soltanto (il PC serve la PWA); chi non lo usa non se ne accorge. Finché un relay è salvato, il banner che la pagina principale mostra quando il computer non risponde offre anche **Computer spento? Accendilo**, che apre quella schermata. Nessun dispositivo sempre acceso a casa? La modalità check-in di vobank-wake (il PC va in sospensione invece di spegnersi) non ne ha bisogno; il suo pulsante per il telefono lo fornisce `checkin enable`.

## Opzioni del server

| Opzione | Significato |
|---|---|
| `--project DIR` | Progetto da monitorare; ripetibile. **Sostituisce** l'elenco memorizzato in `~/.claude/autopilot-remote.json`. Predefinito: l'elenco memorizzato, altrimenti la cartella corrente |
| `--add-project DIR` | Aggiunge un progetto all'elenco memorizzato e mantiene gli altri (lo usa la skill di avvio) |
| `--port N` | Porta (predefinita 8787, viene memorizzata) |
| `--local` | Ascolta solo su 127.0.0.1 (dietro Tailscale serve o un tunnel; viene memorizzato); senza `--host` i codici QR puntano a 127.0.0.1 |
| `--lan` | Torna ad ascoltare sulla rete locale (annulla un `--local` memorizzato) |
| `--stop` | Ferma il server in esecuzione su questo computer; per aggiungere un progetto, riavvialo |
| `--host NAME` | Indirizzo per i link di abbinamento: nome/IP o un origin completo come `https://pc.tailnet.ts.net` (viene memorizzato) |
| `--new-token` | Emette un nuovo token; ogni telefono abbinato deve abbinarsi di nuovo |
| `--no-browser` | Non apre automaticamente la pagina di abbinamento (il file viene comunque scritto) |
| `--autostart on\|off\|status` | Avvia il server all'accesso, così la pagina sul telefono funziona sempre quando il PC è acceso (`on`, senza diritti di amministratore); `off` lo rimuove, `status` lo mostra. Un progetto deve essere stato avviato almeno una volta (`/autopilot-remote:start`) |

## Sicurezza

- **Il token non viene mai inviato sulla rete.** Un token casuale a 256 bit (`~/.claude/autopilot-remote.json`, modalità 600) viene condiviso una sola volta tramite il codice QR di abbinamento (nel frammento dell'URL, che i browser non inviano né registrano). Dopo di che ogni chiamata API è firmata: header `X-AR-Time`, `X-AR-Nonce` e `X-AR-Sig` (HMAC-SHA256). Una richiesta è valida 120 s dopo la firma e ogni nonce viene accettato una sola volta; chi origlia sul Wi-Fi vede le firme, non il token, e non può né ripetere né alterare le richieste.
- **Non cifrato, è bene saperlo.** Stato, testo del log e le tue istruzioni viaggiano come HTTP semplice sulla LAN e possono essere letti da chi intercetta il Wi-Fi. Nelle reti di cui non ti fidi, usa Tailscale (cifrato).
- **Nelle reti che non controlli, usa l'app Android invece del browser.** L'app Android include la propria copia della web app e tiene il token in uno spazio privato; la variante browser/schermata Home carica il suo codice dall'indirizzo del computer e tiene il token nella memoria del browser per quell'indirizzo: se il telefono entra poi in un'altra rete in cui un'altra macchina risponde allo stesso indirizzo (Wi-Fi d'albergo), o se qualcuno nel tuo Wi-Fi si spaccia per il tuo computer, quella macchina può servire la propria pagina e leggere il token. Per la variante browser in giro usa HTTPS tramite `tailscale serve`; nelle reti non fidate, nel dubbio revoca con `--new-token`.
- **Nessun endpoint di abbinamento.** Il server scrive `<config>/autopilot-remote/pair.html` come file locale privato e lo apre; `/pair` e `/pair/info` non esistono, quindi un reverse proxy o un tunnel non può rivelare il token.
- **Limitazione:** vengono contate solo le firme errate (20 per indirizzo ogni 10 minuti); una firma valida non viene mai bloccata. Al massimo 32 connessioni (8 per indirizzo), corpo della richiesta fino a 16 KB.
- **Le istruzioni stanno fuori dal progetto:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, un file per messaggio, scritto in modo atomico; al massimo 20 non consegnati, di 2000 caratteri ciascuno. Nulla all'interno del progetto viene trattato come messaggio dal telefono, quindi un repository clonato non può introdurne.
- **Superficie di scrittura ridotta:** il server scrive solo questi file di messaggio e `stop`, `paused-user` (nei progetti che hai indicato, solo mentre autopilot è in esecuzione). Non esegue mai comandi e non legge altri file.
- **Le istruzioni sono input di fiducia per scelta:** chi possiede il token può dire a Claude cosa fare, proprio come digitando nella chat. Tratta la pagina di abbinamento e `~/.claude/autopilot-remote.json` come una password; `--new-token` revoca tutti i telefoni.

Documentazione completa: [README.md (inglese)](README.md)

**Vista della sessione**: la sezione di sola lettura «Sessione (live)» di ogni scheda di progetto (`GET /api/session`, aggiornata ogni 3 s) mostra cosa fa Claude nel terminale: i tuoi input, le risposte di Claude e una riga per ogni chiamata a uno strumento (nome e descrizione). Output dei comandi, contenuto dei file e input degli strumenti non vengono mostrati di proposito, perché lì risiedono i segreti; le chiavi evidenti vengono mascherate. Al meglio delle possibilità: le risposte di Claude possono citare il contenuto dei file. In caso di grande arretrato (più di 400 nuove voci) il server restituisce solo le 400 più recenti senza altre pagine, e la pagina mostra la riga «(voci precedenti saltate)».
