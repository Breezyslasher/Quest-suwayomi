class_name Book
extends Node3D
## One series as a physical book. Closed it's a solid volume: cover on the
## front, title on the spine, description on the back. Opened it becomes an
## OpenBook you read in your hand.
##
## Local frame (closed): +Z = front cover, +X = spine (manga bind on the
## right), +Y = up. On a shelf the spine faces the room.

enum State { SHELVED, HELD, FLOATING, RETURNING, DROPPED }

const BOOK_LAYER := 2
## Paper and board, kg per cubic metre: a slim volume weighs about 300 g.
const DENSITY := 600.0
## Let go of a book this close to its slot and it slides back in.
const SHELVE_DISTANCE := 0.22
const WIDTH := 0.128
const HEIGHT := 0.182
const SPINE_SHADER := preload("res://shaders/spine.gdshader")
const PAGE_EDGE_SHADER := preload("res://shaders/page_edge.gdshader")
const SANS_FONT := preload("res://assets/fonts/Oswald.ttf")
const SERIF_FONT := preload("res://assets/fonts/NotoSerifDisplay.ttf")

## Title area of each spine style, as fractions of the spine: across the
## width (x0, x1) and down the height (y0, y1, from the top).
const TITLE_AREA := {
	"edge_wrap": [0.15, 0.85, 0.07, 0.79],
	"blurred_art": [0.1, 0.9, 0.08, 0.82],
}

static var _fonts := {}
static var _page_edge: ShaderMaterial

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
## Plain colour for the boards' edges.
var _spine_mat: StandardMaterial3D
## The spine face, drawn from the cover texture (see spine.gdshader).
var _spine_face_mat: ShaderMaterial
var _back_mat: StandardMaterial3D
var _spine_label: Label3D
## Volume number at the foot of a Blurred Art spine.
var _volume_label: Label3D
var _volume := 0.0
var _style := ""
var _badge: Node3D
var _badge_label: Label3D
var _ribbon: MeshInstance3D
var _back_built := false
var _hover := false
var _hover_amount := 0.0
var _move: Tween
var _scale := 1.0
var _open_body: StaticBody3D
## Which of the cover sides show on the shelf (a book at the end of a row
## shows one; books in the middle show only their spine).
var _ends := {"front": true, "back": true}
var _front_parts: Array[Node3D] = []
var _back_parts: Array[Node3D] = []
var _full_detail := true
## A dropped book is a real physics body; the book follows it.
var _rigid: RigidBody3D
var _prev_hand := Transform3D()
var _has_prev_hand := false
var _hand_velocity := Vector3.ZERO
var _hand_spin := Vector3.ZERO
## 0 -> 1 as a taken book travels into the hand; at 1 it's locked to it.
var _attach := 0.0


static func thickness_for(chapter_count: int) -> float:
	# Thick enough that even a short series has a readable spine title.
	return clampf(0.022 + chapter_count * 0.0008, 0.024, 0.065)


func setup(m: Dictionary, shelf_transform: Transform3D, ends: Dictionary = {}) -> void:
	manga = m
	if not ends.is_empty():
		_ends = ends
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
	Mats.box(_closed, Vector3(WIDTH - 0.006, HEIGHT - 0.008, t - 0.003), Vector3(-0.003, 0, 0), _page_edge_material())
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
	# Covers are thin boards so the book reads as solid from every side. (The
	# spine face covers the spine side, so it needs no board of its own.)
	_front_parts.append(Mats.box(_closed, Vector3(WIDTH, HEIGHT, 0.0015), Vector3(0, 0, t / 2.0 - 0.00075), _spine_mat))
	_back_parts.append(Mats.box(_closed, Vector3(WIDTH, HEIGHT, 0.0015), Vector3(0, 0, -t / 2.0 + 0.00075), _spine_mat))
	var front := _quad(_closed, Vector2(WIDTH, HEIGHT), Vector3(0, 0, t / 2.0 + 0.0002), _cover_mat)
	front.name = "Cover"
	_front_parts.append(front)
	var back := _quad(_closed, Vector2(WIDTH, HEIGHT), Vector3(0, 0, -t / 2.0 - 0.0002), _back_mat)
	back.rotation.y = PI
	back.name = "Back"
	_back_parts.append(back)
	_spine_face_mat = ShaderMaterial.new()
	_spine_face_mat.shader = SPINE_SHADER
	_spine_face_mat.set_shader_parameter("spine_ratio", t / WIDTH)
	var spine := _quad(_closed, Vector2(t, HEIGHT), Vector3(WIDTH / 2.0 + 0.0002, 0, 0), _spine_face_mat)
	spine.rotation.y = PI / 2.0
	spine.name = "Spine"
	_spine_label = _spine_text(spine)
	_spine_label.rotation.z = -PI / 2.0
	_volume_label = _spine_text(spine)
	_volume_label.position = Vector3(0, HEIGHT * (0.5 - 0.91), 0.0004)
	_apply_spine_style()
	_build_badge()
	Settings.changed.connect(func() -> void:
		if Settings.spine_style != _style:
			_apply_spine_style())

	_body = Mats.collider(_closed, Vector3(WIDTH, HEIGHT, t), Vector3.ZERO, BOOK_LAYER)
	_body.set_meta("book", self)

	# The reader (OpenBook) is only built when the book is first opened.
	_set_full_detail(false)
	_apply_colors()
	_load_cover()


