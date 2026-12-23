class_name RoomTheme
extends RefCounted
## The library rooms you can live in. Each sets the room's surfaces, its
## bookcases' wood, the rug, how the walls are trimmed, which windows it has
## and what is outside them (see Outdoors).
##   study      the original: parquet, panelling, beams, a walled garden
##   penthouse  marble and plaster, a glass wall onto a terrace over the city
##   treehouse  two floors round a living trunk, high in a forest: the library
##              with a stone fireplace, and up the ladder a bedroom, a den and a
##              landing with a balcony; a deck by the door
##   suburban   a family house: sash windows over a street of houses
##   backrooms  yellow rooms that go on for ever, and a concrete level below
##              you no-clip down to (see Backrooms)
## All but the treehouse have stairs up the front wall to an upper floor: a
## landing and two rooms, different in each house (see HomeRoom).

const THEMES := ["study", "penthouse", "treehouse", "suburban", "backrooms"]
const NAMES := {
	"study": "Study",
	"penthouse": "Penthouse",
	"treehouse": "Treehouse",
	"suburban": "Suburban house",
	"backrooms": "The back rooms",
}

## Surfaces are [texture, metres per tile, tint, normal strength] or a plain colour.
const DATA := {
	"study": {
		"floor": ["herringbone_parquet", 1.6, Color(1.0, 0.9, 0.8), 1.0],
		"wall": ["beige_wall_001", 2.0, Color(1.08, 0.97, 0.84), 0.6],
		"ceiling": ["painted_plaster_wall", 2.5, Color(0.95, 0.88, 0.8), 0.5],
		"trim": ["dark_wood", 1.2, Color(0.95, 0.85, 0.8), 1.0],
		"case": ["dark_wood", 1.2, Color(0.95, 0.85, 0.8)],
		"case_dark": Color(0.55, 0.5, 0.48),
		"panelling": "panels",
		"crown": true,
		"beams": true,
		"rug": ["red", Color(0.11, 0.12, 0.2)],
		"outside": "garden",
		"lights": "cups",
	},
	"penthouse": {
		"floor": ["marble_01", 2.0, Color(1.0, 0.99, 0.97), 0.6],
		"wall": Color(0.9, 0.89, 0.87),
		"ceiling": Color(0.95, 0.95, 0.94),
		"trim": Color(0.08, 0.08, 0.09),
		"case": ["oak_veneer_01", 1.2, Color(1.0, 0.95, 0.9)],
		"case_dark": Color(0.62, 0.56, 0.5),
		"panelling": "skirting",
		"crown": false,
		"beams": false,
		"rug": ["grey", Color(0.2, 0.2, 0.22)],
		"outside": "city",
		"lights": "recessed",
	},
	"treehouse": {
		"floor": ["weathered_planks", 2.0, Color(1.0, 0.95, 0.9), 1.0],
		"wall": ["wooden_planks", 2.0, Color(1.0, 0.92, 0.82), 1.0],
		"ceiling": ["wood_planks_grey", 2.0, Color(0.95, 0.9, 0.84), 1.0],
		"trim": ["weathered_planks", 1.5, Color(0.75, 0.66, 0.56), 1.0],
		"case": ["wooden_planks", 1.2, Color(0.9, 0.8, 0.68)],
		"case_dark": Color(0.5, 0.42, 0.36),
		"panelling": "none",
		"crown": false,
		"beams": true,
		"rug": ["rust", Color(0.2, 0.15, 0.1)],
		"outside": "forest",
		"lights": "lanterns",
	},
	"suburban": {
		"floor": ["wood_floor", 2.0, Color(1.0, 0.95, 0.9), 1.0],
		"wall": ["painted_plaster_wall", 2.5, Color(1.12, 1.1, 0.98), 0.4],
		"ceiling": ["painted_plaster_wall", 2.5, Color(1.15, 1.14, 1.1), 0.3],
		"trim": Color(0.93, 0.92, 0.88),
		"case": ["walnut_veneer", 1.2, Color(1.0, 0.92, 0.85)],
		"case_dark": Color(0.55, 0.48, 0.42),
		"panelling": "panels",
		"crown": true,
		"beams": false,
		"rug": ["blue", Color(0.12, 0.14, 0.22)],
		"outside": "street",
		"lights": "cups",
	},
	# (Built by Backrooms: these are only its bookcases' finish.)
	"backrooms": {
		"floor": Color(0.62, 0.54, 0.3),
		"wall": Color(0.8, 0.7, 0.36),
		"ceiling": Color(0.82, 0.79, 0.66),
		"trim": Color(0.5, 0.42, 0.22),
		"case": ["white_planks_clean", 1.4, Color(0.86, 0.8, 0.6)],
		"case_dark": Color(0.55, 0.5, 0.36),
		"panelling": "none",
		"crown": false,
		"beams": false,
		"rug": ["grey", Color(0.2, 0.2, 0.22)],
		"outside": "backrooms",
		"lights": "none",
	},
}


