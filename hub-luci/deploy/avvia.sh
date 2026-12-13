#!/usr/bin/env bash
# Esegui su [HOST_HUB] COME UTENTE [UTENTE] (non root). Docker e' nel gruppo docker: sudo non serve.
set -euo pipefail
[ "$(id -u)" -ne 0 ] || { echo "ERRORE: non eseguire come root/sudo (i file devono essere di [UTENTE])"; exit 1; }
cd /srv/compose/hub-luci
umask 077
mkdir -p /srv/data/hub-luci/secrets
chmod 700 /srv/data/hub-luci /srv/data/hub-luci/secrets
printf 'HUB_UID=%s\nHUB_GID=%s\n' "$(id -u)" "$(id -g)" > .env
chmod 600 .env
chmod -R go-w /srv/compose/hub-luci
echo "== build =="
docker compose build
echo "== avvio =="
docker compose up -d hub-luci
sleep 4
echo "== container =="
docker ps --filter name=hub-luci --format '{{.Names}}  {{.Status}}'
docker inspect hub-luci --format 'utente={{.Config.User}} readonly={{.HostConfig.ReadonlyRootfs}} rete={{.HostConfig.NetworkMode}} restart={{.HostConfig.RestartPolicy.Name}} capdrop={{.HostConfig.CapDrop}}'
echo "== porte in ascolto (devono esserci SOLO 10.77.0.1 e [IP_TAILSCALE_HUB], mai 0.0.0.0 / *) =="
ss -ltnp | grep ':8077' || { echo "NESSUN ASCOLTO su 8077 - ERRORE"; exit 1; }
if ss -ltn | awk '{print $4}' | grep -E '^(0\.0\.0\.0|\*|\[::\]):8077$'; then echo "ERRORE: ascolto su tutte le interfacce"; exit 1; fi
echo "== prove curl =="
curl -fsS -m 5 http://10.77.0.1:8077/salute; echo "   <- hotspot OK"
curl -fsS -m 5 http://[IP_TAILSCALE_HUB]:8077/salute; echo "   <- tailscale OK"
if curl -fsS -m 3 http://[IP_LAN_HUB]:8077/salute >/dev/null 2>&1; then echo "ERRORE: raggiungibile dalla LAN"; exit 1; else echo "LAN: chiusa (giusto)"; fi
code=$(curl -s -m 5 -o /dev/null -w '%{http_code}' http://10.77.0.1:8077/ora); echo "senza token /ora -> $code (atteso 403: filtro IP prima del token)"
[ "$code" = 403 ]
echo "== FINE: hub avviato. Prossimo passo: token e pairing (README) =="
