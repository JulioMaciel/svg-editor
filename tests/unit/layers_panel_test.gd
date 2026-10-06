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


func _alt_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.alt_pressed = true
	return mb


func _shift_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.shift_pressed = true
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


## Eye-clicking one row of a 2+ multi-selected layer set applies the toggle to every selected layer
## at once (visibility_batch_set), not just the row under the mouse -- and the plain single-layer
## signal must NOT also fire. Ctrl-click (not a plain click) is this panel's layer multi-select
## gesture, see _on_layer_row_multi_toggle.
func test_layer_row_eye_click_with_multi_select_emits_visibility_batch_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	var row_top: LayersPanel._Row = panel._list.get_child(0)
	row_top.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_top._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	var row_bottom: LayersPanel._Row = panel._list.get_child(1)
	row_bottom.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_bottom._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_layer_ids.size(), 2)
	var batch_got: Array = []
	panel.visibility_batch_set.connect(func(ids: Array, on: bool) -> void: batch_got.append([ids, on]))
	var single_got: Array = []
	panel.visibility_set.connect(func(lid: int, on: bool) -> void: single_got.append([lid, on]))
	var eye_row: LayersPanel._Row = panel._list.get_child(0)
	eye_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	eye_row._gui_input(_click(Vector2(eye_row._eye_x() + 2.0, 13.0)))
	assert_empty(single_got)
	assert_eq(batch_got.size(), 1)
	assert_eq(batch_got[0][1], false)
	var ids: Array = batch_got[0][0]
	assert_eq(ids.size(), 2)
	assert_true(ids.has(top))
	assert_true(ids.has(bottom))


func test_row_eye_hover_tooltip_hints_ctrl_click_and_right_click_elsewhere_falls_back() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	var tip := row._get_tooltip(Vector2(row._eye_x() + 2.0, 13.0))
	assert_contains(tip, "Ctrl+click")  # the solo gesture is discoverable from the eye
	assert_contains(tip, "preview alpha")  # ... next to the right-click one it always had
	assert_eq(row._get_tooltip(Vector2(60.0, 13.0)), row.tooltip_text)  # elsewhere on the row -- unchanged


## Ctrl+click on a layer row's eye keeps it visible and hides everything else: it asks for the solo with
## the clicked layer, flips nothing locally and never reports a plain toggle.
func test_layer_row_eye_ctrl_click_asks_for_a_solo_not_a_toggle() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], lines: Array[int]) -> void:
		solo_got.append([layers, shapes, lines]))
	var toggled: Array = []
	panel.visibility_set.connect(func(lid: int, on: bool) -> void: toggled.append([lid, on]))
	panel.visibility_batch_set.connect(func(ids: Array, on: bool) -> void: toggled.append([ids, on]))
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_ctrl_click(Vector2(row._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got, [[[top], [], []]])
	assert_empty(toggled)
	assert_true(row._visible_on)  # the shell's refresh redraws every eye; the row never flips ahead of it
	assert_ne(bottom, top)


## A layer in a 2+ layer multi-select takes the rest of it along: all of them stay visible, the clicked first.
func test_layer_row_eye_ctrl_click_keeps_every_selected_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var mid := doc.layers.add("Mid")
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	var row_top: LayersPanel._Row = panel._list.get_child(0)
	row_top.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_top._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	var row_bottom: LayersPanel._Row = panel._list.get_child(2)
	row_bottom.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_bottom._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_layer_ids.size(), 2)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], _shapes: Array[int], _lines: Array[int]) -> void:
		solo_got.append(layers))
	var eye_row: LayersPanel._Row = panel._list.get_child(2)
	eye_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	eye_row._gui_input(_ctrl_click(Vector2(eye_row._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got, [[bottom, top]])  # the clicked one first, the unselected middle layer left out
	assert_false(solo_got[0].has(mid))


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


func test_shape_row_tint_target_sets_explanatory_tooltip() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row.setup(0, 1, "skin", false, false, true)
	row._draw_content(13.0)
	assert_contains(row.tooltip_text, "Tint target")


## --- Component/Instance row badges (.claude/docs/COMPONENTS.md) ----------------------------------

func test_layer_row_component_badge_sets_explanatory_tooltip() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.setup(0, "eye", true, false, false, Color(0, 0, 0, 0), false, false, true, false, false)
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "Component")


func test_layer_row_instance_badge_tooltip_reflects_lock_state() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.setup(0, "eye instance", true, false, false, Color(0, 0, 0, 0), false, false, false, true, false)
	row._draw_content(13.0)
	assert_contains(row.tooltip_text, "locked")
	row.setup(0, "eye instance", true, false, false, Color(0, 0, 0, 0), false, false, false, true, true)
	row._draw_content(13.0)
	assert_contains(row.tooltip_text, "unlocked")


func test_layer_row_plain_layer_has_no_badge_tooltip() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.setup(0, "plain", true, false, false)
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "")


## --- Side tag row badge (LayerData.side / FaceData.side) ------------------------------------------

func test_layer_row_side_tag_sets_explanatory_tooltip() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.setup(0, "eye", true, false, false, Color(0, 0, 0, 0), false, false, false, false, false, "left")
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "Left")
	row.setup(0, "eye", true, false, false, Color(0, 0, 0, 0), false, false, false, false, false, "right")
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "Right")


## A Component/Instance badge and a side tag can both be set -- the tooltip carries both.
func test_layer_row_side_tag_combines_with_component_badge_tooltip() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row.setup(0, "eye", true, false, false, Color(0, 0, 0, 0), false, false, true, false, false, "left")
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "Component -- Left")


func test_shape_row_side_tag_sets_explanatory_tooltip() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row.setup(0, 1, "pupil", false, false, false, "right")
	row._draw_content(13.0)
	assert_eq(row.tooltip_text, "Right")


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


## --- Move (reparent an existing layer: to root, or into another layer; LayerMoveMenu) -----------

## The item is just "Move" -- the cascade under it carries the destinations.
func test_move_item_is_labelled_move() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.add("B")
	panel.refresh(doc, a)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var idx := panel._popup.get_item_index(LayersPanel._MenuId.MOVE_TO_PARENT)
	assert_eq(panel._popup.get_item_text(idx), "Move")
	assert_not_null(panel._popup.get_item_submenu_node(idx))


## Right-click a layer of a "head" family: the cascade is To Root, a separator, then the tree -- head
## opens a submenu (its sub-layers, then "Inside head" last), a childless layer is a plain item.
func test_move_cascade_follows_the_layer_tree() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var body := doc.layers.order()[0]
	doc.layers.rename(body, "body")
	var head := doc.layers.add("head")
	var eye := doc.layers.add_sub_layer(head, "eye")
	var mouth := doc.layers.add_sub_layer(head, "mouth")
	var tail := doc.layers.add("tail")
	panel.refresh(doc, tail)
	panel._on_context(_layer_row_for(panel, tail), Vector2.ZERO)
	var menu := panel._layer_move_menu
	assert_eq(menu.get_item_text(0), "To Root")
	assert_true(menu.is_item_separator(1))
	assert_eq(menu.get_item_text(2), "head")
	assert_eq(menu.get_item_text(3), "body")
	assert_eq(menu.item_count, 4)
	var sub: PopupMenu = menu.get_item_submenu_node(2)
	assert_not_null(sub)
	assert_null(menu.get_item_submenu_node(3))  # body has no sub-layers -- nothing to expand
	assert_eq([sub.get_item_text(0), sub.get_item_text(1)], ["mouth", "eye"])
	assert_eq([sub.get_item_id(0), sub.get_item_id(1)], [mouth, eye])
	assert_eq(sub.get_item_text(sub.item_count - 1), "Inside head")
	assert_eq(sub.get_item_id(sub.item_count - 1), head)


## "Inside head" from head's own submenu -- nested one level down -- reaches the panel's pick handler.
func test_move_pick_from_a_nested_submenu_emits_the_layer_move() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var body := doc.layers.order()[0]
	var head := doc.layers.add("head")
	doc.layers.add_sub_layer(head, "eye")
	panel.refresh(doc, body)
	panel._on_context(_layer_row_for(panel, body), Vector2.ZERO)
	var got: Array = []
	panel.layer_move_to_parent_requested.connect(func(lid: int, pid: int) -> void: got.append([lid, pid]))
	var sub: PopupMenu = panel._layer_move_menu.get_item_submenu_node(panel._layer_move_menu.get_item_index(LayerMoveMenu.SUBMENU))
	sub.id_pressed.emit(head)
	assert_eq(got, [[body, head]])


func test_move_item_disabled_when_only_one_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var idx := panel._popup.get_item_index(LayersPanel._MenuId.MOVE_TO_PARENT)
	assert_true(idx != -1)
	assert_true(panel._popup.is_item_disabled(idx))


func test_move_item_enabled_with_another_top_level_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.add("B")
	panel.refresh(doc, a)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var idx := panel._popup.get_item_index(LayersPanel._MenuId.MOVE_TO_PARENT)
	assert_false(panel._popup.is_item_disabled(idx))


## A row with its own sub-layer can't be nested itself (one level of nesting only), and is already top
## level, so there is nowhere to move it.
func test_move_item_disabled_when_row_has_children() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.add_sub_layer(a)
	doc.layers.add("B")
	panel.refresh(doc, a)
	var row := _find_row(panel, a)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var idx := panel._popup.get_item_index(LayersPanel._MenuId.MOVE_TO_PARENT)
	assert_true(panel._popup.is_item_disabled(idx))


## A sub-layer row offers To Root and a DIFFERENT top-level layer, but its current parent is grayed out
## as a no-op.
func test_move_submenu_grays_out_current_parent_only() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a)
	var c := doc.layers.add("C")
	panel.refresh(doc, a)
	var row := _find_row(panel, a)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand to reveal the sub-layer row
	await _await_frames(1)
	var sub_row := _find_row(panel, sub)
	sub_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	sub_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var idx := panel._popup.get_item_index(LayersPanel._MenuId.MOVE_TO_PARENT)
	assert_false(panel._popup.is_item_disabled(idx))  # C is a real destination
	assert_true(panel._layer_move_menu.is_item_disabled(panel._layer_move_menu.get_item_index(a)))
	assert_false(panel._layer_move_menu.is_item_disabled(panel._layer_move_menu.get_item_index(c)))
	assert_false(panel._layer_move_menu.is_item_disabled(panel._layer_move_menu.get_item_index(LayerMoveMenu.ROOT)))


func test_move_submenu_pick_emits_layer_move_to_parent_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	panel.refresh(doc, a)
	var row := _find_row(panel, a)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.layer_move_to_parent_requested.connect(func(lid: int, pid: int) -> void: got.append([lid, pid]))
	panel._on_layer_move_menu_action(b)
	assert_eq(got, [[a, b]])


## "To Root" is a pick like any other, reaching the shell as the model's own top-level parent, -1.
func test_move_to_root_pick_emits_minus_one_for_a_sub_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a)
	doc.layers.add("C")
	panel.refresh(doc, a)
	var row := _find_row(panel, a)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand to reveal the sub-layer row
	await _await_frames(1)
	var sub_row := _find_row(panel, sub)
	sub_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	sub_row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.layer_move_to_parent_requested.connect(func(lid: int, pid: int) -> void: got.append([lid, pid]))
	panel._layer_move_menu.id_pressed.emit(LayerMoveMenu.ROOT)
	assert_eq(got, [[sub, -1]])


## A pick nothing can follow -- To Root on a top-level layer, a layer's own parent, a submenu's own
## parent item, a stale id -- emits nothing, so the shell never sees a no-op.
func test_move_pick_nothing_can_follow_emits_nothing() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a)
	var b := doc.layers.add("B")
	panel.refresh(doc, b)
	panel._on_context(_layer_row_for(panel, b), Vector2.ZERO)
	var got: Array = []
	panel.layer_move_to_parent_requested.connect(func(lid: int, pid: int) -> void: got.append([lid, pid]))
	panel.layers_move_to_parent_requested.connect(func(ids: Array[int], pid: int) -> void: got.append([ids, pid]))
	panel._on_layer_move_menu_action(LayerMoveMenu.ROOT)     # b is already top level
	panel._on_layer_move_menu_action(sub)                    # a sub-layer cannot hold layers
	panel._on_layer_move_menu_action(LayerMoveMenu.SUBMENU)  # only opens a submenu
	panel._on_layer_move_menu_action(9999)                   # no such layer
	assert_empty(got)


## --- Component/Instance context menu (.claude/docs/COMPONENTS.md) -------------------------------

func test_make_component_item_appears_for_eligible_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.MAKE_COMPONENT) != -1)
	assert_eq(panel._popup.get_item_index(LayersPanel._MenuId.ADD_INSTANCE), -1)


func test_make_component_action_emits_component_master_requested_true() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.component_master_requested.connect(func(lid: int, value: bool) -> void: got.append([lid, value]))
	panel._on_popup_action(LayersPanel._MenuId.MAKE_COMPONENT)
	assert_eq(got, [[id, true]])


func test_master_row_shows_add_instance_and_remove_component() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	ComponentOps.set_component_master(doc, id, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.ADD_INSTANCE) != -1)
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.REMOVE_COMPONENT) != -1)
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.REMOVE_COMPONENT)))


func test_master_row_remove_component_disabled_while_instances_exist() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, id, Color.RED)
	ComponentOps.set_component_master(doc, id, true)
	ComponentOps.add_instance(doc, id)
	panel.refresh(doc, id)
	var row := _find_row(panel, id)  # the instance's own row now sits above it in z-order, see _find_row
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.REMOVE_COMPONENT)))


func test_add_instance_action_emits_add_instance_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	ComponentOps.set_component_master(doc, id, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.add_instance_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.ADD_INSTANCE)
	assert_eq(got, [id])


func test_instance_root_row_shows_swap_lock_and_detach_items() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var master := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	panel.refresh(doc, master)
	var row := _find_row(panel, inst)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.SWAP_HORIZONTAL) != -1)
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.ALLOW_OVERRIDES) != -1)
	assert_eq(panel._popup.get_item_index(LayersPanel._MenuId.LOCK_COLORS), -1)
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.DETACH_INSTANCE) != -1)
	assert_eq(panel._popup.get_item_index(LayersPanel._MenuId.MAKE_COMPONENT), -1)


func test_swap_horizontal_action_emits_instance_swap_horizontal_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var master := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	panel.refresh(doc, master)
	var row := _find_row(panel, inst)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.instance_swap_horizontal_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.SWAP_HORIZONTAL)
	assert_eq(got, [inst])


func test_instance_root_row_shows_lock_colors_once_unlocked() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var master := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	ComponentOps.set_instance_unlocked(doc, inst, true)
	panel.refresh(doc, master)
	var row := _find_row(panel, inst)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(LayersPanel._MenuId.LOCK_COLORS) != -1)
	assert_eq(panel._popup.get_item_index(LayersPanel._MenuId.ALLOW_OVERRIDES), -1)


func test_detach_instance_action_emits_detach_instance_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var master := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	panel.refresh(doc, master)
	var row := _find_row(panel, inst)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array[int] = []
	panel.detach_instance_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.DETACH_INSTANCE)
	assert_eq(got, [inst])


## Finds `layer_id`'s own row among the panel's currently-built children -- an instance root lands
## at whatever z-order slot add_instance placed it at, not always index 0, unlike the fixed-index
## helpers the rest of this file uses for a document with exactly one plain layer.
func _find_row(panel: LayersPanel, layer_id: int) -> LayersPanel._Row:
	for child in panel._list.get_children():
		if child is LayersPanel._Row and (child as LayersPanel._Row).layer_id == layer_id:
			return child
	return null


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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, sub, Color.RED)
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


## Right-click on the eye icon specifically opens PreviewAlphaPopup instead of the normal context
## menu -- a narrower carve-out checked before the row-wide context_requested branch.
func test_row_eye_right_click_emits_layer_preview_alpha_requested_not_context() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	var got: Array = []
	panel.layer_preview_alpha_requested.connect(func(ids: Array[int], at: Vector2) -> void: got.append(ids))
	row._gui_input(_right_click(Vector2(row._eye_x() + 2.0, 13.0)))
	assert_eq(got, [[id]])
	assert_null(panel._ctx_row)  # the normal context menu never opened


## Right-clicking the eye of a row in a 2+ layer multi-select targets every selected layer, the
## clicked one first (the popup seeds from it).
func test_layer_eye_right_click_with_multi_select_targets_every_selected_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	var row_top: LayersPanel._Row = panel._list.get_child(0)
	row_top.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_top._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	var row_bottom: LayersPanel._Row = panel._list.get_child(1)
	row_bottom.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_bottom._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.layer_preview_alpha_requested.connect(func(ids: Array[int], at: Vector2) -> void: got.append(ids))
	row_bottom = panel._list.get_child(1)
	row_bottom.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_bottom._gui_input(_right_click(Vector2(row_bottom._eye_x() + 2.0, 13.0)))
	assert_eq(got, [[bottom, top]])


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


func test_side_left_context_item_emits_side_requested_with_left() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.side_requested.connect(func(lid: int, axis: String, side: String) -> void: got.append([lid, axis, side]))
	panel._on_popup_action(LayersPanel._MenuId.SIDE_H_LEFT)
	assert_eq(got, [[id, "h", "left"]])


## Clicking the already-set side clears it back to "".
func test_side_left_context_item_toggles_off_when_already_left() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.set_side(id, "left")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.side_requested.connect(func(lid: int, axis: String, side: String) -> void: got.append([lid, axis, side]))
	panel._on_popup_action(LayersPanel._MenuId.SIDE_H_LEFT)
	assert_eq(got, [[id, "h", ""]])


func test_side_right_context_item_emits_side_requested_with_right() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.side_requested.connect(func(lid: int, axis: String, side: String) -> void: got.append([lid, axis, side]))
	panel._on_popup_action(LayersPanel._MenuId.SIDE_H_RIGHT)
	assert_eq(got, [[id, "h", "right"]])


## Center is the exception to the opposite-pair idea: it appears once in the horizontal group and
## once in the vertical group rather than being paired against an opposite of its own.
func test_side_center_context_items_emit_on_their_own_axis() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.side_requested.connect(func(lid: int, axis: String, side: String) -> void: got.append([lid, axis, side]))
	panel._on_popup_action(LayersPanel._MenuId.SIDE_H_CENTER)
	panel._on_popup_action(LayersPanel._MenuId.SIDE_V_CENTER)
	assert_eq(got, [[id, "h", "center"], [id, "v", "center"]])


## Setting the vertical axis doesn't touch the horizontal one, and vice versa -- the two axes are
## independent fields, so a shape can carry both a horizontal AND a vertical tag at once.
func test_side_v_and_side_r_context_items_emit_on_their_own_axis() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var got: Array = []
	panel.side_requested.connect(func(lid: int, axis: String, side: String) -> void: got.append([lid, axis, side]))
	panel._on_popup_action(LayersPanel._MenuId.SIDE_V_TOP)
	panel._on_popup_action(LayersPanel._MenuId.SIDE_R_INNER)
	assert_eq(got, [[id, "v", "top"], [id, "r", "inner"]])


