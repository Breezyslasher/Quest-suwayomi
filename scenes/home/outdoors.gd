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
## The ground's own shader (two scales of its texture blended by noise, so
## it doesn't repeat; patches of colour), tinted with the light like the rest.
var _shaded: Array[ShaderMaterial] = []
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
			_land(_ground_texture(), 4.0)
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
			_land(_ground_texture(), 4.0)
			_woods(lp, 32, 11.0, 40.0, true)
			_woods(lp, 110, 40.0, 170.0, false)
			_undergrowth(lp, 90, 3.0, 35.0)
			_hills(lp)
			_house_tree(lp, Vector3(-h + 0.45, HomeRoom.UPPER_Y + HomeRoom.UPPER_H + 0.3, h - 0.45))
			_forest_floor(lp)
		_:
			_ground_y = 0.0
			_avoid = Rect2(-h - 1.0, -h - 1.0, room + 2.0, room + 2.0)
			_land(_ground_texture(), 4.0)
			_garden(lp, glow)
			_woods(lp, 14, 9.0, 18.0, false)
			_woods(lp, 70, 18.0, 150.0, false)
			_hills(lp)
	_grass()
	print("[QS] outside (%s, %s): %d triangles" % [kind, season, lp.triangles + glow.triangles])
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
	for m in _shaded:
		var base: Color = m.get_meta("base", Color.WHITE)
		m.set_shader_parameter("tint", tint * base)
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


