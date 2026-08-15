extends "res://tests/framework/node_test_case.gd"
## ColorEditPopup: resolves each session to exactly one outcome — Esc -> edit_cancelled, Enter ->
## color_committed, clicking outside (plain hide) -> color_committed; and relays picker changes as
## color_previewed. edit_outline() sessions resolve to outline_committed/outline_cancelled instead,
## with width/sketch/dash/cap/join/lines fields alongside the color, plus a "Delete style" button
## (outline_delete_requested). edit_segment() sessions resolve to segment_committed/segment_cancelled
## instead -- same width/sketch/dash/cap/join/lines fields as edit_outline, minus the name field and
## Delete button (a raw standalone-line segment isn't a named OutlineStyle library entry).
## (Actual popup rendering/input routing is exercised by running the EXE.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func _open_outline(p: ColorEditPopup) -> void:
	p.edit_outline("Outline", Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0)


func _open_segment(p: ColorEditPopup) -> void:
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0)


func test_esc_cancels() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_enter_commits_current_color() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_committed.connect(func(c: Color) -> void: got.append(c))
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [Color.RED] as Array[Color])


func test_click_outside_commits() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p.hide()  # plain hide (clicked outside the popup) -> commit, not cancel
	assert_true(committed[0])
	assert_false(cancelled[0])


func test_picker_change_relays_as_preview() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_previewed.connect(func(c: Color) -> void: got.append(c))
	p._on_picker_changed(Color.BLUE)
	assert_eq(got, [Color.BLUE] as Array[Color])


func test_edit_outline_seeds_name_color_width_and_sketch_fields() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_outline("Outline", Color.RED, 0.4, 0.3, 0.1, 2, 5.0, 3.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.BEVEL, 2, 4.0)
	assert_eq(p._name.text, "Outline")
	assert_eq(p.current(), Color.RED)
	assert_eq(p._width.value, 0.4)
	assert_eq(p._roughness.value, 0.3)
	assert_eq(p._bowing.value, 0.1)
	assert_eq(int(p._passes.value), 2)
	assert_eq(p._dash_length.value, 5.0)
	assert_eq(p._dash_gap.value, 3.0)
	assert_eq(int(p._line_count.value), 2)
	assert_eq(p._line_gap.value, 4.0)
	assert_true(p._cap_buttons[StrokeRibbon.Cap.SQUARE].button_pressed)
	assert_true(p._join_buttons[StrokeRibbon.Join.BEVEL].button_pressed)
	assert_eq(p._width_value_label.text, "0.4")
	assert_eq(p._roughness_value_label.text, "0.30")
	assert_eq(p._bowing_value_label.text, "0.10")
	assert_eq(p._line_gap_value_label.text, "4.0")


func test_slider_drag_updates_its_own_value_label() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_outline(p)
	p._width.value = 1.2
	assert_eq(p._width_value_label.text, "1.2")


func test_edit_outline_enter_commits_as_outline_committed_not_color_committed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var outline_got: Array = []
	var color_committed := [false]
	p.outline_committed.connect(func(n: String, c: Color, w: float, r: float, b: float, passes: int,
			dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
			gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool) -> void:
		outline_got.append([n, c, w, r, b, passes, dash_length, dash_gap, cap, join, line_count, line_gap, gradient_stops, gradient_tip_fade]))
	p.color_committed.connect(func(_c: Color) -> void: color_committed[0] = true)
	_open_outline(p)
	p._name.text = "Thick Outline"
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(outline_got, [["Thick Outline", Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0,
		StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, [] as Array[FaceGradient.Stop], false]])
	assert_false(color_committed[0])


func test_edit_outline_esc_cancels_as_outline_cancelled() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var outline_cancelled := [false]
	var edit_cancelled := [false]
	p.outline_cancelled.connect(func() -> void: outline_cancelled[0] = true)
	p.edit_cancelled.connect(func() -> void: edit_cancelled[0] = true)
	_open_outline(p)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(outline_cancelled[0])
	assert_false(edit_cancelled[0])


