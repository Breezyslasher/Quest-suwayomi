class_name OpenBook
extends Node3D
## The open book: two page halves either side of the spine, a page that flips
## over when you turn, and the reading logic behind it (chapters, spreads,
## progress). Built at the book's real size; the parent scales it up to a
## comfortable reading size.
##
## Local frame: +Z faces the reader, spine along the Y axis at x = 0.

signal chapter_read(chapter_id: int)

const FLIP_TIME := 0.32
## Open halves angle toward the reader slightly, like a real book.
const OPEN_TILT_DEG := 4.0
const LAST := -1
## The covers sit just behind the boards.
const COVER_Z := -0.0052
const SPINE_STEPS := 24

var page_w := 0.13
var page_h := 0.19
var board_color := Color(0.2, 0.2, 0.25)
var manga: Dictionary = {}
## A bookstore sample: the first chapter only, and nothing is saved.
var sample := false

var chapters: Array = []
var ch_idx := 0
var page_urls: Array = []
var aspects := {}
var spread: Array = []
var _gen := 0
var _busy := false
var _started := false
var _saved_page := -1

# Visuals
var _halves := {}  # "left"/"right" -> {"root": Node3D, "page": MeshInstance3D, "mat": StandardMaterial3D}
var _full: MeshInstance3D
var _full_mat: StandardMaterial3D
var _flip: Node3D
var _flip_front: MeshInstance3D
var _flip_back: MeshInstance3D
var _header: Label3D
var _counter: Label3D
var _status: Label3D
var _unfold: Tween
var _spine: MeshInstance3D
var _spine_w := 0.025
var _spine_d := 0.008
var _spine_angles := Vector2.ZERO
var _spine_mat: Material
var _edge_mat: StandardMaterial3D


func build(width: float, height: float, color: Color) -> void:
	page_w = width
	page_h = height
	board_color = color
	for side in ["left", "right"]:
		var root := Node3D.new()
		root.name = side.capitalize()
		add_child(root)
		var sign := -1.0 if side == "left" else 1.0
		Mats.box(root, Vector3(page_w, page_h, 0.004), Vector3(sign * page_w / 2.0, 0, -0.003), Mats.lit(board_color, 0.6))
		Mats.box(root, Vector3(page_w - 0.004, page_h - 0.006, 0.006), Vector3(sign * (page_w / 2.0 - 0.002), 0, 0.001), Mats.lit(Color(0.93, 0.91, 0.86), 0.9))
		var mat := _page_material()
		var page := _quad(root, Vector2(page_w * 0.96, page_h * 0.96), Vector3(sign * page_w / 2.0, 0, 0.0045), mat)
		_halves[side] = {"root": root, "page": page, "mat": mat}
	_full_mat = _page_material()
	_full = _quad(self, Vector2(page_w * 2.0, page_h), Vector3(0, 0, 0.005), _full_mat)
	_full.visible = false
	_flip = Node3D.new()
	_flip.name = "Flip"
	_flip.position = Vector3(0, 0, 0.006)
	add_child(_flip)
	_flip_front = _quad(_flip, Vector2(page_w * 0.96, page_h * 0.96), Vector3(-page_w / 2.0, 0, 0.0004), _page_material())
	_flip_back = _quad(_flip, Vector2(page_w * 0.96, page_h * 0.96), Vector3(-page_w / 2.0, 0, -0.0004), _page_material())
	_flip_back.rotation.y = PI
	Mats.box(_flip, Vector3(page_w * 0.96, page_h * 0.96, 0.0006), Vector3(-page_w / 2.0, 0, 0), Mats.lit(Color(0.93, 0.91, 0.86), 0.9))
	_flip.visible = false
	_header = Mats.label(self, "", 0.00022, Color(0.97, 0.93, 0.84), Vector3(0, page_h / 2.0 + 0.012, 0.004), 40)
	_header.outline_size = 8
	_header.outline_modulate = Color(0, 0, 0, 0.8)
	_counter = Mats.label(self, "", 0.0002, Color(0.85, 0.85, 0.85), Vector3(0, -page_h / 2.0 - 0.01, 0.004), 40)
	_counter.outline_size = 8
	_counter.outline_modulate = Color(0, 0, 0, 0.8)
	_status = Mats.label(self, "", 0.00022, Color(0.25, 0.25, 0.3), Vector3(0, 0, 0.0075), 40)
	_status.width = page_w * 1.6 / 0.00022
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	visible = false


