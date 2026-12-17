extends Node
## Renders the app against the mock server and saves screenshots.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --path . res://tests/screenshots.tscn -- <out_dir>

var out := "user://shots"


func _ready() -> void:
	# Never hang a CI run: give up after a minute.
	get_tree().create_timer(90.0).timeout.connect(func() -> void:
		push_error("screenshots timed out")
		get_tree().quit(1))
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.use_server("127.0.0.1:4599")
	Settings.volume_covers = false  # no MangaDex calls from tests
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await Library.loaded
	await _frames(40)
	await _shot("1_room")
	var player: Player = main.player
	var cam: Camera3D = player.head
	# Look at a book from the far end of the room.
	for b in main.home.books_root.get_children():
		if b is Book and b.global_position.z < -main.home.size / 2.0 + 0.6:
			cam.look_at(b.global_transform * Vector3(Book.WIDTH / 2.0, 0, 0))
			break
	await _frames(20)
	await _shot("1b_far")
	# Look at the back wall's bookcase.
	cam.rotation = Vector3(-0.05, 0, 0)
	cam.global_position = Vector3(0, 1.45, -main.home.size / 2.0 + 1.6)
	await _frames(20)
	await _shot("2_shelf")
	# Switch the spine style from the settings, as the wrist menu does: every
	# book on the shelf changes in place.
	var style_before := Settings.spine_style
	Settings.spine_style = "blurred_art" if style_before == "edge_wrap" else "edge_wrap"
	Settings.save_settings()
	await _frames(10)
	await _shot("2b_shelf_other_spines")
	Settings.spine_style = style_before
	Settings.save_settings()
	var books: Array = main.home.books_root.get_children()
	var book: Book = null
	for b in books:
		if b is Book and b.global_position.z < -main.home.size / 2.0 + 0.6:
			book = b
			break
	if book == null:
		book = books[0]
	var hand: HandInput = player.hands[0]
	main.interaction._take(hand, book)
	await _frames(40)
	await _shot("3_held")
	main.interaction._open(book)
	await _wait(4.0)
	await _shot("4_open")
	book.next_page()
	await _wait(2.5)
	await _shot("5_next")
	main.wrist.visible = true
	await _frames(10)
	await _shot("6_menu")
	main.wrist.visible = false
	main._show_setup()
	await _frames(10)
	await _shot("7_setup")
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
