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
	return AtomicFile.write_text(path, text, true)  # the library is the one file that must never be left truncated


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


## Boot load that never costs the user the library. `open` returns null only for a file that EXISTS but will not parse or
## read; that file is copied aside to `<path>.corrupt-<stamp>`, the last good `<path>.bak` is tried next, and only then an
## empty store. Result: {"store": AssetStore, "note": String (empty = a clean load), "locked": bool}. `locked` means the bad
## file could not even be copied aside (a held lock) -- the caller must not write over it.
static func open_recovering(path: String) -> Dictionary:
	var store := open(path)
	if store != null:
		return {"store": store, "note": "", "locked": false}
	var aside := "%s.corrupt-%s" % [path, Time.get_datetime_string_from_system().replace(":", "-")]
	var kept := DirAccess.copy_absolute(path, aside) == OK
	var bak := path + AtomicFile.BACKUP_SUFFIX
	var recovered: AssetStore = open(bak) if FileAccess.file_exists(bak) else null
	if recovered != null:
		return {"store": recovered, "note": "Library file was unreadable -- restored the previous save (%s kept)" % aside.get_file(), "locked": false}
	if kept:
		return {"store": AssetStore.new(), "note": "Library file was unreadable -- starting empty; the original is kept as %s" % aside.get_file(), "locked": false}
	return {"store": AssetStore.new(), "note": "Library file is unreadable and locked -- edits will NOT be saved until it is released", "locked": true}
