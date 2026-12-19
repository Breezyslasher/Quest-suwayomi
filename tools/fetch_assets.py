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
    # Store looks
    "mid_century_lounge_chair",     # modern
    "modern_coffee_table_02",       # modern; penthouse
    "hanging_industrial_lamp",      # modern, comic
    "calathea_orbifolia_01",        # modern; penthouse
    "Chandelier_03",                # antique
    "ArmChair_01",                  # antique; suburban house
    "wooden_lantern_01",            # Tokyo; treehouse
    "chinese_stool",                # Tokyo
    "bar_chair_round_01",           # comic
    "standing_chalkboard_01",       # comic, Tokyo
    # Library rooms
    "sofa_03",                      # penthouse
    "modern_arm_chair_01",          # penthouse
    "barrel_stove",                 # treehouse
    "throw_pillows_01",             # treehouse
    "Lantern_01",                   # treehouse
    "Sofa_01",                      # suburban house
    "scandinavian_masonry_heater",  # suburban house (fireplace)
    "CoffeeTable_01",               # suburban house
    "street_lamp_01",               # outside the suburban house
    # Treehouse, both floors
    "GothicBed_01",                 # bedroom
    "painted_wooden_nightstand",    # bedroom
    "painted_wooden_cabinet",       # bedroom wardrobe
    "vintage_wooden_drawer_01",     # bedroom chest of drawers
    "ornate_mirror_01",             # bedroom
    "Rockingchair_01",              # by the fireplace
    "painted_wooden_sofa",          # den
    "WoodenTable_02",               # den
    "small_wooden_table_01",        # library, by the rug
    "painted_wooden_chair_01",      # den writing desk
    "Shelf_01",                     # wall shelves
    # Upstairs in the other houses, and the bin
    "metal_trash_can",              # the bin (its rusty twin is stripped out)
    "vintage_day_bed",              # study bedroom
    "ClassicNightstand_01",         # study and penthouse bedrooms
    "WoodenTable_03",               # study writing desk
    "metal_office_desk",            # suburban home office
    "television_02",                # suburban TV room, penthouse lounge
    "coffee_table_round_01",        # penthouse lounge
]
TEXTURES = [
    "herringbone_parquet",         # floor
    "beige_wall_001",              # walls
    "painted_plaster_wall",        # ceiling
    "dark_wood",                   # bookcases, panelling, beams, frames
    "quatrefoil_jacquard_fabric",  # rug
    "walnut_veneer",               # bookstore woodwork
    "concrete_floor_02",           # modern store floor
    "white_plaster_02",            # modern store, penthouse, house walls
    "oak_veneer_01",               # modern shelving, Tokyo, penthouse
    "red_brick_03",                # antique store walls
    "wood_floor",                  # antique store, suburban house floors
    "marble_01",                   # penthouse floor, Tokyo store floor
    "wooden_planks",               # treehouse walls
    "weathered_planks",            # treehouse floor, outdoor decking
    "bark_willow_02",              # tree trunks
    "leafy_grass",                 # lawns
    "forest_ground_04",            # forest floor
    "snow_02",                     # winter ground
    "brown_mud_leaves_01",         # autumn ground
    "asphalt_02",                  # street
    "wood_planks_grey",            # house siding
    "roof_09",                     # house roofs, treehouse roof
    "castle_wall_slates",          # treehouse fireplace
    "white_planks_clean",          # suburban house siding
    "clay_roof_tiles",             # study roof
    "grey_roof_tiles",             # suburban roof
    "concrete_tile_facade",        # penthouse outside walls
    "stone_wall_02",               # plinths, chimneys' caps
    "stone_pathway",               # garden path
]
# Skies seen through the windows: Poly Haven HDRIs ("pure sky", no ground),
# their tonemapped JPG cut down to 2048x1024.
SKIES = {
    "day": "kloofendal_48d_partly_cloudy_puresky",
    "overcast": "kloofendal_overcast_puresky",
    "evening": "belfast_sunset_puresky",
    "night": "qwantani_night_puresky",
}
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
    for short, name in SKIES.items():
        out = os.path.join(ROOT, "skies", f"{short}.jpg")
        if os.path.exists(out):
            continue
        print(name)
        files = get_json(f"https://api.polyhaven.com/files/{name}")
        tmp = out + ".full.jpg"
        download(files["tonemapped"]["url"], tmp)
        from PIL import Image
        Image.open(tmp).convert("RGB").resize((2048, 1024), Image.LANCZOS).save(out, quality=88)
        os.remove(tmp)
        print("  ", os.path.relpath(out, ROOT))


if __name__ == "__main__":
    sys.exit(main())
