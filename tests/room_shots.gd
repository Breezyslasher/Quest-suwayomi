extends Node
## Renders each library room, in different seasons and light, from inside and
## through its windows.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --path . res://tests/room_shots.tscn -- <out_dir>

var out := "user://room_shots"

## [room, season, light]
const RUNS := [
	["study", "summer", "day"],
	["study", "winter", "evening"],
	["penthouse", "winter", "evening"],
	["penthouse", "summer", "lamp"],
	["treehouse", "autumn", "day"],
	["treehouse", "winter", "evening"],
	["suburban", "spring", "day"],
	["suburban", "winter", "lamp"],
]


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func() -> void:
		push_error("room shots timed out")
		get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.use_server("127.0.0.1:4599")
	Settings.volume_covers = false
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await Library.loaded
	await _frames(20)
	var home: HomeRoom = main.home
	var cam: Camera3D = main.player.head
	main.player.gravity = false  # staged camera spots, not walking
	for run: Array in RUNS:
		Settings.room_theme = run[0]
		Settings.season = run[1]
		# Winter in the treehouse: two categories up on the shelves upstairs.
		Settings.upstairs_shelves = {}
		if run[0] == "treehouse" and run[1] == "winter" and Library.shelves.size() >= 2:
			Settings.upstairs_shelves = {"den": int(Library.shelves[0].get("id", 0)), "bedroom": int(Library.shelves[1].get("id", 0))}
		Settings.lighting = run[2]
		Settings.save_settings()
		await _frames(30)
		var name := "%s_%s_%s" % run
		var h := home.size / 2.0
		cam.global_position = Vector3(0, 1.6, 0.2)
		cam.look_at(Vector3(0, 1.4, h))
		await _frames(5)
		await _shot(name + "_front")
		cam.global_position = Vector3(0, 1.6, -h + 1.4)
		cam.look_at(Vector3(0, 1.3, 0))
		await _frames(5)
		await _shot(name + "_room")
		# Open every window, then look out of the first.
		for w: RoomWindow in home.windows:
			w.press()
		await _wait(1.0)
		var w0: RoomWindow = home.windows[0]
		var at := w0.global_position
		var outward := -w0.global_basis.z
		cam.global_position = at + Vector3(0, 0.6 if w0.position.y > 0.5 else 1.6, 0) - outward * 0.9
		cam.look_at(cam.global_position + outward * 10.0 + Vector3(0, -1.0, 0))
		await _frames(5)
		await _shot(name + "_out")
		if run[0] == "penthouse" or run[0] == "treehouse":
			# Out on the terrace or deck, looking down.
			cam.global_position = Vector3(0.4, 1.6, h + 1.5)
			cam.look_at(Vector3(-2.0, -1.5, h + 12.0))
			await _frames(5)
			await _shot(name + "_deck")
		for w: RoomWindow in home.windows:
			w.press()
		# Sitting in the first chair.
		var seats: Array = home.find_children("Seat", "Seat", true, false)
		if not seats.is_empty():
			main.player.sit(seats[0])
			await _frames(5)
			await _shot(name + "_seated")
			main.player.stand()
		if run[0] == "treehouse":
			await _treehouse(home, cam, name)
		elif home.has_stairs():
			await _upstairs(home, cam, name)
		if home.bin != null:
			var b := home.bin.global_position
			cam.global_position = b + Vector3(-0.3, 1.5, -1.6)
			cam.look_at(b + Vector3(0, 0.5, 0))
			await _frames(5)
			await _shot(name + "_bin")
	Settings.room_theme = "study"
	Settings.season = "auto"
	Settings.upstairs_shelves = {}
	Settings.lighting = "evening"
	Settings.save_settings()
	get_tree().quit()


## The fireplace, the ladder, each room upstairs, and the house from outside.
func _treehouse(home: HomeRoom, cam: Camera3D, name: String) -> void:
	var h := home.size / 2.0
	var u := HomeRoom.UPPER_Y
	var views := {
		"fire": [Vector3(-0.6, 1.5, h - 1.0), Vector3(h, 0.9, h - 1.4)],
		"ladder": [Vector3(0.8, 1.6, h - 0.6), Vector3(-h, 2.0, h - 1.7)],
		"bedroom": [Vector3(h - 0.6, u + 1.6, -0.5), Vector3(0, u + 0.7, -h + 0.5)],
		"bedroom2": [Vector3(-h + 0.8, u + 1.6, -h + 0.6), Vector3(h, u + 1.0, -0.2)],
		"den": [Vector3(0.9, u + 1.6, 1.0), Vector3(h, u + 0.7, h / 2.0 + 0.4)],
		"denshelf": [Vector3(h - 1.0, u + 1.6, h - 0.6), Vector3(h / 2.0, u + 1.1, 0.2)],
		"bedshelf": [Vector3(-0.6, u + 1.6, -h + 1.6), Vector3(h, u + 1.1, -h / 2.0 - 0.3)],
		"landing": [Vector3(-0.5, u + 1.6, 0.4), Vector3(-h, u + 0.6, h - 1.2)],
		"house": [Vector3(6.5, 4.5, h + 7.0), Vector3(0, 2.6, 0)],
	}
	for k: String in views:
		var v: Array = views[k]
		cam.global_position = v[0]
		cam.look_at(v[1])
		await _frames(6)
		await _shot("%s_%s" % [name, k])


## The stairs, the landing and both rooms up them.
func _upstairs(home: HomeRoom, cam: Camera3D, name: String) -> void:
	var h := home.size / 2.0
	var u := HomeRoom.UPPER_Y
	var back := h - HomeRoom.LANDING
	var views := {
		"stairs": [Vector3(1.6, 1.6, 0.0), Vector3(-1.0, 1.4, h)],
		"stairs2": [Vector3(-h + 1.4, 1.6, -0.5), Vector3(h, 2.6, h - 0.4)],
		"landing": [Vector3(h - 0.5, u + 1.6, h - 0.4), Vector3(-h, u + 0.6, back)],
		"left": [Vector3(-0.5, u + 1.6, back - 0.4), Vector3(-h, u + 0.6, -h + 0.5)],
		"left2": [Vector3(-h + 0.4, u + 1.6, -h + 0.4), Vector3(0, u + 0.6, back)],
		"right": [Vector3(0.5, u + 1.6, back - 0.4), Vector3(h, u + 0.6, -h + 0.5)],
		"right2": [Vector3(h - 0.4, u + 1.6, -h + 0.4), Vector3(0, u + 0.6, back)],
		"house": [Vector3(6.5, 4.5, h + 7.0), Vector3(0, 2.6, 0)],
	}
	for k: String in views:
		var v: Array = views[k]
		cam.global_position = v[0]
		cam.look_at(v[1])
		await _frames(6)
		await _shot("%s_%s" % [name, k])


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)
