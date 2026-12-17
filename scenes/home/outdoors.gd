class_name Outdoors
extends Node3D
## What you see through the library's windows: a garden, a suburban street,
## a city far below the penthouse, or a forest round the treehouse, dressed
## for the season. Everything is low-poly and unshaded with the light baked
## into vertex colours, merged into a few meshes, so it costs the Quest
## almost nothing. The sky is the room's panorama (see HomeRoom).
## The room's floor is at y = 0, its front wall at z = +room/2.

const SEASONS := ["spring", "summer", "autumn", "winter"]

var kind := "garden"
var season := "summer"
var room := 6.5

var _tinted: Array[StandardMaterial3D] = []
var _lights: StandardMaterial3D
var _tower_mat: StandardMaterial3D
var _fireflies: Node3D
var _avoid := Rect2()
var _ground_y := 0.0


## Which season it is outside today (northern hemisphere).
static func season_for_month(month: int) -> String:
	if month == 12 or month <= 2:
		return "winter"
	if month <= 5:
		return "spring"
	if month <= 8:
		return "summer"
	return "autumn"


func build(kind_name: String, season_name: String, room_size: float) -> void:
	kind = kind_name
	season = season_name if season_name in SEASONS else "summer"
	room = room_size
	var h := room / 2.0
	_lights = Mats.flat(Color.WHITE).duplicate()
	_lights.vertex_color_use_as_albedo = true
	var lp := Lowpoly.new(hash(kind) & 0xffff)
	var glow := Lowpoly.new(2)
	glow.shade = false
	match kind:
		"street":
			_ground_y = 0.0
			_avoid = Rect2(-h - 1.0, -h - 1.0, room + 2.0, room + 2.0)
			_ground(_ground_texture(), 4.0)
			_street(lp, glow)
			_woods(lp, 50, 45.0, 160.0, false)
			_hills(lp)
		"city":
			_ground_y = -90.0
			_avoid = Rect2(-h - 30.0, -h - 30.0, room + 60.0, room + 60.0)
			_ground("asphalt_02", 6.0, Color(0.55, 0.55, 0.58), 4000.0)
			_city(lp, glow)
		"forest":
			_ground_y = -6.0
			_avoid = Rect2(-h - 6.0, -h - 6.0, room + 12.0, room + 13.0)
			_ground(_ground_texture(), 4.0)
			_woods(lp, 32, 11.0, 40.0, true)
			_woods(lp, 110, 40.0, 170.0, false)
			_undergrowth(lp, 90, 3.0, 35.0)
			_hills(lp)
			_house_tree(lp, Vector3(-h + 0.45, HomeRoom.UPPER_Y + HomeRoom.UPPER_H + 0.3, h - 0.45))
		_:
			_ground_y = 0.0
			_avoid = Rect2(-h - 1.0, -h - 1.0, room + 2.0, room + 2.0)
			_ground(_ground_texture(), 4.0)
			_garden(lp)
			_woods(lp, 14, 9.0, 18.0, false)
			_woods(lp, 70, 18.0, 150.0, false)
			_hills(lp)
	lp.build(self, _vc_material(), "Scenery")
	if glow.triangles > 0:
		glow.build(self, _lights, "Lights")
	_weather()


## Light the scenery for "day", "evening" or "lamp" (night).
func apply_lighting(preset: String) -> void:
	var tint := Color(1, 1, 1)
	match preset:
		"day":
			tint = Color(0.95, 0.96, 1.0) if season == "winter" else Color(1, 1, 1)
		"lamp":
			tint = Color(0.16, 0.19, 0.3)
		_:
			tint = Color(0.82, 0.62, 0.5)
	for m in _tinted:
		var base: Color = m.get_meta("base", Color.WHITE)
		m.albedo_color = tint * base
	_lights.albedo_color = Color(0.32, 0.35, 0.4) if preset == "day" else Color(1.25, 1.1, 0.95)
	if _tower_mat != null:
		var night := preset == "lamp"
		_tower_mat.albedo_texture = load("res://assets/textures/art/tower_night.jpg" if night else "res://assets/textures/art/tower_day.jpg")
		_tower_mat.albedo_color = Color(1, 1, 1) if night else tint
	if _fireflies != null:
		_fireflies.visible = preset != "day"


func _vc_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	_tinted.append(m)
	return m


