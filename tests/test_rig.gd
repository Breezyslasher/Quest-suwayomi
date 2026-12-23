extends Node
## Builds the VR rig without a headset and checks XR Tools is wired up:
## the PlayerBody must know about stick movement and turning, and teleport
## must have found the body.
##   godot --headless --path . res://tests/test_rig.tscn

var failures := 0


func check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _ready() -> void:
	var player := Player.new()
	add_child(player)  # no headset here, so this builds the desktop rig
	player.hands.clear()
	player._build_xr()  # then build the VR rig the way the headset does
	await get_tree().physics_frame
	var body = player._body
	check(body != null, "player body exists")
	var providers: Array = body._movement_providers if body != null else []
	check(providers.has(player._move_direct), "body knows stick movement")
	check(providers.has(player._turn), "body knows turning")
	check(player._climb != null and providers.has(player._climb), "body knows climbing")
	check(player._pickups.size() == 2 and player._pickups.all(func(p: Node) -> bool: return int(p.get("grab_collision_mask")) == Ladder.GRAB_LAYER), "both hands can grab a ladder, and only a ladder")
	check(player._teleport != null and player._teleport.player_body == body, "teleport found the body")
	check(body != null and body.camera_node == player.head, "body follows the headset camera")
	check(body != null and body.left_hand_node == player.hands[0].controller, "body knows the left hand")
	var spot := Transform3D(Basis.IDENTITY, Vector3(0.5, 0, 1.65))
	player.xr_active = true  # take the headset code path
	player.place_at(spot)
	player.place_at(spot)  # placing twice must not drift
	check(player.origin.global_position.distance_to(spot.origin) < 0.01, "placing the player puts the play space on the spot (got %s)" % player.origin.global_position)
	check(body.global_position.distance_to(spot.origin) < 0.01, "and the body with it")
	check(body != null and body.collision_mask == 1, "body only collides with walls and floor")
	# Sitting in VR: the body holds still, the view goes onto the seat.
	var chair := Node3D.new()
	add_child(chair)
	chair.name = "GreenChair_01"
	chair.position = Vector3(2.0, 0, 3.0)
	chair.rotation.y = PI / 2.0
	Mats.box(chair, Vector3(0.6, 0.45, 0.6), Vector3(0, 0.225, 0), Mats.lit(Color.GRAY))
	var vseat := Seat.add(chair)
	player.sit(vseat)
	var want := vseat.sit_transform().origin + Vector3(0, Player.SEATED_EYE, 0)
	check(not bool(body.enabled) and player.head.global_position.distance_to(want) < 0.01, "VR: sitting puts your eyes over the seat, body held still (%s)" % player.head.global_position)
	# Lean over a little, as you would sitting down, then get up.
	player.head.position = Vector3(0.15, 1.1, 0.1)
	player.stand()
	var up := vseat.stand_transform().origin
	var cam_flat := Vector2(player.head.global_position.x, player.head.global_position.z)
	check(bool(body.enabled) and not player.is_seated(), "VR: standing up frees the body again")
	check(absf(player.origin.global_position.y - up.y) < 0.01 and cam_flat.distance_to(Vector2(up.x, up.z)) < 0.01, "VR: getting up puts your view over the spot, floor on the floor (origin %s, head %s)" % [player.origin.global_position, player.head.global_position])
	check((body as Node3D).global_position.distance_to(up) < 0.01, "VR: and the body under you")
	player.head.position = Vector3.ZERO
	chair.queue_free()
	await _test_spines()
	_test_open_spine()
	await _test_fold()
	await _test_two_hand_open(player)
	await _test_collision()
	await _test_physics()
	await _test_neighbours()
	await _test_reshelve()
	await _test_bin()
	await _test_store()
	await _test_directory()
	await _test_corners()
	await _test_store_looks()
	await _test_rooms()
	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## A book's spine follows the spine-style setting live.
func _test_spines() -> void:
	var saved := Settings.spine_style
	Settings.spine_style = "edge_wrap"
	var book := Book.new()
	book.setup({"id": 1, "title": "Sousou no Frieren", "thumbnail": "", "chapter_count": 140, "unread": 3}, Transform3D.IDENTITY)
	add_child(book)
	await get_tree().process_frame
	check(book._spine_label.text.replace("\n", " ") == "SOUSOU NO FRIEREN", "spine title is uppercase (got %s)" % book._spine_label.text)
	check(book._spine_face_mat.get_shader_parameter("style") == 0, "edge wrap spine")
	book._volume = 7.0
	Settings.spine_style = "blurred_art"
	Settings.changed.emit()
	check(book._spine_face_mat.get_shader_parameter("style") == 1, "switching the setting swaps the spine")
	check(book._spine_label.font != Book.spine_font("edge_wrap"), "and its title font")
	check(book._volume_label.visible and book._volume_label.text == "7", "blurred art shows the volume number")
	Settings.spine_style = "edge_wrap"
	Settings.changed.emit()
	check(not book._volume_label.visible, "edge wrap has no volume number")
	check(book._badge.position.y > Book.HEIGHT / 2.0, "unread tab sits above the book")
	Settings.spine_style = saved
	book.queue_free()


## The open book's spine joins both covers at their inner edges, open,
## halfway and shut, and each half's pages are half the book thick.
func _test_open_spine() -> void:
	var ob := OpenBook.new()
	add_child(ob)
	var t := 0.05
	ob.build(0.13, 0.19, Color.GRAY, t)
	ob.dress(Mats.lit(Color.RED), Mats.lit(Color.BLUE), Mats.lit(Color.GREEN), null, null)
	check(is_equal_approx(ob.side_depth("left") + ob.side_depth("right"), t) and is_equal_approx(ob.side_depth("left"), t / 2.0), "half read, each half's pages are half the book thick")
	for deg: float in [OpenBook.OPEN_TILT_DEG, 45.0, 90.0]:
		ob.set_halves(deg_to_rad(deg))
		ob._shape_spine()
		var verts := PackedVector3Array()
		for si: int in [0, 2, 3]:  # the spine and the covers' strips onto it
			verts.append_array(ob._spine.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
		var ends := [
			ob.on_half("left", Vector3(-t / 2.0, 0.095, ob.side_z("left") - 0.0002)),
			ob.on_half("right", Vector3(t / 2.0, 0.095, ob.side_z("right") - 0.0002)),
		]
		for e: Vector3 in ends:
			var near := INF
			for v: Vector3 in verts:
				near = minf(near, v.distance_to(e))
			check(near < 0.0001, "open book at %d deg: spine meets the cover edge %s (off by %.4f)" % [int(deg), e, near])
	# Shut: the pages lie face to face and the book is as thick as the
	# closed one, its spine flat across the back.
	var lp := ob.on_half("left", Vector3(-0.06, 0, OpenBook.HINGE_Z))
	var rp := ob.on_half("right", Vector3(0.06, 0, OpenBook.HINGE_Z))
	check(lp.distance_to(rp) < 0.0005, "shut, the two pages meet (%s, %s)" % [lp, rp])
	var lc := ob.on_half("left", Vector3(-0.06, 0, ob.side_z("left")))
	var rc := ob.on_half("right", Vector3(0.06, 0, ob.side_z("right")))
	check(absf(lc.distance_to(rc) - t) < 0.0005, "and the covers are the book's thickness apart (%.4f)" % lc.distance_to(rc))
	var mid: Vector3 = ob._spine_face.position
	check(absf(mid.z - OpenBook.HINGE_Z) < 0.002, "the spine's middle lies across the back (z %.4f)" % mid.z)
	check(ob._spine.mesh.get_surface_count() == 4, "spine has page edges top and bottom, and cover strips")
	# Shut, the spine is flat across the back from corner to corner, as wide
	# as the book, like the closed book's.
	var band: PackedVector3Array = ob._spine.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lo := INF
	var hi := -INF
	var depth := 0.0
	for v: Vector3 in band:
		lo = minf(lo, v.x)
		hi = maxf(hi, v.x)
		depth = maxf(depth, absf(v.z - (OpenBook.HINGE_Z - 0.0002)))
	check(absf(hi - lo - t) < 0.001 and depth < 0.0005, "shut, the spine is flat and the book's full thickness (%.4f wide, %.4f deep)" % [hi - lo, depth])
	# Most of the way through: the pages read lie on the front cover's side.
	ob.set_read_part(0.8)
	check(ob.side_depth("right") > ob.side_depth("left") * 3.0 and is_equal_approx(ob.side_depth("left") + ob.side_depth("right"), t), "80%% read, most pages lie on the front's side (%.4f vs %.4f)" % [ob.side_depth("right"), ob.side_depth("left")])
	lc = ob.on_half("left", Vector3(-0.06, 0, ob.side_z("left")))
	rc = ob.on_half("right", Vector3(0.06, 0, ob.side_z("right")))
	check(absf(lc.distance_to(rc) - t) < 0.0005, "and shut it's still the book's thickness (%.4f)" % lc.distance_to(rc))
	# Reading moves pages across: chapter 5 of 10, past its first half.
	ob.chapters = []
	for i in 10:
		ob.chapters.append({"id": i})
	ob.ch_idx = 4
	ob.page_urls = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]
	ob.spread = [4, 5]
	ob._update_read_part()
	check(absf(ob.read_part - 0.46) < 0.001, "reading chapter 5 of 10, page 6 of 10: 46%% read (%.3f)" % ob.read_part)
	check(Book.read_part_of({"chapter_count": 40, "unread": 10}) == 0.75 and Book.read_part_of({"chapter_count": 40, "unread": 0}) == 0.0, "before it opens, the library's counts say how far you are")
	# A turning page bends: flat when still, curled as it turns.
	ob._bend_flip(0.0)
	var flat: PackedVector3Array = ob._flip_sheet.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var flat_ok := true
	for v: Vector3 in flat:
		flat_ok = flat_ok and absf(v.z) < 0.0002
	check(flat_ok, "a page at rest lies flat")
	ob._bend_flip(-1.0)
	var bent: PackedVector3Array = ob._flip_sheet.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var edge_top := Vector3.ZERO
	var edge_bottom := Vector3.ZERO
	var spine_ok := true
	for v: Vector3 in bent:
		if v.y > 0.08 and v.x < edge_top.x:
			edge_top = v
		if v.y < -0.08 and v.x < edge_bottom.x:
			edge_bottom = v
		if absf(v.x) < 0.0001:
			spine_ok = spine_ok and absf(v.z) < 0.0002
	check(spine_ok and edge_top.z < -0.02, "turning, its free edge curls back while the spine end stays put (edge z %.3f)" % edge_top.z)
	check(edge_top.z < edge_bottom.z - 0.003, "the top curls more than the bottom, so the curl runs corner to corner")
	var arc := 0.0
	var prev := Vector3(0, edge_top.y, 0)
	var row: Array[Vector3] = []
	for v: Vector3 in bent:
		if is_equal_approx(v.y, edge_top.y) and v.z < 0.00015:
			row.append(v)
	row.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x > b.x)
	for v: Vector3 in row:
		arc += Vector2(v.x - prev.x, v.z - prev.z).length()
		prev = v
	check(absf(arc - 0.13 * 0.96) < 0.01, "and the paper keeps its length (%.3f m)" % arc)
	ob.queue_free()


