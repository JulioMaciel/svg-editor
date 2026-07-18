extends "res://tests/framework/temp_dir_test_case.gd"
## CrispEdgeExport: shared shader + per-canvas SDF/color control-texture pair + registry, all pure
## disk I/O (no GPU/shader pass involved in writing these — the live reconstruction shader only runs
## when the game/preview actually draws with it) so fully headless-testable, unlike the shader's own
## on-screen appearance (see game_preview_renderer_test.gd's own header comment).


func _square_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.canvas_cells = 4
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	return doc


func test_writes_shared_shader_file_matching_the_canonical_glsl() -> void:
	var dir := ROOT + "/shader"
	CrispEdgeExport.write_all(_square_doc(), dir)
	var path := dir.path_join(CrispEdgeExport.SHADER_FILENAME)
	assert_true(FileAccess.file_exists(path))
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	assert_eq(text, GamePreviewRenderer.CRISP_EDGE_SHADER_SRC)


func test_writes_registry_with_expected_top_level_shape() -> void:
	var dir := ROOT + "/registry"
	var doc := _square_doc()
	doc.canvases[0].name = "front"
	CrispEdgeExport.write_all(doc, dir)
	var f := FileAccess.open(dir.path_join(CrispEdgeExport.REGISTRY_FILENAME), FileAccess.READ)
	var parsed: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	assert_eq(int(parsed["version"]), 1)
	assert_eq(String(parsed["shader"]), CrispEdgeExport.SHADER_FILENAME)
	assert_eq(float(parsed["spread_cells"]), GamePreviewRenderer.SDF_SPREAD_CELLS)
	var canvases: Dictionary = parsed["canvases"]
	assert_true(canvases.has("front"))
	var entry: Dictionary = canvases["front"]
	assert_eq(String(entry["sdf"]), "front_sdf.png")
	assert_eq(String(entry["color"]), "front_color.png")
	assert_eq(int(entry["canvas_cells"]), 4)
	assert_eq(int(entry["bake_cells"]), GamePreviewRenderer.sdf_bake_dims(4)["bake_cells"])


func test_writes_sdf_and_color_pngs_at_bake_resolution() -> void:
	var dir := ROOT + "/pngs"
	var doc := _square_doc()
	doc.canvases[0].name = "front"
	CrispEdgeExport.write_all(doc, dir)
	var expected: int = GamePreviewRenderer.sdf_bake_dims(4)["bake_cells"]
	var sdf_img := Image.load_from_file(dir.path_join("front_sdf.png"))
	var color_img := Image.load_from_file(dir.path_join("front_color.png"))
	assert_eq(sdf_img.get_width(), expected)
	assert_eq(sdf_img.get_height(), expected)
	assert_eq(color_img.get_width(), expected)
	assert_eq(color_img.get_height(), expected)


func test_color_png_reads_the_faces_own_color_not_a_blend() -> void:
	var dir := ROOT + "/color_pixel"
	var doc := _square_doc()
	doc.canvases[0].name = "front"
	CrispEdgeExport.write_all(doc, dir)
	var color_img := Image.load_from_file(dir.path_join("front_color.png"))
	# Same pixel game_preview_renderer_test.gd's equivalent test uses: texel (8,2) at cell_size
	# 4/32=0.125 samples world (1.0625, 0.3125) -- comfortably inside the RED triangle
	# (0,0)-(2,0)-(2,2) (y < x, away from every edge).
	assert_eq(color_img.get_pixel(8, 2), Color(1, 0, 0, 1))


func test_multi_canvas_doc_writes_one_registry_entry_per_canvas() -> void:
	var dir := ROOT + "/multi"
	var doc := _square_doc()
	doc.canvases[0].name = "front"
	doc.add_canvas("back")
	var results := CrispEdgeExport.write_all(doc, dir)
	assert_true(results.has("front_sdf.png"))
	assert_true(results.has("back_sdf.png"))
	var f := FileAccess.open(dir.path_join(CrispEdgeExport.REGISTRY_FILENAME), FileAccess.READ)
	var parsed: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var canvases: Dictionary = parsed["canvases"]
	assert_eq(canvases.size(), 2)
	assert_true(canvases.has("front"))
	assert_true(canvases.has("back"))


func test_every_written_artifact_reports_ok() -> void:
	var dir := ROOT + "/ok"
	var results := CrispEdgeExport.write_all(_square_doc(), dir)
	assert_size(results.keys().filter(func(k: String) -> bool: return results[k] != OK), 0)
