"""Prova la logica dell'app contro il VERO server di hub-luci (../../../hub-luci) con Hue e
Tuya finti. Le richieste sono fatte come le fa l'app (stesso metodo, header Bearer, POST con
Content-Length 0, timeout 25 s); il codice HTTP e il corpo passano poi a SVHubResult.m
(lo stesso file dell'app, compilato con GNUstep) che produce il messaggio in italiano.
Uso: python3 tests/test_hub_logic.py   (nessuna rete esterna, nessun segreto reale)"""
import json, os, socket, subprocess, sys, tempfile, threading, time, urllib.request, urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
HUB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "hub-luci", "app")
TMP = tempfile.mkdtemp()
os.environ["HUB_DATA"] = TMP
sys.path.insert(0, HUB)
from hubluci import auth, server            # noqa: E402
from hubluci.hue import HueError             # noqa: E402
from hubluci.tuya import TuyaError           # noqa: E402

CLI = "/tmp/result_cli"
subprocess.check_call("gcc -std=gnu99 $(gnustep-config --objc-flags) -o %s %s/result_cli.m "
                      "%s/../Sveglia/Sources/SVHubResult.m $(gnustep-config --base-libs) 2>/dev/null"
                      % (CLI, HERE, HERE), shell=True)

class FakeHue:
    mode, delay, camera_on, last_on_state = "ok", 0, False, None
    def configured(self): return True
    def build_state(self, req): return {"on": True, "bri": 20, "ct": 455}
    def resolve_group(self, ref): return "83"
    def all_off(self):
        time.sleep(self.delay)
        if self.mode == "fail": raise HueError("bridge Hue non raggiungibile", 502)
        return {"ok": True}
    def toggle_group(self, ref, on_state=None):
        if self.mode == "fail": raise HueError("bridge Hue non raggiungibile", 502)
        FakeHue.camera_on = not FakeHue.camera_on
        if FakeHue.camera_on: FakeHue.last_on_state = on_state
        return {"group": "83", "name": "Camera", "on": FakeHue.camera_on, "ok": True}

class FakeMattino:                              # hub 0.3.6+: memoria della luce soffusa (alba)
    gruppo = "camera"
    def dimentica_soffusa(self): pass
    def segna_soffusa(self, on, stato=None): pass

class FakeTuya:
    mode, delay = "ok", 0
    def enabled(self): return self.mode != "off"
    def mode_(self): return "cloud"
    def set(self, on):
        time.sleep(self.delay)
        if self.mode == "fail": raise TuyaError("Tuya cloud: timeout", 502)
        return {"on": bool(on), "mode": "cloud"}

def start(allowed):
    cfg = {"allowed_nets": allowed, "timezone": "Europe/Zurich", "hue": {}, "tuya": {}, "groups": {},
           "camera_on_state": {"on": True, "bri": 216, "ct": 179}}   # come config.json: 85%, 5600 K
    st = server.State.__new__(server.State)
    import ipaddress, threading as th
    from zoneinfo import ZoneInfo
    st.cfg, st.hue, st.tuya, st.mattino = cfg, FakeHue(), FakeTuya(), FakeMattino()
    st.nets = [ipaddress.ip_network(n) for n in allowed]
    st.tz, st.fails, st.lock = ZoneInfo("Europe/Zurich"), {}, th.Lock()
    srv = server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
    srv.daemon_threads = True
    srv.state = st
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv

def app_request(base, method, path, token, timeout=25.0):
    """Come SVHubClient: Bearer, Accept JSON, POST con corpo vuoto (Content-Length: 0)."""
    h = {"Accept": "application/json"}
    if token: h["Authorization"] = "Bearer " + token
    data = b"" if method == "POST" else None
    req = urllib.request.Request(base + path, method=method, headers=h, data=data)
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read(), 0, time.time() - t0
    except urllib.error.HTTPError as e:
        return e.code, e.read(), 0, time.time() - t0
    except (socket.timeout, TimeoutError):
        return 0, b"", -1001, time.time() - t0
    except urllib.error.URLError as e:
        if isinstance(e.reason, (socket.timeout, TimeoutError)): return 0, b"", -1001, time.time() - t0
        return 0, b"", -1004, time.time() - t0

def interpret(path, status, body, neterr):
    f = os.path.join(TMP, "body.json")
    open(f, "wb").write(body)
    out = subprocess.check_output([CLI, path, str(status), f if body else "-", str(neterr)])
    return json.loads(out)

ok_tok = auth.add("iphone", scope="sveglia")
all_tok = auth.add("[HOST_PC]", scope="all")
good = start(["127.0.0.1/32"])
from hubluci import config as hubcfg
bad_ip = start(list(hubcfg.DEFAULTS["allowed_nets"]))   # reti vere del hub: 127.0.0.1 NON e' ammesso
G = "http://127.0.0.1:%d" % good.server_address[1]
B = "http://127.0.0.1:%d" % bad_ip.server_address[1]

def case(name, base, method, path, tok, hue="ok", tuya="ok", hue_d=0, tuya_d=0, timeout=25.0,
         want_status=None, want_esito=None, want_in=None, max_s=None):
    FakeHue.mode, FakeHue.delay, FakeTuya.mode, FakeTuya.delay = hue, hue_d, tuya, tuya_d
    st, body, ne, dt = app_request(base, method, path, tok, timeout)
    r = interpret(path, st, body, ne)
    txt = r["titolo"] + " | " + r["dettaglio"].replace("\n", " / ")
    ok = (want_status is None or st == want_status) and (want_esito is None or r["esito"] == want_esito) \
         and (want_in is None or want_in in txt) and (max_s is None or dt <= max_s)
    print("%s %-38s HTTP %-3s %5.1fs esito=%d  %s" % ("PASS" if ok else "FAIL", name, st or "-", dt, r["esito"], txt))
    if not ok: print("     corpo:", body[:200])
    return ok

