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
var _climb: Node
var _pickups: Array[Node] = []
## Desktop: the ladder you're on, if any, and how fast you're falling.
var on_ladder: Ladder
var _fall := 0.0
var _ladder_dir := 1.0
## Just stepped off a ladder: wait for W to be let go before it takes you again.
var _ladder_wait := false
## Desktop: settle onto the floor below (off for staged screenshots).
var gravity := true
const EYE := 1.6
## Eye height above a seat when sitting.
const SEATED_EYE := 0.72
## The seat you're on (null standing), and where you'll stand up.
var seated: Seat
var _stand_at := Transform3D()
## Which sticks are free to move you (not turning a book's pages).
var _stick_free := {"left": true, "right": true}
var _desktop_cam: Camera3D
var _yaw := 0.0
var _pitch := 0.0
## VR: whether the headset is on and the app has focus, and the last place
## you stood while it was (put back there when you put the headset back on).
var _focused := true
var _last_spot := Transform3D()


func _ready() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		xr_active = true
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		_build_xr()
		# Taking the headset off pauses the app, but the headset keeps being
		# tracked: set down on a table or carried about, the view walks into
		# a wall or under the floor, and the headset may recenter on its way
		# back on. Put the view back where you were when you return.
		xr.session_visible.connect(_on_unfocused)
		xr.session_stopping.connect(_on_unfocused)
		xr.session_focussed.connect(_on_focused)
		xr.pose_recentered.connect(_on_recentered)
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
	# Climbing: grip a ladder's rails or rungs and pull. Only climbables are
	# grabbed this way (books have their own grip handling), and only within
	# reach, never by pointing.
	for ctrl: XRController3D in [left, right]:
		var pick := _instance(XRT + "functions/function_pickup.tscn", ctrl)
		if pick != null:
			pick.set("grab_collision_mask", Ladder.GRAB_LAYER)
			pick.set("ranged_enable", false)
			pick.set("grab_distance", 0.15)
			_pickups.append(pick)
	_climb = _instance(XRT + "functions/movement_climb.tscn", origin)
	if _climb != null:
		_climb.set("forward_push", 0.0)
		_climb.connect("player_climb_end", _on_climb_end)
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


## Let go near the top of a ladder: step off onto the floor above, rather
## than drop back down the hatch.
func _on_climb_end() -> void:
	if _body == null:
		return
	var feet: Vector3 = (_body as Node3D).global_position
	for l: Ladder in get_tree().get_nodes_in_group("ladders"):
		var top_y := l.global_position.y + l.top
		if l.holds(feet) and feet.y > top_y - 0.6:
			var exit := l.to_global(l.top_exit)
			var t := Transform3D(Basis(Vector3.UP, (_body as Node3D).global_rotation.y), Vector3(exit.x, top_y, exit.z))
			place_at(t)
			return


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
	_stick_free[side] = on
	if not xr_active or is_seated():
		return
	if side == "left" and _move_direct != null:
		_move_direct.set("enabled", on and Settings.smooth_movement)
	if side == "left" and _teleport != null:
		_teleport.set("enabled", on)
	if side == "right" and _turn != null:
		_turn.set("enabled", on)


## Sit down on a seat: your view goes onto it, facing the way it faces.
## Pressing the seat you're on gets you up again.
func sit(seat: Seat) -> void:
	if seat == null:
		return
	if seated == seat:
		stand()
		return
	var t := seat.sit_transform()
	_stand_at = seat.stand_transform()
	seated = seat
	if xr_active:
		# The body would fall or push out of the chair: hold it still, and
		# walking and teleporting with it, while sitting.
		_set_moving(false)
		_xr_seat_view(t)
	else:
		_desktop_cam.global_position = t.origin + Vector3(0, SEATED_EYE, 0)
		_yaw = t.basis.get_euler().y
		_pitch = -0.1
		_desktop_cam.rotation = Vector3(_pitch, _yaw, 0)
	_fall = 0.0


## VR: put your eyes at a seated height on seat transform `t`, facing its way.
func _xr_seat_view(t: Transform3D) -> void:
	var cam := head as Node3D
	var turn := t.basis.get_euler().y - cam.global_rotation.y
	origin.global_transform = Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * origin.global_transform
	origin.global_position += (t.origin + Vector3(0, SEATED_EYE, 0)) - cam.global_position


## The headset came off (or another app took focus): stop walking so the
## body isn't dragged about while nobody's wearing it.
func _on_unfocused() -> void:
	if not _focused:
		return
	_focused = false
	_set_moving(false)


## The headset is back on: put your view back where you were standing (or
## sitting), facing the way you were.
func _on_focused() -> void:
	if _focused:
		return
	_focused = true
	_restore_view()


## The headset recentered its tracking (holding the Meta button, or on its
## own after being put back on): keep you where you were in the room.
func _on_recentered() -> void:
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	_restore_view()


func _restore_view() -> void:
	if seated != null:
		_xr_seat_view(seated.sit_transform())
		return
	if _last_spot != Transform3D():
		_xr_place_direct(_last_spot)
	_set_moving(true)


## Get up: onto the floor in front of the seat.
func stand() -> void:
	if seated == null and _stand_at == Transform3D():
		return
	var to := _stand_at
	place_at(to)


## VR: put your view (horizontally) and the body on `t`, the play space's
## floor on its floor, facing its way.
func _xr_place_direct(t: Transform3D) -> void:
	var cam := head as Node3D
	var yaw := t.basis.get_euler().y
	var turn := yaw - cam.global_rotation.y
	origin.global_transform = Transform3D(Basis(Vector3.UP, turn), Vector3.ZERO) * origin.global_transform
	var o := origin.global_position
	o.x += t.origin.x - cam.global_position.x
	o.z += t.origin.z - cam.global_position.z
	o.y = t.origin.y
	origin.global_position = o
	if _body != null:
		var b := _body as CharacterBody3D
		b.global_transform = Transform3D(Basis(Vector3.UP, yaw), t.origin)
		b.velocity = Vector3.ZERO


