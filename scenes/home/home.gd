class_name HomeRoom
extends Node3D
## The home library: a warm room sized to fit your bookcases, one per
## category, around the walls (left wall, back wall, right wall), with a
## reading chair. Origin at floor centre; the player starts near the front
## facing -Z.

const WALL_H := 3.0
const MIN_SIZE := 6.5
const GAP := 0.25

var size := MIN_SIZE
var books_root: Node3D
var cases: Array = []
var _env: WorldEnvironment
var _ceiling_lights: Array = []
var _lamp: OmniLight3D
var _lamp_shade_mat: StandardMaterial3D
var _window_mat: StandardMaterial3D
var _static: Node3D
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
	_env.environment = env
	add_child(_env)
	books_root = Node3D.new()
	books_root.name = "Books"
	add_child(books_root)
	build([])


## Rebuild the room around these shelves ([{name, mangas}]).
func build(shelves: Array) -> void:
	for b in books_root.get_children():
		b.queue_free()
	if _static != null:
		_static.queue_free()
	cases.clear()
	_ceiling_lights.clear()
	_static = Node3D.new()
	_static.name = "Room"
	add_child(_static)

	# Split very large categories into several cases, then size the room so
	# everything fits on the left, back and right walls.
	var pieces: Array = []
	for shelf in shelves:
		var cols := Bookcase.capacity_columns(shelf.mangas)
		var max_cols := 5
		if cols <= max_cols:
			pieces.append({"title": shelf.name, "mangas": shelf.mangas, "columns": cols})
		else:
			var per := int(ceil(float(shelf.mangas.size()) / ceil(float(cols) / max_cols)))
			var part := 1
			for i in range(0, shelf.mangas.size(), per):
				var chunk: Array = shelf.mangas.slice(i, i + per)
				pieces.append({"title": "%s (%d)" % [shelf.name, part], "mangas": chunk, "columns": Bookcase.capacity_columns(chunk)})
				part += 1
	var total := 0.0
	for p in pieces:
		total += Bookcase.width_for(p.columns) + GAP
	# Usable wall is about 3 * size - 6 m (left and right lose the front corners).
	size = maxf(MIN_SIZE, ceilf((total + 7.5) / 3.0))
	_build_shell()
	_build_furniture()
	_place_cases(pieces)
	_fill_shelves()
	apply_lighting(Settings.lighting)


func _build_shell() -> void:
	var s := size
	var floor_mat := Mats.wood(Color(0.42, 0.28, 0.17), Vector3(6, 6, 6))
	Mats.box(_static, Vector3(s, 0.1, s), Vector3(0, -0.05, 0), floor_mat)
	Mats.collider(_static, Vector3(s, 0.1, s), Vector3(0, -0.05, 0), 1)
	var wall := Mats.lit(Color(0.55, 0.47, 0.38), 0.95)
	var panel := Mats.wood(Color(0.27, 0.16, 0.1), Vector3(3, 3, 3))
	var walls := [
		[Vector3(s, WALL_H, 0.1), Vector3(0, WALL_H / 2.0, -s / 2.0 - 0.05)],
		[Vector3(s, WALL_H, 0.1), Vector3(0, WALL_H / 2.0, s / 2.0 + 0.05)],
		[Vector3(0.1, WALL_H, s), Vector3(-s / 2.0 - 0.05, WALL_H / 2.0, 0)],
		[Vector3(0.1, WALL_H, s), Vector3(s / 2.0 + 0.05, WALL_H / 2.0, 0)],
	]
	for w in walls:
		Mats.box(_static, w[0], w[1], wall)
		Mats.collider(_static, w[0], w[1], 1)
		# Wood wainscot along the lower wall.
		var low: Vector3 = w[0]
		low.y = 0.95
		if low.x < 0.2:
			low.x += 0.03
		else:
			low.z += 0.03
		var lp: Vector3 = w[1]
		lp.y = 0.475
		Mats.box(_static, low, lp, panel)
	# Ceiling with dark beams.
	Mats.box(_static, Vector3(s, 0.1, s), Vector3(0, WALL_H + 0.05, 0), Mats.lit(Color(0.32, 0.26, 0.22), 1.0))
	var beam := Mats.wood(Color(0.18, 0.11, 0.06), Vector3(3, 3, 3))
	var x := -s / 2.0 + 1.2
	while x < s / 2.0 - 0.5:
		Mats.box(_static, Vector3(0.16, 0.18, s), Vector3(x, WALL_H - 0.09, 0), beam)
		x += 1.6
	# Ceiling lamps.
	var lamp_glow := Mats.glow(Color(1.0, 0.8, 0.55), 2.5)
	for lx in [-s / 4.0, s / 4.0]:
		for lz in [-s / 4.0, s / 4.0]:
			Mats.box(_static, Vector3(0.3, 0.06, 0.3), Vector3(lx, WALL_H - 0.2, lz), lamp_glow)
			var light := OmniLight3D.new()
			light.position = Vector3(lx, WALL_H - 0.35, lz)
			light.light_color = Color(1.0, 0.8, 0.58)
			light.omni_range = s * 0.75
			light.omni_attenuation = 1.2
			light.shadow_enabled = false
			_static.add_child(light)
			_ceiling_lights.append(light)
	# Windows on the front wall (behind you as you start): night or day outside.
	_window_mat = StandardMaterial3D.new()
	_window_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var frame := Mats.wood(Color(0.2, 0.12, 0.07), Vector3(3, 3, 3))
	for wx in [-s / 4.0, s / 4.0]:
		Mats.box(_static, Vector3(1.1, 1.5, 0.08), Vector3(wx, 1.75, s / 2.0 - 0.02), frame)
		var pane := Mats.box(_static, Vector3(1.0, 1.4, 0.02), Vector3(wx, 1.75, s / 2.0 - 0.07), _window_mat)
		pane.name = "Window"
		Mats.box(_static, Vector3(0.04, 1.4, 0.03), Vector3(wx, 1.75, s / 2.0 - 0.085), frame)
		Mats.box(_static, Vector3(1.0, 0.04, 0.03), Vector3(wx, 1.75, s / 2.0 - 0.085), frame)


