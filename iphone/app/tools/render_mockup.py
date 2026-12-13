"""MOCKUP della grafica (non e' uno screenshot del telefono).
Pelle: stesso codice C dell'app (SVLeather.c). Misure, colori e gradienti: copiati da
SVStyle.h, SVBackgroundView.m, SVMetalButton.m, SVClockViewController.m, SVSettingsViewController.m.
Solo orizzontale (568 x 320 punti = 1136 x 640 pixel).
Font: Inter al posto di San Francisco (il font di iOS non c'e' sul box)."""
import math, os, subprocess
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "mockup")
S = 2                                     # retina @2x come iPhone 5
INTER = "/usr/share/fonts/truetype/sand-box/google/Inter/Inter-VariableFont_opsz,wght.ttf"
M, STITCH, GAP, RAD, NIGHT = 24, 9, 14, 12, 0.62
BTN_H, BTN_W_MAX, BTN_BOTTOM = 52, 230, 18
CLOCK_W, DATE_W = 300, 400          # UIFontWeightLight / UIFontWeightRegular (1.0.0: Thin 100 / Light 300)
OKC, WARN, ERR, TEXT, DIM = (160, 214, 160), (232, 196, 106), (236, 140, 124), (196, 198, 202), (120, 122, 126)

def font(size, wght):
    f = ImageFont.truetype(INTER, int(size * S))
    try: f.set_variation_by_axes([14 if size < 20 else 32, wght])
    except Exception: pass
    return f

def leather_tile():
    exe = "/tmp/leather_dump"
    subprocess.check_call(["gcc", "-O2", "-o", exe, os.path.join(HERE, "leather_dump.c"),
                           os.path.join(HERE, "..", "Sveglia", "Sources", "SVLeather.c"), "-lm"])
    subprocess.check_call([exe, "/tmp/leather.ppm"])
    return Image.open("/tmp/leather.ppm").convert("RGB")

