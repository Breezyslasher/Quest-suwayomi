class_name HouseOutside
extends RefCounted
## The outside of the library houses with stairs (the treehouse dresses its
## own): a skin of brick, white clapboard or concrete panels over the walls,
## its windows set back in it with sills and heads, a stone plinth, a band
## between the floors, and a roof on top: clay or slate tiles on a gable
## with a chimney, gutters and downpipes, or the penthouse's parapet. The
## study and the family house get a front door with steps where the garden
## path and the front walk arrive.
##
## Texture coordinates are world metres, horizontal along a wall, so brick
## courses and boards run level everywhere (Slabs turns them on narrow
## pieces). One mesh per material.

## How far the skin stands proud of the walls' outer faces.
const SKIN := 0.12
## The roof's pitch, and how far its eaves and gable ends overhang.
const PITCH := deg_to_rad(32.0)
const EAVES := 0.45
const VERGE := 0.3

var theme := ""
var season := "summer"
var s := 6.5
var h := 3.25
## The skin's outer faces: x and z = ±face.
var face := 3.47
## Where the walls stop under the roof.
var top := 5.75
var _parent: Node3D
var _tools := {}  # Material -> SurfaceTool
var _order: Array[Material] = []
## Materials whose texture runs the other way (the siding's boards are
## upright in the image; on the house they run level).
var _turned: Array[Material] = []


## Dress the house `theme` of `size` under `parent` (snow on its roof in
## winter).
static func build(parent: Node3D, theme_name: String, size: float, season_name: String = "summer") -> void:
	var b := HouseOutside.new()
	b.season = season_name
	b._build(parent, theme_name, size)


## Does this house get a pitched roof (so it needs no flat one)?
static func pitched(theme_name: String) -> bool:
	return theme_name in ["study", "suburban"]


func _build(parent: Node3D, theme_name: String, size: float) -> void:
	_parent = parent
	theme = theme_name
	s = size
	h = s / 2.0
	face = h + 0.1 + SKIN
	top = HomeRoom.UPPER_Y + HomeRoom.UPPER_H + 0.12
	var skin: Material
	var trim: Material
	var stone: Material = Mats.pbr("stone_wall_02", 1.6, Color(0.92, 0.9, 0.86))
	var bottom := -0.35
	match theme:
		"study":
			skin = Mats.pbr("red_brick_03", 1.4)
			trim = Mats.lit(Color(0.8, 0.76, 0.68), 0.85)
		"suburban":
			skin = Mats.pbr("white_planks_clean", 1.6, Color(0.97, 0.97, 0.95))
			_turned.append(skin)
			trim = Mats.lit(Color(0.95, 0.95, 0.93), 0.6)
		_:
			skin = Mats.pbr("concrete_tile_facade", 3.0, Color(0.72, 0.72, 0.74))
			trim = Mats.lit(Color(0.07, 0.07, 0.08), 0.35, 0.6)
			bottom = -0.12
	var holes := _openings()
	_skin(skin, holes, bottom)
	_surrounds(trim, holes)
	# The band between the floors, and (on the ground) a plinth.
	_ring(trim, HomeRoom.WALL_H - 0.02, HomeRoom.UPPER_Y + 0.1, 0.05)
	if theme != "penthouse":
		_ring(stone, bottom, 0.38, 0.04)
		_corners(trim)
		_door(trim, stone)
		_roof(skin, trim)
	else:
		_parapet(trim, skin)
	for mat in _order:
		var st: SurfaceTool = _tools[mat]
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = "Outside%d" % _order.find(mat)
		mi.mesh = st.commit()
		mi.material_override = mat
		_parent.add_child(mi)


# ------------------------------------------------------------------ walls

