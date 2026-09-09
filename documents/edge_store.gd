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
## Endpoint-pair index backing find_between: canonical {min,max} vertex pair -> the ids joining it,
## in insertion order. Exists purely for speed -- find_between used to scan every edge, and the
## canvas draw path calls it once per face loop side per frame (CanvasView._curved_face_points and
## TopologyOps.boundary_edge_ids both), which made a redraw O(faces x loop x edges) and dropped a
## curve-handle drag on a few-hundred-edge asset to single-digit FPS. Kept in sync by every mutator
## here; the ONE thing that must never happen is an edge's a/b being written directly from outside
## (use set_endpoints), which would strand the index. A pair maps to an ARRAY, not a single id,
## because coincident-but-unlinked duplicate edges between the same two vertices are a real, expected
## state here (see .claude/docs/CURVES.md's Match Vertices) -- find_between returns the first, which
## is what the old insertion-order scan returned.
var _by_pair: Dictionary[Vector2i, PackedInt32Array] = {}
## Single-endpoint index backing using_vertex: vertex id -> the ids touching it, in insertion order.
## Same rationale and the same lifecycle hooks as `_by_pair` above (both are maintained by
## `_index_add`/`_index_remove`, so there is no second invariant to remember -- set_endpoints already
## routes through them). using_vertex used to scan every edge, and CanvasView._draw_vertices asks it
## once PER VERTEX, which made a redraw O(vertices x edges): on a 15.6k-vertex/15.6k-edge asset that
## sweep alone measured ~92 SECONDS per frame. An edge can only ever be listed once per endpoint,
## since a degenerate a == b edge is not a state any op produces.
var _by_vertex: Dictionary[int, PackedInt32Array] = {}


func add(a: int, b: int, layer: int) -> int:
	var id := _next_id
	_next_id += 1
	_edges[id] = EdgeData.new(a, b, layer)
	_order.append(id)
	_index_add(id, a, b)
	return id


func add_with_id(id: int, e: EdgeData) -> void:
	var existing := get_edge(id)
	if existing != null:
		_index_remove(id, existing.a, existing.b)  # this id is being redefined, not just re-ordered
	_edges[id] = e
	if not _order.has(id):
		_order.append(id)
	if id >= _next_id:
		_next_id = id + 1
	_index_add(id, e.a, e.b)


## The only sanctioned way to rewrite an existing edge's endpoints -- writing e.a/e.b directly would
## leave _by_pair pointing at the old pair. Used by TopologyOps.merge_vertices.
func set_endpoints(id: int, a: int, b: int) -> void:
	var e := get_edge(id)
	if e == null:
		return
	_index_remove(id, e.a, e.b)
	e.a = a
	e.b = b
	_index_add(id, a, b)


static func _pair_key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


func _index_add(id: int, a: int, b: int) -> void:
	var key := _pair_key(a, b)
	var ids: PackedInt32Array = _by_pair.get(key, PackedInt32Array())
	ids.append(id)
	_by_pair[key] = ids
	_vertex_index_add(id, a)
	if b != a:
		_vertex_index_add(id, b)


func _index_remove(id: int, a: int, b: int) -> void:
	_vertex_index_remove(id, a)
	if b != a:
		_vertex_index_remove(id, b)
	var key := _pair_key(a, b)
	if not _by_pair.has(key):
		return
	var ids: PackedInt32Array = _by_pair[key]
	var at := ids.find(id)
	if at == -1:
		return
	ids.remove_at(at)
	if ids.is_empty():
		_by_pair.erase(key)
	else:
		_by_pair[key] = ids


func _vertex_index_add(id: int, v: int) -> void:
	var ids: PackedInt32Array = _by_vertex.get(v, PackedInt32Array())
	ids.append(id)
	_by_vertex[v] = ids


func _vertex_index_remove(id: int, v: int) -> void:
	if not _by_vertex.has(v):
		return
	var ids: PackedInt32Array = _by_vertex[v]
	var at := ids.find(id)
	if at == -1:
		return
	ids.remove_at(at)
	if ids.is_empty():
		_by_vertex.erase(v)
	else:
		_by_vertex[v] = ids


func get_edge(id: int) -> EdgeData:
	if _edges.has(id):
		return _edges[id]
	return null


func has(id: int) -> bool:
	return _edges.has(id)


func remove(id: int) -> void:
	var e := get_edge(id)
	if e != null:
		_index_remove(id, e.a, e.b)
	_edges.erase(id)
	_order.erase(id)


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _edges:
		out.append(int(id))
	return out


## Ids of all edges touching vertex `v` (for cascade-delete + move propagation).
## O(result) via `_by_vertex`; used to scan every edge, which CanvasView's per-vertex draw gate made
## quadratic -- see `_by_vertex`. Insertion order, which is what the old scan returned.
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	if not _by_vertex.has(v):
		return out
	for id in _by_vertex[v]:
		out.append(int(id))
	return out


## Whether ANY edge touches `v` -- the allocation-free form of `not using_vertex(v).is_empty()`, for
## the per-vertex gates that only ever asked that question.
func touches_vertex(v: int) -> bool:
	return _by_vertex.has(v)


## Id of an edge connecting exactly a–b in either direction, or -1 (avoids duplicate edges).
## O(1) via `_by_pair`; returns the first-added of several edges joining the same pair, which is what
## the original whole-store scan returned.
func find_between(a: int, b: int) -> int:
	var key := _pair_key(a, b)
	if not _by_pair.has(key):
		return -1  # `.get(key, PackedInt32Array())` would allocate a throwaway array on EVERY call, hits included
	var ids: PackedInt32Array = _by_pair[key]
	return ids[0] if not ids.is_empty() else -1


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


func set_name(id: int, new_name: String) -> void:
	var e := get_edge(id)
	if e != null:
		e.name = new_name


func size() -> int:
	return _edges.size()


func clear() -> void:
	_edges.clear()
	_order.clear()
	_by_pair.clear()
	_by_vertex.clear()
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
		var e := EdgeData.from_json(items[key])
		_edges[int(key)] = e
		_index_add(int(key), e.a, e.b)  # same iteration order as _edges, so find_between's "first" agrees
	if d.has("order"):
		for id in d["order"]:
			_order.append(int(id))
	else:
		for key in items:
			_order.append(int(key))
