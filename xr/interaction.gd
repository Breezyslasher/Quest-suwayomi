class_name Interaction
extends Node3D
## Pointing, grabbing and reading, for every hand.
##
##   Point + grip ........ take a book off the shelf (it flies to your hand)
##   Let go of grip ...... closed book goes back to its shelf;
##                         open book stays floating where you left it
##   Trigger ............. open the book you hold / next page / press a button
##   A or X .............. previous page (or open)
##   B or Y .............. close the book
##   Stick on book hand .. left/right turns pages, up/down resizes the book
##   Other hand grips a ... pull your hands apart to fold it open; let go
##   closed book you hold   before it's halfway and it falls shut
##   Grip the bin's lid ... lift it off; let go over the bin to put it back
##                          (point at it and press: off, or back on)

## The menu button (left controller, or Tab on desktop).
signal menu_pressed(side: String)

const POINT_MASK := 2 | 4  # books + UI
const RAY_LENGTH := 6.0
## How close a book must be to the palm for the hand itself to grab it.
const REACH := 0.08
## Holding a closed book, the glove closes from an open hand towards a fist
## just far enough for the fingers to rest on the covers, so they wrap the
## book instead of passing through it. Measured on the glove model: a 2.4 cm
## book needs 0.8 of the way closed, a 6.5 cm one 0.45.
const HOLD_OPEN := "Grip 5"
const HOLD_CLOSED := "Grip"
## Pulling a book open with your free hand: how far apart the hands must
## move to open it all the way, and past what point letting go finishes it.
const PRY_SPAN := 0.16
const PRY_FINISH := 0.6

var _poses := {}

var player: Player
## The hands (the player's; tests may swap in their own).
var hands: Array = []
## The one open book, held or floating.
var open_book: Book

var _state := {}  # side -> {"held": Book, "hover": Object, "laser": MeshInstance3D, "dot": MeshInstance3D, "stick_latched": bool}


func setup(p: Player) -> void:
	player = p
	hands = player.hands
	for h in player.hands:
		var laser := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.002, 0.002, 1.0)
		laser.mesh = lm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.85, 0.55, 0.55)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		laser.material_override = mat
		add_child(laser)
		var dot := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.006
		sm.height = 0.012
		dot.mesh = sm
		dot.material_override = Mats.glow(Color(1.0, 0.85, 0.55), 2.0)
		add_child(dot)
		laser.visible = not h.desktop
		_state[h.side] = {"held": null, "hover": null, "laser": laser, "dot": dot, "stick_latched": false, "pry": null}


