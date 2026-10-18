class_name DebugLog
## Auto-logging for fast AI-agent debugging. One fresh session file per app launch under
## `_logs/`, so Claude can read the latest session to reconstruct exactly what the user did
## before a reported bug — see `.claude/docs/SESSION_LOG.md`. Action lines are tagged
## `[area] message` (e.g. `[edit] insert v41 on e17`); a coalesced `>> ctx asset=.../tool=.../
## layer=...` line is written only when that context actually changes, so ordinary lines never
## need to restate it. Flushing per line means the log survives a crash. An opt-in verbose mode
## (StatusBar "Verbose log" toggle, `verbose_line`) exists for recurring bug hunts that need more
## than the compact baseline — see .claude/docs/SESSION_LOG.md. The session file opens lazily on the
## first real line (an enabled-but-silent process leaves no file), and `@ HH:MM` / `>> ctx` lines are
## written lazily in front of the next action line. Thread-safe: worker threads (bakes, trace jobs)
## and `DebugLogSink` write too.

const DEFAULT_LOG_DIR := "C:/Users/User/Documents/Godot/svg-editor/_logs"
const MAX_SESSIONS := 20  # newest sessions kept; oldest pruned on each new launch

static var _log_dir := DEFAULT_LOG_DIR
static var _home_dir := DEFAULT_LOG_DIR  # where `restore_log_dir` goes back to: a sandboxed process (tests, CLIs) moves it
static var _session_path := ""
static var _file: FileAccess
static var _enabled: bool = true
static var _verbose: bool = false  # driven by the `debug/verbose_log_enabled` setting
static var _lock := Mutex.new()  # recursive: a write may nest (open -> reset line)

static var _ctx_asset := ""  # the latest requested context ...
static var _ctx_tool := ""
static var _ctx_layer := -1
static var _ctx_emitted := false  # false until the first set_context() call
static var _w_asset := ""  # ... and the last one actually written
static var _w_tool := ""
static var _w_layer := -1
static var _w_emitted := false
static var _last_minute := ""  # the `@ HH:MM` last written
static var _last_line := ""  # the last line written: `refusal` skips a restatement of it
static var _clock: Callable = _system_minute


## Enable/disable logging (driven by the `debug/log_enabled` setting). The session file opens on the first line
## written, so toggling the setting off then on mid-session resumes the same file, and a process that never logs
## (a test run, a CLI) creates none -- an empty file would still count against `MAX_SESSIONS` and evict a real one.
static func set_enabled(enabled: bool) -> void:
	_enabled = enabled


static func line(text: String) -> void:
	if not _enabled:
		return
	_lock.lock()
	if _file == null:
		_open_new_session()
	if _file != null:
		_write_prefix()
		_file.store_line(text)
		_last_line = text
		_file.flush()
	_lock.unlock()


## Enable/disable verbose mode (driven by the StatusBar "Verbose log" toggle). Gates `verbose_line`
## on top of `_enabled` — a bug hunt that needs full input/output detail flips this on for the
## duration, then future investigations reuse whatever verbose_line call sites already exist. See
## .claude/docs/SESSION_LOG.md.
static func set_verbose(enabled: bool) -> void:
	_verbose = enabled


static func is_verbose() -> bool:
	return _verbose


## Like `line()` but only writes when verbose mode is also on — the entry point for call sites
## added during a recurring bug hunt that are meant to stay (not be stripped once fixed, unlike a
## throwaway `[dbg:tag]` line).
static func verbose_line(text: String) -> void:
	if not _verbose:
		return
	line(text)


## `[refused] <status text>` for a refusal the status line announced -- unless the line just written already says it
## (`[hole] make refused: ...` precedes its status message), so the log never states one refusal twice.
static func refusal(text: String) -> void:
	if text.is_empty() or _last_line.contains("refused") or _last_line.contains("FAILED"):
		return
	line("[refused] " + text)


# --- Line-style formatters (.claude/docs/SESSION_LOG.md "Line style") ---------------------------
# Every log line and the Log to Clipboard report (SelectionReport) share one notation, written for
# AI agents: prefixed ids with runs compressed, bare numbers, `x,y` points, declared enum names.

const MAX_IDS := 500  # ids per `ids()` list before the `,+N` tail


## Sorted ids with consecutive runs compressed -- `v1..4,v7,v9..10`; `-` for none. Capped at MAX_IDS.
static func ids(prefix: String, list: Array) -> String:
	if list.is_empty():
		return "-"
	var sorted: Array[int] = []
	for id in list:
		sorted.append(int(id))
	sorted.sort()
	var parts := PackedStringArray()
	var n := mini(sorted.size(), MAX_IDS)
	var i := 0
	while i < n:
		var j := i
		while j + 1 < n and sorted[j + 1] == sorted[j] + 1:
			j += 1
		parts.append("%s%d" % [prefix, sorted[i]] if j == i else "%s%d..%d" % [prefix, sorted[i], sorted[j]])
		i = j + 1
	var s := ",".join(parts)
	return s if sorted.size() <= MAX_IDS else s + ",+%d" % (sorted.size() - MAX_IDS)


