class_name SvgFilter
extends RefCounted
## Pure, static filtering logic for the SVG toolbar's Filter panel -- narrows a scope of SvgTree node
## ids down to the ones matching a set of attribute criteria (fill/stroke colour, area, anchor
## count). No UI, no Settings, no document mutation: the same contract SvgMerge/SvgSimplify follow,
## so it is unit-testable without a shell and callable from ui/svg_filter_panel.gd through
## editor_shell.gd without either knowing about the other. See .claude/docs/SVG_ASSETS.md "Filter".
##
## `stats()` snapshots a scope once; `palette()`/`ranges()` summarize it for the panel's chips and
## slider bounds; `match_ids()` re-runs against a `Criteria` on every control change. The snapshot is
## deliberately NOT re-taken on every criteria tick -- only editor_shell re-stats, on a real model
## change (see `_after_svg_change`) -- so dragging a slider is pure Dictionary filtering, no tree walk.


## One filter clause set. Every array/range field empty/-1 means "no constraint on this axis" -- an
## all-default Criteria matches every row `stats()` returns.
class Criteria extends RefCounted:
	var fills: Array[Color] = []        ## empty = any fill colour; picked chip colours otherwise
	var strokes: Array[Color] = []      ## empty = any stroke colour
	var color_tolerance: float = SvgMerge.DEFAULT_COLOR_TOLERANCE
	var area_min: float = -1.0          ## cells^2, -1.0 = unbounded
	var area_max: float = -1.0
	var anchors_min: int = -1
	var anchors_max: int = -1
	var invert: bool = false            ## complement WITHIN the scope stats() was built from

	## GridFilter.Criteria.describe's twin -- same notation, SVG's own axes.
	func describe() -> String:
		var bits := PackedStringArray()
		if not fills.is_empty():
			bits.append("fill=" + GridFilter.hexes(fills))
		if not strokes.is_empty():
			bits.append("stroke=" + GridFilter.hexes(strokes))
		if not fills.is_empty() or not strokes.is_empty():
			bits.append("tol=" + DebugLog.num(color_tolerance))
		GridFilter.range_bit(bits, "area", area_min, area_max)
		GridFilter.range_bit(bits, "anchors", anchors_min, anchors_max)
		if invert:
			bits.append("invert")
		return "any" if bits.is_empty() else " ".join(bits)


## One row per PATH node in `scope` (or the whole tree when `scope` is empty), expanding any GROUP id
## in `scope` to its PATH descendants -- a group has no colour/area/anchor count of its own, and
## SvgTree.draw_list never emits one anyway (see its own doc comment). Hidden nodes are included
## (include_hidden=true) so a filter can find them too. Never mutates `tree`.
static func stats(tree: SvgTree, scope: PackedInt32Array = PackedInt32Array(),
		unit: float = SvgFlatten.DEFAULT_UNIT) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tree == null:
		return out
	var wanted: Dictionary[int, bool] = {}
	if not scope.is_empty():
		for id in scope:
			_collect_scope_ids(tree, id, wanted)
	for entry in tree.draw_list(true, unit):
		var id := int(entry["id"])
		if not scope.is_empty() and not wanted.has(id):
			continue
		var n := tree.get_node(id)
		# A GROUP (even a needs_raster one -- see SvgTree.draw_list's doc comment) has no fill/stroke/
		# area/anchors of its own; only a PATH is a filterable "shape".
		if n == null or n.kind != SvgNode.Kind.PATH:
			continue
		var xf: Transform2D = entry["xform"]
		var clip: Array[PackedVector2Array] = entry.get("clip", [] as Array[PackedVector2Array])
		var clipped := bool(entry.get("clipped", false))
		var anchor_count := 0
		for sp in n.subpaths:
			anchor_count += sp.size()
		out.append({
			"id": id,
			"node": n,
			"has_fill": n.has_fill(),
			"has_stroke": n.has_stroke(),
			"fill": n.fill,
			"stroke": n.stroke,
			"area": _node_area(n, xf, unit, clip, clipped),
			"bbox": SvgPicker.world_bounds(n, xf, clip, clipped),
			"anchors": anchor_count,
			"subpaths": n.subpaths.size(),
			"opacity": float(entry["opacity"]),
		})
	return out


static func _collect_scope_ids(tree: SvgTree, id: int, out: Dictionary[int, bool]) -> void:
	if not tree.has(id) or out.has(id):
		return
	out[id] = true
	for child in tree.children_of(id):
		_collect_scope_ids(tree, child, out)


## The node's FILLED area (fill minus its own holes), in cells^2 -- zero for a node with no fill.
## When the node has BOTH fill and stroke, clip is NOT applied (see the branch below): an accepted
## approximation for a UI filter's "roughly how big is this" reading, not the export bake's own math.
static func _node_area(n: SvgNode, xf: Transform2D, unit: float,
		clip: Array[PackedVector2Array], clipped: bool) -> float:
	if not n.has_fill():
		return 0.0
	if not n.has_stroke():
		# node_geometry emits fill-only geometry for a stroke-less node, clip already applied.
		var geo := SvgFlatten.node_geometry(n, xf, 1.0, Vector2.ZERO, unit, clip, clipped)
		return _polys_area(geo["polygons"], geo["holes"])
	# Fill AND stroke: node_geometry mixes both rings into one flat array with nothing marking which
	# entry is which, so re-derive just the fill rings the same way SvgFlatten._append_fill does.
	var rings: Array[PackedVector2Array] = []
	for sp in n.subpaths:
		var pts := sp.transformed(xf).sample(unit)
		if pts.size() >= 3:
			rings.append(pts)
	if rings.is_empty():
		return 0.0
	var classified := SvgFlatten.classify_rings(rings, n.fill_rule)
	return _polys_area(classified["outers"], classified["holes"])


static func _polys_area(polys: Array, holes: Array) -> float:
	var total := 0.0
	for i in polys.size():
		total += absf(SvgFlatten.signed_area(polys[i]))
		for hole: PackedVector2Array in (holes[i] as Array):
			total -= absf(SvgFlatten.signed_area(hole))
	return maxf(total, 0.0)


## Distinct colours across `rows[key]` ("fill" or "stroke"), restricted to rows that actually have
## one, clustered under `tolerance` the same greedy way SvgMerge groups fills -- each cluster anchors
## on its first member. Sorted by member count descending so the dominant colours chip first. Each
## entry: {color, count, ids}.
static func palette(rows: Array[Dictionary], key: String, tolerance: float) -> Array[Dictionary]:
	var has_key := "has_" + key
	var clusters: Array[Dictionary] = []
	for row in rows:
		if not bool(row.get(has_key, false)):
			continue
		var c: Color = row[key]
		var id := int(row["id"])
		var placed := false
		for cluster in clusters:
			var cluster_color: Color = cluster["color"]
			if SvgMerge.color_distance(cluster_color, c) < tolerance:
				(cluster["ids"] as Array[int]).append(id)
				placed = true
				break
		if not placed:
			clusters.append({"color": c, "ids": [id] as Array[int]})
	var result: Array[Dictionary] = []
	for cluster in clusters:
		result.append({
			"color": cluster["color"],
			"count": (cluster["ids"] as Array[int]).size(),
			"ids": cluster["ids"],
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["count"]) > int(b["count"]))
	return result


## The scope's own area/anchor span, for seeding the panel's sliders. Zeroed for an empty scope.
static func ranges(rows: Array[Dictionary]) -> Dictionary:
	if rows.is_empty():
		return {"area_min": 0.0, "area_max": 0.0, "anchors_min": 0, "anchors_max": 0}
	var area_min := INF
	var area_max := 0.0
	var anchors_min := -1
	var anchors_max := 0
	for row in rows:
		var a := float(row["area"])
		area_min = minf(area_min, a)
		area_max = maxf(area_max, a)
		var ac := int(row["anchors"])
		anchors_min = ac if anchors_min == -1 else mini(anchors_min, ac)
		anchors_max = maxi(anchors_max, ac)
	return {"area_min": area_min, "area_max": area_max, "anchors_min": anchors_min, "anchors_max": anchors_max}


## Ids from `rows` matching every active clause in `c`, ANDed; `c.invert` returns the complement
## WITHIN `rows` (never outside it -- `rows` is already the pinned scope, see the class doc comment).
static func match_ids(rows: Array[Dictionary], c: Criteria) -> PackedInt32Array:
	var out := PackedInt32Array()
	for row in rows:
		if _row_matches(row, c) != c.invert:
			out.append(int(row["id"]))
	return out


static func _row_matches(row: Dictionary, c: Criteria) -> bool:
	if not c.fills.is_empty():
		var fill: Color = row["fill"]
		if not bool(row["has_fill"]) or not _color_in(fill, c.fills, c.color_tolerance):
			return false
	if not c.strokes.is_empty():
		var stroke: Color = row["stroke"]
		if not bool(row["has_stroke"]) or not _color_in(stroke, c.strokes, c.color_tolerance):
			return false
	if c.area_min >= 0.0 and float(row["area"]) < c.area_min:
		return false
	if c.area_max >= 0.0 and float(row["area"]) > c.area_max:
		return false
	if c.anchors_min >= 0 and int(row["anchors"]) < c.anchors_min:
		return false
	if c.anchors_max >= 0 and int(row["anchors"]) > c.anchors_max:
		return false
	return true


static func _color_in(c: Color, palette_colors: Array[Color], tolerance: float) -> bool:
	for p in palette_colors:
		if SvgMerge.color_distance(c, p) < tolerance:
			return true
	return false
