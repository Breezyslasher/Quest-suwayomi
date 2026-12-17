class_name BookStore
extends Node3D
## A bookstore: one of your Suwayomi sources as a shop you walk around.
##
##   Bestsellers wall .. the source's Popular list, face-out on ledges
##   New Arrivals ...... its Latest list, lying cover-up on a table
##   Search ............ type a title at the catalogue on the left; what the
##                       store finds goes face-out on the wall behind it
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
## The search results wall, on the left wall, and the catalogue beside it.
const SEARCH_COLS := 8
const SEARCH_LEDGES := [0.88, 1.22, 1.56]
const SEARCH_Z := -1.1

## Fetches a page of a store: (source_id, kind, page, query) -> {mangas,
## has_next, error}. Tests swap these for their own.
var fetch_page: Callable = Api.fetch_store_page
## (manga_id) -> {manga, error}
var fetch_details: Callable = Api.fetch_details
## (manga_id, category_id) -> error ("" when bought)
var buy_on_server: Callable = Api.buy

var source: Dictionary = {}
var books_root: Node3D
## "POPULAR" / "LATEST" / "SEARCH" -> {buffer, offset, page, has_next,
## books, slots, status: Label3D, busy, query}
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
var _query_label: Label3D
## What's typed at the catalogue.
var query := ""
## The store's own lighting: brighter and whiter than the library at home.
var environment: Environment


func _ready() -> void:
	books_root = Node3D.new()
	books_root.name = "Books"
	add_child(books_root)
	_build_room()
	_build_wall()
	_build_table()
	_build_search()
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
	_reset_search()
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
	sh.status.text = "Restocking..." if not from_top else ("Searching..." if kind == "SEARCH" else "Stocking the shelves...")
	var asked := str(sh.query)
	var err := ""
	while (sh.buffer as Array).size() < start + cap and sh.has_next:
		var res: Dictionary = await fetch_page.call(str(source.get("id", "")), kind, int(sh.page) + 1, str(sh.query))
		if visit != _visit or str(sh.query) != asked:
			return  # left the store, or searched for something else, meanwhile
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
			if not err.is_empty():
				sh.status.text = "Couldn't get books: %s" % err
			elif kind == "SEARCH":
				_lay_out(kind, [])
				sh.status.text = "Nothing found for \"%s\"." % sh.query
			else:
				sh.status.text = "Nothing on sale here."
			return
		start = 0  # the end of the list: back to the top sellers
	sh.offset = start
	_lay_out(kind, buffer.slice(start, start + cap))
	var last_page: bool = not sh.has_next and start + cap >= buffer.size()
	sh.status.text = "%s%d-%d%s%s" % ["\"%s\": " % sh.query if kind == "SEARCH" else "",
		start + 1, start + mini(cap, buffer.size() - start),
		" of %d" % buffer.size() if not sh.has_next else "",
		("  ·  More starts over" if kind == "SEARCH" else "  ·  Restock starts over") if last_page and buffer.size() > cap else ""]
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


# -------------------------------------------------------------------- search

## Search this store for a title: what it finds goes on the results wall.
func search(text: String) -> void:
	var q := text.strip_edges()
	if q.is_empty():
		_reset_search()
		return
	var sh: Dictionary = shelves.SEARCH
	if sh.busy:
		return
	query = q
	_show_query()
	sh.query = q
	sh.buffer = []
	sh.offset = 0
	sh.page = 0
	sh.has_next = true
	sh.restock.visible = true
	await restock("SEARCH", true)


## Clear the search: the results come down and the catalogue is blank.
func _reset_search() -> void:
	var sh: Dictionary = shelves.SEARCH
	sh.busy = false
	sh.query = ""
	sh.buffer = []
	sh.offset = 0
	sh.page = 0
	sh.has_next = true
	_lay_out("SEARCH", [])
	sh.status.text = "Search this store at the catalogue."
	sh.restock.visible = false
	query = ""
	_show_query()


func _show_query() -> void:
	if _query_label == null:
		return
	if query.is_empty():
		_query_label.text = "Type a title..."
		_query_label.modulate = Color(0.1, 0.1, 0.12, 0.5)
	else:
		_query_label.text = ("..." + query.right(26) if query.length() > 28 else query) + "_"
		_query_label.modulate = Color(0.1, 0.1, 0.12)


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
	Mats.rug(self, "green", Vector2(3.6, 2.4), Vector3(0, 0, 0.6), Color(0.4, 0.12, 0.12))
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


