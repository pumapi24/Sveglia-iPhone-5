# Sveglia iPhone 5 – v1

Una sveglia da comodino fatta con un vecchio **iPhone 5** (iOS 10, jailbreak) e un piccolo **hub per le luci** che gira in Docker su un mini PC di casa.

Versione **v1**, 13 dicembre 2026.

## Cosa fa

- **Alba graduale.** Prima della sveglia le luci Hue della camera si accendono piano, dal 5% al 100%.
- **Buongiorno parlato.** Quando la sveglia suona, una voce dice l'ora, il meteo e gli appuntamenti del giorno. Il nome e la città si impostano in `config.json`, nella sezione `buongiorno`.
- **Spegnimento delle 2 di notte.** Spegne solo il gruppo Hue della camera, nient'altro.
- **Tasti per le luci della camera** (dal 17 dic 2026, stessa v1). Tutti e due sono interruttori: se in camera c'è una luce accesa la spengono, altrimenti accendono.
  - Tasto **Camera** dell'app: accende la **luce soffusa** (8%, 2200 K).
  - **Volume Su** tenuto premuto (Sveglia Luci): accende la camera all'**85% a 5600 K** (`camera_on_state` in `config.json`, vedi `hub-luci/data-esempio/config.json`).
  - **Volume Giù** tenuto premuto: spegne solo le luci della camera.
- **Suoni per dormire** (pioggia, mare, rumore bianco) e radio.
- **Watchdog Wi-Fi sull'iPhone.** Se l'iPhone perde l'hotspot per due controlli di fila, riavvia il Wi-Fi da solo (al massimo una volta ogni 10 minuti).
- **Accesso con chiave.** L'app parla con l'hub solo con un token personale (scope `sveglia`). L'hub tiene solo l'hash del token.

## Componenti e versioni

| Parte | Versione | Cartella |
|---|---|---|
| App iPhone «Sveglia» (`ch.isan.sveglia`) | 1.1.3 | `iphone/app/Sveglia` |
| Tweak tasti volume «Sveglia Luci» (`ch.isan.sveglia.luci`) | 1.0.1 | `iphone/app/SvegliaLuci` |
| Hub luci (Python, Docker) | 0.3.7 | `hub-luci` |
| Watchdog Wi-Fi + launchd (`com.[NOME].wifiwatchdog`) | v1 (12 dic 2026) | `iphone/watchdog` |
| Script della VM (import del token) | – | `vm` |

## Segreti e segnaposto

In questo repo **non ci sono segreti né dati personali**. Dove serviva un valore vero c'è un segnaposto tra parentesi quadre, per esempio:

- `[TOKEN_HUB]`, `[HASH]`: token dell'app e suo hash
- `[API_KEY]`, `[TUYA_SECRET]`, `[TUYA_DEVICE_ID]`, `[ID]`: chiavi di Hue e Tuya
- `[IP_TAILSCALE_HUB]`, `[IP_TAILSCALE_PC]`, `[IP_TAILSCALE_TTS]`, `[IP_BRIDGE_HUE]`, `[IP_LAN_HUB]`: indirizzi
- `[HOST_HUB]`, `[HOST_PC]`, `[VM]`, `[SSID_HOTSPOT]`: nomi dei computer e della rete
- `[NOME]`, `[CITTA]`, `[LAT]`, `[LON]`, `[UTENTE]`, `[MAC_IPHONE]`, `[CHIAVE_SSH]`

Prima di usarlo, sostituisci i segnaposto con i tuoi valori **fuori dal repo** (file `.env`, `/srv/data/hub-luci/secrets/`, `config.json`). La subnet dell'hotspot `10.77.0.x` è privata ed è rimasta com'è.

File di esempio:
- `hub-luci/.env.example`
- `hub-luci/data-esempio/secrets/` (`hue.json`, `tuya.json`, `tokens.json`)
- `iphone/esempi/` (preferenze dell'app e file del token)
- `vm/ssh/id_iphone5.SEGNAPOSTO` (la chiave SSH vera non va mai nel repo)

## Come si installa

**Hub (sul mini PC, con Docker):**
1. Copia `hub-luci` in `/srv/compose/hub-luci`.
2. Crea `/srv/data/hub-luci/secrets/` (cartella 700, file 600) partendo da `data-esempio`.
3. Lancia `deploy/avvia.sh`: scrive `.env`, costruisce l'immagine e avvia il container.
4. Crea il token per l'iPhone: `docker compose run --rm -T admin token add iphone-new --scope sveglia`.
5. Controlla: `/salute` deve rispondere 200.

**iPhone (iOS 10 con jailbreak):**
1. Compila con Theos (`iphone/app/build.sh`) oppure usa il .deb della release.
2. Installa con `dpkg -i` e fai un respring. Le istruzioni passo per passo sono in `iphone/app/INSTALLA.txt`.
3. Importa il token con `vm/importa-token-sveglia.sh`: il token passa solo da stdin e non resta scritto da nessuna parte. Poi apri l'app: deve comparire «Token importato».
4. Watchdog: copia `wifi-watchdog.sh` in `/usr/local/bin/` (755) e il plist in `/Library/LaunchDaemons/` (644, root:wheel), poi `launchctl load /Library/LaunchDaemons/com.[NOME].wifiwatchdog.plist`.

## Come si ripristina la v1

- **Codice:** `git checkout v1`.
- **Hub:** rimetti `hub-luci` al suo posto e riavvia con `docker compose up -d`. Oppure ricarica l'immagine salvata con `docker load` (è nell'archivio di backup, non nel repo).
- **App:** reinstalla il .deb 1.1.3 con `dpkg -i`, poi reimporta il token.
- **Watchdog:** ricopia i due file e ricarica il plist con `launchctl`.

## Note

- I test sono in `hub-luci/tests` e `iphone/app/tests`. Dopo la sostituzione dei dati personali con i segnaposto, alcuni test che controllano il saluto o la città vanno adattati ai tuoi valori.
- `iphone/app/SHA256SUMS` si riferisce ai pacchetti originali, che non sono nel repo.

## Limiti noti (v1)

Alcuni segnaposto (es. `[LAT]` in `hub-luci/app/hubluci/buongiorno.py`, `[TUYA_DEVICE_ID]` nei test) vanno sostituiti con valori reali prima di usare il codice: così com'è, parte dei test di hub-luci fallisce. Correzione prevista in una versione successiva.