## On the shelf a book's covers are pressed against its neighbours, so only
## the spine (and the outside cover at a row end) is drawn: a third of the
## draw calls. Off the shelf every side shows.
func _set_full_detail(on: bool) -> void:
	if on == _full_detail:
		return
	_full_detail = on
	for n in _front_parts:
		n.visible = on or bool(_ends.get("front", true))
	for n in _back_parts:
		n.visible = on or bool(_ends.get("back", true))


## Shared by every book: the page lines are drawn in the block's own
## coordinates, so the same material shows each book's own page count.
static func _page_edge_material() -> ShaderMaterial:
	if _page_edge == null:
		_page_edge = ShaderMaterial.new()
		_page_edge.shader = PAGE_EDGE_SHADER
		# The block is offset 3 mm from the book's centre; its spine side is here.
		_page_edge.set_shader_parameter("spine_x", (WIDTH - 0.006) / 2.0)
	return _page_edge


## Weight in kg, from the book's size.
func mass() -> float:
	return WIDTH * HEIGHT * thickness * DENSITY


func _spine_text(spine: Node3D) -> Label3D:
	var l := Label3D.new()
	l.shaded = false
	l.double_sided = false
	l.font_size = 64
	l.outline_size = 0
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position.z = 0.0004
	spine.add_child(l)
	return l


## Bold condensed sans (Edge Wrap) or bold condensed serif (Blurred Art).
static func spine_font(style: String) -> Font:
	if not _fonts.has(style):
		var f := FontVariation.new()
		var serif := style == "blurred_art"
		f.base_font = SERIF_FONT if serif else SANS_FONT
		var axes := {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}
		if serif:
			axes[TextServerManager.get_primary_interface().name_to_tag("wdth")] = 62.5
		f.variation_opentype = axes
		_fonts[style] = f
	return _fonts[style]


func _quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Mats.quad_mesh(size)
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
		_set_spine_texture(c.texture)
	_apply_colors()
	_load_volume_cover()


## Swap in the cover of the volume you're up to, from MangaDex (when the
## series is tracked in Suwayomi and MangaDex has it).
func _load_volume_cover() -> void:
	var info := await VolumeCovers.cover_info(manga)
	var url := str(info.get("url", ""))
	if url.is_empty() or not is_inside_tree():
		return
	var c := await ImageCache.cover(url)
	if c.texture == null or not is_inside_tree():
		return
	_volume = float(info.get("volume", 0.0))
	show_cover(c.texture, c.colors)


## Use this cover for the front and the spine.
func show_cover(texture: Texture2D, colors: Dictionary) -> void:
	_colors = colors
	_cover_mat.albedo_texture = texture
	_cover_mat.albedo_color = Color.WHITE
	_set_spine_texture(texture)
	_apply_colors()
	_update_volume_label()


## The spine is drawn from the same texture as the front: no extra images.
func _set_spine_texture(texture: Texture2D) -> void:
	_spine_face_mat.set_shader_parameter("cover_tex", texture)
	_spine_face_mat.set_shader_parameter("has_cover", texture != null)


func _apply_colors() -> void:
	_spine_mat.albedo_color = _colors.spine
	_back_mat.albedo_color = _colors.back
	_spine_face_mat.set_shader_parameter("base_color", _colors.spine)


