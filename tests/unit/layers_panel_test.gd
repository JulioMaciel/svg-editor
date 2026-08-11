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


func _motion(pos: Vector2) -> InputEventMouseMotion:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	return mm


func _right_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	mb.position = pos
	return mb


func _ctrl_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.ctrl_pressed = true
	return mb


func _middle_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_MIDDLE
	mb.pressed = true
	mb.position = pos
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
	row._gui_input(_click(Vector2(row._eye_x() + 2.0, 13.0)))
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
	row._gui_input(_click(Vector2(row._lock_x() + 2.0, 13.0)))
	assert_eq(got, [[id, true]])    # was unlocked by default -> toggles on


## Delete moved to the right-click "Delete Layer" context-menu item (2026-08-07) -- a layer row no
## longer has its own hover-only trash glyph (unlike a shape row, which never did either).
func test_layer_row_has_no_trash_glyph() -> void:
	var row := LayersPanel._Row.new()
	assert_false(row._show_trash())


## Eye/lock no longer reserve the old trash glyph's width now that it's gone (2026-08-07) -- they
## sit flush against the row's right edge instead of leaving a dead gap.
func test_layer_row_eye_and_lock_sit_flush_with_right_edge() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	assert_eq(row._lock_x(), 200.0 - LayersPanel._Row.TRASH_MARGIN - LayersPanel._Row.ICON_W)
	assert_eq(row._eye_x(), 200.0 - LayersPanel._Row.TRASH_MARGIN - LayersPanel._Row.ICON_W * 2.0)


## The color-tag dot moved to its own slot left of the eye icon (no longer sharing/hover-gated
## against the now-gone trash glyph's spot) -- it doesn't overlap the eye icon's rect.
func test_layer_row_color_tag_dot_sits_left_of_eye_icon() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	assert_lt(row._dot_cx(), row._eye_x())


## A row's hover tooltip just repeated the already-visible name -- removed as noise (2026-08-07).
## _draw_content is a plain method (not a real engine _draw() callback), so it's callable directly.
func test_layer_row_draw_content_clears_tooltip() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.tooltip_text = "Some Name"
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "")


func test_shape_row_draw_content_clears_tooltip() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row.tooltip_text = "Some Name"
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "")


func test_group_row_draw_content_clears_tooltip() -> void:
	var row := LayersPanel._GroupRow.new()
	row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	row.tooltip_text = "Some Name"
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "")


func test_delete_layer_context_item_emits_delete_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.add("Top")  # a second layer so deleting the first isn't the last-layer guard
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(1)  # bottom shown last (top-first list)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.delete_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.DELETE)
	assert_eq(got, [id])


func test_delete_layer_disabled_when_it_is_the_only_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.DELETE)))


func test_delete_layer_enabled_when_a_second_layer_exists() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.add("Top")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.DELETE)))


## Deleting a top-level layer with sub-layers would cascade-remove them too -- the guard must clear
## against 1 + its sub-layer count, not just 1, so a lone top-level layer with a sub-layer is still
## correctly treated as "the only content", disabled.
func test_delete_layer_disabled_when_only_layer_has_a_sub_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.add_sub_layer(id)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.DELETE)))


## --- Sub-layers (2026-08-07, one level of nesting only) ------------------------------------------

func test_add_sublayer_context_item_only_on_top_level_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.ADD_SUBLAYER) != -1)


## A sub-layer row's own right-click menu omits "Add Sub-layer" entirely (one level only), rather
## than showing it disabled.
func test_add_sublayer_context_item_absent_on_sub_layer_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.add_sub_layer(id)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand to reveal the sub-layer row
	await _await_frames(1)
	var sub_row: LayersPanel._Row = panel._list.get_child(1)
	sub_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	sub_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._popup.get_item_index(LayersPanel._MenuId.ADD_SUBLAYER), -1)


func test_add_sublayer_context_item_emits_add_sub_layer_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.add_sub_layer_requested.connect(func(pid: int) -> void: got.append(pid))
	panel._on_popup_action(LayersPanel._MenuId.ADD_SUBLAYER)
	assert_eq(got, [id])


## A collapsed top-level layer with a sub-layer still shows just its own row -- same "collapsed by
## default" convention as a layer with plain shapes.
func test_layer_with_sub_layer_shows_chevron_collapsed_by_default() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.add_sub_layer(id)
	panel.refresh(doc, id)
	assert_eq(panel._list.get_child_count(), 1)
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_true(row._has_shapes)  # "has expandable content" -- true here purely from the sub-layer, no shapes


