"""Conversioni colore per Hue v1."""
NAMED = {
    "rosso": "#ff0000", "red": "#ff0000", "verde": "#00ff00", "green": "#00ff00",
    "blu": "#0000ff", "blue": "#0000ff", "giallo": "#ffd000", "yellow": "#ffd000",
    "arancio": "#ff7000", "orange": "#ff7000", "viola": "#8000ff", "purple": "#8000ff",
    "rosa": "#ff40a0", "pink": "#ff40a0", "ciano": "#00ffff", "cyan": "#00ffff",
}
WHITES = {"caldo": 2200, "bianco": 3500, "neutro": 4000, "freddo": 6000}


def _gamma(c):
    return ((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92


def hex_to_xy(value):
    v = NAMED.get(str(value).strip().lower(), str(value).strip()).lstrip("#")
    if len(v) != 6:
        raise ValueError("colore non valido: %r (usa #rrggbb o un nome)" % value)
    r, g, b = (int(v[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    r, g, b = _gamma(r), _gamma(g), _gamma(b)
    X = r * 0.664511 + g * 0.154324 + b * 0.162028
    Y = r * 0.283881 + g * 0.668433 + b * 0.047685
    Z = r * 0.000088 + g * 0.072310 + b * 0.986039
    s = X + Y + Z
    if s == 0:
        return [0.3127, 0.3290]
    return [round(X / s, 4), round(Y / s, 4)]


def kelvin_to_mired(k):
    k = max(2000, min(6500, int(k)))
    return max(153, min(500, int(round(1000000 / k))))
