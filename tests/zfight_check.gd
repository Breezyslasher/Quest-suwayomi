extends Node
## Finds surfaces that flicker: two faces in the same plane, facing the same
## way, overlapping (the depth test can't pick one, so they fight). Scans the
## meshes built in code (not imported models) of every library room, season
## and store look.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --headless --xr-mode off --path . res://tests/zfight_check.tscn [-- out.txt]

const EPS := 0.00015  # planes nearer than this fight (a decal 0.2 mm out doesn't)
const MIN_AREA := 0.0004  # overlaps smaller than 2 x 2 cm are ignored

var report: Array[String] = []
var _planes := {}


func _ready() -> void:
	get_tree().create_timer(900.0).timeout.connect(func() -> void:
		push_error("zfight check timed out")
		get_tree().quit(1))
	Settings.use_server("127.0.0.1:4599")
	Settings.volume_covers = false
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await Library.loaded
	await _frames(10)
	var home: HomeRoom = main.home
	for theme: String in ["study", "suburban", "penthouse", "treehouse"]:
		for season: String in ["summer", "winter"]:
			Settings.room_theme = theme
			Settings.season = season
			Settings.save_settings()
			await _frames(20)
			_scan(home, "%s/%s" % [theme, season])
	var store: BookStore = main.store
	store.fetch_page = func(_src: String, _kind: String, page: int, _q: String) -> Dictionary:
		await get_tree().process_frame
		var out: Array = []
		for i in 20:
			out.append({"id": 9000 + page * 20 + i, "title": "Z %d" % i, "thumbnail": "", "description": "", "chapter_count": 0, "categories": [], "in_library": false})
		return {"mangas": out, "has_next": false, "error": ""}
	for look: String in StoreLook.LOOKS:
		Settings.store_look = look
		store.open_source({"id": "5", "name": "Z (EN)", "lang": "en", "latest": true})
		await _frames(10)
		_scan(store, "store/" + look)
	Settings.store_look = "auto"
	Settings.room_theme = "study"
	Settings.season = "auto"
	Settings.save_settings()
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var f := FileAccess.open(args[0], FileAccess.WRITE)
		f.store_string("\n".join(report))
	print("[ZF] %d fights" % report.size())
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## The mesh's path, with what the unnamed nodes on it are.
func _name(mi: Node, root: Node) -> String:
	var parts: Array[String] = []
	var n := mi
	while n != null and n != root:
		var nm := str(n.name)
		if nm.begins_with("@"):
			var sc: Script = n.get_script()
			nm = sc.resource_path.get_file().get_basename() if sc != null else n.get_class()
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				nm += "<%s>" % (n as MeshInstance3D).mesh.get_class()
		parts.push_front(nm)
		n = n.get_parent()
	return "/".join(parts)


## Is this mesh one of an imported model's (they have their own insides)?
func _imported(n: Node, root: Node) -> bool:
	var p := n
	while p != null and p != root:
		if p.scene_file_path != "":
			return true
		p = p.get_parent()
	return false


func _scan(root: Node3D, label: String) -> void:
	# plane key -> [[tri(2D pts), mesh path, normal]]
	var planes := {}
	var count := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree() or mi.mesh == null or _imported(mi, root):
			continue
		if mi.get_parent() is Book or mi.get_parent() is Label3D:
			continue
		var xf := mi.global_transform
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var n_tri := (idx.size() if idx.size() > 0 else verts.size()) / 3
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			var mat := mi.get_active_material(si)
			if mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			for t in n_tri:
				var i0 := t * 3
				var i1 := t * 3 + 1
				var i2 := t * 3 + 2
				if idx.size() > 0:
					i0 = idx[i0]; i1 = idx[i1]; i2 = idx[i2]
				var a: Vector3 = xf * verts[i0]
				var b: Vector3 = xf * verts[i1]
				var c: Vector3 = xf * verts[i2]
				var nrm := (b - a).cross(c - a)
				var area := nrm.length() / 2.0
				if area < 1e-6:
					continue
				nrm = nrm.normalized()
				# Only axis-aligned faces (boxes): most of what's built in code.
				var ax := -1
				for k in 3:
					if absf(absf(nrm[k]) - 1.0) < 1e-4:
						ax = k
				if ax < 0:
					continue
				var d := a[ax]
				var key := "%d%s:%d" % [ax, "+" if nrm[ax] > 0 else "-", int(round(d / EPS))]
				var u := (ax + 1) % 3
				var v := (ax + 2) % 3
				var tri := PackedVector2Array([Vector2(a[u], a[v]), Vector2(b[u], b[v]), Vector2(c[u], c[v])])
				if not planes.has(key):
					planes[key] = []
				# How the face is painted: its texture mapping and colour. Two
				# faces painted alike don't show their fight.
				var paint := [mat, Transform2D(), cols[i0] if cols.size() > 0 else Color.WHITE]
				if uvs.size() > 0:
					var m := Transform2D(tri[1] - tri[0], tri[2] - tri[0], tri[0]).affine_inverse()
					var tuv := Transform2D(uvs[i1] - uvs[i0], uvs[i2] - uvs[i0], uvs[i0])
					paint[1] = tuv * m
				var back_key := "%d%s:%d" % [ax, "-" if nrm[ax] > 0 else "+", int(round(d / EPS))]
				(planes[key] as Array).append([tri, _name(mi, root), d, si, paint, back_key])
				count += 1
	_planes = planes
	var found := 0
	var seen := {}
	for key: String in planes:
		var list: Array = planes[key]
		# Neighbouring keys too (a plane right on a bucket edge).
		var parts := key.split(":")
		var other: Array = planes.get("%s:%d" % [parts[0], int(parts[1]) + 1], [])
		_pairs(list, list, true, label, seen)
		if not other.is_empty():
			_pairs(list, other, false, label, seen)
	found = seen.size()
	print("[ZF] %s: %d faces, %d fights" % [label, count, found])