## Expanding the parent reveals the sub-layer row nested one indent step in, right after it.
func test_expanding_layer_reveals_nested_sub_layer_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(id, "Detail")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 2)
	var sub_row: LayersPanel._Row = panel._list.get_child(1)
	assert_eq(sub_row.layer_id, sub)
	assert_eq(sub_row._name, "Detail")
	assert_gt(sub_row._indent, 0.0)


## A sub-layer's own shapes render nested even further in, after the sub-layer row itself, once both
## the parent layer AND the sub-layer are expanded.
func test_expanding_sub_layer_reveals_its_own_shape_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(id)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, sub, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand parent
	await _await_frames(1)
	var sub_row: LayersPanel._Row = panel._list.get_child(1)
	sub_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	sub_row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X + sub_row._indent, 13.0)))  # expand sub-layer
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 3)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(2)
	assert_eq(shape_row.layer_id, sub)
	assert_gt(shape_row._indent, 0.0)  # nested past a bare top-level shape row's indent-0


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
	row.begin_rename()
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
	row.begin_rename()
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


func test_row_right_click_emits_context_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._ctx_row, row)


func test_select_all_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.select_all_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.SELECT_ALL)
	assert_eq(got, [id])


func test_duplicate_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.duplicate_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.DUPLICATE)
	assert_eq(got, [id])


func test_copy_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.copy_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.COPY)
	assert_eq(got, [id])


func test_merge_down_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	doc.layers.add("Top")
	panel.refresh(doc, bottom)
	var row: LayersPanel._Row = panel._list.get_child(1)  # bottom shown last (top-first list)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.merge_down_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.MERGE_DOWN)
	assert_eq(got, [bottom])


func test_move_selection_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.move_selection_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.MOVE_SELECTION)
	assert_eq(got, [id])


func test_opacity_context_item_emits_signal_with_click_pos() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.opacity_requested.connect(func(lid: int, at: Vector2) -> void: got.append([lid, at]))
	panel._on_popup_action(LayersPanel._MenuId.OPACITY)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)


func test_color_tag_context_item_emits_signal_with_click_pos() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.color_tag_requested.connect(func(lid: int, at: Vector2) -> void: got.append([lid, at]))
	panel._on_popup_action(LayersPanel._MenuId.COLOR_TAG)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)


func test_clear_tag_context_item_emits_signal() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.color_tag_cleared.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.CLEAR_TAG)
	assert_eq(got, [id])


func test_merge_down_disabled_when_bottom_most_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.MERGE_DOWN)))


func test_merge_down_enabled_when_layer_below_exists() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	doc.layers.add("Top")
	panel.refresh(doc, bottom)
	var top_row: LayersPanel._Row = panel._list.get_child(0)  # top shown first
	top_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	top_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.MERGE_DOWN)))


func test_clear_tag_disabled_when_no_tag_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.CLEAR_TAG)))


func test_clear_tag_enabled_when_tag_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.set_color_tag(id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.CLEAR_TAG)))


func test_layer_without_shapes_has_no_chevron() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_false(row._has_shapes)
	assert_eq(panel._list.get_child_count(), 1)


func test_layer_with_shape_shows_chevron_collapsed_by_default() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_true(row._has_shapes)
	assert_false(row._shape_expanded)
	assert_eq(panel._list.get_child_count(), 1)  # collapsed -- no shape row yet


func test_chevron_click_expands_and_adds_shape_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)  # refresh() queue_frees old rows -- let them actually leave the tree
	assert_eq(panel._list.get_child_count(), 2)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_eq(shape_row._name, "Shape 1")


func test_chevron_click_again_collapses() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 1)


## Regression: a layer auto-expanded because it owns a canvas-selected shape used to snap back open
## on every subsequent refresh (even one carrying the exact same, unchanged selection), since the
## old code force-set `_expanded[layer_id] = true` unconditionally whenever any shape in it was
## selected -- collapsing it via the chevron never stuck as long as the selection stayed put.
func test_chevron_collapse_sticks_while_same_canvas_selection_persists() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id, [fid], [], [])
	assert_eq(panel._list.get_child_count(), 2)  # auto-expanded to reveal the selected shape row
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # manually collapse it
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 1, "right after chevron click")
	panel.refresh(doc, id, [fid], [], [])  # editor_shell re-refreshing with the SAME selection
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 1, "after re-refresh with same selection")  # must stay collapsed, not snap back open


func test_refresh_auto_expands_layer_and_activates_row_for_canvas_selected_face() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id, [fid], [], [])  # layer starts collapsed -- canvas selection should still reveal it
	assert_eq(panel._list.get_child_count(), 2)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(shape_row._is_active)


func test_refresh_activates_face_row_from_selected_boundary_vertex() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	var f := doc.faces.get_face(fid)
	panel.refresh(doc, id, [], [], [f.loop[0]])  # a lone selected corner vertex, not the face itself
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(shape_row._is_active)


