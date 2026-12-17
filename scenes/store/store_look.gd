class_name StoreLook
extends RefCounted
## How a bookstore looks. Every store has the same layout (bestsellers on
## the back wall, new arrivals table, search wall, counter); a look sets its
## surfaces, colours, lamps and furnishings. Each store gets one of these
## by its name (so a source looks the same every visit, in every
## language), unless you pick one look for all of them on the Bookstores
## board.

const LOOKS := ["classic", "comic", "tokyo", "modern", "antique"]
const NAMES := {
	"auto": "Each its own",
	"classic": "Classic",
	"comic": "Comic shop",
	"tokyo": "Tokyo manga",
	"modern": "Modern",
	"antique": "Antique",
}

static var _cache := {}


## The look for this store: the one picked for all stores, or its own.
static func pick(src: Dictionary) -> String:
	if LOOKS.has(Settings.store_look):
		return Settings.store_look
	var name := str(src.get("name", ""))
	var paren := name.find(" (")
	if paren > 0:
		name = name.left(paren)
	# A stable choice from the name (the same in every language).
	var h := 0
	for c in name.to_lower().to_utf8_buffer():
		h = (h * 31 + c) % 1000003
	return LOOKS[h % LOOKS.size()]


## The look's surfaces and colours.
##   floor, wall, ceiling, dado (or null), trim, accent, back, sign: Material
##   dado_h, sign_text, title_text, button, ambient, ambient_energy,
##   light, light_energy, lamp ("model" or "paper"), lamp_y, light_y,
##   rug ([texture, edge colour] or [])
static func get_look(name: String) -> Dictionary:
	if _cache.has(name):
		return _cache[name]
	var l: Dictionary
	match name:
		"comic":
			var red := Mats.lit(Color(0.85, 0.13, 0.1), 0.35)
			l = {
				"floor": Mats.image("art/checker.jpg", 1.0, 0.3),
				"wall": Mats.image("art/halftone.jpg", 0.9, 0.9),
				"ceiling": Mats.lit(Color(0.16, 0.16, 0.2), 0.9),
				"dado": red, "dado_h": 0.9,
				"trim": Mats.lit(Color(0.06, 0.06, 0.07), 0.3),
				"accent": Mats.lit(Color(0.12, 0.3, 0.85), 0.35),
				"back": Mats.lit(Color(0.97, 0.96, 0.93), 0.8),
				"sign": red,
				"sign_text": Color(1.0, 0.86, 0.15), "title_text": Color(1.0, 0.86, 0.15),
				"button": Color(0.12, 0.3, 0.85),
				"ambient": Color(1.0, 1.0, 1.0), "ambient_energy": 0.7,
				"light": Color(1.0, 0.98, 0.95), "light_energy": 1.4,
				"lamp": "hanging_industrial_lamp", "lamp_y": 0.0, "light_y": -1.25,
				"rug": [],
			}
		"tokyo":
			var red := Mats.lit(Color(0.72, 0.08, 0.1), 0.5)
			l = {
				"floor": Mats.pbr("marble_01", 1.5, Color(1.05, 1.05, 1.05)),
				"wall": Mats.pbr("white_plaster_02", 2.0, Color(1.15, 1.13, 1.1), 0.4),
				"ceiling": Mats.lit(Color(0.96, 0.95, 0.93), 1.0),
				"dado": Mats.pbr("oak_veneer_01", 1.0, Color(1.05, 1.0, 0.95)), "dado_h": 0.9,
				"trim": Mats.pbr("oak_veneer_01", 1.0, Color(1.0, 0.95, 0.9)),
				"accent": red,
				"back": Mats.lit(Color(0.96, 0.94, 0.9), 0.8),
				"sign": red,
				"sign_text": Color(1.0, 0.98, 0.94), "title_text": Color(1.0, 0.98, 0.94),
				"button": Color(0.72, 0.1, 0.12),
				"ambient": Color(1.0, 0.98, 0.95), "ambient_energy": 0.65,
				"light": Color(1.0, 0.93, 0.85), "light_energy": 1.2,
				"lamp": "paper", "lamp_y": -0.95, "light_y": -0.95,
				"rug": [],
			}
		"modern":
			var charcoal := Mats.lit(Color(0.13, 0.13, 0.14), 0.5)
			l = {
				"floor": Mats.pbr("concrete_floor_02", 2.0, Color(1.1, 1.1, 1.1)),
				"wall": Mats.pbr("white_plaster_02", 2.0, Color(1.2, 1.2, 1.2), 0.3),
				"ceiling": Mats.lit(Color(0.93, 0.93, 0.93), 1.0),
				"dado": null, "dado_h": 0.0,
				"trim": Mats.pbr("oak_veneer_01", 1.0),
				"accent": charcoal,
				"back": Mats.lit(Color(0.2, 0.2, 0.22), 0.7),
				"sign": charcoal,
				"sign_text": Color(0.97, 0.97, 0.97), "title_text": Color(0.97, 0.97, 0.97),
				"button": Color(0.22, 0.22, 0.26),
				"ambient": Color(0.95, 0.96, 1.0), "ambient_energy": 0.7,
				"light": Color(1.0, 0.97, 0.92), "light_energy": 1.2,
				"lamp": "hanging_industrial_lamp", "lamp_y": 0.0, "light_y": -1.25,
				"rug": [],
			}
		"antique":
			var dark := Mats.pbr("dark_wood", 1.2, Color(0.95, 0.85, 0.8))
			l = {
				"floor": Mats.pbr("wood_floor", 1.5, Color(0.8, 0.7, 0.62)),
				"wall": Mats.pbr("red_brick_03", 1.5, Color(0.95, 0.88, 0.85)),
				"ceiling": Mats.pbr("painted_plaster_wall", 2.5, Color(0.8, 0.74, 0.66), 0.5),
				"dado": dark, "dado_h": 1.0,
				"trim": dark,
				"accent": Mats.lit(Color(0.36, 0.07, 0.08), 0.6),
				"back": Mats.lit(Color(0.3, 0.07, 0.08), 0.8),
				"sign": Mats.lit(Color(0.1, 0.06, 0.04), 0.5),
				"sign_text": Color(0.95, 0.8, 0.45), "title_text": Color(0.95, 0.8, 0.45),
				"button": Color(0.42, 0.14, 0.12),
				"ambient": Color(0.85, 0.72, 0.55), "ambient_energy": 0.55,
				"light": Color(1.0, 0.8, 0.55), "light_energy": 1.4,
				"lamp": "Chandelier_03", "lamp_y": 0.0, "light_y": -0.8,
				"rug": ["red", Color(0.11, 0.12, 0.2)],
			}
		_:
			var green := Mats.lit(Color(0.16, 0.32, 0.27), 0.6)
			l = {
				"floor": Mats.pbr("herringbone_parquet", 1.6, Color(1.1, 1.0, 0.92)),
				"wall": Mats.pbr("beige_wall_001", 2.0, Color(1.25, 1.23, 1.15), 0.4),
				"ceiling": Mats.lit(Color(0.95, 0.94, 0.91), 1.0),
				"dado": Mats.lit(Color(0.16, 0.32, 0.27), 0.7), "dado_h": 0.5,
				"trim": Mats.pbr("walnut_veneer", 1.0, Color(0.85, 0.75, 0.68)),
				"accent": green,
				"back": Mats.lit(Color(0.2, 0.36, 0.3), 0.8),
				"sign": Mats.lit(Color(0.12, 0.26, 0.22), 0.6),
				"sign_text": Color(1.0, 0.93, 0.75), "title_text": Color(0.98, 0.85, 0.45),
				"button": Color(0.18, 0.36, 0.3),
				"ambient": Color(0.92, 0.88, 0.8), "ambient_energy": 0.6,
				"light": Color(1.0, 0.94, 0.85), "light_energy": 1.3,
				"lamp": "modern_ceiling_lamp_01", "lamp_y": -1.17, "light_y": -1.05,
				"rug": ["green", Color(0.4, 0.12, 0.12)],
			}
	l.name = name
	_cache[name] = l
	return l


