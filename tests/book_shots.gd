extends Node
## Renders an open book from the front, behind, the side and mid-opening.
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --path . res://tests/book_shots.tscn -- <out_dir>

var out := "user://book_shots"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Settings.use_server("127.0.0.1:4599")
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await Library.loaded
	await _frames(20)
	main.player.gravity = false
	var cam: Camera3D = main.player.head
	var book: Book = null
	for n: Node in get_tree().get_nodes_in_group("books") if not get_tree().get_nodes_in_group("books").is_empty() else main.find_children("Book_*", "", true, false):
		if n is Book and int((n as Book).manga.get("chapter_count", 0)) > 10:
			book = n
			break
	if book == null:
		for n: Node in main.find_children("Book_*", "", true, false):
			book = n
			break
	print("book ", book.name, " t=", book.thickness)
	var at := Vector3(0, 1.4, 0)
	book.global_transform = Transform3D(Basis(), at)
	book.open()
	book.float_here()
	book.global_transform = Transform3D(Basis(), at)
	await _frames(3)
	cam.global_position = at + Vector3(0.15, 0.05, -0.35)
	cam.look_at(at)
	await _shot("opening")
	await _wait(1.0)
	# A page turning, posed a quarter, half and three quarters of the way.
	var ob: OpenBook = book._open
	var tilt := deg_to_rad(OpenBook.OPEN_TILT_DEG)
	cam.global_position = at + Vector3(0.35, 0.3, 0.55)
	cam.look_at(at)
	for v: float in [0.25, 0.5, 0.75]:
		ob._flip.visible = true
		ob._flip_faces.front.mesh.visible = true
		ob._flip_faces.back.mesh.visible = true
		var eased := 0.5 - 0.5 * cos(PI * v)
		ob._flip.rotation.y = lerpf(tilt, PI - tilt, eased)
		ob._bend_flip(-OpenBook.FLIP_BEND * sin(PI * pow(v, 0.8)))
		await _frames(2)
		await _shot("turn_%d" % int(v * 100))
	ob._flip.visible = false
	# Falls open at your place: a fifth read, then four fifths.
	for part: float in [0.2, 0.8]:
		ob.set_read_part(part)
		cam.global_position = at + Vector3(0.0, 0.75, 0.1)
		cam.look_at(at, Vector3.FORWARD)
		await _frames(3)
		await _shot("read_%d" % int(part * 100))
		cam.global_position = at + Vector3(0.25, 0.05, -0.55)
		cam.look_at(at)
		await _frames(3)
		await _shot("read_%d_back" % int(part * 100))
	var views := {"front": Vector3(0, 0, 0.7), "back": Vector3(0, 0, -0.7), "side": Vector3(0.3, 0.05, -0.12), "back_angle": Vector3(0.35, 0.15, -0.45), "top": Vector3(0.0, 0.32, -0.02), "front_angle": Vector3(0.45, 0.12, 0.35)}
	for v: String in views:
		cam.global_position = at + (views[v] as Vector3)
		cam.look_at(at, Vector3.UP if v != "top" else Vector3.FORWARD)
		await _frames(3)
		print(v, " book at ", book.global_position)
		await _shot(v)
	# Folding shut, and pulled half open by a second hand.
	cam.global_position = at + Vector3(0.3, 0.12, 0.45)
	cam.look_at(at)
	book.close()
	await _wait(Book.FOLD_TIME * 0.5)
	await _shot("closing")
	await _wait(Book.FOLD_TIME)
	await _shot("closed")
	cam.global_position = at + Vector3(0.12, 0.08, 0.3)
	cam.look_at(at)
	# The spine, closed and as the reader folded shut, from the same spot.
	var spine_cam := book.global_transform * Vector3(0.3, 0.02, 0.0)
	cam.global_position = spine_cam
	cam.look_at(book.global_position)
	await _frames(3)
	await _shot("spine_closed")
	for f: float in [0.0, 0.15]:
		book.pry(f, true)
		await _frames(3)
		await _shot("spine_folded_%d" % int(f * 100))
	book.cancel_pry()
	await _wait(Book.FOLD_TIME + 0.2)
	cam.global_position = at + Vector3(0.12, 0.08, 0.3)
	cam.look_at(at)
	for f: float in [0.3, 0.6]:
		book.pry(f, true)
		await _frames(3)
		await _shot("pulled_%d" % int(f * 100))
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("shot ", name)
