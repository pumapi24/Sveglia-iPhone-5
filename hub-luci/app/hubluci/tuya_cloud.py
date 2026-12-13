"""Interruttore Tuya via cloud (Tuya OpenAPI v1.0). Solo libreria standard: urllib + hmac.

Perche' non tinytuya.Cloud: in 1.21.2 non mette timeout alle richieste e manda l'Access Secret
anche in un header della richiesta del token. Qui: timeout corti, segreto solo nella firma.

Firma (https://developer.tuya.com/en/docs/iot/new-singnature):
  stringToSign = METODO \\n sha256(corpo) \\n (header firmati, nessuno) \\n percorso?query
  token:    sign = HMAC-SHA256(secret, client_id + t + nonce + stringToSign)
  business: sign = HMAC-SHA256(secret, client_id + access_token + t + nonce + stringToSign)
"""
import hashlib
import hmac
import json
import re
import ssl
import threading
import time
import urllib.error
import urllib.request

# Solo host ufficiali: l'URL non si puo' scegliere dalla config (niente segreti mandati altrove).
REGIONS = {
    "eu": "openapi.tuyaeu.com",          # Central Europe (progetto 'sveglia')
    "weu": "openapi-weaz.tuyaeu.com",    # Western Europe
    "us": "openapi.tuyaus.com",
    "use": "openapi-ueaz.tuyaus.com",
    "cn": "openapi.tuyacn.com",
    "in": "openapi.tuyain.com",
}
DEVICE_RE = re.compile(r"^[A-Za-z0-9]{8,40}$")
CODE_RE = re.compile(r"^[A-Za-z0-9_]{1,40}$")
TOKEN_CODES = {1010, 1011}               # token invalid / expired -> nuovo token e riprova una volta

HINTS = {
    1004: "firma non valida: Access Secret sbagliato?",
    1010: "token non valido",
    1011: "token scaduto",
    1013: "ora della richiesta non valida: orologio di [HOST_HUB] sbagliato?",
    1106: "permesso negato: il dispositivo e' collegato al progetto cloud (Link App Account)?",
    1108: "percorso API non valido",
    1109: "parametri non validi",
    2001: "interruttore offline",
    2008: "comando non supportato: codice switch sbagliato?",
    28841002: "abbonamento cloud Tuya (IoT Core) scaduto: rinnovalo su platform.tuya.com",
    28841004: "abbonamento cloud Tuya (IoT Core) scaduto: rinnovalo su platform.tuya.com",
    40001900: "permesso mancante (API v2.0): qui si usano solo le v1.0",
}


class CloudError(Exception):
    def __init__(self, msg, status=502, code=None):
        super().__init__(msg)
        self.status = status
        self.code = code


def _ssl_context():
    try:
        import certifi                   # gia' tra le dipendenze (requests)
        return ssl.create_default_context(cafile=certifi.where())
    except Exception:                    # noqa: BLE001
        return ssl.create_default_context()


def urllib_transport(method, url, headers, data, timeout):
    """Fa la richiesta HTTPS. Ritorna (codice_http, corpo_bytes)."""
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=_ssl_context()) as r:
            return r.status, r.read(65536)
    except urllib.error.HTTPError as e:
        return e.code, e.read(65536)


def sign(secret, client_id, t, method, path_q, body=b"", token="", nonce="", signed_headers=""):
    """signed_headers: "chiave:valore\\n" per ogni header firmato (qui non ne usiamo: stringa vuota)."""
    string_to_sign = method.upper() + "\n" + hashlib.sha256(body or b"").hexdigest() + "\n" + signed_headers + "\n" + path_q
    msg = client_id + (token or "") + str(t) + nonce + string_to_sign
    return hmac.new(secret.encode(), msg.encode(), hashlib.sha256).hexdigest().upper()


