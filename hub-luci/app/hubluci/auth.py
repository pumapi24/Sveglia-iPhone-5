"""Token per client: solo l'hash SHA-256 e' salvato (secrets/tokens.json, 0600)."""
import hashlib
import hmac
import json
import os
import secrets
import time

from . import config

SCOPES = ("all", "sveglia")   # sveglia = solo i percorsi della Sveglia (vedi server.SVEGLIA_PATHS)


def _file():
    return config.path("secrets", "tokens.json")


def _hash(tok):
    return hashlib.sha256(tok.encode()).hexdigest()


def load():
    return config.load_json(_file(), {"tokens": []})


def _save(d):
    p = _file()
    os.makedirs(os.path.dirname(p), mode=0o700, exist_ok=True)
    tmp = p + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(d, f, indent=2)
    os.replace(tmp, p)


def add(name, scope="all"):
    if scope not in SCOPES:
        raise ValueError("scope deve essere uno tra %s" % (SCOPES,))
    d = load()
    if any(t["name"] == name for t in d["tokens"]):
        raise ValueError("esiste gia' un token chiamato %r" % name)
    tok = "hl_" + secrets.token_urlsafe(32)
    d["tokens"].append({"name": name, "scope": scope, "sha256": _hash(tok),
                        "created": time.strftime("%Y-%m-%d %H:%M:%S")})
    _save(d)
    return tok


def revoke(name):
    d = load()
    n = len(d["tokens"])
    d["tokens"] = [t for t in d["tokens"] if t["name"] != name]
    _save(d)
    return n - len(d["tokens"])


def lookup(tok):
    """Ritorna il record del token se valido, altrimenti None (confronto a tempo costante)."""
    if not tok:
        return None
    h = _hash(tok)
    found = None
    for t in load().get("tokens", []):
        if hmac.compare_digest(t["sha256"], h):
            found = t
    return found
