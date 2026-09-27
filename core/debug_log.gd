class_name DebugLog
## Auto-logging for fast AI-agent debugging. One fresh session file per app launch under
## `_logs/`, so Claude can read the latest session to reconstruct exactly what the user did
## before a reported bug — see `.claude/docs/SESSION_LOG.md`. Action lines are tagged
## `[area] message` (e.g. `[edit] insert v41 on e17`); a coalesced `>> ctx asset=.../tool=.../
## layer=...` line is written only when that context actually changes, so ordinary lines never
## need to restate it. Flushing per line means the log survives a crash. An opt-in verbose mode
## (StatusBar "Verbose log" toggle, `verbose_line`) exists for recurring bug hunts that need more
## than the compact baseline — see .claude/docs/SESSION_LOG.md.

const DEFAULT_LOG_DIR := "C:/Users/User/Documents/Godot/svg-editor/_logs"
const MAX_SESSIONS := 20  # newest sessions kept; oldest pruned on each new launch

static var _log_dir := DEFAULT_LOG_DIR
static var _session_path := ""
static var _file: FileAccess
static var _enabled: bool = true
static var _verbose: bool = false  # driven by the `debug/verbose_log_enabled` setting

static var _ctx_asset := ""
static var _ctx_tool := ""
static var _ctx_layer := -1
static var _ctx_emitted := false  # false until the first set_context() call, so it always writes


## Enable/disable logging (driven by the `debug/log_enabled` setting). Enabling opens this
## process's session file the first time (does nothing if one is already open, so toggling the
## setting off then on mid-session resumes the same file rather than starting a new one).
static func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if enabled and _file == null:
		_open_new_session()


static func line(text: String) -> void:
	if not _enabled:
		return
	if _file == null:
		_open_new_session()
	if _file != null:
		_file.store_line(text)
		_file.flush()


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


## This launch's session file, "" until the first line opens one (or while logging is disabled from
## boot) -- named in the StatusBar "Log to Clipboard" report so Claude can find the matching log.
static func session_path() -> String:
	return _session_path


## Writes a `>> ctx` line only when the asset/tool/layer tuple differs from the last one written
## — callers just pass current state on every tool/layer/asset switch, no diffing needed on their
## end. Keeps ordinary action lines from having to restate context that hasn't changed.
static func set_context(asset: String, tool: String, layer: int) -> void:
	if _ctx_emitted and asset == _ctx_asset and tool == _ctx_tool and layer == _ctx_layer:
		return
	_ctx_asset = asset
	_ctx_tool = tool
	_ctx_layer = layer
	_ctx_emitted = true
	line(">> ctx asset=%s tool=%s layer=%d" % [asset, tool, layer])


## Test-only seam (mirrors Settings.use_config_for_test): redirect session files to `dir` and
## reset in-memory state (open handle, session path, context cache) so a suite starts clean.
## Pass DEFAULT_LOG_DIR to restore the live location. Does not touch `_enabled`/`_verbose`.
static func use_log_dir_for_test(dir: String) -> void:
	_log_dir = dir
	_file = null  # FileAccess is RefCounted; dropping the ref closes the handle
	_session_path = ""
	_ctx_asset = ""
	_ctx_tool = ""
	_ctx_layer = -1
	_ctx_emitted = false


static func _open_new_session() -> void:
	DirAccess.make_dir_recursive_absolute(_log_dir)
	_prune_old_sessions(_log_dir)
	_session_path = _unique_session_path(_log_dir)
	_file = FileAccess.open(_session_path, FileAccess.WRITE)
	line("[reset] %s" % Time.get_datetime_string_from_system())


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
