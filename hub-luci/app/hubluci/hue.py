"""Client Philips Hue API v1 (bridge BSB002), solo libreria standard."""
import json
import ssl
import time
import urllib.error
import urllib.request

from . import colors, config

# chiavi v1 accettate (whitelist) per luci (state) e gruppi (action)
RAW_KEYS = {"on", "bri", "hue", "sat", "xy", "ct", "alert", "effect",
            "transitiontime", "bri_inc", "ct_inc", "hue_inc", "sat_inc"}


class HueError(Exception):
    def __init__(self, msg, status=502):
        super().__init__(msg)
        self.status = status


class Hue:
    def __init__(self, cfg):
        self.bridge = cfg["hue"]["bridge"]
        self.scheme_pref = cfg["hue"].get("scheme", "auto")
        self.timeout = float(cfg["hue"].get("timeout", 4.0))
        self.aliases = {k.lower(): str(v) for k, v in cfg.get("groups", {}).items()}
        self._scheme = None if self.scheme_pref == "auto" else self.scheme_pref
        self._ctx = ssl.create_default_context()
        self._ctx.check_hostname = False          # il bridge ha cert autofirmato, rete locale
        self._ctx.verify_mode = ssl.CERT_NONE

    # ---- credenziali -------------------------------------------------
    def _user(self):
        d = config.load_json(config.path("secrets", "hue.json"))
        if not d or not d.get("username"):
            raise HueError("Hue non abbinato: serve il pairing (vedi README)", 503)
        return d["username"]

    def configured(self):
        d = config.load_json(config.path("secrets", "hue.json"))
        return bool(d and d.get("username"))

    # ---- trasporto ---------------------------------------------------
    def _raw(self, scheme, method, path, body):
        url = "%s://%s%s" % (scheme, self.bridge, path)
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(url, data=data, method=method,
                                     headers={"Content-Type": "application/json"})
        ctx = self._ctx if scheme == "https" else None
        with urllib.request.urlopen(req, timeout=self.timeout, context=ctx) as r:
            return json.loads(r.read().decode())

    def call(self, method, path, body=None, user=True):
        full = "/api" + (("/" + self._user()) if user else "") + path
        schemes = [self._scheme] if self._scheme else ["http", "https"]
        last = None
        for s in schemes:
            try:
                out = self._raw(s, method, full, body)
                self._scheme = s
                break
            except (urllib.error.URLError, OSError, ValueError) as e:
                last = e
        else:
            raise HueError("bridge Hue non raggiungibile: %s" % last)
        errs = [x["error"] for x in out if isinstance(x, dict) and "error" in x] \
            if isinstance(out, list) else []
        if errs:
            e = errs[0]
            code = 401 if e.get("type") == 1 else 502
            raise HueError("errore Hue %s: %s" % (e.get("type"), e.get("description")), code)
        return out

    # ---- pairing -----------------------------------------------------
    def pair(self, name="hub-luci#[HOST_HUB]", wait=90, log=print):
        """Aspetta che [NOME] prema il tasto del bridge; salva la credenziale."""
        end = time.time() + wait
        while time.time() < end:
            try:
                for scheme in ([self._scheme] if self._scheme else ["http", "https"]):
                    try:
                        out = self._raw(scheme, "POST", "/api", {"devicetype": name})
                        break
                    except (urllib.error.URLError, OSError):
                        out = None
                if out is None:
                    raise HueError("bridge non raggiungibile")
                item = out[0]
                if "success" in item:
                    return item["success"]["username"]
                if item.get("error", {}).get("type") == 101:
                    log("... premi il tasto grande del bridge (ancora %ds)" % int(end - time.time()))
                else:
                    raise HueError("pairing: %s" % item.get("error"))
            except HueError:
                raise
            time.sleep(2)
        raise HueError("tempo scaduto: tasto del bridge non premuto", 408)

    # ---- lettura -----------------------------------------------------
    def lights(self):
        out = []
        for lid, l in self.call("GET", "/lights").items():
            s = l.get("state", {})
            out.append({"id": lid, "name": l.get("name"), "type": l.get("type"),
                        "on": s.get("on"), "reachable": s.get("reachable"),
                        "brightness": _pct(s.get("bri")), "colormode": s.get("colormode"),
                        "xy": s.get("xy"), "ct": s.get("ct"), "hue": s.get("hue"), "sat": s.get("sat")})
        return sorted(out, key=lambda x: int(x["id"]))

    def groups(self):
        out = []
        for gid, g in self.call("GET", "/groups").items():
            st = g.get("state", {})
            a = g.get("action", {})
            out.append({"id": gid, "name": g.get("name"), "type": g.get("type"),
                        "class": g.get("class"), "lights": g.get("lights"),
                        "any_on": st.get("any_on"), "all_on": st.get("all_on"),
                        "brightness": _pct(a.get("bri"))})
        return sorted(out, key=lambda x: int(x["id"]))

    def group(self, ref):
        return self.call("GET", "/groups/%s" % self.resolve_group(ref))

    def scenes(self, group=None):
        gid = self.resolve_group(group) if group is not None else None
        out = []
        for sid, s in self.call("GET", "/scenes").items():
            if gid is not None and str(s.get("group")) != gid:
                continue
            out.append({"id": sid, "name": s.get("name"), "group": s.get("group"),
                        "type": s.get("type"), "lights": s.get("lights")})
        return out

    # ---- risoluzione nomi -------------------------------------------
    def resolve_group(self, ref):
        ref = str(ref).strip()
        if ref.isdigit():
            return ref
        if ref.lower() in self.aliases:
            return self.aliases[ref.lower()]
        for g in self.groups():
            if (g["name"] or "").lower() == ref.lower():
                return g["id"]
        raise HueError("gruppo sconosciuto: %r" % ref, 404)

    def resolve_light(self, ref):
        ref = str(ref).strip()
        if ref.isdigit():
            return ref
        for l in self.lights():
            if (l["name"] or "").lower() == ref.lower():
                return l["id"]
        raise HueError("luce sconosciuta: %r" % ref, 404)

    # ---- comandi -----------------------------------------------------
    def build_state(self, req):
        """Traduce la richiesta amichevole in stato Hue v1 (con whitelist)."""
        st = {}
        for k, v in req.items():
            if k in RAW_KEYS:
                st[k] = v
        try:
            if "brightness" in req:
                b = int(req["brightness"])
                if b <= 0:
                    st["on"] = False
                else:
                    st["on"] = True
                    st["bri"] = max(1, min(254, round(b * 254 / 100)))
            if "color" in req:
                c = str(req["color"]).strip().lower()
                if c in colors.WHITES:
                    st["ct"] = colors.kelvin_to_mired(colors.WHITES[c])
                else:
                    st["xy"] = colors.hex_to_xy(c)
                st.setdefault("on", True)
            if "kelvin" in req:
                st["ct"] = colors.kelvin_to_mired(req["kelvin"])
                st.setdefault("on", True)
            if "transition" in req:                # secondi -> decimi di secondo
                st["transitiontime"] = max(0, int(float(req["transition"]) * 10))
        except (ValueError, TypeError) as e:
            raise HueError("brightness, kelvin o transition non numerici", 400) from e
        if not st:
            raise HueError("nessun comando valido nel corpo", 400)
        return st

    def set_light(self, ref, req):
        lid = self.resolve_light(ref)
        self.call("PUT", "/lights/%s/state" % lid, self.build_state(req))
        return {"id": lid, "ok": True}

    def set_group(self, ref, req):
        gid = self.resolve_group(ref)
        self.call("PUT", "/groups/%s/action" % gid, self.build_state(req))
        return {"id": gid, "ok": True}

    def recall_scene(self, ref, scene):
        gid = self.resolve_group(ref)
        sid = None
        for s in self.scenes(gid):
            if s["id"] == str(scene) or (s["name"] or "").lower() == str(scene).lower():
                sid = s["id"]
                break
        if sid is None:
            raise HueError("scena sconosciuta nel gruppo %s: %r" % (gid, scene), 404)
        self.call("PUT", "/groups/%s/action" % gid, {"scene": sid})
        return {"group": gid, "scene": sid, "ok": True}

    def all_off(self):
        self.call("PUT", "/groups/0/action", {"on": False})
        return {"ok": True}

    def group_off(self, ref):
        """Spegne SOLO quel gruppo (mai /groups/0): per «spegni la camera» senza toccare il resto."""
        gid = self.resolve_group(ref)
        if str(gid) in ("0", ""):             # guardia rigida: il gruppo 0 e' «tutte le luci», qui non si spegne mai
            raise HueError("spegni-camera: gruppo %r non ammesso (sarebbe tutte le luci)" % (gid,), 500)
        self.call("PUT", "/groups/%s/action" % gid, {"on": False})
        return {"group": gid, "on": False, "ok": True}

    def toggle_group(self, ref, on_state=None):
        gid = self.resolve_group(ref)
        g = self.call("GET", "/groups/%s" % gid)
        was_on = bool(g.get("state", {}).get("any_on"))
        if was_on:
            self.call("PUT", "/groups/%s/action" % gid, {"on": False})
        else:
            self.call("PUT", "/groups/%s/action" % gid, on_state or {"on": True})
        return {"group": gid, "name": g.get("name"), "on": not was_on, "ok": True}


def _pct(bri):
    return None if bri is None else round(int(bri) * 100 / 254)
