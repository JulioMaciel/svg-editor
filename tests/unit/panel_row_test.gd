extends "res://tests/framework/node_test_case.gd"
## PanelRow: `ellipsized` — the shared dock-row name-truncation helper. A plain width-clamped
## draw_string hard-clips mid-glyph with no visual cue there's more (exactly what made a truncated
## file and a truncated folder name in the FileSystem dock read identically) — this fits the
## longest text prefix + "…" that fits the available width instead.


func test_ellipsized_returns_full_text_when_it_fits() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	assert_eq(PanelRow.ellipsized(font, "short", 500.0, 13), "short")


func test_ellipsized_truncates_with_ellipsis_when_too_narrow() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	var long_name := "a_very_long_row_name_that_does_not_fit_in_the_column"
	var out: String = PanelRow.ellipsized(font, long_name, 20.0, 13)
	assert_true(out.ends_with("…"))
	assert_lt(out.length(), long_name.length())


func test_ellipsized_zero_avail_returns_empty() -> void:
	var row := PanelRow.new()
	_mount(row)
	var font := row.get_theme_default_font()
	assert_eq(PanelRow.ellipsized(font, "anything", 0.0, 13), "")


func test_right_reserved_w_defaults_to_zero() -> void:
	var row := PanelRow.new()
	_mount(row)
	assert_eq(row._right_reserved_w(), 0.0)


func test_trash_reserved_w_defaults_to_the_trash_column() -> void:
	var row := PanelRow.new()
	_mount(row)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	assert_eq(row._trash_reserved_w(), PanelRow.TRASH_W)
	assert_lt(absf(row._name_avail() - (200.0 - row._name_x() - PanelRow.TRASH_W - PanelRow.TRASH_MARGIN - 4.0)), 0.001)


func test_reach_through_drawn_stops_at_the_leftmost_drawn_slot() -> void:
	var widths: Array[float] = [10.0, 20.0, 30.0]
	assert_eq(PanelRow.reach_through_drawn(widths, [false, false, false] as Array[bool]), 0.0)
	assert_eq(PanelRow.reach_through_drawn(widths, [false, true, false] as Array[bool]), 30.0)
	assert_eq(PanelRow.reach_through_drawn(widths, [true, false, true] as Array[bool]), 60.0)


## The rename field sits over the name column, clear of the trash column, one px inside the row.
func test_rename_field_defaults_to_the_name_column() -> void:
	var row := PanelRow.new()
	_mount(row)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	var nx := row._name_x() - 4.0
	assert_eq(row._rename_rect(), Rect2(nx, 1.0, 200.0 - nx - PanelRow.TRASH_W - PanelRow.TRASH_MARGIN, PanelRow.ROW_H - 2.0))
	row.begin_rename()
	assert_eq(row._edit.position, Vector2(nx, 1.0))


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_show_trash_defaults_true_and_trash_click_emits_delete() -> void:
	var row := PanelRow.new()
	_mount(row)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	assert_true(row._show_trash())
	var got: Array = []
	row.delete_pressed.connect(func() -> void: got.append(1))
	row._gui_input(_click(Vector2(row.size.x - 8.0, row.size.y * 0.5)))
	assert_eq(got, [1])


class _ConfirmRow extends PanelRow:
	func _trash_needs_confirm() -> bool:
		return true


func _confirm_row(got: Array) -> PanelRow:
	var row := _ConfirmRow.new()
	_mount(row)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row.delete_pressed.connect(func() -> void: got.append(1))
	return row


func _trash_click(row: PanelRow) -> InputEventMouseButton:
	return _click(Vector2(row.size.x - 8.0, row.size.y * 0.5))


func test_a_confirm_trash_first_click_only_arms_it() -> void:
	var got: Array = []
	var row := _confirm_row(got)
	row._gui_input(_trash_click(row))
	assert_empty(got)
	assert_true(row._trash_armed)
	assert_eq(row._trash_timer.wait_time, PanelRow.TRASH_ARM_SEC)
	assert_false(row._trash_timer.is_stopped())


func test_a_confirm_trash_second_click_deletes_and_disarms() -> void:
	var got: Array = []
	var row := _confirm_row(got)
	row._gui_input(_trash_click(row))
	row._gui_input(_trash_click(row))
	assert_eq(got, [1])
	assert_false(row._trash_armed)


func test_a_confirm_trash_disarms_when_its_window_runs_out() -> void:
	var got: Array = []
	var row := _confirm_row(got)
	row._gui_input(_trash_click(row))
	row._trash_timer.timeout.emit()
	assert_false(row._trash_armed)
	row._gui_input(_trash_click(row))
	assert_empty(got)  # the click after expiry only re-arms
	assert_true(row._trash_armed)


func test_a_click_elsewhere_on_the_row_disarms_the_trash() -> void:
	var got: Array = []
	var row := _confirm_row(got)
	row._gui_input(_trash_click(row))
	row._gui_input(_click(Vector2(40.0, row.size.y * 0.5)))
	assert_false(row._trash_armed)
	row._gui_input(_trash_click(row))
	assert_empty(got)


## set_row_active flips the highlight without a rebuild -- LayersPanel.update_selection's whole
## reason for existing (see .claude/docs/FILTER.md).
func test_set_row_active_flips_is_row_active() -> void:
	var row := PanelRow.new()
	_mount(row)
	assert_false(row.is_row_active())
	row.set_row_active(true)
	assert_true(row.is_row_active())
	row.set_row_active(false)
	assert_false(row.is_row_active())


func test_set_row_active_same_value_is_a_no_op() -> void:
	var row := PanelRow.new()
	_mount(row)
	row.set_row_active(false)  # already false -- must not error or redraw-loop
	assert_false(row.is_row_active())


## A two-click trash may name what the second click will do (e.g. "Click again to …").
class _ArmedRow extends PanelRow:
	func _trash_needs_confirm() -> bool:
		return true

	func _armed_tooltip() -> String:
		return "Click again to delete"


func test_an_armed_trash_swaps_in_its_armed_tooltip() -> void:
	var row := _ArmedRow.new()
	row._name = "chair"
	_mount(row)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(200.0 - PanelRow.TRASH_MARGIN - PanelRow.TRASH_W * 0.5, 13.0)
	row._gui_input(click)
	await _await_frames(2)
	assert_eq(row.tooltip_text, "Click again to delete")


func test_flash_highlight_outlines_then_clears() -> void:
	var row := PanelRow.new()
	_mount(row)
	row.flash_highlight()
	assert_true(row.is_highlighted())
	row._clear_highlight()
	assert_false(row.is_highlighted())


## The Layers panel's depth band: a resting background, transparent (= no fill) unless a panel sets one.
func test_a_row_has_no_band_until_one_is_set() -> void:
	var row := PanelRow.new()
	_mount(row)
	assert_eq(row.band().a, 0.0)
	var c := ThemeProvider.depth_band(1)
	row.set_band(c)
	assert_eq(row.band(), c)
	row.set_band(Color(0.0, 0.0, 0.0, 0.0))
	assert_eq(row.band().a, 0.0)
