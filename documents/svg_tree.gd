class_name SvgTree
extends RefCounted
## The node store of an SVG asset -- the SVG kind's counterpart to the grid kind's four
## vertex/edge/face/layer stores rolled into one, because SVG has exactly one containment idea
## (an element inside a group) where the grid model has four separate ones.
##
## Ordering IS paint order, exactly as in an SVG document: depth-first over `_roots` in order, then
## each node's `children` in order, later = painted on top. That single rule replaces the grid
## model's LayerStore.order() + FaceStore z-order pair, and it is the order `draw_list()` emits --
## which both the canvas draw path and the atlas-bake flattener consume, so "what is on top" has
## exactly one answer (the same reason ExportBounds/StrokeBoundarySampler/CanvasView deliberately
## share one visible-face walk in the grid model).
##
## Unlike LayerStore, nesting is unlimited: SVG groups nest arbitrarily, and refusing that would
## mean rewriting an imported document's structure just to store it.

var _nodes: Dictionary[int, SvgNode] = {}
var _roots := PackedInt32Array()
var _next_id: int = 1


func has(id: int) -> bool:
	return _nodes.has(id)


## The node, or null for an unknown id -- same tolerant contract as FaceStore.get_face.
func get_node(id: int) -> SvgNode:
	return _nodes.get(id, null)


func size() -> int:
	return _nodes.size()


func is_empty() -> bool:
	return _nodes.is_empty()


## Whole-tree size, for the status bar (see StatusBar.set_model_counts). Counts every node
## including hidden ones -- `draw_list()` is the wrong source for this: it omits GROUP nodes
## entirely and skips a hidden subtree, both of which a "how big is this document" readout must
## still count. Returns {"nodes", "groups", "paths", "subpaths", "anchors"}.
func counts() -> Dictionary:
	var groups := 0
	var paths := 0
	var subpaths := 0
	var anchors := 0
	for id in _nodes:
		var n: SvgNode = _nodes[id]
		if n.kind == SvgNode.Kind.GROUP:
			groups += 1
		else:
			paths += 1
			subpaths += n.subpaths.size()
			for sp in n.subpaths:
				anchors += sp.size()
	return {"nodes": _nodes.size(), "groups": groups, "paths": paths,
		"subpaths": subpaths, "anchors": anchors}


func roots() -> PackedInt32Array:
	return _roots


func children_of(id: int) -> PackedInt32Array:
	var n := get_node(id)
	return n.children if n != null else PackedInt32Array()


## Every id in the store, in no particular order -- for whole-tree sweeps that do not care about
## paint order (id remapping, validation). Use `draw_list()` when order matters.
func ids() -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in _nodes:
		out.append(id)
	return out


## Creates a node under `parent_id` (-1 = a root), inserted at `index` (-1 = append, i.e. on top).
## Returns the new id.
func add(kind: int = SvgNode.Kind.PATH, parent_id: int = -1, index: int = -1) -> int:
	var id := _next_id
	_next_id += 1
	var n := SvgNode.new(id, kind, parent_id if _nodes.has(parent_id) else -1)
	_nodes[id] = n
	_insert_into_parent(id, n.parent_id, index)
	return id


## Removes `id` and its whole subtree. Returns every removed id (callers need it to drop selection
## entries and cached polygons for nodes that no longer exist).
func remove(id: int) -> PackedInt32Array:
	var n := get_node(id)
	if n == null:
		return PackedInt32Array()
	var removed := PackedInt32Array()
	_collect_subtree(id, removed)
	_detach(id)
	for rid in removed:
		_nodes.erase(rid)
	return removed


## Moves `id` under `new_parent` (-1 = a root) at `index`. No-op if `new_parent` is inside `id`'s own
## subtree, which would orphan the tree into a cycle.
func reparent(id: int, new_parent: int, index: int = -1) -> bool:
	var n := get_node(id)
	if n == null or id == new_parent:
		return false
	if new_parent != -1 and (not _nodes.has(new_parent) or is_ancestor_of(id, new_parent)):
		return false
	_detach(id)
	n.parent_id = new_parent
	_insert_into_parent(id, new_parent, index)
	return true


## Repositions `id` among its own siblings. `index` is clamped into range.
func move_to_index(id: int, index: int) -> bool:
	var n := get_node(id)
	if n == null:
		return false
	var parent := n.parent_id
	_detach(id)
	_insert_into_parent(id, parent, index)
	return true


