extends "res://tests/framework/test_case.gd"
## UiStateFilter: a restored document drops the captured ids it no longer has.


func test_surviving_ids_keeps_only_live_vertices() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(0, 0))
	var ui := {"vertices": [a, 999] as Array[int]}
	var kept := UiStateFilter.surviving_ids(ui, "vertices", doc.vertices.has)
	assert_eq(kept, PackedInt32Array([a]))


func test_surviving_ids_tolerates_a_missing_key() -> void:
	var doc := AssetDocument.new()
	assert_true(UiStateFilter.surviving_ids({}, "faces", doc.faces.has).is_empty())


func test_panel_selection_drops_removed_shapes_and_layers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var panel := {
		"selected_shape_keys": {
			"a": {"seed_id": 42, "layer_id": layer},
		},
		"selected_layer_ids": {layer: true, 777: true},
	}
	var out := UiStateFilter.surviving_panel_selection(doc, panel)
	assert_true((out["selected_shape_keys"] as Dictionary).is_empty())  # no face 42 in a blank doc
	assert_eq((out["selected_layer_ids"] as Dictionary).keys(), [layer])
