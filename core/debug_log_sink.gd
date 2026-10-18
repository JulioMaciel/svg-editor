class_name DebugLogSink
extends Logger
## Routes the engine's own errors into the session log (.claude/docs/SESSION_LOG.md "Engine errors"): a script runtime
## error, `push_error`, `push_warning` and `printerr` become `[err]` / `[warn]` lines next to the action that caused
## them -- the release EXE has no console, so they were invisible to an agent otherwise. Installed by the shell
## (`OS.add_logger`), removed on its exit. Called from any thread; the mutex serialises it and the `_busy` guard stops an
## error raised WHILE logging from recursing.

const MAX_REPEATS := 3  ## per file:line, then one "suppressed" line and silence

var _mutex := Mutex.new()
var _busy := false
var _seen: Dictionary[String, int] = {}


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	_mutex.lock()
	if not _busy:
		_busy = true
		var tag := "[warn]" if error_type == ERROR_TYPE_WARNING else "[err]"
		var where := "%s:%d" % [file.trim_prefix("res://"), line]
		var n: int = _seen.get(where, 0) + 1
		_seen[where] = n
		if n <= MAX_REPEATS:
			DebugLog.line("%s %s @%s %s" % [tag, rationale if not rationale.is_empty() else code, where, function])
			for bt: ScriptBacktrace in script_backtraces:
				for row in bt.format().split("\n", false):
					DebugLog.verbose_line("  " + row)
		elif n == MAX_REPEATS + 1:
			DebugLog.line("%s @%s further repeats suppressed" % [tag, where])
		_busy = false
	_mutex.unlock()


## Only stderr output (`printerr`, engine error text): plain `print` is not an error.
func _log_message(message: String, error: bool) -> void:
	if not error:
		return
	_mutex.lock()
	if not _busy:
		_busy = true
		DebugLog.line("[err] " + message.strip_edges())
		_busy = false
	_mutex.unlock()