func test_refresh_leaves_shape_row_inactive_when_nothing_selected() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)  # no selection args -- default empty, mirrors a cleared canvas selection
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_false(row._shape_expanded)  # nothing selected -- stays collapsed like before


func test_shape_row_click_emits_shape_select_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_select_requested.connect(func(lid: int, kind: int, seed_id: int) -> void: got.append([lid, kind, seed_id]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_eq(got, [[id, SelectionModel.Kind.FACE, fid]])


func test_shape_row_renameable_but_not_trashable() -> void:
	var shape_row := LayersPanel._ShapeRow.new()
	shape_row.setup(0, SelectionModel.Kind.FACE, 1, "Shape 1", false)
	assert_true(shape_row._rename_enabled())
	assert_false(shape_row._show_trash())


func test_shape_row_eye_click_emits_shape_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_visibility_set.connect(func(kind: int, seed_id: int, on: bool) -> void: got.append([kind, seed_id, on]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._eye_x() + 2.0, 13.0)))
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, false]])   # was visible by default -> toggles off


func test_shape_row_outline_eye_click_emits_shape_outline_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_outline_visibility_set.connect(func(kind: int, seed_id: int, on: bool) -> void: got.append([kind, seed_id, on]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	assert_true(shape_row._has_outline)   # opaque black stroke, width 2 -- a real outline
	shape_row._gui_input(_click(Vector2(shape_row._outline_eye_x() + 2.0, 13.0)))
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, false]])   # was visible by default -> toggles off


func test_shape_row_outline_eye_blank_and_inert_when_no_outline() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.TRANSPARENT, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_outline_visibility_set.connect(func(kind: int, seed_id: int, on: bool) -> void: got.append([kind, seed_id, on]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	assert_false(shape_row._has_outline)
	shape_row._gui_input(_click(Vector2(shape_row._outline_eye_x() + 2.0, 13.0)))
	assert_empty(got)


func test_shape_row_outline_swatch_click_emits_shape_whole_edit_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_whole_edit_requested.connect(func(kind: int, seed_id: int, at: Vector2) -> void: got.append([kind, seed_id, at]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	assert_true(shape_row._has_outline)
	shape_row._gui_input(_click(Vector2(shape_row._outline_x() + 2.0, 13.0)))
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], SelectionModel.Kind.FACE)
	assert_eq(got[0][1], fid)


func test_shape_row_outline_swatch_click_no_op_when_no_outline() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.TRANSPARENT, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_whole_edit_requested.connect(func(kind: int, seed_id: int, at: Vector2) -> void: got.append([kind, seed_id, at]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	assert_false(shape_row._has_outline)
	shape_row._gui_input(_click(Vector2(shape_row._outline_x() + 2.0, 13.0)))
	assert_empty(got)


func test_shape_row_rename_commit_emits_shape_rename_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_rename_requested.connect(func(kind: int, seed_id: int, new_name: String) -> void: got.append([kind, seed_id, new_name]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.begin_rename()
	shape_row._on_rename_submitted("Body")
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, "Body"]])


func test_shape_row_drop_same_kind_emits_shape_reorder_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, id, Color.RED, Color.BLACK, 2)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, id, Color.GREEN, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_reorder_requested.connect(func(lid: int, kind: int, seed_id: int, tkind: int, tseed: int, before: bool) -> void:
		got.append([lid, kind, seed_id, tkind, tseed, before]))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)   # "Shape 2" == f2
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": f1})
	assert_eq(got, [[id, SelectionModel.Kind.FACE, f1, SelectionModel.Kind.FACE, f2, true]])


func test_shape_row_rejects_cross_kind_drop() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, id, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], id, Color.GREEN, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var edge_row: LayersPanel._ShapeRow = panel._list.get_child(2)   # "Shape 2" -- the EDGE-kind row
	edge_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	var face_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	var accepted := edge_row._can_drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": face_row.seed_id})
	assert_false(accepted)


func test_rows_use_larger_font_than_base_panel_row() -> void:
	var layer_row := LayersPanel._Row.new()
	var shape_row := LayersPanel._ShapeRow.new()
	assert_gt(layer_row._font_size(), 13)   # base PanelRow default
	assert_gt(shape_row._font_size(), 13)