## Opening folds the book open from where the closed book is, closing folds
## it shut again, and a second hand can pull it open.
func _test_fold() -> void:
	var book := Book.new()
	book.setup({"id": 1, "title": "Fold", "thumbnail": "", "chapter_count": 60}, Transform3D.IDENTITY)
	add_child(book)
	await get_tree().process_frame
	book.pry(0.0, true)
	var ob := book._open
	# Shut, the open book's spine sits on the closed book's spine.
	var spine_mid := book.global_transform.affine_inverse() * ob.to_global(ob._spine_face.position)
	check(absf(spine_mid.x - Book.WIDTH / 2.0) < 0.003 and absf(spine_mid.z) < 0.003, "folded shut, the spine is where the closed book's is (%s)" % spine_mid)
	var front := book.global_transform.affine_inverse() * ob.to_global(ob.on_half("right", Vector3(0.06, 0, ob.side_z("right"))))
	check(absf(front.z - book.thickness / 2.0) < 0.002, "and the front cover where its front is (%s)" % front)
	book.pry(0.5, true)
	var back_before := ob.to_global(ob.on_half("left", Vector3(-0.06, 0, ob.side_z("left"))))
	book.pry(0.8, true)
	var back_after := ob.to_global(ob.on_half("left", Vector3(-0.06, 0, ob.side_z("left"))))
	check(back_before.distance_to(back_after) < 0.001, "pulling the front cover keeps the back half still")
	check(not book._closed.visible and ob.visible, "while pulled open the open book shows")
	book.cancel_pry()
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	check(book._closed.visible and not ob.visible and not book.is_open, "let go early, it falls shut")
	book.open()
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	check(book.is_open and ob.visible and ob.transform.origin.length() < 0.001, "opening folds it out to the reading spot")
	book.close()
	check(ob.visible and not book._closed.visible, "closing folds it first")
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	check(book._closed.visible and not ob.visible, "then the closed book is back")
	book.pry(0.0, false)
	book.pry(0.9, false)
	book.open()
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	check(book.is_open and absf(ob.scale.x - book._scale) < 0.01 and ob.transform.origin.length() < 0.001, "pulled most of the way, it opens the rest by itself")
	book.close()
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	book.queue_free()


## Things are solid in their own shape: a book lands on a table top and on
## a bookcase's shelf (not on a block round it), and the desktop walker
## stops at a wall and slides along it.
func _test_collision() -> void:
	var world := Node3D.new()
	add_child(world)
	world.position = Vector3(40, 0, 40)
	Mats.collider(world, Vector3(10, 0.2, 10), Vector3(0, -0.1, 0), 1)
	var table := Mats.model(world, "side_table_01", Vector3.ZERO)
	var top := Mats.bounds(table).end.y
	var bc := Bookcase.new()
	bc.columns = 1
	bc.position = Vector3(2, 0, 0)
	world.add_child(bc)
	var hand := Node3D.new()
	world.add_child(hand)
	await get_tree().physics_frame
	var drops := [
		# (The book hangs 10 cm in front of the hand: drop it over the middle.)
		[Vector3(0, top + 0.3, 0.1), top, "on the table top"],
		[Vector3(2, Bookcase.FIRST_BOARD + Bookcase.ROW_H * 2.0 + 0.2, 0.02), Bookcase.FIRST_BOARD + Bookcase.ROW_H * 2.0, "on the bookcase's shelf"],
	]
	for d: Array in drops:
		var book := Book.new()
		book.setup({"id": 900 + drops.find(d), "title": "Drop", "thumbnail": "", "chapter_count": 10}, Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))
		world.add_child(book)
		hand.global_position = world.to_global(d[0])
		book.grab(hand, null)
		for i in 20:
			await get_tree().process_frame
		book.drop()
		for i in 150:
			await get_tree().physics_frame
		await get_tree().process_frame
		# However it came to rest, its lowest corner.
		var low := INF
		for cx: float in [-1.0, 1.0]:
			for cy: float in [-1.0, 1.0]:
				for cz: float in [-1.0, 1.0]:
					var c := book.global_transform * (Vector3(Book.WIDTH * cx, Book.HEIGHT * cy, book.thickness * cz) / 2.0)
					low = minf(low, world.to_local(c).y)
		var want: float = d[1]
		check(absf(low - want) < 0.05, "a dropped book lands %s (its underside at %.3f, want %.3f)" % [d[2], low, want])
		book.queue_free()
	# A held book stops at a wall instead of going through, and follows the
	# hand again once it comes back.
	Mats.collider(world, Vector3(0.2, 3, 2), Vector3(5, 1.5, 0), 1)
	await get_tree().physics_frame
	var held := Book.new()
	held.setup({"id": 950, "title": "Held", "thumbnail": "", "chapter_count": 10}, Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))
	world.add_child(held)
	hand.global_position = world.to_global(Vector3(4, 1.2, 0))
	held.grab(hand, null)
	for i in 20:
		await get_tree().process_frame
	for i in 40:
		hand.global_position = world.to_global(Vector3(4.0 + 2.0 * (i + 1) / 40.0, 1.2, 0))
		await get_tree().process_frame
	var bx := world.to_local(held.global_position).x
	check(bx < 4.9 - Book.WIDTH / 2.0 + 0.01 and bx > 4.6, "a held book stops at a wall (x %.3f, the wall at 4.9)" % bx)
	for i in 40:
		hand.global_position = world.to_global(Vector3(6.0 - 2.0 * (i + 1) / 40.0, 1.2, 0))
		await get_tree().process_frame
	bx = world.to_local(held.global_position).x
	check(absf(bx - 4.0) < 0.01, "and follows the hand again when it comes back (x %.3f)" % bx)
	held.return_to_shelf()
	held.queue_free()
	# Inside a shelf is open: there's room for books between the boards.
	var q := PhysicsPointQueryParameters3D.new()
	q.collision_mask = 1
	q.position = world.to_global(Vector3(2, Bookcase.FIRST_BOARD + Bookcase.ROW_H * 0.5, 0))
	check(world.get_world_3d().direct_space_state.intersect_point(q).is_empty(), "a bookcase is open between its shelves")
	# The desktop walker meets a wall.
	Mats.collider(world, Vector3(0.2, 3, 6), Vector3(-3, 1.5, 0), 1)
	var p := Player.new()
	add_child(p)
	p.place_at(Transform3D(Basis(Vector3.UP, PI / 2.0), world.to_global(Vector3(-1.5, 0, 0))))  # facing -x, at the wall
	for i in 120:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		await get_tree().physics_frame
	var feet := world.to_local(p.head.global_position)
	check(feet.x > -2.9 + Player.BODY_RADIUS - 0.05 and feet.x < -2.5, "walking into a wall stops you at it (x %.2f)" % feet.x)
	var z0 := feet.z
	p._yaw = PI / 2.0 + 0.6
	for i in 30:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		await get_tree().physics_frame
	feet = world.to_local(p.head.global_position)
	check(absf(feet.z - z0) > 0.3 and feet.x > -2.9 + Player.BODY_RADIUS - 0.05, "and you slide along it (moved %.2f m)" % absf(feet.z - z0))
	p.queue_free()
	world.queue_free()


## A hand whose buttons the test presses.
class FakeHand extends HandInput:
	var down := {}

	func update() -> void:
		_prev = _now
		_now = down.duplicate()