func _pairs(l1: Array, l2: Array, same: bool, label: String, seen: Dictionary) -> void:
	# Sweep along u by bounding box.
	var all: Array = []
	for e: Array in l1:
		all.append([e, 0])
	if not same:
		for e: Array in l2:
			all.append([e, 1])
	all.sort_custom(func(p: Array, q: Array) -> bool: return _minx(p[0][0]) < _minx(q[0][0]))
	var active: Array = []
	for item: Array in all:
		var tri: PackedVector2Array = item[0][0]
		var mn := _minx(tri)
		var keep: Array = []
		for o: Array in active:
			if _maxx(o[0][0]) > mn + 1e-5:
				keep.append(o)
		active = keep
		for o: Array in active:
			if not same and o[1] == item[1]:
				continue
			if absf(float(o[0][2]) - float(item[0][2])) > EPS:
				continue
			var p1: Array = o[0][4]
			var p2: Array = item[0][4]
			if p1[0] == p2[0] and (p1[2] as Color).is_equal_approx(p2[2]) and _alike(p1[1], p2[1]):
				continue
			var poly := Geometry2D.intersect_polygons(o[0][0], tri)
			var ov := _area(poly)
			if ov > MIN_AREA and not _covered(poly, item[0][5]):
				var k := "%s | %s" % [o[0][1], item[0][1]]
				if o[0][1] > item[0][1]:
					k = "%s | %s" % [item[0][1], o[0][1]]
				var where := _centre(poly)
				var line := "%s  %s  plane %.3f  at (%.2f, %.2f)  %.4f m2" % [label, k, float(item[0][2]), where.x, where.y, ov]
				if not seen.has(k + str(snappedf(float(item[0][2]), 0.01))):
					seen[k + str(snappedf(float(item[0][2]), 0.01))] = true
					report.append(line)
		active.append(item)


static func _alike(a: Transform2D, b: Transform2D) -> bool:
	return a.x.distance_to(b.x) < 1e-3 and a.y.distance_to(b.y) < 1e-3 and a.origin.distance_to(b.origin) < 2e-3


static func _minx(t: PackedVector2Array) -> float:
	return minf(t[0].x, minf(t[1].x, t[2].x))


static func _maxx(t: PackedVector2Array) -> float:
	return maxf(t[0].x, maxf(t[1].x, t[2].x))


## Is the overlap pressed against something facing the other way, in the
## same plane (a base on the floor, a back on the wall)? Then neither face
## can be seen.
func _covered(poly: Array, back_key: String) -> bool:
	var c := _centre(poly)
	var parts := back_key.split(":")
	for k in [0, -1, 1]:
		for e: Array in _planes.get("%s:%d" % [parts[0], int(parts[1]) + k], []):
			if Geometry2D.is_point_in_polygon(c, e[0]):
				return true
	return false


static func _centre(poly: Array) -> Vector2:
	var best: PackedVector2Array = poly[0]
	for p: PackedVector2Array in poly:
		if _area([p]) > _area([best]):
			best = p
	var c := Vector2.ZERO
	for q in best:
		c += q / best.size()
	return c


static func _area(poly: Array) -> float:
	var total := 0.0
	for p: PackedVector2Array in poly:
		var s := 0.0
		for i in p.size():
			s += p[i].cross(p[(i + 1) % p.size()])
		total += absf(s) / 2.0
	return total
