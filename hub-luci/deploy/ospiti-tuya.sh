#!/usr/bin/env bash
# Collega la chiavetta Wi-Fi ([IF_OSPITI]) alla rete OSPITI, solo per l'interruttore Tuya.
# Si esegue su [HOST_HUB] COME UTENTE [UTENTE] (non root). sudo lo digiti tu. La password del Wi-Fi la scrivi tu, al prompt.
# Ogni passo mostra cosa fara' e chiede conferma. Uso:  ospiti-tuya.sh controlla|firewall|pacchetto|wifi|rete|prova|hub|rollback
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "ERRORE: non eseguire come root (usa [UTENTE]; il programma chiama sudo da solo)"; exit 1; }

IF=[IF_OSPITI]
SW=[IP_SWITCH_TUYA]
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NFT_DST=/etc/nftables.d/ospiti-tuya.nft
IFACES_DST=/etc/network/interfaces.d/ospiti-tuya
WPA_CONF=/etc/wpa_supplicant/wpa_supplicant-ospiti.conf
HOOK_DHCLIENT=/etc/dhcp/dhclient-enter-hooks.d/ospiti-tuya
DHCPCD_CONF=/etc/dhcpcd.conf
TUYA_JSON=/srv/data/hub-luci/secrets/tuya.json
STATO=/var/tmp/ospiti-tuya-prima      # fotografia di rotte (e resolv.conf in .resolv) prima di accendere

conferma() { local r; read -rp "$1 [s/N] " r; [ "$r" = s ] || { echo "Annullato, non ho cambiato niente."; exit 1; }; }
titolo() { printf '\n== %s ==\n' "$*"; }
client_dhcp() {   # dice quale client DHCP userebbe ifupdown (dhclient ha la precedenza)
  if [ -x /sbin/dhclient ] || [ -x /usr/sbin/dhclient ]; then echo dhclient
  elif [ -x /sbin/dhcpcd ] || [ -x /usr/sbin/dhcpcd ]; then echo dhcpcd
  else echo nessuno; fi
}

passo_controlla() {   # sola lettura
  titolo "chiavetta e rete (ora)"
  ip -br link show "$IF" || echo "ATTENZIONE: $IF non c'e' (chiavetta staccata?)"
  ip -br addr
  ip route; ip -6 route show default || true
  titolo "pacchetti"
  dpkg -l wpasupplicant dhcpcd-base isc-dhcp-client udhcpc ifupdown nftables hostapd 2>/dev/null | awk '/^ii/{print $2, $3}' || true
  echo "client DHCP usato da ifupdown: $(client_dhcp)"
  command -v wpa_supplicant >/dev/null && echo "wpa_supplicant: presente" || echo "wpa_supplicant: ASSENTE (serve: ospiti-tuya.sh pacchetto)"
  titolo "NetworkManager / networkd"
  systemctl is-active NetworkManager systemd-networkd 2>&1 || true
  titolo "ifupdown legge interfaces.d?"
  grep -nE '^\s*source' /etc/network/interfaces || echo "ATTENZIONE: /etc/network/interfaces non ha 'source /etc/network/interfaces.d/*'"
  ls -l /etc/network/interfaces.d/ 2>/dev/null || true
  titolo "nftables.conf e regole"
  sudo cat /etc/nftables.conf; ls -l /etc/nftables.d/
  sudo nft list tables
  titolo "DNS"
  ls -l /etc/resolv.conf; cat /etc/resolv.conf
  titolo "hotspot (non va toccato)"
  systemctl is-active sveglia-ap dnsmasq-sveglia hub-luci 2>&1 || true; docker ps --format '{{.Names}} {{.Status}}' 2>/dev/null || true
}

