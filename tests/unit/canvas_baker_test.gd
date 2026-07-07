extends "res://tests/framework/node_test_case.gd"
## CanvasBaker: only the no-recipe (synchronous) path is exercised here — a library with recipes
## needs a real GPU SubViewport render, which never completes under the headless dummy renderer
## (same acknowledged gap as GamePreviewRenderer/TextureBaker); that path is verified via the EXE.


func _square_canvas(cells: int = 4, px_per_cell: int = 10) -> DocumentCanvas:
	var doc := AssetDocument.new()
	doc.canvas_cells = cells
	doc.px_per_cell = px_per_cell
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	return doc.canvases[0]


func test_bakes_flat_canvas_synchronously_at_full_export_resolution() -> void:
	var baker: CanvasBaker = _mount(CanvasBaker.new())
	var canvas := _square_canvas(4, 10)
	var img: Image = await baker.bake(canvas, TextureLibrary.new())
	assert_not_null(img)
	assert_eq(img.get_width(), 40)  # canvas_cells(4) * px_per_cell(10) — full export resolution
	assert_eq(img.get_height(), 40)
