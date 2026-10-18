class_name DebugLogSink
extends Logger
## Routes the engine's own errors into the session log (.claude/docs/SESSION_LOG.md "Engine errors"): a script runtime
## error, `push_error`, `push_warning` and `printerr` become `[err]` / `[warn]` lines next to the action that caused
## them -- the release EXE has no console, so they were invisible to an agent otherwise. Installed by the shell
## (`OS.add_logger`), removed on its exit. Called from any thread; a per-thread guard stops an
## error raised WHILE logging from recursing.

const MAX_REPEATS := 3  ## per file:line, then one "suppressed" line and silence

var _mutex := Mutex.new()  ## guards `_busy_threads` / `_seen` ONLY -- never held while calling DebugLog (see `_claim`)
var _busy_threads: Dictionary[int, bool] = {}
var _seen: Dictionary[String, int] = {}


func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	if not _claim():
		return
	var tag := "[warn]" if error_type == ERROR_TYPE_WARNING else "[err]"
	var where := "%s:%d" % [file.trim_prefix("res://"), line]
	var n := _count(where)
	if n <= MAX_REPEATS:
		DebugLog.line("%s %s @%s" % [tag, rationale if not rationale.is_empty() else code, where])
		for bt: ScriptBacktrace in script_backtraces:
			for row in bt.format().split("\n", false):
				DebugLog.verbose_line("  " + row)
	elif n == MAX_REPEATS + 1:
		DebugLog.line("%s @%s +suppressed" % [tag, where])
	_release()


## Only stderr output (`printerr`, engine error text): plain `print` is not an error.
func _log_message(message: String, error: bool) -> void:
	if not error or not _claim():
		return
	DebugLog.line("[err] " + message.strip_edges())
	_release()


## True when this thread is not already inside the sink (an error raised WHILE logging must not recurse). The mutex is held
## only for the bookkeeping, never across `DebugLog.line`: that call takes DebugLog's own lock, and a thread holding the sink
## mutex while another holds DebugLog's lock and raises an error is a lock-order deadlock.
func _claim() -> bool:
	var tid := OS.get_thread_caller_id()
	_mutex.lock()
	var free := not _busy_threads.has(tid)
	if free:
		_busy_threads[tid] = true
	_mutex.unlock()
	return free


func _release() -> void:
	_mutex.lock()
	_busy_threads.erase(OS.get_thread_caller_id())
	_mutex.unlock()


func _count(where: String) -> int:
	_mutex.lock()
	var n: int = _seen.get(where, 0) + 1
	_seen[where] = n
	_mutex.unlock()
	return n