OK, PART, ERR = 0, 1, 2
res = [
    case("spegni-tutto tutto ok", G, "POST", "/spegni-tutto", ok_tok, want_status=200, want_esito=OK, want_in="Tutto spento"),
    case("spegni-tutto Tuya disattivato", G, "POST", "/spegni-tutto", ok_tok, tuya="off", want_status=200, want_esito=OK, want_in="disattivato"),
    case("spegni-tutto 502 Hue ok, Tuya errore", G, "POST", "/spegni-tutto", ok_tok, tuya="fail", want_status=502, want_esito=PART, want_in="Luci Hue: spente"),
    case("spegni-tutto 502 Hue errore, Tuya ok", G, "POST", "/spegni-tutto", ok_tok, hue="fail", want_status=502, want_esito=PART, want_in="Interruttore Tuya: spento"),
    case("spegni-tutto 502 tutto in errore", G, "POST", "/spegni-tutto", ok_tok, hue="fail", tuya="fail", want_status=502, want_esito=ERR, want_in="Non sono riuscito"),
    case("spegni-tutto lento (12 s) e 502", G, "POST", "/spegni-tutto", ok_tok, tuya="fail", tuya_d=12, want_status=502, want_esito=PART, max_s=20),
    case("spegni-tutto oltre il timeout", G, "POST", "/spegni-tutto", ok_tok, tuya_d=8, timeout=3, want_status=0, want_esito=ERR, want_in="25 secondi"),
    case("camera accende", G, "POST", "/camera", ok_tok, want_status=200, want_esito=OK, want_in="Camera accesa"),
    case("camera spegne", G, "POST", "/camera", ok_tok, want_status=200, want_esito=OK, want_in="Camera spenta"),
    case("luce soffusa accende (tasto Camera)", G, "POST", "/luce-soffusa", ok_tok, want_status=200, want_esito=OK, want_in="Camera accesa"),
    case("luce soffusa spegne (tasto Camera)", G, "POST", "/luce-soffusa", ok_tok, want_status=200, want_esito=OK, want_in="Camera spenta"),
    case("camera, Hue non risponde", G, "POST", "/camera", ok_tok, hue="fail", want_status=502, want_esito=ERR, want_in="Hue non rispondono"),
    case("ora (prova collegamento)", G, "GET", "/ora", ok_tok, want_status=200, want_esito=OK, want_in="Hub collegato"),
    case("token sbagliato", G, "POST", "/camera", "hl_sbagliato", want_status=401, want_esito=ERR, want_in="Token mancante o sbagliato"),
    case("token mancante", G, "POST", "/camera", None, want_status=401, want_esito=ERR, want_in="Token mancante"),
    case("IP non permesso (localhost, token giusto)", B, "POST", "/spegni-tutto", ok_tok, want_status=403, want_esito=ERR, want_in="indirizzo non permesso"),
    case("IP non permesso (localhost, senza token)", B, "GET", "/ora", None, want_status=403, want_esito=ERR, want_in="indirizzo non permesso"),
    case("IP ammesso, senza token -> 401", G, "GET", "/ora", None, want_status=401, want_esito=ERR, want_in="Token mancante"),
    case("metodo sbagliato (GET su /camera)", G, "GET", "/camera", ok_tok, want_status=405, want_esito=ERR, want_in="405"),
]
# /salute: nessun filtro IP e nessun token (anche da localhost)
st_, body_, _, _ = app_request(B, "GET", "/salute", None)
ok_ = st_ == 200 and json.loads(body_).get("ok") is True
print("%s %-38s HTTP %s" % ("PASS" if ok_ else "FAIL", "/salute da localhost (senza filtro)", st_)); res.append(ok_)
# 17 dic 2026: /camera (volume su) accende con camera_on_state di config.json (85%, 5600 K), poi spegne
FakeHue.last_on_state = None
c1 = case("camera accende con camera_on_state", G, "POST", "/camera", ok_tok, want_status=200, want_esito=OK, want_in="Camera accesa")
ok_ = c1 and FakeHue.last_on_state == {"on": True, "bri": 216, "ct": 179}
print("%s %-38s %s" % ("PASS" if ok_ else "FAIL", "camera_on_state passato al bridge", FakeHue.last_on_state)); res.append(ok_)
res.append(case("camera rispegne", G, "POST", "/camera", ok_tok, want_status=200, want_esito=OK, want_in="Camera spenta"))
# 10 tentativi sbagliati in un minuto -> 429 (blocco del hub)
for _ in range(8): app_request(G, "GET", "/ora", "hl_x")
res.append(case("troppi tentativi (429)", G, "GET", "/ora", "hl_x", want_status=429, want_esito=ERR, want_in="Troppi tentativi"))
# hub spento: porta chiusa
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
res.append(case("hub non raggiungibile", "http://127.0.0.1:%d" % port, "GET", "/ora", ok_tok, want_status=0, want_esito=ERR, want_in="non raggiungibile"))
# iOS blocca per ATS (errore -1022, visto sul telefono con la 1.0.2): messaggio chiaro, non "hub spento"
r = interpret("/ora", 0, b"", -1022); t = r["titolo"] + " | " + r["dettaglio"]
okk = r["esito"] == ERR and "ATS" in t; print("%s %-38s esito=%d  %s" % ("PASS" if okk else "FAIL", "errore ATS -1022", r["esito"], t.replace("\n", " / ")))
res.append(okk)
print("\n%d/%d prove superate" % (sum(res), len(res)))
sys.exit(0 if all(res) else 1)
