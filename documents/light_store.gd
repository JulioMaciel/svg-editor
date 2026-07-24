class_name LightStore
extends RefCounted
## Document-level list of Sun/Point lights (see CLAUDE.md "Lighting"). `_order` is just a stable
## insertion/UI order — unlike LayerStore's z-order, it has no bake meaning: LightField blends
## every enabled light additively, order-independent.

var _lights: Dictionary[int, LightData] = {}
var _order: Array[int] = []
var _next_id: int = 0


func add(kind: int, name: String = "") -> int:
	var id := _next_id
	_next_id += 1
	var display := name
	if display.is_empty():
		display = ("Sun %d" if kind == LightData.Kind.SUN else "Point Light %d") % (id + 1)
	_lights[id] = LightData.new(id, display, kind)
	_order.append(id)
	return id


func remove(id: int) -> void:
	_lights.erase(id)
	_order.erase(id)


func get_light(id: int) -> LightData:
	if _lights.has(id):
		return _lights[id]
	return null


func has(id: int) -> bool:
	return _lights.has(id)


func rename(id: int, new_name: String) -> void:
	var l := get_light(id)
	if l != null:
		l.name = new_name


## Light ids in insertion/UI order (a copy; mutate via add/remove).
func order() -> Array[int]:
	return _order.duplicate()


## Every light, full objects, in the same order as `order()` — bake code always wants the whole
## objects, not a second id->object lookup loop per texel.
func list() -> Array[LightData]:
	var out: Array[LightData] = []
	for id in _order:
		out.append(_lights[id])
	return out


func count() -> int:
	return _order.size()


func is_empty() -> bool:
	return _order.is_empty()


func clear() -> void:
	_lights.clear()
	_order.clear()
	_next_id = 0


func to_json() -> Dictionary:
	var arr: Array = []
	for id in _order:
		arr.append(_lights[id].to_json())
	return {"next_id": _next_id, "order": arr}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 0))
	var arr: Array = d.get("order", [])
	for item: Dictionary in arr:
		var l := LightData.from_json(item)
		_lights[l.id] = l
		_order.append(l.id)
