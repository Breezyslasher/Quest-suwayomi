extends Node
## Runs the real app under an OpenXR runtime (e.g. Monado's simulated HMD),
## then saves what the headset camera sees and reports the rig's state.
##   godot --path . res://tests/xr_probe.tscn -- <out.png>

func _ready() -> void:
	var out := "user://xr_probe.png"
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	Settings.use_server("127.0.0.1:4599")
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	var worst := 0.0
	var worst_at := 0.0
	var start := Time.get_ticks_msec()
	var last := start
	while Time.get_ticks_msec() - start < 25000:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		if now - last > worst:
			worst = now - last
			worst_at = (now - start) / 1000.0
		last = now
	print("longest frame: %d ms at %.1f s" % [worst, worst_at])
	var vp := get_viewport()
	var cam := vp.get_camera_3d()
	var player: Player = main.player
	print("xr_active=", player.xr_active, " use_xr=", vp.use_xr)
	print("current camera=", cam, " path=", cam.get_path() if cam else "none")
	print("head=", player.head, " head pos=", player.head.global_position if player.head else Vector3.ZERO)
	print("origin pos=", player.origin.global_position if player.origin else Vector3.ZERO)
	print("books=", main.home.books_root.get_child_count(), " library error='", Library.last_error, "'")
	print("frames=", Engine.get_frames_drawn(), " fps=", Engine.get_frames_per_second())
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	if img != null:
		img.save_png(out)
	print("saved ", out)
	get_tree().quit()