passo_firewall() {
  titolo "ANTEPRIMA: file che installo in $NFT_DST"; cat "$DIR/ospiti-tuya.nft"
  sudo nft -c -f "$DIR/ospiti-tuya.nft" && echo "controllo sintassi: OK (non applicato)"
  titolo "Faro' anche: includere il file in /etc/nftables.conf se non c'e' gia' (copia di sicurezza prima)"
  grep -nE 'include' <(sudo cat /etc/nftables.conf) || echo "(nessun include trovato)"
  conferma "Installo il file e carico SOLO la tabella inet ospiti_tuya?"
  sudo install -m 644 -o root -g root "$DIR/ospiti-tuya.nft" "$NFT_DST"
  if sudo grep -qE 'include .*(ospiti-tuya|nftables\.d/\*)' /etc/nftables.conf; then
    echo "nftables.conf: include gia' presente, non lo tocco"
  else
    sudo cp -a /etc/nftables.conf /etc/nftables.conf.bak-ospiti
    echo 'include "/etc/nftables.d/ospiti-tuya.nft"' | sudo tee -a /etc/nftables.conf >/dev/null
    echo "nftables.conf: aggiunta una riga include (copia: /etc/nftables.conf.bak-ospiti)"
  fi
  sudo nft -f "$NFT_DST"
  sudo nft list table inet ospiti_tuya
  echo "FATTO. Controllo di non essermi chiuso fuori: $(tailscale ip -4 2>/dev/null | head -1) e LAN invariati (le regole toccano solo $IF)."
}

passo_pacchetto() {
  command -v wpa_supplicant >/dev/null && { echo "wpasupplicant e' gia' installato: niente da fare."; return 0; }
  titolo "ANTEPRIMA (simulazione, non installa): cosa porterebbe wpasupplicant"
  sudo apt-get install -s --no-install-recommends wpasupplicant
  echo "Serve per collegare la chiavetta a una rete Wi-Fi protetta (wpa_supplicant + wpa_passphrase). Altri pacchetti: nessuno."
  conferma "Installo wpasupplicant (senza pacchetti consigliati)?"
  sudo apt-get install --no-install-recommends wpasupplicant
}

passo_wifi() {
  command -v wpa_passphrase >/dev/null || { echo "Manca wpasupplicant: esegui prima '$0 pacchetto'"; exit 1; }
  local S P
  read -rp "Nome della rete ospiti (SSID): " S
  read -rsp "Password della rete ospiti (non si vede mentre scrivi): " P; echo
  [ "${#P}" -ge 8 ] && [ "${#P}" -le 63 ] || { echo "ERRORE: la password WPA deve avere da 8 a 63 caratteri"; exit 1; }
  titolo "ANTEPRIMA"
  echo "Scrivo $WPA_CONF (proprietario root, permessi 600) con: rete '$S', WPA2-PSK, password salvata come hash. Nessun altro file."
  conferma "Procedo?"
  sudo install -m 600 -o root -g root /dev/null "$WPA_CONF"
  { printf 'ctrl_interface=/run/wpa_supplicant\nupdate_config=0\n'
    printf '%s' "$P" | wpa_passphrase "$S" | sed -e '/^[[:space:]]*#/d' -e 's/^}$/\tkey_mgmt=WPA-PSK\n\tscan_ssid=1\n}/'
  } | sudo tee "$WPA_CONF" >/dev/null
  unset P S
  sudo ls -l "$WPA_CONF"
  echo "Contenuto (la password e' un hash, non in chiaro):"; sudo sed -E 's/(psk=).*/\1<hash nascosto>/' "$WPA_CONF"
}

