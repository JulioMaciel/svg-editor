extends "res://tests/framework/node_test_case.gd"
## ShortcutsSection: refresh() builds one row per ShortcutActions.order() grouped by category
## header, a valid capture emits rebind_requested, a conflicting capture is rejected with no
## emission, Esc cancels an in-progress capture without emitting, and the per-row/bottom Reset
## buttons emit their signals. First real test coverage for this logic (extracted from the
## previously-untested ShortcutsDialog).


func _key_event(keycode: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.pressed = true
	e.keycode = keycode
	return e


func test_refresh_builds_one_row_per_action_with_category_headers() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	s.refresh()
	var cats: Dictionary[String, bool] = {}
	for action in ShortcutActions.order():
		cats[ShortcutActions.category(action)] = true
	assert_eq(s._rows.get_child_count(), ShortcutActions.order().size() + cats.size())


func test_valid_capture_emits_rebind_requested() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	s._start_capture(ShortcutActions.MODE_VERTEX, -1)
	var got: Array = []
	s.rebind_requested.connect(func(a: StringName, c: PackedInt32Array) -> void: got.append([a, c]))
	var consumed := s.handle_key_input(_key_event(KEY_Z))
	assert_true(consumed)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], ShortcutActions.MODE_VERTEX)
	assert_true((got[0][1] as PackedInt32Array).has(KEY_Z))
	assert_eq(s._cap_action, &"")  # capture cleared after a successful bind


func test_conflicting_capture_is_rejected_without_emitting() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	s._start_capture(ShortcutActions.MODE_VERTEX, -1)
	var got: Array = []
	s.rebind_requested.connect(func(a: StringName, c: PackedInt32Array) -> void: got.append([a, c]))
	# KEY_Q is TOOL_ADD_DIAMOND's default -- capturing it for MODE_VERTEX must conflict-reject.
	var consumed := s.handle_key_input(_key_event(KEY_Q))
	assert_true(consumed)
	assert_eq(got.size(), 0)
	assert_eq(s._cap_action, &"")


func test_escape_cancels_capture_without_emitting() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	s._start_capture(ShortcutActions.MODE_VERTEX, -1)
	var got: Array = []
	s.rebind_requested.connect(func(a: StringName, c: PackedInt32Array) -> void: got.append([a, c]))
	var consumed := s.handle_key_input(_key_event(KEY_ESCAPE))
	assert_true(consumed)
	assert_eq(got.size(), 0)
	assert_eq(s._cap_action, &"")


func test_idle_section_does_not_consume_key_input() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	assert_false(s.handle_key_input(_key_event(KEY_Z)))


func test_per_row_reset_button_emits_reset_requested() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	var row := s._make_row(ShortcutActions.MODE_VERTEX)
	var reset_btn := row.get_child(2) as Button
	var got: Array[StringName] = []
	s.reset_requested.connect(func(a: StringName) -> void: got.append(a))
	reset_btn.pressed.emit()
	assert_eq(got, [ShortcutActions.MODE_VERTEX] as Array[StringName])


func test_reset_all_button_emits_reset_all_requested() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	var reset_all_btn := (s.get_child(1) as HBoxContainer).get_child(0) as Button
	var hit := [false]
	s.reset_all_requested.connect(func() -> void: hit[0] = true)
	reset_all_btn.pressed.emit()
	assert_true(hit[0])


## Status text is a signal, not an inline Label, specifically so a long-scrolled owner (like
## SettingsDialog's single shared ScrollContainer) can pin it somewhere always-visible instead of
## it scrolling away with the row list -- see the class docstring.
func test_refresh_emits_hint_status() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	var got: Array[String] = []
	s.status_changed.connect(func(t: String) -> void: got.append(t))
	s.refresh()
	assert_eq(got, [ShortcutsSection.HINT] as Array[String])


func test_start_capture_emits_status_changed() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	var got: Array[String] = []
	s.status_changed.connect(func(t: String) -> void: got.append(t))
	s._start_capture(ShortcutActions.MODE_VERTEX, -1)
	assert_eq(got.size(), 1)
	assert_true(got[0].contains("Vertex mode"))


func test_cancel_capture_clears_in_progress_capture() -> void:
	var s := ShortcutsSection.new()
	_mount(s)
	s.setup(ShortcutMap.new())
	s._start_capture(ShortcutActions.MODE_VERTEX, -1)
	s.cancel_capture()
	assert_eq(s._cap_action, &"")
