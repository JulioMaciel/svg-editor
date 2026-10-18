extends "res://tests/framework/shell_test_case.gd"
## SessionLogController (.claude/docs/SESSION_LOG.md): the Verbose-log `[sel]` selection trail and the status bar's Log to Clipboard report.


## StatusBar "Log to Clipboard": the shell flushes the pending save (so an agent reading the store by
## id sees what the editor shows), builds the SelectionReport for the live selection and echoes its
## summary on the status line (the clipboard itself is a no-op on the headless display).
func test_log_to_clipboard_flushes_and_reports_the_live_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._doc_saver.mark_dirty()
	shell._session_log.on_log_to_clipboard()
	assert_false(shell._doc_saver.dirty)
	assert_eq(shell._status._action_result.text, "Selection log copied: 1 shape · 1 face")


# --- Verbose log x Log to Clipboard (.claude/docs/SESSION_LOG.md) ------------------------------

## A shell with a Face-mode face selected, logging into a throwaway dir; `verbose` via the real
## StatusBar toggle handler.
func _logging_shell(verbose: bool) -> Dictionary:
	DebugLog.use_log_dir_for_test("user://svgedit_tmp_test/logs")
	var shell := await _mount_shell()
	DebugLog.set_enabled(true)
	shell._session_log.on_verbose_log_toggled(verbose)
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	await _await_frames(3)  # the deferred [sel] trail, plus the Layers panel's deferred refresh + scroll frame
	return {"shell": shell, "fid": fid}


func _session_log() -> String:
	return FileAccess.get_file_as_string(DebugLog.session_path())


func test_verbose_selection_change_writes_one_sel_line() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)  # same selection again: no repeat
	await _await_frames(3)
	var text := _session_log()
	assert_contains(text, "[sel] f%d\n" % fid)
	assert_eq(text.count("[sel] f%d\n" % fid), 1)


func test_a_burst_of_selection_changes_logs_once() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	for v in shell._doc.faces.get_face(fid).loop:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))  # 4 `changed` emissions, one frame
	await _await_frames(3)
	var text := _session_log()
	assert_eq(text.count("[sel] f%d also=v" % fid), 1)


func test_verbose_on_logs_the_current_selection_immediately() -> void:
	var s: Dictionary = await _logging_shell(false)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	assert_false(_session_log().contains("[sel]"))
	shell._session_log.on_verbose_log_toggled(true)
	assert_contains(_session_log(), "[boot] verbose log ON\n[sel] f%d\n" % fid)


func test_log_to_clipboard_without_verbose_is_one_log_line_with_the_trail() -> void:
	var s: Dictionary = await _logging_shell(false)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._session_log.on_log_to_clipboard()
	var text := _session_log()
	var re := RegEx.create_from_string("\\[clipboard\\] report \\d\\d:\\d\\d:\\d\\d f%d\\n$" % fid)
	assert_not_null(re.search(text), text)
	assert_false(text.contains("[sel]"))


func test_log_to_clipboard_with_verbose_mirrors_the_report_rows_into_the_log() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._session_log.on_log_to_clipboard()
	var text := _session_log()
	var re := RegEx.create_from_string("\\[clipboard\\] report \\d\\d:\\d\\d:\\d\\d\\n  faces 1:\\n  f%d Layer 1/Shape 1\\n$" % fid)
	assert_not_null(re.search(text), text)
	assert_false(text.contains("  asset="))  # the header is left to the log's own >> ctx line


func test_debug_log_toggle_persists_in_settings() -> void:
	var shell := await _mount_shell()
	shell._session_log.on_debug_log_changed(false)
	assert_false(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	shell._session_log.on_debug_log_changed(true)
	assert_true(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false))


func test_a_clean_quit_writes_the_exit_marker() -> void:
	DebugLog.use_log_dir_for_test("user://svgedit_tmp_test/logs")
	var shell := await _mount_shell()
	DebugLog.set_enabled(true)
	shell._session_log.on_quit()
	assert_true(_session_log().ends_with("[exit] clean\n"))
