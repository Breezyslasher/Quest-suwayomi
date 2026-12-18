class_name OpenBook
extends Node3D
## The open book: two page halves either side of the spine, a page that flips
## over when you turn, and the reading logic behind it (chapters, spreads,
## progress). Built at the book's real size; the parent scales it up to a
## comfortable reading size.
##
## Local frame: +Z faces the reader, spine along the Y axis at x = 0.

signal chapter_read(chapter_id: int)

const FLIP_TIME := 0.42
## How far a turning page curls (radians at its free edge, at the most),
## how much more its top curls than its bottom, and its mesh resolution.
const FLIP_BEND := 1.1
const FLIP_CORNER := 0.3
const FLIP_STEPS := 24
const FLIP_ROWS := 4
## Open halves angle toward the reader slightly, like a real book.
const OPEN_TILT_DEG := 4.0
const LAST := -1
## The page you read lies on this plane; the halves hinge on it.
const HINGE_Z := 0.0045
const PAGE_BLOCK_SHADER := preload("res://shaders/page_block.gdshader")
static var PAGE_EDGE_MAT: StandardMaterial3D = _make_edge_mat()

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
var _flip_sheet: MeshInstance3D
var _flip_faces := {}  # "front"/"back" -> {"mesh", "size" of its picture}
var _header: Label3D
var _counter: Label3D
var _status: Label3D
## How much has been read (see set_read_part).
var read_part := 0.5
## Fewest pages a side keeps (a few sheets and the endpaper).
const MIN_STACK := 0.0015
var _board_mat: StandardMaterial3D
var _block_mat: ShaderMaterial
## While the book is folding open or shut, whoever folds it sets the halves.
var folding := false
## The halves' resting angle for the current spread (flat for a wide page).
var tilt_deg := OPEN_TILT_DEG
var _spine: MeshInstance3D
var _spine_face: Node3D
var _spine_w := 0.025
var _spine_angles := Vector2.ZERO
var _spine_mat: Material
var _edge_mat: StandardMaterial3D
var _front_mat: Material
var _back_mat: Material


static func _make_edge_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.93, 0.91, 0.86)
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func build(width: float, height: float, color: Color, thickness: float = 0.025) -> void:
	page_w = width
	page_h = height
	board_color = color
	_spine_w = thickness
	_board_mat = Mats.lit(board_color, 0.6)
	_block_mat = ShaderMaterial.new()
	_block_mat.shader = PAGE_BLOCK_SHADER
	for side in ["left", "right"]:
		# The half turns about the gutter line on the page surface, so closed
		# the two pages lie face to face.
		var root := Node3D.new()
		root.name = side.capitalize()
		root.position = Vector3(0, 0, HINGE_Z)
		add_child(root)
		var leaf := Node3D.new()
		leaf.name = "Leaf"
		leaf.position = Vector3(0, 0, -HINGE_Z)
		root.add_child(leaf)
		var sign := -1.0 if side == "left" else 1.0
		var mat := _page_material()
		var page := _quad(leaf, Vector2(page_w * 0.96, page_h * 0.96), Vector3(sign * page_w / 2.0, 0, HINGE_Z), mat)
		_halves[side] = {"root": root, "leaf": leaf, "page": page, "mat": mat, "stack": null}
		_build_stack(side)
	_full_mat = _page_material()
	_full = _quad(self, Vector2(page_w * 2.0, page_h), Vector3(0, 0, HINGE_Z + 0.0005), _full_mat)
	_full.visible = false
	_flip = Node3D.new()
	_flip.name = "Flip"
	_flip.position = Vector3(0, 0, 0.006)
	add_child(_flip)
	# The turning page: a paper sheet and the two pictures on it, bent anew
	# each frame of the turn (see _bend_flip).
	_flip_sheet = MeshInstance3D.new()
	_flip_sheet.name = "Sheet"
	_flip_sheet.material_override = PAGE_EDGE_MAT
	_flip.add_child(_flip_sheet)
	for side: String in ["front", "back"]:
		var mi := MeshInstance3D.new()
		mi.name = side.capitalize()
		mi.material_override = _page_material()
		_flip.add_child(mi)
		_flip_faces[side] = {"mesh": mi, "size": Vector2(page_w * 0.96, page_h * 0.96)}
	_flip_front = _flip_faces.front.mesh
	_flip_back = _flip_faces.back.mesh
	_bend_flip(0.0)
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
	set_halves(deg_to_rad(OPEN_TILT_DEG))
	visible = false