def background(w, h, tile):
    im = Image.new("RGB", (w, h))
    for y in range(0, h, tile.height):
        for x in range(0, w, tile.width):
            im.paste(tile, (x, y))
    # vignettatura radiale: 0 -> 0.35 (60%) -> 0.85 (100%), centro a 0.85*meta' altezza
    small = Image.new("L", (w // 4, h // 4)); px = small.load()
    cx, cy, rad = w / 2, h / 2 * 0.85, math.hypot(w, h) * 0.62
    for y in range(small.height):
        for x in range(small.width):
            t = min(1, math.hypot(x * 4 - cx, y * 4 - cy) / rad)
            a = 0.35 * t / 0.6 if t < 0.6 else 0.35 + 0.5 * (t - 0.6) / 0.4
            px[x, y] = int(255 * a)
    im = Image.composite(Image.new("RGB", (w, h)), im, small.resize((w, h), Image.BILINEAR))
    d = ImageDraw.Draw(im)
    r = STITCH * S
    d.rounded_rectangle([r, r + S, w - r, h - r + S], 16 * S, outline=(0, 0, 0), width=3)
    # cucitura tratteggiata 6/4 pt
    pts = rounded_path(r, r, w - r, h - r, 16 * S)
    dash(d, pts, 6 * S, 4 * S, (140, 133, 120), int(1.2 * S + 0.5))
    return im

def rounded_path(x0, y0, x1, y1, rr, steps=12):
    p = []
    for cx, cy, a0 in ((x1 - rr, y0 + rr, -90), (x1 - rr, y1 - rr, 0), (x0 + rr, y1 - rr, 90), (x0 + rr, y0 + rr, 180)):
        for i in range(steps + 1):
            a = math.radians(a0 + 90 * i / steps)
            p.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    p.append(p[0]); return p

def dash(d, pts, on, off, col, wid):
    acc, draw = 0.0, True
    for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
        seg = math.hypot(xb - xa, yb - ya); pos = 0.0
        while pos < seg:
            lim = on if draw else off
            step = min(lim - acc, seg - pos)
            if draw:
                t0, t1 = pos / seg, (pos + step) / seg
                d.line([xa + (xb - xa) * t0, ya + (yb - ya) * t0, xa + (xb - xa) * t1, ya + (yb - ya) * t1], fill=col, width=wid)
            pos += step; acc += step
            if acc >= lim: acc, draw = 0.0, not draw

def vgrad(w, h, stops):
    g = Image.new("RGB", (1, h)); px = g.load()
    for y in range(h):
        t = y / max(1, h - 1)
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / (t1 - t0) if t1 > t0 else 0
                px[0, y] = tuple(int(255 * (a + (b - a) * k)) for a, b in zip(c0, c1)); break
        else:
            px[0, y] = tuple(int(255 * c) for c in (stops[0][1] if t < stops[0][0] else stops[-1][1]))
    return g.resize((w, h))

def metal_button(im, x, y, w, h, title, sub=None, tsize=19, spinner=False, dim=False):
    before = im.copy() if dim else None
    _metal(im, x, y, w, h, title, sub, tsize, spinner)
    if dim:                                     # disattivato durante l'attesa: alpha 0.55
        im.paste(Image.blend(before, im, 0.55))

def _metal(im, x, y, w, h, title, sub, tsize, spinner):
    x, y, w, h = [int(v * S) for v in (x + 3, y + 3, w - 6, h - 8)]
    shadow = Image.new("L", im.size); ImageDraw.Draw(shadow).rounded_rectangle([x, y + 3 * S, x + w, y + h + 3 * S], RAD * S, fill=230)
    im.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(5)))
    body = vgrad(w, h, [(0, (.96, .96, .97)), (.48, (.80, .81, .83)), (.52, (.70, .71, .74)), (1, (.89, .90, .91))])
    s = 12345; px = body.load()
    for yy in range(0, h):                      # spazzolatura: stesso LCG e stesse alfa del codice
        s = (s * 1664525 + 1013904223) & 0xffffffff
        a = ((s >> 8) & 0xff) / 255 * 0.07; light = (s >> 20) & 1
        for xx in range(w):
            c = px[xx, yy]
            px[xx, yy] = tuple(int(v + ((255 if light else 0) - v) * a) for v in c)
    mask = Image.new("L", (w, h)); ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], RAD * S, fill=255)
    im.paste(body, (x, y), mask)
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([x, y, x + w, y + h], RAD * S, outline=(70, 72, 77), width=S)
    d.rounded_rectangle([x + 3, y + 3, x + w - 3, y + h - 3], RAD * S - 3, outline=(235, 236, 238), width=S)
    if spinner:
        sx, sy = x + w / 2, y + h / 2 - S
        for k in range(12):
            a = k * math.pi / 6; c = 60 + 12 * k
            d.line([sx + 4 * S * math.cos(a), sy + 4 * S * math.sin(a), sx + 9 * S * math.cos(a), sy + 9 * S * math.sin(a)], fill=(c, c, c + 2), width=S + 1)
        return
    ft, fs = font(tsize, 600), font(12, 500)
    tb = d.textbbox((0, 0), title, font=ft); th = tb[3] - tb[1]
    sh = 0
    if sub: sb = d.textbbox((0, 0), sub, font=fs); sh = sb[3] - sb[1] + 4 * S
    ty = y + (h - th - sh) / 2 - tb[1]
    cx = x + w / 2
    for col, dy in (((240, 240, 242), S), ((38, 40, 44), 0)):
        d.text((cx, ty + dy), title, font=ft, fill=col, anchor="ma")
        if sub: d.text((cx, ty + th + 4 * S + dy), sub, font=fs, fill=col if dy else (70, 72, 78), anchor="ma")

