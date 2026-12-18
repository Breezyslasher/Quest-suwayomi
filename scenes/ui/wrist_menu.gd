class_name WristMenu
extends Node3D
## A small panel on the back of the left wrist (menu button toggles it; Tab on
## desktop, where it floats in front of you instead).

signal server_pressed
signal reload_pressed
signal tidy_pressed
signal stores_pressed
signal home_pressed

const W := 0.26
const H := 0.441

var _rtl: UIButton
var _spread: UIButton
var _light: UIButton
var _covers: UIButton
var _move: UIButton
var _turn: UIButton
var _spine: UIButton
var _room: UIButton
var _season: UIButton
var _sound: UIButton
var _status: Label3D


func _ready() -> void:
	Mats.box(self, Vector3(W, H, 0.01), Vector3(0, 0, -0.008), Mats.lit(Color(0.08, 0.09, 0.12), 0.6))
	Mats.box(self, Vector3(W, 0.004, 0.012), Vector3(0, H / 2.0 - 0.002, -0.006), Mats.glow(Color(0.95, 0.6, 0.25), 1.5))
	var title := Mats.label(self, "Quest Suwayomi", 0.0004, Color(0.98, 0.92, 0.8), Vector3(0, H / 2.0 - 0.022, 0), 48)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status = Mats.label(self, "", 0.00028, Color(0.7, 0.75, 0.85), Vector3(0, H / 2.0 - 0.045, 0), 36)
	_status.width = W / 0.00028 * 0.9
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var bw := Vector2(W * 0.45, 0.034)
	var x := W * 0.24
	var y := H / 2.0 - 0.085
	var step := 0.042
	var server := UIButton.make(self, "Server", bw, Vector3(-x, y, 0), Color(0.25, 0.3, 0.45))
	server.pressed.connect(func() -> void: server_pressed.emit())
	var reload := UIButton.make(self, "Reload library", bw, Vector3(x, y, 0), Color(0.2, 0.4, 0.3))
	reload.pressed.connect(func() -> void: reload_pressed.emit())
	_rtl = UIButton.make(self, "", bw, Vector3(-x, y - step, 0))
	_rtl.pressed.connect(func() -> void:
		Settings.right_to_left = not Settings.right_to_left
		_save())
	_spread = UIButton.make(self, "", bw, Vector3(x, y - step, 0))
	_spread.pressed.connect(func() -> void:
		Settings.two_page_spread = not Settings.two_page_spread
		_save())
	_light = UIButton.make(self, "", bw, Vector3(-x, y - step * 2, 0))
	_light.pressed.connect(func() -> void:
		var presets := ["evening", "day", "lamp"]
		Settings.lighting = presets[(presets.find(Settings.lighting) + 1) % presets.size()]
		_save())
	_covers = UIButton.make(self, "", bw, Vector3(x, y - step * 2, 0))
	_covers.pressed.connect(func() -> void:
		Settings.volume_covers = not Settings.volume_covers
		_save()
		reload_pressed.emit())  # rebuild the shelves with or without them
	_move = UIButton.make(self, "", bw, Vector3(-x, y - step * 3, 0))
	_move.pressed.connect(func() -> void:
		Settings.smooth_movement = not Settings.smooth_movement
		_save())
	_turn = UIButton.make(self, "", bw, Vector3(x, y - step * 3, 0))
	_turn.pressed.connect(func() -> void:
		Settings.snap_turn = not Settings.snap_turn
		_save())
	# Spine look: swaps every book on the shelves in place.
	_spine = UIButton.make(self, "", bw, Vector3(-x, y - step * 4, 0), Color(0.35, 0.28, 0.42))
	var tidy := UIButton.make(self, "Put books away", bw, Vector3(x, y - step * 4, 0), Color(0.42, 0.3, 0.22))
	tidy.pressed.connect(func() -> void: tidy_pressed.emit())
	_spine.pressed.connect(func() -> void:
		var styles: Array = Settings.SPINE_STYLES
		Settings.spine_style = styles[(styles.find(Settings.spine_style) + 1) % styles.size()]
		_save())
	var stores := UIButton.make(self, "Bookstores", bw, Vector3(-x, y - step * 5, 0), Color(0.18, 0.36, 0.3))
	stores.pressed.connect(func() -> void: stores_pressed.emit())
	var home := UIButton.make(self, "My library", bw, Vector3(x, y - step * 5, 0), Color(0.42, 0.3, 0.22))
	home.pressed.connect(func() -> void: home_pressed.emit())
	# Which library room you live in, and the season outside its windows.
	_room = UIButton.make(self, "", bw, Vector3(-x, y - step * 6, 0), Color(0.3, 0.34, 0.22))
	_room.pressed.connect(func() -> void:
		var themes: Array = RoomTheme.THEMES
		Settings.room_theme = themes[(themes.find(Settings.room_theme) + 1) % themes.size()]
		_save())
	_season = UIButton.make(self, "", bw, Vector3(x, y - step * 6, 0), Color(0.22, 0.32, 0.36))
	_season.pressed.connect(func() -> void:
		var seasons: Array = ["auto"] + Outdoors.SEASONS
		Settings.season = seasons[(seasons.find(Settings.season) + 1) % seasons.size()]
		_save())
	_sound = UIButton.make(self, "", bw, Vector3(-x, y - step * 7, 0), Color(0.3, 0.26, 0.36))
	_sound.pressed.connect(func() -> void:
		var levels: Array = ["normal", "low", "off"]
		Settings.ambience = levels[(levels.find(Settings.ambience) + 1) % levels.size()]
		_save())
	var hint := Mats.label(self, "Stick on the book hand: left/right turns pages, up/down resizes.", 0.00026, Color(0.6, 0.62, 0.7), Vector3(0, y - step * 8 + 0.004, 0), 34)
	hint.width = W / 0.00026 * 0.9
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Settings.changed.connect(_refresh)
	_refresh()


func _save() -> void:
	Settings.save_settings()  # emits Settings.changed


func set_status(text: String) -> void:
	_status.text = text


func _refresh() -> void:
	_rtl.text = "Right to left" if Settings.right_to_left else "Left to right"
	_spread.text = "Two pages" if Settings.two_page_spread else "One page"
	_light.text = "Light: %s" % Settings.lighting.capitalize()
	_covers.text = "Volume covers" if Settings.volume_covers else "Plain covers"
	_move.text = "Smooth move" if Settings.smooth_movement else "Teleport only"
	_turn.text = "Snap turn" if Settings.snap_turn else "Smooth turn"
	_room.text = "Room: %s" % RoomTheme.NAMES.get(RoomTheme.valid(Settings.room_theme), "Study")
	var season_text: String = Settings.season_now().capitalize()
	_season.text = ("Season: Auto (%s)" % season_text) if Settings.season == "auto" else ("Season: %s" % season_text)
	_sound.text = "Sounds: %s" % Settings.ambience.capitalize()
	_spine.text = "Spines: Edge" if Settings.spine_style == "edge_wrap" else "Spines: Blurred"
