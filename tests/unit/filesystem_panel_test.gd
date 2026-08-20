extends "res://tests/framework/node_test_case.gd"
## FileSystemPanel: refresh() threads each file row's stored render_category/creature_facing
## through to its row (badge draw data + reserved width + hover-tooltip text); folders never carry a
## category; right-click on a file row offers "Render Category…" and emits render_category_requested,
## a folder row's menu never does. No creature_family -- a creature's grouping family is derived
## from its own asset name at codegen time (AssetClassNaming.creature_family_from_name), not stored.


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


func test_refresh_sets_row_render_category_and_reserves_badge_width() -> void:
	var panel := _panel_with_store({"chair": {"render_category": "prop"}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	assert_eq(row._render_category, "prop")
	assert_true(row._right_reserved_w() > 0.0)


func test_untagged_file_row_reserves_no_badge_width() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	assert_eq(row._render_category, "")


func test_refresh_threads_creature_facing_onto_the_row() -> void:
	var panel := _panel_with_store({"wolf_n": {"render_category": "creature", "creature_facing": "n"}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	assert_eq(row._creature_facing, "n")


func test_badge_tooltip_plain_category_is_just_the_label() -> void:
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_PROP, ""), "Static Prop")
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT, ""), "Wind Plant")
	assert_eq(FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_FX, ""), "FX / Projectile")


func test_badge_tooltip_creature_includes_uppercased_facing() -> void:
	var t := FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_CREATURE, "n")
	assert_contains(t, "Creature")
	assert_contains(t, "N")


func test_badge_tooltip_creature_without_facing_flags_it() -> void:
	var t := FileSystemPanel._Row._badge_tooltip(AssetClassNaming.RENDER_CATEGORY_CREATURE, "")
	assert_contains(t, "no facing set")


func test_creature_row_with_facing_reserves_extra_width_for_the_letter_label() -> void:
	var with_facing := _panel_with_store({"wolf_n": {"render_category": "creature", "creature_facing": "n"}})
	var without_facing := _panel_with_store({"wolf": {"render_category": "creature"}})
	var row_with: FileSystemPanel._Row = with_facing._list.get_child(0)
	var row_without: FileSystemPanel._Row = without_facing._list.get_child(0)
	assert_true(row_with._has_facing_label())
	assert_false(row_without._has_facing_label())
	assert_true(row_with._right_reserved_w() > row_without._right_reserved_w())


func test_non_creature_row_never_reserves_the_facing_label_width_even_if_facing_somehow_set() -> void:
	var row := FileSystemPanel._Row.new()
	row.setup("chair", "chair", false, 0, false, false, false, AssetClassNaming.RENDER_CATEGORY_PROP, "n")
	assert_false(row._has_facing_label())


func test_folder_row_never_reserves_badge_width() -> void:
	var panel := _panel_with_store({"a/x": {"render_category": "prop"}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	assert_true(row._is_dir)
	assert_eq(row._right_reserved_w(), 0.0)


## Right-click alone only OPENS the context menu -- render_category_requested only fires once the
## "Render Category…" item is actually picked (mirrors how a real PopupMenu.id_pressed click works).
func test_picking_render_category_menu_item_emits_render_category_requested() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	var got: Array = []
	panel.render_category_requested.connect(func(path: String, at: Vector2) -> void: got.append([path, at]))
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	panel._on_popup_action(FileSystemPanel._MenuId.RENDER_CATEGORY)
	assert_eq(got.size(), 1)
	assert_eq(String(got[0][0]), "chair")


func test_right_click_file_row_context_menu_offers_render_category() -> void:
	var panel := _panel_with_store({"chair": {}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_true(panel._popup.get_item_index(FileSystemPanel._MenuId.RENDER_CATEGORY) != -1)


func test_right_click_folder_row_context_menu_has_no_render_category_item() -> void:
	var panel := _panel_with_store({"a/x": {}})
	var row: FileSystemPanel._Row = panel._list.get_child(0)
	assert_true(row._is_dir)
	row.size = Vector2(200.0, FileSystemPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(panel._popup.get_item_index(FileSystemPanel._MenuId.RENDER_CATEGORY), -1)
