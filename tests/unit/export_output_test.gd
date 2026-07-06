extends "res://tests/framework/test_case.gd"
## ExportOutput: JSON round trip for both the single-layer (Direct/Transformed) and multi-layer
## (Composite) shapes — see CLAUDE.md "the one deliberate exception" style; ExportOutput itself has
## no legacy shape to migrate (the key never existed before FORMAT_VERSION 12).


func test_json_round_trip_one_layer() -> void:
	var o := ExportOutput.new()
	o.id = 5
	o.output_name = "chair_north"
	var l := ExportOutput.Layer.new()
	l.canvas_id = 2
	l.transform = CanvasTransform.Kind.ROTATE_90
	o.layers = [l]
	var o2 := ExportOutput.new()
	o2.from_json(o.to_json())
	assert_eq(o2.id, 5)
	assert_eq(o2.output_name, "chair_north")
	assert_eq(o2.layers.size(), 1)
	assert_eq(o2.layers[0].canvas_id, 2)
	assert_eq(o2.layers[0].transform, CanvasTransform.Kind.ROTATE_90)


func test_json_round_trip_multi_layer() -> void:
	var o := ExportOutput.new()
	o.output_name = "pawn_sword_helmet"
	var base := ExportOutput.Layer.new()
	base.canvas_id = 0
	var sword := ExportOutput.Layer.new()
	sword.canvas_id = 1
	var helmet := ExportOutput.Layer.new()
	helmet.canvas_id = 2
	o.layers = [base, sword, helmet]
	var o2 := ExportOutput.new()
	o2.from_json(o.to_json())
	assert_eq(o2.layers.size(), 3)
	assert_eq(o2.layers[0].canvas_id, 0)
	assert_eq(o2.layers[1].canvas_id, 1)
	assert_eq(o2.layers[2].canvas_id, 2)


func test_missing_layers_key_defaults_to_empty() -> void:
	var o := ExportOutput.new()
	o.from_json({"id": 1, "output_name": "x"})
	assert_eq(o.layers.size(), 0)
