class_name VertexStore
extends RefCounted
## Stores vertices (points) as grid-space float positions, keyed by a stable int id. Pure data +
## queries; no UI. Edges and faces reference these ids (shared-vertex topology), so moving/deleting
## a vertex propagates via EdgeStore/FaceStore queries (see TopologyOps).
##
## Whole-integer values are still the norm, but off-grid positions are an expected, normal outcome
## of several tools now (decimal-grid drag, WASD nudge, decimal-grid insertion, Duplicate & Scale's
## Free mode) — this is float storage, not integer-enforcing.

var _pos: Dictionary[int, Vector2] = {}
var _next_id: int = 1
var _color: Dictionary[int, Color] = {}  # sparse -- only explicitly vertex-painted ids appear here, see CLAUDE.md "Vertex/edge color paint"


func add(p: Vector2) -> int:
	var id := _next_id
	_next_id += 1
	_pos[id] = p
	return id


## Adds with an explicit id (used when loading); bumps _next_id past it.
func add_with_id(id: int, p: Vector2) -> void:
	_pos[id] = p
	if id >= _next_id:
		_next_id = id + 1


func has(id: int) -> bool:
	return _pos.has(id)


## ONE dict lookup, not a has+index pair: the canvas draw path calls this once per face loop side per
## frame (CanvasView._face_signature, _curved_face_points), so on a 15.6k-side asset the extra lookup
## was thousands of redundant hashes a frame -- see CLAUDE.md "The per-frame draw path must stay linear".
func get_pos(id: int) -> Vector2:
	return _pos.get(id, Vector2.ZERO)


func set_pos(id: int, p: Vector2) -> void:
	if _pos.has(id):
		_pos[id] = p


## True if either axis of this vertex's position is off the integer grid (decimal-grid drag,
## WASD nudge, decimal-grid insertion, or Duplicate & Scale Free mode can all produce this).
func is_decimal(id: int) -> bool:
	var p := get_pos(id)
	return not is_equal_approx(p.x, round(p.x)) or not is_equal_approx(p.y, round(p.y))


func remove(id: int) -> void:
	_pos.erase(id)
	_color.erase(id)


## Explicit per-vertex paint override -- absent (has_color == false) means "no override," so a face
## touching this vertex falls back to its own flat fill there (see VertexColorField).
func set_color(id: int, c: Color) -> void:
	if _pos.has(id):
		_color[id] = c


func get_color(id: int) -> Color:
	return _color.get(id, Color.WHITE)


func has_color(id: int) -> bool:
	return _color.has(id)


func clear_color(id: int) -> void:
	_color.erase(id)


## Returns the id of a vertex exactly (bit-for-bit) at `p`, or -1 if none (lets the pen tool
## reuse/snap to existing points instead of stacking duplicates). Every caller today only ever
## passes whole-integer values, so exact equality is safe; a caller that computes `p` via lossy
## float math (e.g. a scale factor) should not rely on this matching.
func find_at(p: Vector2) -> int:
	for id in _pos:
		if _pos[id] == p:
			return int(id)
	return -1


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _pos:
		out.append(int(id))
	return out


func size() -> int:
	return _pos.size()


func clear() -> void:
	_pos.clear()
	_color.clear()
	_next_id = 1


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _pos:
		var v: Vector2 = _pos[id]
		items[str(id)] = [v.x, v.y]
	var d := {"next_id": _next_id, "items": items}
	if not _color.is_empty():
		var colors: Dictionary = {}
		for id in _color:
			colors[str(id)] = (_color[id] as Color).to_html(true)
		d["colors"] = colors
	return d


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		var arr: Array = items[key]
		_pos[int(key)] = Vector2(float(arr[0]), float(arr[1]))
	var colors: Dictionary = d.get("colors", {})
	for key in colors:
		_color[int(key)] = Color.html(String(colors[key]))
