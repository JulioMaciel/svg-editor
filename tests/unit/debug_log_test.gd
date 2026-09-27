extends "res://tests/framework/temp_dir_test_case.gd"
## DebugLog: session-file creation/naming, retention pruning, and the >> ctx coalescing rule
## (writes only when the asset/tool/layer tuple actually changes). Uses use_log_dir_for_test to
## redirect off the real hardcoded log dir -- see .claude/docs/SESSION_LOG.md.

var _log_dir := ""  # set in before_test(); can't be a const, ROOT isn't statically resolvable there


func before_test() -> void:
	super.before_test()
	_log_dir = ROOT.path_join("logs")
	DebugLog.use_log_dir_for_test(_log_dir)
	# Deliberately not enabled here -- test_prune_keeps_only_newest_max_sessions needs to
	# pre-seed fake old session files before the first real one is created.


func after_test() -> void:
	DebugLog.set_enabled(false)
	DebugLog.set_verbose(false)
	DebugLog.use_log_dir_for_test(DebugLog.DEFAULT_LOG_DIR)
	super.after_test()


func test_line_writes_plain_text_unchanged() -> void:
	DebugLog.set_enabled(true)
	DebugLog.line("[area] msg")
	var content := _read_only_session_file()
	var lines := content.split("\n", false)
	assert_eq(lines[lines.size() - 1], "[area] msg")


func test_session_filename_matches_pattern() -> void:
	DebugLog.set_enabled(true)
	var files := _session_files()
	assert_size(files, 1)
	var re := RegEx.new()
	re.compile("^session_\\d{8}_\\d{6}(_\\d+)?\\.log$")
	assert_not_null(re.search(files[0]), "unexpected filename: %s" % files[0])


func test_set_context_writes_once_for_repeated_identical_context() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_context("a", "EDIT/VERTEX", 0)
	DebugLog.set_context("a", "EDIT/VERTEX", 0)
	DebugLog.set_context("a", "EDIT/VERTEX", 0)
	var content := _read_only_session_file()
	assert_eq(content.split(">> ctx").size() - 1, 1)


func test_set_context_writes_again_when_any_field_changes() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_context("a", "EDIT/VERTEX", 0)
	DebugLog.set_context("a", "EDIT/VERTEX", 1)
	var content := _read_only_session_file()
	assert_eq(content.split(">> ctx").size() - 1, 2)
	assert_contains(content, ">> ctx asset=a tool=EDIT/VERTEX layer=0")
	assert_contains(content, ">> ctx asset=a tool=EDIT/VERTEX layer=1")


func test_prune_keeps_only_newest_max_sessions() -> void:
	DirAccess.make_dir_recursive_absolute(_log_dir)
	var seeded: Array[String] = []
	for i in range(DebugLog.MAX_SESSIONS + 3):
		var name := "session_202001%02d_000000.log" % [i + 1]  # day 01..23, oldest = day 01
		_write(_log_dir.path_join(name), "old")
		seeded.append(name)
	DebugLog.set_enabled(true)  # prunes the 23 seeded files, then creates 1 new real one
	var files := _session_files()
	assert_size(files, DebugLog.MAX_SESSIONS)
	# the 4 oldest seeded files (days 01-04) must be gone; day 05 (the new oldest survivor) stays
	assert_false(files.has(seeded[0]))
	assert_false(files.has(seeded[3]))
	assert_true(files.has(seeded[4]))


func test_toggling_enabled_off_then_on_resumes_same_session_file() -> void:
	DebugLog.set_enabled(true)
	DebugLog.line("[area] first")
	DebugLog.set_enabled(false)
	DebugLog.set_enabled(true)
	DebugLog.line("[area] second")
	var files := _session_files()
	assert_size(files, 1)
	var content := _read_only_session_file()
	assert_contains(content, "[area] first")
	assert_contains(content, "[area] second")


func test_is_verbose_reflects_set_verbose() -> void:
	assert_false(DebugLog.is_verbose())
	DebugLog.set_verbose(true)
	assert_true(DebugLog.is_verbose())


func test_verbose_line_noop_when_verbose_off() -> void:
	DebugLog.set_enabled(true)
	DebugLog.line("[area] baseline")
	DebugLog.verbose_line("[area] should not appear")
	var content := _read_only_session_file()
	assert_false(content.contains("should not appear"))


func test_verbose_line_writes_when_enabled_and_verbose() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_verbose(true)
	DebugLog.verbose_line("[area] full detail")
	var content := _read_only_session_file()
	assert_contains(content, "[area] full detail")


## The "Log to Clipboard" report names this file so Claude can open the matching session log.
func test_session_path_names_the_open_session_file() -> void:
	assert_eq(DebugLog.session_path(), "")
	DebugLog.set_enabled(true)
	assert_eq(DebugLog.session_path(), _log_dir.path_join(_session_files()[0]))


func _session_files() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(_log_dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.begins_with("session_") and f.ends_with(".log"):
			out.append(f)
	return out


## Asserts exactly one session file exists in _log_dir and returns its contents.
func _read_only_session_file() -> String:
	var files := _session_files()
	assert_size(files, 1)
	if files.is_empty():
		return ""
	var f := FileAccess.open(_log_dir.path_join(files[0]), FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	return text
