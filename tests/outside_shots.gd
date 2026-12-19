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
		if theme == "penthouse":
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