## The outside of the open book, seen from behind: the front cover on the
## right half (manga open from the right), the back cover on the left, and
## the spine between them with its title. Like a real book the covers are
## joined to the spine's edges, and the spine bends round as the book
## closes.
func dress(front: Material, back: Material, spine: Material, title: Label3D, volume: Label3D) -> void:
	_front_mat = front
	_back_mat = back
	for side: String in ["left", "right"]:
		_build_stack(side)
	_spine = MeshInstance3D.new()
	_spine.name = "Spine"
	add_child(_spine)
	_spine_mat = spine
	_edge_mat = PAGE_EDGE_MAT
	_spine_face = Node3D.new()
	_spine_face.name = "SpineFace"
	_spine_face.rotation.y = PI
	add_child(_spine_face)
	for l in [title, volume]:
		if l != null:
			var copy := (l as Label3D).duplicate() as Label3D
			_spine_face.add_child(copy)
	_shape_spine()


## How much of the book has been read, 0 to 1. The pages read lie on the
## front cover's side (the right half: manga open from the right) and the
## rest on the back cover's, so the book falls open at your place.
func set_read_part(part: float) -> void:
	part = clampf(part, 0.0, 1.0)
	if absf(part - read_part) < 0.004:
		return
	read_part = part
	for side: String in ["left", "right"]:
		_build_stack(side)
	if _spine != null:
		_shape_spine()


## How deep a half's pages are: its share of the book's thickness (each
## side always keeps a few sheets).
func side_depth(side: String) -> float:
	var share := read_part if side == "right" else 1.0 - read_part
	return MIN_STACK + (_spine_w - 2.0 * MIN_STACK) * share


## The back of a half's pages, where its cover lies.
func side_z(side: String) -> float:
	return HINGE_Z - side_depth(side)


## A half's pages and cover board (and its cover picture, once dressed),
## rebuilt when the reading moves enough pages across.
func _build_stack(side: String) -> void:
	var half: Dictionary = _halves[side]
	if half.stack != null:
		(half.stack as Node).queue_free()
	var stack := Node3D.new()
	stack.name = "Stack"
	(half.leaf as Node3D).add_child(stack)
	half.stack = stack
	var sign := -1.0 if side == "left" else 1.0
	var cz := side_z(side)
	var inner := _spine_w / 2.0  # the covers start where the spine ends
	var board_w := page_w - inner
	Mats.box(stack, Vector3(board_w, page_h, 0.003), Vector3(sign * (inner + board_w / 2.0), 0, cz + 0.0015), _board_mat)
	var block_d := HINGE_Z - 0.0003 - (cz + 0.0003)
	var block_w := page_w - 0.003 - 0.0008  # just off the gutter
	Mats.box(stack, Vector3(block_w, page_h - 0.006, block_d), Vector3(sign * (0.0008 + block_w / 2.0), 0, cz + 0.0003 + block_d / 2.0), _block_mat)
	if _front_mat == null:
		return
	# The covers start at the spine, so the strip of the picture that a real
	# cover wraps round into the hinge is left out (the spine shows it).
	var cut := inner / page_w
	if side == "right":
		_cover_quad(stack, inner, page_w, 1.0 - cut, 0.0, _front_mat, cz).name = "FrontCover"
	else:
		_cover_quad(stack, -inner, -page_w, cut, 1.0, _back_mat, cz).name = "BackCover"


