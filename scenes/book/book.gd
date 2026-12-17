class_name Book
extends Node3D
## One series as a physical book. Closed it's a solid volume: cover on the
## front, title on the spine, description on the back. Opened it becomes an
## OpenBook you read in your hand.
##
## Local frame (closed): +Z = front cover, +X = spine (manga bind on the
## right), +Y = up. On a shelf the spine faces the room.

enum State { SHELVED, HELD, FLOATING, RETURNING }

const BOOK_LAYER := 2
const WIDTH := 0.128
const HEIGHT := 0.182

var manga: Dictionary = {}
var thickness := 0.025
var state := State.SHELVED
var is_open := false
## Where it lives on the shelf (global).
var home: Transform3D
## The hand holding it (an XRController3D or the desktop camera hand).
var holder: Node3D
## Head position, so an open book can face the reader.
var head: Node3D

var _closed: Node3D
var _open: OpenBook
var _body: StaticBody3D
var _colors := ImageCache.default_colors()
var _cover_mat: StandardMaterial3D
var _spine_mat: StandardMaterial3D
var _back_mat: StandardMaterial3D
var _spine_label: Label3D
var _badge: Node3D
var _badge_label: Label3D
var _ribbon: MeshInstance3D
var _back_built := false
var _hover := false
var _hover_amount := 0.0
var _move: Tween
var _scale := 1.0
var _open_body: StaticBody3D


static func thickness_for(chapter_count: int) -> float:
	# Thick enough that even a short series has a readable spine title.
	return clampf(0.022 + chapter_count * 0.0008, 0.024, 0.065)


func setup(m: Dictionary, shelf_transform: Transform3D) -> void:
	manga = m
	thickness = thickness_for(int(m.get("chapter_count", 0)))
	home = shelf_transform
	name = "Book_%d" % int(m.id)


func _ready() -> void:
	global_transform = home
	_closed = Node3D.new()
	_closed.name = "Closed"
	add_child(_closed)
	var t := thickness
	# Page block, cream, slightly inset from the covers.
	Mats.box(_closed, Vector3(WIDTH - 0.006, HEIGHT - 0.008, t - 0.003), Vector3(-0.003, 0, 0), Mats.lit(Color(0.92, 0.89, 0.82), 0.95))
	_cover_mat = StandardMaterial3D.new()
	_cover_mat.albedo_color = Color(0.55, 0.55, 0.6)
	_cover_mat.roughness = 0.45
	_cover_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_spine_mat = StandardMaterial3D.new()
	_spine_mat.albedo_color = _colors.spine
	_spine_mat.roughness = 0.5
	_back_mat = StandardMaterial3D.new()
	_back_mat.albedo_color = _colors.back
	_back_mat.roughness = 0.55
	# Covers are thin boards so the book reads as solid from every side.
	Mats.box(_closed, Vector3(WIDTH, HEIGHT, 0.0015), Vector3(0, 0, t / 2.0 - 0.00075), _spine_mat)
	Mats.box(_closed, Vector3(WIDTH, HEIGHT, 0.0015), Vector3(0, 0, -t / 2.0 + 0.00075), _spine_mat)
	Mats.box(_closed, Vector3(0.0015, HEIGHT, t), Vector3(WIDTH / 2.0 - 0.00075, 0, 0), _spine_mat)
	var front := _quad(_closed, Vector2(WIDTH, HEIGHT), Vector3(0, 0, t / 2.0 + 0.0002), _cover_mat)
	front.name = "Cover"
	var back := _quad(_closed, Vector2(WIDTH, HEIGHT), Vector3(0, 0, -t / 2.0 - 0.0002), _back_mat)
	back.rotation.y = PI
	back.name = "Back"
	var spine := _quad(_closed, Vector2(t, HEIGHT), Vector3(WIDTH / 2.0 + 0.0002, 0, 0), _spine_mat)
	spine.rotation.y = PI / 2.0
	spine.name = "Spine"
	_spine_label = Label3D.new()
	_spine_label.shaded = false
	_spine_label.double_sided = false
	_spine_label.font = Mats.sharp_font()
	_spine_label.font_size = 64
	_spine_label.outline_size = 8
	_spine_label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_spine_label.position = Vector3(0, 0.004, 0.0004)
	_spine_label.rotation.z = -PI / 2.0
	spine.add_child(_spine_label)
	_fit_spine_title()
	_build_badge(spine)

	_body = Mats.collider(_closed, Vector3(WIDTH, HEIGHT, t), Vector3.ZERO, BOOK_LAYER)
	_body.set_meta("book", self)

	_open = OpenBook.new()
	_open.name = "Open"
	add_child(_open)
	_open.build(WIDTH, HEIGHT, _colors.spine)
	_open.chapter_read.connect(_on_chapter_read)
	_apply_colors()
	_load_cover()


