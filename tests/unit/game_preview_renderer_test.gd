extends "res://tests/framework/node_test_case.gd"
## GamePreviewRenderer: everything except the library-recipe GPU pass is headless-testable — a
## library with recipes needs a real GPU SubViewport render, which (like TextureBaker) never
## completes under the headless dummy renderer, so that path is verified by running the EXE
## instead. crisp_edges' SDF/color bakes (FaceBoundarySampler/PolygonSdf, see their own dedicated
## test files) are pure CPU and need no GPU pass at all — see game_preview_renderer.gd's own class
## doc for why the reconstruction shader deliberately lives in PreviewPanel instead, not here.


func _square_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.tile_period = 4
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
	renderer.rendered.connect(func(s: int, t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append([s, t]))
	await renderer._render(doc, TextureLibrary.new())
	assert_size(got, 1)
	assert_eq(got[0][0], 1)
	assert_not_null(got[0][1])
	# native frame (scale 1) = tile_period (4), not tile_period * px_per_cell (40) — the logical
	# game tile size
	var tex: ImageTexture = got[0][1]
	assert_eq(tex.get_width(), 4)
	assert_eq(tex.get_height(), 4)


func test_render_at_higher_scale_rerasterizes_at_that_many_times_the_native_frame() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(s: int, t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append([s, t]))
	await renderer._render(doc, TextureLibrary.new(), 4)
	assert_size(got, 1)
	assert_eq(got[0][0], 4)
	var tex: ImageTexture = got[0][1]
	assert_eq(tex.get_width(), 16)  # tile_period(4) * scale(4)
	assert_eq(tex.get_height(), 16)


func test_render_skipped_when_content_hash_unchanged() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append(t))
	await renderer._render(doc, library)
	await renderer._render(doc, library)
	assert_size(got, 1)


func test_render_at_different_scale_is_not_skipped_by_other_scales_cache() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var library := TextureLibrary.new()
	var got: Array = []
	renderer.rendered.connect(func(s: int, _t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append(s))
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
	renderer.rendered.connect(func(_s: int, t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append(t))
	await renderer._render(doc, library)
	doc.px_per_cell = 20
	await renderer._render(doc, library)
	assert_size(got, 2)


func test_crisp_edges_off_emits_null_sdf_and_color_textures() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, sdf: ImageTexture, c: ImageTexture, _l: ImageTexture) -> void: got.append([sdf, c]))
	await renderer._render(doc, TextureLibrary.new(), 1, false)
	assert_size(got, 1)
	assert_null(got[0][0])
	assert_null(got[0][1])


## crisp_edges' SDF/color bakes are pure CPU (FaceBoundarySampler + PolygonSdf) — need no GPU pass,
## so unlike the library-recipe path this is fully exercisable headless.
func test_crisp_edges_on_emits_sdf_and_color_textures_at_supersampled_cell_resolution() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, sdf: ImageTexture, c: ImageTexture, _l: ImageTexture) -> void: got.append([sdf, c]))
	await renderer._render(doc, TextureLibrary.new(), 1, true)
	assert_size(got, 1)
	var sdf_tex: ImageTexture = got[0][0]
	var color_tex: ImageTexture = got[0][1]
	assert_not_null(sdf_tex)
	assert_not_null(color_tex)
	# Baked at tile_period * SDF_BAKE_SUPERSAMPLE, independent of preview scale (see class doc) —
	# tile_period=4, supersample=8 -> 32 (well under the 256 cap).
	var expected := 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE
	assert_eq(sdf_tex.get_width(), expected)
	assert_eq(sdf_tex.get_height(), expected)
	assert_eq(color_tex.get_width(), expected)
	assert_eq(color_tex.get_height(), expected)
	# _square_doc's one face is a RED right triangle (0,0)-(2,0)-(2,2); texel (8,2) samples world
	# (1.0625, 0.3125) at cell_size 4/32 — comfortably inside (y < x, away from every edge) —
	# color_tex should read the face's own color, not a blend/transparent default.
	assert_eq(color_tex.get_image().get_pixel(8, 2), Color(1, 0, 0, 1))


func test_crisp_edges_on_at_higher_scale_still_bakes_independent_of_preview_scale() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, sdf: ImageTexture, c: ImageTexture, _l: ImageTexture) -> void: got.append([sdf, c]))
	await renderer._render(doc, TextureLibrary.new(), 4, true)
	assert_size(got, 1)
	var sdf_tex: ImageTexture = got[0][0]
	var color_tex: ImageTexture = got[0][1]
	var expected := 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE
	assert_eq(sdf_tex.get_width(), expected)  # not 16 (tile_period * preview scale) — see class doc
	assert_eq(sdf_tex.get_height(), expected)
	assert_eq(color_tex.get_width(), expected)
	assert_eq(color_tex.get_height(), expected)


