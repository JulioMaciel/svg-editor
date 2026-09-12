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
## A handful of candidate handle-length multipliers tried when fitting one cubic over a run of
## removed anchors -- see _best_fit. Not a least-squares refit; a small fixed ladder is enough to
## make the tolerance go several times further than leaving the original handle direction unscaled.
const HANDLE_LADDER_MULT: Array[float] = [1.0, 0.75, 1.25, 1.5, 0.5, 0.25]
const MAX_REDUCE_SWEEPS := 8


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


## Greedily removes anchors whose surrounding curve can be refit within `tol` of the ORIGINAL
## artwork -- never against the already-reduced curve, which is what stops error from accumulating
## across repeated removals. Each surviving anchor's "evidence" (the dense original samples the
## segment leaving it now stands in for) grows by concatenation as neighbours fold into it, so a
## later removal is always measured against the full original span it would replace, however many
## anchors that span has already absorbed.
static func _reduce_subpath(sp: SvgSubpath, tol: float) -> bool:
	var n := sp.anchors.size()
	var min_n := 3 if sp.closed else 2
	if n <= min_n:
		return false

	var orig_anchors := sp.anchors.duplicate()
	var orig_in := sp.in_handles.duplicate()
	var orig_out := sp.out_handles.duplicate()
	var seg_count := sp.segment_count()

	var alive: Array[bool] = []
	alive.resize(n)
	for i in n:
		alive[i] = true
	var covered: Dictionary[int, PackedVector2Array] = {}
	for s in seg_count:
		var a := s
		var b := (s + 1) % n
		covered[s] = _dense_cubic(orig_anchors[a], orig_anchors[a] + orig_out[a],
			orig_anchors[b] + orig_in[b], orig_anchors[b], 24)
	var out_ov: Dictionary[int, Vector2] = {}
	var in_ov: Dictionary[int, Vector2] = {}

	var changed := false
	var alive_count := n
	var start := 0 if sp.closed else 1
	var stop := n if sp.closed else n - 1
	for _sweep in MAX_REDUCE_SWEEPS:
		var removed_any := false
		for i in range(start, stop):
			if alive_count <= min_n or not alive[i]:
				continue
			var prev := _prev_alive(alive, i, n, sp.closed)
			var next := _next_alive(alive, i, n, sp.closed)
			if prev == -1 or next == -1 or prev == next:
				continue
			if not covered.has(prev) or not covered.has(i):
				continue
			var p0 := orig_anchors[prev]
			var p3 := orig_anchors[next]
			var out_prev: Vector2 = out_ov.get(prev, orig_out[prev])
			var in_next: Vector2 = in_ov.get(next, orig_in[next])
			var evidence := _join(covered[prev], covered[i])
			var fit := _best_fit(p0, out_prev, in_next, p3, orig_anchors[i], evidence, tol)
			if fit.is_empty():
				continue
			alive[i] = false
			alive_count -= 1
			out_ov[prev] = (fit["c0"] as Vector2) - p0
			in_ov[next] = (fit["c1"] as Vector2) - p3
			covered.erase(i)
			covered[prev] = evidence
			removed_any = true
			changed = true
		if not removed_any:
			break

	if not changed:
		return false
	var new_anchors := PackedVector2Array()
	var new_in := PackedVector2Array()
	var new_out := PackedVector2Array()
	for i in n:
		if alive[i]:
			new_anchors.append(orig_anchors[i])
			new_in.append(in_ov.get(i, orig_in[i]))
			new_out.append(out_ov.get(i, orig_out[i]))
	sp.anchors = new_anchors
	sp.in_handles = new_in
	sp.out_handles = new_out
	return true


