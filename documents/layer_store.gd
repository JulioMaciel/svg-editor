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


## Adds a sub-layer of `parent_id`, inserted directly above the topmost of `parent_id`'s CURRENT
## children (or directly above `parent_id` itself if it has none yet) -- so a fresh sub-layer always
## becomes the new topmost child, same "append to the top" convention plain add() uses for top-level
## layers. Returns -1 (no-op) if `parent_id` doesn't exist or is itself a sub-layer -- one level of
## nesting only, see LayerData.parent_id.
func add_sub_layer(parent_id: int, name: String = "") -> int:
	if not has(parent_id) or is_sub_layer(parent_id):
		return -1
	var id := _next_id
	_next_id += 1
	var display := name if not name.is_empty() else "Layer %d" % (id + 1)
	var l := LayerData.new(id, display)
	l.parent_id = parent_id
	_layers[id] = l
	var kids := children_of(parent_id)
	var anchor := kids[kids.size() - 1] if not kids.is_empty() else parent_id
	_order.insert(_order.find(anchor) + 1, id)
	return id


## True if `id` is a sub-layer (has a real parent) -- false for a top-level layer or an unknown id.
func is_sub_layer(id: int) -> bool:
	var l := get_layer(id)
	return l != null and l.parent_id != -1


## `parent_id`'s current direct sub-layers, in z-order (bottom -> top, matching `order()`).
func children_of(parent_id: int) -> Array[int]:
	var out: Array[int] = []
	for id in _order:
		if _layers.has(id) and _layers[id].parent_id == parent_id:
			out.append(id)
	return out


## Whether `set_parent(id, new_parent_id)` would change anything -- the ONE legality rule, shared by
## `set_parent` itself and the Layers panel's Move menu (`LayerMoveMenu`), so an entry is enabled
## exactly when picking it works. `new_parent_id == -1` is "to root" (un-nest); anything else is a
## destination layer. One-level-nesting cap: false if `id`/`new_parent_id` don't exist, `id ==
## new_parent_id`, `new_parent_id` is itself a sub-layer, `id` currently has its own children (moving
## it would nest two levels deep), or `id` is already where it would go (a direct child of
## `new_parent_id`; a top-level layer sent to root).
func can_set_parent(id: int, new_parent_id: int) -> bool:
	if id == new_parent_id or not has(id):
		return false
	var l := get_layer(id)
	if new_parent_id == -1:
		return l.parent_id != -1
	if not has(new_parent_id) or is_sub_layer(new_parent_id) or not children_of(id).is_empty():
		return false
	return l.parent_id != new_parent_id


## Reparents an existing layer under `new_parent_id`, turning a top-level layer into that layer's
## sub-layer (or moving an already-nested one to a different parent) -- the move-an-EXISTING-layer
## counterpart to `add_sub_layer`, which only ever creates a fresh one. Refuses (false, no-op) per
## `can_set_parent`. Placement mirrors `add_sub_layer`: lands directly above `new_parent_id`'s
## current topmost child (or directly above `new_parent_id` itself if it has none), i.e. the new
## topmost child.
##
## `new_parent_id == -1` un-nests a sub-layer into a top-level layer ("to root"). It lands directly
## above the family it leaves -- the nearest spot that keeps every family contiguous, so no layer
## outside that family changes its paint position (the former topmost child does not move at all).
func set_parent(id: int, new_parent_id: int) -> bool:
	if not can_set_parent(id, new_parent_id):
		return false
	var l := get_layer(id)
	var old_parent := l.parent_id
	_order.erase(id)
	l.parent_id = new_parent_id
	var family := old_parent if new_parent_id == -1 else new_parent_id
	var kids := children_of(family)
	var anchor := kids[kids.size() - 1] if not kids.is_empty() else family
	var at := _order.find(anchor)
	if at == -1:
		_order.append(id)  # dangling parent -- keep the layer rather than drop it
	else:
		_order.insert(at + 1, id)
	return true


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


## A sub-layer's effective visibility also requires its parent's -- hiding "head" hides "eye R"/
## "eye L" too, without touching either sub-layer's own stored `visible` flag (so re-showing the
## parent restores whatever each child had independently, same nested-group semantics as Photoshop/
## Figma). Every render/pick/edit call site reads visibility through this one method, so fixing it
## here covers all of them at once.
func is_visible(id: int) -> bool:
	var l := get_layer(id)
	if l == null or not l.visible:
		return false
	return l.parent_id == -1 or is_visible(l.parent_id)


func set_locked(id: int, v: bool) -> void:
	var l := get_layer(id)
	if l != null:
		l.locked = v


## Same cascading rule as `is_visible` -- a locked "head" locks "eye R"/"eye L" too, without
## touching either sub-layer's own stored `locked` flag.
func is_locked(id: int) -> bool:
	var l := get_layer(id)
	if l == null:
		return false
	if l.locked:
		return true
	return l.parent_id != -1 and is_locked(l.parent_id)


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


func set_side(id: int, v: String) -> void:
	var l := get_layer(id)
	if l != null:
		l.side = v


func get_side(id: int) -> String:
	var l := get_layer(id)
	return l.side if l != null else ""


func set_side_v(id: int, v: String) -> void:
	var l := get_layer(id)
	if l != null:
		l.side_v = v


func get_side_v(id: int) -> String:
	var l := get_layer(id)
	return l.side_v if l != null else ""


