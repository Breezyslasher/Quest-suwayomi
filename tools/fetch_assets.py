#!/usr/bin/env python3
"""Download the room's 3D models and textures from Poly Haven (all CC0).

    python3 tools/fetch_assets.py

Models go in assets/models/<name>/ (glTF, 1k textures), textures in
assets/textures/<name>/ (colour, OpenGL normal map, and AO/rough/metal packed
as R/G/B). The files are committed, so this only needs running to add or
change an asset.
"""
import hashlib
import json
import os
import sys
import urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
RES = "1k"

MODELS = [
    "GreenChair_01",          # reading chair
    "Ottoman_01",             # footstool
    "side_table_01",          # by the chair
    "vintage_oil_lamp",       # on the side table
    "Chandelier_02",          # over the middle of the room
    "fancy_picture_frame_01", # between the windows
    "potted_plant_04",        # on the side table; bookstore corners
    # Bookstore
    "CashRegister_01",              # on the counter
    "modern_ceiling_lamp_01",       # pendant lights
    "sofa_02",                      # reading nook
    "round_wooden_table_02",        # by the sofa
    "vintage_grandfather_clock_01", # back corner
    "wall_clock",                   # over the door
    "potted_plant_02",              # by the door
]
TEXTURES = [
    "herringbone_parquet",         # floor
    "beige_wall_001",              # walls
    "painted_plaster_wall",        # ceiling
    "dark_wood",                   # bookcases, panelling, beams, frames
    "quatrefoil_jacquard_fabric",  # rug
    "walnut_veneer",               # bookstore woodwork
]
TEXTURE_MAPS = {"Diffuse": "diff", "nor_gl": "nor_gl", "arm": "arm"}


def get_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "quest-suwayomi-assets"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)


def download(url, path, md5=None):
    if os.path.exists(path) and md5 and hashlib.md5(open(path, "rb").read()).hexdigest() == md5:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "quest-suwayomi-assets"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    with open(path, "wb") as f:
        f.write(data)
    print("  ", os.path.relpath(path, ROOT), len(data) // 1024, "KB")


def main():
    for name in MODELS:
        print(name)
        files = get_json(f"https://api.polyhaven.com/files/{name}")
        entry = files["gltf"][RES]["gltf"]
        base = os.path.join(ROOT, "models", name)
        download(entry["url"], os.path.join(base, f"{name}.gltf"), entry.get("md5"))
        for rel, inc in entry.get("include", {}).items():
            download(inc["url"], os.path.join(base, rel), inc.get("md5"))
    for name in TEXTURES:
        print(name)
        files = get_json(f"https://api.polyhaven.com/files/{name}")
        for key, short in TEXTURE_MAPS.items():
            jpg = files[key][RES]["jpg"]
            download(jpg["url"], os.path.join(ROOT, "textures", name, f"{short}.jpg"), jpg.get("md5"))


if __name__ == "__main__":
    sys.exit(main())