## The outside of the open book, seen from behind: the front cover on the
## right half (manga open from the right), the back cover on the left, and
## the spine between them with its title. The spine is a rounded band that
## joins the two covers' inner edges and bends with them as the book opens.
func dress(front: Material, back: Material, spine: Material, title: Label3D, volume: Label3D, thickness: float) -> void:
	var f := _quad(_halves.right.root, Vector2(page_w, page_h), Vector3(page_w / 2.0, 0, COVER_Z), front)
	f.rotation.y = PI
	f.name = "FrontCover"
	var b := _quad(_halves.left.root, Vector2(page_w, page_h), Vector3(-page_w / 2.0, 0, COVER_Z), back)
	b.rotation.y = PI
	b.name = "BackCover"
	_spine_w = thickness
	_spine_d = spine_depth(thickness)
	_spine = MeshInstance3D.new()
	_spine.name = "Spine"
	_spine_mat = spine
	_edge_mat = Mats.lit(Color(0.93, 0.91, 0.86), 0.9).duplicate() as StandardMaterial3D
	_edge_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	add_child(_spine)
	# The title sits on the flat back of the spine.
	var face := Node3D.new()
	face.name = "SpineFace"
	face.position = Vector3(0, 0, COVER_Z - _spine_d - 0.0004)
	face.rotation.y = PI
	add_child(face)
	for l in [title, volume]:
		if l != null:
			var copy := (l as Label3D).duplicate() as Label3D
			face.add_child(copy)
	_shape_spine()


## How far the spine stands out behind the covers.
static func spine_depth(thickness: float) -> float:
	return clampf(thickness * 0.3, 0.006, 0.016)


## A point on the spine's cross-section, a = -1 (left cover) to 1 (right
## cover): a rounded box (superellipse) with straight sides that meet the
## covers square on, and a flat back for the title.
static func spine_point(a: float, width: float, depth: float) -> Vector2:
	var phi := a * PI / 2.0
	var x := width / 2.0 * signf(sin(phi)) * sqrt(absf(sin(phi)))
	var z := COVER_Z - depth * sqrt(absf(cos(phi)))
	return Vector2(x, z)


## Rebuild the spine to follow the halves: each cross-section point turns
## with the half it is nearer to, so its ends stay on the covers' edges.
func _shape_spine() -> void:
	var al := _halves.left.root.rotation.y as float
	var ar := _halves.right.root.rotation.y as float
	_spine_angles = Vector2(al, ar)
	var pts: Array[Vector3] = []
	var us: Array[float] = []
	for i in SPINE_STEPS + 1:
		var a := -1.0 + 2.0 * i / SPINE_STEPS
		var p := spine_point(a, _spine_w, _spine_d)
		var w := smoothstep(-1.0, 1.0, a)
		pts.append(Vector3(p.x, 0, p.y).rotated(Vector3.UP, lerpf(al, ar, w)))
		# Seen from behind the left cover is on the viewer's right.
		us.append(1.0 - (p.x / _spine_w + 0.5))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := page_h / 2.0
	for i in SPINE_STEPS:
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var n0 := _spine_normal(pts, i)
		var n1 := _spine_normal(pts, i + 1)
		var quad := [
			[p0 + Vector3(0, top, 0), n0, Vector2(us[i], 0)],
			[p0 - Vector3(0, top, 0), n0, Vector2(us[i], 1)],
			[p1 - Vector3(0, top, 0), n1, Vector2(us[i + 1], 1)],
			[p1 + Vector3(0, top, 0), n1, Vector2(us[i + 1], 0)],
		]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(quad[k][1])
			st.set_uv(quad[k][2])
			st.add_vertex(quad[k][0])
	var mesh := st.commit()
	# Page edges fill the spine at the top and bottom, a little inside the
	# covers, so it isn't a hollow shell from above.
	var cap := SurfaceTool.new()
	cap.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (pts[0] + pts[pts.size() - 1]) / 2.0
	for y: float in [top - 0.003, -top + 0.003]:
		var up := Vector3(0, signf(y), 0)
		for i in SPINE_STEPS:
			for p: Vector3 in [mid, pts[i], pts[i + 1]]:
				cap.set_normal(up)
				cap.add_vertex(p + Vector3(0, y, 0))
	cap.commit(mesh)
	_spine.mesh = mesh
	_spine.set_surface_override_material(0, _spine_mat)
	_spine.set_surface_override_material(1, _edge_mat)


