"""Prove hub-luci 0.3.1-0.3.6 (0.3.6: alba lineare dal 5%, soffusa che non blocca l'alba, camera spenta alle 02:00; 0.3.5: posti radio al cambio stazione, redirect solo verso host ammessi): alba, buongiorno (testo), radio, permessi del token sveglia. Nessuna rete esterna."""
import json
import os
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from datetime import date, datetime
from zoneinfo import ZoneInfo

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "app"))
sys.path.insert(0, os.path.dirname(__file__))
TMP = tempfile.mkdtemp()
os.environ["HUB_DATA"] = TMP
os.environ.pop("HUB_PORT", None)

from fake_hue import FakeBridge, USER          # noqa: E402
from hubluci import auth, config, server, radio   # noqa: E402
from hubluci.alba import Mattino               # noqa: E402
from hubluci.buongiorno import Buongiorno, numero, ora_parlata, ora_breve, ora_sveglia   # noqa: E402
from hubluci.hue import Hue                    # noqa: E402
from hubluci.__main__ import _write_secret     # noqa: E402

TZ = ZoneInfo("Europe/Zurich")
METEO = {"current": {"temperature_2m": 3.6, "weather_code": 3},
         "daily": {"temperature_2m_max": [8.6], "temperature_2m_min": [1.2], "precipitation_probability_max": [70]}}


def req(method, url, token=None, body=None, raw=False):
    h = {"Content-Type": "application/json"}
    if token:
        h["Authorization"] = "Bearer " + token
    r = urllib.request.Request(url, method=method, headers=h, data=None if body is None else json.dumps(body).encode())
    try:
        with urllib.request.urlopen(r, timeout=5) as x:
            d = x.read()
            return x.status, (d if raw else json.loads(d))
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


class Clock:
    def __init__(self, t):
        self.t = t

    def __call__(self):
        return self.t


class TParole(unittest.TestCase):
    def test_numeri(self):
        self.assertEqual([numero(n) for n in (1, 3, 8, 21, 23, 28, 31, 40, 45, 59)],
                         ["uno", "tre", "otto", "ventuno", "ventitré", "ventotto", "trentuno", "quaranta",
                          "quarantacinque", "cinquantanove"])
        self.assertEqual(numero(-2), "meno due")

    def test_ore(self):
        d = lambda h, m: datetime(2026, 12, 5, h, m, tzinfo=TZ)
        self.assertEqual(ora_parlata(d(7, 10)), "Sono le sette e dieci")
        self.assertEqual(ora_parlata(d(1, 0)), "È l'una in punto")
        self.assertEqual(ora_parlata(d(6, 30)), "Sono le sei e mezza")
        self.assertEqual(ora_parlata(d(0, 5)), "È mezzanotte e cinque")
        self.assertEqual(ora_breve(d(14, 0)), "alle quattordici")
        self.assertEqual(ora_breve(d(13, 15)), "alle tredici e un quarto")
        self.assertEqual(ora_breve(d(1, 30)), "all'una e mezza")


class TTesto(unittest.TestCase):
    def test_completo(self):
        b = Buongiorno({}, TZ, log=lambda *a: None)
        t = b.testo(datetime(2026, 12, 5, 7, 10, tzinfo=TZ), meteo=METEO)
        self.assertEqual(t, "Buongiorno [NOME]. La sveglia delle sette e dieci è appena suonata. Oggi è sabato cinque dicembre. "
                            "A [CITTA] ci sono quattro gradi, cielo coperto. "
                            "Oggi massima nove, minima uno, probabile pioggia: prendi l'ombrello. "
                            "E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi. Buona giornata!")

    def test_ora_della_sveglia_non_quella_attuale(self):
        b = Buongiorno({}, TZ, log=lambda *a: None)
        # suonata alle 10:55, ora e' le 10:57: si dice 10:55; per un posticipo si dice l'ora originale (06:30)
        t = b.testo(datetime(2026, 12, 5, 10, 55, tzinfo=TZ), meteo=METEO)
        self.assertIn("La sveglia delle dieci e cinquantacinque è appena suonata.", t)
        t = b.testo(datetime(2026, 12, 5, 6, 39, tzinfo=TZ), meteo=METEO, ora=(6, 30))
        self.assertIn("La sveglia delle sei e mezza è appena suonata.", t)
        self.assertNotIn("Sono le", t)
        self.assertNotIn("agenda", t)
        self.assertEqual(ora_sveglia(1, 0), "dell'una")
        self.assertEqual(ora_sveglia(12, 15), "di mezzogiorno e un quarto")
        self.assertEqual(ora_sveglia(0, 5), "di mezzanotte e cinque")
        self.assertEqual(ora_sveglia(7, 0), "delle sette")

    def test_nessuna_rete_per_calendario(self):
        import hubluci.buongiorno as bg
        self.assertFalse(hasattr(Buongiorno, "calendario_url") or hasattr(Buongiorno, "impegni"))
        self.assertNotIn("ical", dir(bg))

    def test_luogo_[CITTA](self):
        from unittest import mock
        b = Buongiorno({}, TZ, log=lambda *a: None)
        self.assertEqual((b.nome, b.luogo, b.lat, b.lon), ("[NOME]", "[CITTA]", [LAT], [LON]))
        seen = {}
        class R:
            def __enter__(s): return s
            def __exit__(s, *a): return False
            def read(s): return b"{}"
        def fake(url, timeout=None):
            seen["url"] = url; return R()
        with mock.patch("urllib.request.urlopen", fake):
            b.meteo()
        self.assertIn("latitude=[LAT]&longitude=[LON]", seen["url"])

    def test_senza_meteo(self):
        b = Buongiorno({}, TZ, log=lambda *a: None)
        b.meteo = lambda: (_ for _ in ()).throw(OSError("giu"))
        t = b.testo(datetime(2026, 12, 1, 6, 0, tzinfo=TZ))     
        self.assertEqual(t, "Buongiorno [NOME]. La sveglia delle sei è appena suonata. Oggi è martedì primo dicembre. "
                            "E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi. Buona giornata!")

    def test_audio_valido(self):
        b = Buongiorno({}, TZ, log=lambda *a: None)
        b.cache = {"per": 1000, "testo": "x", "wav": b"RIFF", "creato": 0}
        self.assertTrue(b.audio_valido(1000 + 300))
        self.assertFalse(b.audio_valido(1000 + 400))       # troppo tardi: l'ora detta sarebbe sbagliata
        self.assertFalse(b.audio_valido(1000 - 200))


