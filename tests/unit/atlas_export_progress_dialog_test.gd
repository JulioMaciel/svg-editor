extends "res://tests/framework/node_test_case.gd"
## AtlasExportProgressDialog: pure view -- open() resets/shows it, the two set_*_progress setters
## update their bar+label, log_line stamps and appends, finish() unlocks Close.


func _dialog() -> AtlasExportProgressDialog:
	var d := AtlasExportProgressDialog.new()
	_mount(d)
	return d


func test_open_shows_and_resets_state() -> void:
	var d := _dialog()
	d.open()
	assert_true(d.visible)
	assert_true(d._close_btn.disabled)
	assert_eq(d._log.text, "")


func test_set_overall_progress_updates_bar_and_label() -> void:
	var d := _dialog()
	d.open()
	d.set_overall_progress(3, 12)
	assert_eq(d._overall_bar.max_value, 12.0)
	assert_eq(d._overall_bar.value, 3.0)
	assert_contains(d._overall_label.text, "25%")


func test_set_phase_progress_updates_bar_and_label() -> void:
	var d := _dialog()
	d.open()
	d.set_phase_progress("bake", 1, 4)
	assert_eq(d._phase_bar.max_value, 4.0)
	assert_eq(d._phase_bar.value, 1.0)
	assert_contains(d._phase_label.text, "Baking")
	assert_contains(d._phase_label.text, "25%")


func test_log_line_appends_a_timestamped_entry() -> void:
	var d := _dialog()
	d.open()
	d.log_line("baked chair")
	assert_contains(d._log.text, "baked chair")
	assert_contains(d._log.text, "s]")  # the "[  0.0s]"-style stamp


func test_log_line_accumulates_multiple_entries_in_order() -> void:
	var d := _dialog()
	d.open()
	d.log_line("first")
	d.log_line("second")
	var first_idx := d._log.text.find("first")
	var second_idx := d._log.text.find("second")
	assert_true(first_idx >= 0 and second_idx > first_idx)


func test_finish_enables_close_button() -> void:
	var d := _dialog()
	d.open()
	assert_true(d._close_btn.disabled)
	d.finish()
	assert_false(d._close_btn.disabled)


func test_zero_total_progress_reads_as_full_without_crashing() -> void:
	var d := _dialog()
	d.open()
	d.set_overall_progress(0, 0)
	assert_eq(d._overall_bar.max_value, 1.0)
	assert_contains(d._overall_label.text, "100%")