static func _spine_normal(pts: Array[Vector3], i: int) -> Vector3:
	var t := pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
	return Vector3.UP.cross(t).normalized()


func _process(_delta: float) -> void:
	if _spine == null or not visible:
		return
	var now := Vector2(_halves.left.root.rotation.y, _halves.right.root.rotation.y)
	if not now.is_equal_approx(_spine_angles):
		_shape_spine()


func _page_material() -> StandardMaterial3D:
	var m := Mats.flat(Color(Settings.page_brightness, Settings.page_brightness, Settings.page_brightness))
	m.cull_mode = BaseMaterial3D.CULL_BACK
	return m


func _quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Open: unfold the halves and start (or resume) reading.
func open(m: Dictionary) -> void:
	manga = m
	visible = true
	_halves.left.root.rotation.y = PI / 2.0
	_halves.right.root.rotation.y = -PI / 2.0
	if _unfold != null:
		_unfold.kill()
	_unfold = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_unfold.tween_property(_halves.left.root, "rotation:y", deg_to_rad(OPEN_TILT_DEG), 0.45)
	_unfold.tween_property(_halves.right.root, "rotation:y", deg_to_rad(-OPEN_TILT_DEG), 0.45)
	if not _started:
		_started = true
		_begin()


func close() -> void:
	visible = false
	_flip.visible = false


func _begin() -> void:
	_set_status("Opening...")
	var res := await Api.fetch_chapters(int(manga.id))
	if not res.error.is_empty():
		_set_status("Couldn't load chapters: " + res.error)
		_started = false
		return
	chapters = res.chapters
	if chapters.is_empty():
		# New to the server (just bought, or a store sample): have it ask the
		# source for the chapter list.
		_set_status("Fetching the chapter list...")
		var err := await Api.fetch_source_chapters(int(manga.id))
		if err.is_empty():
			res = await Api.fetch_chapters(int(manga.id))
			chapters = res.chapters
		if chapters.is_empty():
			_set_status("No chapters found%s" % (": " + err if not err.is_empty() else "."))
			_started = false
			return
	if sample:
		await _load_chapter(0, 0)
		return
	var start := Api.reading_start(chapters)
	await _load_chapter(start.chapter, start.page)


func _load_chapter(idx: int, page: int) -> void:
	_gen += 1
	var gen := _gen
	ch_idx = idx
	page_urls = []
	aspects = {}
	spread = []
	_saved_page = -1
	_update_labels()
	_set_status("Loading %s..." % chapter_title(chapters[idx]))
	var res := await Api.fetch_page_urls(int(chapters[idx].id))
	if gen != _gen:
		return
	if not res.error.is_empty() or res.pages.is_empty():
		_set_status("Couldn't load this chapter: %s" % (res.error if not res.error.is_empty() else "no pages"))
		return
	page_urls = res.pages
	if page == LAST:
		await _show_ending(page_urls.size() - 1, 0)
	else:
		await _show_from(clampi(page, 0, page_urls.size() - 1), 0)


## Page turning. `forward` follows the reading order.
func next_page() -> void:
	if _busy or page_urls.is_empty() or spread.is_empty():
		return
	var last: int = spread.max()
	if last < page_urls.size() - 1:
		await _show_from(last + 1, 1)
	elif sample:
		_set_status("That's the end of the sample. Take it to the register to buy it.")
	elif ch_idx + 1 < chapters.size():
		_mark_read(ch_idx)
		await _load_chapter(ch_idx + 1, 0)
	else:
		_mark_read(ch_idx)
		_set_status("You're up to date: that's the newest chapter.")


func prev_page() -> void:
	if _busy or page_urls.is_empty() or spread.is_empty():
		return
	var first: int = spread.min()
	if first > 0:
		await _show_ending(first - 1, -1)
	elif ch_idx > 0:
		await _load_chapter(ch_idx - 1, LAST)