class TVoce(unittest.TestCase):
    def test_istruzione_di_stile_calda_e_testo(self):
        """Il TTS riceve lo stile caldo + il testo; la voce resta quella configurata; nessuna rete reale."""
        import base64
        import io
        from unittest import mock
        visto = {}

        class R(io.BytesIO):
            def __enter__(self): return self
            def __exit__(self, *a): return False

        def finto(req, timeout=None):
            visto["body"] = json.loads(req.data.decode())
            pcm = base64.b64encode(b"\x00\x00" * 2400).decode()
            return R(json.dumps({"candidates": [{"content": {"parts": [{"inlineData": {"mimeType": "audio/L16;rate=24000", "data": pcm}}]}}]}).encode())

        b = Buongiorno({}, TZ, log=lambda *a: None)
        with mock.patch("hubluci.buongiorno.urllib.request.urlopen", finto):
            wav = b.tts("Buongiorno [NOME].")
        txt = visto["body"]["contents"][0]["parts"][0]["text"]
        for k in ("calda", "calma", "affettuosa", "dolcezza", "consiglio gentile", "non come un ordine"):
            self.assertIn(k, txt)
        self.assertTrue(txt.endswith("Buongiorno [NOME]."))
        self.assertEqual(visto["body"]["generationConfig"]["speechConfig"]["voiceConfig"]["prebuiltVoiceConfig"]["voiceName"], "Vindemiatrix")
        self.assertTrue(wav.startswith(b"RIFF"))
        b2 = Buongiorno({"buongiorno": {"tts_stile": "Stile X: ", "tts_voce": "Sulafat"}}, TZ, log=lambda *a: None)
        with mock.patch("hubluci.buongiorno.urllib.request.urlopen", finto):
            b2.tts("ciao")
        self.assertEqual(visto["body"]["contents"][0]["parts"][0]["text"], "Stile X: ciao")

    def test_promemoria_gentile(self):
        b = Buongiorno({}, TZ, log=lambda *a: None)
        t = b.testo(datetime(2026, 12, 5, 7, 10, tzinfo=TZ), meteo=METEO)
        self.assertIn("E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi.", t)
        self.assertNotIn("Ricordati di controllare", t)
        self.assertNotIn("con calma", t)