## Hold a closed book in one hand, take its cover with the other and pull:
## it folds open. Let go early and it falls shut.
func _test_two_hand_open(player: Player) -> void:
	var inter := Interaction.new()
	add_child(inter)
	inter.player = player
	var hands: Array[FakeHand] = []
	for side: String in ["left", "right"]:
		var h := FakeHand.new()
		h.side = side
		h.hold = Node3D.new()
		add_child(h.hold)
		hands.append(h)
		inter._state[side] = {"held": null, "hover": null, "laser": MeshInstance3D.new(), "dot": MeshInstance3D.new(), "stick_latched": false, "pry": null}
		(inter._state[side].laser as MeshInstance3D).material_override = StandardMaterial3D.new()
		add_child(inter._state[side].laser)
		add_child(inter._state[side].dot)
	inter.hands = hands
	var l := hands[0]
	var r := hands[1]
	l.hold.global_position = Vector3(6, 1.2, 6)
	var book := Book.new()
	book.setup({"id": 77, "title": "Pull", "thumbnail": "", "chapter_count": 40}, Transform3D(Basis.IDENTITY, Vector3(6, 1.2, 6)))
	add_child(book)
	await get_tree().process_frame
	inter._take(l, book)
	for i in 20:
		await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	var step := func() -> void:
		r.update()
		inter._update_hand(r, 0.016)
	# The free hand on the front cover.
	r.hold.global_position = book.global_transform * Vector3(0, 0, book.thickness / 2.0 + 0.02)
	r.down = {"grip": true}
	step.call()
	check(inter._state.right.pry == book and book._pry, "gripping a held book with the other hand takes its cover")
	check(inter._state.left.held == book, "and the first hand keeps the book")
	var away := (r.hold.global_position - l.hold.global_position).normalized()
	r.hold.global_position += away * Interaction.PRY_SPAN * 0.5
	step.call()
	check(absf(book._fold_f - 0.5) < 0.05 and not book.is_open, "pulling the hands apart folds it part open (%.2f)" % book._fold_f)
	r.hold.global_position += away * Interaction.PRY_SPAN * 0.6
	step.call()
	check(book.is_open and inter.open_book == book and inter._state.right.pry == null, "pulled far enough, it opens to read")
	r.down = {}
	step.call()
	book.close()
	inter.open_book = null
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	r.hold.global_position = book.global_transform * Vector3(0, 0, -book.thickness / 2.0 - 0.02)
	r.down = {"grip": true}
	step.call()
	check(book._pry and not book._pry_front, "from the back, it pulls the back cover")
	r.hold.global_position += (r.hold.global_position - l.hold.global_position).normalized() * Interaction.PRY_SPAN * 0.3
	step.call()
	r.down = {}
	step.call()
	await get_tree().create_timer(Book.FOLD_TIME + 0.15).timeout
	check(not book.is_open and not book._pry and book._closed.visible, "let go early, it falls shut in the hand")
	# Hold it anywhere: a hand that takes it by touch keeps it just there.
	inter._let_go(l, book)
	book.return_to_shelf()
	await get_tree().create_timer(0.6).timeout
	book.global_transform = Transform3D(Basis(Vector3(1, 0.3, 0.2).normalized(), 0.9), Vector3(6, 1.2, 6))
	l.hold.global_transform = Transform3D(Basis(Vector3.UP, 0.4), book.global_transform * Vector3(-0.03, 0.05, 0.01))
	var rel := l.hold.global_transform.affine_inverse() * book.global_transform
	inter._take(l, book, true)
	l.hold.global_transform = Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(5.5, 1.4, 6.3))
	for i in 20:
		await get_tree().process_frame
	var now_rel := l.hold.global_transform.affine_inverse() * book.global_transform
	check(now_rel.origin.distance_to(rel.origin) < 0.002 and now_rel.basis.x.distance_to(rel.basis.x) < 0.01, "taken by touch, it stays where the hand closed on it (off %.4f)" % now_rel.origin.distance_to(rel.origin))
	# Pass it over: the other hand takes its cover, the first lets go.
	r.hold.global_position = book.global_transform * Vector3(0.02, 0, book.thickness / 2.0 + 0.01)
	await get_tree().physics_frame
	await get_tree().physics_frame
	r.down = {"grip": true}
	step.call()
	inter._let_go(l, book)
	check(inter._state.right.held == book and inter._state.left.held == null and not book._pry and book.state == Book.State.HELD, "let go with the first hand and the other has it")
	r.down = {}
	book.queue_free()
	inter.queue_free()
	for h in hands:
		h.hold.queue_free()


## The bin: lift the lid off, drop a book in, put the lid back on and the
## series leaves the library; if the server says no it stays in the bin.
func _test_bin() -> void:
	var home := HomeRoom.new()
	add_child(home)
	var removed: Array = []
	var answer := {"error": ""}
	home.remove_on_server = func(id: int) -> String:
		await get_tree().create_timer(0.1).timeout
		if answer.error.is_empty():
			removed.append(id)
		return answer.error
	var mk := func(id: int, title: String) -> Dictionary:
		return {"id": id, "title": title, "thumbnail": "", "chapter_count": 10, "categories": []}
	Library.categories = []
	Library.mangas = [mk.call(1, "A"), mk.call(2, "B"), mk.call(3, "C")]
	home.build([{"id": 0, "name": "Library", "mangas": Library.mangas.duplicate()}])
	for i in 10:
		await get_tree().process_frame
	var can := home.bin
	check(can != null and can.lid_on, "every room has a bin, its lid on")
	var top := can.global_position + Vector3(0, TrashCan.RIM * TrashCan.SCALE + 0.3, 0)
	var q := PhysicsRayQueryParameters3D.create(top, can.global_position - Vector3(0, 0.5, 0), 1)
	var hit := home.get_world_3d().direct_space_state.intersect_ray(q)
	check(not hit.is_empty() and hit.position.y < can.global_position.y + 0.12, "the bin is open at the top, with a bottom (inside floor at %.2f)" % (hit.position.y - can.global_position.y if not hit.is_empty() else -1.0))
	# Lift the lid off and set it down away from the bin.
	var hand := Node3D.new()
	home.add_child(hand)
	hand.global_position = can.lid.global_position + Vector3(0, 0.6, 0.8)  # pointing from a step away
	can.grab_lid(hand)
	for i in 20:
		hand.global_position += Vector3(0.04, 0.0, 0.0)
		await get_tree().process_frame
	for i in 5:
		await get_tree().physics_frame
	await get_tree().create_timer(0.3).timeout
	check(can.lid.global_position.distance_to(hand.global_position) < 0.15, "the lid comes to the hand (%.2f m off)" % can.lid.global_position.distance_to(hand.global_position))
	# Thrown hard, it flies, glances off a wall and comes back to the hand.
	var got: Array = []
	can.caught.connect(func(hd: Node3D) -> void: got.append(hd), CONNECT_ONE_SHOT)
	can.throw(hand, Vector3(-4.0, 0.0, -1.0))
	var t0 := Time.get_ticks_msec()
	while got.is_empty() and Time.get_ticks_msec() - t0 < 5000:
		await get_tree().physics_frame
	check(got == [hand] and can.bounces >= 1, "a thrown lid glances off the walls (%d) and comes back to the hand" % can.bounces)
	await get_tree().create_timer(0.2).timeout
	check(can.holding_lid() and can.lid.global_position.distance_to(hand.global_position) < 0.15, "and is held again")
	can.release_lid()
	check(not can.lid_on and not can.lid.freeze, "let go away from the bin, the lid drops")
	for i in 90:
		await get_tree().physics_frame
	check(can.lid.global_position.distance_to(can.global_position) < 1.5, "and doesn't roll off across the room (%.2f m away)" % can.lid.global_position.distance_to(can.global_position))
	# A book from the shelf, dropped in.
	var reading: Bookcase = home.cases[0]
	var book: Book = reading.books[1]
	var hand2 := Node3D.new()
	home.add_child(hand2)
	hand2.global_position = top + Vector3(0, 0, 0.1)  # (a held book hangs 10 cm in front)
	book.grab(hand2, null)
	for i in 20:
		await get_tree().process_frame
	book.drop()
	for i in 120:
		await get_tree().physics_frame
	check(can.books_inside() == [book], "a book dropped in lies in the bin")
	var closed: Array = []
	can.closed_on.connect(func(bs: Array) -> void: closed.append(bs))
	# Server says no: it stays in the bin, still in the library.
	answer.error = "offline"
	hand.global_position = can.lid.global_position
	can.grab_lid(hand)
	await get_tree().create_timer(0.3).timeout
	# Brought down quickly from above the can and let go a hand's height
	# over it: that's putting it on, not a throw.
	hand.global_position = can.seat().origin + Vector3(0.05, 0.75, 0.0)
	for i in 6:
		await get_tree().process_frame
	for i in 4:
		hand.global_position += Vector3(0, -0.06, 0)
		await get_tree().process_frame
	can.release_lid()
	check(not can.flying, "a lid let go over the bin isn't thrown")
	await get_tree().create_timer(0.7).timeout
	check(can.lid_on and closed.size() == 1, "let go over the bin, the lid goes back on")
	check(is_instance_valid(book) and reading.books.has(book) and removed.is_empty(), "if the server says no, the book stays")
	# Again, the server agreeing.
	answer.error = ""
	can.toggle_lid()
	await get_tree().create_timer(0.5).timeout
	check(not can.lid_on, "point and press: the lid comes off")
	can.toggle_lid()
	await get_tree().create_timer(0.7).timeout
	check(removed == [2] and not is_instance_valid(book), "lid back on: the series is removed from the library")
	check(reading.books.size() == 2 and reading.mangas.size() == 2 and reading.books[0].shelf_next == reading.books[1], "and its bookcase closes the gap")
	check(not Library.owns(2) and Library.owns(1), "the library forgets it")
	home.queue_free()
	await get_tree().process_frame


## Put a book on another bookcase and it goes there; if the server says
## no, it goes back.
func _test_reshelve() -> void:
	var home := HomeRoom.new()
	add_child(home)
	var answer := {"categories": [2], "error": ""}
	home.move_on_server = func(_id: int, _from: int, _to: int) -> Dictionary:
		await get_tree().create_timer(0.1).timeout
		return answer
	var mk := func(id: int, title: String) -> Dictionary:
		return {"id": id, "title": title, "thumbnail": "", "chapter_count": 10, "categories": []}
	home.build([
		{"id": 1, "name": "Reading", "mangas": [mk.call(1, "A"), mk.call(2, "B"), mk.call(3, "C")]},
		{"id": 2, "name": "Done", "mangas": [mk.call(4, "D")]},
		{"id": 0, "name": "Library", "mangas": [mk.call(5, "E")]},
	])
	for i in 10:
		await get_tree().process_frame
	var reading: Bookcase = home.cases[0]
	var done: Bookcase = home.cases[1]
	check(reading.books.size() == 3 and done.books.size() == 1, "each bookcase knows its books")
	var book: Book = reading.books[1]
	var c_home := reading.books[2].home
	var hand := Node3D.new()
	home.add_child(hand)
	var at_done := done.to_global(Vector3(0.2, 1.0, Bookcase.DEPTH / 2.0 + 0.1))
	hand.global_position = at_done
	book.grab(hand, null)
	for i in 30:
		await get_tree().process_frame
	check(home.case_at(book.global_position) == done, "held in front of the other bookcase")
	book.drop()
	check(book.state == Book.State.RETURNING and book.shelf_case == done, "let go there, it goes on that bookcase")
	check(done.books == [done.books[0], book] and done.mangas.size() == 2, "at the end of its shelves")
	check(book.home.origin.distance_to(done.to_global(Vector3.ZERO)) < 2.0, "its new slot is on that bookcase")
	check(reading.books.size() == 2 and reading.books[1].home.origin.distance_to(c_home.origin) > 0.01, "the books it left close the gap")
	check(reading.books[0].shelf_next == reading.books[1], "and are neighbours now")
	await get_tree().create_timer(0.8).timeout
	check(book.shelf_case == done and book.manga.categories == [2], "the server agrees: it stays, in the new category")

	# Now the server says no: it goes back.
	answer.categories = []  # (changed in place: the lambda holds this dictionary)
	answer.error = "nope"
	book = reading.books[0]
	hand.global_position = at_done
	book.grab(hand, null)
	for i in 30:
		await get_tree().process_frame
	book.drop()
	check(book.shelf_case == done, "put on the other bookcase")
	await get_tree().create_timer(0.8).timeout
	check(book.shelf_case == reading and reading.books.size() == 2 and done.books.size() == 2, "the server says no: it goes back to its old bookcase")
	check(book.state == Book.State.SHELVED and book.global_position.distance_to(reading.to_global(Vector3.ZERO)) < 2.0, "and sits there again")

	# The Library bookcase doesn't take books from other categories.
	var library: Bookcase = home.cases[2]
	answer.error = ""
	book = reading.books[0]
	var was := book.home
	hand.global_position = library.to_global(Vector3(0.2, 1.0, Bookcase.DEPTH / 2.0 + 0.1))
	book.grab(hand, null)
	for i in 30:
		await get_tree().process_frame
	book.drop()
	check(book.shelf_case == reading and library.books.size() == 1 and book.home == was, "let go at the Library bookcase, it goes back to its own shelf")
	home.queue_free()


