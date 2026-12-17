class_name Bookcase
extends Node3D
## A wooden bookcase for one category. Local frame: faces +Z (the room),
## centred on x = 0, standing on y = 0.

const COLUMN_W := 0.92
const PANEL := 0.035
const DEPTH := 0.34
const ROWS := 6
const ROW_H := 0.3
const FIRST_BOARD := 0.09
const BOOK_GAP := 0.0015
## Height of the name board above the case.
const SIGN_H := 0.26
## Fill the shelves nearest eye level first, then upwards, then down to the floor.
const ROW_ORDER := [1, 2, 0, 3, 4, 5]

var title := ""
var mangas: Array = []
var columns := 1
## The Suwayomi category on these shelves (0: Default).
var category_id := 0
## The books on these shelves, in the order of mangas.
var books: Array[Book] = []
var _flash: Label3D
var _flash_tween: Tween


static func capacity_columns(list: Array) -> int:
	var total := 0.0
	for m in list:
		total += Book.thickness_for(int(m.get("chapter_count", 0))) + BOOK_GAP
	var per_column := (COLUMN_W - 0.04) * ROWS
	return max(1, int(ceil(total / per_column)))


static func width_for(cols: int) -> float:
	return cols * COLUMN_W + (cols + 1) * PANEL


func width() -> float:
	return width_for(columns)


static func height() -> float:
	return FIRST_BOARD + ROWS * ROW_H + 0.08


## Is this point on the shelves, or just in front of them (where a hand puts
## a book back)?
func holds_point(global_point: Vector3) -> bool:
	var l := to_local(global_point)
	return absf(l.x) < width() / 2.0 and l.y > 0.0 and l.y < height() \
		and l.z > -DEPTH / 2.0 and l.z < DEPTH / 2.0 + 0.3


## Would one more series still fit on these shelves?
func has_room_for(manga: Dictionary) -> bool:
	return capacity_columns(mangas + [manga]) <= columns


func update_count() -> void:
	var count := get_node_or_null("Count") as Label3D
	if count != null:
		count.text = "%d series" % mangas.size()


## A short note above the sign ("Moved to ...").
func flash(text: String) -> void:
	if _flash == null:
		_flash = Mats.label(self, "", 0.0007, Color(1.0, 0.92, 0.7), Vector3(0, height() + SIGN_H + 0.14, 0.04), 64)
		_flash.name = "Flash"
	_flash.text = text
	_flash.visible = true
	_flash.modulate.a = 1.0
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_interval(2.5)
	_flash_tween.tween_property(_flash, "modulate:a", 0.0, 0.6)
	_flash_tween.tween_callback(func() -> void: _flash.visible = false)


func _ready() -> void:
	var w := width()
	var height := height()
	var wood := Mats.wood(Color(0.33, 0.2, 0.12), Vector3(2, 2, 2))
	var dark := Mats.wood(Color(0.2, 0.12, 0.07), Vector3(2, 2, 2))
	# Back, sides and dividers, top, plinth.
	Mats.box(self, Vector3(w, height, 0.02), Vector3(0, height / 2.0, -DEPTH / 2.0 + 0.01), dark)
	for c in columns + 1:
		var x := -w / 2.0 + PANEL / 2.0 + c * (COLUMN_W + PANEL)
		Mats.box(self, Vector3(PANEL, height, DEPTH), Vector3(x, height / 2.0, 0), wood)
	Mats.box(self, Vector3(w + 0.04, 0.05, DEPTH + 0.03), Vector3(0, height + 0.025, 0.005), wood)
	Mats.box(self, Vector3(w, FIRST_BOARD, DEPTH), Vector3(0, FIRST_BOARD / 2.0, 0.0), dark)
	for r in ROWS:
		var y := FIRST_BOARD + r * ROW_H
		Mats.box(self, Vector3(w - PANEL, 0.022, DEPTH - 0.02), Vector3(0, y - 0.011, 0.0), wood)
	# The case is solid to the player and to teleport arcs.
	Mats.collider(self, Vector3(w, height, DEPTH), Vector3(0, height / 2.0, 0), 1)
	_build_sign(w, height)


## The category's name on a board above the case: big, bold letters (the
## spines' Oswald) so it reads from across the room.
func _build_sign(w: float, height: float) -> void:
	var board_w := minf(w * 0.9, 2.0)
	var y := height + SIGN_H / 2.0 + 0.04
	Mats.box(self, Vector3(board_w, SIGN_H, 0.03), Vector3(0, y, 0.02), Mats.wood(Color(0.16, 0.09, 0.05), Vector3(2, 2, 2)))
	Mats.box(self, Vector3(board_w - 0.02, SIGN_H - 0.02, 0.032), Vector3(0, y, 0.02), Mats.lit(Color(0.13, 0.08, 0.05), 0.5))
	var l := Mats.label(self, title, 0.0011, Color(1.0, 0.85, 0.55), Vector3(0, y + 0.025, 0.038), 96)
	l.font = Book.spine_font("edge_wrap")
	var tw := l.font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 96).x
	# Letters about 12 cm tall, smaller only when a long name needs the room.
	l.pixel_size = minf(0.0012, (board_w - 0.1) / maxf(1.0, tw))
	l.outline_size = 0
	var count := Mats.label(self, "%d series" % mangas.size(), 0.0005, Color(0.8, 0.68, 0.48), Vector3(0, y - 0.09, 0.038), 48)
	count.font = Book.spine_font("edge_wrap")
	count.name = "Count"


## Where each of this category's books goes:
## [[manga, global Transform3D, ends]], where ends says whether the book's
## front or back cover is on show at the end of a row.
## Call once the case is placed.
func slots() -> Array:
	var out: Array = []
	var w := width()
	var col := 0
	var row := 0
	var x := 0.0
	var run_start := 0
	for m in mangas:
		var t := Book.thickness_for(int(m.get("chapter_count", 0)))
		if x + t > COLUMN_W - 0.02:
			if not out.is_empty():
				out[out.size() - 1][2].back = true
			run_start = out.size()
			col += 1
			x = 0.0
			if col >= columns:
				col = 0
				row += 1
			if row >= ROWS:
				push_warning("Bookcase '%s' overflowed" % title)
				break
		var column_left := -w / 2.0 + PANEL + col * (COLUMN_W + PANEL) + 0.01
		var y := FIRST_BOARD + (ROWS - 1 - int(ROW_ORDER[row])) * ROW_H + Book.HEIGHT / 2.0 + 0.001
		var local := Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(column_left + x + t / 2.0, y, DEPTH / 2.0 - Book.WIDTH / 2.0 - 0.012))
		out.append([m, global_transform * local, {"front": out.size() == run_start, "back": false}])
		x += t + BOOK_GAP
	if not out.is_empty():
		out[out.size() - 1][2].back = true
	return out