func _ensure_pages(indices: Array, gen: int) -> bool:
	for i in indices:
		if i < 0 or i >= page_urls.size() or aspects.has(i):
			continue
		var p := await ImageCache.page(page_urls[i])
		if gen != _gen:
			return false
		aspects[i] = p.aspect if p.texture != null else 0.7
	return true


func _show_from(pos: int, dir: int) -> void:
	var gen := _gen
	_busy = true
	if not ImageCache.has_page(page_urls[pos]):
		_set_status("Loading page...")
	if not await _ensure_pages([pos, pos + 1], gen):
		_busy = false
		return
	var s := spread_from(pos, aspects, page_urls.size(), Settings.two_page_spread)
	await _apply(s, dir, gen)


func _show_ending(last: int, dir: int) -> void:
	var gen := _gen
	_busy = true
	if not await _ensure_pages([last - 1, last], gen):
		_busy = false
		return
	var s := spread_ending(last, aspects, Settings.two_page_spread)
	await _apply(s, dir, gen)


## Pages shown together starting at `pos`: two side by side, or one when it
## is a wide double-page image, the next one is, or single-page mode is on.
static func spread_from(pos: int, page_aspects: Dictionary, count: int, two_page: bool) -> Array:
	if not two_page or float(page_aspects.get(pos, 0.7)) > 1.0:
		return [pos]
	if pos + 1 < count and float(page_aspects.get(pos + 1, 0.7)) <= 1.0:
		return [pos, pos + 1]
	return [pos]


## The spread that ends at `last` (for turning backwards).
static func spread_ending(last: int, page_aspects: Dictionary, two_page: bool) -> Array:
	if not two_page or float(page_aspects.get(last, 0.7)) > 1.0:
		return [last]
	if last - 1 >= 0 and float(page_aspects.get(last - 1, 0.7)) <= 1.0:
		return [last - 1, last]
	return [last]


func _apply(new_spread: Array, dir: int, gen: int) -> void:
	var textures: Array = []
	for i in new_spread:
		var p := await ImageCache.page(page_urls[i])
		if gen != _gen:
			_busy = false
			return
		textures.append(p)
	_set_status("" if textures.any(func(p: Dictionary) -> bool: return p.texture != null) else "This page couldn't be shown.")
	var old_spread := spread
	var was_two := old_spread.size() == 2
	var is_two := new_spread.size() == 2
	spread = new_spread
	if dir != 0 and was_two and is_two and not _full.visible:
		await _flip_to(textures, dir)
	else:
		_layout(textures)
	_busy = false
	_update_labels()
	_save_progress()
	_prefetch()


## Which half shows the first page of a spread: right for right-to-left.
func _first_side() -> String:
	return "right" if Settings.right_to_left else "left"


func _second_side() -> String:
	return "left" if Settings.right_to_left else "right"


func _layout(pages: Array) -> void:
	_flip.visible = false
	if pages.size() == 1 and (float(pages[0].aspect) > 1.0 or not Settings.two_page_spread):
		# One image across the whole spread: lay the halves flat under it.
		_set_tilt(0.0)
		_full.visible = true
		_set_page(_full, _full_mat, pages[0], Vector2(page_w * 2.0, page_h))
		for side in _halves:
			_halves[side].page.visible = false
		return
	_full.visible = false
	_set_tilt(OPEN_TILT_DEG)
	_set_page(_halves[_first_side()].page, _halves[_first_side()].mat, pages[0], Vector2(page_w, page_h))
	if pages.size() > 1:
		_set_page(_halves[_second_side()].page, _halves[_second_side()].mat, pages[1], Vector2(page_w, page_h))
	else:
		_halves[_second_side()].page.visible = false


func _set_tilt(deg: float) -> void:
	if _unfold != null and _unfold.is_running():
		if is_equal_approx(deg, OPEN_TILT_DEG):
			return  # the opening animation is already heading there
		_unfold.kill()
	_halves.left.root.rotation.y = deg_to_rad(deg)
	_halves.right.root.rotation.y = deg_to_rad(-deg)


func _set_page(mi: MeshInstance3D, mat: StandardMaterial3D, page: Dictionary, area: Vector2) -> void:
	if page.texture == null:
		mi.visible = false
		return
	mi.visible = true
	mat.albedo_texture = page.texture
	var b := Settings.page_brightness
	mat.albedo_color = Color(b, b, b)
	var aspect: float = page.aspect
	var h := area.y * 0.97
	var w := h * aspect
	if w > area.x * 0.97:
		w = area.x * 0.97
		h = w / aspect
	(mi.mesh as QuadMesh).size = Vector2(w, h)


