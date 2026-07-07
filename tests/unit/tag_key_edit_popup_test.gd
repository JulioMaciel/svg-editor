extends "res://tests/framework/node_test_case.gd"
## TagKeyEditPopup: add/delete a value (existing behavior, locked in), plus inline value rename —
## double-click a value's label swaps it for a LineEdit seeded with the old text; Enter/blur commits
## (empty/unchanged is a no-op), Escape cancels back to the label.


func _dbl_click() -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.double_click = true
	return mb


func _esc() -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.pressed = true
	return k


## Locates the inline rename LineEdit among `row`'s children by type — robust regardless of the
## row's internal child ordering (the production code reorders children for visual placement).
func _line_edit(row: HBoxContainer) -> LineEdit:
	for c in row.get_children():
		if c is LineEdit:
			return c
	return null


func test_add_value_emits_value_add_requested() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray())
	var got: Array[String] = []
	p.value_add_requested.connect(func(v: String) -> void: got.append(v))
	p._new_edit.text_submitted.emit("north")
	assert_eq(got, ["north"] as Array[String])


func test_delete_button_emits_value_delete_requested() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray(["north"]))
	var got: Array[String] = []
	p.value_delete_requested.connect(func(v: String) -> void: got.append(v))
	var row: HBoxContainer = p._values_box.get_child(0)
	var del_btn: Button = row.get_child(1)
	del_btn.pressed.emit()
	assert_eq(got, ["north"] as Array[String])


func test_double_click_label_begins_rename_with_lineedit_seeded() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray(["north"]))
	var row: HBoxContainer = p._values_box.get_child(0)
	var lbl: Label = row.get_child(0)
	lbl.gui_input.emit(_dbl_click())
	assert_false(lbl.visible)
	var edit_ctrl := _line_edit(row)
	assert_not_null(edit_ctrl)
	assert_eq(edit_ctrl.text, "north")
	edit_ctrl.text_submitted.emit("north")  # resolve the session so it doesn't dangle past test end


func test_submitting_new_text_emits_value_rename_requested() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray(["north"]))
	var row: HBoxContainer = p._values_box.get_child(0)
	var lbl: Label = row.get_child(0)
	lbl.gui_input.emit(_dbl_click())
	var got: Array = []
	p.value_rename_requested.connect(func(old_value: String, new_value: String) -> void: got.append([old_value, new_value]))
	var edit_ctrl := _line_edit(row)
	assert_not_null(edit_ctrl)
	edit_ctrl.text_submitted.emit("up")
	assert_eq(got, [["north", "up"]])


func test_submitting_empty_or_unchanged_text_does_not_emit() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray(["north"]))
	var row: HBoxContainer = p._values_box.get_child(0)
	var lbl: Label = row.get_child(0)
	lbl.gui_input.emit(_dbl_click())
	var got: Array = []
	p.value_rename_requested.connect(func(old_value: String, new_value: String) -> void: got.append([old_value, new_value]))
	var edit_ctrl := _line_edit(row)
	assert_not_null(edit_ctrl)
	edit_ctrl.text_submitted.emit("north")
	assert_empty(got)
	assert_true(lbl.visible)  # restored since nothing changed


func test_escape_cancels_without_emitting() -> void:
	var p := TagKeyEditPopup.new()
	_mount(p)
	p.edit("facing", PackedStringArray(["north"]))
	var row: HBoxContainer = p._values_box.get_child(0)
	var lbl: Label = row.get_child(0)
	lbl.gui_input.emit(_dbl_click())
	var got: Array = []
	p.value_rename_requested.connect(func(old_value: String, new_value: String) -> void: got.append([old_value, new_value]))
	var edit_ctrl := _line_edit(row)
	assert_not_null(edit_ctrl)
	edit_ctrl.gui_input.emit(_esc())
	edit_ctrl.focus_exited.emit()
	assert_empty(got)
	assert_true(lbl.visible)
