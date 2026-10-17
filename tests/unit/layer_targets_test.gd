extends "res://tests/framework/test_case.gd"
## LayerTargets: the destination-layer rows (top of the z-order first, sub-layers nested) and the "new layer" sentinel ids.

## PopupMenu reports an item whose id is below 0 on `id_pressed` as its INDEX, which would read as
## layer 0 -- so the sentinel must stay non-negative, and clear of every id a document can mint.
func test_new_layer_id_is_non_negative_and_not_a_real_layer_id() -> void:
	assert_gt(LayerTargets.NEW_LAYER, 0)
	var doc := AssetDocument.new()
	for i in 50:
		doc.layers.add()
	assert_false(doc.layers.has(LayerTargets.NEW_LAYER))


func test_rows_lists_top_first_with_sub_layers_indented() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var sub := doc.layers.add_sub_layer(top, "A")
	var rows := LayerTargets.rows(doc)
	assert_eq(rows.size(), 3)
	assert_eq(rows[0]["id"], top)
	assert_eq(rows[0]["depth"], 0)
	assert_eq(rows[1]["id"], sub)
	assert_eq(rows[1]["depth"], 1)
	assert_eq(rows[2]["id"], bottom)
	assert_eq(rows[2]["depth"], 0)


func test_the_new_destination_ids_never_collide_with_a_layer_id() -> void:
	assert_ne(LayerTargets.NEW_LAYER, LayerTargets.NEW_SUB_LAYER)
	assert_gt(LayerTargets.NEW_SUB_LAYER, 1 << 20)
	assert_eq(LayerTargets.NEW_LAYER & LayerTargets.NEW_SUB_LAYER, 0)
