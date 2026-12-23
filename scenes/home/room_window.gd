class_name RoomWindow
extends UIButton
## A window or glass door in a library wall that opens: point at it and pull
## the trigger (click on desktop). Styles:
##   "casement" two leaves swing out on side hinges
##   "sash"     the lower sash slides up
##   "slider"   a glass door slides aside (you can walk through)
##   "door"     a plank door swings out (you can walk through)
## Origin at the bottom centre of the opening, on the room side of the wall;
## +Z points into the room, the wall is 0.1 m thick behind it.

const WALL := 0.1
const FRAME := 0.055

var style := "casement"
## Width and height of the opening.
var opening := Vector2(1.0, 1.4)
var frame_mat: Material
var is_open := false

var _moving: Array[Node3D] = []
var _handle_mat: StandardMaterial3D
var _block: CollisionShape3D
var _tween: Tween


static func make_window(parent: Node3D, kind: String, size: Vector2, pos: Vector3, yaw: float, material: Material) -> RoomWindow:
	var w := RoomWindow.new()
	w.style = kind
	w.opening = size
	w.frame_mat = material
	w.position = pos
	w.rotation.y = yaw
	w.name = "Window"
	parent.add_child(w)
	return w


static func glass() -> StandardMaterial3D:
	var key := "room_window_glass"
	if not Mats._cache.has(key):
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.82, 0.9, 0.95, 0.1)
		m.roughness = 0.05
		m.metallic_specular = 0.9
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		Mats._cache[key] = m
	return Mats._cache[key]


func walkable() -> bool:
	return style == "slider" or style == "door"


func _ready() -> void:
	var w := opening.x
	var h := opening.y
	_handle_mat = StandardMaterial3D.new()
	_handle_mat.metallic = 0.8
	_handle_mat.roughness = 0.35
	var s := Slabs.new()
	# The frame lining the opening, flush with both faces of the wall. Each
	# piece stops where the next begins (pieces overlapping in one plane
	# flicker).
	var foot := 0.02 if walkable() else 0.04  # the sill's top
	for side: float in [-1.0, 1.0]:
		s.add(frame_mat, Vector3(FRAME, h - FRAME - foot, WALL + 0.02), Vector3(side * (w / 2.0 - FRAME / 2.0), (h - FRAME + foot) / 2.0, -WALL / 2.0))
	s.add(frame_mat, Vector3(w, FRAME, WALL + 0.02), Vector3(0, h - FRAME / 2.0, -WALL / 2.0))
	if walkable():
		s.add(frame_mat, Vector3(w, 0.02, WALL + 0.02), Vector3(0, 0.01, -WALL / 2.0))
	else:
		# A sill that sticks out into the room.
		s.add(frame_mat, Vector3(w + 0.12, 0.04, WALL + 0.1), Vector3(0, 0.02, -WALL / 2.0 + 0.04))
	# Architrave round the room side.
	var a0 := 0.0 if walkable() else 0.04
	for side: float in [-1.0, 1.0]:
		s.add(frame_mat, Vector3(0.07, h - a0, 0.02), Vector3(side * (w / 2.0 + 0.035), (h + a0) / 2.0, 0.01))
	s.add(frame_mat, Vector3(w + 0.14, 0.07, 0.02), Vector3(0, h + 0.035, 0.01))
	var iw := w - FRAME * 2.0
	var ih := h - FRAME * (1.0 if walkable() else 2.0)
	var bottom := 0.0 if walkable() else FRAME
	match style:
		"casement":
			for side: float in [-1.0, 1.0]:
				var pivot := _pivot(Vector3(side * iw / 2.0, bottom, -WALL + 0.03))
				_sash(pivot, Vector2(iw / 2.0, ih), Vector3(-side * iw / 4.0, ih / 2.0, 0), true)
				Mats.box(pivot, Vector3(0.02, 0.1, 0.025), Vector3(-side * (iw / 2.0 - 0.06), ih / 2.0, 0.035), _handle_mat)
		"sash":
			var half := ih / 2.0
			var upper := Node3D.new()
			add_child(upper)
			_sash(upper, Vector2(iw, half + 0.02), Vector3(0, bottom + half * 1.5 - 0.01, -WALL + 0.025), false)
			var lower := _pivot(Vector3(0, bottom, -0.035))
			_sash(lower, Vector2(iw, half + 0.02), Vector3(0, half / 2.0 + 0.01, 0), false)
			Mats.box(lower, Vector3(0.12, 0.02, 0.03), Vector3(0, 0.08, 0.035), _handle_mat)
		"slider":
			var fixed := Node3D.new()
			add_child(fixed)
			_sash(fixed, Vector2(iw / 2.0 + 0.03, ih), Vector3(-iw / 4.0, ih / 2.0, -WALL + 0.025), false)
			var door := _pivot(Vector3(iw / 4.0, 0, -0.03))
			_sash(door, Vector2(iw / 2.0 + 0.03, ih), Vector3(0, ih / 2.0, 0), false)
			Mats.box(door, Vector3(0.025, 0.4, 0.03), Vector3(-iw / 4.0 + 0.07, 1.0, 0.035), _handle_mat)
		"door":
			var leaf := _pivot(Vector3(-iw / 2.0, 0, -WALL + 0.025))
			var ds := Slabs.new()
			ds.add(frame_mat, Vector3(iw, ih, 0.045), Vector3(iw / 2.0, ih / 2.0, 0))
			# Ledges and a brace on the inside, like a cabin door.
			for y: float in [0.25, ih - 0.25]:
				ds.add(frame_mat, Vector3(iw - 0.08, 0.12, 0.03), Vector3(iw / 2.0, y, 0.035))
			ds.build(leaf, "Leaf")
			Mats.box(leaf, Vector3(0.05, 0.05, 0.05), Vector3(iw - 0.1, 1.0, 0.06), _handle_mat)
	s.build(self, "Frame")
	# Pointing at the opening opens and closes it.
	var ui := Mats.collider(self, Vector3(w, h, 0.04), Vector3(0, h / 2.0, 0.01), UI_LAYER)
	ui.set_meta("ui_button", self)
	# Solid to the player while shut (and always, for windows).
	var body := Mats.collider(self, Vector3(w, h, WALL), Vector3(0, h / 2.0, -WALL / 2.0), 1)
	_block = body.get_child(0) as CollisionShape3D
	_refresh()


