extends Node
## Renders the app against the mock server and saves screenshots.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --path . res://tests/screenshots.tscn -- <out_dir>

var out := "user://shots"
const ROOM_FRONT := 2.2


func _ready() -> void:
	# Never hang a CI run: give up after a minute.
	get_tree().create_timer(240.0).timeout.connect(func() -> void:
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
	var cam0: Camera3D = main.player.head
	main.player.gravity = false  # staged camera spots, not walking
	var keep := cam0.global_transform
	var rs: float = main.home.size
	cam0.global_position = Vector3(-0.3, 1.5, rs / 2.0 - 3.2)
	cam0.look_at(Vector3(rs / 2.0 - 1.0, 0.6, rs / 2.0 - 1.7))
	await _frames(10)
	await _shot("1c_corner")
	cam0.global_position = Vector3(0, 1.6, 0)
	cam0.look_at(Vector3(0, 1.5, rs / 2.0))
	await _frames(10)
	await _shot("1d_front")
	cam0.global_transform = keep
	await _frames(5)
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
	main.setup_panel.visible = false

	# Bookstores: the directory, then a store.
	main._show_directory()
	await _wait(1.0)
	await _shot("8_directory")
	# The Languages page, with a few more languages than the mock server has.
	var dir: StoreDirectory = main.directory
	var real_sources := dir.sources
	dir.sources = real_sources + [
		{"id": "9001", "name": "Mock Books (JA)", "lang": "ja", "nsfw": false},
		{"id": "9002", "name": "Mock Books (PT-BR)", "lang": "pt-BR", "nsfw": false},
		{"id": "9003", "name": "Mangas Mock", "lang": "pt-BR", "nsfw": false},
		{"id": "9004", "name": "Mock Books (ZH)", "lang": "zh-Hans", "nsfw": false},
		{"id": "9005", "name": "Mock Comics", "lang": "all", "nsfw": false},
	]
	Settings.hidden_langs = ["ja", "zh-Hans"]
	dir.set_lang_mode(true)
	await _frames(5)
	await _shot("8b_languages")
	dir.set_lang_mode(false)
	await _frames(5)
	await _shot("8c_directory_filtered")
	Settings.hidden_langs = []
	dir.sources = real_sources
	dir._show_page()
	var src: Dictionary = main.directory.visible_sources().filter(func(x: Dictionary) -> bool: return str(x.id) == "1001")[0]
	Settings.store_look = "classic"
	main.visit_store(src)
	await _wait(3.0)
	var store: BookStore = main.store
	cam.global_transform = store.entrance() * Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
	cam.rotation = Vector3(-0.08, 0, 0)
	await _frames(10)
	await _shot("9_store")
	cam.global_position = store.to_global(Vector3(0, 1.5, -ROOM_FRONT))
	cam.look_at(store.to_global(Vector3(0, 1.4, -BookStore.ROOM_D / 2.0)))
	await _frames(10)
	await _shot("9b_bestsellers")
	cam.global_position = store.to_global(BookStore.TABLE_POS + Vector3(0, 1.55, 0.9))
	cam.look_at(store.to_global(BookStore.TABLE_POS + Vector3(0, 0.8, -0.1)))
	await _frames(10)
	await _shot("9c_new_arrivals")
	cam.global_position = store.to_global(Vector3(-0.5, 1.6, 0.5))
	cam.look_at(store.to_global(Vector3(-BookStore.ROOM_W / 2.0, 1.1, -1.5)))
	await _frames(10)
	await _shot("9d_store_left")
	# Search at the catalogue: results on the left wall.
	store.search("fox")
	await _wait(2.0)
	cam.global_position = store.to_global(Vector3(-BookStore.ROOM_W / 2.0 + 2.3, 1.6, BookStore.SEARCH_Z + 0.9))
	cam.look_at(store.to_global(Vector3(-BookStore.ROOM_W / 2.0, 1.2, BookStore.SEARCH_Z + 0.4)))
	await _frames(10)
	await _shot("9f_search")
	cam.global_position = store.to_global(Vector3(0.0, 1.6, 0.0))
	cam.look_at(store.to_global(Vector3(BookStore.ROOM_W / 2.0, 0.8, 2.6)))
	await _frames(10)
	await _shot("9e_store_nook")
	# Pick a bestseller up (its blurb comes for the back), then buy it.
	var sale: Book = store.shelves.POPULAR.books[2]
	main.interaction._take(hand, sale)
	await _wait(1.5)
	await _shot("10_store_book")
	main.interaction.put_away_all()
	sale.global_position = store._counter.to_global(Vector3(0, BookStore.COUNTER_TOP + 0.1, 0.3))
	store.try_checkout(sale)
	await _wait(0.8)
	cam.global_position = store._counter.to_global(Vector3(-1.3, 1.6, 0.2))
	cam.look_at(store._counter.to_global(Vector3(0, 1.3, 0.1)))
	await _frames(10)
	await _shot("11_checkout")
	# A sample read of another.
	var sample: Book = store.shelves.POPULAR.books[4]
	cam.global_position = store.to_global(Vector3(0, 1.6, -2.0))
	cam.rotation = Vector3(-0.1, 0, 0)
	main.interaction._take(hand, sample)
	main.interaction._open(sample)
	await _wait(4.0)
	await _shot("12_sample")
	main.interaction.put_away_all()
	# Every store look: from the door, and the right-hand corner.
	for look: String in StoreLook.LOOKS:
		Settings.store_look = look
		main.visit_store(src)
		await _wait(2.5)
		cam.global_transform = store.entrance() * Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 0))
		cam.rotation = Vector3(-0.08, 0, 0)
		await _frames(10)
		await _shot("13_look_%s" % look)
		cam.global_position = store.to_global(Vector3(-1.0, 1.6, -0.5))
		cam.look_at(store.to_global(Vector3(BookStore.ROOM_W / 2.0, 1.0, 2.2)))
		await _frames(10)
		await _shot("13_look_%s_nook" % look)
	Settings.store_look = "auto"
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