func test_force_children_names_context_item_toggles_and_emits() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_false(panel._popup.is_item_checked(panel._popup.get_item_index(LayersPanel._MenuId.FORCE_CHILDREN_NAMES)))
	var got: Array = []
	panel.force_children_names_requested.connect(func(lid: int, value: bool) -> void: got.append([lid, value]))
	panel._on_popup_action(LayersPanel._MenuId.FORCE_CHILDREN_NAMES)
	assert_eq(got, [[id, true]])


func test_force_children_names_context_item_checked_when_already_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.set_force_children_names(id, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.is_item_checked(panel._popup.get_item_index(LayersPanel._MenuId.FORCE_CHILDREN_NAMES)))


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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id, [fid], [], [])  # layer starts collapsed -- canvas selection should still reveal it
	assert_eq(panel._list.get_child_count(), 2)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(shape_row._is_active)


func test_refresh_activates_face_row_from_selected_boundary_vertex() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	var f := doc.faces.get_face(fid)
	panel.refresh(doc, id, [], [], [f.loop[0]])  # a lone selected corner vertex, not the face itself
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(shape_row._is_active)


## Two squares on `layer` meeting at ONE shared vertex (the corner at (4,4)), like two shapes whose corners
## touch: `[left_face, right_face]`.
func _corner_pair(doc: AssetDocument, layer: int) -> Array[int]:
	var shared := doc.vertices.add(Vector2(4, 4))
	var left := PackedInt32Array([doc.vertices.add(Vector2(0, 0)), doc.vertices.add(Vector2(4, 0)), shared,
		doc.vertices.add(Vector2(0, 4))])
	var right := PackedInt32Array([shared, doc.vertices.add(Vector2(8, 4)), doc.vertices.add(Vector2(8, 8)),
		doc.vertices.add(Vector2(4, 8))])
	var out: Array[int] = []
	for loop in [left, right]:
		for i in loop.size():
			TopologyOps.connect_vertices(doc, loop[i], loop[(i + 1) % loop.size()], layer)
		out.append(doc.faces.add(loop, layer, Color.BROWN))
	return out


## Regression (2026-10-02): a click on Shape 1's row selected only Shape 1, yet the dock also lit Shapes 4 and 5,
## which touched it at one corner each -- the click selects every vertex of Shape 1, and a shared vertex "owned"
## the neighbour's row. Fed the exact selection a row click makes (PanelSelection), in each Edit mode.
func test_refresh_lights_only_the_clicked_shape_not_a_neighbour_sharing_a_corner() -> void:
	for mode: int in [EditTool.Mode.SHAPE, EditTool.Mode.VERTEX, EditTool.Mode.EDGE]:
		var panel := LayersPanel.new()
		_mount(panel)
		var doc := AssetDocument.new()
		var id := doc.layers.order()[0]
		var pair := _corner_pair(doc, id)
		var r := PanelSelection.resolve(doc, [{"seed_id": pair[0]}], mode)
		var faces: Array[int] = []
		faces.assign(r["faces"])
		var edges: Array[int] = []
		edges.assign(r["edges"])
		var verts: Array[int] = []
		verts.assign(r["vertices"])
		panel.refresh(doc, id, faces, edges, verts)
		assert_eq(panel._list.get_child_count(), 3, "mode %d: the layer opened to its two shapes" % mode)
		assert_true((panel._list.get_child(1) as LayersPanel._ShapeRow)._is_active, "mode %d: the clicked shape" % mode)
		assert_false((panel._list.get_child(2) as LayersPanel._ShapeRow)._is_active, "mode %d: its neighbour" % mode)


## The Vertex-mode canvas pick the highlight exists for: ONE vertex picked on its own lights every shape using it.
func test_refresh_lights_every_shape_using_a_lone_selected_shared_vertex() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var pair := _corner_pair(doc, id)
	var shared: int = doc.faces.get_face(pair[0]).loop[2]
	panel.refresh(doc, id, [], [], [shared])
	assert_true((panel._list.get_child(1) as LayersPanel._ShapeRow)._is_active)
	assert_true((panel._list.get_child(2) as LayersPanel._ShapeRow)._is_active)


func test_refresh_leaves_shape_row_inactive_when_nothing_selected() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)  # no selection args -- default empty, mirrors a cleared canvas selection
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_false(row._shape_expanded)  # nothing selected -- stays collapsed like before


## update_selection is the cheap counterpart to refresh() used by the grid Filter (see
## .claude/docs/FILTER.md) -- flips existing rows' highlight in place, without freeing/rebuilding a
## single Control, and reconciles _selected_shape_keys so a right-click batch action sees the real
## canvas selection too (the corollary bug: it used to stay stale after a Filter/marquee selection).
func test_update_selection_flips_existing_rows_without_rebuilding() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, id, Color.BLUE)
	panel.refresh(doc, id, [fid_a])  # full refresh -- auto-expands the layer, activates fid_a's row
	var layer_row: Node = panel._list.get_child(0)
	var row_a: LayersPanel._ShapeRow = panel._list.get_child(1)
	var row_b: LayersPanel._ShapeRow = panel._list.get_child(2)
	assert_true(row_a.is_row_active())
	assert_false(row_b.is_row_active())

	var ok := panel.update_selection([fid_b], [], [], [])
	assert_true(ok)
	# Same Control instances -- update_selection must not have freed/rebuilt the row tree.
	assert_eq(panel._list.get_child(0), layer_row)
	assert_eq(panel._list.get_child(1), row_a)
	assert_eq(panel._list.get_child(2), row_b)
	assert_false(row_a.is_row_active())
	assert_true(row_b.is_row_active())
	assert_true(panel._selected_shape_keys.has("%d:%d" % [id, fid_b]))
	assert_false(panel._selected_shape_keys.has("%d:%d" % [id, fid_a]))


func test_update_selection_bails_when_the_match_is_in_a_collapsed_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	panel.refresh(doc, id)  # nothing selected -- layer starts (and stays) collapsed
	assert_false(panel.update_selection([fid], [], [], []))


func test_update_selection_bails_on_a_vertex_or_edge_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	panel.refresh(doc, id, [fid])  # expand the layer first
	var f := doc.faces.get_face(fid)
	assert_false(panel.update_selection([], [], [f.loop[0]], []))
	assert_false(panel.update_selection([], TopologyOps.boundary_edge_ids(doc, fid), [], []))


func test_update_selection_clears_a_stale_layer_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	panel.refresh(doc, id, [fid])  # expand the layer so update_selection's fast path applies
	panel._selected_layer_ids[id] = true  # simulate a prior layer-row click
	assert_true(panel.update_selection([fid], [], [], []))
	assert_true(panel._selected_layer_ids.is_empty())


func test_shape_row_click_emits_shape_select_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_select_requested.connect(func(lid: int, seed_id: int) -> void: got.append([lid, seed_id]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_eq(got, [[id, fid]])


func test_shape_row_renameable_but_not_trashable() -> void:
	var shape_row := LayersPanel._ShapeRow.new()
	shape_row.setup(0, 1, "Shape 1", false)
	assert_true(shape_row._rename_enabled())
	assert_false(shape_row._show_trash())


func test_shape_row_eye_click_emits_shape_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_visibility_set.connect(func(seed_id: int, on: bool) -> void: got.append([seed_id, on]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._eye_x() + 2.0, 13.0)))
	assert_eq(got, [[fid, false]])   # was visible by default -> toggles off


## Eye-clicking one row of a 2+ multi-selected shape set applies the toggle to every selected shape
## at once (shape_visibility_batch_set), not just the row under the mouse -- and the plain single-
## shape signal must NOT also fire.
func test_shape_row_eye_click_with_multi_select_emits_shape_visibility_batch_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_alt_click(Vector2(row1._name_x() + 5.0, 13.0)))  # selects both sibling shapes
	assert_eq(panel._selected_shape_keys.size(), 2)
	await _await_frames(1)
	var batch_got: Array = []
	panel.shape_visibility_batch_set.connect(func(ids: Array, on: bool) -> void: batch_got.append([ids, on]))
	var single_got: Array = []
	panel.shape_visibility_set.connect(func(seed_id: int, on: bool) -> void: single_got.append([seed_id, on]))
	var eye_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	eye_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	eye_row._gui_input(_click(Vector2(eye_row._eye_x() + 2.0, 13.0)))
	assert_empty(single_got)
	assert_eq(batch_got.size(), 1)
	assert_eq(batch_got[0][1], false)
	var ids: Array = batch_got[0][0]
	assert_eq(ids.size(), 2)
	for seed_id in doc.faces.ids():
		assert_true(ids.has(seed_id))


## Ctrl+click on a lone shape row's eye asks to keep just that shape and never reports a plain toggle.
func test_shape_row_eye_ctrl_click_asks_for_a_solo_of_that_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], lines: Array[int]) -> void:
		solo_got.append([layers, shapes, lines]))
	var toggled: Array = []
	panel.shape_visibility_set.connect(func(seed_id: int, on: bool) -> void: toggled.append([seed_id, on]))
	panel.shape_visibility_batch_set.connect(func(ids: Array, on: bool) -> void: toggled.append([ids, on]))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got, [[[], [row2.seed_id], []]])
	assert_true(doc.faces.has(row2.seed_id))
	assert_empty(toggled)
	assert_true(row2._visible_on)


## A shape in a 2+ shape multi-select keeps the whole selection visible, the clicked one first.
func test_shape_row_eye_ctrl_click_keeps_every_selected_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_alt_click(Vector2(row1._name_x() + 5.0, 13.0)))  # selects both sibling shapes
	await _await_frames(1)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(_layers: Array[int], kept: Array[int], _lines: Array[int]) -> void:
		solo_got.append(kept))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got.size(), 1)
	var shapes: Array[int] = solo_got[0]
	assert_eq(shapes.size(), doc.faces.ids().size())
	assert_eq(shapes[0], row2.seed_id)  # the clicked one leads
	for seed_id in doc.faces.ids():
		assert_true(shapes.has(seed_id))


## A canvas selection of a shape AND a Line lights both rows; Ctrl+click on either eye keeps both.
func test_shape_eye_ctrl_click_also_keeps_a_highlighted_line() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var v1 := doc.vertices.add(Vector2(20, 0))
	var v2 := doc.vertices.add(Vector2(24, 0))
	doc.edges.add(v1, v2, layer_id)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var faces: Array[int] = [fid]
	var lines: Array[int] = [lid]
	panel.refresh(doc, layer_id, faces, [], [], lines)  # a selection inside the layer opens it by itself
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 3)  # the layer row, its shape row, its Line row
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], line_ids: Array[int]) -> void:
		solo_got.append([layers, shapes, line_ids]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_ctrl_click(Vector2(shape_row._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got, [[[], [fid], [lid]]])
	var line_row: LayersPanel._LineRow = panel._list.get_child(2)
	line_row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	line_row._gui_input(_ctrl_click(Vector2(line_row._eye_x() + 8.0, 13.0)))
	assert_eq(solo_got[1], [[], [fid], [lid]])


## An unselected shape row's Ctrl+click keeps only itself, even while OTHER rows are selected.
func test_shape_eye_ctrl_click_outside_the_selection_keeps_only_that_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))  # a plain click: just the first shape
	await _await_frames(1)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(_layers: Array[int], shapes: Array[int], _lines: Array[int]) -> void:
		solo_got.append(shapes))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._eye_x() + 2.0, 13.0)))
	assert_eq(solo_got, [[row2.seed_id]])
	assert_eq(doc.faces.ids().size(), 2)


## Right-click on a shape row's eye icon specifically opens PreviewAlphaPopup instead of the
## normal shape context menu (which would otherwise also force-select the row).
func test_shape_row_eye_right_click_emits_shape_preview_alpha_requested_not_context() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_preview_alpha_requested.connect(func(ids: Array[int], at: Vector2) -> void: got.append(ids))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._eye_x() + 2.0, 13.0)))
	assert_eq(got, [[fid]])


## Right-clicking the eye of a row in a 2+ shape multi-select targets every selected shape, the
## clicked one first.
func test_shape_eye_right_click_with_multi_select_targets_every_selected_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_alt_click(Vector2(row1._name_x() + 5.0, 13.0)))  # selects both sibling shapes
	await _await_frames(1)
	var got: Array = []
	panel.shape_preview_alpha_requested.connect(func(ids: Array[int], at: Vector2) -> void: got.append(ids))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_right_click(Vector2(row2._eye_x() + 2.0, 13.0)))
	assert_eq(got.size(), 1)
	var ids: Array[int] = got[0]
	assert_eq(ids.size(), 2)
	assert_eq(ids[0], row2.seed_id)
	for seed_id in doc.faces.ids():
		assert_true(ids.has(seed_id))


## A Vertex-mode canvas selection only LIGHTS the rows (it never lands in _selected_shape_keys); the
## eye still acts on everything lit, like the Move-to-Layer menu does.
func test_shape_eye_right_click_targets_canvas_highlighted_shapes() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var verts: Array[int] = []
	verts.assign(doc.vertices.ids())
	panel.refresh(doc, int(built["id"]), [], [], verts)
	await _await_frames(1)
	assert_empty(panel._selected_shape_keys)
	assert_eq(panel._highlighted_shape_keys().size(), 2)
	var got: Array = []
	panel.shape_preview_alpha_requested.connect(func(ids: Array[int], at: Vector2) -> void: got.append(ids))
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_right_click(Vector2(row1._eye_x() + 2.0, 13.0)))
	assert_eq(got.size(), 1)
	assert_eq((got[0] as Array).size(), doc.faces.ids().size())


func test_shape_row_eye_hover_tooltip_hints_right_click_elsewhere_falls_back() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	var tip := shape_row._get_tooltip(Vector2(shape_row._eye_x() + 2.0, 13.0))
	assert_contains(tip, "Ctrl+click")
	assert_contains(tip, "preview alpha")
	assert_eq(shape_row._get_tooltip(Vector2(60.0, 13.0)), shape_row.tooltip_text)


## set_layer_preview_alpha/set_shape_preview_alpha update the matching LIVE row's eye-icon alpha
## directly, without triggering a full refresh() (row identity survives the call).
func test_set_layer_preview_alpha_updates_live_row_without_rebuild() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	panel.set_layer_preview_alpha(id, 0.4)
	assert_eq(panel._list.get_child(0), row)  # same row instance, not rebuilt
	assert_eq(row._preview_alpha, 0.4)


func test_set_shape_preview_alpha_updates_live_row_without_rebuild() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	panel.set_shape_preview_alpha(fid, 0.6)
	assert_eq(panel._list.get_child(1), shape_row)  # same row instance, not rebuilt
	assert_eq(shape_row._preview_alpha, 0.6)


func test_shape_row_rename_commit_emits_shape_rename_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_rename_requested.connect(func(seed_id: int, new_name: String) -> void: got.append([seed_id, new_name]))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.begin_rename()
	shape_row._on_rename_submitted("Body")
	assert_eq(got, [[fid, "Body"]])


## F2 (editor_shell._unhandled_key_input) resolves to LayersPanel.try_rename_selected() --
## _selected_single_row() is the piece that picks which row that targets: exactly one row in this
## panel's own multi-select, shape or (childless) layer, null otherwise.
func test_selected_single_row_null_with_nothing_selected() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	assert_null(panel._selected_single_row())


func test_selected_single_row_returns_the_one_selected_shape_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var refreshed: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_eq(panel._selected_single_row(), refreshed)


func test_selected_single_row_null_when_two_shapes_selected() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_null(panel._selected_single_row())


func test_selected_single_row_returns_the_one_selected_empty_layer_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]  # no shapes at all
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_single_row(), panel._list.get_child(0))


## try_rename_selected() gates on `_mouse_over` (set via mouse_entered/exited, same idiom as every
## row's own `_hovered` -- see its doc for why: stops it stealing editor_shell's F2 dispatch when the
## mouse is elsewhere). Unset by default, so even a valid single selection must not rename yet.
func test_try_rename_selected_false_when_mouse_not_over_panel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_false(panel.try_rename_selected())
	var refreshed: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_false(refreshed._renaming)


func test_try_rename_selected_starts_rename_on_the_one_selected_shape_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	panel.mouse_entered.emit()
	var refreshed: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_true(panel.try_rename_selected())
	assert_true(refreshed._renaming)


func test_shape_row_drop_same_layer_emits_shape_reorder_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, id, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, id, Color.GREEN)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_reorder_requested.connect(func(lid: int, seed_id: int, tseed: int, before: bool) -> void:
		got.append([lid, seed_id, tseed, before]))
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)   # "Shape 2" == f2
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._drop_data(Vector2(60.0, 2.0), {"shape_row": true, "layer_id": id, "seed_id": f1})
	assert_eq(got, [[id, f1, f2, true]])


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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shape_hover_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.mouse_entered.emit()
	assert_eq(got, [fid])


func test_shape_row_unhover_emits_shape_hover_cleared() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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


## --- Grouping (multi-select + right-click "Group" -> creates a sub-layer, see CLAUDE.md ------
## --- "Groups are sub-layers" -- Delete/Opacity/Color-Tag/rename/etc. on the resulting row are ---
## --- already covered by the ordinary layer-row tests, since it IS an ordinary layer row) --------

func _two_shapes_expanded(panel: LayersPanel) -> Dictionary:
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, id, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, id, Color.BLUE)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	return {"doc": doc, "id": id}


## Regression test for a real drag-and-drop bug: a plain click used to call refresh() synchronously
## (both LayersPanel's own trailing call and, via the select_requested/shape_select_requested
## signals, editor_shell._refresh_layers()), which frees and recreates every
## row -- including the very row just pressed. That destroys the Control the engine's automatic
## drag-and-drop needs to stay alive (Viewport.gui.mouse_focus) long enough to see a subsequent
## drag-threshold motion and call _get_drag_data on it, so no drag ever visibly started on hold+move.
## Both call sites now defer the rebuild by one idle-frame tick (LayersPanel._deferred_refresh) --
## this asserts the row is still the SAME instance immediately after the press (no synchronous free),
## and that the click's selection still lands once a frame has actually passed.
func test_shape_row_plain_click_does_not_synchronously_rebuild_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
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


func test_ctrl_click_shape_row_toggles_multi_select_without_selecting() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	await _await_frames(1)
	var got: Array = []
	panel.shape_select_requested.connect(func(lid: int, seed_id: int) -> void: got.append([lid, seed_id]))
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


