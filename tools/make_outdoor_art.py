#!/usr/bin/env python3
"""Draws the city tower facades seen from the penthouse
(assets/textures/art/tower_day.jpg and tower_night.jpg).

One image is 8 window bays by 12 floors (24 m x 42 m on a tower). By day the
glass reflects the sky, darker at the top of each pane; by night most windows
are dark and some are lit warm or cool. The same random pattern is used for
both, so a tower keeps its layout. Run from the repository root:

    python3 tools/make_outdoor_art.py
"""
import os
import random

from PIL import Image, ImageDraw

OUT = "assets/textures/art"
W, H = 512, 768
COLS, ROWS = 8, 12


def facade(night):
    rng = random.Random(7)
    img = Image.new("RGB", (W, H), (34, 36, 42) if night else (176, 174, 168))
    d = ImageDraw.Draw(img)
    cw, rh = W / COLS, H / ROWS
    for r in range(ROWS):
        for c in range(COLS):
            x0, y0 = c * cw + 5, r * rh + 8
            x1, y1 = (c + 1) * cw - 5, (r + 1) * rh - 6
            roll = rng.random()
            tone = rng.random()
            if night:
                if roll < 0.3:
                    warm = (255, 214, 140) if tone < 0.7 else (200, 220, 255)
                    base = tuple(int(v * (0.75 + 0.25 * rng.random())) for v in warm)
                else:
                    base = (22, 28, 40)
                d.rectangle([x0, y0, x1, y1], fill=base)
                if roll < 0.3 and rng.random() < 0.4:
                    # a blind half down
                    d.rectangle([x0, y0, x1, y0 + (y1 - y0) * 0.4], fill=tuple(int(v * 0.6) for v in base))
            else:
                # Sky in the glass: lighter towards the bottom of each pane.
                for y in range(int(y0), int(y1) + 1):
                    t = (y - y0) / max(1, y1 - y0)
                    k = 0.85 + 0.25 * tone
                    col = (int((70 + 60 * t) * k), int((92 + 64 * t) * k), int((118 + 62 * t) * k))
                    d.line([x0, y, x1, y], fill=col)
                if roll < 0.15:
                    d.rectangle([x0, y0, x1, y0 + (y1 - y0) * 0.5], fill=(200, 196, 186))
            # mullion
            mid = (x0 + x1) / 2
            d.line([mid, y0, mid, y1], fill=(20, 22, 26) if night else (120, 120, 118), width=2)
        # floor slab line
        d.rectangle([0, r * rh, W, r * rh + 5], fill=(26, 27, 31) if night else (150, 148, 142))
    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, night in (("tower_day", False), ("tower_night", True)):
        path = os.path.join(OUT, name + ".jpg")
        facade(night).save(path, quality=90)
        print("wrote", path)


if __name__ == "__main__":
    main()
