# Guida passo passo — OMP Devbox su ZimaOS

Questa guida porta da zero a un ambiente persistente sul server con OMP, tmux, orca-cli e Chromium condiviso. Dopo l'installazione iniziale, la gestione normale avviene entrando in SSH nel container: non serve usare `docker compose` dal terminale root di ZimaOS.

## 1. Cosa viene creato

Il container `omp-devbox` contiene:

- OpenSSH server;
- `tmux`;
- OMP;
- `orca-cli/orca`;
- `rg`, Git, `gh`, Git LFS;
- Bun, Node/npm, Python, Go e build tools;
- Vim completo + Neovim stable con configurazione Kickstart.nvim persistente;
- Chromium;
- Chrome DevTools MCP per dare a OMP accesso allo stesso Chromium;
- Xvfb + Openbox per il display virtuale;
- x11vnc + noVNC, ma **spenti normalmente**;
- helper `browser-service`, `browser-gui`, `enable-fusion-harness`, `omp-session`, `omp-sync-import`, `devbox-health`.

Persistono fuori dal container:

```text
/DATA/AppData/omp-devbox/persist   -> /persist
/DATA/AppData/omp-devbox/workspace -> /workspace
```

Quindi ricreare il container non elimina configurazione OMP, browser profile, chiavi SSH, stato Orca e repository.

Il Compose include anche `zima-admin`, un esecutore SSH separato per
l'amministrazione dell'host con approvazione umana. Non riceve privilegi host,
socket Docker o porte pubblicate. La sua chiave SSH resta fuori da devbox;
richieste e risultati passano per una directory condivisa. Vedi la sezione 20.

---

## 2. Pubblica una volta l'immagine Docker

ZimaOS può importare il Compose dalla UI, ma deve poter **scaricare** l'immagine da un registry. Il metodo più comodo è GHCR.

### Metodo consigliato: GitHub Actions + GHCR

1. Crea un repository GitHub chiamato, per esempio, `omp-devbox` (il sorgente del kit non contiene segreti).
2. Estrai questo kit e, dalla sua cartella, inizializza/pusha il repository:

```bash
git init
git add .
git commit -m "feat: add persistent OMP devbox"
git branch -M main
git remote add origin git@github.com:TUO_UTENTE/omp-devbox.git
git push -u origin main
```

Se preferisci HTTPS, usa il normale URL HTTPS del repository al posto del remote SSH.

3. Il workflow `.github/workflows/build-image.yml` partirà sul push di `main`. Prima costruisce e **avvia realmente** la variante AMD64 come smoke test (`devbox-health`, Chromium/CDP, GUI spenta di default e un vero login SSH con chiave pubblica); solo dopo il test costruisce AMD64 + ARM64 e pubblica:

```text
ghcr.io/TUO_UTENTE/omp-devbox:latest
```

4. Se il package GHCR è privato, rendilo pubblico dalle impostazioni del package **oppure** configura in ZimaOS le credenziali del registry. L'immagine non contiene API key, chiavi SSH o password VNC: quelle vengono passate solo a runtime.

### Alternativa: build dal tuo PC

Se hai Docker sul PC:

```bash
docker build -t TUO_REGISTRY/omp-devbox:latest .
docker push TUO_REGISTRY/omp-devbox:latest
```

Poi usa quell'indirizzo nel Compose ZimaOS.

---

## 3. Prepara una chiave SSH

Sul PC dal quale vuoi collegarti:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/omp_devbox -C "omp-devbox"
```

Visualizza la pubblica:

```bash
cat ~/.ssh/omp_devbox.pub
```

Su PowerShell:

```powershell
Get-Content $HOME\.ssh\omp_devbox.pub
```

Copia **l'intera riga** `ssh-ed25519 ...`.

---

## 4. Modifica `zimaos-compose.yml`

Cambia questi due valori:

```yaml
image: ghcr.io/REPLACE_WITH_YOUR_GITHUB_USER/omp-devbox:latest

