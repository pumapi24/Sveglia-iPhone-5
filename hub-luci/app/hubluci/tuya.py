"""Interruttore Tuya: locale (tinytuya, LAN) oppure cloud (Tuya OpenAPI, mode="cloud").
Disattivato finche' secrets/tuya.json non e' abilitato."""
import threading

from . import config
from .tuya_cloud import CloudError, TuyaCloud

VERSIONS = [3.3, 3.4, 3.5, 3.2, 3.1]


class TuyaError(Exception):
    def __init__(self, msg, status=502):
        super().__init__(msg)
        self.status = status


class Tuya:
    def __init__(self, cfg):
        self.timeout = float(cfg.get("tuya", {}).get("timeout", 4.0))
        self._lock = threading.Lock()
        self._version = None          # versione protocollo trovata (cache)
        self.cloud = TuyaCloud(timeout=float(cfg.get("tuya", {}).get("cloud_timeout", 5.0)))

    def _cfg(self):
        return config.load_json(config.path("secrets", "tuya.json"), {}) or {}

    @staticmethod
    def _is_cloud(c):
        return c.get("mode") == "cloud"

    def mode(self):
        return "cloud" if self._is_cloud(self._cfg()) else "local"

    def enabled(self):
        c = self._cfg()
        if not (c.get("enabled") and c.get("device_id")):
            return False
        if self._is_cloud(c):
            return bool(c.get("access_id") and c.get("access_secret"))
        return bool(c.get("local_key"))

    def _cloud(self, fn):
        """Esegue una chiamata cloud; ogni errore diventa TuyaError (Hue non ne risente)."""
        c = self._cfg()
        if not self.enabled():
            raise TuyaError("Tuya disattivato", 503)
        try:
            with self._lock:
                return fn(c)
        except CloudError as e:
            raise TuyaError(str(e), e.status) from None
        except Exception as e:                   # noqa: BLE001  mai far cadere il resto del hub
            raise TuyaError("errore cloud Tuya: %s" % type(e).__name__) from None

    def _device(self, c, version):
        import tinytuya                       # import tardivo: serve solo se abilitato
        d = tinytuya.Device(c["device_id"], c.get("address") or "Auto", c["local_key"],
                            version=float(version))
        d.set_socketTimeout(self.timeout)
        d.set_socketRetryLimit(1)
        d.set_socketPersistent(False)
        return d

    def _dp(self, c):
        return str(c.get("dp", "1"))

    def _with_device(self, fn):
        c = self._cfg()
        if not self.enabled():
            raise TuyaError("Tuya disattivato", 503)
        with self._lock:
            ver = c.get("version")
            order = ([float(ver)] if ver not in (None, "auto") else
                     ([self._version] if self._version else []) + [v for v in VERSIONS if v != self._version])
            last = None
            for v in order:
                try:
                    res = fn(self._device(c, v), c)
                except Exception as e:           # noqa: BLE001
                    last = e
                    continue
                if isinstance(res, dict) and res.get("Error"):
                    last = res.get("Error")
                    continue
                self._version = v
                return res
            raise TuyaError("interruttore Tuya non risponde (offline?): %s" % last)

    def status(self):
        if self.mode() == "cloud":
            return self._cloud(self.cloud.status)

        def f(d, c):
            s = d.status()
            dps = (s or {}).get("dps")
            if dps is None:
                return {"Error": s}
            return {"on": bool(dps.get(self._dp(c))), "dps": dps, "version": self._version}
        r = self._with_device(f)
        r["version"] = self._version
        return r

    def set(self, on):
        if self.mode() == "cloud":
            r = self._cloud(lambda c: self.cloud.set(c, on))
            r["ok"] = True
            return r

        def f(d, c):
            res = d.set_value(self._dp(c), bool(on))
            if isinstance(res, dict) and res.get("Error"):
                return res
            return {"on": bool(on)}
        r = self._with_device(f)
        r["ok"] = True
        return r

    def toggle(self):
        return self.set(not self.status()["on"])

    def probe(self):
        """Locale: prova tutte le versioni. Cloud: solo LETTURA (token, stato, info). Nessun comando."""
        c = self._cfg()
        if self._is_cloud(c):
            return self._probe_cloud(c)
        out = {}
        for v in VERSIONS:
            try:
                s = self._device(c, v).status()
                out[str(v)] = "OK dps=%s" % (s.get("dps"),) if s.get("dps") is not None else "no: %s" % s
            except Exception as e:               # noqa: BLE001
                out[str(v)] = "errore: %s" % e
        return out

    def _probe_cloud(self, c):
        out = {}
        try:
            TuyaCloud.check_cfg(c)
            self.cloud._get_token(c)
            out["token"] = "OK (scade tra circa %d min)" % max(0, (self.cloud._token[2] - self.cloud.clock()) // 60)
        except CloudError as e:
            out["token"] = "no: %s" % e
            return out
        try:
            codes = self.cloud.status_list(c)
            out["stato"] = "OK codici=%s" % codes
            code = c.get("code", "switch_1")
            out["interruttore"] = ("%s = %s" % (code, "ACCESO" if codes[code] else "spento")) if code in codes \
                else "codice %r non trovato: scegli uno di %s" % (code, sorted(codes))
        except CloudError as e:
            out["stato"] = "no: %s" % e
        try:
            out["dispositivo"] = "OK %s" % self.cloud.info(c)
        except CloudError as e:
            out["dispositivo"] = "no (non indispensabile): %s" % e
        return out