## A framed title board standing at `base` (its bottom edge), facing +Z.
func _title_board(parent: Node3D, text: String, base: Vector3, width: float) -> void:
	var b := Slabs.new()
	var h := 0.2
	b.add(Mats.lit(Color(0.12, 0.26, 0.22), 0.6), Vector3(width - 0.04, h - 0.04, 0.03), base + Vector3(0, h / 2.0, 0))
	for side: float in [-1.0, 1.0]:
		b.add(_wood(), Vector3(width, 0.025, 0.045), base + Vector3(0, h / 2.0 + side * (h / 2.0 - 0.0125), 0.004))
		b.add(_wood(), Vector3(0.025, h, 0.045), base + Vector3(side * (width / 2.0 - 0.0125), h / 2.0, 0.004))
	b.build(parent, "TitleBoard")
	var l := Mats.label(parent, text, 0.0011, Color(0.98, 0.85, 0.45), base + Vector3(0, h / 2.0, 0.018), 96)
	l.font = Book.spine_font("edge_wrap")


## The store's woodwork.
static func _wood() -> StandardMaterial3D:
	return Mats.pbr("walnut_veneer", 1.0, Color(0.85, 0.75, 0.68))


static var _stock_mat: StandardMaterial3D


func _make_shelf(kind: String, slots: Array, restock_parent: Node3D, restock_pos: Vector3, button_size: Vector2, status_pos: Vector3, title: String) -> void:
	var b := UIButton.make(restock_parent, "Restock " + title, button_size, restock_pos, Color(0.18, 0.36, 0.3))
	b.pressed.connect(func() -> void: restock(kind))
	var status := Mats.label(restock_parent, "", 0.0006, Color(0.85, 0.88, 0.8), status_pos, 48)
	shelves[kind] = {"buffer": [], "offset": 0, "page": 0, "has_next": true, "books": [], "slots": slots, "status": status, "busy": false, "restock": b, "query": ""}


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
		unit.add(Mats.lit(Color(0.16, 0.32, 0.27), 0.6), Vector3(width / 4.0 - 0.08, 0.38, 0.012), Vector3(px, 0.3, z + 0.306))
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
	# The title on a board standing on the cornice, clear of the books.
	_title_board(self, "BESTSELLERS", Vector3(0, top, z + 0.26), 1.4)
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