## Every window and door of both floors, as [wall, a0, a1, y0, y1, style]
## (walls 0 back, 1 front, 2 left, 3 right; `a` along the wall as the
## room lays it out: +x on the back and front, -z on the sides).
func _openings() -> Array:
	var out: Array = []
	for o: Array in RoomTheme.openings(theme, s):
		out.append([int(o[0]), float(o[1]) - float(o[2]) / 2.0, float(o[1]) + float(o[2]) / 2.0, float(o[3]), float(o[3]) + float(o[4]), str(o[5])])
	for o: Array in RoomTheme.upper_openings(theme, s):
		var y0: float = HomeRoom.UPPER_Y + float(o[3])
		out.append([int(o[0]), float(o[1]) - float(o[2]) / 2.0, float(o[1]) + float(o[2]) / 2.0, y0, y0 + float(o[4]), str(o[5])])
	return out


## A wall's outer plane: where `a` = 0 is, which way `a` runs, which way is
## out, and how far it reaches along (to the corners).
func _wall_frame(wi: int) -> Dictionary:
	match wi:
		0:
			return {"o": Vector3(0, 0, -face), "along": Vector3(1, 0, 0), "out": Vector3(0, 0, -1), "reach": face}
		1:
			return {"o": Vector3(0, 0, face), "along": Vector3(1, 0, 0), "out": Vector3(0, 0, 1), "reach": face}
		2:
			return {"o": Vector3(-face, 0, 0), "along": Vector3(0, 0, -1), "out": Vector3(-1, 0, 0), "reach": face}
	return {"o": Vector3(face, 0, 0), "along": Vector3(0, 0, -1), "out": Vector3(1, 0, 0), "reach": face}


## The skin: each wall's face cut into a grid by its openings' edges, every
## cell outside an opening drawn (merged along each row), the openings'
## reveals lined back to the wall, and the corners' ends capped.
func _skin(mat: Material, holes: Array, bottom: float) -> void:
	for wi in 4:
		var f := _wall_frame(wi)
		var o: Vector3 = f.o
		var along: Vector3 = f.along
		var out: Vector3 = f.out
		var reach: float = f.reach
		var mine: Array = holes.filter(func(p: Array) -> bool: return int(p[0]) == wi)
		var xs: Array[float] = [-reach, reach]
		var ys: Array[float] = [bottom, top]
		for p: Array in mine:
			xs.append(clampf(float(p[1]), -reach, reach))
			xs.append(clampf(float(p[2]), -reach, reach))
			ys.append(clampf(float(p[3]), bottom, top))
			ys.append(clampf(float(p[4]), bottom, top))
		xs.sort()
		ys.sort()
		for j in ys.size() - 1:
			var y0 := ys[j]
			var y1 := ys[j + 1]
			if y1 - y0 < 0.001:
				continue
			var run_start := NAN
			for i in xs.size() - 1:
				var x0 := xs[i]
				var x1 := xs[i + 1]
				if x1 - x0 < 0.001:
					continue
				var cx := (x0 + x1) / 2.0
				var cy := (y0 + y1) / 2.0
				var open := mine.any(func(p: Array) -> bool: return cx > float(p[1]) and cx < float(p[2]) and cy > float(p[3]) and cy < float(p[4]))
				if not open and is_nan(run_start):
					run_start = x0
				if open and not is_nan(run_start):
					_wall_quad(mat, o, along, out, run_start, x0, y0, y1)
					run_start = NAN
			if not is_nan(run_start):
				_wall_quad(mat, o, along, out, run_start, xs[xs.size() - 1], y0, y1)
		# Reveals: the skin's depth round each opening.
		for p: Array in mine:
			var a0: float = p[1]
			var a1: float = p[2]
			var y0: float = maxf(float(p[3]), bottom)
			var y1: float = minf(float(p[4]), top)
			var back := -out * SKIN
			var c0 := o + along * a0
			var c1 := o + along * a1
			if y0 > bottom + 0.001:
				_quad(mat, c0 + Vector3(0, y0, 0), c1 + Vector3(0, y0, 0), c1 + back + Vector3(0, y0, 0), c0 + back + Vector3(0, y0, 0), Vector3.UP)
			_quad(mat, c0 + Vector3(0, y1, 0), c1 + Vector3(0, y1, 0), c1 + back + Vector3(0, y1, 0), c0 + back + Vector3(0, y1, 0), Vector3.DOWN)
			_quad(mat, c0 + Vector3(0, y0, 0), c0 + Vector3(0, y1, 0), c0 + back + Vector3(0, y1, 0), c0 + back + Vector3(0, y0, 0), along)
			_quad(mat, c1 + Vector3(0, y0, 0), c1 + Vector3(0, y1, 0), c1 + back + Vector3(0, y1, 0), c1 + back + Vector3(0, y0, 0), -along)
	# The skin's top edge (hidden under a pitched roof, seen past a parapet).
	for wi in 4:
		var f := _wall_frame(wi)
		var o: Vector3 = f.o
		var along: Vector3 = f.along
		var out: Vector3 = f.out
		var reach: float = f.reach
		var y := Vector3(0, top, 0)
		_quad(mat, o + along * -reach + y, o + along * reach + y, o + along * reach - out * SKIN + y, o + along * -reach - out * SKIN + y, Vector3.UP)


