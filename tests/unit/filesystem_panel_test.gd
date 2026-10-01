extends "res://tests/framework/node_test_case.gd"
## FileSystemPanel: refresh() organizes assets into 6 fixed category sections (_CATEGORY_ORDER --
## Uncategorized, Static, Shader Move, VX, Mesh Move, Terrain), each an independently expandable _CategoryRow
## header; inside a section the existing per-file/folder tree renders as before. refresh() threads
## each file row's stored render_category/creature_facing through to its row (badge draw data +
## reserved width + hover-tooltip text); folders never carry a category; right-click on a file row
## offers "Render Category…" and emits render_category_requested, a folder row's menu never does.
## No creature_family -- a creature's grouping family is derived from its own asset name at codegen
## time (AssetClassNaming.creature_family_from_name), not stored.


func _right_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	mb.position = pos
	return mb


func _panel_with_store(json: Dictionary) -> FileSystemPanel:
	var panel := FileSystemPanel.new()
	_mount(panel)
	var store := AssetStore.new()
	store.from_json(json)
	panel.refresh(store, "")
	return panel


## Category sections always render (even empty), so a store's one row of interest never sits at a
## fixed child index -- find it by its store key instead.
func _find_row(panel: FileSystemPanel, path: String) -> FileSystemPanel._Row:
	for child in panel._list.get_children():
		if child is FileSystemPanel._Row and (child as FileSystemPanel._Row)._path == path:
			return child
	return null


func _find_category_row(panel: FileSystemPanel, category: String) -> FileSystemPanel._CategoryRow:
	for child in panel._list.get_children():
		if child is FileSystemPanel._CategoryRow and (child as FileSystemPanel._CategoryRow)._category == category:
			return child
	return null


func test_refresh_sets_row_render_category_and_reserves_badge_width() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	var row := _find_row(panel, "chair")
	assert_eq(row._render_category, "prop")
	assert_true(row._right_reserved_w() > 0.0)


func test_untagged_file_row_reserves_no_badge_width() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	assert_eq(row._render_category, "")


func test_refresh_threads_creature_facing_onto_the_row() -> void:
	var panel := _panel_with_store({"wolf_n": {"render_category": "creature", "creature_facing": "n"}})
	var row := _find_row(panel, "wolf_n")
	assert_eq(row._creature_facing, "n")


func test_badge_tooltip_plain_category_is_just_the_label() -> void:
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_PROP, ""), "Static")
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT, ""), "Shader Move")
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_FX, ""), "VX")


func test_badge_tooltip_creature_includes_uppercased_facing() -> void:
	var t := FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_CREATURE, "n")
	assert_contains(t, "Mesh Move")
	assert_contains(t, "N")


func test_badge_tooltip_creature_without_facing_flags_it() -> void:
	var t := FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_CREATURE, "")
	assert_contains(t, "no facing set")


func test_creature_row_with_facing_reserves_extra_width_for_the_letter_label() -> void:
	var with_facing := _panel_with_store({"wolf_n": {"render_category": "creature", "creature_facing": "n"}})
	var without_facing := _panel_with_store({"wolf": {"render_category": "creature"}})
	var row_with := _find_row(with_facing, "wolf_n")
	var row_without := _find_row(without_facing, "wolf")
	assert_true(row_with._has_facing_label())
	assert_false(row_without._has_facing_label())
	assert_true(row_with._right_reserved_w() > row_without._right_reserved_w())


func test_non_creature_row_never_reserves_the_facing_label_width_even_if_facing_somehow_set() -> void:
	var row := FileSystemPanel._Row.new()
	row.setup("chair", "chair", false, 0, false, false, false, AssetClassNaming.RENDER_CATEGORY_PROP, "n")
	assert_false(row._has_facing_label())


func test_folder_row_never_reserves_badge_width() -> void:
	var panel := _panel_with_store({"a/x": {"render_category": "prop"}})
	var row := _find_row(panel, "a")
	assert_true(row._is_dir)
	assert_eq(row._right_reserved_w(), 0.0)


## Right-click alone only OPENS the context menu -- render_category_requested only fires once the
## "Render Category…" item is actually picked (mirrors how a real PopupMenu.id_pressed click works).
func test_picking_render_category_menu_item_emits_render_category_requested() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array = []
	panel.render_category_requested.connect(func(path: String, at: Vector2) -> void: got.append([path, at]))
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	panel._on_popup_action(FileSystemPanel._MenuId.RENDER_CATEGORY)
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")


