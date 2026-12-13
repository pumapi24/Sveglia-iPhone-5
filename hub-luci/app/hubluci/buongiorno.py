"""Buongiorno parlato: testo (ora della sveglia, giorno, meteo Open-Meteo, promemoria appuntamenti) e voce (TTS via Aperture).

- Il testo si compone qui, senza modelli di linguaggio (niente costi, niente sorprese).
- La voce: Gemini TTS attraverso Aperture/myapi (nessuna chiave qui: Aperture autentica il nodo Tailscale).
  Il TTS impiega 1-3 minuti, quindi l'audio si prepara PRIMA della sveglia (vedi Mattino) e si tiene in memoria.
- Nessun calendario: al suo posto un promemoria fisso («E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi.»).
"""
import base64
import io
import json
import threading
import time
import urllib.request
import wave
from datetime import datetime, timedelta


NUM = ["zero", "uno", "due", "tre", "quattro", "cinque", "sei", "sette", "otto", "nove", "dieci",
       "undici", "dodici", "tredici", "quattordici", "quindici", "sedici", "diciassette", "diciotto", "diciannove"]
DECINE = {20: "venti", 30: "trenta", 40: "quaranta", 50: "cinquanta"}
GIORNI = ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"]
MESI = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto",
        "settembre", "ottobre", "novembre", "dicembre"]
# codici WMO di Open-Meteo -> descrizione
METEO = {0: "cielo sereno", 1: "cielo quasi sereno", 2: "cielo poco nuvoloso", 3: "cielo coperto",
         45: "nebbia", 48: "nebbia con brina", 51: "pioviggine leggera", 53: "pioviggine", 55: "pioviggine intensa",
         56: "pioviggine gelata", 57: "pioviggine gelata", 61: "pioggia debole", 63: "pioggia", 65: "pioggia forte",
         66: "pioggia gelata", 67: "pioggia gelata", 71: "neve debole", 73: "neve", 75: "neve forte", 77: "nevischio",
         80: "rovesci di pioggia", 81: "rovesci di pioggia", 82: "rovesci forti", 85: "rovesci di neve",
         86: "rovesci di neve forti", 95: "temporale", 96: "temporale con grandine", 99: "temporale con grandine"}


