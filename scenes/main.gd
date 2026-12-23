extends Node3D
## Ties the app together: the library room, the player, pointing/grabbing,
## the wrist menu and the server setup panel.

var home: HomeRoom
var player: Player
var interaction: Interaction
var setup_panel: SetupPanel
var store: BookStore
var directory: StoreDirectory
## Where you are: "home" or "store".
var place := "home"
var wrist: WristMenu
var board: Node3D
var _board_title: Label3D
var _board_text: Label3D
var _placed := false
var _hint: Label
var _frame_ms := 0
var _next_stats := 0


func _ready() -> void:
	Diag.log("app starting")
	home = HomeRoom.new()
	home.name = "Home"
	add_child(home)

	player = Player.new()
	player.name = "Player"
	add_child(player)
	player.place_at(home.start_transform())
	Diag.log("player ready, VR=%s" % player.xr_active)

	interaction = Interaction.new()
	interaction.name = "Interaction"
	add_child(interaction)
	interaction.setup(player)
	interaction.menu_pressed.connect(_toggle_menu)

	setup_panel = SetupPanel.new()
	setup_panel.name = "SetupPanel"
	setup_panel.visible = false
	add_child(setup_panel)
	setup_panel.connected.connect(func() -> void:
		setup_panel.visible = false
		Library.refresh())

	_build_stores()
	_build_wrist_menu()
	_build_board()
	if not player.xr_active:
		_build_desktop_overlay()

	Settings.changed.connect(home.apply_settings)
	Seat.on_sit = func(seat: Seat) -> void: player.sit(seat)
	home.noclip.connect(func(to: Transform3D) -> void: player.place_at(to))
	Library.loading_started.connect(func() -> void:
		_show_board("Stocking the shelves...", "Fetching your library from %s" % Api.base_url())
		wrist.set_status("Loading..."))
	Library.loaded.connect(_on_loaded)
	Library.failed.connect(_on_failed)

	Diag.log("scene ready, server configured=%s" % Api.is_configured())
	if Api.is_configured():
		Library.refresh()
	else:
		_show_board("Welcome", "Connect to your Suwayomi server to fill these shelves.")
		_show_setup.call_deferred()


func _on_loaded() -> void:
	Diag.log("library loaded: %d series on %d shelves" % [Library.mangas.size(), Library.shelves.size()])
	home.build(Library.shelves)
	if not _placed and place == "home":
		_placed = true
		player.place_at(home.start_transform())
	var count := Library.mangas.size()
	var name := Library.server_name if not Library.server_name.is_empty() else "Suwayomi"
	wrist.set_status("%s: %d series on %d shelves" % [name, count, Library.shelves.size()])
	if count == 0:
		_show_board("Your library is empty", "Add series to your library in Suwayomi, then press Reload library on your wrist menu.")
	else:
		board.visible = false


func _on_failed(message: String) -> void:
	Diag.log("library failed: " + message)
	wrist.set_status(message)
	_show_board("Couldn't load your library", "%s\n\nCheck the server on your wrist menu (left menu button), then try again." % message)
	if not Api.is_configured():
		_show_setup()


# ------------------------------------------------------------------ wrist menu

func _build_wrist_menu() -> void:
	wrist = WristMenu.new()
	wrist.name = "WristMenu"
	wrist.visible = false
	if player.xr_active:
		# Above the back of the left wrist, tilted towards your eyes.
		var left: XRController3D = player.hands[0].controller
		left.add_child(wrist)
		wrist.position = Vector3(0.02, 0.07, 0.06)
		wrist.rotation_degrees = Vector3(-50, 0, 0)
	else:
		player.head.add_child(wrist)
		wrist.position = Vector3(0, -0.02, -0.4)
	wrist.server_pressed.connect(func() -> void:
		wrist.visible = false
		_show_setup())
	wrist.reload_pressed.connect(func() -> void: Library.refresh())
	wrist.tidy_pressed.connect(func() -> void: interaction.tidy_up())
	wrist.stores_pressed.connect(func() -> void:
		wrist.visible = false
		_show_directory())
	wrist.home_pressed.connect(func() -> void:
		wrist.visible = false
		go_home())


# ---------------------------------------------------------------- bookstores

func _build_stores() -> void:
	# Far off from the house, so the two never overlap.
	store = BookStore.new()
	store.name = "BookStore"
	store.position = Vector3(0, 0, 400)
	add_child(store)
	store.home_pressed.connect(go_home)
	store.stores_pressed.connect(_show_directory)
	store.bought.connect(func(m: Dictionary) -> void:
		home.add_book(m)
		var name := Library.server_name if not Library.server_name.is_empty() else "Suwayomi"
		wrist.set_status("%s: %d series on %d shelves" % [name, Library.mangas.size(), Library.shelves.size()]))
	directory = StoreDirectory.new()
	directory.name = "StoreDirectory"
	directory.visible = false
	add_child(directory)
	directory.store_chosen.connect(visit_store)
	directory.home_pressed.connect(func() -> void:
		directory.visible = false
		go_home())