func _quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _load_cover() -> void:
	var c := await ImageCache.cover(str(manga.get("thumbnail", "")))
	if not is_inside_tree():
		return
	_colors = c.colors
	if c.texture != null:
		_cover_mat.albedo_texture = c.texture
		_cover_mat.albedo_color = Color.WHITE
	_apply_colors()


func _apply_colors() -> void:
	_spine_mat.albedo_color = _colors.spine
	_back_mat.albedo_color = _colors.back
	_spine_label.modulate = _colors.text
	# Second cover colour as the outline: a two-tone title that still reads.
	var outline: Color = _colors.text2 if abs(_colors.text2.get_luminance() - _colors.text.get_luminance()) > 0.2 else _colors.spine.darkened(0.5)
	outline.a = 0.9
	_spine_label.outline_modulate = outline


## Title along the spine, shrunk to fit; very long titles get an ellipsis
## rather than becoming unreadably small.
func _fit_spine_title() -> void:
	var title := str(manga.get("title", ""))
	var font := ThemeDB.fallback_font
	var max_len := HEIGHT * 0.82
	var max_tall := thickness * 0.74
	var px := max_tall / float(_spine_label.font_size)
	var width_px := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, _spine_label.font_size).x
	if width_px * px > max_len:
		var min_px := 0.012 / float(_spine_label.font_size)  # ~12 mm tall letters at least
		px = maxf(min_px, max_len / width_px)
		while title.length() > 4 and font.get_string_size(title + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, _spine_label.font_size).x * px > max_len:
			title = title.left(title.length() - 1)
		if title != str(manga.get("title", "")):
			title = title.strip_edges() + "…"
	_spine_label.pixel_size = minf(px, max_tall / float(_spine_label.font_size))
	_spine_label.text = title


func _build_badge(spine: Node3D) -> void:
	_badge = Node3D.new()
	_badge.position = Vector3(0, HEIGHT / 2.0 - 0.016, 0.0006)
	spine.add_child(_badge)
	var tab := _quad(_badge, Vector2(thickness * 0.8, 0.018), Vector3.ZERO, Mats.glow(Color(1.0, 0.55, 0.15), 1.2))
	tab.name = "Tab"
	_badge_label = Mats.label(_badge, "", 0.00018, Color(0.1, 0.05, 0.0), Vector3(0, 0, 0.0004), 48)
	_ribbon = MeshInstance3D.new()
	var rq := QuadMesh.new()
	rq.size = Vector2(0.008, 0.05)
	_ribbon.mesh = rq
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.7, 0.08, 0.12)
	rm.roughness = 0.7
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ribbon.material_override = rm
	_ribbon.position = Vector3(WIDTH / 2.0 - 0.02, HEIGHT / 2.0 + 0.012, 0)
	_ribbon.rotation.z = 0.12
	_closed.add_child(_ribbon)
	update_progress_marks()


## Unread tab on the spine; ribbon when a series is partway read.
func update_progress_marks() -> void:
	var unread := int(manga.get("unread", 0))
	var total := int(manga.get("chapter_count", 0))
	_badge.visible = unread > 0
	_badge_label.text = str(unread) if unread < 100 else "99+"
	_ribbon.visible = unread > 0 and unread < total


func _on_chapter_read(_chapter_id: int) -> void:
	manga.unread = max(0, int(manga.get("unread", 0)) - 1)
	Library.set_unread(int(manga.id), int(manga.unread))
	update_progress_marks()


## The back cover: title, author, genres and the description.
func _build_back() -> void:
	if _back_built:
		return
	_back_built = true
	var back := Node3D.new()
	back.position = Vector3(0, 0, -thickness / 2.0 - 0.0006)
	back.rotation.y = PI
	_closed.add_child(back)
	var text_color: Color = Color(0.95, 0.93, 0.88) if _colors.back.get_luminance() < 0.5 else Color(0.1, 0.1, 0.12)
	var title := Mats.label(back, str(manga.get("title", "")), 0.00022, _colors.text if abs(_colors.text.get_luminance() - _colors.back.get_luminance()) > 0.3 else text_color, Vector3(0, HEIGHT / 2.0 - 0.02, 0), 48)
	title.width = (WIDTH * 0.86) / 0.00022
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var bits: Array = []
	if not str(manga.get("author", "")).is_empty():
		bits.append(str(manga.author))
	if not (manga.get("genres", []) as Array).is_empty():
		bits.append(", ".join(PackedStringArray((manga.genres as Array).slice(0, 4))))
	var by := Mats.label(back, "  ·  ".join(PackedStringArray(bits)), 0.00014, text_color.darkened(0.15), Vector3(0, HEIGHT / 2.0 - 0.052, 0), 40)
	by.width = (WIDTH * 0.86) / 0.00014
	by.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	by.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var desc_text := str(manga.get("description", ""))
	if desc_text.is_empty():
		desc_text = "No description."
	if desc_text.length() > 520:
		desc_text = desc_text.left(520).strip_edges() + "…"
	var desc := Mats.label(back, desc_text, 0.000125, text_color, Vector3(0, HEIGHT / 2.0 - 0.07, 0), 40)
	desc.width = (WIDTH * 0.86) / 0.000125
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var chapters := Mats.label(back, "%d chapters  ·  %d unread" % [int(manga.get("chapter_count", 0)), int(manga.get("unread", 0))], 0.00014, text_color.darkened(0.2), Vector3(0, -HEIGHT / 2.0 + 0.012, 0), 40)
	chapters.name = "Counts"


