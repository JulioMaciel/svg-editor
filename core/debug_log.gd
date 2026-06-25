class_name DebugLog
## Auto-logging for fast AI-agent debugging. Writes a flat, immediately-flushed text file so
## headless and interactive sessions can be inspected after the fact. Every line is tagged
## `[area] message` (e.g. `[tool] select`, `[export] wrote <path>`). Enabling truncates the
## file and writes a fresh session header; flushing per line means the log survives a crash.

const PATH := "C:/Users/User/Documents/Godot/svg-editor/_editor_debug.log"

static var _file: FileAccess
static var _enabled: bool = true

## Enable/disable logging (driven by the `debug/log_enabled` setting). Enabling
## truncates the log and writes a fresh session header.
static func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if enabled:
		_file = FileAccess.open(PATH, FileAccess.WRITE)
		line("[reset] %s" % Time.get_datetime_string_from_system())

static func line(text: String) -> void:
	if not _enabled:
		return
	if _file == null:
		_file = FileAccess.open(PATH, FileAccess.WRITE)
	if _file != null:
		_file.store_line(text)
		_file.flush()
