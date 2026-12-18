class_name Slabs
extends RefCounted
## Builds furniture and rooms out of boxes, merged into one mesh per
## material: a bookcase of thirty parts is then a couple of draw calls.
## Texture coordinates are in metres (along each face's longer side, so wood
## grain runs the length of a board), for Mats.pbr's tiled textures.
##
##   var s := Slabs.new()
##   s.add(wood, Vector3(1, 0.02, 0.3), Vector3(0, 0.5, 0))
##   s.build(parent)

var _tools := {}  # Material -> SurfaceTool
var _order: Array[Material] = []
var _boxes: Array = []  # [size, pos, basis] of every box, for collide()


## A box of `size`, centred at `pos` (rotated by `basis`), in `material`.
## `color` goes on the vertices (for a material that uses vertex colour, so
## many differently coloured boxes can share one mesh).
func add(material: Material, size: Vector3, pos: Vector3, basis: Basis = Basis.IDENTITY, color: Color = Color.WHITE) -> void:
	if not _tools.has(material):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[material] = st
		_order.append(material)
	var st: SurfaceTool = _tools[material]
	_boxes.append([size, pos, basis])
	var h := size / 2.0
	# Each face: normal axis, and its two in-plane axes.
	for axis in 3:
		for sgn: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sgn
			var a := (axis + 1) % 3
			var b := (axis + 2) % 3
			# u along the face's longer side.
			if size[b] > size[a]:
				var t := a
				a = b
				b = t
			var ua := Vector3.ZERO
			ua[a] = 1.0
			var vb := Vector3.ZERO
			vb[b] = 1.0
			var corners: Array[Vector3] = []
			var uvs: Array[Vector2] = []
			for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p: Vector3 = n * h[axis] + ua * h[a] * c.x + vb * h[b] * c.y
				corners.append(p)
				uvs.append(Vector2(p[a] + pos[a], -(p[b] + pos[b])))
			# Wind the face clockwise as seen from outside (Godot's front
			# faces are clockwise), so the outside is drawn, not the inside.
			var order: Array[int] = [0, 1, 2, 0, 2, 3]
			if (ua.cross(vb)).dot(n) > 0.0:
				order = [0, 2, 1, 0, 3, 2]
			var wn := (basis * n).normalized()
			for i in order:
				st.set_normal(wn)
				st.set_color(color)
				st.set_uv(uvs[i])
				st.add_vertex(pos + basis * corners[i])


## The mesh of everything added so far, for a single material.
func mesh() -> ArrayMesh:
	var st: SurfaceTool = _tools[_order[0]]
	st.generate_tangents()
	return st.commit()


## Make the meshes (one MeshInstance3D per material) under `parent`.
func build(parent: Node3D, name: String = "Slabs") -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for i in _order.size():
		var mat := _order[i]
		var st: SurfaceTool = _tools[mat]
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = "%s%d" % [name, i]
		mi.mesh = st.commit()
		mi.material_override = mat
		parent.add_child(mi)
		out.append(mi)
	return out


## Make every box solid (one body, a box shape each) under `parent`, so
## things land on each shelf and board rather than on a block round it.
func collide(parent: Node3D, layer: int = 1, name: String = "Solid") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = layer
	body.collision_mask = 0
	for b: Array in _boxes:
		var size: Vector3 = b[0]
		if size.x < 0.004 or size.y < 0.004 or size.z < 0.004:
			continue  # trims and inlays: nothing to bump into
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		shape.transform = Transform3D(b[2], b[1])
		body.add_child(shape)
	parent.add_child(body)
	return body
