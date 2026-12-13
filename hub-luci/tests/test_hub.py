import ipaddress
import json
import os
import socket
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "app"))
sys.path.insert(0, os.path.dirname(__file__))

from fake_hue import FakeBridge, USER           # noqa: E402

TMP = tempfile.mkdtemp()
os.environ["HUB_DATA"] = TMP
from hubluci import auth, config, colors        # noqa: E402,F401
from hubluci import server                      # noqa: E402
from hubluci.hue import Hue, HueError           # noqa: E402
from hubluci.tuya import Tuya                   # noqa: E402


class FakeDev:
    state = False
    online = True

    def __init__(self, *a, **k):
        self.version = k.get("version")

    def set_socketTimeout(self, *a): pass
    def set_socketRetryLimit(self, *a): pass
    def set_socketPersistent(self, *a): pass

    def status(self):
        if not FakeDev.online or self.version != 3.4:      # finge un interruttore v3.4
            return {"Error": "Network Error: Unable to Connect", "Err": "901"}
        return {"dps": {"1": FakeDev.state}}

    def set_value(self, dp, v):
        if not FakeDev.online or self.version != 3.4:
            return {"Error": "Network Error"}
        FakeDev.state = v
        return {"dps": {dp: v}}


def req(method, url, token=None, body=None):
    h = {"Content-Type": "application/json"}
    if token:
        h["Authorization"] = "Bearer " + token
    r = urllib.request.Request(url, method=method, headers=h,
                               data=None if body is None else json.dumps(body).encode())
    try:
        with urllib.request.urlopen(r, timeout=5) as x:
            return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def raw_http(url, method="GET", token=None, extra_headers=None, body=b""):
    """Richiesta HTTP grezza (per Content-Length malformato che urllib rifiuta)."""
    from urllib.parse import urlparse
    u = urlparse(url)
    headers = ["Host: %s:%s" % (u.hostname, u.port), "Connection: close"]
    if token:
        headers.append("Authorization: Bearer " + token)
    if extra_headers:
        headers.extend("%s: %s" % kv for kv in extra_headers.items())
    req = ("%s %s HTTP/1.0\r\n%s\r\n\r\n" % (method, u.path, "\r\n".join(headers))).encode() + body
    with socket.create_connection((u.hostname, u.port), 5) as s:
        s.sendall(req)
        data = b""
        while True:
            chunk = s.recv(4096)
            if not chunk:
                break
            data += chunk
    head, _, rest = data.partition(b"\r\n\r\n")
    status = int(head.split()[1])
    try:
        obj = json.loads(rest) if rest else {}
    except ValueError:
        obj = {"_raw": rest.decode(errors="replace")}
    return status, obj