func set_side_r(id: int, v: String) -> void:
	var l := get_layer(id)
	if l != null:
		l.side_r = v


func get_side_r(id: int) -> String:
	var l := get_layer(id)
	return l.side_r if l != null else ""


func set_force_children_names(id: int, v: bool) -> void:
	var l := get_layer(id)
	if l != null:
		l.force_children_names = v


func get_force_children_names(id: int) -> bool:
	var l := get_layer(id)
	return l.force_children_names if l != null else false


func has_color_tag(id: int) -> bool:
	return get_color_tag(id).a > 0.0


## Moves layer `id` to position `to_index` in the z-order (clamped). Family-aware, so a plain
## drag-reorder can never break `add_sub_layer`'s "child sits directly above its parent" invariant
## (nothing enforced this before -- a parent could be dragged above/below its own children,
## desyncing paint order from what the Layers panel's tree display implied; see DEVLOG): a
## sub-layer only reorders among its own parent's siblings (can't leave that block); a top-level
## layer carries its whole sub-layer block along with it as one unit, and that unit is snapped
## outward if it would otherwise land inside another family's block.
func reorder(id: int, to_index: int) -> void:
	if not _order.has(id):
		return
	if is_sub_layer(id):
		_reorder_within_family(id, to_index)
	else:
		_reorder_family_block(id, to_index)


## A sub-layer's z-index among its siblings: 1 = bottom (painted first) .. `sibling_count` = top. 0 for
## a top-level layer or an unknown id (it has no siblings to rank against).
func sibling_z(id: int) -> int:
	var l := get_layer(id)
	if l == null or l.parent_id == -1:
		return 0
	return children_of(l.parent_id).find(id) + 1


## How many sub-layers share `id`'s parent, `id` included; 0 for a top-level layer or an unknown id.
func sibling_count(id: int) -> int:
	var l := get_layer(id)
	if l == null or l.parent_id == -1:
		return 0
	return children_of(l.parent_id).size()


## Whether `set_sibling_z(id, z)` would change anything -- the ONE legality rule, shared by it and the
## Layers panel's Z-index menu: a sub-layer with at least one sibling, `z` within 1..`sibling_count`,
## and not the z-index it already has.
func can_set_sibling_z(id: int, z: int) -> bool:
	var n := sibling_count(id)
	return n > 1 and z >= 1 and z <= n and z != sibling_z(id)


## Moves sub-layer `id` to z-index `z` among its siblings (1 = bottom), the numeric twin of a drag-reorder
## within the family. Refuses (false, no-op) per `can_set_sibling_z`.
func set_sibling_z(id: int, z: int) -> bool:
	if not can_set_sibling_z(id, z):
		return false
	# `reorder` erases `id` first and the parent sits below it, so the slot for z-index `z` is parent + z.
	reorder(id, index_of(get_layer(id).parent_id) + z)
	return true


func _reorder_within_family(id: int, to_index: int) -> void:
	var parent_id: int = get_layer(id).parent_id
	_order.erase(id)
	var parent_idx := _order.find(parent_id)
	if parent_idx == -1:
		_order.append(id)  # dangling parent -- shouldn't happen, keep id rather than drop it
		return
	var lo := parent_idx + 1
	var hi := lo + children_of(parent_id).size()
	_order.insert(clampi(to_index, lo, hi), id)


func _reorder_family_block(id: int, to_index: int) -> void:
	var block: Array[int] = [id]
	block.append_array(children_of(id))
	for bid in block:
		_order.erase(bid)
	to_index = _snap_to_family_boundary(clampi(to_index, 0, _order.size()))
	for i in block.size():
		_order.insert(to_index + i, block[i])


## Every top-level family's contiguous {start, len} span in the CURRENT `_order` -- valid only
## while every family is already contiguous, which every mutator here maintains.
func _family_blocks() -> Array:
	var out: Array = []
	var i := 0
	while i < _order.size():
		var pid := _order[i]
		if is_sub_layer(pid):
			i += 1  # dangling parent -- shouldn't happen once normalized, skip defensively
			continue
		var n := 1 + children_of(pid).size()
		out.append({"start": i, "len": n})
		i += n
	return out


## Snaps an absolute insertion index outward so it never lands inside another family's block --
## used by `_reorder_family_block` so a dragged top-level layer can't split an unrelated family.
func _snap_to_family_boundary(idx: int) -> int:
	for b in _family_blocks():
		var start: int = b["start"]
		var end: int = start + b["len"]
		if idx > start and idx < end:
			return start if idx - start <= end - idx else end
	return idx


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
	_normalize_family_contiguity()


## Repairs `_order` so every sub-layer sits directly above its parent -- a one-time defensive
## pass for a file saved before `reorder()` became family-aware (see `reorder`'s own doc comment),
## which could leave a parent and its children interleaved with unrelated layers. Rebuilds `_order`
## as each top-level layer (in its existing relative order) immediately followed by its own
## children (in THEIR existing relative order) -- a pure reshuffle, never drops or adds an id.
func _normalize_family_contiguity() -> void:
	var fixed: Array[int] = []
	var placed: Dictionary = {}
	for id in _order:
		if is_sub_layer(id):
			continue
		fixed.append(id)
		placed[id] = true
		for child_id in children_of(id):
			fixed.append(child_id)
			placed[child_id] = true
	for id in _order:
		if not placed.has(id):
			fixed.append(id)  # dangling parent_id -- keep, don't drop
	_order = fixed
