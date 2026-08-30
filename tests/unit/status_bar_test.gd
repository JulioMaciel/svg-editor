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