func _wall_quad(mat: Material, o: Vector3, along: Vector3, out: Vector3, a0: float, a1: float, y0: float, y1: float) -> void:
	_quad(mat, o + along * a0 + Vector3(0, y0, 0), o + along * a1 + Vector3(0, y0, 0), o + along * a1 + Vector3(0, y1, 0), o + along * a0 + Vector3(0, y1, 0), out)


## Sills under the windows and heads over them (and white casings and
## shutters on the family house). Glass walls keep their own frames.
func _surrounds(trim: Material, holes: Array) -> void:
	var shutter := Mats.lit(Color(0.16, 0.25, 0.4), 0.7)
	for p: Array in holes:
		if str(p[5]) == "glasswall":
			continue
		var f := _wall_frame(int(p[0]))
		var o: Vector3 = f.o
		var along: Vector3 = f.along
		var out: Vector3 = f.out
		var a0: float = p[1]
		var a1: float = p[2]
		var y0: float = p[3]
		var y1: float = p[4]
		var w := a1 - a0
		var mid := o + along * (a0 + a1) / 2.0
		var yaw_basis := Basis(along, Vector3.UP, out)
		match theme:
			"study":
				_box(trim, Vector3(w + 0.16, 0.07, SKIN + 0.07), mid + Vector3(0, y0 - 0.035, 0) + out * (0.035 - SKIN / 2.0 + 0.01), yaw_basis)
				# A stone head with a keystone.
				_box(trim, Vector3(w + 0.24, 0.16, 0.04), mid + Vector3(0, y1 + 0.08, 0) + out * 0.02, yaw_basis)
				_box(trim, Vector3(0.14, 0.2, 0.06), mid + Vector3(0, y1 + 0.1, 0) + out * 0.03, yaw_basis)
			"suburban":
				_box(trim, Vector3(w + 0.2, 0.05, SKIN + 0.06), mid + Vector3(0, y0 - 0.025, 0) + out * (0.03 - SKIN / 2.0 + 0.01), yaw_basis)
				_box(trim, Vector3(w + 0.22, 0.12, 0.03), mid + Vector3(0, y1 + 0.06, 0) + out * 0.015, yaw_basis)
				for side: float in [-1.0, 1.0]:
					var edge := mid + along * side * (w / 2.0 + 0.045)
					_box(trim, Vector3(0.09, y1 - y0, 0.025), edge + Vector3(0, (y0 + y1) / 2.0, 0) + out * 0.0125, yaw_basis)
					# A louvred shutter folded back beside it.
					var sw := w * 0.45
					var sc := mid + along * side * (w / 2.0 + 0.09 + sw / 2.0) + Vector3(0, (y0 + y1) / 2.0, 0)
					_box(shutter, Vector3(sw, y1 - y0, 0.03), sc + out * 0.015, yaw_basis)
					var n := int((y1 - y0 - 0.12) / 0.07)
					for i in n:
						var y := y0 + 0.06 + 0.035 + i * 0.07
						_box(shutter, Vector3(sw - 0.06, 0.012, 0.012), Vector3(sc.x, y, sc.z) + out * 0.036, yaw_basis)
			_:
				pass


