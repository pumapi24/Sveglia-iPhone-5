#!/usr/bin/env python3
"""Sintetizza i 6 suoni della sveglia (ORIGINALI: solo sinusoidi/FM calcolate qui, niente campioni, niente suoni Apple).
Formato: WAV PCM lineare 16 bit mono 16 kHz, 20 s ciascuno (limite iOS per UNNotificationSound: 30 s).
Uso: python3 tools/make_sounds.py   -> scrive Sveglia/Resources/sveglia_*.wav (deterministico)"""
import os, wave
import numpy as np

SR = 16000
DUR = 20.0
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sveglia", "Resources")
N = int(SR * DUR)
T = lambda d: np.arange(int(SR * d)) / SR

def nf(name, octave):  # frequenza di una nota (la4 = 440)
    names = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}
    return 440.0 * 2 ** ((names[name] + 12 * (octave - 4) - 9) / 12.0)

def env(n, attack, decay_tau, release=0.01):
    t = np.arange(n) / SR
    e = np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t / decay_tau)
    r = int(release * SR)
    if r and r < n: e[-r:] *= np.linspace(1, 0, r)
    return e

def bell(f, dur, amp=1.0, ratios=(1.0, 2.0, 2.76, 5.4), amps=(1.0, 0.45, 0.25, 0.1), tau=0.6, attack=0.004):
    t = T(dur); y = np.zeros_like(t)
    for r, a in zip(ratios, amps):
        y += a * np.sin(2 * np.pi * f * r * t) * np.exp(-t / (tau / (1 + 0.8 * (r - 1))))
    return amp * y * np.minimum(1.0, t / attack) * np.where(t > dur - 0.02, np.maximum(0, (dur - t) / 0.02), 1)

def fm_bell(f, dur, amp=1.0, ratio=3.5, index=3.0, tau=1.4):
    t = T(dur)
    idx = index * np.exp(-t / (tau * 0.5))
    y = np.sin(2 * np.pi * f * t + idx * np.sin(2 * np.pi * f * ratio * t)) * np.exp(-t / tau)
    return amp * y * np.minimum(1.0, t / 0.003) * np.where(t > dur - 0.03, np.maximum(0, (dur - t) / 0.03), 1)

def pluck(f, dur, amp=1.0, partials=((1, 1.0, 0.5), (4, 0.35, 0.18), (10, 0.08, 0.07)), attack=0.003):
    t = T(dur); y = np.zeros_like(t)
    for r, a, tau in partials: y += a * np.sin(2 * np.pi * f * r * t) * np.exp(-t / tau)
    return amp * y * np.minimum(1.0, t / attack) * np.where(t > dur - 0.02, np.maximum(0, (dur - t) / 0.02), 1)

def beep(f, dur, amp=1.0):
    t = T(dur); e = np.sin(np.pi * np.minimum(1.0, np.minimum(t, dur - t) / 0.02) / 2) ** 2
    return amp * e * (np.sin(2 * np.pi * f * t) + 0.12 * np.sin(2 * np.pi * 2 * f * t))

def pad(f, dur, amp=1.0, attack=0.6, release=1.0):
    t = T(dur); y = np.zeros_like(t)
    for d in (-0.003, 0.0, 0.004):
        y += np.sin(2 * np.pi * f * (1 + d) * t) + 0.3 * np.sin(2 * np.pi * 2 * f * (1 + d) * t)
    e = np.minimum(1.0, t / attack) * np.minimum(1.0, (dur - t) / release)
    return amp * y / 4.0 * np.clip(e, 0, 1)

def put(buf, start, snd):
    i = int(start * SR); j = min(len(buf), i + len(snd))
    if i < len(buf): buf[i:j] += snd[: j - i]

def finish(buf, peak=0.80):
    buf = buf - np.mean(buf)
    buf = buf / max(1e-9, np.max(np.abs(buf))) * peak
    fo = int(0.5 * SR); buf[-fo:] *= np.linspace(1, 0, fo) ** 2
    fi = int(0.01 * SR); buf[:fi] *= np.linspace(0, 1, fi)
    return buf

def s_campanelli():  # arpeggio di campanelli (pentatonica di do), su e giu', sempre piu' presente
    b = np.zeros(N); up = [("C", 5), ("E", 5), ("G", 5), ("A", 5), ("C", 6)]
    for k in range(6):
        seq = up if k % 2 == 0 else up[::-1][1:] + [("G", 5)]
        base = k * 3.3; g = 0.55 + 0.09 * k
        for i, (n, o) in enumerate(seq): put(b, base + i * 0.32, bell(nf(n, o), 2.2, g * (0.8 + 0.05 * i)))
    return b

