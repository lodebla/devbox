---
title: Boat.dev e OpenBot hosted: costi, lifecycle, rete e auth (ricerca)
lastUpdated: 2026-11-19
knowledge:
  - observed
---

# Boat.dev e OpenBot hosted: costi, lifecycle, rete e auth

Ricerca di sola lettura. Nessuna risorsa Boat creata, nessun account, nessuna spesa, nessun accesso a ZimaOS. Nessun segreto nel documento. Non sono stati eseguiti build, test o lint.

Convenzioni: **[VERIFICATO]** = letto in una fonte primaria alla data/commit indicati. **[INFERENZA]** = deduzione mia, non scritta in fonte. **[NON CONFERMATO]** = non trovato o contraddetto.

## 1. Sintesi

| Domanda | Risposta |
|---|---|
| Minimo mensile Boat | **$20/mese** [VERIFICATO]. Non è una tassa: vale $20 di tempo VM (≈555 h di `default`) che scade a fine periodo. |
| Prezzo orario `default` (4 vCPU/8 GB) | **$0,036/h** [VERIFICATO] (≈$26,28 per 730 h). `small` $0,018, `large` $0,072, `xlarge` $0,200. |
| VM ferma | Nessun addebito di compute [VERIFICATO]; il minimo mensile resta dovuto se il piano è attivo. Saved snapshot oltre quota e proxy AI attivo si pagano dal wallet, anche a VM ferme. |
| Retention disco fermo | **Almeno 14 giorni** dallo stop normale con snapshot; poi *eleggibile* al cleanup automatico, attualmente **solo report** in produzione [VERIFICATO]. Nessuna garanzia oltre il minimo. |
| Wake via API | Resume esplicito con `POST /sandboxes/{id}/resume` (o `boat resume`). Il wake automatico da una richiesta HTTP all'app non è documentato. |
| Rete privata | **Non documentata.** IPv6 pubblico, SSH, URL pubblici HTTPS con token, `boat forward` (porta sandbox → localhost) e `--reverse` (porta locale → sandbox). |
| Regioni | Germania, Finlandia, Francia; **non selezionabile**; copie snapshot anche fuori UE [VERIFICATO]. |
| OpenBot hosted su Boat | **Un intero server OpenBot per account dentro una sandbox**; non è offload dei soli agenti [VERIFICATO]. |
| OpenBot managed | Starter €30/mo (25 GB), Standard €50 (50 GB, 2×), Pro €100 (100 GB, 4×); −20% annuale [VERIFICATO]. |

## 2. Claim vecchi: stato

