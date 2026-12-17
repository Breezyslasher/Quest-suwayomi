class_name BookStore
extends Node3D
## A bookstore: one of your Suwayomi sources as a shop you walk around.
##
##   Bestsellers wall .. the source's Popular list, face-out on ledges
##   New Arrivals ...... its Latest list, lying cover-up on a table
##   Restock ........... next lot of books (pages are fetched as needed)
##   Register .......... put a book down on the counter to buy it: pick a
##                       category and it's on your shelves at home
##
## Pick a book up to see its back cover (the blurb is fetched as you take
## it); open it to read a sample of the first chapter. Every store shares
## this layout, with its name over the back wall. Origin at floor centre;
## you come in at the front (+Z) facing the bestsellers (-Z).

signal home_pressed
signal stores_pressed
## A series was bought: its library copy (with the category chosen).
signal bought(manga: Dictionary)

const ROOM_W := 9.0
const ROOM_D := 9.0
const WALL_H := 3.2
const WALL_COLS := 14
const WALL_ROWS := 4
const WALL_PITCH := 0.19
const LEDGES := [0.7, 1.06, 1.42, 1.78]
const TABLE_COLS := 6
const TABLE_ROWS := 3
const TABLE_POS := Vector3(-1.7, 0, -0.6)
const TABLE_TOP := 0.8
const COUNTER_POS := Vector3(2.9, 0, -0.4)
const COUNTER_TOP := 1.0
## Books lean back against the wall this much (radians).
const LEAN := 0.14

## Fetches a page of a store: (source_id, kind, page) -> {mangas, has_next,
## error}. Tests swap these for their own.
var fetch_page: Callable = Api.fetch_store_page
## (manga_id) -> {manga, error}
var fetch_details: Callable = Api.fetch_details
## (manga_id, category_id) -> error ("" when bought)
var buy_on_server: Callable = Api.buy

var source: Dictionary = {}
var books_root: Node3D
## "POPULAR" / "LATEST" -> {buffer, offset, page, has_next, books, slots,
## status: Label3D, busy}
var shelves := {}
var _name_sign: Label3D
var _lang_sign: Label3D
var _register_note: Label3D
var _counter: Node3D
var _checkout: Node3D
var _checkout_title: Label3D
var _checkout_status: Label3D
var _checkout_buttons: Node3D
## The book on the counter, and where it came from.
var _pending: Book
var _pending_home: Transform3D
var _visit := 0
var _note_tween: Tween
## The store's own lighting: brighter and whiter than the library at home.
var environment: Environment


func _ready() -> void:
	books_root = Node3D.new()
	books_root.name = "Books"
	add_child(books_root)
	_build_room()
	_build_wall()
	_build_table()
	_build_counter()
	_build_exit()
	Book.drop_handlers.append(try_checkout)
	visible = false


func _exit_tree() -> void:
	Book.drop_handlers.erase(try_checkout)


## Where you stand coming in.
func entrance() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0, ROOM_D / 2.0 - 1.4))


## Open this store: its sign goes up and the shelves fill from the source.
func open_source(src: Dictionary) -> void:
	clear()
	_visit += 1
	source = src
	visible = true
	var name_text := str(src.get("name", "Bookstore"))
	var lang := str(src.get("lang", ""))
	# "MangaDex (EN)" -> sign "MangaDex", the language underneath.
	var paren := name_text.find(" (")
	if paren > 0:
		name_text = name_text.left(paren)
	_name_sign.text = name_text.to_upper()
	var font := _name_sign.font
	var w := font.get_string_size(_name_sign.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _name_sign.font_size).x
	_name_sign.pixel_size = minf(0.0032, (ROOM_W - 2.0) / maxf(1.0, w))
	_lang_sign.text = "BOOKS · %s" % lang.to_upper() if not lang.is_empty() and lang != "all" else "BOOKS"
	for kind in shelves:
		var sh: Dictionary = shelves[kind]
		sh.busy = false
		sh.buffer = []
		sh.offset = 0
		sh.page = 0
		sh.has_next = true
	var latest: Dictionary = shelves.LATEST
	if not bool(src.get("latest", true)):
		latest.has_next = false
		latest.status.text = "This store doesn't keep a New Arrivals list."
		latest.restock.visible = false
	else:
		latest.restock.visible = true
		restock("LATEST", true)
	restock("POPULAR", true)


## Close up: the books go (they were only borrowed from the source).
func clear() -> void:
	_close_checkout()
	for kind in shelves:
		shelves[kind].books = []
	for n in books_root.get_children():
		n.queue_free()  # books, and any lying about (with their physics)
	visible = false


