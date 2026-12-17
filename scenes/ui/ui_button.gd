class_name UIButton
extends Node3D
## A pressable 3D button: point a hand's ray at it and pull the trigger.
## Physical, so it renders crisply in the headset (no 2D viewport).

signal pressed

const UI_LAYER := 4

var text := "":
	set(v):
		text = v
		if _label != null:
			_label.text = v
			_fit_label()
var size := Vector2(0.12, 0.06)
var color := Color(0.2, 0.22, 0.3)
var text_color := Color(0.95, 0.93, 0.88)
var toggled := false:
	set(v):
		toggled = v
		_refresh()
var disabled := false:
	set(v):
		disabled = v
		_refresh()

var _mesh: MeshInstance3D
var _label: Label3D
var _mat: StandardMaterial3D
var _hovered := false
var _press_tween: Tween


static func make(parent: Node3D, label_text: String, button_size: Vector2, pos: Vector3, base_color: Color = Color(0.2, 0.22, 0.3)) -> UIButton:
	var b := UIButton.new()
	b.text = label_text
	b.size = button_size
	b.color = base_color
	b.position = pos
	parent.add_child(b)
	return b


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mesh = Mats.box(self, Vector3(size.x, size.y, 0.012), Vector3(0, 0, 0.006), _mat)
	var body := Mats.collider(self, Vector3(size.x, size.y, 0.02), Vector3(0, 0, 0.01), UI_LAYER)
	body.set_meta("ui_button", self)
	_label = Mats.label(self, text, 0.0006, text_color, Vector3(0, 0, 0.0125), 40)
	_label.width = size.x / 0.0006 * 0.92
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fit_label()
	_refresh()


func _fit_label() -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _label.font_size).x
	var max_w := size.x * 0.88
	var max_h := size.y * 0.55
	var px := minf(max_w / maxf(1.0, w), max_h / float(_label.font_size))
	_label.pixel_size = clampf(px, 0.0002, 0.0012)
	_label.width = size.x / _label.pixel_size * 0.92


func set_hovered(on: bool) -> void:
	if _hovered == on:
		return
	_hovered = on
	_refresh()


func press() -> void:
	if disabled:
		return
	if _press_tween != null:
		_press_tween.kill()
	_mesh.scale = Vector3(1, 1, 0.4)
	_press_tween = create_tween()
	_press_tween.tween_property(_mesh, "scale", Vector3.ONE, 0.15)
	pressed.emit()


func _refresh() -> void:
	if _mat == null:
		return
	var c := color
	if toggled:
		c = Color(0.85, 0.55, 0.2)
	if _hovered and not disabled:
		c = c.lightened(0.25)
	if disabled:
		c = c.darkened(0.4)
	_mat.albedo_color = c
	if _label != null:
		_label.modulate = text_color.darkened(0.5) if disabled else text_color
