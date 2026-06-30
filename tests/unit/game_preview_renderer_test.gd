extends "res://tests/framework/node_test_case.gd"
## GamePreviewRenderer: only the no-recipe (synchronous) path is exercised here — a library with
## recipes needs a real GPU SubViewport render, which (like TextureBaker) never completes under
## the headless dummy renderer; that path is verified by running the EXE instead.


func _square_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.canvas_cells = 4
	doc.px_per_cell = 10
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	return doc


func test_content_hash_changes_when_svg_changes() -> void:
	var h1 := GamePreviewRenderer._content_hash("<svg a/>", "")
	var h2 := GamePreviewRenderer._content_hash("<svg b/>", "")
	assert_ne(h1, h2)


func test_empty_library_renders_synchronously_at_native_frame_size() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(t: ImageTexture) -> void: got.append(t))
	await renderer._render(doc, TextureLibrary.new())
	assert_size(got, 1)
	assert_not_null(got[0])
	# native frame = canvas_cells (4), not canvas_cells * px_per_cell (40) — the logical game tile size
	assert_eq(got[0].get_width(), 4)
	assert_eq(got[0].get_height(), 4)


func test_render_skipped_when_content_hash_unchanged() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(_t: ImageTexture) -> void: got.append(_t))
	await renderer._render(doc, library)
	await renderer._render(doc, library)
	assert_size(got, 1)


func test_render_runs_again_after_document_changes() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(_t: ImageTexture) -> void: got.append(_t))
	await renderer._render(doc, library)
	doc.px_per_cell = 20
	await renderer._render(doc, library)
	assert_size(got, 2)