## Taking a book off a shelf shows the covers of the books either side.
func _test_neighbours() -> void:
	var world := Node3D.new()
	add_child(world)
	var row: Array[Book] = []
	for i in 3:
		var b := Book.new()
		var ends := {"front": i == 0, "back": i == 2}
		b.setup({"id": 10 + i, "title": "N%d" % i, "thumbnail": "", "chapter_count": 10}, Transform3D(Basis.IDENTITY, Vector3(5 + i * 0.03, 1.2, 0)), ends)
		if i > 0:
			b.shelf_prev = row[i - 1]
			row[i - 1].shelf_next = b
		world.add_child(b)
		row.append(b)
	await get_tree().process_frame
	check(not row[0]._back_parts[0].visible and not row[2]._front_parts[0].visible, "on the shelf, covers pressed together aren't drawn")
	var hand := Node3D.new()
	world.add_child(hand)
	row[1].grab(hand, null)
	check(row[0]._back_parts[0].visible and row[2]._front_parts[0].visible, "take the middle book and its neighbours' covers show")
	row[1].return_to_shelf()
	await get_tree().create_timer(0.7).timeout
	await get_tree().process_frame
	check(row[1].state == Book.State.SHELVED, "it goes back")
	check(not row[0]._back_parts[0].visible and not row[2]._front_parts[0].visible, "and the neighbours' covers are hidden again")
	world.queue_free()


## Letting go of a closed book drops it; it lands and stays. Near its slot
## it goes back on the shelf.
func _test_physics() -> void:
	var world := Node3D.new()
	add_child(world)
	var floor_body := Mats.collider(world, Vector3(40, 0.2, 40), Vector3(0, -0.1, 0), 1)
	var shelf := Transform3D(Basis.IDENTITY, Vector3(3, 1.2, 0))
	var thin := Book.new()
	thin.setup({"id": 2, "title": "Thin", "thumbnail": "", "chapter_count": 5}, shelf)
	var fat := Book.new()
	fat.setup({"id": 3, "title": "Fat", "thumbnail": "", "chapter_count": 300}, shelf)
	world.add_child(thin)
	world.add_child(fat)
	check(fat.mass() > thin.mass() * 2.0 and thin.mass() > 0.15, "weight follows size (%.2f kg, %.2f kg)" % [thin.mass(), fat.mass()])
	var hand := Node3D.new()
	world.add_child(hand)
	hand.global_position = Vector3(0, 1.0, 0)
	thin.grab(hand, null)
	for i in 30:
		await get_tree().process_frame
	thin.drop()
	check(thin.state == Book.State.DROPPED, "a closed book let go away from its shelf drops")
	for i in 120:
		await get_tree().physics_frame
	await get_tree().process_frame
	check(thin.global_position.y < 0.2 and thin.global_position.y > -0.05, "it falls to the floor and lies there (y %.3f)" % thin.global_position.y)
	check(thin.global_position.distance_to(shelf.origin) > 1.0, "and doesn't snap back to the shelf")
	check(thin.is_in_group("loose_books"), "it counts as lying around")
	thin.grab(hand, null)
	check(thin.state == Book.State.HELD and not thin.is_in_group("loose_books"), "it can be picked up again")
	thin.drop()
	fat.grab(hand, null)
	hand.global_position = shelf.origin + Vector3(0.05, 0, 0)
	for i in 30:
		await get_tree().process_frame
	fat.drop()
	check(fat.state == Book.State.RETURNING, "let go next to its slot, a book goes back on the shelf")
	thin.return_to_shelf()
	check(not thin.is_in_group("loose_books"), "putting away clears it")
	# Throw: swing the hand forward and let go mid-swing.
	for i in 40:
		await get_tree().process_frame
	thin.grab(hand, null)
	hand.global_position = Vector3(0, 1.4, 0)
	for i in 10:
		await get_tree().process_frame
	for i in 8:
		hand.global_position += Vector3(0, 0.01, -0.06)
		await get_tree().process_frame
	var released_at := thin.global_position
	thin.drop()
	for i in 150:
		await get_tree().physics_frame
	await get_tree().process_frame
	var flew := Vector2(thin.global_position.x - released_at.x, thin.global_position.z - released_at.z).length()
	check(flew > 0.5, "a swing throws the book (it flew %.2f m)" % flew)
	# Reach: a hand touching a book can grab it; one 30 cm away can't.
	var reach_book := Book.new()
	reach_book.setup({"id": 4, "title": "Reach", "thumbnail": "", "chapter_count": 20}, Transform3D(Basis.IDENTITY, Vector3(-3, 1.2, 0)))
	world.add_child(reach_book)
	var inter := Interaction.new()
	world.add_child(inter)
	var hi := HandInput.new()
	hi.hold = Node3D.new()
	world.add_child(hi.hold)
	hi.hold.global_position = Vector3(-3, 1.22, 0.03)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(inter._book_in_reach(hi) == reach_book, "a hand touching a book can grab it")
	hi.hold.global_position = Vector3(-3, 1.2, 0.35)
	check(inter._book_in_reach(hi) == null, "but not one out of reach")
	var g_thin := Interaction.grip_for(Book.thickness_for(1))
	var g_thick := Interaction.grip_for(Book.thickness_for(500))
	check(g_thin > g_thick and absf(g_thin - 0.8) < 0.02 and absf(g_thick - 0.45) < 0.03, "fingers close further round thin books (%.2f vs %.2f)" % [g_thin, g_thick])
	var by_spine := Book.palm_hold(false, true)
	var by_pages := Book.palm_hold(false, false)
	check(by_spine.origin.dot(by_spine.basis.x) < 0.0, "taken by the spine, the spine is in the hand")
	check(by_pages.origin.dot(by_pages.basis.x) > 0.0, "taken by the page edge, the spine faces out")
	check(is_equal_approx(by_spine.origin.x, by_pages.origin.x), "either way the gripped edge is as deep in the fist")
	check(by_spine.origin.z < -0.04, "held by the spine, the fist is at its foot so the title shows")
	check(by_pages.origin.z == 0.0, "held by the pages, the fist is mid-edge")
	hi.hold.global_position = reach_book.global_transform * Vector3(Book.WIDTH / 2.0, 0, 0)
	check(inter._takes_spine(hi, reach_book), "grabbed at the spine, held by the spine")
	hi.hold.global_position = reach_book.global_transform * Vector3(-Book.WIDTH / 2.0, 0, 0)
	check(not inter._takes_spine(hi, reach_book), "grabbed at the page edge, held by the page edge")
	# Back cover text rules.
	var long_blurb := "First sentence here. " + "word ".repeat(120)
	var syn := BackCover.synopsis(long_blurb)
	check(syn.length() <= 403 and syn.ends_with("..."), "a long blurb is cut at a word with ... (%d chars)" % syn.length())
	var sentences := "This is sentence one. ".repeat(30)
	check(BackCover.synopsis(sentences).ends_with("one."), "or at a sentence end when that keeps half")
	check(BackCover.synopsis("Story.\n\n---\n**Links:**\n- [A](http://x)") == "Story.", "links and rules are dropped")
	check(BackCover.status_text("PUBLISHING_FINISHED") == "Publishing Finished" and BackCover.status_text("UNKNOWN") == "", "status reads as words")
	check(BackCover.author_text("A, B / C") == "A, B", "first two authors")
	var pale := Image.create(40, 60, false, Image.FORMAT_RGB8)
	pale.fill(Color(0.95, 0.95, 0.93))
	pale.fill_rect(Rect2i(0, 40, 40, 20), Color(0.9, 0.1, 0.1))
	var pal := BackCover.palette(pale)
	check(pal.accent.r > 0.7 and pal.accent.g < 0.3, "accent is the saturated colour")
	check(0.2126 * pal.main.r + 0.7152 * pal.main.g + 0.0722 * pal.main.b <= 0.85 or pal.main.s > 0.5, "a pale background is darkened")
	check(BackCover.barcode_digits("X") == BackCover.barcode_digits("X") and BackCover.barcode_digits("X").begins_with("978"), "barcode is the same for a title")
	var left := Book.palm_hold(true)
	var right := Book.palm_hold(false)
	check(left.basis.y.is_equal_approx(Vector3.FORWARD) and right.basis.y.is_equal_approx(Vector3.FORWARD), "the book's top points forward in both hands (right way up)")
	check(absf(right.basis.determinant() - 1.0) < 0.001 and absf(left.basis.determinant() - 1.0) < 0.001 and absf(by_pages.basis.determinant() - 1.0) < 0.001, "palm hold is a proper rotation")
	check(Book.palm_hold(true, false).basis.y.is_equal_approx(Vector3.FORWARD), "right way up held by the pages too")
	thin.queue_free()
	fat.queue_free()
	hand.queue_free()
	world.queue_free()


