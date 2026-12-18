class_name Mats
## Shared materials, built once: plain colours, and tiled PBR textures from
## assets/textures (see tools/fetch_assets.py).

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


## A tiled PBR material from assets/textures/<name>: colour, OpenGL normal
## map, and ambient occlusion / roughness / metal packed in one image.
## `tile` is how many metres one copy of the texture covers; use it on
## Slabs meshes (their texture coordinates are in metres).
static func pbr(name: String, tile: float = 1.0, tint: Color = Color.WHITE, normal_strength: float = 1.0) -> StandardMaterial3D:
	var key := "pbr:%s:%.3f:%s:%.2f" % [name, tile, tint.to_html(), normal_strength]
	if _cache.has(key):
		return _cache[key]
	var dir := "res://assets/textures/%s/" % name
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(dir + "diff.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(dir + "nor_gl.jpg")
	m.normal_scale = normal_strength
	var arm: Texture2D = load(dir + "arm.jpg")
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_scale = Vector3(1.0 / tile, 1.0 / tile, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.set_meta("metres", true)  # Mats.box gives it a mesh tiled in metres
	_cache[key] = m
	return m


## One image (assets/textures/<path>) tiled every `tile` metres, for Slabs
## and Mats.box (like pbr, without normal or roughness maps).
static func image(path: String, tile: float = 1.0, roughness: float = 0.8, tint: Color = Color.WHITE) -> StandardMaterial3D:
	var key := "image:%s:%.3f:%.2f:%s" % [path, tile, roughness, tint.to_html()]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/textures/" + path)
	m.albedo_color = tint
	m.roughness = roughness
	m.uv1_scale = Vector3(1.0 / tile, 1.0 / tile, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.set_meta("metres", true)
	_cache[key] = m
	return m


## A picture on a flat panel (unshaded: murals and banners read the same
## under any light), `size` metres, facing +Z at `pos`.
static func picture(parent: Node3D, path: String, size: Vector2, pos: Vector3, yaw: float = 0.0, transparent: bool = false) -> MeshInstance3D:
	var key := "picture:%s:%s" % [path, transparent]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = load("res://assets/textures/" + path)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if transparent:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.5
		_cache[key] = m
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = _cache[key]
	mi.position = pos
	mi.rotation.y = yaw
	parent.add_child(mi)
	return mi


## A box mesh whose texture coordinates are in metres (for pbr materials).
static func slab_mesh(size: Vector3) -> Mesh:
	var key := "slab:%.4f:%.4f:%.4f" % [size.x, size.y, size.z]
	if not _cache.has(key):
		var s := Slabs.new()
		s.add(StandardMaterial3D.new(), size, Vector3.ZERO)
		_cache[key] = s.mesh()
	return _cache[key]


## A soft dark patch on the floor under furniture. The headset draws no
## real-time shadows, and without one where a thing meets the floor it looks
## like it hovers. `size` is the footprint; the shadow fades out past it.
static func contact_shadow(parent: Node3D, size: Vector2, pos: Vector3, round: bool = false, strength: float = 0.55) -> MeshInstance3D:
	var key := "shadow:%s:%.2f" % [round, strength]
	if not _cache.has(key):
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, strength))
		g.set_color(1, Color(0, 0, 0, 0))
		g.add_point(0.45, Color(0, 0, 0, strength * 0.85))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.width = 128
		tex.height = 128
		tex.fill = GradientTexture2D.FILL_RADIAL if round else GradientTexture2D.FILL_SQUARE
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = tex
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_cache[key] = m
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadow"
	var q := PlaneMesh.new()
	# Wider than the footprint, so the dark part sits under it and fades out round it.
	q.size = size + Vector2(0.3, 0.3)
	mi.mesh = q
	mi.material_override = _cache[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A centimetre up: far enough above the floor never to flicker with it.
	mi.position = pos + Vector3(0, 0.008, 0)
	parent.add_child(mi)
	return mi


## A woven rug (assets/textures/rugs/<name>.jpg, drawn by tools/make_rugs.py)
## lying on the floor centred at `pos`, `size` metres across (3:2).
## A thin pile under the patterned top gives it an edge; the top sits 2 mm
## above the pile so the two never flicker.
static func rug(parent: Node3D, name: String, size: Vector2, pos: Vector3, edge: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Rug"
	root.position = pos
	parent.add_child(root)
	box(root, Vector3(size.x - 0.004, 0.01, size.y - 0.004), Vector3(0, 0.005, 0), lit(edge, 1.0))
	var key := "rug:" + name
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/textures/rugs/%s.jpg" % name)
		m.roughness = 1.0
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_cache[key] = m
	var top := MeshInstance3D.new()
	top.name = "Top"
	var q := PlaneMesh.new()
	q.size = size
	top.mesh = q
	top.material_override = _cache[key]
	top.position = Vector3(0, 0.012, 0)
	root.add_child(top)
	return root


## A Poly Haven model from assets/models/<name>, standing on y = 0 under
## `parent` at `pos`, turned `yaw` radians. Things that stand on something
## get a contact shadow under them (`grounded` false for hanging things).
static func model(parent: Node3D, name: String, pos: Vector3, yaw: float = 0.0, scale: float = 1.0, grounded: bool = true) -> Node3D:
	var scene: PackedScene = load("res://assets/models/%s/%s.gltf" % [name, name])
	var n := scene.instantiate() as Node3D
	n.name = name
	n.position = pos
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scale
	parent.add_child(n)
	_fix_glass(n)
	if grounded:
		solid(n)
	if grounded:
		var b := bounds(n)
		var fp := Vector2(b.size.x, b.size.z)
		contact_shadow(parent, fp * 0.95, Vector3(b.get_center().x, pos.y, b.get_center().z), absf(fp.x - fp.y) < 0.1 * maxf(fp.x, fp.y))
	return n


## Shapes made from meshes, shared by every copy of a model.
static var _shapes := {}
## Above this many triangles a mesh collides as its bounding box (leafy
## plants): their detail isn't worth the physics, and wrapping it in a hull
## would stall the headset while the room builds.
const EXACT_TRIS := 20000


## Make a model solid in its own shape: books land on seats, shelves and
## table tops and fall between chair legs, and you can't walk through it.
static func solid(root: Node3D, layer: int = 1) -> void:
	var meshes: Array[MeshInstance3D] = []
	var tris := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		meshes.append(mi)
		tris += _tri_count(mi.mesh)
	var exact := tris <= EXACT_TRIS
	for mi in meshes:
		var key := [mi.mesh, exact]
		if not _shapes.has(key):
			if exact:
				var tri := mi.mesh.create_trimesh_shape()
				# Some models' surfaces face inwards (drawn two-sided): solid
				# from both sides, or a book falls through the table top.
				tri.backface_collision = true
				_shapes[key] = tri
			else:
				var box := BoxShape3D.new()
				var aabb := mi.mesh.get_aabb()
				box.size = aabb.size
				_shapes[key] = [box, aabb.get_center()]
		var body := StaticBody3D.new()
		body.name = "Solid"
		body.collision_layer = layer
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var made: Variant = _shapes[key]
		if made is Array:
			shape.shape = made[0]
			shape.position = made[1]
		else:
			shape.shape = made
		body.add_child(shape)
		mi.add_child(body)


static func _tri_count(mesh: Mesh) -> int:
	var am := mesh as ArrayMesh
	if am == null:
		return EXACT_TRIS + 1  # not an ArrayMesh: don't pay to look
	var tris := 0
	for i in am.get_surface_count():
		var n := am.surface_get_array_index_len(i)
		tris += (n if n > 0 else am.surface_get_array_len(i)) / 3
	return tris


## Glass comes as a texture whose see-through part (alpha) the JPEG can't
## carry: make it clear glass instead of a black solid.
static func _fix_glass(root: Node) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			if mat != null and mat.resource_name.to_lower().contains("glass"):
				var g := StandardMaterial3D.new()
				g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				g.albedo_color = Color(0.92, 0.94, 0.9, 0.18)
				g.roughness = 0.05
				g.metallic_specular = 0.9
				mi.set_surface_override_material(i, g)


## The model's bounds in its parent's space (for sitting things on it).
static func bounds(node: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var t := node.get_parent_node_3d().global_transform.affine_inverse() * m.global_transform
		var box := t * m.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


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
	mi.mesh = slab_mesh(size) if material != null and material.has_meta("metres") else box_mesh(size)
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