## A cover picture on a half's back, from x0 (at the spine) to x1 (the fore
## edge), facing out behind the book, showing u0..u1 of the picture.
func _cover_quad(leaf: Node3D, x0: float, x1: float, u0: float, u1: float, mat: Material, cz: float) -> MeshInstance3D:
	var z := cz - 0.0002
	var top := page_h / 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Seen from behind, +x is on the viewer's left: list them clockwise.
	var hi := maxf(x0, x1)
	var lo := minf(x0, x1)
	var u_hi := u0 if x0 > x1 else u1
	var u_lo := u1 if x0 > x1 else u0
	var corners := [
		[Vector3(hi, top, z), Vector2(u_hi, 0)], [Vector3(lo, top, z), Vector2(u_lo, 0)], [Vector3(lo, -top, z), Vector2(u_lo, 1)],
		[Vector3(hi, top, z), Vector2(u_hi, 0)], [Vector3(lo, -top, z), Vector2(u_lo, 1)], [Vector3(hi, -top, z), Vector2(u_hi, 1)],
	]
	for c: Array in corners:
		st.set_normal(Vector3(0, 0, -1))
		st.set_uv(c[1])
		st.add_vertex(c[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	leaf.add_child(mi)
	return mi


## Turn the halves: 0 lies flat, PI/2 is shut.
func set_halves(angle: float) -> void:
	_halves.left.root.rotation.y = angle
	_halves.right.root.rotation.y = -angle
	if _spine != null and not Vector2(angle, -angle).is_equal_approx(_spine_angles):
		_shape_spine()


## Where a point on a half (in its own frame) is in the book's frame.
func on_half(side: String, p: Vector3) -> Vector3:
	var root: Node3D = _halves[side].root
	return root.transform * ((_halves[side].leaf as Node3D).transform * p)


## Rebuild the spine to follow the halves. Like a real book's it is joined
## to each cover: from where it leaves the cover it runs on along the cover
## to the gutter corner, then straight across behind the pages to the other.
## Open, the two corners meet and the spine lies flat between the covers;
## shut, the covers reach the corners and the spine is a flat back exactly
## the closed book's width. It always passes outside the pages.
func _shape_spine() -> void:
	var al := _halves.left.root.rotation.y as float
	var ar := _halves.right.root.rotation.y as float
	_spine_angles = Vector2(al, ar)
	var inner := _spine_w / 2.0
	# How far shut, 0 lying open to 1 closed.
	var tilt := deg_to_rad(OPEN_TILT_DEG)
	var shut := clampf(((al - ar) / 2.0 - tilt) / (PI / 2.0 - tilt), 0.0, 1.0)
	# Where the covers end next to the spine: at their edges when open; as it
	# shuts they reach on to the gutter corners (the strip between is cover).
	var attach := inner * (1.0 - shut)
	var zs := {"left": side_z("left") - 0.0002, "right": side_z("right") - 0.0002}
	var p0 := on_half("left", Vector3(-attach, 0, zs.left))
	var c0 := on_half("left", Vector3(0, 0, zs.left))
	var c1 := on_half("right", Vector3(0, 0, zs.right))
	var p3 := on_half("right", Vector3(attach, 0, zs.right))
	# The spine itself is a flat board as wide as the book is thick, as on the
	# shelf. It faces straight out behind the gutter and sits just behind
	# both gutter corners; shut, it is exactly the closed book's spine.
	var out_l := (_halves.left.root as Node3D).basis * Vector3(-1, 0, 0)
	var out_r := (_halves.right.root as Node3D).basis * Vector3(1, 0, 0)
	var d := -(out_l + out_r)
	d.y = 0.0
	d = d.normalized() if d.length() > 0.0001 else Vector3(0, 0, -1)
	var across := d.cross(Vector3.UP).normalized()
	if across.dot(c1 - c0 + p3 - p0) < 0.0:
		across = -across
	var mid := (c0 + c1) / 2.0
	var back := maxf(maxf((c0 - mid).dot(d), (c1 - mid).dot(d)), 0.0)
	var centre := mid + d * back
	var width := side_depth("left") + side_depth("right")
	var q0 := centre - across * width / 2.0
	var q1 := centre + across * width / 2.0
	var top := page_h / 2.0
	var inside := mid - d * 0.02
	var mesh := ArrayMesh.new()
	# Surface 0: the spine board, its picture left (u 1) to right (u 0).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_face_quad(st, q0, q1, top, d, 1.0, 0.0)
	st.commit(mesh)
	# Surface 1: page edges fill the top and bottom, a little inside.
	var outline: Array[Vector3] = [p0, q0, q1, p3, c1, c0]
	var hub := Vector3.ZERO
	for q: Vector3 in outline:
		hub += q / outline.size()
	var cap := SurfaceTool.new()
	cap.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y: float in [top - 0.003, -top + 0.003]:
		var up := Vector3(0, signf(y), 0)
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			if a.distance_to(b) < 0.00001:
				continue
			_tri(cap, [hub + Vector3(0, y, 0), a + Vector3(0, y, 0), b + Vector3(0, y, 0)], up)
	cap.commit(mesh)
	# Surfaces 2 and 3: each cover's strip from its edge on to where it ends,
	# then the joint round to the spine board, showing the part of the cover
	# picture the closed book has next to its spine.
	for side: String in ["left", "right"]:
		var sg := -1.0 if side == "left" else 1.0
		var strip := SurfaceTool.new()
		strip.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sn := (_halves[side].root as Node3D).basis * Vector3(0, 0, -1)
		var ua := _cover_u(side, inner)
		var ub := _cover_u(side, attach)
		var e := on_half(side, Vector3(sg * inner, 0, zs[side]))
		var f := p0 if side == "left" else p3
		_face_quad(strip, e, f, top, sn, ua, ub)
		var g := q0 if side == "left" else q1
		if f.distance_to(g) > 0.00001:
			var n := Vector3.UP.cross(g - f).normalized()
			if n.dot((f + g) / 2.0 - inside) < 0.0:
				n = -n
			_face_quad(strip, f, g, top, n, ub, _cover_u(side, 0.0))
		strip.commit(mesh)
	_spine.mesh = mesh
	_spine.set_surface_override_material(0, _spine_mat)
	_spine.set_surface_override_material(1, _edge_mat)
	_spine.set_surface_override_material(2, _back_mat)
	_spine.set_surface_override_material(3, _front_mat)
	# The title rides on the middle of the board.
	_spine_face.position = centre + d * 0.0004
	_spine_face.basis = Basis.looking_at(-d, Vector3.UP)  # labels face +z


## The cover picture's u a distance x from the spine: front runs 1 at the
## spine to 0 at the fore edge, back 0 to 1.
func _cover_u(side: String, x: float) -> float:
	return (1.0 - x / page_w) if side == "right" else x / page_w


## A full-height quad from a to b facing n, u running ua at a to ub at b.
func _face_quad(st: SurfaceTool, a: Vector3, b: Vector3, top: float, n: Vector3, ua: float, ub: float) -> void:
	var at := a + Vector3(0, top, 0)
	var ab := a - Vector3(0, top, 0)
	var bt := b + Vector3(0, top, 0)
	var bb := b - Vector3(0, top, 0)
	_tri(st, [at, ab, bb], n, [Vector2(ua, 0), Vector2(ua, 1), Vector2(ub, 1)])
	_tri(st, [at, bb, bt], n, [Vector2(ua, 0), Vector2(ub, 1), Vector2(ub, 0)])


## One triangle facing n (Godot's front faces wind clockwise).
func _tri(st: SurfaceTool, v: Array, n: Vector3, uv: Array = []) -> void:
	var order := [0, 1, 2]
	if ((v[1] - v[0]) as Vector3).cross(v[2] - v[0]).dot(n) > 0.0:
		order = [0, 2, 1]
	for i: int in order:
		st.set_normal(n)
		if not uv.is_empty():
			st.set_uv(uv[i])
		st.add_vertex(v[i])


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
	_update_read_part()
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
	tilt_deg = deg
	if not folding:
		set_halves(deg_to_rad(deg))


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
## the spine, showing the next page on its back. It bends like paper: the
## free edge trails behind as it lifts, the lower corner (where you'd take
## it) a little ahead, and it lies flat again as it lands.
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
	var start_face := "front" if from_left else "back"
	var end_face := "back" if from_left else "front"
	_copy_page(leaving_half.page, start_face)
	var new_arriving: Dictionary = pages[0] if dir > 0 else pages[1]
	var new_leaving: Dictionary = pages[1] if dir > 0 else pages[0]
	_set_flip_face(end_face, new_arriving)
	_set_page(leaving_half.page, leaving_half.mat, new_leaving, Vector2(page_w, page_h))
	var turning := signf(end - start)
	_flip.rotation.y = start
	_bend_flip(0.0)
	_flip.visible = true
	var t := create_tween()
	t.tween_method(func(v: float) -> void:
		var eased := 0.5 - 0.5 * cos(PI * v)
		_flip.rotation.y = lerpf(start, end, eased)
		# Most bent just after it lifts, easing out as it comes down.
		_bend_flip(-turning * FLIP_BEND * sin(PI * pow(v, 0.8))), 0.0, 1.0, FLIP_TIME)
	await t.finished
	_bend_flip(0.0)
	var arriving_half: Dictionary = _halves[arriving]
	_set_page(arriving_half.page, arriving_half.mat, new_arriving, Vector2(page_w, page_h))
	_flip.visible = false


func _copy_page(from: MeshInstance3D, face: String) -> void:
	var src: StandardMaterial3D = from.material_override
	var f: Dictionary = _flip_faces[face]
	var dst: StandardMaterial3D = (f.mesh as MeshInstance3D).material_override
	dst.albedo_texture = src.albedo_texture
	dst.albedo_color = src.albedo_color
	f.size = (from.mesh as QuadMesh).size
	(f.mesh as MeshInstance3D).visible = from.visible


func _set_flip_face(face: String, page: Dictionary) -> void:
	var f: Dictionary = _flip_faces[face]
	var mi: MeshInstance3D = f.mesh
	if page.texture == null:
		mi.visible = false
		return
	mi.visible = true
	var mat: StandardMaterial3D = mi.material_override
	mat.albedo_texture = page.texture
	var b := Settings.page_brightness
	mat.albedo_color = Color(b, b, b)
	f.size = page_fit(float(page.aspect), Vector2(page_w, page_h))


## A page picture's size inside `area`, keeping its shape.
static func page_fit(aspect: float, area: Vector2) -> Vector2:
	var h := area.y * 0.97
	var w := h * aspect
	if w > area.x * 0.97:
		w = area.x * 0.97
		h = w / aspect
	return Vector2(w, h)


## Bend the turning page. It lies along -x from the spine (x = 0); `bend` is
## how far (radians) its free edge turns away from where the spine end
## points, positive towards +z. The bend grows towards the free edge, and
## more at the top than the bottom, so the curl runs corner to corner.
func _bend_flip(bend: float) -> void:
	var length := page_w * 0.96
	var half_h := page_h * 0.96 / 2.0
	# Each row's centre line, walked out from the spine in small steps.
	var rows: Array = []
	for j in FLIP_ROWS + 1:
		var y := -half_h + 2.0 * half_h * j / FLIP_ROWS
		var corner := 1.0 + FLIP_CORNER * y / half_h
		var pts := PackedVector3Array([Vector3(0, y, 0)])
		var ns := PackedVector3Array([Vector3(0, 0, 1)])
		var at := Vector3(0, y, 0)
		for i in FLIP_STEPS:
			var s := (i + 0.5) / FLIP_STEPS
			var a := bend * corner * s * s
			var d := Vector3(-cos(a), 0, sin(a))
			at += d * (length / FLIP_STEPS)
			pts.append(at)
			var s1 := float(i + 1) / FLIP_STEPS
			var a1 := bend * corner * s1 * s1
			ns.append(Vector3(sin(a1), 0, cos(a1)))
		rows.append({"pts": pts, "ns": ns, "y": y})
	# The paper, both sides.
	var sheet := SurfaceTool.new()
	sheet.begin(Mesh.PRIMITIVE_TRIANGLES)
	_bent_quad(sheet, rows, 0.0, length, -half_h, half_h, 0.0001, false)
	_bent_quad(sheet, rows, 0.0, length, -half_h, half_h, -0.0001, true)
	_flip_sheet.mesh = sheet.commit()
	# The pictures, centred on the page like the halves' (front faces +z).
	for face: String in ["front", "back"]:
		var size: Vector2 = _flip_faces[face].size
		var mid := page_w / 2.0
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var back := face == "back"
		_bent_quad(st, rows, mid - size.x / 2.0, mid + size.x / 2.0, -size.y / 2.0, size.y / 2.0, -0.0006 if back else 0.0006, back)
		(_flip_faces[face].mesh as MeshInstance3D).mesh = st.commit()


## Part of the bent sheet from s0 to s1 along it (from the spine) and y0 to
## y1 up it, `lift` off its centre (+ on the front), facing front or back.
## Pictures read the right way round from either side.
func _bent_quad(st: SurfaceTool, rows: Array, s0: float, s1: float, y0: float, y1: float, lift: float, back: bool) -> void:
	var length := page_w * 0.96
	var cols := FLIP_STEPS
	var grid: Array = []  # [i][j] -> [pos, normal, uv]
	for i in cols + 1:
		var s := lerpf(s0, s1, float(i) / cols)
		var col: Array = []
		for j in FLIP_ROWS + 1:
			var y := lerpf(y0, y1, float(j) / FLIP_ROWS)
			# Between the rows either side of y, and the steps either side of s.
			var r := clampf((y + page_h * 0.48) / (page_h * 0.96) * FLIP_ROWS, 0.0, FLIP_ROWS)
			var r0 := mini(int(r), FLIP_ROWS - 1)
			var rt := r - r0
			var k := clampf(s / length * FLIP_STEPS, 0.0, FLIP_STEPS)
			var k0 := mini(int(k), FLIP_STEPS - 1)
			var kt := k - k0
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			for rr: int in [r0, r0 + 1]:
				var w := (1.0 - rt) if rr == r0 else rt
				var row: Dictionary = rows[rr]
				p += ((row.pts as PackedVector3Array)[k0].lerp((row.pts as PackedVector3Array)[k0 + 1], kt)) * w
				n += ((row.ns as PackedVector3Array)[k0].lerp((row.ns as PackedVector3Array)[k0 + 1], kt)) * w
			p.y = y
			n = n.normalized()
			var u := float(i) / cols
			# Front: the far edge (s1) is the picture's left; back: its right.
			var uv := Vector2(u if back else 1.0 - u, 1.0 - float(j) / FLIP_ROWS)
			col.append([p + n * lift, n if not back else -n, uv])
		grid.append(col)
	for i in cols:
		for j in FLIP_ROWS:
			var a: Array = grid[i][j]
			var b: Array = grid[i + 1][j]
			var c: Array = grid[i + 1][j + 1]
			var d: Array = grid[i][j + 1]
			# Clockwise as seen from the side it faces.
			var order := [c, d, a, c, a, b] if not back else [c, a, d, c, b, a]
			for v: Array in order:
				st.set_normal(v[1])
				st.set_uv(v[2])
				st.add_vertex(v[0])


## The pages read move across as you read: chapters before this one, and
## how far into this one.
func _update_read_part() -> void:
	if chapters.is_empty() or sample:
		return
	var into := 0.0
	if not page_urls.is_empty() and not spread.is_empty():
		into = float(int(spread.max()) + 1) / page_urls.size()
	set_read_part((ch_idx + into) / chapters.size())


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