## A band all the way round between `y0` and `y1`, standing `proud` out of
## the skin.
func _ring(mat: Material, y0: float, y1: float, proud: float) -> void:
	var f := face + proud
	var ht := y1 - y0
	var yc := (y0 + y1) / 2.0
	var depth := SKIN + proud
	for z: float in [-1.0, 1.0]:
		_box(mat, Vector3(2.0 * f, ht, depth), Vector3(0, yc, z * (f - depth / 2.0)))
	for x: float in [-1.0, 1.0]:
		_box(mat, Vector3(depth, ht, 2.0 * f - 2.0 * depth), Vector3(x * (f - depth / 2.0), yc, 0))


## Quoins up the corners: stone blocks, alternately long and short (the
## study), or white corner boards (the family house).
func _corners(trim: Material) -> void:
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			var corner := Vector3(cx * face, 0, cz * face)
			if theme == "suburban":
				_box(trim, Vector3(0.12, top - 0.4, 0.12), corner + Vector3(-cx * 0.05, (top + 0.4) / 2.0, -cz * 0.05))
				continue
			var y := 0.4
			var i := 0
			while y < top - 0.05:
				var tall := minf(0.28, top - y)
				var long := 0.42 if i % 2 == 0 else 0.26
				# One face shows the long side, the other the short.
				var lx := long if i % 2 == 0 else 0.26
				var lz := 0.26 if i % 2 == 0 else long
				_box(trim, Vector3(lx, tall - 0.02, lz), Vector3(cx * (face - lx / 2.0 + 0.015), y + tall / 2.0, cz * (face - lz / 2.0 + 0.015)))
				y += tall
				i += 1