## Alt-click on a shape row selects every sibling shape directly under that same layer (see
## TopologyOps.layer_shapes) -- 2026-09-17, the layer-panel twin of a file manager's "select all in
## this folder" gesture.
func test_alt_click_shape_row_selects_all_sibling_shapes() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_alt_click(Vector2(row1._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 2)
	for seed_id in doc.faces.ids():
		assert_true(panel._selected_shape_keys.has("%d:%d" % [built["id"], seed_id]))


## Shift-click range-selects every row between the last plain-clicked row (the anchor) and the
## shift-clicked one, inclusive, in current on-screen order -- 2026-09-17, the standard file-manager
## range gesture. Three shapes so the middle row proves the RANGE (not just start/end) is included.
func test_shift_click_shape_row_selects_range_from_anchor() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, id, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, id, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 2, id, Color.GREEN)
	panel.refresh(doc, id)
	var layer_row: LayersPanel._Row = panel._list.get_child(0)
	layer_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	layer_row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_click(Vector2(row1._name_x() + 5.0, 13.0)))  # plain click sets the anchor
	await _await_frames(1)
	var row3: LayersPanel._ShapeRow = panel._list.get_child(3)
	row3.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row3._gui_input(_shift_click(Vector2(row3._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 3)
	for seed_id in doc.faces.ids():
		assert_true(panel._selected_shape_keys.has("%d:%d" % [id, seed_id]))


## A shift-click's range can span a layer row and the shape rows nested under it -- range-select
## isn't scoped to one row kind, matching how the flattened panel list actually reads on screen.
func test_shift_click_range_spans_layer_row_and_its_shapes() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	var doc: AssetDocument = built["doc"]
	var layer_id: int = built["id"]
	await _await_frames(1)
	var layer_row: LayersPanel._Row = panel._list.get_child(0)
	layer_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	layer_row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))  # plain click sets the anchor
	await _await_frames(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_shift_click(Vector2(row2._name_x() + 5.0, 13.0)))
	assert_true(panel._selected_layer_ids.has(layer_id))
	assert_eq(panel._selected_shape_keys.size(), 2)
	for seed_id in doc.faces.ids():
		assert_true(panel._selected_shape_keys.has("%d:%d" % [layer_id, seed_id]))


## Shift-click with no prior anchor (nothing plain/ctrl/alt-clicked yet this session) falls back to
## an ordinary single-row select instead of erroring or selecting nothing.
func test_shift_click_without_anchor_falls_back_to_plain_select() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_shift_click(Vector2(row1._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 1)


## --- Panel multi-select (2026-08-02): plain click selects+highlights, ctrl toggles, shift range- --
## --- selects from the last-clicked anchor, alt selects every sibling at the same level. ---------
## --- Layers and shapes are mutually exclusive (2026-08-29): selecting either kind, under any --
## --- interaction, clears every selection of the other kind -- a layer row no longer pulls its --
## --- children into the shape multi-select at all. --------------------------------------------

func test_shape_row_plain_click_selects_and_highlights() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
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
	assert_eq(int(got[-1][0]["seed_id"]), refreshed.seed_id)


func test_shape_row_plain_click_replaces_previous_multi_select() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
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
	_two_shapes_expanded(panel)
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
	assert_empty(panel._selected_layer_ids)
	assert_empty(got[-1])


## select_shape() is the programmatic counterpart of a plain shape-row click, used by editor_shell
## when AddShapeTool drops a new shape -- it replaces the whole multi-select (layers included) and
## emits panel_selection_changed so the shell can scope edit focus onto it.
func test_select_shape_replaces_multi_select_and_emits() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	await _await_frames(1)
	var doc: AssetDocument = built["doc"]
	var layer_id: int = built["id"]
	panel._selected_layer_ids[layer_id] = true  # a layer selection must be dropped, not merged
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	var seed_id: int = doc.faces.ids()[1]
	panel.select_shape(layer_id, seed_id)
	await _await_frames(1)
	assert_empty(panel._selected_layer_ids)
	assert_eq(panel._selected_shape_keys.size(), 1)
	assert_true(panel._selected_shape_keys.has("%d:%d" % [layer_id, seed_id]))
	assert_eq(got[-1].size(), 1)
	assert_eq(int(got[-1][0]["seed_id"]), seed_id)


func test_layer_row_plain_click_highlights_layer_and_clears_shape_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_empty(panel._selected_shape_keys)  # layers and shapes are mutually exclusive
	assert_eq(got[-1].size(), 1)  # the layer itself is emitted, so edit focus can scope to it
	assert_eq(int(got[-1][0]["layer_id"]), int(built["id"]))  # `row` is freed by the refresh above
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)


## Regression (2026-09-05): a selected layer row emitted NOTHING, so editor_shell fed CanvasView an
## empty edit focus -- which means "no restriction", i.e. Vertex mode kept drawing every handle in
## the document instead of just the picked layer's.
func test_layer_row_ctrl_toggle_emits_layer_entry_then_clears_it() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var built := _two_shapes_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	row._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_eq(int(got[-1][0]["layer_id"]), int(built["id"]))
	var toggled: LayersPanel._Row = panel._list.get_child(0)
	toggled.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	toggled._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
	await _await_frames(1)
	assert_empty(got[-1])


func test_layer_row_partial_child_selection_leaves_layer_unhighlighted() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var other_layer := doc.layers.add()
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, layer_id, Color.BLUE)
	panel.refresh(doc, other_layer)  # a different layer is "active" -- isolates the highlight-from-selection check
	# top-first: other_layer (added later) shows before layer_id
	var row: LayersPanel._Row = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand layer_id
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(2)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))  # only one of the two shapes
	await _await_frames(1)
	assert_false((panel._list.get_child(1) as LayersPanel._Row)._is_active)


## Layers and shapes are mutually exclusive (2026-08-29): ctrl-clicking a shape row while a layer
## is highlighted must clear the layer's own highlight, not combine with it.
func test_shape_row_ctrl_click_clears_layer_highlight() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))  # highlights the layer
	await _await_frames(1)
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))  # select a shape
	await _await_frames(1)
	assert_false((panel._list.get_child(0) as LayersPanel._Row)._is_active)  # layer highlight dropped
	assert_eq(panel._selected_shape_keys.size(), 1)


func test_layer_row_ctrl_click_clears_existing_shape_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer_a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, layer_b, Color.BLUE)
	panel.refresh(doc, layer_a)
	# top-first order: layer_b (added later, higher z) shows before layer_a
	var row_a: LayersPanel._Row = panel._list.get_child(1)
	row_a.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_a._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))  # expand layer_a
	await _await_frames(1)
	var shape_a: LayersPanel._ShapeRow = panel._list.get_child(2)
	shape_a.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_a._gui_input(_click(Vector2(shape_a._name_x() + 5.0, 13.0)))  # select layer_a's one shape
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	var row_b: LayersPanel._Row = panel._list.get_child(0)
	row_b.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row_b._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))  # layers and shapes are mutually exclusive
	await _await_frames(1)
	assert_empty(panel._selected_shape_keys)  # shape_a's selection dropped, not combined
	assert_true((panel._list.get_child(0) as LayersPanel._Row)._is_active)  # layer_b now highlighted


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


## --- Shape row context menu: Duplicate/Delete/Select .../Add or Remove Border ------------------

func test_shape_row_right_click_single_selection_shows_expected_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	# no border yet, flat fill -- Duplicate/Delete/Move to Layer/sep/4 Select .../sep/Add Border/Add Outline/
	# Open Path (disabled, no single edge selected, see .claude/docs/LINES.md)/Mark as Tint Target/
	# Exclude from Layer Border/sep/Copy Painting/Paste Painting/sep/Left/Center/Right/sep/Top/Center/
	# Bottom/sep/Inner/Outer/sep/Use Parent Name/sep/Make Component (eligible, see
	# ShapeComponentOps.can_become_shape_component)
	assert_eq(panel._shape_popup.item_count, 32)
	assert_eq(panel._shape_popup.get_item_text(0), "Duplicate")
	assert_eq(panel._shape_popup.get_item_text(1), "Delete")
	assert_eq(panel._shape_popup.get_item_text(2), "Move to Layer")
	assert_eq(panel._shape_popup.get_item_text(4), "Select Vertices")
	assert_eq(panel._shape_popup.get_item_text(5), "Select Edges")
	assert_eq(panel._shape_popup.get_item_text(6), "Select Faces")
	assert_eq(panel._shape_popup.get_item_text(7), "Select Shape")
	assert_eq(panel._shape_popup.get_item_text(9), "Add Border")
	assert_eq(panel._shape_popup.get_item_text(10), "Add Outline")
	assert_eq(panel._shape_popup.get_item_text(11), "Open Path")
	assert_eq(panel._shape_popup.get_item_text(12), "Mark as Tint Target")
	assert_eq(panel._shape_popup.get_item_text(13), "Exclude from Layer Border")
	assert_eq(panel._shape_popup.get_item_text(15), "Copy Painting")
	assert_eq(panel._shape_popup.get_item_text(16), "Paste Painting")
	assert_eq(panel._shape_popup.get_item_text(18), "Left")
	assert_eq(panel._shape_popup.get_item_text(19), "Center")
	assert_eq(panel._shape_popup.get_item_text(20), "Right")
	assert_eq(panel._shape_popup.get_item_text(22), "Top")
	assert_eq(panel._shape_popup.get_item_text(23), "Center")
	assert_eq(panel._shape_popup.get_item_text(24), "Bottom")
	assert_eq(panel._shape_popup.get_item_text(26), "Inner")
	assert_eq(panel._shape_popup.get_item_text(27), "Outer")


func test_shape_row_context_menu_disables_paste_painting_until_something_copied() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var paste_idx := panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.PASTE_PAINTING)
	assert_true(panel._shape_popup.is_item_disabled(paste_idx))

	panel.has_painting_clipboard = true
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	paste_idx = panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.PASTE_PAINTING)
	assert_false(panel._shape_popup.is_item_disabled(paste_idx))


func test_shape_row_copy_and_paste_painting_actions_emit_requests() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var copy_got: Array[int] = []
	panel.shape_copy_painting_requested.connect(func(seed_id: int) -> void: copy_got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.COPY_PAINTING)
	assert_eq(copy_got, [fid])

	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var paste_got: Array[int] = []
	panel.shape_paste_painting_requested.connect(func(seed_id: int) -> void: paste_got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.PASTE_PAINTING)
	assert_eq(paste_got, [fid])


func test_shape_row_duplicate_action_emits_shape_duplicate_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array[int] = []
	panel.shape_duplicate_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.DUPLICATE)
	assert_eq(got, [fid])
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after duplicating


func test_shape_row_delete_action_emits_shape_delete_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array[int] = []
	panel.shape_delete_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.DELETE)
	assert_eq(got, [fid])
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after deleting


func test_shape_rows_track_is_last_sibling_for_tree_guide() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = panel._list.get_child(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	assert_false(row1._is_last)
	assert_true(row2._is_last)


func test_shape_row_select_shape_action_emits_select_all_sentinel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_select_kind_requested.connect(func(seed_id: int, select_kind: int) -> void: got.append([seed_id, select_kind]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SELECT_SHAPE)
	assert_eq(got, [[fid, LayersPanel.SELECT_ALL]])


func test_shape_row_select_faces_action_emits_shape_select_kind_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_select_kind_requested.connect(func(seed_id: int, select_kind: int) -> void: got.append([seed_id, select_kind]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SELECT_FACES)
	assert_eq(got, [[fid, SelectionModel.Kind.FACE]])


func test_shape_row_add_border_action_emits_shape_add_border_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array[int] = []
	panel.shape_add_border_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.ADD_BORDER)
	assert_eq(got, [fid])


func test_shape_row_mark_tint_target_action_emits_shape_tint_target_requested_true() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_tint_target_requested.connect(func(seed_id: int, value: bool) -> void: got.append([seed_id, value]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.MARK_TINT_TARGET)
	assert_eq(got, [[fid, true]])


func test_shape_row_context_menu_offers_remove_tint_target_once_marked() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.faces.set_tint_target(fid, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._shape_popup.get_item_text(12), "Remove Tint Target")
	var got: Array = []
	panel.shape_tint_target_requested.connect(func(seed_id: int, value: bool) -> void: got.append([seed_id, value]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.UNMARK_TINT_TARGET)
	assert_eq(got, [[fid, false]])


func test_shape_row_side_left_action_emits_shape_side_requested_with_left() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_side_requested.connect(func(seed_id: int, axis: String, side: String) -> void: got.append([seed_id, axis, side]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SIDE_H_LEFT)
	assert_eq(got, [[fid, "h", "left"]])


## Clicking the already-set side clears it back to "".
func test_shape_row_side_right_action_toggles_off_when_already_right() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.faces.set_side(fid, "right")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_side_requested.connect(func(seed_id: int, axis: String, side: String) -> void: got.append([seed_id, axis, side]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SIDE_H_RIGHT)
	assert_eq(got, [[fid, "h", ""]])


## Vertical and radial axis items write their own field, independent of the horizontal one.
func test_shape_row_side_v_and_side_r_actions_emit_on_their_own_axis() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.shape_side_requested.connect(func(seed_id: int, axis: String, side: String) -> void: got.append([seed_id, axis, side]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SIDE_V_BOTTOM)
	assert_eq(got, [[fid, "v", "bottom"]])


func test_shape_row_use_parent_name_action_toggles_and_emits() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_false(panel._shape_popup.is_item_checked(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.USE_PARENT_NAME)))
	var got: Array = []
	panel.shape_use_parent_name_requested.connect(func(seed_id: int, value: bool) -> void: got.append([seed_id, value]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.USE_PARENT_NAME)
	assert_eq(got, [[fid, true]])


## Forced by the owning layer -- the item shows checked but disabled (redundant to toggle
## individually).
func test_shape_row_use_parent_name_item_disabled_when_layer_forces_it() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.layers.set_force_children_names(id, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var item_idx := panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.USE_PARENT_NAME)
	assert_true(panel._shape_popup.is_item_checked(item_idx))
	assert_true(panel._shape_popup.is_item_disabled(item_idx))


## --- Parent-name pattern: display, dimming, and validation-rejection flash ----------------------

## Prefix only -- the side-tag suffix is shown as its own badge next to the name (see
## _draw_side_badge), not folded into the name text itself.
func test_shape_row_displays_composed_name_when_pattern_active() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.rename(id, "Arm")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.faces.set_use_parent_name(fid, true)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_eq(shape_row._name, "Arm")
	assert_true(shape_row._uses_parent_name_pattern)


## Renaming the parent layer live-updates the composed name on the next refresh -- no extra
## propagation hook, refresh() already rebuilds every row from `doc` fresh.
func test_shape_row_composed_name_follows_layer_rename() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	doc.layers.rename(id, "Arm")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.faces.set_use_parent_name(fid, true)
	panel.refresh(doc, id)
	doc.layers.rename(id, "Wing")
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	assert_eq(shape_row._name, "Wing")


func test_shape_row_name_color_dims_when_pattern_active() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.setup(0, 1, "Arm", false, false, false, "left", "", "", true)
	var base := Color(1.0, 1.0, 1.0, 1.0)
	var dimmed := row._name_color(base)
	assert_lt(dimmed.a, base.a)
	assert_eq(dimmed.r, base.r)
	assert_eq(dimmed.g, base.g)
	assert_eq(dimmed.b, base.b)
	row.setup(0, 1, "Custom", false, false, false, "", "", "", false)
	assert_eq(row._name_color(base), base)


func test_flash_shape_warning_finds_live_row_and_sets_warning() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	panel.flash_shape_warning(fid, "collides")
	assert_eq(shape_row._warning_text, "collides")


func test_flash_layer_warning_finds_live_row_and_sets_warning() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	panel.refresh(doc, id)
	panel.flash_layer_warning(id, "collides")
	var row: LayersPanel._Row = panel._list.get_child(0)
	assert_eq(row._warning_text, "collides")


## flash_warning called directly on an unmounted row (no SceneTree) just sets the state -- no
## scheduled auto-clear timer, and no error from a null get_tree().
func test_flash_warning_on_unmounted_row_degrades_without_error() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.flash_warning("no tree here")
	assert_eq(row._warning_text, "no tree here")


## A gradient-filled face can't be a tint target (Atlas Export's color-variant override only ever
## replaces the flat-fill fallback -- see StrokeBoundarySampler/.claude/docs/CREATURE_COLOR_VARIANTS.md)
## so the menu item is omitted entirely rather than offered and silently ignored.
func test_shape_row_context_menu_omits_tint_target_item_for_gradient_face() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.faces.set_gradient(fid, FaceGradient.new())
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	for i in panel._shape_popup.item_count:
		assert_ne(panel._shape_popup.get_item_text(i), "Mark as Tint Target")


## --- A shape's Border is folded into its row/tile (.claude/docs/BORDER_SHAPES.md) -------------------

## A layer holding one shape with a Border: {"doc", "id", "fid", "border"}.
func _bordered_shape_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	var border := TopologyOps.add_border(doc, fid)
	return {"doc": doc, "id": id, "fid": fid, "border": border}


## Opens the shape menu on `seed_id`'s row of the (already expanded) first layer.
func _open_shape_menu(panel: LayersPanel, seed_id: int) -> void:
	var shape_row := _shape_row_for(panel, seed_id)
	shape_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))


## A shape with a Border has no Border row: its one row is flagged instead, and the Border's art is
## part of that row's picture.
func test_shape_with_border_has_no_border_row_but_flags_its_own() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	assert_eq(panel._list.get_child_count(), 2)  # layer + shape -- no row for the Border
	var shape_row := _shape_row_for(panel, s["fid"])
	assert_not_null(shape_row)
	assert_null(_shape_row_for(panel, s["border"]))
	assert_true(shape_row.has_border)
	assert_contains(shape_row._badge_tooltip(), "Border")


func test_a_shape_without_a_border_is_not_flagged() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	await _expand_first_layer(panel)
	var shape_row := _shape_row_for(panel, fid)
	assert_false(shape_row.has_border)
	assert_eq(shape_row._badge_tooltip(), "")


## A hidden Border dims its badge and says so in the tooltip.
func test_a_hidden_border_is_reported_on_its_shapes_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	doc.faces.set_hidden(s["border"], true)
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var shape_row := _shape_row_for(panel, s["fid"])
	assert_true(shape_row.has_border)
	assert_contains(shape_row._badge_tooltip(), "hidden")


## The badge's slot sits between the kind badge and the side letters, and the name column leaves room for it.
func test_border_badge_slot_sits_between_the_kind_badge_and_the_side_letters() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	assert_lt(row._border_badge_cx(), row._badge_cx())
	assert_lt(row._side_label_right_x(), row._border_badge_cx())
	row.setup(0, 0, "x", false, false, false, "left")  # a side tag draws the leftmost slot
	# the name stops before the leftmost slot (the side letters), the Border badge's included
	var leftmost := row._side_label_right_x() - LayersPanel._ShapeRow.SIDE_LABEL_W
	assert_lt(absf(row._right_reserved_w() - (LayersPanel._ShapeRow.EYE_W + row._eye_x() - leftmost)), 0.001)
	row.set_border(true, false)
	assert_contains(row._badge_tooltip(), "Border")


## Once a shape owns a Border, its own row's menu swaps "Add Border" for the Border's actions -- a Border has
## no row of its own: Remove, Reset (greyed until a hand edit) and Hide.
func test_shape_row_context_menu_offers_border_actions_once_shape_has_one() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	_open_shape_menu(panel, s["fid"])
	assert_eq(panel._shape_popup.item_count, 34)  # the no-Border menu's 32, minus Add Border, plus Remove / Reset / Hide Border
	assert_eq(panel._shape_popup.get_item_text(9), "Remove Border")
	assert_eq(panel._shape_popup.get_item_text(10), "Reset Border Shape")
	assert_true(panel._shape_popup.is_item_disabled(10))  # a freshly derived Border has no hand edits to drop
	assert_eq(panel._shape_popup.get_item_text(11), "Hide Border")
	assert_false(panel._shape_popup.is_item_disabled(11))
	assert_eq(panel._shape_popup.get_item_text(12), "Add Outline")
	assert_eq(panel._shape_popup.get_item_text(13), "Open Path")
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.ADD_BORDER), -1)


func test_reset_border_item_enables_once_the_border_has_a_hand_edit() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	var border := doc.faces.get_face(s["border"])
	border.border_offsets[border.loop[0]] = Vector2(0.5, 0.0)  # a hand-moved Border vertex
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	_open_shape_menu(panel, s["fid"])
	assert_false(panel._shape_popup.is_item_disabled(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.RESET_BORDER)))


## Every Border action names the SHAPE: the Border has no row, and the shell resolves it from there.
func test_border_menu_actions_emit_the_shapes_seed() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	var border := doc.faces.get_face(s["border"])
	border.border_offsets[border.loop[0]] = Vector2(0.5, 0.0)  # so Reset is enabled
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var got: Array = []
	panel.shape_remove_border_requested.connect(func(seed_id: int) -> void: got.append(["remove", seed_id]))
	panel.shape_reset_border_requested.connect(func(seed_id: int) -> void: got.append(["reset", seed_id]))
	panel.shape_border_hidden_requested.connect(func(seed_id: int, hide_it: bool) -> void: got.append(["hide", seed_id, hide_it]))
	for action in [LayersPanel._ShapeMenuId.REMOVE_BORDER, LayersPanel._ShapeMenuId.RESET_BORDER, LayersPanel._ShapeMenuId.TOGGLE_BORDER_HIDDEN]:
		_open_shape_menu(panel, s["fid"])  # a menu action clears the selection, so each one re-opens the menu
		panel._on_shape_popup_action(action)
	assert_eq(got, [["remove", s["fid"]], ["reset", s["fid"]], ["hide", s["fid"], true]])


## Add Outline while a shape has no stroke, Remove Outline once it has one; each names the SHAPE's seed.
func test_the_shape_menu_offers_add_then_remove_outline_and_emits_the_seed() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	await _expand_first_layer(panel)
	_open_shape_menu(panel, fid)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.ADD_OUTLINE), -1)
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.REMOVE_OUTLINE), -1)
	var got: Array = []
	panel.shape_outline_requested.connect(func(seed_id: int, on: bool) -> void: got.append([seed_id, on]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.ADD_OUTLINE)
	doc.faces.set_stroke(fid, 1.0, Color.BLACK, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	panel.refresh(doc, id)
	await _await_frames(1)
	_open_shape_menu(panel, fid)
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.ADD_OUTLINE), -1)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.REMOVE_OUTLINE), -1)
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.REMOVE_OUTLINE)
	assert_eq(got, [[fid, true], [fid, false]])


