"""Presenza dell'iPhone (0.3.7): il hub nota quando l'iPhone smette di chiamarlo e quando torna.

L'app fa GET /ora ogni 60 s: se per piu' di `soglia_min` minuti (default 15) non arriva NESSUNA richiesta
dall'IP dell'iPhone (hotspot) ne' col suo token, il hub scrive UNA volta l'evento iphone.assente; alla prima
richiesta dopo, iphone.tornato con la durata dell'assenza. Solo log + stato: nessuna notifica, nessun comando
alle luci. Tutto in memoria: dopo un riavvio del hub si riparte da "non ancora visto" (il conto parte dall'avvio).
"""
import json
import threading
import time
from datetime import datetime
from zoneinfo import ZoneInfo

CONTROLLA_OGNI_S = 30


class Presenza:
    def __init__(self, cfg, log=print, clock=time.time, piano=None):
        p = cfg.get("presenza", {})
        self.ip = str(p.get("ip", "10.77.0.10"))
        self.token = str(p.get("token", "iphone"))
        self.tz = ZoneInfo(cfg.get("timezone", "Europe/Zurich"))
        self.log = log
        self.clock = clock
        grezzo = p.get("soglia_min", 15)
        try:                                # valore sbagliato in config.json: avviso e 15 min, mai un hub che non parte
            if isinstance(grezzo, bool):
                raise ValueError(grezzo)
            v = float(grezzo)
            if v != v or v in (float("inf"), float("-inf")):
                raise ValueError(grezzo)
            self.soglia_s = max(60, int(v * 60))
        except (TypeError, ValueError, OverflowError):
            self.soglia_s = 15 * 60
            self._ev("avviso", motivo="presenza.soglia_min non valida, uso 15", valore=repr(grezzo)[:40])
        self.piano = piano                  # funzione -> numero di sveglie nel piano (solo per il log)
        self.lock = threading.Lock()
        self.avvio = clock()
        self.ultimo = None                  # epoch dell'ultima richiesta dell'iPhone
        self.assente_da = None              # epoch da cui conta l'assenza (ultimo visto o avvio), se assente
        self.assenze = 0                    # quante assenze dall'avvio
        self._stop = threading.Event()

    def _iso(self, t):
        return None if t is None else datetime.fromtimestamp(t, self.tz).isoformat(timespec="seconds")

    def _ev(self, e, **kw):
        kw = dict({"t": self._iso(self.clock()), "evento": "iphone." + e}, **kw)
        self.log(json.dumps(kw, ensure_ascii=False))

    def _n_sveglie(self):
        try:
            return None if self.piano is None else int(self.piano())
        except Exception:                   # noqa: BLE001  solo informativo
            return None

    def e_iphone(self, ip, chi):
        return ip == self.ip or (chi is not None and chi == self.token)

    def vista(self, ip, chi=None):
        """Da chiamare per ogni richiesta (anche 401/403: anche quelle provano che l'iPhone e' in rete)."""
        if not self.e_iphone(ip, chi):
            return
        now = self.clock()
        with self.lock:
            era = self.assente_da
            prima = self.ultimo
            self.ultimo = now
            self.assente_da = None
        if era is not None:
            self._ev("tornato", assente_min=round((now - era) / 60, 1), ultimo_prima=self._iso(prima))

    def controlla(self):
        now = self.clock()
        with self.lock:
            if self.assente_da is not None:
                return False
            rif = self.ultimo if self.ultimo is not None else self.avvio
            if now - rif <= self.soglia_s:
                return False
            self.assente_da = rif
            self.assenze += 1
            ultimo = self.ultimo
        self._ev("assente", da_min=round((now - rif) / 60, 1), ultimo=self._iso(ultimo),
                 mai_visto=ultimo is None, sveglie_in_piano=self._n_sveglie())
        return True

    def stato(self):
        """Niente segreti: niente token, niente IP. Solo in /api/v1/stato (token all); /salute non lo mostra."""
        now = self.clock()
        with self.lock:
            u, a = self.ultimo, self.assente_da
            return {"assente": a is not None,
                    "visto_min_fa": None if u is None else round((now - u) / 60, 1),
                    "ultimo": self._iso(u),
                    "assente_da": self._iso(a),
                    "soglia_min": round(self.soglia_s / 60, 1),
                    "assenze_dall_avvio": self.assenze}

    def run(self):
        while not self._stop.wait(CONTROLLA_OGNI_S):
            try:
                self.controlla()
            except Exception as e:          # noqa: BLE001
                self._ev("errore", errore=type(e).__name__)

    def start(self):
        threading.Thread(target=self.run, daemon=True, name="presenza").start()
        return self