func _pivot(at: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = at
	add_child(n)
	_moving.append(n)
	return n


## A glazed sash: a frame of rails round a pane of glass.
func _sash(parent: Node3D, size: Vector2, centre: Vector3, thin: bool) -> void:
	var r := 0.04 if thin else 0.05
	var s := Slabs.new()
	s.add(frame_mat, Vector3(r, size.y - 2.0 * r, 0.04), centre + Vector3(-size.x / 2.0 + r / 2.0, 0, 0))
	s.add(frame_mat, Vector3(r, size.y - 2.0 * r, 0.04), centre + Vector3(size.x / 2.0 - r / 2.0, 0, 0))
	s.add(frame_mat, Vector3(size.x, r, 0.04), centre + Vector3(0, size.y / 2.0 - r / 2.0, 0))
	s.add(frame_mat, Vector3(size.x, r, 0.04), centre + Vector3(0, -size.y / 2.0 + r / 2.0, 0))
	s.build(parent, "Sash")
	var pane := Mats.box(parent, Vector3(size.x - r * 2.0, size.y - r * 2.0, 0.006), centre, glass())
	pane.name = "Glass"


func press() -> void:
	is_open = not is_open
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var iw := opening.x - FRAME * 2.0
	var ih := opening.y - FRAME * 2.0
	match style:
		"casement":
			for i in _moving.size():
				var side := -1.0 if i == 0 else 1.0
				_tween.tween_property(_moving[i], "rotation:y", (-side * deg_to_rad(75.0)) if is_open else 0.0, 0.7)
		"sash":
			_tween.tween_property(_moving[0], "position:y", FRAME + (ih / 2.0 - 0.02 if is_open else 0.0), 0.6)
		"slider":
			_tween.tween_property(_moving[0], "position:x", iw / 4.0 - (iw / 2.0 - 0.06 if is_open else 0.0), 0.8)
		"door":
			_tween.tween_property(_moving[0], "rotation:y", deg_to_rad(100.0) if is_open else 0.0, 0.8)
	if walkable():
		_block.set_deferred("disabled", is_open)
	pressed.emit()


func set_hovered(on: bool) -> void:
	_hovered = on
	_refresh()


func _refresh() -> void:
	if _handle_mat == null:
		return
	_handle_mat.albedo_color = Color(1.0, 0.85, 0.5) if _hovered else Color(0.72, 0.56, 0.32)
	_handle_mat.emission_enabled = _hovered
	_handle_mat.emission = Color(0.6, 0.45, 0.2)