class TAlba(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.br = FakeBridge().start()
        cls.cfg = config._merge(config.DEFAULTS, {"hue": {"bridge": "127.0.0.1:%d" % cls.br.port}})
        os.makedirs(config.path("secrets"), exist_ok=True)
        _write_secret("hue.json", {"username": USER})

    @classmethod
    def tearDownClass(cls):
        cls.br.stop()

    def setUp(self):
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = False
        self.br.log.clear()
        self.clk = Clock(1_800_000_000.0)
        self.m = Mattino(Hue(self.cfg), None, self.cfg, log=lambda *a: None, clock=self.clk)

    def puts(self):
        return [b for (mth, p, b) in self.br.log if p.endswith("/groups/83/action")]

    def avanza(self, secondi, passo=10):
        for _ in range(int(secondi // passo)):
            self.clk.t += passo
            self.m.passo()

    def test_rampa_completa(self):
        t = int(self.clk.t + 30 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.assertEqual(self.m.stato()["alba"], None)       # 30 min + 5 s: non ancora
        self.avanza(10)
        self.assertIsNotNone(self.m.stato()["alba"])
        first = self.puts()[0]
        self.assertEqual((first["on"], first["bri"], first["ct"]), (True, 13, 500))   # 0.3.6: parte al 5% (bri 13)
        self.avanza(15 * 60)
        mid = self.m.stato()["alba"]["percento"]
        self.assertTrue(48 < mid < 57, mid)                  # 0.3.6 lineare: a meta' tempo ~52% (prima ~25%)
        self.avanza(16 * 60)
        self.assertIsNone(self.m.stato()["alba"])
        last = self.puts()[-1]
        self.assertEqual((last["bri"], last["ct"]), (254, 370))
        bris = [p["bri"] for p in self.puts() if "bri" in p]
        self.assertEqual(bris, sorted(bris))                 # solo salita
        self.assertTrue(25 <= len(bris) <= 40, len(bris))    # ~ un passo al minuto

    def _rampa_minuto_per_minuto(self, minuti):
        """Bri inviato all'inizio di ogni minuto della salita (passi ogni 10 s del thread)."""
        t = int(self.clk.t + minuti * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": minuti})
        self.avanza(10)
        self.assertIsNotNone(self.m.stato()["alba"])
        perc = []
        for _ in range(minuti):
            perc.append(self.m.stato()["alba"]["percento"])
            self.avanza(60)
        self.avanza(30)
        self.assertIsNone(self.m.stato()["alba"])                   # finita all'ora della sveglia
        return t, perc

    def test_036_lineare_30_minuti(self):
        """Richiesta: con 30 min deve partire ~5% a T-30 e salire in modo regolare fino al 100% all'ora."""
        t, perc = self._rampa_minuto_per_minuto(30)
        self.assertAlmostEqual(perc[0], 5.0, delta=0.5)
        self.assertAlmostEqual(perc[10], 5 + 95 * 10 / 30, delta=1.5)   # T-20 ~ 36,7% (0.3.5: ~11%)
        self.assertAlmostEqual(perc[15], 52.5, delta=1.5)               # T-15 ~ 52,5% (0.3.5: ~25%)
        salti = [b - a for a, b in zip(perc, perc[1:])]
        self.assertTrue(all(2.8 < d < 3.6 for d in salti), salti)      # ~3,2% ogni minuto, sempre
        bris = [p["bri"] for p in self.puts() if "bri" in p]
        self.assertEqual(bris[0], 13)
        self.assertEqual(bris[-1], 254)
        self.assertEqual(bris, sorted(bris))
        diff = [b - a for a, b in zip(bris[1:-1], bris[2:-1])]          # passi da un minuto (senza primo e finale)
        self.assertTrue(all(6 <= d <= 10 for d in diff), diff)         # ~8 bri al minuto: si vede crescere
        self.assertLessEqual(bris[-1] - bris[-2], 10)                   # nessun salto finale (0.3.5: ultimi 5 min 69%->100%)
        meta = [p for p in self.puts() if "bri" in p][15]
        self.assertEqual(meta["transitiontime"], 600)                   # transizione morbida di 60 s tra un passo e l'altro

    def test_036_lineare_15_minuti(self):
        t, perc = self._rampa_minuto_per_minuto(15)
        self.assertAlmostEqual(perc[0], 5.0, delta=0.5)
        salti = [b - a for a, b in zip(perc, perc[1:])]
        self.assertTrue(all(5.8 < d < 6.9 for d in salti), salti)      # ~6,3% ogni minuto
        self.assertEqual([p["bri"] for p in self.puts() if "bri" in p][-1], 254)

    def test_036_curva_lineare(self):
        from hubluci.alba import curva, DA_INIZIO
        self.assertEqual(DA_INIZIO, 5.0)
        self.assertEqual([curva(x) for x in (-1, 0, 0.25, 0.5, 1, 2)], [0, 0, 0.25, 0.5, 1, 1])

    # ---- 0.3.6: luce soffusa non blocca l'alba --------------------------------------------
    def _soffusa_fisica(self, bri=20, ct=455, colormode="ct"):
        """Stato delle luci come le lascia /luce-soffusa (8% = bri 20, 2200 K = 455 mired)."""
        self.br.lights["1"]["state"].update({"on": True, "bri": bri, "ct": ct, "colormode": colormode})
        self.br.lights["2"]["state"].update({"on": True, "bri": bri})

    def _m_con_log(self):
        ev = []
        m = Mattino(Hue(self.cfg), None, self.cfg, log=lambda x: ev.append(json.loads(x)), clock=self.clk)
        return m, ev

    def test_036_soffusa_non_blocca_alba(self):
        self.m, ev = self._m_con_log()
        self._soffusa_fisica()
        self.m.segna_soffusa(True, {"on": True, "bri": 20, "ct": 455})
        t = int(self.clk.t + 10 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 10})
        self.avanza(10)
        r = self.m.stato()["alba"]
        self.assertIsNotNone(r, ev)
        self.assertAlmostEqual(r["da"], 7.9, delta=0.1)                   # max(5%, 20/254 = 7,9%)
        partita = [e for e in ev if e["evento"] == "alba.partita"][0]
        self.assertTrue(partita["da_soffusa"])
        self.assertEqual(self.puts()[0]["bri"], 20)                       # nessun salto in giu' ne' in su
        self.assertIsNone(self.m.soffusa)                                  # ora le luci sono dell'alba
        self.avanza(11 * 60)
        self.assertIsNone(self.m.stato()["alba"])
        bris = [p["bri"] for p in self.puts() if "bri" in p]
        self.assertEqual(bris, sorted(bris))
        self.assertEqual(bris[-1], 254)
        self.assertEqual(self.m.stop()["luce"], "piena")                  # Stop: come sempre

    def test_036_soffusa_piu_bassa_del_5(self):
        self._soffusa_fisica(bri=5)
        self.m.segna_soffusa(True, {"on": True, "bri": 5, "ct": 455})
        t = int(self.clk.t + 10 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 10})
        self.avanza(10)
        self.assertEqual(self.m.stato()["alba"]["da"], 5.0)
        self.assertEqual(self.puts()[0]["bri"], 13)

    def test_036_altre_accensioni_saltano(self):
        casi = [
            ("accesa piena (tasto Camera / app Hue)", dict(bri=254, ct=455), True),
            ("colore dall'app Hue", dict(bri=20, colormode="xy"), True),
            ("bianco freddo", dict(bri=20, ct=250), True),
            ("luce bassa ma il hub non ha acceso la soffusa", dict(bri=20, ct=455), False),
        ]
        for nome, stato, memoria in casi:
            with self.subTest(nome):
                self.br.log.clear()
                self.m, ev = self._m_con_log()
                self._soffusa_fisica(**stato)
                if memoria:
                    self.m.segna_soffusa(True, {"on": True, "bri": 20, "ct": 455})
                t = int(self.clk.t + 10 * 60 + 5)
                self.m.imposta({"sveglie": [t], "alba_min": 10})
                self.avanza(60)
                self.assertIsNone(self.m.stato()["alba"])
                self.assertEqual(self.puts(), [])                          # non tocca nulla
                self.assertIn("alba.saltata", [e["evento"] for e in ev])

    def test_036_soffusa_dimenticata_o_scaduta(self):
        self._soffusa_fisica()
        self.m.segna_soffusa(True, {"on": True, "bri": 20, "ct": 455})
        self.m.dimentica_soffusa()                                          # es. tasto Camera dopo la soffusa
        t = int(self.clk.t + 10 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 10})
        self.avanza(60)
        self.assertIsNone(self.m.stato()["alba"])
        self.m = Mattino(Hue(self.cfg), None, self.cfg, log=lambda *a: None, clock=self.clk)
        self.m.segna_soffusa(True, {"on": True, "bri": 20, "ct": 455})
        self.clk.t += 19 * 3600                                             # piu' di 18 h dopo: non vale piu'
        t = int(self.clk.t + 10 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 10})
        self.avanza(60)
        self.assertIsNone(self.m.stato()["alba"])
        self.m.segna_soffusa(False)
        self.assertIsNone(self.m.soffusa)

    def test_036_soffusa_poi_spenta_a_mano_si_ferma(self):
        self._soffusa_fisica()
        self.m.segna_soffusa(True, {"on": True, "bri": 20, "ct": 455})
        t = int(self.clk.t + 10 * 60 + 5)
        self.m.imposta({"sveglie": [t], "alba_min": 10})
        self.avanza(3 * 60)
        n = len(self.puts())
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = False
        self.avanza(2 * 60)
        self.assertIsNone(self.m.stato()["alba"])
        self.assertEqual(len(self.puts()), n)

    # ---- 0.3.6: alle 02:00 spegne solo la camera se c'e' una sveglia al mattino ----------
    def _notte(self, sveglia_hhmm, alba_min=30, da=(1, 59, 0), giorno=(2027, 1, 15), luci_accese=True):
        y, mo, d = giorno
        self.clk.t = datetime(y, mo, d, *da, tzinfo=TZ).timestamp()
        m, ev = self._m_con_log()
        self.m = m
        sv = []
        for hh, mm in sveglia_hhmm:
            sv.append(int(datetime(y, mo, d, hh, mm, tzinfo=TZ).timestamp()))
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = luci_accese
        self.br.log.clear()
        self.m.imposta({"sveglie": sv, "alba_min": alba_min})
        return ev

    def _notturni(self, ev):
        return [e for e in ev if e["evento"].startswith("notte.")]

    def test_036_notte_spegne_solo_camera(self):
        from unittest import mock
        from hubluci import tuya as tuya_mod
        ev = self._notte([(7, 0)])
        with mock.patch.object(tuya_mod.Tuya, "set", side_effect=AssertionError("Tuya toccato")), \
             mock.patch.object(tuya_mod.Tuya, "toggle", side_effect=AssertionError("Tuya toccato")), \
             mock.patch.object(Hue, "all_off", side_effect=AssertionError("spegni-tutto")):
            self.avanza(50)
            self.assertEqual(self.br.log, [])                               # 01:59:50: ancora niente
            self.avanza(20 * 60)                                            # 02:00 -> 02:20
        puts = [(p, b) for (m_, p, b) in self.br.log]
        self.assertEqual(puts, [("/api/%s/groups/83/action" % USER, {"on": False})])   # una volta, solo il gruppo 83
        n = self._notturni(ev)
        self.assertEqual([e["evento"] for e in n], ["notte.spente"])
        self.assertEqual(n[0]["gruppo"], "83")

    def test_036_notte_senza_sveglia_al_mattino(self):
        for sveglie, motivo in (([(13, 0)], "nessuna sveglia tra le 02:00 e le 12:00"), ([(12, 0)], "nessuna sveglia tra le 02:00 e le 12:00"),
                                ([], "piano vuoto")):
            with self.subTest(sveglie):
                ev = self._notte(sveglie)
                self.avanza(15 * 60)
                self.assertEqual(self.br.log, [])
                self.assertEqual([(e["evento"], e["motivo"]) for e in self._notturni(ev)], [("notte.saltata", motivo)])

    def test_036_notte_finestra_mattino(self):
        """Finestra: dalle 02:00 (compresa) alle 12:00 (esclusa) dello stesso giorno."""
        for hhmm, spegne in (((2, 30), True), ((11, 59), True), ((6, 0), True), ((12, 0), False), ((1, 0), False)):
            with self.subTest(hhmm):
                ev = self._notte([hhmm], alba_min=0)
                self.avanza(12 * 60)
                self.assertEqual(bool(self.br.log), spegne, (hhmm, self._notturni(ev)))

    def test_036_notte_alba_in_corso(self):
        ev = self._notte([(2, 20)], alba_min=30, luci_accese=False)        # alba partita alle 01:50
        self.clk.t -= 10 * 60
        self.avanza(10)
        self.assertIsNotNone(self.m.stato()["alba"])
        self.avanza(12 * 60)
        self.assertFalse(any(b == {"on": False} for (m_, p, b) in self.br.log))
        self.assertEqual([e["motivo"] for e in self._notturni(ev)], ["alba in corso"])
        self.assertIsNotNone(self.m.stato()["alba"])

    def test_036_notte_luci_gia_spente(self):
        ev = self._notte([(7, 0)], luci_accese=False)
        self.avanza(12 * 60)
        self.assertEqual(self.br.log, [])
        self.assertEqual([e["motivo"] for e in self._notturni(ev)], ["luci della camera gia' spente"])

    def test_036_notte_riavvio(self):
        ev = self._notte([(7, 0)], da=(2, 12, 0))                            # hub ripartito alle 02:12: fuori finestra
        self.avanza(10 * 60)
        self.assertEqual(self.br.log, [])
        self.assertEqual(self._notturni(ev), [])
        ev = self._notte([(7, 0)], da=(2, 5, 0))                             # ripartito alle 02:05 col piano gia' rimandato: una volta
        self.avanza(10 * 60)
        self.assertEqual(len(self.br.log), 1)
        self.clk.t = datetime(2027, 1, 16, 1, 59, tzinfo=TZ).timestamp()   # notte dopo: di nuovo
        self.m.imposta({"sveglie": [int(datetime(2027, 1, 16, 7, 0, tzinfo=TZ).timestamp())], "alba_min": 30})
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = True
        self.avanza(5 * 60)
        self.assertEqual(len(self.br.log), 2)

    def test_036_notte_cambio_ora(self):
        """28 mar 2027: alle 02:00 l'ora salta alle 03:00. Lo spegnimento avviene alle 03:00 (ora legale), una volta."""
        ev = self._notte([(7, 0)], da=(1, 55, 0), giorno=(2027, 3, 28))
        self.avanza(20 * 60)
        self.assertEqual(len(self.br.log), 1)
        n = self._notturni(ev)
        self.assertEqual([e["evento"] for e in n], ["notte.spente"])
        ev = self._notte([(7, 0)], da=(1, 55, 0), giorno=(2027, 10, 31))   # 31 ott: le 02:00 tornano due volte
        self.avanza(90 * 60)
        self.assertEqual(len(self.br.log), 1)

    def test_luci_gia_accese_non_tocca(self):
        self.br.lights["1"]["state"]["on"] = True
        t = int(self.clk.t + 60)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.avanza(120)
        self.assertEqual(self.puts(), [])

    def test_spente_a_mano_si_ferma(self):
        t = int(self.clk.t + 10 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.avanza(3 * 60)
        n = len(self.puts())
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = False             # spente dall'app Hue
        self.avanza(5 * 60)
        self.assertIsNone(self.m.stato()["alba"])
        self.assertEqual(len(self.puts()), n)                    # nessun altro comando

    def test_sveglia_tolta_spegne(self):
        t = int(self.clk.t + 10 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.avanza(2 * 60)
        self.m.imposta({"sveglie": [], "alba_min": 30})
        self.assertIsNone(self.m.stato()["alba"])
        self.assertEqual(self.puts()[-1]["on"], False)

    def test_sveglia_che_suona_non_spegne(self):
        """Errore del 5 dic 2026: l'app toglie la sveglia dal piano quando suona; le luci NON devono spegnersi."""
        t = int(self.clk.t + 3 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 3})
        self.avanza(2 * 60 + 40)                                  # la salita e' in corso, mancano ~20 s
        self.assertIsNotNone(self.m.stato()["alba"])
        n = len(self.puts())
        self.m.imposta({"sveglie": [], "alba_min": 3})            # l'app: "sta suonando", non e' piu' in elenco
        self.assertIsNotNone(self.m.stato()["alba"])              # la salita continua
        self.assertTrue(all(p.get("on") is not False for p in self.puts()), self.puts())
        self.assertGreaterEqual(len(self.puts()), n)
        self.avanza(40)
        self.assertIsNone(self.m.stato()["alba"])                 # arrivata a piena luce
        self.assertEqual((self.puts()[-1]["on"], self.puts()[-1]["bri"]), (True, 254))
        self.assertTrue(all(p.get("on") is not False for p in self.puts()), self.puts())
        self.assertEqual(self.m.stop()["luce"], "piena")          # Stop: piena luce, nessun spegnimento
        self.assertTrue(all(p.get("on") is not False for p in self.puts()), self.puts())

    def test_sveglia_che_suona_con_orologio_telefono_avanti(self):
        """Il telefono non ha NTP: se e' avanti di qualche secondo toglie la sveglia mentre per il hub mancano ancora secondi."""
        t = int(self.clk.t + 3 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 3})
        self.avanza(2 * 60 + 20)                                  # al hub mancano 40 s (telefono avanti di 40 s)
        self.m.imposta({"sveglie": [], "alba_min": 3})
        self.assertIsNotNone(self.m.stato()["alba"])
        self.assertTrue(all(p.get("on") is not False for p in self.puts()))

    def test_sveglia_tolta_a_mano_a_ridosso_non_e_cancellazione(self):
        t = int(self.clk.t + 10 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.avanza(8 * 60 + 10)                                  # mancano meno di 2 minuti
        self.m.imposta({"sveglie": [], "alba_min": 30})
        self.assertIsNotNone(self.m.stato()["alba"])

    def test_ora_originale_del_posticipo(self):
        viste = []

        class B:
            def prepara(self, t, ora=None):
                viste.append((t, ora))
                return True
        m = Mattino(Hue(self.cfg), B(), self.cfg, log=lambda *a: None, clock=self.clk)
        t = int(self.clk.t + 9 * 60)
        m.imposta({"sveglie": [{"t": t, "h": 6, "m": 30}], "alba_min": 0})
        m.passo()
        self.assertEqual(viste, [(t, (6, 30))])
        t2 = int(self.clk.t + 20 * 60)
        m2 = Mattino(Hue(self.cfg), B(), self.cfg, log=lambda *a: None, clock=self.clk)
        m2.imposta({"sveglie": [{"t": t2, "h": 25, "m": 0}, ], "alba_min": 0})        # ora non valida: ignorata
        self.clk.t += 11 * 60
        viste.clear(); m2.passo()
        self.assertEqual(viste, [(t2, None)])

    def test_stop_e_posticipo(self):
        t = int(self.clk.t + 5 * 60)
        self.m.imposta({"sveglie": [t], "alba_min": 30})
        self.avanza(5 * 60 + 20)
        self.assertIsNone(self.m.stato()["alba"])            # finita a piena luce
        # Posticipa: nuova ora tra 9 minuti -> giu' al 20% e di nuovo su
        t2 = int(self.clk.t + 540)
        self.m.imposta({"sveglie": [t2], "alba_min": 30})
        self.avanza(10)
        r = self.m.stato()["alba"]
        self.assertIsNotNone(r)
        self.assertEqual(r["da"], 20)
        self.avanza(560)
        self.assertEqual(self.puts()[-1]["bri"], 254)
        # Stop: piena luce subito
        out = self.m.stop()
        self.assertEqual(out["luce"], "piena")
        self.assertEqual(self.m.stop()["luce"], "invariata")   # la seconda volta non sono piu' "dell'alba"

    def test_durata_per_sveglia_e_validazione(self):
        t = int(self.clk.t + 100)
        self.m.imposta({"sveglie": [{"t": t, "alba": 1}, int(self.clk.t + 7200)], "alba_min": 30})
        self.avanza(30)
        self.assertIsNone(self.m.stato()["alba"])            # 1 minuto: parte a t-60
        self.avanza(20)
        self.assertIsNotNone(self.m.stato()["alba"])
        with self.assertRaises(ValueError):
            self.m.imposta({"sveglie": [t], "alba_min": 99})
        with self.assertRaises(ValueError):
            self.m.imposta({"sveglie": "x"})
        st = self.m.imposta({"sveglie": [True, "a", self.clk.t - 3600, self.clk.t + 9 * 86400], "alba_min": 0})
        self.assertEqual(st["sveglie"], [])

    def test_prepara_buongiorno(self):
        chiamate = []

        class B:
            def prepara(self, t, ora=None):
                chiamate.append(t)
                return True
        m = Mattino(Hue(self.cfg), B(), self.cfg, log=lambda *a: None, clock=self.clk)
        t = int(self.clk.t + 15 * 60)
        m.imposta({"sveglie": [t], "alba_min": 0, "buongiorno": True})
        m.passo()
        self.assertEqual(chiamate, [])
        self.clk.t += 5 * 60 + 1
        m.passo(); m.passo()
        self.assertEqual(chiamate, [t])                      # una volta sola
        m.imposta({"sveglie": [t + 3600], "alba_min": 0, "buongiorno": False})
        self.clk.t = t + 3600 - 60
        m.passo()
        self.assertEqual(chiamate, [t])                      # buongiorno spento: niente


class TServer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.br = FakeBridge().start()
        with open(os.path.join(TMP, "config.json"), "w") as f:
            json.dump({"bind": ["127.0.0.1"], "port": 0, "allowed_nets": ["127.0.0.0/8"],
                       "hue": {"bridge": "127.0.0.1:%d" % cls.br.port}}, f)
        _write_secret("hue.json", {"username": USER})
        cls.state = server.State(config.load_config())
        cls.state.buongiorno.meteo = lambda: METEO
        s = server.FreeBindServer(("127.0.0.1", 0), server.Handler)
        s.state = cls.state
        cls.srv = s
        threading.Thread(target=s.serve_forever, daemon=True).start()
        cls.url = "http://127.0.0.1:%d" % s.server_address[1]
        cls.sv = auth.add("iphone11", "sveglia")
        cls.all = auth.add("tutto11", "all")

    @classmethod
    def tearDownClass(cls):
        cls.srv.shutdown()
        cls.br.stop()

    def test_permessi_sveglia(self):
        import time
        self.state.buongiorno.cache = None
        for m, p, b in [("POST", "/sveglie", {"sveglie": [int(time.time()) + 7200], "alba_min": 30}),
                        ("GET", "/sveglie", None), ("POST", "/sveglia/stop", None), ("POST", "/luce-soffusa", None),
                        ("GET", "/buongiorno", None), ("GET", "/radio", None)]:
            c, o = req(m, self.url + p, self.sv, b)
            self.assertEqual(c, 200, (p, o))
        self.assertEqual(req("GET", self.url + "/api/v1/hue/lights", self.sv)[0], 403)
        self.assertEqual(req("GET", self.url + "/sveglie")[0], 401)
        self.assertEqual(req("GET", self.url + "/radio/xyz", self.sv)[0], 404)          # solo stazioni in elenco
        self.assertEqual(req("GET", self.url + "/radio/../api/v1/stato", self.sv)[0], 404)   # mai verso l API
        self.assertEqual(req("GET", self.url + "/buongiorno.wav", self.sv)[0], 404)     # non pronto
        self.assertEqual(req("GET", self.url + "/sveglia/stop", self.sv)[0], 405)
        self.assertEqual(req("POST", self.url + "/sveglie", self.sv, {"sveglie": [1], "alba_min": "x"})[0], 400)

    def test_buongiorno_testo_e_wav(self):
        import time
        c, o = req("GET", self.url + "/buongiorno", self.sv)
        self.assertEqual(c, 200)
        self.assertFalse(o["audio"])
        self.assertTrue(o["testo"].startswith("Buongiorno [NOME]."))
        self.state.buongiorno.cache = {"per": time.time(), "testo": "pronto", "wav": b"RIFF1234", "creato": time.time()}
        c, o = req("GET", self.url + "/buongiorno", self.sv)
        self.assertEqual((o["audio"], o["testo"]), (True, "pronto"))
        c, d = req("GET", self.url + "/buongiorno.wav", self.sv, raw=True)
        self.assertEqual((c, d), (200, b"RIFF1234"))

    def test_spegni_camera_solo_camera(self):
        """/spegni-camera: spegne solo il gruppo Camera (83); mai /groups/0, mai Tuya; scope sveglia ok; GET = 405."""
        for i in ("1", "2", "3"):
            self.br.lights[i]["state"]["on"] = True
        n = len(self.br.log)
        c, o = req("POST", self.url + "/spegni-camera", self.sv)
        self.assertEqual((c, o["on"], o["group"]), (200, False, "83"))
        self.assertFalse(self.br.lights["1"]["state"]["on"] or self.br.lights["2"]["state"]["on"])
        self.assertTrue(self.br.lights["3"]["state"]["on"])                       # Salotto intatto
        puts = [(p, b) for (m, p, b) in self.br.log[n:] if m == "PUT"]
        self.assertEqual(puts, [("/api/%s/groups/83/action" % USER, {"on": False})])
        c, o = req("POST", self.url + "/spegni-camera", self.sv)                  # idempotente: resta spenta (non e' un toggle)
        self.assertEqual((c, o["on"]), (200, False))
        self.assertEqual(req("GET", self.url + "/spegni-camera", self.sv)[0], 405)
        self.assertEqual(req("POST", self.url + "/spegni-camera")[0], 401)

    def test_spegni_camera_guardia_gruppo_zero(self):
        """Se l'alias «camera» puntasse al gruppo 0 (o vuoto): errore 500, MAI una PUT, nessuna luce spenta."""
        from hubluci.hue import HueError
        for i in ("1", "2", "3"):
            self.br.lights[i]["state"]["on"] = True
        vecchio = dict(self.state.hue.aliases)
        try:
            for brutto in ("0", ""):
                self.state.hue.aliases["camera"] = brutto
                n = len(self.br.log)
                if brutto == "0":
                    with self.assertRaises(HueError) as cm:
                        self.state.hue.group_off("camera")
                    self.assertEqual(cm.exception.status, 500)
                    c, o = req("POST", self.url + "/spegni-camera", self.sv)
                    self.assertEqual(c, 500, o)
                else:
                    with self.assertRaises(HueError):
                        self.state.hue.group_off("camera")
                self.assertEqual([x for x in self.br.log[n:] if x[0] == "PUT"], [])
                self.assertTrue(all(self.br.lights[i]["state"]["on"] for i in ("1", "2", "3")))
            with self.assertRaises(HueError):                                     # anche il riferimento diretto «0»
                self.state.hue.group_off("0")
        finally:
            self.state.hue.aliases.clear()
            self.state.hue.aliases.update(vecchio)

    def test_soffusa_toggle(self):
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = False
        c, o = req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertEqual((c, o["on"]), (200, True))
        put = [b for (m, p, b) in self.br.log if p.endswith("/groups/83/action")][-1]
        self.assertEqual((put["bri"], put["ct"]), (20, 455))
        c, o = req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertEqual(o["on"], False)

    def test_036_soffusa_ricordata_dal_server(self):
        m = self.state.mattino
        for i in ("1", "2"):
            self.br.lights[i]["state"]["on"] = False
        c, o = req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertEqual((c, o["on"]), (200, True))
        self.assertEqual((m.soffusa["bri"], m.soffusa["ct"]), (20, 455))
        c, o = req("POST", self.url + "/luce-soffusa", self.sv)            # spenta col secondo tocco: dimenticata
        self.assertIsNone(m.soffusa)
        req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertIsNotNone(m.soffusa)
        c, o = req("POST", self.url + "/camera", self.sv)                   # tasto Camera: non e' piu' la soffusa
        self.assertIsNone(m.soffusa)
        req("POST", self.url + "/camera", self.sv)
        req("POST", self.url + "/luce-soffusa", self.sv)
        req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertIsNotNone(m.soffusa)
        c, o = req("PUT", self.url + "/api/v1/hue/groups/83/state", self.all, {"brightness": 100})   # API Hue: dimenticata
        self.assertEqual(c, 200)
        self.assertIsNone(m.soffusa)
        req("POST", self.url + "/luce-soffusa", self.sv)
        if m.soffusa is None:
            req("POST", self.url + "/luce-soffusa", self.sv)
        self.assertIsNotNone(m.soffusa)
        c, o = req("POST", self.url + "/spegni-camera", self.sv)
        self.assertIsNone(m.soffusa)

    def test_radio_stazioni(self):
        c, o = req("GET", self.url + "/radio", self.sv)
        self.assertEqual({s["id"] for s in o["stazioni"]}, set(radio.STAZIONI))
        for st in radio.STAZIONI.values():
            self.assertTrue(st["url"].startswith("https://"))

    def test_radio_034(self):
        """0.3.4: niente Rai, c'e' Ambient Sleeping Pill; proxy provato con un finto flusso (nessuna rete)."""
        import io
        from urllib.parse import urlparse
        self.assertEqual(set(radio.STAZIONI), {"swissclassic", "asp"})
        self.assertEqual({urlparse(s["url"]).hostname for s in radio.STAZIONI.values()}, {"stream.srg-ssr.ch", "radio.stereoscenic.com"})
        self.assertFalse(any("rai.it" in s["url"] for s in radio.STAZIONI.values()))
        self.assertEqual({k: radio.STAZIONI["asp"][k] for k in ("nome", "url")}, {"nome": "Ambient Sleeping Pill", "url": "https://radio.stereoscenic.com/asp-h"})
        self.assertEqual(radio.STAZIONI["swissclassic"]["url"], "https://stream.srg-ssr.ch/m/rsc_it/mp3_128")
        c, o = req("GET", self.url + "/radio", self.sv)
        self.assertEqual({(s["id"], s["nome"]) for s in o["stazioni"]}, {("swissclassic", "Radio Swiss Classic"), ("asp", "Ambient Sleeping Pill")})
        self.assertEqual(req("GET", self.url + "/radio/radio3", self.sv)[0], 404)
        chiamate = []
        class Finto(io.BytesIO):
            def __enter__(self): return self
            def __exit__(self, *a): return False
        orig = radio.apri
        radio.apri = lambda sid: (chiamate.append(sid) or Finto(b"ID3" + b"\x00" * 5000), "audio/mpeg")
        try:
            import urllib.request
            r = urllib.request.urlopen(urllib.request.Request(self.url + "/radio/asp", headers={"Authorization": "Bearer " + self.sv}), timeout=10)
            body = r.read()
            self.assertEqual((r.status, r.headers["Content-Type"], body[:3], len(body)), (200, "audio/mpeg", b"ID3", 5003))
        finally:
            radio.apri = orig
        self.assertEqual(chiamate, ["asp"])
        # la richiesta vera verso l'upstream usa l'URL della mappa (nessuna rete: si controlla la Request, non si apre)
        visto = []
        o_open = radio._OPENER.open                 # 0.3.5: apri usa l'opener con il controllo dei redirect
        radio._OPENER.open = lambda req, timeout=None: (visto.append((req.full_url, req.get_header("User-agent"), req.get_header("Icy-metadata"))) or (_ for _ in ()).throw(OSError("no rete")))
        try:
            with self.assertRaises(OSError):
                radio.apri("asp")
        finally:
            radio._OPENER.open = o_open
        self.assertEqual(visto, [("https://radio.stereoscenic.com/asp-h", "hub-luci/radio", "0")])


    # ---------------- 0.3.5: posti radio e redirect ----------------
    def _flusso_finto(self):
        """radio.apri finto: flusso senza fine (1 kB ogni 20 ms) che conta quanti flussi verso la "radio" sono aperti."""
        import io
        stato = {"aperti": 0, "max": 0, "totale": 0}
        lock = threading.Lock()
        class Flusso:
            def __init__(self):
                with lock:
                    stato["aperti"] += 1; stato["totale"] += 1; stato["max"] = max(stato["max"], stato["aperti"])
                self.chiuso = False
            def read(self, n):
                time.sleep(0.02)
                return b"" if self.chiuso else b"\xff\xfb" + b"\x00" * 1022
            def __enter__(self): return self
            def __exit__(self, *a):
                with lock:
                    stato["aperti"] -= 1
                self.chiuso = True
                return False
        return stato, (lambda sid: (Flusso(), "audio/mpeg"))

    def _apri_client(self, path, token, leggi=True):
        """connessione che legge l'inizio del flusso e poi resta APERTA (come un player che non ha ancora chiuso)."""
        import http.client
        c = http.client.HTTPConnection("127.0.0.1", self.srv.server_address[1], timeout=10)
        c.request("GET", path, headers={"Authorization": "Bearer " + token})
        r = c.getresponse()
        if r.status == 200 and leggi:
            self.assertEqual(r.read(2), b"\xff\xfb")
        return c, r

    def _aspetta(self, cond, s=5.0):
        fine = time.time() + s
        while time.time() < fine and not cond():
            time.sleep(0.02)
        return cond()

    def test_radio_035_cambio_rapido(self):
        """iPhone: 2 connessioni per avvio; cambi in fila SENZA chiudere le vecchie -> mai 429, mai piu' di 4 flussi."""
        stato, finto = self._flusso_finto()
        orig = radio.apri; radio.apri = finto
        aperte = []
        try:
            codici = []
            for giro, sid in enumerate(["asp", "swissclassic", "asp", "swissclassic", "asp"]):    # 5 avvii = 10 connessioni
                for _ in range(2):
                    c, r = self._apri_client("/radio/" + sid, self.sv)
                    codici.append(r.status); aperte.append((c, r))
                self.assertLessEqual(radio.attivi(), radio.MAX_ASCOLTI)
            self.assertEqual(codici, [200] * 10, codici)
            self.assertLessEqual(stato["max"], radio.MAX_ASCOLTI)
            # le 2 piu' nuove (stazione attuale) suonano ancora; le vecchie sono state chiuse dal hub
            for c, r in aperte[-2:]:
                self.assertEqual(len(r.read(1024)), 1024)
            for c, r in aperte[:6]:
                self.assertTrue(self._aspetta(lambda: r.read(65536) == b"", 3), "flusso vecchio non chiuso")
        finally:
            for c, r in aperte:
                r.close(); c.close()
            radio.apri = orig
            self.assertTrue(self._aspetta(lambda: radio.attivi() == 0 and stato["aperti"] == 0))

    def test_radio_035_cambio_normale(self):
        """Caso reale: 2 vecchie ancora aperte + 2 nuove -> tutte 200 senza fermare nessuno (4 posti)."""
        stato, finto = self._flusso_finto()
        orig = radio.apri; radio.apri = finto
        aperte = []
        try:
            for sid in ("swissclassic", "swissclassic", "asp", "asp"):
                c, r = self._apri_client("/radio/" + sid, self.sv); aperte.append((c, r))
                self.assertEqual(r.status, 200)
            self.assertEqual(radio.attivi(), 4)
            for c, r in aperte:
                self.assertEqual(len(r.read(1024)), 1024)          # nessuno e' stato fermato
        finally:
            for c, r in aperte:
                r.close(); c.close()
            radio.apri = orig
            self.assertTrue(self._aspetta(lambda: radio.attivi() == 0 and stato["aperti"] == 0))

    def test_radio_035_abuso(self):
        """Il limite tiene: un altro client non ruba posti (429 subito); 12 richieste insieme -> mai piu' di 4 flussi."""
        stato, finto = self._flusso_finto()
        orig = radio.apri; radio.apri = finto
        aperte = []
        try:
            for _ in range(4):
                c, r = self._apri_client("/radio/asp", self.sv); aperte.append((c, r))
                self.assertEqual(r.status, 200)
            t0 = time.time()
            c, r = self._apri_client("/radio/asp", self.all)        # altro token: niente posto, e i flussi dell'iPhone restano
            self.assertEqual(r.status, 429); r.close(); c.close()
            self.assertLess(time.time() - t0, 1.0)
            for c, r in aperte:
                self.assertEqual(len(r.read(1024)), 1024)
            for c, r in aperte:
                r.close(); c.close()
            self.assertTrue(self._aspetta(lambda: radio.attivi() == 0))
            # raffica dello stesso client: 12 richieste in parallelo
            ris = []
            def una():
                c, r = self._apri_client("/radio/swissclassic", self.sv, leggi=False); ris.append((c, r))   # puo' essere fermato subito
            th = [threading.Thread(target=una) for _ in range(12)]
            [t.start() for t in th]; [t.join(15) for t in th]
            self.assertEqual(len(ris), 12)
            self.assertLessEqual(stato["max"], radio.MAX_ASCOLTI)
            self.assertLessEqual(radio.attivi(), radio.MAX_ASCOLTI)
            for c, r in ris:
                self.assertIn(r.status, (200, 429))
                r.close(); c.close()
        finally:
            radio.apri = orig
            self.assertTrue(self._aspetta(lambda: radio.attivi() == 0 and stato["aperti"] == 0))

    def test_radio_035_host_ammesso(self):
        ok = lambda sid, u: radio.host_ammesso(sid, u)
        self.assertTrue(ok("swissclassic", "https://stream.srg-ssr.ch/m/rsc_it/mp3_128"))
        self.assertTrue(ok("swissclassic", "http://stream.srg-ssr.ch/srgssr/rsc_it/mp3/128"))
        self.assertTrue(ok("swissclassic", "http://livestreaming-node-3.srg-ssr.ch/srgssr/rsc_it/mp3/128"))
        self.assertTrue(ok("asp", "https://radio.stereoscenic.com/asp-h"))
        for u in ("http://livestreaming-node-3.srg-ssr.ch.evil.example/x", "http://evil.example/stream.srg-ssr.ch",
                  "http://stream.srg-ssr.ch:8080/x", "http://user@stream.srg-ssr.ch/x", "ftp://stream.srg-ssr.ch/x",
                  "http://srg-ssr.ch/x", "http://livestreaming-node-.srg-ssr.ch/x", "http://127.0.0.1/x", "file:///etc/passwd",
                  "http://radio.stereoscenic.com/x"):
            self.assertFalse(ok("swissclassic", u), u)
        self.assertFalse(ok("asp", "http://stream.srg-ssr.ch/x"))            # host di un'altra stazione: no
        self.assertFalse(ok("asp", "https://radio.stereoscenic.com.evil.example/"))

    def test_radio_035_redirect(self):
        """Redirect: verso lo stesso host ammesso si segue; verso altri host, altre porte o in giro infinito: rifiutato."""
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
        class R(BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                p = self.server.server_address[1]
                dove = {"/a": "/b", "/c": "http://evil.invalid/s", "/d": "http://127.0.0.1:%d/b" % (p + 1),
                        "/e": "/e", "/f": "http://localhost:%d/b" % p}.get(self.path)
                if dove:
                    self.send_response(302); self.send_header("Location", dove); self.end_headers(); return
                self.send_response(200); self.send_header("Content-Type", "audio/mpeg"); self.end_headers()
                self.wfile.write(b"\xff\xfbOK")
        s = ThreadingHTTPServer(("127.0.0.1", 0), R)
        threading.Thread(target=s.serve_forever, daemon=True).start()
        base = "http://127.0.0.1:%d" % s.server_address[1]
        salvate = dict(radio.STAZIONI)
        try:
            for k, path in (("a", "/a"), ("c", "/c"), ("d", "/d"), ("e", "/e"), ("f", "/f")):
                radio.STAZIONI["t" + k] = {"nome": "prova", "url": base + path, "host": (r"127\.0\.0\.1",)}
            r, ct = radio.apri("ta")                                   # /a -> /b stesso host: seguito
            self.assertEqual((ct, r.read(), r.geturl()), ("audio/mpeg", b"\xff\xfbOK", base + "/b")); r.close()
            for k in ("c", "d", "e", "f"):                             # altro host / altra porta / giro / altro nome
                with self.assertRaises(urllib.error.HTTPError, msg=k) as cm:
                    radio.apri("t" + k)
                if k != "e":
                    self.assertIn("non ammesso", str(cm.exception))
        finally:
            radio.STAZIONI.clear(); radio.STAZIONI.update(salvate)
            s.shutdown()
        # dal server: un redirect rifiutato = 502 al telefono (non un proxy verso l'altro host)
        orig = radio.apri
        radio.apri = lambda sid: (_ for _ in ()).throw(urllib.error.HTTPError("http://evil.invalid/", 302, "redirect verso un host non ammesso", None, None))
        try:
            self.assertEqual(req("GET", self.url + "/radio/asp", self.sv)[0], 502)
        finally:
            radio.apri = orig
        self.assertTrue(self._aspetta(lambda: radio.attivi() == 0))


if __name__ == "__main__":
    unittest.main(verbosity=2)
