class_name Mats
## Shared materials, built once. Procedural so the app ships no texture files.

static var _cache := {}


static func lit(color: Color, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var key := "lit:%s:%.2f:%.2f" % [color.to_html(), roughness, metallic]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	_cache[key] = m
	return m


## Unshaded: pages, covers and signs read the same under any room lighting.
static func flat(color: Color = Color.WHITE, texture: Texture2D = null) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if texture != null:
		m.albedo_texture = texture
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## Wood with a little procedural grain.
static func wood(base: Color, scale: Vector3 = Vector3(1, 1, 1)) -> StandardMaterial3D:
	var key := "wood:%s:%s" % [base.to_html(), scale]
	if _cache.has(key):
		return _cache[key]
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = 0.02
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	var ramp := Gradient.new()
	ramp.set_color(0, base.darkened(0.25))
	ramp.set_color(1, base.lightened(0.12))
	tex.color_ramp = ramp
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.65
	m.uv1_scale = scale
	m.uv1_triplanar = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


static func glow(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


## A box as a mesh instance, positioned by its centre.
static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = box_mesh(size)
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


## One shared mesh per size: hundreds of books reuse a handful of meshes
## instead of each uploading its own.
static func box_mesh(size: Vector3) -> BoxMesh:
	var key := "box:%.4f:%.4f:%.4f" % [size.x, size.y, size.z]
	if not _cache.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_cache[key] = mesh
	return _cache[key]


static func quad_mesh(size: Vector2) -> QuadMesh:
	var key := "quad:%.4f:%.4f" % [size.x, size.y]
	if not _cache.has(key):
		var mesh := QuadMesh.new()
		mesh.size = size
		_cache[key] = mesh
	return _cache[key]


## A static collision box on the given physics layer.
static func collider(parent: Node3D, size: Vector3, pos: Vector3, layer: int = 1) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)
	return body


static func label(parent: Node3D, text: String, pixel_size: float, color: Color, pos: Vector3 = Vector3.ZERO, font_size: int = 48) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.pixel_size = pixel_size
	l.font_size = font_size
	l.modulate = color
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.position = pos
	# Mipmapped and anisotropic: text far away or at a slant stays smooth
	# instead of breaking into crawling pixels.
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	parent.add_child(l)
	return l
