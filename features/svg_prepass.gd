class_name SvgPrepass
extends RefCounted
## The SVG-side pre-pass of the SVG -> grid conversion (`SvgGridPipeline.run`, on a clone): drops only
## what cannot change the picture -- degenerate geometry and fully-hidden shapes. Pure static logic, a
## sibling of SvgFlatten/SvgToGrid -- no UI, no Settings, no store. See .claude/docs/SVG_ASSETS.md
## "The pipeline".
##
## NOT an optimizer. Nothing here reduces anchors or restructures the tree: optimizing is done on the
## converted grid asset with its own previewed, undoable tools (Simplify, the Filter panel, Fit
## Canvas), and the SVG kind has no optimizing tools of its own (user rule, 2026-09-28). Groups are
## left alone on purpose -- a group is what becomes a named LAYER -- and a PATH this pass empties stays
## in the tree, converting to nothing.
##
## PASS ORDER is degenerate -> hidden shapes: the hidden pass must not count a degenerate sliver as
## cover, nor spend its O(n^2) work on one.

const SAMPLE_UNIT := 64.0
## Same value as ShaderCodegen.EPSILON -- the hidden-shapes pass's "opaque enough to fully cover" gate.
const ALPHA_EPSILON := 0.02
## Above this many drawn nodes, the hidden-shapes pass (the only O(n^2)-shaped one here) is skipped
## with a warning rather than run unbounded.
const HIDDEN_PASS_NODE_LIMIT := 600
## Interior sample points per region the hidden pass tries before any Clipper work -- see
## `_fully_covered`.
const WITNESS_COUNT := 8


## Mutates `tree` in place. Returns {"nodes", "nodes_after", "warnings"}.
static func run(tree: SvgTree, px_per_cell: int) -> Dictionary:
	var warnings: Array[String] = []
	if tree == null:
		return {"nodes": 0, "nodes_after": 0, "warnings": warnings}
	var before := tree.size()
	_degenerate_pass(tree, px_per_cell)
	_hidden_pass(tree, warnings)
	return {"nodes": before, "nodes_after": tree.size(), "warnings": warnings}


# --- Degenerate geometry -------------------------------------------------------------------------

## Collapses anchors closer together than one export pixel, drops a subpath too small to matter, and
## empties a PATH that can never paint anything. Skips `locked` nodes as mutation targets.
static func _degenerate_pass(tree: SvgTree, px_per_cell: int) -> void:
	for id in tree.ids():
		var n := tree.get_node(id)
		if n == null or n.kind != SvgNode.Kind.PATH or n.locked:
			continue
		# A fill_none node with no stroke can never paint anything, regardless of what its subpaths
		# look like -- a node-level check, not a per-subpath one: a fill_none/strokeless node's
		# subpaths need not be individually degenerate for the WHOLE node to be dead weight.
		if n.fill_none and not n.has_stroke():
			n.subpaths = []
			continue
		var local_tol := _local_tolerance(tree, id, px_per_cell)
		var stroked := n.has_stroke()
		var kept: Array[SvgSubpath] = []
		for sp in n.subpaths:
			_collapse_coincident(sp, local_tol)
			if sp.size() < 2:
				continue
			if sp.closed and sp.size() < 3 and sp.is_straight():
				continue  # a 2-anchor straight closed subpath encloses no area
			# A sub-pixel closed subpath is degenerate for a FILL -- but a stroked node still paints
			# a visible dot there, so this shrink-to-nothing test only applies unstroked.
			if sp.closed and not stroked:
				var area := absf(SvgFlatten.signed_area(sp.sample(SAMPLE_UNIT)))
				if area <= local_tol * local_tol:
					continue
			kept.append(sp)
		if kept.size() != n.subpaths.size():
			n.subpaths = kept


## One export pixel in the node's LOCAL space, converted from its own world scale -- a node inside a
## 100x-scaled group needs a 100x smaller local tolerance to move the same amount on screen.
static func _local_tolerance(tree: SvgTree, id: int, px_per_cell: int) -> float:
	var scale := SvgFlatten.transform_scale(tree.world_transform(id))
	if scale < 1e-6:
		scale = 1e-6
	return (1.0 / float(maxi(px_per_cell, 1))) / scale


## Folds anchor `j` into its neighbour `i` when they sit within `tol` of each other AND the segment
## between them is itself degenerate (both handles short) -- a real cusp/loop is left alone even if
## its anchors happen to be close together. The survivor keeps its own in_handle and takes the
## departing anchor's out_handle, so the curve's outward tangent on the far side is preserved.
static func _collapse_coincident(sp: SvgSubpath, tol: float) -> void:
	var min_n := 3 if sp.closed else 2
	var i := 0
	while sp.anchors.size() > min_n and i < sp.anchors.size():
		var n := sp.anchors.size()
		var j := i + 1
		if j >= n:
			if not sp.closed:
				break  # open subpath -- no wraparound segment to fold across
			j = 0
		if j == i:
			break
		var seg_degenerate := sp.out_handles[i].length() <= tol and sp.in_handles[j].length() <= tol
		if seg_degenerate and sp.anchors[i].distance_to(sp.anchors[j]) <= tol:
			sp.out_handles[i] = sp.out_handles[j]
			sp.anchors.remove_at(j)
			sp.in_handles.remove_at(j)
			sp.out_handles.remove_at(j)
			if j < i:
				i -= 1
			continue
		i += 1


