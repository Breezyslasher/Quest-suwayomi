extends Node
## Saved preferences (autoload "Settings"), kept in user://settings.cfg on the
## device. The login is only ever sent to the server it belongs to.

signal changed

const PATH := "user://settings.cfg"
const SPINE_STYLES := ["edge_wrap", "blurred_art"]

## Server profiles: [{name, url, username, password}], one of them active.
var profiles: Array = []
var active_profile := -1

# Reading
## Manga reads right-to-left; western comics left-to-right.
var right_to_left := true
## Two pages side by side, or one page at a time.
var two_page_spread := true
## How large an open book is held, as a multiple of its real size.
var reading_scale := 2.4
## Multiplier on page brightness (0.6 - 1.2).
var page_brightness := 1.0

# Comfort
var smooth_movement := true
var snap_turn := true
## "evening", "day" or "lamp"
var lighting := "evening"
## Which library room you live in (RoomTheme.THEMES).
var room_theme := "study"
## "auto" (by today's date) or "spring", "summer", "autumn", "winter".
var season := "auto"
## Room sounds: "normal", "low" or "off".
var ambience := "normal"
## Treehouse bookcases upstairs: spot name -> the category shown there
## (-1 or missing: empty).
var upstairs_shelves := {}

# Covers
## Per-volume covers from MangaDex for series you track in Suwayomi.
var volume_covers := true
## How spines look: "edge_wrap" (the cover's edge wrapping round, style A) or
## "blurred_art" (a blurred slice of the cover with rules, style D).
var spine_style := "edge_wrap"

# Bookstores
## Show sources marked adult (NSFW) in the travel hub.
var show_nsfw := false
## Source languages hidden from the Bookstores board (Suwayomi codes: "en", "pt-BR", "all"...).
var hidden_langs: Array = []
## How the bookstores look: "auto" (each its own) or one look for all (StoreLook.LOOKS).
var store_look := "auto"


func _ready() -> void:
	load_settings()


func profile() -> Dictionary:
	if active_profile >= 0 and active_profile < profiles.size():
		return profiles[active_profile]
	return {}


func server_url() -> String:
	return normalize_url(str(profile().get("url", "")))


func username() -> String:
	return str(profile().get("username", ""))


func password() -> String:
	return str(profile().get("password", ""))


## Add or update a profile for this URL and make it active.
func use_server(url: String, user: String = "", pass_word: String = "") -> void:
	var clean := normalize_url(url)
	var idx := -1
	for i in profiles.size():
		if normalize_url(str(profiles[i].get("url", ""))) == clean:
			idx = i
	var entry := {"name": clean.replace("http://", "").replace("https://", ""), "url": clean, "username": user, "password": pass_word}
	if idx < 0:
		profiles.append(entry)
		idx = profiles.size() - 1
	else:
		profiles[idx] = entry
	active_profile = idx
	save_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	var p: Variant = cfg.get_value("server", "profiles", [])
	profiles = p if typeof(p) == TYPE_ARRAY else []
	active_profile = int(cfg.get_value("server", "active", -1))
	right_to_left = bool(cfg.get_value("reader", "right_to_left", true))
	two_page_spread = bool(cfg.get_value("reader", "two_page_spread", true))
	reading_scale = float(cfg.get_value("reader", "scale", 2.4))
	page_brightness = float(cfg.get_value("reader", "brightness", 1.0))
	smooth_movement = bool(cfg.get_value("comfort", "smooth_movement", true))
	snap_turn = bool(cfg.get_value("comfort", "snap_turn", true))
	lighting = str(cfg.get_value("comfort", "lighting", "evening"))
	room_theme = str(cfg.get_value("room", "theme", "study"))
	season = str(cfg.get_value("room", "season", "auto"))
	ambience = str(cfg.get_value("room", "ambience", "normal"))
	var up: Variant = cfg.get_value("room", "upstairs", {})
	upstairs_shelves = up if up is Dictionary else {}
	volume_covers = bool(cfg.get_value("covers", "volume_covers", true))
	spine_style = str(cfg.get_value("covers", "spine_style", "edge_wrap"))
	show_nsfw = bool(cfg.get_value("stores", "show_nsfw", false))
	var hl: Variant = cfg.get_value("stores", "hidden_langs", [])
	hidden_langs = (hl as Array).duplicate() if hl is Array else []
	store_look = str(cfg.get_value("stores", "look", "auto"))
	if spine_style not in SPINE_STYLES:
		spine_style = "edge_wrap"


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("server", "profiles", profiles)
	cfg.set_value("server", "active", active_profile)
	cfg.set_value("reader", "right_to_left", right_to_left)
	cfg.set_value("reader", "two_page_spread", two_page_spread)
	cfg.set_value("reader", "scale", reading_scale)
	cfg.set_value("reader", "brightness", page_brightness)
	cfg.set_value("comfort", "smooth_movement", smooth_movement)
	cfg.set_value("comfort", "snap_turn", snap_turn)
	cfg.set_value("comfort", "lighting", lighting)
	cfg.set_value("room", "theme", room_theme)
	cfg.set_value("room", "season", season)
	cfg.set_value("room", "upstairs", upstairs_shelves)
	cfg.set_value("room", "ambience", ambience)
	cfg.set_value("covers", "volume_covers", volume_covers)
	cfg.set_value("covers", "spine_style", spine_style)
	cfg.set_value("stores", "show_nsfw", show_nsfw)
	cfg.set_value("stores", "hidden_langs", hidden_langs)
	cfg.set_value("stores", "look", store_look)
	cfg.save(PATH)
	changed.emit()


## The season outside the library's windows now.
func season_now() -> String:
	if season in Outdoors.SEASONS:
		return season
	return Outdoors.season_for_month(int(Time.get_date_dict_from_system().month))


## "192.168.1.50" -> "http://192.168.1.50:4567"; keeps an explicit scheme/port.
static func normalize_url(raw: String) -> String:
	var url := raw.strip_edges()
	if url.is_empty():
		return ""
	var typed_scheme := url.begins_with("http://") or url.begins_with("https://")
	if not typed_scheme:
		url = "http://" + url
	while url.ends_with("/"):
		url = url.left(url.length() - 1)
	# A bare address ("192.168.1.5") means Suwayomi's own port; an address
	# typed with its scheme is taken as-is (it may sit behind a proxy).
	var host_part := url.substr(url.find("://") + 3)
	if not typed_scheme and host_part.find(":") < 0 and host_part.find("/") < 0:
		url += ":4567"
	return url