## The front door, where the path comes up to the house (behind the stairs
## inside): steps, a frame, a lamp beside it and a hood or porch roof over.
func _door(trim: Material, stone: Material) -> void:
	var at := Vector3(0, 0, face)
	var out := Vector3(0, 0, 1)
	var paint := Mats.lit(Color(0.1, 0.22, 0.16), 0.5) if theme == "study" else Mats.lit(Color(0.5, 0.09, 0.09), 0.45)
	var brass := Mats.lit(Color(0.75, 0.58, 0.28), 0.3, 0.9)
	var dw := 1.0
	var dh := 2.15
	var y0 := 0.32
	# Steps up to it.
	_box(stone, Vector3(dw + 0.9, 0.16, 0.9), at + Vector3(0, 0.08, 0.45))
	_box(stone, Vector3(dw + 0.6, 0.16, 0.55), at + Vector3(0, 0.24, 0.275))
	# The door: panels, a frame round it and a fanlight over it.
	_box(paint, Vector3(dw, dh, 0.05), at + Vector3(0, y0 + dh / 2.0, 0.025))
	for py: float in [0.55, 1.45]:
		for px: float in [-0.22, 0.22]:
			_box(paint, Vector3(0.3, 0.62, 0.02), at + Vector3(px, y0 + py, 0.06))
	_box(brass, Vector3(0.05, 0.05, 0.06), at + Vector3(0.38, y0 + 1.05, 0.08))
	_box(brass, Vector3(0.2, 0.04, 0.02), at + Vector3(0, y0 + 1.45, 0.075))
	for side: float in [-1.0, 1.0]:
		_box(trim, Vector3(0.12, dh + 0.42, 0.1), at + Vector3(side * (dw / 2.0 + 0.06), y0 + (dh + 0.42) / 2.0, 0.05))
	_box(trim, Vector3(dw + 0.24, 0.1, 0.1), at + Vector3(0, y0 + dh + 0.36, 0.05))
	_box(RoomWindow.glass(), Vector3(dw, 0.3, 0.02), at + Vector3(0, y0 + dh + 0.16, 0.03))
	_box(trim, Vector3(dw, 0.04, 0.06), at + Vector3(0, y0 + dh + 0.01, 0.04))
	# A lamp beside it.
	var lamp_at := at + Vector3(dw / 2.0 + 0.4, y0 + 1.75, 0.0)
	var iron := Mats.lit(Color(0.08, 0.08, 0.09), 0.5, 0.6)
	_box(iron, Vector3(0.12, 0.2, 0.05), lamp_at + Vector3(0, 0, 0.025))
	_box(iron, Vector3(0.03, 0.03, 0.16), lamp_at + Vector3(0, 0.05, 0.1))
	_box(Mats.glow(Color(1.0, 0.82, 0.55), 2.0), Vector3(0.14, 0.2, 0.14), lamp_at + Vector3(0, -0.06, 0.2))
	_box(iron, Vector3(0.18, 0.03, 0.18), lamp_at + Vector3(0, 0.055, 0.2))
	if theme == "study":
		# A stone hood on brackets.
		_box(trim, Vector3(dw + 0.7, 0.1, 0.5), at + Vector3(0, y0 + dh + 0.62, 0.25))
		_box(trim, Vector3(dw + 0.6, 0.06, 0.45), at + Vector3(0, y0 + dh + 0.7, 0.225))
		for side: float in [-1.0, 1.0]:
			_box(trim, Vector3(0.1, 0.3, 0.35), at + Vector3(side * (dw / 2.0 + 0.25), y0 + dh + 0.42, 0.175))
	else:
		# A little porch roof on two posts.
		var roof_mat: Material = Mats.pbr("grey_roof_tiles", 1.6)
		var deep := 1.05
		var py := y0 + dh + 0.55
		for side: float in [-1.0, 1.0]:
			_box(trim, Vector3(0.1, py, 0.1), at + Vector3(side * (dw / 2.0 + 0.45), py / 2.0, deep - 0.1))
		_box(trim, Vector3(dw + 1.1, 0.14, 0.12), at + Vector3(0, py + 0.07, deep - 0.1))
		var rise := 0.45
		var half := (dw + 1.2) / 2.0
		for side: float in [-1.0, 1.0]:
			var e := at + Vector3(side * half, py + 0.14, 0)
			var r := at + Vector3(0, py + 0.14 + rise, 0)
			_quad(roof_mat, e, r, r + out * (deep + 0.1), e + out * (deep + 0.1), Vector3(side * rise, half, 0).normalized())
			_quad(trim, e - Vector3(0, 0.02, 0), r - Vector3(0, 0.02, 0), r - Vector3(0, 0.02, 0) + out * (deep + 0.1), e - Vector3(0, 0.02, 0) + out * (deep + 0.1), Vector3(-side * rise, -half, 0).normalized())
		_tri(trim, at + Vector3(-half, py + 0.12, deep + 0.1), at + Vector3(half, py + 0.12, deep + 0.1), at + Vector3(0, py + 0.12 + rise, deep + 0.1), out)


# ------------------------------------------------------------------- roofs

