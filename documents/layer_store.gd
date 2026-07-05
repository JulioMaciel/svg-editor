class_name LayerStore
extends RefCounted
## Ordered list of named layers. The position in `_order` IS the z-order (index 0 = bottom).
## Entities (edges/faces) reference a layer id; cascading entity removal on layer delete is the
## document's concern, not this store's.

var _layers: Dictionary[int, LayerData] = {}
var _order: Array[int] = []     # layer ids, bottom -> top
var _next_id: int = 0


func add(name: String = "") -> int:
	var id := _next_id
	_next_id += 1
	var display := name if not name.is_empty() else "Layer %d" % (id + 1)
	_layers[id] = LayerData.new(id, display)
	_order.append(id)
	return id


func remove(id: int) -> void:
	_layers.erase(id)
	_order.erase(id)


func get_layer(id: int) -> LayerData:
	if _layers.has(id):
		return _layers[id]
	return null


func has(id: int) -> bool:
	return _layers.has(id)


## Layer ids bottom -> top (a copy; mutate via reorder/add/remove).
func order() -> Array[int]:
	return _order.duplicate()


func count() -> int:
	return _order.size()


func index_of(id: int) -> int:
	return _order.find(id)


func rename(id: int, new_name: String) -> void:
	var l := get_layer(id)
	if l != null:
		l.name = new_name


func set_visible(id: int, v: bool) -> void:
	var l := get_layer(id)
	if l != null:
		l.visible = v


func is_visible(id: int) -> bool:
	var l := get_layer(id)
	return l != null and l.visible


func set_locked(id: int, v: bool) -> void:
	var l := get_layer(id)
	if l != null:
		l.locked = v


func is_locked(id: int) -> bool:
	var l := get_layer(id)
	return l != null and l.locked


func set_opacity(id: int, v: float) -> void:
	var l := get_layer(id)
	if l != null:
		l.opacity = clampf(v, 0.0, 1.0)


func get_opacity(id: int) -> float:
	var l := get_layer(id)
	return l.opacity if l != null else 1.0


func set_color_tag(id: int, c: Color) -> void:
	var l := get_layer(id)
	if l != null:
		l.color_tag = c


func get_color_tag(id: int) -> Color:
	var l := get_layer(id)
	return l.color_tag if l != null else Color(0, 0, 0, 0)


func has_color_tag(id: int) -> bool:
	return get_color_tag(id).a > 0.0


## Moves layer `id` to position `to_index` in the z-order (clamped).
func reorder(id: int, to_index: int) -> void:
	if not _order.has(id):
		return
	_order.erase(id)
	to_index = clampi(to_index, 0, _order.size())
	_order.insert(to_index, id)


func clear() -> void:
	_layers.clear()
	_order.clear()
	_next_id = 0


func to_json() -> Dictionary:
	var arr: Array = []
	for id in _order:
		arr.append(_layers[id].to_json())
	return {"next_id": _next_id, "order": arr}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 0))
	var arr: Array = d.get("order", [])
	for item in arr:
		var l := LayerData.from_json(item)
		_layers[l.id] = l
		_order.append(l.id)