## Put the next lot of books out (or the first, `from_top`). Fetches more
## pages from the source as needed; after the last one it starts over.
func restock(kind: String, from_top := false) -> void:
	var sh: Dictionary = shelves[kind]
	if sh.busy:
		return
	sh.busy = true
	var visit := _visit
	var cap: int = (sh.slots as Array).size()
	var start: int = 0 if from_top else int(sh.offset) + cap
	if not from_top and (sh.books as Array).is_empty():
		start = int(sh.offset)  # nothing out yet (it failed): try again
	sh.status.text = "Restocking..." if not from_top else "Stocking the shelves..."
	var err := ""
	while (sh.buffer as Array).size() < start + cap and sh.has_next:
		var res: Dictionary = await fetch_page.call(str(source.get("id", "")), kind, int(sh.page) + 1)
		if visit != _visit:
			return  # left the store meanwhile
		if not res.error.is_empty():
			err = res.error
			break
		sh.page = int(sh.page) + 1
		sh.has_next = bool(res.has_next) and not (res.mangas as Array).is_empty()
		var seen := {}
		for m in sh.buffer:
			seen[int(m.id)] = true
		for m in res.mangas:
			if not seen.has(int(m.id)):
				seen[int(m.id)] = true
				sh.buffer.append(m)
	sh.busy = false
	var buffer: Array = sh.buffer
	if start >= buffer.size():
		if not err.is_empty() or buffer.is_empty():
			sh.status.text = "Couldn't get books: %s" % err if not err.is_empty() else "Nothing on sale here."
			return
		start = 0  # the end of the list: back to the top sellers
	sh.offset = start
	_lay_out(kind, buffer.slice(start, start + cap))
	var last_page: bool = not sh.has_next and start + cap >= buffer.size()
	sh.status.text = "%d-%d%s%s" % [start + 1, start + mini(cap, buffer.size() - start),
		" of %d" % buffer.size() if not sh.has_next else "",
		"  ·  Restock starts over" if last_page else ""]
	if not err.is_empty():
		sh.status.text += "  (couldn't get more: %s)" % err


func _lay_out(kind: String, mangas: Array) -> void:
	var sh: Dictionary = shelves[kind]
	for b in sh.books:
		if is_instance_valid(b):
			if b == _pending:
				_close_checkout()
			b.queue_free()
	sh.books = []
	for i in mangas.size():
		var m: Dictionary = (mangas[i] as Dictionary).duplicate(true)
		var book := Book.new()
		book.for_sale = true
		book.details_ready = not str(m.get("description", "")).is_empty()
		book.hover_offset = Vector3(0, 0, 0.03)  # tips towards you
		book.setup(m, global_transform * (sh.slots[i] as Transform3D), {"front": true, "back": false})
		book.grabbed.connect(_on_grabbed)
		books_root.add_child(book)
		if bool(m.get("in_library", false)) or Library.owns(int(m.id)):
			book.set_owned(true)
		sh.books.append(book)


## Taking a book: fetch its blurb for the back cover (once).
func _on_grabbed(book: Book) -> void:
	if book.details_ready or book.has_meta("details_asked"):
		return
	book.set_meta("details_asked", true)
	var res: Dictionary = await fetch_details.call(int(book.manga.id))
	if not is_instance_valid(book) or not book.is_inside_tree():
		return
	if not res.error.is_empty():
		book.remove_meta("details_asked")
		Diag.log("store: no details for '%s': %s" % [book.manga.get("title", ""), res.error])
		book.set_details({"description": "(No description from this store.)"})
		return
	book.set_details(res.manga)
	if bool(res.manga.get("in_library", false)):
		book.set_owned(true)


# ------------------------------------------------------------------ checkout

## The register: a store book put down on the counter is offered for sale.
func on_counter(global_point: Vector3) -> bool:
	var l := _counter.to_local(global_point)
	return absf(l.x) < 0.55 and l.y > COUNTER_TOP - 0.25 and l.y < COUNTER_TOP + 0.7 and absf(l.z) < 1.0


func try_checkout(book: Book) -> bool:
	if not visible or not book.for_sale or not on_counter(book.global_position):
		return false
	if book.is_owned() or Library.owns(int(book.manga.id)):
		book.set_owned(true)
		_note("Already in your library")
		book.return_to_shelf()
		return true
	if _pending != null and is_instance_valid(_pending) and _pending != book:
		_restore_pending()
	_pending = book
	_pending_home = book.home
	# Lay it on the counter mat while you choose.
	book.home = _counter.global_transform * Transform3D(Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)), Vector3(0.05, COUNTER_TOP + 0.03 + book.thickness / 2.0, 0.35))
	book.return_to_shelf()
	_open_checkout(book)
	return true


func _open_checkout(book: Book) -> void:
	_checkout.visible = true
	_checkout_title.text = str(book.manga.get("title", ""))
	_checkout_status.text = "Buy it? Choose the shelf it goes on at home."
	for c in _checkout_buttons.get_children():
		c.queue_free()
	var choices: Array = []
	var cats: Array = Library.categories.duplicate()
	cats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("order", 0)) < int(b.get("order", 0)))
	for c in cats:
		if int(c.id) != 0:
			choices.append({"id": int(c.id), "name": str(c.name)})
	choices.append({"id": 0, "name": "No category (Library)"})
	var bw := Vector2(0.27, 0.05)
	var shown := mini(choices.size(), 10)
	for i in shown:
		var c: Dictionary = choices[i]
		var b := UIButton.make(_checkout_buttons, c.name, bw, Vector3((i % 2 - 0.5) * 0.29, -0.03 - (i / 2) * 0.06, 0), Color(0.2, 0.4, 0.3))
		b.pressed.connect(_buy.bind(book, int(c.id), str(c.name)))
	var y := -0.03 - ceili(shown / 2.0) * 0.06
	var cancel := UIButton.make(_checkout_buttons, "Put it back", Vector2(0.2, 0.045), Vector3(0, y, 0), Color(0.35, 0.25, 0.25))
	cancel.pressed.connect(_restore_pending)


