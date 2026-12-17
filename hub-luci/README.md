# hub-luci

Hub HTTP in Docker per [HOST_HUB]: controlla le luci Philips Hue di casa [NOME] (bridge BSB002, API v1)
e l'interruttore Tuya della scrivania. Ogni client ha un token suo, revocabile.

## Come e' fatto
- Python, solo libreria standard (+ `tinytuya` per Tuya locale; il modo cloud usa solo la libreria standard). Immagine `hub-luci:local`.
- Base `python:3.13-slim` fissata per digest (indice OCI `sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7`, letto da registry-1.docker.io il 2026-12-04). Stesso digest nei due stage del Dockerfile. Le dipendenze pip sono in `requirements.txt` con `--hash` e si installano con `--require-hashes`.
- **Utente:** [UTENTE] su [HOST_HUB] e' `1001:1001`. Il Dockerfile ha `USER 1001:1001` (cosi' l'immagine non parte come root). `compose.yaml` imposta `user: ${HUB_UID}:${HUB_GID}` presi da `.env`, scritti da `deploy/avvia.sh` con `id -u` e `id -g`. I due valori coincidono e combaciano con il proprietario di `/srv/data/hub-luci`.
- Container filesystem read-only, tutte le capability tolte, `no-new-privileges`, restart `unless-stopped`.
- **Rete host**, ma il programma ascolta SOLO su `10.77.0.1:8077` (hotspot iPhone) e `[IP_TAILSCALE_HUB]:8077` (Tailscale). `0.0.0.0` e `::` sono rifiutati all'avvio. Il bind usa `IP_FREEBIND`: parte anche se hotspot/Tailscale non sono ancora su.
  Motivo della rete host: con la rete bridge i pacchetti passano da FORWARD, dove la regola `iifname "wlp1s0" drop` blocca l'hotspot. Con la rete host entrano da INPUT e valgono le regole nft gia' presenti.
- **nft: nessuna regola nuova.** `hotspot_in` ha gia' `ip saddr 10.77.0.10 ip daddr 10.77.0.1 tcp dport 8077 accept`; `iifname "tailscale0" accept` copre Tailscale. Dalla LAN (enp2s0) la 8077 resta chiusa (policy drop).
- **Client ammessi** (oltre a nft): di default solo `10.77.0.10/32` (iPhone) e `[IP_TAILSCALE_PC]/32` ([HOST_PC] via Tailscale). Non e' ammessa l'intera rete `100.64.0.0/10`. Si cambia in `/srv/data/hub-luci/config.json` (`allowed_nets`) o con la variabile `HUB_ALLOWED_NETS` (elenco separato da virgole). Gli altri ricevono 403. `/salute` e' l'unica eccezione (niente token e niente filtro IP): serve al controllo di salute e a `curl` da [HOST_HUB], il cui indirizzo sorgente non e' nella lista. nft continua a chiudere la LAN.
- Dati: `/srv/data/hub-luci` (config + `secrets/` 0700, file 0600). Codice: `/srv/compose/hub-luci`. Nell'immagine non c'e' nessun segreto.
- Token: salvati solo come hash SHA-256. Dopo 10 token sbagliati in 60 s da un IP: 429 per un minuto. Log di accesso (client, metodo, percorso, codice) con `docker logs hub-luci`.

## Installazione (nessun sudo)
`/srv/compose` e `/srv/data` sono gia' di [UTENTE]: non serve `sudo`.
1. Da [HOST_PC] copia i file (una riga, vedi comandi nel messaggio di Tecnosan).
2. Su [HOST_HUB]: `bash /srv/compose/hub-luci/deploy/avvia.sh` — crea cartelle, costruisce l'immagine, avvia, e verifica con `ss -ltnp` e `curl`.

## Primo uso
```
cd /srv/compose/hub-luci
# token per l'iPhone: solo GET /ora, POST /spegni-tutto, POST /camera
docker compose run --rm admin token add iphone --scope sveglia
# token generale (API completa) per i tuoi programmi
docker compose run --rm admin token add [HOST_PC]
# pairing Hue: lancia il comando, POI premi il tasto grande del bridge (90 secondi)
docker compose run --rm admin pair-hue
# elenco / revoca
docker compose run --rm admin token list
docker compose run --rm admin token revoke iphone
```
I token compaiono una sola volta: copiali subito. Non finiscono mai nell'immagine ne' nei log.

