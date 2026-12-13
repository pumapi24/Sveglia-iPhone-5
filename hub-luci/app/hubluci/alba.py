"""Alba simulata + preparazione del buongiorno (thread unico "Mattino").

L'app Sveglia manda le prossime suonerie (POST /sveglie). Qui, senza bisogno del telefono:
- da `alba_min` minuti prima di ogni suoneria il gruppo Hue (default "camera") si accende al 5% e sale in modo
  LINEARE fino al 100% all'ora della sveglia, con bianco caldo (2000 K -> 2700 K), un passo al minuto
  (transizione morbida di 60 s tra un passo e l'altro). Dalla 0.3.6: prima partiva da 0,4% con curva f*f
  e i primi 10 minuti restavano sotto il 10% (sembrava accendersi tutta nell'ultimo minuto);
- parte SOLO se le luci sono spente. Se le hai accese tu, non le tocca;
- se durante la salita le spegni tu (interruttore, app Hue), la salita si ferma e non riparte per quella sveglia;
- se la sveglia viene tolta/spenta mentre la luce sale (a piu' di 2 minuti dall'ora): salita annullata e luci spente (solo se le aveva accese l'alba).
  Se sparisce dal piano negli ultimi 2 minuti NON e' una cancellazione: l'app la toglie dal piano proprio quando suona,
  quindi la salita continua fino alla piena luce (errore del 5 dic 2026: le luci si spegnevano allo squillo);
- Stop: piena luce subito (sei sveglio);
- Posticipa: la luce scende al 20% e risale fino al 100% per la nuova ora (le luci "sono ancora dell'alba");
- ~10 minuti prima di ogni suoneria prepara il buongiorno parlato (il TTS impiega 1-3 minuti);
- 0.3.6, luce soffusa: se la Camera e' accesa SOLO per /luce-soffusa (il hub ricorda di averla accesa lui E lo stato
  attuale delle luci corrisponde ancora: luminosita' non oltre quella soffusa, bianco con la stessa temperatura),
  l'alba parte lo stesso e sale da max(5%, livello soffusa) al 100%. Accese in altro modo: saltata come prima;
- 0.3.6, notte: alle 02:00 (ora di Europe/Zurich, finestra 02:00-02:10) se nel piano c'e' una sveglia tra le 02:00 e
  le 12:00 di quel giorno, spegne SOLO il gruppo Hue della camera (mai Tuya/Scrivania, mai spegni-tutto),
  una volta per notte; non fa nulla se un'alba e' in corso o se le luci sono gia' spente.
Il piano vive in memoria: se il hub riparte, l'app lo rimanda entro 10 minuti (e a ogni modifica).
"""
import datetime as _dt
import json
import threading
import time
from zoneinfo import ZoneInfo

from .hue import HueError

MAX_SVEGLIE = 8
PASSO_S = 60
DA_INIZIO = 5.0           # % di partenza dell'alba (0.3.6; prima 0,4%)
SNOOZE_DA = 20            # % di partenza dopo Posticipa
PROPRIETA_S = 45 * 60     # per quanto tempo dopo la fine dell'alba le luci "sono dell'alba"
PREPARA_PRIMA_S = 10 * 60
NOTTE_ORA = 2             # 0.3.6: spegnimento notturno della camera alle 02:00 locali...
NOTTE_FINESTRA_S = 600    # ...se il hub gira tra le 02:00 e le 02:10 (dopo un riavvio piu' tardi: niente, guardia contro i doppioni)
MATTINO_FINO_ORA = 12     # ...solo se c'e' una sveglia tra le 02:00 (compresa) e le 12:00 (esclusa) di quel giorno
SOFFUSA_VALIDA_S = 18 * 3600   # la luce soffusa accesa dal hub vale come "soffusa" al massimo per 18 h
SOFFUSA_TOLL_BRI = 3           # tolleranza di arrotondamento del bridge (bri 1..254)
SOFFUSA_TOLL_CT = 15           # tolleranza in mired sulla temperatura del bianco
IN_SUONO_S = 120          # una sveglia che sparisce dal piano negli ultimi 2 minuti sta SUONANDO (l'app la toglie quando parte), non e' stata cancellata


def curva(f):
    """0..1 -> 0..1, lineare (0.3.6): la luce cresce della stessa quantita' ogni minuto.
    (Fino alla 0.3.5 era f*f: a meta' alba solo il 25%, poi quasi tutto negli ultimi minuti.)"""
    return max(0.0, min(1.0, f))


