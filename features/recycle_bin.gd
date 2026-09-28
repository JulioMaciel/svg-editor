class_name RecycleBin
extends RefCounted
## Deleted assets, kept until the user purges them (see .claude/docs/RECYCLE_BIN.md). Each entry is
## the asset's raw AssetDocument.to_json() dict exactly as the AssetStore held it, the key it was
## stored under, and when it was deleted (unix seconds, UTC). Owned by AssetStore and persisted with
## it (AssetStoreIO's "recycle_bin" section), so every tool that opens and saves the store keeps the
## bin. Nothing here ever expires -- an entry only leaves through `take` (restore) or `remove`
## (purge). Pure logic, no Settings/disk access.

var _items: Dictionary[int, Dictionary] = {}
var _next_id: int = 1


## Stores `doc` (a raw AssetDocument.to_json() dict, deleted from `key`) and returns its new id. Ids
## are never reused, even after the entry is removed.
func add(key: String, doc: Dictionary, deleted_at: int) -> int:
	var id := _next_id
	_next_id += 1
	_items[id] = {"key": key, "deleted_at": deleted_at, "doc": doc}
	return id


func has(id: int) -> bool:
	return _items.has(id)


## `{"key", "deleted_at", "doc"}` for `id`, or an empty dict for an unknown id. The dict is the
## stored one, not a copy -- read it, never write to it.
func entry(id: int) -> Dictionary:
	return _items.get(id, {})


## Removes `id` and hands its entry back (empty dict for an unknown id) -- the restore half.
func take(id: int) -> Dictionary:
	if not _items.has(id):
		return {}
	var e: Dictionary = _items[id]
	_items.erase(id)
	return e


## Permanently drops `id`. False for an unknown id.
func remove(id: int) -> bool:
	return _items.erase(id)


func size() -> int:
	return _items.size()


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _items:
		out.append(id)
	return out


## Every entry as `{"id", "key", "deleted_at"}`, most recently deleted first. A tie (a folder's assets
## all share one deletion time) puts the later id first.
func list_recent() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _items:
		var e: Dictionary = _items[id]
		out.append({"id": id, "key": String(e["key"]), "deleted_at": int(e["deleted_at"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["deleted_at"]) != int(b["deleted_at"]):
			return int(a["deleted_at"]) > int(b["deleted_at"])
		return int(a["id"]) > int(b["id"]))
	return out


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _items:
		items[str(id)] = (_items[id] as Dictionary).duplicate(true)
	return {"next_id": _next_id, "items": items}


func from_json(d: Dictionary) -> void:
	_items.clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key: Variant in items:
		var e: Dictionary = items[key]
		_items[int(key)] = {
			"key": String(e.get("key", "")),
			"deleted_at": int(e.get("deleted_at", 0)),
			"doc": e.get("doc", {}) as Dictionary,
		}
		_next_id = maxi(_next_id, int(key) + 1)