def s_bip():  # bip morbidi a gruppi di tre, volume crescente
    b = np.zeros(N)
    for k in range(10):
        g = 0.30 + 0.07 * k
        for i in range(3): put(b, k * 2.0 + 0.05 + i * 0.30, beep(nf("B", 5), 0.16, g))
    return b

def s_alba():  # tono che sale: arpeggio ascendente su accordo morbido, ogni frase piu' alta e piena
    b = np.zeros(N); notes = [("C", 4), ("E", 4), ("G", 4), ("C", 5), ("E", 5), ("G", 5), ("C", 6)]
    for k in range(5):
        base = k * 4.0; g = 0.5 + 0.12 * k
        put(b, base, pad(nf("C", 3), 4.0, 0.5 * g)); put(b, base, pad(nf("G", 3), 4.0, 0.35 * g))
        for i, (n, o) in enumerate(notes): put(b, base + 0.25 + i * 0.42, pad(nf(n, o), 1.1, g * (0.5 + 0.08 * i), 0.05, 0.7))
    return b

def s_campana():  # campana FM: due rintocchi alternati (la e mi), coda lunga
    b = np.zeros(N)
    for k in range(10):
        f = nf("A", 4) if k % 2 == 0 else nf("E", 4)
        put(b, k * 2.0, fm_bell(f, 3.2, 0.55 + 0.04 * k, 3.5, 2.6, 1.3))
    return b

def s_carillon():  # carillon / carica a molla: melodia originale in re maggiore, 6/8
    mel = [("F#", 5), ("A", 5), ("D", 6), ("B", 5), ("G", 5), ("B", 5), ("E", 6), ("C#", 6),
           ("A", 5), ("C#", 6), ("F#", 6), ("E", 6), ("D", 6), ("A", 5), ("F#", 5), ("D", 5)]
    b = np.zeros(N); step = 0.24
    for k in range(4):
        base = k * 5.0
        for i, (n, o) in enumerate(mel): put(b, base + i * step, bell(nf(n, o), 1.4, 0.65 + 0.06 * k, (1.0, 2.0, 4.0), (1.0, 0.3, 0.1), 0.35))
        put(b, base + 16 * step, bell(nf("D", 6), 1.0, 0.7 + 0.06 * k, (1.0, 2.0, 4.0), (1.0, 0.3, 0.1), 0.5))
    return b

def s_marimba():  # marimba morbida: arpeggio di la minore su e giu'
    b = np.zeros(N); a = [("A", 4), ("C", 5), ("E", 5), ("A", 5), ("E", 5), ("C", 5)]
    for k in range(6):
        base = k * 3.3; g = 0.6 + 0.07 * k
        for r in range(2):
            for i, (n, o) in enumerate(a): put(b, base + r * 1.5 + i * 0.22, pluck(nf(n, o), 0.9, g))
    return b

SOUNDS = [("campanelli", "Campanelli", s_campanelli), ("bip", "Bip dolce", s_bip), ("alba", "Alba", s_alba),
          ("campana", "Campana", s_campana), ("carillon", "Carillon", s_carillon), ("marimba", "Marimba", s_marimba)]

def main():
    for key, name, fn in SOUNDS:
        y = finish(fn())
        pcm = (np.clip(y, -1, 1) * 32767).astype("<i2")
        path = os.path.join(OUT, "sveglia_%s.wav" % key)
        with wave.open(path, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
        print("%-24s %-11s %5.1f s %7d byte  picco %.2f  rms %.3f" % (os.path.basename(path), name, len(y) / SR,
              os.path.getsize(path), np.max(np.abs(y)), np.sqrt(np.mean(y ** 2))))

def silence():
    """sveglia_silenzio.wav (1.0.7): suono di mantenimento (keep-alive) in ripetizione, 1 s a 8 kHz, mono 16 bit.
    Non e' silenzio digitale puro ma rumore di +-1 LSB (circa -90 dBFS, inudibile): cosi' iOS non lo scambia per
    "niente da riprodurre". Deterministico (seme fisso). Non e' una delle 6 suonerie e non compare nell'elenco."""
    rng = np.random.RandomState(7)
    pcm = rng.randint(-1, 2, size=8000).astype("<i2")
    path = os.path.join(OUT, "sveglia_silenzio.wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(pcm.tobytes())
    print("%-24s keep-alive   1.0 s %7d byte  +-1 LSB" % (os.path.basename(path), os.path.getsize(path)))

if __name__ == "__main__":
    main()
    silence()