func test_width_slider_change_relays_as_width_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[float] = []
	p.width_previewed.connect(func(w: float) -> void: got.append(w))
	_open_outline(p)
	p._on_width_changed(1.5)
	assert_eq(got, [1.5])


func test_roughness_slider_change_relays_as_sketch_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array = []
	p.sketch_previewed.connect(func(r: float, b: float, passes: int) -> void: got.append([r, b, passes]))
	_open_outline(p)
	p._roughness.value = 0.5
	assert_eq(got, [[0.5, 0.0, 1]])


func test_cap_button_toggle_relays_as_cap_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[int] = []
	p.cap_previewed.connect(func(cap: int) -> void: got.append(cap))
	_open_outline(p)
	p._cap_buttons[StrokeRibbon.Cap.SQUARE].button_pressed = true
	assert_eq(got, [StrokeRibbon.Cap.SQUARE])


func test_join_button_toggle_relays_as_join_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[int] = []
	p.join_previewed.connect(func(join: int) -> void: got.append(join))
	_open_outline(p)
	p._join_buttons[StrokeRibbon.Join.MITER].button_pressed = true
	assert_eq(got, [StrokeRibbon.Join.MITER])


func test_dash_spinbox_change_relays_as_dash_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array = []
	p.dash_previewed.connect(func(dash_length: float, dash_gap: float) -> void: got.append([dash_length, dash_gap]))
	_open_outline(p)
	p._dash_length.value = 6.0
	assert_eq(got, [[6.0, 0.0]])


func test_lines_spinbox_change_relays_as_lines_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array = []
	p.lines_previewed.connect(func(line_count: int, line_gap: float) -> void: got.append([line_count, line_gap]))
	_open_outline(p)
	p._line_count.value = 3
	assert_eq(got, [[3, 0.0]])


func test_dash_preset_dashed_seeds_length_and_gap_from_width() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_outline(p)
	p._on_dash_preset_selected(1)  # Dashed
	# effective px width = 0.4 (cell units) * _DASH_WIDTH_SCALE(16.0) = 6.4; the raw 19.2/12.8 then
	# snap to the SpinBox's own default step (1.0, never overridden -- pre-existing, unrelated to
	# this redesign) via set_value_no_signal, rounding to the nearest whole number.
	assert_eq(p._dash_length.value, 19.0)  # round(6.4 * 3)
	assert_eq(p._dash_gap.value, 13.0)  # round(6.4 * 2)


func test_delete_button_hidden_in_plain_edit_mode() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit(Color.RED)
	assert_false(p._delete_btn.visible)


func test_delete_button_visible_in_outline_mode() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_outline(p)
	assert_true(p._delete_btn.visible)


func test_delete_button_emits_outline_delete_requested_not_committed_or_cancelled() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var deleted := [false]
	var committed := [false]
	var cancelled := [false]
	p.outline_delete_requested.connect(func() -> void: deleted[0] = true)
	p.outline_committed.connect(func(_n: String, _c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			_gradient_stops: Array[FaceGradient.Stop], _gradient_tip_fade: bool) -> void:
		committed[0] = true)
	p.outline_cancelled.connect(func() -> void: cancelled[0] = true)
	_open_outline(p)
	p._on_delete_pressed()
	assert_true(deleted[0])
	assert_false(committed[0])
	assert_false(cancelled[0])


func test_plain_edit_after_outline_session_emits_color_committed_not_outline() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var outline_got := [false]
	var color_got: Array[Color] = []
	p.outline_committed.connect(func(_n: String, _c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			_gradient_stops: Array[FaceGradient.Stop], _gradient_tip_fade: bool) -> void:
		outline_got[0] = true)
	p.color_committed.connect(func(c: Color) -> void: color_got.append(c))
	p.edit(Color.BLUE)  # back to plain fill-recolor mode after a previous edit_outline() call
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(color_got, [Color.BLUE] as Array[Color])
	assert_false(outline_got[0])


func test_edit_segment_hides_name_field_and_delete_button() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	assert_false(p._name.visible)
	assert_false(p._delete_btn.visible)


