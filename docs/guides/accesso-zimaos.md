---
title: Accesso amministrativo a ZimaOS
lastUpdated: 2026-11-16
knowledge:
  - intent
  - observed
  - decision
verified_against_commit: f14dd584d3f9d28a9893f170d2f2a476c53c9ca9
sources:
  - "host-admin/admin.py | cabca19609ff5ea2347c875e2ffd426774a0c01c"
  - "host-admin/client.py | 20494ee024288e2b0841f02eef1bab9556e0a361"
  - "zimaos-compose.yml | 213371a54d7826cc057a4970bb34f60038541631"
  - "tests/smoke_zima_admin.py | 81b632d9f281453e527e657ebb44475470351d22 | lines 225-275"
---

# Accesso amministrativo a ZimaOS

L'agent richiede un comando da devbox; l'utente lo controlla e lo approva nel proprio terminale. `watch` evita di copiare gli ID e di reinserire la password sudo a ogni comando. **Non abilita esecuzione automatica.**

Questa è la procedura canonica per agent e utente. Per l'installazione generale di devbox vedi [GUIDA-ZIMAOS.md](../../GUIDA-ZIMAOS.md).

## Requisiti e scelta di sicurezza

Il requisito concordato è mantenere password e chiave SSH fuori dalla portata dell'agent. Per questo si usano **due servizi nello stesso Compose/app ZimaOS**, non un container privilegiato:

| Componente | Compito | Accesso |
|---|---|---|
| `omp-devbox` | L'agent crea richieste e legge risultati con `zima-host` | Solo directory condivisa `/zima-exchange` |
| `zima-admin` | Mostra le richieste, riceve approvazione e password, esegue via SSH | `/exchange` condivisa e `/private` riservata |
| Utente | Controlla destinazione, argomenti e privilegi di ogni richiesta | Terminale personale sull'host ZimaOS |

Devbox dispone di sudo **interno al container**: non è il sudo dell'host e non deve consentire accesso ai dati privati. Non montare in devbox `/private`, directory superiori che la contengono, socket Docker o namespace host; non usare modalità privilegiata. `zima-admin` non pubblica porte e non monta il socket Docker. Questo confine non protegge da amministratori dell'host o vulnerabilità del kernel/runtime.

La modalità `watch` è stata scelta per ridurre il copia-incolla conservando la conferma per ogni comando. La password è tenuta nella memoria del processo amministrativo, non scritta nei file di configurazione o nei risultati. Non inserirla mai in chat, argomenti, variabili d'ambiente, pannello condiviso, `omp-session send` o tool dell'agent.

## Utente: uso quotidiano

### 1. Collegati all'host, non a devbox

Dal terminale personale del PC, per l'installazione configurata in questa conversazione:

```bash
ssh dblollo@192.168.1.12
```

Questo accede a **ZimaOS sulla porta 22**. La porta **2233** pubblica invece l'SSH di **devbox**: non usarla per amministrare l'host. Se account o IP cambiano, sostituiscili nell'esempio; se cambia la porta SSH dell'host, usa `ssh -p PORTA`.

Non presumere che la dashboard abbia un terminale host o un pulsante chiamato Reinstall: i controlli dipendono dalla versione. Una sessione SSH personale sull'host è sufficiente.

Copia **solo il comando nel riquadro**, mai il prompt `dblollo@ZimaCube:... ➜ $` o l'output precedente. Esegui un riquadro alla volta: durante la configurazione il copia-incolla multilinea ha unito comandi e prompt.

### 2. Avvia watch e lascia il terminale aperto

```bash
sudo docker exec -it zima-admin zima-admin watch
```

Il primo `sudo` riguarda Docker sull'host e può chiedere una password prima dell'avvio di `watch`. È distinto dal prompt della password sudo remota, richiesto da `watch` alla prima operazione privilegiata.

### 3. Approva le richieste quando compaiono

Prima di rispondere controlla `Destination`, `sudo` ed **ogni elemento di `Exact argv`**.

| Risposta al prompt di approvazione | Effetto |
|---|---|
| `y` + Invio | Esegue esattamente la richiesta mostrata |
| `n` + Invio | Rifiuta senza autenticazione né esecuzione |
| Solo Invio | Lascia pendente e salta per il resto della sessione watch |