func test_shape_row_hover_emits_shape_hover_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_hover_requested.connect(func(kind: int, seed_id: int) -> void: got.append([kind, seed_id]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.mouse_entered.emit()
	assert_eq(got, [[SelectionModel.Kind.FACE, fid]])


func test_shape_row_unhover_emits_shape_hover_cleared() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_hover_cleared.connect(func() -> void: got.append(true))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.mouse_exited.emit()
	assert_eq(got, [true])


## --- Grouping (multi-select + Group/Ungroup context menu + _GroupRow) ------------------------

func _two_lines_expanded(panel: LayersPanel) -> Dictionary:
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	return {"doc": doc, "id": id}


## Regression test for a real drag-and-drop bug: a plain click used to call refresh() synchronously
## (both LayersPanel's own trailing call and, via the select_requested/shape_select_requested/
## group_select_requested signals, editor_shell._refresh_layers()), which frees and recreates every
## row -- including the very row just pressed. That destroys the Control the engine's automatic
## drag-and-drop needs to stay alive (Viewport.gui.mouse_focus) long enough to see a subsequent
## drag-threshold motion and call _get_drag_data on it, so no drag ever visibly started on hold+move.
## Both call sites now defer the rebuild by one idle-frame tick (LayersPanel._deferred_refresh) --
## this asserts the row is still the SAME instance immediately after the press (no synchronous free),
## and that the click's selection still lands once a frame has actually passed.
func test_shape_row_plain_click_does_not_synchronously_rebuild_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	var before_id := row1.get_instance_id()
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	assert_eq(panel._list.get_child(1).get_instance_id(), before_id)
	await _await_frames(1)
	assert_true(panel._selected_shape_keys.size() > 0)  # the click's selection did still take effect


func test_layer_row_plain_click_does_not_synchronously_rebuild_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	var before_id := row.get_instance_id()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	assert_eq(panel._list.get_child(0).get_instance_id(), before_id)


func test_group_row_plain_click_does_not_synchronously_rebuild_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	var before_id := group_row.get_instance_id()
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(group_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._list.get_child(1).get_instance_id(), before_id)


func test_ctrl_click_shape_row_toggles_multi_select_without_selecting() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_lines_expanded(panel)
	await _await_frames(1)
	var got: Array = []
	panel.shape_select_requested.connect(func(lid: int, kind: int, seed_id: int) -> void: got.append([lid, kind, seed_id]))
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	assert_eq(got, [])  # ctrl-click toggles multi-select, never selects on canvas
	assert_eq(panel._selected_shape_keys.size(), 1)
	await _await_frames(1)
	row1 = panel._list.get_child(1)  # refreshed by the toggle
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 0)  # toggling again clears it


## --- Panel multi-select (2026-08-02): plain click selects+highlights, ctrl/shift toggles, a --
## --- layer row is shorthand for all its children, highlighted only when ALL are selected -----

func test_shape_row_plain_click_selects_and_highlights() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var refreshed: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(refreshed._is_active)
	assert_eq(got[-1].size(), 1)
	assert_eq(int(got[-1][0]["kind"]), refreshed.kind)
	assert_eq(int(got[-1][0]["seed_id"]), refreshed.seed_id)


func test_shape_row_plain_click_replaces_previous_multi_select() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_click(Vector2(row2._name_x() + 5.0, 13.0)))  # plain click -- replaces, doesn't add
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	assert_true((panel._list.get_child(2) as LayersPanel._ShapeRow)._is_active)
	assert_false((panel._list.get_child(1) as LayersPanel._ShapeRow)._is_active)


## clear_selection() is the public entry point editor_shell calls when a canvas click lands on
## empty space (via ToolContext.deselected_empty_click) so the panel's own persistent multi-select
## drops too, not just the real canvas SelectionModel -- see CLAUDE.md "left clicking canvas where
## there is nothing ... deselect any layer or shape on the layers panel".
func test_clear_selection_drops_multi_select_and_emits_empty() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	panel.clear_selection()
	assert_eq(panel._selected_shape_keys.size(), 0)
	assert_empty(panel._selected_group_ids)
	assert_empty(panel._selected_layer_ids)
	assert_empty(got[-1])


func test_layer_row_plain_click_selects_all_children_and_highlights_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)  # both lines on this layer
	assert_eq(got[-1].size(), 2)
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)


func test_layer_row_partial_child_selection_leaves_layer_unhighlighted() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var other_layer := doc.layers.add()
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer_id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer_id, Color.BLACK, 1)
	panel.refresh(doc, other_layer)  # a different layer is "active" -- isolates the highlight-from-selection check
	# top-first: other_layer (added later) shows before layer_id
	var row: LayersPanel._Row = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand layer_id
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(2)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))  # only one of the two lines
	await _await_frames(1)
	assert_false((panel._list.get_child(1) as LayersPanel._Row)._is_active)