func test_right_click_file_row_context_menu_offers_render_category() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(FileSystemPanel._MenuId.RENDER_CATEGORY) != -1)


func test_right_click_folder_row_context_menu_has_no_render_category_item() -> void:
	var panel := _panel_with_store({"a/x": {}})
	var row := _find_row(panel, "a")
	assert_true(row._is_dir)
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._popup.get_item_index(FileSystemPanel._MenuId.RENDER_CATEGORY), -1)


func test_refresh_renders_all_6_category_sections_in_fixed_order() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	var cats: Array = []
	for child in panel._list.get_children():
		if child is FileSystemPanel._CategoryRow:
			cats.append((child as FileSystemPanel._CategoryRow)._category)
	assert_eq(cats, ["", "prop", "wind_plant", "fx", "creature", "terrain"])


func test_category_section_header_shows_label_and_count() -> void:
	var panel := _panel_with_store({
		"chair": {"render_category": "prop"},
		"table": {"render_category": "prop"},
	})
	var header := _find_category_row(panel, "prop")
	assert_eq(header._name, "Static (2)")


func test_uncategorized_section_header_labeled_and_counted() -> void:
	var panel := _panel_with_store({"rock": {}})
	var header := _find_category_row(panel, "")
	assert_eq(header._name, "Uncategorized (1)")


func test_empty_category_section_still_renders_with_zero_count() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	var header := _find_category_row(panel, "creature")
	assert_not_null(header)
	assert_eq(header._name, "Mesh Move (0)")


## refresh() frees old rows via queue_free() (deferred, not immediate) -- a frame must pass before
## get_children() stops returning them, same as any other queue_free()-based rebuild in this codebase
## (e.g. LayersPanel.refresh()).
func test_collapsing_category_header_hides_its_rows_on_refresh() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	assert_not_null(_find_row(panel, "chair"))
	_find_category_row(panel, "prop").pressed.emit()
	await _await_frames(1)
	assert_null(_find_row(panel, "chair"))
	_find_category_row(panel, "prop").pressed.emit()
	await _await_frames(1)
	assert_not_null(_find_row(panel, "chair"))


func test_category_row_has_no_trash_and_cannot_be_renamed() -> void:
	var row := FileSystemPanel._CategoryRow.new()
	row.setup("prop", 3, true)
	assert_false(row._show_trash())
	assert_false(row._rename_enabled())


func test_file_row_get_drag_data_returns_path_payload() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	var row := _find_row(panel, "chair")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var data: Variant = row._get_drag_data(Vector2(60.0, 13.0))
	assert_true(data is Dictionary)
	assert_eq(String((data as Dictionary)["asset_row_path"]), "chair")


func test_folder_row_get_drag_data_returns_null() -> void:
	var panel := _panel_with_store({"a/x": {}})
	var row := _find_row(panel, "a")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	assert_null(row._get_drag_data(Vector2(60.0, 13.0)))


func test_file_row_get_drag_data_from_trash_glyph_returns_null() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var trash_center := Vector2(row.size.x - FileSystemPanel._Row.TRASH_MARGIN - FileSystemPanel._Row.TRASH_W * 0.5, 13.0)
	assert_null(row._get_drag_data(trash_center))


## A store delete has no undo: the asset row's trash needs a confirming second click.
func test_asset_trash_deletes_only_on_the_second_click() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array[String] = []
	panel.delete_requested.connect(func(path: String) -> void: got.append(path))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(row.size.x - FileSystemPanel._Row.TRASH_MARGIN - FileSystemPanel._Row.TRASH_W * 0.5, 13.0)
	row._gui_input(click)
	assert_empty(got)
	row._gui_input(click)
	assert_eq(got, ["chair"] as Array[String])


func test_file_row_can_drop_data_accepts_a_different_row_and_rejects_self() -> void:
	var panel := _panel_with_store({
		"chair": {"render_category": "prop"},
		"table": {"render_category": "prop"},
	})
	var target := _find_row(panel, "table")
	target.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	assert_true(target._can_drop_data(Vector2.ZERO, {"asset_row_path": "chair"}))
	assert_false(target._can_drop_data(Vector2.ZERO, {"asset_row_path": "table"}))
	assert_false(target._can_drop_data(Vector2.ZERO, {"not_a_path": "chair"}))
	assert_false(target._can_drop_data(Vector2.ZERO, "chair"))