# --- Fully-hidden shapes -------------------------------------------------------------------------

## Removes a PATH whose whole painted area is covered by opaque, flat-filled geometry painted ABOVE
## it. Skipped entirely, with a warning, when the tree contains any `needs_raster` node (it carries no
## geometry, so it can be proven neither a safe coverer nor a hidden coveree) or when the drawn-node
## count exceeds HIDDEN_PASS_NODE_LIMIT. Never removes a `locked` or `tint_target` node.
static func _hidden_pass(tree: SvgTree, warnings: Array[String]) -> void:
	for id in tree.ids():
		var n := tree.get_node(id)
		if n != null and n.needs_raster:
			warnings.append("hidden-shape pass skipped: the document contains a needs_raster node")
			return

	var snap := _snapshot(tree, SAMPLE_UNIT)
	if snap.size() > HIDDEN_PASS_NODE_LIMIT:
		warnings.append("hidden-shape pass skipped: %d drawn nodes exceeds the %d limit" %
			[snap.size(), HIDDEN_PASS_NODE_LIMIT])
		return

	var to_remove: Array[int] = []
	for i in snap.size():
		var e := snap[i]
		var n: SvgNode = e["node"]
		if n == null or n.kind != SvgNode.Kind.PATH:
			continue
		if n.locked or n.tint_target:
			continue
		if (e["region"] as Array).is_empty():
			continue  # nothing painted at all -- the degenerate pass's job, not this one
		if _fully_covered(snap, i):
			to_remove.append(int(e["id"]))

	for id in to_remove:
		tree.remove(id)


## True when every piece of snap[i]'s own occupied region is clipped away entirely by the union of
## opaque, flat coverers painted ABOVE it in paint order.
##
## Regions carry their holes (RegionBool) and every subtraction goes through RegionBool.difference.
## A coverer's holes are exactly what lets the shapes under it show through. The old ring-by-ring
## `Geometry2D.clip_polygons` loop got a hole back as a separate ring and used it as SOLID cover, so a
## holed coverer acted as its bare silhouette. On a traced illustration (one black outline node with a
## hole per colour region, every fill underneath) that removed 31 of 36 nodes -- every colour fill --
## and left only the line art (2026-09-23).
##
## Doing that right must not KEYHOLE the coverer. Bridging a 78-hole outline is ~0.4 s (56 s for the
## whole pass when paid per shape underneath), and every chained cut against a ring that big was one
## more chance to misread Clipper's output -- RegionBool's old depth classification filled one of
## maga3's 55-cell holes back in (fixed in RegionBool.classify), and a coverer filled in like that
## here deletes a visible shape. So: a shape any of whose interior witness points
## (`_witnesses`) lies outside every coverer is visibly NOT covered (a native point verdict that
## settles the common case, a fill showing through a window, with no Clipper call); otherwise each
## coverer region is subtracted as (piece - its OUTER) + (piece inside each of its HOLES), native
## single-ring ops against the coverer, where only the small remaining pieces are ever keyholed.
static func _fully_covered(snap: Array[Dictionary], i: int) -> bool:
	var my_bbox: Rect2 = snap[i]["bbox"]
	var coverers: Array[int] = []
	for j in range(i + 1, snap.size()):
		var ce := snap[j]
		if _is_opaque_flat(ce) and (ce["bbox"] as Rect2).intersects(my_bbox):
			coverers.append(j)
	if coverers.is_empty():
		return false
	for p in _witnesses(snap[i]["region"] as Array[Dictionary]):
		var covered := false
		for j in coverers:
			if _point_in_regions(p, snap[j]["region"] as Array[Dictionary]):
				covered = true
				break
		if not covered:
			return false

	var remaining: Array[Dictionary] = (snap[i]["region"] as Array[Dictionary]).duplicate()
	for j in coverers:
		if remaining.is_empty():
			return true
		for cover: Dictionary in (snap[j]["region"] as Array[Dictionary]):
			remaining = _minus_region(remaining, cover)
	return remaining.is_empty()