def numero(n):
    n = int(n)
    if n < 0:
        return "meno " + numero(-n)
    if n < 20:
        return NUM[n]
    if n < 60:
        d, u = divmod(n, 10)
        base = DECINE[d * 10]
        if u == 0:
            return base
        if u in (1, 8):
            base = base[:-1]                      # ventuno, ventotto
        w = NUM[u]
        return base + ("tré" if u == 3 else w)
    if n < 100:
        dec = {60: "sessanta", 70: "settanta", 80: "ottanta", 90: "novanta"}[n // 10 * 10]
        u = n % 10
        if u == 0:
            return dec
        return (dec[:-1] if u in (1, 8) else dec) + ("tré" if u == 3 else NUM[u])
    return str(n)


def ora_parlata(dt):
    h, m = dt.hour, dt.minute
    if h == 0:
        s = "È mezzanotte"
    elif h == 12:
        s = "È mezzogiorno"
    elif h == 1:
        s = "È l'una"
    else:
        s = "Sono le " + numero(h)
    if m == 0:
        return s + " in punto"
    if m == 15:
        return s + " e un quarto"
    if m == 30:
        return s + " e mezza"
    return s + " e " + numero(m)


def ora_sveglia(h, m):
    """'delle sette e dieci', 'dell'una', 'di mezzogiorno': per «La sveglia ___ è appena suonata»."""
    if h == 0:
        base = "di mezzanotte"
    elif h == 12:
        base = "di mezzogiorno"
    elif h == 1:
        base = "dell'una"
    else:
        base = "delle " + numero(h)
    if m == 0:
        return base
    return base + " e " + ("mezza" if m == 30 else "un quarto" if m == 15 else numero(m))


def ora_breve(dt):
    base = "all'una" if dt.hour == 1 else "a mezzogiorno" if dt.hour == 12 else "alle " + numero(dt.hour)
    if dt.minute == 0:
        return base
    m = dt.minute
    return base + " e " + ("mezza" if m == 30 else "un quarto" if m == 15 else numero(m))


PROMEMORIA = "E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi."

# Istruzione di stile per il TTS (Gemini legge il testo seguendola; non la pronuncia).
STILE_TTS = ("Leggi in italiano con voce calda, calma e affettuosa, come una persona cara che ti sveglia con dolcezza "
             "al mattino: tono morbido e sereno per tutto il messaggio, senza fretta. "
             "La frase sugli appuntamenti dilla con particolare dolcezza, come un consiglio gentile e non come un ordine. "
             "Ecco il testo: ")


class Buongiorno:
    def __init__(self, cfg, tz, log=print):
        self.cfg = cfg
        self.tz = tz
        self.log = log
        b = cfg.get("buongiorno", {})
        self.lat, self.lon = b.get("lat", [LAT]), b.get("lon", [LON])   # [CITTA] ([CITTA]), GeoNames [GEONAMES_ID]
        self.luogo = b.get("luogo", "[CITTA]")
        self.nome = b.get("nome", "[NOME]")
        self.tts_url = b.get("tts_url", "http://[IP_TAILSCALE_TTS]")
        self.tts_model = b.get("tts_modello", "gemini-2.5-flash-preview-tts")
        self.tts_voice = b.get("tts_voce", "Vindemiatrix")
        self.tts_stile = b.get("tts_stile", STILE_TTS)
        self.lock = threading.Lock()
        self.cache = None          # {"per": epoch dell'ora detta, "testo":..., "wav": bytes, "creato": epoch}
        self.busy = False
        self.last_error = None

    # ---- dati ---------------------------------------------------------
    def meteo(self):
        url = ("https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s"
               "&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,"
               "precipitation_probability_max,weather_code&timezone=Europe%%2FZurich&forecast_days=1"
               % (self.lat, self.lon))
        with urllib.request.urlopen(url, timeout=8) as r:
            return json.loads(r.read().decode())

    # ---- testo --------------------------------------------------------
    def testo(self, quando=None, meteo=None, ora=None):
        """`quando`: giorno (e ora) della suoneria; `ora`: (ore, minuti) della sveglia da dire
        (default: l'ora di `quando`; senza nessuno dei due: «La sveglia e' appena suonata»)."""
        now = quando or datetime.now(self.tz)
        if ora is None and quando is not None:
            ora = (quando.hour, quando.minute)
        parti = ["Buongiorno %s." % self.nome if self.nome else "Buongiorno.",
                 "La sveglia %s è appena suonata." % ora_sveglia(*ora) if ora else "La sveglia è appena suonata.",
                 "Oggi è %s %s %s." % (GIORNI[now.weekday()], numero(now.day) if now.day != 1 else "primo", MESI[now.month - 1])]
        try:
            m = meteo if meteo is not None else self.meteo()
            cur, d = m["current"], m["daily"]
            t = round(cur["temperature_2m"])
            desc = METEO.get(int(cur.get("weather_code", -1)), "")
            gradi = "un grado" if t == 1 else "meno un grado" if t == -1 else "%s gradi" % numero(t)
            parti.append("A %s ci sono %s%s." % (self.luogo, gradi, (", " + desc) if desc else ""))
            tmax, tmin = round(d["temperature_2m_max"][0]), round(d["temperature_2m_min"][0])
            s = "Oggi massima %s, minima %s" % (numero(tmax), numero(tmin))
            pp = d.get("precipitation_probability_max", [None])[0]
            if pp is not None:
                pp = int(pp)
                if pp >= 60:
                    s += ", probabile pioggia: prendi l'ombrello"
                elif pp >= 30:
                    s += ", possibile qualche goccia"
                else:
                    s += ", pioggia poco probabile"
            parti.append(s + ".")
        except Exception as e:                      # noqa: BLE001
            self.log("buongiorno: meteo non disponibile (%s)" % type(e).__name__)
        parti.append(PROMEMORIA)
        parti.append("Buona giornata!")
        return " ".join(parti)

    # ---- voce ---------------------------------------------------------
    def tts(self, testo):
        body = {"contents": [{"parts": [{"text": self.tts_stile + testo}]}],
                "generationConfig": {"responseModalities": ["AUDIO"],
                                     "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": self.tts_voice}}}}}
        url = "%s/v1beta/models/%s:generateContent" % (self.tts_url.rstrip("/"), self.tts_model)
        req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
        t0 = time.time()
        with urllib.request.urlopen(req, timeout=300) as r:
            d = json.loads(r.read().decode())
        part = d["candidates"][0]["content"]["parts"][0]["inlineData"]
        mime = part.get("mimeType", "")
        rate = 24000
        if "rate=" in mime:
            rate = int(mime.split("rate=")[1].split(";")[0])
        pcm = base64.b64decode(part["data"])
        buf = io.BytesIO()
        w = wave.open(buf, "wb")
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm)
        w.close()
        u = d.get("usageMetadata", {})
        self.log(json.dumps({"evento": "tts", "secondi": round(time.time() - t0, 1), "audio_s": round(len(pcm) / (2 * rate), 1),
                             "token_in": u.get("promptTokenCount"), "token_audio": u.get("candidatesTokenCount")}))
        return buf.getvalue()

    def prepara(self, per_epoch, ora=None):
        """Prepara testo + voce per la suoneria `per_epoch` (in un thread: il TTS e' lento).
        `ora`: (ore, minuti) della sveglia da dire (per un posticipo, quella originale)."""
        with self.lock:
            if self.busy:
                return False
            if self.cache and self.cache["per"] == per_epoch:
                return False
            self.busy = True

        def run():
            try:
                quando = datetime.fromtimestamp(per_epoch, self.tz)
                testo = self.testo(quando, ora=ora)
                wav = self.tts(testo)
                with self.lock:
                    self.cache = {"per": per_epoch, "ora": ora, "testo": testo, "wav": wav, "creato": time.time()}
                    self.last_error = None
            except Exception as e:                  # noqa: BLE001
                self.last_error = "%s" % type(e).__name__
                self.log("buongiorno: preparazione fallita (%s)" % type(e).__name__)
            finally:
                with self.lock:
                    self.busy = False
        threading.Thread(target=run, daemon=True).start()
        return True

    def audio_valido(self, now=None):
        """L'audio pronto e' ancora giusto (l'ora detta e' entro 6 minuti da adesso)?"""
        now = now or time.time()
        c = self.cache
        return bool(c and c.get("wav") and -120 <= now - c["per"] <= 360)

    def stato(self):
        now = time.time()
        c = self.cache
        if self.audio_valido(now):
            return {"testo": c["testo"], "audio": True, "byte": len(c["wav"])}
        ora = c.get("ora") if c and -120 <= now - c["per"] <= 360 else None
        return {"testo": self.testo(ora=ora), "audio": False, "in_preparazione": self.busy}

    def wav(self):
        return self.cache["wav"] if self.audio_valido() else None
