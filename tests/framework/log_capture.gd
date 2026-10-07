extends RefCounted
## Test helper: points DebugLog at a throwaway dir so a suite can assert the session-log lines an
## action writes (.claude/docs/SESSION_LOG.md "Toolbar coverage"). `start()` in the test (or
## before_test), `stop()` in after_test -- it restores the live log dir and deletes the capture.
## Preload it: `const LogCapture := preload("res://tests/framework/log_capture.gd")`.

const DIR := "user://log_capture_test"


static func start(verbose: bool = false) -> void:
	_clear()
	DebugLog.use_log_dir_for_test(DIR)
	DebugLog.set_enabled(true)
	DebugLog.set_verbose(verbose)


## Everything logged since `start()`.
static func text() -> String:
	var path := DebugLog.session_path()
	return FileAccess.get_file_as_string(path) if not path.is_empty() else ""


## The captured lines starting with `tag` (e.g. "[outline]"), in order.
static func lines(tag: String) -> PackedStringArray:
	var out := PackedStringArray()
	for line in text().split("\n", false):
		if line.begins_with(tag):
			out.append(line)
	return out


static func stop() -> void:
	DebugLog.set_enabled(false)
	DebugLog.set_verbose(false)
	DebugLog.use_log_dir_for_test(DebugLog.DEFAULT_LOG_DIR)
	_clear()


static func _clear() -> void:
	var d := DirAccess.open(DIR)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