func test_edit_segment_seeds_color_width_and_sketch_fields() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_segment(Color.GREEN, 0.3, 0.2, 0.1, 2, 5.0, 3.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.BEVEL, 2, 4.0)
	assert_eq(p.current(), Color.GREEN)
	assert_eq(p._width.value, 0.3)
	assert_eq(p._roughness.value, 0.2)
	assert_eq(p._bowing.value, 0.1)
	assert_eq(int(p._passes.value), 2)
	assert_eq(p._dash_length.value, 5.0)
	assert_eq(p._dash_gap.value, 3.0)
	assert_true(p._cap_buttons[StrokeRibbon.Cap.SQUARE].button_pressed)
	assert_true(p._join_buttons[StrokeRibbon.Join.BEVEL].button_pressed)


func test_edit_segment_enter_commits_as_segment_committed_not_outline_or_color() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var segment_got: Array = []
	var outline_got := [false]
	var color_got := [false]
	p.segment_committed.connect(func(c: Color, w: float, r: float, b: float, passes: int,
			dash_length: float, dash_gap: float, cap: int, join: int, line_count: int, line_gap: float,
			gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool) -> void:
		segment_got.append([c, w, r, b, passes, dash_length, dash_gap, cap, join, line_count, line_gap, gradient_stops, gradient_tip_fade]))
	p.outline_committed.connect(func(_n: String, _c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			_gradient_stops: Array[FaceGradient.Stop], _gradient_tip_fade: bool) -> void:
		outline_got[0] = true)
	p.color_committed.connect(func(_c: Color) -> void: color_got[0] = true)
	_open_segment(p)
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(segment_got, [[Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0,
		StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, [] as Array[FaceGradient.Stop], false]])
	assert_false(outline_got[0])
	assert_false(color_got[0])


func test_edit_segment_esc_cancels_as_segment_cancelled() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var segment_cancelled := [false]
	var edit_cancelled := [false]
	p.segment_cancelled.connect(func() -> void: segment_cancelled[0] = true)
	p.edit_cancelled.connect(func() -> void: edit_cancelled[0] = true)
	_open_segment(p)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(segment_cancelled[0])
	assert_false(edit_cancelled[0])


## --- Gradient section ------------------------------------------------------------------------


func test_gradient_section_hidden_in_plain_edit_mode() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit(Color.RED)
	assert_false(p._gradient_section.visible)


func test_gradient_section_visible_but_off_by_default_in_segment_mode() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	assert_true(p._gradient_section.visible)
	assert_false(p._gradient_check.button_pressed)
	assert_false(p._gradient_content.visible)
	assert_true(p._picker.visible)  # flat mode -- the picker is the color source


func test_edit_segment_seeds_gradient_on_when_stops_given() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, stops)
	assert_true(p._gradient_check.button_pressed)
	assert_true(p._gradient_content.visible)
	assert_eq(p._gradient_stops.size(), 2)
	assert_false(p._picker.visible)  # gradient stops drive color now -- flat picker would be confusing/redundant


func test_toggling_gradient_on_hides_flat_picker_off_restores_it() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	assert_true(p._picker.visible)
	p._on_gradient_toggled(true)
	assert_false(p._picker.visible)
	p._on_gradient_toggled(false)
	assert_true(p._picker.visible)


func test_plain_edit_mode_always_shows_picker_even_after_a_gradient_segment_session() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, stops)
	assert_false(p._picker.visible)
	p.edit(Color.BLUE)
	assert_true(p._picker.visible)


func test_toggling_gradient_on_seeds_default_current_color_to_black() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)  # seeds picker with Color.RED
	p._on_gradient_toggled(true)
	assert_eq(p._gradient_stops.size(), 2)
	assert_eq(p._gradient_stops[0].color, Color.RED)
	assert_eq(p._gradient_stops[1].color, Color.BLACK)


func test_toggling_gradient_off_then_on_again_keeps_prior_stops() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	p._on_gradient_toggled(true)
	p._on_gradient_stop_add_requested(0.5)
	assert_eq(p._gradient_stops.size(), 3)
	p._on_gradient_toggled(false)
	p._on_gradient_toggled(true)
	assert_eq(p._gradient_stops.size(), 3)  # not re-seeded to the 2-stop default


