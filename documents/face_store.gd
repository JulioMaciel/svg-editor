class_name FaceStore
extends RefCounted
## Stores faces keyed by a stable int id. Pure data + queries; no UI.
##
## `_order` is a flat z-order list spanning every layer (position = paint order, index 0 = bottom
## of its layer) -- mirrors LayerStore's `_order` pattern. Cross-layer relative order is never
## observed (rendering already iterates per-layer via `ids_in_layer`), so front/back/forward/
## backward only ever need to reason about same-layer neighbors.

var _faces: Dictionary[int, FaceData] = {}
var _order: Array[int] = []
var _next_id: int = 1


func add(loop: PackedInt32Array, layer: int, fill: Color) -> int:
	var id := _next_id
	_next_id += 1
	_faces[id] = FaceData.new(loop, layer, fill)
	_order.append(id)
	return id


func add_with_id(id: int, f: FaceData) -> void:
	_faces[id] = f
	if not _order.has(id):
		_order.append(id)
	if id >= _next_id:
		_next_id = id + 1


func get_face(id: int) -> FaceData:
	if _faces.has(id):
		return _faces[id]
	return null


func has(id: int) -> bool:
	return _faces.has(id)


func remove(id: int) -> void:
	_faces.erase(id)
	_order.erase(id)


## Sets a flat fill, replacing any gradient — tint stays exclusive (flat vs gradient), but a
## linked texture (pattern_recipe) is untouched: texture is an independent overlay now, see
## FaceData's own header comment.
func set_fill(id: int, c: Color) -> void:
	var f := get_face(id)
	if f != null:
		f.fill = c
		f.gradient = null


func set_gradient(id: int, g: FaceGradient) -> void:
	var f := get_face(id)
	if f != null:
		f.gradient = g
		if g != null and not g.stops.is_empty():
			f.fill = g.stops[0].color


func clear_gradient(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.gradient = null


func has_gradient(id: int) -> bool:
	var f := get_face(id)
	return f != null and f.gradient != null


## Links `id` to hand-painted-texture recipe `recipe_id` — independent of tint now: leaves
## `fill`/`gradient` untouched, since whichever tint is already set paints OVER the texture.
func set_pattern(id: int, recipe_id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.pattern_recipe = recipe_id


## Unlinks id's hand-painted pattern, if any — leaves `fill` at its last resolved tint (same
## graceful freeze as clear_gradient).
func clear_pattern(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.pattern_recipe = -1


func has_pattern(id: int) -> bool:
	var f := get_face(id)
	return f != null and f.pattern_recipe != -1


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		out.append(int(id))
	return out


## Ids of all faces whose loop references vertex `v` (for cascade-delete).
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		var f: FaceData = _faces[id]
		if f.has_vertex(v):
			out.append(int(id))
	return out


func ids_in_layer(layer: int) -> Array[int]:
	var out: Array[int] = []
	for id in _order:
		var f: FaceData = _faces[id]
		if f.layer == layer:
			out.append(id)
	return out


func set_layer(id: int, layer: int) -> void:
	var f := get_face(id)
	if f != null:
		f.layer = layer


func set_hidden(id: int, hidden: bool) -> void:
	var f := get_face(id)
	if f != null:
		f.hidden = hidden


func set_name(id: int, new_name: String) -> void:
	var f := get_face(id)
	if f != null:
		f.name = new_name


## Marks/unmarks `id` as an Atlas Export color-variant tint target (e.g. creature skin) --
## see .claude/docs/CREATURE_COLOR_VARIANTS.md.
func set_tint_target(id: int, value: bool) -> void:
	var f := get_face(id)
	if f != null:
		f.tint_target = value


func set_side(id: int, v: String) -> void:
	var f := get_face(id)
	if f != null:
		f.side = v


func get_side(id: int) -> String:
	var f := get_face(id)
	return f.side if f != null else ""


func set_side_v(id: int, v: String) -> void:
	var f := get_face(id)
	if f != null:
		f.side_v = v


func get_side_v(id: int) -> String:
	var f := get_face(id)
	return f.side_v if f != null else ""


func set_side_r(id: int, v: String) -> void:
	var f := get_face(id)
	if f != null:
		f.side_r = v


func get_side_r(id: int) -> String:
	var f := get_face(id)
	return f.side_r if f != null else ""


func set_use_parent_name(id: int, v: bool) -> void:
	var f := get_face(id)
	if f != null:
		f.use_parent_name = v


func get_use_parent_name(id: int) -> bool:
	var f := get_face(id)
	return f.use_parent_name if f != null else false


func size() -> int:
	return _faces.size()


func clear() -> void:
	_faces.clear()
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
	var f := get_face(id)
	if f == null:
		return
	var siblings := ids_in_layer(f.layer)
	var pos := siblings.find(id)
	if pos == -1 or pos == siblings.size() - 1:
		return
	_swap_global(id, siblings[pos + 1])


## Swaps `id` with its previous same-layer sibling (one step toward the back). No-op if `id` is
## already backmost within its own layer.
func send_backward(id: int) -> void:
	var f := get_face(id)
	if f == null:
		return
	var siblings := ids_in_layer(f.layer)
	var pos := siblings.find(id)
	if pos <= 0:
		return
	_swap_global(id, siblings[pos - 1])


## Moves `id` to sit DIRECTLY behind `target` in the paint order -- an exact-slot placement, unlike
## send_backward's single-step sibling swap, so it lands right no matter how many faces sit between
## the two. Border creation/resync needs exactly this: a Border always paints immediately behind its
## own parent, and one send_backward step left it in FRONT of that parent whenever the layer held
## any face added after it (e.g. a Shape Component instance added before the Border was). `id` and
## `target` are always same-layer here, so an exact global slot is also an exact same-layer slot.
## No-op if either id is unknown, they're the same, or `id` already sits directly behind `target`.
func place_behind(id: int, target: int) -> void:
	if id == target or not _faces.has(id) or not _faces.has(target):
		return
	var ti := _order.find(target)
	if ti == -1 or not _order.has(id):
		return
	if ti > 0 and _order[ti - 1] == id:
		return
	_order.erase(id)
	_order.insert(_order.find(target), id)


func _swap_global(a: int, b: int) -> void:
	var ia := _order.find(a)
	var ib := _order.find(b)
	_order[ia] = b
	_order[ib] = a


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _faces:
		var f: FaceData = _faces[id]
		items[str(id)] = f.to_json()
	var order: Array = []
	for id in _order:
		order.append(id)
	return {"next_id": _next_id, "items": items, "order": order}


func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		_faces[int(key)] = FaceData.from_json(items[key])
	if d.has("order"):
		for id in d["order"]:
			_order.append(int(id))
	else:
		for key in items:
			_order.append(int(key))
