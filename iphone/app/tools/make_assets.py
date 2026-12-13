"""Genera icona e immagine di avvio dell'app (tutto disegnato qui, nessuna risorsa esterna).
Uso: python3 tools/make_assets.py  (serve /tmp/leather.ppm creato da leather_dump)."""
import math, os, subprocess, sys
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, "..", "Sveglia", "Resources")

def leather():
    exe = "/tmp/leather_dump"
    subprocess.check_call(["gcc", "-O2", "-o", exe, os.path.join(HERE, "leather_dump.c"),
                           os.path.join(HERE, "..", "Sveglia", "Sources", "SVLeather.c"), "-lm"])
    subprocess.check_call([exe, "/tmp/leather.ppm"])
    return Image.open("/tmp/leather.ppm").convert("RGB")

def tiled(tile, w, h):
    im = Image.new("RGB", (w, h))
    for y in range(0, h, tile.height):
        for x in range(0, w, tile.width):
            im.paste(tile, (x, y))
    return im

def vignette(im, cy=0.85 * 0.5, k=0.62):
    w, h = im.size
    mask = Image.new("L", (w, h))
    px = mask.load()
    cx, cyy, rad = w / 2, h * cy, math.hypot(w, h) * k
    for y in range(h):
        for x in range(w):
            t = min(1.0, math.hypot(x - cx, y - cyy) / rad)
            a = 0.35 * (t / 0.6) if t < 0.6 else 0.35 + 0.5 * (t - 0.6) / 0.4
            px[x, y] = int(255 * a)
    return Image.composite(Image.new("RGB", (w, h)), im, mask)

def icon(tile, n):
    s = 4 * n                                  # disegno grande poi riduco (antialias)
    im = vignette(tiled(tile.resize((tile.width * 2, tile.height * 2)), s, s), cy=0.5, k=0.75)
    d = ImageDraw.Draw(im)
    r = int(s * 0.36); c = s // 2
    for i in range(r, 0, -1):                  # quadrante argento a gradiente
        t = i / r
        v = int(235 - 70 * t + 25 * (1 - t))
        d.ellipse([c - i, c - i, c + i, c + i], fill=(v, v, v + 2))
    d.ellipse([c - r, c - r, c + r, c + r], outline=(70, 72, 77), width=max(2, s // 80))
    for k in range(12):                        # tacche
        a = k * math.pi / 6
        r1, r2 = r * 0.78, r * (0.92 if k % 3 else 0.68)
        d.line([c + r1 * math.sin(a), c - r1 * math.cos(a), c + r2 * math.sin(a), c - r2 * math.cos(a)],
               fill=(40, 42, 46), width=max(2, s // 60))
    d.line([c, c, c + r * 0.38 * math.sin(math.radians(300)), c - r * 0.38 * math.cos(math.radians(300))],
           fill=(30, 32, 36), width=s // 28)
    d.line([c, c, c, c - r * 0.62], fill=(30, 32, 36), width=s // 40)
    d.ellipse([c - s // 40, c - s // 40, c + s // 40, c + s // 40], fill=(30, 32, 36))
    return im.resize((n, n), Image.LANCZOS)

def main():
    tile = leather()
    for pt, sc in ((29, 2), (40, 2), (60, 2)):
        icon(tile, pt * sc).save(os.path.join(RES, "Icon-%d@2x.png" % pt))
    # app solo orizzontale: l'iPhone vuole comunque un'immagine 640x1136 (verticale),
    # quindi disegno lo sfondo in orizzontale 1136x640 e lo ruoto di 90 gradi in senso orario
    # (in LandscapeRight, tasto Home a destra, il lato alto dell'immagine finisce in alto).
    launch = vignette(tiled(tile, 1136, 640)).rotate(-90, expand=True)
    launch.save(os.path.join(RES, "Default-568h@2x.png"))
    print("ok")

if __name__ == "__main__":
    main()
