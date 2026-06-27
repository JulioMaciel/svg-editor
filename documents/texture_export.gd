class_name TextureExport
extends RefCounted
## Writes the game-side texture contract for a TextureLibrary to `dir`: one shared
## `textures.gdshader` (ShaderCodegen.library_shader) plus `texture_registry.json` (marker colors +
## tiling, so a material's params can be inspected/tuned without recompiling the shader). Pure
## string building lives in ShaderCodegen; this is the only file-IO part — mirrors SvgWriter.

const SHADER_FILENAME := "textures.gdshader"
const REGISTRY_FILENAME := "texture_registry.json"


static func write(library: TextureLibrary, dir: String) -> Error:
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			return err
	var shader_err := _write_text(dir.path_join(SHADER_FILENAME), ShaderCodegen.library_shader(library))
	if shader_err != OK:
		return shader_err
	return _write_text(dir.path_join(REGISTRY_FILENAME), JSON.stringify(_registry_json(library), "\t"))


static func _registry_json(library: TextureLibrary) -> Dictionary:
	var recipes: Array = []
	for r in library.recipes():
		recipes.append({
			"id": r.id,
			"name": r.name,
			"marker_color": r.marker_color.to_html(true),
			"tiling": r.tiling,
		})
	return {"version": 1, "epsilon": ShaderCodegen.EPSILON, "recipes": recipes}


static func _write_text(path: String, text: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK
