"""Prove hub-luci 0.3.7: presenza dell'iPhone (iphone.assente / iphone.tornato, /salute e /api/v1/stato). Nessuna rete esterna."""
import http.client
import json
import os
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "app"))
sys.path.insert(0, os.path.dirname(__file__))
TMP = tempfile.mkdtemp()
os.environ["HUB_DATA"] = TMP
os.environ.pop("HUB_PORT", None)

from fake_hue import FakeBridge                 # noqa: E402
from hubluci import auth, config, server       # noqa: E402
from hubluci.presenza import Presenza          # noqa: E402

T0 = 1797030000.0          # 2026-12-11 ~23:20 CET


class Clock:
    def __init__(self, t):
        self.t = t

    def __call__(self):
        return self.t


def nuova(soglia=15, piano=None):
    c, log = Clock(T0), []
    p = Presenza({"presenza": {"ip": "10.77.0.10", "token": "iphone", "soglia_min": soglia}, "timezone": "Europe/Zurich"},
                 log=lambda s: log.append(json.loads(s)), clock=c, piano=piano)
    return p, c, log


class TUnita(unittest.TestCase):
    def test_presente_sotto_soglia(self):
        p, c, log = nuova()
        p.vista("10.77.0.10", None)
        for _ in range(30):                     # 15 min esatti: ancora presente (serve PIU' di 15 min)
            c.t += 30
            self.assertFalse(p.controlla())
        self.assertEqual(log, [])
        self.assertFalse(p.stato()["assente"])
        self.assertEqual(p.stato()["visto_min_fa"], 15.0)

    def test_assente_una_volta_e_tornato(self):
        p, c, log = nuova(piano=lambda: 2)
        p.vista("10.77.0.10", None)
        c.t += 15 * 60 + 1
        self.assertTrue(p.controlla())
        for _ in range(100):                    # niente ripetizioni mentre resta assente
            c.t += 30
            self.assertFalse(p.controlla())
        self.assertEqual([e["evento"] for e in log], ["iphone.assente"])
        a = log[0]
        self.assertEqual(a["da_min"], 15.0)
        self.assertFalse(a["mai_visto"])
        self.assertEqual(a["sveglie_in_piano"], 2)
        self.assertTrue(a["ultimo"].endswith("+01:00"))
        st = p.stato()
        self.assertTrue(st["assente"])
        self.assertEqual(st["assente_da"], a["ultimo"])
        c.t += 10
        p.vista("10.77.0.10", None)
        self.assertEqual([e["evento"] for e in log], ["iphone.assente", "iphone.tornato"])
        self.assertEqual(log[1]["assente_min"], round((15 * 60 + 1 + 100 * 30 + 10) / 60, 1))
        self.assertEqual(log[1]["ultimo_prima"], a["ultimo"])
        self.assertFalse(p.stato()["assente"])
        p.vista("10.77.0.10", None)             # un secondo ritorno non c'e'
        self.assertEqual(len(log), 2)
        c.t += 16 * 60                          # seconda assenza: di nuovo un evento
        self.assertTrue(p.controlla())
        self.assertEqual(p.stato()["assenze_dall_avvio"], 2)

    def test_mai_visto_dall_avvio(self):
        p, c, log = nuova()
        c.t += 16 * 60
        self.assertTrue(p.controlla())
        self.assertTrue(log[0]["mai_visto"])
        self.assertIsNone(log[0]["ultimo"])
        self.assertIsNone(log[0]["sveglie_in_piano"])
        p.vista("10.77.0.10", "iphone")
        self.assertEqual(log[1]["evento"], "iphone.tornato")
        self.assertEqual(log[1]["assente_min"], 16.0)
        self.assertIsNone(log[1]["ultimo_prima"])

    def test_chi_conta(self):
        p, c, log = nuova()
        p.vista("[IP_TAILSCALE_PC]", "[HOST_PC]")      # [HOST_PC] non e' l'iPhone
        p.vista("[IP_TAILSCALE_PC]", None)
        self.assertIsNone(p.stato()["ultimo"])
        p.vista("[IP_TAILSCALE_PC]", "iphone")      # token dell'iPhone da un altro indirizzo: conta
        self.assertIsNotNone(p.stato()["ultimo"])
        self.assertTrue(p.e_iphone("10.77.0.10", None))

    def test_soglia_minima_e_piano_che_fallisce(self):
        p, c, log = nuova(soglia=0.1, piano=lambda: 1 / 0)
        self.assertEqual(p.soglia_s, 60)        # mai sotto 1 minuto
        c.t += 61
        self.assertTrue(p.controlla())
        self.assertIsNone(log[0]["sveglie_in_piano"])

    def test_soglia_non_valida(self):
        for v in ("abc", None, [], {}, True, float("nan"), float("inf"), "1e999"):
            log = []
            p = Presenza({"presenza": {"soglia_min": v}}, log=lambda s: log.append(json.loads(s)), clock=Clock(T0))
            self.assertEqual(p.soglia_s, 15 * 60, v)
            self.assertEqual([e["evento"] for e in log], ["iphone.avviso"], v)
        for v, s in (("20", 1200), (7.5, 450), (0, 60)):
            log = []
            p = Presenza({"presenza": {"soglia_min": v}}, log=lambda s: log.append(s), clock=Clock(T0))
            self.assertEqual((p.soglia_s, log), (s, []), v)

    def test_stato_senza_segreti(self):
        p, c, log = nuova()
        p.vista("10.77.0.10", "iphone")
        s = json.dumps(p.stato())
        self.assertNotIn("10.77", s)
        self.assertNotIn("iphone", s)