def silver_text(im, cx, y, text, f, h):
    w = im.width
    m = Image.new("L", im.size); ImageDraw.Draw(m).text((cx, y), text, font=f, fill=255, anchor="ma")
    sh = Image.new("L", im.size); ImageDraw.Draw(sh).text((cx, y + 2 * S), text, font=f, fill=230, anchor="ma")
    im.paste((0, 0, 0), (0, 0), sh)
    g = vgrad(1, h, [(0, (.95, .95, .96)), (.15, (.95, .95, .96)), (.50, (.78, .79, .81)), (.55, (.62, .63, .66)), (.88, (.84, .85, .87)), (1, (.84, .85, .87))])
    layer = Image.new("RGB", im.size); layer.paste(g.resize((w, h)), (0, int(y)))
    im.paste(layer, (0, 0), m)

def screen(tile, msg=None, msgcol=TEXT, night=False, busy=False, camera_sub="accendi / spegni", next_alarm=None):
    W, H = 568, 320
    im = background(W * S, H * S, tile)
    d = ImageDraw.Draw(im)
    d.text((M * S, 16 * S), "\u25CF hub collegato", font=font(13, 400), fill=(110, 160, 110))
    d.text(((W - M - 34 + 20) * S, 12 * S), "\u2699", font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 24 * S), fill=DIM, anchor="ma")
    bw = min((W - 2 * M - GAP) / 2, BTN_W_MAX); bx = round((W - 2 * bw - GAP) / 2); by = H - BTN_BOTTOM - BTN_H
    metal_button(im, bx, by, bw, BTN_H, "Spegni tutto", spinner=busy)
    metal_button(im, bx + bw + GAP, by, bw, BTN_H, "Camera", camera_sub, dim=busy)
    probe = font(100, CLOCK_W); w100 = d.textlength("88:88:88", font=probe) / S
    fs = min(math.floor(100 * (W - 2 * M) * 0.92 / w100), math.floor(H * 0.34))
    ch = math.ceil(fs * 1.18); top = 30
    if night:
        veil = Image.new("RGB", im.size); im = Image.blend(im, veil, NIGHT); d = ImageDraw.Draw(im)
    clock = Image.new("RGB", im.size)
    silver_text(clock, W * S / 2, (top + (ch - fs * 1.1) / 2) * S, "07:42:15", font(fs, CLOCK_W), ch * S)
    cm = clock.convert("L").point(lambda v: 255 if v > 8 else 0)
    if night: cm = cm.point(lambda v: int(v * 0.55))
    im.paste(clock, (0, 0), cm)
    d = ImageDraw.Draw(im)
    dy = top + ch - 12
    dcol = (150, 152, 156) if not night else (55, 56, 58)
    d.text((W * S / 2, (dy + 3) * S), "venerd\u00ec 4 dicembre", font=font(18, DATE_W), fill=dcol, anchor="ma")
    if msg and not night:
        lines = msg.split("\n"); y0, y1 = dy + 24 + 4, by - 8
        lh = min(17, (y1 - y0) / len(lines)); fsz = 14 if lh >= 17 else 14 * lh / 17
        y = y0 + ((y1 - y0) - lh * len(lines)) / 2
        for i, line in enumerate(lines):
            d.text((W * S / 2, (y + i * lh) * S), line, font=font(fsz, 400), fill=msgcol, anchor="ma")
    if next_alarm:       # 1.0.5: riga della prossima sveglia, sopra il velo (alpha 0.5 di notte), allineata a destra prima dell'ingranaggio
        col = DIM if not night else tuple(int(c * 0.5) for c in DIM)
        d.text(((W - M - 34 - 6) * S, 16 * S), next_alarm, font=font(13, 400), fill=col, anchor="ra")
    return im, fs

def wrap(d, text, f, width):
    out, cur = [], ""
    for w in text.split():
        t = (cur + " " + w).strip()
        if d.textlength(t, font=f) <= width: cur = t
        else: out.append(cur); cur = w
    out.append(cur); return out

import plistlib
APP_VERSION = plistlib.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sveglia", "Resources", "Info.plist"), "rb"))["CFBundleShortVersionString"]