## Tries a small ladder of handle-length multipliers (scaled by how much longer the merged chord is
## than the sub-segment it replaces, on each side independently) and keeps whichever candidate cubic
## stays closest to `evidence`. Handles of zero stay zero at every multiplier, which is what makes a
## collinear straight run collapse through this exact same path with no separate case.
static func _best_fit(p0: Vector2, out_prev: Vector2, in_next: Vector2, p3: Vector2,
		removed_anchor: Vector2, evidence: PackedVector2Array, tol: float) -> Dictionary:
	if evidence.is_empty():
		return {}
	var chord_len := p0.distance_to(p3)
	var d0 := p0.distance_to(removed_anchor)
	var d1 := removed_anchor.distance_to(p3)
	var ratio0 := clampf(chord_len / d0, 0.1, 4.0) if d0 > 1e-6 else 1.0
	var ratio1 := clampf(chord_len / d1, 0.1, 4.0) if d1 > 1e-6 else 1.0
	var best_dev := INF
	var best_c0 := p0
	var best_c1 := p3
	var found := false
	for mult in HANDLE_LADDER_MULT:
		var c0 := p0 + out_prev * (ratio0 * mult)
		var c1 := p3 + in_next * (ratio1 * mult)
		var dense := _dense_cubic(p0, c0, c1, p3, 24)
		var dev := _max_deviation(evidence, dense)
		if dev < best_dev:
			best_dev = dev
			best_c0 = c0
			best_c1 = c1
			found = true
	if found and best_dev <= tol:
		return {"c0": best_c0, "c1": best_c1}
	return {}


static func _dense_cubic(p0: Vector2, c0: Vector2, c1: Vector2, p3: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in steps + 1:
		pts[i] = Bezier.cubic_point(p0, c0, c1, p3, float(i) / float(steps))
	return pts


## Max, over every point of `evidence`, of its distance to the closest point on polyline `candidate`.
static func _max_deviation(evidence: PackedVector2Array, candidate: PackedVector2Array) -> float:
	var worst := 0.0
	for p in evidence:
		var best := INF
		if candidate.size() == 1:
			best = p.distance_to(candidate[0])
		for i in range(candidate.size() - 1):
			var c := Geometry2D.get_closest_point_to_segment(p, candidate[i], candidate[i + 1])
			best = minf(best, p.distance_to(c))
		worst = maxf(worst, best)
	return worst


static func _join(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out := a.duplicate()
	out.append_array(b)
	return out


static func _prev_alive(alive: Array[bool], i: int, n: int, closed: bool) -> int:
	var j := i - 1
	while true:
		if j < 0:
			if not closed:
				return -1
			j = n - 1
		if j == i:
			return -1
		if alive[j]:
			return j
		j -= 1
	return -1  # unreachable -- the loop above only exits via return


static func _next_alive(alive: Array[bool], i: int, n: int, closed: bool) -> int:
	var j := i + 1
	while true:
		if j >= n:
			if not closed:
				return -1
			j = 0
		if j == i:
			return -1
		if alive[j]:
			return j
		j += 1
	return -1  # unreachable -- the loop above only exits via return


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
static func _fully_covered(snap: Array[Dictionary], i: int) -> bool:
	var remaining: Array[PackedVector2Array] = (snap[i]["region"] as Array[PackedVector2Array]).duplicate()
	var my_bbox: Rect2 = snap[i]["bbox"]
	for j in range(i + 1, snap.size()):
		if remaining.is_empty():
			return true
		var ce := snap[j]
		if not _is_opaque_flat(ce):
			continue
		var cbbox: Rect2 = ce["bbox"]
		if not cbbox.intersects(my_bbox):
			continue
		for cover_poly in (ce["region"] as Array[PackedVector2Array]):
			if remaining.is_empty():
				break
			var next: Array[PackedVector2Array] = []
			for piece in remaining:
				for rem in Geometry2D.clip_polygons(piece, cover_poly):
					next.append(rem)
			remaining = next
	return remaining.is_empty()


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
		var region: Array[PackedVector2Array] = []
		var bbox := Rect2()
		if n != null and not n.needs_raster:
			var g := SvgFlatten.node_geometry(n, entry["xform"], float(entry["opacity"]),
				Vector2.ZERO, unit, clip, clipped)
			region = _occupied_pieces(g["polygons"], g["holes"])
			bbox = _bbox_of(region)
		out.append({"id": id, "node": n, "opacity": float(entry["opacity"]),
			"region": region, "bbox": bbox})
	return out


static func _occupied_pieces(polys: Array[PackedVector2Array], holes: Array[Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for i in polys.size():
		var pieces: Array[PackedVector2Array] = [polys[i]]
		for hole in (holes[i] as Array):
			var next: Array[PackedVector2Array] = []
			for piece in pieces:
				for remainder in Geometry2D.clip_polygons(piece, hole):
					next.append(remainder)
			pieces = next
		out.append_array(pieces)
	return out


static func _bbox_of(pieces: Array[PackedVector2Array]) -> Rect2:
	var has := false
	var r := Rect2()
	for poly in pieces:
		for p in poly:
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