## Reversed 2026-08-07: a layer row's highlight is now a DIRECT fact (_selected_layer_ids), set only
## by clicking/ctrl-clicking the row itself -- no longer inferred from "are all children still
## selected". Deselecting one of its children (a plain click/ctrl-click on the CHILD row, not the
## layer row) must NOT silently clear the layer row's own highlight anymore.
func test_deselecting_one_child_leaves_layer_still_highlighted() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))  # selects both lines, and becomes the active layer
	await _await_frames(1)
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))  # deselect just one line
	await _await_frames(1)
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)  # still highlighted -- direct fact, not derived


func test_layer_row_ctrl_click_adds_whole_layer_to_existing_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer_a, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer_b, Color.BLACK, 1)
	panel.refresh(doc, layer_a)
	# top-first order: layer_b (added later, higher z) shows before layer_a
	var row_a: LayersPanel._Row = panel._list.get_child(1)
	row_a.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_a._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand layer_a
	await _await_frames(1)
	var shape_a: LayersPanel._ShapeRow = panel._list.get_child(2)
	shape_a.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_a._gui_input(_click(Vector2(shape_a._name_x() + 5.0, 13.0)))  # select layer_a's one line
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	var row_b: LayersPanel._Row = panel._list.get_child(0)
	row_b.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_b._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))  # add whole layer_b too
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)  # layer_a's line AND layer_b's line, both kept
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)  # layer_b's only child selected


func test_empty_layer_row_click_marks_selected_layer_and_highlights() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]  # no shapes at all
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_true(panel._selected_layer_ids.has(id))
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)


func test_group_row_plain_click_selects_group_and_emits_member_seeds() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes2: Array) -> void: got.append(shapes2))
	group_row._gui_input(_click(Vector2(group_row._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_true(panel._selected_group_ids.has(gid))
	assert_eq(got[-1].size(), 2)  # both member lines resolved as seeds
	assert_true((panel._list.get_child(1) as LayersPanel._GroupRow)._is_active)


func test_shape_row_right_click_single_selection_shows_duplicate_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_right_click(Vector2(row1._name_x() + 5.0, 13.0)))
	# only one row selected -- Duplicate/Delete + the Select actions, not Group; EDGE-kind row has no
	# "Select Faces", and its whole-shape action reads "Select Line" not "Select Shape". The line's
	# opaque black/width-1 stroke counts as a real outline, so Remove/Edit Outline both show too.
	assert_eq(panel._shape_popup.item_count, 10)
	assert_eq(panel._shape_popup.get_item_text(0), "Duplicate")
	assert_eq(panel._shape_popup.get_item_text(1), "Delete")
	assert_eq(panel._shape_popup.get_item_text(3), "Select Vertices")
	assert_eq(panel._shape_popup.get_item_text(4), "Select Edges")
	assert_eq(panel._shape_popup.get_item_text(5), "Select Line")
	assert_eq(panel._shape_popup.get_item_text(7), "Set Outline")
	assert_eq(panel._shape_popup.get_item_text(8), "Remove Outline")
	assert_eq(panel._shape_popup.get_item_text(9), "Edit Outline")
	var got: Array = []
	panel.shape_duplicate_requested.connect(func(kind: int, seed_id: int) -> void: got.append([kind, seed_id]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.DUPLICATE)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], row1.kind)
	assert_eq(got[0][1], row1.seed_id)
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after duplicating


func test_shape_row_delete_action_emits_shape_delete_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_right_click(Vector2(row1._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_delete_requested.connect(func(kind: int, seed_id: int) -> void: got.append([kind, seed_id]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.DELETE)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], row1.kind)
	assert_eq(got[0][1], row1.seed_id)
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after deleting


func test_shape_rows_track_is_last_sibling_for_tree_guide() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_lines_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	assert_false(row1._is_last)
	assert_true(row2._is_last)


func test_group_row_is_last_when_sole_top_level_entry() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	assert_true(group_row._is_last)


func test_group_row_not_last_when_a_shape_follows_it() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	# a standalone line not in the group sorts after it (layer_shapes lists EDGE entries after
	# FACE/GROUP ones), so the group itself is no longer the last top-level entry
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], id, Color.BLACK, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	assert_false(group_row._is_last)


func test_group_member_rows_track_is_last_sibling_for_tree_guide() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var gid := TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(44.0, 13.0)))  # CHEVRON_X, expand
	await _await_frames(1)
	var member1: LayersPanel._ShapeRow = panel._list.get_child(2)
	var member2: LayersPanel._ShapeRow = panel._list.get_child(3)
	assert_false(member1._is_last)
	assert_true(member2._is_last)
	assert_eq(gid, group_row.group_id)