def settings(tile, keyboard=False, test_msg=None, version=None, alarms_btn=False):
    version = version or APP_VERSION
    W, H = 568, 320
    im = Image.new("RGB", (W * S, H * S), (12, 12, 13)); d = ImageDraw.Draw(im)
    m, gap = 20, 24; cw = (W - 2 * m - gap) // 2; lx, rx = m, m + cw + gap
    def R(x, y, w, h): return [x * S, y * S, (x + w) * S, (y + h) * S]
    def field(x, y, w, h, text, col=(230, 231, 233), mono=True):
        d.rounded_rectangle(R(x, y, w, h), 8 * S, fill=(28, 29, 31), outline=(80, 82, 86), width=S)
        f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 14 * S) if mono else font(15, 400)
        d.text(((x + 10) * S, (y + h / 2) * S), text, font=f, fill=col, anchor="lm")
    y = 12
    d.text((lx * S, y * S), "Impostazioni", font=font(24, 400), fill=TEXT)
    # 1.0.4: etichetta versione come nell'app (frame rx, y+8, cw, 16; 12 pt, allineata a destra), dall'Info.plist
    d.text(((rx + cw) * S, (y + 16) * S), "v" + version, font=font(12, 400), fill=(100, 102, 106), anchor="rm"); y += 34
    if alarms_btn: metal_button(im, rx, 8, cw - 56, 34, "Sveglie", tsize=15)      # 1.0.5: apre l'elenco delle sveglie
    d.text((lx * S, y * S), "Token del hub (permesso \u00absveglia\u00bb)", font=font(14, 400), fill=DIM); y += 20
    field(lx, y, cw - 72, 36, "token salvato", (100, 102, 106)) if not keyboard else field(lx, y, cw - 72, 36, "\u2022" * 14 + "|")
    d.text(((lx + cw - 33) * S, (y + 18) * S), "Mostra", font=font(17, 400), fill=TEXT, anchor="mm"); y += 38
    d.text((lx * S, (y + 3) * S), "Cancella token salvato", font=font(14, 400), fill=ERR); y += 28
    d.text((lx * S, y * S), "Indirizzo del hub", font=font(14, 400), fill=DIM); y += 20
    field(lx, y, cw, 36, "http://10.77.0.1:8077"); y += 46
    metal_button(im, lx, y, cw, 46, "Prova collegamento", tsize=17); y += 50
    if test_msg:
        for i, line in enumerate(test_msg.split("\n")):
            d.text((lx * S, (y + i * 17) * S), line, font=font(14, 400), fill=OKC)
    y = 46
    d.text((rx * S, (y + 5) * S), "Attenuazione notturna", font=font(17, 400), fill=TEXT)
    sx = rx + cw - 51                                   # interruttore iOS 51x31, acceso
    d.rounded_rectangle(R(sx, y, 51, 31), 15.5 * S, fill=(150, 152, 156))
    d.ellipse(R(sx + 21, y + 1.5, 28, 28), fill=(255, 255, 255)); y += 40
    for txt in ("dalle ore 22", "alle ore 7"):
        d.text((rx * S, (y + 4) * S), txt, font=font(17, 400), fill=TEXT)
        px = rx + cw - 94                               # UIStepper 94x29
        d.rounded_rectangle(R(px, y, 94, 29), 4 * S, outline=TEXT, width=S)
        d.line([(px + 47) * S, y * S, (px + 47) * S, (y + 29) * S], fill=TEXT, width=S)
        d.text(((px + 23.5) * S, (y + 14.5) * S), "\u2212", font=font(20, 300), fill=TEXT, anchor="mm")
        d.text(((px + 70.5) * S, (y + 14.5) * S), "+", font=font(20, 300), fill=TEXT, anchor="mm"); y += 36
    nf = font(13, 400)
    for i, line in enumerate(wrap(d, "Di notte lo schermo va al minimo e un velo nero copre i tasti: il primo tocco riaccende per 20 secondi, poi puoi premere i tasti.", nf, cw * S)):
        d.text((rx * S, (y + i * 16) * S), line, font=nf, fill=DIM)
    y += 4 * 16 + 10
    bw = (cw - 12) / 2
    metal_button(im, rx, y, bw, 46, "Annulla", tsize=17); metal_button(im, rx + bw + 12, y, bw, 46, "Salva", tsize=17)
    if keyboard:                                         # tastiera scura iOS 10 in orizzontale: ~162 pt + barra 31 pt
        kh = 193; ky = H - kh
        d.rectangle(R(0, ky, W, kh), fill=(48, 49, 52))
        d.rectangle(R(0, ky, W, 31), fill=(38, 39, 42))
        rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for r, row in enumerate(rows):
            kw = 50; tot = len(row) * (kw + 6); x0 = (W - tot) / 2
            for i, ch_ in enumerate(row):
                kx, kyy = x0 + i * (kw + 6), ky + 31 + 8 + r * 38
                d.rounded_rectangle(R(kx, kyy, kw, 32), 5 * S, fill=(90, 92, 96))
                d.text(((kx + kw / 2) * S, (kyy + 16) * S), ch_, font=font(18, 400), fill=(235, 235, 237), anchor="mm")
        d.rounded_rectangle(R(140, ky + 31 + 8 + 3 * 38, 288, 32), 5 * S, fill=(90, 92, 96))
        d.text((284 * S, (ky + 31 + 8 + 3 * 38 + 16) * S), "spazio", font=font(15, 400), fill=(235, 235, 237), anchor="mm")
    return im