func _build_furniture() -> void:
	var s := size
	# Rug in the middle.
	Mats.box(_static, Vector3(3.2, 0.012, 2.2), Vector3(0, 0.006, 0.1), Mats.lit(Color(0.42, 0.1, 0.1), 1.0))
	Mats.box(_static, Vector3(2.9, 0.014, 1.9), Vector3(0, 0.007, 0.1), Mats.lit(Color(0.55, 0.38, 0.2), 1.0))
	Mats.box(_static, Vector3(2.7, 0.016, 1.7), Vector3(0, 0.008, 0.1), Mats.lit(Color(0.36, 0.08, 0.09), 1.0))
	# Reading chair, side table and lamp, front-right.
	var chair := Node3D.new()
	chair.name = "ReadingChair"
	chair.position = Vector3(s / 2.0 - 1.3, 0, s / 2.0 - 1.4)
	chair.rotation.y = deg_to_rad(-35)
	_static.add_child(chair)
	var leather := Mats.lit(Color(0.35, 0.12, 0.08), 0.55)
	Mats.box(chair, Vector3(0.85, 0.42, 0.8), Vector3(0, 0.21, 0), leather)
	Mats.box(chair, Vector3(0.85, 0.75, 0.18), Vector3(0, 0.62, 0.32), leather)
	Mats.box(chair, Vector3(0.16, 0.25, 0.8), Vector3(-0.42, 0.52, 0), leather)
	Mats.box(chair, Vector3(0.16, 0.25, 0.8), Vector3(0.42, 0.52, 0), leather)
	Mats.box(chair, Vector3(0.7, 0.1, 0.62), Vector3(0, 0.47, -0.04), Mats.lit(Color(0.42, 0.16, 0.1), 0.6))
	Mats.collider(chair, Vector3(0.95, 1.0, 0.85), Vector3(0, 0.5, 0), 1)
	var table := Node3D.new()
	table.position = Vector3(s / 2.0 - 0.55, 0, s / 2.0 - 2.2)
	_static.add_child(table)
	var tw := Mats.wood(Color(0.3, 0.18, 0.1), Vector3(3, 3, 3))
	Mats.box(table, Vector3(0.55, 0.04, 0.55), Vector3(0, 0.6, 0), tw)
	Mats.box(table, Vector3(0.06, 0.6, 0.06), Vector3(0, 0.3, 0), tw)
	Mats.box(table, Vector3(0.4, 0.03, 0.4), Vector3(0, 0.015, 0), tw)
	Mats.box(table, Vector3(0.03, 0.4, 0.03), Vector3(0, 0.82, 0), Mats.lit(Color(0.7, 0.55, 0.3), 0.3, 0.8))
	_lamp_shade_mat = Mats.glow(Color(1.0, 0.78, 0.5), 1.5)
	var shade := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.09
	cone.bottom_radius = 0.17
	cone.height = 0.2
	shade.mesh = cone
	shade.material_override = _lamp_shade_mat
	shade.position = Vector3(0, 1.08, 0)
	table.add_child(shade)
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, 1.0, 0)
	_lamp.light_color = Color(1.0, 0.75, 0.48)
	_lamp.omni_range = 3.5
	_lamp.shadow_enabled = false
	table.add_child(_lamp)