static func valid(name: String) -> String:
	return name if name in THEMES else "study"


static func data(name: String) -> Dictionary:
	return DATA[valid(name)]


## A surface's material from its spec (see DATA).
static func material(spec: Variant) -> Material:
	if spec is Color:
		return Mats.lit(spec, 0.45)
	var a: Array = spec
	return Mats.pbr(str(a[0]), float(a[1]), a[2], float(a[3]) if a.size() > 3 else 1.0)


## Where the windows (and doors) are: [wall, along, width, sill, height, style].
## Walls: 1 front (behind you as you arrive), 3 right. `along` runs along the
## wall: +x on the front wall, -z on the side walls.
static func openings(name: String, size: float) -> Array:
	var q := size / 4.0
	var h := size / 2.0
	# The stairs climb the front wall from its left end (closed underneath
	# in the older houses): a window past the top, another by the door end
	# of the right wall.
	var st := HomeRoom.stair_line(size)
	var past: float = (float(st.x1) + h) / 2.0
	match valid(name):
		"penthouse":
			# Floor-to-ceiling glass behind the stairs, the door past them.
			return [[1, 0.0, size - 0.5, 0.0, 2.8, "glasswall", past, 1.2]]
		"treehouse":
			return [
				[1, -q, 1.0, 1.0, 1.2, "casement"],
				[1, q, 1.0, 1.0, 1.2, "casement"],
				[1, 0.0, 0.95, 0.0, 2.25, "door"],
			]
		"backrooms":
			return []
		"suburban":
			return [
				[1, past, 1.0, 0.95, 1.55, "sash"],
				[3, -(h - 1.2), 1.0, 0.95, 1.55, "sash"],
			]
	return [[1, past, 1.1, 1.0, 1.5, "casement"], [3, -(h - 1.2), 1.1, 1.0, 1.5, "casement"]]


## Upstairs windows (and glass), as openings above: [wall, along, width,
## sill, height, style], heights from the upper floor.
static func upper_openings(name: String, size: float) -> Array:
	var q := size / 4.0
	match valid(name):
		"penthouse":
			return [
				[1, 0.0, size - 0.5, 0.0, 2.4, "glasswall"],
				[2, 1.9, 0.9, 0.3, 1.9, "casement"],
				[3, 0.8, 0.9, 0.3, 1.9, "casement"],
			]
		"suburban":
			return [
				[1, -q, 1.0, 0.85, 1.35, "sash"],
				[1, q, 1.0, 0.85, 1.35, "sash"],
				[2, 0.6, 1.0, 0.85, 1.35, "sash"],
				[3, 0.8, 1.0, 0.85, 1.35, "sash"],
			]
		"study":
			return [
				[1, -q, 1.1, 0.9, 1.3, "casement"],
				[1, q, 1.1, 0.9, 1.3, "casement"],
				[2, 1.9, 1.0, 0.9, 1.3, "casement"],
				[3, 0.8, 1.0, 0.9, 1.3, "casement"],
			]
	return []
