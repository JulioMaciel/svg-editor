extends "res://tests/framework/test_case.gd"
## LayerMenu: the shared "pick a destination layer" PopupMenu builder behind the Layers panel's
## shape-row "Move to Layer" submenu and the canvas arrange menu's own copy -- top-first z-order,
## sub-layers nested under their parent, item id = layer id, disabled rows.


func test_populate_lists_layers_top_first_with_ids() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var mid := doc.layers.add("Mid")
	var top := doc.layers.add("Top")
	var menu := PopupMenu.new()
	assert_eq(LayerMenu.populate(menu, doc), 3)
	assert_eq(menu.get_item_id(0), top)
	assert_eq(menu.get_item_id(1), mid)
	assert_eq(menu.get_item_id(2), bottom)
	assert_eq(menu.get_item_text(1), "Mid")
	menu.free()


func test_populate_nests_sub_layers_under_their_parent() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var sub_a := doc.layers.add_sub_layer(top, "A")
	var sub_b := doc.layers.add_sub_layer(top, "B")  # add_sub_layer stacks each new child on top
	var menu := PopupMenu.new()
	assert_eq(LayerMenu.populate(menu, doc), 4)
	# Each parent is immediately followed by its own children, top-first within the parent -- never
	# a second, top-level row of its own.
	assert_eq(menu.get_item_id(0), top)
	assert_eq(menu.get_item_id(1), sub_b)
	assert_eq(menu.get_item_id(2), sub_a)
	assert_eq(menu.get_item_id(3), bottom)
	assert_true(menu.get_item_text(1).begins_with(" "))   # sub-layer rows are indented
	assert_false(menu.get_item_text(0).begins_with(" "))  # top-level ones are not
	assert_true(menu.get_item_text(1).strip_edges() == "B")
	menu.free()


func test_populate_disables_requested_ids_only() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var menu := PopupMenu.new()
	var disabled: Dictionary[int, bool] = {bottom: true}
	assert_eq(LayerMenu.populate(menu, doc, disabled), 2)
	assert_false(menu.is_item_disabled(menu.get_item_index(top)))
	assert_true(menu.is_item_disabled(menu.get_item_index(bottom)))
	menu.free()


func test_populate_replaces_previous_contents() -> void:
	var doc := AssetDocument.new()
	var menu := PopupMenu.new()
	menu.add_item("stale", 99)
	assert_eq(LayerMenu.populate(menu, doc), 1)  # the document's own single default layer
	assert_eq(menu.get_item_index(99), -1)
	menu.free()


func test_rows_lists_top_first_with_sub_layers_indented() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var sub := doc.layers.add_sub_layer(top, "A")
	var rows := LayerMenu.rows(doc)
	assert_eq(rows.size(), 3)
	assert_eq(rows[0]["id"], top)
	assert_eq(rows[0]["depth"], 0)
	assert_eq(rows[1]["id"], sub)
	assert_eq(rows[1]["depth"], 1)
	assert_eq(rows[2]["id"], bottom)
	assert_eq(rows[2]["depth"], 0)


func test_populate_matches_rows() -> void:
	var doc := AssetDocument.new()
	doc.layers.order()[0]
	var top := doc.layers.add("Top")
	doc.layers.add_sub_layer(top, "A")
	var menu := PopupMenu.new()
	LayerMenu.populate(menu, doc)
	var rows := LayerMenu.rows(doc)
	assert_eq(menu.item_count, rows.size())
	for i in rows.size():
		assert_eq(menu.get_item_id(i), rows[i]["id"])
	menu.free()