func _unhandled_input(event: InputEvent) -> void:
	if player == null or player.xr_active:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			player.hands[0].wheel(1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			player.hands[0].wheel(-1.0)


func _physics_process(delta: float) -> void:
	if player == null:
		return
	var t0 := Time.get_ticks_usec()
	for h in player.hands:
		h.update()
		if h.pressed("menu"):
			menu_pressed.emit(h.side)
		_update_hand(h, delta)
	Diag.took("hands", t0)


func _update_hand(h: HandInput, delta: float) -> void:
	var st: Dictionary = _state[h.side]
	var held: Book = st.held
	if held != null and not is_instance_valid(held):
		st.held = null
		held = null

	# What is this hand pointing at? (Ignores the book it holds.)
	var hit := _ray(h, held)
	var target: Object = hit.get("target")
	# A book right at your palm wins over the one you point at: reach out,
	# touch it and squeeze.
	var near: Book = _book_in_reach(h) if held == null else null
	if near != null and st.hover != near:
		h.pulse(0.12, 0.015)  # a light tap as the hand touches a book
	_set_hover(st, near if near != null else target)
	_draw_ray(h, st, hit)

	_update_hand_pose(h, st, held)

	# Holding a bin's lid: let go to put it down (or back on).
	var lid_held: Variant = st.get("lid")
	if lid_held != null:
		if not is_instance_valid(lid_held):
			st.lid = null
		elif h.released("grip"):
			st.lid = null
			(lid_held as TrashCan).release_lid()
			h.pulse(0.2, 0.03)
		return

	if st.get("pry") != null:
		_update_pry(h, st)
		return

	if held == null:
		var other := _other_hand(h)
		var in_other: Book = _state[other.side].held if other != null else null
		var near_lid := _lid_in_reach(h) if h.pressed("grip") else null
		if h.pressed("grip") and in_other != null and not in_other.is_open and not h.desktop and (near == in_other or target == in_other):
			_start_pry(h, st, other, in_other)
		elif h.pressed("grip") and (near_lid != null or (near == null and target is TrashCan)):
			var can: TrashCan = near_lid if near_lid != null else (target as TrashCan)
			if not can.busy and not can.holding_lid():
				can.grab_lid(h.hold)
				st.lid = can
				if not can.caught.is_connected(_on_lid_caught):
					can.caught.connect(_on_lid_caught.bind(can))
				h.pulse(0.3, 0.04)
		elif h.pressed("grip") and near != null:
			_take(h, near, true)
		elif h.pressed("grip") and target is Book:
			_take(h, target as Book)
		elif h.pressed("trigger"):
			if target is UIButton:
				(target as UIButton).press()
				h.pulse(0.2, 0.03)
			elif target is TrashCan:
				(target as TrashCan).toggle_lid()
				h.pulse(0.2, 0.03)
			elif _floating_open() != null:
				_floating_open().next_page()
		elif h.pressed("a") and _floating_open() != null:
			_floating_open().prev_page()
		elif h.pressed("b") and _floating_open() != null:
			_floating_open().return_to_shelf()
			open_book = null
		return

	# Holding a book.
	if h.released("grip"):
		_let_go(h, held)
		return
	if h.pressed("trigger"):
		if target is UIButton:
			(target as UIButton).press()
		elif held.is_open:
			held.next_page()
		else:
			_open(held)
	elif h.pressed("a"):
		if held.is_open:
			held.prev_page()
		else:
			_open(held)
	elif h.pressed("b") and held.is_open:
		held.close()
		open_book = null
		player.set_stick_locomotion(h.side, true)
	if held.is_open:
		var s := h.stick()
		if absf(s.x) > 0.7 and not st.stick_latched:
			st.stick_latched = true
			held.turn_towards(s.x)
			h.pulse(0.15, 0.02)
		elif absf(s.x) < 0.3:
			st.stick_latched = false
		if absf(s.y) > 0.25:
			held.adjust_scale(s.y * delta * 0.9 if not h.desktop else s.y * 0.08)


## A thrown lid came back: the hand it came to has it again (let go of grip
## again to drop it or throw it once more).
func _on_lid_caught(hand: Node3D, can: TrashCan) -> void:
	for o: HandInput in hands:
		if o.hold == hand:
			var st: Dictionary = _state[o.side]
			if st.get("held") != null:
				can.release_lid()
				return
			st.lid = can
			o.pulse(0.5, 0.06)


func _other_hand(h: HandInput) -> HandInput:
	for o: HandInput in hands:
		if o != h and not o.desktop:
			return o
	return null


## The free hand takes hold of the other cover of a book the other hand
## holds closed.
func _start_pry(h: HandInput, st: Dictionary, other: HandInput, book: Book) -> void:
	st.pry = book
	st.pry_other = other
	st.pry_from = h.hold.global_position.distance_to(other.hold.global_position)
	# Which cover is it pulling? The one on its side of the book.
	var local := book.global_transform.affine_inverse() * h.hold.global_position
	st.pry_front = local.z >= 0.0
	st.pry_step = 0
	book.pry(0.0, st.pry_front)
	h.pulse(0.25, 0.03)


func _update_pry(h: HandInput, st: Dictionary) -> void:
	var book: Book = st.pry
	var other: HandInput = st.pry_other
	if not is_instance_valid(book) or _state[other.side].held != book or book.is_open:
		# The other hand let go of it (or it opened another way).
		if is_instance_valid(book):
			book.cancel_pry()
		st.pry = null
		return
	var apart := h.hold.global_position.distance_to(other.hold.global_position)
	var f := clampf((apart - float(st.pry_from)) / PRY_SPAN, 0.0, 1.0)
	book.pry(f, st.pry_front)
	# A soft tick every quarter, like the pages giving way.
	var step := int(f * 4.0)
	if step != int(st.pry_step):
		st.pry_step = step
		h.pulse(0.1, 0.01)
		other.pulse(0.1, 0.01)
	if f >= 1.0 or (h.released("grip") and f >= PRY_FINISH):
		st.pry = null
		_open(book)
		h.pulse(0.3, 0.04)
	elif h.released("grip"):
		st.pry = null
		book.cancel_pry()


func _floating_open() -> Book:
	if open_book != null and is_instance_valid(open_book) and open_book.state == Book.State.FLOATING:
		return open_book
	return null


func _take(h: HandInput, book: Book, touched: bool = false) -> void:
	# Taking an open floating book back keeps it open; taking a different
	# book from the shelf puts the floating one away.
	if open_book != null and is_instance_valid(open_book) and open_book != book and open_book.state == Book.State.FLOATING:
		open_book.return_to_shelf()
		open_book = null
	for side in _state:
		if _state[side].held == book:
			_state[side].held = null
	book.grab(h.hold, player.head, _takes_spine(h, book), touched and not h.desktop)
	_state[h.side].held = book
	# A heavier book gives a stronger bump as you take it.
	h.pulse(clampf(0.2 + book.mass() * 0.6, 0.2, 0.75), 0.05)
	if book.is_open:
		player.set_stick_locomotion(h.side, false)


func _open(book: Book) -> void:
	if open_book != null and is_instance_valid(open_book) and open_book != book:
		if open_book.state == Book.State.FLOATING:
			open_book.return_to_shelf()
		else:
			open_book.close()
	open_book = book
	book.open()
	for side in _state:
		if _state[side].held == book:
			player.set_stick_locomotion(side, false)


func _let_go(h: HandInput, book: Book) -> void:
	_state[h.side].held = null
	player.set_stick_locomotion(h.side, true)
	# The other hand has hold of its cover: hand it over.
	for side: String in _state:
		if _state[side].get("pry") == book:
			_state[side].pry = null
			book.cancel_pry()
			for o: HandInput in hands:
				if o.side == side:
					_take(o, book, true)
			h.pulse(0.15, 0.03)
			return
	book.cancel_pry()
	if book.is_open:
		book.float_here()  # an open book stays in the air, for reading
	else:
		book.drop()  # a closed one falls, and stays where it lands
	h.pulse(0.15, 0.03)


## While a hand holds a closed book its glove wraps round the spine;
## otherwise it opens and closes with the grip button as usual.
func _update_hand_pose(h: HandInput, st: Dictionary, held: Book) -> void:
	if h.desktop or h.controller == null:
		return
	var want := -1.0
	if held != null and not held.is_open:
		want = grip_for(held.thickness)
	if is_equal_approx(float(st.get("grip_pose", -1.0)), want):
		return
	st.grip_pose = want
	var hand := XRToolsHand.find_instance(h.controller)
	if hand == null:
		return
	if want < 0.0:
		hand.remove_pose_override(self)
		hand.force_grip_trigger(-1.0, -1.0)  # back to following the buttons
	else:
		hand.add_pose_override(self, 20, _hold_pose(h.side))
		hand.force_grip_trigger(want, want)


## How far the glove closes round a book this thick (0 open, 1 fist).
static func grip_for(thickness: float) -> float:
	return clampf(0.8 - (thickness - 0.024) * 8.5, 0.35, 0.9)


func _hold_pose(side: String) -> XRToolsHandPoseSettings:
	if not _poses.has(side):
		var ps := XRToolsHandPoseSettings.new()
		ps.open_pose = load("res://addons/godot-xr-tools/hands/animations/%s/%s.res" % [side, HOLD_OPEN])
		ps.closed_pose = load("res://addons/godot-xr-tools/hands/animations/%s/%s.res" % [side, HOLD_CLOSED])
		_poses[side] = ps
	return _poses[side]


## Hold the book by the edge the hand took it by: the spine, unless the hand
## is nearer the page edge. (The laser always takes it by the spine, which is
## what faces you on a shelf.)
func _takes_spine(h: HandInput, book: Book) -> bool:
	if h.desktop or h.hold == null:
		return true
	var local := book.global_transform.affine_inverse() * h.hold.global_position
	if absf(local.x) > Book.WIDTH * 0.75 or local.length() > 0.3:
		return true  # not touching it: taken with the laser
	return local.x >= 0.0


## The book touching this hand's palm, if any (headset only).
func _book_in_reach(h: HandInput) -> Book:
	if h.desktop or h.hold == null:
		return null
	var q := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = REACH
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, h.hold.global_position)
	q.collision_mask = Book.BOOK_LAYER
	var best: Book = null
	var best_d := INF
	for r in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var col: Object = r.collider
		if col == null or not col.has_meta("book"):
			continue
		var b: Book = col.get_meta("book")
		var d := b.global_position.distance_to(h.hold.global_position)
		if d < best_d:
			best_d = d
			best = b
	return best