func test_file_row_drop_data_emits_category_drop_requested_with_its_own_section() -> void:
	var panel := _panel_with_store({
		"chair": {},
		"wolf": {"render_category": "creature"},
	})
	var target := _find_row(panel, "wolf")
	var got: Array = []
	target.category_drop_requested.connect(func(path: String, category: String) -> void: got.append([path, category]))
	target._drop_data(Vector2.ZERO, {"asset_row_path": "chair"})
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")
	assert_eq(String(got[0][1]), "creature")


func test_category_header_can_drop_data_accepts_any_row_payload() -> void:
	var panel := _panel_with_store({"chair": {}})
	var header := _find_category_row(panel, "prop")
	assert_true(header._can_drop_data(Vector2.ZERO, {"asset_row_path": "chair"}))
	assert_false(header._can_drop_data(Vector2.ZERO, {}))


func test_category_header_drop_data_emits_category_drop_requested_with_its_own_category() -> void:
	var panel := _panel_with_store({"chair": {}})
	var header := _find_category_row(panel, "creature")
	var got: Array = []
	header.category_drop_requested.connect(func(path: String, category: String) -> void: got.append([path, category]))
	header._drop_data(Vector2.ZERO, {"asset_row_path": "chair"})
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")
	assert_eq(String(got[0][1]), "creature")


func test_panel_forwards_row_drop_as_render_category_drop_requested() -> void:
	var panel := _panel_with_store({
		"chair": {},
		"table": {},
	})
	var got: Array = []
	panel.render_category_drop_requested.connect(func(path: String, category: String) -> void: got.append([path, category]))
	_find_row(panel, "table")._drop_data(Vector2.ZERO, {"asset_row_path": "chair"})
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")
	assert_eq(String(got[0][1]), "")


func test_panel_forwards_category_header_drop_as_render_category_drop_requested() -> void:
	var panel := _panel_with_store({"chair": {}})
	var got: Array = []
	panel.render_category_drop_requested.connect(func(path: String, category: String) -> void: got.append([path, category]))
	_find_category_row(panel, "fx")._drop_data(Vector2.ZERO, {"asset_row_path": "chair"})
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")
	assert_eq(String(got[0][1]), "fx")


func test_refresh_threads_kind_onto_the_row() -> void:
	var panel := _panel_with_store({"vector": {"kind": "svg"}, "plain": {}})
	assert_eq(_find_row(panel, "vector")._kind, AssetDocument.KIND_SVG)
	assert_eq(_find_row(panel, "plain")._kind, "")


## The SVG chip lives in the same right-hand strip as the badge and the facing letter, so it has to
## widen _right_reserved_w() -- PanelRow budgets the name text and the rename LineEdit off that hook,
## and an uncounted chip would draw straight over the name.
func test_svg_row_reserves_extra_width_for_the_chip() -> void:
	var svg_panel := _panel_with_store({"vector": {"kind": "svg"}})
	var grid_panel := _panel_with_store({"vector": {}})
	var svg_w := _find_row(svg_panel, "vector")._right_reserved_w()
	var grid_w := _find_row(grid_panel, "vector")._right_reserved_w()
	assert_eq(svg_w - grid_w, FileSystemPanel._Row.SVG_LABEL_W + FileSystemPanel._Row.SVG_LABEL_GAP)


func test_folder_row_never_reserves_svg_chip_width() -> void:
	var panel := _panel_with_store({"a/x": {"kind": "svg"}})
	var row := _find_row(panel, "a")
	assert_true(row._is_dir)
	assert_eq(row._right_reserved_w(), 0.0)


func test_svg_chip_sits_left_of_the_badge() -> void:
	var panel := _panel_with_store({"vector": {"kind": "svg"}})
	var row := _find_row(panel, "vector")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	assert_true(row._svg_label_left_x() < row._badge_cx())


func test_right_click_svg_row_offers_copy_as_grid() -> void:
	var panel := _panel_with_store({"vector": {"kind": "svg"}})
	var row := _find_row(panel, "vector")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(FileSystemPanel._MenuId.COPY_AS_GRID) != -1)