### Tuya (disattivato finche' non lo configuri)
Due modi, scelti dal campo `mode` in `secrets/tuya.json`:

**Cloud (in uso dal 4 dic 2026)**: l'interruttore sta sulla rete ospiti, che [HOST_HUB] non vede. L'hub parla con Tuya OpenAPI
(data center Central Europe, `https://openapi.tuyaeu.com`, progetto cloud «sveglia»), solo API **v1.0**:
`GET /v1.0/token`, `GET /v1.0/devices/{id}/status`, `POST /v1.0/devices/{id}/commands` (`switch_1` true/false).
Serve Internet (uscita da enp2s0). Token Tuya solo in memoria, rinnovato prima della scadenza. Timeout 5 s per richiesta.
Solo libreria standard (urllib + HMAC-SHA256): `tinytuya.Cloud` non mette timeout e manda il segreto in un header.
```
docker compose run --rm admin tuya-cloud-config   # data center [eu], Access ID, ID dispositivo, codice [switch_1]; Access Secret digitato da te, non mostrato
docker compose run --rm admin tuya-probe          # in modo cloud: SOLO lettura (token, stato, codici, online). Nessun comando
docker compose run --rm admin tuya-off            # disattiva senza cancellare
```
Se Tuya non risponde, `POST /spegni-tutto` spegne comunque Hue e risponde 502 con l'errore Tuya.

**Locale** (tinytuya in LAN, `tuya-config`): serve che [HOST_HUB] raggiunga l'interruttore sulla porta 6668.
```
docker compose run --rm admin tuya-config   # chiede ID, IP, versione, DP e la local key (digitata da te, non mostrata)
docker compose run --rm admin tuya-probe    # prova 3.3/3.4/3.5 e dice quale risponde
```
Serve l'IP fisso dell'interruttore (prenotazione DHCP nel router): la ricerca automatica non funziona perche' il firewall di [HOST_HUB] blocca il broadcast UDP in ingresso. Se l'interruttore sta sulla rete ospiti: piano con la chiavetta Wi-Fi in `deploy/ospiti-tuya.md` (provato il 4 dic: la rete ospiti isola i dispositivi, quindi non funziona). Con la versione "auto" il hub prova 3.3, 3.4, 3.5 e ricorda quella giusta. Non serve riavviare nulla.

## API (header `Authorization: Bearer <token>` oppure `X-Hub-Token`)
Per l'app sveglia (valgono anche col token `sveglia`):
- `GET /ora` -> ora locale (Europe/Zurich), data, giorno, epoch. Solo GET (POST -> 405).
- `POST /spegni-camera` -> spegne SOLO il gruppo Hue «camera» (83), mai il gruppo 0 né Tuya; non è un toggle (se è già spenta resta spenta). Scope sveglia. Lo usa il tasto volume giù (tweak SvegliaLuci).
- `POST /spegni-tutto` -> spegne tutte le luci Hue (gruppo 0) + Tuya se attivo. 200 se tutto ok, 502 se un pezzo fallisce (l'altro viene spento comunque). Solo POST (GET -> 405).
- `POST /camera` -> toggle gruppo 83 Camera: se qualcosa e' acceso lo spegne, altrimenti accende con `camera_on_state` di `config.json` (default nel codice `{"on": true}` = come erano le luci l'ultima volta; da noi `{"on": true, "bri": 216, "ct": 179}` = 85%, 5600 K, vedi `data-esempio/config.json`). Valori Hue grezzi (`bri` 1-254, `ct` in mired = 1 000 000 / kelvin), non `brightness`/`kelvin`. Solo POST (GET -> 405). Dal 17 dic 2026 lo usa il tasto volume su (tweak SvegliaLuci); il tasto Camera dell'app usa `/luce-soffusa`.
- `GET /salute` (senza token) -> `{"ok":true}`.