func _buy(book: Book, category_id: int, category_name: String) -> void:
	if not is_instance_valid(book) or _checkout_buttons.get_child_count() == 0:
		return
	for c in _checkout_buttons.get_children():
		c.queue_free()
	_checkout_status.text = "Adding it to your library..."
	var err: String = await buy_on_server.call(int(book.manga.id), category_id)
	if not is_instance_valid(book) or book != _pending:
		return
	if not err.is_empty():
		_checkout_status.text = "Couldn't buy it: %s" % err
		_open_checkout_retry(book)
		return
	var copy := Library.add_bought(book.manga, category_id)
	book.set_owned(true)
	bought.emit(copy)
	_note("Bought! It's on %s at home" % ("your Library shelf" if category_id == 0 else category_name))
	_checkout_status.text = "Bought! It's waiting on your shelves at home."
	await get_tree().create_timer(1.5).timeout
	if book == _pending:
		_restore_pending()


func _open_checkout_retry(book: Book) -> void:
	var status := _checkout_status.text
	_open_checkout(book)
	_checkout_status.text = status


## The book on the counter goes back where it was, and the till closes.
func _restore_pending() -> void:
	var book := _pending
	_close_checkout()
	if book != null and is_instance_valid(book):
		book.home = _pending_home
		if book.state == Book.State.SHELVED or book.state == Book.State.RETURNING:
			book.return_to_shelf()


func _close_checkout() -> void:
	_pending = null
	if _checkout != null:
		_checkout.visible = false
		for c in _checkout_buttons.get_children():
			c.queue_free()


func _note(text: String) -> void:
	_register_note.text = text
	_register_note.modulate.a = 1.0
	if _note_tween != null:
		_note_tween.kill()
	_note_tween = create_tween()
	_note_tween.tween_interval(3.0)
	_note_tween.tween_property(_register_note, "modulate:a", 0.0, 0.6)


# --------------------------------------------------------------------- room