# ---------------------------------------------------------------- interaction

func set_hovered(on: bool) -> void:
	_hover = on


func grab(hand: Node3D, head_node: Node3D) -> void:
	holder = hand
	head = head_node
	state = State.HELD
	_hover = false
	if _move != null:
		_move.kill()
	_build_back()
	_body.collision_layer = 0 if is_open else BOOK_LAYER


func open() -> void:
	if is_open:
		return
	is_open = true
	_closed.visible = false
	_body.collision_layer = 0
	_scale = Settings.reading_scale
	_open.scale = Vector3.ONE * _scale * 0.4
	create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_property(_open, "scale", Vector3.ONE * _scale, 0.4)
	_open.open(manga)
	_ensure_open_collider()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_open.close()
	_closed.visible = true
	_body.collision_layer = BOOK_LAYER
	if _open_body != null:
		_open_body.collision_layer = 0


## So a floating open book can be pointed at and grabbed again.
func _ensure_open_collider() -> void:
	if _open_body == null:
		_open_body = Mats.collider(_open, Vector3(WIDTH * 2.0, HEIGHT, 0.02), Vector3.ZERO, BOOK_LAYER)
		_open_body.set_meta("book", self)
	_open_body.collision_layer = BOOK_LAYER


## This book's collision bodies (a hand's pointer ignores the book it holds).
func collider_rids() -> Array[RID]:
	var out: Array[RID] = [_body.get_rid()]
	if _open_body != null:
		out.append(_open_body.get_rid())
	return out


func next_page() -> void:
	if is_open:
		_open.next_page()


func prev_page() -> void:
	if is_open:
		_open.prev_page()


## Move pages in the direction the stick points: right-to-left books advance
## when the page is pushed to the right.
func turn_towards(direction: float) -> void:
	var forward := direction > 0.0 if Settings.right_to_left else direction < 0.0
	if forward:
		next_page()
	else:
		prev_page()


func adjust_scale(amount: float) -> void:
	if not is_open:
		return
	_scale = clampf(_scale * (1.0 + amount), 1.2, 4.5)
	_open.scale = Vector3.ONE * _scale
	Settings.reading_scale = _scale


## Let go of an open book: it stays in the air where you left it.
func float_here() -> void:
	holder = null
	state = State.FLOATING
	Settings.save_settings()


## Back to its spot on the shelf, closing first.
func return_to_shelf() -> void:
	close()
	holder = null
	state = State.RETURNING
	if _move != null:
		_move.kill()
	_move = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_move.tween_property(self, "global_transform", home, 0.45)
	_move.tween_callback(func() -> void: state = State.SHELVED)


func _process(delta: float) -> void:
	match state:
		State.SHELVED:
			var target := 1.0 if _hover else 0.0
			if not is_equal_approx(_hover_amount, target):
				_hover_amount = move_toward(_hover_amount, target, delta * 6.0)
				# Slide out towards the room (the spine side), like a finger tipping it.
				global_transform = home.translated_local(Vector3(_hover_amount * 0.035, 0, 0))
		State.HELD:
			if holder == null or not is_instance_valid(holder):
				return
			var target := _held_transform()
			global_transform = global_transform.interpolate_with(target, clampf(delta * 16.0, 0.0, 1.0))


## Closed: stands in front of the hand, cover towards you, so turning your
## wrist shows the spine and back. Open: held up in front of you, facing you.
func _held_transform() -> Transform3D:
	var hand := holder.global_transform
	if not is_open:
		return hand * Transform3D(Basis.IDENTITY, Vector3(0, 0.06, -0.1))
	if head is Camera3D and not head is XRCamera3D:
		# Desktop: centred in view, far enough away for the whole spread to fit.
		var cam: Transform3D = head.global_transform
		var d := HEIGHT * _scale * 1.25
		return Transform3D(cam.basis, cam.origin - cam.basis.z * d + cam.basis.y * 0.02)
	var cam_pos: Vector3 = head.global_position if head != null else hand.origin + Vector3(0, 0.3, 0.3)
	var pos := hand.origin + Vector3(0, HEIGHT * _scale * 0.5 - 0.03, 0)
	var to_eye := cam_pos - pos
	to_eye.y *= 0.6  # keep the book fairly upright
	if to_eye.length() < 0.05:
		to_eye = Vector3(0, 0, 1)
	var b := Basis.looking_at(-to_eye.normalized(), Vector3.UP)
	return Transform3D(b, pos)
