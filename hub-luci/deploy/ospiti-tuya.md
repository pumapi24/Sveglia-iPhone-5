# Interruttore Tuya sulla rete ospiti: piano con la chiavetta DWA-131

Stato: **PREPARATO, NON APPLICATO, non ancora controllato da Revisan.** Niente è stato eseguito su [HOST_HUB].

## Cosa facciamo, in parole semplici
1. La chiavetta Wi-Fi (`[IF_OSPITI]`) entra nella rete ospiti, con la password che scrivi tu. Il Wi-Fi dell'hotspot dell'iPhone (`wlp1s0`) non si tocca.
2. La chiavetta prende un indirizzo ([RETE_OSPITI].x) ma **niente gateway e niente DNS** dalla rete ospiti: la strada verso Internet resta il cavo `enp2s0`.
3. Un firewall tutto suo (`/etc/nftables.d/ospiti-tuya.nft`, tabella `inet ospiti_tuya`) fa questo, solo sulla chiavetta:
   - **dalla rete ospiti verso [HOST_HUB]**: passano solo le risposte a ciò che chiede [HOST_HUB] (+ la risposta DHCP). Niente ssh, niente 8077, niente ping.
   - **da [HOST_HUB] verso la rete ospiti**: solo TCP 6668 verso `[IP_SWITCH_TUYA]` (+ ping all'interruttore per le prove, + richiesta DHCP). Tutto il resto scartato, IPv6 compreso.
   - **inoltro**: nessuno, né da né verso la chiavetta (importante: [HOST_HUB] ha `ip_forward=1` per l'exit node Tailscale).
   UDP 6666/6667 non servono: l'IP è fisso, la ricerca automatica non si usa.
4. L'hub resta com'è: cambia solo l'indirizzo dell'interruttore in `tuya.json` ([IP_SWITCH_TUYA]).

## Cosa so già (dai file) e cosa no
- Rete di [HOST_HUB]: `ifupdown` (niente NetworkManager, niente systemd-networkd), dai documenti del 30 nov (`iphone5-sveglia/piano-hotspot-[HOST_HUB].md`, guida sezione 2.3). Il passo 1 lo riconferma.
- `iw` non c'è e **non serve** (nessun comando qui lo usa).
- `wpasupplicant`: non so se è installato. Il passo 3 lo controlla e, solo se manca, mostra prima cosa installerebbe (un solo pacchetto, senza raccomandati).
- Client DHCP (`dhcpcd-base` o `isc-dhcp-client`): non lo so. Il passo 5 lo rileva e prepara la regola giusta per quel client.
- Il firewall è provato solo per la sintassi e il caricamento con nftables 1.1.3 (la stessa versione di [HOST_HUB]), in un ambiente di prova. Il traffico vero no.

## Dove sono i file
In `/srv/compose/hub-luci/deploy/` su [HOST_HUB] (vanno copiati lì insieme al resto del codice; come `avvia.sh`):
`ospiti-tuya.sh`, `ospiti-tuya.nft`, `ospiti-tuya.interfaces`, e questo file.
Prima volta: `chmod +x /srv/compose/hub-luci/deploy/ospiti-tuya.sh`

Ogni passo dello script **mostra cosa farà e chiede conferma** (`s` per continuare, qualsiasi altro tasto annulla). Si lancia come [UTENTE], non come root: `sudo` te lo chiede quando serve. La password del Wi-Fi si scrive solo al prompt (non si vede, non finisce in chat né nell'elenco dei processi).

## I comandi, in ordine (uno per riga, da [HOST_HUB] come [UTENTE])

0. Controllo (sola lettura): `/srv/compose/hub-luci/deploy/ospiti-tuya.sh controlla`
   Incollami l'output. Cerco: chiavetta presente, `wpa_supplicant` sì/no, client DHCP, `source interfaces.d`, contenuto di `/etc/nftables.conf`, hotspot attivo.
1. Firewall (carica solo la tabella ospiti, non può chiudere fuori ssh/Tailscale/LAN): `/srv/compose/hub-luci/deploy/ospiti-tuya.sh firewall`
   Controlla la sintassi, copia il file in `/etc/nftables.d/`, aggiunge una riga `include` in `/etc/nftables.conf` solo se non c'è già (copia di sicurezza `/etc/nftables.conf.bak-ospiti`), carica la tabella.
2. Pacchetto (solo se il passo 0 dice che `wpa_supplicant` manca): `/srv/compose/hub-luci/deploy/ospiti-tuya.sh pacchetto`
   Serve a collegare la chiavetta a un Wi-Fi con password. Fa prima una simulazione.
3. Password del Wi-Fi ospiti: `/srv/compose/hub-luci/deploy/ospiti-tuya.sh wifi`
   Chiede nome rete e password, scrive `/etc/wpa_supplicant/wpa_supplicant-ospiti.conf` (root, permessi 600, password salvata come hash).
4. Accensione della chiavetta, senza gateway né DNS: `/srv/compose/hub-luci/deploy/ospiti-tuya.sh rete`
   Installa `/etc/network/interfaces.d/ospiti-tuya` (parte da sola al riavvio, `allow-hotplug`), la regola «niente gateway/DNS» per il client DHCP, poi `ifup`. Alla fine stampa i controlli: nessuna rotta di default sulla chiavetta, `resolv.conf` invariato.
5. Verifica: `/srv/compose/hub-luci/deploy/ospiti-tuya.sh prova`
   Controlla: indirizzo [RETE_OSPITI].x, `ip route` con default **solo** su `enp2s0`, TCP 6668 verso [IP_SWITCH_TUYA] (APERTA/CHIUSA), che la porta 22 e gli altri indirizzi ospiti siano bloccati, i contatori del firewall, nessun ascolto su [RETE_OSPITI].x, hotspot e hub ancora attivi.
   A mano (equivalenti): `ip -br addr show [IF_OSPITI]; ip route; timeout 4 bash -c '</dev/tcp/[IP_SWITCH_TUYA]/6668' && echo APERTA || echo CHIUSA`
6. Hub: `/srv/compose/hub-luci/deploy/ospiti-tuya.sh hub`
   Cambia solo `address` in `/srv/data/hub-luci/secrets/tuya.json` (la local key non si tocca né si vede) e lancia `tuya-probe`. Non serve riscrivere la chiave con `tuya-config` e non serve riavviare l'hub.
   (Alternativa: `cd /srv/compose/hub-luci && docker compose run --rm admin tuya-config` con IP [IP_SWITCH_TUYA], ma poi la local key va riscritta.)
7. Prova al riavvio (dopo che tutto funziona): riavvia [HOST_HUB] e rilancia il passo 5. Ci mette circa 7 minuti. La chiavetta deve riprendere l'indirizzo da sola.

## Rollback (una riga)
`/srv/compose/hub-luci/deploy/ospiti-tuya.sh rollback`
Fa vedere cosa toglie e chiede conferma. Equivalente a mano, in una riga:
`sudo sed -i '/ospiti-tuya/d' /etc/nftables.conf; sudo ifdown [IF_OSPITI]; sudo rm -f /etc/network/interfaces.d/ospiti-tuya /etc/wpa_supplicant/wpa_supplicant-ospiti.conf /etc/nftables.d/ospiti-tuya.nft /etc/dhcp/dhclient-enter-hooks.d/ospiti-tuya; sudo sed -i '/# BEGIN ospiti-tuya/,/# END ospiti-tuya/d' /etc/dhcpcd.conf; sudo nft delete table inet ospiti_tuya`
(Prima si toglie la riga `include` e poi il file: così al riavvio nftables non cerca un file che non c'è.) Se `/etc/dhcpcd.conf` non esiste, il penultimo comando dà un errore innocuo. Per spegnere anche Tuya nell'hub: `cd /srv/compose/hub-luci && docker compose run --rm admin tuya-off`.
Il rollback non tocca `enp2s0`, l'hotspot, Tailscale, `inet [HOST_HUB]`, e non disinstalla `wpasupplicant` (se l'hai installato: `sudo apt-get remove wpasupplicant`).

## Perché questa strada è sicura per il resto di [HOST_HUB]
- Tabella nft separata, niente `flush`. Le regole guardano solo `[IF_OSPITI]`: ssh su Tailscale, LAN, hotspot e Docker non cambiano. Per questo non serve il «paracadute» a 5 minuti.
- Un `drop` in una tabella è definitivo anche se l'altra accetta. In particolare `inet [HOST_HUB]` accetta ping e `icmpv6` da qualunque interfaccia: dalla chiavetta questi vengono scartati dalla nostra tabella prima.
- Se la chiavetta è staccata, le regole non fanno niente. Se la rete ospiti sparisce, il boot non si ferma (`allow-hotplug`).
- Il firewall viene caricato prima di Docker e prima che la chiavetta si accenda (`nftables.service` parte prima della rete).

## Hub: serve modificare qualcosa? No.
- `app/hubluci/tuya.py`: l'hub **esce** verso l'interruttore (tinytuya, TCP 6668, `address` da `tuya.json`). Con host network esce dalla chiavetta perché la rotta [RETE_OSPITI]/x è su di lei. Con IP fisso non usa la ricerca automatica (UDP).
- `allowed_nets` e `HUB_BIND` riguardano chi **entra** nel hub (iPhone e [HOST_PC]). L'hub ascolta solo su `10.77.0.1` e `[IP_TAILSCALE_HUB]`, mai sulla rete ospiti. Nessuna modifica.
- `compose.yaml`: nessuna modifica.
- `tuya.json` oggi ha ancora `address` = `[IP_PUBBLICO]` (l'IP pubblico, sbagliato): lo corregge il passo 6.

## Dubbi aperti
1. **Isolamento dei client nella rete ospiti.** Molti router (anche l'Internet-Box) isolano i dispositivi della rete ospiti tra loro. In quel caso [HOST_HUB] prende l'indirizzo ma **non raggiunge l'interruttore** (il passo 5 dà «PORTA CHIUSA» e il ping fallisce, pur con indirizzo valido). Non si capisce dai file: lo dice solo la prova. Se succede: guarda nel router se c'è «isolamento dei dispositivi» per la rete ospiti, oppure si passa al cloud Tuya.
2. **Sottorete ospiti.** [NOME] ha visto [IP_SWITCH_TUYA]; la maschera (/24? /16?) la sapremo dal DHCP al passo 4. Non cambia il piano. Se la rete ospiti usasse un altro intervallo, l'IP dell'interruttore potrebbe non essere [IP_SWITCH_TUYA]: il passo 4 mostra l'indirizzo preso dalla chiavetta e si vede subito.
3. **Chiavetta su 2,4 GHz e WPA2.** La DWA-131 fa solo 2,4 GHz. La rete ospiti deve trasmettere in 2,4 GHz (l'interruttore Tuya lo fa, quindi di sicuro sì) e accettare WPA2-PSK. Se fosse solo WPA3 non si collega.
4. **Client DHCP e wpasupplicant**: da confermare con il passo 0 (vedi sopra).
5. **`/etc/nftables.conf`**: non so se include un solo file o `/etc/nftables.d/*.nft`. Il passo 1 si adatta (aggiunge la riga solo se manca).
6. **Risposte DHCP e `inet [HOST_HUB]`.** La tabella principale accetta DHCP solo su `enp2s0`. I client DHCP ricevono le prime risposte con socket «raw» che il firewall non vede, e i rinnovi passano come «established». Dovrebbe funzionare, ma non l'ho potuto provare. Se il passo 4 non prende l'indirizzo e il contatore `input` in `sudo nft list table inet ospiti_tuya` sale, serve una riga in più dentro `inet [HOST_HUB]` (`iifname "[IF_OSPITI]" udp sport 67 udp dport 68 accept`), oppure un indirizzo fisso (piano B sotto). Non la metto in anticipo perché tocca il file già in uso.
7. **IP dell'interruttore.** Va prenotato nel router (riserva DHCP) altrimenti può cambiare e Tuya smette di rispondere. Se cambia: modifica `define SWITCH` in `/etc/nftables.d/ospiti-tuya.nft`, `sudo nft -f /etc/nftables.d/ospiti-tuya.nft`, e rilancia il passo 6 con il nuovo IP (cambia anche `SW` in cima allo script, oppure usa `tuya-config`).
8. **Rete ospiti con scadenza.** Alcuni router spengono la rete ospiti dopo un po' di ore o la chiudono di notte. Se l'interruttore è raggiungibile solo a tratti, guarda lì.
9. **Regione Wi-Fi.** Su [HOST_HUB] manca `wireless-regdb`: la chiavetta usa la regione «mondo», che va bene per i canali 1-11. Su 12-13 la scansione è passiva ma si collega lo stesso. Non installiamo niente.
10. **Tailscale** può annunciare ai suoi peer anche l'indirizzo [RETE_OSPITI].x della chiavetta: innocuo, i peer non sono sulla rete ospiti.

## Piano B: indirizzo fisso, senza DHCP (solo se il DHCP dà problemi)
Serve un indirizzo libero nella rete ospiti, fuori dall'intervallo DHCP del router (lo vedi nel router). Nel file `/etc/network/interfaces.d/ospiti-tuya` si sostituisce la riga `iface ... inet dhcp` con `iface [IF_OSPITI] inet static`, più `address [RETE_OSPITI].NN/24` (con la maschera giusta), senza `gateway`; si tolgono `metric` e `post-up`. Così non c'è DHCP, né rotta di default, né DNS. Da rifare solo con il tuo ok.
