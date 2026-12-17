#!/usr/bin/env python3
"""Draws the rug textures (assets/textures/rugs/*.jpg).

A classic medallion rug: guard stripes, a border of rosettes and diamonds,
a field with a small repeating flower lattice, a lobed centre medallion and
corner pieces. The Poly Haven jacquard fabric's weave is multiplied in so
the rug looks woven up close. Run from the repository root:

    python3 tools/make_rugs.py
"""
import os

import numpy as np
from PIL import Image, ImageDraw

W, H = 1536, 1024  # 3.0 m x 2.0 m
OUT = "assets/textures/rugs"
WEAVE = "assets/textures/quatrefoil_jacquard_fabric/diff.jpg"

PALETTES = {
    "red": {
        "field": (128, 26, 32), "field_dot": (160, 52, 48), "border": (28, 36, 64),
        "guard": (20, 18, 24), "cream": (226, 204, 160), "gold": (196, 146, 62),
        "accent": (70, 110, 120), "medallion": (30, 40, 72),
    },
    "green": {
        "field": (34, 78, 64), "field_dot": (52, 102, 84), "border": (120, 34, 36),
        "guard": (18, 30, 26), "cream": (226, 210, 168), "gold": (192, 150, 70),
        "accent": (150, 70, 52), "medallion": (110, 32, 34),
    },
    "grey": {
        "field": (178, 172, 160), "field_dot": (196, 190, 178), "border": (58, 60, 66),
        "guard": (34, 35, 40), "cream": (232, 226, 212), "gold": (170, 140, 96),
        "accent": (96, 112, 120), "medallion": (70, 74, 82),
    },
    "blue": {
        "field": (40, 62, 104), "field_dot": (60, 84, 128), "border": (214, 196, 160),
        "guard": (24, 32, 56), "cream": (236, 224, 196), "gold": (196, 150, 70),
        "accent": (150, 60, 56), "medallion": (186, 160, 112),
    },
    "rust": {
        "field": (150, 84, 44), "field_dot": (172, 106, 60), "border": (60, 70, 46),
        "guard": (40, 30, 22), "cream": (226, 204, 160), "gold": (204, 156, 70),
        "accent": (90, 110, 80), "medallion": (70, 52, 36),
    },
}


def diamond(d, cx, cy, rx, ry, fill, outline=None, width=1):
    d.polygon([(cx, cy - ry), (cx + rx, cy), (cx, cy + ry), (cx - rx, cy)], fill=fill, outline=outline, width=width)


def rosette(d, cx, cy, r, petal, centre):
    for k in range(8):
        a = k * np.pi / 4
        px, py = cx + np.cos(a) * r * 0.55, cy + np.sin(a) * r * 0.55
        d.ellipse([px - r * 0.38, py - r * 0.38, px + r * 0.38, py + r * 0.38], fill=petal)
    d.ellipse([cx - r * 0.42, cy - r * 0.42, cx + r * 0.42, cy + r * 0.42], fill=centre)


def lobed(d, cx, cy, rx, ry, fill, lobes=16, depth=0.08):
    pts = []
    for k in range(360):
        a = k * np.pi / 180
        f = 1 + depth * np.cos(a * lobes)
        # A diamond-ish (superellipse) outline with scalloped edges.
        c, s = np.cos(a), np.sin(a)
        r = 1.0 / (abs(c) ** 1.3 + abs(s) ** 1.3) ** (1 / 1.3)
        pts.append((cx + c * rx * r * f, cy + s * ry * r * f))
    d.polygon(pts, fill=fill)


