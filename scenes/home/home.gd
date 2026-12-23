class_name HomeRoom
extends Node3D
## The home library: a warm room sized to fit your bookcases, one per
## category, around the walls (left wall, back wall, right wall), with a
## reading chair. Origin at floor centre; the player starts near the front
## facing -Z.

## You slipped through to somewhere else in the room (the back rooms'
## no-clipping): put the player here.
signal noclip(to: Transform3D)

const WALL_H := 3.0
const MIN_SIZE := 6.5
## Doorways between rooms upstairs: tall enough to walk through standing up.
const DOOR_W := 1.0
const DOOR_H := 2.25
const GAP := 0.25
## Bookcases stand this far off the wall, clear of the panelling.
const WALL_INSET := 0.055
## The upper floor (every house has one): its floor height and room height.
const UPPER_Y := WALL_H + 0.15
const UPPER_H := 2.5
## Stairs up the front wall (all but the treehouse, which has its ladder):
## steps, tread depth, width, and the room left before the first step in
## the front-left corner.
const STAIR_RISERS := 17
const STAIR_TREAD := 0.26
const STAIR_W := 1.0
const STAIR_START := 0.9
## Upstairs, the landing along the front: its depth to the rooms' wall.
const LANDING := 2.2

var size := MIN_SIZE
var books_root: Node3D
var cases: Array = []
var _env: WorldEnvironment
## The room's own lighting (a bookstore swaps in its own while you're there).
var _home_env: Environment
var _ceiling_lights: Array = []
var _lamp: OmniLight3D
## The room you live in (RoomTheme) and the season outside its windows.
var theme_name := ""
var season_name := ""
var windows: Array[RoomWindow] = []
var _theme: Dictionary
var _outdoors: Outdoors
var _shelves: Array = []
var _skies := {}
## The treehouse's ladder between its floors.
var ladder: Ladder
var _fireplace: Fireplace
## Lights on each floor: only the floor you're on is lit (lights cost a pass
## each on the Quest, and floors don't block light).
var _upper_lights: Array[Light3D] = []
var _lower_lights: Array[Light3D] = []
var _building_upper := false
var _on_floor := -1
## Bedside and other reading lamps, as bright as the main lamp.
var _reading_lights: Array[Light3D] = []
## The room's sounds, and where fires crackle ([position, dB]).
var _ambience: Ambience
var _fire_spots: Array = []
## The upstairs shelves this room was built with.
var _built_upstairs := {}
var _static: Node3D
## The bin: books put in it and the lid put back on leave the library.
var bin: TrashCan
var backrooms: Backrooms
var remove_on_server: Callable = Api.remove_from_library
## Bumped on every build, so a slower earlier build stops adding books.
var _generation := 0
## Books added per frame: enough to fill shelves quickly, few enough that
## the headset never stalls.
const BOOKS_PER_FRAME := 12
## ...and no more than this much of a frame (a Quest frame is 13.9 ms).
const FRAME_BUDGET_USEC := 4000


func _ready() -> void:
	_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	Book.drop_handlers.append(try_reshelve)
	_home_env = env
	_env.environment = env
	add_child(_env)
	books_root = Node3D.new()
	books_root.name = "Books"
	add_child(books_root)
	build([])


func _exit_tree() -> void:
	Book.drop_handlers.erase(try_reshelve)


## A series just bought: onto the end of its category's bookcase, or the room
## is laid out again when that bookcase is full or doesn't exist yet.
func add_book(m: Dictionary) -> void:
	var cat := int(m.categories[0]) if not (m.categories as Array).is_empty() else 0
	for bc: Bookcase in cases:
		if bc.category_id == cat and bc.has_room_for(m):
			bc.mangas.append(m)
			var slots := bc.slots()
			var slot: Array = slots[bc.mangas.size() - 1]
			var book := Book.new()
			book.setup(m, slot[1], slot[2])
			book.shelf_case = bc
			bc.books.append(book)
			books_root.add_child(book)
			_reslot(bc)
			bc.update_count()
			bc.flash("New: %s" % str(m.get("title", "")))
			return
	build(Library.shelves)


## Rebuild the room around these shelves ([{name, mangas}]).
func build(shelves: Array) -> void:
	for b in books_root.get_children():
		b.queue_free()
	if _static != null:
		_static.queue_free()
	cases.clear()
	windows.clear()
	ladder = null
	bin = null
	_ceiling_lights.clear()
	_upper_lights.clear()
	_lower_lights.clear()
	_reading_lights.clear()
	_building_upper = false
	_on_floor = -1
	_fireplace = null
	backrooms = null
	_lamp = null
	_fire_spots.clear()
	_shelves = shelves
	_built_upstairs = Settings.upstairs_shelves.duplicate()
	theme_name = RoomTheme.valid(Settings.room_theme)
	season_name = Settings.season_now()
	_theme = RoomTheme.data(theme_name)
	var case_wood: Array = _theme.case
	Bookcase.finish = case_wood
	Bookcase.dark_tint = _theme.case_dark
	_static = Node3D.new()
	_static.name = "Room"
	add_child(_static)

	# Categories put on the treehouse's upstairs bookcases go up there (as
	# much as fits; the rest stays down here). The rest: very large
	# categories split into several cases, then the room sized so everything
	# fits on the left, back and right walls.
	var spots := _upstairs_spots()
	var up_pieces: Array = []  # [spot, piece]
	var pieces: Array = []
	for shelf in shelves:
		var id := int(shelf.get("id", 0))
		var mangas: Array = shelf.mangas
		# A category split over several bookcases numbers them: upstairs
		# first (in spot order), then downstairs.
		var parts: Array = []  # [spot or null, mangas]
		for spot: Dictionary in spots:
			if int(Settings.upstairs_shelves.get(spot.name, -1)) == id and not mangas.is_empty():
				var n := _fitting(mangas, int(spot.cols))
				parts.append([spot, mangas.slice(0, n)])
				mangas = mangas.slice(n)
		if not mangas.is_empty():
			var cols := Bookcase.capacity_columns(mangas)
			var max_cols := 5
			if cols <= max_cols:
				parts.append([null, mangas])
			else:
				var per := int(ceil(float(mangas.size()) / ceil(float(cols) / max_cols)))
				for i in range(0, mangas.size(), per):
					parts.append([null, mangas.slice(i, i + per)])
		for i in parts.size():
			var part_mangas: Array = parts[i][1]
			var title: String = shelf.name if parts.size() == 1 else "%s (%d)" % [shelf.name, i + 1]
			if parts[i][0] != null:
				var spot: Dictionary = parts[i][0]
				up_pieces.append([spot, {"title": title, "id": id, "mangas": part_mangas, "columns": int(spot.cols)}])
			else:
				pieces.append({"title": title, "id": id, "mangas": part_mangas, "columns": Bookcase.capacity_columns(part_mangas)})
	var total := 0.0
	for p in pieces:
		total += Bookcase.width_for(p.columns) + GAP
	# Usable wall is about 3 * size - 6 m (left and right lose the front corners).
	# (The family house gives up a little more of its left wall to the stove.)
	var lost := 8.2 + (1.35 if theme_name == "suburban" else 0.0)
	size = maxf(MIN_SIZE, ceilf((total + lost) / 3.0))
	if theme_name == "backrooms":
		backrooms = Backrooms.new()
		backrooms.name = "Backrooms"
		_static.add_child(backrooms)
		backrooms.build(self, size)
		_lamp = OmniLight3D.new()
		_lamp.visible = false
		_static.add_child(_lamp)
	else:
		_build_shell()
		_build_furniture()
	_place_bin()
	_place_cases(pieces)
	# Where they stand depends on the room's size, just settled above (their
	# names and widths don't), so place them from a fresh list.
	_place_upstairs(_upstairs_spots(), up_pieces)
	_build_outdoors()
	_ambience = Ambience.new()
	_ambience.name = "Ambience"
	_static.add_child(_ambience)
	_ambience.setup(str(_theme.outside), season_name, Settings.lighting, _fire_spots, windows)
	_fill_shelves()
	apply_lighting(Settings.lighting)


## Settings changed: a new room is built, a new season dressed outside, and
## the light set.
func apply_settings() -> void:
	if RoomTheme.valid(Settings.room_theme) != theme_name or (not _upstairs_spots().is_empty() and Settings.upstairs_shelves != _built_upstairs):
		build(_shelves)
		return
	if Settings.season_now() != season_name:
		if HouseOutside.pitched(theme_name) and (Settings.season_now() == "winter") != (season_name == "winter"):
			build(_shelves)  # snow on (or off) the roof
			return
		season_name = Settings.season_now()
		_build_outdoors()
	apply_lighting(Settings.lighting)