## Turn the page: the page on the side you're leaving lifts and swings over
## the spine, showing the next page on its back.
func _flip_to(pages: Array, dir: int) -> void:
	# Forward in right-to-left reading moves the left page over to the right.
	var leaving := _second_side() if dir > 0 else _first_side()
	var arriving := _first_side() if dir > 0 else _second_side()
	var leaving_half: Dictionary = _halves[leaving]
	# The halves lie at a slight angle (see open()); the turning page starts
	# and ends flush with them.
	var tilt := deg_to_rad(OPEN_TILT_DEG)
	var from_left := leaving == "left"
	var start := tilt if from_left else PI - tilt
	var end := PI - tilt if from_left else tilt
	# Face showing at the start = the page being turned; face at the end = new page.
	var start_face := _flip_front if from_left else _flip_back
	var end_face := _flip_back if from_left else _flip_front
	_copy_page(leaving_half.page, start_face)
	var new_arriving: Dictionary = pages[0] if dir > 0 else pages[1]
	var new_leaving: Dictionary = pages[1] if dir > 0 else pages[0]
	_set_page(end_face, end_face.material_override, new_arriving, Vector2(page_w, page_h))
	_set_page(leaving_half.page, leaving_half.mat, new_leaving, Vector2(page_w, page_h))
	_flip.rotation.y = start
	_flip.visible = true
	var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(_flip, "rotation:y", end, FLIP_TIME)
	await t.finished
	var arriving_half: Dictionary = _halves[arriving]
	_set_page(arriving_half.page, arriving_half.mat, new_arriving, Vector2(page_w, page_h))
	_flip.visible = false


func _copy_page(from: MeshInstance3D, to: MeshInstance3D) -> void:
	var src: StandardMaterial3D = from.material_override
	var dst: StandardMaterial3D = to.material_override
	dst.albedo_texture = src.albedo_texture
	dst.albedo_color = src.albedo_color
	(to.mesh as QuadMesh).size = (from.mesh as QuadMesh).size
	to.visible = from.visible


func _prefetch() -> void:
	if spread.is_empty():
		return
	var keep: Array = []
	var last: int = spread.max()
	for i in range(int(spread.min()) - 2, last + 5):
		if i >= 0 and i < page_urls.size():
			keep.append(page_urls[i])
	ImageCache.touch(keep)
	for i in range(last + 1, min(last + 5, page_urls.size())):
		ImageCache.page(page_urls[i])


func _save_progress() -> void:
	if sample or spread.is_empty() or chapters.is_empty():
		return
	var last: int = spread.max()
	if last <= _saved_page:
		return
	_saved_page = last
	var c: Dictionary = chapters[ch_idx]
	var done := last >= page_urls.size() - 1
	c.last_page = last
	if done and not c.is_read:
		_mark_read(ch_idx)
	else:
		Api.save_progress(int(c.id), last, bool(c.is_read))


func _mark_read(idx: int) -> void:
	var c: Dictionary = chapters[idx]
	if c.is_read or sample:
		return
	c.is_read = true
	Api.save_progress(int(c.id), max(0, page_urls.size() - 1) if idx == ch_idx else int(c.page_count), true)
	chapter_read.emit(int(c.id))


static func chapter_title(c: Dictionary) -> String:
	var name: String = c.name
	if not name.is_empty():
		return name
	if float(c.number) >= 0.0:
		return "Chapter %s" % str(c.number).trim_suffix(".0")
	return "Chapter"


func _update_labels() -> void:
	if chapters.is_empty():
		_header.text = str(manga.get("title", ""))
		_counter.text = ""
		return
	_header.text = "%s%s  ·  %s" % ["Sample: " if sample else "", manga.get("title", ""), chapter_title(chapters[ch_idx])]
	if spread.is_empty() or page_urls.is_empty():
		_counter.text = ""
	elif spread.size() == 1:
		_counter.text = "%d / %d" % [int(spread[0]) + 1, page_urls.size()]
	else:
		_counter.text = "%d-%d / %d" % [int(spread.min()) + 1, int(spread.max()) + 1, page_urls.size()]


func _set_status(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
