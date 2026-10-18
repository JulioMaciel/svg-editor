extends "res://tests/framework/node_test_case.gd"
## StatusBar's atlas-export display state machine: idle label <-> pending pill <-> running progress
## bar (see AtlasExportCoordinator.export_progress / CLAUDE.md "Atlas Export").


func _bar() -> StatusBar:
	var b := StatusBar.new()
	_mount(b)
	return b


func test_pending_shows_pill_hides_label() -> void:
	var b := _bar()
	b.set_export_pending(true)
	assert_true(b._export_btn.visible)
	assert_false(b._export.visible)


func test_running_hides_pill_and_label_shows_progress() -> void:
	var b := _bar()
	b.set_export_pending(true)
	b.set_export_running(true)
	assert_false(b._export_btn.visible)
	assert_false(b._export.visible)
	assert_true(b._export_progress.visible)


func test_progress_updates_bar_value_and_max() -> void:
	var b := _bar()
	b.set_export_running(true)
	b.set_export_progress(3, 10)
	assert_eq(b._export_progress.max_value, 10.0)
	assert_eq(b._export_progress.value, 3.0)


func test_zero_total_progress_reads_as_full() -> void:
	var b := _bar()
	b.set_export_running(true)
	b.set_export_progress(0, 0)
	assert_eq(b._export_progress.max_value, 1.0)
	assert_eq(b._export_progress.value, 1.0)


func test_set_verbose_log_seeds_checkbox_without_emitting() -> void:
	var b := _bar()
	var emitted := false
	b.verbose_log_toggled.connect(func(_on: bool) -> void: emitted = true)
	b.set_verbose_log(true)
	assert_true(b._verbose_log.button_pressed)
	assert_false(emitted)


func test_verbose_log_checkbox_emits_on_toggle() -> void:
	var b := _bar()
	var seen: Array[bool] = []
	b.verbose_log_toggled.connect(func(on: bool) -> void: seen.append(on))
	b._verbose_log.button_pressed = true
	assert_eq(seen, [true])


func test_status_ends_running_and_pending_state() -> void:
	var b := _bar()
	b.set_export_pending(true)
	b.set_export_running(true)
	b.set_export_status(true)
	assert_false(b._export_progress.visible)
	assert_false(b._export_btn.visible)
	assert_true(b._export.visible)
	assert_contains(b._export.text, "export ✓")


func test_failed_export_tooltip_carries_the_reason_and_success_clears_it() -> void:
	var b := _bar()
	b.set_export_status(false, "atlas page write: Can't create (target: C:/x)")
	assert_contains(b._export.text, "FAILED")
	assert_contains(b._export.tooltip_text, "atlas page write")
	assert_eq(b._export.mouse_filter, Control.MOUSE_FILTER_STOP)
	b.set_export_status(true)
	assert_eq(b._export.tooltip_text, "")


# --- set_action_result: the one-shot actions' transient result line ------------------------------

func test_action_result_sets_the_label() -> void:
	var b := _bar()
	b.set_action_result("Merged 3 shapes into 1")
	assert_eq(b._action_result.text, "Merged 3 shapes into 1")


func test_action_result_empty_string_clears_immediately() -> void:
	var b := _bar()
	b.set_action_result("something happened")
	b.set_action_result("")
	assert_eq(b._action_result.text, "")


# --- set_model_counts: layer/sub-layer/shape counts (grid) or node/path counts (SVG) ------------

func test_set_model_counts_sets_the_label() -> void:
	var b := _bar()
	b.set_model_counts("layers  3 · sub 1 · shapes 8")
	assert_eq(b._counts.text, "layers  3 · sub 1 · shapes 8")


func test_set_model_counts_blanks_on_an_empty_string() -> void:
	var b := _bar()
	b.set_model_counts("nodes  12 · paths 9")
	b.set_model_counts("")
	assert_eq(b._counts.text, "")


func test_each_call_bumps_the_token_so_a_stale_timer_cannot_match() -> void:
	# set_action_result's real auto-clear timer runs RESULT_HOLD_SEC (4s) later, too slow to wait
	# out here -- this checks the actual guard it closes over: a scheduled clear only fires when
	# its captured token still equals the live one, so a bumped token is what protects "second".
	var b := _bar()
	b.set_action_result("first")
	var first_token := b._action_result_token
	b.set_action_result("second")
	assert_ne(first_token, b._action_result_token)
	assert_eq(b._action_result.text, "second")


# --- Log to Clipboard: the selection-report button next to "Verbose log" ------------------------

func test_log_to_clipboard_button_sits_right_after_verbose_log() -> void:
	var b := _bar()
	assert_eq(b._log_to_clipboard.get_index(), b._verbose_log.get_index() + 1)
	assert_eq(b._log_to_clipboard.text, "Log to Clipboard")


func test_log_to_clipboard_button_emits_request() -> void:
	var b := _bar()
	var seen: Array[int] = []
	b.log_to_clipboard_requested.connect(func() -> void: seen.append(1))
	b._log_to_clipboard.pressed.emit()
	assert_eq(seen, [1])


func test_action_error_uses_the_warning_colour_and_a_result_resets_it() -> void:
	var b := _bar()
	b.set_action_error("Simplify: nothing to simplify")
	assert_eq(b._action_result.text, "Simplify: nothing to simplify")
	assert_eq(b._action_result.get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING)
	b.set_action_result("Simplified 3 shape(s)")
	assert_eq(b._action_result.get_theme_color(&"font_color"), ThemeProvider.COLOR_ACCENT)


func test_an_error_is_held_longer_than_a_result() -> void:
	assert_true(StatusBar.ERROR_HOLD_SEC > StatusBar.RESULT_HOLD_SEC)


func test_cursor_point_shows_one_decimal() -> void:
	var b := _bar()
	b.set_cursor_point(Vector2(12.3, -4.5))
	assert_contains(b._cursor.text, "12.3, -4.5")


func test_selection_text_is_prefixed() -> void:
	var b := _bar()
	b.set_selection_text("3 shapes · 4.2×3.0")
	assert_eq(b._selection.text, "selected  3 shapes · 4.2×3.0")


func test_a_refusal_reaches_the_session_log_a_result_does_not() -> void:
	const LogCapture := preload("res://tests/framework/log_capture.gd")
	LogCapture.start()
	var b := _bar()
	b.set_action_error("Simplify: nothing to simplify")
	b.set_action_result("Simplified 3 shape(s)")
	b.set_action_error("")
	var lines := LogCapture.lines("[refused]")
	var all := LogCapture.text()
	LogCapture.stop()
	assert_eq(lines, PackedStringArray(["[refused] Simplify: nothing to simplify"]))
	assert_false(all.contains("Simplified 3"))


func test_a_refusal_the_feature_already_logged_is_not_restated() -> void:
	const LogCapture := preload("res://tests/framework/log_capture.gd")
	LogCapture.start()
	var b := _bar()
	DebugLog.line("[hole] make refused: nothing selected")
	b.set_action_error("Make Hole: nothing selected")
	var all := LogCapture.text()
	LogCapture.stop()
	assert_false(all.contains("[refused]"))


func test_busy_pill_shows_the_label_and_hides_when_cleared() -> void:
	var bar := StatusBar.new()
	_mount(bar)
	assert_false(bar.is_busy_shown())
	bar.set_busy("Simplify")
	assert_true(bar.is_busy_shown())
	bar.set_busy("")
	assert_false(bar.is_busy_shown())