API generica (token `all`), prefisso `/api/v1`:
| metodo | percorso | note |
|---|---|---|
| GET | `/stato` | riepilogo Hue + Tuya |
| GET | `/hue/lights`, `/hue/groups`, `/hue/groups/{id|nome}`, `/hue/scenes?group=camera` | |
| PUT/POST | `/hue/lights/{id|nome}/state` | corpo sotto |
| PUT/POST | `/hue/groups/{id|nome|camera|salotto}/state` | corpo sotto |
| POST | `/hue/groups/{gruppo}/toggle` | |
| POST | `/hue/groups/{gruppo}/scene` | `{"scene":"Relax"}` (nome o id) |
| GET | `/tuya` | stato interruttore |
| PUT/POST | `/tuya/state` | `{"on":true}` |
| POST | `/tuya/toggle` | |

Corpo di `state`: `on` (bool), `brightness` (0-100; 0 = spegni), `color` (`#rrggbb`, nomi come `rosso`, o `caldo|bianco|neutro|freddo`), `kelvin` (2000-6500), `transition` (secondi). Valori non numerici di `brightness`, `kelvin` e `transition` danno 400. Passano anche le chiavi Hue v1 `bri hue sat xy ct alert effect transitiontime`. Altre chiavi sono ignorate. `Content-Length` negativo o non numerico da' 400.

Esempio:
```
curl -H "Authorization: Bearer $TOK" -H 'Content-Type: application/json' \
  -X PUT http://[IP_TAILSCALE_HUB]:8077/api/v1/hue/groups/camera/state -d '{"on":true,"brightness":30,"color":"caldo"}'
```

## Test (sul box di Tecnosan, con finto bridge)
`python tests/test_hub.py` e `python tests/test_tuya_cloud.py` (finto cloud Tuya, nessuna chiamata reale: firma, cache del token, rinnovo, timeout, offline, errori) — pairing, auth e scope, metodi GET/POST della sveglia, hash dei token, reti ammesse (default /32), Content-Length e campi non numerici, luci/gruppi/scene, colore e luminosita', toggle camera, Tuya locale (auto-versione, offline) e cloud (spegni-tutto, toggle, cloud giu' senza far cadere Hue, probe in sola lettura), revoca, rifiuto 0.0.0.0, rate limit.

## Rimozione completa ([HOST_HUB] torna pulito)
```
cd /srv/compose/hub-luci && docker compose --profile admin down --rmi local
rm -rf /srv/compose/hub-luci /srv/data/hub-luci     # i file sono di [UTENTE], sudo non serve
docker image prune -f
```

## Limiti noti
- HTTP in chiaro (come l'API Hue v1): protetto dalla WPA2 dell'hotspot e dal tunnel Tailscale.
- nft lascia passare tutta la tailnet sulla 8077; il programma accetta solo [HOST_PC] (`[IP_TAILSCALE_PC]`) e l'iPhone, salvo `/salute`. Per chiudere anche la porta alle altre macchine: ACL Tailscale.
- Il Dockerfile non e' stato costruito sul box di Tecnosan (niente Docker li'): la prima build avviene su [HOST_HUB].