func test_sdf_bake_dims_supersamples_below_the_cap() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(4, 4)
	assert_eq(int(dims["bake_w"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(int(dims["bake_h"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(float(dims["cell_size"]), 4.0 / float(4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE))


func test_sdf_bake_dims_caps_for_a_large_frame() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(64, 64)  # * 8 = 512, past the 256 cap
	assert_eq(int(dims["bake_w"]), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)
	assert_eq(int(dims["bake_h"]), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)


func test_sdf_bake_dims_guards_against_zero_cells() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(0, 0)
	assert_eq(int(dims["bake_w"]), GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)  # treated as 1 cell
	assert_eq(int(dims["bake_h"]), GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)


## A non-square frame supersamples/caps off its longer side so both axes share one cell_size —
## texel density stays even rather than each axis being independently capped.
func test_sdf_bake_dims_non_square_shares_cell_size_from_longest_side() -> void:
	var dims := GamePreviewRenderer.sdf_bake_dims(8, 4)
	assert_eq(int(dims["bake_w"]), 8 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)
	assert_eq(int(dims["bake_h"]), 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE)


func test_crisp_edges_off_emits_null_light_texture_too() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, light: ImageTexture) -> void: got.append(light))
	await renderer._render(doc, TextureLibrary.new(), 1, false)
	assert_size(got, 1)
	assert_null(got[0])


## light_texture bakes at the same resolution as sdf/color (LightField.bake_multiplier shares the
## exact bake_w/bake_h/cell_size grid) -- an empty doc.lights is a free no-op, so this only checks
## dimensions; the next test checks a real light actually shows up in the pixels.
func test_crisp_edges_on_emits_light_texture_at_same_resolution_as_sdf_and_color() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, light: ImageTexture) -> void: got.append(light))
	await renderer._render(doc, TextureLibrary.new(), 1, true)
	assert_size(got, 1)
	var light_tex: ImageTexture = got[0]
	assert_not_null(light_tex)
	var expected := 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE
	assert_eq(light_tex.get_width(), expected)
	assert_eq(light_tex.get_height(), expected)


func test_crisp_edges_on_light_texture_reflects_doc_lights() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	var lid := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(lid)
	l.position = Vector2(1, 1)  # near the RED triangle's own interior
	l.inner_radius = 0.0
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 0.0
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, light: ImageTexture) -> void: got.append(light))
	await renderer._render(doc, TextureLibrary.new(), 1, true)
	assert_size(got, 1)
	var light_tex: ImageTexture = got[0]
	# Same texel (8,2) the sdf/color test above already establishes samples comfortably inside the
	# face -- close to the light (1,1) at this huge outer_radius, so it should read brighter than
	# neutral (1.0).
	assert_gt(light_tex.get_image().get_pixel(8, 2).r, 1.0)


func test_crisp_edges_bake_resolution_caps_for_a_large_canvas() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := _square_doc()
	doc.tile_period = 64  # * SDF_BAKE_SUPERSAMPLE(8) = 512, past SDF_BAKE_MAX_CELLS(256)
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append(sdf))
	await renderer._render(doc, TextureLibrary.new(), 1, true)
	assert_size(got, 1)
	var sdf_tex: ImageTexture = got[0]
	assert_eq(sdf_tex.get_width(), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)
	assert_eq(sdf_tex.get_height(), GamePreviewRenderer.SDF_BAKE_MAX_CELLS)


## A freeform (tile_period == 0) doc's native frame is its computed geometry bbox, not a stored
## field — a non-square triangle bbox produces a non-square native frame.
func test_freeform_doc_renders_at_bbox_frame_size() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := AssetDocument.new()  # tile_period defaults to 0 (freeform)
	doc.px_per_cell = 10
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(6, 0))
	var v3 := doc.vertices.add(Vector2i(6, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var got: Array = []
	renderer.rendered.connect(func(s: int, t: ImageTexture, _sdf: ImageTexture, _c: ImageTexture, _l: ImageTexture) -> void: got.append([s, t]))
	await renderer._render(doc, TextureLibrary.new())
	assert_size(got, 1)
	var tex: ImageTexture = got[0][1]
	# bbox = [0,0]-[6,2] padded by ExportBounds.SLACK_CELLS(1) -> [-1,-1]-[7,3], an 8x4-cell frame
	assert_eq(tex.get_width(), 8)
	assert_eq(tex.get_height(), 4)


## Same freeform doc's crisp-edges bake: bbox is 8x4 cells (non-square), so bake_w/bake_h differ,
## sharing one cell_size derived from the longer (8-cell) side.
func test_crisp_edges_on_freeform_non_square_bbox_bakes_independent_wh() -> void:
	var renderer: GamePreviewRenderer = _mount(GamePreviewRenderer.new())
	var doc := AssetDocument.new()
	doc.px_per_cell = 10
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(6, 0))
	var v3 := doc.vertices.add(Vector2i(6, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var got: Array = []
	renderer.rendered.connect(func(_s: int, _t: ImageTexture, sdf: ImageTexture, c: ImageTexture, _l: ImageTexture) -> void: got.append([sdf, c]))
	await renderer._render(doc, TextureLibrary.new(), 1, true)
	assert_size(got, 1)
	var sdf_tex: ImageTexture = got[0][0]
	var color_tex: ImageTexture = got[0][1]
	assert_eq(sdf_tex.get_width(), 64)
	assert_eq(sdf_tex.get_height(), 32)
	assert_eq(color_tex.get_width(), 64)
	assert_eq(color_tex.get_height(), 32)
