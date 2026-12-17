#!/usr/bin/env python3
"""Draws the bookstores' artwork (assets/textures/art/): all original.

  checker.jpg ........ black and white floor tiles (1 m = 2 x 2 tiles)
  halftone.jpg ....... comic-shop wall: yellow with red halftone dots
  mural_1..3.jpg ..... comic-panel murals: speed lines, starbursts and
                       sound effects on halftone skies (no characters)
  starburst.png ...... the burst behind a comic shop's name (with alpha)
  banner.png ......... a Tokyo shop's red cloth banner with a white pattern

    python3 tools/make_store_art.py
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

OUT = "assets/textures/art"
FONT = "assets/fonts/Oswald.ttf"


def font(size):
    for path in (FONT, "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"):
        if os.path.exists(path):
            f = ImageFont.truetype(path, size)
            try:
                f.set_variation_by_name("Bold")
            except Exception:
                pass
            return f
    return ImageFont.load_default()


def checker():
    n, t = 512, 256
    img = Image.new("RGB", (n, n), (236, 232, 222))
    d = ImageDraw.Draw(img)
    for y in range(0, n, t):
        for x in range(0, n, t):
            if (x // t + y // t) % 2:
                d.rectangle([x, y, x + t - 1, y + t - 1], fill=(22, 22, 26))
    # Grout lines.
    for k in range(0, n + 1, t):
        d.line([(k, 0), (k, n)], fill=(120, 118, 112), width=3)
        d.line([(0, k), (n, k)], fill=(120, 118, 112), width=3)
    img.save(os.path.join(OUT, "checker.jpg"), quality=90)


def halftone(w, h, bg, dot, step=18, grad=None):
    img = Image.new("RGB", (w, h), bg)
    d = ImageDraw.Draw(img)
    for j, y in enumerate(range(0, h + step, step)):
        for x in range(-step, w + step, step):
            xx = x + (step // 2 if j % 2 else 0)
            r = step * 0.32 if grad is None else step * 0.5 * grad(xx / w, y / h)
            if r > 0.6:
                d.ellipse([xx - r, y - r, xx + r, y + r], fill=dot)
    return img


def wall():
    # Tiles seamlessly: dots on a regular grid across 1 m.
    img = halftone(512, 512, (250, 214, 40), (232, 70, 46), 32)
    img.save(os.path.join(OUT, "halftone.jpg"), quality=90)


def burst_points(cx, cy, r_out, r_in, n, jitter=0.0, seed=1):
    rng = np.random.default_rng(seed)
    pts = []
    for k in range(n * 2):
        a = k * math.pi / n - math.pi / 2
        r = r_out if k % 2 == 0 else r_in
        r *= 1 + rng.uniform(-jitter, jitter)
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    return pts


def outlined_text(d, xy, text, size, fill, outline=(18, 18, 22), stroke=8, max_w=None):
    f = font(size)
    if max_w is not None:
        # Shrink to fit the panel.
        while size > 12 and d.textlength(text, font=f) + 2 * stroke > max_w:
            size = int(size * 0.92)
            f = font(size)
    d.text(xy, text, font=f, fill=fill, stroke_width=stroke, stroke_fill=outline, anchor="mm")


def speed_lines(d, cx, cy, w, h, colour, n=70, seed=3):
    rng = np.random.default_rng(seed)
    for k in range(n):
        a = rng.uniform(0, 2 * math.pi)
        r0 = rng.uniform(0.25, 0.45) * min(w, h)
        r1 = max(w, h)
        wdt = rng.uniform(0.004, 0.02)
        p0 = (cx + math.cos(a - wdt) * r0, cy + math.sin(a - wdt) * r0)
        p1 = (cx + math.cos(a) * r1, cy + math.sin(a) * r1)
        p2 = (cx + math.cos(a + wdt) * r0, cy + math.sin(a + wdt) * r0)
        d.polygon([p0, p1, p2], fill=colour)


def skyline(d, w, base, colour, seed=5):
    rng = np.random.default_rng(seed)
    x = 0
    while x < w:
        bw = rng.integers(40, 110)
        bh = rng.integers(80, 300)
        d.rectangle([x, base - bh, x + bw, base], fill=colour)
        for wy in range(base - bh + 14, base - 10, 22):
            for wx in range(x + 8, x + bw - 10, 18):
                if rng.random() < 0.55:
                    d.rectangle([wx, wy, wx + 8, wy + 10], fill=(255, 230, 120))
        x += bw + rng.integers(0, 12)


def panel(w, h, kind, seed):
    rng = np.random.default_rng(seed)
    if kind == 0:  # a burst with a sound effect over speed lines
        img = halftone(w, h, (60, 120, 230), (30, 70, 170), 20)
        d = ImageDraw.Draw(img)
        speed_lines(d, w * 0.5, h * 0.5, w, h, (255, 255, 255), 80, seed)
        d.polygon(burst_points(w * 0.5, h * 0.5, min(w, h) * 0.46, min(w, h) * 0.28, 14, 0.12, seed), fill=(250, 214, 40), outline=(18, 18, 22), width=8)
        outlined_text(d, (w * 0.5, h * 0.5), ["POW!", "BAM!", "ZAP!", "WHAM!"][seed % 4], int(min(w, h) * 0.28), (232, 50, 40), max_w=min(w, h) * 0.62)
    elif kind == 1:  # a night city with a big sound effect
        img = halftone(w, h, (40, 26, 80), (90, 50, 150), 16, lambda u, v: v)
        d = ImageDraw.Draw(img)
        d.ellipse([w * 0.66, h * 0.1, w * 0.86, h * 0.1 + w * 0.2], fill=(255, 240, 200))
        skyline(d, w, h, (16, 14, 30), seed)
        outlined_text(d, (w * 0.45, h * 0.32), ["WHOOSH!", "KRAK!", "VROOM!"][seed % 3], int(h * 0.2), (250, 214, 40), max_w=w * 0.86)
    else:  # bold diagonal action lines and a speech balloon
        img = Image.new("RGB", (w, h), (232, 50, 40))
        d = ImageDraw.Draw(img)
        for k in range(-h, w, 60):
            d.polygon([(k, h), (k + 30, h), (k + 30 + h, 0), (k + h, 0)], fill=(250, 120, 40))
        bx, by, bw_, bh_ = w * 0.12, h * 0.14, w * 0.62, h * 0.42
        d.ellipse([bx, by, bx + bw_, by + bh_], fill=(255, 255, 255), outline=(18, 18, 22), width=8)
        d.polygon([(bx + bw_ * 0.3, by + bh_ * 0.9), (bx + bw_ * 0.18, by + bh_ * 1.4), (bx + bw_ * 0.5, by + bh_ * 0.95)], fill=(255, 255, 255), outline=(18, 18, 22))
        d.line([(bx + bw_ * 0.32, by + bh_ * 0.95), (bx + bw_ * 0.47, by + bh_ * 0.96)], fill=(255, 255, 255), width=12)
        outlined_text(d, (bx + bw_ / 2, by + bh_ / 2), ["LATER...", "MEANWHILE...", "SUDDENLY!"][seed % 3], int(bh_ * 0.28), (18, 18, 22), (255, 255, 255), 0, max_w=bw_ * 0.78)
        d.polygon(burst_points(w * 0.78, h * 0.72, h * 0.26, h * 0.14, 11, 0.15, seed), fill=(250, 214, 40), outline=(18, 18, 22), width=6)
        outlined_text(d, (w * 0.78, h * 0.72), "!!", int(h * 0.18), (232, 50, 40))
    return img


def mural(n):
    # Three panels side by side in a page of gutters, 2:1.
    W, H = 1536, 768
    img = Image.new("RGB", (W, H), (255, 255, 255))
    g = 24
    xs = [g, int(W * 0.4), int(W * 0.7), W - g]
    kinds = [(n + k) % 3 for k in range(3)]
    for k in range(3):
        x0 = xs[k] + (g // 2 if k else 0)
        x1 = xs[k + 1] - (g // 2 if k < 2 else 0)
        p = panel(x1 - x0, H - 2 * g, kinds[k], n * 3 + k)
        img.paste(p, (x0, g))
        ImageDraw.Draw(img).rectangle([x0, g, x1, H - g], outline=(18, 18, 22), width=8)
    img.save(os.path.join(OUT, f"mural_{n}.jpg"), quality=90)


def starburst():
    W, H = 1024, 512
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pts = burst_points(W / 2, H / 2, 1.0, 0.72, 18, 0.06, 9)
    sx, sy = W * 0.49, H * 0.48
    d.polygon([(W / 2 + (x - W / 2) * sx, H / 2 + (y - H / 2) * sy) for x, y in pts], fill=(18, 18, 22, 255))
    pts2 = [(W / 2 + (x - W / 2) * sx * 0.93, H / 2 + (y - H / 2) * sy * 0.88) for x, y in pts]
    d.polygon(pts2, fill=(250, 214, 40, 255))
    pts3 = [(W / 2 + (x - W / 2) * sx * 0.8, H / 2 + (y - H / 2) * sy * 0.68) for x, y in pts]
    d.polygon(pts3, fill=(232, 50, 40, 255))
    img.save(os.path.join(OUT, "starburst.png"))


def banner():
    # Red cloth, a white ring-and-wave crest, a band of white seigaiha waves.
    W, H = 256, 768
    img = Image.new("RGB", (W, H), (190, 28, 36))
    d = ImageDraw.Draw(img)
    cx, cy, r = W / 2, H * 0.3, W * 0.32
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(250, 246, 236), width=14)
    for k in range(3):
        rr = r * (0.55 - k * 0.15)
        d.arc([cx - rr, cy - rr * 0.6, cx + rr, cy + rr * 1.4], 200, 340, fill=(250, 246, 236), width=10)
    y0 = int(H * 0.62)
    s = 48
    for row, y in enumerate(range(y0, H + s, s // 2)):
        for x in range(-s, W + s, s):
            xx = x + (s // 2 if row % 2 else 0)
            for k in range(3):
                rr = s / 2 - k * 7
                d.ellipse([xx - rr, y - rr, xx + rr, y + rr], fill=(190, 28, 36) if k % 2 else (250, 246, 236))
    d.rectangle([0, y0 - 18, W, y0 - 10], fill=(250, 246, 236))
    img.save(os.path.join(OUT, "banner.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    checker()
    wall()
    for n in (1, 2, 3):
        mural(n)
    starburst()
    banner()
    print("wrote", sorted(os.listdir(OUT)))


if __name__ == "__main__":
    main()