DEVBOX_AUTHORIZED_KEYS: "ssh-ed25519 AAAA..."
```

Puoi lasciare:

```yaml
DEVBOX_VNC_PASSWORD: ""
```

e impostare la password VNC in seguito dall'interno del container con `browser-gui password`. È il metodo che consiglio, perché la password non resta nel Compose. Se preferisci automatizzarla al boot, puoi invece valorizzare `DEVBOX_VNC_PASSWORD`.

Le porte sono:

```text
2222 -> SSH del devbox
6080 -> noVNC, ma c'è un listener solo quando esegui browser-gui start
```

**La porta CDP 9222 non va aggiunta.** Rimane raggiungibile solamente come `127.0.0.1:9222` dentro devbox.

Se vuoi usare una cartella già esistente con i repository, modifica solo il lato host:

```yaml
- /DATA/LaTuaCartellaProgetti:/workspace
```

Per una prima installazione consiglio invece la cartella nuova già indicata nel file.

---

## 5. Importa il Compose dalla UI di ZimaOS

Dalla dashboard ZimaOS:

1. premi `+`;
2. scegli **Install a customized app**;
3. premi **Import**;
4. apri la scheda **Docker Compose**;
5. incolla il contenuto di `zimaos-compose.yml`;
6. premi **Submit** e poi installa.

È il flusso previsto dalla documentazione ZimaOS per le Custom App.

A questo punto non devi più entrare nel terminale root dell'host per la gestione normale.

---

## 6. Configura l'alias SSH sul PC

Nel file `~/.ssh/config`:

```sshconfig
Host devbox
    HostName IP_DEL_TUO_SERVER
    Port 2222
    User dev
    IdentityFile ~/.ssh/omp_devbox
    ServerAliveInterval 30
```

Da quel momento:

```bash
ssh devbox
```

Al primo collegamento accetta la host key.

Le host key SSH sono salvate in `/persist`, quindi non cambiano quando ricrei il container.

---

## 7. Verifica l'ambiente

Dopo l'accesso SSH:

```bash
devbox-health
```

Dovresti vedere disponibili almeno:

```text
omp
orca
rg
git
gh
tmux
bun
node
npm
python3
go
chromium
chrome-devtools-mcp
browser CDP
```

Controlla anche:

```bash
omp --version
orca version
rg --version
browser-service status
```

---


## 7.5 Vim e Neovim con Kickstart.nvim

L'immagine include `vim` completo e installa Neovim dalla release **stable ufficiale** al momento del build, invece di usare la versione spesso arretrata dei repository Debian. Include anche le dipendenze richieste dal Kickstart corrente: `git`, `make`, compilatore C/C++, `ripgrep`, `fd`, `tree-sitter` CLI, `unzip`, Node/npm e `xclip`.

Il CLI `tree-sitter` è fissato a `0.25.10`: le release più recenti richiedono
`GLIBC_2.39`, mentre `node:24-bookworm` fornisce `glibc 2.36`. Senza il pin,
la fase `npm install --global tree-sitter-cli` può installare un binario che
poi non parte nel container.

Il repo `nvim-lua/kickstart.nvim` viene clonato nell'immagine come seed. Al primo avvio del container viene copiato in:

```text
/persist/nvim
```

e collegato a:

```text
/persist/config/nvim -> /persist/nvim
```

Poiché `XDG_CONFIG_HOME=/persist/config`, `nvim` usa automaticamente quella configurazione. Le modifiche che fai a `init.lua` restano quindi sul volume `/persist` anche quando aggiorni o ricrei il container. Se esiste già una configurazione Neovim in `/persist/config/nvim`, l'entrypoint la lascia intatta.

Verifica:

```bash
vim --version | head -n 1
nvim --version | head -n 1
fd --version
tree-sitter --version
readlink /persist/config/nvim
```

Al primo avvio di:

```bash
nvim
```

Kickstart usa il package manager integrato `vim.pack` del Neovim corrente per scaricare/configurare i plugin. I successivi rebuild dell'immagine non sovrascrivono la tua configurazione persistente.

## 8. Primo login OMP sul server

La sincronizzazione descritta dopo **non copia** `agent.db`, `.env` o altri token dal PC. È intenzionale: così non trasferiamo alla cieca credenziali e DB SQLite mentre OMP è in esecuzione.

La prima volta avvia:

```bash
omp
```

ed effettua `/login` per i provider che usi.

Se il login OAuth necessita di interazione con il browser, puoi prima fare:

```bash
browser-gui start
```

per vedere il Chromium del server.

OMP salva le proprie credenziali server-side in `/persist/omp`, quindi sopravvivono alla ricreazione del container.

### Fusion Harness incluso nell'immagine

L'immagine abilita automaticamente l'estensione OMP-compatibile:

```text
/opt/omp/fusion-harness/fusion-harness.ts
```

e installa il plugin `pi-commandcode-provider` insieme alla dipendenza YAML
usata dal parser dello stack. Al primo avvio, se non esiste già, viene
copiato in `/persist/omp/agent/fusion-harness/model-stack-trio.yaml` lo stack
di esempio incluso nell'immagine. Se hai già un tuo stack, non viene
sovrascritto.

Dentro OMP sono quindi disponibili:

```text
/fh
/fh on
/fh-system-prompt
/fh-only <slot> <prompt>
/fh-opinion <prompt>
/fh-fusion "<ricerca>" "<istruzione di merge>"
/fh-debate [--rounds N] <prompt>
/fh-collaborate <prompt>
/fh-model
/fh-reset
```

Controlla i modelli realmente disponibili e modifica lo stack persistente:

```bash
omp models --json
$EDITOR ~/.omp/agent/fusion-harness/model-stack-trio.yaml
```

L'helper rimuove anche eventuali vecchi riferimenti alla checkout locale di
Fusion Harness dopo una sincronizzazione e mantiene il percorso interno
`/opt/omp/fusion-harness`. Il codice completo e le verifiche deterministiche
sono in `extensions/fusion-harness/` e `tests/test_fusion_harness.sh`.

---

## 9. Sincronizza la tua configurazione OMP locale

Questa è la parte pensata per mantenere il server allineato quando aggiungi skill, command, hook, tool, extension o plugin.

### Linux / macOS / WSL

Dalla cartella di questo kit sul PC:

```bash
./sync/sync-omp.sh devbox
```

### Windows PowerShell

```powershell
.\sync\sync-omp.ps1 -Remote devbox
```

Gli script usano `tar + scp + ssh`; non serve Docker.

### Cosa viene sincronizzato

Viene sincronizzato l’intero albero `~/.omp` (inclusi eventuali profili nominati), con poche esclusioni di sicurezza/runtime. Per esempio:

```text
~/.omp/agent/config.yml
~/.omp/agent/models.yml
~/.omp/agent/mcp.json
~/.omp/agent/skills/
~/.omp/agent/commands/
~/.omp/agent/rules/
~/.omp/agent/prompts/
~/.omp/agent/instructions/
~/.omp/agent/hooks/
~/.omp/agent/tools/
~/.omp/agent/extensions/
~/.omp/marketplaces.json
~/.omp/plugins/
```

A qualsiasi profondità sono esclusi di proposito:

```text
agent.db e relativi file SQLite
.env
sessioni / blob / log runtime
auth-broker.token / auth-gateway.token
node_modules
```

`node_modules` viene escluso perché copiare moduli installati su Windows/macOS dentro Linux può rompere plugin con dipendenze native. Se `~/.omp/plugins/package.json` esiste, il server esegue `bun install` per ricreare le dipendenze Linux.

I plugin creati con `omp plugin link` verso una directory **esterna** a `~/.omp` non possono essere replicati automaticamente: in quel caso metti il sorgente anche sul server oppure installa il plugin da Git/marketplace.

### Perché il browser server non rovina la tua config

La configurazione browser specifica del server resta **fuori da `~/.omp`**. Ci sono due piccoli file inclusi nell'immagine:

```text
/etc/devbox/omp-server.yml
/etc/devbox/omp-devbox-mcp.json
```

Il primo applica, tramite `PI_CONFIG_FILES`, solo questa differenza server-side:

```yaml
browser:
  enabled: false