def switch(im, d, x, y, on):                            # UISwitch iOS 51 x 31
    d.rounded_rectangle([x * S, y * S, (x + 51) * S, (y + 31) * S], 15.5 * S, fill=(150, 152, 156) if on else (36, 37, 40), outline=None if on else (80, 82, 86), width=S)
    kx = x + 21 if on else x + 2
    d.ellipse([kx * S, (y + 1.5) * S, (kx + 28) * S, (y + 29.5) * S], fill=(255, 255, 255) if on else (190, 192, 196))

def ring(tile):                                         # SVRingView
    W, H = 568, 320
    im = background(W * S, H * S, tile); d = ImageDraw.Draw(im)
    probe = font(100, CLOCK_W); w100 = d.textlength("88:88", font=probe) / S
    fs = min(math.floor(100 * (W - 2 * M) * 0.8 / w100), math.floor(H * 0.40)); ch = math.ceil(fs * 1.18)
    d.text((W * S / 2, 22 * S), "Sveglia", font=font(20, 400), fill=DIM, anchor="ma")
    clock = Image.new("RGB", im.size)
    silver_text(clock, W * S / 2, (46 + (ch - fs * 1.1) / 2) * S, "06:30", font(fs, CLOCK_W), ch * S)
    im.paste(clock, (0, 0), clock.convert("L").point(lambda v: 255 if v > 8 else 0))
    d = ImageDraw.Draw(im)
    d.text((W * S / 2, (46 + ch - 6 + 2) * S), "Campanelli", font=font(16, 400), fill=(150, 152, 156), anchor="ma")
    bh = 60; bw = min((W - 2 * M - GAP) / 2, BTN_W_MAX); bx = round((W - 2 * bw - GAP) / 2); by = H - BTN_BOTTOM - bh
    metal_button(im, bx, by, bw, bh, "Posticipa 9 min", tsize=20)
    metal_button(im, bx + bw + GAP, by, bw, bh, "Stop", tsize=24)
    return im