Alla prima richiesta con `sudo: True`, inserisci la password dell'account ZimaOS **solo nel terminale**: non viene mostrata. Le richieste senza sudo non la richiedono.

La cache in memoria viene riutilizzata per le richieste sudo successive. Il limite di riuso è **15 minuti dall'ultimo utilizzo della password**; viene svuotata dopo un fallimento di autenticazione riconosciuto e all'uscita. Non è la cache sudo del terminale: ogni esecuzione remota invalida il timestamp sudo prima e dopo il comando.

La scadenza viene controllata nel ciclo di attesa e prima del riuso, non da un timer indipendente: mentre il processo aspetta una risposta al prompt o un comando remoto, la password può restare in memoria oltre il limite. Svuotare la cache rimuove il riferimento Python, non garantisce l'azzeramento dei byte in RAM.

Per una durata diversa, specifica ad esempio `--idle-minutes 5` dopo `watch`. Non avviare più sessioni di approvazione sullo stesso scambio.

### 4. Termina la sessione

Quando compare `Waiting for requests`, digita `q` e premi Invio. Puoi anche usare Ctrl-C; se interrompi durante un comando, verifica lo stato dell'host prima di riprovarlo: interrompere SSH non garantisce l'annullamento dell'operazione remota.

Riavviando `watch`, le richieste saltate con Invio tornano visibili. In alternativa puoi approvarne una sola, sostituendo `ID_RICHIESTA` con l'ID restituito all'agent:

```bash
sudo docker exec -it zima-admin zima-admin approve ID_RICHIESTA
```

In questa modalità digita `APPROVE` o `REJECT`, non `y`/`n`. Un'altra risposta annulla e lascia pendente la richiesta. La password non viene mantenuta tra invocazioni di `approve`.

## Agent: procedura da devbox

1. Verifica il canale senza accedere all'host:

   ```bash
   zima-host list
   ```

   `No requests.` è un esito normale. Un errore su `/zima-exchange` richiede di correggere mount/deployment, non di creare una directory locale sostitutiva.

2. Richiedi un comando mirato, senza segreti. Per il primo controllo non privilegiato:

   ```bash
   zima-host request -- true
   ```

   Per leggere i container dell'host con sudo:

   ```bash
   zima-host request --sudo -- docker ps --format '{{.Names}} {{.Image}} {{.Status}}'
   ```

   Conserva l'ID stampato. La creazione della richiesta **non esegue** il comando. Il separatore `--` è obbligatorio; gli argomenti restano un array, senza interpretazione shell aggiuntiva. Una pipeline richiede una shell esplicita, per esempio `sh -c ...`, e va valutata con la sua intera autorità.

3. Comunica all'utente scopo e privilegi richiesti. Se `watch` è aperto, non chiedere di copiare l'ID: la richiesta compare automaticamente. Non avviare `zima-admin`, non digitare conferme o password al posto dell'utente e non cercare credenziali alternative.

4. Dopo che l'utente conferma di aver approvato, leggi il risultato:

   ```bash
   zima-host result ID_RICHIESTA
   ```

   Controlla **`status` ed `exit_code`**, non soltanto l'exit code della CLI: `result` ha successo anche quando restituisce un comando remoto fallito. Il successo remoto è `status: completed` con `exit_code: 0`; `pending` non dimostra esecuzione. Riporta solo l'output effettivamente letto, senza polling continuo.

5. Non riutilizzare una richiesta consumata. Dopo un rifiuto o fallimento serve un nuovo ID; dopo un'interruzione valuta prima eventuali effetti già avvenuti. Il registro privato impedisce replay anche se vengono cancellati i risultati pubblici. L'approvazione esegue la fotografia mostrata, non una successiva modifica al JSON.

L'output approvato viene condiviso con l'agent: non richiedere né approvare letture di credenziali, password o token. Il comando non è interattivo, ha stdin da `/dev/null` e non riceve la password sudo come input. L'output è limitato a 256 KiB per stream; il superamento può interrompere il comando. Il canale non è un mezzo per trasferire file.

## Utente: prima configurazione

Se `watch` funziona già, **non rifare setup**.

### 1. Installa entrambi i servizi e i mount