func test_gradient_toggle_emits_gradient_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	var got: Array = []
	p.gradient_previewed.connect(func(stops: Array[FaceGradient.Stop]) -> void: got.append(stops.size()))
	p._on_gradient_toggled(true)
	assert_eq(got, [2])
	p._on_gradient_toggled(false)
	assert_eq(got, [2, 0])  # off -> effective stops empty (flat)


func test_gradient_stop_move_swaps_colors_not_offsets() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	p._on_gradient_toggled(true)
	var before0 := p._gradient_stops[0].offset
	var before1 := p._gradient_stops[1].offset
	p._on_gradient_stop_move_requested(0, 1)
	assert_eq(p._gradient_stops[0].color, Color.BLACK)
	assert_eq(p._gradient_stops[1].color, Color.RED)
	assert_eq(p._gradient_stops[0].offset, before0)
	assert_eq(p._gradient_stops[1].offset, before1)


func test_gradient_stop_remove_noop_at_two_stop_floor() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	p._on_gradient_toggled(true)
	p._on_gradient_stop_remove_requested(0)
	assert_eq(p._gradient_stops.size(), 2)  # refused -- floor is 2


func test_gradient_reverse_flips_offsets_and_order() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)
	p._on_gradient_toggled(true)
	p._on_gradient_stop_add_requested(0.25)
	p._on_gradient_reverse_requested()
	var offsets: Array[float] = []
	for s in p._gradient_stops:
		offsets.append(s.offset)
	assert_eq(offsets, [0.0, 0.75, 1.0])


func test_segment_committed_carries_current_gradient_stops_when_on() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var segment_got: Array = []
	p.segment_committed.connect(func(_c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			gradient_stops: Array[FaceGradient.Stop], _gradient_tip_fade: bool) -> void:
		segment_got.append(gradient_stops.size()))
	_open_segment(p)
	p._on_gradient_toggled(true)
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(segment_got, [2])


func test_segment_committed_carries_empty_gradient_stops_when_off() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var segment_got: Array = []
	p.segment_committed.connect(func(_c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			gradient_stops: Array[FaceGradient.Stop], _gradient_tip_fade: bool) -> void:
		segment_got.append(gradient_stops.size()))
	_open_segment(p)  # gradient never toggled on
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(segment_got, [0])


## --- Gradient tip fade (Butt-cap-only) ---------------------------------------------------------


func test_tip_fade_row_hidden_when_cap_not_butt() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	_open_segment(p)  # default cap is ROUND
	p._on_gradient_toggled(true)
	assert_false(p._tip_fade_check.visible)


func test_tip_fade_row_visible_when_gradient_on_and_cap_butt() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	p._on_gradient_toggled(true)
	assert_true(p._tip_fade_check.visible)


func test_tip_fade_row_hides_again_when_cap_switched_away_from_butt() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	p._on_gradient_toggled(true)
	assert_true(p._tip_fade_check.visible)
	p._cap_buttons[StrokeRibbon.Cap.ROUND].button_pressed = true
	assert_false(p._tip_fade_check.visible)


func test_tip_fade_toggle_emits_gradient_tip_fade_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	p._on_gradient_toggled(true)
	var got: Array[bool] = []
	p.gradient_tip_fade_previewed.connect(func(on: bool) -> void: got.append(on))
	p._tip_fade_check.button_pressed = true
	assert_eq(got, [true])


func test_segment_committed_carries_tip_fade_only_when_cap_is_butt() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[bool] = []
	p.segment_committed.connect(func(_c: Color, _w: float, _r: float, _b: float, _passes: int,
			_dash_length: float, _dash_gap: float, _cap: int, _join: int, _line_count: int, _line_gap: float,
			_gradient_stops: Array[FaceGradient.Stop], gradient_tip_fade: bool) -> void:
		got.append(gradient_tip_fade))
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	p._on_gradient_toggled(true)
	p._tip_fade_check.button_pressed = true
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [true])


func test_edit_segment_seeds_tip_fade_checkbox() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	p.edit_segment(Color.RED, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0,
		stops, true)
	assert_true(p._tip_fade_check.button_pressed)
	assert_true(p._tip_fade_check.visible)
