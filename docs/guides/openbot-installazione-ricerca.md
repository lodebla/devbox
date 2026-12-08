---
title: "OpenBot: installazione e valutazione per ZimaOS"
lastUpdated: 2026-11-19
knowledge:
  - observed
  - intent
---

# OpenBot: installazione e valutazione per ZimaOS

## Perimetro e fonti versionate

Ricerca documentale e lettura del codice di **nightly-labs/openbot**, non CopilotKit/OpenBot. Nessuna installazione, modifica all'host, creazione VM o chiamata a modelli.

Sorgenti esaminate: commit [`8ee2c3297cc4ef4af1106ee441fe0366322eca40`](https://github.com/nightly-labs/openbot/tree/8ee2c3297cc4ef4af1106ee441fe0366322eca40), versione package `0.73.0`. L'API GitHub `releases/latest` ha restituito [`v0.73.0`](https://github.com/nightly-labs/openbot/releases/tag/v0.73.0), pubblicata il 18 novembre 2026. La lettura di main non costituisce una verifica binaria della release.

Altri approfondimenti:
- [Harness remoti, strumenti e stato](openbot-harness-remoti-ricerca.md).
- [Boat: costi e ciclo di vita](openbot-boat-costi-ricerca.md).

## Modalità ufficiali

| Modalità | Installazione/accesso | Limite importante |
| --- | --- | --- |
| Desktop locale | DMG macOS, EXE Windows, AppImage Linux x64/arm64 | Harness, workspace e browser sul computer del server; non compute cloud automatico. |
| Linux headless | Script ufficiale, utente di servizio, systemd, login con codice email | Documentati Ubuntu 24.04/26.04; lo script richiede `apt-get` e systemd. Non è la strada da applicare direttamente a ZimaOS. |
| Docker singolo | Immagine GHCR amd64/arm64, Compose o docker run | È la release Linux Electron con display virtuali, non un'API backend minimale. |
| Docker multi-istanza | `docker/instances/openbot-instance` su host systemd | Configura firewall, rete, immagini ext4, unità, LXCFS e può richiedere impostazioni globali Docker. Non importarlo indiscriminatamente sul NAS esistente. |
| Hosted gestito | Server acquistato nell'app | Gestisce l'intero server remoto; non equivale a delegare solo gli harness da un server domestico. |
| Account/Signal/TURN propri | Account API su Cloudflare Workers+D1+R2, SMTP e server Signal/TURN con IPv4 pubblico | Deployment separato. Il web client pubblico non funziona con account service proprio; alcune integrazioni ufficiali restano disabilitate. |
| Altri deployment | Nix; Umbrel community app; AWS ECS su EC2 | Fargate non supportato; lo store Umbrel non è quello ufficiale. |
| Da sorgenti | Bun 1.4.2, Node 24, `bun install`, comandi dev | Strada di sviluppo, non necessaria per usare la release Docker. |

Fonti: [README](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/README.md), [server](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/self-hosted-server.md), [Docker](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md), [account indipendenti](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/self-hosting.md), [Umbrel](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/umbrel.md), [ECS](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/aws-ecs.md), [script Linux](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/scripts/install-server.sh).

## Installazione Docker documentata

Il Compose ufficiale usa:

```yaml
services:
  openbot:
    image: ghcr.io/nightly-labs/openbot:latest
    restart: unless-stopped
    security_opt:
      - seccomp=./seccomp.json
      - no-new-privileges:true
    shm_size: 1g
    stop_grace_period: 60s
    volumes:
      - openbot-data:/data
volumes:
  openbot-data:
```

Dopo il deploy: `docker compose exec openbot openbot login`. Dal telefono: `docker compose exec openbot openbot mobile-connect`, quindi QR nell'app. Il codice vale per un solo login e due minuti. Questi comandi sono **documentati, non eseguiti** durante la ricerca.

Per un deployment controllato scegliere una versione esatta, scaricando `compose.yaml` e `seccomp.json` della stessa release; non mischiare main e immagine vecchia. Il profilo seccomp è necessario: non sostituirlo con `unconfined`, `privileged` o `--no-sandbox`. Non montare il socket Docker.

Il container non pubblica porte, non serve la UI web e non richiede un Cloudflare Tunnel per il flusso standard: connessioni in uscita verso account, Signal/TURN e provider. Accesso tramite client desktop/mobile o `https://openbot.run/app`, stesso account. Il Team API è loopback interno. L'eventuale setup page è solo configurazione/login, non la UI di lavoro e deve essere protetta.

Rete bridge inizialmente preferibile. Host networking può velocizzare collegamenti LAN/Tailscale ma toglie isolamento di rete ed espone servizi loopback del NAS agli agenti. Non attivarlo come default su un NAS con altri servizi.

Fonti: [Compose](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docker/compose.yaml), [Docker: rete, sicurezza, aggiornamenti](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md), [telefono](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/self-hosted-server.md#phone-app).

## Persistenza, sicurezza e aggiornamenti

- `/data` è la home dell'utente UID/GID 1000. Include DB, workspace, runtime scaricati, browser, credenziali provider, keyring e file password del keyring.
- Backup dell'intero `/data` **a container fermo**, non del solo SQLite. Keyring e password sono parte della stessa unità di recupero. Copiare il backup su altro disco/host e proteggerlo: contiene credenziali.
- Un solo container attivo per `/data`; due copie ripristinate non devono usare contemporaneamente la stessa identità server.
- Pacchetti installati con apt fuori da `/data` spariscono ricreando il container. Tool utente in `/data/.local` sono persistenti.
- Tutti gli agenti nel container hanno lo stesso UID: il container separa dal NAS, non separa i segreti dei singoli agenti tra loro.
- Le variabili del container sono ereditate dagli agenti. Non mettervi una chiave Boat amministrativa se l'obiettivo è tenerla fuori dalla loro portata.
- Aggiornare con nuova immagine e volume invariato, dopo backup. Niente downgrade dell'immagine su DB già migrato. Leggere note e confrontare Compose/seccomp della release; non basta un image watcher automatico.
- Il README avvisa tuttora di `danger-full-access` / `approvalPolicy: never`. La guida Docker cita anche le scelte più recenti Workspace only, Ask first e Full access; Workspace only può fallire con bubblewrap/AppArmor nel container. Non considerare un'impostazione UI prova che i dati montati siano protetti.
- La licenza attuale è PolyForm Noncommercial 1.0.0, non MIT/Apache e non open source OSI. Uso personale non commerciale ammesso nei termini; impiego lavorativo/commerciale richiede valutazione/licenza appropriata.
- Il README attuale dichiara production-ready, non più development preview. Questo è una dichiarazione del progetto, non una verifica di affidabilità su ZimaOS. La stessa guida Docker mantiene una sezione Not confirmed: login remoto e computer use non risultano tutti collaudati dal suo autore.

Fonti: [Docker](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md#data), [LICENSE](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/LICENSE), [README](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/README.md).

## Android e dipendenze esterne

Il repository documenta app Android Play Store e APK ufficiale con firma Play. L'URL `https://openbot.run/download/android/latest` è documentato come redirect al file GitHub. Il tentativo HEAD di questa ricerca ha ricevuto **403**: disponibilità del download dal nostro ambiente non confermata, non prova che l'APK non esista. Non serve costruire il client Android per l'installazione standard se il pacchetto distribuito è raggiungibile.

Server self-hosted non significa infrastruttura tutta locale: account/connessione standard usano i servizi OpenBot. La documentazione privacy dichiara conversazioni e file sul computer host, trasporto cifrato per i client, connessioni ai provider e analytics. L'opzione analytics off anonimizza gli eventi descritti, non implica assenza di telemetria. I modelli non sono compresi: login o API key propri, con termini di ciascun provider. La documentazione segnala esplicitamente incertezza sull'uso di subscription Claude in prodotti Agent SDK.

Fonti: [APK](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/apps/mobile/README.md#android-apk), [privacy](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/PRIVACY.md), [provider terms](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/provider-terms.md).

## Risorse sullo Zima: cosa sappiamo e cosa no

Ultime misure della precedente amministrazione, **non aggiornate durante questa ricerca**: RAM totale 7,7 GiB, disponibile circa 1,7 GiB, SSD libero circa 30 GiB dopo swap. Swap non è RAM aggiuntiva per dimensionare processi interattivi.

Il container avvia Electron/Chromium, D-Bus, keyring, due display Xvfb e desktop degli agenti. Non esiste in questa documentazione un benchmark che dimostri che il solo control plane stia comodamente nello spazio RAM libero del NAS. `shm_size: 1g` è capacità massima della shared memory, non 1 GiB di RAM preallocato né misura del consumo effettivo; le pagine usate contano nel limite cgroup.

Le memory guards considerano il minore fra RAM host e limite container; senza limite il container vede tutto l'host. Il default arriva a otto turni con ceiling fino a 10 GiB: per il NAS impostare esplicitamente concorrenza uno e un limite prudente prima di provare carichi. Non scegliere un limite definitivo senza misure idle/turn/browser. Con cgroup v1 le guardie non vedono allo stesso modo il limite container. Il setup multi-istanza ufficiale evita swap perché può congelare i client, mentre il setup hosted ammette swap: contesti differenti, non una promessa di buone prestazioni sulla nostra swap.

Verifica read-only del registry: il tag pubblico `0.73.0` esiste per amd64. Digest indice `sha256:20ecb481d3d782b754b8bba6dc4dbaf1f84c4e72b569611330e22c3ef2bd1f9b`; manifest amd64 `sha256:ab2b7c48fe457f8570700f37bbd976a6ddfe0d50868d983ed0eae55e0d0ed896`. Somma layer compressi **1.371 GiB**. Non è lo spazio estratto richiesto su disco; aggiornamenti, vecchie immagini, runtime, workspace e cache aggiungono consumo. Nessuna immagine scaricata nel Docker host.

Fonti: [entrypoint e struttura container](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md#how-it-works), [guardie memoria](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md#memory), [Dockerfile](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docker/Dockerfile), [registry pubblico](https://github.com/nightly-labs/openbot/pkgs/container/openbot).

## Decisione per un eventuale deploy

**Raccomandazione, non installazione già verificata:** Docker separato su ZimaOS, versione fissata, rete bridge, nessuna porta/socket Docker/home Devbox, volume `/data` dedicato, backup consistente su HDD e fuori host. SQLite su SSD per latenza se il budget disco lo permette; backup/media/artifact voluminosi su HDD con quote/retention esplicite. Non spostare né duplicare alla cieca le configurazioni esistenti.

Prima di considerare approvata l'architettura ibrida: dimostrare un turno remoto completo con un harness, tool fs/terminal/browser realmente su Boat, upload/download e path coerenti, cancellazione, distacco client, caduta SSH, resume dopo stop VM, persistenza credenziali/config senza copie indiscriminate, export risultati prima della scadenza e limiti di spesa. Le letture di codice/documenti non sostituiscono questa prova e non autorizzano a dichiararla completata.

## Interfacce effettivamente disponibili nel Devbox attuale

Probe locali senza autenticazioni, traffico verso modelli o mutazioni: `command -v omp boat docker`, `omp --version`, `omp auth-gateway --help`.

- OMP è installato in `/opt/omp/node_modules/.bin/omp`, versione **18.20.2**.
- `omp acp --help` conferma un server ACP **su stdio**. Il comando è disponibile nella versione locale; non espone da solo un endpoint remoto AG-UI/HTTP.
- `boat` e `docker` non risultano nel PATH di questo Devbox; questo non dice se Docker esista sull'host ZimaOS.
- L'help di OMP conferma `auth-gateway serve` e `auth-gateway stdio` JSONL: esiste quindi una superficie nativa per esporre accesso ai modelli senza esportare credenziali provider.
- Non è stato avviato il gateway né verificata una completion: disponibilità del comando non prova autenticazione fresca, compatibilità con un modello specifico o ripristino del tunnel.
- Il gateway condivide accesso/quota del modello, **non** sessioni, memoria o strumenti dell'harness. Non risolve da solo OpenBot → OMP remoto. Un eventuale tunnel dovrebbe essere privato, autenticato/scopato e dipendere esplicitamente dalla disponibilità di Devbox.

## Confronto economico che cambia la scelta

La [pagina prezzi Boat](https://docs.boat.dev/pricing.md), controllata direttamente, conferma piano minimo $20/mese incluso in tempo VM, `default` 4 vCPU/8 GB a $0,036/h e proxy AI opzionale a $1/giorno più $1/1.000 richieste. Con 730 ore mensili una `default` sempre accesa costa **$26,28**, non $20+$26,28; uso remoto inferiore a circa 555 ore resta comunque al minimo $20, esclusi extra e modelli.

**Raccomandazione risultante:** non dare per scontato che costruire il broker ibrido sia la prima scelta più economica nel complesso. Un intero OpenBot self-hosted su una Boat `default` sempre accesa costa circa **$6,28/mese in più del minimo** e mantiene harness, browser, file e strumenti sullo stesso host, senza introdurre offload custom né wake/sleep. Questo è un confronto di tariffa, non una misura di sufficienza della VM né del costo della manutenzione.

La separazione OpenBot sul NAS + harness Boat resta tecnicamente un obiettivo da provare, non una funzionalità pronta. Se la persistenza sul NAS è un requisito vincolante, verificare prima il confine remoto con un harness e solo dopo introdurre gestione automatica. Se è sufficiente avere backup locali e una sola identità comune tra client, l'intero server su Boat è l'alternativa più semplice da confrontare. I backup restano esterni alla VM; non eseguire due copie dello stesso `/data`.

La [policy Boat](https://docs.boat.dev/data-retention.md) garantisce almeno 14 giorni al disco fermato prima che diventi eleggibile a cleanup, attualmente report-only; non promette conservazione indefinita. Per memoria e browser durevoli non confondere stop/resume del disco con ripristino dei processi.

## Installazione effettuata su ZimaOS

- OpenBot `0.73.0` installato tramite `casaos-cli app-management install`; il container si chiama `openbot`. Il progetto assegnato da ZimaOS è `compose-e00bf40f26035885`; verificato il Compose registrato in `/var/lib/casaos/apps/compose-e00bf40f26035885/docker-compose.yml`.
- Un solo bind persistente: `/media/HDD-Storage1/AppData/openbot/data` → `/data`, verificato su `/dev/sdb` btrfs. DB e keyring restano insieme. Nessun volume dati su SSD; immagine e log rimangono nello storage Docker, con rotazione log `10m` × `3`.
- ZimaOS non ha conservato `bind.create_host_path: false` nell'import. Prima di ricreare l'app, verificare che `/media/HDD-Storage1` sia montato. Il bind attivo è quello sull'HDD; il riavvio con il disco assente non è stato provato.
- Rete bridge senza porte pubblicate, `no-new-privileges` e profilo `seccomp.json` della release. Limite RAM 1,5 GiB, niente swap per il container, `/dev/shm` da 1 GiB. Primo rilevamento: 514 MiB di RAM OpenBot, 1,9 GiB di RAM disponibile sul NAS; 28 GiB liberi SSD, 787 GiB HDD. Sono misure a riposo, non sotto carico.
- Dal terminale personale sull'host: `sudo docker exec -it openbot openbot login`, poi [openbot.run/app](https://openbot.run/app). Per il telefono: `sudo docker exec -it openbot openbot mobile-connect`. Email, codice e QR non passano per `zima-host`. Dopo l'accesso, impostare `Threads at the same time` a `1` per la prova iniziale. Non è stato configurato alcun collegamento a Boat.
