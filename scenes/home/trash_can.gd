class_name TrashCan
extends Node3D
## A metal bin with a lid. Lift the lid off (grip it, or point and press),
## throw or drop books in, and put the lid back on: the books inside leave
## your library. Take a book back out before the lid goes on and it stays.

## The lid went back on with these books inside.
signal closed_on(books: Array)

const MODEL := "metal_trash_can"
const SCALE := 0.75
## The model's rim height and inside radius (before scaling).
const RIM := 0.906
const INSIDE := 0.26
## How near its seat a lid let go of goes back on.
const SNAP := 0.2

var lid: RigidBody3D
var lid_on := true
## Removing books on the server: the lid stays put meanwhile.
var busy := false
var _holder: Node3D
var _grip := Transform3D()
var _label: Label3D
var _say_until := 0
var _tick := 0.0
var _move: Tween


func _ready() -> void:
	var scene: PackedScene = load("res://assets/models/%s/%s.gltf" % [MODEL, MODEL])
	var model := scene.instantiate() as Node3D
	model.name = "Can"
	model.scale = Vector3.ONE * SCALE
	# The can sits half a metre along x in the file; centre it here.
	model.position = Vector3(-0.5 * SCALE, 0, 0)
	add_child(model)
	var lid_mesh := model.find_child("metal_trash_can_lid", true, false) as Node3D
	lid = RigidBody3D.new()
	lid.name = "Lid"
	lid.top_level = true
	lid.mass = 0.8
	lid.collision_layer = Book.BOOK_LAYER
	lid.collision_mask = 1 | Book.BOOK_LAYER
	lid.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	lid.freeze = true
	lid.continuous_cd = true
	# A round lid would roll away across the floor: it scrapes to a stop.
	lid.angular_damp = 6.0
	lid.linear_damp = 0.8
	var pm := PhysicsMaterial.new()
	pm.friction = 1.0
	pm.bounce = 0.1
	lid.physics_material_override = pm
	lid.set_meta("lid", self)
	add_child(lid)
	if lid_mesh != null:
		lid_mesh.get_parent().remove_child(lid_mesh)
		lid_mesh.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SCALE), Vector3.ZERO)
		lid.add_child(lid_mesh)
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.28 * SCALE
	cyl.height = 0.06 * SCALE
	shape.shape = cyl
	shape.position.y = 0.0
	lid.add_child(shape)
	# The handle on top, easier to catch with a hand than the flat lid.
	var knob := CollisionShape3D.new()
	var kb := BoxShape3D.new()
	kb.size = Vector3(0.16, 0.07, 0.07) * SCALE / 0.75
	knob.shape = kb
	knob.position.y = 0.05 * SCALE
	lid.add_child(knob)
	# The can itself, hollow and open at the top: books fall in and stay in.
	Mats.solid(model)
	Mats.contact_shadow(self, Vector2(0.5, 0.5), Vector3.ZERO, true)
	_label = Mats.label(self, "", 0.0009, Color(1.0, 0.93, 0.75), Vector3(0, RIM * SCALE + 0.38, 0), 56)
	_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_label.visible = false
	lid.global_transform = seat()


## Where the lid sits when it's on.
func seat() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, Vector3(0, RIM * SCALE + 0.004, 0))


## Take the lid in a hand (lifting it off if it's on).
func grab_lid(hand: Node3D) -> void:
	if busy:
		return
	if _move != null:
		_move.kill()
	_holder = hand
	lid.freeze = true
	lid_on = false
	_grip = hand.global_transform.affine_inverse() * lid.global_transform


func holding_lid() -> bool:
	return _holder != null


## Let go of the lid: back on if it's over the can, else it falls.
func release_lid() -> void:
	# Where the hand has it (just after it's picked up, the lid itself can
	# be a frame or two behind).
	var at := lid.global_position
	if _holder != null and is_instance_valid(_holder):
		at = (_holder.global_transform * _grip).origin
	_holder = null
	if at.distance_to(seat().origin) < SNAP:
		put_on()
	else:
		lid.freeze = false
		lid.sleeping = false
		# Tossed, not hurled across the room.
		lid.linear_velocity = lid.linear_velocity.limit_length(3.0)
		lid.angular_velocity = lid.angular_velocity.limit_length(8.0)


## Point and press: lift the lid off and set it down beside the can, or put
## it back on.
func toggle_lid() -> void:
	if busy or _holder != null:
		return
	if lid_on:
		take_off()
	else:
		put_on()


func take_off() -> void:
	lid_on = false
	lid.freeze = true
	var beside := global_transform * Transform3D(Basis(Vector3.FORWARD, 0.15), Vector3(0.42, 0.06, 0.12))
	_tween_lid(beside, func() -> void:
		lid.freeze = false
		lid.sleeping = false)


func put_on() -> void:
	lid.freeze = true
	_tween_lid(seat(), func() -> void:
		lid_on = true
		var inside := books_inside()
		if not inside.is_empty():
			closed_on.emit(inside))


func _tween_lid(to: Transform3D, done: Callable) -> void:
	if _move != null:
		_move.kill()
	_move = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_move.tween_property(lid, "global_transform", to, 0.25)
	_move.tween_callback(done)


## The books lying in the can.
func books_inside() -> Array:
	var out: Array = []
	for n: Node in get_tree().get_nodes_in_group("loose_books"):
		var b := n as Book
		if b == null or b.state != Book.State.DROPPED:
			continue
		var p := to_local(b.global_position)
		if Vector2(p.x, p.z).length() < INSIDE * SCALE and p.y > -0.05 and p.y < RIM * SCALE + 0.03:
			out.append(b)
	return out


## Show a short message over the can.
func say(text: String, seconds: float = 3.0) -> void:
	_label.text = text
	_label.visible = not text.is_empty()
	_say_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func _process(delta: float) -> void:
	if _holder != null:
		if not is_instance_valid(_holder):
			release_lid()
		else:
			lid.global_transform = _holder.global_transform * _grip
	if lid.global_position.y < global_position.y - 3.0:
		# Fell somewhere it can't be reached: back on the can.
		lid.freeze = true
		lid.global_transform = seat()
		lid_on = true
	_tick += delta
	if _tick < 0.25 or Time.get_ticks_msec() < _say_until:
		return
	_tick = 0.0
	var n := books_inside().size() if not lid_on else 0
	if busy:
		return
	if n > 0:
		_label.text = "%d in the bin\nput the lid on to remove from your library" % n if n > 1 else "1 in the bin\nput the lid on to remove it from your library"
		_label.visible = true
	else:
		_label.visible = false
