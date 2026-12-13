"""Server HTTP del hub luci. Solo libreria standard (+ tinytuya se Tuya e' attivo in modo locale)."""
import ipaddress
import json
import signal
import socket
import sys
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse
from zoneinfo import ZoneInfo

from . import __version__, auth, config, radio
from .alba import Mattino
from .buongiorno import Buongiorno
from .hue import Hue, HueError
from .presenza import Presenza
from .tuya import Tuya, TuyaError

IP_FREEBIND = 15            # linux: permette il bind anche se l'IP non c'e' ancora (hotspot/tailscale)
MAX_BODY = 4096
SVEGLIA_PATHS = {"/ora", "/spegni-tutto", "/spegni-camera", "/camera", "/sveglie", "/sveglia/stop", "/luce-soffusa",
                 "/buongiorno", "/buongiorno.wav", "/radio"}
RADIO_PREFIX = "/radio/"
FAIL_WINDOW, FAIL_MAX = 60, 10


def parse_content_length(raw):
    """Interpreta Content-Length: mancante/vuoto = 0; negativo o non numerico = 400."""
    if raw is None or raw == "":
        return 0
    try:
        n = int(raw)
    except (ValueError, TypeError) as e:
        raise HueError("Content-Length non valido", 400) from e
    if n < 0:
        raise HueError("Content-Length non valido", 400)
    return n


class State:
    def __init__(self, cfg):
        self.cfg = cfg
        self.hue = Hue(cfg)
        self.tuya = Tuya(cfg)
        self.nets = [ipaddress.ip_network(n) for n in cfg["allowed_nets"]]
        self.tz = ZoneInfo(cfg["timezone"])
        self.fails = {}
        self.lock = threading.Lock()
        self.buongiorno = Buongiorno(cfg, self.tz)
        self.mattino = Mattino(self.hue, self.buongiorno, cfg)
        # 0.3.7: il hub nota quando l'iPhone smette di chiamarlo (solo log + stato, nessuna notifica)
        self.presenza = Presenza(cfg, piano=self._sveglie_future)

    def _sveglie_future(self):
        now = time.time()
        return len([t for t in self.mattino.stato()["sveglie"] if t > now])

    def ip_ok(self, ip):
        a = ipaddress.ip_address(ip)
        return any(a in n for n in self.nets)

    def banned(self, ip):
        now = time.time()
        with self.lock:
            lst = [t for t in self.fails.get(ip, []) if now - t < FAIL_WINDOW]
            self.fails[ip] = lst
            return len(lst) >= FAIL_MAX

    def fail(self, ip):
        with self.lock:
            self.fails.setdefault(ip, []).append(time.time())