## Switch this spine to the style in Settings (live, no reload).
func _apply_spine_style() -> void:
	_style = Settings.spine_style if TITLE_AREA.has(Settings.spine_style) else "edge_wrap"
	var blurred := _style == "blurred_art"
	_spine_face_mat.set_shader_parameter("style", 1 if blurred else 0)
	_spine_label.font = spine_font(_style)
	_spine_label.modulate = Color(1, 1, 1, 1.0 if blurred else 0.92)
	_volume_label.font = spine_font("edge_wrap")
	_fit_spine_title()
	_update_volume_label()


## Blurred Art shows the volume number under the lower rule.
func _update_volume_label() -> void:
	var show := _style == "blurred_art" and _volume >= 1.0
	_volume_label.visible = show
	if not show:
		return
	var text := str(int(_volume)) if is_equal_approx(_volume, roundf(_volume)) else str(_volume)
	var fs := _volume_label.font_size
	var size := _volume_label.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	# Fits the space under the lower rule (84%-98%) and across the spine.
	var px := minf(HEIGHT * 0.09 / size.y, thickness * 0.7 / maxf(1.0, size.x))
	_volume_label.pixel_size = minf(px, 0.016 / fs * 1.4)
	_volume_label.text = text


## Title along the spine, uppercase, inside the style's title area. Letters
## are as big as the spine allows; a long title on a thick spine wraps onto
## two lines, and only what still doesn't fit gets an ellipsis.
const SPINE_LETTER_MAX := 0.022
const SPINE_LETTER_MIN := 0.010


func _fit_spine_title() -> void:
	var full := str(manga.get("title", "")).to_upper()
	var area: Array = TITLE_AREA[_style]
	var font := _spine_label.font
	var fs := _spine_label.font_size
	# Room along the spine, and across it, with a little padding.
	var max_len := HEIGHT * (float(area[3]) - float(area[2])) - 0.006
	var cross := thickness * (float(area[1]) - float(area[0]))
	_spine_label.position.y = HEIGHT * (0.5 - (float(area[2]) + float(area[3])) / 2.0)
	_spine_label.position.x = thickness * ((float(area[0]) + float(area[1])) / 2.0 - 0.5)
	var width := func(t: String) -> float: return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	# Capitals only, so the line can use the ascent alone (no descenders).
	var line_h := font.get_ascent(fs) * 1.05

	# One line: as big as the thickness allows, shrunk to fit the length.
	var tall1 := minf(cross / line_h, SPINE_LETTER_MAX / fs)
	var px1 := minf(tall1, max_len / maxf(1.0, width.call(full)))
	var best_text := full
	var best_px := px1
	var fits1 := px1 * fs >= SPINE_LETTER_MIN

	# Two lines on thick spines, split at the space nearest the middle.
	if thickness >= 0.034 and full.contains(" ") and (not fits1 or px1 < tall1 * 0.8):
		var words := full.split(" ")
		var best_split := ""
		var best_w := INF
		for i in range(1, words.size()):
			var l1 := " ".join(words.slice(0, i))
			var l2 := " ".join(words.slice(i))
			var w := maxf(width.call(l1), width.call(l2))
			if w < best_w:
				best_w = w
				best_split = l1 + "\n" + l2
		var tall2 := minf(cross / (line_h * 2.0), SPINE_LETTER_MAX / fs)
		var px2 := minf(tall2, max_len / maxf(1.0, best_w))
		if px2 > best_px or (not fits1 and px2 * fs >= SPINE_LETTER_MIN):
			best_text = best_split
			best_px = px2

	# Still too small: keep letters readable and cut the title short.
	if best_px * fs < SPINE_LETTER_MIN:
		best_px = SPINE_LETTER_MIN / fs
		var lines := best_text.split("\n")
		var last := lines[lines.size() - 1]
		while last.length() > 3 and width.call(last + "…") * best_px > max_len:
			last = last.left(last.length() - 1)
		lines[lines.size() - 1] = last.strip_edges() + "…"
		best_text = "\n".join(lines)
	_spine_label.pixel_size = best_px
	# Pull two lines together: capitals don't need room for descenders.
	_spine_label.line_spacing = line_h - font.get_height(fs)
	_spine_label.text = best_text


