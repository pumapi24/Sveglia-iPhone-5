"""Finto cloud Tuya per i test: nessuna chiamata reale. Verifica la firma in modo indipendente."""
import hashlib
import hmac
import json
from urllib.parse import urlparse

AID, SECRET, DEV = "testaccessid000001", "testsecret0123456789abcdef", "[TUYA_DEVICE_ID]"


def expected_sign(secret, cid, token, t, method, path_q, body):
    sts = method + "\n" + hashlib.sha256(body).hexdigest() + "\n" + "\n" + path_q
    return hmac.new(secret.encode(), (cid + token + t + sts).encode(), hashlib.sha256).hexdigest().upper()


class FakeCloud:
    def __init__(self):
        self.reset()

    def reset(self):
        self.on = True
        self.online = True
        self.calls = []            # (metodo, percorso)
        self.tokens_issued = 0
        self.expire_next = False   # la prossima chiamata business risponde 1010 (token scaduto lato Tuya)
        self.fail = None           # eccezione da sollevare (rete giu')
        self.code_name = "switch_1"
        self.valid = set()
        self.timeouts = []

    def _r(self, d, status=200):
        return status, json.dumps(d).encode()

    def __call__(self, method, url, headers, data, timeout):
        self.timeouts.append(timeout)
        if self.fail:
            raise self.fail
        u = urlparse(url)
        assert u.scheme == "https" and u.hostname == "openapi.tuyaeu.com", url
        path_q = u.path + ("?" + u.query if u.query else "")
        self.calls.append((method, path_q))
        body = data or b""
        tok = headers.get("access_token", "")
        assert "secret" not in {k.lower() for k in headers}, "il segreto non deve viaggiare negli header"
        if headers.get("client_id") != AID or headers.get("sign_method") != "HMAC-SHA256":
            return self._r({"success": False, "code": 1005, "msg": "clientId invalid"})
        if headers.get("sign") != expected_sign(SECRET, AID, tok, headers["t"], method, path_q, body):
            return self._r({"success": False, "code": 1004, "msg": "sign invalid"})
        if path_q == "/v1.0/token?grant_type=1":
            assert not tok and method == "GET"
            self.tokens_issued += 1
            t = "tok%d" % self.tokens_issued
            self.valid.add(t)
            return self._r({"success": True, "t": 1, "result": {"access_token": t, "expire_time": 7200,
                                                                  "refresh_token": "r", "uid": "u"}})
        if tok not in self.valid:
            return self._r({"success": False, "code": 1010, "msg": "token invalid"})
        if self.expire_next:
            self.expire_next = False
            self.valid.discard(tok)
            return self._r({"success": False, "code": 1010, "msg": "token invalid"})
        if path_q == "/v1.0/devices/%s/status" % DEV and method == "GET":
            return self._r({"success": True, "result": [{"code": self.code_name, "value": self.on},
                                                        {"code": "countdown_1", "value": 0}]})
        if path_q == "/v1.0/devices/%s" % DEV and method == "GET":
            return self._r({"success": True, "result": {"name": "Scrivania", "online": self.online,
                                                        "category": "kg", "local_key": "NON-DEVE-USCIRE"}})
        if path_q == "/v1.0/devices/%s/commands" % DEV and method == "POST":
            assert headers.get("Content-Type") == "application/json"
            cmds = json.loads(body)["commands"]
            if not self.online:
                return self._r({"success": False, "code": 2001, "msg": "device is offline"})
            for c in cmds:
                if c["code"] != self.code_name:
                    return self._r({"success": False, "code": 2008, "msg": "command or value not support"})
                self.on = bool(c["value"])
            return self._r({"success": True, "result": True})
        return self._r({"success": False, "code": 1108, "msg": "uri path invalid"})


def cloud_cfg(**kw):
    c = {"enabled": True, "mode": "cloud", "region": "eu", "access_id": AID, "access_secret": SECRET,
         "device_id": DEV, "code": "switch_1"}
    c.update(kw)
    return c