func test_shape_row_right_click_face_kind_offers_select_faces_and_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	# opaque black/width-2 stroke counts as a real outline, so Remove/Edit Outline both show too.
	assert_eq(panel._shape_popup.item_count, 11)
	assert_eq(panel._shape_popup.get_item_text(5), "Select Faces")
	assert_eq(panel._shape_popup.get_item_text(6), "Select Shape")
	assert_eq(panel._shape_popup.get_item_text(8), "Set Outline")
	assert_eq(panel._shape_popup.get_item_text(9), "Remove Outline")
	assert_eq(panel._shape_popup.get_item_text(10), "Edit Outline")
	var got: Array = []
	panel.shape_select_kind_requested.connect(func(kind: int, seed_id: int, select_kind: int) -> void: got.append([kind, seed_id, select_kind]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SELECT_FACES)
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, SelectionModel.Kind.FACE]])
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after the action


func test_shape_row_right_click_offers_only_set_outline_when_no_outline() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.TRANSPARENT, 0.0)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._shape_popup.item_count, 9)  # Duplicate/Delete/sep/SelectVertices/SelectEdges/SelectFaces/SelectShape/sep/SetOutline
	assert_eq(panel._shape_popup.get_item_text(8), "Set Outline")


func test_shape_row_set_outline_action_emits_shape_set_outline_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_set_outline_requested.connect(func(kind: int, seed_id: int, at: Vector2) -> void: got.append([kind, seed_id, at]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SET_OUTLINE)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], SelectionModel.Kind.FACE)
	assert_eq(got[0][1], fid)


func test_shape_row_remove_outline_action_emits_shape_remove_outline_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_remove_outline_requested.connect(func(kind: int, seed_id: int) -> void: got.append([kind, seed_id]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.REMOVE_OUTLINE)
	assert_eq(got, [[SelectionModel.Kind.FACE, fid]])


func test_shape_row_edit_outline_action_emits_shape_whole_edit_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_whole_edit_requested.connect(func(kind: int, seed_id: int, at: Vector2) -> void: got.append([kind, seed_id, at]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.EDIT_OUTLINE)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], SelectionModel.Kind.FACE)
	assert_eq(got[0][1], fid)


func test_shape_row_select_shape_action_emits_select_all_sentinel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_select_kind_requested.connect(func(kind: int, seed_id: int, select_kind: int) -> void: got.append([kind, seed_id, select_kind]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SELECT_SHAPE)
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, LayersPanel.SELECT_ALL]])


func test_shape_row_right_click_two_same_layer_lines_emits_group_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_lines_expanded(panel)
	var id: int = s["id"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	row2 = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_right_click(Vector2(row2._name_x() + 5.0, 13.0)))
	assert_eq(panel._shape_popup.item_count, 1)
	assert_eq(panel._shape_popup.get_item_text(0), "Group")
	var got: Array = []
	panel.group_requested.connect(func(lid: int, member_seeds: Array[Dictionary]) -> void: got.append([lid, member_seeds]))
	panel._on_shape_popup_action(0)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)
	assert_size(got[0][1], 2)
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after grouping


