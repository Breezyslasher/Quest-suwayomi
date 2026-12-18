class_name Diag
## Timestamped progress lines for diagnosing on the headset. On Quest they
## show up in `adb logcat` under the "godot" tag, prefixed "[QS]".

## What happened this frame (see `mark`), reported if the frame froze.
static var _marks: PackedStringArray = []


static func log(msg: String) -> void:
	print("[QS] +%.2fs %s" % [Time.get_ticks_msec() / 1000.0, msg])


## Note something that happened this frame; a frozen frame's log lists them.
static func mark(what: String) -> void:
	if _marks.size() < 40:
		_marks.append(what)


## Note how long something took, since `start_us` (Time.get_ticks_usec()).
static func took(what: String, start_us: int) -> void:
	var ms := (Time.get_ticks_usec() - start_us) / 1000.0
	if ms >= 4.0:
		mark("%s %.0f ms" % [what, ms])


## This frame's notes, cleared.
static func take_marks() -> String:
	var s := ", ".join(_marks)
	_marks.clear()
	return s