## A bookstore: shelves fill from the source, restock pages through it,
## picking a book up fetches its blurb, and putting it on the counter buys it
## into the chosen category, onto the bookcase at home.
func _test_store() -> void:
	var saved_cats := Library.categories
	var saved_mangas := Library.mangas
	var saved_shelves := Library.shelves
	Library.categories = [{"id": 0, "name": "Default", "order": 0}, {"id": 1, "name": "Reading", "order": 1}]
	var owned := {"id": 1, "title": "Owned One", "thumbnail": "", "chapter_count": 5, "categories": [1], "unread": 1}
	Library.mangas = [owned]
	Library.shelves = Library.group_by_category(Library.categories, Library.mangas)
	var home := HomeRoom.new()
	add_child(home)
	home.build(Library.shelves)

	var store := BookStore.new()
	add_child(store)
	store.position = Vector3(0, 0, 400)
	var log := {"pages": [], "details": 0, "bought": []}
	store.fetch_page = func(src: String, kind: String, page: int, q: String) -> Dictionary:
		log.pages.append("%s %s %d" % [src, kind, page])
		await get_tree().process_frame
		if kind == "SEARCH":
			log.pages.append("q=" + q)
			var hits: Array = []
			if q == "fox":
				for i in 30:
					hits.append({"id": 900 + i, "title": "Fox %d" % i, "thumbnail": "", "description": "", "chapter_count": 0, "categories": [], "in_library": false})
			return {"mangas": hits.slice((page - 1) * 20, page * 20), "has_next": page * 20 < hits.size(), "error": ""}
		var out: Array = []
		var n := 20
		if kind == "LATEST":
			n = 18
		for i in n:
			var id := (100 if kind == "POPULAR" else 500) + (page - 1) * 20 + i
			out.append({"id": 1 if (kind == "POPULAR" and page == 1 and i == 0) else id, "title": "Store %d" % id, "thumbnail": "", "description": "", "chapter_count": 0, "categories": [], "in_library": false})
		return {"mangas": out, "has_next": kind == "POPULAR" and page < 3, "error": ""}
	store.fetch_details = func(id: int) -> Dictionary:
		log.details += 1
		await get_tree().process_frame
		return {"manga": {"id": id, "title": "Store %d" % id, "description": "A blurb.", "author": "Someone"}, "error": ""}
	store.buy_on_server = func(id: int, cat: int) -> String:
		log.bought.append([id, cat])
		await get_tree().process_frame
		return ""
	var got := {"bought": []}
	store.bought.connect(func(m: Dictionary) -> void:
		got.bought.append(m)
		home.add_book(m))
	store.open_source({"id": "77", "name": "Test Shop (EN)", "lang": "en", "latest": true})
	for i in 20:
		await get_tree().process_frame
	check(store._name_sign.text == "TEST SHOP", "the store's name goes up on the sign (got %s)" % store._name_sign.text)
	var pop: Dictionary = store.shelves.POPULAR
	check(log.pages.has("77 POPULAR 1") and log.pages.has("77 POPULAR 3"), "bestsellers fetched page by page: %s" % [log.pages])
	check((pop.books as Array).size() == BookStore.WALL_COLS * BookStore.WALL_ROWS, "bestsellers wall filled (%d)" % (pop.books as Array).size())
	check((store.shelves.LATEST.books as Array).size() == 18, "new arrivals table filled")
	# Search: type at the catalogue, results go on the left wall.
	check((store.shelves.SEARCH.books as Array).is_empty() and store._query_label.text == "Type a title...", "no search to start with")
	var kb: VRKeyboard = store.find_child("Catalogue", true, false).find_children("*", "VRKeyboard", true, false)[0]
	for ch in "fox":
		kb.typed.emit(ch)
	check(store.query == "fox" and store._query_label.text == "fox_", "typing at the catalogue")
	kb.enter.emit()
	for i in 10:
		await get_tree().process_frame
	var found: Array = store.shelves.SEARCH.books
	check(log.pages.has("q=fox") and found.size() == BookStore.SEARCH_COLS * BookStore.SEARCH_LEDGES.size(), "search results on the wall (%d)" % found.size())
	check(found[0].manga.title == "Fox 0" and (found[0] as Book).for_sale and absf(found[0].global_position.x - (store.global_position.x - BookStore.ROOM_W / 2.0)) < 0.3, "face-out on the left wall")
	check((store.shelves.SEARCH.status as Label3D).text.begins_with("\"fox\": 1-24"), "status says what was found: %s" % (store.shelves.SEARCH.status as Label3D).text)
	store.shelves.SEARCH.restock.press()
	for i in 10:
		await get_tree().process_frame
	check((store.shelves.SEARCH.books as Array).size() == 6 and store.shelves.SEARCH.books[0].manga.title == "Fox 24", "more results")
	kb.backspace.emit()
	kb.backspace.emit()
	kb.backspace.emit()
	for ch in "zzz":
		kb.typed.emit(ch)
	kb.enter.emit()
	for i in 10:
		await get_tree().process_frame
	check((store.shelves.SEARCH.books as Array).is_empty() and (store.shelves.SEARCH.status as Label3D).text.contains("Nothing found"), "nothing found")
	store._reset_search()
	check(store.query.is_empty() and not store.shelves.SEARCH.restock.visible, "clear")
	var first: Book = pop.books[0]
	check(first.is_owned() and first._owned_tag != null, "a series you have wears the In your library sticker")
	check(not (pop.books[1] as Book).is_owned(), "others don't")
	check(not (pop.books[1] as Book).details_ready, "no blurb yet: the back waits for it")

	store.restock("POPULAR")
	for i in 10:
		await get_tree().process_frame
	check((pop.books as Array).size() == 4 and int(pop.offset) == 56, "restock: the rest of the list (%d)" % (pop.books as Array).size())
	check(not first.is_inside_tree() if is_instance_valid(first) else true, "the old books are cleared away")
	store.restock("POPULAR")
	for i in 10:
		await get_tree().process_frame
	check(int(pop.offset) == 0 and (pop.books as Array).size() == 56, "after the last, restock starts over")
	check(log.pages.filter(func(p: String) -> bool: return p.contains("POPULAR") or p.contains("LATEST")).size() == 4, "without asking the server again")

	# Pick one up: its blurb comes.
	var book: Book = pop.books[3]
	var hand := Node3D.new()
	store.add_child(hand)
	hand.global_position = book.global_position + Vector3(0, 0, 0.3)
	book.grab(hand, null)
	for i in 10:
		await get_tree().process_frame
	check(log.details == 1 and book.details_ready and book.manga.description == "A blurb.", "taking a book fetches its blurb")
	# Put it on the counter: the till opens.
	hand.global_position = store._counter.to_global(Vector3(0, BookStore.COUNTER_TOP + 0.15, 0.3))
	for i in 30:
		await get_tree().process_frame
	check(store.on_counter(book.global_position), "held over the counter")
	book.drop()
	check(store._pending == book and store._checkout.visible, "put down at the register: checkout opens")
	await get_tree().process_frame
	var buttons := store._checkout_buttons.get_children()
	check(buttons.size() == 3 and (buttons[0] as UIButton).text == "Reading", "choose a category: Reading, No category, Put it back")
	(buttons[0] as UIButton).press()
	for i in 10:
		await get_tree().process_frame
	check(log.bought == [[int(book.manga.id), 1]], "bought on the server, into Reading")
	check(Library.owns(int(book.manga.id)) and book.is_owned(), "it's yours now, sticker and all")
	var reading: Bookcase = null
	for bc in home.cases:
		if bc.category_id == 1:
			reading = bc
	var on_shelf := false
	if reading != null:
		for b in reading.books:
			on_shelf = on_shelf or int(b.manga.id) == int(book.manga.id)
	check(on_shelf, "and on the Reading bookcase at home")
	await get_tree().create_timer(2.0).timeout
	check(store._pending == null and not store._checkout.visible, "the till closes")

	# Owned books aren't sold twice.
	book.grab(hand, null)
	for i in 30:
		await get_tree().process_frame
	book.drop()
	check(store._pending == null and store._register_note.text.begins_with("Already"), "a book you own: Already in your library")

	store.clear()
	await get_tree().process_frame
	check(store.books_root.get_child_count() == 0, "leaving the store clears its books")
	store.queue_free()
	home.queue_free()
	Library.categories = saved_cats
	Library.mangas = saved_mangas
	Library.shelves = saved_shelves


## The travel hub lists the stores, adult ones only when asked.
func _test_directory() -> void:
	var saved := Settings.show_nsfw
	Settings.show_nsfw = false
	var d := StoreDirectory.new()
	d.fetch_sources = func() -> Dictionary:
		await get_tree().process_frame
		return {"sources": [
			{"id": "0", "name": "Local source", "lang": "localsourcelang", "nsfw": false, "latest": false},
			{"id": "1", "name": "After Dark (EN)", "lang": "en", "nsfw": true, "latest": true},
			{"id": "2", "name": "Mock Books (EN)", "lang": "en", "nsfw": false, "latest": true},
		], "error": ""}
	add_child(d)
	await d.refresh()
	check(d.sources.size() == 2, "your own files (Local source) aren't a store")
	check(d.visible_sources().size() == 1 and d._buttons[0].text == "Mock Books (EN)" and not d._buttons[1].visible, "adult stores hidden by default")
	var picked := {"src": {}}
	d.store_chosen.connect(func(src: Dictionary) -> void: picked.src = src)
	Settings.show_nsfw = true
	d._show_page()
	check(d._buttons[0].text == "After Dark (EN)" and d._buttons[1].visible, "shown when you ask")
	d._buttons[1].press()
	check(str(picked.src.get("id", "")) == "2", "pressing a store takes you there")
	# Languages: hide the ones you don't read.
	var saved_langs := Settings.hidden_langs.duplicate()
	Settings.hidden_langs.clear()
	d.sources = [
		{"id": "2", "name": "Mock Books", "lang": "en", "nsfw": false},
		{"id": "3", "name": "Mock Books", "lang": "pt-BR", "nsfw": false},
		{"id": "4", "name": "Mock Books", "lang": "ja", "nsfw": false},
		{"id": "5", "name": "Mangas", "lang": "pt-BR", "nsfw": false},
	]
	d.set_lang_mode(true)
	check(d._buttons[0].text == "Portuguese, Brazil · 2" and d._buttons[0].toggled and d._buttons[2].visible and not d._buttons[3].visible,
		"Languages page lists each language, most stores first")
	d._buttons[0].press()
	check(Settings.hidden_langs == ["pt-BR"] and not d._buttons[0].toggled and d._buttons[0].text.ends_with("hidden"), "tapping a language hides it")
	d.set_lang_mode(false)
	check(d.visible_sources().size() == 2 and d._buttons[0].text == "Mock Books (EN)" and not d._buttons[2].visible, "its stores leave the board")
	check(d._status.text.contains("2 in other languages"), "the board says how many are hidden")
	d.set_lang_mode(true)
	d._hide_all.press()
	check(d.visible_sources().is_empty() and Settings.hidden_langs.size() == 3, "hide all")
	d._buttons[2].press()  # Japanese (the languages sort by name after count)
	d._show_all.press()
	check(Settings.hidden_langs.is_empty() and d.visible_sources().size() == 4, "show all")
	check(StoreDirectory.lang_name("all") == "Multi-language" and StoreDirectory.lang_name("xx") == "XX", "language names")
	Settings.hidden_langs = saved_langs
	Settings.show_nsfw = saved
	d.queue_free()


