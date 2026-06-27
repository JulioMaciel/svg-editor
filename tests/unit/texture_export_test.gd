extends "res://tests/framework/temp_dir_test_case.gd"
## TextureExport: writes textures.gdshader + texture_registry.json, creating missing dirs.


func test_writes_shader_and_registry_creating_dirs() -> void:
	var lib := TextureLibrary.new()
	lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	var dir := ROOT + "/sub/dir"
	assert_eq(TextureExport.write(lib, dir), OK)
	var shader_path := dir.path_join(TextureExport.SHADER_FILENAME)
	var registry_path := dir.path_join(TextureExport.REGISTRY_FILENAME)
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
	var recipes: Array = d.get("recipes", [])
	assert_eq(recipes.size(), 1)
	assert_eq(String(recipes[0]["name"]), "Grass")
