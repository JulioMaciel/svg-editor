class_name SvgPicker
extends RefCounted
## Hit-testing for an SVG-model document: which node, or which anchor, sits under a world (grid-cell)
## point. The SVG counterpart of Picker, and deliberately much smaller -- there are no shared
## vertices or edges to disambiguate, only self-contained nodes stacked in paint order.
##
## Geometry comes from SvgFlatten.node_geometry, the same function the canvas draws from and the
## atlas bakes from, so "what you can click" is exactly "what you can see".

## Flatness unit for hit-test geometry. Independent of zoom on purpose: a pick must not become more
## or less accurate as the view scales, and this is fine enough that the error is far below the
## pick tolerance.
const PICK_UNIT := 64.0


## The topmost node whose painted area contains `world`, or -1. Walks the paint list backwards so
## the node drawn last (on top) wins, matching PolygonSdf.nearest_polygon_index and plain painter's
## semantics. Hidden subtrees are already excluded by draw_list; locked nodes are skipped here,
## which is what "locked" means -- still visible, not clickable.
static func node_at(tree: SvgTree, world: Vector2, include_locked: bool = false) -> int:
	if tree == null:
		return -1
	var list := tree.draw_list()
	for i in range(list.size() - 1, -1, -1):
		var entry: Dictionary = list[i]
		var id := int(entry["id"])
		var node := tree.get_node(id)
		if node == null or (node.locked and not include_locked):
			continue
		if _node_contains(node, entry["xform"], world,
				entry.get("clip", [] as Array[PackedVector2Array]), bool(entry.get("clipped", false))):
			return id
	return -1


## Every node whose bounding box lies wholly inside `rect` (world space) -- a marquee. Uses full
## containment rather than intersection so dragging a box across a crowded document does not sweep
## up everything it grazes.
static func nodes_in_rect(tree: SvgTree, rect: Rect2) -> PackedInt32Array:
	var out := PackedInt32Array()
	if tree == null:
		return out
	for entry in tree.draw_list():
		var id := int(entry["id"])
		var node := tree.get_node(id)
		if node == null or node.locked:
			continue
		var b := world_bounds(node, entry["xform"],
			entry.get("clip", [] as Array[PackedVector2Array]), bool(entry.get("clipped", false)))
		if b.size != Vector2.ZERO and rect.encloses(b):
			out.append(id)
	return out


## `node`'s painted extent in world space, stroke outline included. An empty Rect2 when it paints
## nothing.
static func world_bounds(node: SvgNode, xf: Transform2D,
		clip: Array[PackedVector2Array] = [], clipped: bool = false) -> Rect2:
	var geo := SvgFlatten.node_geometry(node, xf, 1.0, Vector2.ZERO, PICK_UNIT, clip, clipped)
	var polys: Array[PackedVector2Array] = geo["polygons"]
	var has := false
	var r := Rect2()
	for poly in polys:
		for p in poly:
			if has:
				r = r.expand(p)
			else:
				r = Rect2(p, Vector2.ZERO)
				has = true
	return r


## Union of `ids`' world bounds -- what a multi-node selection's gizmo spans.
static func selection_bounds(tree: SvgTree, ids: PackedInt32Array) -> Rect2:
	var has := false
	var r := Rect2()
	for id in ids:
		var node := tree.get_node(id)
		if node == null:
			continue
		var b := world_bounds(node, tree.world_transform(id))
		if b.size == Vector2.ZERO and b.position == Vector2.ZERO:
			continue
		if has:
			r = r.merge(b)
		else:
			r = b
			has = true
	return r


## The anchor of `node` nearest `world` within `tol`, as an SvgSelection anchor key, or -1. Anchors
## are compared in world space so the tolerance stays a real on-screen distance regardless of the
## node's own transform.
static func anchor_at(node: SvgNode, xf: Transform2D, world: Vector2, tol: float) -> int:
	if node == null:
		return -1
	var best := tol * tol
	var found := -1
	for s in node.subpaths.size():
		var sp := node.subpaths[s]
		for a in sp.size():
			var d := (xf * sp.anchors[a]).distance_squared_to(world)
			if d <= best:
				best = d
				found = SvgSelection.anchor_key(s, a)
	return found


## True when `world` falls inside anything `node` paints -- its fills (minus their holes) or its
## stroke outline. A hole is genuinely not part of the node, so clicking through the middle of a
## donut selects whatever is behind it, exactly as the bake and the canvas both render it.
static func _node_contains(node: SvgNode, xf: Transform2D, world: Vector2,
		clip: Array[PackedVector2Array] = [], clipped: bool = false) -> bool:
	var geo := SvgFlatten.node_geometry(node, xf, 1.0, Vector2.ZERO, PICK_UNIT, clip, clipped)
	var polys: Array[PackedVector2Array] = geo["polygons"]
	var holes: Array = geo["holes"]
	for i in polys.size():
		if polys[i].size() < 3 or not Geometry2D.is_point_in_polygon(world, polys[i]):
			continue
		var in_hole := false
		for hole: PackedVector2Array in (holes[i] as Array):
			if hole.size() >= 3 and Geometry2D.is_point_in_polygon(world, hole):
				in_hole = true
				break
		if not in_hole:
			return true
	return false