```

Questo è intenzionale: nella release OMP corrente l'impostazione per collegare il browser built-in a un CDP esterno non è ancora parte della configurazione documentata. Se lasciassimo il browser built-in attivo, OMP potrebbe creare un secondo browser non corrispondente a quello che vedi via noVNC.

Il secondo file definisce invece un MCP `devbox-chromium` che esegue `chrome-devtools-mcp` verso:

```text
http://127.0.0.1:9222
```

All'avvio del container viene esposto a OMP tramite una sorgente MCP esterna (`~/.cursor/mcp.json` è un symlink al file dell'immagine). OMP scopre le configurazioni MCP di tool esterni oltre a `~/.omp/agent/mcp.json`; in questo modo l'integrazione browser è indipendente anche dai profili OMP.

Quindi la sincronizzazione può continuare a sostituire la tua `~/.omp` con quella locale senza perdere la configurazione browser del server. Se in futuro OMP rilascerà ufficialmente `browser.cdpUrl`, potremo semplificare questa parte eliminando il piccolo shim MCP.

---

## 10. Usa OMP con tmux

Il devbox configura tmux con `mouse on` e true color per `xterm-256color` (Termius). Su telefono puoi quindi scorrere lo storico con lo swipe/scroll senza entrare manualmente in copy-mode con `Ctrl+B` poi `[`. La configurazione vive in `/persist/config/tmux/tmux.conf` ed è collegata a `~/.tmux.conf`, quindi sopravvive alla ricreazione del container.

Puoi usare tmux normalmente:

```bash
tmux new -s progetto
cd /workspace/progetto
omp
```

poi staccarti con:

```text
Ctrl+B, poi D
```

OMP continua a girare sul server.

Ho incluso anche un helper più comodo:

```bash
omp-session start progetto /workspace/progetto
omp-session attach progetto
```

Elenco sessioni:

```bash
omp-session list
```

Leggi le ultime 200 righe senza attaccarti:

```bash
omp-session capture progetto 200
```

Invia un prompt a OMP dall'esterno della TUI:

```bash
omp-session send progetto "esegui i test e correggi gli errori"
```

Ferma la sessione:

```bash
omp-session stop progetto
```

Questi comandi sono anche molto facili da invocare da Hermes via SSH.

### Controllare OMP dal telefono (Collab)

Ogni sessione interattiva di OMP viene condivisa automaticamente con pieno
controllo (`collab.autoStart: control` in `/etc/devbox/omp-server.yml`) tramite
il relay cifrato end-to-end `my.omp.sh`. Dal browser del telefono puoi leggere
la sessione, scrivere prompt, interrompere e rispondere alle domande; `/model`,
`/compact`, `/resume` e bash restano riservati al terminale.

Il link non va copiato a mano: con il testo spezzato su più righe il token di
scrittura si corrompe e la pagina entra in sola lettura. Usa il QR:

```bash
omp-qr                       # elenca le sessioni condivise; con una sola mostra subito il QR
omp-qr 2                     # QR della sessione numero 2 dell'elenco
omp-session qr progetto      # QR della sessione tmux omp-progetto
omp-qr --view progetto       # link di sola lettura
```

`omp-session start` stampa il QR appena la sessione è condivisa. Fai uno
screenshot in Termius e aprilo con Google Lens. Il link dà pieno controllo della
sessione: trattalo come una password. Cambia dopo `/new`, `/resume` o `/fork`.

### Pannello per il telefono (nuove sessioni e slash command)

La chat Collab può solo scrivere all'agente: non avvia sessioni e non esegue
`/model`, `/compact`, `/new`, `/resume`. Per questo il devbox avvia all'avvio un
piccolo pannello web (porta `7690`, nessun LLM) che:

- elenca le sessioni tmux con stato (pronta / lavora / domanda) e il tasto
  **Apri chat** che apre il link Collab corretto, senza QR;
- crea una nuova sessione OMP (nome + cartella);
- mostra lo schermo della sessione e scrive nel terminale: tasti rapidi per
  gli slash command, tasti ↑ ↓ Invio Esc Tab per i selettori tipo `/model`,
  **Allarga** porta il terminale a 100 colonne (torna stretto quando rientri
  da Termius).

Pubblicazione tramite il tuo tunnel Cloudflare (container separato):

1. La porta `7690` deve essere pubblicata sull'host. Le app ZimaOS già
   importate **non** prendono le nuove porte con l'aggiornamento
   dell'immagine: nelle impostazioni dell'app aggiungi la porta
   `7690` → `7690` TCP (oppure reimporta `zimaos-compose.yml`).
2. In Cloudflare Zero Trust → Networks → Tunnels → il tuo tunnel → *Public
   hostname*: `omp.tuodominio.it` → `http://<IP-host-ZimaOS>:7690`.
3. Consigliato: Access → Applications → Self-hosted su quell'hostname con
   policy "email = la tua" (codice via email, piano gratuito). Il pannello può
   scrivere nei terminali: non lasciarlo protetto solo dal token.
4. Imposta `DEVBOX_PANEL_URL=https://omp.tuodominio.it` nell'app ZimaOS.
5. Da Termius: `omp-panel login` → screenshot → Google Lens. Il cookie dura un
   anno; aggiungi la pagina alla schermata Home. Solo in rete locale, senza
   tunnel: `omp-panel login http://<IP-ZimaOS>:7690` (l'IP del container,
   `172.x`, non è raggiungibile dal telefono).

Gestione: `omp-panel status|restart|logs`, `omp-panel rotate-token` per
scollegare tutti i browser. Il token sta in `/persist/panel/token`.

In alternativa, dalla chat Collab puoi chiedere all'agente "apri una sessione
X in /workspace/Y" o "manda /compact alla sessione Z": la skill
`devbox-sessions` (in `/etc/devbox/skills`) gli insegna a farlo con
`omp-session`/`omp-qr` e a risponderti con il link cliccabile. Costa un turno
LLM e non può comandare la propria sessione: per quella usa il pannello.

---

## 11. Come funziona il browser condiviso

All'avvio del container partono:

```text
Xvfb :99
Openbox
Chromium
```

Chromium usa il profilo persistente:

```text
/persist/chromium
```

e il suo CDP è:

```text
http://127.0.0.1:9222
```

OMP usa **quella** istanza tramite il server MCP `devbox-chromium`. Il browser built-in di OMP viene disabilitato nel solo ambiente server per evitare che venga creata una seconda istanza invisibile.

Dentro OMP puoi verificare la discovery con:

```text
/mcp list
/mcp test devbox-chromium
```

Controlla anche il processo browser:

```bash
browser-service status
```

Log:

```bash
browser-service logs
```

Riavvio del solo browser:

```bash
browser-service restart
```

Il browser rimane disponibile anche quando la GUI noVNC è spenta.

---

## 12. Attiva la GUI solo quando vuoi guardarla

Stato normale:

```bash
browser-gui status
```

mostrerà noVNC e x11vnc spenti.

La prima volta imposta una password VNC direttamente via SSH:

```bash
browser-gui password
```

La password viene salvata in `/persist/vnc/passwd` e sopravvive agli aggiornamenti del container.

Quando vuoi vedere lo stesso Chromium usato da OMP:

```bash
browser-gui start
```

Poi dal PC o telefono apri:

```text
http://IP_DEL_SERVER:6080/vnc.html?autoconnect=1&resize=scale
```

Inserisci la password VNC configurata in `DEVBOX_VNC_PASSWORD`.

Quando hai finito:

```bash
browser-gui stop
```

Questo spegne solamente:

```text
x11vnc
noVNC/websockify
```

**Chromium, Xvfb, le tab, i cookie e OMP continuano a funzionare.**

Puoi anche cambiare password dall'interno:

```bash
browser-gui password
```

### Cloudflare

Se vuoi raggiungerlo da Internet, punta un hostname del tuo Cloudflare Tunnel alla porta `6080` dell'host e proteggilo con **Cloudflare Access**. Non considero la sola password VNC una protezione sufficiente per pubblicare la GUI liberamente su Internet.

---

## 13. Collega Hermes allo stesso Chromium

Il CDP non viene esposto da Docker. Hermes può raggiungerlo tramite il server SSH di devbox.

Dentro il container Hermes serve una chiave SSH autorizzata in devbox. Poi crea un local-forward, per esempio:

```bash
ssh -N \
  -L 127.0.0.1:19223:127.0.0.1:9222 \
  -p 2222 dev@IP_DEL_SERVER
```

Dal punto di vista di Hermes, Chromium diventa quindi:

```text
http://127.0.0.1:19223
```

Imposta Hermes con:

```yaml
browser:
  cdp_url: http://127.0.0.1:19223
```

oppure usa:

```bash
BROWSER_CDP_URL=http://127.0.0.1:19223
```

A quel punto:

```text
OMP -- Chrome DevTools MCP --┐
                   v
               Chromium
                   ^
Hermes -- SSH/CDP -┘
                   |
                  Xvfb
                   |
             x11vnc/noVNC (solo quando attivo)
                   |
               tu dal browser
```

Il tunnel SSH di Hermes è il prossimo pezzo che conviene automatizzare una volta verificato manualmente che Hermes controlli correttamente la stessa sessione.

---

## 14. Git e GitHub CLI

Dentro devbox configura Git una volta:

```bash
git config --global user.name "Il tuo nome"
git config --global user.email "tu@example.com"
```

La config globale viene salvata in `/persist/gitconfig`.

Login GitHub CLI:

```bash
gh auth login
```

La config di `gh` usa `/persist/config`, quindi rimane persistente.

---

## 15. Orca CLI

Verifica:

```bash
orca version
```

Lo stato di Orca in `~/.orca` finisce in `/persist/orca`.

La versione inclusa è `github.com/orca-cli/orca`, cioè l'orchestratore standalone in Go, **non** la CLI dell'app Orca di stablyai.

---

## 16. Aggiornamenti senza toccare ZimaOS

Aggiorna OMP dentro il container:

```bash
omp-update
```

oppure una versione precisa:

```bash
omp-update 17.1.8
```

Aggiorna orca-cli:

```bash
orca-update
```

Questi aggiornamenti modificano il writable layer del container corrente. Se ZimaOS ricrea il container dall'immagine, torneranno le versioni contenute nell'immagine. Per rendere permanente un aggiornamento, fai rebuild/push dell'immagine.

La configurazione e i dati in `/persist` non vengono persi.

---

## 17. Backup

Le directory più importanti sono:

```text
/DATA/AppData/omp-devbox/persist
/DATA/AppData/omp-devbox/workspace
```

Il primo contiene configurazione OMP, credenziali OMP server-side, browser profile, chiavi SSH, stato Orca e config Git/gh.

Il secondo contiene repository e worktree.

---

## 18. Sicurezza da non cambiare

Non aggiungere mai al Compose:

```yaml
- "9222:9222"
```

CDP permette di controllare completamente Chromium, incluse tab e sessioni autenticate.

SSH è configurato con:

```text
root login: no
password login: no
public key: yes
TCP forwarding: yes (necessario per Hermes)
```

Il dev user ha `sudo` senza password **dentro il container** per poter installare strumenti di sviluppo. Ricorda però che `/persist` e `/workspace` sono mount reali: un coding agent con permessi ampi può modificare quei dati.

---

## 19. Troubleshooting rapido

### SSH non entra

Le build correnti sbloccano esplicitamente l'account `dev` per l'autenticazione a chiave mantenendo `PasswordAuthentication no`, e correggono `/persist` a permessi `755` per essere compatibili con `sshd StrictModes`. Il workflow GitHub prova anche un vero login SSH prima di pubblicare l'immagine, quindi una regressione di questo tipo blocca la release.

Se stai ancora eseguendo un'immagine precedente e nei log compare `User dev not allowed because account is locked`, la correzione temporanea è:

```bash
usermod -p '*' dev
```

Dopo aver aggiornato all'immagine corrente non è più necessario eseguire questo comando manualmente.

Verifica che `DEVBOX_AUTHORIZED_KEYS` contenga la riga `.pub` e che stai usando:

```bash
ssh -p 2222 dev@IP_SERVER
```

### OMP non vede il browser

```bash
browser-service status
browser-service logs
curl http://127.0.0.1:9222/json/version
```

Poi, dentro OMP:

```text
/mcp list
/mcp test devbox-chromium
```

`devbox-chromium` deve risultare disponibile. Se il CDP risponde con `curl` ma il test MCP fallisce, controlla anche:

```bash
node --version
chrome-devtools-mcp --help
```

### La pagina noVNC non risponde

È normale finché non fai:

```bash
browser-gui start
```

Controlla:

```bash
browser-gui status
browser-gui logs
```

### Plugin sincronizzato ma extension non caricata

Questo può succedere soprattutto al primo passaggio cross-platform, perché `node_modules` non viene copiato.

Per un marketplace plugin:

```bash
omp plugin install --force nome@marketplace
```

Questo ricrea link/dipendenze usando Linux senza dover copiare i binari dal PC.

### Directory `/workspace` non scrivibile

Se stai montando una cartella preesistente, imposta `PUID` e `PGID` nel Compose uguali all'owner dei file oppure usa inizialmente la directory dedicata `/DATA/AppData/omp-devbox/workspace`.

### SSH keys persistenti

`DEVBOX_AUTHORIZED_KEYS` viene usata come chiave bootstrap: all'avvio viene aggiunta a `/persist/ssh/authorized_keys` solo se manca. Il file non viene più sovrascritto, quindi eventuali chiavi aggiunte manualmente (per esempio Termius) restano presenti dopo restart o ricreazioni del container, purché `/persist` sia montato sul volume persistente.


## Codex CLI persistente

L'immagine include Codex CLI e mantiene `~/.codex` in `/persist/codex`. `/opt/omp` e `/opt/npm-global` sono scrivibili da `dev`, così gli update di OMP/Codex non falliscono con errori `EACCES`. Dopo un rebuild puoi verificare con `omp --version`, `codex --version`, `locale`, e `tmux show -g mouse`.

## 20. Amministrare ZimaOS senza dare la password all'agent

### Confine di sicurezza

L'agent continua a girare in devbox. `zima-host` scrive richieste, ma non dispone
della chiave SSH per ZimaOS e non può approvarle tramite il modulo amministrativo.
La connessione viene eseguita da `zima-admin` soltanto quando apri personalmente
il suo terminale e approvi il comando mostrato.

I mount aggiuntivi sono:

| Percorso host | Devbox | Zima-admin |
|---|---|---|
| `/DATA/AppData/omp-zima-admin/exchange` | `/zima-exchange` | `/exchange` |
| `/DATA/AppData/omp-zima-admin/private` | Non montato | `/private` |

`/private` contiene chiave SSH, identità dell'host, destinazione e registro
privato delle approvazioni. Non contiene la password dell'account. La directory
di scambio non contiene credenziali, ma richieste e output possono comunque
contenere dati sensibili se li includi nei comandi.

Questo isolamento presuppone che devbox non riceva altri mount che raggiungono
il volume privato, il socket Docker, namespace host o modalità privilegiata.
Il suo `sudo` interno rimane disponibile: non oltrepassa da solo il confine
del container. Non protegge da un amministratore dell'host o da vulnerabilità
del kernel/container runtime.

### Installazione e aggiornamento

1. Pubblica le immagini aggiornate tramite il workflow del repository:
   `omp-devbox:latest` e `omp-zima-admin:latest`. Il workflow esegue i test Python,
   uno smoke SSH/sudo e i controlli delle immagini prima della pubblicazione.
2. In `zimaos-compose.yml`, sostituisci l'utente GitHub in **entrambe** le immagini.
3. Aggiorna/reimporta il Compose nella UI di ZimaOS e ricrea i servizi mantenendo
   i volumi esistenti. Non basta riavviare il vecchio container: deve comparire
   anche `zima-admin` e devbox deve ricevere `/zima-exchange`.
4. Abilita l'SSH dell'host da Settings → Developer Mode → SSH Access, se disattivato.
   Usa un account normale che abbia i permessi sudo necessari; non abilitare
   il login SSH root per questo sistema.

Per sviluppo locale, il Compose conserva scambio e dati privati in directory
distinte sotto `./data/`. Non montare l'intera directory `data/` in devbox.

### Configurazione iniziale: solo dal tuo terminale

Apri una tua connessione SSH **all'host ZimaOS**, o il suo terminale web,
indipendente dalla chat e dalle sessioni condivise dell'agent:

```bash
sudo docker exec -it zima-admin zima-admin setup IP_ZIMAOS UTENTE_ZIMAOS
```

Se la porta SSH dell'host non è 22, aggiungi `--port PORTA`. L'indirizzo deve
essere raggiungibile dal container amministrativo: `127.0.0.1` indicherebbe il
container stesso, non l'host. Usa l'indirizzo LAN di ZimaOS.

Il setup genera una chiave dedicata in `/private`, chiede di verificare l'identità
SSH dell'host e installa la chiave pubblica nell'account tramite `ssh-copy-id`.
Confronta l'impronta mostrata con le chiavi host lette da una console attendibile
di ZimaOS, prima di rispondere `yes`. Non disattivare il controllo della chiave.
La password di login SSH eventualmente richiesta va digitata **lì**, non in chat.
Il setup verifica poi un accesso a chiave senza password interattiva.

Prerequisiti sull'host: SSH a chiave consentito e home/`authorized_keys`
dell'account scrivibili durante il bootstrap. Il modulo non rimonta il sistema
in scrittura né cambia le regole sudo di ZimaOS. Se il sistema non consente
l'installazione della chiave, va risolto questo requisito prima dell'uso.
Verifica inoltre che l'autorizzazione sopravviva a un riavvio e agli aggiornamenti
della tua versione di ZimaOS: il volume privato persistente non può garantire
la persistenza di `authorized_keys` sul sistema remoto.

### Richiesta dell'agent e approvazione umana

Dentro devbox, l'agent può richiedere anche i comandi diagnostici che su ZimaOS
richiedono sudo:

```bash
zima-host request --sudo -- docker ps
```

Il comando stampa un ID. Non apre SSH e non esegue `docker ps`.
Il separatore `--` è obbligatorio; gli argomenti sono conservati come array,
senza interpretazione shell aggiuntiva. Per utilizzare intenzionalmente una
pipeline devi richiedere esplicitamente una shell, per esempio `sh -c ...`:
approvarla concede alla shell tutta l'autorità dell'account richiesto.

Dal tuo terminale personale sull'host:

```bash
sudo docker exec -it zima-admin zima-admin approve ID_RICHIESTA
```

Controlla destinazione, flag sudo e **tutti** gli argomenti mostrati. Digita
`APPROVE` per eseguire quella fotografia della richiesta, oppure `REJECT` per
rifiutarla senza autenticazione. Un'altra risposta annulla lasciandola pendente.
La richiesta non viene riletta dopo la conferma: modificarla mentre la stai
approvando non cambia il comando eseguito.

Con `--sudo`, il prompt successivo legge la password senza eco dal terminale.
Non inserirla in comandi, variabili d'ambiente, file, prompt dell'LLM,
`omp-session send`, pannello condiviso o tool interattivi dell'agent.
Le credenziali attraversano SSH; localmente passano solo nella memoria del
processo amministrativo e in una pipe anonima. L'autenticazione sudo è separata
dal comando, il cui stdin è `/dev/null`: anche una regola `NOPASSWD` non lascia
la password disponibile al comando. La cache sudo viene invalidata prima
dell'autenticazione e al termine della shell remota.

### Sessione `watch`

```bash
sudo docker exec -it zima-admin zima-admin watch
```

Resta in attesa e mostra ogni nuova richiesta con lo stesso riepilogo di
`approve`: rispondi `y` per eseguire, `n` per rifiutare, Invio per lasciarla
pendente. La password sudo è chiesta alla prima richiesta `--sudo` e conservata
solo nella memoria di questo processo, mai su disco; viene dimenticata dopo
15 minuti senza utilizzo (`--idle-minutes N`), dopo una password errata, e
quando esci con `q` o Ctrl-C. Ogni comando richiede comunque la tua conferma.

Il modulo non apre una shell root permanente. Tuttavia **il comando che approvi
può farlo**, cambiare autorizzazioni o leggere segreti: l'approvazione non è una
sandbox del comando. Non approvare comandi che non comprendi o che aggirano il
flusso per-comando.

L'agent recupera poi il risultato:

```bash
zima-host list
zima-host result ID_RICHIESTA
```

Il risultato JSON contiene stato, codice di uscita, stdout e stderr. Il comando
`result` restituisce successo quando il risultato è disponibile: controlla
`exit_code` e `status` per sapere se l'operazione remota è riuscita.
Il registro privato impedisce di eseguire due volte lo stesso ID, anche se
l'agent cancella o modifica il risultato condiviso. Dopo un errore o una password
errata serve una nuova richiesta. Se l'esecuzione è interrotta, controlla prima
lo stato reale dell'host: l'interruzione SSH non garantisce l'annullamento
dell'operazione remota.

### Limiti, recupero e revoca

- Ogni operazione attende una tua approvazione: non c'è esecuzione autonoma
  mentre sei assente e non viene memorizzata una password riutilizzabile.
- I comandi non sono interattivi. SSH/sudo sull'host devono consentire
  l'esecuzione senza TTY; una policy `requiretty` viene rifiutata, non aggirata.
- L'output condiviso è limitato a 256 KiB per stream. Superarlo può interrompere
  il comando: richiedi output mirati e non usare questo canale per trasferire file.
- I file condivisi sono scrivibili dall'agent: non usare un risultato pubblico
  come attestazione attendibile. Il registro autorevole è in `/private/ledger`.
- Mantieni una tua connessione amministrativa indipendente. Per modifiche a
  rete, SSH, storage e aggiornamenti prepara prima backup e ripristino; il modulo
  non offre rollback automatico.
- Per sospendere il canale, arresta `zima-admin` dalla UI di ZimaOS. Per revocare
  anche la credenziale, rimuovi dall'`authorized_keys` dell'account remoto la chiave
  pubblica corrispondente a `/private/id_ed25519.pub`, verificandola per intero.
  Non confonderla con la tua chiave personale.
- Se cambia la chiave host, SSH si blocca. Verifica il motivo dalla console
  attendibile prima di aggiornare il `known_hosts` privato; non bypassare il controllo.
- Conserva con protezione il volume privato se lo includi nei backup: contiene
  una chiave SSH senza passphrase, utilizzabile per i privilegi dell'account remoto.

### Verifiche di sviluppo

```bash
python3 -m unittest discover -s tests -p 'test_zima*.py' -v
sudo python3 tests/smoke_zima_admin.py
```

Lo smoke richiede `openssh-server`, `openssh-client`, sudo e i comandi di gestione
utenti. Crea un account, una policy sudo e un server SSH temporanei su loopback,
li rimuove al termine e usa esclusivamente una password di prova. Copre bootstrap
SSH, autenticazione sudo reale, password errata, rifiuto, fotografia immutabile,
blocco del replay e mancata divulgazione della password anche con `NOPASSWD`.
La policy temporanea usa direttive comuni a sudo classico e `sudo-rs`, evitando
`requiretty` e `timestamp_type`, non riconosciute da alcune versioni di `sudo-rs`
usate dai runner Ubuntu. Se un comando della fixture fallisce, lo smoke stampa
stdout/stderr per rendere visibile la causa, senza stampare lo stdin.
