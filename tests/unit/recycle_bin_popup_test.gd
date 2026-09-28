extends "res://tests/framework/node_test_case.gd"
## RecycleBinPopup: day headers over two-line rows (newest first), folder groups, the empty state, a
## one-click restore arrow and double-click restore, a two-click purge trash, the context menu, the
## two-click Empty Bin, and a hover preview baked off the main thread (RecycleBinPreview, capped at
## 128 px -- the bake-test rule) with its caption.

const ROW_W := 420.0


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
	_size_rows(popup)
	return popup


func _size_rows(popup: RecycleBinPopup) -> void:
	for row in popup.bin_rows():
		row.size = Vector2(ROW_W, RecycleBinPopup._BinRow.H)


func _click(pos: Vector2, double := false, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = true
	mb.double_click = double
	mb.position = pos
	return mb


func _trash_center() -> Vector2:
	return Vector2(ROW_W - PanelRow.TRASH_MARGIN - PanelRow.TRASH_W * 0.5, RecycleBinPopup._BinRow.H * 0.5)


func _body_point() -> Vector2:
	return Vector2(60.0, RecycleBinPopup._BinRow.H * 0.5)


func _names(popup: RecycleBinPopup) -> Array[String]:
	var out: Array[String] = []
	for row in popup.bin_rows():
		out.append(row._name)
	return out


func _headers(popup: RecycleBinPopup) -> Array[String]:
	var out: Array[String] = []
	for c in popup.rows():
		if c is RecycleBinPopup._DayHeader:
			out.append((c as RecycleBinPopup._DayHeader).text)
	return out


func _batch(bin: RecycleBin, folder: String, keys: Array[String], at: int) -> Array[int]:
	var items: Array[Dictionary] = []
	for k in keys:
		items.append({"key": k, "doc": {}})
	return bin.add_batch(folder, items, at)


func test_rows_list_the_most_recently_deleted_first_under_day_headers() -> void:
	var now := TimeFormat.now_unix()
	var bin := RecycleBin.new()
	bin.add("old", {}, now - 30 * 86400)
	bin.add("props/newest", {}, now)
	bin.add("middle", {}, now - 60)
	var popup := _popup_with(bin)
	assert_eq(_names(popup), ["newest", "middle", "old"] as Array[String])
	assert_eq(_headers(popup), ["Today", "Older"] as Array[String])
	assert_true(popup.rows()[0] is RecycleBinPopup._DayHeader, "a header opens the list")
	assert_eq(popup._title.text, "Recycle Bin (3)")
	assert_false(popup._empty_label.visible)


func test_the_second_line_names_the_folder_and_the_time() -> void:
	var now := TimeFormat.now_unix()
	var bin := RecycleBin.new()
	bin.add("props/chair", {}, now)
	bin.add("rock", {}, now)
	var popup := _popup_with(bin)
	var when := TimeFormat.short(now, now, TimeFormat.local_bias_min())
	var subs: Array[String] = []
	for row in popup.bin_rows():
		subs.append(row._sub)
	assert_has(subs, "props  ·  " + when)
	assert_has(subs, when)


func test_an_empty_bin_shows_only_the_empty_label() -> void:
	var popup := _popup_with(RecycleBin.new())
	assert_empty(popup.rows())
	assert_true(popup._empty_label.visible)
	assert_false(popup._scroll.visible)
	assert_false(popup.preview().visible, "no 'Hover an asset' box beside an empty bin")
	assert_false(popup._hint.visible)
	assert_true(popup._empty_btn.disabled)


func test_the_restore_arrow_restores_in_one_click() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var got: Array = []
	popup.restore_requested.connect(func(ids: Array[int], open: bool) -> void: got.append([ids, open]))
	var row := popup.bin_rows()[0]
	row._gui_input(_click(row.restore_rect().get_center()))
	assert_eq(got, [[[id], false]])


func test_a_double_click_restores() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var got: Array[int] = []
	popup.restore_requested.connect(func(ids: Array[int], _open: bool) -> void: got.append_array(ids))
	var row := popup.bin_rows()[0]
	row._gui_input(_click(_body_point()))
	assert_empty(got, "a single click on the body does nothing")
	row._gui_input(_click(_body_point(), true))
	assert_eq(got, [id] as Array[int])


func test_the_trash_purges_only_on_the_second_click_and_never_restores() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var purged: Array[int] = []
	var restored: Array[int] = []
	popup.purge_requested.connect(func(ids: Array[int]) -> void: purged.append_array(ids))
	popup.restore_requested.connect(func(ids: Array[int], _open: bool) -> void: restored.append_array(ids))
	var row := popup.bin_rows()[0]
	row._gui_input(_click(_trash_center()))
	assert_empty(purged)
	row._gui_input(_click(_trash_center(), true))  # the confirming click lands as a double-click
	assert_eq(purged, [id] as Array[int])
	assert_empty(restored)


func test_the_armed_trash_says_what_the_second_click_does() -> void:
	var bin := RecycleBin.new()
	bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	assert_eq(popup.bin_rows()[0]._armed_tooltip(), "Click again to delete chair forever")


func test_a_folder_delete_is_one_group_row_that_expands() -> void:
	var bin := RecycleBin.new()
	var ids := _batch(bin, "props", ["props/a", "props/b"] as Array[String], TimeFormat.now_unix())
	var popup := _popup_with(bin)
	assert_eq(_names(popup), ["props/"] as Array[String])
	var group := popup.bin_rows()[0]
	assert_true(group.is_group())
	assert_eq(group.ids(), ids)
	group._gui_input(_click(_body_point()))
	assert_eq(_names(popup), ["props/", "a", "b"] as Array[String])
	assert_eq(popup.bin_rows()[1]._depth, 1)


func test_a_group_restores_and_purges_every_entry() -> void:
	var bin := RecycleBin.new()
	var ids := _batch(bin, "props", ["props/a", "props/b"] as Array[String], 1)
	var popup := _popup_with(bin)
	var restored: Array[int] = []
	var purged: Array[int] = []
	popup.restore_requested.connect(func(got: Array[int], _open: bool) -> void: restored.append_array(got))
	popup.purge_requested.connect(func(got: Array[int]) -> void: purged.append_array(got))
	var group := popup.bin_rows()[0]
	group._gui_input(_click(group.restore_rect().get_center()))
	assert_eq(restored, ids)
	group._gui_input(_click(_trash_center()))
	group._gui_input(_click(_trash_center()))
	assert_eq(purged, ids)


func test_the_context_menu_restores_opens_and_deletes_forever() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("chair", {}, 1)
	var popup := _popup_with(bin)
	var restores: Array = []
	var purged: Array[int] = []
	popup.restore_requested.connect(func(ids: Array[int], open: bool) -> void: restores.append([ids, open]))
	popup.purge_requested.connect(func(ids: Array[int]) -> void: purged.append_array(ids))
	var row := popup.bin_rows()[0]
	row._gui_input(_click(_body_point(), false, MOUSE_BUTTON_RIGHT))
	assert_eq(popup._menu.get_item_text(popup._menu.get_item_index(RecycleBinPopup._MenuId.RESTORE_OPEN)),
		"Restore and Open")
	popup._on_menu_action(RecycleBinPopup._MenuId.RESTORE_OPEN)
	popup._on_menu_action(RecycleBinPopup._MenuId.DELETE_FOREVER)
	popup._menu.hide()
	assert_eq(restores, [[[id], true]])
	assert_eq(purged, [id] as Array[int])


func test_empty_bin_takes_two_clicks() -> void:
	var bin := RecycleBin.new()
	bin.add("a", {}, 1)
	var popup := _popup_with(bin)
	var emptied: Array[bool] = []
	popup.empty_requested.connect(func() -> void: emptied.append(true))
	popup._empty_btn.pressed.emit()
	assert_empty(emptied)
	assert_eq(popup._empty_btn.text, "Click again to empty")
	popup._empty_btn.pressed.emit()
	assert_eq(emptied, [true] as Array[bool])
	assert_eq(popup._empty_btn.text, "Empty Bin")


func test_hovering_a_row_bakes_its_preview_and_captions_it() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("props/square", _square_doc(), 1)
	var popup := _popup_with(bin)
	popup.bin_rows()[0]._on_mouse_entered()
	assert_eq(popup.preview().shown_id(), id)
	assert_true(await _await_until(func() -> bool: return popup.preview().has_preview(id)))
	var tex: ImageTexture = popup.preview()._cache[id]
	assert_lt(maxi(tex.get_width(), tex.get_height()) - 1, RecycleBinPreview.SIDE)
	var cap := popup.preview().caption()
	assert_eq(cap[0], "props/square")
	assert_true(cap[1].begins_with("Grid  ·  "), cap[1])
	assert_true(cap[1].ends_with(" cells"), cap[1])


func test_hovering_a_group_shows_a_note_not_a_bake() -> void:
	var bin := RecycleBin.new()
	_batch(bin, "props", ["props/a", "props/b"] as Array[String], 1)
	var popup := _popup_with(bin)
	popup.bin_rows()[0]._on_mouse_entered()
	assert_eq(popup.preview().shown_id(), -1)
	assert_eq(popup.preview().caption(), PackedStringArray(["props/", "Folder  ·  2 assets"]))


func test_refreshing_drops_previews_of_entries_that_left_the_bin() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("square", _square_doc(), 1)
	var popup := _popup_with(bin)
	popup.bin_rows()[0]._on_mouse_entered()
	assert_true(await _await_until(func() -> bool: return popup.preview().has_preview(id)))
	bin.remove(id)
	popup.set_entries(bin)
	assert_false(popup.preview().has_preview(id))
	assert_eq(popup.preview().shown_id(), -1)


## The popup opens bottom-aligned with its button; shrinking after a restore/purge keeps that edge.
func test_shrinking_keeps_the_bottom_edge_by_the_button() -> void:
	var bin := RecycleBin.new()
	var ids: Array[int] = []
	for i in 12:
		ids.append(bin.add("a%d" % i, {}, 1))
	var popup := _popup_with(bin)
	popup.open_near(Rect2(10.0, 500.0, 28.0, 28.0))
	# the headless display server does not honour popup()'s rect -- place it as a real one would
	popup.size = popup._want_size()
	popup.position = Vector2i(40, 600 - popup.size.y)
	var old_h := popup.size.y
	var bottom := popup.position.y + old_h
	for i in 10:
		bin.remove(ids[i])
	popup.set_entries(bin)
	assert_lt(popup.size.y, old_h)
	assert_eq(popup.position.y + popup.size.y, bottom)
	popup.hide()
