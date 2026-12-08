---
title: "OpenBot: harness remoti, strumenti e persistenza"
lastUpdated: 2026-11-19
knowledge:
  - observed
---

# OpenBot: harness remoti, strumenti e persistenza

## Esito

**OpenBot su ZimaOS con tutti gli harness e strumenti su Boat non risulta una modalità pronta all'uso nel codice esaminato.** È un'integrazione plausibile, non una compatibilità end-to-end dimostrata. La prima prova deve separare trasporto dell'harness, strumenti e stato, prima di progettare un broker multi-provider.

Baseline: [nightly-labs/openbot, commit 8ee2c3297cc4ef4af1106ee441fe0366322eca40](https://github.com/nightly-labs/openbot/tree/8ee2c3297cc4ef4af1106ee441fe0366322eca40), package 0.73.0 su main. Non confondere questo progetto con CopilotKit/OpenBot e il suo AG-UI.

Verifiche: lettura documenti/codice e help OMP locale; nessuna installazione, completamento AI, VM, modifica host o prova di reconnect. Non sono stati eseguiti build/test/lint. LSP interrogato sul checkout esterno: nessun language server disponibile; ispezione testuale dei file.

## 1. Correzione importante: Pi non è Oh My Pi

La conversazione condivisa ha equiparato il provider **Pi** nativo e **OMP/Oh My Pi**. Nel codice attuale sono percorsi diversi:

| Harness | Integrazione verificata | Trasporto nel client OpenBot |
| --- | --- | --- |
| Pi | Provider nativo con `--mode rpc`; runtime gestito da `earendil-works/pi`, versione fallback 1.1.0 | Processo locale JSONL su stdin/stdout |
| OMP | Flavor custom ACP identificato da `omp` | Processo custom ACP locale; OMP locale conferma `omp acp` su stdio |
| Hermes | Provider Hermes e flavor custom ACP; usa `hermes acp` e home Hermes dell'utente server | ACP locale |
| Codex | Codex App Server | Spawn locale `app-server --listen stdio://` |
| Custom ACP | Eseguibile locale e array argomenti | Spawn locale + SDK ACP su NDJSON |

Fonti puntuali:
- [runtime Pi](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/native-runtime.lock.json#L646-L656): repository di provenienza, non OMP.
- [flavor OMP e Hermes](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-flavor.ts#L435-L477): il flavor custom è scelto dal basename del comando configurato, non dagli argomenti.
- [avvio Pi](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/pi-client.ts#L571-L700).
- [avvio Codex](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/app-server-client.ts#L160-L178).
- [avvio ACP](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-connection.ts#L70-L123).
- [Hermes e Pi documentati](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/providers.md).

Probe locale reale: `omp --version` → `omp/18.20.2`; `omp acp --help` → server ACP su stdio. Questo non prova che quella versione lavori con OpenBot o recuperi una sessione remota.

## 2. Un comando SSH può portare ACP, ma non tutta l'applicazione

Il parser custom accetta un nome eseguibile, un percorso assoluto o `~/...`, e argomenti separati; il resolver cerca un eseguibile locale. **Inferenza dal codice:** un wrapper locale che avvii SSH senza PTY può trasportare stdin/stdout ACP senza cambiare il formato. Non è un provider remoto ufficiale né una prova che basti configurare `ssh` nella UI: il comando `ssh` selezionerebbe il flavor custom generico, anche se l'agente remoto fosse OMP o Hermes.

Problemi da risolvere:
- niente banner, log, prompt interattivi o stdout estraneo sul canale JSONL;
- host key e indirizzo Boat cambiano al resume: risolverli e verificarli, non disabilitare host-key checking;
- lifecycle processo locale SSH diverso da lifecycle harness remoto; terminare SSH non garantisce stop di ogni figlio remoto;
- cancellazione di un turno non equivale a stop della VM; mantenere i protocolli di cancellazione propri dell'harness;
- OpenBot manda il `cwd` della sessione nelle richieste ACP di apertura e ripristino: il percorso deve essere valido anche per l'harness remoto, oppure va adattato. Il riconoscimento del session ID dipende dalle capacità dichiarate dall'agente e dallo stato effettivamente conservato sulla VM;
- credenziali/config del Devbox non appaiono nella VM per il solo fatto di riutilizzare il nome `omp`;
- trasferimenti file e MCP rimangono percorsi separati dal JSONL.

Fonti: [parser/risoluzione comandi](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-agent-command.ts), [connessione ACP e gestione processi](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-connection.ts), [apertura e ripristino sessione ACP](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-client.ts#L1635-L1655), [trasporti ACP ufficiali](https://agentclientprotocol.com/protocol/v1/transports.md). Il protocollo ACP standard documenta stdio; Streamable HTTP remoto è ancora descritto come RFD.

### Correzione dell'anticipazione in chat sui callback ACP

**OpenBot dichiara `fs.readTextFile: false`, `fs.writeTextFile: false` e `terminal: false`** in `OPENBOT_ACP_CLIENT_CAPABILITIES`. Non è corretto affermare che questo client esegua necessariamente filesystem e terminale tramite callback ACP locali: qui quelle capacità non sono offerte.

Fonte: [acp-client.ts capacità e inizializzazione](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-client.ts#L354-L359), [initialize](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-client.ts#L1335-L1345).

Il rischio reale di località resta: file OpenBot, MCP, browser e Computer Use non sono trasferiti automaticamente insieme al processo ACP. L'harness deve gestire i propri strumenti compatibilmente con le capacità dichiarate dal client.

## 3. Dove rimangono strumenti e file

### Bridge OpenBot e MCP

`LocalMcpBridge` espone i tool dinamici con URL `http://127.0.0.1:<porta>/mcp`, bearer e ascolto loopback. **127.0.0.1 nella VM non è il container ZimaOS.** Per usarli da Boat servono tunnel inversi o una modifica del confine remoto, preservando autenticazione e associazione alla sessione.

OpenBot avvia i relay MCP stdio **solo per i flavor che li abilitano**, non per OMP/custom ACP generico. Senza relay, le definizioni stdio ammesse vengono passate all'agente come comando, argomenti e ambiente: binari e percorsi devono essere utilizzabili dove gira l'agente. Dove il relay è attivo, inoltrarne l'URL rende raggiungibile il tool ma ne lascia l'esecuzione sul server OpenBot.

Fonti: [URL e bearer di LocalMcpBridge](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/local-mcp-bridge.ts#L155-L170), [bind loopback](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/local-mcp-bridge.ts#L250-L275), [condizione del relay](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/acp-client.ts#L1597-L1620), [handoff dei comandi stdio](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/mcp-provider-shapes.ts#L394-L416).

### Pi nativo

OpenBot genera un'estensione MCP e istruzioni su file locali, passa i percorsi al processo e legge/scrive i file di sessione Pi. Quindi un wrapper che sposta soltanto `pi --mode rpc` incontra anche dipendenze filesystem locali: richiede staging/mapping e persistenza espliciti. Questo non è il percorso custom ACP OMP.

Fonte: [Pi open/resume](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/pi-client.ts#L576-L700), [documentazione Pi](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/providers.md#pi).

### Browser e Computer Use

Browser e dati Chromium sono sul computer OpenBot. Il daemon `cua-driver` è avviato da OpenBot; i provider usano proxy MCP verso il suo socket privato locale. Nel server Docker ci sono due display virtuali, uno per OpenBot e uno per gli agenti. **Spostare Codex/Hermes/OMP su Boat non sposta questi processi né il loro stato.**

Per offload completo, browser/CUA devono girare nella VM con tool remoti e file trasferiti coerenti. Un browser MCP autonomo su Boat può dare automazione ma non dimostra che live view, takeover, cookie, download e pannello browser OpenBot continuino a funzionare. Quella UX è parte della prova necessaria, non un dettaglio ignorabile.

Fonti: [browser](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/browser.md), [Computer Use](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/computer-use.md#computer-use), [container](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md#how-it-works).

## 4. Codex offre primitive remote, non un toggle OpenBot già collegato

La documentazione Codex attuale descrive:
- app-server su stdio, WebSocket e Unix socket;
- TUI Codex con `--remote`;
- autenticazione WebSocket esplicita e TLS/tunnel; listener non-loopback non autenticati di default durante rollout, WebSocket dichiarato sperimentale/non supportato;
- `codex exec-server`, processo remoto per filesystem e sottoprocessi, configurazione ambienti e autenticazione, distinto dall'app-server;
- connessioni exec-server chiuse possono terminare processi gestiti: non assumere continuazione indipendente dal client.

Quindi sarebbe sbagliato dire che Codex non può eseguire remoto. Tuttavia **il client OpenBot ispezionato avvia app-server locale su stdio**, e la presenza delle primitive a monte non dimostra che OpenBot esponga selezione dell'ambiente remoto o supporti tutte le loro versioni. Va verificata la versione effettiva CLI e la gestione di path, tools dinamici e MCP. Non usare URL WebSocket pubblici non autenticati.

Fonti primarie a monte, dinamiche e non pin alla release OpenBot: [Codex app-server](https://developers.openai.com/codex/app-server), [README exec-server](https://github.com/openai/codex/blob/main/codex-rs/exec-server/README.md). Fonte del comportamento OpenBot: [app-server-client.ts](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/src/backend/app-server-client.ts#L160-L178).

## 5. Stato: quattro unità, non una memoria universale

| Stato | Fonte/persistenza | Implicazione remoto |
| --- | --- | --- |
| OpenBot | `/data`: chat, database, agenti, routine, memorie, keyring, runtime | Backup intero a server fermo; un solo writer/identità attiva |
| Harness | Sessioni e configurazioni dell'utente che esegue OMP/Codex/Hermes | Devbox, container e VM hanno home diverse; non si condividono da soli |
| Workspace | File del task, repository, skill e artifact | Checkout per task e trasferimenti espliciti; niente due agenti sullo stesso working tree senza coordinamento |
| Browser | Cookie, profilo, download, pagine | Conservare sul computer che lo esegue; snapshot disco non conserva processi vivi |

Fonti: [Docker data/backup](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md#data), [Hermes home](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/self-hosted-server.md#hermes-agent), [privacy](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/PRIVACY.md).

Un mount host può condividere file tra container dello stesso Zima, non con una Boat via rete. Non condividere interamente home, database e token fra runtime concorrenti. Condividere skill via repository/versioni e applicare aggiornamenti deliberati. Questa è una raccomandazione progettuale, non un comportamento automatico OpenBot.

## 6. Quale strada provare

1. **Soluzione senza integrazione custom:** intero server OpenBot Linux su Boat/VPS, con tutti gli strumenti sullo stesso computer; client allo stesso host e backup esterni. Il modello hosted ufficiale applica questo confine. Per self-hosted sempre acceso non serve replicare wake/sleep.
2. **Ibrida richiesta, prova più piccola:** una VM persistente, un custom ACP OMP/Hermes, wrapper SSH privato, workspace separato e ritorno MCP autenticato. Dimostrare streaming e ripresa senza fingere che browser integrato sia già offloaded. Se l'utente richiede tutta la UX browser remota, è parte dello stesso lavoro.
3. **Codex soltanto:** valutare ambiente exec-server remoto se compatibile con la versione effettiva; non generalizzarlo a OMP/Hermes né a browser/CUA OpenBot.

Nessun broker multi-provider prima di dimostrare questo percorso. La gestione Boat deve comunque distinguere task in corso da inattività, cancellazione da stop, readiness VM da readiness harness, recupero sessione da ricostruzione contesto. Export risultati e backup devono precedere qualsiasi eliminazione o scadenza dei dati.

## Limiti della verifica

Non dimostrati: deploy su kernel ZimaOS, RAM idle/turn/browser, login Android, remote tool execution, trasferimenti, cancel/reconnect/resume, pausa VM o recovery DB reali. La lettura del codice verifica il disegno attuale; non sostituisce queste prove runtime. Per prezzi, retention e rete Boat vedere [ricerca Boat](openbot-boat-costi-ricerca.md); per installazione e opzioni vedere [guida installazione](openbot-installazione-ricerca.md).
