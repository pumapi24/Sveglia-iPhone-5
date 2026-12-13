"""Suoni per dormire della Sveglia: dalla 1.1.3 questo script genera SOLO rumore.wav (rumore bianco morbido, SINTETICO:
nessuna registrazione, nessun diritto d'autore). pioggia.wav e mare.wav NON si rigenerano piu': sono registrazioni
CC0 gia' elaborate, copiate in Sveglia/layout/.../suoni (fonti e licenze: LEGGIMI.txt, README-TECNICO.md, SUONI-FONTI.txt).
Le funzioni pioggia() e mare() restano qui solo come storia delle versioni 1.1.0-1.1.2 e NON vengono scritte.
Filtri nel dominio della frequenza (FFT): il risultato e' periodico, quindi il file si ripete senza scatti.
Uscita: Sveglia/layout/var/mobile/Library/Sveglia/suoni/*.wav (22,05 kHz, mono, 16 bit). Sul telefono finiscono in /var
(partizione dati), non nella partizione di sistema. Riproducibile: seme fisso."""
import os
import wave
import numpy as np

SR = 22050
SEC = 40
N = SR * SEC
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sveglia", "layout", "var", "mobile", "Library",
                   "Sveglia", "suoni")
rng = np.random.default_rng(20261205)
f = np.fft.rfftfreq(N, 1 / SR)


def shaped(gain):
    """rumore bianco -> spettro moltiplicato per gain(f) (circolare: loop perfetto)"""
    X = np.fft.rfft(rng.standard_normal(N))
    g = gain(np.maximum(f, 1.0))
    g[0] = 0.0
    return np.fft.irfft(X * g, N)


def band(lo, hi, slope=0.0, order=2):
    def g(x):
        hp = 1 / np.sqrt(1 + (lo / x) ** (2 * order)) if lo else 1.0
        lp = 1 / np.sqrt(1 + (x / hi) ** (2 * order)) if hi else 1.0
        return hp * lp * x ** (-slope)
    return g


def norm(x, rms_db):
    x = x - x.mean()
    x = x * (10 ** (rms_db / 20) / np.sqrt(np.mean(x ** 2)))
    peak = np.max(np.abs(x))
    if peak > 0.9:
        x *= 0.9 / peak
    return x


def periodic_env(periods_s, depths, phase_seed):
    t = np.arange(N) / SR
    r = np.random.default_rng(phase_seed)
    e = np.ones(N)
    for p, d in zip(periods_s, depths):
        k = max(1, round(SEC / p))            # periodo intero nel loop -> inviluppo continuo al giro
        e *= 1 + d * np.sin(2 * np.pi * k * t / SEC + r.uniform(0, 2 * np.pi))
    return e / e.max()


def rumore():
    # bianco "morbido": piatto fino a ~6 kHz, poi scende (meno sibilante)
    return norm(shaped(band(40, 6000, 0.0, 1)), -20)


def pioggia():
    base = shaped(band(300, 7000, 0.5, 1))                       # fruscio rosa
    base *= periodic_env([20, 8, 5], [0.12, 0.08, 0.05], 1)
    # gocce: impulsi brevi sparsi (circolari), filtrati verso l'acuto
    drops = np.zeros(N)
    n = int(SEC * 90)
    pos = rng.integers(0, N, n)
    amp = rng.lognormal(0, 0.7, n) * rng.choice([-1, 1], n)
    np.add.at(drops, pos, amp)
    kernel_len = int(0.012 * SR)
    k = np.zeros(N)
    k[:kernel_len] = np.exp(-np.arange(kernel_len) / (0.0025 * SR)) * rng.standard_normal(kernel_len)
    drops = np.fft.irfft(np.fft.rfft(drops) * np.fft.rfft(k) * band(1500, 9000, 0, 1)(np.maximum(f, 1.0)), N)
    mix = norm(base, -22) + norm(drops, -30)
    return norm(mix, -21)


def mare():
    deep = shaped(band(30, 900, 1.0, 1))                         # rombo (marrone)
    wash = shaped(band(500, 6000, 0.3, 1))                       # risacca (sciabordio)
    swell = periodic_env([10, 8, 40 / 3], [0.9, 0.35, 0.25], 2) ** 2
    t = np.arange(N) / SR
    lag = np.roll(swell, int(1.2 * SR))                          # la risacca arriva un po' dopo l'onda
    mix = norm(deep * (0.35 + 0.65 * swell), -22) + norm(wash * (0.15 + 0.85 * lag ** 1.5), -26)
    return norm(mix, -21)


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    pcm = np.clip(np.round(x * 32767), -32768, 32767).astype("<i2")
    p = os.path.join(OUT, name)
    with wave.open(p, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    # controllo del giro: salto tra ultimo e primo campione piccolo come quelli interni
    jump = abs(int(pcm[0]) - int(pcm[-1]))
    typ = np.percentile(np.abs(np.diff(pcm.astype(int))), 99.9)
    print("%-12s %7d byte  rms %.1f dBFS  salto al giro %d (99,9%% interno %d)"
          % (name, os.path.getsize(p), 20 * np.log10(np.sqrt(np.mean(x ** 2))), jump, typ))
    assert jump <= typ, name


if __name__ == "__main__":
    # Il seme e' unico e condiviso: per avere lo STESSO rumore.wav delle versioni 1.1.0-1.1.2 si consumano le stesse
    # estrazioni casuali che facevano pioggia e mare (risultati scartati, niente scritto).
    pioggia(); mare()
    write("rumore.wav", rumore())