func _place_cases(pieces: Array) -> void:
	var s := size
	# The back wall (the one you face when you arrive) fills first, centred;
	# what doesn't fit goes on the side walls, alternating left and right and
	# working from the back corners towards you.
	var back_len := s - 0.8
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
		_add_case(p, Vector3(x + w / 2.0, 0, -s / 2.0 + Bookcase.DEPTH / 2.0), 0.0)
		x += w + GAP
	var side_len := s - 0.4 - 2.4  # keep the front corners free around the door end
	var along: Array[float] = [0.0, 0.0]  # left, right
	var side := 0
	for p in rest:
		var w := Bookcase.width_for(p.columns)
		if along[side] + w > side_len + 0.01:
			side = 1 - side
		if along[side] + w > side_len + 0.01:
			push_warning("Room ran out of wall for '%s'" % p.title)
			continue
		var z: float = -s / 2.0 + 0.4 + along[side] + w / 2.0
		if side == 0:
			_add_case(p, Vector3(-s / 2.0 + Bookcase.DEPTH / 2.0, 0, z), PI / 2.0)
		else:
			_add_case(p, Vector3(s / 2.0 - Bookcase.DEPTH / 2.0, 0, z), -PI / 2.0)
		along[side] += w + GAP
		side = 1 - side


func _add_case(p: Dictionary, pos: Vector3, face: float) -> void:
	var bc := Bookcase.new()
	bc.title = p.title
	bc.mangas = p.mangas
	bc.columns = p.columns
	bc.position = pos
	bc.rotation.y = face
	_static.add_child(bc)
	cases.append(bc)


## Put the books on the shelves a few per frame, starting with the case you
## face, so the room shows up at once and the headset keeps drawing.
func _fill_shelves() -> void:
	_generation += 1
	var gen := _generation
	var queue: Array = []
	for bc in cases:
		queue.append_array(bc.slots())
	Diag.log("room %.1f m, %d bookcases, placing %d books" % [size, cases.size(), queue.size()])
	var made := 0
	var prev: Book = null
	var frame_start := Time.get_ticks_usec()
	for slot in queue:
		if gen != _generation:
			return  # the room was rebuilt meanwhile
		var book := Book.new()
		book.setup(slot[0], slot[1], slot[2])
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


func apply_lighting(preset: String) -> void:
	var env := _env.environment
	match preset:
		"day":
			env.ambient_light_color = Color(0.85, 0.82, 0.78)
			env.ambient_light_energy = 0.75
			_set_ceiling(0.6)
			_lamp.light_energy = 0.4
			_window_mat.albedo_color = Color(0.75, 0.88, 1.0)
		"lamp":
			env.ambient_light_color = Color(0.5, 0.4, 0.32)
			env.ambient_light_energy = 0.12
			_set_ceiling(0.08)
			_lamp.light_energy = 2.4
			_window_mat.albedo_color = Color(0.03, 0.05, 0.12)
		_:
			env.ambient_light_color = Color(0.75, 0.6, 0.45)
			env.ambient_light_energy = 0.38
			_set_ceiling(1.0)
			_lamp.light_energy = 1.3
			_window_mat.albedo_color = Color(0.08, 0.12, 0.25)
	_lamp_shade_mat.emission_energy_multiplier = _lamp.light_energy + 0.3


func _set_ceiling(energy: float) -> void:
	for l in _ceiling_lights:
		l.light_energy = energy
