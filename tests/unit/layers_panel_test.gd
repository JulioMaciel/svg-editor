extends "res://tests/framework/node_test_case.gd"
## LayersPanel: refresh builds top-first rows; row hit-areas (eye/lock/name) forward to the panel's
## intent signals with the right layer id; a drop converts the top-first UI slot to a bottom-first
## LayerStore index; rename can be committed or Esc-cancelled.


func _click(pos: Vector2, double: bool = false) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.double_click = double
	return mb


func test_refresh_builds_rows_top_first() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	assert_eq(panel._list.get_child_count(), 2)
	var first: LayersPanel._Row = panel._list.get_child(0)
	var second: LayersPanel._Row = panel._list.get_child(1)
	assert_eq(first.layer_id, top)     # top of z-order shown first
	assert_eq(second.layer_id, bottom)


func test_eye_click_emits_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var got: Array = []
	panel.visibility_set.connect(func(lid: int, on: bool) -> void: got.append([lid, on]))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.EYE_X + 2.0, 13.0)))
	assert_eq(got, [[id, false]])   # was visible by default -> toggles off


func test_lock_click_emits_lock_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var got: Array = []
	panel.lock_set.connect(func(lid: int, on: bool) -> void: got.append([lid, on]))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.LOCK_X + 2.0, 13.0)))
	assert_eq(got, [[id, true]])    # was unlocked by default -> toggles on


func test_trash_click_emits_delete_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var got: Array[int] = []
	panel.delete_requested.connect(func(lid: int) -> void: got.append(lid))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(row.size.x - 8.0, 13.0)))
	assert_eq(got, [id])


func test_name_click_emits_select_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var got: Array[int] = []
	panel.select_requested.connect(func(lid: int) -> void: got.append(lid))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	assert_eq(got, [id])


func test_rename_commit_emits_rename_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var got: Array = []
	panel.rename_requested.connect(func(lid: int, name: String) -> void: got.append([lid, name]))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row._begin_rename()
	row._on_rename_submitted("Outline")
	assert_eq(got, [[id, "Outline"]])


func test_rename_esc_cancels_without_emitting() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var emitted := false
	panel.rename_requested.connect(func(_lid: int, _name: String) -> void: emitted = true)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row._begin_rename()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	row._on_rename_input(esc)
	row._on_rename_blur()
	assert_false(emitted)
	assert_false(row._renaming)


func test_drop_before_top_layer_emits_top_store_index() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var c := doc.layers.add("C")
	# store bottom->top: [a, b, c]; UI top-first: [c, b, a]
	panel.refresh(doc, c)
	var got: Array = []
	panel.reorder_requested.connect(func(lid: int, to_index: int) -> void: got.append([lid, to_index]))
	var top_row: LayersPanel._Row = panel._list.get_child(0)   # row for c
	top_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	# drop "a" onto the top row, in its upper half -> a becomes the new topmost (store index 2)
	top_row._drop_data(Vector2(10.0, 2.0), {"layer_row_id": a})
	assert_eq(got, [[a, 2]])


func test_drop_after_middle_layer_emits_matching_store_index() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var c := doc.layers.add("C")
	# store bottom->top: [a, b, c]; UI top-first: [c, b, a]
	panel.refresh(doc, c)
	var got: Array = []
	panel.reorder_requested.connect(func(lid: int, to_index: int) -> void: got.append([lid, to_index]))
	var mid_row: LayersPanel._Row = panel._list.get_child(1)   # row for b
	mid_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	# drop "c" onto the middle row, in its lower half -> c ends up just under b (store index 1)
	mid_row._drop_data(Vector2(10.0, 24.0), {"layer_row_id": c})
	assert_eq(got, [[c, 1]])
