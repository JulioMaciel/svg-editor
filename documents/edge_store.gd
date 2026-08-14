class_name EdgeStore
extends RefCounted
## Stores edges keyed by a stable int id. Pure data + queries; no UI. Provides the topology
## queries the editor needs: edges touching a vertex (cascade-delete + move propagation) and a
## duplicate check between two vertices.
##
## `_order` is a flat z-order list spanning every layer (position = paint order, index 0 = bottom
## of its layer) -- mirrors LayerStore's `_order` pattern / FaceStore's identical scheme. Cross-
## layer relative order is never observed (rendering iterates per-layer via `ids_in_layer`), so
## front/back/forward/backward only ever need to reason about same-layer neighbors.

var _edges: Dictionary[int, EdgeData] = {}
var _order: Array[int] = []
var _next_id: int = 1


func add(a: int, b: int, layer: int, stroke: Color, width: float,
		roughness: float = 0.0, bowing: float = 0.0, sketch_passes: int = 1,
		dash_length: float = 0.0, dash_gap: float = 0.0, cap: int = StrokeRibbon.Cap.ROUND,
		join: int = StrokeRibbon.Join.ROUND, line_count: int = 1, line_gap: float = 0.0) -> int:
	var id := _next_id
	_next_id += 1
	_edges[id] = EdgeData.new(a, b, layer, stroke, width, roughness, bowing, sketch_passes,
		dash_length, dash_gap, cap, join, line_count, line_gap)
	_order.append(id)
	return id


func add_with_id(id: int, e: EdgeData) -> void:
	_edges[id] = e
	if not _order.has(id):
		_order.append(id)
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
	_order.erase(id)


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
	for id in _order:
		var e: EdgeData = _edges[id]
		if e.layer == layer:
			out.append(id)
	return out


func set_layer(id: int, layer: int) -> void:
	var e := get_edge(id)
	if e != null:
		e.layer = layer


func set_hidden(id: int, hidden: bool) -> void:
	var e := get_edge(id)
	if e != null:
		e.hidden = hidden


func set_outline_hidden(id: int, hidden: bool) -> void:
	var e := get_edge(id)
	if e != null:
		e.outline_hidden = hidden


func set_name(id: int, new_name: String) -> void:
	var e := get_edge(id)
	if e != null:
		e.name = new_name


## Sets a linear stroke gradient, replacing any prior one -- resyncs `e.stroke` to the first stop's
## color (resolved-cache, mirrors FaceStore.set_gradient's f.fill resync) so any code path that still
## reads e.stroke directly (Layers-panel outline swatch, a degenerate <3-point ribbon fallback, a
## selected/hover flat-color override) shows a sensible representative color instead of a stale one.
func set_gradient(id: int, g: EdgeGradient) -> void:
	var e := get_edge(id)
	if e == null:
		return
	e.gradient = g
	if g != null and not g.stops.is_empty():
		e.stroke = g.stops[0].color


func clear_gradient(id: int) -> void:
	var e := get_edge(id)
	if e != null:
		e.gradient = null


func has_gradient(id: int) -> bool:
	var e := get_edge(id)
	return e != null and e.gradient != null


func size() -> int:
	return _edges.size()


func clear() -> void:
	_edges.clear()
	_order.clear()
	_next_id = 1


## Moves `id` to the very end of the global order -- trivially also last among its own layer's
## ids, since nothing after it anywhere means nothing after it in any same-layer subsequence.
func bring_to_front(id: int) -> void:
	if not _order.has(id):
		return
	_order.erase(id)
	_order.append(id)


## Symmetric with bring_to_front: moves `id` to the very start of the global order.
func send_to_back(id: int) -> void:
	if not _order.has(id):
		return
	_order.erase(id)
	_order.insert(0, id)


## Swaps `id` with its next same-layer sibling (one step toward the front). No-op if `id` is
## already frontmost within its own layer.
func bring_forward(id: int) -> void:
	var e := get_edge(id)
	if e == null:
		return
	var siblings := ids_in_layer(e.layer)
	var pos := siblings.find(id)
	if pos == -1 or pos == siblings.size() - 1:
		return
	_swap_global(id, siblings[pos + 1])


## Swaps `id` with its previous same-layer sibling (one step toward the back). No-op if `id` is
## already backmost within its own layer.
func send_backward(id: int) -> void:
	var e := get_edge(id)
	if e == null:
		return
	var siblings := ids_in_layer(e.layer)
	var pos := siblings.find(id)
	if pos <= 0:
		return
	_swap_global(id, siblings[pos - 1])


func _swap_global(a: int, b: int) -> void:
	var ia := _order.find(a)
	var ib := _order.find(b)
	_order[ia] = b
	_order[ib] = a


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _edges:
		var e: EdgeData = _edges[id]
		items[str(id)] = e.to_json()
	var order: Array = []
	for id in _order:
		order.append(id)
	return {"next_id": _next_id, "items": items, "order": order}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		_edges[int(key)] = EdgeData.from_json(items[key])
	if d.has("order"):
		for id in d["order"]:
			_order.append(int(id))
	else:
		for key in items:
			_order.append(int(key))