## The multi-select menu offers each outline action while some selected shape qualifies, acting on those alone.
func test_shape_multi_targets_for_outline_actions() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var ids := doc.faces.ids()
	doc.faces.set_stroke(ids[0], 1.0, Color.BLACK, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	panel.refresh(doc, s["id"])
	await _await_frames(1)
	for fid in ids:
		panel._selected_shape_keys[panel._shape_key(s["id"], fid)] = {"layer_id": s["id"], "seed_id": fid}
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.ADD_OUTLINE), [ids[1]] as Array[int])
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.REMOVE_OUTLINE), [ids[0]] as Array[int])


## A Border hidden on its own reads "Show Border", and its action asks to show it.
func test_hide_border_item_reads_show_border_while_the_border_is_hidden() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	doc.faces.set_hidden(s["border"], true)
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	_open_shape_menu(panel, s["fid"])
	var idx := panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.TOGGLE_BORDER_HIDDEN)
	assert_eq(panel._shape_popup.get_item_text(idx), "Show Border")
	var got: Array = []
	panel.shape_border_hidden_requested.connect(func(seed_id: int, hide_it: bool) -> void: got.append([seed_id, hide_it]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.TOGGLE_BORDER_HIDDEN)
	assert_eq(got, [[s["fid"], false]])


## Hiding the shape already hid its Border: a visible Border behind a hidden shape is not offered.
func test_hide_border_item_is_disabled_while_the_shape_is_hidden() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	TopologyOps.set_shape_hidden(doc, s["fid"], true)
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	_open_shape_menu(panel, s["fid"])
	assert_true(panel._shape_popup.is_item_disabled(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.TOGGLE_BORDER_HIDDEN)))


## A Shape Component instance's Border is re-minted from its master's every tick, so neither Add, Remove
## nor Reset is offered on it -- only Hide / Show, whose flag is never re-synced.
func test_shape_instance_menu_offers_only_hide_border() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	doc.faces.get_face(s["fid"]).instance_of = 9999  # reads as a Shape Instance (ShapeComponentOps.is_shape_instance)
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	_open_shape_menu(panel, s["fid"])
	for id in [LayersPanel._ShapeMenuId.ADD_BORDER, LayersPanel._ShapeMenuId.REMOVE_BORDER, LayersPanel._ShapeMenuId.RESET_BORDER]:
		assert_eq(panel._shape_popup.get_item_index(id), -1)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.TOGGLE_BORDER_HIDDEN), -1)


## The shape's picture shows its Border behind it: the unit's bounding box grows by the Border's rim.
func test_a_bordered_shapes_picture_includes_its_border() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var with_border := _shape_row_for(panel, s["fid"]).look.bbox
	var bare := ShapeThumbnail.build(doc, [s["fid"]] as Array[int])["bbox"] as Rect2
	assert_gt(with_border.size.x, bare.size.x + 0.5)
	assert_gt(with_border.size.y, bare.size.y + 0.5)


## The layer's composite icon holds each unit once: the Border is already behind its own shape's picture.
func test_layer_icon_holds_a_bordered_unit_once() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	assert_eq(panel._icon_keys[s["id"]], ["S:%d" % int(s["fid"])])


## A Border picked on the canvas lights its shape's row -- there is no row of its own to light -- and a
## collapsed layer opens for it.
func test_selecting_a_border_face_on_canvas_lights_its_shapes_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"], [s["border"]] as Array[int])
	var shape_row := _shape_row_for(panel, s["fid"])
	assert_not_null(shape_row)  # the layer auto-expanded for it
	assert_true(shape_row._is_active)


## ... and so does a Border's vertex or edge picked on its own (Vertex / Edge mode).
func test_picking_a_border_vertex_or_edge_lights_its_shapes_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	var border := doc.faces.get_face(s["border"])
	panel.refresh(doc, s["id"], [] as Array[int], [] as Array[int], [border.loop[0]] as Array[int])
	assert_true(_shape_row_for(panel, s["fid"])._is_active)
	var edge := TopologyOps.boundary_edge_ids(doc, s["border"])[0]
	panel.refresh(doc, s["id"], [] as Array[int], [edge] as Array[int])
	assert_true(_shape_row_for(panel, s["fid"])._is_active)


## The toolbar's Shape -> Vertex hand-off picks the Border that was clicked (so the edit focus lands on it),
## which leaves the panel's own selection naming a Border. It stands for its shape's row: it never counts as a
## second selected shape beside the row it lights, so the right-click menu stays the single-row one.
func test_a_panel_selection_naming_a_border_counts_as_its_shapes_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var lid: int = s["id"]
	panel._selected_shape_keys[panel._shape_key(lid, s["border"])] = {"layer_id": lid, "seed_id": s["border"]}
	panel.refresh(s["doc"], lid, [s["border"]] as Array[int])  # the canvas selection holds the Border too
	var lit := panel._highlighted_shape_keys()
	assert_eq(lit.keys(), [panel._shape_key(lid, s["fid"])])
	_open_shape_menu(panel, s["fid"])
	assert_eq(panel._shape_popup_mode, LayersPanel._ShapePopupMode.SINGLE)
	assert_eq(panel._shape_popup.get_item_text(0), "Duplicate")  # not a phantom multi-select's "Group"


## The cheap canvas-selection path keys the shape's row, not the Border's.
func test_update_selection_keys_a_border_face_to_its_shapes_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var shape_row := _shape_row_for(panel, s["fid"])
	assert_false(shape_row._is_active)
	assert_true(panel.update_selection([s["border"]] as Array[int], [] as Array[int], [] as Array[int], [] as Array[int]))
	assert_true(shape_row._is_active)
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["fid"])))
	assert_false(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["border"])))


func test_shape_row_right_click_two_same_layer_shapes_emits_group_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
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
	assert_eq(panel._shape_popup.get_item_text(0), "Group")  # same layer -- Group leads the multi menu
	var got: Array = []
	panel.group_requested.connect(func(lid: int, member_ids: Array[int]) -> void: got.append([lid, member_ids]))
	panel._on_shape_popup_action(LayersPanel._MultiMenuId.GROUP)
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)
	assert_size(got[0][1], 2)
	assert_eq(panel._selected_shape_keys.size(), 0)  # cleared after grouping


## --- "Move to Layer" submenu (see LayerMenu, shapes_move_to_layer_requested) -------------------
## Rows are looked up by id/type rather than by child index in this block: several of these tests
## add a layer after the first refresh, which reshuffles every index (rows are rebuilt top-first).

func _layer_row_for(panel: LayersPanel, layer_id: int) -> LayersPanel._Row:
	for child in panel._list.get_children():
		if child is LayersPanel._Row and (child as LayersPanel._Row).layer_id == layer_id:
			return child
	return null


func _shape_rows_of(panel: LayersPanel) -> Array:
	var out: Array = []
	for child in panel._list.get_children():
		if child is LayersPanel._ShapeRow:
			out.append(child)
	return out


func test_shape_row_move_to_layer_submenu_lists_layers_and_grays_out_the_source() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var src := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var sub := doc.layers.add_sub_layer(other, "Sub")
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, src, Color.RED)
	panel.refresh(doc, src)
	var row := _layer_row_for(panel, src)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = _shape_rows_of(panel)[0]
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var item_idx := panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.MOVE_TO_LAYER)
	assert_false(panel._shape_popup.is_item_disabled(item_idx))  # two other layers to move onto
	assert_eq(panel._move_menu.item_count, 5)  # "New Layer" + its separator + the three layers
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(LayerMenu.NEW_LAYER)))
	assert_true(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(src)))  # already there
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(other)))
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(sub)))


## "New Layer" is a destination even when the shape's own layer is the only one, so the parent item
## is never disabled any more (it used to be, with nothing else to move onto).
func test_shape_row_move_to_layer_item_stays_enabled_when_document_has_one_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var only := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, only, Color.RED)
	panel.refresh(doc, only)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	var item_idx := panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.MOVE_TO_LAYER)
	assert_false(panel._shape_popup.is_item_disabled(item_idx))
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(LayerMenu.NEW_LAYER)))
	assert_true(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(only)))  # already there