## A bin's lid within reach of the palm.
func _lid_in_reach(h: HandInput) -> TrashCan:
	if h.desktop or h.hold == null:
		return null
	var q := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = REACH * 1.5
	q.shape = sphere
	q.transform = Transform3D(Basis.IDENTITY, h.hold.global_position)
	q.collision_mask = Book.BOOK_LAYER
	for r in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var col: Object = r.collider
		if col != null and col.has_meta("lid"):
			return col.get_meta("lid")
	return null


func _ray(h: HandInput, ignore: Book) -> Dictionary:
	if h.aim == null:
		return {}
	var from := h.ray_origin()
	var to := from + h.ray_direction() * RAY_LENGTH
	var q := PhysicsRayQueryParameters3D.create(from, to, POINT_MASK)
	if ignore != null:
		q.exclude = ignore.collider_rids()
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty():
		return {"from": from, "to": to}
	var col: Object = res.collider
	var target: Object = null
	if col.has_meta("book"):
		target = col.get_meta("book")
	elif col.has_meta("lid"):
		target = col.get_meta("lid")
	elif col.has_meta("ui_button"):
		target = col.get_meta("ui_button")
	return {"from": from, "to": res.position, "target": target}


func _set_hover(st: Dictionary, target: Object) -> void:
	# What it pointed at may have gone since (a store rebuilt for its look).
	var prev: Variant = st.hover
	if not is_instance_valid(prev):
		prev = null
	if prev == target:
		return
	if prev != null and prev.has_method("set_hovered"):
		prev.call("set_hovered", false)
	st.hover = target
	if target != null and target.has_method("set_hovered"):
		target.call("set_hovered", true)