func _build_room() -> void:
	var w := ROOM_W
	var d := ROOM_D
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.02, 0.02, 0.03)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.92, 0.88, 0.8)
	environment.ambient_light_energy = 0.6
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var slabs := Slabs.new()
	var wood := _wood()
	var green := Mats.lit(Color(0.16, 0.32, 0.27), 0.7)
	slabs.add(Mats.pbr("herringbone_parquet", 1.6, Color(1.1, 1.0, 0.92)), Vector3(w, 0.1, d), Vector3(0, -0.05, 0))
	Mats.collider(self, Vector3(w, 0.1, d), Vector3(0, -0.05, 0), 1)
	var wall := Mats.pbr("beige_wall_001", 2.0, Color(1.25, 1.23, 1.15), 0.4)
	for spec in [
		[d, Vector3(0, 0, -d / 2.0), Vector3(0, 0, 1), Basis.IDENTITY],
		[d, Vector3(0, 0, d / 2.0), Vector3(0, 0, -1), Basis.IDENTITY],
		[w, Vector3(-w / 2.0, 0, 0), Vector3(1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
		[w, Vector3(w / 2.0, 0, 0), Vector3(-1, 0, 0), Basis(Vector3.UP, PI / 2.0)],
	]:
		var length: float = spec[0]
		var at: Vector3 = spec[1]
		var into: Vector3 = spec[2]
		var turn: Basis = spec[3]
		var centre := at - into * 0.05 + Vector3(0, WALL_H / 2.0, 0)
		slabs.add(wall, Vector3(length, WALL_H, 0.1), centre, turn)
		Mats.collider(self, (turn * Vector3(length, WALL_H, 0.1)).abs(), centre, 1)
		# Shop green below a walnut rail, a skirting board, crown moulding.
		slabs.add(green, Vector3(length, 0.5, 0.02), at + into * 0.01 + Vector3(0, 0.25, 0), turn)
		slabs.add(wood, Vector3(length, 0.12, 0.03), at + into * 0.015 + Vector3(0, 0.06, 0), turn)
		slabs.add(wood, Vector3(length, 0.045, 0.045), at + into * 0.0225 + Vector3(0, 0.52, 0), turn)
		slabs.add(wood, Vector3(length, 0.1, 0.03), at + into * 0.015 + Vector3(0, WALL_H - 0.05, 0), turn)
		slabs.add(wood, Vector3(length, 0.04, 0.06), at + into * 0.03 + Vector3(0, WALL_H - 0.02, 0), turn)
	slabs.add(Mats.lit(Color(0.95, 0.94, 0.91), 1.0), Vector3(w, 0.1, d), Vector3(0, WALL_H + 0.05, 0))
	# The entrance: glass doors in a moulded frame.
	var fz := d / 2.0
	slabs.add(wood, Vector3(2.1, 0.14, 0.08), Vector3(0, 2.37, fz - 0.04))
	for side: float in [-1.0, 1.0]:
		slabs.add(wood, Vector3(0.12, 2.3, 0.08), Vector3(side * 0.99, 1.15, fz - 0.04))
		slabs.add(green, Vector3(0.88, 2.2, 0.04), Vector3(side * 0.465, 1.1, fz - 0.04))
	slabs.build(self, "Room")
	var glass := Mats.lit(Color(0.55, 0.7, 0.75), 0.1, 0.3)
	for side: float in [-1.0, 1.0]:
		Mats.box(self, Vector3(0.68, 1.9, 0.02), Vector3(side * 0.465, 1.15, fz - 0.065), glass)
	Mats.model(self, "wall_clock", Vector3(0, 2.75, fz - 0.03), PI, 1.0, false)
	# Pendant lights.
	for lx in [-w / 4.0, w / 4.0]:
		for lz in [-d / 4.0, d / 4.0]:
			Mats.model(self, "modern_ceiling_lamp_01", Vector3(lx, WALL_H - 1.17, lz), 0.0, 1.0, false)
			var light := OmniLight3D.new()
			light.position = Vector3(lx, WALL_H - 1.05, lz)
			light.light_color = Color(1.0, 0.94, 0.85)
			light.light_energy = 1.3
			light.omni_range = w * 0.7
			light.omni_attenuation = 1.0
			add_child(light)
	# A rug with a border.
	var rug := Slabs.new()
	var rim := Mats.lit(Color(0.12, 0.22, 0.2), 1.0)
	rug.add(Mats.lit(Color(0.2, 0.36, 0.32), 1.0), Vector3(3.3, 0.018, 2.3), Vector3(0, 0.009, 0.6))
	for side: float in [-1.0, 1.0]:
		rug.add(rim, Vector3(3.6, 0.018, 0.15), Vector3(0, 0.009, 0.6 + side * 1.225))
		rug.add(rim, Vector3(0.15, 0.018, 2.3), Vector3(side * 1.725, 0.009, 0.6))
	rug.build(self, "Rug")
	# Shelves of stock along the side walls and either side of the bestsellers.
	# (Side cases stop short of the back corners, clear of the cases there.)
	_stock_case(Vector3(-w / 2.0 + 0.06, 0, -0.7), PI / 2.0, 6, "MANGA")
	_stock_case(Vector3(w / 2.0 - 0.06, 0, -1.1), -PI / 2.0, 5, "MANHWA · MANHUA")
	_stock_case(Vector3(-2.65, 0, -d / 2.0 + 0.06), 0.0, 2, "")
	_stock_case(Vector3(2.65, 0, -d / 2.0 + 0.06), 0.0, 2, "")
	# A reading nook by the door, a clock and plants.
	var sofa := Mats.model(self, "sofa_02", Vector3(w / 2.0 - 0.48, 0, 2.75), -PI / 2.0)
	Mats.collider(sofa, Vector3(1.8, 0.7, 0.8), Vector3(0, 0.35, 0), 1)
	var side_table := Mats.model(self, "round_wooden_table_02", Vector3(w / 2.0 - 0.5, 0, 1.45), 0.0, 0.75)
	Mats.collider(side_table, Vector3(0.8, 0.75, 0.8), Vector3(0, 0.37, 0), 1)
	Mats.model(self, "potted_plant_04", Vector3(w / 2.0 - 0.5, 0.56, 1.45), 0.4)
	var clock := Mats.model(self, "vintage_grandfather_clock_01", Vector3(w / 2.0 - 0.42, 0, -d / 2.0 + 0.3), -0.4)
	Mats.collider(clock, Vector3(0.62, 2.2, 0.42), Vector3(0, 1.1, 0), 1)
	for c: Vector3 in [Vector3(-2.0, 0, d / 2.0 - 0.5)]:
		var plant := Mats.model(self, "potted_plant_02", c, c.x)
		Mats.collider(plant, Vector3(0.6, 0.8, 0.6), Vector3(0, 0.4, 0), 1)

	# The store's name over the back wall, on a framed board.
	var sign := Slabs.new()
	var bw := ROOM_W - 1.2
	sign.add(Mats.lit(Color(0.12, 0.26, 0.22), 0.6), Vector3(bw - 0.06, 0.56, 0.05), Vector3(0, 2.72, -d / 2.0 + 0.035))
	for side: float in [-1.0, 1.0]:
		sign.add(wood, Vector3(bw, 0.05, 0.07), Vector3(0, 2.72 + side * 0.28, -d / 2.0 + 0.045))
		sign.add(wood, Vector3(0.05, 0.61, 0.07), Vector3(side * (bw / 2.0 - 0.025), 2.72, -d / 2.0 + 0.045))
	sign.build(self, "SignBoard")
	_name_sign = Mats.label(self, "", 0.0032, Color(1.0, 0.93, 0.75), Vector3(0, 2.8, -d / 2.0 + 0.065), 128)
	_name_sign.font = Book.spine_font("edge_wrap")
	_name_sign.name = "StoreName"
	_lang_sign = Mats.label(self, "", 0.0011, Color(0.85, 0.9, 0.85), Vector3(0, 2.52, -d / 2.0 + 0.065), 64)
	_lang_sign.font = Book.spine_font("edge_wrap")


## The store's woodwork.
static func _wood() -> StandardMaterial3D:
	return Mats.pbr("walnut_veneer", 1.0, Color(0.85, 0.75, 0.68))


static var _stock_mat: StandardMaterial3D


## Tall walnut shelving full of books (scenery: one mesh, not for sale),
## standing with its back at `at` and facing `yaw`, `columns` wide.
func _stock_case(at: Vector3, yaw: float, columns: int, label: String) -> void:
	var case := Node3D.new()
	case.name = "Stock"
	case.position = at
	case.rotation.y = yaw
	add_child(case)
	if _stock_mat == null:
		_stock_mat = StandardMaterial3D.new()
		_stock_mat.vertex_color_use_as_albedo = true
		_stock_mat.roughness = 0.75
	var col_w := 0.9
	var panel := 0.035
	var depth := 0.32
	var rows := 6
	var row_h := 0.32
	var base := 0.1
	var height := base + rows * row_h + 0.04
	var width := columns * col_w + (columns + 1) * panel
	var wood := _wood()
	var s := Slabs.new()
	var z0 := depth / 2.0  # the case's centre, out from the wall
	s.add(Mats.lit(Color(0.16, 0.32, 0.27), 0.8), Vector3(width, height, 0.02), Vector3(0, height / 2.0, 0.01))
	for c in columns + 1:
		var x := -width / 2.0 + panel / 2.0 + c * (col_w + panel)
		s.add(wood, Vector3(panel, height, depth), Vector3(x, height / 2.0, z0))
		s.add(wood, Vector3(panel + 0.014, height - base, 0.016), Vector3(x, (height + base) / 2.0, depth + 0.008))
	s.add(wood, Vector3(width, base, depth), Vector3(0, base / 2.0, z0))
	s.add(wood, Vector3(width + 0.03, base - 0.01, 0.02), Vector3(0, (base - 0.01) / 2.0, depth + 0.01))
	for r in rows:
		var y := base + r * row_h
		s.add(wood, Vector3(width - panel, 0.022, depth - 0.02), Vector3(0, y - 0.011, z0 - 0.01))
		if r > 0:
			s.add(wood, Vector3(width - panel, 0.024, 0.016), Vector3(0, y - 0.034, depth - 0.008))
	var top := height
	for st: Vector3 in [Vector3(0.02, 0.04, 0.01), Vector3(0.06, 0.03, 0.04), Vector3(0.1, 0.025, 0.07)]:
		s.add(wood, Vector3(width + st.x, st.y, depth + st.z), Vector3(0, top + st.y / 2.0, z0 + st.z / 2.0))
		top += st.y
	# The stock: spines of every colour, with now and then a pile lying down.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(label) + columns * 7919 + int(at.x * 100.0) + int(at.z * 10.0)
	for r in rows:
		var y := base + r * row_h
		for c in columns:
			var x := -width / 2.0 + panel + c * (col_w + panel) + 0.01
			var end := x + col_w - 0.02
			while x < end - 0.02:
				var hue := rng.randf()
				var col := Color.from_hsv(hue, rng.randf_range(0.25, 0.7), rng.randf_range(0.22, 0.75))
				if rng.randf() < 0.06 and end - x > 0.24:
					# A pile on its side.
					var pile_y := y
					for i in rng.randi_range(2, 5):
						var th := rng.randf_range(0.02, 0.035)
						var pc := Color.from_hsv(rng.randf(), rng.randf_range(0.25, 0.7), rng.randf_range(0.22, 0.75))
						s.add(_stock_mat, Vector3(0.2, th, 0.15), Vector3(x + 0.11, pile_y + th / 2.0, depth - 0.1), Basis.IDENTITY, pc)
						pile_y += th
					x += 0.24
					continue
				var t := rng.randf_range(0.016, 0.048)
				if x + t > end:
					break
				var h := rng.randf_range(0.17, minf(0.27, row_h - 0.04))
				var bd := rng.randf_range(0.12, 0.17)
				s.add(_stock_mat, Vector3(t, h, bd), Vector3(x + t / 2.0, y + h / 2.0, depth - 0.02 - bd / 2.0), Basis.IDENTITY, col)
				if rng.randf() < 0.4:
					# A lighter band across the spine.
					s.add(_stock_mat, Vector3(t - 0.002, h * 0.12, 0.002), Vector3(x + t / 2.0, y + h * 0.78, depth - 0.019), Basis.IDENTITY, col.lightened(0.55))
				x += t + 0.0015
	s.build(case, "Stock")
	Mats.collider(case, Vector3(width, height, depth), Vector3(0, height / 2.0, z0), 1)
	Mats.contact_shadow(case, Vector2(width, depth), Vector3(0, 0, z0))
	if not label.is_empty():
		var l := Mats.label(case, label, 0.0012, Color(0.16, 0.32, 0.27), Vector3(0, top + 0.16, depth / 2.0), 96)
		l.font = Book.spine_font("edge_wrap")


func _make_shelf(kind: String, slots: Array, restock_parent: Node3D, restock_pos: Vector3, button_size: Vector2, status_pos: Vector3, title: String) -> void:
	var b := UIButton.make(restock_parent, "Restock " + title, button_size, restock_pos, Color(0.18, 0.36, 0.3))
	b.pressed.connect(func() -> void: restock(kind))
	var status := Mats.label(restock_parent, "", 0.0006, Color(0.85, 0.88, 0.8), status_pos, 48)
	shelves[kind] = {"buffer": [], "offset": 0, "page": 0, "has_next": true, "books": [], "slots": slots, "status": status, "busy": false, "restock": b}


## Bestsellers: face-out on ledges across the back wall.
func _build_wall() -> void:
	var z := -ROOM_D / 2.0
	var width := WALL_COLS * WALL_PITCH + 0.16
	var wood := _wood()
	var unit := Slabs.new()
	var top_y := 2.06
	# Green back, walnut posts and cornice, a cupboard base under the ledges.
	unit.add(Mats.lit(Color(0.2, 0.36, 0.3), 0.8), Vector3(width, top_y - 0.58, 0.03), Vector3(0, (top_y + 0.58) / 2.0, z + 0.015))
	for side: float in [-1.0, 1.0]:
		unit.add(wood, Vector3(0.08, top_y, 0.32), Vector3(side * (width / 2.0 + 0.04), top_y / 2.0, z + 0.16))
	unit.add(wood, Vector3(width, 0.58, 0.3), Vector3(0, 0.29, z + 0.15))
	for i in 4:
		var px := (i - 1.5) * width / 4.0
		unit.add(wood, Vector3(width / 4.0 - 0.06, 0.4, 0.012), Vector3(px, 0.3, z + 0.306))
	unit.add(wood, Vector3(width + 0.2, 0.03, 0.34), Vector3(0, 0.595, z + 0.17))
	var top := top_y
	for st: Vector3 in [Vector3(0.18, 0.05, 0.34), Vector3(0.24, 0.035, 0.38), Vector3(0.3, 0.03, 0.42)]:
		unit.add(wood, Vector3(width + st.x, st.y, st.z), Vector3(0, top + st.y / 2.0, z + st.z / 2.0))
		top += st.y
	for ly in LEDGES:
		unit.add(wood, Vector3(width, 0.025, 0.1), Vector3(0, ly - 0.0125, z + 0.05))
		unit.add(wood, Vector3(width, 0.03, 0.01), Vector3(0, ly + 0.003, z + 0.105))
		Mats.collider(self, Vector3(width, 0.025, 0.1), Vector3(0, ly - 0.0125, z + 0.05), 1)
	unit.build(self, "Bestsellers")
	Mats.contact_shadow(self, Vector2(width + 0.16, 0.32), Vector3(0, 0, z + 0.16))
	Mats.collider(self, Vector3(width, 0.6, 0.3), Vector3(0, 0.3, z + 0.15), 1)
	var title := Mats.label(self, "BESTSELLERS", 0.0012, Color(0.98, 0.85, 0.45), Vector3(0, 2.0, z + 0.04), 96)
	title.font = Book.spine_font("edge_wrap")
	var slots: Array = []
	var lean := Basis(Vector3.RIGHT, -LEAN)
	for row in WALL_ROWS:
		var ly: float = LEDGES[WALL_ROWS - 1 - row]
		for col in WALL_COLS:
			var x := (col - (WALL_COLS - 1) / 2.0) * WALL_PITCH
			# The foot of the book against the ledge's lip, the top against the wall.
			var centre := Vector3(x, ly + Book.HEIGHT / 2.0 * cos(LEAN) + 0.002, z + 0.085 - Book.HEIGHT / 2.0 * sin(LEAN))
			slots.append(Transform3D(lean, centre))
	_make_shelf("POPULAR", slots, self, Vector3(-0.3, 0.3, z + 0.312), Vector2(0.44, 0.1), Vector3(0.0, 0.3, z + 0.32), "bestsellers")
	(shelves.POPULAR.status as Label3D).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	(shelves.POPULAR.status as Label3D).modulate = Color(1.0, 0.93, 0.8)
	(shelves.POPULAR.status as Label3D).outline_size = 0
	(shelves.POPULAR.status as Label3D).pixel_size = 0.0009


## New Arrivals: lying cover-up on a table.
func _build_table() -> void:
	var table := Node3D.new()
	table.name = "NewArrivals"
	table.position = TABLE_POS
	add_child(table)
	var size := Vector2(TABLE_COLS * 0.165 + 0.16, TABLE_ROWS * 0.22 + 0.2)
	var wood := _wood()
	var t := Slabs.new()
	# Top with a thick edge, an apron, square legs and a low shelf.
	t.add(wood, Vector3(size.x + 0.06, 0.045, size.y + 0.06), Vector3(0, TABLE_TOP - 0.0225, 0))
	t.add(wood, Vector3(size.x - 0.06, 0.09, size.y - 0.06), Vector3(0, TABLE_TOP - 0.09, 0))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			t.add(wood, Vector3(0.07, TABLE_TOP - 0.045, 0.07), Vector3(sx * (size.x / 2.0 - 0.05), (TABLE_TOP - 0.045) / 2.0, sz * (size.y / 2.0 - 0.05)))
	t.add(wood, Vector3(size.x - 0.08, 0.025, size.y - 0.08), Vector3(0, 0.2, 0))
	t.build(table, "Table")
	Mats.contact_shadow(table, size * 0.8, Vector3.ZERO, false, 0.4)
	Mats.collider(table, Vector3(size.x + 0.06, 0.05, size.y + 0.06), Vector3(0, TABLE_TOP - 0.025, 0), 1)
	# Some stock stacked on the low shelf.
	var stock := Slabs.new()
	if _stock_mat == null:
		_stock_mat = StandardMaterial3D.new()
		_stock_mat.vertex_color_use_as_albedo = true
		_stock_mat.roughness = 0.75
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 5:
		var px := (i - 2) * 0.2
		var py := 0.2125
		for j in rng.randi_range(3, 7):
			var th := rng.randf_range(0.02, 0.04)
			stock.add(_stock_mat, Vector3(0.13, th, 0.19), Vector3(px + rng.randf_range(-0.01, 0.01), py + th / 2.0, rng.randf_range(-0.02, 0.02)), Basis(Vector3.UP, rng.randf_range(-0.08, 0.08)), Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.7), rng.randf_range(0.3, 0.8)))
			py += th
	stock.build(table, "Stock")
	# A standing card at the far edge.
	var card := Node3D.new()
	card.position = Vector3(0, TABLE_TOP + 0.13, -size.y / 2.0 + 0.02)
	card.rotation.x = -0.15
	table.add_child(card)
	Mats.box(card, Vector3(0.62, 0.24, 0.015), Vector3(0, 0, -0.01), Mats.lit(Color(0.16, 0.32, 0.27), 0.6))
	var title := Mats.label(card, "NEW ARRIVALS", 0.0007, Color(1.0, 0.93, 0.75), Vector3(0, 0.065, 0.0), 96)
	title.font = Book.spine_font("edge_wrap")
	var slots: Array = []
	# Cover up, the top of the book away from you.
	var flat := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for row in TABLE_ROWS:
		for col in TABLE_COLS:
			var x := (col - (TABLE_COLS - 1) / 2.0) * 0.165
			var zz := (row - (TABLE_ROWS - 1) / 2.0) * 0.22 + 0.02
			slots.append(Transform3D(flat, TABLE_POS + Vector3(x, TABLE_TOP + 0.013, zz)))
	_make_shelf("LATEST", slots, card, Vector3(0, -0.012, 0.002), Vector2(0.34, 0.06), Vector3(0, -0.08, 0.0), "new arrivals")
	(shelves.LATEST.status as Label3D).pixel_size = 0.00045
	(shelves.LATEST.status as Label3D).width = 0.6 / 0.00045
	(shelves.LATEST.status as Label3D).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## The register: a counter on the right with a till and a sign.
