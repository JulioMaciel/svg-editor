class_name MosaicLibrary
extends RefCounted
## Collection of MosaicAssets, keyed by stable int id — mirrors TextureLibrary/BorderStyleLibrary.
## Game-wide, not per-document — see MosaicLibraryIO for its standalone JSON file. An empty library
## always seeds one default chunk so there's always something to open/paint.

var _assets: Dictionary[int, MosaicAsset] = {}
var _next_id: int = 1


func add(name: String, width: int = 8, height: int = 8) -> int:
	var id := _next_id
	_next_id += 1
	_assets[id] = MosaicAsset.new(id, name, MosaicGrid.new(width, height))
	return id


func remove(id: int) -> void:
	_assets.erase(id)


func get_asset(id: int) -> MosaicAsset:
	return _assets.get(id)


func assets() -> Array[MosaicAsset]:
	var out: Array[MosaicAsset] = []
	for id in _assets:
		out.append(_assets[id])
	return out


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _assets:
		out.append(int(id))
	return out


func has(id: int) -> bool:
	return _assets.has(id)


func size() -> int:
	return _assets.size()


## Adds one default chunk ("Mosaic 1") if the library has none yet — mirrors
## BorderStyleLibrary.seed_default_if_empty.
func seed_default_if_empty() -> int:
	if not _assets.is_empty():
		return ids()[0]
	return add("Mosaic 1")


func to_json() -> Dictionary:
	var items: Array = []
	for id in _assets:
		items.append(_assets[id].to_json())
	return {"version": 1, "next_id": _next_id, "assets": items}


func from_json(d: Dictionary) -> void:
	_assets.clear()
	_next_id = int(d.get("next_id", 1))
	var items: Array = d.get("assets", [])
	for item in items:
		var a := MosaicAsset.from_json(item)
		_assets[a.id] = a