def alarm_list(tile):                                   # SVAlarmListViewController
    W, H = 568, 320
    im = Image.new("RGB", (W * S, H * S), (12, 12, 13)); d = ImageDraw.Draw(im)
    def R(x, y, w, h): return [x * S, y * S, (x + w) * S, (y + h) * S]
    m = 20
    d.text((m * S, 12 * S), "Sveglie", font=font(24, 400), fill=TEXT)
    metal_button(im, W - m - 110, 8, 110, 34, "Fatto", tsize=15)
    rows = [("06:30", 31, "lun mar mer gio ven", "Campanelli", True), ("08:30", 96, "sab dom", "Alba", True), ("07:15", 0, "Una volta", "Marimba", False)]
    # 1.0.6: Volume sveglia (cursore globale 20-100 %, predefinito 80 %) + Prova volume; riquadro 62 pt, righe sotto a y = 120
    bw_, bh_ = W - 2 * m, 62
    d.rounded_rectangle(R(m, 50, bw_, bh_), 10 * S, fill=(28, 29, 31), outline=(80, 82, 86), width=S)
    d.text(((m + 14) * S, (50 + 5 + 10) * S), "Volume sveglia", font=font(15, 400), fill=TEXT, anchor="lm")
    bx_ = 124 + 14
    d.text(((m + bw_ - bx_ - 14) * S, (50 + 5 + 10) * S), "80%", font=font(15, 500), fill=TEXT, anchor="rm")
    sx, sw_, sy = m + 14, bw_ - bx_ - 28, 50 + 24 + 11            # UISlider: 22 pt alto, traccia 2 pt, cursore 28 pt
    frac = (0.8 - 0.2) / 0.8
    d.rounded_rectangle([sx * S, (sy - 1.5) * S, (sx + sw_) * S, (sy + 1.5) * S], 2 * S, fill=(60, 62, 66))
    d.rounded_rectangle([sx * S, (sy - 1.5) * S, (sx + 14 + (sw_ - 28) * frac) * S, (sy + 1.5) * S], 2 * S, fill=(170, 172, 176))
    kx = sx + 14 + (sw_ - 28) * frac
    d.ellipse([(kx - 14) * S, (sy - 14) * S, (kx + 14) * S, (sy + 14) * S], fill=(236, 237, 239), outline=(120, 122, 126), width=S)
    d.text(((m + 14) * S, (50 + 45) * S), "Quando suona, il volume del telefono sale piano piano fino a qui; poi torna com'era.", font=font(11, 400), fill=DIM)
    metal_button(im, m + bw_ - 14 - 124, 50 + 10, 124, 34, "Prova volume", tsize=15)
    y = 50 + bh_ + 8
    for t, mask, summ, snd, on in rows:
        d.rounded_rectangle(R(m, y, W - 2 * m, 50), 10 * S, fill=(28, 29, 31), outline=(80, 82, 86), width=S)
        d.text(((m + 14) * S, (y + 25) * S), t, font=font(32, 300), fill=TEXT if on else (90, 92, 96), anchor="lm")
        for i, L in enumerate("LMMGVSD"):
            col = (70, 72, 76) if not on else TEXT if (mask >> i) & 1 else (78, 80, 84)
            d.text(((120 + i * 24 + 12 + m) * S, (y + 7 + 9) * S), L, font=font(14, 500), fill=col, anchor="mm")
        d.text(((m + 120) * S, (y + 27) * S), summ + "  \u00b7  " + snd, font=font(12, 400), fill=DIM)
        switch(im, d, W - m - 12 - 51, y + 9.5, on); y += 56
    metal_button(im, m, y, W - 2 * m, 44, "Aggiungi sveglia", tsize=16); y += 50
    nf = font(12, 400)
    for i, line in enumerate(wrap(d, "Le modifiche si salvano subito. Con una sveglia accesa l'app resta attiva anche in secondo piano: non chiuderla dal selettore delle app. Se viene chiusa suona solo la notifica (max 30 s, segue silenzioso e volume).", nf, (W - 2 * m) * S)):
        d.text((m * S, (y + 2 + i * 15) * S), line, font=nf, fill=DIM)
    return im