## A gable roof over the house, its ridge running side to side: tiles on
## top, a painted soffit and fascia under the eaves, barge boards up the
## gables, the gable ends filled with the walls' skin, gutters and
## downpipes, and a chimney through it.
func _roof(skin: Material, trim: Material) -> void:
	var tiles: Material = Mats.pbr("clay_roof_tiles", 2.0) if theme == "study" else Mats.pbr("grey_roof_tiles", 1.8)
	if season == "winter":
		tiles = Mats.pbr("snow_02", 3.0)
	var t := tan(PITCH)
	var ridge := top + face * t
	var half := face + VERGE
	var deep := face + EAVES
	var eave_y := top - EAVES * t
	var thick := 0.14
	var up := Vector3(0, thick, 0)
	for side: float in [-1.0, 1.0]:
		var e0 := Vector3(-half, eave_y, side * deep)
		var e1 := Vector3(half, eave_y, side * deep)
		var r0 := Vector3(-half, ridge, 0)
		var r1 := Vector3(half, ridge, 0)
		var n := Vector3(0, 1, side * t).normalized()
		var slope := Vector2(deep, ridge - eave_y).length()
		# Tiles (texture down the slope), then the soffit under them.
		_quad_uv(tiles, e0 + up, e1 + up, r1 + up, r0 + up, n, [Vector2(-half, slope), Vector2(half, slope), Vector2(half, 0), Vector2(-half, 0)])
		_quad(trim, e0, e1, r1, r0, -n)
		# Fascia along the eave, a gutter on it, and a barge board up each end.
		_quad(trim, e0, e1, e1 + up, e0 + up, Vector3(0, 0, side))
		_box(trim, Vector3(2.0 * half + 0.02, 0.11, 0.12), Vector3(0, eave_y + 0.02, side * (deep + 0.06)))
		for end: float in [-1.0, 1.0]:
			var a := Vector3(end * half, eave_y, side * deep)
			var b := Vector3(end * half, ridge, 0)
			_quad(trim, a - Vector3(0, 0.06, 0), b - Vector3(0, 0.06, 0), b + up, a + up, Vector3(end, 0, 0))
			# A downpipe from the gutter at each corner.
			var pipe := Vector3(end * (face - 0.15), 0, side * (face + 0.07))
			_box(trim, Vector3(0.08, eave_y - 0.1, 0.08), pipe + Vector3(0, (eave_y - 0.1) / 2.0 + 0.0, 0))
			_box(trim, Vector3(0.08, 0.08, deep - face + 0.02), Vector3(pipe.x, eave_y - 0.06, side * (face + deep) / 2.0 + side * 0.03))
	# The ridge capping.
	_box(tiles, Vector3(2.0 * half + 0.04, 0.12, 0.26), Vector3(0, ridge + thick + 0.02, 0), Basis(Vector3.RIGHT, PI / 4.0).scaled(Vector3(1, 0.7, 0.7)))
	# Gable ends, in the walls' skin.
	for end: float in [-1.0, 1.0]:
		var x := end * face
		_tri(skin, Vector3(x, top, -face), Vector3(x, top, face), Vector3(x, ridge, 0), Vector3(end, 0, 0))
		_tri(skin, Vector3(x * (face - SKIN) / face, top, -face), Vector3(x * (face - SKIN) / face, top, face), Vector3(x * (face - SKIN) / face, ridge, 0), Vector3(-end, 0, 0))
	# A vent in each gable.
	for end: float in [-1.0, 1.0]:
		var vc := Vector3(end * (face + 0.02), top + (ridge - top) * 0.45, 0)
		var basis := Basis(Vector3(0, 0, -end), Vector3.UP, Vector3(end, 0, 0))
		_box(trim, Vector3(0.6, 0.4, 0.04), vc, basis)
		for i in 4:
			_box(Mats.lit(Color(0.12, 0.12, 0.12), 0.8), Vector3(0.5, 0.03, 0.03), vc + Vector3(end * 0.02, -0.13 + i * 0.085, 0), basis)
	# The chimney, up through the back slope by the left gable.
	var brick: Material = Mats.pbr("red_brick_03", 1.4) if theme == "suburban" else skin
	var cz := -face * 0.45
	var roof_y := top + (face - absf(cz)) * t
	var stack_top := ridge + 0.9
	var c := Vector3(-h + 0.9, 0, cz)
	_box(brick, Vector3(0.8, stack_top - roof_y + 0.4, 0.62), c + Vector3(0, (stack_top + roof_y - 0.4) / 2.0, 0))
	_box(Mats.pbr("stone_wall_02", 1.6, Color(0.92, 0.9, 0.86)), Vector3(0.94, 0.1, 0.76), c + Vector3(0, stack_top + 0.05, 0))
	var pot := Mats.lit(Color(0.62, 0.32, 0.2), 0.8)
	for px: float in [-0.18, 0.18]:
		_box(pot, Vector3(0.16, 0.32, 0.16), c + Vector3(px, stack_top + 0.26, 0))
		_box(Mats.lit(Color(0.05, 0.05, 0.05), 1.0), Vector3(0.1, 0.01, 0.1), c + Vector3(px, stack_top + 0.425, 0))