passo_rete() {
  local c; c="$(client_dhcp)"
  [ "$c" != nessuno ] || { echo "ERRORE: nessun client DHCP (ne' dhclient ne' dhcpcd). Fermati e chiedi."; exit 1; }
  sudo test -f "$WPA_CONF" || { echo "ERRORE: manca $WPA_CONF (esegui prima '$0 wifi')"; exit 1; }
  grep -qE '^\s*source\s+/etc/network/interfaces\.d/' /etc/network/interfaces || { echo "ERRORE: /etc/network/interfaces non legge interfaces.d"; exit 1; }
  titolo "ANTEPRIMA: $IFACES_DST"; cat "$DIR/ospiti-tuya.interfaces"
  titolo "ANTEPRIMA: client DHCP = $c, senza gateway e senza DNS dalla rete ospiti"
  if [ "$c" = dhclient ]; then
    echo "File $HOOK_DHCLIENT:"
    cat <<HK
# ospiti-tuya: dalla rete ospiti NIENTE gateway, DNS, dominio, hostname
if [ "\$interface" = "$IF" ]; then
  unset new_routers new_domain_name_servers new_domain_name new_domain_search new_host_name new_ntp_servers new_static_routes new_rfc3442_classless_static_routes new_ms_classless_static_routes
  unset old_routers old_domain_name_servers old_domain_name old_domain_search old_host_name old_static_routes old_rfc3442_classless_static_routes old_ms_classless_static_routes
fi
HK
  else
    echo "Blocco aggiunto in fondo a $DHCPCD_CONF (copia prima in $DHCPCD_CONF.bak-ospiti):"
    printf '# BEGIN ospiti-tuya\ninterface %s\n  nogateway\n  noipv6\n  noipv6rs\n  nohook resolv.conf, wpa_supplicant, hostname, ntp.conf\n# END ospiti-tuya\n' "$IF"
  fi
  echo "Fotografia di rotte e resolv.conf prima: $STATO e $STATO.resolv"
  conferma "Installo questi file e accendo la chiavetta ($IF)?"
  { ip route; ip -6 route; } > "$STATO"; cp /etc/resolv.conf "$STATO.resolv"
  if [ "$c" = dhclient ]; then
    sudo mkdir -p /etc/dhcp/dhclient-enter-hooks.d
    sudo tee "$HOOK_DHCLIENT" >/dev/null <<HK
# ospiti-tuya: dalla rete ospiti NIENTE gateway, DNS, dominio, hostname
if [ "\$interface" = "$IF" ]; then
  unset new_routers new_domain_name_servers new_domain_name new_domain_search new_host_name new_ntp_servers new_static_routes new_rfc3442_classless_static_routes new_ms_classless_static_routes
  unset old_routers old_domain_name_servers old_domain_name old_domain_search old_host_name old_static_routes old_rfc3442_classless_static_routes old_ms_classless_static_routes
fi
HK
    sudo chmod 644 "$HOOK_DHCLIENT"
  else
    sudo grep -q 'BEGIN ospiti-tuya' "$DHCPCD_CONF" 2>/dev/null || {
      sudo cp -a "$DHCPCD_CONF" "$DHCPCD_CONF.bak-ospiti" 2>/dev/null || true
      printf '# BEGIN ospiti-tuya\ninterface %s\n  nogateway\n  noipv6\n  noipv6rs\n  nohook resolv.conf, wpa_supplicant, hostname, ntp.conf\n# END ospiti-tuya\n' "$IF" | sudo tee -a "$DHCPCD_CONF" >/dev/null; }
  fi
  sudo install -m 644 -o root -g root "$DIR/ospiti-tuya.interfaces" "$IFACES_DST"
  sudo ifup "$IF"
  titolo "esito"; ip -br addr show "$IF"; ip route
  echo "Controlli automatici:"
  ! ip route show default | grep -q "dev $IF" && echo "  OK: nessuna rotta di default su $IF" || echo "  ERRORE: c'e' una rotta di default su $IF -> esegui rollback"
  [ -z "$(ip -6 route show default dev "$IF" 2>/dev/null)" ] && echo "  OK: nessuna rotta IPv6 di default su $IF" || echo "  ERRORE: rotta IPv6 su $IF"
  cmp -s "$STATO.resolv" /etc/resolv.conf && echo "  OK: resolv.conf invariato" || echo "  ATTENZIONE: resolv.conf e' cambiato (confronta con $STATO.resolv)"
}

