extends "res://tests/framework/node_test_case.gd"
## TagAssignPopup: selecting an existing value emits value_assigned; selecting the trailing
## "+ New value…" sentinel does not, and instead swaps that row's dropdown for a LineEdit whose
## submission emits new_value_requested (or restores the dropdown on an empty/cancelled submit);
## refresh() rebuilds the row list from the current schema/tags without needing edit()'s
## repositioning.


func _schema_with_facing(values: Array[String] = []) -> TagSchema:
	var s := TagSchema.new()
	s.add_key("facing")
	for v in values:
		s.add_value("facing", v)
	return s


func _row(p: TagAssignPopup, i: int) -> HBoxContainer:
	return p._list.get_child(i)


func test_selecting_existing_value_emits_value_assigned() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north", "south"])
	p.edit(schema, {})
	var got: Array = []
	p.value_assigned.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var opt: OptionButton = _row(p, 0).get_child(1)
	var south_idx := -1
	for i in range(opt.item_count):
		if opt.get_item_metadata(i) == "south":
			south_idx = i
	opt.select(south_idx)
	opt.item_selected.emit(south_idx)
	assert_eq(got, [["facing", "south"]])


func test_selecting_add_sentinel_does_not_emit_value_assigned() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.value_assigned.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var opt: OptionButton = _row(p, 0).get_child(1)
	var add_idx := opt.item_count - 1
	opt.select(add_idx)
	opt.item_selected.emit(add_idx)
	assert_empty(got)


func test_submitting_inline_add_emits_new_value_requested() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_value_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var row := _row(p, 0)
	var opt: OptionButton = row.get_child(1)
	var add_idx := opt.item_count - 1
	opt.select(add_idx)
	opt.item_selected.emit(add_idx)
	var line_edit: LineEdit = row.get_child(row.get_child_count() - 1)
	line_edit.text = "east"
	line_edit.text_submitted.emit("east")
	assert_eq(got, [["facing", "east"]])


func test_empty_submit_restores_dropdown_without_emitting() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	var got: Array = []
	p.new_value_requested.connect(func(key: String, value: String) -> void: got.append([key, value]))
	var row := _row(p, 0)
	var opt: OptionButton = row.get_child(1)
	var add_idx := opt.item_count - 1
	opt.select(add_idx)
	opt.item_selected.emit(add_idx)
	var line_edit: LineEdit = row.get_child(row.get_child_count() - 1)
	line_edit.text_submitted.emit("")
	assert_empty(got)
	assert_true(opt.visible)


func test_refresh_rebuilds_rows_from_current_schema() -> void:
	var p := TagAssignPopup.new()
	_mount(p)
	var schema := _schema_with_facing(["north"])
	p.edit(schema, {})
	assert_eq(p._list.get_child_count(), 1)
	schema.add_key("equip")
	p.refresh()
	await _await_frames()  # _rebuild_rows() queue_free()s the stale row — let it actually clear
	assert_eq(p._list.get_child_count(), 2)
