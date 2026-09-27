class_name SvgSimplify
extends RefCounted
## Tolerance-driven cleanup of an SVG tree: structure, degenerate geometry, lossy anchor reduction,
## and fully-hidden shapes. Pure static logic, a sibling of SvgFlatten/SvgToGrid/SvgMerge -- no UI,
## no Settings, no store. See .claude/docs/SVG_ASSETS.md "Merge, Weld and Simplify".
##
## `preview()` is literally `run()` against a round-tripped clone (`SvgTree.from_json(tree.to_json
## ())`), discarded -- one implementation, so what the dialog promises and what the button does can
## never drift apart. A JSON round trip (rather than a field-by-field clone) is deliberate: this is
## the exact same serialization AssetDocument.snapshot() already uses for the whole document, so
## whatever fidelity loss it has (colour quantized to 8-bit hex, per SvgNode.to_json) is identical to
## what a real save/reload already does -- nothing preview() risks that the rest of the app doesn't.
##
## PASS ORDER is structure -> degenerate -> anchor reduction -> hidden shapes -> structure again. The
## second structure pass is deliberately just a re-run of the first (idempotent on an already-clean
## tree): degenerate geometry can empty out a PATH entirely, and the hidden-shapes pass removes nodes
## outright, either of which can leave behind an empty or now-single-child GROUP that only a structure
## pass catches.

const SAMPLE_UNIT := 64.0
const DEFAULT_TOLERANCE_TEXELS := 0.25
## Same value as ShaderCodegen.EPSILON / SvgMerge.COLOR_EPSILON -- reused here for the hidden-shapes
## pass's "opaque enough to fully cover" gate.
const ALPHA_EPSILON := 0.02
## Above this many drawn nodes, the hidden-shapes pass (the only O(n^2)-shaped one here) is skipped
## with a warning rather than run unbounded.
const HIDDEN_PASS_NODE_LIMIT := 600
## Interior sample points per region the hidden pass tries before any Clipper work -- see
## `_fully_covered`.
const WITNESS_COUNT := 8


## Which passes to run, and the anchor-reduction tolerance. All four passes default on.
class Options extends RefCounted:
	var structure := true
	var degenerate := true
	var reduce_anchors := true
	var drop_hidden := true
	## Exported texels -- converted to a per-node LOCAL tolerance by local_tolerance, since a node
	## inside a heavily scaled group needs a proportionally smaller local tolerance to move the same
	## amount on screen.
	var tolerance_texels := DEFAULT_TOLERANCE_TEXELS

	## `tol=0.5 passes=structure,degenerate,...` -- the session-log text
	## (.claude/docs/SESSION_LOG.md "Line style").
	func describe() -> String:
		var passes := PackedStringArray()
		if structure:
			passes.append("structure")
		if degenerate:
			passes.append("degenerate")
		if reduce_anchors:
			passes.append("reduce_anchors")
		if drop_hidden:
			passes.append("drop_hidden")
		return "tol=%s passes=%s" % [DebugLog.num(tolerance_texels), ",".join(passes) if not passes.is_empty() else "-"]


## Counts what `run()` would change, without mutating `tree` -- backs the dialog's live readout.
## Just `preview_tree()`'s report half; see that function when the simplified geometry itself (not
## just its counts) is also needed, e.g. to actually DRAW the result before committing.
static func preview(tree: SvgTree, scope: PackedInt32Array, px_per_cell: int,
		opts: Options) -> Dictionary:
	return preview_tree(tree, scope, px_per_cell, opts)["report"]


## `run()` against a round-tripped clone, returning BOTH the report and the simplified tree itself
## -- the canvas-preview counterpart of `preview()`, which runs the identical clone and then
## discards the geometry. One implementation underneath either way, so what a caller draws can
## never drift from what `run()` would actually commit. Returns {"tree": SvgTree, "report":
## Dictionary}; `tree` is null and `report` is the empty report when `tree` (the argument) is null.
static func preview_tree(tree: SvgTree, scope: PackedInt32Array, px_per_cell: int,
		opts: Options) -> Dictionary:
	if tree == null:
		return {"tree": null, "report": _empty_report()}
	var clone := SvgTree.new()
	clone.from_json(tree.to_json())
	var rep := run(clone, scope, px_per_cell, opts)
	return {"tree": clone, "report": rep}