## "Update Grid Asset" is always listed on an SVG row, but enabled only once its grid twin (the grid asset
## under the same name) exists -- and an SVG asset sitting at the twin key is no twin.
func test_update_grid_item_is_enabled_only_when_the_grid_twin_exists() -> void:
	var panel := _panel_with_store({
		"vector_svg": {"kind": "svg"}, "vector": {},
		"lonely_svg": {"kind": "svg"},
		"x_svg_svg": {"kind": "svg"}, "x_svg": {"kind": "svg"},
	})
	for case: Array in [["vector_svg", false], ["lonely_svg", true], ["x_svg_svg", true]]:
		var row := _find_row(panel, String(case[0]))
		row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
		row._gui_input(_right_click(Vector2(60.0, 13.0)))
		var idx := panel._popup.get_item_index(FileSystemPanel._MenuId.UPDATE_GRID)
		assert_ne(idx, -1)
		assert_eq(panel._popup.is_item_disabled(idx), bool(case[1]))


func test_picking_update_grid_emits_update_grid_requested() -> void:
	var panel := _panel_with_store({"vector_svg": {"kind": "svg"}, "vector": {}})
	var row := _find_row(panel, "vector_svg")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array = []
	panel.update_grid_requested.connect(func(path: String) -> void: got.append(path))
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	panel._on_popup_action(FileSystemPanel._MenuId.UPDATE_GRID)
	assert_eq(got, ["vector_svg"])


## --- the hidden "_svg" suffix ---------------------------------------------------------------------

func test_an_svg_row_shows_its_name_without_the_suffix_but_keeps_the_real_path() -> void:
	var panel := _panel_with_store({"vector_svg": {"kind": "svg"}})
	var row := _find_row(panel, "vector_svg")
	assert_eq(row._name, "vector")
	assert_eq(row._path, "vector_svg")


func test_a_grid_asset_that_merely_ends_in_svg_keeps_its_whole_name() -> void:
	var panel := _panel_with_store({"odd_svg": {}})
	assert_eq(_find_row(panel, "odd_svg")._name, "odd_svg")


func test_an_svg_asset_and_its_grid_twin_show_as_two_rows_under_one_name() -> void:
	var panel := _panel_with_store({"vector_svg": {"kind": "svg"}, "vector": {}})
	var svg_row := _find_row(panel, "vector_svg")
	var grid_row := _find_row(panel, "vector")
	assert_eq(svg_row._name, "vector")
	assert_eq(grid_row._name, "vector")
	assert_true(svg_row._has_svg_label())
	assert_false(grid_row._has_svg_label())


## The inline rename edits the SHOWN name and hands the shell that typed name for the real key; the
## store (AssetStore.rename) puts the hidden suffix back.
func test_renaming_an_svg_row_starts_from_the_shown_name_and_emits_the_typed_one() -> void:
	var panel := _panel_with_store({"vector_svg": {"kind": "svg"}})
	var row := _find_row(panel, "vector_svg")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array = []
	panel.rename_requested.connect(func(path: String, new_name: String) -> void: got.append([path, new_name]))
	row.begin_rename()
	assert_eq(row._edit.text, "vector")
	row._end_rename("shape", false)
	assert_eq(got, [["vector_svg", "shape"]])


func test_right_click_grid_row_has_no_copy_as_grid_item() -> void:
	var panel := _panel_with_store({"plain": {}})
	var row := _find_row(panel, "plain")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._popup.get_item_index(FileSystemPanel._MenuId.COPY_AS_GRID), -1)


func test_right_click_folder_row_has_no_copy_as_grid_item() -> void:
	var panel := _panel_with_store({"a/x": {"kind": "svg"}})
	var row := _find_row(panel, "a")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._popup.get_item_index(FileSystemPanel._MenuId.COPY_AS_GRID), -1)


## --- reveal() ------------------------------------------------------------------------------------

func test_reveal_expands_the_collapsed_section_and_every_folder_above_the_row() -> void:
	var panel := _panel_with_store({"props/wood/chair": {}, "rock": {}})
	panel._category_expanded[""] = false
	panel.reveal("props/wood/chair")
	panel.refresh(panel._store, "props/wood/chair")
	assert_true(panel._category_expanded[""])
	assert_true(panel._expanded.get("props", false))
	assert_true(panel._expanded.get("props/wood", false))
	assert_not_null(panel._row_for("props/wood/chair"))


func test_reveal_expands_the_rows_own_category_section() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	panel._category_expanded["prop"] = false
	panel.reveal("chair")
	panel.refresh(panel._store, "chair")
	assert_true(panel._category_expanded["prop"])
	assert_not_null(panel._row_for("chair"))