def alarm_editor(tile):                                 # SVAlarmEditorViewController
    W, H = 568, 320
    im = Image.new("RGB", (W * S, H * S), (12, 12, 13)); d = ImageDraw.Draw(im)
    def R(x, y, w, h): return [x * S, y * S, (x + w) * S, (y + h) * S]
    m, gap = 20, 24; cw = (W - 2 * m - gap) // 2; lx, rx = m, m + cw + gap
    d.text((lx * S, 12 * S), "Modifica sveglia", font=font(24, 400), fill=TEXT)
    # selettore ora: UIPickerView 162 pt, due colonne da 90 pt, testo chiaro 26 pt Light, riga centrale evidenziata
    d.rectangle(R(lx, 46 + 81 - 16, cw, 0.5), fill=(80, 82, 86)); d.rectangle(R(lx, 46 + 81 + 16, cw, 0.5), fill=(80, 82, 86))
    cx = lx + cw / 2
    for k, off in enumerate((-2, -1, 0, 1, 2)):
        a = 1.0 if off == 0 else 0.55 if abs(off) == 1 else 0.3
        col = tuple(int(c * a) for c in TEXT)
        d.text(((cx - 12) * S, (46 + 81 + off * 32) * S), "%02d" % (6 + off), font=font(26, 300), fill=col, anchor="rm")
        d.text(((cx + 12) * S, (46 + 81 + off * 32) * S), "%02d" % (30 + off), font=font(26, 300), fill=col, anchor="lm")
    d.text((cx * S, (46 + 81 - 3) * S), ":", font=font(30, 300), fill=TEXT, anchor="mm")
    bw = (cw - 12) / 2
    metal_button(im, lx, 216, bw, 46, "Annulla", tsize=17); metal_button(im, lx + bw + 12, 216, bw, 46, "Salva", tsize=17)
    d.text((lx * S, (216 + 52 + 4) * S), "Elimina sveglia", font=font(14, 400), fill=ERR)
    d.text((rx * S, 46 * S), "Giorni", font=font(14, 400), fill=DIM)
    step = (cw - 32) / 6
    for i, L in enumerate("LMMGVSD"):
        on = i < 5; x = rx + i * step
        d.ellipse(R(x, 66, 32, 32), fill=(196, 198, 202) if on else (28, 29, 31), outline=(235, 236, 238) if on else (80, 82, 86), width=S)
        d.text(((x + 16) * S, (66 + 16) * S), L, font=font(15, 500), fill=(30, 31, 34) if on else DIM, anchor="mm")
    nf = font(12, 400)
    for i, line in enumerate(wrap(d, "Si ripete: lun mar mer gio ven", nf, cw * S)):
        d.text((rx * S, (104 + i * 15) * S), line, font=nf, fill=DIM)
    d.text((rx * S, 142 * S), "Suono (tocca per sentirlo)", font=font(14, 400), fill=DIM)
    sw = (cw - 8) / 2
    for i, name in enumerate(["Campanelli", "Bip dolce", "Alba", "Campana", "Carillon", "Marimba"]):
        on = i == 0; x = rx + (i % 2) * (sw + 8); y = 164 + (i // 2) * 36
        d.rounded_rectangle(R(x, y, sw, 30), 8 * S, fill=(196, 198, 202) if on else (28, 29, 31), outline=(235, 236, 238) if on else (80, 82, 86), width=S)
        d.text(((x + sw / 2) * S, (y + 15) * S), name, font=font(14, 500), fill=(30, 31, 34) if on else DIM, anchor="mm")
    return im

def label(im, text, sub):
    pad = 70
    out = Image.new("RGB", (im.width + 40, im.height + pad + 20), (245, 245, 247))
    out.paste(im, (20, pad))
    d = ImageDraw.Draw(out)
    d.text((20, 12), text, font=ImageFont.truetype(INTER, 26), fill=(20, 20, 22))
    d.text((20, 42), sub, font=ImageFont.truetype(INTER, 17), fill=(90, 90, 95))
    return out

def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):                       # niente mockup vecchi (verticali)
        if f.endswith(".png"): os.remove(os.path.join(OUT, f))
    tile = leather_tile()
    views = [
        ("1_normale", screen(tile)[0], "normale"),
        ("2_attesa", screen(tile, "Spengo tutto\u2026\nPu\u00f2 volerci fino a 20 secondi.", TEXT, busy=True)[0], "attesa con rotellina (Camera disattivato)"),
        ("3_parziale_502", screen(tile, "Spento solo in parte\nLuci Hue: spente \u2713\nInterruttore Tuya: NON riuscito (Tuya cloud: timeout)", WARN)[0], "esito parziale (502)"),
        ("4_notte", screen(tile, night=True)[0], "notte: velo + schermo al minimo"),
        ("5_camera_accesa", screen(tile, "Camera accesa", OKC, camera_sub="ora accesa")[0], "dopo \u00abCamera\u00bb"),
        ("6_token_importato", screen(tile, "Token importato", OKC)[0], "avviso dopo l'importazione del token"),
        ("7_impostazioni", settings(tile, test_msg="Hub collegato\nOra del hub: 07:42", version="1.0.4"), "impostazioni (dopo \u00abProva collegamento\u00bb)"),
        ("8_impostazioni_tastiera", settings(tile, keyboard=True, version="1.0.4"), "impostazioni mentre digiti il token: il campo resta sopra la tastiera"),
        # --- novita' 1.0.5 (i mockup 1-8 sono la base 1.0.4, senza riga della sveglia ne' tasto Sveglie)
        ("9_principale_sveglia", screen(tile, next_alarm="Sveglia: mar 06:30")[0], "1.0.5 \u2013 schermata principale con la riga della prossima sveglia (in alto, tra pallino e ingranaggio)"),
        ("10_notte_sveglia", screen(tile, night=True, next_alarm="Sveglia: domani 06:30")[0], "1.0.5 \u2013 di notte la riga resta, attenuata, sopra il velo"),
        ("11_sveglia_suona", ring(tile), "1.0.5 \u2013 sveglia che suona: schermo intero, \u00abPosticipa 9 min\u00bb e \u00abStop\u00bb"),
        ("12_elenco_sveglie", alarm_list(tile), "1.0.6 \u2013 elenco delle sveglie con il nuovo \u00abVolume sveglia\u00bb e \u00abProva volume\u00bb (in alto; le righe scorrono)"),
        ("13_editor_sveglia", alarm_editor(tile), "1.0.5 \u2013 editor: ora, giorni L M M G V S D, suono con anteprima"),
        ("14_impostazioni_sveglie", settings(tile, test_msg="Hub collegato\nOra del hub: 07:42", alarms_btn=True), "1.0.6 \u2013 impostazioni con il tasto \u00abSveglie\u00bb e l'etichetta di versione v1.0.6"),
    ]
    labelled = []
    for i, (name, im, sub) in enumerate(views):
        im.save(os.path.join(OUT, "mockup_%s.png" % name))
        labelled.append(label(im, "MOCKUP %d" % (i + 1), sub))
    cols = 2; cw, chh = labelled[0].width, labelled[0].height
    rows = (len(labelled) + cols - 1) // cols
    sheet = Image.new("RGB", (cw * cols, 110 + chh * rows), (245, 245, 247))
    d = ImageDraw.Draw(sheet)
    d.text((20, 16), "Sveglia " + APP_VERSION + " per iPhone 5 (solo orizzontale) \u2013 MOCKUP, non e' uno screenshot del telefono", font=ImageFont.truetype(INTER, 32), fill=(10, 10, 12))
    d.text((20, 58), "Pelle generata dallo stesso codice C dell'app; misure, colori e pesi copiati dal codice (orologio Light, data Regular). Font Inter al posto di San Francisco.", font=ImageFont.truetype(INTER, 18), fill=(90, 90, 95))
    for i, im in enumerate(labelled):
        sheet.paste(im, ((i % cols) * cw, 100 + (i // cols) * chh))
    sheet.save(os.path.join(OUT, "mockup_sveglia.png"))
    print("ok, clock font size pt =", screen(tile)[1])

if __name__ == "__main__":
    main()