| Claim | Stato | Dettaglio e fonte |
|---|---|---|
| "$20 minimo" | **Confermato** | [pricing](https://docs.boat.dev/pricing), [home](https://boat.dev/) ("$20 minimum per month"). Prima iscrizione: trial 7 giorni con carta, 25 h di calcolo, poi $20. |
| "$0,036/h" | **Confermato solo per `default`** | `small` $0,018/h, `large` $0,072/h. Non è un prezzo unico. [machines](https://docs.boat.dev/machines) |
| "14 giorni" | **Confermato come minimo, non come scadenza** | "at least 14 days". Cleanup "currently reports candidates without deleting them in production" ([stop](https://docs.boat.dev/snapshots/stop.md), [data-retention](https://docs.boat.dev/data-retention.md)). Dopo la cancellazione: `409 snapshot_data_expired`. |
| "15 min" | **Non è un TTL Boat per disco/snapshot/fork** | Boat: la macchina fermata è tenuta **10 minuti** (non fatturati) e un resume in quella finestra *di solito* riprende la stessa macchina con memoria e processi ([stop](https://docs.boat.dev/snapshots/stop.md)). I "15 minuti" trovati sono altro: scadenza URL firmati upload/download ([ssh-access](https://docs.boat.dev/ssh-access.md)), `boat run` auto-stop se il CLI muore, link dashboard monouso. Il "15 min" **dell'idle stop è di OpenBot** (Worker), non di Boat ([hosted-servers.md](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/hosted-servers.md), step 5 "Idle"). |
| "wake via API" | Confermato come resume esplicito | Vedi §4. Il wake-on-request nativo non è documentato. |
| "Boat ha idle timer" | **Falso** | FAQ: "boat has no idle timer. Run your own countdown" ([FAQ](https://docs.boat.dev/faq.md)). Esiste solo auto-stop a TTL (default 1 h da create/resume, max 30 giorni, spostato in avanti solo mentre un `boat prompt` è attivo) ([auto-stop](https://docs.boat.dev/long-running-tasks/auto-stop.md)). |

## 3. Pricing e unità di fatturazione Boat

Fonte: [Pricing](https://docs.boat.dev/pricing.md), [Sizes](https://docs.boat.dev/machines), [Limits](https://docs.boat.dev/limits), [Billing](https://docs.boat.dev/billing.md). Letti 2026-11-19. La pagina prezzi riporta confronto con altri provider "checked on 2026-11-08".

### 3.1 Taglie [VERIFICATO]

| Taglia | $/h | vCPU | RAM | Disco (file utente) | $/730 h | ore coperte da $20 |
|---|---|---|---|---|---|---|
| `small` | 0,018 | 2 | 4 GB | 51 GB | 13,14 | 1.111 |
| `default` | 0,036 | 4 | 8 GB | 51 GB | 26,28 | 555 |
| `large` | 0,072 | 8 | 16 GB | 111 GB | 52,56 | 277 |
| `xlarge` (piano ≥$100) | 0,200 | 16 | 32 GB | 251 GB | 146,00 | 100 |

- Fatturazione **al secondo**, solo mentre la sandbox gira. x86_64, nessuna GPU, vCPU **condivise** su host dedicati Boat ("best for bursts"; per carichi multi-ora al 100% CPU la FAQ consiglia calcolo dedicato).
- "Disk" = spazio dei tuoi file; OS e tool preinstallati sono esclusi. Nessuna taglia custom, nessuna sopra `xlarge`.
- Cambio taglia: stop, poi `resume --type`. Riduzione fallisce se i dati non entrano ([change-size](https://docs.boat.dev/machines/change-size.md)).
- Consumo VM in "ore di `default`": small 0,5, default 1, large 2, xlarge 5,56.

### 3.2 Piani [VERIFICATO]

| Piano | Sandbox contemporanee | Start inclusi min/ora/giorno | VM inclusa | Saved snapshot inclusi |
|---|---|---|---|---|
| Trial 7 gg (carta obbligatoria) | 2 | 5/25/75 | 25 h totali, no `large`, auto-stop ≤2 h, no saved snapshot nuovi | – |
| $20 | 100 | 12/60/200 | $20 (555 h default) | 10 |
| $100 | 300 | 30/210/840 | $100 | 50 |

Il piano è addebitato su carta; l'overage dal **wallet** (USD, non scade, top-up da $15; bonus ≥$200). Tempo incluso non si accumula tra periodi.

Costi extra [VERIFICATO]:

- VM oltre l'incluso: stesse tariffe orarie, dal wallet.
- Saved snapshot oltre quota: **$0,056/giorno** ciascuno ($1,68/30 g); cancellabili 7 giorni dopo wallet vuoto.
- Start oltre incluso: $0,03 fino a 1,5×, $0,05 fino a 2×, $0,07 fino a 6× (min 3×); oltre fallisce con 429, **mai accodato**. create, fork e resume contano; un resume che riprende la macchina trattenuta **non** conta.
- Proxy credenziali AI: **$1 per ogni giorno acceso + $1 per 1.000 richieste**, anche a sandbox ferme.
- Egress, snapshot automatici, IPv6 pubblico, URL pubblici: inclusi.
- Wallet vuoto + tempo incluso finito: 24 ore di grace, poi stop con snapshot (non cancellazione). Sulla carta fallita vedi [billing](https://docs.boat.dev/billing.md#running-out).

### 3.3 Calcoli riproducibili

```sh
python3 - <<'E'
r = {'small':0.018,'default':0.036,'large':0.072,'xlarge':0.2}
for k,v in r.items(): print(k, round(v*730,2), round(20/v,1))      # mese pieno, ore coperte da $20
for h in (50,176,555,730,1460):
    c = h*0.036; print(h, 'VM', round(c,2), 'addebito', round(max(20,c),2))   # piano $20 + wallet
print('saved snapshot 30g', round(0.056*30,2), '| proxy 30g', 30*1, '| +10k req', 30+10)
E
```

Esiti: default 24/7 = **$26,28** ($20 piano + $6,28 wallet); small 24/7 = $13,14 di compute, coperto dal minimo $20; default 176 h/mese (8 h × 22 gg) = $6,34 di compute, coperto dal minimo $20; 2 default 24/7 = $52,56 ($20 + $32,56). **Al netto degli extra**, il totale del piano da $20 è $20 fino a circa 555 h/mese di `default`, poi $0,036 × ore.

[INFERENZA] Per uso sporadico (poche decine di ore/mese) il minimo $20 domina: un provider senza minimo costerebbe meno. La stessa pagina Boat lo ammette ("Below about $20 of use a month, providers with a $0 plan or free credits cost less").

## 4. Stop, resume, fork, TTL

Fonti: [stop](https://docs.boat.dev/snapshots/stop.md), [resume-and-fork](https://docs.boat.dev/snapshots/resume-and-fork.md), [what a snapshot saves](https://docs.boat.dev/snapshots/whats-saved.md), [auto-stop](https://docs.boat.dev/long-running-tasks/auto-stop.md), [readiness](https://docs.boat.dev/readiness.md).

[VERIFICATO]:

- **Nessuna pausa garantita.** Lo stop normale salva il disco (snapshot finale); la macchina viene rimossa, a parte la finestra di riuso descritta sotto. Stati API: `archiving`/`archived` = CLI `stopping`/`stopped`.
- Snapshot automatici ogni minuto mentre gira + uno allo stop normale. Salvano il disco, **non la memoria né i processi**. Ripartendo da snapshot, i processi avviati a mano non tornano; unit systemd abilitate e container Docker ripartono; `/tmp` e `~/.cache` non sono salvati; hostname, IP e chiave host SSH cambiano.
- Macchina fermata tenuta per un massimo di 10 min non fatturati: il resume semplice in quella finestra di solito riusa la stessa macchina, con memoria, processi e IP, **senza garanzia**. Dopo 10 min parte sempre una nuova macchina da snapshot.
- Fork e resume su nuova macchina usano lo snapshot più recente. Nessun ripristino della VM a un punto precedente; dagli snapshot più vecchi, tenuti di solito meno di un giorno, si possono scaricare file finché sono disponibili.
- Retention del più recente snapshot automatico: ≥14 giorni dallo stop; un resume ricomincia il conteggio dal prossimo stop. Il cleanup è **solo report** in produzione: non cancella i candidati. Non vale con zero data retention, snapshot disattivati o cancellazione esplicita ([data-retention](https://docs.boat.dev/data-retention.md)).
- Per conservare il disco oltre il minimo: creare un saved snapshot prima del giorno 14, anche da sandbox ferma (10 inclusi nel piano $20; nessuna scadenza programmata, salvo possibile cancellazione degli extra dopo 7 giorni a wallet vuoto).
- Stop rifiutato se lo snapshot fallisce: sandbox resta in esecuzione, **contatore di fatturazione in pausa**; dopo 3 giorni di fallimenti stop forzato con perdita delle scritture successive all'ultimo snapshot buono.
- Hook `~/.boat/pre-stop` (60 s, non eseguito con `--force` né su saved snapshot) per salvare stato applicativo prima dello snapshot [documentato in [stop](https://docs.boat.dev/snapshots/stop.md#save-app-state-before-a-stop); la nota di OpenBot "boat's documentation does not show it yet" è quindi **superata**].
- Resume/fork: "a few seconds"; file idratati in background; attendere stato `ready`/`idle`; servizi e Docker partono qualche secondo dopo `ready`.
- Fork di sandbox in esecuzione usa l'ultimo snapshot di fondo (≤1 minuto di ritardo); un fork non eredita il TTL (1 h di default).

### 4.1 Wake e stop via API [VERIFICATO]

| Azione | Endpoint | Chiave minima |
|---|---|---|
| Stop | `POST /sandboxes/{id}/stop` (`{"force":true}` opzionale) | `sandbox.stop` |
| Resume | `POST /sandboxes/{id}/resume` (`type`, `ttlSeconds`, `environment`) | `sandbox.resume` (preset `ci`; vecchie chiavi `ci` non l'hanno: creare nuova) |
| Stato | `GET /sandboxes/{id}`; attendere `archived`/`ready` | `sandbox.read` |
| Webhook | `ready`, `error`, `archived`, `hydrated`, `degraded`, `recovered` (max 10) | `account.admin` |

Base: `https://boat.dev/api/v1`. Header `Idempotency-Key` consigliato su create/fork. Resume può rispondere `409 sandbox_stopping` o `409 snapshot_data_expired`; `failFast` dà 503 `no_ready_machine` in ~1,5 s senza costo ([fail-fast](https://docs.boat.dev/machines/fail-fast.md)).

[INFERENZA] Per automatizzare il wake su richiesta, un componente esterno alla sandbox (es. ZimaOS o Worker) deve chiamare `resume` e poi attendere `ready`. Un resume che riusa la macchina trattenuta non conta come start; gli start oltre quota costano $0,03–0,07.

## 5. Rete, SSH e accesso al harness

Fonti: [SSH](https://docs.boat.dev/ssh-access.md), [Public URLs](https://docs.boat.dev/hosting.md), [Security](https://docs.boat.dev/security.md), [Customize](https://docs.boat.dev/integrated-agents/customize.md#reach-your-own-app-from-the-sandbox), [Firewall](https://docs.boat.dev/hosting/firewall.md).

[VERIFICATO]:

- Ogni sandbox: IPv6 pubblico + IPv4 in uscita (alcune sandbox senza IPv4 pubblico proprio: `sshEndpoint host:porta`). **L'IP cambia se il resume usa una nuova macchina.** Inbound rifiutato tranne SSH e porte pubblicate.
- `boat ssh`, `boat scp`, `boat exec` (più veloce di SSH, 30 s default, max 600 s via API, `--detach` senza limite), `boat forward --remote PORT` (porta sandbox → localhost tuo, nulla di pubblico), `boat forward --reverse --local PORT` (porta tua → `127.0.0.1` nella sandbox, stessa sessione SSH; **il tunnel non sopravvive a stop/resume**).
- Altri client SSH: `POST /sandboxes/{id}/sshkey` restituisce `hostKey` e `machineIp`/`sshEndpoint`; va ripetuto a ogni resume/fork.
- URL pubblici: `https://<sub>-<porta>.on.boat.dev`, fino a 50 porte, di default con `?_token=` ("treat as password", nessun controllo di identità Boat); `--public` senza token. URL e token **restano stabili dopo resume**. Niente domini custom.
- Raw TCP/UDP via IP pubblico: richiede `ufw allow`; le regole firewall non sono nello snapshot.
- Firewall: tenere aperti TCP 8911 e tunnel WireGuard, altrimenti sandbox `degraded`.
- Chiave API dentro la sandbox: funziona solo sulla propria sandbox (exec, file, ssh, prompt, snapshot) e non può creare/resume altre; assente con `--no-env` o "Safe for third parties".
- API agent harness: `POST /sandboxes/{id}/prompt` con `provider` (`codex`, `claude`, `pi`, `opencode`, `prime`, `kimi`, `mistral`), più eventi, conversazioni, steer, interrupt ([harnesses](https://docs.boat.dev/integrated-agents/harnesses-and-models.md)). Hermes e OMP **non** sono harness integrati; si installano da sé nella VM (FAQ: "install and run any other CLI agent yourself").

**[NON CONFERMATO] Rete privata**: nessuna VPC, VPN o peering tra sandbox e rete domestica documentata (ricerca testuale su `llms-full.txt` senza esiti salvo il WireGuard interno di Boat). Customize afferma: "A sandbox has no route back to your laptop". Un OpenBot su ZimaOS è quindi raggiungibile da Boat solo via (a) il relay account di OpenBot, (b) un endpoint pubblico/tunnel che si espone, o (c) `boat forward --reverse` da una macchina con CLI Boat attiva. [INFERENZA] (c) richiede un processo persistente da riavviare a ogni stop/resume.

Latenza: documentata 100–200 ms da USA/America Latina verso l'UE; per l'Italia non ci sono dati Boat [INFERENZA: bassa, regione UE].

## 6. Regioni e residenza dati [VERIFICATO]

[Compliance](https://docs.boat.dev/compliance.md), [FAQ](https://docs.boat.dev/faq.md): sandbox in Germania, Finlandia, Francia. Nessuna scelta di regione, nessuna regione USA/Asia. Copie di snapshot possono stare fuori UE. SOC 2 "in progress". Uptime sandbox 99,95% misurato su storico (non SLA contrattuale); status: `status.ascii.dev`. Per produzione la doc chiede di scrivere al supporto prima del lancio.

## 7. Modelli e autenticazione (non assumere credenziali incluse)

Fonti: [Keys and subscriptions](https://docs.boat.dev/integrated-agents/keys.md), [AI credentials](https://docs.boat.dev/ai-credentials.md), [Anthropic legal](https://code.claude.com/docs/en/legal-and-compliance), [OpenBot provider-terms](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/provider-terms.md).

[VERIFICATO]: **Il piano Boat non include credenziali, abbonamenti o crediti per i modelli.** Si collega un abbonamento o una chiave API propri; senza credenziali `boat prompt` fallisce con `409 provider_not_configured`.

| Fonte credenziali | Come | Chi può leggerle |
|---|---|---|
| Account Boat (dashboard "Agents & Proxying") | Abbonamenti Claude Pro/Max, ChatGPT Plus/Pro/Team, Kimi Code, Mistral Le Chat, Grok; oppure API key Anthropic, OpenAI, OpenRouter, DeepSeek, ecc.; Bedrock | **Chiunque abbia shell nella sandbox** (l'utente è root con sudo) |
| Proxy credenziali AI | Placeholder nella sandbox; Boat inietta la chiave reale | Nessuno nella sandbox. **$1/giorno + $1/1.000 richieste.** Non copre Bedrock né il sign-in Kimi Code |
| Per sandbox | `boat new --no-env -e ANTHROPIC_API_KEY=… ` (o `CLAUDE_CODE_OAUTH_TOKEN`) | Solo quella sandbox |

Altri punti:

- Un ambiente con "Safe for third parties" (scelta predefinita nell'onboarding "platform") **trattiene tutte le credenziali**: i prompt falliscono anche se la dashboard le mostra connesse.
- Gli snapshot salvano il disco com'è: segreti scritti su file finiscono nello snapshot. Preferire proxy o `--no-env`.
- Più account per provider con switch a caldo (utile per limiti di abbonamento).
- Dal punto di vista Boat i dati sono tuoi, ma **Boat non garantisce che i termini del provider permettano l'uso**. Anthropic (letto 2026-11-19): OAuth/abbonamento è per uso ordinario individuale; chi sviluppa prodotti con Agent SDK deve usare API key; vietato instradare richieste su credenziali Free/Pro/Max/Ultra per conto di utenti; non vieta "unmodified Claude Code" con abbonamento dell'utente, "including where a platform hosts Claude Code". OpenBot ammette di non avere conferma da Anthropic e giudica "non chiaro/alto rischio" l'uso con abbonamento su host condivisi o con membri del team.
- **Host gateway** (modello servito dal PC/ZimaOS): Boat non ha una funzione dedicata. Documenta solo `forward --reverse` per esporre un servizio locale (es. Ollama su 11434) a `127.0.0.1` dentro la sandbox, e "custom API" via proxy solo per hostname HTTPS pubblici. [INFERENZA] Un gateway su ZimaOS richiede quindi tunnel inverso persistente o endpoint pubblico autenticato. Il gateway OMP/Boat citato nelle skill locali è **tooling locale, non verificato come feature ufficiale Boat**.

Costo modelli: non incluso nei calcoli di §3. Abbonamenti o token API sono a parte.

## 8. OpenBot hosted su Boat (architettura)

Fonti (commit `8ee2c3297cc4ef4af1106ee441fe0366322eca40`, v0.73.0, 2026-11-19): [docs/hosted-servers.md](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/hosted-servers.md), [docs/architecture/servers.md §Hosted servers](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/servers.md), [packages/contracts/src/hosted-servers.ts](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/packages/contracts/src/hosted-servers.ts), [packages/contracts/src/billing.ts](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/packages/contracts/src/billing.ts), [apps/auth-api/src/server/boat-client.ts](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/apps/auth-api/src/server/boat-client.ts).

### 8.1 Whole server, non offload [VERIFICATO]

- Quando OpenBot usa Boat, ogni server ospitato è una sandbox per l'account, con la build Linux di OpenBot su Xvfb; dopo il primo avvio è un normale host remoto. Il Worker account (Cloudflare Worker + D1) crea, riprende e cancella sandbox da una snapshot nominata (`HOSTED_SERVER_TEMPLATE`) con `noEnv: true`. Sui permessi c'è una discrepanza: [la doc di architettura](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/architecture/servers.md#hosted-servers) dice che la chiave del Worker non può leggere file né eseguire comandi, ma [il codice del Worker](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/apps/auth-api/src/server/hosted-server-service.ts#L2898-L2905) invoca l'API comandi per riavviare OpenBot dopo un resume a caldo o uno stop fallito. Permessi effettivi in produzione non verificati.
- I client (desktop, web, mobile) si connettono come a un qualsiasi host remoto; la sandbox pubblica l'host al servizio di OpenBot.
- Provider/agent: OpenBot non vende modelli; ogni server parte senza provider e il login si completa dal dispositivo dell'utente ([Providers](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/hosted-servers.md)).
- **Offload dei soli agenti su Boat: non trovato.** Ricerca su `docs/`, README e `src/main` per offload/ssh workspace/remote execution senza esiti. [INFERENZA] Non esiste un'architettura "OpenBot a casa + agenti in sandbox Boat" supportata; sarebbe un'integrazione da costruire (es. client OMP/Codex/Hermes dentro Boat che parlano allo stesso OpenBot). I docs descrivono solo "self-hosted" (stesso build su tuo computer: [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/self-hosted-server.md), [docker.md](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/docker.md), [umbrel.md](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/umbrel.md)) e il server hosted.

### 8.2 Idle, wake e retention in OpenBot [VERIFICATO, dichiarato da OpenBot]

- Il server riporta ogni minuto se è in uso (agente attivo, desktop remoto, trasferimento file, client connesso con azione utente negli ultimi 5 min, app con focus fino a 30 min). Il Worker (cron) ferma un server senza attività da **15 minuti**: `desired_state='idle'`, Boat salva il disco. Non ferma se la prossima routine è entro 10 minuti.
- Wake: il client chiama `POST /v2/hosting/servers/:id/wake`, il cron anticipa la prossima routine, webhook/cron fanno ripartire un server in uso fermato da Boat, e Signal chiede al Worker il wake per eventi Slack/Discord/Telegram indirizzati a OpenBot. È il Worker a chiedere il resume a Boat. I messaggi del client non sono accodati nel Worker; per gli eventi dei connettori Signal ha invece una [coda volatile fino a 10 minuti](https://github.com/nightly-labs/openbot/blob/8ee2c3297cc4ef4af1106ee441fe0366322eca40/docs/hosted-servers.md#connector-events), quando dispone della chiave di coda dell'host.
- Lease: ogni create/resume manda `ttlSeconds: 7200`; l'activity report lo estende con `PATCH` quando restano <1 h.
- **Keep-alive anti-scadenza**: OpenBot assume che Boat cancelli il disco 14 giorni dopo lo stop (con email al giorno 11) e fa partire server idle con ultimo uso 10–14 giorni fa per rinnovare lo snapshot (max 144 start/giorno per Worker, condividendo 200 start/giorno e 100 sandbox attive col piano Boat). **[DISCREPANZA]**: la doc Boat attuale parla di "at least 14 days", cleanup solo report, e **non menziona alcuna email al giorno 11** (grep su `llms-full.txt` senza esiti). La logica OpenBot è prudente, ma non è garanzia Boat.
- Stop con SQLite: Boat salva i file senza pausa; uno snapshot durante la scrittura ha danneggiato `openbot.db`. OpenBot usa `~/.boat/pre-stop` che ferma `openbot.service` prima dello snapshot. Test del 2026-11-05: salvataggio fallito per 18 ore (`stop.status: "failing"`, restore del disco bloccato); procedura manuale. Vedi §Lifecycle step 5.
- Misure OpenBot: wake 0.37.0 il 2026-10-11 ≈ Boat ready 4 s, `openbot.service` 17 s, host registrato 22 s; con release in staging 3 min 35 s. Resume 2026-09-28: 7–34 s dal resume all'avvio OpenBot.

### 8.3 Sizing e prezzo OpenBot managed

Piani (da `billing.ts` e [openbot.run/pricing](https://openbot.run/pricing), letta 2026-11-19; IVA esclusa):

| Piano | Mensile | Annuale (−20%, per mese) | Storage piano | Membri | Macchina su Boat |
|---|---|---|---|---|---|
| Starter | €30 ($36) | €24 | 25 GB | 1 | `default` per i nuovi server dal 2026-11-14; i precedenti restano `small` fino al cambio di piano o intervallo |
| Standard | €50 ($60) | €40 | 50 GB, 2× | 5 | `default` |
| Pro | €100 ($120) | €80 | 100 GB, 4× | 10 | `large` |

- Licenza commerciale a parte (Starter €10, Team €25; gratis fino al 2026-12-01 in promo). Uso personale sul proprio computer: gratis.
- Il Worker usa una macchina da **pool VPS Leaseweb** dell'operatore quando disponibile, altrimenti Boat; un server su Boat può essere spostato su VPS (`move`). Quindi il prezzo managed **non** implica che la macchina sia Boat.
- Rimborsi: solo via email entro 24 h dal primo pagamento, meno fee €3 / $3,60 / 13,20 zł, una volta per account; nessun rimborso per modifiche successive.
- Dopo la fine del piano: server fermato con dati tenuti; su host operatore 30 giorni prima della cancellazione (se la sottoscrizione Stripe è `canceled`).

**[DISCREPANZA su risorse]**: `HOSTED_SERVER_SIZES` nel codice (commit 8ee2c32) dichiara `small` 12 GB, `default` 50 GB, `large` 125 GB. La doc Boat attuale dichiara 51/51/111 GB. OpenBot stesso nota che il filesystem root mostrava 69 GB su `small` e `default` e che il disco di `large` non è mai stato misurato ("Not confirmed"). Non usare i GB OpenBot per dimensionare ZimaOS vs Boat senza misurare.

**[INFERENZA] Confronto**: Boat `default` 24/7 costa $26,28/mese di sola VM, più modelli. Il Starter managed (€30/$36/mese, €24 annuale) è quindi dello stesso ordine ma **include** gestione, update, wake, billing e (a volte) VPS; per contro è un server OpenBot nel cloud OpenBot, **non** il tuo OpenBot su ZimaOS con agenti su Boat. Non usare questo confronto come stima dell'architettura scelta senza il parent.

## 9. Scenari di costo (stima, solo Boat; modelli esclusi)

Assunzioni esplicite: USD, taglia `default`, nessuna IVA, wallet con saldo; ore = ore di VM accese.

| Scenario | Calcolo | Mese |
|---|---|---|
| A. Nessun uso Boat | – | $0 (nessun piano attivo) |
| B. Worker Boat a evento, 50 h/mese `default` | 50 × 0,036 = $1,80 → minimo piano | **$20** |
| C. Dev/browser/build 8 h × 22 gg | 176 × 0,036 = $6,34 → minimo piano | **$20** |
| D. Una `default` 24/7 | 730 × 0,036 = $26,28 | **$26,28** |
| E. Una `small` 24/7 | 730 × 0,018 = $13,14 → minimo piano | **$20** |
| F. Due `default` 24/7 | 1.460 × 0,036 = $52,56 | **$52,56** |
| G. Aggiunta: proxy AI 30 giorni | 30 × $1 + richieste (10k → $10) | **+$30 … +$40** |
| H. Aggiunta: 11 saved snapshot per 30 giorni | 1 extra × $0,056 × 30 | **+$1,68** |
| I. 30 resume aggiuntivi dopo aver già superato la quota aggregata di start | ogni start extra $0,03–0,07 | variabile |

[INFERENZA] Gli scenari ignorano IVA e differenze di periodo/fatturazione. Circa 555 ore aggregate di `default` consumano i $20 inclusi; con più VM, taglie diverse, proxy, saved snapshot e start extra non basta contare le ore di una sola macchina. Gli start hanno quote anche al minuto e all'ora: picchi brevi possono superarle pur restando sotto 200 al giorno.

## 10. Rischi e limiti da portare al parent

1. **Retention**: almeno 14 giorni dallo stop normale; il cleanup automatico oggi segnala i candidati senza cancellarli. Per conservare dati oltre il minimo usare saved snapshot e backup esterni (`boat snapshot pull`).
2. **Integrità dati**: snapshot Boat di un DB SQLite in scrittura può danneggiarlo; OpenBot lo mitiga con pre-stop. Un OpenBot/DB su ZimaOS separato evita il problema; agenti su Boat con `--no-env` e snapshot disattivabili (`snapshots:false`) sono usa-e-getta.
3. **Wake**: il wake automatico su richiesta non è documentato da Boat; per automatizzarlo, prevedere un componente esterno che invochi il resume esplicito.
4. **Rete**: l'IP cambia se il resume usa una nuova macchina; peering privato non documentato; URL pubblici token-gated (un token trapelato = accesso).
5. **Credenziali**: non incluse; chiavi su disco visibili a root nella sandbox; proxy a pagamento; abbonamenti Claude su host condiviso: rischio ToS dichiarato da OpenBot e restrizioni Anthropic su terze parti.
6. **Shared CPU/RAM**: 8 GB `default` può essere stretto con OpenBot + agenti + browser; OpenBot ha guardie di memoria su hosted (vedi §Memory nella doc).
7. **Regione**: solo UE (DE/FI/FR); copie snapshot anche extra-UE.
8. **Limiti tecnici**: 10.000 richieste API/60 s per IP; exec attivo max 600 s via API; file JSON ≤5 MiB (URL firmati oltre); retention history comandi 7 giorni.

## 11. Non verificato in questa ricerca

- Qualsiasi esecuzione reale su Boat (nessuna sandbox creata, nessuna spesa).
- Latenza ZimaOS↔Boat, banda, stabilità di `boat forward --reverse` oltre i cicli stop/resume.
- Se l'abilitazione del cleanup retention avverrà e con quale preavviso.
- Prezzo Boat per Italia con IVA/fatture; piani org/seats oltre una riga.
- Se il Worker OpenBot gira davvero su Boat per i clienti in questo momento (il codice dice "boat claim, pool prima"). `leaseweb-pool.ts boat` elenca i server su Boat, ma non ho accesso ai dati di produzione.
- Qualsiasi API OpenBot per client headless/esterni. Questa slice non l'ha analizzata (vedi lavoro parallelo su harness remoto).
