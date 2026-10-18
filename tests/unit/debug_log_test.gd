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
	DebugLog.restore_log_dir()
	super.after_test()


func test_line_writes_plain_text_unchanged() -> void:
	DebugLog.set_enabled(true)
	DebugLog.line("[area] msg")
	var content := _read_only_session_file()
	var lines := content.split("\n", false)
	assert_eq(lines[lines.size() - 1], "[area] msg")


func test_session_filename_matches_pattern() -> void:
	DebugLog.set_enabled(true)
	DebugLog.line("[area] x")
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
	DebugLog.line("[area] x")
	var content := _read_only_session_file()
	assert_eq(content.split(">> ctx").size() - 1, 1)


func test_set_context_writes_again_when_any_field_changes() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_context("a", "EDIT/VERTEX", 0)
	DebugLog.line("[area] x")
	DebugLog.set_context("a", "EDIT/VERTEX", 1)
	DebugLog.line("[area] y")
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
	DebugLog.set_enabled(true)
	DebugLog.line("[area] x")  # the first line prunes the 23 seeded files, then creates 1 new real one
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
	assert_eq(DebugLog.session_path(), "")  # lazy: nothing written yet
	DebugLog.line("[area] x")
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


# --- Line-style formatters (SESSION_LOG.md "Line style") ---------------------------------------

func test_ids_sorts_and_compresses_runs() -> void:
	assert_eq(DebugLog.ids("v", [9, 2, 1, 3, 7, 10]), "v1..3,v7,v9..10")
	assert_eq(DebugLog.ids("f", []), "-")


func test_ids_caps_the_list_with_a_count_tail() -> void:
	var many: Array[int] = []
	for i in DebugLog.MAX_IDS + 2:
		many.append(i * 2)  # no runs -- every id its own part
	var text := DebugLog.ids("e", many)
	assert_true(text.ends_with(",+2"))
	assert_eq(text.split(",").size(), DebugLog.MAX_IDS + 1)


func test_num_vec_and_enum_name() -> void:
	assert_eq(DebugLog.num(3.0), "3")
	assert_eq(DebugLog.num(0.25), "0.25")
	assert_eq(DebugLog.vec(Vector2(1.5, -2)), "1.5,-2")
	assert_eq(DebugLog.enum_name(EdgeData.CurveKind.keys(), EdgeData.CurveKind.CUBIC), "CUBIC")
	assert_eq(DebugLog.enum_name(EdgeData.CurveKind.keys(), 9), "9")


# --- Lazy session file, lazy ctx, minute stamps (SESSION_LOG.md "Line format") -----------------

## Regression: an enabled-but-silent process (a test run, a CLI) must leave no file, or its empty stub
## counts against MAX_SESSIONS and evicts a real session.
func test_enabling_without_a_line_creates_no_session_file() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_enabled(false)
	DebugLog.set_enabled(true)
	assert_size(_session_files(), 0)
	assert_eq(DebugLog.session_path(), "")


func test_the_test_runner_never_logs_into_the_live_directory() -> void:
	DebugLog.restore_log_dir()
	DebugLog.set_enabled(true)
	DebugLog.line("[area] x")
	assert_false(DebugLog.session_path().begins_with(DebugLog.DEFAULT_LOG_DIR))
	DebugLog.set_enabled(false)
	DebugLog.use_log_dir_for_test(_log_dir)


func test_a_context_no_action_followed_leaves_no_trace() -> void:
	DebugLog.set_enabled(true)
	DebugLog.set_context("a", "NONE", 0)
	DebugLog.set_context("b", "NONE", 0)
	DebugLog.line("[area] x")
	DebugLog.set_context("a", "NONE", 0)
	DebugLog.set_context("b", "NONE", 0)  # back to the written one: nothing to say
	DebugLog.line("[area] y")
	var content := _read_only_session_file()
	assert_eq(content.split(">> ctx").size() - 1, 1)
	assert_contains(content, ">> ctx asset=b tool=NONE layer=0\n[area] x")


func test_the_minute_stamp_is_written_only_when_the_minute_changes() -> void:
	var minute := ["10:00"]
	DebugLog.set_clock_for_test(func() -> String: return minute[0])
	DebugLog.set_enabled(true)
	DebugLog.line("[area] a")
	DebugLog.line("[area] b")
	minute[0] = "10:01"
	DebugLog.line("[area] c")
	var content := _read_only_session_file()
	assert_false(content.contains("@ 10:00"))  # the [reset] line already names the opening minute
	assert_eq(content.split("@ ").size() - 1, 1)
	assert_contains(content, "@ 10:01\n[area] c")
