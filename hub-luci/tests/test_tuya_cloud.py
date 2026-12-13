"""Test del modo cloud Tuya (finto cloud, nessuna chiamata reale)."""
import http.server
import json
import os
import socket
import sys
import threading
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "app"))
sys.path.insert(0, os.path.dirname(__file__))

from fake_tuya_cloud import AID, DEV, FakeCloud, cloud_cfg   # noqa: E402
from hubluci.tuya_cloud import CloudError, TuyaCloud, sign    # noqa: E402


class Clock:
    def __init__(self):
        self.now = 1_800_000_000.0

    def __call__(self):
        return self.now


class C(unittest.TestCase):
    def setUp(self):
        self.fake = FakeCloud()
        self.clock = Clock()
        self.tc = TuyaCloud(timeout=5.0, transport=self.fake, clock=self.clock)
        self.c = cloud_cfg()

    def test_01_firma_come_da_documentazione(self):
        # stringa costruita a mano: client_id + access_token + t + nonce(vuoto) + stringToSign
        import hashlib, hmac
        body = b'{"commands":[{"code":"switch_1","value":false}]}'
        sts = "POST\n" + hashlib.sha256(body).hexdigest() + "\n\n" + "/v1.0/devices/x/commands"
        exp = hmac.new(b"secret", ("cid" + "tok" + "1588925778000" + sts).encode(), hashlib.sha256).hexdigest().upper()
        self.assertEqual(sign("secret", "cid", 1588925778000, "POST", "/v1.0/devices/x/commands", body, "tok"), exp)
        # token: senza access_token; corpo vuoto = sha256("")
        sts = "GET\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\n\n/v1.0/token?grant_type=1"
        exp = hmac.new(b"secret", ("cid" + "1588925778000" + sts).encode(), hashlib.sha256).hexdigest().upper()
        self.assertEqual(sign("secret", "cid", 1588925778000, "GET", "/v1.0/token?grant_type=1"), exp)

    def test_01b_vettore_ufficiale_tuya(self):
        # esempio "Token management API" della documentazione Tuya (new-singnature), con nonce e header firmati
        s = sign("4OHBOnWOqaEC1mWXOpVL3yV50s0qGSRC", "1KAD46OrT9HafiKdsXeg", 1588925778000, "GET",
                 "/v1.0/token?grant_type=1", nonce="5138cc3a9033d69856923fd07b491173",
                 signed_headers="area_id:29a33e8796834b1efa6\ncall_id:8afdb70ab2ed11eb85290242ac130003\n")
        self.assertEqual(s, "9E48A3E93B302EEECC803C7241985D0A34EB944F40FB573C7B5C2A82158AF13E")

    def test_02_stato_e_comando(self):
        self.assertEqual(self.tc.status(self.c), {"on": True, "mode": "cloud", "code": "switch_1"})
        self.tc.set(self.c, False)
        self.assertFalse(self.fake.on)
        self.assertFalse(self.tc.status(self.c)["on"])
        self.assertIn(("POST", "/v1.0/devices/%s/commands" % DEV), self.fake.calls)
        self.assertTrue(all("/v2.0/" not in p for _, p in self.fake.calls))         # solo API v1.0
        self.assertEqual(set(self.fake.timeouts), {5.0})

    def test_03_token_in_cache(self):
        for _ in range(3):
            self.tc.status(self.c)
        self.assertEqual(self.fake.tokens_issued, 1)
        self.clock.now += 7200                 # scaduto -> nuovo token
        self.tc.status(self.c)
        self.assertEqual(self.fake.tokens_issued, 2)

    def test_04_token_scaduto_lato_tuya_riprova_una_volta(self):
        self.tc.status(self.c)
        self.fake.expire_next = True
        self.assertTrue(self.tc.status(self.c)["on"])
        self.assertEqual(self.fake.tokens_issued, 2)

    def test_05_secret_sbagliato(self):
        with self.assertRaises(CloudError) as e:
            self.tc.status(cloud_cfg(access_secret="sbagliato"))
        self.assertIn("1004", str(e.exception))
        self.assertIn("Access Secret", str(e.exception))

    def test_06_rete_giu_nessun_segreto_nel_messaggio(self):
        self.fake.fail = socket.timeout("timed out")
        with self.assertRaises(CloudError) as e:
            self.tc.status(self.c)
        self.assertIn("non raggiungibile", str(e.exception))
        self.assertNotIn(self.c["access_secret"], str(e.exception))

    def test_07_offline_e_codice_sbagliato(self):
        self.fake.online = False
        with self.assertRaises(CloudError) as e:
            self.tc.set(self.c, True)
        self.assertIn("offline", str(e.exception))
        self.fake.online = True
        self.fake.code_name = "switch"
        with self.assertRaises(CloudError) as e:
            self.tc.status(self.c)
        self.assertIn("switch", str(e.exception))
        self.assertEqual(self.tc.status(cloud_cfg(code="switch"))["on"], True)

    def test_08_config_non_valida(self):
        for bad in (cloud_cfg(region="xx"), cloud_cfg(device_id="../../x"), cloud_cfg(access_secret=""),
                    cloud_cfg(code="a/b")):
            with self.assertRaises(CloudError):
                self.tc.status(bad)
        self.assertEqual(self.fake.calls, [])          # niente richieste con config sbagliata

    def test_09_info_senza_local_key(self):
        i = self.tc.info(self.c)
        self.assertEqual(i["name"], "Scrivania")
        self.assertNotIn("local_key", i)

    def test_10_trasporto_vero_con_timeout(self):
        """urllib vero contro un server locale lento: deve arrendersi entro il timeout."""
        class Lento(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                time.sleep(2)
                self.send_response(200)
                self.end_headers()

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Lento)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            tc = TuyaCloud(timeout=0.5)
            tc.base_override = "http://127.0.0.1:%d" % srv.server_address[1]
            t0 = time.time()
            with self.assertRaises(CloudError) as e:
                tc.status(self.c)
            self.assertLess(time.time() - t0, 1.8)
            self.assertIn("non raggiungibile", str(e.exception))
        finally:
            srv.shutdown()
            srv.server_close()

    def test_11_trasporto_vero_json(self):
        """urllib vero contro un server locale che risponde come Tuya (token + stato)."""
        class Finto(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path.startswith("/v1.0/token"):
                    d = {"success": True, "result": {"access_token": "t1", "expire_time": 7200}}
                else:
                    assert self.headers["access_token"] == "t1" and self.headers["client_id"] == AID
                    d = {"success": True, "result": [{"code": "switch_1", "value": False}]}
                b = json.dumps(d).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(b)))
                self.end_headers()
                self.wfile.write(b)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Finto)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            tc = TuyaCloud(timeout=2)
            tc.base_override = "http://127.0.0.1:%d" % srv.server_address[1]
            self.assertFalse(tc.status(self.c)["on"])
        finally:
            srv.shutdown()
            srv.server_close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
