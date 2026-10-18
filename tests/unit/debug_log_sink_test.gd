extends "res://tests/framework/test_case.gd"
## DebugLogSink: engine errors / warnings / printerr become `[err]` / `[warn]` session-log lines, deduped per file:line.

const LogCapture := preload("res://tests/framework/log_capture.gd")

var _sink: DebugLogSink


func before_test() -> void:
	LogCapture.start()
	_sink = DebugLogSink.new()


func after_test() -> void:
	LogCapture.stop()


func _error(rationale: String, line: int = 12, type: int = Logger.ERROR_TYPE_SCRIPT) -> void:
	_sink._log_error("_foo", "res://features/x.gd", line, "code", rationale, false, type, [] as Array[ScriptBacktrace])


func test_a_script_error_is_logged_with_its_location() -> void:
	_error("Invalid access")
	assert_eq(LogCapture.lines("[err]"), PackedStringArray(["[err] Invalid access @features/x.gd:12 _foo"]))


func test_a_warning_is_tagged_warn() -> void:
	_error("careful", 3, Logger.ERROR_TYPE_WARNING)
	assert_eq(LogCapture.lines("[warn]").size(), 1)
	assert_eq(LogCapture.lines("[err]").size(), 0)


func test_the_code_stands_in_for_an_empty_rationale() -> void:
	_error("")
	assert_contains(LogCapture.text(), "[err] code @features/x.gd:12")


func test_repeats_at_one_location_are_capped_then_suppressed() -> void:
	for i in DebugLogSink.MAX_REPEATS + 5:
		_error("again")
	assert_eq(LogCapture.lines("[err] again").size(), DebugLogSink.MAX_REPEATS)
	assert_eq(LogCapture.lines("[err] @features/x.gd:12 further repeats suppressed").size(), 1)
	_error("elsewhere", 99)  # another location is still reported
	assert_eq(LogCapture.lines("[err] elsewhere").size(), 1)


func test_only_stderr_messages_are_logged() -> void:
	_sink._log_message("plain print", false)
	_sink._log_message("printerr text\n", true)
	assert_eq(LogCapture.lines("[err]"), PackedStringArray(["[err] printerr text"]))
