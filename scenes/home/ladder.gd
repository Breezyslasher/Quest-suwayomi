class_name Ladder
extends Node3D
## A wooden ladder you really climb. In VR, grab the rails or rungs (grip) and
## pull yourself up hand over hand (XR Tools' climbing); at the top you step
## off onto the floor above. On the desktop, walk up to it and hold W
## to climb; at the top, walk into the hatch and hold W to climb down (S
## goes back the other way).
## Origin at its foot, centred between the rails against the wall; +Z points
## away from the wall, and `top` is the floor it climbs to (local height).

const GRAB_LAYER := 262144  # XR Tools' "climbable" physics layer (20)
const SPEED := 1.2

var top := 3.0
## Above the top floor, how far the rails reach (something to hold on to).
var rail_above := 1.0
var width := 0.54
## Where you step off at the top, and step away at the foot (local).
var top_exit := Vector3(0, 0, 1.25)
var foot_exit := Vector3(0, 0, 0.7)


func _ready() -> void:
	add_to_group("ladders")
	var wood := Mats.pbr("wooden_planks", 1.5, Color(0.8, 0.7, 0.6))
	var s := Slabs.new()
	var length := top + rail_above
	var grab := Ladder.climbable("Climbable")
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * width / 2.0, length / 2.0, 0.14)
		s.add(wood, Vector3(0.07, length, 0.07), at)
		Ladder.grab_shape(grab, Vector3(0.09, length, 0.09), at)
	var y := 0.3
	while y < length - 0.05:
		s.add(wood, Vector3(width, 0.045, 0.05), Vector3(0, y, 0.14))
		Ladder.grab_shape(grab, Vector3(width, 0.06, 0.07), Vector3(0, y, 0.14))
		y += 0.3
	s.build(self, "Ladder")
	add_child(grab)


## Something VR hands can grip and climb by (XR Tools): add its handholds
## with grab_shape, then add it to the scene.
static func climbable(node_name: String) -> Node3D:
	var grab: Node3D = load("res://addons/godot-xr-tools/objects/climbable.tscn").instantiate()
	grab.name = node_name
	(grab as StaticBody3D).collision_layer = GRAB_LAYER
	for c in grab.get_children():
		grab.remove_child(c)
		c.free()
	return grab


static func grab_shape(body: Node3D, size: Vector3, pos: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = pos
	body.add_child(shape)


## Is this (feet) position on the ladder: in front of it, from the floor
## below up through the hatch above?
func holds(feet: Vector3) -> bool:
	var p := to_local(feet)
	return absf(p.x) < width / 2.0 + 0.3 and p.z > -0.1 and p.z < 0.95 and p.y > -0.3 and p.y < top + 0.5


## Is `dir` (world) pointing at the ladder, i.e. towards the wall?
func facing(dir: Vector3) -> bool:
	var d := global_basis.inverse() * dir
	return d.z < -0.35