func test_move_menu_pick_emits_every_selected_shape_in_one_batch() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("Target")
	await _await_frames(1)
	for i in [0, 1]:
		var r: LayersPanel._ShapeRow = _shape_rows_of(panel)[i]
		r.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
		r._gui_input(_ctrl_click(Vector2(r._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	var got: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: got.append([seed_ids, lid]))
	panel._on_move_menu_action(target)
	assert_eq(got.size(), 1)
	assert_size(got[0][0], 2)
	assert_eq(got[0][1], target)
	assert_eq(panel._selected_shape_keys.size(), 0)  # one-shot, same as every other row action


## The "New Layer" pick names no existing layer, so no selected shape counts as already there: every
## one goes, carrying the sentinel for the shell to resolve.
func test_move_menu_new_layer_pick_emits_every_selected_shape_with_the_sentinel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	for i in [0, 1]:
		var r: LayersPanel._ShapeRow = _shape_rows_of(panel)[i]
		r.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
		r._gui_input(_ctrl_click(Vector2(r._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	var got: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: got.append([seed_ids, lid]))
	panel._on_move_menu_action(LayerMenu.NEW_LAYER)
	assert_eq(got.size(), 1)
	assert_size(got[0][0], 2)
	assert_eq(got[0][1], LayerMenu.NEW_LAYER)
	assert_eq(panel._selected_shape_keys.size(), 0)  # one-shot, same as every other row action


## Regression: dragging one row of a 2+ multi-select onto a layer/sub-layer row moved only that one
## shape -- the press collapsed the selection and the drop carried a single seed.
func test_dropping_a_multi_selected_row_on_a_layer_moves_the_whole_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("Target")
	await _await_frames(1)
	for i in [0, 1]:
		var r: LayersPanel._ShapeRow = _shape_rows_of(panel)[i]
		r.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
		r._gui_input(_ctrl_click(Vector2(r._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	var dragged: LayersPanel._ShapeRow = _shape_rows_of(panel)[0]
	var multi: Array = []
	var single: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: multi.append([seed_ids, lid]))
	panel.shape_move_to_layer_requested.connect(func(seed_id: int, lid: int) -> void: single.append([seed_id, lid]))
	panel._on_shape_dropped_on_layer(dragged.seed_id, target)
	assert_empty(single)
	assert_eq(multi.size(), 1)
	assert_size(multi[0][0], 2)
	assert_eq(multi[0][1], target)


func test_dropping_an_unselected_row_on_a_layer_moves_just_that_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("Target")
	await _await_frames(1)
	var rows := _shape_rows_of(panel)
	var multi: Array = []
	var single: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: multi.append([seed_ids, lid]))
	panel.shape_move_to_layer_requested.connect(func(seed_id: int, lid: int) -> void: single.append([seed_id, lid]))
	panel._on_shape_dropped_on_layer((rows[0] as LayersPanel._ShapeRow).seed_id, target)
	assert_empty(multi)
	assert_eq(single.size(), 1)


## Regression: a multi-select made on the CANVAS only highlights its rows (never enters
## `_selected_shape_keys`), so a right-click on one of them collapsed the selection to that row and the
## "Move to Layer" menu then moved a single shape.
func test_right_click_on_a_canvas_multi_selected_row_keeps_the_whole_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("Target")
	await _await_frames(1)
	var fids: Array[int] = []
	for f in TopologyOps.layer_shapes(doc, s["id"]):
		fids.append(int(f["seed_id"]))
	panel.refresh(doc, s["id"], fids)
	assert_eq(panel._selected_shape_keys.size(), 0)  # highlighted only -- the dict never saw them
	var r: LayersPanel._ShapeRow = _shape_rows_of(panel)[0]
	r.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	r._gui_input(_right_click(Vector2(r._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 2)
	assert_eq(panel._shape_popup.get_item_text(0), "Group")  # the MULTI menu, not the single-shape one
	var got: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: got.append([seed_ids, lid]))
	panel._on_move_menu_action(target)
	assert_eq(got.size(), 1)
	assert_size(got[0][0], 2)


## A plain click on one row of a multi-select still collapses to that row (once the button is up).
func test_plain_click_on_a_multi_selected_row_still_collapses_to_it() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	for i in [0, 1]:
		var r: LayersPanel._ShapeRow = _shape_rows_of(panel)[i]
		r.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
		r._gui_input(_ctrl_click(Vector2(r._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	var pick: LayersPanel._ShapeRow = _shape_rows_of(panel)[0]
	pick._gui_input(_click(Vector2(pick._name_x() + 5.0, 13.0)))
	await _await_frames(2)
	assert_eq(panel._selected_shape_keys.size(), 1)


func test_move_menu_pick_skips_shapes_already_on_the_target() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var src: int = s["id"]
	await _await_frames(1)
	var row1: LayersPanel._ShapeRow = _shape_rows_of(panel)[0]
	row1.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var got: Array = []
	panel.shapes_move_to_layer_requested.connect(func(seed_ids: Array[int], lid: int) -> void: got.append([seed_ids, lid]))
	panel._on_move_menu_action(src)  # the layer it's already on -- nothing to move
	assert_empty(got)                # so the shell never pushes a dead undo step
	assert_eq(panel._selected_shape_keys.size(), 0)


func test_cross_layer_multi_select_right_click_offers_move_but_not_group() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, b, Color.BLUE)
	panel.refresh(doc, a)
	for i in [0, 1]:  # expand both layer rows (b is top-first, so its row comes first)
		var lrow: LayersPanel._Row = panel._list.get_child(i * 2)
		lrow.size = Vector2(200.0, LayersPanel._Row.ROW_H)
		lrow._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
		await _await_frames(1)
	var b_shape: LayersPanel._ShapeRow = panel._list.get_child(1)
	b_shape.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	b_shape._gui_input(_ctrl_click(Vector2(b_shape._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var a_shape: LayersPanel._ShapeRow = panel._list.get_child(3)
	a_shape.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	a_shape._gui_input(_ctrl_click(Vector2(a_shape._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	a_shape = panel._list.get_child(3)
	a_shape.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	a_shape._gui_input(_right_click(Vector2(a_shape._name_x() + 5.0, 13.0)))
	# Group needs one common source layer; Move to Layer does not -- so only the latter is offered.
	var texts := _popup_texts(panel._shape_popup)
	assert_false(texts.has("Group"))
	assert_true(texts.has("Move to Layer"))
	# Both source layers stay enabled: moving onto either one consolidates the rest there.
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(a)))
	assert_false(panel._move_menu.is_item_disabled(panel._move_menu.get_item_index(b)))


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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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
	assert_eq(int(got[0][0]["seed_id"]), fid)
	panel2.refresh(doc, id)
	var restored_row: LayersPanel._ShapeRow = panel2._list.get_child(1)
	assert_true(restored_row._is_active)


func test_rekey_asset_moves_state_without_reloading() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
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


## --- Line rows (.claude/docs/LINES.md) ----------------------------------------------------------

func _one_line_expanded(panel: LayersPanel) -> Dictionary:
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer_id)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	panel.refresh(doc, layer_id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	return {"doc": doc, "layer_id": layer_id, "line_id": lid}


func test_a_line_only_layer_has_a_clickable_chevron() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_one_line_expanded(panel)
	await _await_frames(1)
	assert_eq(panel._list.get_child_count(), 2)  # layer row + the one Line row
	assert_true(panel._list.get_child(1) is LayersPanel._LineRow)


func test_line_row_plain_click_selects_and_emits_line_id() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	var got: Array = []
	panel.panel_selection_changed.connect(func(shapes: Array) -> void: got.append(shapes))
	var select_got: Array = []
	panel.line_select_requested.connect(func(layer_id: int, line_id: int) -> void: select_got.append([layer_id, line_id]))
	row._gui_input(_click(Vector2(row._name_x() + 5.0, 13.0)))
	assert_eq(select_got, [[s["layer_id"], s["line_id"]]])
	assert_eq(got[-1].size(), 1)
	assert_eq(int(got[-1][0]["line_id"]), s["line_id"])
	await _await_frames(1)
	var refreshed: LayersPanel._LineRow = panel._list.get_child(1)
	assert_true(refreshed._is_active)


func test_clicking_a_lines_eye_icon_emits_line_visibility_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	var got: Array = []
	panel.line_visibility_set.connect(func(line_id: int, visible: bool) -> void: got.append([line_id, visible]))
	row._gui_input(_click(Vector2(row._eye_x() + 8.0, 13.0)))
	assert_eq(got, [[s["line_id"], false]])


## Eye-clicking one row of a 2+ multi-selected Line set applies the toggle to every selected Line at
## once (line_visibility_batch_set), not just the row under the mouse -- and the plain single-Line
## signal must NOT also fire.
func test_line_row_eye_click_with_multi_select_emits_line_visibility_batch_set() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer_id)
	var lid1 := doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	var v3 := doc.vertices.add(Vector2(8, 0))
	var v4 := doc.vertices.add(Vector2(12, 0))
	doc.edges.add(v3, v4, layer_id)
	var lid2 := doc.lines.add(PackedInt32Array([v3, v4]), layer_id)
	panel.refresh(doc, layer_id)
	var layer_row: LayersPanel._Row = panel._list.get_child(0)
	layer_row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	layer_row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var row1: LayersPanel._LineRow = panel._list.get_child(1)
	row1.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row1._gui_input(_ctrl_click(Vector2(row1._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	var row2: LayersPanel._LineRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row2._gui_input(_ctrl_click(Vector2(row2._name_x() + 5.0, 13.0)))
	await _await_frames(1)
	assert_eq(panel._selected_line_keys.size(), 2)
	var batch_got: Array = []
	panel.line_visibility_batch_set.connect(func(ids: Array, on: bool) -> void: batch_got.append([ids, on]))
	var single_got: Array = []
	panel.line_visibility_set.connect(func(line_id: int, on: bool) -> void: single_got.append([line_id, on]))
	var eye_row: LayersPanel._LineRow = panel._list.get_child(1)
	eye_row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	eye_row._gui_input(_click(Vector2(eye_row._eye_x() + 8.0, 13.0)))
	assert_empty(single_got)
	assert_eq(batch_got.size(), 1)
	assert_eq(batch_got[0][1], false)
	var ids: Array = batch_got[0][0]
	assert_eq(ids.size(), 2)
	assert_true(ids.has(lid1))
	assert_true(ids.has(lid2))


func test_ctrl_clicking_a_lines_eye_asks_for_a_solo_not_a_toggle() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], lines: Array[int]) -> void:
		solo_got.append([layers, shapes, lines]))
	var toggled: Array = []
	panel.line_visibility_set.connect(func(line_id: int, on: bool) -> void: toggled.append([line_id, on]))
	panel.line_visibility_batch_set.connect(func(ids: Array, on: bool) -> void: toggled.append([ids, on]))
	row._gui_input(_ctrl_click(Vector2(row._eye_x() + 8.0, 13.0)))
	assert_eq(solo_got, [[[], [], [s["line_id"]]]])
	assert_empty(toggled)
	assert_true(row._visible_on)


## A Line's eye has no preview alpha: its hint is the solo alone, and only over the eye.
func test_a_lines_eye_tooltip_hints_ctrl_click_only() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	var tip := row._get_tooltip(Vector2(row._eye_x() + 8.0, 13.0))
	assert_contains(tip, "Ctrl+click")
	assert_false(tip.contains("alpha"))
	assert_eq(row._get_tooltip(Vector2(60.0, 13.0)), row.tooltip_text)


func test_double_click_line_row_starts_rename_and_commit_emits_line_rename_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	var got: Array = []
	panel.line_rename_requested.connect(func(line_id: int, new_name: String) -> void: got.append([line_id, new_name]))
	row._gui_input(_click(Vector2(row._name_x() + 5.0, 13.0), true))
	row._edit.text = "Fence"
	row._on_rename_submitted("Fence")
	assert_eq(got, [[s["line_id"], "Fence"]])


## Delete lives only in the Line row's context menu (see _LineRow._show_trash's own doc comment --
## the hover-trash icon is deliberately off, same as _ShapeRow, since it would overlap the eye icon).
func test_line_context_menu_delete_emits_line_delete_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_right_click(Vector2(row._name_x() + 5.0, 13.0)))
	var got: Array = []
	panel.line_delete_requested.connect(func(line_id: int) -> void: got.append(line_id))
	panel._on_line_popup_action(LayersPanel._LineMenuId.DELETE)
	assert_eq(got, [s["line_id"]])


func test_ctrl_click_line_row_toggles_multi_select_without_selecting() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_one_line_expanded(panel)
	await _await_frames(1)
	var select_got: Array = []
	panel.line_select_requested.connect(func(_l: int, _s: int) -> void: select_got.append(true))
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_ctrl_click(Vector2(row._name_x() + 5.0, 13.0)))
	assert_eq(select_got, [])  # ctrl-click toggles multi-select, never selects
	assert_eq(panel._selected_line_keys.size(), 1)


func test_selecting_a_line_clears_a_previously_selected_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var v1 := doc.vertices.add(Vector2(20, 20))
	var v2 := doc.vertices.add(Vector2(24, 20))
	doc.edges.add(v1, v2, layer_id)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	panel.refresh(doc, layer_id)
	var lrow: LayersPanel._Row = panel._list.get_child(0)
	lrow.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	lrow._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 1)
	await _await_frames(1)
	var line_row: LayersPanel._LineRow = panel._list.get_child(2)
	line_row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	line_row._gui_input(_click(Vector2(line_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._selected_shape_keys.size(), 0)
	assert_eq(panel._selected_line_keys.size(), 1)


func test_line_row_right_click_opens_move_to_layer_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	var doc: AssetDocument = s["doc"]
	doc.layers.add("Other")
	# Adding a layer shifts the whole top-first row list (a fresh layer lands topmost) -- expansion
	# state itself persists across refresh() (_expanded is panel-level, not reset here), so just
	# re-refresh and locate the Line row by type instead of assuming a fixed child index.
	panel.refresh(doc, s["layer_id"])
	await _await_frames(1)
	var row: LayersPanel._LineRow = null
	for child in panel._list.get_children():
		if child is LayersPanel._LineRow:
			row = child
			break
	assert_not_null(row)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_right_click(Vector2(row._name_x() + 5.0, 13.0)))
	assert_true(panel._line_popup.item_count > 0)


func test_line_move_menu_action_emits_line_move_to_layer_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var other := doc.layers.add("Other")
	panel.refresh(doc, s["layer_id"])
	panel._selected_line_keys.clear()
	panel._selected_line_keys[panel._line_key(s["layer_id"], s["line_id"])] = {"layer_id": s["layer_id"], "line_id": s["line_id"]}
	var got: Array = []
	panel.line_move_to_layer_requested.connect(func(line_id: int, target_layer_id: int) -> void: got.append([line_id, target_layer_id]))
	panel._on_line_move_menu_action(other)
	assert_eq(got, [[s["line_id"], other]])


func test_line_move_menu_new_layer_pick_emits_the_sentinel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	var doc: AssetDocument = s["doc"]
	panel.refresh(doc, s["layer_id"])
	panel._selected_line_keys.clear()
	panel._selected_line_keys[panel._line_key(s["layer_id"], s["line_id"])] = {"layer_id": s["layer_id"], "line_id": s["line_id"]}
	var got: Array = []
	panel.line_move_to_layer_requested.connect(func(line_id: int, target_layer_id: int) -> void: got.append([line_id, target_layer_id]))
	panel._on_line_move_menu_action(LayerMenu.NEW_LAYER)
	assert_eq(got, [[s["line_id"], LayerMenu.NEW_LAYER]])


## "New Layer" is a destination in a one-layer document too, so the Line menu's parent item stays on.
func test_line_row_move_to_layer_item_stays_enabled_when_document_has_one_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_one_line_expanded(panel)
	await _await_frames(1)
	var row: LayersPanel._LineRow = null
	for child in panel._list.get_children():
		if child is LayersPanel._LineRow:
			row = child
			break
	assert_not_null(row)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_right_click(Vector2(row._name_x() + 5.0, 13.0)))
	var idx := panel._line_popup.get_item_index(LayersPanel._LineMenuId.MOVE_TO_LAYER)
	assert_false(panel._line_popup.is_item_disabled(idx))


## --- Close Path / Open Path (.claude/docs/LINES.md) --------------------------------------------

func test_line_context_menu_close_path_disabled_below_three_points() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)  # a 2-point line -- can never close
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_right_click(Vector2(row._name_x() + 5.0, 13.0)))
	assert_true(panel._line_popup.is_item_disabled(panel._line_popup.get_item_index(LayersPanel._LineMenuId.CLOSE_PATH)))


func test_line_context_menu_close_path_click_emits_line_close_requested() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(v1, v2, layer_id)
	doc.edges.add(v2, v3, layer_id)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), layer_id)
	panel.refresh(doc, layer_id)
	var lrow: LayersPanel._Row = panel._list.get_child(0)
	lrow.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	lrow._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var row: LayersPanel._LineRow = panel._list.get_child(1)
	row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row._gui_input(_right_click(Vector2(row._name_x() + 5.0, 13.0)))
	assert_false(panel._line_popup.is_item_disabled(panel._line_popup.get_item_index(LayersPanel._LineMenuId.CLOSE_PATH)))
	var got: Array = []
	panel.line_close_requested.connect(func(line_id: int) -> void: got.append(line_id))
	panel._on_line_popup_action(LayersPanel._LineMenuId.CLOSE_PATH)
	assert_eq(got, [lid])


func test_shape_context_menu_open_path_disabled_without_a_selected_edge() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)  # no selected_edges passed -- nothing selected
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_true(panel._shape_popup.is_item_disabled(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.OPEN_PATH)))


func test_shape_context_menu_open_path_enabled_and_emits_with_one_selected_boundary_edge() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	var eid := TopologyOps.boundary_edge_ids(doc, fid)[0]
	# One boundary edge selected (Edge mode) -- _shapes_have_selection already auto-expands the
	# layer on this same refresh() call (see _add_layer_row), so no chevron click is needed here;
	# clicking it anyway would TOGGLE an already-expanded layer back closed.
	panel.refresh(doc, id, [] as Array[int], [eid] as Array[int])
	var shape_row: LayersPanel._ShapeRow = panel._list.get_child(1)
	shape_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	shape_row._gui_input(_right_click(Vector2(shape_row._name_x() + 5.0, 13.0)))
	assert_false(panel._shape_popup.is_item_disabled(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.OPEN_PATH)))
	var got: Array = []
	panel.shape_open_path_requested.connect(func(seed_id: int, edge_id: int) -> void: got.append([seed_id, edge_id]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.OPEN_PATH)
	assert_eq(got, [[fid, eid]])



# --- Layer Border / compound shapes (.claude/docs/LAYER_BORDERS.md, COMPOUND_SHAPES.md) -------

func _border_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var art := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, id, Color.RED)
	var art2 := TopologyOps.add_default_shape(doc, Vector2i(14, 4), 2, id, Color.RED)
	var primary := LayerBorder.apply(doc, id, LayerBorder.plan(doc, id))
	return {"doc": doc, "id": id, "art": art, "art2": art2, "primary": primary}


func _shape_row_for(panel: LayersPanel, seed_id: int) -> LayersPanel._ShapeRow:
	for child in panel._list.get_children():
		if child is LayersPanel._ShapeRow and (child as LayersPanel._ShapeRow).seed_id == seed_id:
			return child
	return null


func _expand_first_layer(panel: LayersPanel) -> void:
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	panel._thumb_scheduler.flush()  # thumbnails build progressively -- land them all for the asserts


func _shape_rows(panel: LayersPanel) -> Array[LayersPanel._ShapeRow]:
	var out: Array[LayersPanel._ShapeRow] = []
	for child in panel._list.get_children():
		if child is LayersPanel._ShapeRow:
			out.append(child)
	return out


## The layer menu's Layer Border entry is ONE item whatever the layer holds: the settings panel is where a
## border is added, updated, copied, pasted and removed (.claude/docs/LAYER_BORDERS.md "UI").
func test_the_layer_menu_has_one_layer_border_item_that_opens_the_settings() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row: LayersPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	var texts := _popup_texts(panel._popup)
	assert_true(texts.has("Layer Border…"))
	for t in ["Add Layer Border", "Copy Border Style", "Paste Border Style", "Remove Layer Border"]:
		assert_false(texts.has(t), t)
	var got: Array[int] = []
	panel.layer_border_settings_requested.connect(func(lid: int) -> void: got.append(lid))
	panel._on_popup_action(LayersPanel._MenuId.LAYER_BORDER_SETTINGS)
	assert_eq(got, [id])


func test_the_layer_menu_has_the_same_single_item_once_a_border_exists() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	panel.has_border_style_clipboard = true
	var texts := _layer_menu_texts(panel, s["id"])
	assert_true(texts.has("Layer Border…"))
	for t in ["Add Layer Border", "Copy Border Style", "Paste Border Style", "Remove Layer Border"]:
		assert_false(texts.has(t), t)


func test_an_instance_layer_has_no_layer_border_item() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	doc.layers.get_layer(id).instance_root = id
	panel.refresh(doc, id)
	assert_false(_layer_menu_texts(panel, id).has("Layer Border…"))


## Two separate pieces of art get two border SHAPES -- two rows, each a border row.
func test_each_separate_border_piece_is_its_own_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	var primaries := LayerBorder.primaries_of(doc, s["id"])
	assert_eq(primaries.size(), 2)  # two separate pieces of art
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	assert_eq(_shape_rows(panel).size(), 4)  # two borders + the two art shapes
	for fid in primaries:
		var border_row := _shape_row_for(panel, fid)
		assert_not_null(border_row)
		assert_true(border_row.is_layer_border)
		assert_true(border_row._rename_enabled())  # an ordinary, user-editable shape -- only styled as generated


## A rect face at [x0, x1] x [y0, y1] with its own vertices and edges.
func _rect_face(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var loop := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		loop.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
	return doc.faces.add(loop, layer, Color.RED)


## A border around a hollow frame of art is ONE shape split around its gap: selecting one of its parts
## on canvas lights that shape's row.
func test_selecting_a_part_on_canvas_lights_its_border_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	_rect_face(doc, id, 0, 0, 12, 2)
	_rect_face(doc, id, 0, 10, 12, 12)
	_rect_face(doc, id, 0, 2, 2, 10)
	_rect_face(doc, id, 10, 2, 12, 10)
	LayerBorder.apply(doc, id, LayerBorder.plan(doc, id))
	var primaries := LayerBorder.primaries_of(doc, id)
	assert_eq(primaries.size(), 1)
	var members := LayerBorder.border_faces(doc, id)
	assert_gt(members.size(), 1, "the gap splits the one border shape into touching parts")
	var part := members[1]
	assert_eq(doc.faces.get_face(part).part_of, primaries[0])
	panel.refresh(doc, id, [part] as Array[int])
	var border_row := _shape_row_for(panel, primaries[0])
	assert_not_null(border_row)
	assert_true(border_row._is_active)


func test_border_row_menu_offers_update_and_simplify_but_not_color_or_width() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var border_row := _shape_row_for(panel, primary)
	border_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_right_click(Vector2(border_row._name_x() + 5.0, 13.0)))
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.UPDATE_LAYER_BORDER), -1)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.SIMPLIFY_LAYER_BORDER), -1)
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.ADD_BORDER), -1)
	for i in panel._shape_popup.item_count:
		var label := panel._shape_popup.get_item_text(i)
		assert_false(label == "Border Color…" or label == "Border Width…", label)  # the row's own swatch and number now


func test_border_row_update_item_emits_the_primary_id() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var got: Array = []
	panel.layer_border_update_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	var border_row := _shape_row_for(panel, primary)
	border_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_right_click(Vector2(border_row._name_x() + 5.0, 13.0)))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.UPDATE_LAYER_BORDER)
	assert_eq(got, [primary])


func test_border_row_shows_the_recipe_colour_and_width() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	var layer := doc.layers.get_layer(s["id"])
	layer.border.rings[0].color = Color("#336699")
	layer.border.rings[0].width_px = 3.5
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var row := _shape_row_for(panel, s["primary"])
	assert_eq(row._border_color, Color("#336699"))
	assert_eq(row._border_width_text(), "3.5")
	row._border_width_px = 5.0
	assert_eq(row._border_width_text(), "5")  # no trailing zeros


func test_each_ring_of_a_layer_border_shows_its_own_colour_and_width() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	var draft := doc.layers.get_layer(s["id"]).border.duplicate()
	draft.rings[0].width_px = 3.0
	draft.rings[0].color = Color("#112233")
	draft.rings.append(LayerBorderRecipe.Ring.new(2.5, Color("#aabbcc")))
	LayerBorder.apply(doc, s["id"], LayerBorder.plan(doc, s["id"], draft))
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var inner := _shape_row_for(panel, LayerBorder.primaries_of(doc, s["id"], 0)[0])
	assert_eq(inner._border_color, Color("#112233"))
	assert_eq(inner._border_width_text(), "3")
	var outer := _shape_row_for(panel, LayerBorder.primaries_of(doc, s["id"], 1)[0])
	assert_eq(outer._border_color, Color("#aabbcc"))
	assert_eq(outer._border_width_text(), "2.5")


func test_only_a_layer_border_row_has_the_colour_and_width_buttons() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var art_row := _shape_row_for(panel, s["art"])
	art_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	assert_eq(art_row._border_ctl_w(), 0.0)
	assert_false(art_row._border_swatch_rect().has_area())
	var border_row := _shape_row_for(panel, s["primary"])
	border_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	assert_gt(border_row._border_ctl_w(), 0.0)
	assert_true(border_row._border_swatch_rect().has_area())
	assert_gt(border_row._border_width_rect().position.x, border_row._border_swatch_rect().end.x - 0.01)
	assert_lt(border_row._border_width_rect().end.x, border_row._eye_x() + 0.01)  # sits left of the eye