## Mutates `tree` in place. `scope` empty means the whole tree; a scoped node's whole subtree is
## included. Returns {"nodes","subpaths","anchors","nodes_after","subpaths_after","anchors_after",
## "warnings","changed"}.
static func run(tree: SvgTree, scope: PackedInt32Array, px_per_cell: int,
		opts: Options) -> Dictionary:
	if tree == null or opts == null:
		return _empty_report()
	var scope_ids := _expand_scope(tree, scope)
	var before := _counts(tree, scope_ids)
	var warnings: Array[String] = []
	var changed := false
	if opts.structure:
		changed = _structure_pass(tree, scope_ids) or changed
	if opts.degenerate:
		changed = _degenerate_pass(tree, scope_ids, px_per_cell) or changed
	if opts.reduce_anchors:
		changed = _reduce_pass(tree, scope_ids, px_per_cell, opts.tolerance_texels) or changed
	if opts.drop_hidden:
		changed = _hidden_pass(tree, scope_ids, warnings) or changed
	if opts.structure:
		changed = _structure_pass(tree, scope_ids) or changed  # catches groups/paths just emptied
	var after := _counts(tree, scope_ids)
	return {
		"nodes": before["nodes"], "subpaths": before["subpaths"], "anchors": before["anchors"],
		"nodes_after": after["nodes"], "subpaths_after": after["subpaths"],
		"anchors_after": after["anchors"], "warnings": warnings, "changed": changed,
	}


static func summary_line(report: Dictionary) -> String:
	if not bool(report.get("changed", false)):
		return "Simplify: nothing to simplify"
	return "Simplified: %d -> %d nodes, %d -> %d anchors" % [
		int(report.get("nodes", 0)), int(report.get("nodes_after", 0)),
		int(report.get("anchors", 0)), int(report.get("anchors_after", 0))]


static func _empty_report() -> Dictionary:
	return {"nodes": 0, "subpaths": 0, "anchors": 0, "nodes_after": 0, "subpaths_after": 0,
		"anchors_after": 0, "warnings": [] as Array[String], "changed": false}


## The selection ids plus every descendant; empty selection expands to every id in the tree -- the
## same "act on the selection, or on everything" contract SvgMerge follows.
static func _expand_scope(tree: SvgTree, scope: PackedInt32Array) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	if scope.is_empty():
		for id in tree.ids():
			out[id] = true
		return out
	var stack: Array[int] = []
	for s in scope:
		stack.append(s)
	while not stack.is_empty():
		var id: int = stack.pop_back()
		if out.has(id):
			continue
		out[id] = true
		for c in tree.children_of(id):
			stack.append(c)
	return out


static func _counts(tree: SvgTree, scope: Dictionary[int, bool]) -> Dictionary:
	var nodes := 0
	var subpaths := 0
	var anchors := 0
	for id in tree.ids():
		if not scope.has(id):
			continue
		nodes += 1
		var n := tree.get_node(id)
		if n != null and n.kind == SvgNode.Kind.PATH:
			subpaths += n.subpaths.size()
			for sp in n.subpaths:
				anchors += sp.size()
	return {"nodes": nodes, "subpaths": subpaths, "anchors": anchors}


# --- Pass 1: structure ------------------------------------------------------------------------

## Removes a scoped PATH with no subpaths and a scoped GROUP with no children (bottom-up, so a chain
## of now-empty ancestor groups collapses in one sweep), collapses a scoped GROUP with exactly one
## child into its parent, and folds a near-identity transform to the literal identity. Never touches
## a `needs_raster` node.
static func _structure_pass(tree: SvgTree, scope: Dictionary[int, bool]) -> bool:
	var changed := false
	var ids := tree.ids()
	var depth: Dictionary[int, int] = {}
	var order: Array[int] = []
	for id in ids:
		depth[id] = _depth(tree, id)
		order.append(id)
	order.sort_custom(func(a: int, b: int) -> bool: return depth[a] > depth[b])

	for id in order:
		if not tree.has(id) or not scope.has(id):
			continue
		var n := tree.get_node(id)
		if n == null or n.needs_raster:
			continue
		if n.kind == SvgNode.Kind.PATH:
			if n.subpaths.is_empty():
				tree.remove(id)
				changed = true
			continue
		# GROUP
		if n.children.is_empty():
			tree.remove(id)
			changed = true
			continue
		if n.children.size() == 1 and _can_collapse(n):
			var only := n.children[0]
			var child := tree.get_node(only)
			if child != null:
				child.transform = n.transform * child.transform
				child.opacity = n.opacity * child.opacity
				if child.name.is_empty():
					child.name = n.name
				var siblings := tree.children_of(n.parent_id) if n.parent_id != -1 else tree.roots()
				var at := siblings.find(id)
				tree.reparent(only, n.parent_id, at)
				tree.remove(id)
				changed = true

	for id in tree.ids():
		if not scope.has(id):
			continue
		var n := tree.get_node(id)
		if n != null and n.transform != Transform2D.IDENTITY and n.transform.is_equal_approx(Transform2D.IDENTITY):
			n.transform = Transform2D.IDENTITY
			changed = true
	return changed