## The penthouse's flat roof: a parapet capped in black metal, with a
## plant room and air handlers on it.
func _parapet(trim: Material, skin: Material) -> void:
	var y := top
	var rise := 0.55
	for z: float in [-1.0, 1.0]:
		_box(skin, Vector3(2.0 * face, rise, SKIN), Vector3(0, y + rise / 2.0, z * (face - SKIN / 2.0)))
	for x: float in [-1.0, 1.0]:
		_box(skin, Vector3(SKIN, rise, 2.0 * face - 2.0 * SKIN), Vector3(x * (face - SKIN / 2.0), y + rise / 2.0, 0))
	_ring(trim, y + rise, y + rise + 0.05, 0.03)
	var box := Mats.lit(Color(0.55, 0.56, 0.58), 0.5, 0.5)
	_box(box, Vector3(1.4, 0.9, 0.9), Vector3(h - 1.4, y + 0.55, -h + 1.0))
	_box(Mats.lit(Color(0.2, 0.2, 0.22), 0.6), Vector3(0.7, 0.02, 0.7), Vector3(h - 1.4, y + 1.01, -h + 1.0))
	_box(box, Vector3(0.9, 0.6, 0.9), Vector3(-h + 1.2, y + 0.4, -h + 1.0))
	_box(skin, Vector3(2.0, 2.2, 1.6), Vector3(-0.4, y + 1.2, -h + 1.2))


# --------------------------------------------------------------- geometry

func _st(mat: Material) -> SurfaceTool:
	if not _tools.has(mat):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[mat] = st
		_order.append(mat)
	return _tools[mat]


## Texture coordinates in metres: horizontal along a wall (whichever way it
## faces), across a floor or ceiling.
func _uv(p: Vector3, n: Vector3) -> Vector2:
	if absf(n.y) > 0.7:
		return Vector2(p.x, p.z)
	var across := Vector3(-n.z, 0, n.x).normalized()
	return Vector2(p.dot(across), -p.y)


func _quad(mat: Material, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	_quad_uv(mat, a, b, c, d, n, [_uv(a, n), _uv(b, n), _uv(c, n), _uv(d, n)])


func _quad_uv(mat: Material, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uv: Array) -> void:
	_tri_uv(mat, a, b, c, n, uv[0], uv[1], uv[2])
	_tri_uv(mat, a, c, d, n, uv[0], uv[2], uv[3])


func _tri(mat: Material, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	_tri_uv(mat, a, b, c, n, _uv(a, n), _uv(b, n), _uv(c, n))


## One triangle facing `n` (Godot draws the clockwise side).
func _tri_uv(mat: Material, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var st := _st(mat)
	var nn := n.normalized()
	if mat in _turned:
		ua = Vector2(ua.y, ua.x)
		ub = Vector2(ub.y, ub.x)
		uc = Vector2(uc.y, uc.x)
	var pts := [a, b, c]
	var uvs := [ua, ub, uc]
	if (b - a).cross(c - a).dot(nn) > 0.0:
		pts = [a, c, b]
		uvs = [ua, uc, ub]
	for i in 3:
		st.set_normal(nn)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])


## A box of `size` at `pos`, turned by `basis`, textured in world metres.
func _box(mat: Material, size: Vector3, pos: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	var hs := size / 2.0
	for axis in 3:
		for sgn: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sgn
			var a := Vector3.ZERO
			a[(axis + 1) % 3] = 1.0
			var b := Vector3.ZERO
			b[(axis + 2) % 3] = 1.0
			var c := n * hs[axis]
			var ea := a * hs[(axis + 1) % 3]
			var eb := b * hs[(axis + 2) % 3]
			var p := [c - ea - eb, c + ea - eb, c + ea + eb, c - ea + eb]
			var wn := basis * n
			_quad(mat, pos + basis * p[0], pos + basis * p[1], pos + basis * p[2], pos + basis * p[3], wn)