func test_clicking_the_border_swatch_and_number_emit_colour_and_settings_requests() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var got: Array = []
	panel.layer_border_color_requested.connect(func(seed_id: int, at: Vector2) -> void: got.append(["color", seed_id]))
	panel.layer_border_settings_requested.connect(func(layer_id: int) -> void: got.append(["settings", layer_id]))
	var border_row := _shape_row_for(panel, primary)
	border_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_click(border_row._border_swatch_rect().get_center()))
	border_row._gui_input(_click(border_row._border_width_rect().get_center()))
	assert_eq(got, [["color", primary], ["settings", s["id"]]])


func test_clicking_the_border_buttons_neither_selects_nor_toggles_the_eye() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var pressed: Array = []
	var toggled: Array = []
	var border_row := _shape_row_for(panel, primary)
	border_row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	border_row.pressed.connect(func() -> void: pressed.append(true))
	border_row.toggled_visible.connect(func(on: bool) -> void: toggled.append(on))
	border_row._gui_input(_click(border_row._border_swatch_rect().get_center()))
	border_row._gui_input(_click(border_row._border_width_rect().get_center()))
	assert_eq(pressed, [])
	assert_eq(toggled, [])
	assert_null(border_row._get_drag_data(border_row._border_swatch_rect().get_center()))


func test_border_row_simplify_item_emits_the_primary_id() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var border_row := _shape_row_for(panel, primary)
	border_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_right_click(Vector2(border_row._name_x() + 5.0, 13.0)))
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.SIMPLIFY_LAYER_BORDER), -1)
	var got: Array = []
	panel.layer_border_simplify_requested.connect(func(seed_id: int) -> void: got.append(seed_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.SIMPLIFY_LAYER_BORDER)
	assert_eq(got, [primary])


func test_an_ordinary_shape_row_keeps_its_normal_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var art_row := _shape_row_for(panel, s["art"])
	assert_false(art_row.is_layer_border)
	art_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	art_row._gui_input(_right_click(Vector2(art_row._name_x() + 5.0, 13.0)))
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.UPDATE_LAYER_BORDER), -1)
	assert_eq(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.SIMPLIFY_LAYER_BORDER), -1)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.ADD_BORDER), -1)




# --- Grid view (.claude/docs/LAYERS_PANEL.md "Grid view") -------------------------------------------

## A mounted panel in the grid view, three shapes on one layer, the layer expanded.
func _grid_three_shapes(panel: LayersPanel) -> Dictionary:
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, id, Color.GREEN)
	var c := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 8, id, Color.BLUE)
	panel.refresh(doc, id)
	return {"doc": doc, "id": id, "a": a, "b": b, "c": c}


func _tiles(panel: LayersPanel) -> Array[ShapeTile]:
	var out: Array[ShapeTile] = []
	for child in panel._items():
		if child is ShapeTile and not child.is_queued_for_deletion():
			out.append(child)
	return out


func _tile_for(panel: LayersPanel, seed_id: int) -> ShapeTile:
	for t in _tiles(panel):
		if t.seed_id == seed_id:
			return t
	return null


func _press_tile(tile: ShapeTile, mb: InputEventMouseButton) -> void:
	tile.size = Vector2(64.0, 64.0)
	tile._gui_input(mb)


func test_grid_view_builds_one_tile_flow_of_tiles_instead_of_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	assert_eq(_shape_rows(panel).size(), 0)
	var tiles := _tiles(panel)
	assert_eq(tiles.size(), 3)
	assert_true(panel._list.get_child(1) is TileFlow)
	for t in tiles:
		assert_true(t.has_art())
	assert_eq(tiles[0].seed_id, int(s["a"]))


## A shape's Border is not a tile of its own in the grid: the shape's one tile pictures it and carries the badge.
func test_grid_view_folds_a_border_into_its_shapes_tile() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _bordered_shape_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var tiles := _tiles(panel)
	assert_eq(tiles.size(), 1)
	assert_eq(tiles[0].seed_id, s["fid"])
	assert_true(tiles[0].has_border)
	assert_contains(tiles[0].tooltip_body(), "Border")


## The tile's picture is the shape WITH its Border behind it, so the art fits the Border's rim too.
func test_grid_tile_picture_includes_the_border() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _bordered_shape_doc()
	var doc: AssetDocument = s["doc"]
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var bare := ShapeThumbnail.build(doc, [s["fid"]] as Array[int])["bbox"] as Rect2
	assert_gt(_tiles(panel)[0].look.bbox.size.x, bare.size.x + 0.5)


## In the grid a Line is a tile too -- its stroke band -- in its layer's TileFlow after the shapes.
func test_grid_view_shows_lines_as_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	panel._thumb_scheduler.flush()
	var tile: LineTile = null
	for child in panel._items():
		assert_false(child is LayersPanel._LineRow)
		if child is LineTile and (child as LineTile).line_id == int(s["line_id"]):
			tile = child
	assert_not_null(tile)
	assert_true(tile.has_art())
	assert_true(tile.get_parent() is TileFlow)


## A Line tile routes its gestures like a Line row: a click selects the Line.
func test_a_line_tile_click_selects_the_line() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var tile: LineTile = null
	for child in panel._items():
		if child is LineTile:
			tile = child
	var got: Array[int] = []
	panel.line_select_requested.connect(func(_lid: int, line_id: int) -> void: got.append(line_id))
	tile.size = Vector2(64.0, 64.0)
	tile._gui_input(_click(Vector2(20.0, 40.0)))
	assert_eq(got, [int(s["line_id"])])


func test_a_tile_click_selects_it_and_ctrl_click_adds_another() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	_press_tile(_tile_for(panel, s["a"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 1)
	_press_tile(_tile_for(panel, s["b"]), _ctrl_click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)
	assert_true(_tile_for(panel, s["a"]).is_row_active())
	assert_true(_tile_for(panel, s["b"]).is_row_active())


## Ctrl+click on a tile's eye corner solos like a row's eye: the selection's tiles all stay, the clicked first.
func test_a_tile_eye_ctrl_click_keeps_the_selected_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	_press_tile(_tile_for(panel, s["a"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	_press_tile(_tile_for(panel, s["b"]), _ctrl_click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], lines: Array[int]) -> void:
		solo_got.append([layers, shapes, lines]))
	_press_tile(_tile_for(panel, s["b"]), _ctrl_click(Vector2(60.0, 4.0)))  # b's eye corner
	assert_eq(solo_got, [[[], [int(s["b"]), int(s["a"])], []]])  # the unselected c is left out
	_press_tile(_tile_for(panel, s["c"]), _ctrl_click(Vector2(60.0, 4.0)))  # c is outside the selection
	assert_eq(solo_got[1], [[], [int(s["c"])], []])


## ... and a Line tile's.
func test_a_line_tile_eye_ctrl_click_asks_for_a_solo() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	var tile: LineTile = null
	for child in panel._items():
		if child is LineTile:
			tile = child
	var solo_got: Array = []
	panel.visibility_solo_requested.connect(func(layers: Array[int], shapes: Array[int], lines: Array[int]) -> void:
		solo_got.append([layers, shapes, lines]))
	tile.size = Vector2(64.0, 64.0)
	tile._gui_input(_ctrl_click(Vector2(60.0, 4.0)))
	assert_eq(solo_got, [[[], [], [int(s["line_id"])]]])


## Shift-range walks the tiles in their on-screen (row-major) order, like rows top to bottom.
func test_shift_click_selects_the_tile_range() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	_press_tile(_tile_for(panel, s["a"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	_press_tile(_tile_for(panel, s["c"]), _shift_click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 3)


func test_update_selection_flips_tile_highlight_in_place() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tile_b := _tile_for(panel, s["b"])
	var faces: Array[int] = [int(s["b"])]
	assert_true(panel.update_selection(faces, [], [], []))
	assert_true(is_same(_tile_for(panel, s["b"]), tile_b))  # no rebuild
	assert_true(tile_b.is_row_active())
	assert_false(_tile_for(panel, s["a"]).is_row_active())


func test_preview_alpha_and_flash_warning_reach_a_tile() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	panel.set_shape_preview_alpha(s["a"], 0.4)
	assert_eq(_tile_for(panel, s["a"])._preview_alpha, 0.4)
	panel.flash_shape_warning(s["b"], "clash")
	assert_eq(_tile_for(panel, s["b"])._warning_text, "clash")


func test_f2_renames_the_selected_tile() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	_press_tile(_tile_for(panel, s["b"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	panel._mouse_over = true
	assert_true(panel.try_rename_selected())
	assert_true(_tile_for(panel, s["b"])._renaming)


## Size / Cols only reflow the live grid -- the same tiles stay; a List <-> Grid switch rebuilds.
func test_resizing_reflows_but_switching_view_rebuilds() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tile_a := _tile_for(panel, s["a"])
	panel._view_bar.set_columns(2)
	var flow: TileFlow = panel._list.get_child(1)
	assert_eq(flow.columns(), 2)
	assert_true(is_same(_tile_for(panel, s["a"]), tile_a))
	panel._view_bar.set_mode(LayersViewBar.Mode.LIST)
	await _await_frames(1)
	assert_eq(_tiles(panel).size(), 0)
	assert_eq(_shape_rows(panel).size(), 3)


## Rebuilding the dock re-reads no thumbnail whose shape did not change -- only the edited one.
func test_thumbnails_are_rebuilt_only_for_a_changed_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var doc: AssetDocument = s["doc"]
	var built := panel._thumbs.builds
	assert_eq(built, 3)
	panel.refresh(doc, s["id"])
	assert_eq(panel._thumbs.builds, built)
	doc.faces.set_fill(s["b"], Color.WHITE)
	panel.refresh(doc, s["id"])
	assert_eq(panel._thumbs.builds, built)  # queued, not built during the refresh
	assert_true(_tile_for(panel, s["b"]).look.pending)
	panel._thumb_scheduler.flush()
	assert_eq(panel._thumbs.builds, built + 1)
	assert_false(_tile_for(panel, s["b"]).look.pending)


## A refresh never builds a thumbnail: it queues it, keeps drawing the stale art (or a placeholder)
## and the scheduler lands it, on-screen tiles first, within its per-frame budget.
func test_a_refresh_queues_thumbnails_instead_of_building_them() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	panel._expanded[s["id"]] = true
	panel.refresh(s["doc"], s["id"])
	assert_eq(panel._thumbs.builds, 0)
	assert_eq(panel._thumb_scheduler.pending(), 3)
	for t in _tiles(panel):
		assert_false(t.has_art())
		assert_true(t.look.pending)
	await _await_frames(3)
	assert_eq(panel._thumb_scheduler.pending(), 0)
	for t in _tiles(panel):
		assert_true(t.has_art())


## A Layer Border tile has no swatch/number, so in the grid its menu carries Border Color… (and Settings… always).
func test_grid_layer_border_menu_offers_color_and_settings() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel._view_bar.set_mode(LayersViewBar.Mode.GRID)
	var s := _border_doc()
	var primary: int = s["primary"]
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var tile := _tile_for(panel, primary)
	assert_true(tile.is_layer_border)
	_press_tile(tile, _right_click(Vector2(20.0, 40.0)))
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.LAYER_BORDER_COLOR), -1)
	assert_ne(panel._shape_popup.get_item_index(LayersPanel._ShapeMenuId.LAYER_BORDER_SETTINGS), -1)
	var got: Array[int] = []
	panel.layer_border_settings_requested.connect(func(layer_id: int) -> void: got.append(layer_id))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.LAYER_BORDER_SETTINGS)
	assert_eq(got, [s["id"]] as Array[int])



## A rebuild only queue_frees the old rows, which stay in `_list` until the frame ends, AHEAD of the new
## ones -- a lookup in the same frame (a menu action's refresh, then the shell's rejection flash) must
## land on the live tile, not the dying one.
func test_a_same_frame_lookup_after_a_rebuild_finds_the_live_tile() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	panel._refresh_local()
	panel.flash_shape_warning(s["b"], "clash")
	var live := _tile_for(panel, s["b"])
	assert_eq(live._warning_text, "clash")
	assert_true(is_same(panel._shape_item_for(s["b"]), live))


## A panel-local rebuild (a tile click) cannot change the document, so it trusts the thumbnails the
## last validating refresh checked instead of fingerprinting every shape again; the shell's refresh()
## validates.
func test_a_tile_click_rebuild_skips_the_thumbnail_fingerprints() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var fingerprints := panel._thumbs.fingerprints
	_press_tile(_tile_for(panel, s["a"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	assert_eq(panel._thumbs.fingerprints, fingerprints)
	panel.refresh(s["doc"], s["id"])
	assert_eq(panel._thumbs.fingerprints, fingerprints + 3)


func test_adopting_another_asset_forgets_the_thumbnails() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_grid_three_shapes(panel)
	await _expand_first_layer(panel)
	assert_gt(panel._thumbs.size(), 0)
	panel.set_asset_key("another")
	assert_eq(panel._thumbs.size(), 0)


## The view bar is parented at construction, so a panel freed without ever entering the tree takes
## it along instead of orphaning it.
func test_an_unmounted_panel_frees_its_view_bar() -> void:
	var panel := LayersPanel.new()
	var bar := panel._view_bar
	assert_true(is_same(bar.get_parent(), panel))
	panel.free()
	assert_false(is_instance_valid(bar))


# --- Row reuse (reconcile, see LayersPanel._nodes) -------------------------------------------------

## A refresh re-fills the rows it already has instead of freeing and rebuilding them.
func test_a_refresh_reuses_rows_and_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var layer_row: LayersPanel._Row = panel._list.get_child(0)
	var tile := _tile_for(panel, s["a"])
	panel.refresh(s["doc"], s["id"])
	assert_true(is_same(panel._list.get_child(0), layer_row))
	assert_true(is_same(_tile_for(panel, s["a"]), tile))
	assert_eq(panel._list.get_child_count(), 2)  # the layer row + its one TileFlow, nothing stale


## A shape moved to another layer keeps its tile (reparented into the new layer's grid), and the tile's
## gestures route with its NEW layer id -- signals are wired once and read the item's current ids.
func test_a_reused_tile_routes_with_its_new_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	var doc: AssetDocument = s["doc"]
	var other := doc.layers.add("Other")
	panel._expanded[s["id"]] = true
	panel._expanded[other] = true
	panel.refresh(doc, s["id"])
	var tile := _tile_for(panel, s["a"])
	assert_true(TopologyOps.move_shape_to_layer(doc, s["a"], other))
	panel.refresh(doc, s["id"])
	assert_true(is_same(_tile_for(panel, s["a"]), tile))
	assert_eq(tile.layer_id, other)
	var got: Array[int] = []
	panel.shape_select_requested.connect(func(lid: int, _sid: int) -> void: got.append(lid))
	_press_tile(tile, _click(Vector2(20.0, 40.0)))
	assert_eq(got, [other])


## A row's own transient state -- a warning flash, a rename in progress -- survives a refresh.
func test_a_refresh_keeps_a_rows_flash_and_rename() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	panel.flash_shape_warning(s["a"], "clash")
	var tile_b := _tile_for(panel, s["b"])
	tile_b.begin_rename()
	panel.refresh(s["doc"], s["id"])
	assert_eq(_tile_for(panel, s["a"])._warning_text, "clash")
	assert_true(_tile_for(panel, s["b"])._renaming)


## Switching assets drops every row: nothing of the old asset's rows carries over.
func test_adopting_another_asset_drops_the_rows() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tile := _tile_for(panel, s["a"])
	panel.set_asset_key("another")
	assert_eq(panel._list.get_child_count(), 0)
	panel.refresh(s["doc"], s["id"])
	assert_false(is_same(_tile_for(panel, s["a"]), tile))


# --- Readability: contrast, relative scale, icons, hover card ------------------------------------

## Dark art (house-style black) is flagged dark, so its tile draws the light well.
func test_a_dark_shape_gets_the_light_well() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	(s["doc"] as AssetDocument).faces.set_fill(s["a"], Color.BLACK)
	await _expand_first_layer(panel)
	var look := _tile_for(panel, s["a"]).look
	assert_eq(ThumbnailPainter.well_color(look.lum), ThemeProvider.COLOR_THUMB_WELL_LIGHT)
	assert_eq(ThumbnailPainter.well_color(_tile_for(panel, s["b"]).look.lum), ThemeProvider.COLOR_CANVAS_BG)


## Relative scale: a layer's tiles share the extent of its largest unit; toggling reflows the live
## tiles without a rebuild.
func test_relative_scale_shares_the_largest_extent() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tiles := _tiles(panel)
	var biggest := 0.0
	for t in tiles:
		biggest = maxf(biggest, maxf(t.look.bbox.size.x, t.look.bbox.size.y))
		assert_eq(t.look.extent, 0.0)
	var tile_a := _tile_for(panel, s["a"])
	panel._view_bar.set_relative(true)
	for t in _tiles(panel):
		assert_eq(t.look.extent, biggest)
	assert_true(is_same(_tile_for(panel, s["a"]), tile_a))
	panel._view_bar.set_relative(false)
	assert_eq(tile_a.look.extent, 0.0)


## List view: every shape row shows its thumbnail as an icon left of the name.
func test_list_rows_show_an_icon_left_of_the_name() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	panel._thumb_scheduler.flush()
	var rows := _shape_rows(panel)
	assert_eq(rows.size(), 2)
	for r in rows:
		assert_true(r.has_art())
		assert_eq(r._name_x(), LayersPanel._ShapeRow.NAME_X + LayersPanel._ShapeRow.ICON_SIZE + LayersPanel._ShapeRow.ICON_GAP + r._indent)
		assert_lt(r.icon_rect().end.x, r._name_x())


## A layer row's composite icon holds every unit of the layer AND of its sub-layers -- even collapsed.
func test_a_layer_icon_composites_its_units_and_sub_layers() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, id, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(10, 0), 2, id, Color.GREEN)
	var sub := doc.layers.add_sub_layer(id, "Group")
	TopologyOps.add_default_shape(doc, Vector2i(20, 0), 2, sub, Color.BLUE)
	panel.refresh(doc, id)  # collapsed
	panel._thumb_scheduler.flush()
	await _await_frames(1)  # composites redraw once per frame of landings
	var row := _layer_row_for(panel, id)
	assert_eq(row.icon_parts().size(), 3)


## The hover card: a tile shows it anywhere, a list row only on its icon -- with the name and size.
func test_the_hover_card_shows_for_a_tile_and_a_row_icon_only() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tile := _tile_for(panel, s["a"])
	tile.size = Vector2(64, 64)
	assert_true(panel._card_try_show(tile, Vector2(30, 30)))
	assert_true(panel._card.is_showing())
	assert_eq(panel._card.title(), tile._name)
	panel._card_hide()
	assert_false(panel._card.is_showing())
	panel._view_bar.set_mode(LayersViewBar.Mode.LIST)
	await _await_frames(1)
	panel._thumb_scheduler.flush()
	var row := _shape_rows(panel)[0]
	row.size = Vector2(240, LayersPanel._ShapeRow.ROW_H)
	assert_false(panel._card_try_show(row, Vector2(row._name_x() + 10.0, 13.0)))
	assert_false(panel._card.is_showing())
	assert_true(panel._card_try_show(row, row.icon_rect().get_center()))
	assert_true(panel._card.is_showing())


## A press on the item hides the card (and cancels a dwell).
func test_a_press_hides_the_hover_card() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var tile := _tile_for(panel, s["a"])
	tile.size = Vector2(64, 64)
	panel._card_try_show(tile, Vector2(30, 30))
	_press_tile(tile, _click(Vector2(30, 30)))
	assert_false(panel._card.is_showing())


# --- Interaction: filter, expand all, Ctrl+wheel, arrows, box select -------------------------------

## Two layers: "Head" (shapes Eye, Mouth) and "Body" (shape Belly).
func _named_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var head := doc.layers.order()[0]
	doc.layers.get_layer(head).name = "Head"
	var eye := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, head, Color.RED)
	var mouth := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 2, head, Color.RED)
	doc.faces.get_face(eye).name = "Eye"
	doc.faces.get_face(mouth).name = "Mouth"
	var body := doc.layers.add("Body")
	var belly := TopologyOps.add_default_shape(doc, Vector2i(0, 10), 4, body, Color.BLUE)
	doc.faces.get_face(belly).name = "Belly"
	return {"doc": doc, "head": head, "body": body, "eye": eye, "mouth": mouth, "belly": belly}


func _shown_seeds(panel: LayersPanel) -> Array[int]:
	var out: Array[int] = []
	for child in panel._items():
		if child is ShapeItem:
			out.append((child as ShapeItem).seed_id)
	return out


## The filter shows matching shapes only, opens their layers without touching the saved expand state,
## and leaves out a layer with no match; clearing it restores the tree.
func test_the_name_filter_shows_only_matches() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _named_doc()
	panel.refresh(s["doc"], s["head"])
	panel._view_bar.set_filter("EY")
	assert_eq(_shown_seeds(panel), [int(s["eye"])])
	assert_null(_layer_row_for(panel, s["body"]))
	assert_false(panel._expanded.has(s["head"]))
	assert_eq(panel._filter_shown, 1)
	panel._view_bar.set_filter("")
	assert_eq(_shown_seeds(panel).size(), 0)  # back to collapsed layers
	assert_not_null(_layer_row_for(panel, s["body"]))


## A layer whose own name matches shows everything under it.
func test_a_layer_name_match_shows_all_its_shapes() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _named_doc()
	panel.refresh(s["doc"], s["head"])
	panel._view_bar.set_filter("head")
	var shown := _shown_seeds(panel)
	shown.sort()
	var want: Array[int] = [int(s["eye"]), int(s["mouth"])]
	want.sort()
	assert_eq(shown, want)


func test_expand_all_and_collapse_all() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _named_doc()
	panel.refresh(s["doc"], s["head"])
	panel._view_bar.expand_all_requested.emit(true)
	assert_true(panel._expanded.has(s["head"]))
	assert_true(panel._expanded.has(s["body"]))
	assert_eq(_shown_seeds(panel).size(), 3)
	panel._view_bar.expand_all_requested.emit(false)
	assert_true(panel._expanded.is_empty())
	assert_eq(_shown_seeds(panel).size(), 0)


func _wheel(up: bool, ctrl: bool) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	mb.pressed = true
	mb.ctrl_pressed = ctrl
	return mb


## Ctrl+wheel over the grid resizes the tiles; a plain wheel only scrolls.
func test_ctrl_wheel_resizes_grid_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var before := panel._view_bar.tile_size()
	panel._on_scroll_input(_wheel(true, true))
	assert_eq(panel._view_bar.tile_size(), before + LayersViewBar.SIZE_STEP)
	var flow: TileFlow = panel._list.get_child(1)
	assert_eq(flow._target, before + LayersViewBar.SIZE_STEP)
	panel._on_scroll_input(_wheel(true, false))
	assert_eq(panel._view_bar.tile_size(), before + LayersViewBar.SIZE_STEP)


func _key(code: Key, shift: bool = false) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.shift_pressed = shift
	return k


## Arrow keys over the panel walk its items; Shift extends a range. Off the panel they are left alone.
func test_arrow_keys_navigate_the_list() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel.size = Vector2(300, 600)
	var s := _two_shapes_expanded(panel)
	await _await_frames(2)
	assert_false(panel.try_navigate(_key(KEY_DOWN)))  # mouse not over the panel
	panel._mouse_over = true
	assert_true(panel.try_navigate(_key(KEY_DOWN)))  # nothing selected: the first item (the layer row)
	await _await_frames(1)
	assert_true(panel._selected_layer_ids.has(s["id"]))
	panel.try_navigate(_key(KEY_DOWN))
	await _await_frames(1)
	var rows := _shape_rows(panel)
	assert_eq(panel._selected_shape_keys.size(), 1)
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], rows[0].seed_id)))
	panel.try_navigate(_key(KEY_DOWN, true))
	await _await_frames(1)
	assert_eq(panel._selected_shape_keys.size(), 2)


## In the grid, Left / Right step through the tiles in reading order.
func test_arrow_keys_step_through_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel.size = Vector2(300, 600)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	await _await_frames(1)
	panel._mouse_over = true
	_press_tile(_tile_for(panel, s["a"]), _click(Vector2(20.0, 40.0)))
	await _await_frames(1)
	panel.try_navigate(_key(KEY_RIGHT))
	await _await_frames(1)
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["b"])))
	assert_eq(panel._selected_shape_keys.size(), 1)
	panel.try_navigate(_key(KEY_LEFT))
	await _await_frames(1)
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["a"])))


