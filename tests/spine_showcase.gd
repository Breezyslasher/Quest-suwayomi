extends Node3D
## Renders real series as the app builds them: the volume cover, then its
## spine in each style (A: Edge Wrap, D: Blurred Art). Uses the live
## MangaDex API.
##   godot --path . res://tests/spine_showcase.tscn -- <out.png>

# title, AniList ID (as if tracked in Suwayomi), chapter you're up to, chapters
const EXAMPLES := [
	["Sousou no Frieren", 118586, 60.0, 140],
	["One Piece", 30013, 1050.0, 1130],
	["Chainsaw Man", 105778, 1.0, 190],
	["SPY×FAMILY", 108556, 30.0, 110],
	["Berserk", 30002, 200.0, 380],
	["Kaguya-sama: Love is War", 87395, 120.0, 281],
]
const PER_ROW := 3

var out := "user://spines.png"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	get_tree().create_timer(150.0).timeout.connect(func() -> void:
		push_error("showcase timed out")
		get_tree().quit(1))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.15, 0.14)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(1, 0.97, 0.92)
	env.environment.ambient_light_energy = 0.55
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-25, 20, 0)
	sun.light_energy = 0.9
	add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	get_window().size = Vector2i(1800, 1060)
	cam.size = 0.56
	cam.position = Vector3(0, -0.01, 1)
	add_child(cam)

	var books: Array = []
	var pitch := 0.3
	for i in EXAMPLES.size():
		var e: Array = EXAMPLES[i]
		var m := {
			"id": i + 1, "title": e[0], "thumbnail": "", "trackers": {2: e[1]},
			"progress_chapter": e[2], "chapter_count": e[3], "unread": 0,
		}
		var x := (i % PER_ROW - (PER_ROW - 1) / 2.0) * pitch
		var y := 0.13 - (i / PER_ROW) * 0.265
		var front := Book.new()
		front.setup(m.duplicate(true), Transform3D(Basis.IDENTITY, Vector3(x - 0.06, y, 0)))
		add_child(front)
		var pair := [front]
		for s in 2:
			Settings.spine_style = Settings.SPINE_STYLES[s]
			var spine := Book.new()
			spine.setup(m.duplicate(true), Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(x + 0.042 + s * 0.075, y, 0)))
			add_child(spine)
			pair.append(spine)
		books.append(pair)
		var cap := Mats.label(self, "%s · up to ch. %s\ncover   ·   A   ·   D" % [e[0], str(int(e[2]))], 0.00026, Color(0.92, 0.9, 0.85), Vector3(x, y - Book.HEIGHT / 2.0 - 0.012, 0.1), 40)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.vertical_alignment = VERTICAL_ALIGNMENT_TOP

	# Wait until every book has its volume cover (or gave up).
	for pair in books:
		for b in pair:
			var url: String = await VolumeCovers.cover_url(b.manga)
			print(b.manga.title, " -> ", url if not url.is_empty() else "(no match)")
	await get_tree().create_timer(3.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()