func test_shape_row_right_click_mixed_kind_shows_group_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, id, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], id, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, id)[1]["seed_id"]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var face_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	face_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	face_row._gui_input(_ctrl_click(Vector2(face_row._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var edge_row: LayersPanel._ShapeRow = panel._list.get_child(2)
	edge_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	edge_row._gui_input(_ctrl_click(Vector2(edge_row._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	edge_row = panel._list.get_child(2)
	edge_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	edge_row._gui_input(_right_click(Vector2(edge_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._shape_popup.item_count, 1)  # mixed FACE/EDGE selection -- Group is now offered
	assert_eq(panel._shape_popup.get_item_text(0), "Group")
	var got: Array = []
	panel.group_requested.connect(func(lid: int, member_seeds: Array[Dictionary]) -> void: got.append([lid, member_seeds]))
	panel._on_shape_popup_action(0)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)
	var member_seeds: Array = got[0][1]
	assert_size(member_seeds, 2)
	var kinds: Array = []
	for m in member_seeds:
		kinds.append(int(m["kind"]))
	assert_has(kinds, SelectionModel.Kind.FACE)
	assert_has(kinds, SelectionModel.Kind.EDGE)
	var seed_by_kind: Dictionary = {}
	for m in member_seeds:
		seed_by_kind[int(m["kind"])] = int(m["seed_id"])
	assert_eq(seed_by_kind[SelectionModel.Kind.FACE], fid)
	assert_eq(seed_by_kind[SelectionModel.Kind.EDGE], line_eid)


## Regression test: selecting a Group row with a FACE member used to always resolve every member as
## SelectionModel.Kind.EDGE in panel_selection_changed (a hardcoded assumption from when Groups were
## line-only) -- since FaceStore/EdgeStore ids can collide, this silently fed the wrong kind into
## editor_shell's TopologyOps.connected_component call. Now each member's own kind must travel
## through _emit_panel_selection.
func test_group_row_selection_resolves_face_member_with_correct_kind() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], id, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, id)[1]["seed_id"]
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": line_eid},
	]
	TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	group_row._gui_input(_click(Vector2(group_row._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var shapes: Array = got[-1]
	assert_size(shapes, 2)
	var seed_by_kind: Dictionary = {}
	for s in shapes:
		var d: Dictionary = s
		seed_by_kind[int(d["kind"])] = int(d["seed_id"])
	assert_eq(seed_by_kind[SelectionModel.Kind.FACE], fid)
	assert_eq(seed_by_kind[SelectionModel.Kind.EDGE], line_eid)


func test_group_row_appears_and_expands_to_show_indented_members() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "Fence")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	assert_eq(group_row.group_id, gid)
	assert_eq(group_row._name, "Fence")
	assert_eq(panel._list.get_child_count(), 2)  # collapsed -- members not shown yet
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(44.0, 13.0)))  # CHEVRON_X
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 4)  # layer row + group row + 2 member rows
	var member1: LayersPanel._ShapeRow = panel._list.get_child(2)
	var member2: LayersPanel._ShapeRow = panel._list.get_child(3)
	assert_gt(member1._indent, 0.0)
	assert_gt(member2._indent, 0.0)


func test_group_row_eye_click_emits_group_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.group_visibility_set.connect(func(group_id: int, on: bool) -> void: got.append([group_id, on]))
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(group_row._eye_x() + LayersPanel._GroupRow.EYE_W * 0.5, 13.0)))
	assert_eq(got, [[gid, false]])  # was visible by default -> toggles off


func test_group_row_rename_emits_group_rename_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.group_rename_requested.connect(func(group_id: int, new_name: String) -> void: got.append([group_id, new_name]))
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.begin_rename()
	group_row._on_rename_submitted("Perimeter")
	assert_eq(got, [[gid, "Perimeter"]])


func test_group_row_right_click_offers_duplicate_and_ungroup() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._shape_popup.item_count, 2)
	assert_eq(panel._shape_popup.get_item_text(0), "Duplicate")
	assert_eq(panel._shape_popup.get_item_text(1), "Ungroup")


func test_group_row_right_click_ungroup_emits_ungroup_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.ungroup_requested.connect(func(group_id: int) -> void: got.append(group_id))
	panel._on_shape_popup_action(LayersPanel._GroupMenuId.UNGROUP)
	assert_eq(got, [gid])


func test_group_row_right_click_duplicate_emits_group_duplicate_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.group_duplicate_requested.connect(func(group_id: int) -> void: got.append(group_id))
	panel._on_shape_popup_action(LayersPanel._GroupMenuId.DUPLICATE)
	assert_eq(got, [gid])


func test_group_row_lock_click_emits_group_lock_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var gid := TopologyOps.create_group(doc, id, member_seeds, "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.group_lock_set.connect(func(group_id: int, on: bool) -> void: got.append([group_id, on]))
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(group_row._lock_x() + LayersPanel._GroupRow.EYE_W * 0.5, 13.0)))
	assert_eq(got, [[gid, true]])  # was unlocked by default -> toggles on


func test_group_row_drop_shape_emits_shape_group_join_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var gid := TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	# the ungrouped face sorts before the group (layer_shapes lists FACE entries first), so the
	# GroupRow lands at index 2, not 1 -- index 1 is the face's own _ShapeRow
	var group_row: LayersPanel._GroupRow = panel._list.get_child(2)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	var got: Array = []
	panel.shape_group_join_requested.connect(func(kind: int, seed_id: int, group_id: int) -> void: got.append([kind, seed_id, group_id]))
	group_row._drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": fid})
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, gid]])


