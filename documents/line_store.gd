class_name LineStore
extends RefCounted
## Stores standalone Lines keyed by a stable int id. Pure data + queries; no UI. Mirrors FaceStore's
## own shape (see .claude/docs/LINES.md) -- a fifth topology store, sibling to vertices/edges/faces/
## layers, since a Line shares no semantics with a face.
##
## `_order` is a flat z-order list spanning every layer, FaceStore's own `_order` pattern (position
## = paint order, index 0 = bottom of its layer within THIS store -- see .claude/docs/LINES.md's
## draw-order ruling: every Line of a layer draws above every face of that layer, so a face's and a
## line's own z-order are never interleaved with each other).

var _lines: Dictionary[int, LineData] = {}
var _order: Array[int] = []
var _next_id: int = 1
## Chain-membership index backing using_vertex: vertex id -> the line ids whose chain references it,
## in insertion order. The LineStore twin of FaceStore's own `_by_vertex` -- same reason: a per-
## vertex draw/hover sweep must be O(result), not a scan of every line's whole chain. The one thing
## that must never happen is a line's `chain` being written directly from outside -- use `set_chain`,
## or the index is stranded (the same rule FaceStore.set_loop/EdgeStore.set_endpoints carry).
var _by_vertex: Dictionary[int, PackedInt32Array] = {}


func add(chain: PackedInt32Array, layer: int) -> int:
	var id := _next_id
	_next_id += 1
	_lines[id] = LineData.new(chain, layer)
	_order.append(id)
	_index_add(id, chain)
	return id


func add_with_id(id: int, l: LineData) -> void:
	var existing := get_line(id)
	if existing != null:
		_index_remove(id, existing.chain)  # this id is being redefined, not just re-ordered
	_lines[id] = l
	if not _order.has(id):
		_order.append(id)
	if id >= _next_id:
		_next_id = id + 1
	_index_add(id, l.chain)


## The only sanctioned way to rewrite an existing line's chain -- writing l.chain directly would
## leave `_by_vertex` pointing at the old vertices. The LineStore counterpart of FaceStore.set_loop.
func set_chain(id: int, chain: PackedInt32Array) -> void:
	var l := get_line(id)
	if l == null:
		return
	_index_remove(id, l.chain)
	l.chain = chain
	_index_add(id, chain)


func _index_add(id: int, chain: PackedInt32Array) -> void:
	var seen: Dictionary[int, bool] = {}
	for v in chain:
		var vid := int(v)
		if seen.has(vid):
			continue  # a repeated vertex must not list the line twice -- using_vertex returns each line once
		seen[vid] = true
		var ids: PackedInt32Array = _by_vertex.get(vid, PackedInt32Array())
		ids.append(id)
		_by_vertex[vid] = ids


func _index_remove(id: int, chain: PackedInt32Array) -> void:
	var seen: Dictionary[int, bool] = {}
	for v in chain:
		var vid := int(v)
		if seen.has(vid) or not _by_vertex.has(vid):
			continue
		seen[vid] = true
		var ids: PackedInt32Array = _by_vertex[vid]
		var at := ids.find(id)
		if at == -1:
			continue
		ids.remove_at(at)
		if ids.is_empty():
			_by_vertex.erase(vid)
		else:
			_by_vertex[vid] = ids


func get_line(id: int) -> LineData:
	if _lines.has(id):
		return _lines[id]
	return null


func has(id: int) -> bool:
	return _lines.has(id)


func remove(id: int) -> void:
	var l := get_line(id)
	if l != null:
		_index_remove(id, l.chain)
	_lines.erase(id)
	_order.erase(id)


## Sets this line's whole painted stroke at once -- the "apply the panel's state to a fresh
## selection" form, FaceStore.set_stroke's own shape (no `align` param -- a Line is always CENTER,
## see LineData's own class doc).
func set_stroke(id: int, width: float, c: Color, join: int, cap: int) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_width = width
		l.stroke_color = c
		l.stroke_join = join
		l.stroke_cap = cap


func set_stroke_width(id: int, width: float) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_width = width


func set_stroke_color(id: int, c: Color) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_color = c


func set_stroke_join(id: int, join: int) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_join = join


func set_stroke_cap(id: int, cap: int) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_cap = cap


## Removes the stroke by zeroing its WIDTH only -- colour/join/cap survive, same graceful-freeze
## contract FaceStore.clear_stroke documents. Unlike a face, a strokeless Line is invisible
## everywhere (canvas, bake, picking) -- callers that mean to actually delete a Line should call
## `remove`, not this.
func clear_stroke(id: int) -> void:
	var l := get_line(id)
	if l != null:
		l.stroke_width = 0.0


func has_stroke(id: int) -> bool:
	var l := get_line(id)
	return l != null and l.has_stroke()


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _lines:
		out.append(int(id))
	return out


## Ids of all lines whose chain references vertex `v` (for cascade-delete). O(result) via
## `_by_vertex` -- see its own doc comment.
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	if not _by_vertex.has(v):
		return out
	for id in _by_vertex[v]:
		out.append(int(id))
	return out


## Whether ANY line chain references `v` -- the allocation-free form of `not using_vertex(v).is_empty()`.
func touches_vertex(v: int) -> bool:
	return _by_vertex.has(v)


func ids_in_layer(layer: int) -> Array[int]:
	var out: Array[int] = []
	for id in _order:
		var l: LineData = _lines[id]
		if l.layer == layer:
			out.append(id)
	return out


func set_layer(id: int, layer: int) -> void:
	var l := get_line(id)
	if l != null:
		l.layer = layer


func set_hidden(id: int, hidden: bool) -> void:
	var l := get_line(id)
	if l != null:
		l.hidden = hidden


func set_name(id: int, new_name: String) -> void:
	var l := get_line(id)
	if l != null:
		l.name = new_name


func count() -> int:
	return _lines.size()


func clear() -> void:
	_lines.clear()
	_order.clear()
	_by_vertex.clear()
	_next_id = 1


## Moves `id` to the very end of the global order -- FaceStore.bring_to_front's own idiom.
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


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _lines:
		var l: LineData = _lines[id]
		items[str(id)] = l.to_json()
	var order: Array = []
	for id in _order:
		order.append(id)
	return {"next_id": _next_id, "items": items, "order": order}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		var l := LineData.from_json(items[key])
		_lines[int(key)] = l
		_index_add(int(key), l.chain)
	if d.has("order"):
		for id in d["order"]:
			_order.append(int(id))
	else:
		for key in items:
			_order.append(int(key))
