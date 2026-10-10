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
## Loop-membership index backing using_vertex: vertex id -> the face ids whose loop references it,
## in insertion order. The FaceStore twin of EdgeStore's `_by_vertex`, and it exists for the same
## reason: using_vertex used to scan every face (walking every loop), and CanvasView._draw_vertices
## asks it once PER VERTEX, which made a redraw O(vertices x faces x loop) -- on a 15.6k-vertex/
## 1447-face asset that sweep measured ~92 SECONDS per frame together with the edge one. A face is
## listed at most ONCE per vertex however many times its loop repeats it, matching what the old
## `has_vertex` scan returned. The one thing that must never happen is a face's `loop` being written
## directly from outside -- use `set_loop`, or the index is stranded (the same rule EdgeStore's
## `set_endpoints` carries for `_by_pair`).
var _by_vertex: Dictionary[int, PackedInt32Array] = {}


func add(loop: PackedInt32Array, layer: int, fill: Color) -> int:
	var id := _next_id
	_next_id += 1
	_faces[id] = FaceData.new(loop, layer, fill)
	_order.append(id)
	_index_add(id, _faces[id].rings())
	return id


## The only sanctioned way to rewrite an existing face's OUTER loop -- writing f.loop directly would leave
## `_by_vertex` pointing at the old vertices. The FaceStore counterpart of EdgeStore.set_endpoints.
func set_loop(id: int, loop: PackedInt32Array) -> void:
	var f := get_face(id)
	if f == null:
		return
	_index_remove(id, f.rings())
	f.loop = loop
	_index_add(id, f.rings())


## Replaces every hole ring of face `id` (an empty array makes it hole-free). The only way to write `f.holes`.
func set_holes(id: int, holes: Array[PackedInt32Array]) -> void:
	var f := get_face(id)
	if f == null:
		return
	_index_remove(id, f.rings())
	var copy: Array[PackedInt32Array] = []
	copy.append_array(holes)
	f.holes = copy
	_index_add(id, f.rings())


## Rewrites ring `k` of face `id` (0 = the outer loop, k >= 1 = hole k - 1) -- the per-ring twin of `set_loop`.
func set_ring(id: int, k: int, ring: PackedInt32Array) -> void:
	var f := get_face(id)
	if f == null or k < 0 or k > f.holes.size():
		return
	if k == 0:
		set_loop(id, ring)
		return
	_index_remove(id, f.rings())
	f.holes[k - 1] = ring
	_index_add(id, f.rings())


## Lists face `id` once per vertex over ALL its rings (a repeated vertex, in one ring or across rings, must
## not list the face twice -- using_vertex returns each face once).
func _index_add(id: int, rings: Array[PackedInt32Array]) -> void:
	var seen: Dictionary[int, bool] = {}
	for loop in rings:
		for v in loop:
			var vid := int(v)
			if seen.has(vid):
				continue
			seen[vid] = true
			var ids: PackedInt32Array = _by_vertex.get(vid, PackedInt32Array())
			ids.append(id)
			_by_vertex[vid] = ids


func _index_remove(id: int, rings: Array[PackedInt32Array]) -> void:
	var seen: Dictionary[int, bool] = {}
	for loop in rings:
		for v in loop:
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


func get_face(id: int) -> FaceData:
	if _faces.has(id):
		return _faces[id]
	return null


func has(id: int) -> bool:
	return _faces.has(id)


func remove(id: int) -> void:
	var f := get_face(id)
	if f != null:
		_index_remove(id, f.rings())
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


## Links `id` to hand-painted-texture recipe `recipe_id` — independent of tint now: leaves
## `fill`/`gradient` untouched, since whichever tint is already set paints OVER the texture.
func set_pattern(id: int, recipe_id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.pattern_recipe = recipe_id


## Unlinks id's hand-painted pattern, if any — leaves `fill` at its last resolved tint.
func clear_pattern(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.pattern_recipe = -1


## Sets this face's whole painted outline at once -- the "apply the panel's state to a fresh
## selection" form. Independent of tint and texture (see FaceData's own header): fill/gradient/
## pattern_recipe are left untouched, and none of their setters touch this. See
## .claude/docs/SHAPE_OUTLINES.md.
func set_outline(id: int, width: float, c: Color, align: int, join: int) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_width = width
		f.outline_color = c
		f.outline_align = align
		f.outline_join = join


func set_outline_width(id: int, width: float) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_width = width


func set_outline_color(id: int, c: Color) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_color = c


func set_outline_align(id: int, align: int) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_align = align


func set_outline_join(id: int, join: int) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_join = join


## Removes the outline by zeroing its WIDTH only -- colour/align/join survive, so a Remove followed
## by a re-add comes back looking the same (same graceful-freeze contract clear_gradient/
## clear_pattern already document). The ShapeOutlinePanel's re-add is the one exception for align: a face
## with no outline takes the sticky default when its width first rises again (OutlineEditSession).
func clear_outline(id: int) -> void:
	var f := get_face(id)
	if f != null:
		f.outline_width = 0.0


func has_outline(id: int) -> bool:
	var f := get_face(id)
	return f != null and f.has_outline()


func ids() -> Array[int]:
	var out: Array[int] = []
	for id in _faces:
		out.append(int(id))
	return out


## Ids of all faces whose loop references vertex `v` (for cascade-delete).
## O(result) via `_by_vertex`; used to scan every face and walk every loop, which CanvasView's
## per-vertex draw gate made quadratic -- see `_by_vertex`. Insertion order, as the old scan returned.
func using_vertex(v: int) -> Array[int]:
	var out: Array[int] = []
	if not _by_vertex.has(v):
		return out
	for id in _by_vertex[v]:
		out.append(int(id))
	return out


## Whether ANY face loop references `v` -- the allocation-free form of `not using_vertex(v).is_empty()`.
func touches_vertex(v: int) -> bool:
	return _by_vertex.has(v)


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


## Marks/unmarks `id` as excluded from its layer's Layer Outline -- the rim does not wrap it on the next
## Update/Apply. See .claude/docs/LAYER_OUTLINES.md.
func set_layer_outline_excluded(id: int, value: bool) -> void:
	var f := get_face(id)
	if f != null:
		f.layer_outline_excluded = value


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
## the two. Outline creation/resync needs exactly this: an Outline always paints immediately behind its
## own parent, and one send_backward step left it in FRONT of that parent whenever the layer held
## any face added after it (e.g. a Shape Component instance added before the Outline was). `id` and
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


## Moves `id` to sit directly ABOVE `target` in the paint order -- the mirror of `place_behind`.
func place_above(id: int, target: int) -> void:
	if id == target or not _faces.has(id) or not _faces.has(target):
		return
	if not _order.has(id) or not _order.has(target):
		return
	var ti := _order.find(target)
	if ti + 1 < _order.size() and _order[ti + 1] == id:
		return
	_order.erase(id)
	_order.insert(_order.find(target) + 1, id)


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
		var f := FaceData.from_json(items[key])
		_faces[int(key)] = f
		_index_add(int(key), f.rings())
	if d.has("order"):
		for id in d["order"]:
			_order.append(int(id))
	else:
		for key in items:
			_order.append(int(key))