## 0.3.0 — Sveglia 1.1
Nuovi percorsi (scope sveglia): `GET/POST /sveglie`, `POST /sveglia/stop`, `POST /luce-soffusa`, `GET /buongiorno`, `GET /buongiorno.wav`, `GET /radio`, `GET /radio/<swissclassic|asp>` (massimo 4 flussi dalla 0.3.5, prima 2; fino alla 0.3.3 la seconda era `radio3`).
Prove: `docker compose run --rm admin buongiorno-prova [--voce]`, `... alba-prova [minuti]`.
TTS: Aperture (`tts_url`, default http://[IP_TAILSCALE_TTS]), modello gemini-2.5-flash-preview-tts, voce `Vindemiatrix` (dolce; prima `Sulafat`), con un'istruzione di stile (`STILE_TTS`, sovrascrivibile con `buongiorno.tts_stile`): tono caldo, calmo e affettuoso, promemoria detto con dolcezza; nessuna chiave nel hub.
Saluto e meteo (default nel codice, cambiabili in config.json sezione "buongiorno": nome, luogo, lat, lon): «Buongiorno [NOME]», meteo di [CITTA] ([CITTA]) [LAT] N [LON] E (GeoNames [GEONAMES_ID]).

### 0.3.1 (5 dic 2026)
- **Correzione**: l'app toglie la sveglia dal piano (`POST /sveglie`) proprio quando suona. L'hub la prendeva per una cancellazione e spegneva le luci a metà alba. Ora una sveglia che sparisce negli ultimi 2 minuti prima dell'ora (o dopo) conta come «sta suonando»: la salita continua fino alla piena luce. Cancellata a più di 2 minuti dall'ora: come prima, salita annullata e luci spente.
- **Testo del buongiorno**: «Buongiorno [NOME]. La sveglia delle HH:MM è appena suonata. Oggi è <giorno> <numero> <mese>. A [CITTA] ci sono … Oggi massima …, minima …, … E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi. Buona giornata!». L'ora è quella della sveglia (per un Posticipo, quella originale: l'app manda `{"t", "h", "m"}`), non quella del momento in cui si preme Stop.
- **Calendario iCal rimosso** (nessun file `secrets/calendario.url`, nessuna richiesta verso Google, `ical.py` cancellato, comando `calendario-prova` tolto).
- **Nota (Revisan)**: se la sveglia viene fermata a mano (spenta o tolta dall'app) negli ultimi 2 minuti prima dello squillo, il hub non la distingue da una sveglia che sta suonando: l'alba continua fino alla luce massima. Solo se viene tolta a più di 2 minuti dall'ora la salita si annulla e le luci si spengono. Per spegnere le luci dopo una cancellazione tardiva serve spegnerle a mano (app Hue o tasto volume giù).

### 0.3.2 (5 dic 2026)
- **`POST /spegni-camera`** (scope sveglia): spegne SOLO il gruppo Hue «camera» (83), mai il gruppo 0 né Tuya (Scrivania). Non è un toggle. `Hue.group_off` ha una guardia rigida: se il gruppo risolto è `0` o vuoto risponde 500 e non invia nessun comando. Lo usa il tasto volume giù del tweak `ch.isan.sveglia.luci` 1.0.1. `/spegni-tutto` resta invariato (l'app).
- **Buongiorno più caldo**: istruzione di stile al TTS (`STILE_TTS`, sovrascrivibile con `buongiorno.tts_stile`) e promemoria «E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi.»
- **Cambiare voce SENZA redeploy**: in `/srv/data/hub-luci/config.json` aggiungere `{"buongiorno": {"tts_voce": "Sulafat"}}` (predefinita `Vindemiatrix` dalla 0.3.3, prima `Sulafat`; l'attuale sezione "buongiorno", se c'è, va solo completata) e poi `docker restart hub-luci`. Il file si legge all'avvio, quindi serve il riavvio del contenitore (non una nuova build); il volume `/data` è in sola lettura per il contenitore, ma il file si modifica dall'host. Il wav già preparato per la prossima sveglia si perde col riavvio e viene rigenerato (T-10 min).


### 0.3.3 (5 dic 2026, solo sorgenti)
- Voce predefinita **Vindemiatrix** (scelta di [NOME], 11:34); `STILE_TTS` caldo invariato.
- Promemoria senza «con calma»: «E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi.»

### 0.3.4 (5 dic 2026, solo sorgenti)
- Radio: tolta **Rai Radio 3** (`/radio/radio3`, host `icestreaming.rai.it`), aggiunta **Ambient Sleeping Pill** (`/radio/asp` → `https://radio.stereoscenic.com/asp-h`, MP3 256 kbps, Let's Encrypt, TLS 1.2). L'unico elenco di host raggiungibili e' `STAZIONI` in `app/hubluci/radio.py` (nessun altro allowlist, nessun cambio a compose/nft): ora `stream.srg-ssr.ch` (Radio Swiss Classic, invariata) e `radio.stereoscenic.com`. `/radio/radio3` risponde 404. Tutto il resto invariato (alba, buongiorno, luci, permessi).
- Con l'hub 0.3.3 l'app 1.1.3 avrebbe `/radio/asp` = 404: installare prima l'hub, poi l'app. Rollback: 0.3.3 (backup `hub-luci-backup-*.tgz` creato dallo script di deploy).

### 0.3.5 (5 dic 2026, solo sorgenti)
- **Cambio stazione senza «non raggiungibile».** In una prova reale il player di iOS apre 2 connessioni per ogni avvio; cambiando radio al volo le 2 vecchie occupavano ancora i 2 posti e la nuova riceveva 429 (l'app diceva «non raggiungibile», un secondo Avvia funzionava). Ora `MAX_ASCOLTI = 4` e, se i posti sono pieni, il flusso piu' vecchio **dello stesso token** lascia il posto (si ferma al blocco successivo, al massimo 3 s di attesa; uscendo chiude subito anche la connessione verso la radio). I flussi di altri token non si toccano mai: se il pieno e' di altri, 429 subito. Mai piu' di 4 connessioni verso le radio.
- **Redirect (nota Revisan n.3).** `radio.apri` non usa piu' `urlopen` ma un opener che segue un redirect solo verso un host ammesso per quella stazione (`STAZIONI[...]["host"]`, espressioni regolari intere), schema http/https, porta standard, senza utente/password, al massimo 3 salti; altrimenti errore e il telefono riceve 502. Radio Swiss Classic fa davvero due redirect (provato dal container): `https://stream.srg-ssr.ch/m/rsc_it/mp3_128` → `http://stream.srg-ssr.ch/srgssr/rsc_it/mp3/128` → `http://livestreaming-node-N.srg-ssr.ch/...`, per questo sono ammessi `stream.srg-ssr.ch` e `livestreaming-node-<numero>.srg-ssr.ch`. Ambient Sleeping Pill: solo `radio.stereoscenic.com`, nessun redirect oggi.
- Nessun cambio all'app, a compose, a nft, ai permessi o alle altre funzioni.

### 0.3.6 (11 dic 2026, solo sorgenti)
- **Alba lineare dal 5%.** Segnalazione: con l'alba di 30 minuti si aspettava la Camera al ~5% a T-30 e una salita regolare fino al 100% all'ora della sveglia; vedeva invece la luce quasi spenta e poi «tutta» negli ultimi minuti. I log confermano che la salita partiva davvero a T-30 con un passo al minuto (HH:MM → HH:MM+30, 30 passi), ma con la curva `f*f` da 0,4%: <10% per i primi 9 minuti, 25% a T-15, 70% a T-5, poi 70% → 100% negli ultimi 5 minuti.
  Ora (`alba.py`): accensione al **5%** (bri 13) a T-`alba_min`, poi salita **lineare** fino al 100% (bri 254) all'ora: ~3,2% (~8 bri) in più ogni minuto con 30 min, ~6,3% con 15 min; transizione morbida di 60 s tra un passo e l'altro. Bianco caldo 2000 K → 2700 K invariato.
- Invariato: parte solo se le luci sono spente (altrimenti `alba.saltata`), si ferma se le spegni a mano, Stop = piena luce, Posticipa 20% → 100% (ora anch'esso lineare), finestra di 120 s «sta suonando», buongiorno ~10 min prima.
- **La luce soffusa non blocca più l'alba** (richiesta). Un giorno l'alba delle HH:MM era stata `saltata` perché la soffusa era rimasta accesa dalla sera. Ora, se la Camera è accesa *solo* come luce soffusa, l'alba la prende e sale da max(5%, livello della soffusa) al 100% all'ora (evento `alba.partita` con `da_soffusa: true`). Come la riconosce (servono entrambe):
  1. **memoria del hub**: l'ultimo `/luce-soffusa` l'ha *accesa* (ricorda bri e ct inviati, oggi 20 e 455 mired = 8%, 2200 K) e nessun altro comando del hub sulle luci è arrivato dopo (`/camera`, `/spegni-camera`, `/spegni-tutto`, `PUT/POST /api/v1/hue/...` la cancellano; anche un secondo tocco su soffusa che la spegne); vale al massimo 18 ore;
  2. **stato attuale** letto dal bridge: ogni luce accesa e raggiungibile del gruppo ha bri ≤ soffusa + 3, nessun colore (`colormode` xy/hs) e, se in modalità bianco, ct entro ±15 mired.
  Accesa in qualunque altro modo (`/camera`, app Hue, piena luce, colore) → `alba.saltata` come prima. Limite: la memoria è solo in RAM, quindi dopo un riavvio del hub la soffusa non è più riconosciuta e l'alba viene saltata (comportamento della 0.3.5).
- **Spegnimento notturno della camera alle 02:00** (richiesta). Ogni notte, tra le 02:00:00 e le 02:10:00 ora di `Europe/Zurich` (fuso dalla configurazione, non da quello del container), una sola volta: se nel piano c'è una sveglia tra le **02:00 (compresa) e le 12:00 (esclusa) di quel giorno**, spegne **solo il gruppo Hue della camera** (83, con `group_off`, che rifiuta il gruppo 0). Mai Tuya/Scrivania, mai `/spegni-tutto`. Eventi: `notte.spente`, `notte.saltata` (motivo: `piano vuoto`, `nessuna sveglia tra le 02:00 e le 12:00`, `alba in corso`, `luci della camera gia' spente`), `notte.errore`.
  Limiti: se il hub riparte nella notte il piano è vuoto finché l'app non lo rimanda (≤ 10 min): alle 02:00 con il piano vuoto non fa nulla (`notte.saltata`, `piano vuoto`). Un riavvio dopo le 02:10 non lo rifà; un riavvio tra le 02:00 e le 02:10 con il piano già rimandato lo può rifare una volta. Cambio d'ora: il 28 marzo le 02:00 non esistono e lo fa alle 03:00 (ora legale); il 31 ottobre lo fa una volta sola.
- Evento `alba.partita` con il campo `da` (5.0 o il livello della soffusa). Nessun cambio a radio, Tuya, compose, permessi. In `server.py` cambia solo `/luce-soffusa` (ricorda la soffusa) e la cancellazione della memoria negli altri comandi luci.

### 0.3.7 (11 dic 2026, solo sorgenti)
- **Presenza dell'iPhone** (l'iPhone a volte perde il Wi-Fi `[SSID_HOTSPOT]` e si ricollega da solo). Nuovo `app/hubluci/presenza.py`. L'app fa `GET /ora` ogni 60 s. Ogni richiesta che arriva dall'IP dell'iPhone (`10.77.0.10`) oppure col token `iphone` conta, anche se riceve 401/403: dimostra comunque che l'iPhone è in rete.
  - Se per **più di 15 minuti** non arriva nulla, il hub scrive **una volta** `{"evento":"iphone.assente","da_min":…,"ultimo":"…+01:00","mai_visto":false,"sveglie_in_piano":N}`. Il controllo gira ogni 30 s.
  - Alla prima richiesta dopo scrive `{"evento":"iphone.tornato","assente_min":…,"ultimo_prima":"…"}`.
  - Dopo un riavvio del hub il conto parte dall'avvio: se l'iPhone non chiama entro 15 min, l'evento ha `mai_visto: true`.
  - Configurabile in `config.json`: `"presenza": {"ip": "10.77.0.10", "token": "iphone", "soglia_min": 15}`, con un minimo di 1 minuto.
  - `soglia_min` sbagliata (non numerica, infinita, NaN, booleana): avviso `iphone.avviso` nel log e 15 minuti, il hub parte comunque.
- **Stato, senza segreti.** `/salute` (senza filtro e senza token) resta **identica alla 0.3.6** (`ok` + `versione`, nessun dato di presenza). Solo `GET /api/v1/stato` (token `all`) mostra `"iphone": {assente, visto_min_fa, ultimo, assente_da, soglia_min, assenze_dall_avvio}`, senza IP ne' nomi di token. Il token `sveglia` dell'iPhone non vede `/api/v1/stato` (403, come prima).
- **Solo log e stato:** nessuna notifica, nessun comando alle luci, nessun cambio al piano. Tutto è in memoria (un riavvio azzera). Un errore nella presenza non rompe mai una risposta.
- **Deploy:** `deploy_hub_0.3.7.sh`, prima di ricreare il container, salva `docker logs --timestamps hub-luci` in `~/hub-luci-log-<data-ora>.txt.gz` (600), con la stessa data e ora del backup.
  - Nel deploy, un errore nel salvataggio ferma tutto prima di toccare i file.
  - Nel rollback avvisa e continua.
  - Il file è separato dal backup `.tgz`, così il rollback non lo estrae dentro `/srv/compose`.
- Nessun cambio ad alba, notte, radio, Tuya, compose, nft o permessi.
