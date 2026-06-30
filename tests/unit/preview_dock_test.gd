extends "res://tests/framework/node_test_case.gd"
## PreviewDock: row seeding from persisted state, add/remove rows, texture fan-out, and
## states_changed emission timing (silent on set_states, emitted on add/remove/row-edit).


func _dock() -> PreviewDock:
	return _mount(PreviewDock.new())


func test_set_states_seeds_one_row_per_entry() -> void:
	var d := _dock()
	d.set_states([{"zoom": 2, "rings": 1}, {"zoom": 8, "rings": 0}])
	assert_eq(d._rows.size(), 2)
	assert_eq(d.get_states(), [{"zoom": 2, "rings": 1}, {"zoom": 8, "rings": 0}])


func test_set_states_with_empty_array_seeds_one_default_row() -> void:
	var d := _dock()
	d.set_states([])
	assert_eq(d._rows.size(), 1)
	assert_eq(d.get_states(), [{"zoom": SettingsKeys.DEFAULT_PREVIEW_ZOOM, "rings": SettingsKeys.DEFAULT_PREVIEW_RINGS}])


func test_set_states_does_not_emit_states_changed() -> void:
	var d := _dock()
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d.set_states([{"zoom": 2, "rings": 1}])
	assert_empty(got)


func test_add_button_appends_row_and_emits_states_changed() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d._add_btn.pressed.emit()
	assert_eq(d._rows.size(), 2)
	assert_eq(got.size(), 1)
	assert_eq((got[0] as Array).size(), 2)


func test_row_view_change_emits_states_changed_with_updated_state() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	(d._rows[0]._zoom_buttons[4] as Button).pressed.emit()
	assert_eq(got, [[{"zoom": 4, "rings": 0}]])


func test_single_row_close_button_stays_hidden() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	assert_false(d._rows[0]._close_btn.visible)


func test_adding_second_row_makes_both_closable() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	d._add_btn.pressed.emit()
	for row in d._rows:
		assert_true(row._close_btn.visible)


func test_close_requested_removes_row_and_emits_states_changed() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}, {"zoom": 2, "rings": 1}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	var first := d._rows[0]
	first.close_requested.emit()
	assert_eq(d._rows.size(), 1)
	assert_eq(got, [[{"zoom": 2, "rings": 1}]])


func test_close_requested_on_last_remaining_row_is_ignored() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	var got: Array = []
	d.states_changed.connect(func(s: Array[Dictionary]) -> void: got.append(s))
	d._rows[0].close_requested.emit()
	assert_eq(d._rows.size(), 1)
	assert_empty(got)


func test_set_texture_forwards_to_every_row() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}, {"zoom": 2, "rings": 0}])
	var tex := ImageTexture.new()
	d.set_texture(tex, 32)
	for row in d._rows:
		assert_eq(row._frame_px, 32)


func test_new_row_added_after_set_texture_gets_current_texture() -> void:
	var d := _dock()
	d.set_states([{"zoom": 1, "rings": 0}])
	var tex := ImageTexture.new()
	d.set_texture(tex, 32)
	d._add_btn.pressed.emit()
	assert_eq(d._rows[1]._frame_px, 32)