func _build_counter() -> void:
	_counter = Node3D.new()
	_counter.name = "Register"
	_counter.position = COUNTER_POS
	add_child(_counter)
	var wood := _wood()
	var c := Slabs.new()
	var green := Mats.lit(Color(0.16, 0.32, 0.27), 0.5)
	# Recessed kick base, body, panelled front (the -X side, facing you),
	# a top with an overhang and a green leather inlay.
	c.add(Mats.lit(Color(0.1, 0.07, 0.05), 0.8), Vector3(0.62, 0.1, 1.92), Vector3(0.02, 0.05, 0))
	c.add(wood, Vector3(0.7, COUNTER_TOP - 0.14, 2.0), Vector3(0, 0.1 + (COUNTER_TOP - 0.14) / 2.0, 0))
	var face := -0.35
	for i in 4:
		var pz := (i - 1.5) * 0.5
		c.add(wood, Vector3(0.012, COUNTER_TOP - 0.36, 0.4), Vector3(face - 0.006, 0.1 + (COUNTER_TOP - 0.14) / 2.0, pz))
		c.add(green, Vector3(0.006, COUNTER_TOP - 0.42, 0.34), Vector3(face - 0.012, 0.1 + (COUNTER_TOP - 0.14) / 2.0, pz))
	c.add(wood, Vector3(0.84, 0.045, 2.1), Vector3(-0.04, COUNTER_TOP - 0.0225 + 0.002, 0))
	c.add(wood, Vector3(0.74, 0.03, 2.02), Vector3(0, COUNTER_TOP - 0.06, 0))
	c.add(green, Vector3(0.6, 0.004, 1.9), Vector3(-0.02, COUNTER_TOP + 0.024, 0))
	c.build(_counter, "Counter")
	Mats.contact_shadow(_counter, Vector2(0.84, 2.1), Vector3(-0.04, 0, 0))
	Mats.collider(_counter, Vector3(0.84, COUNTER_TOP + 0.03, 2.1), Vector3(-0.04, (COUNTER_TOP + 0.03) / 2.0, 0), 1)
	# Mat where a book goes to be bought.
	Mats.box(_counter, Vector3(0.4, 0.004, 0.5), Vector3(0.0, COUNTER_TOP + 0.028, 0.35), Mats.glow(Color(0.95, 0.7, 0.3), 0.5))
	# An old cash register, its keys towards you.
	Mats.model(_counter, "CashRegister_01", Vector3(0.08, COUNTER_TOP + 0.026, -0.5), -PI / 2.0, 0.6)
	# Sign over it, facing into the store.
	var sign := Node3D.new()
	sign.position = Vector3(0.1, 2.25, 0)
	sign.rotation.y = -PI / 2.0
	_counter.add_child(sign)
	var frame := Slabs.new()
	frame.add(Mats.lit(Color(0.16, 0.32, 0.27), 0.6), Vector3(1.26, 0.3, 0.04), Vector3(0, 0, -0.02))
	for side: float in [-1.0, 1.0]:
		frame.add(_wood(), Vector3(1.3, 0.03, 0.05), Vector3(0, side * 0.165, -0.015))
		frame.add(_wood(), Vector3(0.03, 0.36, 0.05), Vector3(side * 0.65, 0, -0.015))
	frame.build(sign, "Sign")
	var t := Mats.label(sign, "CHECKOUT", 0.0011, Color(1.0, 0.93, 0.75), Vector3(0, 0.04, 0.002), 96)
	t.font = Book.spine_font("edge_wrap")
	Mats.label(sign, "Put a book down on the counter to buy it", 0.00045, Color(0.85, 0.9, 0.85), Vector3(0, -0.1, 0.002), 48)
	_register_note = Mats.label(sign, "", 0.0006, Color(1.0, 0.85, 0.45), Vector3(0, -0.26, 0.04), 48)
	_register_note.modulate.a = 0.0

	# The till's panel: shown above the counter while you choose.
	_checkout = Node3D.new()
	_checkout.name = "Checkout"
	_checkout.position = Vector3(-0.2, COUNTER_TOP + 0.62, 0.15)
	_checkout.rotation = Vector3(0, -PI / 2.0, 0)
	_counter.add_child(_checkout)
	Mats.box(_checkout, Vector3(0.66, 0.5, 0.02), Vector3(0, -0.12, -0.012), Mats.lit(Color(0.09, 0.1, 0.14), 0.6))
	Mats.box(_checkout, Vector3(0.66, 0.006, 0.022), Vector3(0, 0.13, -0.01), Mats.glow(Color(0.35, 0.75, 0.6), 1.5))
	_checkout_title = Mats.label(_checkout, "", 0.0006, Color(0.98, 0.95, 0.85), Vector3(0, 0.095, 0), 48)
	_checkout_title.width = 0.6 / 0.0006
	_checkout_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_checkout_status = Mats.label(_checkout, "", 0.00042, Color(0.75, 0.8, 0.9), Vector3(0, 0.035, 0), 40)
	_checkout_status.width = 0.6 / 0.00042
	_checkout_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_checkout_buttons = Node3D.new()
	_checkout.add_child(_checkout_buttons)
	_checkout.visible = false


