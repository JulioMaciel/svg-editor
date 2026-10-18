class_name LayerStore
extends RefCounted
## Ordered list of named layers. The position in `_order` IS the z-order (index 0 = bottom).
## Entities (edges/faces) reference a layer id; cascading entity removal on layer delete is the
## document's concern, not this store's.

## Deepest parent chain any walk follows. Real trees are 2-3 deep; this only ends a corrupt (cyclic) one.
const MAX_DEPTH: int = 64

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


## Adds a sub-layer of `parent_id`, inserted at the top of `parent_id`'s region (directly above its
## topmost child, or directly above `parent_id` itself if it has none yet) -- so a fresh sub-layer always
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
	_order.insert(_region_end(parent_id), id)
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
## `can_set_parent`. Placement mirrors `add_sub_layer`: lands at the top of `new_parent_id`'s region,
## i.e. the new topmost child.
##
## `new_parent_id == -1` un-nests a sub-layer into a top-level layer ("to root"). It lands at the top of
## the region it leaves -- the nearest spot that keeps every family together, so no layer outside that
## family changes its paint position (the former topmost child does not move at all).
func set_parent(id: int, new_parent_id: int) -> bool:
	if not can_set_parent(id, new_parent_id):
		return false
	var l := get_layer(id)
	var old_parent := l.parent_id
	_order.erase(id)
	l.parent_id = new_parent_id
	var family := old_parent if new_parent_id == -1 else new_parent_id
	if _order.has(family):
		_order.insert(_region_end(family), id)
	else:
		_order.append(id)  # dangling parent -- keep the layer rather than drop it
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
	var cur := id
	for _i in MAX_DEPTH:
		var l := get_layer(cur)
		if l == null or not l.visible:
			return false
		if l.parent_id == -1:
			return true
		cur = l.parent_id
	return false


func set_locked(id: int, v: bool) -> void:
	var l := get_layer(id)
	if l != null:
		l.locked = v


## Same cascading rule as `is_visible` -- a locked "head" locks "eye R"/"eye L" too, without
## touching either sub-layer's own stored `locked` flag.
func is_locked(id: int) -> bool:
	var cur := id
	for _i in MAX_DEPTH:
		var l := get_layer(cur)
		if l == null:
			return false
		if l.locked:
			return true
		if l.parent_id == -1:
			return false
		cur = l.parent_id
	return false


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
## drag-reorder can never split a family (nothing enforced this before -- a parent could be dragged
## above/below its own children, desyncing paint order from what the Layers panel's tree display implied;
## see DEVLOG): a sub-layer only reorders inside its own parent's region (a Z-index set on it,
## `set_stack_z`, is the one way out of it); a top-level layer carries its own sub-layers that sit in its
## region along with it as one unit, and that unit is snapped outward if it would otherwise land inside
## another layer's region.
func reorder(id: int, to_index: int) -> void:
	if not _order.has(id):
		return
	if is_sub_layer(id):
		_reorder_within_family(id, to_index)
	else:
		_reorder_family_block(id, to_index)


## A sub-layer's Z-index: its position in the WHOLE layer stack, 1 = bottom (painted first) ..
## `count()` = top. 0 for a top-level layer or an unknown id (only a sub-layer has one).
func stack_z(id: int) -> int:
	return _order.find(id) + 1 if is_sub_layer(id) else 0


## Whether `set_stack_z(id, z)` would change anything -- the ONE legality rule, shared by it and the
## Layers panel's Z-index menu: a sub-layer, `z` within 1..`count()`, and not the one it already has.
func can_set_stack_z(id: int, z: int) -> bool:
	return is_sub_layer(id) and z >= 1 and z <= _order.size() and z != stack_z(id)


## Moves sub-layer `id` to absolute stack position `z` (1 = bottom). Unlike `reorder` it may leave its
## parent's region: below its parent, or among another family's layers -- it stays listed under its parent
## in the panel, and its row says where it paints (`z<N>`). Refuses (false, no-op) per `can_set_stack_z`.
func set_stack_z(id: int, z: int) -> bool:
	if not can_set_stack_z(id, z):
		return false
	_order.erase(id)
	_order.insert(z - 1, id)
	return true


## One past the last `_order` entry of top-level layer `parent_id`'s REGION: the layer plus every
## sub-layer entry directly above it, up to the next top-level layer. A sub-layer may sit anywhere in the
## stack (`set_stack_z`), so a region can hold another family's sub-layer, and a layer's own sub-layer can
## sit outside its region; with none displaced the region is exactly the layer and its children.
## `parent_id` must be in `_order`.
func _region_end(parent_id: int) -> int:
	var i := _order.find(parent_id) + 1
	while i < _order.size() and is_sub_layer(_order[i]):
		i += 1
	return i


## `parent_id`'s own sub-layers that sit inside its region, bottom -> top (a displaced one is left out).
func _own_in_region(parent_id: int) -> Array[int]:
	var out: Array[int] = []
	var start := _order.find(parent_id)
	if start == -1:
		return out
	for i in range(start + 1, _region_end(parent_id)):
		if _layers[_order[i]].parent_id == parent_id:
			out.append(_order[i])
	return out


## A sub-layer reorders inside its parent's region (a drag-reorder, a duplicate); one that had been
## z-indexed out of it comes back in.
func _reorder_within_family(id: int, to_index: int) -> void:
	var parent_id: int = get_layer(id).parent_id
	_order.erase(id)
	var parent_idx := _order.find(parent_id)
	if parent_idx == -1:
		_order.append(id)  # dangling parent -- shouldn't happen, keep id rather than drop it
		return
	var lo := parent_idx + 1
	var hi := _region_end(parent_id)
	_order.insert(clampi(to_index, lo, hi), id)


## A top-level layer carries its OWN sub-layers that sit in its region; one z-indexed elsewhere stays put.
func _reorder_family_block(id: int, to_index: int) -> void:
	var block: Array[int] = [id]
	block.append_array(_own_in_region(id))
	for bid in block:
		_order.erase(bid)
	to_index = _snap_to_family_boundary(clampi(to_index, 0, _order.size()))
	for i in block.size():
		_order.insert(to_index + i, block[i])


## Every top-level layer's region as a {start, len} span of the CURRENT `_order` (see `_region_end`).
func _family_blocks() -> Array:
	var out: Array = []
	var i := 0
	while i < _order.size():
		var pid := _order[i]
		if is_sub_layer(pid):
			i += 1  # a sub-layer below every top-level layer (z-indexed there) -- in no region
			continue
		var end := _region_end(pid)
		out.append({"start": i, "len": end - i})
		i = end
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
	var broken := break_parent_cycles()
	if broken > 0:
		DebugLog.line("[io] layer parent cycle broken n=%d" % broken)


## Makes every layer whose parent chain loops back (a self-parent too) a root, so no walk up or down the tree can run away.
## `can_set_parent` already stops the app making one; this only meets a damaged file. Returns how many layers it re-rooted.
func break_parent_cycles() -> int:
	var fixed := 0
	for id in _order:
		var seen: Dictionary[int, bool] = {id: true}
		var cur := id
		while true:
			var l: LayerData = _layers[cur]
			var p := l.parent_id
			if p == -1 or not _layers.has(p):
				break
			if seen.has(p):
				l.parent_id = -1
				fixed += 1
				break
			seen[p] = true
			cur = p
	return fixed