## Search results: face-out on ledges along the left wall, with the
## catalogue (a keyboard on a lectern) beside them.
func _build_search() -> void:
	var wall := Node3D.new()
	wall.name = "SearchWall"
	wall.position = Vector3(-ROOM_W / 2.0, 0, SEARCH_Z)
	wall.rotation.y = PI / 2.0  # its front (+Z) faces into the room
	add_child(wall)
	var width := SEARCH_COLS * WALL_PITCH + 0.16
	var wood := _wood()
	var unit := Slabs.new()
	var top_y := 1.98
	var base_h := 0.45
	unit.add(Mats.lit(Color(0.2, 0.36, 0.3), 0.8), Vector3(width, top_y - base_h, 0.03), Vector3(0, (top_y + base_h) / 2.0, 0.015))
	for side: float in [-1.0, 1.0]:
		unit.add(wood, Vector3(0.08, top_y, 0.32), Vector3(side * (width / 2.0 + 0.04), top_y / 2.0, 0.16))
	unit.add(wood, Vector3(width, base_h, 0.3), Vector3(0, base_h / 2.0, 0.15))
	for i in 2:
		unit.add(Mats.lit(Color(0.16, 0.32, 0.27), 0.6), Vector3(width / 2.0 - 0.08, base_h - 0.16, 0.012), Vector3((i - 0.5) * width / 2.0, base_h / 2.0, 0.306))
	unit.add(wood, Vector3(width + 0.2, 0.03, 0.34), Vector3(0, base_h + 0.015, 0.17))
	var top := top_y
	for st: Vector3 in [Vector3(0.18, 0.05, 0.34), Vector3(0.24, 0.035, 0.38), Vector3(0.3, 0.03, 0.42)]:
		unit.add(wood, Vector3(width + st.x, st.y, st.z), Vector3(0, top + st.y / 2.0, st.z / 2.0))
		top += st.y
	for ly: float in SEARCH_LEDGES:
		unit.add(wood, Vector3(width, 0.025, 0.1), Vector3(0, ly - 0.0125, 0.05))
		unit.add(wood, Vector3(width, 0.03, 0.01), Vector3(0, ly + 0.003, 0.105))
		Mats.collider(wall, Vector3(width, 0.025, 0.1), Vector3(0, ly - 0.0125, 0.05), 1)
	unit.build(wall, "Unit")
	Mats.contact_shadow(wall, Vector2(width + 0.16, 0.32), Vector3(0, 0, 0.16))
	Mats.collider(wall, Vector3(width, base_h + 0.03, 0.3), Vector3(0, (base_h + 0.03) / 2.0, 0.15), 1)
	_title_board(wall, "SEARCH RESULTS", Vector3(0, top, 0.26), 1.3)
	var slots: Array = []
	var lean := Basis(Vector3.RIGHT, -LEAN)
	for row in SEARCH_LEDGES.size():
		var ly: float = SEARCH_LEDGES[SEARCH_LEDGES.size() - 1 - row]
		for col in SEARCH_COLS:
			var x := (col - (SEARCH_COLS - 1) / 2.0) * WALL_PITCH
			var centre := Vector3(x, ly + Book.HEIGHT / 2.0 * cos(LEAN) + 0.002, 0.085 - Book.HEIGHT / 2.0 * sin(LEAN))
			slots.append(wall.transform * Transform3D(lean, centre))
	_make_shelf("SEARCH", slots, wall, Vector3(-0.42, base_h - 0.17, 0.312), Vector2(0.4, 0.08), Vector3(0.36, base_h - 0.17, 0.32), "more results")
	var sh: Dictionary = shelves.SEARCH
	sh.restock.text = "More results"
	var status := sh.status as Label3D
	status.modulate = Color(1.0, 0.93, 0.8)
	status.outline_size = 0
	status.pixel_size = 0.0009
	status.width = 0.62 / 0.0009
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sh.restock.visible = false
	status.text = "Search this store at the catalogue."

	# The catalogue: a lectern with a keyboard, beside the results.
	var stand := Node3D.new()
	stand.name = "Catalogue"
	stand.position = Vector3(-ROOM_W / 2.0 + 0.75, 0, SEARCH_Z + width / 2.0 + 0.75)
	stand.rotation.y = deg_to_rad(65)  # facing the room, turned towards the results
	add_child(stand)
	var post := Slabs.new()
	post.add(wood, Vector3(0.4, 0.04, 0.3), Vector3(0, 0.02, 0))
	post.add(wood, Vector3(0.12, 0.9, 0.12), Vector3(0, 0.47, 0))
	post.build(stand, "Post")
	Mats.contact_shadow(stand, Vector2(0.4, 0.3), Vector3.ZERO, false, 0.4)
	Mats.collider(stand, Vector3(0.4, 0.95, 0.3), Vector3(0, 0.47, 0), 1)
	var panel := Node3D.new()
	panel.position = Vector3(0, 1.02, 0.02)
	panel.rotation.x = -0.75
	stand.add_child(panel)
	Mats.box(panel, Vector3(0.68, 0.5, 0.03), Vector3(0, -0.06, -0.016), wood)
	Mats.box(panel, Vector3(0.64, 0.46, 0.004), Vector3(0, -0.06, 0.0), Mats.lit(Color(0.09, 0.1, 0.14), 0.6))
	var head := Mats.label(panel, "SEARCH THIS STORE", 0.00055, Color(0.98, 0.85, 0.45), Vector3(0, 0.165, 0.003), 64)
	head.font = Book.spine_font("edge_wrap")
	Mats.box(panel, Vector3(0.5, 0.05, 0.004), Vector3(-0.06, 0.11, 0.003), Mats.lit(Color(0.92, 0.9, 0.84), 0.9))
	_query_label = Mats.label(panel, "", 0.0005, Color(0.1, 0.1, 0.12), Vector3(-0.3, 0.11, 0.006), 48)
	_query_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_query_label.outline_size = 0
	var clear := UIButton.make(panel, "Clear", Vector2(0.1, 0.05), Vector3(0.26, 0.11, 0.002), Color(0.35, 0.25, 0.25))
	clear.pressed.connect(_reset_search)
	var kb := VRKeyboard.new()
	kb.scale = Vector3.ONE * 0.95
	kb.position = Vector3(0, 0.055, 0.002)
	panel.add_child(kb)
	kb.typed.connect(func(t: String) -> void:
		if query.length() < 60:
			query += t
			_show_query())
	kb.backspace.connect(func() -> void:
		query = query.left(maxi(0, query.length() - 1))
		_show_query())
	kb.enter.connect(func() -> void: search(query))
	_show_query()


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