def chiama(port, path, token=None, src="127.0.0.1"):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=5, source_address=(src, 0))
    h = {"Authorization": "Bearer " + token} if token else {}
    c.request("GET", path, headers=h)
    r = c.getresponse()
    d = json.loads(r.read())
    c.close()
    return r.status, d


class TServer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.br = FakeBridge().start()
        with open(os.path.join(TMP, "config.json"), "w") as f:
            json.dump({"bind": ["127.0.0.1"], "port": 0, "allowed_nets": ["127.0.0.0/8"],
                       "presenza": {"ip": "127.0.0.9", "token": "iphone"},
                       "hue": {"bridge": "127.0.0.1:%d" % cls.br.port}}, f)
        os.environ["HUB_PORT"] = "0"
        cls.log = []
        cls.state = server.State(config.load_config())
        cls.state.presenza.log = lambda s: cls.log.append(json.loads(s))
        s = server.FreeBindServer(("127.0.0.1", 0), server.Handler)
        s.state = cls.state
        cls.srv = s
        threading.Thread(target=s.serve_forever, daemon=True).start()
        cls.port = s.server_address[1]
        cls.all = auth.add("test", "all")
        cls.sv = auth.add("iphone", "sveglia")

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.br.stop()

    def setUp(self):
        p = self.state.presenza
        p.ultimo, p.assente_da, p.avvio = None, None, p.clock()
        self.log.clear()

    def test_salute_come_036(self):
        code, d = chiama(self.port, "/salute")
        self.assertEqual(code, 200)
        self.assertEqual(d, {"ok": True, "versione": "0.3.7"})        # nessun campo di presenza (condizione Revisan)
        self.state.presenza.avvio -= 16 * 60
        self.state.presenza.controlla()
        self.assertEqual(chiama(self.port, "/salute")[1], {"ok": True, "versione": "0.3.7"})

    def test_richieste_dell_iphone(self):
        chiama(self.port, "/ora", self.all)                 # 127.0.0.1 col token "test": non e' l'iPhone
        self.assertIsNone(self.state.presenza.stato()["ultimo"])
        self.assertEqual(chiama(self.port, "/ora", src="127.0.0.9")[0], 401)   # IP dell'iPhone, anche senza token: e' in rete
        self.assertIsNotNone(self.state.presenza.stato()["ultimo"])
        self.state.presenza.ultimo = None
        self.assertEqual(chiama(self.port, "/ora", self.sv)[0], 200)           # token dell'iPhone da un altro IP
        self.assertIsNotNone(self.state.presenza.stato()["ultimo"])

    def test_assente_poi_tornato_via_http(self):
        p = self.state.presenza
        p.avvio -= 16 * 60
        self.assertTrue(p.controlla())
        code, d = chiama(self.port, "/api/v1/stato", self.all)
        self.assertEqual(code, 200)
        self.assertTrue(d["iphone"]["assente"])
        self.assertNotIn("127.0.0.9", json.dumps(d["iphone"]))
        self.assertEqual(chiama(self.port, "/ora", self.sv, src="127.0.0.9")[0], 200)
        self.assertEqual([e["evento"] for e in self.log], ["iphone.assente", "iphone.tornato"])
        self.assertEqual(self.log[0]["sveglie_in_piano"], 0)
        self.assertFalse(chiama(self.port, "/api/v1/stato", self.all)[1]["iphone"]["assente"])

    def test_presenza_rotta_non_rompe_le_risposte(self):
        p = self.state.presenza
        orig = p.vista
        p.vista = lambda *a: 1 / 0
        try:
            self.assertEqual(chiama(self.port, "/ora", self.sv)[0], 200)
        finally:
            p.vista = orig

    def test_token_sveglia_non_vede_lo_stato(self):
        self.assertEqual(chiama(self.port, "/api/v1/stato", self.sv)[0], 403)


if __name__ == "__main__":
    unittest.main(verbosity=2)