class Mattino:
    def __init__(self, hue, buongiorno, cfg, log=print, clock=time.time):
        a = cfg.get("alba", {})
        self.hue = hue
        self.bg = buongiorno
        self.gruppo = a.get("gruppo", "camera")
        self.k0, self.k1 = int(a.get("kelvin_inizio", 2000)), int(a.get("kelvin_fine", 2700))
        self.tz = ZoneInfo(cfg.get("timezone", "Europe/Zurich"))     # orario della notte: fuso esplicito, non quello del container
        self.log = log
        self.clock = clock
        self.lock = threading.RLock()
        self.piano = {"sveglie": [], "alba_min": 30, "buongiorno": True, "ricevuto": None, "durate": {}, "orari": {}}
        self.rampa = None          # {"per", "inizio", "fine", "da", "ultimo_passo", "passi"}
        self.fatte = set()         # suonerie gia' gestite (alba fatta, saltata o fermata)
        self.preparate = set()
        self.proprieta_fino = 0    # fino a quando le luci accese sono "dell'alba"
        self.soffusa = None        # {"t", "bri", "ct"}: luce soffusa accesa dal hub (0.3.6)
        self.notti = set()         # date (locali) in cui il controllo delle 02:00 e' gia' stato fatto
        self._stop = threading.Event()

    def _ev(self, **kw):
        kw["t"] = time.strftime("%Y-%m-%dT%H:%M:%S")
        kw["evento"] = kw.pop("pre", "alba") + "." + kw.pop("e")
        self.log(json.dumps(kw, ensure_ascii=False))

    # ---- API dal server ---------------------------------------------
    def imposta(self, body):
        sv = body.get("sveglie", [])
        if not isinstance(sv, list) or len(sv) > MAX_SVEGLIE * 4:
            raise ValueError("sveglie: serve un elenco di orari (epoch)")
        now = self.clock()
        am = body.get("alba_min", 30)
        if isinstance(am, bool) or not isinstance(am, (int, float)) or not 0 <= am <= 60:
            raise ValueError("alba_min tra 0 e 60")
        durate, orari = {}, {}
        for x in sv:                       # un orario (epoch) oppure {"t": epoch, "alba": minuti} (sveglia di prova)
            if isinstance(x, dict):
                t, a = x.get("t"), x.get("alba", am)
            else:
                t, a = x, am
            if isinstance(t, bool) or not isinstance(t, (int, float)) or isinstance(a, bool) or not isinstance(a, (int, float)):
                continue
            if not (now - 600 < t < now + 8 * 86400) or not 0 <= a <= 60:
                continue
            durate[int(t)] = int(a)
            if isinstance(x, dict):                                  # ora della sveglia originale (per il Posticipo)
                h, m = x.get("h"), x.get("m")
                if all(isinstance(v, int) and not isinstance(v, bool) for v in (h, m)) and 0 <= h <= 23 and 0 <= m <= 59:
                    orari[int(t)] = (h, m)
        tt = sorted(durate)[:MAX_SVEGLIE]
        bg = bool(body.get("buongiorno", True))
        with self.lock:
            self.piano = {"sveglie": tt, "alba_min": int(am), "buongiorno": bg, "ricevuto": now,
                          "durate": {t: durate[t] for t in tt}, "orari": {t: orari[t] for t in tt if t in orari}}
            r = self.rampa
            if r and r["per"] not in tt:
                if now < r["per"] - IN_SUONO_S:
                    self._annulla("sveglia tolta")
                else:
                    self._ev(e="sveglia_in_corso", per=r["per"], nota="tolta dal piano a ridosso dell'ora: sta suonando, la salita continua")
        self.passo()
        return self.stato()

    def segna_soffusa(self, accesa, stato=None):
        """Dal server dopo /luce-soffusa: accesa -> ricorda livello e temperatura; spenta -> dimentica."""
        with self.lock:
            if accesa and isinstance(stato, dict) and isinstance(stato.get("bri"), int) and not isinstance(stato.get("bri"), bool):
                ct = stato.get("ct")
                self.soffusa = {"t": self.clock(), "bri": int(stato["bri"]),
                                "ct": int(ct) if isinstance(ct, int) and not isinstance(ct, bool) else None}
            else:
                self.soffusa = None

    def dimentica_soffusa(self):
        """Ogni altro comando del hub sulle luci (camera, spegni-camera, spegni-tutto, API Hue): non e' piu' la soffusa."""
        with self.lock:
            self.soffusa = None

    def stop(self, per=None):
        """Sveglia fermata con Stop: piena luce subito, se le luci sono dell'alba."""
        with self.lock:
            nostra = self.rampa is not None or self.clock() < self.proprieta_fino
            self.rampa = None
            self.proprieta_fino = 0
        if nostra:
            try:
                self.hue.set_group(self.gruppo, {"on": True, "bri": 254, "ct": self._mired(self.k1), "transitiontime": 20})
                self._ev(e="stop", luce="piena")
            except HueError as e:
                self._ev(e="errore", dove="stop", errore=str(e))
        return {"ok": True, "luce": "piena" if nostra else "invariata"}

    def stato(self):
        with self.lock:
            r = self.rampa
            return {"sveglie": self.piano["sveglie"], "alba_min": self.piano["alba_min"],
                    "buongiorno": self.piano["buongiorno"],
                    "alba": None if not r else {"per": r["per"], "inizio": int(r["inizio"]), "da": r["da"],
                                                 "percento": self._percento(r, self.clock())}}

    # ---- logica -------------------------------------------------------
    @staticmethod
    def _mired(k):
        return max(153, min(500, round(1_000_000 / k)))

    @staticmethod
    def _bri(pct):
        return max(1, min(254, round(pct * 254 / 100)))

    def _percento(self, r, now):
        span = max(1.0, r["fine"] - r["inizio"])
        f = (now - r["inizio"]) / span
        return round(r["da"] + (100 - r["da"]) * curva(f), 1)

    def _annulla(self, motivo):
        r = self.rampa
        self.rampa = None
        self.proprieta_fino = 0
        if r:
            self.fatte.add(r["per"])
            try:
                self.hue.set_group(self.gruppo, {"on": False, "transitiontime": 30})
            except HueError as e:
                self._ev(e="errore", dove="annulla", errore=str(e))
            self._ev(e="annullata", motivo=motivo, per=r["per"])

    def _acceso(self):
        g = self.hue.group(self.gruppo)
        return bool(g.get("state", {}).get("any_on"))

    def _livello_soffusa(self):
        """% attuale se la camera e' accesa SOLO come luce soffusa (memoria del hub + stato che corrisponde), altrimenti None."""
        s = self.soffusa
        if not s or self.clock() - s["t"] > SOFFUSA_VALIDA_S:
            return None
        g = self.hue.group(self.gruppo)
        luci = self.hue.call("GET", "/lights") or {}
        viste = []
        for i in g.get("lights", []):
            st = (luci.get(str(i)) or {}).get("state", {})
            if not st.get("on") or st.get("reachable") is False:
                continue
            bri = st.get("bri")
            if not isinstance(bri, int) or bri > s["bri"] + SOFFUSA_TOLL_BRI:
                return None                                   # piu' luminosa della soffusa: accesa in altro modo
            cm = st.get("colormode")
            if cm in ("xy", "hs"):
                return None                                   # un colore: accesa in altro modo
            if cm == "ct" and s["ct"] is not None and abs(int(st.get("ct") or 0) - s["ct"]) > SOFFUSA_TOLL_CT:
                return None
            viste.append(bri)
        if not viste:
            return None
        return max(viste) * 100 / 254

    def _notte(self, now):
        """Alle 02:00 locali, una volta per notte: spegne SOLO la camera se c'e' una sveglia tra le 02:00 e le 12:00."""
        d = _dt.datetime.fromtimestamp(now, self.tz).date()
        t02 = _dt.datetime(d.year, d.month, d.day, NOTTE_ORA, tzinfo=self.tz).timestamp()
        if not (t02 <= now < t02 + NOTTE_FINESTRA_S) or d in self.notti:
            return
        self.notti = {x for x in self.notti if (d - x).days < 3} | {d}
        t12 = _dt.datetime(d.year, d.month, d.day, MATTINO_FINO_ORA, tzinfo=self.tz).timestamp()
        sv = [t for t in self.piano["sveglie"] if t02 <= t < t12]
        if not sv:
            self._ev(pre="notte", e="saltata", motivo="piano vuoto" if not self.piano["sveglie"] else "nessuna sveglia tra le 02:00 e le 12:00")
            return
        if self.rampa:
            self._ev(pre="notte", e="saltata", motivo="alba in corso", per=sv[0])
            return
        try:
            if not self._acceso():
                self._ev(pre="notte", e="saltata", motivo="luci della camera gia' spente", per=sv[0])
                return
            out = self.hue.group_off(self.gruppo)             # solo quel gruppo; group_off rifiuta il gruppo 0
            self.soffusa = None
            self.proprieta_fino = 0
            self._ev(pre="notte", e="spente", gruppo=out.get("group"), per=sv[0])
        except HueError as e:
            self._ev(pre="notte", e="errore", errore=str(e))

    def _invia(self, r, now, durata):
        pct = self._percento(r, now + durata)        # dove si arriva alla fine di questa transizione
        f = max(0.0, min(1.0, (now + durata - r["inizio"]) / max(1.0, r["fine"] - r["inizio"])))
        k = self.k0 + (self.k1 - self.k0) * f
        st = {"on": True, "bri": self._bri(pct), "ct": self._mired(k), "transitiontime": max(1, int(durata * 10))}
        self.hue.set_group(self.gruppo, st)
        r["ultimo_passo"] = now
        r["passi"] += 1

    def passo(self):
        """Un giro di controllo (ogni ~10 s dal thread; anche dopo ogni POST /sveglie)."""
        now = self.clock()
        with self.lock:
            if not self.hue.configured():
                return
            p = self.piano
            try:
                r = self.rampa
                if r:
                    if now >= r["fine"]:
                        self.hue.set_group(self.gruppo, {"on": True, "bri": 254, "ct": self._mired(self.k1), "transitiontime": 50})
                        self.rampa = None
                        self.fatte.add(r["per"])
                        self.proprieta_fino = now + PROPRIETA_S
                        self._ev(e="finita", per=r["per"], passi=r["passi"])
                    elif now - r["ultimo_passo"] >= PASSO_S - 1:
                        if r["passi"] > 0 and not self._acceso():           # spente a mano: ci si ferma
                            self.rampa = None
                            self.fatte.add(r["per"])
                            self.proprieta_fino = 0
                            self._ev(e="fermata", motivo="luci spente a mano", per=r["per"])
                        else:
                            self._invia(r, now, min(PASSO_S, r["fine"] - now))
                else:
                    for t in p["sveglie"]:
                        W = p["durate"].get(t, p["alba_min"]) * 60
                        if t in self.fatte or W <= 0:
                            continue
                        if t - W <= now < t - 20:
                            acceso = self._acceso()
                            if not acceso:
                                self.soffusa = None
                                self.rampa = {"per": t, "inizio": now, "fine": float(t), "da": DA_INIZIO, "ultimo_passo": 0, "passi": 0}
                                self.hue.set_group(self.gruppo, {"on": True, "bri": self._bri(DA_INIZIO), "ct": self._mired(self.k0),
                                                                 "transitiontime": 10})
                                self.rampa["ultimo_passo"] = now - PASSO_S + 3    # primo passo vero tra ~3 s
                                self._ev(e="partita", per=t, minuti=round((t - now) / 60, 1), da=DA_INIZIO)
                            elif now < self.proprieta_fino:                        # dopo Posticipa
                                self.rampa = {"per": t, "inizio": now, "fine": float(t), "da": SNOOZE_DA, "ultimo_passo": 0, "passi": 0}
                                self.hue.set_group(self.gruppo, {"on": True, "bri": self._bri(SNOOZE_DA), "ct": self._mired(self.k0),
                                                                 "transitiontime": 30})
                                self.rampa["ultimo_passo"] = now - PASSO_S + 5
                                self._ev(e="posticipo", per=t, minuti=round((t - now) / 60, 1))
                            else:
                                liv = self._livello_soffusa()
                                if liv is not None:                                    # 0.3.6: solo luce soffusa -> l'alba la prende
                                    da = round(max(DA_INIZIO, min(100.0, liv)), 1)
                                    self.soffusa = None
                                    self.rampa = {"per": t, "inizio": now, "fine": float(t), "da": da, "ultimo_passo": 0, "passi": 0}
                                    self.hue.set_group(self.gruppo, {"on": True, "bri": self._bri(da), "ct": self._mired(self.k0),
                                                                     "transitiontime": 10})
                                    self.rampa["ultimo_passo"] = now - PASSO_S + 3
                                    self._ev(e="partita", per=t, minuti=round((t - now) / 60, 1), da=da, da_soffusa=True)
                                else:
                                    self.fatte.add(t)
                                    self._ev(e="saltata", motivo="luci gia' accese", per=t)
                            break
                # pulizia
                self.fatte = {t for t in self.fatte if t > now - 86400}
            except HueError as e:
                self._ev(e="errore", dove="passo", errore=str(e))
            try:
                self._notte(now)
            except HueError as e:
                self._ev(pre="notte", e="errore", errore=str(e))
            # buongiorno: prepararlo prima della suoneria
            if self.bg is not None and p["buongiorno"]:
                for t in p["sveglie"]:
                    if t not in self.preparate and t - PREPARA_PRIMA_S <= now < t + 60:
                        if self.bg.prepara(t, p.get("orari", {}).get(t)):
                            self.preparate.add(t)
                            self._ev(e="buongiorno_preparo", per=t)
                        break
                self.preparate = {t for t in self.preparate if t > now - 86400}

    def run(self):
        while not self._stop.wait(10):
            try:
                self.passo()
            except Exception as e:                      # noqa: BLE001
                self._ev(e="errore", dove="thread", errore=type(e).__name__)

    def start(self):
        threading.Thread(target=self.run, daemon=True, name="mattino").start()
        return self
