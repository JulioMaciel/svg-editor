extends "res://tests/framework/node_test_case.gd"
## RecycleBinPopup: rows newest first with a deletion time, the empty state, a one-click restore
## arrow, a two-click purge trash, and a hover preview baked off the main thread (RecycleBinPreview,
## capped at 128 px -- the bake-test rule).


func _square_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(1, 1), Vector2i(4, 1), Vector2i(4, 4), Vector2i(1, 4)],
			layer, Color.RED)
	return doc.to_json()


func _popup_with(bin: RecycleBin) -> RecycleBinPopup:
	var popup := RecycleBinPopup.new()
	_mount(popup)
	popup.set_entries(bin)
	for row in popup.rows():
		row.size = Vector2(420.0, PanelRow.ROW_H)
	return popup


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func _trash_center(row: Control) -> Vector2:
	return Vector2(row.size.x - PanelRow.TRASH_MARGIN - PanelRow.TRASH_W * 0.5, PanelRow.ROW_H * 0.5)


func test_rows_list_the_most_recently_deleted_first() -> void:
	var bin := RecycleBin.new()
	bin.add("old", {}, 100)
	bin.add("props/newest", {}, 300)
	bin.add("middle", {}, 200)
	var popup := _popup_with(bin)
	var names: Array[String] = []
	for row in popup.rows():
		names.append((row as RecycleBinPopup._BinRow)._name)
	assert_eq(names, ["props/newest", "middle", "old"] as Array[String])
	assert_eq(popup._title.text, "Recycle Bin (3)")
	assert_false(popup._empty.visible)


func test_an_empty_bin_shows_the_empty_label() -> void:
	var popup := _popup_with(RecycleBin.new())
	assert_empty(popup.rows())
	assert_true(popup._empty.visible)
	assert_false(popup._scroll.visible)


func test_the_restore_arrow_restores_in_one_click() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var got: Array[int] = []
	popup.restore_requested.connect(func(i: int) -> void: got.append(i))
	var row := popup.rows()[0] as RecycleBinPopup._BinRow
	row._gui_input(_click(row.restore_rect().get_center()))
	assert_eq(got, [id] as Array[int])


func test_the_trash_purges_only_on_the_second_click() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var purged: Array[int] = []
	var restored: Array[int] = []
	popup.purge_requested.connect(func(i: int) -> void: purged.append(i))
	popup.restore_requested.connect(func(i: int) -> void: restored.append(i))
	var row := popup.rows()[0]
	row._gui_input(_click(_trash_center(row)))
	assert_empty(purged)
	row._gui_input(_click(_trash_center(row)))
	assert_eq(purged, [id] as Array[int])
	assert_empty(restored)


func test_the_row_tooltip_names_the_key_and_the_full_deletion_time() -> void:
	var bin := RecycleBin.new()
	bin.add("props/chair", {}, 1790604185)
	var popup := _popup_with(bin)
	var row := popup.rows()[0] as RecycleBinPopup._BinRow
	assert_contains(row._tip, "props/chair")
	assert_contains(row._tip, TimeFormat.full(1790604185, TimeFormat.local_bias_min()))


func test_hovering_a_row_bakes_its_preview() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("square", _square_doc(), 1)
	var popup := _popup_with(bin)
	var row := popup.rows()[0] as RecycleBinPopup._BinRow
	row._on_mouse_entered()
	assert_eq(popup.preview().shown_id(), id)
	assert_true(await _await_until(func() -> bool: return popup.preview().has_preview(id)))
	var tex: ImageTexture = popup.preview()._cache[id]
	assert_lt(maxi(tex.get_width(), tex.get_height()) - 1, RecycleBinPreview.SIDE)


func test_refreshing_drops_previews_of_entries_that_left_the_bin() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("square", _square_doc(), 1)
	var popup := _popup_with(bin)
	(popup.rows()[0] as RecycleBinPopup._BinRow)._on_mouse_entered()
	assert_true(await _await_until(func() -> bool: return popup.preview().has_preview(id)))
	bin.remove(id)
	popup.set_entries(bin)
	assert_false(popup.preview().has_preview(id))
	assert_eq(popup.preview().shown_id(), -1)
