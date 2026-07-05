class_name EdgeStore
extends RefCounted
## Stores edges keyed by a stable int id. Pure data + queries; no UI. Provides the topology
## queries the editor needs: edges touching a vertex (cascade-delete + move propagation) and a
## duplicate check between two vertices.

var _edges: Dictionary[int, EdgeData] = {}
var _next_id: int = 1


func add(a: int, b: int, layer: int, stroke: Color, width: int, style: int = -1,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
	var id := _next_id
	_next_id += 1
	_edges[id] = EdgeData.new(a, b, layer, stroke, width, style, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)
	return id


func add_with_id(id: int, e: EdgeData) -> void:
	_edges[id] = e
	if id >= _next_id:
		_next_id = id + 1


func get_edge(id: int) -> EdgeData:
	if _edges.has(id):
		return _edges[id]
	return null


func has(id: int) -> bool:
	return _edges.has(id)


func remove(id: int) -> void:
	_edges.erase(id)


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _edges:
		out.append(int(id))
	return out


## Ids of all edges touching vertex `v` (for cascade-delete + move propagation).
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	for id in _edges:
		var e: EdgeData = _edges[id]
		if e.has_vertex(v):
			out.append(int(id))
	return out


## Id of an edge connecting exactly a–b in either direction, or -1 (avoids duplicate edges).
func find_between(a: int, b: int) -> int:
	for id in _edges:
		var e: EdgeData = _edges[id]
		if (e.a == a and e.b == b) or (e.a == b and e.b == a):
			return int(id)
	return -1


func ids_in_layer(layer: int) -> Array[int]:
	var out: Array[int] = []
	for id in _edges:
		var e: EdgeData = _edges[id]
		if e.layer == layer:
			out.append(int(id))
	return out


func set_layer(id: int, layer: int) -> void:
	var e := get_edge(id)
	if e != null:
		e.layer = layer


func size() -> int:
	return _edges.size()


func clear() -> void:
	_edges.clear()
	_next_id = 1


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _edges:
		var e: EdgeData = _edges[id]
		items[str(id)] = e.to_json()
	return {"next_id": _next_id, "items": items}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		_edges[int(key)] = EdgeData.from_json(items[key])