func _show_directory() -> void:
	if not Api.is_configured():
		_show_setup()
		return
	_place_panel(directory, 0.9)
	directory.visible = true
	directory.refresh()


## Off to a bookstore. The house is hidden meanwhile (nothing of it to draw).
func visit_store(src: Dictionary) -> void:
	Diag.log("visiting store '%s' (%s)" % [src.get("name", ""), src.get("id", "")])
	interaction.put_away_all()
	directory.visible = false
	board.visible = false
	store.open_source(src)
	home.visible = false
	home.use_environment(store.environment)
	place = "store"
	player.place_at(store.entrance())


## Back home: the store closes (its books go) and you're at your shelves.
func go_home() -> void:
	directory.visible = false
	if place == "home":
		return
	interaction.put_away_all()
	store.clear()
	home.visible = true
	home.use_environment(null)
	place = "home"
	player.place_at(home.start_transform())


func _toggle_menu(_side: String) -> void:
	wrist.visible = not wrist.visible


func _show_setup() -> void:
	interaction.put_away_all()
	# Right after launch the headset may not be tracking yet (your head reads
	# as being on the floor): give it up to two seconds to find your height.
	var waited := 0.0
	while player.xr_active and player.head.position.y < 0.5 and waited < 2.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	_place_panel(setup_panel, 0.85)
	setup_panel.visible = true


## Stand a panel in front of you, a little above eye level, tilted to you.
func _place_panel(panel: Node3D, distance: float) -> void:
	var head := player.head
	var fwd := -head.global_basis.z
	fwd.y = 0
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var pos := head.global_position + fwd * distance
	pos.y = head.global_position.y + 0.12
	panel.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), pos).rotated_local(Vector3.RIGHT, deg_to_rad(-12))


# ---------------------------------------------------------------- status board

func _build_board() -> void:
	board = Node3D.new()
	board.name = "StatusBoard"
	add_child(board)
	Mats.box(board, Vector3(1.4, 0.6, 0.02), Vector3(0, 0, -0.012), Mats.lit(Color(0.08, 0.09, 0.12), 0.6))
	Mats.box(board, Vector3(1.4, 0.008, 0.024), Vector3(0, 0.296, -0.01), Mats.glow(Color(0.95, 0.6, 0.25), 1.5))
	_board_title = Mats.label(board, "", 0.0014, Color(0.98, 0.92, 0.8), Vector3(0, 0.19, 0), 64)
	_board_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_board_text = Mats.label(board, "", 0.0009, Color(0.8, 0.82, 0.9), Vector3(0, 0.02, 0), 40)
	_board_text.width = 1.3 / 0.0009
	_board_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_board_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	board.visible = false


func _show_board(title: String, text: String) -> void:
	_board_title.text = title
	_board_text.text = text
	var start := home.start_transform()
	board.global_transform = Transform3D(Basis.IDENTITY, start.origin + Vector3(0, 1.55, -1.6))
	board.visible = true


# ------------------------------------------------------------ desktop overlay

func _build_desktop_overlay() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var dot := ColorRect.new()
	dot.color = Color(1, 0.85, 0.55, 0.9)
	dot.size = Vector2(6, 6)
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.position -= Vector2(3, 3)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(dot)
	_hint = Label.new()
	_hint.text = "Middle-click: look around (Esc frees the mouse)   WASD: walk   Aim with the dot\nRight mouse: hold a book   Left mouse: open / next page / press   F: previous page   R: close\nQ/E: turn pages   Wheel: resize the open book   Tab: menu"
	_hint.position = Vector2(12, 8)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hint)


## Report any frame where the app froze, so a log shows what stalled.
func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _frame_ms > 0 and now - _frame_ms > 300:
		# Where the time went: scripts, physics, or (neither) drawing.
		var marks := Diag.take_marks()
		Diag.log("FROZE for %d ms (scripts %.0f ms, physics %.0f ms, draw calls %d, books on shelves: %d)%s" % [
			now - _frame_ms,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			home.books_root.get_child_count(),
			(": " + marks) if not marks.is_empty() else ""])
	else:
		Diag.take_marks()
	_frame_ms = now
	if now >= _next_stats:
		_next_stats = now + 10000
		Diag.log("fps %d, draw calls %d, objects %d, books %d" % [Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), home.books_root.get_child_count()])
