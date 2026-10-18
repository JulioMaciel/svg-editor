extends "res://tests/framework/node_test_case.gd"
## FocusHandback: Enter / Esc / a slider drag release keyboard focus so the canvas shortcuts work again.


func test_enter_in_a_line_edit_releases_focus() -> void:
	var le := LineEdit.new()
	_mount(le)
	FocusHandback.wire(le)
	le.grab_focus()
	assert_true(le.has_focus())
	le.text_submitted.emit("1")
	assert_false(le.has_focus())


func test_esc_in_a_line_edit_releases_focus_and_is_consumed() -> void:
	var le := LineEdit.new()
	_mount(le)
	FocusHandback.wire(le)
	le.grab_focus()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	le.gui_input.emit(esc)
	assert_false(le.has_focus())


func test_other_keys_keep_focus() -> void:
	var le := LineEdit.new()
	_mount(le)
	FocusHandback.wire(le)
	le.grab_focus()
	var k := InputEventKey.new()
	k.keycode = KEY_A
	k.pressed = true
	le.gui_input.emit(k)
	assert_true(le.has_focus())


func test_a_finished_slider_drag_releases_focus() -> void:
	var s := HSlider.new()
	_mount(s)
	FocusHandback.wire(s)
	s.grab_focus()
	assert_true(s.has_focus())
	s.drag_ended.emit(true)
	assert_false(s.has_focus())


func test_a_spinbox_editor_selects_all_on_focus_but_a_plain_line_edit_does_not() -> void:
	var spin := SpinBox.new()
	_mount(spin)
	FocusHandback.wire(spin.get_line_edit())
	assert_true(spin.get_line_edit().select_all_on_focus)
	var le := LineEdit.new()
	_mount(le)
	FocusHandback.wire(le)
	assert_false(le.select_all_on_focus)
