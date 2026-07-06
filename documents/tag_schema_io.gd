class_name TagSchemaIO
extends RefCounted
## Save/load the tag schema's own JSON file — game-wide, not per-document, so it lives at one
## Settings-configured path rather than inside any .svgart file. Pure file IO, mirrors
## BorderStyleLibraryIO/TextureLibraryIO.

static func save(schema: TagSchema, path: String) -> Error:
	var dir := path.get_base_dir()
	if not dir.is_empty() and not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK:
			return err
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(schema.to_json(), "\t"))
	f.close()
	return OK


## Loads the schema at `path`. Returns an empty (but usable) TagSchema if the file is missing or
## fails to parse — there is always a valid schema to assign tags from.
static func open(path: String) -> TagSchema:
	var schema := TagSchema.new()
	if not FileAccess.file_exists(path):
		return schema
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return schema
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return schema
	schema.from_json(parsed)
	return schema
