class_name GroupStore
extends RefCounted
## Table of Layers-panel Groups (see GroupData). Pure CRUD, mirrors LayerStore's shape minus the
## z-order array -- a group's position among its layer's other shape rows is derived positionally
## from its members' own z-order (TopologyOps.layer_shapes), not stored here.

var _groups: Dictionary[int, GroupData] = {}
var _next_id: int = 0


func add(name: String, layer_id: int) -> int:
	var id := _next_id
	_next_id += 1
	var display := name if not name.is_empty() else "Group %d" % (id + 1)
	_groups[id] = GroupData.new(id, display, layer_id)
	return id


func remove(id: int) -> void:
	_groups.erase(id)


func get_group(id: int) -> GroupData:
	if _groups.has(id):
		return _groups[id]
	return null


func has(id: int) -> bool:
	return _groups.has(id)


func rename(id: int, new_name: String) -> void:
	var g := get_group(id)
	if g != null:
		g.name = new_name


func set_locked(id: int, v: bool) -> void:
	var g := get_group(id)
	if g != null:
		g.locked = v


func is_locked(id: int) -> bool:
	var g := get_group(id)
	return g != null and g.locked


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _groups:
		out.append(int(id))
	return out


func clear() -> void:
	_groups.clear()
	_next_id = 0


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _groups:
		items[str(id)] = _groups[id].to_json()
	return {"next_id": _next_id, "items": items}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 0))
	var items: Dictionary = d.get("items", {})
	for key in items:
		_groups[int(key)] = GroupData.from_json(items[key])