func _set_moving(on: bool) -> void:
	if _body != null:
		_body.set("enabled", on)
	if _move_direct != null:
		_move_direct.set("enabled", on and Settings.smooth_movement and _stick_free.get("left", true))
	if _teleport != null:
		_teleport.set("enabled", on and _stick_free.get("left", true))
	if _climb != null:
		_climb.set("enabled", on)


func is_seated() -> bool:
	return seated != null or _stand_at != Transform3D()


func place_at(t: Transform3D) -> void:
	if is_seated():
		# Getting up (or sent somewhere else while sitting).
		seated = null
		_stand_at = Transform3D()
		if xr_active:
			# While seated the play space moved onto the seat and the body
			# stayed behind: the body's teleport keeps the gap between the two,
			# which would now drop your view through the floor or into a wall
			# (a black screen). Put both on the spot directly instead.
			_xr_place_direct(t)
			_set_moving(true)
			return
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
	if xr_active and _focused and seated == null and _body != null and on_ladder == null:
		# Remember where you stand, for when the headset comes off and back on.
		var b := _body as Node3D
		if b.get("on_ground"):
			_last_spot = Transform3D(Basis(Vector3.UP, (head as Node3D).global_rotation.y), b.global_position)
	if is_seated():
		# Walk to get up: the left stick (unless it's turning a book's
		# pages), or WASD on the desktop. Pressing the seat again works too.
		var moved := false
		if xr_active:
			moved = _stick_free.get("left", true) and not hands.is_empty() and (hands[0] as HandInput).stick().length() > 0.6
		else:
			moved = Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_A) \
				or Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_D)
		if moved:
			stand()
		return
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
	desktop_step(dir, delta)


## One frame of desktop movement for keys `dir` (-z forward, x strafe):
## walking, climbing a ladder, or falling to the floor below.
func desktop_step(dir: Vector3, delta: float) -> void:
	var feet := _desktop_cam.global_position - Vector3(0, EYE, 0)
	var b := Basis(Vector3.UP, _yaw)
	on_ladder = null
	for l: Ladder in get_tree().get_nodes_in_group("ladders"):
		if l.holds(feet):
			on_ladder = l
	if dir.z >= 0.0:
		_ladder_wait = false
	if on_ladder != null and not _ladder_wait:
		var l := on_ladder
		var base := l.global_position.y
		var top_y := base + l.top
		var forward := b * Vector3(0, 0, -1)
		var climb := 0.0
		if feet.y > base + 0.001 and feet.y < top_y - 0.01:
			# On the rungs: W keeps going the way you got on, S goes back.
			climb = -dir.z * _ladder_dir
		elif feet.y <= base + 0.001 and dir.z < 0.0 and l.facing(forward):
			_ladder_dir = 1.0
			climb = 1.0
		elif feet.y >= top_y - 0.01 and dir.z < 0.0:
			# Walking into the hatch at the top: down you go.
			_ladder_dir = -1.0
			climb = -1.0
		if climb != 0.0:
			feet.y = clampf(feet.y + climb * Ladder.SPEED * delta, base, top_y)
			# Keep to the ladder while you're on it.
			var line := l.to_global(Vector3(0, 0, 0.45))
			feet.x = move_toward(feet.x, line.x, delta)
			feet.z = move_toward(feet.z, line.z, delta)
			if climb > 0.0 and feet.y >= top_y - 0.01:
				var exit := l.to_global(l.top_exit)
				feet = Vector3(exit.x, top_y, exit.z)
				_ladder_wait = true
			elif climb < 0.0 and feet.y <= base:
				_ladder_wait = true  # at the foot: let go of W before climbing again
			_fall = 0.0
			_desktop_cam.global_position = feet + Vector3(0, EYE, 0)
			return
		if feet.y > base + 0.001 and feet.y < top_y - 0.01:
			return  # hanging on the rungs: no walking off sideways
	if dir != Vector3.ZERO:
		feet = _walk(feet, b * dir.normalized() * 2.0 * delta)
	if gravity and on_ladder == null:
		feet = _settle(feet, delta)
	_desktop_cam.global_position = feet + Vector3(0, EYE, 0)


## Walk, unless something solid is in the way: then slide along it (a wall
## met at an angle lets you on along it). Low things you can step onto, so
## the body starts a step's height off the floor.
func _walk(feet: Vector3, move: Vector3) -> Vector3:
	if not gravity or not _blocked(feet + move) or _blocked(feet):
		return feet + move  # (already stuck in something: let you walk out)
	for m: Vector3 in [Vector3(move.x, 0, 0), Vector3(0, 0, move.z)]:
		if m.length() > 0.0001 and not _blocked(feet + m):
			return feet + m
	return feet


const BODY_RADIUS := 0.2
const STEP := 0.3


## Would a body standing with its feet here overlap something solid?
func _blocked(feet: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = BODY_RADIUS
	shape.height = EYE + 0.1 - STEP
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	q.transform = Transform3D(Basis.IDENTITY, feet + Vector3(0, STEP + shape.height / 2.0, 0))
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Stand on the floor below (stepping up small rises), falling if it's lower.
func _settle(feet: Vector3, delta: float) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.35, 0), feet - Vector3(0, 30, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		_fall = 0.0
		return feet
	var ground: float = (hit.position as Vector3).y
	if ground < feet.y - 0.005:
		_fall += 9.8 * delta
		feet.y = maxf(ground, feet.y - _fall * delta)
	else:
		_fall = 0.0
		feet.y = ground
	return feet
