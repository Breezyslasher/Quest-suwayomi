class_name HandInput
extends RefCounted
## One hand's buttons and pose, the same whether it's a Quest controller or
## the desktop stand-in (mouse + keys). The interaction code only sees this.
##
## Desktop mapping: left mouse = trigger, right mouse (hold) = grip,
## F = A/X, R = B/Y, Q/E = stick left/right, mouse wheel = stick up/down,
## Tab = menu.

var side := "right"
var controller: XRController3D
## Where the pointer ray starts and points (-Z).
var aim: Node3D
## Where a held book attaches.
var hold: Node3D
var desktop := false

var _prev := {}
var _now := {}
var _wheel := 0.0


func update() -> void:
	_prev = _now
	_now = {
		"trigger": trigger_value() > 0.6 if not _prev.get("trigger", false) else trigger_value() > 0.35,
		"grip": grip_value() > 0.6 if not _prev.get("grip", false) else grip_value() > 0.35,
		"a": _button("ax_button", KEY_F),
		"b": _button("by_button", KEY_R),
		"menu": _button("menu_button", KEY_TAB),
	}


func pressed(name: String) -> bool:
	return _now.get(name, false) and not _prev.get(name, false)


func released(name: String) -> bool:
	return _prev.get(name, false) and not _now.get(name, false)


func held(name: String) -> bool:
	return _now.get(name, false)


func trigger_value() -> float:
	if desktop:
		return 1.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else 0.0
	return controller.get_float("trigger") if controller != null else 0.0


func grip_value() -> float:
	if desktop:
		return 1.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else 0.0
	return controller.get_float("grip") if controller != null else 0.0


func stick() -> Vector2:
	if desktop:
		var v := Vector2.ZERO
		if Input.is_physical_key_pressed(KEY_Q):
			v.x -= 1.0
		if Input.is_physical_key_pressed(KEY_E):
			v.x += 1.0
		v.y = _wheel
		_wheel = 0.0
		return v
	return controller.get_vector2("primary") if controller != null else Vector2.ZERO


## Desktop mouse wheel feeds the stick's Y axis.
func wheel(amount: float) -> void:
	_wheel += amount


func _button(action: String, key: Key) -> bool:
	if desktop:
		return Input.is_physical_key_pressed(key)
	return controller != null and controller.is_button_pressed(action)


func pulse(strength: float = 0.3, duration: float = 0.04) -> void:
	if controller != null:
		controller.trigger_haptic_pulse("haptic", 0.0, strength, duration, 0.0)


func ray_origin() -> Vector3:
	return aim.global_position


func ray_direction() -> Vector3:
	return -aim.global_basis.z
