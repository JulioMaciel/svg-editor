extends "res://tests/framework/temp_dir_test_case.gd"
## OutputExporter: resolves/writes ExportOutputs to disk. Direct/Transformed/Composite all reuse
## the unchanged SvgExporter/SvgWriter via AssetDocument.wrap_canvas; an empty `doc.outputs` falls
## back to one implicit Direct export of the active canvas, so a plain non-variant document behaves
## exactly like today's single-SVG export with zero authoring required.


func _triangle_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.canvas_cells = 8
	doc.px_per_cell = 10
	doc.curved_faces = false  # deterministic <polygon> output regardless of the Settings default
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.RED)
	return doc


func test_empty_outputs_falls_back_to_implicit_direct_export() -> void:
	var doc := _triangle_doc()
	doc.name = "chair"
	var results := OutputExporter.export_all(doc, ROOT)
	assert_eq(results, {"chair": OK})
	assert_true(FileAccess.file_exists(ROOT + "/chair.svg"))


func test_direct_output_writes_verbatim_svg() -> void:
	var doc := _triangle_doc()
	var o := doc.add_output("direct_out")
	var results := OutputExporter.export_all(doc, ROOT)
	assert_eq(results, {"direct_out": OK})
	var f := FileAccess.open(ROOT + "/direct_out.svg", FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var direct_svg := SvgExporter.to_svg(doc)
	assert_eq(text, direct_svg)


func test_transformed_output_writes_rotated_svg_different_from_direct() -> void:
	var doc := _triangle_doc()
	var o := doc.add_output("rotated_out")
	o.layers[0].transform = CanvasTransform.Kind.ROTATE_90
	OutputExporter.export_all(doc, ROOT)
	var f := FileAccess.open(ROOT + "/rotated_out.svg", FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	assert_ne(text, SvgExporter.to_svg(doc))


func test_composite_output_merges_two_canvases_into_one_svg() -> void:
	var doc := _triangle_doc()
	var second := doc.add_canvas("sword")
	var v1 := second.vertices.add(Vector2i(0, 0))
	var v2 := second.vertices.add(Vector2i(1, 0))
	second.edges.add(v1, v2, second.layers.order()[0], Color.BLUE, 1)
	var o := doc.add_output("combo")
	var extra := ExportOutput.Layer.new()
	extra.canvas_id = second.id
	o.layers.append(extra)
	OutputExporter.export_all(doc, ROOT)
	var f := FileAccess.open(ROOT + "/combo.svg", FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	assert_contains(text, "<polygon")  # the triangle from the base canvas
	assert_contains(text, "<line")     # the edge from the second canvas
