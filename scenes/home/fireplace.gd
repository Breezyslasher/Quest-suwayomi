class_name Fireplace
extends Node3D
## A slate-stone fireplace with a log fire: a raised hearth, a mantel shelf
## and a chimney breast up to the ceiling. The flames sway and the firelight
## flickers. Origin on the floor at the wall, +Z into the room.

var width := 1.7
var depth := 0.6
var height := 3.0
var light: OmniLight3D

var _flames: Array[MeshInstance3D] = []
var _t := 0.0
var _base := 1.8


func _ready() -> void:
	var stone := Mats.pbr("castle_wall_slates", 1.0, Color(0.95, 0.9, 0.86))
	var wood := Mats.pbr("weathered_planks", 1.5, Color(0.6, 0.48, 0.38))
	var soot := Mats.lit(Color(0.045, 0.04, 0.035), 0.95)
	var s := Slabs.new()
	var hearth_h := 0.14
	var open_w := 0.85
	var open_h := 0.75
	var mantel_y := 1.2
	var pier := (width - open_w) / 2.0
	# Hearth stone in front, piers either side of the fire and a lintel over it.
	s.add(stone, Vector3(width + 0.4, hearth_h, depth + 0.45), Vector3(0, hearth_h / 2.0, (depth + 0.45) / 2.0))
	for side: float in [-1.0, 1.0]:
		s.add(stone, Vector3(pier, mantel_y - hearth_h, depth), Vector3(side * (open_w + pier) / 2.0, (hearth_h + mantel_y) / 2.0, depth / 2.0))
	var lintel_h := mantel_y - hearth_h - open_h
	s.add(stone, Vector3(open_w, lintel_h, depth), Vector3(0, mantel_y - lintel_h / 2.0, depth / 2.0))
	# The sooty back of the firebox.
	s.add(soot, Vector3(open_w, open_h, 0.08), Vector3(0, hearth_h + open_h / 2.0, 0.04))
	s.add(soot, Vector3(open_w, 0.01, depth - 0.08), Vector3(0, hearth_h + 0.005, depth / 2.0 + 0.04))
	# Mantel shelf, and the chimney breast up to the ceiling.
	s.add(wood, Vector3(width + 0.24, 0.09, depth + 0.14), Vector3(0, mantel_y + 0.045, (depth + 0.14) / 2.0))
	s.add(stone, Vector3(width - 0.3, height - mantel_y - 0.09, depth - 0.12), Vector3(0, (mantel_y + 0.09 + height) / 2.0, (depth - 0.12) / 2.0))
	s.build(self, "Fireplace")
	Mats.collider(self, Vector3(width, mantel_y, depth + 0.3), Vector3(0, mantel_y / 2.0, (depth + 0.3) / 2.0), 1)
	# Logs on the fire.
	var bark := Mats.pbr("bark_willow_02", 0.5, Color(0.55, 0.45, 0.38)).duplicate() as StandardMaterial3D
	bark.uv1_scale = Vector3(2, 1, 1)
	var embers := Mats.glow(Color(1.0, 0.35, 0.08), 3.0)
	Mats.box(self, Vector3(open_w - 0.15, 0.03, 0.3), Vector3(0, hearth_h + 0.02, depth * 0.5), embers)
	for i in 3:
		var wood_log := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.055
		cyl.bottom_radius = 0.06
		cyl.height = open_w - 0.2
		cyl.radial_segments = 8
		wood_log.mesh = cyl
		wood_log.material_override = bark
		wood_log.rotation = Vector3(0, [0.25, -0.3, 0.0][i], PI / 2.0)
		wood_log.position = Vector3(0, hearth_h + 0.07 + (0.08 if i == 2 else 0.0), depth * (0.42 if i == 0 else 0.58) + (0.0 if i < 2 else -0.05))
		add_child(wood_log)
	# Flames: crossed glowing quads that sway.
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flame_mat.albedo_texture = _flame_texture()
	flame_mat.albedo_color = Color(1.4, 1.1, 0.9)
	for i in 4:
		var f := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.28, 0.42)
		q.center_offset = Vector3(0, 0.21, 0)
		f.mesh = q
		f.material_override = flame_mat
		f.position = Vector3(-0.2 + i * 0.13, hearth_h + 0.1, depth * 0.5)
		f.rotation.y = [0.6, -0.5, 0.9, -0.8][i]
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(f)
		_flames.append(f)
	light = OmniLight3D.new()
	light.name = "Firelight"
	light.position = Vector3(0, 0.6, depth + 0.35)
	light.light_color = Color(1.0, 0.55, 0.25)
	light.omni_range = 4.5
	light.omni_attenuation = 1.3
	light.light_energy = _base
	add_child(light)


## A soft flame: hot white-yellow at the base fading to orange and nothing.
func _flame_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	g.set_color(1, Color(1.0, 0.25, 0.0, 0.0))
	g.add_point(0.45, Color(1.0, 0.5, 0.1, 0.8))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.85)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 96
	return t


## How bright the fire is (lower by day).
func set_strength(energy: float) -> void:
	_base = energy


func _process(delta: float) -> void:
	_t += delta
	for i in _flames.size():
		var f := _flames[i]
		var k := 0.8 + 0.25 * sin(_t * (7.0 + i * 1.7) + i) + 0.1 * sin(_t * 17.0 + i * 3.0)
		f.scale = Vector3(1.0 + 0.1 * sin(_t * 5.0 + i), k, 1.0)
	light.light_energy = _base * (0.85 + 0.1 * sin(_t * 9.0) + 0.07 * sin(_t * 23.0 + 1.0))