class Handler(BaseHTTPRequestHandler):
    server_version = "hub-luci"
    sys_version = ""
    protocol_version = "HTTP/1.0"

    # -- utilita' -----------------------------------------------------
    @property
    def st(self):
        return self.server.state

    def log_message(self, fmt, *a):           # silenzia il log standard
        pass

    def _presenza(self, who=None):
        # 0.3.7: segnata PRIMA di rispondere (anche 401/403: l'iPhone e' comunque in rete)
        try:
            self.st.presenza.vista(self.client_address[0], who)
        except Exception:                            # noqa: BLE001  la presenza non deve mai rompere una risposta
            pass

    def _audit(self, who, code):
        print(json.dumps({"t": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "ip": self.client_address[0],
                          "client": who, "m": self.command, "p": self.path.split("?")[0],
                          "code": code}), flush=True)

    def _send(self, code, obj, who="-"):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)
        self._audit(who, code)

    def _body(self):
        n = parse_content_length(self.headers.get("Content-Length"))
        if n > MAX_BODY:
            raise HueError("corpo troppo grande", 413)
        if n == 0:
            return {}
        try:
            d = json.loads(self.rfile.read(n).decode())
        except ValueError:
            raise HueError("JSON non valido", 400)
        if not isinstance(d, dict):
            raise HueError("il corpo deve essere un oggetto JSON", 400)
        return d

    def _token(self):
        h = self.headers.get("Authorization", "")
        if h.lower().startswith("bearer "):
            return h[7:].strip()
        return self.headers.get("X-Hub-Token", "").strip()

    # -- dispatch -------------------------------------------------------
    def do_GET(self):
        self._handle()

    do_POST = do_PUT = do_GET

    def _handle(self):
        ip = self.client_address[0]
        who = "-"
        self._presenza()
        try:
            u = urlparse(self.path)
            path = unquote(u.path).rstrip("/") or "/"
            if path == "/salute":
                return self._send(200, {"ok": True, "versione": __version__})
            if not self.st.ip_ok(ip):
                return self._send(403, {"errore": "rete non consentita"})
            if self.st.banned(ip):
                return self._send(429, {"errore": "troppi tentativi, riprova tra un minuto"})
            rec = auth.lookup(self._token())
            if not rec:
                self.st.fail(ip)
                return self._send(401, {"errore": "token mancante o non valido"})
            who = rec["name"]
            self._presenza(who)
            if rec["scope"] == "sveglia" and path not in SVEGLIA_PATHS and not path.startswith(RADIO_PREFIX):
                return self._send(403, {"errore": "il token non ha questo permesso"}, who)
            if path.startswith(RADIO_PREFIX) and self.command == "GET":
                return self._radio(path[len(RADIO_PREFIX):], who)
            if path == "/buongiorno.wav" and self.command == "GET":
                return self._wav(who)
            code, out = self._route(self.command, path, parse_qs(u.query))
            self._send(code, out, who)
        except (HueError, TuyaError) as e:
            self._send(e.status, {"errore": str(e)}, who)
        except Exception as e:                       # noqa: BLE001
            self._send(500, {"errore": "errore interno: %s" % type(e).__name__}, who)

    # -- rotte ------------------------------------------------------------
    def _route(self, m, p, q):
        st = self.st
        if p == "/ora":
            if m != "GET":
                raise HueError("usa GET", 405)
            now = datetime.now(st.tz)
            giorni = ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"]
            return 200, {"ora": now.strftime("%H:%M"), "secondi": now.second,
                         "data": now.strftime("%Y-%m-%d"), "giorno": giorni[now.weekday()],
                         "iso": now.isoformat(timespec="seconds"), "epoch": int(now.timestamp()),
                         "fuso": st.cfg["timezone"]}
        if p == "/spegni-tutto":
            if m != "POST":
                raise HueError("usa POST", 405)
            st.mattino.dimentica_soffusa()
            return self._spegni_tutto()
        if p == "/spegni-camera":            # solo le Hue della camera: niente altri gruppi, niente Tuya (Scrivania)
            if m != "POST":
                raise HueError("usa POST", 405)
            st.mattino.dimentica_soffusa()
            return 200, st.hue.group_off("camera")
        if p == "/camera":
            if m != "POST":
                raise HueError("usa POST", 405)
            st.mattino.dimentica_soffusa()
            return 200, st.hue.toggle_group("camera", st.cfg.get("camera_on_state"))
        if p == "/sveglie":
            if m == "GET":
                return 200, st.mattino.stato()
            if m != "POST":
                raise HueError("usa POST", 405)
            try:
                return 200, st.mattino.imposta(self._body())
            except ValueError as e:
                raise HueError(str(e), 400)
        if p == "/sveglia/stop":
            if m != "POST":
                raise HueError("usa POST", 405)
            return 200, st.mattino.stop()
        if p == "/luce-soffusa":
            if m != "POST":
                raise HueError("usa POST", 405)
            gs = st.cfg.get("soffusa", {}).get("gruppo", "camera")
            stato_s = st.hue.build_state(st.cfg.get("soffusa_stato", {"brightness": 8, "kelvin": 2200}))
            res = st.hue.toggle_group(gs, stato_s)
            if str(res.get("group")) == str(st.hue.resolve_group(st.mattino.gruppo)):   # 0.3.6: l'alba sa che e' la soffusa
                st.mattino.segna_soffusa(bool(res.get("on")), stato_s)
            return 200, res
        if p == "/buongiorno":
            if m != "GET":
                raise HueError("usa GET", 405)
            return 200, st.buongiorno.stato()
        if p == "/radio":
            if m != "GET":
                raise HueError("usa GET", 405)
            return 200, {"stazioni": radio.elenco()}
        if p == "/api/v1/stato":
            return 200, self._stato()
        parts = p.split("/")           # ['', 'api', 'v1', ...]
        if len(parts) >= 4 and parts[1:3] == ["api", "v1"]:
            return self._api(m, parts[3:], q)
        raise HueError("percorso sconosciuto", 404)

    # -- risposte binarie ----------------------------------------------
    def _wav(self, who):
        data = self.st.buongiorno.wav()
        if data is None:
            return self._send(404, {"errore": "buongiorno non pronto"}, who)
        self.send_response(200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)
        self._audit(who, 200)

    def _radio(self, sid, who):
        if sid not in radio.STAZIONI:
            return self._send(404, {"errore": "stazione sconosciuta"}, who)
        posto = radio.prendi(who)                   # 0.3.5: cambio stazione = il proprio flusso piu' vecchio lascia il posto
        if posto is None:
            return self._send(429, {"errore": "troppi ascolti insieme"}, who)
        try:
            try:
                up, ctype = radio.apri(sid)
            except OSError as e:
                return self._send(502, {"errore": "radio non raggiungibile: %s" % type(e).__name__}, who)
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self._audit(who, 200)
            self.connection.settimeout(30)          # telefono sparito senza chiudere: si libera entro 30 s
            with up:                                # uscendo si chiude subito anche la connessione verso la radio
                while not posto.stop.is_set():
                    chunk = up.read(8192)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass                                    # il telefono ha chiuso (timer finito, cambio stazione): normale
        finally:
            radio.libera(posto)

    def _spegni_tutto(self):
        st, res, ok = self.st, {}, True
        try:
            res["hue"] = st.hue.all_off()
        except HueError as e:
            res["hue"] = {"ok": False, "errore": str(e)}
            ok = False
        if st.tuya.enabled():
            try:
                res["tuya"] = st.tuya.set(False)
            except TuyaError as e:
                res["tuya"] = {"ok": False, "errore": str(e)}
                ok = False
            except Exception as e:                   # noqa: BLE001  Hue e' gia' spento: riporta e basta
                res["tuya"] = {"ok": False, "errore": "errore interno Tuya: %s" % type(e).__name__}
                ok = False
        else:
            res["tuya"] = {"ok": None, "nota": "disattivato"}
        res["ok"] = ok
        return (200 if ok else 502), res

    def _stato(self):
        st = self.st
        out = {"versione": __version__, "hue": {"abbinato": st.hue.configured()},
               "tuya": {"attivo": st.tuya.enabled(), "modo": st.tuya.mode()},
               "iphone": st.presenza.stato()}
        if st.hue.configured():
            try:
                out["hue"]["gruppi"] = st.hue.groups()
            except HueError as e:
                out["hue"]["errore"] = str(e)
        if st.tuya.enabled():
            try:
                out["tuya"].update(st.tuya.status())
            except TuyaError as e:
                out["tuya"]["errore"] = str(e)
        return out

    def _api(self, m, parts, q):
        st = self.st
        if parts[0] == "hue":
            r = parts[1:]
            if m in ("PUT", "POST"):
                st.mattino.dimentica_soffusa()          # un comando Hue qualsiasi: le luci non sono piu' "solo soffusa"
            if r == ["lights"] and m == "GET":
                return 200, {"luci": st.hue.lights()}
            if r == ["groups"] and m == "GET":
                return 200, {"gruppi": st.hue.groups()}
            if r == ["scenes"] and m == "GET":
                return 200, {"scene": st.hue.scenes((q.get("group") or [None])[0])}
            if len(r) == 3 and r[0] == "lights" and r[2] == "state" and m in ("PUT", "POST"):
                return 200, st.hue.set_light(r[1], self._body())
            if len(r) == 2 and r[0] == "groups" and m == "GET":
                return 200, st.hue.group(r[1])
            if len(r) == 3 and r[0] == "groups" and m in ("PUT", "POST"):
                if r[2] == "state":
                    return 200, st.hue.set_group(r[1], self._body())
                if r[2] == "toggle":
                    return 200, st.hue.toggle_group(r[1])
                if r[2] == "scene":
                    b = self._body()
                    if "scene" not in b:
                        raise HueError('manca "scene"', 400)
                    return 200, st.hue.recall_scene(r[1], b["scene"])
        if parts[0] == "tuya":
            r = parts[1:]
            if not st.tuya.enabled():
                raise TuyaError("Tuya disattivato", 503)
            if r == [] and m == "GET":
                return 200, st.tuya.status()
            if r == ["state"] and m in ("PUT", "POST"):
                b = self._body()
                if "on" not in b or not isinstance(b["on"], bool):
                    raise HueError('serve {"on": true|false}', 400)
                return 200, st.tuya.set(b["on"])
            if r == ["toggle"] and m in ("PUT", "POST"):
                return 200, st.tuya.toggle()
        raise HueError("percorso o metodo sconosciuto", 404)


class FreeBindServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 16

    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IP, IP_FREEBIND, 1)
        super().server_bind()


def serve():
    cfg = config.load_config()
    state = State(cfg)
    servers = []
    for a in cfg["bind"]:
        s = FreeBindServer((a, cfg["port"]), Handler)
        s.state = state
        servers.append(s)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        print("in ascolto su %s:%d" % (a, cfg["port"]), flush=True)
    state.mattino.start()
    state.presenza.start()
    stop = threading.Event()
    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *_: stop.set())
    stop.wait()
    for s in servers:
        s.shutdown()
    sys.exit(0)