## A GROUP with a clip of its own has nowhere to put it on the child (the clip is in the GROUP's own
## space); a `needs_raster` group is a raster unit, never descended into; a HIDDEN group must stay a
## no-op if collapsed -- collapsing it would make its lone child appear. Opacity does NOT need a
## refusal: draw_list multiplies opacity down the tree, so `child.opacity = group.opacity *
## child.opacity` (done by the caller) is exactly equivalent, never merely approximate.
static func _can_collapse(g: SvgNode) -> bool:
	return not g.has_clip() and not g.needs_raster and g.visible


# --- Pass 2: degenerate geometry ---------------------------------------------------------------

## Collapses anchors closer together than the local tolerance, drops a subpath too small to matter,
## and drops a PATH left with nothing left to paint. Skips `locked` nodes as mutation targets.
static func _degenerate_pass(tree: SvgTree, scope: Dictionary[int, bool], px_per_cell: int) -> bool:
	var changed := false
	for id in tree.ids():
		if not scope.has(id):
			continue
		var n := tree.get_node(id)
		if n == null or n.kind != SvgNode.Kind.PATH or n.locked:
			continue
		# A fill_none node with no stroke can never paint anything, regardless of what its
		# subpaths look like -- clear them outright so the follow-up structure pass removes the
		# now-empty PATH, the same "drop a PATH left with nothing left to paint" the class doc
		# promises. This is a node-level check, not a per-subpath one: a fill_none/strokeless node's
		# subpaths need not be individually degenerate for the WHOLE node to be dead weight.
		if n.fill_none and not n.has_stroke():
			if not n.subpaths.is_empty():
				n.subpaths = []
				changed = true
			continue
		var local_tol := local_tolerance(tree, id, px_per_cell, 1.0)
		var stroked := n.has_stroke()
		var kept: Array[SvgSubpath] = []
		for sp in n.subpaths:
			if _collapse_coincident(sp, local_tol):
				changed = true
			if sp.size() < 2:
				changed = true
				continue
			if sp.closed and sp.size() < 3 and sp.is_straight():
				changed = true  # a 2-anchor straight closed subpath encloses no area
				continue
			# A sub-pixel closed subpath is degenerate for a FILL -- but a stroked node still paints
			# a visible dot there, so this shrink-to-nothing test only applies unstroked.
			if sp.closed and not stroked:
				var area := absf(_signed_area(sp.sample(SAMPLE_UNIT)))
				if area <= local_tol * local_tol:
					changed = true
					continue
			kept.append(sp)
		if kept.size() != n.subpaths.size():
			n.subpaths = kept
	return changed


## Half a texel's worth of local-space slack, converted from the node's own world scale -- a node
## inside a 100x-scaled group needs a 100x smaller local tolerance to move the same amount on screen.
## `texels` lets the anchor-reduction pass reuse this with the user's own slider value; the
## degenerate pass always uses a fixed, conservative 1-texel worth since it has no slider of its own.
static func local_tolerance(tree: SvgTree, id: int, px_per_cell: int, texels: float) -> float:
	var scale := SvgFlatten.transform_scale(tree.world_transform(id))
	if scale < 1e-6:
		scale = 1e-6
	return (texels / float(maxi(px_per_cell, 1))) / scale


static func _signed_area(poly: PackedVector2Array) -> float:
	var area := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


## Folds anchor `j` into its neighbour `i` when they sit within `tol` of each other AND the segment
## between them is itself degenerate (both handles short) -- a real cusp/loop is left alone even if
## its anchors happen to be close together. The survivor keeps its own in_handle and takes the
## departing anchor's out_handle, so the curve's outward tangent on the far side is preserved.
static func _collapse_coincident(sp: SvgSubpath, tol: float) -> bool:
	var changed := false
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
			changed = true
			if j < i:
				i -= 1
			continue
		i += 1
	return changed


