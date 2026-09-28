class_name AssetStoreIO
extends RefCounted
## Save/load the single-file asset store (pretty-printed JSON): one physical file holding every
## asset as {key: AssetDocument.to_json()}, key = a "/"-separated virtual path with no extension,
## plus the store's Recycle Bin under "recycle_bin" (RecycleBin.to_json; absent = an empty bin).
## DocumentIO (a single .svgart file) only backs the "save a copy" export and file import, never the
## store's own IO. Pure file IO, mirrors DocumentIO's save/open shape.

const FORMAT_VERSION := 1
const EXTENSION := "svgartdb"


static func save(store: AssetStore, path: String) -> Error:
	var d := {"format_version": FORMAT_VERSION, "assets": store.to_json(), "recycle_bin": store.bin.to_json()}
	var text := JSON.stringify(d, "\t")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


## Loads the store from `path`. A missing file is a valid empty store (first run, before anything
## has ever been saved) — returns null only on a genuine parse error, same null-on-error shape as
## DocumentIO.open.
static func open(path: String) -> AssetStore:
	if not FileAccess.file_exists(path):
		return AssetStore.new()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = parsed
	var store := AssetStore.new()
	store.from_json(d.get("assets", {}))
	store.bin.from_json(d.get("recycle_bin", {}))
	return store