class T(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.br = FakeBridge().start()
        with open(os.path.join(TMP, "config.json"), "w") as f:
            json.dump({"bind": ["127.0.0.1"], "port": 0, "allowed_nets": ["127.0.0.0/8"],
                       "hue": {"bridge": "127.0.0.1:%d" % cls.br.port}}, f)
        os.environ["HUB_PORT"] = "0"
        cfg = config.load_config()
        cls.state = server.State(cfg)
        cls.state.tuya._device = lambda c, v: FakeDev(version=float(v))
        s = server.FreeBindServer(("127.0.0.1", 0), server.Handler)
        s.state = cls.state
        cls.srv = s
        threading.Thread(target=s.serve_forever, daemon=True).start()
        cls.url = "http://127.0.0.1:%d" % s.server_address[1]
        cls.all = auth.add("test", "all")
        cls.sv = auth.add("iphone", "sveglia")

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.br.stop()

    # ---- pairing ----
    def test_01_pair(self):
        hue = Hue(config.load_config())
        self.assertFalse(hue.configured())
        with self.assertRaises(HueError):
            hue.pair(wait=1, log=lambda *_: None)          # tasto non premuto
        self.br.button = True
        user = hue.pair(wait=5)
        self.assertEqual(user, USER)
        from hubluci.__main__ import _write_secret
        _write_secret("hue.json", {"username": user})
        self.assertEqual(oct(os.stat(os.path.join(TMP, "secrets", "hue.json")).st_mode & 0o777), "0o600")
        self.assertEqual(oct(os.stat(os.path.join(TMP, "secrets", "tokens.json")).st_mode & 0o777), "0o600")

    # ---- auth ----
    def test_02_auth(self):
        self.assertEqual(req("GET", self.url + "/salute")[0], 200)
        self.assertEqual(req("GET", self.url + "/ora")[0], 401)
        self.assertEqual(req("GET", self.url + "/ora", "hl_sbagliato")[0], 401)
        c, o = req("GET", self.url + "/ora", self.sv)
        self.assertEqual(c, 200)
        self.assertIn("ora", o)
        # token sveglia non puo' usare l'API generica
        self.assertEqual(req("GET", self.url + "/api/v1/hue/lights", self.sv)[0], 403)
        self.assertEqual(req("GET", self.url + "/api/v1/hue/lights", self.all)[0], 200)

    def test_03_token_hash_only(self):
        raw = open(os.path.join(TMP, "secrets", "tokens.json")).read()
        self.assertNotIn(self.all, raw)
        self.assertIn("sha256", raw)

    def test_04_ip_not_allowed(self):
        old = self.state.nets
        self.state.nets = []
        try:
            self.assertEqual(req("GET", self.url + "/salute")[0], 200)   # /salute e' esente (healthcheck)
            self.assertEqual(req("GET", self.url + "/ora", self.sv)[0], 403)
        finally:
            self.state.nets = old

    def test_05_content_length(self):
        from hubluci.server import parse_content_length
        from hubluci.hue import HueError
        self.assertEqual(parse_content_length(None), 0)
        self.assertEqual(parse_content_length(""), 0)
        self.assertEqual(parse_content_length("12"), 12)
        for bad in ("-1", "-10", "abc", "1.5", "1e3", "0x10"):
            with self.assertRaises(HueError) as cm:
                parse_content_length(bad)
            self.assertEqual(cm.exception.status, 400, bad)
        # via HTTP: non numerico e negativo devono dare 400, non 500
        path = self.url + "/api/v1/hue/lights/1/state"
        c, o = raw_http(path, "PUT", self.all, {"Content-Length": "abc", "Content-Type": "application/json"}, b'{"on":true}')
        self.assertEqual(c, 400)
        self.assertNotIn("interno", o.get("errore", "").lower())
        c, o = raw_http(path, "PUT", self.all, {"Content-Length": "-1", "Content-Type": "application/json"}, b'{"on":true}')
        self.assertEqual(c, 400)
        self.assertNotIn("interno", o.get("errore", "").lower())

    def test_06_build_state_non_numeric(self):
        hue = self.state.hue
        from hubluci.hue import HueError
        for body in ({"brightness": "alto"}, {"kelvin": "caldo"}, {"transition": "lento"},
                     {"brightness": None}, {"kelvin": [2700]}, {"transition": {"s": 1}}):
            with self.assertRaises(HueError) as cm:
                hue.build_state(body)
            self.assertEqual(cm.exception.status, 400, body)
            c, o = req("PUT", self.url + "/api/v1/hue/lights/1/state", self.all, body)
            self.assertEqual(c, 400, body)
            self.assertNotIn("interno", o.get("errore", "").lower())

    def test_07_allowed_nets(self):
        self.assertEqual(config.DEFAULTS["allowed_nets"], ["10.77.0.10/32", "[IP_TAILSCALE_PC]/32"])
        self.assertNotIn("100.64.0.0/10", config.DEFAULTS["allowed_nets"])
        self.assertNotIn("10.77.0.0/24", config.DEFAULTS["allowed_nets"])
        nets = [ipaddress.ip_network(n) for n in config.DEFAULTS["allowed_nets"]]
        def ok(ip):
            a = ipaddress.ip_address(ip)
            return any(a in n for n in nets)
        self.assertTrue(ok("10.77.0.10"))
        self.assertFalse(ok("10.77.0.11"))
        self.assertTrue(ok("[IP_TAILSCALE_PC]"))
        self.assertFalse(ok("[IP_TAILSCALE_HUB]"))   # [HOST_HUB] stesso, non in allowlist
        self.assertFalse(ok("100.64.0.1"))
        # HUB_ALLOWED_NETS sovrascrive
        old = os.environ.get("HUB_ALLOWED_NETS")
        os.environ["HUB_ALLOWED_NETS"] = "192.0.2.1/32"
        try:
            self.assertEqual(config.load_config()["allowed_nets"], ["192.0.2.1/32"])
        finally:
            if old is None:
                del os.environ["HUB_ALLOWED_NETS"]
            else:
                os.environ["HUB_ALLOWED_NETS"] = old

    def test_08_sveglia_methods(self):
        self.assertEqual(req("GET", self.url + "/ora", self.sv)[0], 200)
        self.assertEqual(req("POST", self.url + "/ora", self.sv)[0], 405)
        self.assertEqual(req("GET", self.url + "/spegni-tutto", self.sv)[0], 405)
        self.assertEqual(req("GET", self.url + "/camera", self.sv)[0], 405)
        # vale anche col token generale
        self.assertEqual(req("GET", self.url + "/spegni-tutto", self.all)[0], 405)
        self.assertEqual(req("GET", self.url + "/camera", self.all)[0], 405)
        # POST resta consentito (il toggle cambia lo stato: lo rimettiamo a posto)
        was = any(self.br.lights[i]["state"]["on"] for i in ("1", "2"))
        c, o = req("POST", self.url + "/camera", self.sv)
        self.assertEqual(c, 200)
        req("POST", self.url + "/camera", self.sv) if o["on"] != was else None

    # ---- Hue ----
    def test_10_lists(self):
        c, o = req("GET", self.url + "/api/v1/hue/lights", self.all)
        self.assertEqual([l["name"] for l in o["luci"]], ["Letto sx", "Soffitto", "Lampada"])
        c, o = req("GET", self.url + "/api/v1/hue/groups", self.all)
        self.assertEqual([g["id"] for g in o["gruppi"]], ["81", "83"])
        c, o = req("GET", self.url + "/api/v1/hue/scenes?group=camera", self.all)
        self.assertEqual([s["name"] for s in o["scene"]], ["Relax"])

    def test_11_light_color_brightness(self):
        c, o = req("PUT", self.url + "/api/v1/hue/lights/Letto%20sx/state", self.all,
                   {"on": True, "brightness": 50, "color": "#ff0000"})
        self.assertEqual(c, 200)
        _, _, body = [x for x in self.br.log if "/lights/1/state" in x[1]][-1]
        self.assertEqual(body["bri"], 127)
        self.assertEqual(len(body["xy"]), 2)
        self.assertGreater(body["xy"][0], 0.6)
        # chiavi non in whitelist ignorate; corpo senza comandi = 400
        self.assertEqual(req("PUT", self.url + "/api/v1/hue/lights/1/state", self.all, {"evil": 1})[0], 400)
        self.assertEqual(req("PUT", self.url + "/api/v1/hue/lights/99x/state", self.all, {"on": True})[0], 404)

    def test_12_group_scene(self):
        c, o = req("POST", self.url + "/api/v1/hue/groups/salotto/state", self.all, {"on": True, "kelvin": 2700})
        self.assertEqual(c, 200)
        _, _, body = self.br.log[-1]
        self.assertEqual(body["ct"], 370)
        c, o = req("POST", self.url + "/api/v1/hue/groups/camera/scene", self.all, {"scene": "relax"})
        self.assertEqual(c, 200)
        self.assertEqual(self.br.log[-1][2], {"scene": "sc1"})
        self.assertEqual(req("POST", self.url + "/api/v1/hue/groups/camera/scene", self.all, {"scene": "boh"})[0], 404)

    def test_13_camera_toggle(self):
        self.br.lights["1"]["state"]["on"] = True
        c, o = req("POST", self.url + "/camera", self.sv)
        self.assertEqual((c, o["on"]), (200, False))          # era accesa -> spenta
        c, o = req("POST", self.url + "/camera", self.sv)
        self.assertEqual((c, o["on"]), (200, True))           # era spenta -> accesa

    # ---- Tuya / spegni tutto ----
    def test_20_spegni_tutto_tuya_disattivo(self):
        for l in self.br.lights.values():
            l["state"]["on"] = True
        c, o = req("POST", self.url + "/spegni-tutto", self.sv)
        self.assertEqual(c, 200)
        self.assertTrue(all(not l["state"]["on"] for l in self.br.lights.values()))
        self.assertIsNone(o["tuya"]["ok"])
        self.assertEqual(req("GET", self.url + "/api/v1/tuya", self.all)[0], 503)

    def test_21_tuya_attivo(self):
        from hubluci.__main__ import _write_secret
        _write_secret("tuya.json", {"enabled": True, "device_id": "x", "local_key": "k", "version": "auto"})
        FakeDev.state = True
        c, o = req("GET", self.url + "/api/v1/tuya", self.all)
        self.assertEqual((c, o["on"], o["version"]), (200, True, 3.4))     # auto-rileva 3.4
        c, o = req("POST", self.url + "/spegni-tutto", self.sv)
        self.assertEqual(c, 200)
        self.assertFalse(FakeDev.state)
        c, o = req("POST", self.url + "/api/v1/tuya/toggle", self.all)
        self.assertTrue(FakeDev.state)
        # Tuya offline: spegni-tutto spegne comunque Hue ma risponde 502
        FakeDev.online = False
        for l in self.br.lights.values():
            l["state"]["on"] = True
        c, o = req("POST", self.url + "/spegni-tutto", self.sv)
        self.assertEqual(c, 502)
        self.assertTrue(o["hue"]["ok"])
        self.assertFalse(o["tuya"]["ok"])
        self.assertTrue(all(not l["state"]["on"] for l in self.br.lights.values()))
        FakeDev.online = True

    def test_22_tuya_cloud(self):
        from fake_tuya_cloud import FakeCloud, cloud_cfg
        from hubluci.__main__ import _write_secret
        fake = FakeCloud()
        self.state.tuya.cloud.transport = fake
        _write_secret("tuya.json", cloud_cfg())
        self.assertEqual(oct(os.stat(os.path.join(TMP, "secrets", "tuya.json")).st_mode & 0o777), "0o600")
        c, o = req("GET", self.url + "/api/v1/tuya", self.all)
        self.assertEqual((c, o["on"], o["mode"]), (200, True, "cloud"))
        c, o = req("GET", self.url + "/api/v1/stato", self.all)
        self.assertEqual((o["tuya"]["modo"], o["tuya"]["on"]), ("cloud", True))
        # spegni-tutto: Hue spenta e comando cloud switch_1=false
        for l in self.br.lights.values():
            l["state"]["on"] = True
        c, o = req("POST", self.url + "/spegni-tutto", self.sv)
        self.assertEqual(c, 200)
        self.assertFalse(fake.on)
        self.assertTrue(o["tuya"]["ok"])
        self.assertTrue(all(not l["state"]["on"] for l in self.br.lights.values()))
        c, o = req("POST", self.url + "/api/v1/tuya/state", self.all, {"on": True})
        self.assertEqual((c, fake.on), (200, True))
        c, o = req("POST", self.url + "/api/v1/tuya/toggle", self.all)
        self.assertEqual((c, fake.on), (200, False))
        self.assertEqual(fake.tokens_issued, 1)                       # token in cache
        # token sveglia: niente API Tuya diretta
        self.assertEqual(req("POST", self.url + "/api/v1/tuya/toggle", self.sv)[0], 403)
        # cloud irraggiungibile: Hue si spegne comunque, 502 con errore Tuya
        fake.fail = socket.timeout("timed out")
        for l in self.br.lights.values():
            l["state"]["on"] = True
        c, o = req("POST", self.url + "/spegni-tutto", self.sv)
        self.assertEqual(c, 502)
        self.assertTrue(o["hue"]["ok"])
        self.assertFalse(o["tuya"]["ok"])
        self.assertIn("non raggiungibile", o["tuya"]["errore"])
        self.assertTrue(all(not l["state"]["on"] for l in self.br.lights.values()))
        self.assertEqual(req("GET", self.url + "/api/v1/tuya", self.all)[0], 502)
        c, o = req("GET", self.url + "/api/v1/stato", self.all)
        self.assertEqual(c, 200)
        self.assertIn("errore", o["tuya"])
        fake.fail = None
        # probe in modo cloud: SOLO letture, nessun comando
        fake.calls.clear()
        t = Tuya(config.load_config())
        t.cloud.transport = fake
        out = t.probe()
        self.assertTrue(out["token"].startswith("OK"))
        self.assertIn("switch_1 = spento", out["interruttore"])
        self.assertNotIn("NON-DEVE-USCIRE", json.dumps(out))
        self.assertTrue(all(m == "GET" for m, _ in fake.calls))
        # tuya-off resta valido anche in modo cloud
        from hubluci.__main__ import main
        main(["tuya-off"])
        self.assertEqual(req("GET", self.url + "/api/v1/tuya", self.all)[0], 503)

    def test_23_tuya_cloud_config_cli(self):
        import builtins
        import getpass
        from hubluci.__main__ import main
        from hubluci import __main__ as m
        answers = iter(["", "testaccessid000001", "", ""])
        old_in, old_gp = builtins.input, getpass.getpass
        builtins.input = lambda *_: next(answers)
        m.getpass.getpass = lambda *_: "s3greto"
        try:
            self.assertEqual(main(["tuya-cloud-config"]), 0)
        finally:
            builtins.input, m.getpass.getpass = old_in, old_gp
        p = os.path.join(TMP, "secrets", "tuya.json")
        with open(p) as f:
            d = json.load(f)
        self.assertEqual((d["mode"], d["region"], d["device_id"], d["code"], d["access_secret"], d["enabled"]),
                         ("cloud", "eu", "[TUYA_DEVICE_ID]", "switch_1", "s3greto", True))
        self.assertEqual(oct(os.stat(p).st_mode & 0o777), "0o600")
        from hubluci.__main__ import _write_secret
        _write_secret("tuya.json", {"enabled": False})

    # ---- revoca e bind ----
    def test_30_revoke(self):
        t = auth.add("temp", "all")
        self.assertEqual(req("GET", self.url + "/api/v1/stato", t)[0], 200)
        self.assertEqual(auth.revoke("temp"), 1)
        self.assertEqual(req("GET", self.url + "/api/v1/stato", t)[0], 401)

    def test_31_bind_refuses_wildcard(self):
        for a in (["0.0.0.0"], ["::"], []):
            with self.assertRaises(SystemExit):
                config.validate_bind(a)

    def test_99_ratelimit(self):
        codes = [req("GET", self.url + "/ora", "hl_x")[0] for _ in range(14)]
        self.assertIn(429, codes)


if __name__ == "__main__":
    unittest.main(verbosity=2)