func test_reveal_is_consumed_by_one_refresh() -> void:
	var panel := _panel_with_store({"chair": {}})
	panel.reveal("chair")
	panel.refresh(panel._store, "chair")
	panel._category_expanded[""] = false
	panel.refresh(panel._store, "chair")
	assert_null(panel._row_for("chair"))


func test_reveal_of_an_unknown_key_expands_nothing() -> void:
	var panel := _panel_with_store({"chair": {}})
	panel._category_expanded[""] = false
	panel.reveal("ghost/thing")
	panel.refresh(panel._store, "")
	assert_false(panel._category_expanded[""])
	assert_false(panel._expanded.has("ghost"))


func test_reveal_scrolls_a_row_below_the_fold_into_view() -> void:
	var json: Dictionary = {}
	for i in 60:
		json["a%02d" % i] = {}
	var panel := _panel_with_store(json)
	panel.size = Vector2(200.0, 160.0)
	await _await_frames(2)
	assert_eq(panel._scroll.scroll_vertical, 0)
	panel.reveal("a59")
	panel.refresh(panel._store, "a59")
	await _await_frames(3)
	assert_gt(panel._scroll.scroll_vertical, 0)


func test_picking_copy_as_grid_emits_copy_as_grid_requested() -> void:
	var panel := _panel_with_store({"vector": {"kind": "svg"}})
	var row := _find_row(panel, "vector")
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array = []
	panel.copy_as_grid_requested.connect(func(path: String) -> void: got.append(path))
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	panel._on_popup_action(FileSystemPanel._MenuId.COPY_AS_GRID)
	assert_eq(got.size(), 1)
	assert_eq(String(got[0]), "vector")


func test_the_footer_bin_button_asks_for_the_recycle_bin_beside_itself() -> void:
	var panel := _panel_with_store({})
	var got: Array[Rect2] = []
	panel.recycle_bin_requested.connect(func(anchor: Rect2) -> void: got.append(anchor))
	panel._bin_btn.pressed.emit()
	assert_eq(got, [panel._bin_btn.get_global_rect()] as Array[Rect2])


func test_set_bin_count_shows_in_the_bin_button_tooltip() -> void:
	var panel := _panel_with_store({})
	panel.set_bin_count(4)
	assert_eq(panel._bin_btn.tooltip_text, "Recycle Bin (4)")


func test_the_context_menu_says_where_a_delete_goes() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row := _find_row(panel, "chair")
	panel._on_context(row, Vector2.ZERO)
	assert_eq(panel._popup.get_item_text(panel._popup.get_item_index(FileSystemPanel._MenuId.DELETE)),
		"Move to Recycle Bin")
	panel._popup.hide()


func test_the_armed_asset_trash_says_where_it_goes() -> void:
	var panel := _panel_with_store({"chair": {}, "f/x": {}})
	assert_eq(_find_row(panel, "chair")._armed_tooltip(), "Click again to move chair to the Recycle Bin")
	assert_eq(_find_row(panel, "f")._armed_tooltip(), "Click again to move every asset in f/ to the Recycle Bin")


func test_the_bin_button_badges_its_count_and_dims_when_empty() -> void:
	var panel := _panel_with_store({})
	panel.set_bin_count(0)
	assert_eq(panel._bin_glyph.count, 0)
	assert_eq(panel._bin_btn.tooltip_text, "Recycle Bin (empty)")
	panel.set_bin_count(120)
	assert_eq(panel._bin_glyph.badge_text(), "99+")


func test_pulse_bin_flashes_the_button_then_fades() -> void:
	var panel := _panel_with_store({})
	panel.pulse_bin()
	assert_gt(panel._bin_glyph.pulse, 0.0)
	assert_true(await _await_until(func() -> bool: return panel._bin_glyph.pulse == 0.0, 3000))


func test_reveal_with_flash_outlines_the_revealed_row() -> void:
	var panel := _panel_with_store({"chair": {}, "table": {}})
	panel.reveal("chair", true)
	panel.refresh(panel._store, "")
	assert_true(await _await_until(func() -> bool:
		var row := _find_row(panel, "chair")
		return row != null and not row.is_queued_for_deletion() and row.is_highlighted(), 3000))
	assert_false(_find_row(panel, "table").is_highlighted())
