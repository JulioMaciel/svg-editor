extends "res://tests/framework/test_case.gd"
## CanvasExporter: just `export_name` now — the shared naming rule Atlas Export's dialog/coordinator
## both key off of. The old disk-writing `export_all` is gone, see the class's own doc comment.


func test_export_name_uses_own_name_when_set() -> void:
	var doc := AssetDocument.new()
	doc.canvases[0].name = "north"
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "north")


func test_export_name_falls_back_to_document_name_for_single_unnamed_canvas() -> void:
	var doc := AssetDocument.new()
	doc.name = "chair"
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "chair")


func test_export_name_falls_back_to_placeholder_for_multiple_unnamed_canvases() -> void:
	var doc := AssetDocument.new()
	doc.name = "chair"
	doc.canvases[0].name = ""
	var second := doc.add_canvas("")
	second.name = ""  # add_canvas seeds a display name by default — force truly unnamed for this test
	assert_eq(CanvasExporter.export_name(doc, doc.canvases[0]), "canvas_%d" % (doc.canvases[0].id + 1))
	assert_eq(CanvasExporter.export_name(doc, second), "canvas_%d" % (second.id + 1))