## Bookcases never overlap each other, in the corners or anywhere, whatever
## the library's size (cornices included).
func _test_corners() -> void:
	var worst := 0
	for n in [5, 40, 150, 400, 900]:
		var home := HomeRoom.new()
		add_child(home)
		var shelves := []
		var id := 0
		for c in 8:
			var ms := []
			for i in n / 8:
				id += 1
				ms.append({"id": id, "title": "x", "thumbnail": "", "chapter_count": 20 + (i * 7) % 90, "categories": []})
			shelves.append({"id": c + 1, "name": "C%d" % c, "mangas": ms})
		home.build(shelves)
		var boxes: Array[Rect2] = []
		var floors: Array[bool] = []
		for bc: Bookcase in home.cases:
			floors.append(bc.global_position.y > 2.5)
			var w := bc.width() + 0.1
			var a: Vector3 = bc.global_transform * Vector3(-w / 2.0, 0, -Bookcase.DEPTH / 2.0)
			var b: Vector3 = bc.global_transform * Vector3(w / 2.0, 0, Bookcase.DEPTH / 2.0 + 0.09)
			boxes.append(Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(a.x - b.x), absf(a.z - b.z))))
		var bad := 0
		for i in boxes.size():
			for j in range(i + 1, boxes.size()):
				if floors[i] == floors[j] and boxes[i].grow(-0.001).intersects(boxes[j]):
					bad += 1
		if bad > 0:
			print("    %d series: %d overlapping pairs" % [n, bad])
		worst = maxi(worst, bad)
		home.queue_free()
		await get_tree().process_frame
	check(worst == 0, "bookcases never overlap, corners included")


## Every store look builds a working store: shelves fill, search works,
## and a store keeps the same look (by its name) in every language.
func _test_store_looks() -> void:
	var saved: String = Settings.store_look
	Settings.store_look = "auto"
	check(StoreLook.pick({"name": "MangaDex (EN)"}) == StoreLook.pick({"name": "MangaDex (JA)"}), "a store looks the same in every language")
	var seen := {}
	for n in ["MangaDex", "Comick", "MangaSee", "Bato", "Asura", "Webtoons", "Tapas", "MangaPlus", "Kagane", "Weeb Central"]:
		seen[StoreLook.pick({"name": n})] = true
	check(seen.size() >= 3, "stores get different looks (%s)" % [seen.keys()])
	var store := BookStore.new()
	add_child(store)
	store.position = Vector3(0, 0, 600)
	store.fetch_page = func(_src: String, kind: String, page: int, q: String) -> Dictionary:
		await get_tree().process_frame
		var out: Array = []
		for i in 20:
			out.append({"id": 7000 + page * 20 + i, "title": "%s %s %d" % [kind, q, i], "thumbnail": "", "description": "", "chapter_count": 0, "categories": [], "in_library": false})
		return {"mangas": out, "has_next": false, "error": ""}
	for look: String in StoreLook.LOOKS:
		Settings.store_look = look
		store.open_source({"id": "5", "name": "Look Test (EN)", "lang": "en", "latest": true})
		for i in 6:
			await get_tree().process_frame
		var ok := store.look_name == look and (store.shelves.POPULAR.books as Array).size() == 20 and (store.shelves.LATEST.books as Array).size() == 18
		store.search("x")
		for i in 6:
			await get_tree().process_frame
		ok = ok and (store.shelves.SEARCH.books as Array).size() == 20 and store.environment.ambient_light_color == StoreLook.get_look(look).ambient
		check(ok, "the %s look builds a working store" % look)
	store.clear()
	store.queue_free()
	Settings.store_look = saved


## Every library room builds, with its windows clear of the bookcases at any
## library size; windows and doors open; the season follows the calendar or
## the setting.
## Two floors: a fireplace and a ladder clear of the bookcases, and the
## ladder takes you up onto a solid floor and back down.
func _test_treehouse(home: HomeRoom, n: int) -> void:
	var fp: Fireplace = home._fireplace
	check(fp != null and fp.light != null, "treehouse (%d series): a fireplace" % n)
	var keep_clear := [
		Rect2(fp.global_position.x - fp.depth - 0.4, fp.global_position.z - fp.width / 2.0, fp.depth + 0.4, fp.width),
		Rect2(-home.size / 2.0, home._hatch().position.y, 1.2, home._hatch().size.y),
	]
	var clash := 0
	for bc: Bookcase in home.cases:
		var bw := bc.width()
		var a: Vector3 = bc.global_transform * Vector3(-bw / 2.0, 0, -Bookcase.DEPTH / 2.0)
		var b: Vector3 = bc.global_transform * Vector3(bw / 2.0, 0, Bookcase.DEPTH / 2.0)
		var r := Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(a.x - b.x), absf(a.z - b.z)))
		for k: Rect2 in keep_clear:
			if r.intersects(k):
				clash += 1
	check(clash == 0, "treehouse (%d series): fireplace and ladder clear of bookcases" % n)
	var l: Ladder = home.ladder
	check(l != null and l.get_node_or_null("Climbable") is XRToolsClimbable, "treehouse: a ladder you can grab in VR")
	await get_tree().physics_frame
	await get_tree().physics_frame
	# The railing round the hatch is a handhold: a hand on it finds it.
	var grip: Node3D = home.find_child("RailingGrip", true, false)
	check(grip is XRToolsClimbable and grip.get_child_count() == 6, "treehouse: the hatch railing can be grabbed in VR")
	var hq := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.08
	hq.shape = ball
	hq.collision_mask = Ladder.GRAB_LAYER
	var hatch := home._hatch()
	hq.transform = Transform3D(Basis.IDENTITY, Vector3(hatch.get_center().x, HomeRoom.UPPER_Y + 0.98, hatch.position.y))
	var found := home.get_world_3d().direct_space_state.intersect_shape(hq)
	check(found.any(func(r: Dictionary) -> bool: return r.collider == grip), "treehouse: a hand on the railing's top rail grips it")
	var bal_grip: Node3D = home.find_child("BalconyGrip", true, false)
	hq.transform = Transform3D(Basis.IDENTITY, Vector3(-home.size / 4.0, HomeRoom.UPPER_Y + 1.0, home.size / 2.0 + 1.16))
	found = home.get_world_3d().direct_space_state.intersect_shape(hq)
	check(bal_grip is XRToolsClimbable and found.any(func(r: Dictionary) -> bool: return r.collider == bal_grip), "treehouse: a hand on the balcony railing grips it")
	# Desktop: walk up to the ladder and climb it with W.
	var p := Player.new()
	add_child(p)
	var foot: Vector3 = l.to_global(Vector3(0, 0, 0.8))
	p.place_at(Transform3D(Basis(Vector3.UP, PI / 2.0), foot))  # facing the ladder (-x)
	for i in 300:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		if p.head.global_position.y > HomeRoom.UPPER_Y + Player.EYE - 0.02 and p.on_ladder == null:
			break
	var feet := p.head.global_position - Vector3(0, Player.EYE, 0)
	p.desktop_step(Vector3.ZERO, 1.0 / 60.0)  # let go of W
	check(absf(feet.y - HomeRoom.UPPER_Y) < 0.02 and not l.holds(feet), "treehouse: W climbs the ladder and steps off upstairs (feet %s)" % feet)
	# Standing upstairs: walking about keeps you on the floor.
	for i in 30:
		p.desktop_step(Vector3(1, 0, 0), 1.0 / 60.0)
	feet = p.head.global_position - Vector3(0, Player.EYE, 0)
	check(absf(feet.y - HomeRoom.UPPER_Y) < 0.02, "treehouse: the upper floor holds you up")
	# Back down: walk onto the hatch facing the ladder and keep going.
	p.place_at(Transform3D(Basis(Vector3.UP, PI / 2.0), l.to_global(Vector3(0, l.top, 1.3))))
	for i in 400:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		if p.head.global_position.y < Player.EYE + 0.001:
			break
	feet = p.head.global_position - Vector3(0, Player.EYE, 0)
	check(absf(feet.y) < 0.02 and l.holds(feet), "treehouse: and climbs back down (feet %s)" % feet)
	p.queue_free()
	await _test_upstairs_shelves(home, n)
	var upper := 0
	for w: RoomWindow in home.windows:
		if w.global_position.y > 2.5:
			upper += 1
	check(upper == 5, "treehouse: windows and a balcony door upstairs")