## `pieces` with `cover` (an outer ring plus its holes) removed, WITHOUT keyholing `cover`: what is
## left is each piece minus the cover's outer, plus each piece's share of every cover hole (the part
## still visible through that window). Holes are disjoint, so the pieces never double up.
static func _minus_region(pieces: Array[Dictionary], cover: Dictionary) -> Array[Dictionary]:
	var outer: PackedVector2Array = cover["outer"]
	var c_box := RegionBool.bbox(outer)
	var outer_cut: Array[Dictionary] = [RegionBool.make(outer)]
	var out: Array[Dictionary] = []
	for piece in pieces:
		var p_box := RegionBool.bbox(piece["outer"])
		if not c_box.intersects(p_box, true):
			out.append(piece)
			continue
		out.append_array(RegionBool.difference([piece], outer_cut))
		var key := PackedVector2Array()
		for h: PackedVector2Array in (cover["holes"] as Array):
			if not RegionBool.bbox(h).intersects(p_box, true):
				continue
			if key.is_empty():
				key = RegionBool.keyhole(piece)
			out.append_array(RegionBool.classify(Geometry2D.intersect_polygons(key, h)))
	return out


## Up to WITNESS_COUNT points strictly inside `regions` (inside an outer, outside its holes): the
## centroids of each outer ring's largest triangles. Only interior points qualify -- a boundary vertex
## sitting exactly on a coverer's edge (two identical stacked shapes) would read as uncovered.
static func _witnesses(regions: Array[Dictionary]) -> PackedVector2Array:
	var out := PackedVector2Array()
	for r in regions:
		var outer: PackedVector2Array = r["outer"]
		var tri := Geometry2D.triangulate_polygon(outer)
		if tri.is_empty():
			continue
		var order: Array[Vector2] = []  # (area, first index) -- sorted largest first
		for t in range(0, tri.size(), 3):
			var a := outer[tri[t]]
			var b := outer[tri[t + 1]]
			var c := outer[tri[t + 2]]
			order.append(Vector2(absf((b - a).cross(c - a)), float(t)))
		order.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x > y.x)
		for k in mini(order.size(), WITNESS_COUNT):
			var t := int(order[k].y)
			var p := (outer[tri[t]] + outer[tri[t + 1]] + outer[tri[t + 2]]) / 3.0
			var in_hole := false
			for h: PackedVector2Array in (r["holes"] as Array):
				if Geometry2D.is_point_in_polygon(p, h):
					in_hole = true
					break
			if not in_hole:
				out.append(p)
	return out


static func _point_in_regions(p: Vector2, regions: Array[Dictionary]) -> bool:
	for r in regions:
		if not Geometry2D.is_point_in_polygon(p, r["outer"]):
			continue
		var in_hole := false
		for h: PackedVector2Array in (r["holes"] as Array):
			if Geometry2D.is_point_in_polygon(p, h):
				in_hole = true
				break
		if not in_hole:
			return true
	return false


## Whether `entry` hides what lies under its region. The region is everything `node_geometry` draws
## -- the stroke band included -- so a stroke must be as opaque as the fill: a translucent stroke
## counted as cover deleted a shape still showing through it.
static func _is_opaque_flat(entry: Dictionary) -> bool:
	var n: SvgNode = entry["node"]
	if n == null or n.gradient != null or not n.has_fill():
		return false
	var opacity := float(entry["opacity"])
	if n.fill.a * opacity < 1.0 - ALPHA_EPSILON:
		return false
	return not n.has_stroke() or n.stroke.a * opacity >= 1.0 - ALPHA_EPSILON


## One entry per node actually drawn, each carrying its already-clipped, hole-subtracted occupied
## region.
static func _snapshot(tree: SvgTree, unit: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in tree.draw_list(false, unit):
		var id := int(entry["id"])
		var n := tree.get_node(id)
		var clip: Array[PackedVector2Array] = entry.get("clip", [] as Array[PackedVector2Array])
		var clipped := bool(entry.get("clipped", false))
		var region: Array[Dictionary] = []
		var bbox := Rect2()
		if n != null and not n.needs_raster:
			var g := SvgFlatten.node_geometry(n, entry["xform"], float(entry["opacity"]),
				Vector2.ZERO, unit, clip, clipped)
			region = _occupied_regions(g["polygons"], g["holes"])
			bbox = _bbox_of(region)
		out.append({"id": id, "node": n, "opacity": float(entry["opacity"]),
			"region": region, "bbox": bbox})
	return out


## One RegionBool region per drawn polygon, its own holes kept as holes (never split into solid rings
## -- see `_fully_covered`).
static func _occupied_regions(polys: Array[PackedVector2Array], holes: Array[Array]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in polys.size():
		if polys[i].size() < 3:
			continue
		var hs: Array[PackedVector2Array] = []
		if i < holes.size():
			for h: PackedVector2Array in (holes[i] as Array):
				if h.size() >= 3:
					hs.append(h)
		out.append(RegionBool.make(polys[i], hs))
	return out


static func _bbox_of(regions: Array[Dictionary]) -> Rect2:
	var has := false
	var r := Rect2()
	for region in regions:
		for p: Vector2 in (region["outer"] as PackedVector2Array):
			if has:
				r = r.expand(p)
			else:
				r = Rect2(p, Vector2.ZERO)
				has = true
	return r
