class_name VRKeyboard
extends Node3D
## A point-and-click keyboard. Emits typed(text) for characters and
## backspace() / enter() for the special keys.

signal typed(text: String)
signal backspace
signal enter

const KEY := 0.052
const GAP := 0.006

const LETTERS := [
	"1234567890",
	"qwertyuiop",
	"asdfghjkl:",
	"zxcvbnm./-",
]
const SYMBOLS := [
	"1234567890",
	"!@#$%^&*()",
	"_+=[]{};'~",
	"<>,?|\\`\"/-",
]

var _shift := false
var _symbols := false
var _char_keys: Array = []
var _shift_key: UIButton
var _sym_key: UIButton


func _ready() -> void:
	var rows := LETTERS
	for r in rows.size():
		var row: String = rows[r]
		var width := row.length() * (KEY + GAP)
		for i in row.length():
			var x := -width / 2.0 + (i + 0.5) * (KEY + GAP)
			var y := -r * (KEY + GAP)
			var b := UIButton.make(self, row[i], Vector2(KEY, KEY), Vector3(x, y, 0))
			b.pressed.connect(_on_char.bind(b))
			_char_keys.append({"button": b, "row": r, "col": i})
	var bottom := -rows.size() * (KEY + GAP)
	_shift_key = UIButton.make(self, "Shift", Vector2(KEY * 1.8, KEY), Vector3(-0.235, bottom, 0), Color(0.28, 0.3, 0.38))
	_shift_key.pressed.connect(_on_shift)
	_sym_key = UIButton.make(self, "#+=", Vector2(KEY * 1.6, KEY), Vector3(-0.13, bottom, 0), Color(0.28, 0.3, 0.38))
	_sym_key.pressed.connect(_on_symbols)
	var space := UIButton.make(self, "space", Vector2(KEY * 3.2, KEY), Vector3(0.025, bottom, 0), Color(0.28, 0.3, 0.38))
	space.pressed.connect(func() -> void: typed.emit(" "))
	var back := UIButton.make(self, "Delete", Vector2(KEY * 1.8, KEY), Vector3(0.185, bottom, 0), Color(0.45, 0.25, 0.25))
	back.pressed.connect(func() -> void: backspace.emit())
	var ok := UIButton.make(self, "Enter", Vector2(KEY * 1.4, KEY), Vector3(0.275, bottom, 0), Color(0.2, 0.45, 0.3))
	ok.pressed.connect(func() -> void: enter.emit())


func _on_char(b: UIButton) -> void:
	typed.emit(b.text)
	if _shift and not _symbols:
		_shift = false
		_relabel()


func _on_shift() -> void:
	_shift = not _shift
	_relabel()


func _on_symbols() -> void:
	_symbols = not _symbols
	_shift = false
	_relabel()


func _relabel() -> void:
	var rows := SYMBOLS if _symbols else LETTERS
	for k in _char_keys:
		var ch: String = rows[k.row][k.col]
		k.button.text = ch.to_upper() if _shift and not _symbols else ch
	_shift_key.toggled = _shift
	_sym_key.toggled = _symbols
