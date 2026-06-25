class_name DocumentIO
extends RefCounted
## Save/load the native `.svgart` project file (pretty-printed JSON). The project file is the
## source of truth — it preserves exact topology (shared vertices, edges, faces, named layers)
## for lossless re-edit. SVG is a separate, one-way export (see SvgExporter). Pure file IO.

const EXTENSION := "svgart"


static func save(doc: AssetDocument, path: String) -> Error:
	var text := JSON.stringify(doc.to_json(), "\t")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


## Loads a document from `path`. Returns null on a missing file or parse error (caller handles).
static func open(path: String) -> AssetDocument:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = parsed
	var doc := AssetDocument.new()
	doc.from_json(d)
	return doc