func _ground_texture() -> String:
	match season:
		"winter":
			return "snow_02"
		"autumn":
			return "brown_mud_leaves_01"
	return "forest_ground_04" if kind == "forest" else "leafy_grass"


## A wide textured plane at ground level.
func _ground(texture: String, tile: float, tint: Color = Color.WHITE, size: float = 1400.0, centre: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = load("res://assets/textures/%s/diff.jpg" % texture)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3(size / tile, size / tile, 1)
	_tinted.append(m)
	var q := PlaneMesh.new()
	q.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.position = centre + Vector3(0, _ground_y - 0.02, 0)
	mi.name = "Ground"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_meta("base", tint)
	add_child(mi)
	return mi


# ---------------------------------------------------------------- palettes

func _leaf_colours() -> Array:
	match season:
		"spring":
			return [Color(0.48, 0.72, 0.28), Color(0.56, 0.8, 0.32), Color(0.42, 0.66, 0.24)]
		"autumn":
			return [Color(0.86, 0.46, 0.1), Color(0.92, 0.64, 0.14), Color(0.72, 0.24, 0.08), Color(0.6, 0.52, 0.16)]
	return [Color(0.2, 0.44, 0.13), Color(0.26, 0.5, 0.16), Color(0.18, 0.4, 0.15)]


func _hill_colour() -> Color:
	match season:
		"spring":
			return Color(0.42, 0.62, 0.28)
		"autumn":
			return Color(0.56, 0.46, 0.22)
		"winter":
			return Color(0.9, 0.93, 0.97)
	return Color(0.3, 0.5, 0.2)


const BARK := Color(0.33, 0.24, 0.17)
const PINE := Color(0.11, 0.28, 0.16)
const SNOW := Color(0.94, 0.96, 1.0)
## How far the treehouse's own tree rises above its roof.
const HOUSE_TREE_ABOVE := 2.6


# ------------------------------------------------------------------ plants

## A broadleaf tree: bare branches in winter, pink blossom for some in spring.
func _broadleaf(lp: Lowpoly, pos: Vector3, height: float) -> void:
	var r := height * 0.028
	var top := pos + Vector3(lp.rng.randf_range(-0.3, 0.3), height * 0.55, lp.rng.randf_range(-0.3, 0.3))
	lp.limb(pos, top, r, r * 0.6, BARK)
	if season == "winter":
		for i in 6:
			var a := TAU * i / 6.0 + lp.rng.randf() * 0.6
			var out := Vector3(cos(a), 0, sin(a))
			var tip := top + out * height * lp.rng.randf_range(0.22, 0.32) + Vector3(0, height * lp.rng.randf_range(0.2, 0.4), 0)
			lp.limb(top, tip, r * 0.5, r * 0.12, BARK)
			for j in 2:
				var b := TAU * lp.rng.randf()
				var twig := tip + Vector3(cos(b), 0.6, sin(b)) * height * 0.12
				lp.limb(top.lerp(tip, 0.6), twig, r * 0.2, r * 0.05, BARK, 4)
		return
	var colours := _leaf_colours()
	var col: Color = colours[lp.rng.randi() % colours.size()]
	if season == "spring" and lp.rng.randf() < 0.3:
		col = Color(0.98, 0.72, 0.82) if lp.rng.randf() < 0.6 else Color(0.97, 0.94, 0.92)
	var crown := pos + Vector3(0, height * 0.68, 0)
	var size := height * (0.3 if height < 13.0 else 0.22)
	lp.blob(crown, Vector3(size, size * 0.85, size), col)
	for i in 3:
		var a := TAU * i / 3.0 + lp.rng.randf()
		lp.blob(crown + Vector3(cos(a) * size * 0.6, lp.rng.randf_range(-0.2, 0.25) * size, sin(a) * size * 0.6), Vector3.ONE * size * lp.rng.randf_range(0.6, 0.75), col.lightened(lp.rng.randf() * 0.08), 3, 6)


## The tree the treehouse is built round: its branches and crown above the
## roof (`base` is where the trunk comes out of it).
func _house_tree(lp: Lowpoly, base: Vector3) -> void:
	var top := base + Vector3(0, HOUSE_TREE_ABOVE, 0)
	var r := 0.42
	var tips: Array[Vector3] = []
	for i in 5:
		var a := TAU * i / 5.0 + 0.4
		var out := Vector3(cos(a), 0, sin(a))
		var from := base + Vector3(0, HOUSE_TREE_ABOVE * (0.45 + 0.1 * (i % 3)), 0)
		var tip := from + out * lp.rng.randf_range(2.2, 3.0) + Vector3(0, lp.rng.randf_range(1.6, 2.4), 0)
		lp.limb(from, tip, r * 0.45, r * 0.12, BARK)
		tips.append(tip)
	lp.limb(base.lerp(top, 0.9), top + Vector3(0, 1.6, 0), r * 0.6, r * 0.15, BARK)
	if season == "winter":
		for tip in tips:
			for j in 2:
				var b := TAU * lp.rng.randf()
				lp.limb(tip, tip + Vector3(cos(b), 0.8, sin(b)) * 0.9, 0.05, 0.015, BARK, 4)
		return
	var colours := _leaf_colours()
	for tip in tips:
		var col: Color = colours[lp.rng.randi() % colours.size()]
		if season == "spring" and lp.rng.randf() < 0.3:
			col = Color(0.98, 0.72, 0.82)
		lp.blob(tip + Vector3(0, 0.4, 0), Vector3(1.9, 1.5, 1.9) * lp.rng.randf_range(0.85, 1.1), col)
	lp.blob(top + Vector3(0, 1.4, 0), Vector3(2.4, 1.8, 2.4), colours[0])


## A conifer: stacked cones, snow on each tier in winter.
func _conifer(lp: Lowpoly, pos: Vector3, height: float) -> void:
	lp.limb(pos, pos + Vector3(0, height * 0.3, 0), height * 0.03, height * 0.025, BARK)
	var tiers := 3
	for t in tiers:
		var k := 1.0 - float(t) / tiers
		var base := pos + Vector3(0, height * (0.18 + 0.24 * t), 0)
		var radius := height * 0.19 * (0.55 + 0.45 * k)
		var tall := height * 0.42
		var col := PINE.lightened(lp.rng.randf() * 0.06)
		lp.cone(base, radius, tall, col)
		if season == "winter":
			lp.cone(base + Vector3(0, tall * 0.5, 0), radius * 0.52, tall * 0.5 + 0.02, SNOW)


func _bush(lp: Lowpoly, pos: Vector3, size: float) -> void:
	var colours := _leaf_colours()
	var col: Color = colours[lp.rng.randi() % colours.size()].darkened(0.1)
	if season == "winter":
		col = Color(0.32, 0.36, 0.3)
		lp.blob(pos + Vector3(0, size * 0.55, 0), Vector3(size, size * 0.6, size), col, 3, 6)
		lp.blob(pos + Vector3(0, size * 0.8, 0), Vector3(size * 0.85, size * 0.35, size * 0.85), SNOW, 2, 6)
		return
	lp.blob(pos + Vector3(0, size * 0.55, 0), Vector3(size, size * 0.6, size), col, 3, 6)


## Trees scattered in a ring round the room, keeping out of `_avoid`.
func _woods(lp: Lowpoly, count: int, near: float, far: float, tall: bool) -> void:
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 20:
		tries += 1
		var a := lp.rng.randf() * TAU
		var d := lerpf(near, far, sqrt(lp.rng.randf()))
		var p := Vector3(cos(a) * d, _ground_y, sin(a) * d)
		if _avoid.grow(1.5).has_point(Vector2(p.x, p.z)) or _blocked(p):
			continue
		var height := lp.rng.randf_range(13.0, 22.0) if tall else lp.rng.randf_range(6.0, 13.0)
		var conifer_share := 0.5 if kind == "forest" else 0.3
		if lp.rng.randf() < conifer_share:
			_conifer(lp, p, height * 1.15)
		else:
			_broadleaf(lp, p, height)
		placed += 1


## Kinds keep their own clearings (the street, the yards).
func _blocked(p: Vector3) -> bool:
	if kind == "street":
		var h := room / 2.0
		return p.z > h - 2.0 and p.z < h + 52.0 and absf(p.x) < 70.0
	return false


func _undergrowth(lp: Lowpoly, count: int, near: float, far: float) -> void:
	for i in count:
		var a := lp.rng.randf() * TAU
		var d := lerpf(near, far, lp.rng.randf())
		var p := Vector3(cos(a) * d, _ground_y, sin(a) * d)
		if _avoid.has_point(Vector2(p.x, p.z)):
			continue
		_bush(lp, p, lp.rng.randf_range(0.4, 1.1))


## Rolling hills on the horizon.
func _hills(lp: Lowpoly) -> void:
	var col := _hill_colour()
	for i in 14:
		var a := TAU * i / 14.0 + lp.rng.randf() * 0.3
		var d := lp.rng.randf_range(260.0, 380.0)
		var r := lp.rng.randf_range(70.0, 120.0)
		lp.blob(Vector3(cos(a) * d, _ground_y - r * 0.12, sin(a) * d), Vector3(r, r * lp.rng.randf_range(0.18, 0.32), r), col.darkened(lp.rng.randf() * 0.15), 3, 9)


# ------------------------------------------------------------------- kinds

## A walled garden: a lawn, a gravel path to a gate in the hedge, flower beds
## under the windows and a bench.
func _garden(lp: Lowpoly) -> void:
	var h := room / 2.0
	var hedge := Color(0.16, 0.34, 0.14) if season != "winter" else Color(0.24, 0.3, 0.24)
	if season == "autumn":
		hedge = Color(0.36, 0.38, 0.16)
	var far := h + 9.0
	# Hedge round three sides, with a gap for the gate.
	for side: float in [-1.0, 1.0]:
		lp.box(Vector3(side * (h + 9.0 + 0.5) / 2.0 + side * 0.6, 0.65, far), Vector3(h + 9.0 - 0.5, 1.3, 0.9), hedge)
		lp.box(Vector3(side * (h + 9.0), 0.65, (far - h - 4.0) / 2.0), Vector3(0.9, 1.3, far + h + 4.0), hedge)
		if season == "winter":
			lp.box(Vector3(side * (h + 9.0 + 0.5) / 2.0 + side * 0.6, 1.32, far), Vector3(h + 9.0 - 0.5, 0.06, 0.95), SNOW)
	# Gate posts and the path.
	for side: float in [-0.75, 0.75]:
		lp.box(Vector3(side, 0.7, far), Vector3(0.2, 1.4, 0.2), Color(0.55, 0.52, 0.48))
	var gravel := Color(0.72, 0.68, 0.6) if season != "winter" else SNOW
	lp.box(Vector3(0, 0.01, (h + far) / 2.0), Vector3(1.2, 0.03, far - h), gravel)
	# Flower beds under the windows (bare earth in winter).
	var flowers := [Color(0.9, 0.3, 0.35), Color(0.95, 0.8, 0.3), Color(0.7, 0.45, 0.85), Color(0.95, 0.95, 0.92)]
	for side: float in [-1.0, 1.0]:
		var cx := side * room / 4.0
		lp.box(Vector3(cx, 0.06, h + 0.8), Vector3(2.2, 0.12, 1.0), Color(0.3, 0.22, 0.16) if season != "winter" else SNOW)
		if season == "spring" or season == "summer":
			for i in 14:
				var p := Vector3(cx + lp.rng.randf_range(-1.0, 1.0), 0.12, h + 0.8 + lp.rng.randf_range(-0.4, 0.4))
				lp.blob(p + Vector3(0, 0.12, 0), Vector3(0.12, 0.1, 0.12), flowers[lp.rng.randi() % flowers.size()], 2, 5)
		else:
			for i in 4:
				_bush(lp, Vector3(cx + lp.rng.randf_range(-0.9, 0.9), 0.1, h + 0.8), 0.3)
	# A bench on the lawn.
	var bench := Vector3(h * 0.6 + 2.0, 0, h + 5.0)
	lp.box(bench + Vector3(0, 0.45, 0), Vector3(1.6, 0.06, 0.45), Color(0.5, 0.36, 0.22))
	lp.box(bench + Vector3(0, 0.75, -0.2), Vector3(1.6, 0.35, 0.05), Color(0.5, 0.36, 0.22))
	for sx: float in [-0.7, 0.7]:
		lp.box(bench + Vector3(sx, 0.22, 0), Vector3(0.06, 0.45, 0.42), Color(0.15, 0.15, 0.16))
	for i in 6:
		_bush(lp, Vector3(lp.rng.randf_range(-h - 7.0, h + 7.0), 0, far - 1.2), lp.rng.randf_range(0.5, 0.9))


## A suburban street: our front lawn and picket fence, the pavement, the road
## with parked cars and street lamps, and the houses opposite.
func _street(lp: Lowpoly, glow: Lowpoly) -> void:
	var h := room / 2.0
	var fence_z := h + 7.5
	var white := Color(0.94, 0.94, 0.92)
	# Picket fence with a gate gap.
	var x := -h - 6.0
	while x < h + 6.0:
		if absf(x) > 0.7:
			lp.box(Vector3(x, 0.5, fence_z), Vector3(0.08, 1.0, 0.03), white)
			lp.cone(Vector3(x, 1.0, fence_z), 0.05, 0.08, white, 4)
		x += 0.16
	for side: float in [-1.0, 1.0]:
		var mid := side * (h + 6.0 + 0.7) / 2.0
		for y: float in [0.3, 0.75]:
			lp.box(Vector3(mid, y, fence_z - 0.03), Vector3(h + 6.0 - 0.7, 0.06, 0.02), white)
	# Path from the door to the gate, pavement, kerb, road and markings.
	var paving := Color(0.72, 0.71, 0.68)
	lp.box(Vector3(0, 0.01, (h + fence_z) / 2.0), Vector3(1.2, 0.04, fence_z - h), paving)
	var road_near := h + 10.0
	var road_far := h + 18.0
	lp.box(Vector3(0, 0.06, (fence_z + road_near) / 2.0), Vector3(400, 0.12, road_near - fence_z), paving)
	lp.box(Vector3(0, 0.06, road_far + 1.0), Vector3(400, 0.12, 2.0), paving)
	var road := _ground("asphalt_02", 5.0, Color(0.78, 0.78, 0.8), 400.0, Vector3(0, 0.03, (road_near + road_far) / 2.0))
	road.scale = Vector3(1, 1, (road_far - road_near) / 400.0)
	(road.material_override as StandardMaterial3D).uv1_scale = Vector3(80, 1.6, 1)
	var lane := Color(0.92, 0.84, 0.4) if season != "winter" else Color(0.85, 0.85, 0.85)
	x = -200.0
	while x < 200.0:
		lp.box(Vector3(x, 0.04, (road_near + road_far) / 2.0), Vector3(2.0, 0.01, 0.14), lane)
		x += 5.0
	if season == "winter":
		lp.box(Vector3(0, 0.13, road_near - 0.3), Vector3(400, 0.05, 0.5), SNOW)
	# Street lamps along our side.
	for lx: float in [-30.0, -12.0, 6.0, 24.0]:
		var base := Vector3(lx, 0.12, road_near - 0.6)
		lp.limb(base, base + Vector3(0, 4.6, 0), 0.07, 0.05, Color(0.16, 0.17, 0.18), 6)
		lp.limb(base + Vector3(0, 4.5, 0), base + Vector3(0, 4.6, 1.2), 0.04, 0.04, Color(0.16, 0.17, 0.18), 4)
		lp.box(base + Vector3(0, 4.62, 1.25), Vector3(0.3, 0.12, 0.5), Color(0.16, 0.17, 0.18))
		glow.box(base + Vector3(0, 4.54, 1.25), Vector3(0.24, 0.04, 0.4), Color(1.0, 0.85, 0.55))
	# Parked cars.
	var cars := [Color(0.7, 0.12, 0.12), Color(0.2, 0.32, 0.55), Color(0.85, 0.85, 0.82), Color(0.15, 0.15, 0.16)]
	for i in 4:
		var at := Vector3(-22.0 + i * 13.0 + lp.rng.randf_range(-2, 2), 0, road_far - 1.2 if i % 2 else road_near + 1.2)
		var col: Color = cars[i]
		lp.box(at + Vector3(0, 0.55, 0), Vector3(4.2, 0.7, 1.8), col)
		lp.box(at + Vector3(-0.2, 1.15, 0), Vector3(2.3, 0.55, 1.6), col.darkened(0.1))
		glow.box(at + Vector3(-0.2, 1.15, 0), Vector3(2.32, 0.4, 1.62), Color(0.35, 0.4, 0.48))
		for wx: float in [-1.35, 1.35]:
			for wz: float in [-0.85, 0.85]:
				lp.box(at + Vector3(wx, 0.32, wz), Vector3(0.62, 0.62, 0.2), Color(0.08, 0.08, 0.09))
		if season == "winter":
			lp.box(at + Vector3(-0.2, 1.45, 0), Vector3(2.2, 0.06, 1.5), SNOW)
	# Houses opposite, facing us, and our neighbours either side.
	var walls := [Color(0.86, 0.8, 0.66), Color(0.68, 0.78, 0.82), Color(0.9, 0.9, 0.88), Color(0.78, 0.62, 0.52), Color(0.74, 0.8, 0.66)]
	var hx := -44.0
	var i := 0
	while hx <= 44.0:
		_house(lp, glow, Vector3(hx, 0, road_far + 14.0), PI, walls[i % walls.size()])
		lp.box(Vector3(hx + 3.0, 0.02, road_far + 6.0), Vector3(3.0, 0.04, 10.0), paving)
		if i % 2 == 0:
			_broadleaf(lp, Vector3(hx - 6.5, 0, road_far + 5.0), lp.rng.randf_range(6.0, 9.0))
		else:
			_bush(lp, Vector3(hx - 5.0, 0, road_far + 4.0), 0.9)
		hx += 17.0
		i += 1
	for side: float in [-1.0, 1.0]:
		_house(lp, glow, Vector3(side * (h + 13.0), 0, 1.0), -side * PI / 2.0, walls[(i + int(side) + 2) % walls.size()])
		_house(lp, glow, Vector3(side * (h + 30.0), 0, 1.0), -side * PI / 2.0, walls[(i + int(side) + 3) % walls.size()])
		# Fence between our yard and theirs.
		lp.box(Vector3(side * (h + 6.0), 0.8, 0.0), Vector3(0.06, 1.6, room + 14.0), Color(0.55, 0.42, 0.3))
	# Street trees on the far pavement.
	for tx: float in [-36.0, -19.0, -2.0, 15.0, 32.0]:
		_broadleaf(lp, Vector3(tx + 8.0, 0.12, road_far + 1.0), lp.rng.randf_range(7.0, 9.5))


## A two-storey house with a gable roof, facing +Z turned by `yaw`.
func _house(lp: Lowpoly, glow: Lowpoly, pos: Vector3, yaw: float, wall: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	var w := 10.0
	var d := 8.0
	lp.box(pos + Vector3(0, 3.0, 0), Vector3(w, 6.0, d), wall, yaw)
	var roof_col := Color(0.3, 0.26, 0.26) if season != "winter" else SNOW
	lp.roof(pos + Vector3(0, 6.0, 0), w + 0.8, d + 0.8, 3.0, roof_col, wall, yaw)
	lp.box(pos + b * Vector3(w * 0.3, 7.6, 0), Vector3(0.7, 2.2, 0.7), Color(0.5, 0.3, 0.25), yaw)
	# Windows on the front (+Z) face, a door and a porch roof.
	var face := b * Vector3(0, 0, 1)
	for row: float in [1.6, 4.4]:
		for col: float in [-3.2, -1.0, 1.0, 3.2]:
			if row < 2.0 and absf(col - 1.0) < 0.1:
				continue
			var c := pos + b * Vector3(col, row, d / 2.0 + 0.02)
			lp.box(c, Vector3(1.2, 1.4, 0.06), Color(0.95, 0.95, 0.94), yaw)
			var warm := lp.rng.randf() < 0.6
			glow.panel(c + face * 0.04, Vector2(1.0, 1.2), face, Color(1.0, 0.8, 0.5) if warm else Color(0.4, 0.45, 0.55))
	lp.box(pos + b * Vector3(1.0, 1.1, d / 2.0 + 0.03), Vector3(1.1, 2.2, 0.08), Color(0.3, 0.18, 0.14).lerp(wall, 0.2), yaw)
	lp.box(pos + b * Vector3(1.0, 2.45, d / 2.0 + 0.6), Vector3(2.2, 0.12, 1.3), roof_col, yaw)
	glow.box(pos + b * Vector3(1.75, 1.9, d / 2.0 + 0.08), Vector3(0.12, 0.2, 0.1), Color(1.0, 0.85, 0.55), yaw)


## The city far below the penthouse: towers in blocks, streets lit at night,
## the haze thickening with distance.
func _city(lp: Lowpoly, glow: Lowpoly) -> void:
	var h := room / 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var haze := Color(0.72, 0.78, 0.86)
	var tones := [Color(1, 1, 1), Color(0.95, 0.9, 0.82), Color(0.85, 0.92, 1.0), Color(0.88, 0.86, 0.84)]
	# Our own building, under the floor.
	_tower(st, Vector3(-h - 0.2, _ground_y, -h - 0.2), Vector3(room + 0.4, -0.15 - _ground_y, room + 4.2), Color(1, 1, 1))
	var block := 46.0
	for gx in range(-14, 15):
		for gz in range(-14, 15):
			var centre := Vector3(gx * block, 0, gz * block)
			var dist := Vector2(centre.x, centre.z).length()
			if dist > 620.0:
				continue
			for k in 2:
				var fw := lp.rng.randf_range(14.0, 22.0)
				var fd := lp.rng.randf_range(14.0, 22.0)
				var c := centre + Vector3((k - 0.5) * 20.0 + lp.rng.randf_range(-2, 2), 0, lp.rng.randf_range(-6, 6))
				if Rect2(c.x - fw / 2.0, c.z - fd / 2.0, fw, fd).intersects(_avoid):
					continue
				# Taller towers further out (the near ones sit below you).
				var top := _ground_y + lp.rng.randf_range(25.0, 70.0) + clampf((dist - 60.0) / 5.0, 0.0, 90.0) * lp.rng.randf()
				if lp.rng.randf() < 0.08:
					top += 60.0
				var tone: Color = tones[lp.rng.randi() % tones.size()]
				var col := tone.lerp(haze, clampf(dist / 700.0, 0.0, 0.75))
				_tower(st, Vector3(c.x - fw / 2.0, _ground_y, c.z - fd / 2.0), Vector3(fw, top - _ground_y, fd), col)
				var roof := Color(0.3, 0.31, 0.33).lerp(haze, clampf(dist / 700.0, 0.0, 0.75))
				if season == "winter":
					roof = SNOW.lerp(haze, clampf(dist / 700.0, 0.0, 0.5))
				lp.box(Vector3(c.x, top + 0.1, c.z), Vector3(fw, 0.2, fd), roof)
				lp.box(Vector3(c.x + fw * 0.15, top + 1.2, c.z), Vector3(fw * 0.35, 2.2, fd * 0.3), roof.lightened(0.1))
				if top - _ground_y > 120.0:
					glow.box(Vector3(c.x, top + 2.6, c.z), Vector3(0.6, 0.6, 0.6), Color(1.0, 0.2, 0.15))
	# Streets: glowing lines between the blocks at night.
	for g in range(-14, 15):
		var off := (g + 0.5) * block
		glow.box(Vector3(off, _ground_y + 0.05, 0), Vector3(1.2, 0.05, 1240.0), Color(1.0, 0.7, 0.35))
		glow.box(Vector3(0, _ground_y + 0.05, off), Vector3(1240.0, 0.05, 1.2), Color(1.0, 0.7, 0.35))
	_tower_mat = StandardMaterial3D.new()
	_tower_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tower_mat.vertex_color_use_as_albedo = true
	_tower_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tower_mat.albedo_texture = load("res://assets/textures/art/tower_day.jpg")
	var mi := MeshInstance3D.new()
	mi.name = "Towers"
	mi.mesh = st.commit()
	mi.material_override = _tower_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Rows of trees on the avenues near our building.
	for i in 30:
		var p := Vector3(lp.rng.randf_range(-160, 160), _ground_y, (lp.rng.randi_range(-3, 3) + 0.5) * block + 4.0)
		_broadleaf(lp, p, lp.rng.randf_range(6.0, 9.0))


## Four textured walls of a tower (one facade image is 24 m x 42 m).
func _tower(st: SurfaceTool, corner: Vector3, size: Vector3, col: Color) -> void:
	var centre := corner + size / 2.0
	var x0 := corner.x
	var x1 := corner.x + size.x
	var z0 := corner.z
	var z1 := corner.z + size.z
	var y0 := corner.y
	var y1 := corner.y + size.y
	var faces := [
		[Vector3(x0, 0, z1), Vector3(x1, 0, z1)],
		[Vector3(x1, 0, z1), Vector3(x1, 0, z0)],
		[Vector3(x1, 0, z0), Vector3(x0, 0, z0)],
		[Vector3(x0, 0, z0), Vector3(x0, 0, z1)],
	]
	var shade := [1.0, 0.86, 0.72, 0.8]
	for i in 4:
		var a: Vector3 = faces[i][0]
		var b: Vector3 = faces[i][1]
		var u1 := a.distance_to(b) / 24.0
		var v1 := size.y / 42.0
		var k: float = shade[i]
		var c := Color(col.r * k, col.g * k, col.b * k)
		var p := [Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, y1, b.z), Vector3(a.x, y1, a.z)]
		var uv := [Vector2(0, v1), Vector2(u1, v1), Vector2(u1, 0), Vector2(0, 0)]
		for t in [[0, 1, 2], [0, 2, 3]]:
			var ia: int = t[0]
			var ib: int = t[1]
			var ic: int = t[2]
			var n: Vector3 = (p[ib] - p[ia]).cross(p[ic] - p[ia])
			if n.dot((p[ia] + p[ib] + p[ic]) / 3.0 - centre) > 0.0:
				var tmp := ib
				ib = ic
				ic = tmp
			for idx in [ia, ib, ic]:
				st.set_color(c)
				st.set_uv(uv[idx])
				st.add_vertex(p[idx])


# ----------------------------------------------------------------- weather

## Snow in winter, blossom petals in spring, falling leaves in autumn and
## fireflies on summer nights, all in front of and beside the room.
func _weather() -> void:
	var h := room / 2.0
	var top := (12.0 if kind != "city" else 10.0)
	var bottom := _ground_y if kind != "city" else -14.0
	var boxes := [
		AABB(Vector3(-h - 12.0, bottom, h + 0.8), Vector3(room + 24.0, top - bottom, 16.0)),
		AABB(Vector3(h + 0.8, bottom, -h - 4.0), Vector3(12.0, top - bottom, room + 4.8)),
		AABB(Vector3(-h - 12.8, bottom, -h - 4.0), Vector3(12.0, top - bottom, room + 4.8)),
	]
	for b: AABB in boxes:
		match season:
			"winter":
				_fall(b, Color(1, 1, 1), Vector2(0.05, 0.05), 0.9, 1.0, false)
			"autumn":
				_fall(b, Color(0.9, 0.5, 0.12), Vector2(0.1, 0.06), 1.3, 0.12, true)
			"spring":
				_fall(b, Color(1.0, 0.76, 0.86), Vector2(0.05, 0.035), 0.7, 0.18, true)
			"summer":
				if kind != "city":
					_flies(AABB(Vector3(b.position.x, _ground_y + 0.3, b.position.z), Vector3(b.size.x, 2.5, b.size.z)))


func _dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t


## Things drifting down through a box: `density` per square metre.
func _fall(b: AABB, col: Color, size: Vector2, speed: float, density: float, tumble: bool) -> void:
	var p := CPUParticles3D.new()
	p.name = "Weather"
	var fall_time := b.size.y / speed
	p.amount = clampi(int(b.size.x * b.size.z * density), 8, 900)
	p.lifetime = fall_time
	p.preprocess = fall_time
	p.position = b.position + Vector3(b.size.x / 2.0, b.size.y, b.size.z / 2.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(b.size.x / 2.0, 0.2, b.size.z / 2.0)
	p.direction = Vector3(0.3, -1, 0.1)
	p.spread = 25.0
	p.initial_velocity_min = speed * 0.8
	p.initial_velocity_max = speed * 1.2
	p.gravity = Vector3.ZERO
	p.local_coords = true
	if tumble:
		p.angle_min = -180.0
		p.angle_max = 180.0
		p.angular_velocity_min = -120.0
		p.angular_velocity_max = 120.0
		var ramp := Gradient.new()
		ramp.set_color(0, col)
		ramp.set_color(1, col.lightened(0.25) if season == "spring" else Color(0.75, 0.22, 0.08))
		ramp.add_point(0.5, Color(0.95, 0.7, 0.2) if season == "autumn" else col)
		p.color_initial_ramp = ramp
	var q := QuadMesh.new()
	q.size = size
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _dot()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.45
	_tinted.append(m)
	q.material = m
	add_child(p)


## Fireflies blinking over the grass on summer evenings.
func _flies(b: AABB) -> void:
	if _fireflies == null:
		_fireflies = Node3D.new()
		_fireflies.name = "Fireflies"
		add_child(_fireflies)
	var p := CPUParticles3D.new()
	p.amount = clampi(int(b.size.x * b.size.z * 0.06), 6, 60)
	p.lifetime = 3.0
	p.preprocess = 3.0
	p.position = b.get_center()
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = b.size / 2.0
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.25
	p.gravity = Vector3.ZERO
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.8, 1.0, 0.3, 0.0))
	ramp.set_color(1, Color(0.8, 1.0, 0.3, 0.0))
	ramp.add_point(0.5, Color(0.9, 1.0, 0.4, 1.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _dot()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = m
	p.mesh = q
	_fireflies.add_child(p)