Parti da [zimaos-compose.yml](../../zimaos-compose.yml). Il file è un template: sostituisci `REPLACE_WITH_YOUR_GITHUB_USER` in **entrambe** le immagini; per questo repository sono `ghcr.io/lodebla/omp-devbox:latest` e `ghcr.io/lodebla/omp-zima-admin:latest`. Mantieni la tua chiave pubblica `DEVBOX_AUTHORIZED_KEYS`, la porta devbox **2233** e gli eventuali percorsi personalizzati.

| Percorso host | Mount in devbox | Mount in zima-admin |
|---|---|---|
| `/DATA/AppData/omp-zima-admin/exchange` | `/zima-exchange` | `/exchange` |
| `/DATA/AppData/omp-zima-admin/private` | **Non montato** | `/private` |

Applica il Compose completo, non soltanto l'aggiornamento dell'immagine devbox. I container comunicano tramite la directory condivisa: la mancata risoluzione DNS di `zima-admin` da devbox non dimostra un guasto del canale.

`/private` conserva chiave SSH dedicata, `known_hosts`, destinazione `config.json` e registro delle approvazioni. Proteggine anche i backup: la chiave privata è senza passphrase. Per sviluppo locale, mantieni separate le directory sotto `./data/`; non montare l'intera directory in devbox.

### 2. Prepara l'accesso SSH dell'host

Abilita SSH in ZimaOS, da Settings → Developer Mode → SSH Access se disponibile nella tua versione. Usa un account normale con i privilegi sudo necessari, senza abilitare SSH root.

L'account deve consentire login a chiave; durante il bootstrap la sua home e `authorized_keys` devono essere scrivibili per installare la chiave. Il modulo non rimonta il sistema in scrittura né modifica policy sudo. SSH/sudo devono consentire comandi senza TTY remoto: una policy `requiretty` non viene aggirata.

### 3. Esegui setup dal tuo terminale sull'host

```bash
sudo docker exec -it zima-admin zima-admin setup 192.168.1.12 dblollo
```

Usa IP LAN e account del tuo host. `127.0.0.1` indicherebbe il container amministrativo stesso. Se la porta SSH **dell'host** è diversa da 22, aggiungi `--port PORTA`; non usare 2233 soltanto perché devbox espone quella porta.

Confronta l'impronta SSH mostrata con quella ottenuta da una console attendibile dell'host prima di accettarla con `yes`. Non disabilitare il controllo. Inserisci la password SSH solo nel terminale. Setup installa la chiave pubblica e verifica l'accesso non interattivo prima di salvare `config.json`.

Attendi il messaggio `SSH configured`. Se `config.json` esiste già, setup chiede `REPLACE` prima di sostituire la destinazione: non confermare senza controllarla.

### 4. Verifica il flusso completo

Avvia `watch`, fai creare all'agent una richiesta `true`, controllala e approvala. L'agent deve leggere `completed` con codice 0. Ripeti con un controllo sudo di sola lettura, come `docker ps`, per verificare anche la password remota. Poi verifica che l'autorizzazione SSH sopravviva a riavvio e aggiornamenti dell'host: la persistenza di `/private` non garantisce quella di `authorized_keys` remoto.

## Aggiornare zima-admin senza perdere la configurazione

1. Attendi la pubblicazione riuscita dell'immagine da GitHub Actions.
2. Dal terminale host scarica l'immagine:

   ```bash
   sudo docker pull ghcr.io/lodebla/omp-zima-admin:latest
   ```

3. **Ricrea** il servizio dal Compose, mantenendo i bind mount esistenti. Nella UI usata durante la configurazione è stato usato **Rebuild**; i nomi variano per versione. `Restart` e il solo `docker pull` **non sostituiscono l'immagine del container esistente**. `Image is up to date` riguarda l'immagine scaricata, non quella già in esecuzione. Non disinstallare cancellando i dati; se ricrei l'intera app anche devbox può scollegarsi.
4. Verifica dal terminale host:

   ```bash
   sudo docker exec zima-admin zima-admin watch --help
   ```

   Deve riconoscere `watch` e mostrare `--idle-minutes`. Non serve rifare setup se il volume privato è mantenuto. Riavvia la tua sessione watch: la cache password in memoria non sopravvive alla ricreazione.

## Errori e recupero