# --- Pass 3: anchor reduction (lossy) ------------------------------------------------------------

static func _reduce_pass(tree: SvgTree, scope: Dictionary[int, bool], px_per_cell: int,
		tolerance_texels: float) -> bool:
	var changed := false
	for id in tree.ids():
		if not scope.has(id):
			continue
		var n := tree.get_node(id)
		if n == null or n.kind != SvgNode.Kind.PATH or n.locked:
			continue
		var local_tol := local_tolerance(tree, id, px_per_cell, tolerance_texels)
		if local_tol <= 0.0:
			continue
		for sp in n.subpaths:
			if _reduce_subpath(sp, local_tol):
				changed = true
	return changed


## Thin wrapper over the shared reducer -- writes its result back onto `sp` in place and reports
## whether anything was removed. The algorithm itself lives in `features/anchor_reduce.gd`, shared
## with the grid kind's own ShapeSimplify (see .claude/docs/SIMPLIFY.md); this pass has no pinned
## anchors, so it always passes an empty pin set.
static func _reduce_subpath(sp: SvgSubpath, tol: float) -> bool:
	var res := AnchorReduce.reduce(sp, tol)
	if not bool(res["changed"]):
		return false
	var keep: PackedInt32Array = res["keep"]
	var new_anchors := PackedVector2Array()
	for i in keep:
		new_anchors.append(sp.anchors[int(i)])
	sp.anchors = new_anchors
	sp.in_handles = res["in_handles"]
	sp.out_handles = res["out_handles"]
	return true


# --- Pass 4: drop fully-hidden shapes ------------------------------------------------------------

## Removes a scoped PATH whose whole painted area is covered by opaque, flat-filled geometry painted
## ABOVE it. Skipped entirely, with a warning, when the tree contains any `needs_raster` node (it
## carries no geometry, so it can be proven neither a safe coverer nor a hidden coveree) or when the
## drawn-node count exceeds HIDDEN_PASS_NODE_LIMIT (this is the one O(n^2)-shaped pass here). Never
## removes a `locked` or `tint_target` node.
static func _hidden_pass(tree: SvgTree, scope: Dictionary[int, bool], warnings: Array[String]) -> bool:
	for id in tree.ids():
		var n := tree.get_node(id)
		if n != null and n.needs_raster:
			warnings.append("hidden-shape pass skipped: the document contains a needs_raster node")
			return false

	var snap := _snapshot(tree, SAMPLE_UNIT)
	if snap.size() > HIDDEN_PASS_NODE_LIMIT:
		warnings.append("hidden-shape pass skipped: %d drawn nodes exceeds the %d limit" %
			[snap.size(), HIDDEN_PASS_NODE_LIMIT])
		return false

	var to_remove: Array[int] = []
	for i in snap.size():
		var e := snap[i]
		var n: SvgNode = e["node"]
		if n == null or n.kind != SvgNode.Kind.PATH:
			continue
		if not scope.has(int(e["id"])):
			continue
		if n.locked or n.tint_target:
			continue
		if (e["region"] as Array).is_empty():
			continue  # nothing painted at all -- the degenerate/structure passes' job, not this one
		if _fully_covered(snap, i):
			to_remove.append(int(e["id"]))

	var changed := false
	for id in to_remove:
		tree.remove(id)
		changed = true
	return changed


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


static func _is_opaque_flat(entry: Dictionary) -> bool:
	var n: SvgNode = entry["node"]
	if n == null or n.gradient != null or not n.has_fill():
		return false
	return _alpha_ok(n, float(entry["opacity"]))


static func _alpha_ok(n: SvgNode, accumulated_opacity: float) -> bool:
	return n.fill.a * accumulated_opacity >= 1.0 - ALPHA_EPSILON


## One entry per node actually drawn, each carrying its already-clipped, hole-subtracted occupied
## region -- the same idiom SvgMerge._snapshot uses, kept as its own small copy here rather than a
## shared class, per this feature's "two independent pure-logic files" design.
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


static func _depth(tree: SvgTree, id: int) -> int:
	var d := 0
	var n := tree.get_node(id)
	while n != null and n.parent_id != -1:
		d += 1
		n = tree.get_node(n.parent_id)
	return d
