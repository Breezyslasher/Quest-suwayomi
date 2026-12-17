class_name Diag
## Timestamped progress lines for diagnosing on the headset. On Quest they
## show up in `adb logcat` under the "godot" tag, prefixed "[QS]".

static func log(msg: String) -> void:
	print("[QS] +%.2fs %s" % [Time.get_ticks_msec() / 1000.0, msg])