## The unread count is a tab sticking up out of the top of the book, by the
## spine, so it never covers the spine's title or rules.
func _build_badge() -> void:
	_badge = Node3D.new()
	_badge.position = Vector3(WIDTH / 2.0 - 0.0005, HEIGHT / 2.0 + 0.008, 0)
	_badge.rotation.y = PI / 2.0
	_closed.add_child(_badge)
	var tab := _quad(_badge, Vector2(thickness * 0.8, 0.016), Vector3.ZERO, Mats.glow(Color(1.0, 0.55, 0.15), 1.2))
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


## Unread tab above the spine; ribbon when a series is partway read.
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
	_fit_description(back, clean_description(str(manga.get("description", ""))), text_color)
	var chapters := Mats.label(back, "%d chapters  ·  %d unread" % [int(manga.get("chapter_count", 0)), int(manga.get("unread", 0))], 0.00014, text_color.darkened(0.2), Vector3(0, -HEIGHT / 2.0 + 0.012, 0), 40)
	chapters.name = "Counts"


## The blurb, fitted between the byline and the chapter count: as large as
## it can be, shrinking for long blurbs, and cut short only as a last resort.
func _fit_description(back: Node3D, text: String, color: Color) -> void:
	if text.is_empty():
		text = "No description."
	var fs := 40
	var font := ThemeDB.fallback_font
	var top := HEIGHT / 2.0 - 0.07
	var room := top - (-HEIGHT / 2.0 + 0.022)  # down to just above the counts
	var w := WIDTH * 0.86
	var px := 0.000125
	while px > 0.00008 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w / px, fs).y * px > room:
		px *= 0.94
	while text.length() > 40 and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w / px, fs).y * px > room:
		text = text.left(int(text.length() * 0.9)).strip_edges() + "…"
	# Label3D puts the left edge of left-aligned text at its origin, so start
	# at the left margin, not the middle.
	var desc := Mats.label(back, text, px, color, Vector3(-w / 2.0, top, 0), fs)
	desc.name = "Description"
	desc.width = w / px
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


## Descriptions copied from sources often carry markdown, link lists and
## credits after a "---". Keep the story blurb as plain text.
static func clean_description(raw: String) -> String:
	var text := raw.replace("\r", "")
	for cut in ["\n---", "\n___", "\n***", "**Links", "Links:"]:
		var i := text.find(cut)
		if i > 0:
			text = text.left(i)
	var re := RegEx.create_from_string("\\[([^\\]]*)\\]\\([^)]*\\)")
	text = re.sub(text, "$1", true)
	re = RegEx.create_from_string("https?://\\S+")
	text = re.sub(text, "", true)
	for mark in ["**", "__", "##", "#"]:
		text = text.replace(mark, "")
	re = RegEx.create_from_string("\\n\\s*\\n+")
	text = re.sub(text, "\n", true)
	return text.strip_edges()


# ---------------------------------------------------------------- interaction

func set_hovered(on: bool) -> void:
	_hover = on
	if on:
		_set_full_detail(true)


func grab(hand: Node3D, head_node: Node3D) -> void:
	holder = hand
	head = head_node
	state = State.HELD
	_hover = false
	_has_prev_hand = false
	_hand_velocity = Vector3.ZERO
	_hand_spin = Vector3.ZERO
	_attach = 0.0
	if _move != null:
		_move.kill()
	_end_physics()
	_set_full_detail(true)
	_build_back()
	_body.collision_layer = 0 if is_open else BOOK_LAYER


func open() -> void:
	if is_open:
		return
	is_open = true
	if _open == null:
		_open = OpenBook.new()
		_open.name = "Open"
		add_child(_open)
		_open.build(WIDTH, HEIGHT, _colors.spine)
		_open.chapter_read.connect(_on_chapter_read)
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
	if _rigid != null and is_instance_valid(_rigid):
		out.append(_rigid.get_rid())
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


## Let go of a closed book: it falls, tumbles and stays where it lands,
## carried on by the hand's swing. Near its own slot it goes back on the
## shelf instead.
func drop() -> void:
	holder = null
	if global_position.distance_to(home.origin) < SHELVE_DISTANCE:
		return_to_shelf()
		return
	state = State.DROPPED
	_rigid = RigidBody3D.new()
	_rigid.name = name + "_Physics"
	_rigid.mass = mass()
	_rigid.collision_layer = BOOK_LAYER
	_rigid.collision_mask = 1 | BOOK_LAYER
	_rigid.continuous_cd = true
	_rigid.set_meta("book", self)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.05
	_rigid.physics_material_override = pm
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH, HEIGHT, thickness)
	shape.shape = box
	_rigid.add_child(shape)
	get_parent().add_child(_rigid)
	_rigid.global_transform = global_transform
	_rigid.linear_velocity = _hand_velocity.limit_length(8.0)
	_rigid.angular_velocity = _hand_spin.limit_length(20.0)
	_body.collision_layer = 0
	add_to_group("loose_books")


