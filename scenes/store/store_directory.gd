class_name StoreDirectory
extends Node3D
## The travel hub: a board listing the bookstores (your Suwayomi sources).
## Pick one and you're taken there. Adult (NSFW) stores stay hidden unless
## you show them here, and the Languages page hides the languages you don't
## read (many sources come in a dozen languages or more).

signal store_chosen(source: Dictionary)
signal home_pressed
signal closed

const W := 0.78
const H := 0.62
const COLS := 2
const ROWS := 6
const PER_PAGE := COLS * ROWS

## Fetches the stores: () -> {"sources", "error"}. Tests swap in their own.
var fetch_sources: Callable = Api.fetch_sources

var sources: Array = []
var page := 0
var _status: Label3D
var _buttons: Array[UIButton] = []
var _prev: UIButton
var _next: UIButton
var _nsfw: UIButton
var _home: UIButton
var _langs: UIButton
var _look: UIButton
var _show_all: UIButton
var _hide_all: UIButton
## Showing the Languages page instead of the stores.
var lang_mode := false
var _store_page := 0
var _loading := false


func _ready() -> void:
	Mats.box(self, Vector3(W, H, 0.02), Vector3(0, -H / 2.0 + 0.06, -0.012), Mats.lit(Color(0.09, 0.1, 0.14), 0.6))
	Mats.box(self, Vector3(W, 0.006, 0.022), Vector3(0, 0.06, -0.01), Mats.glow(Color(0.35, 0.75, 0.6), 1.5))
	var title := Mats.label(self, "Bookstores", 0.0009, Color(0.92, 0.98, 0.9), Vector3(0, 0.025, 0), 48)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_langs = UIButton.make(self, "Languages", Vector2(0.14, 0.045), Vector3(0.3, 0.025, 0), Color(0.22, 0.26, 0.4))
	_langs.pressed.connect(func() -> void: set_lang_mode(not lang_mode))
	# How the stores look: each its own, or one look for all.
	_look = UIButton.make(self, "", Vector2(0.2, 0.045), Vector3(-0.27, 0.025, 0), Color(0.3, 0.26, 0.4))
	_look.pressed.connect(func() -> void:
		var all := ["auto"] + StoreLook.LOOKS
		Settings.store_look = all[(all.find(Settings.store_look) + 1) % all.size()]
		Settings.save_settings()
		_show_page())
	_status = Mats.label(self, "", 0.0005, Color(0.75, 0.8, 0.9), Vector3(0, -0.02, 0), 40)
	_status.width = W / 0.0005 * 0.9
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bw := Vector2(W * 0.46, 0.05)
	for i in PER_PAGE:
		var col := i % COLS
		var row := i / COLS
		var b := UIButton.make(self, "", bw, Vector3((col - 0.5) * W * 0.49, -0.075 - row * 0.062, 0), Color(0.18, 0.3, 0.28))
		b.pressed.connect(_choose.bind(i))
		_buttons.append(b)
	var y := -0.075 - ROWS * 0.062 - 0.01
	var small := Vector2(0.14, 0.045)
	_prev = UIButton.make(self, "< Prev", small, Vector3(-0.3, y, 0))
	_prev.pressed.connect(func() -> void: _turn(-1))
	_next = UIButton.make(self, "Next >", small, Vector3(-0.15, y, 0))
	_next.pressed.connect(func() -> void: _turn(1))
	_nsfw = UIButton.make(self, "", Vector2(0.17, 0.045), Vector3(0.025, y, 0), Color(0.3, 0.22, 0.3))
	_nsfw.pressed.connect(func() -> void:
		Settings.show_nsfw = not Settings.show_nsfw
		Settings.save_settings()
		page = 0
		_show_page())
	_home = UIButton.make(self, "My library", Vector2(0.14, 0.045), Vector3(0.195, y, 0), Color(0.42, 0.3, 0.22))
	_home.pressed.connect(func() -> void: home_pressed.emit())
	# On the Languages page these two take the Adult and My library places.
	_show_all = UIButton.make(self, "Show all", Vector2(0.17, 0.045), Vector3(0.025, y, 0), Color(0.18, 0.3, 0.28))
	_show_all.pressed.connect(func() -> void:
		Settings.hidden_langs.clear()
		Settings.save_settings()
		_show_page())
	_hide_all = UIButton.make(self, "Hide all", Vector2(0.14, 0.045), Vector3(0.195, y, 0), Color(0.35, 0.25, 0.25))
	_hide_all.pressed.connect(func() -> void:
		for l: Dictionary in languages():
			if not Settings.hidden_langs.has(str(l.code)):
				Settings.hidden_langs.append(str(l.code))
		Settings.save_settings()
		_show_page())
	var close := UIButton.make(self, "Close", Vector2(0.09, 0.045), Vector3(0.325, y, 0), Color(0.35, 0.25, 0.25))
	close.pressed.connect(func() -> void:
		visible = false
		set_lang_mode(false)
		closed.emit())
	_show_page()


## Ask the server for its stores (each time the board opens, so newly
## installed extensions show up).
func refresh() -> void:
	if _loading:
		return
	_loading = true
	_status.text = "Looking up your stores..."
	var res: Dictionary = await fetch_sources.call()
	_loading = false
	if not res.error.is_empty():
		_status.text = "Couldn't list the stores: %s" % res.error
		sources = []
	else:
		# Suwayomi's "Local source" (id 0) is your own files, not a store.
		sources = (res.sources as Array).filter(func(s: Dictionary) -> bool: return str(s.id) != "0")
		page = clampi(page, 0, maxi(0, (visible_sources().size() - 1) / PER_PAGE))
	_show_page()


