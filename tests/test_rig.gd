extends Node
## Builds the VR rig without a headset and checks XR Tools is wired up:
## the PlayerBody must know about stick movement and turning, and teleport
## must have found the body.
##   godot --headless --path . res://tests/test_rig.tscn

var failures := 0


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _ready() -> void:
	var player := Player.new()
	add_child(player)  # no headset here, so this builds the desktop rig
	player.hands.clear()
	player._build_xr()  # then build the VR rig the way the headset does
	await get_tree().physics_frame
	var body = player._body
	check(body != null, "player body exists")
	var providers: Array = body._movement_providers if body != null else []
	check(providers.has(player._move_direct), "body knows stick movement")
	check(providers.has(player._turn), "body knows turning")
	check(player._teleport != null and player._teleport.player_body == body, "teleport found the body")
	check(body != null and body.camera_node == player.head, "body follows the headset camera")
	check(body != null and body.left_hand_node == player.hands[0].controller, "body knows the left hand")
	var spot := Transform3D(Basis.IDENTITY, Vector3(0.5, 0, 1.65))
	player.xr_active = true  # take the headset code path
	player.place_at(spot)
	player.place_at(spot)  # placing twice must not drift
	check(player.origin.global_position.distance_to(spot.origin) < 0.01, "placing the player puts the play space on the spot (got %s)" % player.origin.global_position)
	check(body.global_position.distance_to(spot.origin) < 0.01, "and the body with it")
	check(body != null and body.collision_mask == 1, "body only collides with walls and floor")
	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