func _end_physics() -> void:
	if _rigid != null and is_instance_valid(_rigid):
		_rigid.queue_free()
	_rigid = null
	if is_in_group("loose_books"):
		remove_from_group("loose_books")
	if not is_open:
		_body.collision_layer = BOOK_LAYER


## Back to its spot on the shelf, closing first.
func return_to_shelf() -> void:
	close()
	_end_physics()
	holder = null
	state = State.RETURNING
	if _move != null:
		_move.kill()
	_move = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_move.tween_property(self, "global_transform", home, 0.45)
	_move.tween_callback(func() -> void:
		state = State.SHELVED
		if not _hover:
			_set_full_detail(false))


func _process(delta: float) -> void:
	match state:
		State.SHELVED:
			var target := 1.0 if _hover else 0.0
			if not is_equal_approx(_hover_amount, target):
				_hover_amount = move_toward(_hover_amount, target, delta * 6.0)
				# Slide out towards the room (the spine side), like a finger tipping it.
				global_transform = home.translated_local(Vector3(_hover_amount * 0.035, 0, 0))
				if _hover_amount == 0.0 and not _hover:
					_set_full_detail(false)
		State.HELD:
			if holder == null or not is_instance_valid(holder):
				return
			_track_hand(delta)
			var target := _held_transform()
			if is_open:
				global_transform = global_transform.interpolate_with(target, clampf(delta * 16.0, 0.0, 1.0))
			elif _attach < 1.0:
				# A quick move into the hand (about a fifth of a second)...
				_attach = minf(1.0, _attach + delta * 5.0)
				global_transform = global_transform.interpolate_with(target, _attach)
			else:
				# ...then it's in your grip: it moves exactly with the hand.
				global_transform = target
		State.DROPPED:
			if _rigid == null or not is_instance_valid(_rigid):
				return
			if not _rigid.sleeping:
				global_transform = _rigid.global_transform
			if _rigid.global_position.y < -3.0:
				return_to_shelf()  # fell out of the world


## How a closed book sits in a hand (OpenXR grip pose): fingers round the
## open edge (the page side), so the spine and its title face out where you
## can read them. The top of the book points forward in both hands (so the
## title reads the right way up); hands are mirror images and a book isn't,
## so the left hand shows the front cover on top and the right hand the
## back. The grip's +X points out of the left palm and into the right.
static func palm_hold(left: bool) -> Transform3D:
	var bx := Vector3(1, 0, 0) if left else Vector3(-1, 0, 0)  # spine side, away from the palm
	var by := Vector3(0, 0, -1)  # top of the book: forward, out of the fist
	var bz := bx.cross(by)
	# Page edge 1.2 cm inside the fist; the rest of the book out of the palm.
	return Transform3D(Basis(bx, by, bz), bx * (WIDTH / 2.0 - 0.012))


## The hand's speed and spin, smoothed, so a dropped book carries on moving.
func _track_hand(delta: float) -> void:
	var hand := holder.global_transform
	if _has_prev_hand and delta > 0.0:
		var v := (hand.origin - _prev_hand.origin) / delta
		_hand_velocity = _hand_velocity.lerp(v, 0.5)
		var q := (hand.basis.orthonormalized() * _prev_hand.basis.orthonormalized().inverse()).get_rotation_quaternion()
		var w := Vector3.ZERO
		if q.get_angle() > 0.0001:
			w = q.get_axis() * q.get_angle() / delta
		_hand_spin = _hand_spin.lerp(w, 0.5)
	_prev_hand = hand
	_has_prev_hand = true


## Closed: stands in front of the hand, cover towards you, so turning your
## wrist shows the spine and back. Open: held up in front of you, facing you.
func _held_transform() -> Transform3D:
	var hand := holder.global_transform
	if not is_open:
		if holder is XRController3D:
			return hand * palm_hold(str((holder as XRController3D).tracker).begins_with("left"))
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