const LAND_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 patch_a : source_color = vec4(1.0);
uniform vec4 patch_b : source_color = vec4(1.0);
uniform float tile = 4.0;
varying vec2 wxz;
void vertex() {
	wxz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
float h2(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x), mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 uv = wxz / tile;
	vec3 a = texture(tex, uv).rgb;
	vec2 r = vec2(uv.x * 0.8 - uv.y * 0.6, uv.x * 0.6 + uv.y * 0.8) * 0.63 + 0.37;
	vec3 b = texture(tex, r).rgb;
	float n = vnoise(wxz * 0.11) * 0.65 + vnoise(wxz * 0.37) * 0.35;
	vec3 c = mix(a, b, smoothstep(0.3, 0.7, n));
	float m = vnoise(wxz * 0.025 + 7.0) * 0.7 + vnoise(wxz * 0.09 + 3.0) * 0.3;
	c *= mix(patch_a.rgb, patch_b.rgb, smoothstep(0.2, 0.8, m));
	ALBEDO = c * tint.rgb;
}
"""
static var _land_shader: Shader


## The wide ground round the house: its texture never visibly repeating,
## with lusher and drier patches across it.
func _land(texture: String, tile: float, size: float = 1400.0) -> MeshInstance3D:
	if _land_shader == null:
		_land_shader = Shader.new()
		_land_shader.code = LAND_SHADER
	var m := ShaderMaterial.new()
	m.shader = _land_shader
	m.set_shader_parameter("tex", load("res://assets/textures/%s/diff.jpg" % texture))
	m.set_shader_parameter("tile", tile)
	var a := Color(1, 1, 1)
	var b := Color(1, 1, 1)
	match texture:
		"leafy_grass":
			# Greener than the photo, drier in summer patches.
			a = Color(0.78, 1.0, 0.62) if season == "spring" else Color(0.74, 0.95, 0.6)
			b = Color(0.98, 1.0, 0.78)
		"forest_ground_04":
			a = Color(0.82, 0.92, 0.72)
			b = Color(1.05, 0.98, 0.9)
		"brown_mud_leaves_01":
			a = Color(0.9, 0.85, 0.75)
			b = Color(1.1, 1.0, 0.85)
		"snow_02":
			a = Color(0.96, 0.98, 1.0)
			b = Color(1.0, 1.0, 1.0)
	m.set_shader_parameter("patch_a", a)
	m.set_shader_parameter("patch_b", b)
	m.set_meta("base", Color.WHITE)
	_shaded.append(m)
	var q := PlaneMesh.new()
	q.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	mi.position = Vector3(0, _ground_y - 0.02, 0)
	mi.name = "Ground"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## A textured strip on the ground from `a` to `b` (a path), `width` wide.
func _strip(texture: String, a: Vector3, b: Vector3, width: float, tile: float, tint: Color = Color.WHITE) -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = load("res://assets/textures/%s/diff.jpg" % texture)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var length := a.distance_to(b)
	m.uv1_scale = Vector3(width / tile, length / tile, 1)
	m.set_meta("base", tint)
	_tinted.append(m)
	var q := PlaneMesh.new()
	q.size = Vector2(width, length)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = m
	var d := (b - a).normalized()
	mi.transform = Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), (a + b) / 2.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Path"
	add_child(mi)


# ------------------------------------------------------------------ grass

## Where tufts of grass grow, for each kind (the lawns, the forest floor).
func _grassy(p: Vector2) -> bool:
	var h := room / 2.0
	var face := h + 0.25
	if absf(p.x) < face + 0.1 and absf(p.y) < face + 0.1:
		return false  # the house
	match kind:
		"garden":
			var far := h + 9.0
			if absf(p.x) > h + 8.4 or p.y < -h - 3.3 or p.y > far - 0.6:
				return false
			if absf(p.x) < 0.85 and p.y > h:
				return false  # the path
			if Vector2((p.x + h + 3.4) / 1.9, (p.y - h - 4.2) / 1.35).length() < 1.0:
				return false  # the pond
			return true
		"street":
			if absf(p.x) > h + 5.8 or p.y < -h - 5.0 or p.y > h + 7.3:
				return false
			return not (absf(p.x) < 0.8 and p.y > h)
		"forest":
			return p.length() < 24.0
	return false


## Tufts of grass over the lawns, all one mesh drawn many times (none on
## snow; straw-coloured in autumn).
func _grass() -> void:
	if season == "winter" or kind == "city":
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var col := Color(0.34, 0.56, 0.2)
	match season:
		"spring":
			col = Color(0.4, 0.66, 0.22)
		"autumn":
			col = Color(0.56, 0.5, 0.24)
	if kind == "forest":
		col = col.darkened(0.15)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 9:
		var a := TAU * i / 9.0 + rng.randf() * 0.5
		var out := Vector3(cos(a), 0, sin(a))
		var base := out * rng.randf_range(0.0, 0.06)
		var tall := rng.randf_range(0.14, 0.3)
		var lean := out * tall * rng.randf_range(0.25, 0.6)
		var side := Vector3(-out.z, 0, out.x) * 0.018
		var dark := col.darkened(0.45)
		var tip := col.lightened(rng.randf() * 0.15)
		for v: Array in [[base - side, dark], [base + side, dark], [base + lean + Vector3(0, tall, 0), tip]]:
			st.set_color(v[1])
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	var tuft := st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_tinted.append(m)
	var want := {"garden": 5000, "street": 2600, "forest": 7000}
	var spots: Array[Transform3D] = []
	var reach := room / 2.0 + 10.0 if kind != "forest" else 24.0
	var tries := 0
	while spots.size() < int(want.get(kind, 0)) and tries < 60000:
		tries += 1
		var p := Vector2(rng.randf_range(-reach, reach), rng.randf_range(-reach, reach))
		if not _grassy(p):
			continue
		var k := rng.randf_range(0.7, 1.5)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(k, k * rng.randf_range(0.8, 1.2), k))
		spots.append(Transform3D(b, Vector3(p.x, _ground_y, p.y)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = tuft
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
		var v := rng.randf_range(0.82, 1.12)
		mm.set_instance_color(i, Color(v * rng.randf_range(0.95, 1.05), v, v * rng.randf_range(0.9, 1.0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Grass"
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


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
	# Near trees get finer, lumpier crowns and boughs reaching into them.
	var near := Vector2(pos.x, pos.z).length() < 45.0
	var rings := 5 if near else 4
	var segs := 9 if near else 7
	lp.blob(crown, Vector3(size, size * 0.85, size), col, rings, segs)
	var lobes := 6 if near else 3
	for i in lobes:
		var a := TAU * i / lobes + lp.rng.randf()
		var lobe := crown + Vector3(cos(a) * size * 0.62, lp.rng.randf_range(-0.25, 0.35) * size, sin(a) * size * 0.62)
		lp.blob(lobe, Vector3.ONE * size * lp.rng.randf_range(0.5, 0.72), col.lightened(lp.rng.randf() * 0.08) if lp.rng.randf() < 0.6 else col.darkened(lp.rng.randf() * 0.1), 3 if not near else 4, 6 if not near else 8)
		if near:
			lp.limb(top, lobe.lerp(top, 0.25), r * 0.45, r * 0.15, BARK)
	if near:
		lp.blob(crown + Vector3(0, size * 0.55, 0), Vector3(size * 0.6, size * 0.5, size * 0.6), col.lightened(0.07), 4, 8)
		# Roots flaring at the foot.
		for i in 4:
			var a := TAU * i / 4.0 + lp.rng.randf()
			lp.limb(pos + Vector3(0, r * 2.5, 0), pos + Vector3(cos(a) * r * 3.5, -0.02, sin(a) * r * 3.5), r * 0.5, r * 0.15, BARK, 4)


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
	var near := Vector2(pos.x, pos.z).length() < 45.0
	var tiers := 5 if near else 3
	for t in tiers:
		var k := 1.0 - float(t) / tiers
		var step := 0.72 / tiers
		var base := pos + Vector3(0, height * (0.18 + step * t), 0)
		var radius := height * 0.19 * (0.55 + 0.45 * k)
		var tall := height * (0.42 if not near else 0.3)
		var col := PINE.lightened(lp.rng.randf() * 0.06)
		lp.cone(base, radius, tall, col, 9 if near else 7)
		if season == "winter":
			lp.cone(base + Vector3(0, tall * 0.5, 0), radius * 0.52, tall * 0.5 + 0.02, SNOW, 9 if near else 7)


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


## The forest floor round the treehouse: mossy rocks, fallen logs, ferns,
## and toadstools in autumn.
func _forest_floor(lp: Lowpoly) -> void:
	var placed := 0
	var spots: Array[Vector3] = []
	while placed < 160:
		placed += 1
		var a := lp.rng.randf() * TAU
		var d := lerpf(3.5, 32.0, sqrt(lp.rng.randf()))
		spots.append(Vector3(cos(a) * d, _ground_y, sin(a) * d))
	var moss := Color(0.3, 0.45, 0.2) if season != "winter" else SNOW
	for i in 34:
		var p: Vector3 = spots[i]
		var k := lp.rng.randf_range(0.3, 1.1)
		var g := lp.rng.randf_range(0.42, 0.56)
		lp.blob(p + Vector3(0, k * 0.25, 0), Vector3(k, k * 0.6, k * 0.8), Color(g, g, g * 0.95), 3, 7)
		lp.blob(p + Vector3(0, k * 0.5, 0), Vector3(k * 0.8, k * 0.22, k * 0.65), moss, 2, 7)
	for i in range(34, 44):
		var p: Vector3 = spots[i]
		var a := lp.rng.randf() * TAU
		var len := lp.rng.randf_range(2.5, 5.0)
		var r := lp.rng.randf_range(0.18, 0.32)
		var dir := Vector3(cos(a), 0, sin(a))
		lp.limb(p + Vector3(0, r, 0) - dir * len / 2.0, p + Vector3(0, r, 0) + dir * len / 2.0, r, r * 0.8, BARK, 7)
		lp.blob(p + Vector3(0, r * 1.7, 0), Vector3(len * 0.3, r * 0.3, r * 0.8), moss, 2, 6)
		if season == "winter":
			lp.box(p + Vector3(0, r * 2.0, 0), Vector3(0.1, 0.05, 0.1), SNOW)
	if season == "winter":
		return
	var frond := Color(0.24, 0.48, 0.18) if season != "autumn" else Color(0.62, 0.45, 0.16)
	for i in range(44, 140):
		var p: Vector3 = spots[i]
		var k := lp.rng.randf_range(1.0, 1.8)
		for f in 7:
			var a := TAU * f / 7.0 + lp.rng.randf() * 0.4
			var out := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-out.z, 0, out.x) * 0.09 * k
			var mid := p + out * 0.35 * k + Vector3(0, 0.38 * k, 0)
			var tip := p + out * 0.75 * k + Vector3(0, 0.18 * k, 0)
			var c := frond.lightened(lp.rng.randf() * 0.08)
			lp.tri(p, mid - side, mid + side, c, p - Vector3(0, 1, 0))
			lp.tri(mid - side, tip, mid + side, c, p - Vector3(0, 1, 0))
	if season == "autumn":
		for i in range(140, 160):
			var p: Vector3 = spots[i]
			for m in 3:
				var at := p + Vector3(lp.rng.randf_range(-0.2, 0.2), 0, lp.rng.randf_range(-0.2, 0.2))
				var tall := lp.rng.randf_range(0.06, 0.14)
				lp.limb(at, at + Vector3(0, tall, 0), 0.018, 0.015, Color(0.92, 0.9, 0.84), 5)
				lp.cone(at + Vector3(0, tall - 0.01, 0), 0.06, 0.05, Color(0.78, 0.12, 0.08), 7)


## Rolling hills on the horizon.
func _hills(lp: Lowpoly) -> void:
	var col := _hill_colour()
	for i in 14:
		var a := TAU * i / 14.0 + lp.rng.randf() * 0.3
		var d := lp.rng.randf_range(260.0, 380.0)
		var r := lp.rng.randf_range(70.0, 120.0)
		lp.blob(Vector3(cos(a) * d, _ground_y - r * 0.12, sin(a) * d), Vector3(r, r * lp.rng.randf_range(0.18, 0.32), r), col.darkened(lp.rng.randf() * 0.15), 3, 9)


# ------------------------------------------------------------------- kinds

## A walled garden: a lawn in clipped hedges, a stone path from the front
## door to a gate, flower beds edged in stone under the windows, a pond
## with reeds and lilies, lamps along the path and a bench.
func _garden(lp: Lowpoly, glow: Lowpoly) -> void:
	var h := room / 2.0
	var face := h + 0.22
	var hedge := Color(0.16, 0.34, 0.14) if season != "winter" else Color(0.24, 0.3, 0.24)
	if season == "autumn":
		hedge = Color(0.36, 0.38, 0.16)
	var far := h + 9.0
	var side_x := h + 9.0
	# Hedges round three sides, with a gap for the gate.
	for side: float in [-1.0, 1.0]:
		_hedge(lp, Vector3(side * 1.0, 0, far), Vector3(side * side_x, 0, far), 1.3, 0.9, hedge)
		_hedge(lp, Vector3(side * side_x, 0, far), Vector3(side * side_x, 0, -h - 4.0), 1.3, 0.9, hedge)
	_hedge(lp, Vector3(-side_x, 0, -h - 4.0), Vector3(side_x, 0, -h - 4.0), 1.3, 0.9, hedge)
	# Gate posts with caps, and a low iron gate standing open.
	var post := Color(0.62, 0.6, 0.56)
	for side: float in [-0.75, 0.75]:
		lp.box(Vector3(side, 0.75, far), Vector3(0.28, 1.5, 0.28), post)
		lp.box(Vector3(side, 1.54, far), Vector3(0.36, 0.08, 0.36), post.lightened(0.1))
		lp.blob(Vector3(side, 1.66, far), Vector3(0.11, 0.11, 0.11), post.lightened(0.1), 3, 6)
	var iron := Color(0.1, 0.1, 0.11)
	for i in 7:
		var gx := -0.6 + i * 0.09
		lp.box(Vector3(gx * 0.3 - 0.62, 0.55, far + 0.12 + (gx + 0.6) * 0.95), Vector3(0.025, 0.95, 0.025), iron)
	# The path, stone flags from the door steps to the gate.
	var stone := Color(0.92, 0.92, 0.9) if season != "winter" else Color(1.0, 1.0, 1.0)
	_strip("stone_pathway", Vector3(0, _ground_y + 0.012, face + 0.85), Vector3(0, _ground_y + 0.012, far + 1.2), 1.3, 1.6, stone)
	for z in range(0, int(far - face)):
		for side: float in [-1.0, 1.0]:
			lp.box(Vector3(side * 0.7, 0.04, face + 1.3 + z), Vector3(0.1, 0.08, 0.96), Color(0.55, 0.53, 0.5))
	# Lamps along it.
	for i in 2:
		var lz := face + 2.4 + i * 3.4
		var lx := 1.05 if i == 0 else -1.05
		var base := Vector3(lx, 0, lz)
		lp.limb(base, base + Vector3(0, 1.1, 0), 0.04, 0.03, iron, 6)
		lp.box(base + Vector3(0, 1.22, 0), Vector3(0.18, 0.04, 0.18), iron)
		lp.box(base + Vector3(0, 1.4, 0), Vector3(0.2, 0.03, 0.2), iron)
		glow.box(base + Vector3(0, 1.31, 0), Vector3(0.14, 0.16, 0.14), Color(1.0, 0.85, 0.55))
	# Flower beds under the windows, edged in stone, either side of the steps.
	var flowers := [Color(0.9, 0.3, 0.35), Color(0.95, 0.8, 0.3), Color(0.7, 0.45, 0.85), Color(0.95, 0.95, 0.92), Color(0.95, 0.55, 0.2)]
	for side: float in [-1.0, 1.0]:
		var cx := side * (room / 4.0 + 0.45)
		var bed := Vector3(cx, 0, face + 0.5)
		var earth := Color(0.3, 0.22, 0.16) if season != "winter" else SNOW
		lp.box(bed + Vector3(0, 0.07, 0), Vector3(1.9, 0.14, 0.8), earth)
		var edge := Color(0.6, 0.58, 0.54)
		lp.box(bed + Vector3(0, 0.09, 0.42), Vector3(2.0, 0.18, 0.08), edge)
		for ex: float in [-1.0, 1.0]:
			lp.box(bed + Vector3(ex * 0.99, 0.09, 0), Vector3(0.08, 0.18, 0.84), edge)
		if season == "spring" or season == "summer":
			for i in 11:
				var fp := bed + Vector3(lp.rng.randf_range(-0.8, 0.8), 0.14, lp.rng.randf_range(-0.28, 0.28))
				_flower_clump(lp, fp, flowers[lp.rng.randi() % flowers.size()])
		else:
			for i in 3:
				_bush(lp, bed + Vector3(-0.6 + i * 0.6, 0.12, 0), 0.32)
	# A border of flowers and shrubs along the back hedge.
	for i in 14:
		var bp := Vector3(lp.rng.randf_range(-side_x + 1.0, side_x - 1.0), 0, far - 1.0 + lp.rng.randf_range(-0.2, 0.2))
		if absf(bp.x) < 1.6:
			continue
		if season == "spring" or season == "summer":
			if i % 3 == 0:
				_bush(lp, bp, lp.rng.randf_range(0.5, 0.8))
			else:
				_flower_clump(lp, bp, flowers[lp.rng.randi() % flowers.size()], 1.4)
		else:
			_bush(lp, bp, lp.rng.randf_range(0.4, 0.7))
	_pond(lp, Vector3(-h - 3.4, 0, h + 4.2))
	# A bench on the lawn, by a little tree.
	var bench := Vector3(h * 0.6 + 2.0, 0, h + 5.0)
	var wood := Color(0.5, 0.36, 0.22)
	for k in 3:
		lp.box(bench + Vector3(0, 0.45, -0.15 + k * 0.15), Vector3(1.6, 0.04, 0.12), wood)
	for k in 3:
		lp.box(bench + Vector3(0, 0.62 + k * 0.12, -0.24), Vector3(1.6, 0.09, 0.03), wood)
	for sx: float in [-0.72, 0.72]:
		lp.box(bench + Vector3(sx, 0.22, 0), Vector3(0.06, 0.45, 0.42), iron)
		lp.box(bench + Vector3(sx, 0.62, -0.24), Vector3(0.06, 0.4, 0.04), iron)
		lp.box(bench + Vector3(sx, 0.62, -0.02), Vector3(0.05, 0.04, 0.44), iron)
	_broadleaf(lp, bench + Vector3(2.4, 0, -1.2), 5.5)


## A clipped hedge from `a` to `b`: a core with a rounded, lumpy top and
## sides (snow on top in winter).
func _hedge(lp: Lowpoly, a: Vector3, b: Vector3, height: float, depth: float, col: Color) -> void:
	var d := b - a
	var length := d.length()
	var yaw := atan2(d.z, d.x)
	var along := d / length
	lp.box((a + b) / 2.0 + Vector3(0, height * 0.42, 0), Vector3(length, height * 0.84, depth * 0.9), col.darkened(0.08), -yaw)
	var n := maxi(2, int(length / 0.7))
	for i in n + 1:
		var p := a + along * (length * i / n) + Vector3(0, height * 0.82, 0)
		var tone := col.lightened(lp.rng.randf() * 0.06) if lp.rng.randf() < 0.5 else col.darkened(lp.rng.randf() * 0.06)
		lp.blob(p, Vector3(0.5, height * 0.22, depth * 0.52), tone, 3, 6)
		if season == "winter":
			lp.blob(p + Vector3(0, height * 0.12, 0), Vector3(0.44, height * 0.1, depth * 0.44), SNOW, 2, 6)


## A clump of flowers: leaves at the foot, stems, and heads of one colour.
func _flower_clump(lp: Lowpoly, at: Vector3, col: Color, scale: float = 1.0) -> void:
	var leaf := Color(0.24, 0.46, 0.16)
	lp.blob(at + Vector3(0, 0.06 * scale, 0), Vector3(0.14, 0.07, 0.14) * scale, leaf, 2, 6)
	for i in 4:
		var top := at + Vector3(lp.rng.randf_range(-0.09, 0.09), lp.rng.randf_range(0.18, 0.32), lp.rng.randf_range(-0.09, 0.09)) * scale
		lp.limb(at + Vector3(0, 0.05, 0), top, 0.008, 0.006, leaf.darkened(0.1), 3)
		lp.blob(top, Vector3(0.045, 0.03, 0.045) * scale, col.lightened(lp.rng.randf() * 0.1), 2, 5)
		lp.blob(top + Vector3(0, 0.02, 0) * scale, Vector3(0.016, 0.012, 0.016) * scale, Color(0.98, 0.85, 0.3), 1, 4)


## A garden pond: stones round still water, reeds, and lily pads in the
## warm months (ice in winter).
func _pond(lp: Lowpoly, at: Vector3) -> void:
	var rx := 1.8
	var rz := 1.25
	var water := Color(0.32, 0.46, 0.52)
	match season:
		"winter":
			water = Color(0.82, 0.88, 0.94)
		"autumn":
			water = Color(0.3, 0.38, 0.38)
	var segs := 18
	var below := at - Vector3(0, 1.0, 0)
	var old := lp.shade
	lp.shade = false
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := at + Vector3(cos(a0) * rx, 0.03, sin(a0) * rz)
		var p1 := at + Vector3(cos(a1) * rx, 0.03, sin(a1) * rz)
		lp.tri(at + Vector3(0, 0.03, 0), p0, p1, water.lightened(0.05 * sin(a0 * 2.0)), below)
	lp.shade = old
	for i in 22:
		var a := TAU * i / 22.0 + lp.rng.randf() * 0.1
		var p := at + Vector3(cos(a) * (rx + 0.08), 0.05, sin(a) * (rz + 0.08))
		var g := lp.rng.randf_range(0.5, 0.68)
		lp.blob(p, Vector3(lp.rng.randf_range(0.18, 0.28), lp.rng.randf_range(0.08, 0.14), lp.rng.randf_range(0.16, 0.24)), Color(g, g * 0.98, g * 0.94) if season != "winter" else SNOW, 2, 6)
	if season == "winter":
		return
	var reed := Color(0.36, 0.5, 0.2) if season != "autumn" else Color(0.6, 0.52, 0.28)
	for c in 3:
		var a := PI * 0.9 + c * 0.45
		var base := at + Vector3(cos(a) * rx * 0.8, 0, sin(a) * rz * 0.8)
		for i in 9:
			var tip := base + Vector3(lp.rng.randf_range(-0.2, 0.2), lp.rng.randf_range(0.7, 1.2), lp.rng.randf_range(-0.2, 0.2))
			lp.limb(base + Vector3(lp.rng.randf_range(-0.12, 0.12), 0, lp.rng.randf_range(-0.12, 0.12)), tip, 0.012, 0.004, reed, 3)
			if i % 3 == 0:
				lp.limb(tip.lerp(base, 0.2), tip.lerp(base, 0.05), 0.025, 0.025, Color(0.35, 0.22, 0.12), 4)
	if season == "spring" or season == "summer":
		for i in 6:
			var lpad := at + Vector3(lp.rng.randf_range(-rx * 0.6, rx * 0.6), 0.04, lp.rng.randf_range(-rz * 0.5, rz * 0.5))
			lp.blob(lpad, Vector3(0.2, 0.01, 0.2), Color(0.22, 0.48, 0.2), 1, 7)
			if i % 2 == 0:
				lp.blob(lpad + Vector3(0.04, 0.04, 0), Vector3(0.05, 0.035, 0.05), Color(0.98, 0.75, 0.85), 2, 5)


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
	# Our yard: a mailbox by the gate, bins out at the kerb, shrubs along the
	# side fences, and a hydrant down the street.
	var mail := Vector3(1.2, 0, fence_z + 0.4)
	lp.box(mail + Vector3(0, 0.55, 0), Vector3(0.08, 1.1, 0.08), Color(0.35, 0.26, 0.18))
	lp.box(mail + Vector3(0, 1.18, 0), Vector3(0.24, 0.22, 0.46), Color(0.16, 0.2, 0.3))
	lp.box(mail + Vector3(0.13, 1.25, -0.12), Vector3(0.02, 0.18, 0.04), Color(0.8, 0.12, 0.1))
	for k in 2:
		var bin := Vector3(-2.4 - k * 0.75, 0.12, road_near - 0.5)
		var bc := Color(0.18, 0.32, 0.2) if k == 0 else Color(0.2, 0.22, 0.3)
		lp.box(bin + Vector3(0, 0.5, 0), Vector3(0.6, 1.0, 0.7), bc)
		lp.box(bin + Vector3(0, 1.03, -0.02), Vector3(0.64, 0.06, 0.76), bc.darkened(0.2))
	var hyd := Vector3(9.5, 0.12, road_near - 0.4)
	lp.limb(hyd, hyd + Vector3(0, 0.6, 0), 0.11, 0.1, Color(0.8, 0.14, 0.1), 7)
	lp.blob(hyd + Vector3(0, 0.62, 0), Vector3(0.12, 0.08, 0.12), Color(0.8, 0.14, 0.1), 2, 7)
	lp.limb(hyd + Vector3(-0.16, 0.38, 0), hyd + Vector3(0.16, 0.38, 0), 0.05, 0.05, Color(0.8, 0.14, 0.1), 5)
	for side: float in [-1.0, 1.0]:
		var z := -h - 3.0
		while z < fence_z - 1.0:
			_bush(lp, Vector3(side * (h + 5.4), 0, z), lp.rng.randf_range(0.6, 0.9))
			z += lp.rng.randf_range(1.4, 2.4)
	for bx: float in [-room / 4.0 - 0.9, room / 4.0 + 1.0]:
		_bush(lp, Vector3(bx, 0, h + 0.75), 0.5)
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
	# Shutters beside the windows, in a colour per house.
	var shut: Color = [Color(0.16, 0.25, 0.4), Color(0.2, 0.32, 0.22), Color(0.12, 0.12, 0.13), Color(0.45, 0.18, 0.16)][lp.rng.randi() % 4]
	for row: float in [1.6, 4.4]:
		for col: float in [-3.2, -1.0, 1.0, 3.2]:
			if row < 2.0 and absf(col - 1.0) < 0.1:
				continue
			for sx: float in [-0.88, 0.88]:
				lp.box(pos + b * Vector3(col + sx, row, d / 2.0 + 0.05), Vector3(0.5, 1.4, 0.05), shut, yaw)
	# A garage on the side with its own roof, and shrubs along the front.
	var gar := pos + b * Vector3(w / 2.0 + 2.0, 0, 0.6)
	lp.box(gar + Vector3(0, 1.4, 0), Vector3(4.0, 2.8, 6.0), wall.darkened(0.05), yaw)
	lp.roof(gar + Vector3(0, 2.8, 0), 4.6, 6.6, 1.1, Color(0.3, 0.26, 0.26) if season != "winter" else SNOW, wall.darkened(0.05), yaw + PI / 2.0)
	lp.box(gar + b * Vector3(0, 1.1, 3.03), Vector3(3.0, 2.2, 0.06), Color(0.9, 0.9, 0.88), yaw)
	for gy in 4:
		lp.box(gar + b * Vector3(0, 0.3 + gy * 0.55, 3.07), Vector3(3.0, 0.03, 0.03), Color(0.75, 0.75, 0.74), yaw)
	for k in 4:
		_bush(lp, pos + b * Vector3(-4.2 + k * 1.6, 0, d / 2.0 + 0.7), lp.rng.randf_range(0.45, 0.7))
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
				# Some step back into a slimmer top.
				if lp.rng.randf() < 0.3 and fw > 16.0 and fd > 16.0:
					var up := lp.rng.randf_range(10.0, 28.0)
					lp.box(Vector3(c.x, top + 0.1, c.z), Vector3(fw, 0.2, fd), roof)
					_tower(st, Vector3(c.x - fw * 0.32, top, c.z - fd * 0.32), Vector3(fw * 0.64, up, fd * 0.64), col)
					top += up
					fw *= 0.64
					fd *= 0.64
				lp.box(Vector3(c.x, top + 0.1, c.z), Vector3(fw, 0.2, fd), roof)
				# A parapet, and a plant room, air handlers, a water tank or a mast.
				for e: float in [-1.0, 1.0]:
					# (On the roof slab and just inside its edge, the side ones
					# between the end ones: no two faces in one plane.)
					lp.box(Vector3(c.x, top + 0.7, c.z + e * (fd / 2.0 - 0.17)), Vector3(fw - 0.04, 1.0, 0.3), roof.lightened(0.05))
					lp.box(Vector3(c.x + e * (fw / 2.0 - 0.17), top + 0.7, c.z), Vector3(0.3, 1.0, fd - 0.04 - 0.6), roof.lightened(0.05))
				lp.box(Vector3(c.x + fw * 0.15, top + 1.2, c.z), Vector3(fw * 0.35, 2.2, fd * 0.3), roof.lightened(0.1))
				if dist < 260.0:
					var kit := Color(0.62, 0.63, 0.65).lerp(haze, clampf(dist / 700.0, 0.0, 0.75))
					for u in lp.rng.randi_range(1, 3):
						lp.box(Vector3(c.x - fw * 0.25 + u * 2.4, top + 0.8, c.z + fd * 0.25), Vector3(1.8, 1.4, 1.8), kit)
					var pick := lp.rng.randf()
					if pick < 0.25:
						var tank := Vector3(c.x - fw * 0.2, top + 0.2, c.z - fd * 0.2)
						for leg: Vector3 in [Vector3(-0.9, 0, -0.9), Vector3(0.9, 0, -0.9), Vector3(-0.9, 0, 0.9), Vector3(0.9, 0, 0.9)]:
							lp.limb(tank + leg, tank + leg + Vector3(0, 2.0, 0), 0.08, 0.08, Color(0.2, 0.2, 0.2), 4)
						lp.limb(tank + Vector3(0, 2.0, 0), tank + Vector3(0, 4.2, 0), 1.3, 1.3, Color(0.45, 0.32, 0.22).lerp(haze, 0.3), 8)
						lp.cone(tank + Vector3(0, 4.2, 0), 1.4, 0.9, Color(0.3, 0.26, 0.22).lerp(haze, 0.3), 8)
					elif pick < 0.4:
						lp.limb(Vector3(c.x, top, c.z), Vector3(c.x, top + lp.rng.randf_range(6.0, 14.0), c.z), 0.25, 0.06, Color(0.25, 0.25, 0.27), 4)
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
