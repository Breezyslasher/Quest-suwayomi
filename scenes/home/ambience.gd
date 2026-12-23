class_name Ambience
extends Node3D
## The library room's background sounds: what's outside (birds, crickets,
## wind in the leaves, an owl, the city, cars going by) for the view, the
## season and the time of day, and the fire crackling. The outside comes
## through the walls muffled and quiet, and opens up as you open windows.
## The loops are made by tools/make_ambience.py.

const BUS := "Outside"
## How the outside sounds with every window shut: quieter and muffled.
const SHUT_DB := -13.0
const SHUT_CUTOFF := 900.0
const OPEN_CUTOFF := 16000.0
## Volume setting: decibels for each step.
const LEVELS := {"normal": 0.0, "low": -9.0, "off": -80.0}

var _outside: Array[AudioStreamPlayer] = []
var _fires: Array[AudioStreamPlayer3D] = []
## Each layer's own level (dB) before the windows and the volume setting.
var _levels := {}
var _open := 0.0
var _windows: Array = []
var _filter: AudioEffectLowPassFilter
var _quiet := false


static func stream(name: String) -> AudioStream:
	var s := load("res://assets/audio/%s.ogg" % name) as AudioStreamOggVorbis
	if s != null:
		s.loop = true
	return s


## Which layers play outside, and how loud (dB), for a view (garden, street,
## forest, city), season and light (day, evening, lamp = night).
static func layers(view: String, season: String, light: String) -> Dictionary:
	if view == "backrooms":
		return {"hum": -2.0}  # the lights, through the walls
	var night := light == "lamp"
	var evening := light == "evening"
	var out := {}
	var warm := season == "spring" or season == "summer"
	# Birdsong: by day (less in autumn, none in winter), quieter at dusk.
	if not night and season != "winter" and view != "city":
		var b := -9.0 if warm else -17.0
		if evening:
			b -= 8.0
		if view == "forest":
			b += 2.0
		out["birds"] = b
	# Crickets on warm evenings and nights.
	if (night or evening) and season != "winter" and view != "city":
		out["crickets"] = (-12.0 if season == "summer" else -19.0) - (4.0 if evening else 0.0)
	match view:
		"forest":
			if season != "winter":
				out["leaves"] = -10.0 if season == "autumn" else -12.0
			out["wind_soft"] = -17.0
			if season == "winter" or season == "autumn":
				out["wind_strong"] = -13.0 if season == "winter" else -19.0
			if night:
				out["owl"] = -11.0
		"city":
			out["city"] = -16.0 if night else (-11.0 if evening else -9.0)
			out["wind_strong"] = -20.0
		"street":
			out["street"] = -20.0 if night else -12.0
			out["wind_soft"] = -19.0 if season != "winter" else -14.0
		_:
			out["wind_soft"] = -16.0 if season != "winter" else -12.0
			if season == "autumn":
				out["leaves"] = -18.0
	return out


## Start the room's sounds; `fires` are where something's burning (a hearth,
## a stove), with how loud each crackles (dB).
func setup(view: String, season: String, light: String, fires: Array, windows: Array) -> void:
	_bus()
	_windows = windows
	set_light(view, season, light)
	for f: Array in fires:
		var p := AudioStreamPlayer3D.new()
		p.stream = stream("fire")
		p.position = f[0]
		p.volume_db = float(f[1])
		p.unit_size = 2.0
		p.max_distance = 9.0
		p.attenuation_filter_cutoff_hz = 6000.0
		p.bus = "Master"
		add_child(p)
		_fires.append(p)
		p.play(randf() * 20.0)
	_apply_volume()


## Change what's outside for a new season or light, keeping what still plays.
func set_light(view: String, season: String, light: String) -> void:
	_levels = layers(view, season, light)
	for p in _outside.duplicate():
		if not _levels.has(p.name):
			_outside.erase(p)
			p.queue_free()
	for name: String in _levels:
		var have := false
		for p in _outside:
			if p.name == name:
				have = true
		if not have:
			var p := AudioStreamPlayer.new()
			p.name = name
			p.stream = stream(name)
			p.bus = BUS
			add_child(p)
			_outside.append(p)
			# Each starts somewhere in its loop, so they don't all line up.
			p.play(randf() * 30.0)
	_apply_volume()


## Away from the library (in a bookstore), or sound off: fade it all out.
func set_quiet(on: bool) -> void:
	_quiet = on
	_apply_volume()


func _apply_volume() -> void:
	var setting: float = LEVELS.get(Settings.ambience, 0.0)
	var mute := _quiet or Settings.ambience == "off"
	for p in _outside:
		p.volume_db = float(_levels.get(p.name, -80.0)) + setting + lerpf(SHUT_DB, 0.0, _open)
		p.stream_paused = mute
	for p in _fires:
		p.stream_paused = mute


func _process(delta: float) -> void:
	# Hidden (you're in a bookstore): silent.
	var away := not is_visible_in_tree()
	if away != _quiet:
		set_quiet(away)
	# Any window open lets the outside in.
	var open := 0
	for w in _windows:
		if is_instance_valid(w) and bool(w.is_open):
			open += 1
	var want := 1.0 if open > 0 else 0.0
	if absf(want - _open) > 0.001:
		_open = move_toward(_open, want, delta * 1.5)
		_apply_volume()
	if _filter != null:
		_filter.cutoff_hz = lerpf(SHUT_CUTOFF, OPEN_CUTOFF, _open * _open)


## The bus the outside plays on, with a low-pass filter for closed windows.
func _bus() -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		var f := AudioEffectLowPassFilter.new()
		f.cutoff_hz = SHUT_CUTOFF
		AudioServer.add_bus_effect(i, f)
	_filter = AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter
