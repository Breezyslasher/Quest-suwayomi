class_name SetupPanel
extends Node3D
## Server connection screen: address, optional login, "find my server" scan,
## saved profiles. Emits connected() once Suwayomi answers.

signal connected
signal closed

const W := 0.78
const H := 0.86

var _fields := {}  # name -> {"button": UIButton, "value": String}
var _active_field := "url"
var _status: Label3D
var _profile_button: UIButton
var _scan_button: UIButton
var _connect_button: UIButton
var _busy := false


func _ready() -> void:
	var board := Mats.box(self, Vector3(W, H, 0.02), Vector3(0, -H / 2.0 + 0.06, -0.012), Mats.lit(Color(0.09, 0.1, 0.14), 0.6))
	board.name = "Board"
	Mats.box(self, Vector3(W, 0.006, 0.022), Vector3(0, 0.06, -0.01), Mats.glow(Color(0.95, 0.6, 0.25), 1.5))
	var title := Mats.label(self, "Connect to Suwayomi", 0.0009, Color(0.98, 0.92, 0.8), Vector3(0, 0.025, 0), 48)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status = Mats.label(self, "", 0.0005, Color(0.75, 0.8, 0.9), Vector3(0, -0.02, 0), 40)
	_status.width = W / 0.0005 * 0.9
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var p := Settings.profile()
	_add_field("url", "Server", str(p.get("url", "")), -0.085)
	_add_field("username", "Username", str(p.get("username", "")), -0.15)
	_add_field("password", "Password", str(p.get("password", "")), -0.215)

	_scan_button = UIButton.make(self, "Find my server", Vector2(0.23, 0.055), Vector3(-0.25, -0.29, 0), Color(0.25, 0.3, 0.45))
	_scan_button.pressed.connect(_scan)
	_connect_button = UIButton.make(self, "Connect", Vector2(0.2, 0.055), Vector3(0.0, -0.29, 0), Color(0.2, 0.45, 0.3))
	_connect_button.pressed.connect(_connect)
	var close := UIButton.make(self, "Close", Vector2(0.14, 0.055), Vector3(0.24, -0.29, 0), Color(0.35, 0.25, 0.25))
	close.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	_profile_button = UIButton.make(self, "", Vector2(0.7, 0.04), Vector3(0, -0.345, 0), Color(0.16, 0.17, 0.22))
	_profile_button.pressed.connect(_next_profile)
	_refresh_profile_button()

	var kb := VRKeyboard.new()
	kb.position = Vector3(0, -0.41, 0.0)
	add_child(kb)
	kb.typed.connect(_on_typed)
	kb.backspace.connect(_on_backspace)
	kb.enter.connect(_on_enter)

	_select_field("url")
	if Settings.profiles.is_empty():
		set_status("Point at a button and pull the trigger. Try \"Find my server\", or type its address, like 192.168.1.50")
	else:
		set_status("Connect to a saved server, or change the address.")


func _add_field(key: String, caption: String, value: String, y: float) -> void:
	var cap := Mats.label(self, caption, 0.00045, Color(0.7, 0.72, 0.8), Vector3(-W / 2.0 + 0.09, y, 0.0), 40)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var b := UIButton.make(self, "", Vector2(0.56, 0.05), Vector3(0.09, y, 0), Color(0.15, 0.16, 0.2))
	b.pressed.connect(_select_field.bind(key))
	_fields[key] = {"button": b, "value": value}
	_show_field(key)


func _show_field(key: String) -> void:
	var f: Dictionary = _fields[key]
	var v: String = f.value
	var shown := v
	if key == "password":
		shown = "•".repeat(v.length())
	if v.is_empty():
		shown = "(optional)" if key != "url" else "address"
	if key == _active_field:
		shown += " |"
	f.button.text = shown


func _select_field(key: String) -> void:
	_active_field = key
	for k in _fields:
		_fields[k].button.toggled = k == key
		_show_field(k)


func _on_typed(t: String) -> void:
	_fields[_active_field].value += t
	_show_field(_active_field)


func _on_backspace() -> void:
	var v: String = _fields[_active_field].value
	_fields[_active_field].value = v.left(max(0, v.length() - 1))
	_show_field(_active_field)


func _on_enter() -> void:
	if _active_field == "url":
		_select_field("username")
	elif _active_field == "username":
		_select_field("password")
	else:
		_connect()


func set_status(text: String) -> void:
	_status.text = text


func _refresh_profile_button() -> void:
	_profile_button.visible = Settings.profiles.size() > 1
	if Settings.active_profile >= 0 and Settings.active_profile < Settings.profiles.size():
		_profile_button.text = "Saved servers: %s  (press to switch)" % Settings.profiles[Settings.active_profile].name


func _next_profile() -> void:
	if Settings.profiles.is_empty():
		return
	var i := (Settings.active_profile + 1) % Settings.profiles.size()
	var p: Dictionary = Settings.profiles[i]
	_fields.url.value = str(p.get("url", ""))
	_fields.username.value = str(p.get("username", ""))
	_fields.password.value = str(p.get("password", ""))
	Settings.active_profile = i
	for k in _fields:
		_show_field(k)
	_refresh_profile_button()


func _scan() -> void:
	if _busy:
		return
	_busy = true
	_scan_button.disabled = true
	set_status("Looking for Suwayomi on your network...")
	var found := await Api.scan_network(func(done: int, total: int) -> void:
		set_status("Looking for Suwayomi on your network... %d%%" % int(100.0 * done / max(1, total))))
	_busy = false
	_scan_button.disabled = false
	if found.is_empty():
		set_status("No Suwayomi found on port 4567. Type its address instead (shown in Suwayomi's settings, or your server's IP).")
		return
	_fields.url.value = str(found[0]).replace("http://", "")
	_select_field("url")
	set_status("Found Suwayomi at %s. Press Connect." % found[0])


func _connect() -> void:
	if _busy:
		return
	var url := Settings.normalize_url(_fields.url.value)
	if url.is_empty():
		set_status("Type your server's address first.")
		_select_field("url")
		return
	_busy = true
	_connect_button.disabled = true
	set_status("Connecting to %s..." % url)
	var prev_profiles := Settings.profiles.duplicate(true)
	var prev_active := Settings.active_profile
	Settings.use_server(url, str(_fields.username.value).strip_edges(), str(_fields.password.value))
	var about := await Api.probe(url, 6.0)
	if about.is_empty():
		# Tell a wrong address apart from a wrong login.
		var res := await Api.graphql(Api.ABOUT_QUERY, {}, 6.0, url)
		set_status("Couldn't connect: %s." % (res.error if not res.error.is_empty() else "no answer"))
		Settings.profiles = prev_profiles
		Settings.active_profile = prev_active
		Settings.save_settings()
		_busy = false
		_connect_button.disabled = false
		return
	# Sign in the way this server wants (no login, UI login, simple login
	# or basic auth).
	set_status("Found %s. Signing in..." % about)
	var err := await Api.sign_in(true)
	if not err.is_empty():
		set_status("Couldn't sign in: %s." % err)
		Settings.profiles = prev_profiles
		Settings.active_profile = prev_active
		Settings.save_settings()
		_busy = false
		_connect_button.disabled = false
		return
	set_status("Connected to %s. Stocking your shelves..." % about)
	_busy = false
	_connect_button.disabled = false
	_refresh_profile_button()
	connected.emit()