## Dropping a shape onto one of a Group's own (indented) member rows -- "inside" the group, not on
## its header -- must join the SAME group too, same as dropping on the header row does above. Mixed
## kind on purpose (dragging a FACE onto an EDGE member row): add_to_group has no position concept
## and Groups accept FACE/EDGE freely mixed, so a member row's own kind must NOT gate this the way
## sibling reorder does.
func test_group_member_row_drop_shape_emits_shape_group_join_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	var gid := TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(2)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	group_row._gui_input(_click(Vector2(LayersPanel._GroupRow.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var member_row: LayersPanel._ShapeRow = panel._list.get_child(3)
	member_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	var got: Array = []
	panel.shape_group_join_requested.connect(func(kind: int, seed_id: int, group_id: int) -> void: got.append([kind, seed_id, group_id]))
	var reordered := false
	member_row.reorder_drop.connect(func(_a, _b, _c, _d, _e, _f, _g) -> void: reordered = true)
	assert_true(member_row._can_drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": fid}))
	member_row._drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": fid})
	assert_eq(got, [[SelectionModel.Kind.FACE, fid, gid]])
	assert_false(reordered)


func test_group_row_can_drop_data_accepts_same_layer_shape_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	# the ungrouped face sorts before the group (layer_shapes lists FACE entries first), so the
	# GroupRow lands at index 2, not 1 -- index 1 is the face's own _ShapeRow
	var group_row: LayersPanel._GroupRow = panel._list.get_child(2)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	var accepted := group_row._can_drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "kind": SelectionModel.Kind.FACE, "seed_id": fid})
	assert_true(accepted)
	assert_true(group_row._drop_hover)


func test_group_row_can_drop_data_rejects_different_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], id, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, id)
	TopologyOps.create_group(doc, id, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var group_row: LayersPanel._GroupRow = panel._list.get_child(1)
	group_row.size = Vector2(200.0, LayersPanel._GroupRow.ROW_H)
	# a drag payload claiming a different (nonexistent) layer_id -- _can_drop_data only checks the
	# payload's own layer_id against this row's, doesn't need a real cross-layer doc setup
	var accepted := group_row._can_drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id + 1, "kind": SelectionModel.Kind.FACE, "seed_id": 0})
	assert_false(accepted)
	assert_false(group_row._drop_hover)


func test_standalone_line_row_falls_back_to_line_name_not_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var line_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_eq(line_row._name, "Line 1")


func test_shape_row_middle_click_on_line_emits_shape_whole_edit_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], id, Color.BLACK, 1)
	var seed_id: int = TopologyOps.layer_shapes(doc, id)[0]["seed_id"]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_whole_edit_requested.connect(func(kind: int, sid: int, at: Vector2) -> void: got.append([kind, sid, at]))
	var line_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	line_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	line_row._gui_input(_middle_click(Vector2(line_row._name_x() + 5.0, 13.0)))
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], SelectionModel.Kind.EDGE)
	assert_eq(got[0][1], seed_id)


func test_shape_row_middle_click_on_face_does_not_emit_shape_whole_edit_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_whole_edit_requested.connect(func(kind: int, sid: int, at: Vector2) -> void: got.append([kind, sid, at]))
	var face_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	face_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	face_row._gui_input(_middle_click(Vector2(face_row._name_x() + 5.0, 13.0)))
	assert_eq(got, [])


## --- Cross-session persistence (set_asset_key/rekey_asset/_persist_state) ---------------------
## Settings is isolated to a throwaway temp config per test (node_test_case -> settings_test_case),
## so these round-trip through the real ConfigFile read/write path without touching user://settings.cfg.

func test_set_asset_key_defaults_to_empty_state_for_unknown_key() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel.set_asset_key("never/seen")
	assert_empty(panel._expanded)
	assert_empty(panel._selected_shape_keys)


func test_chevron_expand_persists_across_panel_instances() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.set_asset_key("assets/thing")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 2)  # expanded

	var panel2 := LayersPanel.new()
	_mount(panel2)
	panel2.set_asset_key("assets/thing")  # a fresh instance, same asset key -- simulates reopening after restart
	panel2.refresh(doc, id)
	assert_eq(panel2._list.get_child_count(), 2)


func test_shape_selection_persists_and_reemits_on_load() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.set_asset_key("assets/thing")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	await _await_frames(1)

	var panel2 := LayersPanel.new()
	_mount(panel2)
	var got: Array = []
	panel2.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	panel2.set_asset_key("assets/thing")  # loading state re-emits the restored selection immediately
	assert_eq(got.size(), 1)
	assert_eq(got[0].size(), 1)
	assert_eq(int(got[0][0]["kind"]), SelectionModel.Kind.FACE)
	assert_eq(int(got[0][0]["seed_id"]), fid)
	panel2.refresh(doc, id)
	var restored_row: LayersPanel._ShapeRow = panel2._list.get_child(1)
	assert_true(restored_row._is_active)


func test_rekey_asset_moves_state_without_reloading() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED, Color.BLACK, 2)
	panel.set_asset_key("old/key")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	panel.rekey_asset("new/key")  # e.g. the asset was renamed via the FileSystem dock

	var panel2 := LayersPanel.new()
	_mount(panel2)
	panel2.set_asset_key("new/key")
	panel2.refresh(doc, id)
	assert_eq(panel2._list.get_child_count(), 2)  # expand state followed the rename, not left behind under the old key
