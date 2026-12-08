---
title: OpenBot e OMP Devbox
lastUpdated: 2026-11-23
knowledge:
  - observed
  - decision
sources:
  - "openbot-link/main.go | de3faab43de3f8bee3d3e34b3710709014b48657"
  - "openbot-link/automation.go | 186d10db970424522cd649aac5c14b958c9ce30b"
  - "openbot-link/deploy-zima.sh | c68b6211802c16590be7f96e649e97b3c90aa331"
  - "bin/enable-openbot-link | 39f3503a42ff7fa6a10adf201778964fcd417f04"
  - "config/openbot-sshd.conf | ddfefec91ae4e238828c299d20445041a64230a4"
  - "tests/test_openbot_link.py | b670e3d9f94aa621607f5704721888c0096585fc"
  - "openbot-link/deploy-paperless-zima.sh | f6978910c7bf0719601ab3385ac6363852e270a7"
---

# OpenBot e OMP Devbox

Non serve Boat. OpenBot avvia OMP **nel container Devbox**; lavora sui file reali del progetto, comprese le modifiche locali. Non pilotare contemporaneamente lo stesso checkout da due agenti. L'integrazione apre una nuova sessione ACP, non riusa le sessioni tmux esistenti.

## Da OpenBot a Devbox

1. In un terminale personale di **Devbox**, accedi al provider OMP per l'utente dedicato. Non esportare i token dell'utente `dev`:
   ```sh
   sudo -H -u openbot-omp /opt/omp/node_modules/.bin/omp login
   ```
2. Su OpenBot, apri **Settings → Providers → Custom agents → Add agent**, sul server ZimaOS. Imposta **Name** `OMP Devbox`, **Agent ID** `omp-devbox`, **Command** `/data/.config/devbox-link/openbot-link`, **Arguments** `acp devbox`. L'adapter accetta sia un argomento unico `acp devbox` sia i due argomenti separati. Salva e scegli **OMP Devbox** nella categoria **Custom** del selettore dei modelli del bot. Il client web non mostra **Check agent** per un server remoto.
3. Chiedi al bot di leggere `/workspace/devbox/README.md` senza modificarlo. I percorsi locali di OpenBot non sono montati in Devbox e i suoi MCP locali non sono inoltrati alla sessione ACP.

Per un altro progetto esistente, esegui `sudo enable-openbot-link grant NOME` in Devbox e usa `acp NOME` negli argomenti di un altro custom agent. La concessione abilita la scrittura sul checkout, non sui suoi metadati `.git`. Leggi con attenzione quali file sono nel checkout prima di condividerlo.

## Da OMP a OpenBot

In OpenBot, abilita **Permissions → Local scripts** solo sui bot che vuoi chiamare. In una nuova sessione OMP su Devbox, puoi chiedere «elenca i bot di OpenBot» o «chiedi a *nome* di …». La skill usa anche questi comandi da terminale:

```sh
openbot-link list
openbot-link run 'Nome bot' 'Rispondi solo con LINK-OK, senza usare strumenti'
openbot-link status AGENT_ID DELIVERY_ID
```

`run` stampa il riferimento appena il messaggio entra in coda; attende fino a 60 secondi. Se il bot sta ancora lavorando, leggi lo stesso `status`, senza inviare di nuovo il task. Le approvazioni rimangono nell'interfaccia OpenBot. Non abilitare l'agente **OMP Devbox** come destinatario della propria delega.

## Avvio e confini

Il collegamento usa due socket Unix in una sola directory di trasporto già nel volume `/persist` di Devbox. La chiave SSH privata e il token Local Scripts rimangono in OpenBot. SSH usa una chiave dedicata con host key di Devbox fissata; accetta solo l'utente non privilegiato `openbot-omp` e forza `omp acp`. Il relay verso OpenBot accetta soltanto elenco, invio messaggio e stato consegna; non pubblica porte né inoltra richieste per modificare modelli o rispondere alle approvazioni.

