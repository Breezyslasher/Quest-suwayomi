class_name Lowpoly
extends RefCounted
## Flat-shaded, vertex-coloured shapes merged into one mesh: the scenery
## outside the windows (trees, hills, houses). The sun is baked into the
## colours, so everything draws unshaded in a single call, cheap enough for
## the Quest. `shade` false keeps colours as given (lit windows, lamps).

const SUN := Vector3(0.45, 0.8, 0.4)

var rng := RandomNumberGenerator.new()
var shade := true
var triangles := 0
var _st := SurfaceTool.new()
var _sun := SUN.normalized()


func _init(seed_value: int = 1) -> void:
	rng.seed = seed_value
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


## A triangle, wound so its front faces away from `centre` (the middle of
## the solid it belongs to).
func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, centre: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		return
	n = n.normalized()
	if n.dot((a + b + c) / 3.0 - centre) < 0.0:
		n = -n
	else:
		var t := b
		b = c
		c = t
	var k := 1.0
	if shade:
		k = 0.6 + 0.4 * maxf(0.0, n.dot(_sun)) + 0.1 * n.y
	_st.set_color(Color(col.r * k, col.g * k, col.b * k))
	_st.set_normal(n)
	_st.add_vertex(a)
	_st.add_vertex(b)
	_st.add_vertex(c)
	triangles += 1


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, centre: Vector3) -> void:
	tri(a, b, c, col, centre)
	tri(a, c, d, col, centre)


## A flat quad facing `normal` (a window, a road marking).
func panel(centre: Vector3, size: Vector2, normal: Vector3, col: Color) -> void:
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3(0, 0, -1)
	var right := up.cross(normal).normalized() * size.x / 2.0
	var u := normal.cross(right).normalized() * size.y / 2.0
	quad(centre - right - u, centre + right - u, centre + right + u, centre - right + u, col, centre - normal)


func box(centre: Vector3, size: Vector3, col: Color, yaw: float = 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var h := size / 2.0
	var p: Array[Vector3] = []
	for i in 8:
		p.append(centre + b * Vector3(h.x * (1.0 if (i & 1) != 0 else -1.0), h.y * (1.0 if (i & 2) != 0 else -1.0), h.z * (1.0 if (i & 4) != 0 else -1.0)))
	for f in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		quad(p[f[0]], p[f[1]], p[f[2]], p[f[3]], col, centre)


## A gable roof over a w x d footprint at height y0, ridge along x.
func roof(centre: Vector3, w: float, d: float, rise: float, col: Color, end_col: Color, yaw: float = 0.0) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hw := w / 2.0
	var hd := d / 2.0
	var a := centre + b * Vector3(-hw, 0, -hd)
	var bb := centre + b * Vector3(hw, 0, -hd)
	var c := centre + b * Vector3(hw, 0, hd)
	var dd := centre + b * Vector3(-hw, 0, hd)
	var r0 := centre + b * Vector3(-hw, rise, 0)
	var r1 := centre + b * Vector3(hw, rise, 0)
	var mid := centre + Vector3(0, rise / 3.0, 0)
	quad(a, bb, r1, r0, col, mid)
	quad(dd, c, r1, r0, col, mid)
	tri(a, dd, r0, end_col, mid)
	tri(bb, c, r1, end_col, mid)


func cone(base: Vector3, radius: float, height: float, col: Color, sides: int = 7) -> void:
	var tip := base + Vector3(0, height, 0)
	var centre := base + Vector3(0, height / 3.0, 0)
	var turn := rng.randf() * TAU
	for i in sides:
		var a0 := turn + TAU * i / sides
		var a1 := turn + TAU * (i + 1) / sides
		var p0 := base + Vector3(cos(a0), 0, sin(a0)) * radius
		var p1 := base + Vector3(cos(a1), 0, sin(a1)) * radius
		tri(p0, p1, tip, col.darkened(rng.randf() * 0.08), centre)
		tri(p0, p1, base, col.darkened(0.3), centre)


## A tapered pole from `a` to `b` (trunks and branches).
func limb(a: Vector3, b: Vector3, ra: float, rb: float, col: Color, sides: int = 5) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var other := axis.cross(side)
	var centre := (a + b) / 2.0
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := side * cos(a0) + other * sin(a0)
		var d1 := side * cos(a1) + other * sin(a1)
		quad(a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb, col, centre)


## A lumpy rounded crown: a low-poly sphere with jittered radii.
func blob(centre: Vector3, radii: Vector3, col: Color, rings: int = 4, segs: int = 7) -> void:
	var pts := []
	var jit := []
	for r in rings + 1:
		var row := []
		var lat := PI * r / rings - PI / 2.0
		for s in segs:
			var lon := TAU * s / segs + (0.5 if r % 2 else 0.0) * TAU / segs
			var k := 1.0 if r == 0 or r == rings else 0.82 + rng.randf() * 0.3
			row.append(centre + Vector3(cos(lat) * cos(lon) * radii.x, sin(lat) * radii.y, cos(lat) * sin(lon) * radii.z) * k)
		pts.append(row)
		jit.append(rng.randf())
	for r in rings:
		for s in segs:
			var a: Vector3 = pts[r][s]
			var b: Vector3 = pts[r][(s + 1) % segs]
			var c: Vector3 = pts[r + 1][(s + 1) % segs]
			var d: Vector3 = pts[r + 1][s]
			var tone := col.darkened(rng.randf() * 0.1) if rng.randf() < 0.5 else col.lightened(rng.randf() * 0.06)
			quad(a, b, c, d, tone, centre)


func mesh() -> ArrayMesh:
	return _st.commit()


## The mesh in a node under `parent` with `material` (unshaded, vertex colours).
func build(parent: Node3D, material: Material, name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh()
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