func _draw_ray(h: HandInput, st: Dictionary, hit: Dictionary) -> void:
	var laser: MeshInstance3D = st.laser
	var dot: MeshInstance3D = st.dot
	if hit.is_empty() or (st.held != null and (st.held as Book).is_open and hit.get("target") == null):
		laser.visible = false
		dot.visible = false
		return
	var from: Vector3 = hit.from
	var to: Vector3 = hit.to
	var has_target := hit.get("target") != null
	dot.visible = has_target
	dot.global_position = to
	laser.visible = not h.desktop
	var length := from.distance_to(to)
	if length < 0.01:
		laser.visible = false
		return
	laser.global_transform = Transform3D(Basis.looking_at(to - from, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.FORWARD), from.lerp(to, 0.5))
	laser.scale = Vector3(1, 1, length)
	(laser.material_override as StandardMaterial3D).albedo_color.a = 0.8 if has_target else 0.25


## Put every held or open book back on its shelf (before showing a panel).
func put_away_all() -> void:
	for side in _state:
		var b: Book = _state[side].held
		if b != null and is_instance_valid(b):
			b.return_to_shelf()
		_state[side].held = null
		player.set_stick_locomotion(side, true)
	if open_book != null and is_instance_valid(open_book) and open_book.state != Book.State.SHELVED:
		open_book.return_to_shelf()
	open_book = null


## Also tidy the books lying around the room back onto their shelves.
func tidy_up() -> void:
	put_away_all()
	for b in get_tree().get_nodes_in_group("loose_books"):
		(b as Book).return_to_shelf()
