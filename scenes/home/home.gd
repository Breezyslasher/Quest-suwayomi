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
	Book.drop_handlers.append(try_reshelve)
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
			pieces.append({"title": shelf.name, "id": int(shelf.get("id", 0)), "mangas": shelf.mangas, "columns": cols})
		else:
			var per := int(ceil(float(shelf.mangas.size()) / ceil(float(cols) / max_cols)))
			var part := 1
			for i in range(0, shelf.mangas.size(), per):
				var chunk: Array = shelf.mangas.slice(i, i + per)
				pieces.append({"title": "%s (%d)" % [shelf.name, part], "id": int(shelf.get("id", 0)), "mangas": chunk, "columns": Bookcase.capacity_columns(chunk)})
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
	bc.category_id = int(p.get("id", 0))
	# Its own list: books moved between cases change it.
	bc.mangas = (p.mangas as Array).duplicate()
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
