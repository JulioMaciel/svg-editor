extends "res://tests/framework/node_test_case.gd"
## TagAssignPopup: clicking a value pill emits value_assigned; clicking the already-assigned pill
## again clears it; the "↺ inherit" link clears an own override; the trailing "+" pill swaps to a
## LineEdit whose submission emits new_value_requested; the bottom "+ New tag type…" row swaps to
## two LineEdits whose submission emits new_key_requested; refresh() rebuilds the row list from the
## current schema/tags without needing edit()'s repositioning.


func _schema_with_facing(values: Array[String] = []) -> TagSchema:
	var s := TagSchema.new()
	s.add_key("facing")
	for v in values:
		s.add_value("facing", v)
	return s


## Row `i`'s value-pill flow (an HFlowContainer, child 1 of the per-key VBoxContainer — child 0 is
## the header row with the key label + optional revert link).
func _flow(p: TagAssignPopup, i: int) -> HFlowContainer:
	return p._list.get_child(i).get_child(1)


func _header(p: TagAssignPopup, i: int) -> HBoxContainer:
	return p._list.get_child(i).get_child(0)


func test_clicking_value_pill_emits_value_assigned() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north", "south"])
	p.edit(schema, {})
	var got: Array = []
	p.value_assigned.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var south_btn: Button = _flow(p, 0).get_child(1)
	south_btn.pressed.emit()
	assert_eq(got, [["facing", "south"]])


func test_clicking_already_assigned_pill_clears_it() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north", "south"])
	p.edit(schema, {"facing": "south"})
	var got: Array = []
	p.value_assigned.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var south_btn: Button = _flow(p, 0).get_child(1)
	south_btn.pressed.emit()
	assert_eq(got, [["facing", ""]])


func test_revert_link_shown_only_with_own_override_and_inherited_value() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north", "south"])
	p.edit(schema, {"facing": "south"}, Vector2(-1, -1), {"facing": "north"})
	assert_eq(_header(p, 0).get_child_count(), 2)  # label + revert link
	var got: Array = []
	p.value_assigned.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var revert: Button = _header(p, 0).get_child(1)
	revert.pressed.emit()
	assert_eq(got, [["facing", ""]])


func test_no_revert_link_without_own_override() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {}, Vector2(-1, -1), {"facing": "north"})
	assert_eq(_header(p, 0).get_child_count(), 1)  # label only


func test_submitting_inline_add_value_emits_new_value_requested() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_value_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var flow := _flow(p, 0)
	var add_btn: Button = flow.get_child(flow.get_child_count() - 1)
	add_btn.pressed.emit()
	var line_edit: LineEdit = flow.get_child(flow.get_child_count() - 1)
	line_edit.text = "east"
	line_edit.text_submitted.emit("east")
	assert_eq(got, [["facing", "east"]])


func test_empty_submit_restores_add_value_pill_without_emitting() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_value_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var flow := _flow(p, 0)
	var add_btn: Button = flow.get_child(flow.get_child_count() - 1)
	add_btn.pressed.emit()
	var line_edit: LineEdit = flow.get_child(flow.get_child_count() - 1)
	line_edit.text_submitted.emit("")
	assert_empty(got)
	assert_true(add_btn.visible)


func test_submitting_new_tag_type_emits_new_key_requested() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_key_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var add_type_btn: Button = p._list.get_child(p._list.get_child_count() - 1)
	add_type_btn.pressed.emit()
	var row: HBoxContainer = p._list.get_child(p._list.get_child_count() - 1)
	var key_edit: LineEdit = row.get_child(0)
	var value_edit: LineEdit = row.get_child(1)
	key_edit.text = "equip"
	value_edit.text = "sword"
	value_edit.text_submitted.emit("sword")
	assert_eq(got, [["equip", "sword"]])


func test_new_tag_type_with_empty_key_does_not_emit() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_key_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var add_type_btn: Button = p._list.get_child(p._list.get_child_count() - 1)
	add_type_btn.pressed.emit()
	var row: HBoxContainer = p._list.get_child(p._list.get_child_count() - 1)
	var value_edit: LineEdit = row.get_child(1)
	value_edit.text_submitted.emit("")
	assert_empty(got)
	# reverted back to the idle "+ New tag type…" button
	assert_true(p._list.get_child(p._list.get_child_count() - 1) is Button)


func test_refresh_rebuilds_rows_from_current_schema() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	assert_eq(p._list.get_child_count(), 2)  # facing row + add-type button
	schema.add_key("equip")
	p.refresh()
	await _await_frames()  # _rebuild_rows() queue_free()s the stale rows — let it actually clear
	assert_eq(p._list.get_child_count(), 3)  # facing row + equip row + add-type button