L'account ACP non è una sandbox per codice arbitrario: può raggiungere la rete esterna e leggere altri file pubblici in Devbox. Non ha accesso a `sudo`, alla home `dev`, al canale amministrativo o a nuove connessioni verso il loopback di Devbox, incluso Chromium. La guardia di rete viene applicata sul namespace corrente e riguarda solo l'UID del worker.

Il Compose registrato di OpenBot conserva il mount `/data` su HDD e aggiunge solo la directory socket. `openbot-link/deploy-zima.sh` salva il Compose originale e ricrea solo OpenBot, previa approvazione con `zima-host`. La guardia usa un container Debian temporaneo con `NET_ADMIN` soltanto nel namespace di rete di Devbox, senza volumi. Al primo uso Docker costruisce la sua immagine con il pacchetto `iptables`; non servono `iptables` o `nsenter` su ZimaOS. La sorgente Devbox include gli strumenti nella prossima immagine; ricreare Devbox con un'immagine precedente li rimuove.

Dopo un riavvio o una ricreazione di **Devbox**, riesegui la sola configurazione SSH/loopback sull'host tramite watch, senza riavviare OpenBot:

```sh
zima-host request --sudo -- sh -ec "$(cat openbot-link/deploy-zima.sh)" openbot-link --guard-only
```

Senza questa guardia l'SSH dedicato non parte. Per annullare il mount e l'avvio del relay, ripristina sul NAS `docker-compose.yml.before-devbox-link` e ricrea solo il servizio OpenBot; non cancellare `/data`. Per revocare subito l'accesso OMP → OpenBot a un bot basta disattivare **Local scripts** nelle sue impostazioni.

## Da OpenBot a Paperless

Questa integrazione è separata da OMP e Boat. Su ZimaOS, chiedi l'installazione con `zima-host request --sudo -- sh -ec "$(cat openbot-link/deploy-paperless-zima.sh)"` e approvala in `watch`. Lo script usa l'API di Paperless-ngx 2.20.6 e aggiunge un servizio al Compose registrato di OpenBot senza pubblicare porte. Al gruppo dedicato concede solo la lettura dei documenti esistenti senza sostituirne i permessi; un workflow concede la lettura ai documenti importati in seguito. I documenti restano in Paperless.

Verificato il 2026-11-23: l'account `openbot-paperless-ro` vede 223 documenti attivi; il connettore rifiuta richieste senza chiave e il test conferma ricerca, lettura e blocco delle modifiche. Rollback: ripristina `docker-compose.yml.before-paperless-mcp` nel progetto OpenBot e ricrea il servizio; poi elimina utente, gruppo e workflow in Paperless.

1. Crea il bot **Paperless** con un modello che supporta MCP, non **OMP Devbox**.
2. Nel Marketplace del server Zima, **Apps → Add custom**, crea una scheda **Paperless** con **Stdio** e comando `/bin/false`, senza altri campi. Nella pagina dell'app, scegli solo il bot **Paperless** in **Agents** e nessun accesso per **Everyone** in **Roles**. Se il server OpenBot è condiviso, limita anche chi può usare il bot.
3. In un terminale personale sullo Zima, usa `sudo cat /media/HDD-Storage1/AppData/paperless-openbot/mcp-access` per leggere la sola chiave del connettore. Non inviarla in chat e non usare il file `token`, riservato all'API Paperless.
4. Modifica **la stessa app**: scegli **Streamable HTTP**, URL `http://127.0.0.1:9000/mcp`, header `Authorization` con valore `Bearer ` seguito dalla chiave. Testa la connessione, salva e controlla che la selezione dei bot sia rimasta invariata.
5. In una nuova chat del bot, cerca un documento non sensibile e chiedi un dato presente nel testo e il link originale. Se usi un modello cloud, i risultati di ricerca, il testo richiesto e la risposta possono essere trattati dal provider. Non rendere pubbliche le chat del bot. Per sospendere l'accesso, disabilita l'app MCP e l'account dedicato `openbot-paperless-ro` in Paperless.