def draw(p):
    img = Image.new("RGB", (W, H), p["field"])
    d = ImageDraw.Draw(img)
    # Field lattice: little diamonds with a cream heart.
    step = 48
    for j in range(0, H // step + 1):
        for i in range(0, W // step + 1):
            x = i * step + (step // 2 if j % 2 else 0)
            y = j * step
            diamond(d, x, y, 11, 11, p["field_dot"])
            d.ellipse([x - 3, y - 3, x + 3, y + 3], fill=p["gold"])
    # Centre medallion, layered.
    cx, cy = W / 2, H / 2
    lobed(d, cx, cy, 330, 230, p["cream"])
    lobed(d, cx, cy, 316, 216, p["medallion"])
    lobed(d, cx, cy, 250, 165, p["gold"], 12, 0.1)
    lobed(d, cx, cy, 238, 154, p["field"], 12, 0.1)
    for k in range(12):
        a = k * np.pi / 6
        rosette(d, cx + np.cos(a) * 160, cy + np.sin(a) * 105, 22, p["cream"], p["accent"])
    lobed(d, cx, cy, 110, 80, p["cream"], 8, 0.12)
    lobed(d, cx, cy, 98, 70, p["medallion"], 8, 0.12)
    rosette(d, cx, cy, 48, p["gold"], p["cream"])
    # Pendants above and below the medallion.
    for sgn in (-1, 1):
        diamond(d, cx, cy + sgn * 270, 34, 44, p["cream"])
        diamond(d, cx, cy + sgn * 270, 26, 34, p["medallion"])
        rosette(d, cx, cy + sgn * 270, 14, p["gold"], p["cream"])
    # Corner spandrels: quarter medallions in the field corners.
    b = 150  # border width in pixels
    for qx, qy in ((b, b), (W - b, b), (b, H - b), (W - b, H - b)):
        lobed(d, qx, qy, 210, 160, p["cream"], 16, 0.06)
        lobed(d, qx, qy, 198, 148, p["medallion"], 16, 0.06)
        lobed(d, qx, qy, 120, 90, p["gold"], 10, 0.1)
        lobed(d, qx, qy, 110, 80, p["field"], 10, 0.1)
    # Border: outer guard, main band, inner guard (drawn over the field).
    d.rectangle([0, 0, W, b], fill=p["border"])
    d.rectangle([0, H - b, W, H], fill=p["border"])
    d.rectangle([0, 0, b, H], fill=p["border"])
    d.rectangle([W - b, 0, W, H], fill=p["border"])
    for inset, colour, wdt in ((0, p["guard"], 22), (22, p["cream"], 6), (b - 28, p["cream"], 6),
                               (b - 22, p["gold"], 10), (b - 12, p["guard"], 12)):
        d.rectangle([inset, inset, W - 1 - inset, H - 1 - inset], outline=colour, width=wdt)
    # Main band motif: alternating rosettes and diamonds along each side.
    mid = (22 + b - 28) / 2 + 3
    def band(length, place):
        n = int(length // 70)
        for k in range(n):
            t = (k + 0.5) * length / n
            x, y = place(t)
            if k % 2:
                diamond(d, x, y, 22, 22, p["gold"])
                diamond(d, x, y, 12, 12, p["accent"])
            else:
                rosette(d, x, y, 26, p["cream"], p["medallion"] if p["medallion"] != p["border"] else p["accent"])
    band(W, lambda t: (t, mid))
    band(W, lambda t: (t, H - mid))
    band(H - 2 * b, lambda t: (mid, b + t))
    band(H - 2 * b, lambda t: (W - mid, b + t))
    return img


def weave(img):
    # Multiply in the jacquard fabric's weave (its brightness variation).
    fab = np.asarray(Image.open(WEAVE).convert("L"), dtype=np.float32)
    fab = fab / fab.mean()
    fab = 1.0 + (fab - 1.0) * 1.6
    reps = 6  # fabric repeats across the rug's length
    tile = Image.fromarray(np.clip(fab * 127, 0, 255).astype(np.uint8)).resize((W // reps + 1, W // reps + 1), Image.LANCZOS)
    t = np.asarray(tile, dtype=np.float32) / 127.0
    big = np.tile(t, (H // t.shape[0] + 1, W // t.shape[1] + 1))[:H, :W]
    a = np.asarray(img, dtype=np.float32) * big[..., None]
    # A little wear: soft low-frequency brightness noise.
    rng = np.random.default_rng(7)
    noise = Image.fromarray((rng.random((8, 12)) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
    a *= (0.92 + 0.16 * np.asarray(noise, dtype=np.float32) / 255.0)[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, palette in PALETTES.items():
        path = os.path.join(OUT, name + ".jpg")
        weave(draw(palette)).save(path, quality=90)
        print("wrote", path)


if __name__ == "__main__":
    main()