## A rubber band from empty space selects every tile it touches; Ctrl adds; a plain click on empty
## space clears.
func test_box_select_over_tiles() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	panel.size = Vector2(300, 600)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	await _await_frames(2)
	var ra := _tile_for(panel, s["a"]).get_global_rect()
	var rb := _tile_for(panel, s["b"]).get_global_rect()
	panel._box_begin(ra.position - Vector2(2, 2), false)
	panel._box_drag(rb.get_center())
	assert_true(panel._box_overlay.visible)
	assert_true(_tile_for(panel, s["a"]).is_row_active())  # live highlight
	panel._box_finish()
	assert_false(panel._box_overlay.visible)
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["a"])))
	assert_true(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["b"])))
	assert_false(panel._selected_shape_keys.has(panel._shape_key(s["id"], s["c"])))
	var rc := _tile_for(panel, s["c"]).get_global_rect()
	panel._box_begin(rc.end + Vector2(2, 2), true)  # Ctrl: add
	panel._box_drag(rc.get_center())
	panel._box_finish()
	assert_eq(panel._selected_shape_keys.size(), 3)
	panel._box_begin(Vector2(ra.position.x, 590.0), false)
	panel._box_finish()  # a click on empty space
	assert_true(panel._selected_shape_keys.is_empty())


# --- Canvas hover -> item ------------------------------------------------------------------------

## The shape under the canvas cursor lights its tile (draw-only: no refresh), survives a refresh,
## and unlights when the cursor leaves it.
func test_canvas_hover_lights_the_shapes_tile() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _grid_three_shapes(panel)
	await _expand_first_layer(panel)
	var gen := panel.refresh_gen()
	panel.set_canvas_hover("shape", s["b"])
	assert_true(_tile_for(panel, s["b"]).is_external_hover())
	assert_false(_tile_for(panel, s["a"]).is_external_hover())
	assert_eq(panel.refresh_gen(), gen)
	panel.refresh(s["doc"], s["id"])
	assert_true(_tile_for(panel, s["b"]).is_external_hover())
	panel.set_canvas_hover("", -1)
	assert_false(_tile_for(panel, s["b"]).is_external_hover())


func test_canvas_hover_lights_a_line_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _one_line_expanded(panel)
	await _await_frames(1)
	panel.set_canvas_hover("line", s["line_id"])
	var row := panel._line_item_for(s["line_id"])
	assert_not_null(row)
	assert_true(row.is_external_hover())
	assert_true(row.is_hover_lit())


## --- Multi-select context menus (LAYERS_PANEL.md "Multi-select context menus") -----------------

func _popup_texts(popup: PopupMenu) -> Array[String]:
	var out: Array[String] = []
	for i in popup.item_count:
		out.append(popup.get_item_text(i))
	return out


## Both shapes of `_two_shapes_expanded` ctrl-selected, then the second row right-clicked.
func _right_click_two_shapes(panel: LayersPanel) -> void:
	for i in [1, 2]:
		var row: LayersPanel._ShapeRow = panel._list.get_child(i)
		row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
		row._gui_input(_ctrl_click(Vector2(row._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	var row2: LayersPanel._ShapeRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	row2._gui_input(_right_click(Vector2(row2._name_x() + 5.0, 13.0)))


func test_shape_multi_menu_offers_only_the_batchable_actions() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	_two_shapes_expanded(panel)
	await _await_frames(1)
	await _right_click_two_shapes(panel)
	var texts := _popup_texts(panel._shape_popup)
	for t in ["Group", "Duplicate", "Delete", "Move to Layer", "Select Vertices", "Select Shape",
			"Add Border", "Mark as Tint Target", "Paste Painting"]:
		assert_true(texts.has(t), t)
	# Single-row only: one source (Copy Painting), one edge (Open Path), mixed-state toggles (side
	# tags, Use Parent Name), per-master component actions.
	for t in ["Copy Painting", "Open Path", "Left", "Top", "Inner", "Use Parent Name", "Make Component",
			"Remove Tint Target"]:
		assert_false(texts.has(t), t)


func test_shape_multi_menu_delete_emits_every_selected_shape() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	await _await_frames(1)
	await _right_click_two_shapes(panel)
	var got: Array = []
	panel.shapes_delete_requested.connect(func(ids: Array[int]) -> void: got.append(ids))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.DELETE)
	assert_eq(got.size(), 1)
	var ids: Array[int] = got[0]
	assert_eq(ids.size(), 2)
	for fid in doc.faces.ids():
		assert_true(ids.has(fid))
	assert_empty(panel._selected_shape_keys)


## Add Border / Tint Target touch only the shapes that qualify, like the single-row menu's own rules.
func test_shape_multi_targets_follow_the_single_row_offer_rules() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var ids := doc.faces.ids()
	TopologyOps.add_border(doc, ids[0])
	doc.faces.set_tint_target(ids[1], true)
	panel.refresh(doc, s["id"])
	await _await_frames(1)
	for fid in ids:
		panel._selected_shape_keys[panel._shape_key(s["id"], fid)] = {"layer_id": s["id"], "seed_id": fid}
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.ADD_BORDER), [ids[1]] as Array[int])
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.MARK_TINT_TARGET), [ids[0]] as Array[int])
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.UNMARK_TINT_TARGET), [ids[1]] as Array[int])


## A Border is never a unit of its own -- it has no row and rides with its shape -- so a selection key naming
## one (a persisted selection from before Borders lost their rows) is skipped by every multi-select action,
## whether or not its shape is selected too.
func test_shape_multi_targets_skip_a_stale_border_key() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _bordered_shape_doc()
	var lid: int = s["id"]
	panel.refresh(s["doc"], lid)
	for id in [s["fid"], s["border"]]:
		panel._selected_shape_keys[panel._shape_key(lid, id)] = {"layer_id": lid, "seed_id": id}
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.DELETE), [s["fid"]] as Array[int])
	assert_eq(panel._multi_shape_targets(LayersPanel._ShapeMenuId.PASTE_PAINTING), [s["fid"]] as Array[int])
	panel._selected_shape_keys.erase(panel._shape_key(lid, s["fid"]))
	assert_empty(panel._multi_shape_targets(LayersPanel._ShapeMenuId.DELETE))


## Two ctrl-selected layers; returns {"doc", "bottom", "top"} with the menu open on the bottom row.
func _right_click_two_layers(panel: LayersPanel) -> Dictionary:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	panel.refresh(doc, top)
	for lid in [top, bottom]:
		var row := _layer_row_for(panel, lid)
		row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
		row._gui_input(_ctrl_click(Vector2(LayersPanel._Row.NAME_X + 10.0, 13.0)))
		await _await_frames(1)
	var r := _layer_row_for(panel, bottom)
	r.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	r._gui_input(_right_click(Vector2(60.0, 13.0)))
	return {"doc": doc, "bottom": bottom, "top": top}


func test_layer_multi_menu_offers_only_the_batchable_actions() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_layers(panel)
	assert_eq(panel._ctx_layer_ids, [s["bottom"], s["top"]] as Array[int])
	var texts := _popup_texts(panel._popup)
	for t in ["Select All on Layer", "Duplicate Layer", "Move", "Opacity…", "Color Tag…",
			"Clear Tag", "Delete Layer"]:
		assert_true(texts.has(t), t)
	for t in ["Copy Layer", "Merge Down", "Move Selection Here", "Add Sub-layer", "Left",
			"Auto-name Children", "Make Component"]:
		assert_false(texts.has(t), t)
	# Deleting both would leave the document with no layer at all.
	assert_true(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.DELETE)))


func test_layer_multi_menu_actions_emit_every_selected_layer() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_layers(panel)
	var both := [s["bottom"], s["top"]] as Array[int]
	var got: Array = []
	panel.layers_duplicate_requested.connect(func(ids: Array[int]) -> void: got.append(["dup", ids]))
	panel.layers_opacity_requested.connect(func(ids: Array[int], _at: Vector2) -> void: got.append(["op", ids]))
	panel.duplicate_requested.connect(func(id: int) -> void: got.append(["single", id]))
	panel._on_popup_action(LayersPanel._MenuId.DUPLICATE)
	panel._on_popup_action(LayersPanel._MenuId.OPACITY)
	assert_eq(got, [["dup", both], ["op", both]])


func test_layer_multi_move_targets_layers_outside_the_selection() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target := doc.layers.add("Target")
	panel.refresh(doc, target)
	for lid in [a, b]:
		panel._selected_layer_ids[lid] = true
	panel._on_context(_layer_row_for(panel, a), Vector2.ZERO)
	# To Root (nothing selected is nested, so grayed), a separator, then the one layer outside the selection.
	assert_eq(panel._layer_move_menu.item_count, 3)
	assert_eq(panel._layer_move_menu.get_item_id(0), LayerMoveMenu.ROOT)
	assert_true(panel._layer_move_menu.is_item_disabled(0))
	assert_eq(panel._layer_move_menu.get_item_id(2), target)
	var got: Array = []
	panel.layers_move_to_parent_requested.connect(func(ids: Array[int], parent: int) -> void: got.append([ids.size(), parent]))
	panel._on_layer_move_menu_action(target)
	assert_eq(got, [[2, target]])


## A mixed multi-select: "To Root" moves only the selected layers that are nested -- the top-level one
## has nowhere to go -- while a layer destination takes every selected layer that can.
func test_layer_multi_move_to_root_moves_only_the_nested_layers() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a, "sub")
	var b := doc.layers.add("B")
	var c := doc.layers.add("C")
	panel.refresh(doc, c)
	for lid in [sub, b]:
		panel._selected_layer_ids[lid] = true
	panel._on_context(_layer_row_for(panel, b), Vector2.ZERO)
	assert_eq(panel._ctx_layer_ids.size(), 2)
	assert_false(panel._layer_move_menu.is_item_disabled(0))  # To Root: the sub-layer qualifies
	var got: Array = []
	panel.layers_move_to_parent_requested.connect(func(ids: Array[int], parent: int) -> void: got.append([ids, parent]))
	panel._on_layer_move_menu_action(LayerMoveMenu.ROOT)
	assert_eq(got, [[[sub] as Array[int], -1]])
	got.clear()
	panel._on_layer_move_menu_action(c)  # both can go into C
	assert_eq(got.size(), 1)
	assert_eq((got[0][0] as Array[int]).size(), 2)
	assert_eq(got[0][1], c)


## A right-click OUTSIDE the layer multi-select keeps the full single-row menu for that row.
func test_layer_right_click_outside_the_multi_select_is_single() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var c := doc.layers.add("C")
	panel.refresh(doc, c)
	for lid in [a, b]:
		panel._selected_layer_ids[lid] = true
	panel._on_context(_layer_row_for(panel, c), Vector2.ZERO)
	assert_eq(panel._ctx_layer_ids, [c] as Array[int])
	assert_true(_popup_texts(panel._popup).has("Merge Down"))


## Two ctrl-selected Lines; returns {"doc", "layer_id", "lines"} with the second row right-clicked.
func _right_click_two_lines(panel: LayersPanel) -> Dictionary:
	var doc := AssetDocument.new()
	var layer_id := doc.layers.order()[0]
	var lines: Array[int] = []
	for x in [0, 8]:
		var v1 := doc.vertices.add(Vector2(x, 0))
		var v2 := doc.vertices.add(Vector2(x + 4, 0))
		doc.edges.add(v1, v2, layer_id)
		lines.append(doc.lines.add(PackedInt32Array([v1, v2]), layer_id))
	panel.refresh(doc, layer_id)
	var lrow: LayersPanel._Row = panel._list.get_child(0)
	lrow.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	lrow._gui_input(_click(Vector2(LayersPanel._Row.CHEVRON_X, 13.0)))
	await _await_frames(1)
	for i in [1, 2]:
		var row: LayersPanel._LineRow = panel._list.get_child(i)
		row.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
		row._gui_input(_ctrl_click(Vector2(row._name_x() + 5.0, 13.0)))
		await _await_frames(1)
	var row2: LayersPanel._LineRow = panel._list.get_child(2)
	row2.size = Vector2(200.0, LayersPanel._LineRow.ROW_H)
	row2._gui_input(_right_click(Vector2(row2._name_x() + 5.0, 13.0)))
	return {"doc": doc, "layer_id": layer_id, "lines": lines}


## Regression: with 2+ Lines selected the menu used to act on whichever Line the selection dict
## listed first -- not necessarily the right-clicked one -- and on that one alone.
func test_line_multi_menu_delete_acts_on_every_selected_line() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_lines(panel)
	assert_false(_popup_texts(panel._line_popup).has("Close Path"))  # one Line -> one face only
	var single: Array = []
	var batch: Array = []
	panel.line_delete_requested.connect(func(id: int) -> void: single.append(id))
	panel.lines_delete_requested.connect(func(ids: Array[int]) -> void: batch.append(ids))
	panel._on_line_popup_action(LayersPanel._LineMenuId.DELETE)
	assert_empty(single)
	assert_eq(batch.size(), 1)
	assert_eq((batch[0] as Array).size(), 2)
	for lid in s["lines"]:
		assert_true((batch[0] as Array).has(lid))


func test_line_multi_move_emits_every_selected_line() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_lines(panel)
	var doc: AssetDocument = s["doc"]
	var other := doc.layers.add("Other")
	var got: Array = []
	panel.lines_move_to_layer_requested.connect(func(ids: Array[int], target: int) -> void: got.append([ids.size(), target]))
	panel._on_line_move_menu_action(other)
	assert_eq(got, [[2, other]])