## The houses with stairs: W walks you up them onto the landing, the upper
## floor holds you, and walking back down brings you to the ground floor.
func _test_stairs(home: HomeRoom, theme: String) -> void:
	var st := HomeRoom.stair_line(home.size)
	var zc: float = (float(st.z0) + float(st.z1)) / 2.0
	var p := Player.new()
	add_child(p)
	p.place_at(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(float(st.x0) - 0.8, 0, zc)))  # facing +x, up the stairs
	for i in 600:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		if p.head.global_position.x > float(st.x1) + 0.4:
			break
	var feet := p.head.global_position - Vector3(0, Player.EYE, 0)
	check(absf(feet.y - HomeRoom.UPPER_Y) < 0.03 and feet.x > float(st.x1), "%s: W walks you up the stairs onto the landing (feet %s)" % [theme, feet])
	# Along the landing and through a door into a room.
	p.place_at(Transform3D(Basis.IDENTITY, Vector3(home.size / 4.0, HomeRoom.UPPER_Y, home.size / 2.0 - 1.4)))  # facing -z
	for i in 120:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
	feet = p.head.global_position - Vector3(0, Player.EYE, 0)
	check(absf(feet.y - HomeRoom.UPPER_Y) < 0.03 and feet.z < home.size / 2.0 - HomeRoom.LANDING - 0.5, "%s: through the door into a room upstairs (feet %s)" % [theme, feet])
	# Back down.
	p.place_at(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(float(st.x1) + 0.4, HomeRoom.UPPER_Y, zc)))  # facing -x
	for i in 600:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
		if p.head.global_position.x < float(st.x0) - 0.3:
			break
	feet = p.head.global_position - Vector3(0, Player.EYE, 0)
	check(absf(feet.y) < 0.03, "%s: and back down to the ground floor (feet %s)" % [theme, feet])
	# The balustrade keeps you on the stairs.
	p.place_at(Transform3D(Basis.IDENTITY, Vector3(float(st.x0) + 2.5, HomeRoom.stair_height(home.size, float(st.x0) + 2.5) + 0.05, zc)))  # facing -z, off the open side
	for i in 120:
		p.desktop_step(Vector3(0, 0, -1), 1.0 / 60.0)
	feet = p.head.global_position - Vector3(0, Player.EYE, 0)
	check(feet.z > float(st.z0) - 0.1 and feet.y > 0.8, "%s: the balustrade keeps you on the stairs (feet %s)" % [theme, feet])
	p.queue_free()
	await get_tree().process_frame


## Upstairs bookcases: empty until you pick a category for one; then that
## category's books go up there (what doesn't fit stays downstairs), and the
## sign picks the next category.
func _test_upstairs_shelves(home: HomeRoom, n: int) -> void:
	var saved: Dictionary = Settings.upstairs_shelves.duplicate()
	var up := func() -> Array:
		return home.cases.filter(func(bc: Bookcase) -> bool: return bc.global_position.y > 2.5)
	var ups: Array = up.call()
	check(ups.size() == 3 and ups.all(func(bc: Bookcase) -> bool: return bc.category_id == -1 and bc.mangas.is_empty() and bc.get_node_or_null("Pick") != null), "treehouse (%d series): three empty bookcases upstairs to fill" % n)
	var cat3 := func() -> int:
		var count := 0
		for bc: Bookcase in home.cases:
			if bc.category_id == 3:
				count += bc.mangas.size()
		return count
	var want: int = cat3.call()
	Settings.upstairs_shelves = {"den": 3}
	home.build(home._shelves)
	var den: Bookcase = null
	for bc: Bookcase in up.call():
		if (bc.get_node("Pick") as HomeRoom.ShelfPicker).spot == "den":
			den = bc
	check(den != null and den.category_id == 3 and den.mangas.size() > 0 and den.has_room_for({}) == den.has_room_for({}), "treehouse (%d series): a category on the den's bookcase" % n)
	check(cat3.call() == want, "treehouse (%d series): every series still has a place (%d of %d)" % [n, cat3.call(), want])
	if n <= 10:
		check(home.cases.filter(func(bc: Bookcase) -> bool: return bc.category_id == 3).size() == 1, "treehouse: a small category goes upstairs whole")
	else:
		check(Bookcase.capacity_columns(den.mangas) <= den.columns, "treehouse: a big category fills the den's bookcase, the rest downstairs")
	# Point at the sign and press: the next category, skipping ones already up.
	Settings.upstairs_shelves = {"den": 3, "bedroom": 4}
	home.build(home._shelves)
	for bc: Bookcase in up.call():
		var pick := bc.get_node("Pick") as HomeRoom.ShelfPicker
		if pick.spot == "den":
			pick.press()
			break
	check(int(Settings.upstairs_shelves.den) == 5, "treehouse: pressing the sign moves on to the next category (not one already upstairs)")
	# One really big category: it fills the den's bookcase, numbered parts
	# carry on downstairs, and it can spread onto a second bookcase upstairs.
	var orig: Array = home._shelves
	if n == 10:
		var big: Array = []
		for i in 400:
			big.append({"id": 5000 + i, "title": "x", "thumbnail": "", "chapter_count": 120, "categories": [7]})
		var big_shelves := [{"id": 7, "name": "Big", "mangas": big}, {"id": 8, "name": "Small", "mangas": [{"id": 9000, "title": "x", "thumbnail": "", "chapter_count": 3, "categories": [8]}]}]
		Settings.upstairs_shelves = {"den": 7}
		home.build(big_shelves)
		var parts := home.cases.filter(func(bc: Bookcase) -> bool: return bc.category_id == 7)
		var on_shelves := 0
		var den_part: Bookcase = null
		for bc: Bookcase in parts:
			on_shelves += bc.mangas.size()
			if bc.global_position.y > 2.5:
				den_part = bc
		check(on_shelves == 400 and den_part != null and den_part.title == "Big (1)" and parts.size() > 1, "a big category: part 1 upstairs, the rest downstairs (%d parts)" % parts.size())
		check(den_part != null and Bookcase.capacity_columns(den_part.mangas) <= den_part.columns and not den_part.has_room_for(big[399]), "a big category fills the den's bookcase")
		var titles := {}
		for bc: Bookcase in parts:
			titles[bc.title] = true
		check(titles.size() == parts.size(), "its parts are numbered, no two the same")
		home.cycle_upstairs("bedroom")
		check(int(Settings.upstairs_shelves.get("bedroom", -1)) == 7, "a category with some still downstairs can take a second bookcase upstairs")
		var up_now := home.cases.filter(func(bc: Bookcase) -> bool: return bc.category_id == 7 and bc.global_position.y > 2.5).size()
		check(up_now == 2, "and it does")
		home.cycle_upstairs("bedroom")
		check(int(Settings.upstairs_shelves.get("bedroom", -1)) == 8, "then the next category")
	Settings.upstairs_shelves = saved
	Settings.save_settings()
	home.build(orig)


## Chairs and sofas: point and press to sit, at a seated height facing the
## way the seat does; walk to get up, onto the floor in front of it.
func _test_seats(home: HomeRoom, theme: String) -> void:
	await get_tree().process_frame  # the room built before this one goes
	var seats: Array = home.find_children("Seat", "Seat", true, false)
	var want_seats := {"study": 5, "penthouse": 6, "treehouse": 2, "suburban": 4, "backrooms": 2}
	check(seats.size() == want_seats[theme], "%s: somewhere to sit (%d seats)" % [theme, seats.size()])
	var odd := 0
	for seat: Seat in seats:
		var model := seat.get_parent() as Node3D
		var lift := seat.sit_transform().origin.y - model.global_position.y
		if lift < 0.25 or lift > 0.85:
			odd += 1
	check(odd == 0, "%s: every seat at a sitting height" % theme)
	var p := Player.new()
	add_child(p)
	p.gravity = false
	var seat: Seat = seats[0]
	seat.press()  # no app wired up here: nothing happens
	p.sit(seat)
	var t := seat.sit_transform()
	var fwd := -p.head.global_basis.z
	var seat_fwd := (seat.get_parent() as Node3D).global_basis * Vector3(0, 0, 1)
	check(p.is_seated() and absf(p.head.global_position.y - (t.origin.y + Player.SEATED_EYE)) < 0.01 and Vector2(fwd.x, fwd.z).normalized().dot(Vector2(seat_fwd.x, seat_fwd.z).normalized()) > 0.95, "%s: sitting down: on the seat, facing its way" % theme)
	p.sit(seat)  # pressing it again gets you up
	var feet := p.head.global_position - Vector3(0, Player.EYE, 0)
	var stand := seat.stand_transform().origin
	check(not p.is_seated() and feet.distance_to(stand) < 0.01 and absf(feet.y - (seat.get_parent() as Node3D).global_position.y) < 0.01, "%s: getting up: on the floor in front of the seat" % theme)
	p.queue_free()


## Room sounds: what's outside for the view, season and light, fires where
## something burns, and more of the outside with the windows open.
func _test_ambience(home: HomeRoom, theme: String) -> void:
	var amb: Ambience = home._ambience
	check(amb != null and not amb._outside.is_empty(), "%s: sounds from outside" % theme)
	var names := amb._outside.map(func(p: AudioStreamPlayer) -> String: return str(p.name))
	var all_loaded := amb._outside.all(func(p: AudioStreamPlayer) -> bool: return p.stream != null and p.playing and (p.stream as AudioStreamOggVorbis).loop)
	check(all_loaded and names.size() == Ambience.layers(str(RoomTheme.data(theme).outside), home.season_name, Settings.lighting).size(), "%s: each layer loaded, looping and playing (%s)" % [theme, ", ".join(names)])
	var fires := {"study": 0, "penthouse": 0, "treehouse": 2, "suburban": 1, "backrooms": 0}
	check(amb._fires.size() == fires[theme] and amb._fires.all(func(p: AudioStreamPlayer3D) -> bool: return p.playing), "%s: a fire crackling wherever one burns (%d)" % [theme, amb._fires.size()])
	# Windows open: the outside comes in, louder and clearer.
	var shut_db := amb._outside[0].volume_db
	if home.windows.is_empty():
		return  # (the back rooms: no windows, only the hum)
	for w: RoomWindow in home.windows:
		if not w.is_open:
			w.press()
	for i in 90:
		await get_tree().process_frame
	check(amb._open > 0.99 and amb._outside[0].volume_db > shut_db + 10.0 and amb._filter.cutoff_hz > 10000.0, "%s: open windows let the outside in (%.1f dB -> %.1f dB)" % [theme, shut_db, amb._outside[0].volume_db])
	for w: RoomWindow in home.windows:
		w.press()
	# The sound setting, and being away in a bookstore.
	var was := Settings.ambience
	Settings.ambience = "off"
	home.apply_settings()
	check(amb._outside.all(func(p: AudioStreamPlayer) -> bool: return p.stream_paused), "%s: sounds off on the wrist menu silences it" % theme)
	Settings.ambience = was
	home.apply_settings()
	home.visible = false
	await get_tree().process_frame
	check(amb._outside.all(func(p: AudioStreamPlayer) -> bool: return p.stream_paused), "%s: silent while you're away in a bookstore" % theme)
	home.visible = true
	await get_tree().process_frame


