class_name RecycleBin
extends RefCounted
## Deleted assets, kept until the user purges them (see .claude/docs/RECYCLE_BIN.md). Each entry is
## the asset's raw AssetDocument.to_json() dict exactly as the AssetStore held it, the key it was
## stored under, and when it was deleted (unix seconds, UTC); a folder delete's entries also carry
## the `folder` and a shared `batch` id (see add_batch/list_grouped). Owned by AssetStore and persisted with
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


## Stores one folder delete's assets (`items`: `{"key", "doc"}` each) as a batch: every entry also
## records the deleted `folder` and its `batch` (the batch's first id), so `list_grouped` can show
## and restore them as one unit. Returns the new ids in `items` order.
func add_batch(folder: String, items: Array[Dictionary], deleted_at: int) -> Array[int]:
	var ids: Array[int] = []
	for it in items:
		var id := add(String(it["key"]), it["doc"] as Dictionary, deleted_at)
		(_items[id] as Dictionary)["folder"] = folder
		(_items[id] as Dictionary)["batch"] = ids[0] if not ids.is_empty() else id
		ids.append(id)
	return ids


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


## Permanently drops every entry (the popup's two-click "Empty Bin"). Ids still never repeat.
func clear() -> void:
	_items.clear()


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


## Display units, most recently deleted first: a folder batch with 2+ entries still in the bin is one
## unit, anything else stands alone. Each unit: `{"batch": int (0 = a lone entry), "folder": String,
## "deleted_at": int, "entries": Array[Dictionary]}` -- `entries` are `list_recent`'s shape, sorted by
## key within a batch.
func list_grouped() -> Array[Dictionary]:
	var by_batch: Dictionary[int, Array] = {}
	for id in _items:
		var b := int((_items[id] as Dictionary).get("batch", 0))
		if b > 0:
			if not by_batch.has(b):
				by_batch[b] = []
			by_batch[b].append(id)
	var out: Array[Dictionary] = []
	var done: Dictionary[int, bool] = {}
	for e in list_recent():
		var item: Dictionary = _items[int(e["id"])]
		var b := int(item.get("batch", 0))
		if b > 0 and (by_batch[b] as Array).size() >= 2:
			if done.has(b):
				continue
			done[b] = true
			var entries: Array[Dictionary] = []
			for id: int in by_batch[b]:
				entries.append({"id": id, "key": String(_items[id]["key"]), "deleted_at": int(_items[id]["deleted_at"])})
			entries.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return String(x["key"]) < String(y["key"]))
			out.append({"batch": b, "folder": String(item.get("folder", "")), "deleted_at": int(e["deleted_at"]),
				"entries": entries})
		else:
			var lone: Array[Dictionary] = [e]
			out.append({"batch": 0, "folder": "", "deleted_at": int(e["deleted_at"]), "entries": lone})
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
		var item := {
			"key": String(e.get("key", "")),
			"deleted_at": int(e.get("deleted_at", 0)),
			"doc": e.get("doc", {}) as Dictionary,
		}
		if e.has("batch"):
			item["folder"] = String(e.get("folder", ""))
			item["batch"] = int(e["batch"])
		_items[int(key)] = item
		_next_id = maxi(_next_id, int(key) + 1)