func _build_shell() -> void:
	var s := size
	var h := s / 2.0
	var t := _theme
	var slabs := Slabs.new()
	var trim := RoomTheme.material(t.trim)
	var floor_mat := RoomTheme.material(t.floor)
	var wall := RoomTheme.material(t.wall)
	var ceiling := RoomTheme.material(t.ceiling)
	slabs.add(floor_mat, Vector3(s, 0.1, s), Vector3(0, -0.05, 0))
	Mats.collider(_static, Vector3(s, 0.1, s), Vector3(0, -0.05, 0), 1)
	var openings := RoomTheme.openings(theme_name, s)
	# Each wall: [length, inner face centre, which way into the room, turned].
	var walls := [
		[s, Vector3(0, 0, -h), Vector3(0, 0, 1), Basis.IDENTITY],
		[s, Vector3(0, 0, h), Vector3(0, 0, -1), Basis.IDENTITY],
		[s, Vector3(-h, 0, 0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
		[s, Vector3(h, 0, 0), Vector3(-1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
	]
	for wi in walls.size():
		var w: Array = walls[wi]
		var length: float = w[0]
		var at: Vector3 = w[1]
		var into: Vector3 = w[2]
		var turn: Basis = w[3]
		var along := turn * Vector3(1, 0, 0)
		var holes: Array = []
		for o: Array in openings:
			if int(o[0]) == wi:
				holes.append(o)
		_wall(slabs, wall, length, at, into, turn, holes)
		var low := _spans(length, holes, 0.5)  # windows sit on the panelling
		# The side walls' trims stop against the back and front walls' (where
		# both ran into the corner, they overlapped and flickered).
		var side := wi >= 2
		var fit := func(sp: Vector2, d: float) -> Vector2:
			if not side:
				return sp
			return Vector2(sp.x + (d if sp.x <= -length / 2.0 + 0.001 else 0.0), sp.y - (d if sp.y >= length / 2.0 - 0.001 else 0.0))
		match str(t.panelling):
			"panels":
				# Skirting, panels between stiles, and a rail on top.
				for sp0: Vector2 in low:
					for piece: Array in [[0.9, 0.02, 0.45], [0.14, 0.035, 0.07], [0.05, 0.05, 0.925], [0.025, 0.03, 0.885]]:
						var sp: Vector2 = fit.call(sp0, float(piece[1]))
						var mid := at + along * (sp.x + sp.y) / 2.0
						slabs.add(trim, Vector3(sp.y - sp.x, float(piece[0]), float(piece[1])), mid + into * (float(piece[1]) / 2.0) + Vector3(0, float(piece[2]), 0), turn)
					var sp: Vector2 = fit.call(sp0, 0.05)
					var l := sp.y - sp.x
					var n := maxi(1, int(floor(l / 0.9)))
					for i in n + 1:
						var off := sp.x + 0.04 + i * (l - 0.08) / n
						slabs.add(trim, Vector3(0.07, 0.72, 0.03), at + into * 0.015 + along * off + Vector3(0, 0.5, 0), turn)
			"skirting":
				for sp0: Vector2 in _spans(length, holes, 0.2):
					var sp: Vector2 = fit.call(sp0, 0.015)
					var mid := at + along * (sp.x + sp.y) / 2.0
					slabs.add(trim, Vector3(sp.y - sp.x, 0.08, 0.015), mid + into * 0.0075 + Vector3(0, 0.04, 0), turn)
		if bool(t.crown):
			for sp0: Vector2 in _spans(length, holes, WALL_H, WALL_H - 0.12):
				for piece: Array in [[0.09, 0.03, WALL_H - 0.045], [0.04, 0.06, WALL_H - 0.02]]:
					var sp: Vector2 = fit.call(sp0, float(piece[1]))
					var mid := at + along * (sp.x + sp.y) / 2.0
					slabs.add(trim, Vector3(sp.y - sp.x, float(piece[0]), float(piece[1])), mid + into * (float(piece[1]) / 2.0) + Vector3(0, float(piece[2]), 0), turn)
		# The windows and doors themselves.
		var yaw := atan2(into.x, into.z)
		for o: Array in holes:
			var a: float = o[1]
			var ow: float = o[2]
			var sill: float = o[3]
			var oh: float = o[4]
			var kind: String = o[5]
			var pos := at + along * a + Vector3(0, sill, 0)
			if kind == "glasswall":
				_glass_wall(pos, ow, oh, yaw, along, float(o[6]) - a if o.size() > 6 else 0.0, float(o[7]) if o.size() > 7 else 2.0)
			else:
				windows.append(RoomWindow.make_window(_static, kind, Vector2(ow, oh), pos, yaw, trim))
	# Ceiling, with beams in the older rooms.
	var well := stairwell(s) if has_stairs() else Rect2()
	if theme_name == "treehouse":
		_slab_with_hole(slabs, ceiling, s, WALL_H + 0.05, 0.1, _hatch(), false)
	elif has_stairs():
		_slab_with_hole(slabs, ceiling, s, WALL_H + 0.05, 0.1, well, false)
	else:
		slabs.add(ceiling, Vector3(s, 0.1, s), Vector3(0, WALL_H + 0.05, 0))
	if bool(t.beams):
		var x := -h + 1.2
		while x < h - 0.5:
			if well.has_area() and x > well.position.x - 0.1 and x < well.end.x + 0.1:
				# Stopping short of the stairwell.
				var z_end := well.position.y
				slabs.add(trim, Vector3(0.16, 0.18, z_end + h), Vector3(x, WALL_H - 0.09, (z_end - h) / 2.0))
			else:
				slabs.add(trim, Vector3(0.16, 0.18, s), Vector3(x, WALL_H - 0.09, 0))
			x += 1.6
	slabs.build(_static, "Shell")
	for lx: float in [-s / 4.0, s / 4.0]:
		for lz: float in [-s / 4.0, s / 4.0]:
			_ceiling_light(Vector3(lx, WALL_H, lz))
	if theme_name == "study":
		# A chandelier over the middle of the room.
		var chandelier := Mats.model(_static, "Chandelier_02", Vector3(0, WALL_H - 0.92, 0.1), 0.0, 1.0, false)
		chandelier.name = "Chandelier"
		_add_light(Vector3(0, WALL_H - 0.7, 0.1), s * 0.6, 1.4)


## A wall with rectangular openings cut out of it: whole-height pieces between
## the openings, and pieces above and below each one. Solid to the player.
func _wall(slabs: Slabs, mat: Material, length: float, at: Vector3, into: Vector3, turn: Basis, holes: Array, height: float = WALL_H) -> void:
	var along := turn * Vector3(1, 0, 0)
	var sorted := holes.duplicate()
	sorted.sort_custom(func(p: Array, q: Array) -> bool: return float(p[1]) < float(q[1]))
	var pieces: Array = []  # [a0, a1, y0, y1]
	var cursor := -length / 2.0
	for o: Array in sorted:
		var a0: float = float(o[1]) - float(o[2]) / 2.0
		var a1: float = float(o[1]) + float(o[2]) / 2.0
		var y0: float = o[3]
		var y1: float = float(o[3]) + float(o[4])
		if a0 > cursor:
			pieces.append([cursor, a0, 0.0, height])
		if y0 > 0.001:
			pieces.append([a0, a1, 0.0, y0])
		if y1 < height - 0.001:
			pieces.append([a0, a1, y1, height])
		cursor = a1
	if cursor < length / 2.0:
		pieces.append([cursor, length / 2.0, 0.0, height])
	for p: Array in pieces:
		var l: float = float(p[1]) - float(p[0])
		var ht: float = float(p[3]) - float(p[2])
		var centre := at - into * 0.05 + along * (float(p[0]) + float(p[1])) / 2.0 + Vector3(0, (float(p[2]) + float(p[3])) / 2.0, 0)
		slabs.add(mat, Vector3(l, ht, 0.1), centre, turn)
		Mats.collider(_static, (turn * Vector3(l, ht, 0.1)).abs(), centre, 1)


## The stretches of a wall clear of openings that reach below `below` (and,
## for things up by the ceiling, above `above`).
func _spans(length: float, holes: Array, below: float, above: float = -1.0) -> Array:
	var cuts: Array = []
	for o: Array in holes:
		var y0: float = o[3]
		var y1: float = float(o[3]) + float(o[4])
		if y0 < below and (above < 0.0 or y1 > above):
			cuts.append(Vector2(float(o[1]) - float(o[2]) / 2.0 - 0.04, float(o[1]) + float(o[2]) / 2.0 + 0.04))
	cuts.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var out: Array = []
	var cursor := -length / 2.0
	for c: Vector2 in cuts:
		if c.x > cursor + 0.02:
			out.append(Vector2(cursor, c.x))
		cursor = maxf(cursor, c.y)
	if cursor < length / 2.0 - 0.02:
		out.append(Vector2(cursor, length / 2.0))
	return out


## The penthouse's front: floor-to-ceiling glass in slim black frames, with a
## sliding door onto the terrace `door_at` along from the middle (none when
## `door_w` is 0).
func _glass_wall(pos: Vector3, width: float, height: float, yaw: float, along: Vector3, door_at: float = 0.0, door_w: float = 2.0) -> void:
	var metal := Mats.lit(Color(0.07, 0.07, 0.08), 0.35, 0.6)
	if door_w > 0.0:
		windows.append(RoomWindow.make_window(_static, "slider", Vector2(door_w, height), pos + along * door_at, yaw, metal))
	var s := Slabs.new()
	var b := Basis(Vector3.UP, yaw)
	var stretches: Array = [[-width / 2.0, width / 2.0]]
	if door_w > 0.0:
		stretches = [[-width / 2.0, door_at - door_w / 2.0], [door_at + door_w / 2.0, width / 2.0]]
	for st: Array in stretches:
		var a0: float = st[0]
		var a1: float = st[1]
		if a1 - a0 < 0.05:
			continue
		var side := 1.0
		var mid := (a0 + a1) / 2.0
		var span := a1 - a0
		var centre := pos + along * mid + Vector3(0, height / 2.0, 0) + b * Vector3(0, 0, -0.05)
		var pane := Mats.box(_static, Vector3(span, height, 0.01), centre, RoomWindow.glass())
		pane.basis = b
		pane.name = "Glass"
		Mats.collider(_static, (b * Vector3(span, height, 0.1)).abs(), centre, 1)
		var n := maxi(1, int(ceil(span / 1.5)))
		for i in n + 1:
			var a := side * (a0 + span * i / n)
			s.add(metal, Vector3(0.05, height, 0.1), pos + along * a + Vector3(0, height / 2.0, 0) + b * Vector3(0, 0, -0.05), b)
		s.add(metal, Vector3(span, 0.06, 0.12), pos + along * mid + Vector3(0, 0.03, 0) + b * Vector3(0, 0, -0.05), b)
		s.add(metal, Vector3(span, 0.06, 0.12), pos + along * mid + Vector3(0, height - 0.03, 0) + b * Vector3(0, 0, -0.05), b)
	s.build(_static, "GlassFrames")


## A ceiling light in the theme's style, with its lamp.
func _ceiling_light(at: Vector3, drop: float = 0.75, reach: float = -1.0) -> void:
	match str(_theme.lights):
		"recessed":
			var rim := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.1
			cyl.bottom_radius = 0.1
			cyl.height = 0.01
			rim.mesh = cyl
			rim.material_override = Mats.glow(Color(1.0, 0.95, 0.88), 3.0)
			rim.position = at - Vector3(0, 0.004, 0)
			_static.add_child(rim)
		"lanterns":
			Mats.box(_static, Vector3(0.012, drop, 0.012), at - Vector3(0, drop / 2.0, 0), Mats.lit(Color(0.1, 0.08, 0.06)))
			Mats.model(_static, "Lantern_01", at - Vector3(0, drop + 0.29, 0), 0.0, 1.0, false)
			var flame := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.025
			sm.height = 0.06
			flame.mesh = sm
			flame.material_override = Mats.glow(Color(1.0, 0.7, 0.35), 4.0)
			flame.position = at - Vector3(0, drop + 0.17, 0)
			_static.add_child(flame)
		_:
			var cup := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.07
			cyl.bottom_radius = 0.13
			cyl.height = 0.08
			cup.mesh = cyl
			cup.material_override = Mats.lit(Color(0.75, 0.55, 0.3), 0.35, 0.8)
			cup.position = at - Vector3(0, 0.04, 0)
			_static.add_child(cup)
			var glow := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 0.09
			sphere.height = 0.09
			sphere.is_hemisphere = true
			glow.mesh = sphere
			glow.material_override = Mats.glow(Color(1.0, 0.82, 0.6), 2.5)
			glow.position = at - Vector3(0, 0.08, 0)
			glow.rotation.x = PI
			_static.add_child(glow)
	_add_light(at - Vector3(0, 0.35, 0), size * 0.75 if reach < 0.0 else reach, 1.2)


func _add_light(at: Vector3, reach: float, attenuation: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color(1.0, 0.8, 0.58) if theme_name != "penthouse" else Color(1.0, 0.92, 0.82)
	light.omni_range = reach
	light.omni_attenuation = attenuation
	light.shadow_enabled = false
	_static.add_child(light)
	_ceiling_lights.append(light)
	if _building_upper:
		_upper_lights.append(light)
	else:
		_lower_lights.append(light)


func _build_furniture() -> void:
	var s := size
	var rug: Array = _theme.rug
	# A woven medallion rug in the middle (one patterned top, no stacked layers).
	Mats.rug(_static, str(rug[0]), Vector2(3.3, 2.2), Vector3(0, 0, 0.1 if theme_name != "penthouse" else -0.2), rug[1])
	match theme_name:
		"penthouse":
			_furnish_penthouse()
		"treehouse":
			_furnish_treehouse()
		"suburban":
			_furnish_suburban()
		_:
			_reading_corner("GreenChair_01", true)
	if has_stairs():
		_build_stairs()
		_build_house_upstairs()
		HouseOutside.build(_static, theme_name, size, season_name)
	if _lamp == null:
		_lamp = OmniLight3D.new()
		_lamp.position = Vector3(s / 2.0 - 1.0, 1.2, s / 2.0 - 1.6)
		_lamp.omni_range = 3.5
		_static.add_child(_lamp)
	_lamp.light_color = Color(1.0, 0.75, 0.48)
	_lamp.shadow_enabled = false


## The reading chair front-right, with a footstool (or not) and the side
## table with its oil lamp.
func _reading_corner(chair_model: String, footstool: bool) -> void:
	var s := size
	var chair_at := Vector3(s / 2.0 - 1.3, 0, s / 2.0 - 1.4)
	# Models face +Z: turn it to look across the room.
	var facing := deg_to_rad(-135)
	var chair := Mats.model(_static, chair_model, chair_at, facing)
	Seat.add(chair)
	chair.name = "ReadingChair"
	if footstool:
		var fwd := Basis(Vector3.UP, facing) * Vector3(0, 0, 1)
		var stool := Mats.model(_static, "Ottoman_01", chair_at + fwd * 0.85, facing, 0.7)
		Seat.add(stool)
	var table_at := Vector3(s / 2.0 - 0.5, 0, s / 2.0 - 2.25)
	var table := Mats.model(_static, "side_table_01", table_at, -PI / 2.0)
	Mats.model(_static, "vintage_oil_lamp", table_at + Vector3(0.05, 0.55, -0.1))
	Mats.model(_static, "potted_plant_04", table_at + Vector3(-0.05, 0.55, 0.13), 0.6)
	_lamp = OmniLight3D.new()
	_lamp.position = table_at + Vector3(0.05, 1.05, -0.1)
	_lamp.omni_range = 3.5
	_static.add_child(_lamp)


## A long sofa facing the glass, a coffee table, an armchair, a pendant over
## the table; outside, a terrace with a glass balustrade.
func _furnish_penthouse() -> void:
	var s := size
	var h := s / 2.0
	var sofa := Mats.model(_static, "sofa_03", Vector3(0, 0, -0.75), 0.0)
	Seat.add(sofa)
	var table := Mats.model(_static, "modern_coffee_table_02", Vector3(0, 0, 0.45), 0.0)
	var chair := Mats.model(_static, "modern_arm_chair_01", Vector3(1.85, 0, 0.35), -PI / 2.0)
	Seat.add(chair)
	Mats.model(_static, "modern_ceiling_lamp_01", Vector3(0, WALL_H - 1.17, 0.45), 0.0, 1.0, false)
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, WALL_H - 1.1, 0.45)
	_lamp.omni_range = 4.0
	_static.add_child(_lamp)
	# A plant by the door; the other under the floating stairs.
	Mats.model(_static, "potted_plant_02", Vector3(h - 0.45, 0, h - 0.45))
	Mats.model(_static, "potted_plant_02", Vector3(0.3, 0, h - 0.5))
	# The terrace.
	var deck := 3.5
	var slabs := Slabs.new()
	var boards := Mats.pbr("wood_planks_grey", 1.5, Color(0.95, 0.93, 0.9))
	var metal := Mats.lit(Color(0.07, 0.07, 0.08), 0.35, 0.6)
	var stone := Mats.pbr("concrete_floor_02", 2.0, Color(0.85, 0.85, 0.85))
	slabs.add(boards, Vector3(s, 0.1, deck), Vector3(0, -0.05, h + deck / 2.0))
	slabs.add(stone, Vector3(s + 0.3, 0.35, deck + 0.15), Vector3(0, -0.275, h + deck / 2.0 + 0.075))
	Mats.collider(_static, Vector3(s, 0.1, deck), Vector3(0, -0.05, h + deck / 2.0), 1)
	var rail_h := 1.1
	var edges := [
		[Vector3(0, 0, h + deck), s, Basis.IDENTITY],
		[Vector3(-h, 0, h + deck / 2.0), deck, Basis(Vector3.UP, PI / 2.0)],
		[Vector3(h, 0, h + deck / 2.0), deck, Basis(Vector3.UP, PI / 2.0)],
	]
	for e: Array in edges:
		var at: Vector3 = e[0]
		var l: float = e[1]
		var b: Basis = e[2]
		var pane := Mats.box(_static, Vector3(l, rail_h - 0.1, 0.012), at + Vector3(0, rail_h / 2.0, 0), RoomWindow.glass())
		pane.basis = b
		slabs.add(metal, Vector3(l + 0.05, 0.05, 0.06), at + Vector3(0, rail_h, 0), b)
		Mats.collider(_static, (b * Vector3(l, rail_h + 0.4, 0.1)).abs(), at + Vector3(0, (rail_h + 0.4) / 2.0, 0), 1)
	slabs.build(_static, "Terrace")
	for side: float in [-1.0, 1.0]:
		Seat.add(Mats.model(_static, "mid_century_lounge_chair", Vector3(side * (h - 1.2), 0, h + 1.9), side * deg_to_rad(-20) + PI))
		Mats.model(_static, "potted_plant_02", Vector3(side * (h - 0.4), 0, h + deck - 0.4))


## The library floor: a stone fireplace with a rocking chair, a lamp table and
## the ladder up through the hatch; then the floor above, and outside, a deck
## with a rope ladder and the posts the house stands on.
func _furnish_treehouse() -> void:
	var s := size
	var h := s / 2.0
	# The tree the house is built round, up through both floors.
	_bark(Vector3(-h + 0.45, -6.0, h - 0.45), 6.0 + UPPER_Y + UPPER_H + 0.3 + Outdoors.HOUSE_TREE_ABOVE, 0.5)
	# A slate fireplace on the right wall, by the door end.
	var fc := h - 1.3
	_fireplace = Fireplace.new()
	_fireplace.name = "Fireplace"
	_fireplace.height = WALL_H
	_fireplace.position = Vector3(h, 0, fc)
	_fireplace.rotation.y = -PI / 2.0
	_static.add_child(_fireplace)
	_fire_spots.append([Vector3(h - 0.35, 0.45, fc), -4.0])
	_lower_lights.append(_fireplace.light)
	Mats.model(_static, "vintage_oil_lamp", Vector3(h - 0.32, 1.29, fc - 0.6))
	Mats.model(_static, "potted_plant_04", Vector3(h - 0.32, 1.29, fc + 0.6), 0.0, 0.8)
	# A rocking chair turned to the fire, and a table with a lantern.
	var chair_at := Vector3(h - 1.6, 0, fc + 0.55)
	var to_fire := Vector3(h, 0, fc) - chair_at
	var chair := Mats.model(_static, "Rockingchair_01", chair_at, atan2(to_fire.x, to_fire.z))
	Seat.add(chair)
	chair.name = "RockingChair"
	var table_at := Vector3(h - 1.6, 0, fc - 0.6)
	var table := Mats.model(_static, "small_wooden_table_01", table_at, PI / 2.0)
	Mats.model(_static, "wooden_lantern_01", table_at + Vector3(0, 0.53, 0.15))
	_lamp = OmniLight3D.new()
	_lamp.position = table_at + Vector3(0, 0.95, 0.15)
	_lamp.omni_range = 3.5
	_static.add_child(_lamp)
	_lower_lights.append(_lamp)
	# The ladder up the left wall, through the hatch: really climbed.
	ladder = Ladder.new()
	ladder.name = "Ladder"
	ladder.top = UPPER_Y
	ladder.top_exit = Vector3(0, UPPER_Y, 1.4)
	ladder.position = Vector3(-h, 0, _hatch().get_center().y)
	ladder.rotation.y = PI / 2.0
	_static.add_child(ladder)
	_build_upstairs()
	# Outside: the deck by the door, its railing and the ladder down.
	var planks := Mats.pbr("weathered_planks", 1.5, Color(0.9, 0.85, 0.8))
	var rail := Mats.pbr("wooden_planks", 1.5, Color(0.8, 0.7, 0.6))
	var slabs := Slabs.new()
	var deck := Vector2(3.4, 2.2)
	slabs.add(planks, Vector3(deck.x, 0.1, deck.y), Vector3(0, -0.05, h + deck.y / 2.0))
	Mats.collider(_static, Vector3(deck.x, 0.1, deck.y), Vector3(0, -0.05, h + deck.y / 2.0), 1)
	for px: float in [-deck.x / 2.0 + 0.05, deck.x / 2.0 - 0.05]:
		for pz: float in [h + 0.05, h + deck.y - 0.05]:
			slabs.add(rail, Vector3(0.09, 1.05, 0.09), Vector3(px, 0.525, pz))
	var sides := [
		[Vector3(0, 0, h + deck.y - 0.05), deck.x, Basis.IDENTITY],
		[Vector3(-deck.x / 2.0 + 0.05, 0, h + deck.y / 2.0), deck.y, Basis(Vector3.UP, PI / 2.0)],
		[Vector3(deck.x / 2.0 - 0.05, 0, h + deck.y / 2.0), deck.y, Basis(Vector3.UP, PI / 2.0)],
	]
	for e: Array in sides:
		var at: Vector3 = e[0]
		var l: float = e[1]
		var b: Basis = e[2]
		for y: float in [0.5, 1.0]:
			slabs.add(rail, Vector3(l, 0.07, 0.05), at + Vector3(0, y, 0), b)
		Mats.collider(_static, (b * Vector3(l, 1.4, 0.1)).abs(), at + Vector3(0, 0.7, 0), 1)
	# Beams under the floor, and the posts down to the forest floor.
	for z: float in [-h + 0.3, 0.0, h - 0.3, h + deck.y - 0.2]:
		slabs.add(rail, Vector3(s + 0.2, 0.25, 0.2), Vector3(0, -0.225, z))
	slabs.build(_static, "Deck")
	for p: Vector3 in [Vector3(h - 0.3, 0, -h + 0.3), Vector3(-h + 0.3, 0, -h + 0.3), Vector3(h - 0.3, 0, h - 0.3), Vector3(-1.5, 0, h + deck.y - 0.2), Vector3(1.5, 0, h + deck.y - 0.2)]:
		_bark(p + Vector3(0, -6.0, 0), 5.9, 0.18)
	# A rope ladder hanging off the side of the deck.
	var rope := Mats.lit(Color(0.62, 0.52, 0.36), 0.9)
	var lx := deck.x / 2.0 + 0.05
	var lz := h + deck.y / 2.0
	for dz: float in [-0.25, 0.25]:
		Mats.box(_static, Vector3(0.025, 6.0, 0.025), Vector3(lx, -3.0, lz + dz), rope)
	var y := -0.3
	while y > -5.8:
		Mats.box(_static, Vector3(0.05, 0.04, 0.55), Vector3(lx, y, lz), rail)
		y -= 0.35


## The bookcase spots upstairs: [{name, label, cols, pos, yaw}]. Each is
## sized for the smallest room, so it always fits.
func _upstairs_spots() -> Array:
	var h := size / 2.0
	var hm := MIN_SIZE / 2.0
	var u := UPPER_Y
	var off := Bookcase.DEPTH / 2.0 + WALL_INSET
	if has_stairs():
		# On the landing's wall between the two doors, and on each room's
		# back wall.
		var labels: Array = {"study": ["Gallery", "Bedroom", "Writing room"], "penthouse": ["Gallery", "Bedroom", "Lounge"], "suburban": ["Landing", "Office", "TV room"]}[theme_name]
		return [
			{"name": theme_name + "_landing", "label": labels[0], "cols": _cols_for(2.0 * (hm / 2.0 - DOOR_W / 2.0 - 0.07) + 0.1),  # between the door frames
				"pos": Vector3(0, u, h - LANDING + off), "yaw": 0.0},
			{"name": theme_name + "_left", "label": labels[1], "cols": _cols_for(hm - 0.6),
				"pos": Vector3(-h / 2.0, u, -h + off), "yaw": 0.0},
			{"name": theme_name + "_right", "label": labels[2], "cols": _cols_for(hm - 0.6),
				"pos": Vector3(h / 2.0, u, -h + off), "yaw": 0.0},
		]
	if theme_name == "backrooms":
		# Level 1: its back wall and the two side walls.
		return [
			{"name": "backrooms_back", "label": "Level 1", "cols": _cols_for(hm * 2.0 - 2.4),
				"pos": Vector3(0, u, -h + off), "yaw": 0.0},
			{"name": "backrooms_left", "label": "Storage", "cols": _cols_for(hm * 2.0 - 3.2),
				"pos": Vector3(-h + off, u, -h + 0.5 + Bookcase.width_for(_cols_for(hm * 2.0 - 3.2)) / 2.0), "yaw": PI / 2.0},
			{"name": "backrooms_right", "label": "Lost and found", "cols": _cols_for(hm * 2.0 - 3.2),
				"pos": Vector3(h - off, u, -h + 0.5 + Bookcase.width_for(_cols_for(hm * 2.0 - 3.2)) / 2.0), "yaw": -PI / 2.0},
		]
	if theme_name != "treehouse":
		return []
	return [
		{"name": "den", "label": "Den", "cols": _cols_for(hm - 0.45),
			"pos": Vector3((0.25 + h - 0.2) / 2.0, u, 0.05 + off), "yaw": 0.0},
		{"name": "bedroom", "label": "Bedroom", "cols": _cols_for(hm - 1.5),
			"pos": Vector3(h - off, u, (-h + 0.3 - 1.2) / 2.0), "yaw": -PI / 2.0},
		{"name": "bedside", "label": "Bedroom window", "cols": _cols_for(hm - 1.35),
			"pos": Vector3(-h + off, u, (-(h - 1.55) - 0.2) / 2.0), "yaw": PI / 2.0},
	]


## How many columns of bookcase fit a stretch of wall (with its cornice).
static func _cols_for(length: float) -> int:
	var c := 1
	while Bookcase.width_for(c + 1) + 0.2 <= length:
		c += 1
	return c


## How many of these series (from the start) fit on `cols` columns.
static func _fitting(mangas: Array, cols: int) -> int:
	var per_column := (Bookcase.COLUMN_W - 0.04) * Bookcase.ROWS
	var total := 0.0
	for i in mangas.size():
		total += Book.thickness_for(int(mangas[i].get("chapter_count", 0))) + Bookcase.BOOK_GAP
		if int(ceil(total / per_column)) > cols:
			return i
	return mangas.size()


## The upstairs bookcases: the category each shows, or an empty one. Point at
## its sign and press to change it.
func _place_upstairs(spots: Array, up_pieces: Array) -> void:
	for spot: Dictionary in spots:
		var piece := {"title": "Empty shelf", "id": -1, "mangas": [], "columns": int(spot.cols)}
		for up: Array in up_pieces:
			if (up[0] as Dictionary).name == spot.name:
				piece = up[1]
		var bc := _add_case(piece, spot.pos, float(spot.yaw))
		bc.hint = "point here to change" if int(piece.id) >= 0 else "point here and press to pick a category"
		bc.update_count()
		var pick := ShelfPicker.new()
		pick.name = "Pick"
		pick.spot = str(spot.name)
		pick.case = bc
		var w := minf(bc.width() * 0.9, 2.0)
		pick.area = Vector3(w, Bookcase.SIGN_H, 0.06)
		pick.position = Vector3(0, Bookcase.height() + Bookcase.SIGN_H / 2.0 + 0.12, 0.04)
		bc.add_child(pick)
		pick.pressed.connect(cycle_upstairs.bind(pick.spot))


## Put the next category on an upstairs bookcase (one not already up there),
## or empty it after the last; then lay the house out again.
func cycle_upstairs(spot: String) -> void:
	# A category already upstairs is skipped, unless some of it is still
	# downstairs: then this bookcase can take more of it.
	var spots := _upstairs_spots()
	var order: Array = [-1]
	for shelf in _shelves:
		var id := int(shelf.get("id", 0))
		var room := 0
		for sp: Dictionary in spots:
			if sp.name != spot and int(Settings.upstairs_shelves.get(sp.name, -1)) == id:
				room += int(sp.cols)
		if room == 0 or _fitting(shelf.mangas, room) < (shelf.mangas as Array).size():
			order.append(id)
	var now := int(Settings.upstairs_shelves.get(spot, -1))
	var i := order.find(now)
	var next: int = order[(i + 1) % order.size()]
	Settings.upstairs_shelves[spot] = next
	Settings.save_settings()
	build(_shelves)
	for bc: Bookcase in cases:
		var pick := bc.get_node_or_null("Pick") as ShelfPicker
		if pick != null and pick.spot == spot:
			bc.flash("Now: %s" % bc.title if next >= 0 else "Emptied")


## A bookcase's sign upstairs, as a button.
class ShelfPicker extends UIButton:
	var area := Vector3.ONE
	var spot := ""
	var case: Bookcase

	func _ready() -> void:
		var body := Mats.collider(self, area, Vector3.ZERO, UI_LAYER)
		body.set_meta("ui_button", self)

	func set_hovered(on: bool) -> void:
		_hovered = on
		if case != null and case.sign_label != null:
			case.sign_label.modulate = Color(1.3, 1.15, 0.8) if on else Color.WHITE

	func press() -> void:
		pressed.emit()


## The treehouse's hatch between the floors, in the front-left of the room
## beside the trunk: x, z (as Rect2 x, y).
func _hatch() -> Rect2:
	var h := size / 2.0
	return Rect2(-h, h - 2.1, 1.0, 1.0)


## A floor or ceiling the size of the room with a rectangular hole in it.
func _slab_with_hole(slabs: Slabs, mat: Material, s: float, y: float, thick: float, hole: Rect2, solid: bool) -> void:
	var h := s / 2.0
	var x0 := hole.position.x
	var x1 := hole.end.x
	var z0 := hole.position.y
	var z1 := hole.end.y
	for p: Array in [[-h, x0, -h, h], [x1, h, -h, h], [x0, x1, -h, z0], [x0, x1, z1, h]]:
		var w: float = float(p[1]) - float(p[0])
		var d: float = float(p[3]) - float(p[2])
		if w < 0.001 or d < 0.001:
			continue
		var centre := Vector3((float(p[0]) + float(p[1])) / 2.0, y, (float(p[2]) + float(p[3])) / 2.0)
		slabs.add(mat, Vector3(w, thick, d), centre)
		if solid:
			# Thick enough that nothing falls through.
			Mats.collider(_static, Vector3(w, 0.2, d), centre + Vector3(0, thick / 2.0 - 0.1, 0), 1)


## Up the ladder: a bedroom at the back, a den with a stove front-right, a
## landing with a reading nook and a balcony front-left, under a roof.
func _build_upstairs() -> void:
	var s := size
	var h := s / 2.0
	var q := s / 4.0
	var u := UPPER_Y
	var t := _theme
	var wall := RoomTheme.material(t.wall)
	var trim := RoomTheme.material(t.trim)
	var boards := RoomTheme.material(t.floor)
	var ceiling := RoomTheme.material(t.ceiling)
	var rail := Mats.pbr("wooden_planks", 1.5, Color(0.8, 0.7, 0.6))
	var hatch := _hatch()
	_building_upper = true
	var slabs := Slabs.new()
	# Floorboards over the library's ceiling, open at the hatch; a beamed
	# ceiling and a shingled roof with eaves.
	_slab_with_hole(slabs, boards, s, u - 0.025, 0.05, hatch, true)
	slabs.add(ceiling, Vector3(s, 0.1, s), Vector3(0, u + UPPER_H + 0.05, 0))
	var bx := -h + 1.2
	while bx < h - 0.5:
		slabs.add(trim, Vector3(0.14, 0.16, s), Vector3(bx, u + UPPER_H - 0.08, 0))
		bx += 1.6
	slabs.add(Mats.pbr("roof_09", 2.0), Vector3(s + 0.9, 0.12, s + 0.9), Vector3(0, u + UPPER_H + 0.16, 0))
	# A band of planks round the outside between the floors.
	for e: Array in [[Vector3(0, 0, -h - 0.06), Basis.IDENTITY], [Vector3(0, 0, h + 0.06), Basis.IDENTITY], [Vector3(-h - 0.06, 0, 0), Basis(Vector3.UP, PI / 2.0)], [Vector3(h + 0.06, 0, 0), Basis(Vector3.UP, PI / 2.0)]]:
		var at: Vector3 = e[0]
		slabs.add(trim, Vector3(s + 0.24, 0.32, 0.04), at + Vector3(0, WALL_H + 0.08, 0), e[1])
	# Outside walls, with windows and the door to the balcony.
	var outside := [
		[Vector3(0, u, -h), Vector3(0, 0, 1), Basis.IDENTITY, [[0, -q, 1.0, 1.0, 1.1, "casement"]]],
		[Vector3(0, u, h), Vector3(0, 0, -1), Basis.IDENTITY, [[0, -q, 0.9, 0.0, DOOR_H - 0.05, "door"], [0, q, 1.0, 1.0, 1.1, "casement"]]],
		[Vector3(-h, u, 0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0), [[0, h - 0.9, 1.0, 1.0, 1.1, "casement"]]],
		[Vector3(h, u, 0), Vector3(-1, 0, 0), Basis(Vector3.UP, PI / 2.0), [[0, -q, 1.0, 1.0, 1.1, "casement"]]],
	]
	for w: Array in outside:
		var at: Vector3 = w[0]
		var into: Vector3 = w[1]
		var turn: Basis = w[2]
		var holes: Array = w[3]
		_wall(slabs, wall, s, at, into, turn, holes, UPPER_H)
		var along := turn * Vector3(1, 0, 0)
		for o: Array in holes:
			var pos := at + along * float(o[1]) + Vector3(0, float(o[3]), 0)
			windows.append(RoomWindow.make_window(_static, str(o[5]), Vector2(float(o[2]), float(o[4])), pos, atan2(into.x, into.z), trim))
	# Inside walls with doorways: bedroom behind, landing and den in front.
	_wall(slabs, wall, s, Vector3(0, u, 0.05), Vector3(0, 0, 1), Basis.IDENTITY, [[0, -q, DOOR_W, 0.0, DOOR_H, ""]], UPPER_H)
	_door_frame(slabs, trim, Vector3(-q, u, 0), Vector3(1, 0, 0), Basis.IDENTITY, DOOR_W, DOOR_H)
	_wall(slabs, wall, h, Vector3(0.05, u, h / 2.0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0), [[0, 0.0, DOOR_W, 0.0, DOOR_H, ""]], UPPER_H)
	_door_frame(slabs, trim, Vector3(0, u, h / 2.0), Vector3(0, 0, -1), Basis(Vector3.UP, PI / 2.0), DOOR_W, DOOR_H)
	# A railing either side of the hatch; the side facing the room is open,
	# where you step onto the ladder.
	var x1 := hatch.end.x
	var z0 := hatch.position.y
	var z1 := hatch.end.y
	# Its rails and posts are handholds too: grab them from the ladder to
	# pull yourself up onto the landing.
	var holds := Ladder.climbable("RailingGrip")
	for z: float in [z0, z1]:
		slabs.add(rail, Vector3(0.07, 1.0, 0.07), Vector3(x1, u + 0.5, z))
		Ladder.grab_shape(holds, Vector3(0.1, 1.0, 0.1), Vector3(x1, u + 0.5, z))
		for y: float in [0.5, 0.98]:
			slabs.add(rail, Vector3(x1 + h, 0.06, 0.05), Vector3((x1 - h) / 2.0, u + y, z))
			Ladder.grab_shape(holds, Vector3(x1 + h, 0.09, 0.09), Vector3((x1 - h) / 2.0, u + y, z))
		Mats.collider(_static, Vector3(x1 + h, 1.1, 0.1), Vector3((x1 - h) / 2.0, u + 0.55, z), 1)
	_static.add_child(holds)
	# The balcony outside the landing's door.
	var bal := Rect2(-q - 1.0, h, 2.0, 1.2)
	var deck_boards := Mats.pbr("weathered_planks", 1.5, Color(0.9, 0.85, 0.8))
	slabs.add(deck_boards, Vector3(bal.size.x, 0.1, bal.size.y), Vector3(bal.get_center().x, u - 0.05, bal.get_center().y))
	Mats.collider(_static, Vector3(bal.size.x, 0.2, bal.size.y), Vector3(bal.get_center().x, u - 0.1, bal.get_center().y), 1)
	# Its railing is a handhold in VR, like the hatch's.
	var bal_grip := Ladder.climbable("BalconyGrip")
	for px: float in [bal.position.x + 0.04, bal.end.x - 0.04]:
		slabs.add(rail, Vector3(0.08, 1.05, 0.08), Vector3(px, u + 0.525, bal.end.y - 0.04))
		Ladder.grab_shape(bal_grip, Vector3(0.11, 1.05, 0.11), Vector3(px, u + 0.525, bal.end.y - 0.04))
		for y: float in [0.5, 1.0]:
			slabs.add(rail, Vector3(0.05, 0.07, bal.size.y), Vector3(px, u + y, bal.get_center().y))
			Ladder.grab_shape(bal_grip, Vector3(0.09, 0.1, bal.size.y), Vector3(px, u + y, bal.get_center().y))
		Mats.collider(_static, Vector3(0.1, 1.4, bal.size.y), Vector3(px, u + 0.7, bal.get_center().y), 1)
	for y: float in [0.5, 1.0]:
		slabs.add(rail, Vector3(bal.size.x, 0.07, 0.05), Vector3(bal.get_center().x, u + y, bal.end.y - 0.04))
		Ladder.grab_shape(bal_grip, Vector3(bal.size.x, 0.1, 0.09), Vector3(bal.get_center().x, u + y, bal.end.y - 0.04))
	_static.add_child(bal_grip)
	Mats.collider(_static, Vector3(bal.size.x, 1.4, 0.1), Vector3(bal.get_center().x, u + 0.7, bal.end.y - 0.04), 1)
	slabs.build(_static, "Upstairs")
	# Lanterns: one in each room.
	_ceiling_light(Vector3(0, u + UPPER_H, -h / 2.0), 0.2, 3.4)
	_ceiling_light(Vector3(-h / 2.0 + 0.3, u + UPPER_H, h / 2.0 + 0.2), 0.2, 3.0)
	_ceiling_light(Vector3(h / 2.0, u + UPPER_H, h / 2.0), 0.2, 3.0)
	# Bedroom: the bed against the back wall between nightstands, a rug, a
	# dresser with a mirror over it, and a cabinet.
	var bed := Mats.model(_static, "GothicBed_01", Vector3(0.35, u, -h + 1.08))
	bed.name = "Bed"
	for side: float in [-1.0, 1.0]:
		Mats.model(_static, "painted_wooden_nightstand", Vector3(0.35 + side * 1.08, u, -h + 0.32))
	var bedside := Vector3(1.43, u + 0.62, -h + 0.32)
	Mats.model(_static, "vintage_oil_lamp", bedside)
	var bl := OmniLight3D.new()
	bl.position = bedside + Vector3(0, 0.45, 0.1)
	bl.light_color = Color(1.0, 0.75, 0.48)
	bl.omni_range = 2.6
	_static.add_child(bl)
	_reading_lights.append(bl)
	_upper_lights.append(bl)
	Mats.rug(_static, "rust", Vector2(2.4, 1.6), Vector3(0.35, u, -h + 2.25), Color(0.2, 0.15, 0.1))
	var dresser := Mats.model(_static, "vintage_wooden_drawer_01", Vector3(h - 1.05, u, -0.53), PI)
	Mats.model(_static, "ornate_mirror_01", Vector3(h - 1.05, u + 1.7, -0.08), PI, 1.0, false)
	# Den: a wooden sofa under the side window with a little table before it,
	# the barrel stove in the front corner, and (see _upstairs_spots) a
	# bookcase on the inner wall.
	var sofa := Mats.model(_static, "painted_wooden_sofa", Vector3(h - 0.42, u, h / 2.0 + 0.1), -PI / 2.0)
	Seat.add(sofa)
	sofa.name = "Sofa"
	Mats.model(_static, "WoodenTable_02", Vector3(h - 1.25, u, h / 2.0 + 0.1))
	var stove_at := Vector3(0.55, u, h - 0.55)
	_fire_spots.append([stove_at + Vector3(0, 0.5, 0), -12.0])
	Mats.model(_static, "barrel_stove", stove_at, PI * 0.75)
	Mats.box(_static, Vector3(0.12, UPPER_H + 0.4 - 0.86, 0.12), stove_at + Vector3(0, (UPPER_H + 0.4 + 0.86) / 2.0, 0), Mats.lit(Color(0.12, 0.12, 0.13), 0.5, 0.6))
	var glow := OmniLight3D.new()
	glow.position = stove_at + Vector3(0.35, 0.5, -0.35)
	glow.light_color = Color(1.0, 0.55, 0.25)
	glow.light_energy = 0.9
	glow.omni_range = 2.4
	_static.add_child(glow)
	_upper_lights.append(glow)
	# Landing: a shelf and floor cushions to read on.
	Mats.model(_static, "Shelf_01", Vector3(-0.19, u, h * 0.2), -PI / 2.0)
	Mats.model(_static, "throw_pillows_01", Vector3(-h / 2.0 + 0.2, u, h * 0.3), PI / 2.0)
	_building_upper = false


## Does this house have stairs (and an upper floor up them)?
func has_stairs() -> bool:
	return theme_name in ["study", "penthouse", "suburban"]


## The flight up the front wall, from its left end: where the first step
## starts (x0) and the top one ends (x1), its two sides (z0 open, z1 the
## wall), and each step's rise.
static func stair_line(s: float) -> Dictionary:
	var h := s / 2.0
	var x0 := -h + STAIR_START
	return {"x0": x0, "x1": x0 + (STAIR_RISERS - 1) * STAIR_TREAD, "z0": h - STAIR_W, "z1": h, "rise": UPPER_Y / STAIR_RISERS}


## The hole in the upper floor over the stairs (x, z as Rect2 x, y): from
## where your head would meet the ceiling to the top step.
static func stairwell(s: float) -> Rect2:
	var st := stair_line(s)
	var start: float = float(st.x0) + 1.0
	return Rect2(start, float(st.z0), float(st.x1) - start, STAIR_W)


## The height of the stairs' nosings (the line your feet follow) at x.
static func stair_height(s: float, x: float) -> float:
	var st := stair_line(s)
	var from: float = float(st.x0) - STAIR_TREAD
	return clampf((x - from) / (float(st.x1) - from), 0.0, 1.0) * UPPER_Y


## A box from `a` to `b` (in a vertical plane), `section` thick across.
func _slant(slabs: Slabs, mat: Material, a: Vector3, b: Vector3, section: Vector2) -> void:
	var d := b - a
	var turn := Basis(Vector3(0, 0, 1), atan2(d.y, d.x))
	slabs.add(mat, Vector3(Vector2(d.x, d.y).length(), section.x, section.y), (a + b) / 2.0, turn)


## A solid box turned any way, for walls and rails that slope.
func _block(size: Vector3, xf: Transform3D) -> void:
	var body := StaticBody3D.new()
	body.name = "Block"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.transform = xf
	_static.add_child(body)


## The stairs up the front wall, in the house's style: the study's solid
## dark oak with a red runner, the family house's white risers and a
## carpet, the penthouse's floating oak treads on a steel spine behind
## glass. Underfoot they're one smooth slope (a step at a time would trip
## the body), solid underneath.
func _build_stairs() -> void:
	var s := size
	var st := stair_line(s)
	var x0: float = st.x0
	var x1: float = st.x1
	var z0: float = st.z0
	var z1: float = st.z1
	var rise: float = st.rise
	var t := STAIR_TREAD
	var zc := (z0 + z1) / 2.0
	var u := UPPER_Y
	var slabs := Slabs.new()
	var trim := RoomTheme.material(_theme.trim)
	var floating := theme_name == "penthouse"
	var tread_mat := trim
	var riser_mat := trim
	var rail_mat := trim
	var spindle_mat := trim
	var runner: Material = null
	match theme_name:
		"study":
			runner = Mats.lit(Color(0.42, 0.07, 0.09), 0.9)
		"suburban":
			tread_mat = RoomTheme.material(_theme.floor)
			rail_mat = RoomTheme.material(_theme.case)
			runner = Mats.lit(Color(0.13, 0.17, 0.3), 0.9)
		"penthouse":
			tread_mat = RoomTheme.material(["oak_veneer_01", 1.2, Color(1.0, 0.95, 0.9)])
			rail_mat = Mats.lit(Color(0.07, 0.07, 0.08), 0.35, 0.6)
			spindle_mat = rail_mat
	for i in STAIR_RISERS - 1:
		var xa := x0 + i * t
		var top := (i + 1) * rise
		if floating:
			slabs.add(tread_mat, Vector3(t - 0.012, 0.05, STAIR_W), Vector3(xa + t / 2.0, top - 0.025, zc))
		else:
			# Each step a block down to the floor: closed underneath.
			slabs.add(riser_mat, Vector3(t, top - 0.03, STAIR_W - 0.01), Vector3(xa + t / 2.0, (top - 0.03) / 2.0, zc + 0.005))
			slabs.add(tread_mat, Vector3(t + 0.025, 0.03, STAIR_W), Vector3(xa + t / 2.0 - 0.0125, top - 0.015, zc))
		if runner != null:
			slabs.add(runner, Vector3(t, 0.006, 0.62), Vector3(xa + t / 2.0, top + 0.003, zc))
			slabs.add(runner, Vector3(0.006, rise - 0.03, 0.62), Vector3(xa - 0.003, top - rise / 2.0 - 0.015, zc))
	var foot := Vector3(x0 - t, 0, 0)
	var head := Vector3(x1, u, 0)
	if floating:
		# The steel spine under the treads.
		_slant(slabs, rail_mat, foot + Vector3(t * 0.6, -0.05, zc), head + Vector3(0, -0.12, zc), Vector2(0.14, 0.1))
	# The balustrade on the open side: a handrail over the nosings, with
	# spindles (or a glass panel) down to the steps, and a post at the foot.
	var rail_h := 0.9
	_slant(slabs, rail_mat, Vector3(x0 + 0.05, stair_height(s, x0 + 0.05) + rail_h, z0 + 0.04), head + Vector3(0, rail_h, z0 + 0.04), Vector2(0.06, 0.07))
	slabs.add(rail_mat, Vector3(0.1, rail_h + 0.12, 0.1), Vector3(x0 + 0.05, (rail_h + 0.12) / 2.0 + stair_height(s, x0 + 0.05) * 0.5, z0 + 0.04))
	if floating:
		var glass_a := Vector3(x0 + 0.1, stair_height(s, x0 + 0.1) + rail_h / 2.0, z0 + 0.04)
		var glass_b := Vector3(x1, u + rail_h / 2.0, z0 + 0.04)
		var pane := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var d := glass_b - glass_a
		bm.size = Vector3(Vector2(d.x, d.y).length(), rail_h - 0.1, 0.012)
		pane.mesh = bm
		pane.material_override = RoomWindow.glass()
		pane.transform = Transform3D(Basis(Vector3(0, 0, 1), atan2(d.y, d.x)), (glass_a + glass_b) / 2.0)
		pane.name = "StairGlass"
		_static.add_child(pane)
	else:
		for i in STAIR_RISERS - 1:
			var xb := x0 + i * t + t / 2.0
			var y0 := (i + 1) * rise
			var y1 := stair_height(s, xb) + rail_h
			slabs.add(spindle_mat, Vector3(0.03, y1 - y0, 0.03), Vector3(xb, (y0 + y1) / 2.0, z0 + 0.04))
	slabs.build(_static, "Stairs")
	# Underfoot: a wedge through the nosings, from the floor to the landing.
	var body := StaticBody3D.new()
	body.name = "StairSlope"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var wedge := ConvexPolygonShape3D.new()
	wedge.points = PackedVector3Array([
		Vector3(foot.x, 0, z0), Vector3(x1, 0, z0), Vector3(x1, u, z0),
		Vector3(foot.x, 0, z1), Vector3(x1, 0, z1), Vector3(x1, u, z1),
	])
	cs.shape = wedge
	body.add_child(cs)
	_static.add_child(body)
	# The balustrade keeps you on them (from a little way up).
	var ra := Vector3(x0 + 0.5, stair_height(s, x0 + 0.5) + 0.55, z0 + 0.04)
	var rb := Vector3(x1, u + 0.55, z0 + 0.04)
	var rd := rb - ra
	_block(Vector3(Vector2(rd.x, rd.y).length(), 1.1, 0.08), Transform3D(Basis(Vector3(0, 0, 1), atan2(rd.y, rd.x)), (ra + rb) / 2.0))


## Up the stairs (all but the treehouse): a landing along the front with the
## stairwell, then a wall with two doors into two rooms, each house's own:
##   study      a gallery; a bedroom with a day bed; a writing room
##   suburban   a landing; a home office; a TV room
##   penthouse  a glass-walled gallery; a bedroom; a lounge
func _build_house_upstairs() -> void:
	var s := size
	var h := s / 2.0
	var q := s / 4.0
	var u := UPPER_Y
	var t := _theme
	var wall := RoomTheme.material(t.wall)
	var trim := RoomTheme.material(t.trim)
	var boards := RoomTheme.material(t.floor)
	var ceiling := RoomTheme.material(t.ceiling)
	var well := stairwell(s)
	var st := stair_line(s)
	_building_upper = true
	var slabs := Slabs.new()
	_slab_with_hole(slabs, boards, s, u - 0.025, 0.05, well, true)
	slabs.add(ceiling, Vector3(s, 0.1, s), Vector3(0, u + UPPER_H + 0.05, 0))
	var roof: Material = Mats.lit(Color(0.16, 0.16, 0.17), 0.8) if theme_name == "penthouse" else Mats.pbr("roof_09", 2.0)
	if not HouseOutside.pitched(theme_name):
		slabs.add(roof, Vector3(s + 0.6, 0.12, s + 0.6), Vector3(0, u + UPPER_H + 0.16, 0))
	# Outside walls, with their windows.
	var openings := RoomTheme.upper_openings(theme_name, s)
	var outside := [
		[Vector3(0, u, -h), Vector3(0, 0, 1), Basis.IDENTITY],
		[Vector3(0, u, h), Vector3(0, 0, -1), Basis.IDENTITY],
		[Vector3(-h, u, 0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
		[Vector3(h, u, 0), Vector3(-1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
	]
	for wi in outside.size():
		var at: Vector3 = outside[wi][0]
		var into: Vector3 = outside[wi][1]
		var turn: Basis = outside[wi][2]
		var holes: Array = openings.filter(func(o: Array) -> bool: return int(o[0]) == wi)
		_wall(slabs, wall, s, at, into, turn, holes, UPPER_H)
		var along := turn * Vector3(1, 0, 0)
		for o: Array in holes:
			var pos := at + along * float(o[1]) + Vector3(0, float(o[3]), 0)
			if str(o[5]) == "glasswall":
				_glass_wall(pos, float(o[2]), float(o[4]), atan2(into.x, into.z), along, 0.0, 0.0)
			else:
				windows.append(RoomWindow.make_window(_static, str(o[5]), Vector2(float(o[2]), float(o[4])), pos, atan2(into.x, into.z), trim))
	if str(t.panelling) != "none":
		# Skirting round the rooms.
		for e: Array in [[Vector3(0, u, -h + 0.0075), Basis.IDENTITY, s], [Vector3(-h + 0.0075, u, 0), Basis(Vector3.UP, PI / 2.0), s - 0.03], [Vector3(h - 0.0075, u, 0), Basis(Vector3.UP, PI / 2.0), s - 0.03]]:
			slabs.add(trim, Vector3(float(e[2]), 0.08, 0.015), (e[0] as Vector3) + Vector3(0, 0.04, 0), e[1])
	# The rooms' wall behind the landing, with a door into each; the wall
	# between the rooms.
	var back := h - LANDING
	_wall(slabs, wall, s, Vector3(0, u, back), Vector3(0, 0, 1), Basis.IDENTITY, [[0, -q, DOOR_W, 0.0, DOOR_H, ""], [0, q, DOOR_W, 0.0, DOOR_H, ""]], UPPER_H)
	for x: float in [-q, q]:
		_door_frame(slabs, trim, Vector3(x, u, back - 0.05), Vector3(1, 0, 0), Basis.IDENTITY, DOOR_W, DOOR_H)
	var deep := back - 0.1 + h
	_wall(slabs, wall, deep, Vector3(0.05, u, (back - 0.1 - h) / 2.0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0), [], UPPER_H)
	# A railing round the stairwell, open where the stairs arrive.
	var glass_rail := theme_name == "penthouse"
	var rail_mat: Material = Mats.lit(Color(0.07, 0.07, 0.08), 0.35, 0.6) if glass_rail else (RoomTheme.material(t.case) if theme_name == "suburban" else trim)
	var x_a := well.position.x
	var x_b := well.end.x
	var z_a := well.position.y
	var runs := [
		[Vector3(x_a, u, z_a), Vector3(x_b, u, z_a)],
		[Vector3(x_a, u, z_a), Vector3(x_a, u, h)],
	]
	for r: Array in runs:
		var a: Vector3 = r[0]
		var b: Vector3 = r[1]
		var mid := (a + b) / 2.0
		var len := a.distance_to(b)
		var turn := Basis.IDENTITY if absf(b.x - a.x) > absf(b.z - a.z) else Basis(Vector3.UP, PI / 2.0)
		slabs.add(rail_mat, Vector3(len + 0.06, 0.06, 0.07), mid + Vector3(0, 0.95, 0), turn)
		if glass_rail:
			var pane := Mats.box(_static, Vector3(len, 0.85, 0.012), mid + Vector3(0, 0.47, 0), RoomWindow.glass())
			pane.basis = turn
		else:
			var n := maxi(2, int(len / 0.13))
			for i in n + 1:
				slabs.add(trim if theme_name != "suburban" else RoomTheme.material(t.trim), Vector3(0.03, 0.92, 0.03), a + (b - a) * float(i) / n + Vector3(0, 0.46, 0))
		slabs.add(rail_mat, Vector3(0.09, 1.0, 0.09), a + Vector3(0, 0.5, 0))
		Mats.collider(_static, (turn * Vector3(len, 1.1, 0.1)).abs(), mid + Vector3(0, 0.55, 0), 1)
	slabs.build(_static, "UpperFloor")
	# A light in each room and over the landing.
	_ceiling_light(Vector3((st.x1 as float + h) / 2.0 - 0.3, u + UPPER_H, h - LANDING / 2.0), 0.2, 3.4)
	_ceiling_light(Vector3(-h / 2.0, u + UPPER_H, (back - h) / 2.0), 0.2, 3.4)
	_ceiling_light(Vector3(h / 2.0, u + UPPER_H, (back - h) / 2.0), 0.2, 3.4)
	var rooms := {
		"left": Rect2(-h, -h, h - 0.05, back - 0.1 + h),
		"right": Rect2(0.05, -h, h - 0.05, back - 0.1 + h),
	}
	match theme_name:
		"study":
			_furnish_study_upstairs(rooms, u)
		"suburban":
			_furnish_suburban_upstairs(rooms, u)
		"penthouse":
			_furnish_penthouse_upstairs(rooms, u)
	_building_upper = false


## A lamp that lights the floor it's on.
func _room_lamp(at: Vector3, reach: float = 2.6) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = Color(1.0, 0.75, 0.48)
	l.omni_range = reach
	_static.add_child(l)
	_reading_lights.append(l)
	_upper_lights.append(l)


## The study's floor above: a gallery with a clock, a bedroom with a day bed
## under the window, a wardrobe and a nightstand, and a writing room with a
## desk at the window.
func _furnish_study_upstairs(rooms: Dictionary, u: float) -> void:
	var h := size / 2.0
	var left: Rect2 = rooms.left
	var right: Rect2 = rooms.right
	# Gallery: a grandfather clock at the far end of the landing.
	Mats.model(_static, "vintage_grandfather_clock_01", Vector3(-h + 0.25, u, h - LANDING + 0.3), PI / 2.0)
	Mats.rug(_static, "red", Vector2(2.2, 0.9), Vector3(stair_line(size).x1 as float - 1.6, u, h - LANDING + 0.65), Color(0.11, 0.12, 0.2))
	# Bedroom.
	var bed := Mats.model(_static, "vintage_day_bed", Vector3(-h + 0.45, u, -0.9), PI / 2.0)
	Seat.add(bed)
	bed.name = "DayBed"
	Mats.model(_static, "ClassicNightstand_01", Vector3(-h + 0.25, u, 0.35), PI / 2.0)
	Mats.model(_static, "vintage_oil_lamp", Vector3(-h + 0.25, u + 0.7, 0.35))
	_room_lamp(Vector3(-h + 0.3, u + 1.15, 0.35))
	Mats.model(_static, "painted_wooden_cabinet", Vector3(-0.05 - 0.31, u, -1.0), -PI / 2.0)
	var painting := Mats.model(_static, "fancy_picture_frame_01", Vector3(-0.075, u + 1.75, -1.0), -PI / 2.0, 1.2, false)
	painting.name = "Painting"
	Mats.rug(_static, "rust", Vector2(1.8, 1.3), Vector3(left.get_center().x + 0.2, u, -0.6), Color(0.2, 0.15, 0.1))
	# Writing room.
	Mats.model(_static, "WoodenTable_03", Vector3(h - 0.3, u, -0.8), -PI / 2.0)
	var chair := Mats.model(_static, "painted_wooden_chair_01", Vector3(h - 0.85, u, -0.8), PI / 2.0)
	Seat.add(chair)
	Mats.model(_static, "vintage_oil_lamp", Vector3(h - 0.3, u + 0.83, -0.3))
	var arm := Mats.model(_static, "ArmChair_01", Vector3(right.position.x + 0.6, u, right.end.y - 0.7), deg_to_rad(135))
	Seat.add(arm)


## The family house's floor above: a landing with a plant, a home office
## with a desk under the window and shelves, and a TV room with a sofa.
func _furnish_suburban_upstairs(rooms: Dictionary, u: float) -> void:
	var h := size / 2.0
	var right: Rect2 = rooms.right
	Mats.model(_static, "potted_plant_02", Vector3(-h + 0.45, u, h - LANDING + 0.45))
	Mats.rug(_static, "blue", Vector2(2.0, 0.9), Vector3(stair_line(size).x1 as float - 1.6, u, h - LANDING + 0.65), Color(0.12, 0.14, 0.22))
	# Office.
	Mats.model(_static, "metal_office_desk", Vector3(-h + 0.5, u, -0.6), PI / 2.0)
	var chair := Mats.model(_static, "painted_wooden_chair_01", Vector3(-h + 1.2, u, -0.6), -PI / 2.0)
	Seat.add(chair)
	Mats.model(_static, "Shelf_01", Vector3(-0.05, u, 0.0), -PI / 2.0)
	_room_lamp(Vector3(-h + 0.5, u + 1.2, -1.2))
	# TV room.
	var sofa := Mats.model(_static, "sofa_02", Vector3(h - 0.45, u, -0.8), -PI / 2.0)
	Seat.add(sofa)
	Mats.model(_static, "small_wooden_table_01", Vector3(0.05 + 0.23, u, -0.8), PI / 2.0)
	Mats.model(_static, "television_02", Vector3(0.05 + 0.25, u + 0.533, -0.8), PI / 2.0)
	Mats.model(_static, "coffee_table_round_01", Vector3(right.get_center().x + 0.1, u, -0.8), 0.0, 0.6)
	Mats.rug(_static, "blue", Vector2(2.0, 1.5), Vector3(right.get_center().x + 0.1, u, -0.8), Color(0.12, 0.14, 0.22))
	Mats.model(_static, "standing_chalkboard_01", Vector3(right.end.x - 0.4, u, right.end.y - 0.4), deg_to_rad(-135))
	_room_lamp(Vector3(h - 0.5, u + 1.3, 0.2))


## The penthouse's floor above: a gallery behind glass, a bedroom with a low
## bed, and a lounge with two chairs, a round table and a television.
func _furnish_penthouse_upstairs(rooms: Dictionary, u: float) -> void:
	var h := size / 2.0
	var left: Rect2 = rooms.left
	var right: Rect2 = rooms.right
	var oak := RoomTheme.material(["oak_veneer_01", 1.2, Color(1.0, 0.95, 0.9)])
	Mats.model(_static, "calathea_orbifolia_01", Vector3(-h + 0.5, u, h - LANDING + 0.35), 0.0, 0.6)
	# Bedroom: a low platform bed against the left wall, linen and pillows,
	# with oak side tables.
	var bed_at := Vector3(-h + 1.05, u, -0.7)
	var s := Slabs.new()
	s.add(oak, Vector3(2.1, 0.28, 1.7), bed_at + Vector3(0, 0.14, 0))
	s.add(Mats.lit(Color(0.92, 0.91, 0.88), 0.95), Vector3(1.95, 0.2, 1.6), bed_at + Vector3(0.05, 0.38, 0))
	s.add(Mats.lit(Color(0.3, 0.33, 0.38), 0.95), Vector3(1.3, 0.05, 1.64), bed_at + Vector3(0.35, 0.5, 0))
	for dz: float in [-0.4, 0.4]:
		s.add(Mats.lit(Color(0.97, 0.96, 0.94), 0.95), Vector3(0.35, 0.12, 0.6), bed_at + Vector3(-0.7, 0.54, dz))
	s.add(oak, Vector3(0.12, 0.9, 1.9), bed_at + Vector3(-1.0, 0.45, 0))
	for dz: float in [-1.15, 1.15]:
		s.add(oak, Vector3(0.45, 0.45, 0.4), Vector3(-h + 0.25, u + 0.225, bed_at.z + dz))
	s.build(_static, "Bed")
	Mats.collider(_static, Vector3(2.1, 0.5, 1.7), bed_at + Vector3(0, 0.25, 0), 1)
	Mats.model(_static, "potted_plant_04", Vector3(-h + 0.25, u + 0.45, bed_at.z + 1.15))
	_room_lamp(Vector3(-h + 0.4, u + 1.2, bed_at.z - 1.15), 2.4)
	Mats.rug(_static, "grey", Vector2(1.6, 2.2), Vector3(left.get_center().x + 0.4, u, -0.7), Color(0.2, 0.2, 0.22))
	# Lounge: a low oak console with the television, two lounge chairs and a
	# round table.
	var tv_at := Vector3(0.05 + 0.25, u, -0.9)
	var c := Slabs.new()
	c.add(oak, Vector3(0.45, 0.42, 1.5), tv_at + Vector3(0, 0.21, 0))
	c.build(_static, "Console")
	Mats.collider(_static, Vector3(0.45, 0.42, 1.5), tv_at + Vector3(0, 0.21, 0), 1)
	Mats.model(_static, "television_02", tv_at + Vector3(0, 0.42, 0), PI / 2.0)
	for dz: float in [-0.65, 0.65]:
		var lc := Mats.model(_static, "mid_century_lounge_chair", Vector3(right.end.x - 0.7, u, tv_at.z + dz), -PI / 2.0 + dz * 0.4)
		Seat.add(lc)
	Mats.model(_static, "coffee_table_round_01", Vector3(right.get_center().x + 0.2, u, tv_at.z), 0.0, 0.55)
	Mats.model(_static, "potted_plant_02", Vector3(right.end.x - 0.4, u, right.end.y - 0.4))


## A door's frame: jambs and a head lining the opening. They stand a little
## into it, so their faces never lie on the wall's own cut faces (two
## surfaces in one place flicker).
func _door_frame(slabs: Slabs, trim: Material, base: Vector3, along: Vector3, turn: Basis, w: float, ht: float) -> void:
	const LIP := 0.015
	for side: float in [-1.0, 1.0]:
		slabs.add(trim, Vector3(0.07, ht - LIP, 0.14), base + along * side * (w / 2.0 + 0.035 - LIP) + Vector3(0, (ht - LIP) / 2.0, 0), turn)
	slabs.add(trim, Vector3(w + 0.14 - 2.0 * LIP, 0.07, 0.14), base + Vector3(0, ht + 0.035 - LIP, 0), turn)


## Only the floor you're on keeps its lights on.
func _process(_delta: float) -> void:
	if _upper_lights.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var floor_now := 1 if cam.global_position.y > UPPER_Y + 0.4 else 0
	if floor_now == _on_floor:
		return
	_on_floor = floor_now
	for l in _upper_lights:
		l.visible = floor_now == 1
	for l in _lower_lights:
		l.visible = floor_now == 0


func _bark(base: Vector3, height: float, radius: float) -> void:
	var m := Mats.pbr("bark_willow_02", 1.0).duplicate() as StandardMaterial3D
	m.uv1_scale = Vector3(maxf(1.0, round(TAU * radius / 1.2)), height / 1.2, 1)
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.92
	cyl.bottom_radius = radius * 1.1
	cyl.height = height
	cyl.radial_segments = 14
	trunk.mesh = cyl
	trunk.material_override = m
	trunk.position = base + Vector3(0, height / 2.0, 0)
	trunk.name = "Trunk"
	_static.add_child(trunk)
	var top := base.y + height
	if top > 0.5:
		Mats.collider(_static, Vector3(radius * 1.6, top, radius * 1.6), Vector3(base.x, top / 2.0, base.z), 1)


## A sofa and coffee table on the rug, the tiled stove in the corner and the
## armchair with its lamp by the window.
func _furnish_suburban() -> void:
	var s := size
	var h := s / 2.0
	var sofa := Mats.model(_static, "Sofa_01", Vector3(0, 0, -0.7), 0.0)
	Seat.add(sofa)
	var table := Mats.model(_static, "CoffeeTable_01", Vector3(0, 0, 0.45), 0.0, 0.8)
	# Against the left wall just behind the stairs, its fire facing into
	# the room.
	var stove_z := h - STAIR_W - 1.2 - 0.64  # leaving a way to the foot of the stairs
	var stove := Mats.model(_static, "scandinavian_masonry_heater", Vector3(-h + 0.72, 0, stove_z), PI / 2.0)
	_fire_spots.append([Vector3(-h + 1.2, 0.6, stove_z), -16.0])
	var fire := OmniLight3D.new()
	fire.position = Vector3(-h + 1.6, 0.6, stove_z)
	fire.light_color = Color(1.0, 0.55, 0.25)
	fire.light_energy = 0.6
	fire.omni_range = 2.2
	_static.add_child(fire)
	_reading_corner("ArmChair_01", false)
	Mats.model(_static, "modern_ceiling_lamp_01", Vector3(0, WALL_H - 1.17, 0.1), 0.0, 1.0, false)
	_add_light(Vector3(0, WALL_H - 1.05, 0.1), s * 0.6, 1.4)


## The bin, by the door end of each room.
func _place_bin() -> void:
	var h := size / 2.0
	var at := Vector3(h - 0.4, 0, h - 0.4)
	if has_stairs():
		var st := stair_line(size)
		at = Vector3(float(st.x0) + 1.4, 0, float(st.z0) - 0.35)  # by the stairs, under the banister
	match theme_name:
		"penthouse":
			at = Vector3(h - 0.45, 0, h - 1.25)
		"treehouse":
			at = Vector3(-0.85, 0, h - 0.4)
	bin = TrashCan.new()
	bin.name = "Bin"
	bin.position = at
	_static.add_child(bin)
	bin.closed_on.connect(_bin_closed.bind(bin))


## The lid went back on with books in the bin: take them out of the library.
func _bin_closed(books: Array, can: TrashCan) -> void:
	can.busy = true
	can.say("Removing from your library...", 60.0)
	var gone := 0
	var err := ""
	for b: Variant in books:
		if not is_instance_valid(b):
			continue
		var book := b as Book
		var e: String = await remove_on_server.call(int(book.manga.get("id", 0)))
		if not e.is_empty():
			err = e
			continue
		_throw_out(book)
		gone += 1
	if not is_instance_valid(can):
		return
	can.busy = false
	if not err.is_empty():
		can.say("Couldn't remove %s: %s" % ["them" if books.size() > 1 else "it", err], 6.0)
	elif gone == 1:
		can.say("Removed from your library")
	else:
		can.say("Removed %d series from your library" % gone)


## A book in the bin is gone from the library: off its bookcase for good.
func _throw_out(book: Book) -> void:
	var id := int(book.manga.get("id", 0))
	Library.forget(id)
	_shelves = Library.shelves
	var bc := book.shelf_case as Bookcase
	if bc != null and is_instance_valid(bc):
		bc.books.erase(book)
		bc.mangas = bc.mangas.filter(func(m: Dictionary) -> bool: return int(m.get("id", 0)) != id)
		_reslot(bc)
		bc.update_count()
	book.queue_free()


## Build (or rebuild) the view outside for the season.
func _build_outdoors() -> void:
	if _outdoors != null:
		_outdoors.queue_free()
		_outdoors = null
	if backrooms != null:
		return  # no outside: it just goes on
	_outdoors = Outdoors.new()
	_outdoors.name = "Outdoors"
	add_child(_outdoors)
	_outdoors.build(str(_theme.outside), season_name, size)


func _place_cases(pieces: Array) -> void:
	var s := size
	# The back wall (the one you face when you arrive) fills first, centred;
	# what doesn't fit goes on the side walls, alternating left and right and
	# working from the back corners towards you.
	# Corners: a bookcase sticks out of its wall by its depth and cornice
	# (about half a metre), so the back wall's cases stop short of the
	# corners and the side walls' cases start past them.
	var corner := Bookcase.DEPTH + WALL_INSET + 0.2
	var back_len := s - 2.0 * corner
	var back: Array = []
	var used := 0.0
	var rest: Array = []
	for p in pieces:
		var w := Bookcase.width_for(p.columns)
		if rest.is_empty() and used + w <= back_len + 0.01:
			back.append(p)
			used += w + GAP
		else:
			rest.append(p)
	var x := -(used - GAP) / 2.0
	for p in back:
		var w := Bookcase.width_for(p.columns)
		_add_case(p, Vector3(x + w / 2.0, 0, -s / 2.0 + Bookcase.DEPTH / 2.0 + WALL_INSET), 0.0)
		x += w + GAP
	# Keep the front corners free around the door end (and, in the family
	# house, the stove's corner by the stairs).
	var side_len: Array[float] = [s - corner - 2.4, s - corner - 2.4]
	if theme_name == "suburban":
		side_len[0] = s - corner - STAIR_W - 1.2 - 1.28 - 0.25
	var along: Array[float] = [0.0, 0.0]  # left, right
	var side := 0
	for p in rest:
		var w := Bookcase.width_for(p.columns)
		if along[side] + w > side_len[side] + 0.01:
			side = 1 - side
		if along[side] + w > side_len[side] + 0.01:
			push_warning("Room ran out of wall for '%s'" % p.title)
			continue
		var z: float = -s / 2.0 + corner + along[side] + w / 2.0
		if side == 0:
			_add_case(p, Vector3(-s / 2.0 + Bookcase.DEPTH / 2.0 + WALL_INSET, 0, z), PI / 2.0)
		else:
			_add_case(p, Vector3(s / 2.0 - Bookcase.DEPTH / 2.0 - WALL_INSET, 0, z), -PI / 2.0)
		along[side] += w + GAP
		side = 1 - side


func _add_case(p: Dictionary, pos: Vector3, face: float) -> Bookcase:
	var bc := Bookcase.new()
	bc.title = p.title
	bc.category_id = int(p.get("id", 0))
	# Its own list: books moved between cases change it.
	bc.mangas = (p.mangas as Array).duplicate()
	bc.columns = p.columns
	bc.position = pos
	bc.rotation.y = face
	_static.add_child(bc)
	cases.append(bc)
	return bc


## Put the books on the shelves a few per frame, starting with the case you
## face, so the room shows up at once and the headset keeps drawing.
func _fill_shelves() -> void:
	_generation += 1
	var gen := _generation
	var queue: Array = []
	for bc in cases:
		for slot in bc.slots():
			slot.append(bc)
			queue.append(slot)
	Diag.log("room %.1f m, %d bookcases, placing %d books" % [size, cases.size(), queue.size()])
	var made := 0
	var prev: Book = null
	var frame_start := Time.get_ticks_usec()
	for slot in queue:
		if gen != _generation:
			return  # the room was rebuilt meanwhile
		var book := Book.new()
		book.setup(slot[0], slot[1], slot[2])
		book.shelf_case = slot[3]
		(slot[3] as Bookcase).books.append(book)
		if prev != null and not bool(slot[2].front):
			book.shelf_prev = prev
			prev.shelf_next = book
		prev = book
		books_root.add_child(book)
		made += 1
		# A few books per frame, within a slice of the frame's time, so the
		# headset keeps its frame rate while the shelves fill.
		if made % BOOKS_PER_FRAME == 0 or Time.get_ticks_usec() - frame_start > FRAME_BUDGET_USEC:
			await get_tree().process_frame
			frame_start = Time.get_ticks_usec()
	if not queue.is_empty():
		Diag.log("all %d books on the shelves" % made)


## Where the player starts: front of the room, facing the back wall.
func start_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0, size / 2.0 - 1.6))


## Light the world with another environment (null: the room's own).
func use_environment(env: Environment) -> void:
	_env.environment = env if env != null else _home_env


func apply_lighting(preset: String) -> void:
	var env := _home_env
	if backrooms != null:
		backrooms.apply_lighting(preset, env)
		if _ambience != null:
			_ambience.set_light(str(_theme.outside), season_name, preset)
		return
	env.fog_enabled = false
	var sky := "evening"
	match preset:
		"day":
			env.ambient_light_color = Color(0.85, 0.84, 0.82) if theme_name == "penthouse" else Color(0.85, 0.82, 0.78)
			env.ambient_light_energy = 0.85 if theme_name == "penthouse" else 0.75
			_set_ceiling(0.6)
			_lamp.light_energy = 0.4
			sky = "overcast" if season_name == "winter" else "day"
		"lamp":
			env.ambient_light_color = Color(0.5, 0.4, 0.32)
			env.ambient_light_energy = 0.12
			_set_ceiling(0.08)
			_lamp.light_energy = 2.4
			sky = "night"
		_:
			env.ambient_light_color = Color(0.8, 0.66, 0.5)
			env.ambient_light_energy = 0.55
			_set_ceiling(1.0)
			_lamp.light_energy = 1.3
	for l in _reading_lights:
		l.light_energy = _lamp.light_energy * 0.7
	if _fireplace != null:
		_fireplace.set_strength(1.0 if preset == "day" else 1.8)
	env.background_mode = Environment.BG_SKY
	env.background_energy_multiplier = 0.45 if sky == "night" else 1.0
	env.sky = _sky(sky)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if _outdoors != null:
		_outdoors.apply_lighting(preset)
	if _ambience != null:
		_ambience.set_light(str(_theme.outside), season_name, preset)


## A sky panorama (assets/skies), seen through the windows.
func _sky(name: String) -> Sky:
	if not _skies.has(name):
		var mat := PanoramaSkyMaterial.new()
		mat.panorama = load("res://assets/skies/%s.jpg" % name)
		mat.filter = true
		var sky := Sky.new()
		sky.sky_material = mat
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		_skies[name] = sky
	return _skies[name]


func _set_ceiling(energy: float) -> void:
	for l in _ceiling_lights:
		l.light_energy = energy


## Asks the server to move a series: (manga_id, from_cat, to_cat) ->
## {"categories", "error"}. Tests swap in their own.
var move_on_server: Callable = Api.move_manga


## The bookcase at this point, or null.
func case_at(global_point: Vector3) -> Bookcase:
	for bc in cases:
		if is_instance_valid(bc) and bc.holds_point(global_point):
			return bc
	return null


## A book let go at a bookcase goes on it. Put on another category's
## bookcase, the series moves to that category on the server too (but not
## onto the Library bookcase). Returns
## false when the book wasn't let go at a bookcase.
func try_reshelve(book: Book) -> bool:
	var target := case_at(book.global_position)
	var source := book.shelf_case as Bookcase
	if target == null or source == null or not is_instance_valid(source):
		return false
	if target == source or target.category_id == source.category_id:
		book.return_to_shelf()
		return true
	if target.category_id < 0:
		target.flash("Pick a category for this shelf first: point at its sign")
		book.return_to_shelf()
		return true
	if target.category_id == 0:
		# The Library bookcase doesn't take books from other categories.
		target.flash("Library only holds series with no category")
		book.return_to_shelf()
		return true
	for b in target.books:
		if int(b.manga.id) == int(book.manga.id):
			target.flash("Already on %s" % target.title)
			book.return_to_shelf()
			return true
	_move_book(book, source, target)
	return true


func _move_book(book: Book, source: Bookcase, target: Bookcase) -> void:
	var m := book.manga
	var fits := target.has_room_for(m)
	if fits:
		_shift(book, source, target)
	else:
		book.return_to_shelf()
	target.flash("Moving to %s..." % target.title)
	var res: Dictionary = await move_on_server.call(int(m.id), source.category_id, target.category_id)
	if not res.error.is_empty():
		Diag.log("move to '%s' failed: %s" % [target.title, res.error])
		if fits and is_instance_valid(book) and is_instance_valid(source) and is_instance_valid(target) and book.shelf_case == target:
			# Back where it was (and back to the shelf, unless it has been
			# picked up or dropped since).
			_shift(book, target, source, book.state == Book.State.SHELVED or book.state == Book.State.RETURNING)
		if is_instance_valid(target):
			target.flash("Couldn't move it: %s" % res.error)
		return
	Diag.log("moved '%s' to '%s'" % [str(m.get("title", "")), target.title])
	Library.recategorize(m, res.categories)
	if is_instance_valid(target):
		target.flash("Moved to %s" % target.title)
	if not fits:
		# No room on that bookcase: lay the room out again.
		build(Library.shelves)


## Take a book off one bookcase and put it at the end of another; the books
## left behind close up the gap.
func _shift(book: Book, from: Bookcase, to: Bookcase, send_home := true) -> void:
	var i := from.books.find(book)
	if i >= 0:
		from.books.remove_at(i)
		from.mangas.remove_at(i)
	to.books.append(book)
	to.mangas.append(book.manga)
	book.shelf_case = to
	_reslot(from)
	_reslot(to)
	from.update_count()
	to.update_count()
	if send_home:
		book.return_to_shelf()


## Give each book on a bookcase its slot again after the list changed.
func _reslot(bc: Bookcase) -> void:
	Diag.mark("reslot a bookcase")
	var slots := bc.slots()
	for b in bc.books:
		b.shelf_prev = null
		b.shelf_next = null
	var prev: Book = null
	for i in mini(slots.size(), bc.books.size()):
		var b := bc.books[i]
		if prev != null and not bool(slots[i][2].front):
			b.shelf_prev = prev
			prev.shelf_next = b
		prev = b
	for i in mini(slots.size(), bc.books.size()):
		bc.books[i].relocate(slots[i][1], slots[i][2])
