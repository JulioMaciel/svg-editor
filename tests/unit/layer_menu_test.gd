extends "res://tests/framework/test_case.gd"
## LayerMenu: the shared "pick a destination layer" PopupMenu builder behind the Layers panel's
## shape-row "Move to Layer" submenu and the canvas arrange menu's own copy -- a leading "New Layer"
## item, then top-first z-order, sub-layers nested under their parent, item id = layer id, disabled rows.

## "New Layer" + its separator sit ahead of the layer rows.
const _LEAD := 2


## The ids of the real layer items, in menu order (the leading "New Layer" item and separator skipped).
func _layer_ids(menu: PopupMenu) -> Array[int]:
	var out: Array[int] = []
	for i in range(_LEAD, menu.item_count):
		out.append(menu.get_item_id(i))
	return out


func test_populate_lists_layers_top_first_with_ids() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var mid := doc.layers.add("Mid")
	var top := doc.layers.add("Top")
	var menu := PopupMenu.new()
	LayerMenu.populate(menu, doc)
	assert_eq(menu.item_count, _LEAD + 3)
	assert_eq(_layer_ids(menu), [top, mid, bottom] as Array[int])
	assert_eq(menu.get_item_text(_LEAD + 1), "Mid")
	menu.free()


func test_populate_nests_sub_layers_under_their_parent() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var sub_a := doc.layers.add_sub_layer(top, "A")
	var sub_b := doc.layers.add_sub_layer(top, "B")  # add_sub_layer stacks each new child on top
	var menu := PopupMenu.new()
	LayerMenu.populate(menu, doc)
	assert_eq(menu.item_count, _LEAD + 4)
	# Each parent is immediately followed by its own children, top-first within the parent -- never
	# a second, top-level row of its own.
	assert_eq(_layer_ids(menu), [top, sub_b, sub_a, bottom] as Array[int])
	assert_true(menu.get_item_text(_LEAD + 1).begins_with(" "))   # sub-layer rows are indented
	assert_false(menu.get_item_text(_LEAD).begins_with(" "))      # top-level ones are not
	assert_true(menu.get_item_text(_LEAD + 1).strip_edges() == "B")
	menu.free()


func test_populate_disables_requested_ids_only() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var menu := PopupMenu.new()
	var disabled: Dictionary[int, bool] = {bottom: true}
	LayerMenu.populate(menu, doc, disabled)
	assert_eq(menu.item_count, _LEAD + 2)
	assert_false(menu.is_item_disabled(menu.get_item_index(top)))
	assert_true(menu.is_item_disabled(menu.get_item_index(bottom)))
	menu.free()


func test_populate_replaces_previous_contents() -> void:
	var doc := AssetDocument.new()
	var menu := PopupMenu.new()
	menu.add_item("stale", 99)
	LayerMenu.populate(menu, doc)
	assert_eq(menu.item_count, _LEAD + 1)  # the document's own single default layer
	assert_eq(menu.get_item_index(99), -1)
	menu.free()


func test_populate_leads_with_a_new_layer_item_and_a_separator() -> void:
	var doc := AssetDocument.new()
	var menu := PopupMenu.new()
	LayerMenu.populate(menu, doc)
	assert_eq(menu.get_item_id(0), LayerMenu.NEW_LAYER)
	assert_eq(menu.get_item_text(0), "New Layer")
	assert_true(menu.is_item_separator(1))
	menu.free()


## A one-layer document whose source layer is grayed out still has a destination -- the new layer.
func test_new_layer_item_is_never_disabled() -> void:
	var doc := AssetDocument.new()
	var only := doc.layers.order()[0]
	var menu := PopupMenu.new()
	var disabled: Dictionary[int, bool] = {only: true}
	LayerMenu.populate(menu, doc, disabled)
	assert_true(menu.is_item_disabled(menu.get_item_index(only)))
	assert_false(menu.is_item_disabled(menu.get_item_index(LayerMenu.NEW_LAYER)))
	menu.free()


## PopupMenu reports an item whose id is below 0 on `id_pressed` as its INDEX, which would read as
## layer 0 -- so the sentinel must stay non-negative, and clear of every id a document can mint.
func test_new_layer_id_is_non_negative_and_not_a_real_layer_id() -> void:
	assert_gt(LayerMenu.NEW_LAYER, 0)
	var doc := AssetDocument.new()
	for i in 50:
		doc.layers.add()
	assert_false(doc.layers.has(LayerMenu.NEW_LAYER))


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
	assert_eq(menu.item_count, _LEAD + rows.size())
	for i in rows.size():
		assert_eq(menu.get_item_id(_LEAD + i), rows[i]["id"])
	menu.free()


func test_the_new_destination_ids_never_collide_with_a_layer_id() -> void:
	assert_ne(LayerMenu.NEW_LAYER, LayerMenu.NEW_SUB_LAYER)
	assert_gt(LayerMenu.NEW_SUB_LAYER, 1 << 20)
	assert_eq(LayerMenu.NEW_LAYER & LayerMenu.NEW_SUB_LAYER, 0)