| Sintomo | Controllo e azione |
|---|---|
| `watch` è `invalid choice` | Container ancora vecchio: ricrealo con l'immagine aggiornata e verifica `watch --help`. |
| `No such file or directory: 'config.json'` | Setup non è terminato oppure il mount privato è sbagliato. Verifica mount e ultimo errore di setup; non assumere che la configurazione sia completa. |
| `/zima-exchange` assente o `Permission denied` da devbox | Controlla entrambi i mount del percorso exchange e l'avvio di zima-admin. Non aggiungere `/private` a devbox. |
| `Permission denied` su `authorized_keys` durante setup | Controlla account, home, proprietario e permessi come sotto. Non cambiare ricorsivamente `/DATA`. |
| Reset/chiusura SSH prima della password | Leggi i log sshd: non dedurre una password errata. Una vecchia versione di setup usava un probe `ssh-copy-id` che nei log osservati attivava `srclimit_penalise`, seguito dal rifiuto della connessione successiva. Aggiorna zima-admin; non disabilitare le protezioni SSH e non riprovare in ciclo. |
| Richiesta ancora `pending` | Avviare watch non equivale ad approvare. Rispondi `y` al prompt; se l'hai saltata con Invio riavvia watch o usa `approve ID`. |
| Chiave host cambiata | Verifica la causa da una console attendibile prima di aggiornare `known_hosts`; non bypassare il controllo. |

Per diagnosticare i permessi, l'utente esegue sull'host questi comandi **uno alla volta**:

```bash
getent passwd dblollo
```

```bash
sudo ls -ld /DATA/.ssh
```

```bash
sudo ls -la /DATA/.ssh
```

Nel caso incontrato, `dblollo` aveva home `/DATA`, gruppo primario 1000 e `.ssh` vuota, ma appartenente a root con modo 700. **Solo dopo aver confermato queste condizioni**, è stato corretto il proprietario della sola directory, senza ricorsione:

```bash
sudo chown dblollo:1000 /DATA/.ssh
```

```bash
chmod 700 /DATA/.ssh
```

Non applicare questa correzione ad account, home o directory condivise diversi senza verificarli. Non rimuovere chiavi esistenti. La chiave pubblica `/private/id_ed25519.pub` può essere installata nell'account remoto; **quella privata `/private/id_ed25519` non deve essere mostrata o esportata**. Preferisci il setup aggiornato al bootstrap manuale.

Per leggere gli errori SSH subito dopo un tentativo, dal terminale host:

```bash
sudo journalctl -u sshd --since "5 min ago" --no-pager
```

Condividi solo righe diagnostiche pertinenti e senza credenziali; non incollare l'output nuovamente come comandi nel terminale. Una penalità nei log richiede di attendere la durata indicata e correggere il flusso che la provoca; il solo reset non prova che una penalità sia ancora attiva.

## Sospensione, revoca e verifiche di sviluppo

Chiudere watch sospende quella sessione di approvazione, non revoca la chiave SSH. Per sospendere il modulo arresta `zima-admin`. Per revocare la credenziale, l'utente rimuove dall'`authorized_keys` remoto **solo** la chiave pubblica corrispondente a `/private/id_ed25519.pub`, confrontandola per intero, senza confonderla con la propria.

L'approvazione non è una sandbox: un comando approvato può cambiare autorizzazioni, avviare servizi persistenti o leggere segreti. Mantieni una connessione amministrativa indipendente; per modifiche a rete, SSH, storage o aggiornamenti prepara backup e ripristino. Il modulo non offre rollback automatico. I risultati pubblici sono scrivibili dall'agent, quindi non sono attestazioni di sicurezza; il registro autorevole è `/private/ledger`.

Per sviluppatori, i controlli esistenti si eseguono nel repository, non sull'host di produzione:

```bash
python3 -m unittest discover -s tests -p 'test_zima*.py' -v
```

```bash
sudo python3 tests/smoke_zima_admin.py
```

Lo smoke richiede OpenSSH, sudo e gli strumenti di gestione utenti; crea e rimuove un account, una policy sudo e un server SSH temporanei su loopback usando una password di prova. Copre anche riuso e scadenza della cache di watch, password errata e richieste saltate. La policy usa direttive comuni a sudo classico e sudo-rs, senza `requiretty` o `timestamp_type`; in caso di fallimento stampa diagnostica, non lo stdin contenente la password.
