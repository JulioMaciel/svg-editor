extends "res://tests/framework/node_test_case.gd"
## GamePreviewRenderer: only the no-recipe, crisp_edges=false (synchronous) path is exercised here —
## a library with recipes, or crisp_edges=true, both need a real GPU SubViewport render, which (like
## TextureBaker) never completes under the headless dummy renderer; those paths are verified by
## running the EXE instead.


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


func test_content_hash_changes_when_scale_changes() -> void:
	var h1 := GamePreviewRenderer._content_hash("<svg a/>", "", 1)
	var h2 := GamePreviewRenderer._content_hash("<svg a/>", "", 2)
	assert_ne(h1, h2)


func test_content_hash_changes_when_crisp_edges_changes() -> void:
	var h1 := GamePreviewRenderer._content_hash("<svg a/>", "", 1, false)
	var h2 := GamePreviewRenderer._content_hash("<svg a/>", "", 1, true)
	assert_ne(h1, h2)


func test_empty_library_renders_synchronously_at_native_frame_size() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(s: int, t: ImageTexture) -> void: got.append([s, t]))
	await renderer._render(doc, TextureLibrary.new())
	assert_size(got, 1)
	assert_eq(got[0][0], 1)
	assert_not_null(got[0][1])
	# native frame (scale 1) = canvas_cells (4), not canvas_cells * px_per_cell (40) — the logical
	# game tile size
	var tex: ImageTexture = got[0][1]
	assert_eq(tex.get_width(), 4)
	assert_eq(tex.get_height(), 4)


func test_render_at_higher_scale_rerasterizes_at_that_many_times_the_native_frame() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(s: int, t: ImageTexture) -> void: got.append([s, t]))
	await renderer._render(doc, TextureLibrary.new(), 4)
	assert_size(got, 1)
	assert_eq(got[0][0], 4)
	var tex: ImageTexture = got[0][1]
	assert_eq(tex.get_width(), 16)  # canvas_cells(4) * scale(4)
	assert_eq(tex.get_height(), 16)


func test_render_skipped_when_content_hash_unchanged() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, t: ImageTexture) -> void: got.append(t))
	await renderer._render(doc, library)
	await renderer._render(doc, library)
	assert_size(got, 1)


func test_render_at_different_scale_is_not_skipped_by_other_scales_cache() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(s: int, _t: ImageTexture) -> void: got.append(s))
	await renderer._render(doc, library, 1)
	await renderer._render(doc, library, 2)
	assert_eq(got, [1, 2])


func test_pattern_scale_recovers_world_pixel_units() -> void:
	assert_eq(GamePreviewRenderer._pattern_scale(32, 2), 16.0)
	assert_eq(GamePreviewRenderer._pattern_scale(10, 10), 1.0)
	assert_eq(GamePreviewRenderer._pattern_scale(0, 4), 0.25)  # guards against zero px_per_cell
	assert_eq(GamePreviewRenderer._pattern_scale(10, 0), 10.0)  # guards against zero scale


func test_render_runs_again_after_document_changes() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, t: ImageTexture) -> void: got.append(t))
	await renderer._render(doc, library)
	doc.px_per_cell = 20
	await renderer._render(doc, library)
	assert_size(got, 2)