## Up to 6 decimals, whole numbers bare ("3", not "3.0") -- float noise down to 1e-6 stays visible.
static func num(x: float) -> String:
	return String.num(x, 6).trim_suffix(".0")


static func vec(p: Vector2) -> String:
	return "%s,%s" % [num(p.x), num(p.y)]


## An enum value by its declared name (`keys` = `SomeEnum.keys()`); the raw int when out of range.
static func enum_name(keys: Array, value: int) -> String:
	return String(keys[value]) if value >= 0 and value < keys.size() else str(value)


## This launch's session file, "" until the first line opens one (or while logging is disabled from
## boot) -- named in the StatusBar "Log to Clipboard" report so Claude can find the matching log.
static func session_path() -> String:
	return _session_path


## Records the asset/tool/layer tuple; the `>> ctx` line is written lazily in front of the next action line, and only
## when the tuple differs from the last one written -- callers just pass current state on every switch, no diffing
## needed on their end, and a switch no action followed (boot's three, A -> B -> A) leaves no trace.
static func set_context(asset: String, tool: String, layer: int) -> void:
	_lock.lock()
	_ctx_asset = asset
	_ctx_tool = tool
	_ctx_layer = layer
	_ctx_emitted = true
	_lock.unlock()


## Test-only seam (mirrors Settings.use_config_for_test): redirect session files to `dir` and
## reset in-memory state (open handle, session path, context cache, clock) so a suite starts clean.
## Does not touch `_enabled`/`_verbose` or the home dir.
static func use_log_dir_for_test(dir: String) -> void:
	_lock.lock()
	_log_dir = dir
	_file = null  # FileAccess is RefCounted; dropping the ref closes the handle
	_session_path = ""
	_ctx_asset = ""
	_ctx_tool = ""
	_ctx_layer = -1
	_ctx_emitted = false
	_w_asset = ""
	_w_tool = ""
	_w_layer = -1
	_w_emitted = false
	_last_minute = ""
	_last_line = ""
	_clock = _system_minute
	_lock.unlock()


## Makes `dir` this process's log home (the test runner, the CLIs): nothing it does can touch the live `_logs/`.
static func sandbox(dir: String) -> void:
	_home_dir = dir
	use_log_dir_for_test(dir)


## Back to the process's home dir after a suite redirected it.
static func restore_log_dir() -> void:
	use_log_dir_for_test(_home_dir)


## Test seam: `clock` returns the `HH:MM` the `@` lines compare.
static func set_clock_for_test(clock: Callable) -> void:
	_clock = clock


static func _system_minute() -> String:
	return Time.get_time_string_from_system().substr(0, 5)


## Under `_lock`, before a line: `@ HH:MM` when the minute changed, then `>> ctx` when the context did.
static func _write_prefix() -> void:
	var minute: String = _clock.call()
	if minute != _last_minute:
		_last_minute = minute
		_file.store_line("@ " + minute)
	if _ctx_emitted and not (_w_emitted and _ctx_asset == _w_asset and _ctx_tool == _w_tool and _ctx_layer == _w_layer):
		_w_asset = _ctx_asset
		_w_tool = _ctx_tool
		_w_layer = _ctx_layer
		_w_emitted = true
		_file.store_line(">> ctx asset=%s tool=%s layer=%d" % [_w_asset, _w_tool, _w_layer])


static func _open_new_session() -> void:
	DirAccess.make_dir_recursive_absolute(_log_dir)
	_prune_old_sessions(_log_dir)
	_session_path = _unique_session_path(_log_dir)
	_file = FileAccess.open(_session_path, FileAccess.WRITE)
	if _file != null:
		_file.store_line("[reset] %s" % Time.get_datetime_string_from_system())
		_last_minute = _clock.call()


static func _session_filename() -> String:
	var d: Dictionary = Time.get_datetime_dict_from_system()
	return "session_%04d%02d%02d_%02d%02d%02d.log" % [d.year, d.month, d.day, d.hour, d.minute, d.second]


static func _unique_session_path(dir: String) -> String:
	var base := _session_filename()
	var path := dir.path_join(base)
	var n := 2
	while FileAccess.file_exists(path):
		path = dir.path_join(base.trim_suffix(".log") + "_%d.log" % n)
		n += 1
	return path


static func _prune_old_sessions(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	var names: Array[String] = []
	for f in d.get_files():
		if f.begins_with("session_") and f.ends_with(".log"):
			names.append(f)
	names.sort()  # zero-padded timestamp in the filename => lexicographic == chronological
	while names.size() >= MAX_SESSIONS:
		DirAccess.remove_absolute(dir.path_join(names.pop_front()))