func test_line_multi_move_new_layer_emits_every_selected_line_with_the_sentinel() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	await _right_click_two_lines(panel)
	var got: Array = []
	panel.lines_move_to_layer_requested.connect(func(ids: Array[int], target: int) -> void: got.append([ids.size(), target]))
	panel._on_line_move_menu_action(LayerMenu.NEW_LAYER)
	assert_eq(got, [[2, LayerMenu.NEW_LAYER]])


# --- Layer Border settings / style clipboard / remove / per-shape exclusion -----------------------

func _layer_menu_texts(panel: LayersPanel, layer_id: int) -> Array[String]:
	var row := _layer_row_for(panel, layer_id)
	row.size = Vector2(200.0, LayersPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	return _popup_texts(panel._popup)


func test_the_border_rows_menu_carries_settings_update_simplify_and_remove() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	await _expand_first_layer(panel)
	var border_row := _shape_row_for(panel, s["primary"])
	border_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_right_click(Vector2(border_row._name_x() + 5.0, 13.0)))
	var texts := _popup_texts(panel._shape_popup)
	for t in ["Layer Border…", "Update Border", "Simplify", "Remove Layer Border"]:
		assert_true(texts.has(t), t)
	for t in ["Border Settings…", "Copy Border Style", "Paste Border Style"]:
		assert_false(texts.has(t), t)  # the style clipboard lives in the settings panel now
	assert_false(texts.has("Exclude from Layer Border"))  # a border shape is never left out of itself
	assert_false(texts.has("Border Width…"))  # the number opens the settings now
	var got: Array = []
	panel.layer_border_settings_requested.connect(func(id: int) -> void: got.append(["settings", id]))
	panel.layer_border_remove_requested.connect(func(id: int) -> void: got.append(["remove", id]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.LAYER_BORDER_SETTINGS)
	await _await_frames(1)
	border_row = _shape_row_for(panel, s["primary"])  # an action clears the selection: open the menu afresh
	border_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	border_row._gui_input(_right_click(Vector2(border_row._name_x() + 5.0, 13.0)))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.REMOVE_LAYER_BORDER)
	assert_eq(got, [["settings", s["id"]], ["remove", s["id"]]])


func test_a_plain_shape_offers_exclude_and_then_include() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var art_row := _shape_row_for(panel, s["art"])
	art_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	art_row._gui_input(_right_click(Vector2(art_row._name_x() + 5.0, 13.0)))
	assert_true(_popup_texts(panel._shape_popup).has("Exclude from Layer Border"))
	assert_false(_popup_texts(panel._shape_popup).has("Include in Layer Border"))
	var got: Array = []
	panel.shape_layer_border_excluded_requested.connect(func(id: int, value: bool) -> void: got.append([id, value]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER)
	doc.faces.set_layer_border_excluded(s["art"], true)
	panel.refresh(doc, s["id"])
	await _await_frames(1)
	art_row = _shape_row_for(panel, s["art"])
	art_row.size = Vector2(200.0, LayersPanel._ShapeRow.ROW_H)
	art_row._gui_input(_right_click(Vector2(art_row._name_x() + 5.0, 13.0)))
	assert_true(_popup_texts(panel._shape_popup).has("Include in Layer Border"))
	assert_false(_popup_texts(panel._shape_popup).has("Exclude from Layer Border"))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.INCLUDE_IN_LAYER_BORDER)
	assert_eq(got, [[s["art"], true], [s["art"], false]])


func test_an_excluded_shapes_row_is_marked_and_says_so() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	doc.faces.set_layer_border_excluded(s["art"], true)
	panel.refresh(doc, s["id"])
	await _expand_first_layer(panel)
	var marked := _shape_row_for(panel, s["art"])
	assert_true(marked._border_excluded)
	assert_contains(marked._badge_tooltip(), "Excluded")
	assert_false(_shape_row_for(panel, s["art2"])._border_excluded)
	assert_false(_shape_row_for(panel, s["primary"])._border_excluded)


func test_the_shape_multi_menu_offers_exclude_and_include_for_the_shapes_they_apply_to() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _two_shapes_expanded(panel)
	var doc: AssetDocument = s["doc"]
	var ids := doc.faces.ids_in_layer(s["id"])
	doc.faces.set_layer_border_excluded(ids[0], true)
	panel.refresh(doc, s["id"])
	await _await_frames(1)
	await _right_click_two_shapes(panel)
	var texts := _popup_texts(panel._shape_popup)
	assert_true(texts.has("Exclude from Layer Border"))  # the second is still in
	assert_true(texts.has("Include in Layer Border"))  # the first is out
	var got: Array = []
	panel.shapes_layer_border_excluded_requested.connect(func(seeds: Array[int], value: bool) -> void: got.append([seeds, value]))
	panel._on_shape_popup_action(LayersPanel._ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER)
	assert_eq(got, [[[ids[1]] as Array[int], true]])  # only the one it applies to


func test_the_layer_multi_menu_offers_paste_border_style_only_with_a_clipboard() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_layers(panel)
	assert_false(_popup_texts(panel._popup).has("Paste Border Style"))
	panel.has_border_style_clipboard = true
	var both := [s["bottom"], s["top"]] as Array[int]
	var r := _layer_row_for(panel, s["bottom"])
	r._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(_popup_texts(panel._popup).has("Paste Border Style"))
	var got: Array = []
	panel.layers_border_paste_requested.connect(func(ids: Array[int]) -> void: got.append(ids))
	panel._on_popup_action(LayersPanel._MenuId.PASTE_BORDER_STYLE)
	assert_eq(got.size(), 1)
	for id in both:
		assert_true((got[0] as Array[int]).has(id))


# --- The Layer Border badge on a layer row ----------------------------------------------------------

func test_a_layer_with_a_border_shows_the_badge_and_its_tooltip_says_what_it_is() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	var row := _layer_row_for(panel, s["id"])
	assert_true(row.has_layer_border())
	assert_eq(row.layer_border_tooltip(), "Layer Border: 5 px -- click to edit")


func test_a_layer_without_a_border_has_no_badge() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row := _layer_row_for(panel, id)
	assert_false(row.has_layer_border())
	assert_eq(row.layer_border_tooltip(), "")


func test_the_badge_follows_the_recipe_and_goes_when_the_border_does() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	var doc: AssetDocument = s["doc"]
	var recipe := doc.layers.get_layer(s["id"]).border
	recipe.rings.append(LayerBorderRecipe.Ring.new(2.0, Color.RED))
	recipe.join = FaceData.StrokeJoin.MITER
	panel.refresh(doc, s["id"])
	assert_eq(_layer_row_for(panel, s["id"]).layer_border_tooltip(), "Layer Border: 5 + 2 px, miter -- click to edit")
	LayerBorder.remove(doc, s["id"])
	panel.refresh(doc, s["id"])
	assert_false(_layer_row_for(panel, s["id"]).has_layer_border())  # the recipe stays, the badge does not


func test_a_collapsed_layer_still_shows_the_badge() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	assert_true(_shape_rows(panel).is_empty())  # collapsed: the border's own rows are out of sight
	assert_true(_layer_row_for(panel, s["id"]).has_layer_border())


func test_a_click_on_the_badge_asks_for_the_settings_and_selects_nothing() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	var row := _layer_row_for(panel, s["id"])
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	var asked: Array[int] = []
	var picked: Array[int] = []
	panel.layer_border_settings_requested.connect(func(id: int) -> void: asked.append(id))
	panel.select_requested.connect(func(id: int) -> void: picked.append(id))
	row._gui_input(_click(Vector2(row._border_badge_cx(), 13.0)))
	assert_eq(asked, [s["id"]])
	assert_empty(picked)  # the badge is a button of its own, like the eye


func test_a_click_beside_the_badge_still_selects_the_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s := _border_doc()
	panel.refresh(s["doc"], s["id"])
	var row := _layer_row_for(panel, s["id"])
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	var asked: Array[int] = []
	var picked: Array[int] = []
	panel.layer_border_settings_requested.connect(func(id: int) -> void: asked.append(id))
	panel.select_requested.connect(func(id: int) -> void: picked.append(id))
	row._gui_input(_click(Vector2(LayersPanel._Row.NAME_X + 30.0, 13.0)))
	assert_empty(asked)
	assert_eq(picked, [s["id"]])


func test_a_layer_without_a_border_ignores_a_click_where_the_badge_would_be() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, id, Color.RED)
	panel.refresh(doc, id)
	var row := _layer_row_for(panel, id)
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	var asked: Array[int] = []
	panel.layer_border_settings_requested.connect(func(lid: int) -> void: asked.append(lid))
	row._gui_input(_click(Vector2(row._border_badge_cx(), 13.0)))
	assert_empty(asked)


func test_the_badge_slot_sits_left_of_the_component_badge_and_the_side_label() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	assert_lt(row._border_badge_cx(), row._badge_cx())
	assert_lt(row._side_label_right_x(), row._border_badge_cx())
	row.setup(1, "x", true, false, false, Color(0, 0, 0, 0), false, false, false, false, false, "left")  # a side tag draws the leftmost slot
	assert_gt(row._right_reserved_w(), LayersPanel._Row.ICON_W * 2.0 + LayersPanel._Row.SIDE_LABEL_W)


# --- the name column only clears what the row draws ---------------------------------------------------

## A layer row with no badge reserves just its eye + lock, and its name runs up to them -- the trash column
## it never shows is not reserved either.
func test_a_bare_layer_row_gives_its_name_everything_left_of_the_eye_and_lock() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	row.setup(1, "a_long_layer_name", true, false, false)
	assert_eq(row._right_reserved_w(), LayersPanel._Row.ICON_W * 2.0)
	assert_eq(row._trash_reserved_w(), 0.0)
	var expected := 240.0 - row._name_x() - PanelRow.TRASH_MARGIN - LayersPanel._Row.ICON_W * 2.0 - 4.0
	assert_lt(absf(row._name_avail() - expected), 0.001)
	assert_lt(row._name_x() + row._name_avail(), row._eye_x())


## Each drawn badge pulls the name's edge in to its own slot (and the slots left of it stay reserved).
func test_a_layer_row_reserves_up_to_its_leftmost_drawn_badge() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(240.0, LayersPanel._Row.ROW_H)
	var eyes: float = LayersPanel._Row.ICON_W * 2.0
	var dot: float = LayersPanel._Row.DOT_GAP + LayersPanel._Row.DOT_R * 2.0
	var kind: float = LayersPanel._Row.BADGE_GAP + LayersPanel._Row.BADGE_ICON_R * 2.0
	var border: float = LayersPanel._Row.BORDER_BADGE_GAP + LayersPanel._Row.BORDER_BADGE_R * 2.0
	row.setup(1, "x", true, false, false, Color.RED)
	assert_eq(row._right_reserved_w(), eyes + dot)
	row.setup(1, "x", true, false, false, Color(0, 0, 0, 0), false, false, true)  # a component
	assert_eq(row._right_reserved_w(), eyes + dot + kind)
	row.setup(1, "x", true, false, false)
	row.set_layer_border("5 px")
	assert_eq(row._right_reserved_w(), eyes + dot + kind + border)
	row.set_layer_border("")
	assert_eq(row._right_reserved_w(), eyes)


## The same on a shape row: only the tint / kind / Border / side slots in use are cleared.
func test_a_shape_row_reserves_up_to_its_leftmost_drawn_badge() -> void:
	var row := LayersPanel._ShapeRow.new()
	row.size = Vector2(240.0, LayersPanel._ShapeRow.ROW_H)
	var tint: float = LayersPanel._ShapeRow.TINT_GAP + LayersPanel._ShapeRow.TINT_ICON_R * 2.0
	var kind: float = LayersPanel._ShapeRow.BADGE_GAP + LayersPanel._ShapeRow.BADGE_ICON_R * 2.0
	row.setup(0, 0, "x", false)
	assert_eq(row._right_reserved_w(), LayersPanel._ShapeRow.EYE_W)
	assert_eq(row._trash_reserved_w(), 0.0)
	row.setup(0, 0, "x", false, false, true)  # a tint target
	assert_eq(row._right_reserved_w(), LayersPanel._ShapeRow.EYE_W + tint)
	row.setup(0, 0, "x", false, false, false, "", "", "", false, true)  # a shape component
	assert_eq(row._right_reserved_w(), LayersPanel._ShapeRow.EYE_W + tint + kind)


## A Line row reserves its eye alone, and its name reaches it.
func test_a_line_row_name_runs_up_to_its_eye() -> void:
	var row := LayersPanel._LineRow.new()
	row.size = Vector2(240.0, LayersPanel._LineRow.ROW_H)
	assert_eq(row._trash_reserved_w(), 0.0)
	assert_lt(row._name_x() + row._name_avail(), row._eye_x())


# --- the multi-layer menu's batch items -------------------------------------------------------------

func test_the_multi_layer_menu_offers_add_layer_border_only_for_layers_with_art_and_no_border() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var s: Dictionary = await _right_click_two_layers(panel)  # two EMPTY layers
	assert_false(_popup_texts(panel._popup).has("Add Layer Border"))
	var doc: AssetDocument = s["doc"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, s["top"], Color.RED)
	var r := _layer_row_for(panel, s["bottom"])
	r._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(_popup_texts(panel._popup).has("Add Layer Border"))  # one of them has art now
	var got: Array = []
	panel.layers_border_add_requested.connect(func(ids: Array[int]) -> void: got.append(ids))
	panel._on_popup_action(LayersPanel._MenuId.ADD_LAYER_BORDER)
	assert_eq(got, [[s["top"]] as Array[int]])  # only the layer that has art
	LayerBorder.apply(doc, s["top"], LayerBorder.plan(doc, s["top"]))
	r = _layer_row_for(panel, s["bottom"])
	r._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_false(_popup_texts(panel._popup).has("Add Layer Border"))  # it has a border already


## --- Sub-layer Z-index (right-click "Z-index" submenu, z<N> on the row) --------------------------
## A sub-layer ranks against the WHOLE layer stack, so even an only child has a Z-index to set.

## Bottom layer `parent` with `n` sub-layers directly above it, then `extra_top` plain layers above those, the
## parent expanded. Returns {"doc", "parent", "subs" (bottom -> top), "tops"}.
func _z_family(panel: LayersPanel, n: int, extra_top: int = 0) -> Dictionary:
	var doc := AssetDocument.new()
	var parent := doc.layers.order()[0]
	var subs: Array[int] = []
	for i in n:
		subs.append(doc.layers.add_sub_layer(parent))
	var tops: Array[int] = []
	for i in extra_top:
		tops.append(doc.layers.add("Top %d" % i))
	panel._expanded[parent] = true
	panel.refresh(doc, parent)
	return {"doc": doc, "parent": parent, "subs": subs, "tops": tops}


func test_sub_layer_row_shows_its_z_index_in_the_whole_stack() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 3, 1)  # order: [parent, s0, s1, s2, top]
	var subs: Array[int] = f["subs"]
	assert_eq([_layer_row_for(panel, subs[0])._stack_z, _layer_row_for(panel, subs[1])._stack_z,
		_layer_row_for(panel, subs[2])._stack_z], [2, 3, 4])
	assert_eq(_layer_row_for(panel, subs[1]).z_tooltip(), "Z-index 3 of 5 (1 = bottom)")
	assert_eq(_layer_row_for(panel, f["parent"])._stack_z, 0)  # a top-level row shows none


func test_an_only_child_sub_layer_row_shows_its_z_index_too() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 1, 1)
	assert_eq(_layer_row_for(panel, (f["subs"] as Array[int])[0])._stack_z, 2)


func test_z_label_shifts_the_name_right_without_reserving_right_hand_width() -> void:
	var row := LayersPanel._Row.new()
	row.size = Vector2(300.0, LayersPanel._Row.ROW_H)
	var bare_name_x := row._name_x()
	var bare_reserved := row._right_reserved_w()
	row.set_stack_z(2, 3)
	assert_eq(row._name_x(), bare_name_x + LayersPanel._Row.Z_LABEL_W)
	assert_eq(row._right_reserved_w(), bare_reserved)  # a right-hand slot would squeeze the name by ~100 px
	row.set_stack_z(0, 3)
	assert_eq(row._name_x(), bare_name_x)
	row.free()


func test_z_index_submenu_lists_every_position_top_first_with_the_current_checked() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 2, 1)  # order: [parent, s0, s1, top]
	var subs: Array[int] = f["subs"]
	panel._on_context(_layer_row_for(panel, subs[0]), Vector2.ZERO)
	assert_true(_popup_texts(panel._popup).has("Z-index"))
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.Z_INDEX)))
	assert_eq(_popup_texts(panel._z_menu), ["4 (top)", "3", "2", "1 (bottom)"] as Array[String])
	assert_eq(panel._z_menu.get_item_id(0), 4)
	assert_true(panel._z_menu.is_item_checked(2))   # s0 is at position 2
	assert_false(panel._z_menu.is_item_checked(0))
	assert_eq(panel._z_menu.get_item_tooltip(0), "Now: Top 0")


## The maga5.5 case: one sub-layer, no siblings -- the item is live and every other layer is a position.
func test_z_index_item_is_enabled_for_an_only_child() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 1, 2)  # [parent, sub, top0, top1]
	panel._on_context(_layer_row_for(panel, (f["subs"] as Array[int])[0]), Vector2.ZERO)
	assert_false(panel._popup.is_item_disabled(panel._popup.get_item_index(LayersPanel._MenuId.Z_INDEX)))
	assert_eq(panel._z_menu.item_count, 4)


func test_z_index_item_absent_on_a_top_level_row() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 1, 1)
	panel._on_context(_layer_row_for(panel, f["parent"]), Vector2.ZERO)
	assert_false(_popup_texts(panel._popup).has("Z-index"))


func test_z_index_pick_emits_once_and_the_current_one_emits_nothing() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 1, 2)  # [parent, sub, top0, top1]
	var sub: int = (f["subs"] as Array[int])[0]
	var got: Array = []
	panel.layer_z_requested.connect(func(id: int, z: int) -> void: got.append([id, z]))
	panel._on_context(_layer_row_for(panel, sub), Vector2.ZERO)
	panel._on_z_menu_action(2)  # already there
	panel._on_z_menu_action(9)  # stale pick, out of range
	assert_empty(got)
	panel._on_z_menu_action(4)
	assert_eq(got, [[sub, 4]])
	panel._on_popup_action(LayersPanel._MenuId.Z_INDEX)  # the submenu's own parent item picks nothing
	assert_eq(got.size(), 1)


func test_z_index_item_absent_from_the_multi_layer_menu() -> void:
	var panel := LayersPanel.new()
	_mount(panel)
	var f := _z_family(panel, 2)
	var subs: Array[int] = f["subs"]
	for lid in subs:
		panel._selected_layer_ids[lid] = true
	panel._on_context(_layer_row_for(panel, subs[0]), Vector2.ZERO)
	assert_false(_popup_texts(panel._popup).has("Z-index"))
