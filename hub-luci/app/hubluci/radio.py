"""Radio internet per i "suoni per dormire": il hub fa da ponte (l'iPhone sull'hotspot non esce su Internet).
Solo stazioni nell'elenco (niente proxy aperto). MP3, compatibile con iOS 10.

0.3.5:
- Posti: MAX_ASCOLTI = 4 (il player di iOS apre 2 connessioni per ogni avvio: un cambio stazione = 2 vecchie + 2 nuove).
  Se i posti sono pieni e il client che chiede ha gia' flussi aperti, si chiede al SUO flusso piu' vecchio di fermarsi
  e si aspetta al massimo ATTESA_POSTO secondi che il posto si liberi (cambi rapidi in fila: nessun 429).
  I flussi di altri client non vengono mai toccati: se il pieno e' di altri, 429 subito. Mai piu' di MAX_ASCOLTI flussi.
- Redirect (nota Revisan n.3): urllib li seguiva verso qualsiasi host. Ora si segue un redirect solo verso un host
  ammesso per QUELLA stazione ("host", espressioni regolari intere), porta standard (o quella dell'URL della stazione), http/https, al massimo 3 salti.
  Radio Swiss Classic ne ha bisogno: https://stream.srg-ssr.ch -> http://stream.srg-ssr.ch -> http://livestreaming-node-N.srg-ssr.ch
  (provato dal container il 5 dic 2026)."""
import re
import threading
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse

STAZIONI = {
    "swissclassic": {"nome": "Radio Swiss Classic", "url": "https://stream.srg-ssr.ch/m/rsc_it/mp3_128",
                     "host": (r"stream\.srg-ssr\.ch", r"livestreaming-node-[0-9]{1,3}\.srg-ssr\.ch")},
    "asp": {"nome": "Ambient Sleeping Pill", "url": "https://radio.stereoscenic.com/asp-h",    # 0.3.4: al posto di Rai Radio 3; MP3 256 kbps
            "host": (r"radio\.stereoscenic\.com",)},
}
MAX_ASCOLTI = 4
ATTESA_POSTO = 3.0
MAX_REDIRECT = 3
_cond = threading.Condition()
_attivi = []                     # flussi aperti (Ascolto)


def elenco():
    return [{"id": k, "nome": v["nome"]} for k, v in STAZIONI.items()]


def host_ammesso(sid, url):
    """True se url (http/https, porta standard) punta a un host ammesso per la stazione sid."""
    u = urlparse(url)
    try:
        port = u.port
    except ValueError:
        return False
    if u.scheme not in ("http", "https") or not u.hostname or u.username or u.password:
        return False
    if port not in (None, 80, 443, urlparse(STAZIONI[sid]["url"]).port):
        return False
    h = u.hostname.lower().rstrip(".")
    return any(re.fullmatch(p, h) for p in STAZIONI[sid]["host"])


class _SoloElenco(urllib.request.HTTPRedirectHandler):
    max_redirections = MAX_REDIRECT

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        sid = getattr(req, "hub_stazione", None)
        if sid is None or not host_ammesso(sid, newurl):
            raise urllib.error.HTTPError(newurl, code, "redirect verso un host non ammesso", headers, fp)
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None:
            new.hub_stazione = sid
        return new


_OPENER = urllib.request.build_opener(_SoloElenco)


def apri(sid):
    """-> (risposta urllib, content-type) oppure eccezione KeyError/OSError (anche per un redirect non ammesso)."""
    st = STAZIONI[sid]
    if not host_ammesso(sid, st["url"]):
        raise urllib.error.URLError("stazione configurata male")
    req = urllib.request.Request(st["url"], headers={"User-Agent": "hub-luci/radio", "Icy-MetaData": "0"})
    req.hub_stazione = sid
    r = _OPENER.open(req, timeout=15)
    return r, r.headers.get("Content-Type", "audio/mpeg").split(";")[0]


class Ascolto:
    """Un flusso aperto. stop si accende quando un flusso piu' nuovo dello stesso client ha bisogno del posto."""
    def __init__(self, client):
        self.client = client
        self.t0 = time.monotonic()
        self.stop = threading.Event()


def prendi(client, attesa=None):
    """Posto per un nuovo flusso -> Ascolto, oppure None (rispondere 429)."""
    fine = time.monotonic() + (ATTESA_POSTO if attesa is None else attesa)
    with _cond:
        while len(_attivi) >= MAX_ASCOLTI:
            propri = [a for a in _attivi if a.client == client]
            if not propri:
                return None                                  # pieno di flussi di altri: non si toccano
            vivi = [a for a in propri if not a.stop.is_set()]
            if vivi:
                min(vivi, key=lambda a: a.t0).stop.set()     # il proprio piu' vecchio lascia il posto
            resto = fine - time.monotonic()
            if resto <= 0:
                return None
            _cond.wait(resto)
        a = Ascolto(client)
        _attivi.append(a)
        return a


def libera(a):
    with _cond:
        if a in _attivi:
            _attivi.remove(a)
        _cond.notify_all()


def attivi():
    with _cond:
        return len(_attivi)
