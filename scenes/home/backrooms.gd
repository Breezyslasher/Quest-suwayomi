class_name Backrooms
extends Node3D
## The back rooms: a library that seems to go on for ever.
##   Level 0  mono-yellow wallpaper, damp carpet, a low ceiling of buzzing
##            fluorescent panels; your bookcases line a room whose doorways
##            open onto a maze of identical yellow rooms fading into haze.
##   Level 1  a dim concrete garage: pillars, pipes, puddles, caged bulbs,
##            crates, painted bays; three more bookcases (pick what's on them
##            by pointing at their signs, like the houses' upper floors).
## There are no stairs. You get down to Level 1 by "no-clipping": step onto
## the patch of floor that glitches, just outside the left-hand doorway, or
## sit in the chair half sunk into the corner. Level 1 has its own glitching
## puddle and a chair stuck in a pillar that send you back.
## (Level 1 is built above Level 0, so the houses' upper-floor machinery,
## upstairs bookcases and per-floor lights, works here too.)

const CEIL := 2.7
const L1_H := 3.4
const CELL := 4.0
## The maze reaches this far each way (and is walled there, in the haze).
const REACH := 26.0
## How long you sit in a clipping chair before it lets you through.
const SIT_SECONDS := 1.6

var home: HomeRoom
var s := 6.5
var h := 3.25
var u := HomeRoom.UPPER_Y
## Where each level's floor glitch is (on the floor, x/z).
var glitch0 := Rect2()
var glitch1 := Rect2()
## The clipping chairs: model -> the level it sends you to.
var chairs := {}
var level := 0
var _rng := RandomNumberGenerator.new()
var _armed := true
var _veil: MeshInstance3D
var _veil_mat: ShaderMaterial
var _veil_t := -1.0
var _going := Transform3D()
var _sent := false
var _sit_timer: SceneTreeTimer
var _flicker: Array = []  # [light, material, base energy]
var _preset := "evening"
var _tick := 0.0

static var _shaders := {}


## Build both levels for `room` (the home), `size` wide.
func build(room: HomeRoom, size: float) -> void:
	home = room
	s = size
	h = size / 2.0
	_rng.seed = 1977
	_level0()
	_level1()
	_make_veil()


## Where you arrive on Level 1 (falling through, facing its bookcases).
func level1_arrival() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, u, h - 1.6))


# ---------------------------------------------------------------- materials

static func shader(key: String, code: String) -> Shader:
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = code
		_shaders[key] = sh
	return _shaders[key]


