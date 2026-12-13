"""Configurazione: /data/config.json (non segreta) e /data/secrets/* (segreta)."""
import json
import os
import ipaddress

DATA_DIR = os.environ.get("HUB_DATA", "/data")

DEFAULTS = {
    "port": 8077,
    # Indirizzi su cui ascoltare. MAI 0.0.0.0 / :: (rifiutato all'avvio).
    "bind": ["10.77.0.1", "[IP_TAILSCALE_HUB]"],
    # Solo l'iPhone (hotspot) e [HOST_PC] via Tailscale. Non l'intera rete 100.64.0.0/10.
    # Si puo' cambiare in config.json o con HUB_ALLOWED_NETS (elenco separato da virgole).
    "allowed_nets": ["10.77.0.10/32", "[IP_TAILSCALE_PC]/32"],
    "timezone": "Europe/Zurich",
    "hue": {
        "bridge": "[IP_BRIDGE_HUE]",
        "scheme": "auto",       # auto = prova http, poi https (cert autofirmato)
        "timeout": 4.0,
    },
    "groups": {"salotto": "81", "camera": "83"},   # alias -> id gruppo Hue
    "camera_on_state": {"on": True},
    "tuya": {"timeout": 4.0},
}


def _merge(base, extra):
    out = dict(base)
    for k, v in (extra or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _merge(out[k], v)
        else:
            out[k] = v
    return out


def path(*parts):
    return os.path.join(DATA_DIR, *parts)


def load_json(p, default=None):
    try:
        with open(p, "r", encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def load_config():
    cfg = _merge(DEFAULTS, load_json(path("config.json"), {}))
    # variabili d'ambiente (compose) hanno la precedenza
    if os.environ.get("HUB_BIND"):
        cfg["bind"] = [a.strip() for a in os.environ["HUB_BIND"].split(",") if a.strip()]
    if os.environ.get("HUB_PORT"):
        cfg["port"] = int(os.environ["HUB_PORT"])
    if os.environ.get("HUB_ALLOWED_NETS"):
        cfg["allowed_nets"] = [a.strip() for a in os.environ["HUB_ALLOWED_NETS"].split(",") if a.strip()]
    validate_bind(cfg["bind"])
    validate_nets(cfg["allowed_nets"])
    return cfg


def validate_bind(addrs):
    if not addrs:
        raise SystemExit("ERRORE: nessun indirizzo di ascolto configurato")
    for a in addrs:
        ip = ipaddress.ip_address(a)
        if ip.is_unspecified:
            raise SystemExit("ERRORE: ascolto su %s rifiutato (mai 0.0.0.0 / ::)" % a)


def validate_nets(nets):
    if not nets:
        raise SystemExit("ERRORE: allowed_nets vuoto")
    for n in nets:
        ipaddress.ip_network(n, strict=False)
