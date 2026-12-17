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
	for run: Array in RUNS:
		Settings.room_theme = run[0]
		Settings.season = run[1]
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
	Settings.room_theme = "study"
	Settings.season = "auto"
	Settings.lighting = "evening"
	Settings.save_settings()
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)
