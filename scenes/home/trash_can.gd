class_name TrashCan
extends Node3D
## A metal bin with a lid. Lift the lid off (grip it, or point and press),
## throw or drop books in, and put the lid back on: the books inside leave
## your library. Take a book back out before the lid goes on and it stays.
## Throw the lid hard and it flies flat, spinning, glances off the walls and
## comes back to your hand.

## The lid went back on with these books inside.
signal closed_on(books: Array)
## A thrown lid came back to this hand.
signal caught(hand: Node3D)

const MODEL := "metal_trash_can"
const SCALE := 0.75
## The model's rim height and inside radius (before scaling).
const RIM := 0.906
const INSIDE := 0.26
## How near its seat a lid let go of goes back on.
const SNAP := 0.2
## Let go of moving faster than this (m/s) and the lid is thrown.
const THROW_SPEED := 2.5
## In flight: its speed, how many walls it glances off, and how long it goes
## out before it turns for home.
const FLY_MIN := 6.0
const FLY_MAX := 11.0
const BOUNCES := 3
const OUT_TIME := 1.2
const RADIUS := 0.28 * SCALE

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
## A grabbed lid flies to the hand (like a book): 0 where it was, 1 in hand.
var _fly := 1.0
var _fly_from := Transform3D()
## How fast the hand holding the lid moves (for a throw).
var _hand_vel := Vector3.ZERO
var _hand_last := Vector3.ZERO
## Thrown: flying (not falling) until it's caught.
var flying := false
var bounces := 0
var _thrower: Node3D
var _vel := Vector3.ZERO
var _flight := 0.0
var _spin := 0.0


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
	flying = false
	lid.freeze = true
	lid_on = false
	_hand_last = hand.global_position
	_hand_vel = Vector3.ZERO
	# Held by its handle: the lid hangs just under the hand, flat, a little
	# out in front, however far away it was grabbed from.
	_grip = Transform3D(Basis.IDENTITY, Vector3(0, -0.07, -0.06))
	_fly_from = lid.global_transform
	_fly = 0.0


func holding_lid() -> bool:
	return _holder != null


## Let go of the lid: back on if it's over the can, else it falls.
func release_lid() -> void:
	# Where the hand has it (just after it's picked up, the lid itself can
	# be a frame or two behind).
	var at := lid.global_position
	if _holder != null and is_instance_valid(_holder):
		at = (_holder.global_transform * _grip).origin
	var hand := _holder
	_holder = null
	if over_can(at):
		put_on()
	elif _hand_vel.length() > THROW_SPEED and _hand_vel.normalized().y > -0.6 and is_instance_valid(hand):
		throw(hand, _hand_vel)
	else:
		lid.freeze = false
		lid.sleeping = false
		# Tossed, not hurled across the room.
		lid.linear_velocity = lid.linear_velocity.limit_length(3.0)
		lid.angular_velocity = lid.angular_velocity.limit_length(8.0)


## Is this point over the can, near enough that a lid let go there goes on?
## (Anywhere above its mouth, up to about an arm's drop.)
func over_can(at: Vector3) -> bool:
	var sp := seat().origin
	var up := at.y - sp.y
	return Vector2(at.x - sp.x, at.z - sp.z).length() < 0.3 and up > -0.15 and up < 0.7


## Send the lid flying from this hand, the way the hand was moving.
func throw(hand: Node3D, vel: Vector3) -> void:
	_holder = null
	_thrower = hand
	flying = true
	bounces = 0
	_flight = 0.0
	lid.freeze = true
	lid_on = false
	_vel = vel.normalized() * clampf(vel.length() * 3.0, FLY_MIN, FLY_MAX)


func _physics_process(delta: float) -> void:
	if not flying:
		return
	_flight += delta
	var p := lid.global_position
	var home := _thrower != null and is_instance_valid(_thrower) and _thrower.is_inside_tree()
	var going_back := bounces >= BOUNCES or _flight > OUT_TIME
	if going_back and home:
		var to := _thrower.global_position - p
		if to.length() < 0.3 or _flight > 6.0:
			_catch()
			return
		# Curving round to the hand, faster as it closes in.
		var speed := maxf(_vel.length(), FLY_MIN)
		_vel = _vel.lerp(to.normalized() * speed, minf(1.0, delta * (4.0 + 6.0 / maxf(to.length(), 0.5))))
	elif going_back or _flight > 6.0:
		_drop()
		return
	var step := _vel * delta
	var hit := {}
	# Near the hand, or after glancing about too long (boxed in), it comes
	# straight home through whatever is in the way.
	var near_home := going_back and home and (_thrower.global_position.distance_to(p) < 0.9 or bounces > BOUNCES + 5)
	if not near_home:
		var q := PhysicsRayQueryParameters3D.create(p, p + step + step.normalized() * RADIUS, 1, _ignore())
		hit = get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var n: Vector3 = hit.normal
		_vel = _vel.bounce(n)
		p = (hit.position as Vector3) + n * (RADIUS + 0.01)
		bounces += 1
	else:
		p += step
	# Flat and spinning, tipped a little into its line of flight.
	_spin += delta * 22.0
	var tilt := Basis(Vector3.UP.cross(_vel.normalized()).normalized(), 0.25) if absf(_vel.normalized().y) < 0.95 else Basis.IDENTITY
	lid.global_transform = Transform3D(tilt * Basis(Vector3.UP, _spin), p)


## The lid itself and its own can don't stop it.
func _ignore() -> Array[RID]:
	var out: Array[RID] = [lid.get_rid()]
	for b: Node in find_children("*", "CollisionObject3D", true, false):
		out.append((b as CollisionObject3D).get_rid())
	return out


func _catch() -> void:
	flying = false
	_holder = _thrower
	_hand_last = _thrower.global_position
	_hand_vel = Vector3.ZERO
	_fly_from = lid.global_transform
	_fly = 0.5
	caught.emit(_thrower)


## Nobody to come back to: it falls where it is.
func _drop() -> void:
	flying = false
	lid.freeze = false
	lid.sleeping = false
	lid.linear_velocity = _vel.limit_length(2.0)


## Point and press: lift the lid off and set it down beside the can, or put
## it back on.
func toggle_lid() -> void:
	if busy or _holder != null or flying:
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
			var hp := _holder.global_position
			if delta > 0.0:
				_hand_vel = _hand_vel.lerp((hp - _hand_last) / delta, 0.5)
			_hand_last = hp
			var to := _holder.global_transform * _grip
			if _fly < 1.0:
				_fly = minf(1.0, _fly + delta / 0.18)
				var t := 1.0 - pow(1.0 - _fly, 3.0)
				lid.global_transform = _fly_from.interpolate_with(to, t)
			else:
				lid.global_transform = to
	# A lid dropped (or tossed) that lands on the can goes on properly.
	if not lid.freeze and not lid_on and _holder == null and not flying and not busy:
		var sp := seat().origin
		var lp := lid.global_position
		if Vector2(lp.x - sp.x, lp.z - sp.z).length() < 0.2 and absf(lp.y - sp.y) < 0.12 and lid.linear_velocity.length() < 1.0:
			put_on()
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
