"""Uso: python -m hubluci [serve|health|token|pair-hue|tuya-config|tuya-cloud-config|tuya-probe|tuya-off|stato|
                          alba-prova [minuti]|buongiorno-prova [--voce]]"""
import getpass
import json
import os
import sys
import urllib.request

from . import auth, config


def _write_secret(name, obj):
    p = config.path("secrets", name)
    os.makedirs(os.path.dirname(p), mode=0o700, exist_ok=True)
    fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f, indent=2)
    os.chmod(p, 0o600)


def main(argv):
    cmd = argv[0] if argv else "serve"
    if cmd == "serve":
        from .server import serve
        serve()
    elif cmd == "health":
        cfg = config.load_config()
        for a in cfg["bind"]:
            try:
                urllib.request.urlopen("http://%s:%d/salute" % (a, cfg["port"]), timeout=2).read()
                return 0
            except Exception:           # noqa: BLE001
                pass
        return 1
    elif cmd == "token":
        sub = argv[1] if len(argv) > 1 else "list"
        if sub == "add":
            name = argv[2]
            scope = argv[argv.index("--scope") + 1] if "--scope" in argv else "all"
            tok = auth.add(name, scope)
            print("Token per %r (permesso: %s). Mostrato UNA sola volta, copialo ora:\n\n%s\n" % (name, scope, tok))
        elif sub == "revoke":
            print("revocati: %d" % auth.revoke(argv[2]))
        else:
            for t in auth.load().get("tokens", []):
                print("%-16s %-8s creato %s" % (t["name"], t["scope"], t["created"]))
    elif cmd == "pair-hue":
        from .hue import Hue
        cfg = config.load_config()
        print("Premi ORA il tasto grande sul bridge Hue (hai 90 secondi)...")
        user = Hue(cfg).pair()
        _write_secret("hue.json", {"username": user, "bridge": cfg["hue"]["bridge"]})
        print("Pairing riuscito. Credenziale salvata in secrets/hue.json (0600).")
    elif cmd == "tuya-config":
        print("Configurazione Tuya. La chiave locale la digiti tu: non viene mostrata.")
        dev = input("ID dispositivo [[TUYA_DEVICE_ID]]: ").strip() or "[TUYA_DEVICE_ID]"
        addr = input("Indirizzo IP dell'interruttore (vuoto = ricerca automatica): ").strip() or "Auto"
        ver = input("Versione protocollo 3.3/3.4/3.5 (vuoto = auto): ").strip() or "auto"
        dp = input("Numero DP dell'interruttore [1]: ").strip() or "1"
        key = getpass.getpass("Chiave locale (local key): ").strip()
        _write_secret("tuya.json", {"enabled": True, "mode": "local", "device_id": dev, "address": addr,
                                    "version": ver, "dp": dp, "local_key": key})
        print("Salvato in secrets/tuya.json (0600). Per disattivare: tuya-off.")
    elif cmd == "tuya-cloud-config":
        from .tuya_cloud import CODE_RE, DEVICE_RE, REGIONS
        old = config.load_json(config.path("secrets", "tuya.json"), {}) or {}
        print("Configurazione Tuya CLOUD (progetto su platform.tuya.com). L'Access Secret lo digiti tu: non viene mostrato.")
        reg = input("Data center [eu = Central Europe]: ").strip().lower() or "eu"
        if reg not in REGIONS:
            print("ERRORE: data center sconosciuto. Validi: %s" % ", ".join(REGIONS))
            return 1
        d_aid = old.get("access_id", "")
        aid = input("Access ID / Client ID%s: " % (" [%s]" % d_aid if d_aid else "")).strip() or d_aid
        d_dev = old.get("device_id") or "[TUYA_DEVICE_ID]"
        dev = input("ID dispositivo [%s]: " % d_dev).strip() or d_dev
        code = input("Codice dell'interruttore [switch_1]: ").strip() or "switch_1"
        sec = getpass.getpass("Access Secret / Client Secret: ").strip()
        if not aid or not sec:
            print("ERRORE: Access ID e Access Secret sono obbligatori. Non ho salvato niente.")
            return 1
        if not DEVICE_RE.match(dev) or not CODE_RE.match(code):
            print("ERRORE: ID dispositivo o codice non validi. Non ho salvato niente.")
            return 1
        new = dict(old)            # i campi del modo locale restano (servono se un giorno si torna in locale)
        new.update({"enabled": True, "mode": "cloud", "region": reg, "access_id": aid,
                    "access_secret": sec, "device_id": dev, "code": code})
        _write_secret("tuya.json", new)
        print("Salvato in secrets/tuya.json (0600), modo cloud. Prova (sola lettura): tuya-probe. Per disattivare: tuya-off.")
    elif cmd == "alba-prova":
        # salita accorciata, senza telefono: luci del gruppo alba da spente a piena luce in N minuti (default 2)
        import time as _t
        from .alba import Mattino
        from .hue import Hue
        cfg = config.load_config()
        minuti = float(argv[1]) if len(argv) > 1 else 2.0
        hue = Hue(cfg)
        m = Mattino(hue, None, cfg)
        t = int(_t.time() + minuti * 60)
        m.imposta({"sveglie": [{"t": t, "alba": max(1, int(round(minuti)))}], "buongiorno": False})
        print("Alba di prova: %s minuti, gruppo %r. Ctrl+C per interrompere." % (minuti, m.gruppo))
        while _t.time() < t + 15:
            m.passo()
            s = m.stato()["alba"]
            print("  %s  %s" % (_t.strftime("%H:%M:%S"), ("%s%%" % s["percento"]) if s else "fine/ferma"), flush=True)
            if not s and _t.time() > t:
                break
            _t.sleep(5)
        print("Fine. Luci lasciate accese al massimo (spegnile dall'app o con: spegni-tutto).")
    elif cmd == "buongiorno-prova":
        from datetime import datetime
        from zoneinfo import ZoneInfo
        from .buongiorno import Buongiorno
        cfg = config.load_config()
        b = Buongiorno(cfg, ZoneInfo(cfg["timezone"]))
        testo = b.testo(datetime.now(ZoneInfo(cfg["timezone"])))
        print("testo:", testo)
        if "--voce" in argv:
            wav = b.tts(testo)
            out = "/tmp/buongiorno-prova.wav"
            with open(out, "wb") as f:
                f.write(wav)
            print("voce: %d byte in %s (dentro il container)" % (len(wav), out))
    elif cmd == "tuya-off":
        d = config.load_json(config.path("secrets", "tuya.json"), {}) or {}
        d["enabled"] = False
        _write_secret("tuya.json", d)
        print("Tuya disattivato.")
    elif cmd == "tuya-probe":
        from .tuya import Tuya
        t = Tuya(config.load_config())
        print("modo:", t.mode(), "(cloud: solo lettura, nessun comando inviato)" if t.mode() == "cloud" else "")
        for v, r in t.probe().items():
            print(v, "->", r)
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
