class_name Player
extends Node3D
## The player: an OpenXR rig built on Godot XR Tools when a headset is
## present, or a mouse-and-keyboard camera on a desktop (for testing).
##
## Exposes `hands`: HandInput objects the interaction code reads, and `head`.

const XRT := "res://addons/godot-xr-tools/"

var xr_active := false
var head: Node3D
var hands: Array = []  # [HandInput]
var origin: XROrigin3D

var _body: Node
var _move_direct: Node
var _turn: Node
var _teleport: Node
var _desktop_cam: Camera3D
var _yaw := 0.0
var _pitch := 0.0


func _ready() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		xr_active = true
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_build_xr()
	else:
		_build_desktop()
	Settings.changed.connect(apply_comfort)
	apply_comfort()


func _build_xr() -> void:
	# The rig is assembled off-tree and added in one go at the end. XR Tools
	# only finds nodes that have an owner (as if placed in the editor), and its
	# nodes look each other up as they enter the tree.
	origin = XROrigin3D.new()
	origin.name = "XROrigin3D"
	var cam := XRCamera3D.new()
	cam.name = "XRCamera3D"
	cam.near = 0.03
	origin.add_child(cam)
	head = cam
	for side in ["left", "right"]:
		var ctrl := XRController3D.new()
		ctrl.name = side.capitalize() + "Hand"
		ctrl.tracker = &"left_hand" if side == "left" else &"right_hand"
		ctrl.pose = &"grip"
		origin.add_child(ctrl)
		var aim := XRController3D.new()
		aim.name = side.capitalize() + "Aim"
		aim.tracker = ctrl.tracker
		aim.pose = &"aim"
		origin.add_child(aim)
		var hand_scene: PackedScene = load(XRT + "hands/scenes/lowpoly/%s_fullglove_low.tscn" % side)
		if hand_scene != null:
			ctrl.add_child(hand_scene.instantiate())
		var h := HandInput.new()
		h.side = side
		h.controller = ctrl
		h.aim = aim
		h.hold = ctrl
		hands.append(h)
	var left: XRController3D = hands[0].controller
	var right: XRController3D = hands[1].controller
	# Order matters: the PlayerBody collects the movement providers (stick move,
	# turn) once, when it's added, so they must exist first. Teleport looks the
	# body up when it's added, so it comes after.
	_move_direct = _instance(XRT + "functions/movement_direct.tscn", left)
	if _move_direct != null:
		_move_direct.set("strafe", true)
		_move_direct.set("max_speed", 1.8)
	_turn = _instance(XRT + "functions/movement_turn.tscn", right)
	_body = _instance(XRT + "player/player_body.tscn", origin)
	if _body != null:
		# Walls and floor only: books and buttons must never block you.
		_body.set("collision_mask", 1)
	_teleport = _instance(XRT + "functions/function_teleport.tscn", left)
	if _teleport != null:
		# Click the left stick in to aim a teleport; the trigger reads pages.
		_teleport.set("teleport_button_action", "primary_click")
		_teleport.set("valid_teleport_mask", 1)
	_own(origin)
	add_child(origin)


func _own(node: Node) -> void:
	for child in node.get_children():
		if child.owner == null:
			child.owner = origin
		_own(child)


func _instance(path: String, parent: Node) -> Node:
	var scene: PackedScene = load(path)
	if scene == null:
		push_warning("Missing " + path)
		return null
	var node := scene.instantiate()
	parent.add_child(node)
	return node


func _build_desktop() -> void:
	_desktop_cam = Camera3D.new()
	_desktop_cam.name = "DesktopCamera"
	_desktop_cam.position = Vector3(0, 1.6, 0)
	_desktop_cam.fov = 70
	_desktop_cam.near = 0.03
	add_child(_desktop_cam)
	head = _desktop_cam
	var hold := Node3D.new()
	hold.name = "DesktopHand"
	hold.position = Vector3(0.0, -0.32, -0.42)
	_desktop_cam.add_child(hold)
	var h := HandInput.new()
	h.side = "right"
	h.aim = _desktop_cam
	h.hold = hold
	h.desktop = true
	hands.append(h)


func apply_comfort() -> void:
	if not xr_active:
		return
	if _move_direct != null:
		_move_direct.set("enabled", Settings.smooth_movement)
	if _turn != null:
		# XR Tools turn modes: 0 = default, 1 = snap, 2 = smooth.
		_turn.set("turn_mode", 1 if Settings.snap_turn else 2)


## Stop a hand's stick from moving you while it's turning pages.
func set_stick_locomotion(side: String, on: bool) -> void:
	if not xr_active:
		return
	if side == "left" and _move_direct != null:
		_move_direct.set("enabled", on and Settings.smooth_movement)
	if side == "left" and _teleport != null:
		_teleport.set("enabled", on)
	if side == "right" and _turn != null:
		_turn.set("enabled", on)


func place_at(t: Transform3D) -> void:
	if xr_active:
		# The PlayerBody's teleport moves the play space along with the body,
		# keeping the gap between them, so only one of the two may be moved
		# (moving both put you twice as far away: inside the front wall).
		if _body != null and _body.has_method("teleport"):
			_body.call("teleport", t)
		else:
			origin.global_transform = t
	else:
		global_transform = Transform3D.IDENTITY
		_desktop_cam.global_position = t.origin + Vector3(0, 1.6, 0)
		_yaw = t.basis.get_euler().y
		_pitch = 0.0
		_desktop_cam.rotation = Vector3(_pitch, _yaw, 0)


# ------------------------------------------------------------ desktop controls

func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and event.button_index == MOUSE_BUTTON_MIDDLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)):
		_yaw -= event.relative.x * 0.003
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.4, 1.4)
		_desktop_cam.rotation = Vector3(_pitch, _yaw, 0)


func _process(delta: float) -> void:
	if xr_active or _desktop_cam == null:
		return
	var dir := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		dir.z -= 1
	if Input.is_physical_key_pressed(KEY_S):
		dir.z += 1
	if Input.is_physical_key_pressed(KEY_A):
		dir.x -= 1
	if Input.is_physical_key_pressed(KEY_D):
		dir.x += 1
	if dir != Vector3.ZERO:
		var b := Basis(Vector3.UP, _yaw)
		_desktop_cam.global_position += b * dir.normalized() * 2.0 * delta
