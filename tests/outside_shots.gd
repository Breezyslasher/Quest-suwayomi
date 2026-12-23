extends Node
## Renders the outside of each library house and its surroundings.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --path . res://tests/outside_shots.tscn -- <out_dir> [theme...] [season] [light]

var out := "user://outside_shots"


func _ready() -> void:
	get_tree().create_timer(300.0).timeout.connect(func() -> void:
		push_error("outside shots timed out")
		get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	var themes: Array = ["study", "suburban", "penthouse", "treehouse"]
	var season := "summer"
	var light := "day"
	if args.size() > 1:
		themes = args[1].split(",")
	if args.size() > 2:
		season = args[2]
	if args.size() > 3:
		light = args[3]
	var inside := args.size() > 4 and args[4] == "inside"
	DirAccess.make_dir_recursive_absolute(out)
	Settings.use_server("127.0.0.1:4599")
	Settings.volume_covers = false
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await Library.loaded
	await _frames(20)
	var home: HomeRoom = main.home
	var cam: Camera3D = main.player.head
	main.player.gravity = false
	for theme: String in themes:
		Settings.room_theme = theme
		Settings.season = season
		Settings.lighting = light
		Settings.save_settings()
		await _frames(30)
		var h := home.size / 2.0
		var views := {
			"front": [Vector3(5.5, 2.2, h + 11.0), Vector3(0, 2.8, 0)],
			"corner": [Vector3(-h - 7.0, 3.5, -h - 6.0), Vector3(0, 3.0, 0)],
			"door": [Vector3(1.6, 1.7, h + 3.6), Vector3(0, 1.4, h)],
			"high": [Vector3(9.0, 11.0, h + 12.0), Vector3(0, 3.0, 0)],
			"window": [Vector3(h - 1.0, 1.6, h - 1.6), Vector3(h - 1.0, 1.2, h + 10.0)],
			"yard": [Vector3(-2.5, 1.7, h + 6.0), Vector3(-8.0, 0.5, h + 20.0)],
			"side": [Vector3(h + 4.0, 1.7, h + 4.0), Vector3(h + 20.0, 1.0, -10.0)],
		}
		var u := HomeRoom.UPPER_Y
		var back := h - HomeRoom.LANDING
		if inside:
			views = {
				"in_back": [Vector3(0, 1.6, h - 1.0), Vector3(0, 1.3, -h)],
				"in_left": [Vector3(h - 1.0, 1.6, 0.5), Vector3(-h, 1.3, 0.0)],
				"in_right": [Vector3(-h + 1.2, 1.6, -0.5), Vector3(h, 1.3, 0.5)],
				"in_front": [Vector3(0.5, 1.6, -h + 1.0), Vector3(-h + 0.5, 1.0, h - 0.5)],
				"in_stairfoot": [Vector3(-h + 2.4, 1.6, h - 2.8), Vector3(-h, 0.8, h - 0.5)],
				"up_landing": [Vector3(h - 0.5, u + 1.6, h - 0.5), Vector3(-h, u + 1.2, back)],
				"up_left": [Vector3(-0.5, u + 1.6, back - 0.3), Vector3(-h, u + 1.0, -h + 0.5)],
				"up_right": [Vector3(0.5, u + 1.6, back - 0.3), Vector3(h, u + 1.0, -h + 0.5)],
				"up_door": [Vector3(h / 2.0, u + 1.6, -0.5), Vector3(h / 2.0, u + 1.4, h)],
				"up_probe": [Vector3(h - 0.3, u + 1.9, -1.5), Vector3(0.1, u + 1.0, back - 0.2)],
				"up_probe2": [Vector3(-h + 0.3, u + 1.9, -1.5), Vector3(-0.1, u + 1.0, back - 0.2)],
			}
		if inside and theme == "backrooms":
			views = {
				"in_back": [Vector3(0, 1.6, h - 1.6), Vector3(0, 1.3, -h)],
				"in_left": [Vector3(h - 1.0, 1.6, 0.5), Vector3(-h, 1.3, 0.0)],
				"in_front": [Vector3(0.5, 1.6, -h + 1.4), Vector3(-0.5, 1.2, h + 4.0)],
				"glitch": [Vector3(-h + 0.6, 1.6, h - 1.0), Vector3(-h - 1.6, 0.2, h - 1.6)],
				"chair": [Vector3(-h + 2.0, 1.4, h - 2.2), Vector3(-h + 0.3, 0.5, h - 0.4)],
				"maze": [Vector3(0, 1.6, h + 1.5), Vector3(4.0, 1.2, h + 14.0)],
				"l1_back": [Vector3(0, u + 1.6, h - 1.6), Vector3(0, u + 1.3, -h)],
				"l1_side": [Vector3(h - 0.8, u + 1.7, h - 0.8), Vector3(-h, u + 1.0, -1.0)],
				"l1_garage": [Vector3(0, u + 1.6, h - 0.5), Vector3(-6.0, u + 1.0, h + 10.0)],
				"l1_exit": [Vector3(h - 0.5, u + 1.6, h - 0.2), Vector3(h + 1.8, u + 0.2, h - 1.4)],
			}
		elif theme == "penthouse":
			views = {
				"deck": [Vector3(0.4, 1.6, h + 1.5), Vector3(-2.0, -1.5, h + 12.0)],
				"back": [Vector3(-h + 0.5, 1.6, h + 1.6), Vector3(h, 4.5, h - 2.0)],
				"city": [Vector3(0.0, 1.7, h + 1.5), Vector3(30.0, -40.0, h + 120.0)],
				"high": [Vector3(14.0, 14.0, h + 16.0), Vector3(0, 3.0, 0)],
			}
		for k: String in views:
			var v: Array = views[k]
			cam.global_position = v[0]
			cam.look_at(v[1])
			await _frames(6)
			await _shot("%s_%s" % [theme, k])
	Settings.room_theme = "study"
	Settings.season = "auto"
	Settings.lighting = "evening"
	Settings.save_settings()
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)