func is_ancestor_of(id: int, maybe_descendant: int) -> bool:
	var cur := get_node(maybe_descendant)
	while cur != null and cur.parent_id != -1:
		if cur.parent_id == id:
			return true
		cur = get_node(cur.parent_id)
	return false


## `id`'s transform composed with every ancestor's, i.e. its own local space to document space.
func world_transform(id: int) -> Transform2D:
	var chain: Array[SvgNode] = []
	var cur := get_node(id)
	while cur != null:
		chain.append(cur)
		cur = get_node(cur.parent_id) if cur.parent_id != -1 else null
	var xf := Transform2D.IDENTITY
	for i in range(chain.size() - 1, -1, -1):
		xf = xf * chain[i].transform
	return xf


## Paint-order list of everything that actually draws: depth-first, roots in order, children in
## order, later = on top. Each entry is {"id": int, "xform": Transform2D, "opacity": float} with the
## transform and opacity already composed down from the root, so consumers never walk ancestors
## themselves. Groups are not emitted (they have no geometry) -- except a `needs_raster` one, which
## is emitted whole and not descended into, since the raster fallback bakes that subtree as a unit.
## Hidden nodes and their subtrees are skipped unless `include_hidden`.
## `clip` carries the accumulated clip-path region down the tree in WORLD space, intersected at each
## level, and `clipped` says whether any ancestor imposed one at all -- an empty `clip` means
## "unclipped" when `clipped` is false and "clipped away to nothing" when it is true. `clip_unit`
## drives how finely a curved clip shape is sampled.
func draw_list(include_hidden: bool = false, clip_unit: float = 64.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var no_clip: Array[PackedVector2Array] = []
	for root in _roots:
		_walk(root, Transform2D.IDENTITY, 1.0, include_hidden, out, no_clip, false, clip_unit)
	return out


## Copies every node of `other` in under `parent_id` (-1 = as new roots), minting fresh ids so the
## two trees' id spaces never collide, and preserving structure and order. Returns the new ids of
## whatever were `other`'s roots -- what a caller needs to select the freshly pasted content.
##
## Used by "paste SVG" into an already-open SVG asset. `other` is left untouched.
func graft(other: SvgTree, parent_id: int = -1) -> PackedInt32Array:
	var new_roots := PackedInt32Array()
	if other == null:
		return new_roots
	for root in other.roots():
		var made := _graft_subtree(other, root, parent_id)
		if made != -1:
			new_roots.append(made)
	return new_roots


func _graft_subtree(other: SvgTree, id: int, parent_id: int) -> int:
	var src := other.get_node(id)
	if src == null:
		return -1
	var copy := src.clone()
	copy.id = _next_id
	_next_id += 1
	copy.parent_id = parent_id
	copy.children = PackedInt32Array()  # rebuilt below from the source's own child order
	_nodes[copy.id] = copy
	_insert_into_parent(copy.id, parent_id, -1)
	for child in src.children:
		_graft_subtree(other, child, copy.id)
	return copy.id


func clear() -> void:
	_nodes.clear()
	_roots = PackedInt32Array()
	_next_id = 1


func _walk(id: int, xf: Transform2D, opacity: float, include_hidden: bool,
		out: Array[Dictionary], clip: Array[PackedVector2Array], clipped: bool,
		clip_unit: float) -> void:
	var n := get_node(id)
	if n == null:
		return
	if not n.visible and not include_hidden:
		return
	var world := xf * n.transform
	var alpha := opacity * n.opacity
	var node_clip := clip
	var node_clipped := clipped
	if n.has_clip():
		node_clip = _intersect_clips(clip, clipped, n.clip_polygons(world, clip_unit))
		node_clipped = true
	if n.needs_raster or not n.is_group():
		out.append({"id": id, "xform": world, "opacity": alpha,
			"clip": node_clip, "clipped": node_clipped})
		if n.needs_raster:
			return
	for child in n.children:
		_walk(child, world, alpha, include_hidden, out, node_clip, node_clipped, clip_unit)


## Intersection of the inherited clip with one node's own. `existing` is meaningful only when
## `had_clip`; before any ancestor clipped anything, "empty" means unbounded, not empty.
static func _intersect_clips(existing: Array[PackedVector2Array], had_clip: bool,
		own: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	if not had_clip:
		return own
	var out: Array[PackedVector2Array] = []
	for a in existing:
		for b in own:
			for piece in Geometry2D.intersect_polygons(a, b):
				out.append(piece)
	return out


func _insert_into_parent(id: int, parent_id: int, index: int) -> void:
	if parent_id == -1:
		_roots = _insert(_roots, id, index)
		return
	var p := get_node(parent_id)
	if p == null:
		_roots = _insert(_roots, id, index)
		return
	p.children = _insert(p.children, id, index)


## Unlinks `id` from whichever list currently holds it, leaving the node itself in `_nodes`.
func _detach(id: int) -> void:
	var n := get_node(id)
	if n == null:
		return
	if n.parent_id == -1:
		_roots = _erase(_roots, id)
		return
	var p := get_node(n.parent_id)
	if p != null:
		p.children = _erase(p.children, id)
	else:
		_roots = _erase(_roots, id)


func _collect_subtree(id: int, out: PackedInt32Array) -> void:
	var n := get_node(id)
	if n == null:
		return
	out.append(id)
	for child in n.children:
		_collect_subtree(child, out)


static func _insert(arr: PackedInt32Array, id: int, index: int) -> PackedInt32Array:
	var out := arr.duplicate()
	if index < 0 or index >= out.size():
		out.append(id)
	else:
		out.insert(index, id)
	return out


static func _erase(arr: PackedInt32Array, id: int) -> PackedInt32Array:
	var out := arr.duplicate()
	var at := out.find(id)
	if at != -1:
		out.remove_at(at)
	return out


func to_json() -> Dictionary:
	var items: Dictionary = {}
	for id in _nodes:
		items[str(id)] = (_nodes[id] as SvgNode).to_json()
	var roots: Array = []
	for r in _roots:
		roots.append(r)
	return {"next_id": _next_id, "items": items, "roots": roots}


## Rebuilds from JSON. `roots` and each node's own `children` carry the structure; `parent_id` is
## re-derived from them rather than trusted, so a hand-edited or partially-written file can never
## produce a node that its own parent does not list (which would make it invisible but still
## occupy ids). Any node reachable from neither is appended as a root instead of being dropped.
func from_json(d: Dictionary) -> void:
	clear()
	_next_id = int(d.get("next_id", 1))
	var items: Dictionary = d.get("items", {})
	for key in items:
		var id := int(key)
		var n := SvgNode.from_json(id, items[key])
		_nodes[id] = n
		_next_id = maxi(_next_id, id + 1)
	var raw_roots: Array = d.get("roots", [])
	for r in raw_roots:
		if _nodes.has(int(r)):
			_roots.append(int(r))
	_rebuild_links()


## Re-derives every parent_id by walking DOWN from the roots, dropping child ids that do not exist
## or have already been claimed, then re-rooting whatever the walk never reached. Deliberately a
## root-down traversal with a visited set rather than a single pass over `_nodes`: that makes the
## result acyclic BY CONSTRUCTION, and every other method here depends on that -- `world_transform`
## walks parent links upward with no depth guard, so a cycle surviving a corrupt or hand-edited file
## would hang the app rather than draw something wrong.
func _rebuild_links() -> void:
	var visited: Dictionary[int, bool] = {}
	var kept_roots := PackedInt32Array()
	for r in _roots:
		if _nodes.has(r) and not visited.has(r):
			kept_roots.append(r)
			_link_subtree(r, -1, visited)
	_roots = kept_roots
	# Anything the walk never reached (listed by nobody, or dropped as a duplicate/cycle) becomes a
	# root rather than being silently lost -- it still holds an id and real geometry.
	for id in _nodes:
		if not visited.has(id):
			_roots.append(id)
			_link_subtree(id, -1, visited)


func _link_subtree(id: int, parent_id: int, visited: Dictionary[int, bool]) -> void:
	visited[id] = true
	var n: SvgNode = _nodes[id]
	n.parent_id = parent_id
	var kept := PackedInt32Array()
	for child in n.children:
		if child != id and _nodes.has(child) and not visited.has(child):
			kept.append(child)
			_link_subtree(child, id, visited)
	n.children = kept