## The stores on show: adult ones only when you've asked for them, and
## none in a language you've hidden.
func visible_sources() -> Array:
	return _adult_ok().filter(func(s: Dictionary) -> bool: return not Settings.hidden_langs.has(str(s.lang)))


func _adult_ok() -> Array:
	if Settings.show_nsfw:
		return sources
	return sources.filter(func(s: Dictionary) -> bool: return not bool(s.get("nsfw", false)))


## The languages your stores come in: [{code, count}], most stores first.
func languages() -> Array:
	var counts := {}
	for s: Dictionary in _adult_ok():
		var code := str(s.lang)
		counts[code] = int(counts.get(code, 0)) + 1
	var out: Array = []
	for code: String in counts:
		out.append({"code": code, "count": counts[code]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.count > b.count if a.count != b.count else lang_name(a.code) < lang_name(b.code))
	return out


## A language's name from its Suwayomi code ("pt-BR" -> "Portuguese, Brazil").
static func lang_name(code: String) -> String:
	match code:
		"all", "multi":
			return "Multi-language"
		"es-419":
			return "Spanish, Latin America"
		"zh-Hans":
			return "Chinese (Simplified)"
		"zh-Hant":
			return "Chinese (Traditional)"
	var n := TranslationServer.get_locale_name(code.replace("-", "_"))
	return code.to_upper() if n.is_empty() or n == code else n


## Switch between the stores and the Languages page.
func set_lang_mode(on: bool) -> void:
	if on == lang_mode:
		return
	lang_mode = on
	if on:
		_store_page = page
		page = 0
	else:
		page = clampi(_store_page, 0, maxi(0, (visible_sources().size() - 1) / PER_PAGE))
	_show_page()


func _toggle_lang(code: String) -> void:
	if Settings.hidden_langs.has(code):
		Settings.hidden_langs.erase(code)
	else:
		Settings.hidden_langs.append(code)
	Settings.save_settings()
	_show_page()


func _turn(by: int) -> void:
	var count := languages().size() if lang_mode else visible_sources().size()
	var pages := maxi(1, ceili(count / float(PER_PAGE)))
	page = posmod(page + by, pages)
	_show_page()


func _show_page() -> void:
	_langs.text = "Done" if lang_mode else "Languages"
	_look.text = "Look: %s" % StoreLook.NAMES.get(Settings.store_look, "Each its own")
	_look.visible = not lang_mode
	_nsfw.visible = not lang_mode
	_home.visible = not lang_mode
	_show_all.visible = lang_mode
	_hide_all.visible = lang_mode
	if lang_mode:
		_show_lang_page()
		return
	var list := visible_sources()
	var pages := maxi(1, ceili(list.size() / float(PER_PAGE)))
	for i in PER_PAGE:
		var idx := page * PER_PAGE + i
		var b := _buttons[i]
		b.visible = idx < list.size()
		if b.visible:
			var s: Dictionary = list[idx]
			b.toggled = false
			b.text = str(s.name) if str(s.lang).is_empty() or str(s.name).contains("(") else "%s (%s)" % [s.name, str(s.lang).to_upper()]
	_prev.visible = pages > 1
	_next.visible = pages > 1
	_nsfw.text = "Adult: shown" if Settings.show_nsfw else "Adult: hidden"
	if _loading:
		return
	var adult := _adult_ok()
	var hidden := sources.size() - adult.size()
	var other_langs := adult.size() - list.size()
	if sources.is_empty() and _status.text.begins_with("Couldn't"):
		return
	if list.is_empty():
		if sources.is_empty():
			_status.text = "No stores yet. Install extensions in Suwayomi to open some."
		elif adult.is_empty():
			_status.text = "Only adult stores here: show them with the button below."
		else:
			_status.text = "Every store's language is hidden: pick some under Languages."
	else:
		var notes: Array[String] = []
		if hidden > 0:
			notes.append("%d adult" % hidden)
		if other_langs > 0:
			notes.append("%d in other languages" % other_langs)
		_status.text = "Pick a store to visit.%s%s" % [
			"  Page %d of %d." % [page + 1, pages] if pages > 1 else "",
			"  (Hidden: %s.)" % ", ".join(notes) if not notes.is_empty() else ""]


## The Languages page: a button per language, lit when its stores are shown.
func _show_lang_page() -> void:
	var langs := languages()
	var pages := maxi(1, ceili(langs.size() / float(PER_PAGE)))
	page = clampi(page, 0, pages - 1)
	for i in PER_PAGE:
		var idx := page * PER_PAGE + i
		var b := _buttons[i]
		b.visible = idx < langs.size()
		if b.visible:
			var l: Dictionary = langs[idx]
			var shown := not Settings.hidden_langs.has(str(l.code))
			b.text = "%s · %d" % [lang_name(l.code), l.count] if shown else "%s · hidden" % lang_name(l.code)
			b.toggled = shown
	_prev.visible = pages > 1
	_next.visible = pages > 1
	if _loading:
		return
	_status.text = "Tap a language to show or hide its stores.%s" % (
		"  Page %d of %d." % [page + 1, pages] if pages > 1 else "")


func _choose(i: int) -> void:
	if lang_mode:
		var langs := languages()
		var li := page * PER_PAGE + i
		if li < langs.size():
			_toggle_lang(str(langs[li].code))
		return
	var list := visible_sources()
	var idx := page * PER_PAGE + i
	if idx < list.size():
		visible = false
		store_chosen.emit(list[idx])
