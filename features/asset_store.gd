class_name AssetStore
extends RefCounted
## In-memory table of every asset in the single-file store (see AssetStoreIO for load/save),
## replacing one-.svgart-file-per-asset (see CLAUDE.md "Single-file asset store"). Keyed by a
## virtual "/"-separated path with no extension (e.g. "props/chair") — no folder is ever its own
## entry; a folder is purely the set of "/" prefixes shared by the keys underneath it, derived on
## the fly by list_tree. Each entry is a raw AssetDocument.to_json() dict; only the currently-open
## asset is ever materialized into a live AssetDocument. Pure logic, no Settings/disk access.

var _entries: Dictionary[String, Dictionary] = {}
## Deleted assets awaiting restore or purge (see `trash`/`restore`). Held here, not beside the store,
## so AssetStoreIO persists it with the assets and no tool that opens + saves the store can drop it.
var bin := RecycleBin.new()


func has(key: String) -> bool:
	return _entries.has(key)


## True if `key` is a folder — i.e. some other key begins with "key/". A key can never be both a
## stored asset and a folder at once (rename/has_folder both guard against creating that ambiguity).
func has_folder(key: String) -> bool:
	var prefix := key + "/"
	for k in _entries:
		if (k as String).begins_with(prefix):
			return true
	return false


## Builds a live AssetDocument from a stored entry. Returns null if `key` isn't known.
func materialize(key: String) -> AssetDocument:
	if not _entries.has(key):
		return null
	var doc := AssetDocument.new()
	doc.from_json(_entries[key])
	return doc


## Writes `doc`'s current state back into the store under `key` (creates or overwrites).
func serialize(key: String, doc: AssetDocument) -> void:
	_entries[key] = doc.to_json()


## Content fingerprint for `key`'s stored entry — `_entries[key]` IS the raw `AssetDocument.to_json()`
## dict already, so this needs no `materialize()`/`AssetDocument` construction at all, just the same
## `hash(JSON.stringify(...))` idiom TextureBaker._graph_hash/GradientBaker already use for their own
## bake caches. `0` for an unknown key — a sentinel never hit by a real caller, since every caller
## sources `key` from `all_keys()`. Plain 32-bit `hash()` (not a stronger hash) is a deliberate choice
## matching that precedent exactly; collision odds at any realistic library size are negligible, but
## unlike the in-memory-only precedents above, this one is meant to be PERSISTED (in atlas_manifest
## .json, see AtlasExportCoordinator's whole-asset export cache) and compared across app runs.
func content_hash(key: String) -> int:
	if not _entries.has(key):
		return 0
	return hash(JSON.stringify(_entries[key]))


## `key`'s document name as `materialize(key).name` would read it -- a raw dict peek.
func name_of(key: String) -> String:
	if not _entries.has(key):
		return ""
	return String((_entries[key] as Dictionary).get("name", "untitled"))