## A paper lantern hanging at `pos` (its middle): a glowing oval with dark
## caps, on a cord up to the ceiling.
static func paper_lantern(parent: Node3D, pos: Vector3, ceiling_y: float, color: Color) -> void:
	var paper := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.24
	s.height = 0.56
	s.radial_segments = 20
	s.rings = 10
	paper.mesh = s
	paper.material_override = Mats.glow(color, 1.1)
	paper.position = pos
	parent.add_child(paper)
	var black := Mats.lit(Color(0.08, 0.07, 0.07), 0.6)
	for y: float in [0.27, -0.27]:
		var cap := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.1
		c.bottom_radius = 0.1
		c.height = 0.05
		c.radial_segments = 16
		cap.mesh = c
		cap.material_override = black
		cap.position = pos + Vector3(0, y, 0)
		parent.add_child(cap)
	Mats.box(parent, Vector3(0.008, ceiling_y - pos.y - 0.29, 0.008), Vector3(pos.x, (ceiling_y + pos.y + 0.29) / 2.0, pos.z), black)


## The look's furnishings, in a room `w` by `d` with walls `wall_h` high
## (the layout's fixed parts are kept clear: bestsellers on the back wall,
## the search wall and catalogue on the left, the counter on the right).
static func decorate(room: Node3D, look: Dictionary, w: float, d: float, wall_h: float) -> void:
	match str(look.name):
		"comic":
			# Comic-page murals either side of the bestsellers and by the door,
			# a starburst behind the store's name, stools at a high table.
			for side: float in [-1.0, 1.0]:
				_framed(room, "art/mural_%d.jpg" % (2 if side < 0 else 3), Vector2(2.4, 1.2), Vector3(side * 2.95, 1.5, -d / 2.0 + 0.03), 0.0, look.trim)
			_framed(room, "art/mural_1.jpg", Vector2(2.4, 1.2), Vector3(-w / 2.0 + 0.03, 1.55, 2.45), PI / 2.0, look.trim)
			Mats.picture(room, "art/starburst.png", Vector2(7.4, 1.0), Vector3(0, 2.72, -d / 2.0 + 0.02), 0.0, true)
			var table := Slabs.new()
			table.add(look.trim, Vector3(0.06, 1.0, 0.06), Vector3(w / 2.0 - 0.9, 0.5, 2.2))
			table.add(look.accent, Vector3(0.6, 0.04, 0.6), Vector3(w / 2.0 - 0.9, 1.02, 2.2))
			table.add(look.trim, Vector3(0.4, 0.03, 0.4), Vector3(w / 2.0 - 0.9, 0.015, 2.2))
			table.build(room, "HighTable")
			Mats.contact_shadow(room, Vector2(0.5, 0.5), Vector3(w / 2.0 - 0.9, 0, 2.2), true, 0.4)
			for a: float in [0.0, 2.1, 4.2]:
				Seat.add(Mats.model(room, "bar_chair_round_01", Vector3(w / 2.0 - 0.9, 0, 2.2) + Vector3(sin(a), 0, cos(a)) * 0.55, a + PI))
			_chalkboard(room, Vector3(-2.3, 0, d / 2.0 - 1.0), 0.6, "NEW ISSUES IN!", look)
		"tokyo":
			# Red cloth banners either side of the bestsellers, a short noren
			# curtain over the door, stools round a low table with a lantern.
			for x: float in [-2.2, -3.6, 2.2, 3.6]:
				_banner(room, Vector3(x, 1.85, -d / 2.0 + 0.03), 0.0)
			for x: float in [-2.0, 2.0]:
				_banner(room, Vector3(w / 2.0 - 0.03, 1.85, x + 0.9), -PI / 2.0)
			for i in 4:
				Mats.picture(room, "art/banner.png", Vector2(0.42, 0.62), Vector3(-0.66 + i * 0.44, 2.03, d / 2.0 - 0.1), PI)
			var low := Slabs.new()
			low.add(look.trim, Vector3(0.9, 0.05, 0.6), Vector3(w / 2.0 - 0.7, 0.36, 2.1))
			for sx: float in [-1.0, 1.0]:
				low.add(look.trim, Vector3(0.06, 0.34, 0.5), Vector3(w / 2.0 - 0.7 + sx * 0.38, 0.17, 2.1))
			low.build(room, "LowTable")
			Mats.contact_shadow(room, Vector2(0.9, 0.6), Vector3(w / 2.0 - 0.7, 0, 2.1), false, 0.4)
			Mats.collider(room, Vector3(0.9, 0.4, 0.6), Vector3(w / 2.0 - 0.7, 0.2, 2.1), 1)
			for z: float in [1.35, 2.85]:
				Seat.add(Mats.model(room, "chinese_stool", Vector3(w / 2.0 - 0.7, 0, z), 0.0, 0.8))
			Mats.model(room, "wooden_lantern_01", Vector3(w / 2.0 - 0.6, 0.385, 2.1))
			_chalkboard(room, Vector3(-2.3, 0, d / 2.0 - 1.0), 0.6, "STAFF PICKS", look)
			Mats.model(room, "potted_plant_02", Vector3(2.0, 0, d / 2.0 - 0.5), 0.7)
		"modern":
			# Lounge chairs round a low table, tall plants, light strips
			# along the top of the walls.
			Seat.add(Mats.model(room, "mid_century_lounge_chair", Vector3(w / 2.0 - 0.8, 0, 1.4), -PI / 2.0 - 0.4))
			Seat.add(Mats.model(room, "mid_century_lounge_chair", Vector3(w / 2.0 - 0.8, 0, 3.0), -PI / 2.0 + 0.4))
			Mats.model(room, "modern_coffee_table_02", Vector3(w / 2.0 - 1.9, 0, 2.2), 0.0, 0.8)
			for c: Vector3 in [Vector3(-2.0, 0, d / 2.0 - 0.5), Vector3(w / 2.0 - 0.5, 0, -d / 2.0 + 0.5), Vector3(2.0, 0, d / 2.0 - 0.5)]:
				Mats.model(room, "potted_plant_02", c, c.x, 1.2)
			var glow := Mats.glow(Color(1.0, 0.95, 0.85), 1.6)
			for spec in [[w, Vector3(0, wall_h - 0.06, -d / 2.0 + 0.02), 0.0], [d, Vector3(-w / 2.0 + 0.02, wall_h - 0.06, 0), PI / 2.0], [d, Vector3(w / 2.0 - 0.02, wall_h - 0.06, 0), PI / 2.0]]:
				var strip := Mats.box(room, Vector3(float(spec[0]) - 0.1, 0.02, 0.02), spec[1], glow)
				strip.rotation.y = spec[2]
		"antique":
			# Armchairs and a round table with an oil lamp, the grandfather
			# clock, plants.
			Seat.add(Mats.model(room, "ArmChair_01", Vector3(w / 2.0 - 0.6, 0, 2.95), -PI / 2.0 - 0.5))
			Seat.add(Mats.model(room, "ArmChair_01", Vector3(w / 2.0 - 0.6, 0, 0.95), -PI / 2.0 + 0.5))
			Mats.model(room, "round_wooden_table_02", Vector3(w / 2.0 - 0.55, 0, 1.95), 0.0, 0.75)
			Mats.model(room, "vintage_oil_lamp", Vector3(w / 2.0 - 0.55, 0.56, 1.95))
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(w / 2.0 - 0.55, 1.1, 1.95)
			lamp.light_color = Color(1.0, 0.75, 0.48)
			lamp.light_energy = 0.9
			lamp.omni_range = 3.0
			room.add_child(lamp)
			var clock := Mats.model(room, "vintage_grandfather_clock_01", Vector3(w / 2.0 - 0.42, 0, -d / 2.0 + 0.3), -0.4)
			Mats.collider(clock, Vector3(0.62, 2.2, 0.42), Vector3(0, 1.1, 0), 1)
			Mats.model(room, "potted_plant_02", Vector3(-2.0, 0, d / 2.0 - 0.5), -2.0)
		_:
			# The reading nook by the door, a clock and a plant.
			var sofa := Mats.model(room, "sofa_02", Vector3(w / 2.0 - 0.48, 0, 2.75), -PI / 2.0)
			Seat.add(sofa)
			Mats.collider(sofa, Vector3(1.8, 0.7, 0.8), Vector3(0, 0.35, 0), 1)
			var side_table := Mats.model(room, "round_wooden_table_02", Vector3(w / 2.0 - 0.5, 0, 1.45), 0.0, 0.75)
			Mats.collider(side_table, Vector3(0.8, 0.75, 0.8), Vector3(0, 0.37, 0), 1)
			Mats.model(room, "potted_plant_04", Vector3(w / 2.0 - 0.5, 0.56, 1.45), 0.4)
			var clock := Mats.model(room, "vintage_grandfather_clock_01", Vector3(w / 2.0 - 0.42, 0, -d / 2.0 + 0.3), -0.4)
			Mats.collider(clock, Vector3(0.62, 2.2, 0.42), Vector3(0, 1.1, 0), 1)
			var plant := Mats.model(room, "potted_plant_02", Vector3(-2.0, 0, d / 2.0 - 0.5), -2.0)
			Mats.collider(plant, Vector3(0.6, 0.8, 0.6), Vector3(0, 0.4, 0), 1)