## The back rooms: walled in (as far as the maze goes), and two ways down to
## Level 1 and two back: the floor that glitches and the clipping chair.
func _test_backrooms(home: HomeRoom, n: int) -> void:
	var br := home.backrooms
	check(br != null and home._outdoors == null, "backrooms (%d series): built, with no outside" % n)
	var space := home.get_world_3d().direct_space_state
	var h := home.size / 2.0
	var stopped := 0
	for d: Vector3 in [Vector3(0, 0, -1), Vector3(-1, 0, -0.3), Vector3(1, 0, -0.3)]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(home.global_position + Vector3(0, 1.0, 0), home.global_position + Vector3(0, 1.0, 0) + d.normalized() * (h + 1.0), 1))
		if not hit.is_empty():
			stopped += 1
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(home.global_position + Vector3(0, HomeRoom.UPPER_Y + 1.0, 1.0), home.global_position + Vector3(0, HomeRoom.UPPER_Y - 0.5, 1.0), 1))
	check(stopped == 3 and not down.is_empty() and absf((down.position as Vector3).y - home.global_position.y - HomeRoom.UPPER_Y) < 0.02, "backrooms: solid walls behind the bookcases, and a floor on Level 1")
	var up := 0
	for bc: Bookcase in home.cases:
		if bc.global_position.y > 2.5:
			up += 1
	check(up == 3, "backrooms: three bookcases on Level 1 (%d)" % up)
	if n != 10:
		return
	var cam := Camera3D.new()
	home.add_child(cam)
	cam.current = true
	var went: Array = []
	home.noclip.connect(func(t: Transform3D) -> void: went.append(t))
	var at := func(p: Vector3) -> void:
		cam.global_position = home.global_position + p
	# Step onto the glitch: down to Level 1.
	at.call(Vector3(0, 1.6, h - 1.6))
	await get_tree().process_frame
	var g0 := br.glitch0.get_center()
	at.call(Vector3(g0.x, 1.6, g0.y))
	await get_tree().create_timer(0.7).timeout
	check(went.size() == 1 and absf((went[0] as Transform3D).origin.y - home.global_position.y - HomeRoom.UPPER_Y) < 0.01, "backrooms: step on the glitching floor and you no-clip down to Level 1")
	# Arrive there; its puddle brings you back.
	at.call((went[0] as Transform3D).origin - home.global_position + Vector3(0, 1.6, 0))
	await get_tree().create_timer(1.0).timeout
	check(went.size() == 1 and br.level == 1, "backrooms: and you're on Level 1 (not sent straight back)")
	var g1 := br.glitch1.get_center()
	at.call(Vector3(g1.x, HomeRoom.UPPER_Y + 1.6, g1.y))
	await get_tree().create_timer(0.7).timeout
	check(went.size() == 2 and (went[1] as Transform3D).origin.distance_to(home.global_transform * home.start_transform().origin) < 0.01, "backrooms: the glitching puddle on Level 1 sends you back")
	# Sit in the clipping chair: through to Level 1 after a moment.
	at.call(Vector3(0, 1.6, h - 1.6))
	await get_tree().create_timer(1.3).timeout
	var chair: Node3D = br.get_node("ClippingChair0")
	var seat: Seat = chair.get_node("Seat")
	# Sat down then up again and walked off: nothing.
	seat.press()
	await get_tree().create_timer(Backrooms.SIT_SECONDS + 0.4).timeout
	check(went.size() == 2, "backrooms: getting up out of the chair straight away keeps you here")
	cam.global_transform = seat.sit_transform().translated(Vector3(0, Player.SEATED_EYE, 0))
	seat.press()
	await get_tree().create_timer(Backrooms.SIT_SECONDS + 0.8).timeout
	check(went.size() == 3 and absf((went[2] as Transform3D).origin.y - home.global_position.y - HomeRoom.UPPER_Y) < 0.01, "backrooms: sit in the chair stuck in the corner and you slip through to Level 1")
	cam.queue_free()


func _test_rooms() -> void:
	var saved := [Settings.room_theme, Settings.season]
	var want := {"study": 6, "penthouse": 3, "treehouse": 8, "suburban": 6, "backrooms": 0}
	for theme: String in RoomTheme.THEMES:
		for n in [10, 400]:
			Settings.room_theme = theme
			Settings.season = "summer"
			var home := HomeRoom.new()
			add_child(home)
			var shelves := []
			var id := 0
			for c in 8:
				var ms := []
				for i in n / 8:
					id += 1
					ms.append({"id": id, "title": "x", "thumbnail": "", "chapter_count": 40, "categories": []})
				shelves.append({"id": c + 1, "name": "C%d" % c, "mangas": ms})
			home.build(shelves)
			check(home.theme_name == theme and home.windows.size() == want[theme], "%s (%d series): built with %d windows (want %d)" % [theme, n, home.windows.size(), want[theme]])
			var clash := 0
			for w: RoomWindow in home.windows:
				var upstairs := w.global_position.y > 2.5
				var span := w.global_basis * Vector3(w.opening.x / 2.0 + 0.1, 0, 0.6)
				var wr := Rect2(Vector2(w.global_position.x - absf(span.x), w.global_position.z - absf(span.z)), Vector2(absf(span.x), absf(span.z)) * 2.0)
				for bc: Bookcase in home.cases:
					if (bc.global_position.y > 2.5) != upstairs:
						continue  # a different floor
					var bw := bc.width()
					var a: Vector3 = bc.global_transform * Vector3(-bw / 2.0, 0, -Bookcase.DEPTH / 2.0)
					var b: Vector3 = bc.global_transform * Vector3(bw / 2.0, 0, Bookcase.DEPTH / 2.0)
					if wr.intersects(Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(a.x - b.x), absf(a.z - b.z)))):
						clash += 1
			check(clash == 0, "%s (%d series): no window behind a bookcase" % [theme, n])
			if home.has_stairs():
				# Upstairs bookcases stand on their own side of the walls,
				# whatever size the room settled at.
				var back := home.size / 2.0 - HomeRoom.LANDING
				var stray := []
				for bc: Bookcase in home.cases:
					if bc.global_position.y < 2.5:
						continue
					var p := bc.global_position
					var half := bc.width() / 2.0 + 0.05
					var ok := true
					if p.z > back:
						ok = p.z - Bookcase.DEPTH / 2.0 > back - 0.001 and absf(p.x) + half < home.size / 4.0 - HomeRoom.DOOR_W / 2.0 - 0.055
					else:
						ok = p.z + Bookcase.DEPTH / 2.0 < back - 0.1 and (p.x - half > 0.05 or p.x + half < -0.05)
					if not ok:
						stray.append(p)
				check(stray.is_empty(), "%s (%d series): bookcases upstairs clear of the walls and doors %s" % [theme, n, stray])
			if n == 10:
				await _test_seats(home, theme)
			if n == 10:
				await _test_ambience(home, theme)
			if theme == "backrooms":
				await _test_backrooms(home, n)
				home.queue_free()
				continue
			if theme == "treehouse":
				await _test_treehouse(home, n)
			elif home.has_stairs() and n == 10:
				await _test_stairs(home, theme)
			check(home._outdoors != null and home._outdoors.kind == str(RoomTheme.data(theme).outside), "%s: its view outside" % theme)
			if n == 10:
				# Open everything; doors stop blocking the way out.
				for w: RoomWindow in home.windows:
					w.press()
				await get_tree().create_timer(1.0).timeout
				for w: RoomWindow in home.windows:
					var moved := false
					for m in w._moving:
						if absf(m.rotation.y) > 0.5 or m.position.distance_to(Vector3.ZERO) > 0.0 and (m.position.y > RoomWindow.FRAME + 0.3 or m.position.x < 0.0):
							moved = true
					check(w.is_open and moved, "%s: the %s opens" % [theme, w.style])
					check(w._block.disabled == w.walkable(), "%s: the %s %s" % [theme, w.style, "lets you through" if w.walkable() else "keeps you in"])
				# Seasons: the setting, rebuilt in place.
				Settings.season = "winter"
				home.apply_settings()
				check(home.season_name == "winter" and home._outdoors.season == "winter", "%s: the season changes outside" % theme)
				await get_tree().process_frame
				var ground: MeshInstance3D = home._outdoors.get_node("Ground")
				var mat := ground.material_override
				var tex: Texture2D = mat.get_shader_parameter("tex") if mat is ShaderMaterial else (mat as StandardMaterial3D).albedo_texture
				check(theme == "penthouse" or tex.resource_path.contains("snow"), "%s: snow on the ground in winter" % theme)
			home.queue_free()
			await get_tree().process_frame
	# What plays outside when.
	var summer_night := Ambience.layers("forest", "summer", "lamp")
	var winter_day := Ambience.layers("garden", "winter", "day")
	var city_day := Ambience.layers("city", "spring", "day")
	check(summer_night.has("crickets") and summer_night.has("owl") and not summer_night.has("birds"), "sounds: crickets and an owl on a summer night in the woods")
	check(not winter_day.has("birds") and not winter_day.has("crickets") and winter_day.has("wind_soft"), "sounds: no birds or crickets in winter, just the wind")
	check(city_day.has("city") and not city_day.has("birds"), "sounds: the city, not birds, from the penthouse")
	check(Ambience.layers("street", "spring", "day").has("street") and Ambience.layers("garden", "spring", "day").has("birds"), "sounds: cars on the street, birds in the garden")
	check(Outdoors.season_for_month(1) == "winter" and Outdoors.season_for_month(4) == "spring" and Outdoors.season_for_month(7) == "summer" and Outdoors.season_for_month(10) == "autumn" and Outdoors.season_for_month(12) == "winter", "seasons by month")
	Settings.season = "auto"
	check(Settings.season_now() == Outdoors.season_for_month(int(Time.get_date_dict_from_system().month)), "auto follows today's date")
	# Changing the room in the settings builds the new one with the same books.
	Settings.room_theme = "study"
	var home2 := HomeRoom.new()
	add_child(home2)
	home2.build([{"id": 1, "name": "A", "mangas": [{"id": 1, "title": "x", "thumbnail": "", "chapter_count": 10, "categories": []}]}])
	Settings.room_theme = "treehouse"
	home2.apply_settings()
	var filled := home2.cases.filter(func(bc: Bookcase) -> bool: return bc.category_id >= 0)
	check(home2.theme_name == "treehouse" and filled.size() == 1 and filled[0].mangas.size() == 1, "switching rooms keeps the books")
	home2.queue_free()
	Settings.room_theme = saved[0]
	Settings.season = saved[1]