## Every hand-painted-texture recipe id `key`'s faces link (`FaceData.pattern_recipe`), sorted,
## from the raw stored dict -- no materialize. A recipe lives in the TextureLibrary, outside the entry
## `content_hash` fingerprints, so AtlasExportCoordinator folds these into its cache key.
func pattern_recipe_ids(key: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not _entries.has(key):
		return out
	var faces: Dictionary = (_entries[key] as Dictionary).get("faces", {})
	var items: Dictionary = faces.get("items", {})
	for fd: Variant in items.values():
		var rid := int((fd as Dictionary).get("pattern_recipe", -1))
		if rid != -1 and not out.has(rid):
			out.append(rid)
	out.sort()
	return out


func all_keys() -> Array[String]:
	var out: Array[String] = []
	for k in _entries:
		out.append(k as String)
	return out


func size() -> int:
	return _entries.size()


## A flat, display-ordered list of the visible rows under the virtual root, scoped to files whose
## stored render_category == category_filter ("" means uncategorized, not "unfiltered"). Each entry:
## { path, name, is_dir, depth, has_children } plus a file row's raw render_category/creature_facing/kind
## peeks (see `_walk`).
## Folders sort before files at each level, both alphabetically. A folder's children only appear
## when expanded.get(path, false) is true. Backs the Assets panel's
## per-category sections (see FileSystemPanel). A folder only appears if it still has >=1 matching
## descendant after filtering -- pruning falls out of _walk deriving dirs purely from the filtered
## key pool, no separate prune pass needed.
func list_tree_for_category(category_filter: String, expanded: Dictionary) -> Array[Dictionary]:
	var keys: Array[String] = []
	for k in _entries:
		if String((_entries[k] as Dictionary).get("render_category", "")) == category_filter:
			keys.append(k as String)
	var result: Array[Dictionary] = []
	_walk("", keys, expanded, -1, result)
	return result


## `key`'s stored render_category ("" for uncategorized or an unknown key) -- a raw dict peek, same
## idiom as list_tree_for_category. Tells the Assets panel which section to expand for a reveal.
func render_category_of(key: String) -> String:
	if not _entries.has(key):
		return ""
	return String((_entries[key] as Dictionary).get("render_category", ""))


## category -> asset count (files only; a "" key covers uncategorized). Backs the Assets panel's
## section header counts.
func category_counts() -> Dictionary:
	var counts: Dictionary = {}
	for k in _entries:
		var cat := String((_entries[k] as Dictionary).get("render_category", ""))
		counts[cat] = int(counts.get(cat, 0)) + 1
	return counts


func _walk(prefix: String, keys: Array[String], expanded: Dictionary, depth: int, result: Array[Dictionary]) -> void:
	var dirs: Array[String] = []
	var files: Array[String] = []
	var seen_dirs: Dictionary = {}
	for key in keys:
		if not key.begins_with(prefix):
			continue
		var rest: String = key.substr(prefix.length())
		var slash := rest.find("/")
		if slash == -1:
			files.append(rest)
		else:
			var dir_name := rest.substr(0, slash)
			if not seen_dirs.has(dir_name):
				seen_dirs[dir_name] = true
				dirs.append(dir_name)
	dirs.sort()
	files.sort()
	var row_depth := depth + 1
	for d in dirs:
		var full := prefix + d
		result.append({
			"path": full,
			"name": d,
			"is_dir": true,
			"depth": row_depth,
			"has_children": true,  # a derived folder always has at least one key under it
			"render_category": "",  # a folder is never itself a tagged asset
		})
		if expanded.get(full, false):
			_walk(full + "/", keys, expanded, row_depth, result)
	for f in files:
		var full_key := prefix + f
		result.append({
			"path": full_key,
			"name": f,
			"is_dir": false,
			"depth": row_depth,
			"has_children": false,
			# Raw dict peek -- _entries[key] IS AssetDocument.to_json()'s output already, same idiom
			# content_hash() uses, so no materialize()/AssetDocument construction needed per row.
			"render_category": String((_entries[full_key] as Dictionary).get("render_category", "")),
			"creature_facing": String((_entries[full_key] as Dictionary).get("creature_facing", "")),
			# AssetDocument.to_json is sparse and writes "kind" ONLY for a non-grid document, so the
			# "" default is what identifies every grid asset -- see AssetDocument.kind's own comment.
			"kind": String((_entries[full_key] as Dictionary).get("kind", "")),
		})


## Renames an asset (basename only, same parent) or, if `old_path` isn't a known key, every asset
## under that folder prefix. Returns the new key/prefix on success, or "" on failure (name conflict
## — checked for every affected key before any of them are actually renamed, so a collision never
## leaves a partial rename behind).
func rename(old_path: String, new_name: String) -> String:
	if _entries.has(old_path):
		var new_key := _join(old_path.get_base_dir(), new_name)
		if old_path == new_key:
			return old_path
		if _entries.has(new_key) or has_folder(new_key):
			return ""
		_entries[new_key] = _entries[old_path]
		_entries.erase(old_path)
		return new_key

	var prefix := old_path + "/"
	var to_move: Array[String] = []
	for k in _entries:
		if (k as String).begins_with(prefix):
			to_move.append(k)
	if to_move.is_empty():
		return ""  # not a known asset or folder

	var new_prefix := _join(old_path.get_base_dir(), new_name) + "/"
	if new_prefix == prefix:
		return old_path
	var new_folder_key := new_prefix.substr(0, new_prefix.length() - 1)
	if _entries.has(new_folder_key):
		return ""  # target folder name collides with an existing plain asset

	var renamed: Dictionary[String, String] = {}
	for k in to_move:
		var moved := new_prefix + k.substr(prefix.length())
		if _entries.has(moved):
			return ""  # a target key already exists — bail before mutating anything
		renamed[k] = moved
	for k in to_move:
		_entries[renamed[k]] = _entries[k]
		_entries.erase(k)
	return new_prefix.substr(0, new_prefix.length() - 1)


## Permanently deletes one asset, or (if `key` isn't a known asset) every asset under that folder
## prefix. Returns true if anything was actually removed. The editor's own delete goes through `trash`;
## this is for tools (asset_gen's draft rejection).
func delete(key: String) -> bool:
	if _entries.has(key):
		_entries.erase(key)
		return true
	var prefix := key + "/"
	var matched := false
	for k in _entries.keys():
		if (k as String).begins_with(prefix):
			_entries.erase(k)
			matched = true
	return matched


## Moves one asset, or (if `key` isn't a known asset) every asset under that folder prefix, into the
## Recycle Bin, all stamped `now` (unix seconds) -- a folder's as one batch (RecycleBin.add_batch). A
## blank asset (AssetDocument.is_blank) is deleted outright instead. Returns `{"binned": Array[int]
## (bin ids), "dropped": int (blanks)}` -- both empty when nothing matched.
func trash(key: String, now: int) -> Dictionary:
	var binned: Array[int] = []
	var dropped := 0
	if _entries.has(key):
		if materialize(key).is_blank():
			dropped = 1
		else:
			binned.append(bin.add(key, _entries[key], now))
		_entries.erase(key)
		return {"binned": binned, "dropped": dropped}
	var prefix := key + "/"
	var keys: Array[String] = []
	for k in _entries:
		if (k as String).begins_with(prefix):
			keys.append(k as String)
	keys.sort()
	var items: Array[Dictionary] = []
	for k in keys:
		if materialize(k).is_blank():
			dropped += 1
		else:
			items.append({"key": k, "doc": _entries[k]})
		_entries.erase(k)
	binned = bin.add_batch(key, items, now)
	return {"binned": binned, "dropped": dropped}


## Puts Recycle Bin entry `id` back into the store under `free_key` of its old key, and returns that
## key ("" for an unknown id). A key that had to change also renames the stored document to match.
func restore(id: int) -> String:
	if not bin.has(id):
		return ""
	var e := bin.take(id)
	var old_key := String(e["key"])
	var key := free_key(old_key)
	var doc: Dictionary = e["doc"]
	if key != old_key:
		doc["name"] = key.get_file()
	_entries[key] = doc
	return key


## `wanted` itself when nothing holds it (no asset, no folder, no ancestor stored as an asset -- a
## key is never both), else its first free "_restored" sibling ("_restored2", ...). Under an ancestor
## that has since become an asset, the basename moves to the root instead.
func free_key(wanted: String) -> String:
	var dir := wanted.get_base_dir()
	if _has_asset_ancestor(dir):
		dir = ""
	var base_name := wanted.get_file()
	var key := _join(dir, base_name)
	var n := 1
	while _entries.has(key) or has_folder(key):
		key = _suffixed_key(dir, base_name, "_restored", n)
		n += 1
	return key


## Whether `dir` or any folder above it is itself a stored asset.
func _has_asset_ancestor(dir: String) -> bool:
	var parts := dir.split("/", false)
	var prefix := ""
	for p in parts:
		prefix = _join(prefix, p)
		if _entries.has(prefix):
			return true
	return false


## The asset to land on once `anchor` (an asset or folder key, no longer stored) is gone: the first
## key sorting after it, else the last one before it -- among `category`'s assets while that section
## has any left, else among all. "" for an empty store.
func neighbor_key(anchor: String, category: String) -> String:
	var pool: Array[String] = []
	for k in _entries:
		if String((_entries[k] as Dictionary).get("render_category", "")) == category:
			pool.append(k as String)
	if pool.is_empty():
		pool = all_keys()
	if pool.is_empty():
		return ""
	pool.sort()
	for k in pool:
		if k > anchor:
			return k
	return pool[pool.size() - 1]


## Duplicates a single stored asset as a new sibling entry ("name_copy", "name_copy2", ... on
## collision). Folders aren't duplicable this way — returns "" if `key` isn't a plain asset entry.
func duplicate(key: String) -> String:
	var new_key := unique_sibling_key(key, "_copy")
	if new_key.is_empty():
		return ""
	_entries[new_key] = (_entries[key] as Dictionary).duplicate(true)
	return new_key


## A free sibling key for `key` carrying `suffix` ("name_copy", "name_grid", ...), disambiguated
## with a trailing number on collision ("name_grid2", ...) — nothing is inserted, the caller writes
## the entry itself. "" if `key` isn't a plain asset entry, matching `duplicate`'s own contract.
## Shared by `duplicate` and the shell's SVG->grid conversion so both spell a derived name the same
## way.
func unique_sibling_key(key: String, suffix: String) -> String:
	if not _entries.has(key):
		return ""
	var dir := key.get_base_dir()
	var base_name := key.get_file()
	var n := 1
	while _entries.has(_suffixed_key(dir, base_name, suffix, n)) or has_folder(_suffixed_key(dir, base_name, suffix, n)):
		n += 1
	return _suffixed_key(dir, base_name, suffix, n)


## `key`'s FIRST `suffix` sibling -- "<key><suffix>", the name `unique_sibling_key` hands out before
## any collision -- whether or not it exists. What "Update Grid Asset" replaces (Copy as Grid Asset's
## own "<key>_grid").
func first_sibling_key(key: String, suffix: String) -> String:
	return _suffixed_key(key.get_base_dir(), key.get_file(), suffix, 1)


static func _suffixed_key(dir: String, base_name: String, suffix: String, n: int) -> String:
	var tail := suffix if n == 1 else "%s%d" % [suffix, n]
	return _join(dir, base_name + tail)


static func _join(parent: String, name: String) -> String:
	return name if parent.is_empty() else parent + "/" + name


func to_json() -> Dictionary:
	return _entries.duplicate(true)


func from_json(d: Dictionary) -> void:
	_entries.clear()
	for k in d:
		_entries[k as String] = d[k] as Dictionary