class TuyaCloud:
    def __init__(self, timeout=5.0, transport=None, clock=time.time):
        self.timeout = float(timeout)
        self.transport = transport or urllib_transport
        self.clock = clock
        self._lock = threading.Lock()
        self._token = None               # (chiave_config, access_token, scadenza_epoch) solo in memoria
        self.base_override = None        # solo per i test (server finto in locale)

    # -- configurazione -------------------------------------------------
    @staticmethod
    def check_cfg(c):
        if c.get("region", "eu") not in REGIONS:
            raise CloudError("regione Tuya sconosciuta: %r (usa: %s)" % (c.get("region"), ", ".join(REGIONS)), 500)
        if not DEVICE_RE.match(str(c.get("device_id", ""))):
            raise CloudError("device_id non valido", 500)
        if not CODE_RE.match(str(c.get("code", "switch_1"))):
            raise CloudError("codice switch non valido", 500)
        if not c.get("access_id") or not c.get("access_secret"):
            raise CloudError("mancano access_id o access_secret (tuya-cloud-config)", 503)

    def _base(self, c):
        return self.base_override or "https://" + REGIONS[c.get("region", "eu")]

    # -- HTTP firmato -----------------------------------------------------
    def _call(self, c, method, path_q, body=None, token=None):
        data = json.dumps(body, separators=(",", ":")).encode() if body is not None else b""
        t = int(self.clock() * 1000)
        headers = {
            "client_id": c["access_id"],
            "t": str(t),
            "sign_method": "HMAC-SHA256",
            "sign": sign(c["access_secret"], c["access_id"], t, method, path_q, data, token or ""),
            "Accept": "application/json",
        }
        if token:
            headers["access_token"] = token
        if body is not None:
            headers["Content-Type"] = "application/json"
        try:
            status, raw = self.transport(method, self._base(c) + path_q, headers,
                                         data if body is not None else None, self.timeout)
        except Exception as e:           # noqa: BLE001  (timeout, DNS, TLS, rete): mai segreti nel messaggio
            raise CloudError("cloud Tuya non raggiungibile (%s)" % type(e).__name__) from None
        try:
            d = json.loads(raw.decode("utf-8"))
        except (ValueError, AttributeError, UnicodeDecodeError):
            raise CloudError("cloud Tuya: risposta non valida (HTTP %s)" % status) from None
        if not isinstance(d, dict):
            raise CloudError("cloud Tuya: risposta non valida (HTTP %s)" % status)
        if not d.get("success"):
            code = d.get("code")
            try:
                code = int(code)
            except (TypeError, ValueError):
                pass
            msg = HINTS.get(code) or str(d.get("msg") or "errore sconosciuto")[:200]
            raise CloudError("cloud Tuya: codice %s: %s" % (code, msg), 502, code)
        return d.get("result")

    def _get_token(self, c, force=False):
        key = (c["access_id"], c.get("region", "eu"), hashlib.sha256(c["access_secret"].encode()).hexdigest())
        with self._lock:
            now = self.clock()
            if not force and self._token and self._token[0] == key and now < self._token[2]:
                return self._token[1]
            self._token = None
            res = self._call(c, "GET", "/v1.0/token?grant_type=1")
            if not isinstance(res, dict) or not res.get("access_token"):
                raise CloudError("cloud Tuya: token mancante nella risposta")
            try:
                ttl = int(res.get("expire_time", 3600))
            except (TypeError, ValueError):
                ttl = 3600
            self._token = (key, res["access_token"], now + max(60, ttl - 120))   # margine di 2 minuti
            return self._token[1]

    def forget_token(self):
        with self._lock:
            self._token = None

    def request(self, c, method, path_q, body=None):
        self.check_cfg(c)
        tok = self._get_token(c)
        try:
            return self._call(c, method, path_q, body, tok)
        except CloudError as e:
            if e.code not in TOKEN_CODES:
                raise
        tok = self._get_token(c, force=True)       # token scaduto lato Tuya: uno nuovo e riprova una volta
        return self._call(c, method, path_q, body, tok)

    # -- interruttore -----------------------------------------------------
    def status_list(self, c):
        res = self.request(c, "GET", "/v1.0/devices/%s/status" % c["device_id"])
        if not isinstance(res, list):
            raise CloudError("cloud Tuya: stato in formato inatteso")
        return {str(x.get("code")): x.get("value") for x in res if isinstance(x, dict)}

    def status(self, c):
        codes = self.status_list(c)
        code = c.get("code", "switch_1")
        if code not in codes:
            raise CloudError("cloud Tuya: codice %r non trovato. Codici del dispositivo: %s"
                             % (code, ", ".join(sorted(codes)) or "nessuno"))
        return {"on": bool(codes[code]), "mode": "cloud", "code": code}

    def set(self, c, on):
        code = c.get("code", "switch_1")
        self.request(c, "POST", "/v1.0/devices/%s/commands" % c["device_id"],
                     {"commands": [{"code": code, "value": bool(on)}]})
        return {"on": bool(on), "mode": "cloud"}

    def info(self, c):
        """Solo per tuya-probe: campi innocui (la risposta contiene anche local_key: NON la ritorniamo)."""
        res = self.request(c, "GET", "/v1.0/devices/%s" % c["device_id"]) or {}
        return {k: res.get(k) for k in ("name", "online", "category", "product_name") if k in res}
