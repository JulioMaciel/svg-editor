extends "res://tests/framework/temp_dir_test_case.gd"
## MosaicExport: writes mosaic.gdshader + per-chunk control-texture PNGs + mosaic_registry.json,
## creating missing dirs. Mirrors texture_export_test.gd.


func test_writes_shader_pngs_and_registry_creating_dirs() -> void:
	var mosaic_lib := MosaicLibrary.new()
	var id := mosaic_lib.add("Rubble Wall", 2, 2)
	mosaic_lib.get_asset(id).grid.set_cell(0, 0, MosaicCell.new(MosaicCell.Shape.SQUARE, 0.5, 0.5))
	var texture_lib := TextureLibrary.new()
	var dir := ROOT + "/sub/dir"

	assert_eq(MosaicExport.write(mosaic_lib, texture_lib, dir), OK)

	var shader_path := dir.path_join(MosaicExport.SHADER_FILENAME)
	var registry_path := dir.path_join(MosaicExport.REGISTRY_FILENAME)
	assert_true(FileAccess.file_exists(shader_path))
	assert_true(FileAccess.file_exists(registry_path))

	var shader_f := FileAccess.open(shader_path, FileAccess.READ)
	var shader_text := shader_f.get_as_text()
	shader_f.close()
	assert_contains(shader_text, "shader_type canvas_item;")

	var registry_f := FileAccess.open(registry_path, FileAccess.READ)
	var registry_text := registry_f.get_as_text()
	registry_f.close()
	var parsed: Variant = JSON.parse_string(registry_text)
	assert_eq(typeof(parsed), TYPE_DICTIONARY)
	var d: Dictionary = parsed
	var assets: Array = d.get("assets", [])
	assert_eq(assets.size(), 1)
	var entry: Dictionary = assets[0]
	assert_eq(String(entry["name"]), "Rubble Wall")
	assert_eq(int(entry["width"]), 2)
	assert_eq(int(entry["height"]), 2)
	assert_true(FileAccess.file_exists(dir.path_join(String(entry["shape_texture"]))))
	assert_true(FileAccess.file_exists(dir.path_join(String(entry["color_texture"]))))
	assert_true(d.has("encoding"))


func test_shape_texture_pixel_matches_cell_encoding() -> void:
	var mosaic_lib := MosaicLibrary.new()
	var id := mosaic_lib.add("Test", 1, 1)
	var cell := MosaicCell.new(MosaicCell.Shape.CIRCLE, 0.5, 0.5, 0.0)
	mosaic_lib.get_asset(id).grid.set_cell(0, 0, cell)
	var dir := ROOT + "/pixels"
	MosaicExport.write(mosaic_lib, TextureLibrary.new(), dir)
	var entry: Dictionary = JSON.parse_string(FileAccess.open(dir.path_join(MosaicExport.REGISTRY_FILENAME), FileAccess.READ).get_as_text())["assets"][0]
	var img := Image.load_from_file(dir.path_join(String(entry["shape_texture"])))
	assert_eq(img.get_pixel(0, 0), cell.encode_shape_texel())
