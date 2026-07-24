extends "res://tests/framework/node_test_case.gd"
## PreviewDock: row seeding from persisted state, add/remove rows, per-scale texture fan-out +
## caching, render-scale aggregation, and states_changed emission timing (silent on set_states,
## emitted on add/remove/row-edit).


func _dock() -> PreviewDock:
	return _mount(PreviewDock.new())


func test_set_states_seeds_one_row_per_entry() -> void:
	var d := _dock()
	d.set_states([{"zoom": 2, "rings": 1, "scale": 1}, {"zoom": 8, "rings": 0, "scale": 4}])
	assert_eq(d._rows.size(), 2)
	assert_eq(d.get_states(), [{"zoom": 2, "rings": 1, "scale": 1}, {"zoom": 8, "rings": 0, "scale": 4}])


func test_set_states_with_empty_array_seeds_default_rows() -> void:
	var d := _dock()
	d.set_states([], 32)
	var expected := PreviewDefaults.states_for(32)
	assert_eq(d._rows.size(), expected.size())
	assert_eq(d.get_states(), expected)


func test_set_states_with_empty_array_adapts_zoom_to_canvas_cells() -> void:
	var d := _dock()
	d.set_states([], 64)
	assert_eq(d.get_states(), [
		{"zoom": 4, "rings": 0, "scale": 1},
		{"zoom": 2, "rings": 0, "scale": 2},
		{"zoom": 1, "rings": 0, "scale": 4},
	])


func test_set_states_with_missing_scale_key_defaults_to_one() -> void:
	var d := _dock()
	d.set_states([{"zoom": 2, "rings": 1}])  # legacy state predating the Resolution control
	assert_eq(d.get_states(), [{"zoom": 2, "rings": 1, "scale": 1}])


func test_set_states_does_not_emit_states_changed() -> void:
	var d := _dock()
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d.set_states([{"zoom": 2, "rings": 1, "scale": 1}])
	assert_empty(got)


func test_add_button_appends_row_and_emits_states_changed() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d._add_btn.pressed.emit()
	assert_eq(d._rows.size(), 2)
	assert_eq(got.size(), 1)
	assert_eq((got[0] as Array).size(), 2)


func test_row_view_change_emits_states_changed_with_updated_state() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d._rows[0]._zoom_menu.id_pressed.emit(4)
	assert_eq(got, [[{"zoom": 4, "rings": 0, "scale": 1}]])


func test_single_row_close_button_stays_hidden() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	assert_false(d._rows[0]._close_btn.visible)


func test_adding_second_row_makes_both_closable() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	d._add_btn.pressed.emit()
	for row in d._rows:
		assert_true(row._close_btn.visible)


func test_close_requested_removes_row_and_emits_states_changed() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}, {"zoom": 2, "rings": 1, "scale": 1}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	var first := d._rows[0]
	first.close_requested.emit()
	assert_eq(d._rows.size(), 1)
	assert_eq(got, [[{"zoom": 2, "rings": 1, "scale": 1}]])


func test_close_requested_on_last_remaining_row_is_ignored() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d._rows[0].close_requested.emit()
	assert_eq(d._rows.size(), 1)
	assert_empty(got)


func test_set_texture_for_scale_forwards_only_to_rows_at_that_scale() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}, {"zoom": 1, "rings": 0, "scale": 4}])
	var tex1 := ImageTexture.new()
	d.set_texture_for_scale(1, tex1, 32)
	assert_eq(d._rows[0]._frame_px, 32)
	assert_eq(d._rows[1]._frame_px, 0)
	var tex4 := ImageTexture.new()
	d.set_texture_for_scale(4, tex4, 128)
	assert_eq(d._rows[1]._frame_px, 128)


func test_new_row_added_after_set_texture_gets_cached_texture_at_matching_scale() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var tex := ImageTexture.new()
	d.set_texture_for_scale(1, tex, 32)
	d._add_btn.pressed.emit()
	assert_eq(d._rows[1]._frame_px, 32)


func test_get_render_scales_dedupes_across_rows() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}, {"zoom": 2, "rings": 0, "scale": 1}, {"zoom": 1, "rings": 0, "scale": 4}])
	assert_eq(d.get_render_scales(), [1, 4])


func test_set_nearest_filter_applies_to_existing_rows() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}, {"zoom": 2, "rings": 0, "scale": 1}])
	d.set_nearest_filter(true)
	for row in d._rows:
		assert_eq(row._tiled.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)


func test_set_nearest_filter_applies_to_rows_added_afterward() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	d.set_nearest_filter(true)
	d._add_btn.pressed.emit()
	assert_eq(d._rows[1]._tiled.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)


func test_set_texture_for_scale_forwards_light_tex_through_cache() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var light_tex := ImageTexture.new()
	d.set_texture_for_scale(1, ImageTexture.new(), 32, null, null, light_tex)
	assert_eq(d._rows[0]._tiled._light_tex, light_tex)


func test_row_switching_to_cached_scale_shows_it_immediately_without_new_render() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0, "scale": 1}])
	var tex4 := ImageTexture.new()
	d.set_texture_for_scale(4, tex4, 128)
	d._rows[0]._resolution_menu.id_pressed.emit(4)
	assert_eq(d._rows[0]._frame_px, 128)
