class_name Seat
extends UIButton
## Point at a chair, sofa or stool's seat and press to sit down; move (stick
## or WASD) or press B (R on the desktop) to stand up again.
## A child of the furniture model, which faces +Z.

## Set by the app: called with the seat when someone presses it.
static var on_sit: Callable

## Seat heights (on the model, before scaling) where the default is wrong.
const HEIGHTS := {
	"bar_chair_round_01": 0.74,
	"mid_century_lounge_chair": 0.38,
	"Ottoman_01": 0.42,
	"chinese_stool": 0.46,
	"painted_wooden_sofa": 0.47,
	"Rockingchair_01": 0.45,
}
## How far ahead of the model's middle you sit (so not in the backrest).
const FORWARD := 0.06

var seat_y := 0.45
var _box := AABB()
var _hint: Label3D


## Make this model something you can sit on.
static func add(model: Node3D) -> Seat:
	var s := Seat.new()
	s.name = "Seat"
	s.seat_y = float(HEIGHTS.get(str(model.name), 0.45))
	s._box = Seat._local_bounds(model)
	model.add_child(s)
	return s


static func _local_bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := model.global_transform.affine_inverse()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var box := (inv * m.global_transform) * m.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _ready() -> void:
	# Only the seat itself is pointable (not the back or arms), so it never
	# gets in the way of pointing at books beyond.
	var size := Vector3(maxf(0.3, _box.size.x * 0.8), seat_y + 0.12, maxf(0.3, _box.size.z * 0.7))
	var centre := Vector3(_box.get_center().x, size.y / 2.0, _box.get_center().z + 0.05)
	var body := Mats.collider(self, size, centre, UI_LAYER)
	body.set_meta("ui_button", self)
	_hint = Mats.label(self, "Sit", 0.0012, Color(1.0, 0.88, 0.6), Vector3(centre.x, seat_y + 0.35, centre.z), 64)
	_hint.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_hint.outline_size = 16
	_hint.visible = false


func set_hovered(on: bool) -> void:
	_hovered = on
	if _hint != null:
		_hint.visible = on


func press() -> void:
	pressed.emit()
	if on_sit.is_valid():
		on_sit.call(self)


## Where you sit (on the cushion) and which way you face.
func sit_transform() -> Transform3D:
	var model := get_parent() as Node3D
	var at := model.to_global(Vector3(_box.get_center().x, seat_y, _box.get_center().z + FORWARD))
	var fwd := model.global_basis * Vector3(0, 0, 1)
	var yaw := atan2(-fwd.x, -fwd.z)  # a basis whose -Z looks the way the seat faces
	return Transform3D(Basis(Vector3.UP, yaw), at)


## Where you stand up: on the floor just in front of the seat.
func stand_transform() -> Transform3D:
	var t := sit_transform()
	var model := get_parent() as Node3D
	var fwd := (model.global_basis * Vector3(0, 0, 1)).normalized()
	var ahead := t.origin + fwd * (_box.size.z * 0.5 * model.scale.z + 0.45)
	return Transform3D(t.basis, Vector3(ahead.x, model.global_position.y, ahead.z))