## By the door: back home, or on to another store.
func _build_exit() -> void:
	var stand := Node3D.new()
	stand.name = "Exit"
	stand.position = Vector3(-1.3, 0, ROOM_D / 2.0 - 2.3)
	stand.rotation.y = deg_to_rad(35)
	add_child(stand)
	var post := Mats.lit(Color(0.16, 0.32, 0.27), 0.5)
	Mats.box(stand, Vector3(0.05, 1.1, 0.05), Vector3(0, 0.55, -0.03), post)
	var panel := Node3D.new()
	panel.position = Vector3(0, 1.15, 0)
	panel.rotation.x = -0.35
	stand.add_child(panel)
	Mats.box(panel, Vector3(0.36, 0.2, 0.02), Vector3(0, 0, -0.012), Mats.lit(Color(0.09, 0.1, 0.14), 0.6))
	var home := UIButton.make(panel, "Back to my library", Vector2(0.32, 0.06), Vector3(0, 0.04, 0), Color(0.42, 0.3, 0.22))
	home.pressed.connect(func() -> void: home_pressed.emit())
	var other := UIButton.make(panel, "Other stores", Vector2(0.32, 0.06), Vector3(0, -0.045, 0), Color(0.18, 0.3, 0.28))
	other.pressed.connect(func() -> void: stores_pressed.emit())