static func _mat(key: String, code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader(key, code)
	return m


const NOISE := """
float h1(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n1(vec2 p){ vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(i), h1(i + vec2(1, 0)), f.x), mix(h1(i + vec2(0, 1)), h1(i + vec2(1, 1)), f.x), f.y); }
"""


## Mono-yellow wallpaper: faint stripes and a small repeating chevron,
## grimy at the foot, water-stained under the ceiling.
static func wallpaper() -> ShaderMaterial:
	return _mat("paper", """
shader_type spatial;
varying vec3 wp;
""" + NOISE + """
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment(){
	float u = wp.x + wp.z;
	vec3 base = vec3(0.80, 0.70, 0.36);
	float stripe = smoothstep(0.45, 0.5, abs(fract(u * 4.0) - 0.5)) * 0.06;
	vec2 cell = fract(vec2(u * 6.0, wp.y * 6.0)) - 0.5;
	float mark = smoothstep(0.12, 0.08, abs(abs(cell.x) + cell.y * 0.8 - 0.15)) * step(abs(cell.y), 0.2) * 0.07;
	vec3 col = base * (1.0 - stripe) * (1.0 - mark);
	float grime = smoothstep(0.9, 0.0, wp.y) * 0.25 + n1(vec2(u, wp.y) * 2.0) * 0.08;
	float stain = smoothstep(0.62, 0.7, n1(vec2(u * 0.6, wp.y * 1.2 + 3.0))) * smoothstep(1.8, 2.7, wp.y) * 0.16;
	col *= 1.0 - grime - stain;
	ALBEDO = col;
	ROUGHNESS = 0.9;
}
""")


## Damp, flattened carpet: speckled, darker in blotches (and glossier there).
static func carpet() -> ShaderMaterial:
	return _mat("carpet", """
shader_type spatial;
varying vec3 wp;
""" + NOISE + """
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment(){
	vec2 p = wp.xz;
	float speck = h1(floor(p * 220.0)) * 0.14;
	float blot = smoothstep(0.55, 0.75, n1(p * 0.35) * 0.7 + n1(p * 1.3) * 0.3);
	ALBEDO = vec3(0.62, 0.54, 0.30) * (0.92 - speck) * (1.0 - blot * 0.35);
	ROUGHNESS = mix(0.95, 0.55, blot);
}
""")


## Acoustic ceiling tiles in a grid of thin rails.
static func tiles() -> ShaderMaterial:
	return _mat("tiles", """
shader_type spatial;
varying vec3 wp;
""" + NOISE + """
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment(){
	vec2 g = wp.xz / 0.6;
	vec2 f = abs(fract(g) - 0.5);
	float rail = step(0.47, max(f.x, f.y));
	float pit = h1(floor(wp.xz * 90.0)) * 0.08;
	float tone = h1(floor(g)) * 0.06;
	ALBEDO = mix(vec3(0.82, 0.79, 0.66) * (1.0 - pit - tone), vec3(0.62, 0.6, 0.52), rail);
	ROUGHNESS = 0.95;
}
""")


## Bare concrete: cloudy, with shuttering lines on the walls and pillars,
## oil-stained on the floor.
static func concrete(floor_kind: bool) -> ShaderMaterial:
	var m := _mat("concrete", """
shader_type spatial;
uniform float is_floor = 0.0;
varying vec3 wp;
varying vec3 wn;
""" + NOISE + """
void vertex(){ wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment(){
	vec2 p = is_floor > 0.5 ? wp.xz : vec2(wp.x + wp.z, wp.y);
	float cloud = n1(p * 0.7) * 0.5 + n1(p * 3.1) * 0.3 + h1(floor(p * 160.0)) * 0.12;
	vec3 col = vec3(0.47, 0.47, 0.45) * (0.78 + cloud * 0.35);
	if (is_floor < 0.5) {
		col *= 1.0 - step(0.985, fract(wp.y / 1.2)) * 0.18;
	} else {
		float oil = smoothstep(0.6, 0.8, n1(p * 0.25 + 9.0));
		col *= 1.0 - oil * 0.45;
	}
	ALBEDO = col;
	ROUGHNESS = is_floor > 0.5 ? 0.75 : 0.92;
}
""")
	m.set_shader_parameter("is_floor", 1.0 if floor_kind else 0.0)
	return m


## A patch of floor that won't hold still: bands slide, pieces drop out into
## black, the surface twitches.
static func glitch(base: Color) -> ShaderMaterial:
	var m := _mat("glitch", """
shader_type spatial;
render_mode unshaded;
uniform vec3 base_col = vec3(0.62, 0.54, 0.30);
""" + NOISE + """
void vertex(){
	float t = floor(TIME * 14.0);
	VERTEX.y += (h1(vec2(floor(VERTEX.x * 6.0), t)) - 0.5) * 0.02;
}
void fragment(){
	float t = floor(TIME * 12.0);
	float band = floor(UV.y * 16.0);
	float r = h1(vec2(band, t));
	vec2 g = UV + vec2((r - 0.5) * 0.35 * step(0.55, r), 0.0);
	float edge = smoothstep(0.0, 0.22, min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y)));
	float hole = step(0.42, h1(floor(g * vec2(10.0, 7.0)) + t * 0.37));
	vec3 col = base_col * (0.8 + 0.4 * h1(floor(g * 60.0)));
	col = mix(col, vec3(0.005), hole * edge);
	col += vec3(0.25, 0.3, 0.35) * step(0.97, h1(vec2(band * 3.1, t))) * edge;
	ALBEDO = col;
}
""")
	m.set_shader_parameter("base_col", Vector3(base.r, base.g, base.b))
	return m


# ------------------------------------------------------------------- level 0

func _level0() -> void:
	var paper := wallpaper()
	var base := Mats.lit(Color(0.5, 0.42, 0.22), 0.7)
	var slabs := Slabs.new()
	var big := REACH * 2.0 + 2.0
	_plane(carpet(), Vector2(big, big), Vector3(0, 0, 0), false)
	Mats.collider(self, Vector3(big, 0.1, big), Vector3(0, -0.05, 0), 1)
	_plane(tiles(), Vector2(big, big), Vector3(0, CEIL, 0), true)
	# Between the floors (out of sight above the tiles).
	Mats.collider(self, Vector3(big, 0.1, big), Vector3(0, CEIL + 0.05, 0), 1)
	# The room: walls behind the bookcases (back and sides), doorways near
	# the front of each side and two in the front wall.
	var gap0 := h - 2.2
	var gap1 := h - 1.0
	_wall(slabs, paper, base, Vector3(-h, 0, -h - 0.075), Vector3(h, 0, -h - 0.075))
	for sx: float in [-1.0, 1.0]:
		var x := sx * (h + 0.075)
		_wall(slabs, paper, base, Vector3(x, 0, -h - 0.15), Vector3(x, 0, gap0))
		_wall(slabs, paper, base, Vector3(x, 0, gap1), Vector3(x, 0, h + 0.15))
	var z := h + 0.075
	_wall(slabs, paper, base, Vector3(-h - 0.15, 0, z), Vector3(-1.6, 0, z))
	_wall(slabs, paper, base, Vector3(-0.4, 0, z), Vector3(0.4, 0, z))
	_wall(slabs, paper, base, Vector3(1.6, 0, z), Vector3(h + 0.15, 0, z))
	# The maze beyond: partitions on a grid, often with a doorway, and the
	# odd pillar; none near the room, so its doorways lead somewhere.
	var keep := Rect2(-h - 2.6, -h - 2.6, s + 5.2, s + 5.2)
	var cells := int(REACH / CELL)
	for gx in range(-cells, cells):
		for gz in range(-cells, cells):
			for dir in 2:
				var a := Vector3(gx * CELL, 0, gz * CELL)
				var b := a + (Vector3(CELL, 0, 0) if dir == 0 else Vector3(0, 0, CELL))
				var mid := (a + b) / 2.0
				if keep.has_point(Vector2(mid.x, mid.z)) or _rng.randf() > 0.5:
					continue
				if _rng.randf() < 0.55:
					var d := (b - a).normalized()
					_wall(slabs, paper, base, a, a + d * 1.3)
					_wall(slabs, paper, base, a + d * 2.6, b)
				else:
					_wall(slabs, paper, base, a, b)
	for i in 50:
		var p := Vector3(_rng.randi_range(-cells, cells) * CELL, 0, _rng.randi_range(-cells, cells) * CELL)
		if not keep.has_point(Vector2(p.x, p.z)):
			_box(slabs, paper, Vector3(0.5, CEIL, 0.5), p + Vector3(0, CEIL / 2.0, 0))
	# The edge of it all (lost in the haze).
	for e: Array in [[Vector3(-REACH, 0, -REACH), Vector3(REACH, 0, -REACH)], [Vector3(-REACH, 0, REACH), Vector3(REACH, 0, REACH)], [Vector3(-REACH, 0, -REACH), Vector3(-REACH, 0, REACH)], [Vector3(REACH, 0, -REACH), Vector3(REACH, 0, REACH)]]:
		_wall(slabs, paper, base, e[0], e[1])
	slabs.build(self, "Level0")
	_panels()
	# Damp patches on the carpet.
	for st: Array in [[Vector3(0.9, 0, -0.8), 1.7], [Vector3(-h - 1.4, 0, 1.0), 2.4], [Vector3(2.2, 0, h + 2.2), 2.0]]:
		_stain(st[0], float(st[1]))
	# Down to Level 1: the floor that glitches, out of the left doorway, and
	# the chair half through the front-left corner.
	glitch0 = Rect2(-h - 2.3, (gap0 + gap1) / 2.0 - 0.7, 1.4, 1.4)
	_glitch_patch(glitch0, 0.006, Color(0.62, 0.54, 0.30))
	var chair := Mats.model(self, "painted_wooden_chair_01", Vector3(-h + 0.12, -0.2, h - 0.3), deg_to_rad(128.0))
	chair.rotation.z = deg_to_rad(14.0)
	chair.rotation.x = deg_to_rad(-9.0)
	chair.name = "ClippingChair0"
	_add_chair(chair, 1)


## Fluorescent panels every 2.4 m, a few dead; one near you flickers. The
## light itself: a handful of lamps over the room and a strong yellow
## ambient (it is evenly, relentlessly lit).
func _panels() -> void:
	var tube := Mats.glow(Color(1.0, 0.97, 0.85), 2.6)
	var dead := Mats.lit(Color(0.66, 0.65, 0.6), 0.4)
	var rim := Mats.lit(Color(0.62, 0.6, 0.52), 0.6)
	var flick := Mats.glow(Color(1.0, 0.97, 0.85), 2.6)
	var p_slabs := Slabs.new()
	var n := int(REACH / 2.4)
	for x in range(-n, n + 1):
		for z in range(-n, n + 1):
			var p := Vector3(x * 2.4 + 1.2, CEIL - 0.012, z * 2.4 + 0.6)
			var near := absf(p.x) < h and absf(p.z) < h
			var off := not near and _rng.randf() < 0.08
			var mat: Material = dead if off else tube
			if x == 0 and z == 1:
				mat = flick
			p_slabs.add(mat, Vector3(1.2, 0.02, 0.6), p)
			p_slabs.add(rim, Vector3(1.26, 0.012, 0.66), p + Vector3(0, 0.012, 0))
	p_slabs.build(self, "Panels")
	for lx: float in [-h / 2.0, h / 2.0]:
		for lz: float in [-h / 2.0, h / 2.0]:
			_light(Vector3(lx, CEIL - 0.2, lz), Color(1.0, 0.94, 0.74), 0.9, s * 0.75, 0)
	var fl := _light(Vector3(1.2, CEIL - 0.2, 3.0), Color(1.0, 0.94, 0.74), 0.5, 3.5, 0)
	_flicker.append([fl, flick, 0.5, 2.6])


# ------------------------------------------------------------------- level 1

func _level1() -> void:
	var floor_c := concrete(true)
	var wall_c := concrete(false)
	var dark := Mats.lit(Color(0.22, 0.22, 0.23), 0.6, 0.3)
	var yellow := Mats.lit(Color(0.85, 0.66, 0.12), 0.7)
	var big := REACH * 2.0 + 2.0
	_plane(floor_c, Vector2(big, big), Vector3(0, u, 0), false)
	Mats.collider(self, Vector3(big, 0.1, big), Vector3(0, u - 0.05, 0), 1)
	_plane(Mats.lit(Color(0.2, 0.2, 0.21), 0.9), Vector2(big, big), Vector3(0, u + L1_H, 0), true)
	var slabs := Slabs.new()
	# The room: concrete walls behind its three bookcases, open at the front.
	_box(slabs, wall_c, Vector3(s + 0.3, L1_H, 0.15), Vector3(0, u + L1_H / 2.0, -h - 0.075), true)
	for sx: float in [-1.0, 1.0]:
		var l := s - 2.4 + 0.15
		_box(slabs, wall_c, Vector3(0.15, L1_H, l), Vector3(sx * (h + 0.075), u + L1_H / 2.0, -h - 0.15 + l / 2.0), true)
	# Pillars on a grid, a yellow band at their feet; some low walls.
	var keep := Rect2(-h - 0.5, -h - 0.5, s + 1.0, s + 1.0)
	var cells := int(REACH / CELL)
	for gx in range(-cells, cells + 1):
		for gz in range(-cells, cells + 1):
			var p := Vector3(gx * CELL + 2.0, u, gz * CELL + 2.0)
			if keep.has_point(Vector2(p.x, p.z)):
				continue
			_box(slabs, wall_c, Vector3(0.6, L1_H, 0.6), p + Vector3(0, L1_H / 2.0, 0), true)
			slabs.add(yellow, Vector3(0.62, 0.5, 0.62), p + Vector3(0, 0.25, 0))
			if _rng.randf() < 0.18:
				var along := Vector3(CELL - 0.6, 0, 0) if _rng.randf() < 0.5 else Vector3(0, 0, CELL - 0.6)
				var mid := p + along / 2.0 + along.normalized() * 0.3
				var sz := Vector3(absf(along.x) + 0.2, 1.1, absf(along.z) + 0.2)
				_box(slabs, wall_c, sz, mid + Vector3(0, 0.55, 0), true)
	# Painted bays on the floor.
	for i in range(-cells, cells):
		for k: int in [-1, 1]:
			var x := i * 2.6
			if absf(x) < h + 1.0 and k == -1:
				continue
			slabs.add(yellow, Vector3(0.08, 0.004, 2.2), Vector3(x, u + 0.002, k * (h + 3.2)))
	# Crates and a pallet or two.
	var crate := Mats.pbr("weathered_planks", 1.0, Color(0.85, 0.75, 0.6))
	for c: Array in [[Vector3(h + 1.4, 0, -1.0), 0.9], [Vector3(h + 1.4, 0.9, -1.1), 0.7], [Vector3(-h - 1.6, 0, -2.6), 1.0], [Vector3(-3.0, 0, h + 3.4), 0.8], [Vector3(4.6, 0, h + 4.6), 1.1]]:
		var sz: float = c[1]
		_box(slabs, crate, Vector3(sz, sz, sz), (c[0] as Vector3) + Vector3(0, u + sz / 2.0, 0), true)
	# Ducts and pipes under the ceiling.
	for z0: float in [-2.0, 1.5, 5.5]:
		slabs.add(dark, Vector3(big, 0.28, 0.28), Vector3(0, u + L1_H - 0.3, z0))
	for x0: float in [-5.0, 3.0]:
		slabs.add(Mats.lit(Color(0.45, 0.3, 0.2), 0.5, 0.5), Vector3(0.12, 0.12, big), Vector3(x0, u + L1_H - 0.55, 0))
	slabs.build(self, "Level1")
	# Puddles.
	for pd: Array in [[Vector3(1.0, 0, 0.4), Vector2(1.6, 0.9)], [Vector3(-h - 2.0, 0, h - 0.5), Vector2(2.2, 1.2)], [Vector3(5.5, 0, -4.0), Vector2(1.4, 1.4)]]:
		_puddle(Vector3((pd[0] as Vector3).x, u + 0.004, (pd[0] as Vector3).z), pd[1])
	# A painted level number on the pillar by the room.
	var plate := Mats.label(self, "LEVEL 1", 0.0024, Color(0.85, 0.66, 0.12), Vector3(0, u + 3.0, -h + 0.002), 128)
	plate.modulate.a = 0.85
	# Caged bulbs, dim, one failing.
	var cage := Mats.glow(Color(1.0, 0.85, 0.6), 3.0)
	var bulbs := Slabs.new()
	var spots: Array[Vector3] = [Vector3(-h / 2.0, 0, -h / 2.0), Vector3(h / 2.0, 0, -h / 2.0), Vector3(0, 0, h / 2.0), Vector3(-h - 3.0, 0, 2.0), Vector3(h + 3.0, 0, 3.0)]
	for i in spots.size():
		var at := spots[i] + Vector3(0, u + L1_H - 0.45, 0)
		bulbs.add(cage, Vector3(0.12, 0.16, 0.12), at)
		bulbs.add(dark, Vector3(0.02, 0.4, 0.02), at + Vector3(0, 0.28, 0))
		var l := _light(at - Vector3(0, 0.1, 0), Color(1.0, 0.82, 0.58), 1.1 if i < 3 else 0.7, 6.5, 1)
		if i == 2:
			_flicker.append([l, null, 1.1, 0.0])
	bulbs.build(self, "Bulbs")
	# Back up: the leaking puddle that glitches, and the chair stuck in a
	# pillar.
	glitch1 = Rect2(h + 1.2, h - 2.0, 1.3, 1.3)
	_glitch_patch(glitch1, u + 0.006, Color(0.3, 0.3, 0.32))
	var chair := Mats.model(self, "painted_wooden_chair_01", Vector3(-h - 1.75, u - 0.1, h - 1.9), deg_to_rad(-62.0))
	chair.rotation.z = deg_to_rad(-11.0)
	chair.name = "ClippingChair1"
	_add_chair(chair, 0)


# ------------------------------------------------------------------- pieces

func _plane(mat: Material, size: Vector2, at: Vector3, down: bool) -> void:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	pm.flip_faces = down
	m.mesh = pm
	m.position = at
	m.material_override = mat
	add_child(m)


## A wall from a to b (on the floor), full height, solid, with a scuffed
## base board.
func _wall(slabs: Slabs, mat: Material, base: Material, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var mid := (a + b) / 2.0
	var along_x := absf(d.x) > absf(d.z)
	var l := d.length()
	var size := Vector3(l, CEIL, 0.15) if along_x else Vector3(0.15, CEIL, l)
	_box(slabs, mat, size, mid + Vector3(0, CEIL / 2.0, 0), true)
	slabs.add(base, Vector3(l - 0.002, 0.1, 0.17) if along_x else Vector3(0.17, 0.1, l - 0.002), mid + Vector3(0, 0.05, 0))


func _box(slabs: Slabs, mat: Material, size: Vector3, at: Vector3, solid: bool = true) -> void:
	slabs.add(mat, size, at)
	if solid:
		Mats.collider(self, size, at, 1)


func _light(at: Vector3, col: Color, energy: float, reach: float, on_level: int) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.2
	l.shadow_enabled = false
	l.position = at
	l.set_meta("base", energy)
	add_child(l)
	if on_level == 0:
		home._lower_lights.append(l)
	else:
		home._upper_lights.append(l)
	home._ceiling_lights.append(l)
	return l


func _stain(at: Vector3, r: float) -> void:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2(r, r * 0.7)
	m.mesh = q
	m.position = at + Vector3(0, 0.003, 0)
	m.rotation.y = _rng.randf() * TAU
	m.material_override = _mat("stain", """
shader_type spatial;
render_mode blend_mix, depth_draw_never;
void fragment(){
	float d = length((UV - 0.5) * vec2(1.0, 1.3)) * 2.0;
	ALBEDO = vec3(0.30, 0.25, 0.12);
	ALPHA = smoothstep(1.0, 0.4, d) * 0.4;
	ROUGHNESS = 0.4;
}
""")
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func _puddle(at: Vector3, size: Vector2) -> void:
	var m := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = size
	m.mesh = q
	m.position = at
	m.rotation.y = _rng.randf() * TAU
	m.material_override = _mat("puddle", """
shader_type spatial;
render_mode blend_mix, depth_draw_never;
""" + NOISE + """
void fragment(){
	vec2 c = (UV - 0.5) * 2.0;
	float d = length(c) + (n1(UV * 5.0) - 0.5) * 0.5;
	ALBEDO = vec3(0.12, 0.12, 0.13);
	ALPHA = smoothstep(0.95, 0.7, d) * 0.35;
	ROUGHNESS = 0.04;
	METALLIC = 0.2;
	SPECULAR = 0.9;
}
""")
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func _glitch_patch(r: Rect2, y: float, col: Color) -> void:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = r.size
	pm.subdivide_width = 12
	pm.subdivide_depth = 12
	m.mesh = pm
	m.name = "Glitch"
	m.position = Vector3(r.get_center().x, y, r.get_center().y)
	m.material_override = glitch(col)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func _add_chair(chair: Node3D, to_level: int) -> void:
	var seat := Seat.add(chair)
	chairs[chair] = to_level
	seat.pressed.connect(func() -> void:
		var t := get_tree().create_timer(SIT_SECONDS)
		_sit_timer = t
		t.timeout.connect(func() -> void:
			# Still sitting there (not up again and gone)?
			var cam := get_viewport().get_camera_3d()
			if cam == null or _sit_timer != t or _veil_t >= 0.0:
				return
			var d := cam.global_position - chair.global_position
			if Vector2(d.x, d.z).length() < 0.9 and absf(d.y) < 1.6:
				_slip(to_level)))


# ------------------------------------------------------------ getting through

## The glitch closing over your eyes: a sphere round the head, drawn over
## everything.
func _make_veil() -> void:
	_veil = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sm.flip_faces = true
	_veil.mesh = sm
	_veil_mat = _mat("veil", """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, blend_mix;
uniform float amount = 0.0;
""" + NOISE + """
void fragment(){
	float t = floor(TIME * 24.0);
	float band = floor(SCREEN_UV.y * 36.0);
	float r = h1(vec2(band, t));
	vec2 g = SCREEN_UV + vec2((r - 0.5) * 0.2, 0.0);
	float block = h1(floor(g * vec2(14.0, 9.0)) + t);
	vec3 col = mix(vec3(0.82, 0.72, 0.3), vec3(0.01), step(0.45, block));
	col *= 0.75 + 0.25 * step(0.5, fract(SCREEN_UV.y * 240.0));
	ALBEDO = col;
	ALPHA = clamp(amount * (0.55 + 0.6 * r), 0.0, 1.0);
}
""")
	_veil.material_override = _veil_mat
	_veil_mat.render_priority = 120
	_veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_veil.visible = false


## Through the floor (or the chair) to the other level.
func _slip(to_level: int) -> void:
	_going = level1_arrival() if to_level == 1 else home.start_transform()
	_veil_t = 0.0
	_sent = false
	_armed = false
	var cam := get_viewport().get_camera_3d()
	if cam != null and _veil.get_parent() != cam:
		if _veil.get_parent() != null:
			_veil.get_parent().remove_child(_veil)
		cam.add_child(_veil)
	_veil.visible = cam != null


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var p := cam.global_position - global_position
		var lv := 1 if p.y > u + 0.4 else 0
		if lv != level:
			level = lv
			_apply_env()
		var here := Vector2(p.x, p.z)
		var inside := (glitch0 if level == 0 else glitch1).has_point(here)
		if _veil_t < 0.0:
			if inside and _armed:
				_slip(1 - level)
			elif not inside:
				_armed = true
	if _veil_t >= 0.0:
		_veil_t += delta
		var a := clampf(_veil_t / 0.35, 0.0, 1.0) if _veil_t < 0.45 else clampf(1.0 - (_veil_t - 0.45) / 0.7, 0.0, 1.0)
		_veil_mat.set_shader_parameter("amount", a)
		if _veil_t >= 0.4 and not _sent:
			_sent = true
			home.noclip.emit(global_transform * _going)
		if _veil_t > 1.2:
			_veil_t = -1.0
			_veil.visible = false
	# The failing lights.
	_tick += delta
	if _tick > 0.06:
		_tick = 0.0
		for f: Array in _flicker:
			var on := _rng.randf() > (0.18 if _rng.randf() < 0.3 else 0.02)
			var l := f[0] as OmniLight3D
			l.light_energy = float(f[2]) * _strength() * (1.0 if on else 0.1)
			if f[1] != null:
				(f[1] as StandardMaterial3D).emission_energy_multiplier = float(f[3]) if on else 0.2


func _strength() -> float:
	return 0.55 if _preset == "lamp" else 1.0


## The light: there is no day or night down here, but "lamp" (night) is
## after hours, dimmer.
func apply_lighting(preset: String, env: Environment) -> void:
	_preset = preset
	for l: Light3D in home._ceiling_lights:
		l.light_energy = float(l.get_meta("base", 1.0)) * _strength()
	env.sky = null
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_sky_affect = 1.0
	_apply_env()


func _apply_env() -> void:
	if home == null or home._home_env == null:
		return
	var env := home._home_env
	var k := _strength()
	if level == 0:
		env.background_color = Color(0.62, 0.56, 0.32) * k
		env.ambient_light_color = Color(1.0, 0.93, 0.66)
		env.ambient_light_energy = 0.55 * k
		env.fog_light_color = Color(0.78, 0.71, 0.44) * k
		env.fog_density = 0.028
	else:
		env.background_color = Color(0.1, 0.11, 0.12) * k
		env.ambient_light_color = Color(0.72, 0.74, 0.78)
		env.ambient_light_energy = 0.28 * k
		env.fog_light_color = Color(0.16, 0.17, 0.19) * k
		env.fog_density = 0.06