passo_prova() {   # sola lettura, piu' una connessione TCP all'interruttore
  titolo "indirizzo e rotte"; ip -br addr show "$IF"; ip route; ip -6 route show default
  ip route show default | grep -q "dev enp2s0" && ! ip route show default | grep -q "dev $IF" && echo "OK: default solo su enp2s0" || echo "ERRORE: default non e' solo su enp2s0"
  titolo "ping e porta Tuya verso $SW"
  ping -c 2 -W 2 -I "$IF" "$SW" || echo "(il ping puo' fallire anche se la porta e' aperta)"
  timeout 4 bash -c "</dev/tcp/$SW/6668" && echo "PORTA 6668 APERTA: l'interruttore risponde" || echo "PORTA 6668 CHIUSA o nessuna risposta"
  titolo "il firewall blocca il resto? (atteso: tutte e due falliscono)"
  timeout 3 bash -c "</dev/tcp/$SW/22" && echo "ERRORE: porta 22 passa!" || echo "OK: $SW:22 bloccata"
  timeout 3 bash -c "</dev/tcp/[IP_GW_OSPITI]/53" 2>/dev/null && echo "ERRORE: [IP_GW_OSPITI] raggiungibile" || echo "OK: altri indirizzi ospiti bloccati"
  titolo "contatori del firewall"; sudo nft list table inet ospiti_tuya | grep -E 'counter|chain'
  titolo "nessun ascolto sulla rete ospiti"; ss -ltnu | grep -F '[RETE_OSPITI].' && echo "ATTENZIONE" || echo "OK: niente in ascolto su [RETE_OSPITI].x"
  titolo "hotspot e hub ancora a posto"; ip -br addr show wlp1s0; systemctl is-active sveglia-ap dnsmasq-sveglia hub-luci; curl -fsS -m 5 http://10.77.0.1:8077/salute && echo
}

passo_hub() {
  titolo "ANTEPRIMA: nel file $TUYA_JSON cambio SOLO il campo address in $SW (la local key non viene toccata ne' mostrata)"
  conferma "Procedo?"
  python3 -c "import json;p='$TUYA_JSON';d=json.load(open(p));print('address prima:',d.get('address'));d['address']='$SW';json.dump(d,open(p,'w'),indent=2);print('address ora:',d['address'])"
  chmod 600 "$TUYA_JSON"
  cd /srv/compose/hub-luci && docker compose run --rm admin tuya-probe
}

passo_rollback() {
  titolo "ANTEPRIMA rollback: ifdown, tolgo i file ospiti-tuya, la riga include e la tabella nft. enp2s0, hotspot e Tailscale non si toccano."
  conferma "Procedo?"
  sudo sed -i '/ospiti-tuya/d' /etc/nftables.conf
  sudo ifdown "$IF" 2>/dev/null || true
  sudo rm -f "$IFACES_DST" "$WPA_CONF" "$NFT_DST" "$HOOK_DHCLIENT"
  [ ! -f "$DHCPCD_CONF" ] || sudo sed -i '/# BEGIN ospiti-tuya/,/# END ospiti-tuya/d' "$DHCPCD_CONF"
  sudo nft delete table inet ospiti_tuya 2>/dev/null || true
  ip -br addr; ip route; sudo nft list tables
  echo "Rollback fatto. Per spegnere anche Tuya nell'hub: cd /srv/compose/hub-luci && docker compose run --rm admin tuya-off"
}

case "${1:-}" in
  controlla) passo_controlla;; firewall) passo_firewall;; pacchetto) passo_pacchetto;; wifi) passo_wifi;;
  rete) passo_rete;; prova) passo_prova;; hub) passo_hub;; rollback) passo_rollback;;
  *) echo "Uso: $0 controlla | firewall | pacchetto | wifi | rete | prova | hub | rollback"; exit 2;;
esac
