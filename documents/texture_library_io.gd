class_name TextureLibraryIO
extends RefCounted
## Save/load the texture library's own JSON file — the editor's source of truth for recipes and
## their node graphs, distinct from TextureExport's game-facing textures.gdshader +
## texture_registry.json (which are regenerated from this on export). Pure file IO, mirrors
## DocumentIO. The library is game-wide, not per-document, so it lives at one Settings-configured
## path rather than inside any .svgart file.

static func save(library: TextureLibrary, path: String) -> Error:
	var dir := path.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			return err
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(library.to_json(), "\t"))
	f.close()
	return OK


## Loads the library at `path`. Returns an empty (but usable) TextureLibrary if the file is
## missing or fails to parse — there is always a valid library to paint with.
static func open(path: String) -> TextureLibrary:
	var library := TextureLibrary.new()
	if not FileAccess.file_exists(path):
		return library
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return library
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return library
	library.from_json(parsed)
	return library