## A picture in a frame of `frame` material, on a wall.
static func _framed(room: Node3D, path: String, size: Vector2, pos: Vector3, yaw: float, frame: Material) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = yaw
	room.add_child(holder)
	var f := Slabs.new()
	for side: float in [-1.0, 1.0]:
		f.add(frame, Vector3(size.x + 0.12, 0.06, 0.04), Vector3(0, side * (size.y / 2.0 + 0.03), 0.0))
		f.add(frame, Vector3(0.06, size.y, 0.04), Vector3(side * (size.x / 2.0 + 0.03), 0, 0.0))
	f.build(holder, "Frame")
	Mats.picture(holder, path, size, Vector3(0, 0, 0.005))


## A cloth banner on a wooden rod.
static func _banner(room: Node3D, pos: Vector3, yaw: float) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation.y = yaw
	room.add_child(holder)
	Mats.picture(holder, "art/banner.png", Vector2(0.5, 1.5), Vector3(0, -0.76, 0.012))
	Mats.box(holder, Vector3(0.62, 0.03, 0.03), Vector3(0, 0.0, 0.02), Mats.pbr("oak_veneer_01", 1.0))


## A standing chalkboard with a line of chalk writing.
static func _chalkboard(room: Node3D, pos: Vector3, yaw: float, text: String, look: Dictionary) -> void:
	var board := Mats.model(room, "standing_chalkboard_01", pos, yaw)
	var l := Mats.label(board, text, 0.0007, Color(0.95, 0.95, 0.9), Vector3(0, 1.08, 0.1), 64)
	l.rotation.x = -0.2
	l.font = Book.spine_font("edge_wrap")
