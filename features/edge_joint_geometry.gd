class_name EdgeJointGeometry
extends RefCounted
## Pure per-document joint math for standalone-line chains — lifted verbatim out of `CanvasView`
## (2026-08-16, `doc` threaded explicitly instead of read from `self._doc`) so both the live canvas
## and the game-atlas bake (`StrokeBoundarySampler`) share one implementation. `StrokeRibbon`'s own
## header comment already establishes why this exists: two independent `EdgeData` records meeting at
## a shared vertex are never fused into one ribbon, so a genuine bend needs its own bridging geometry
## to avoid a real gap between them.
##
## `chain_joints`/`join_bridge_polygon` are new (no CanvasView equivalent — the canvas builds a GPU
## triangle batch with per-vertex color, `_build_joint_bridge_batch`/`_append_joint_side_fan`, which
## stay in `CanvasView` unchanged since they're genuinely rendering-only); the bake needs a plain
## fillable polygon instead, reusing the same underlying `StrokeRibbon.join_bridge` arc math.
##
## `join_bridge_polygon` (convex side) and `concave_join_bridge_polygon` (2026-08-16 follow-up, same
## flat-blend technique on the OTHER side) are DIFFERENT from, and do NOT reattempt, the abandoned
## 2026-08-15 canvas feature (see DEVLOG, reverted four times) — that tried a genuinely hard problem
## (a smooth GRADIENT blend across a concave overlap region, live on a GPU mesh). Both functions here
## stay exactly what the original convex-only bridge always was: a small, flat-blended-color patch
## closing a silhouette hole, using `StrokeRibbon.join_bridge`'s already-general bend-fan math (the
## SAME function every ordinary curve's own interior bend already calls for BOTH its rails, tested and
## correct for either sign — nothing new or gradient-related here). Needed because two INDEPENDENT
## standalone edges meeting at a shared vertex, each forced to a flat BUTT cap exactly at that vertex
## (`StrokeBoundarySampler`'s `flush_start`/`flush_end`), only reliably self-overlap on their concave
## side for a gentle/obtuse bend — a sharp/acute one (e.g. a zigzag's tight corner) can leave a real,
## visible gap on EITHER side, not just the convex one. See DEVLOG 2026-08-16.


## `e`'s own resolved stroke has any real, visible outline at all — no width, or a fully transparent
## flat stroke with no gradient, has nothing to bridge.
static func _edge_has_real_outline(e: EdgeData) -> bool:
	return e.width > 0.0 and (e.gradient != null or e.stroke.a > 0.0)


## Every standalone edge on `layer` touching `vid`.
static func standalone_edges_at(doc: AssetDocument, vid: int, layer: int) -> Array[int]:
	var out: Array[int] = []
	for eid in doc.edges.using_vertex(vid):
		var e := doc.edges.get_edge(eid)
		if e != null and e.layer == layer and TopologyOps.is_standalone_edge(doc, eid):
			out.append(eid)
	return out


## The OTHER standalone edge id sharing `vid` with `exclude_eid` on `layer`, or -1 unless the joint
## degree is exactly 2 (a genuine unambiguous mid-chain joint — a branch point, 3+, has no single
## "continuation" direction to bridge against).
static func joint_partner(doc: AssetDocument, vid: int, layer: int, exclude_eid: int) -> int:
	var touching := standalone_edges_at(doc, vid, layer)
	if touching.size() != 2:
		return -1
	for eid in touching:
		if eid != exclude_eid:
			return eid
	return -1


## Whether a joint between `e1`/`e2` can be bridged at all. Dashed/multi-line edges are excluded — a
## solid bridge fill would wrongly paint over a dash gap meant to land right at the joint, and
## multi-line's several parallel offset copies have no single rail pair for the bridge math to
## connect. A hidden/outline-hidden/no-real-outline edge has nothing to bridge.
static func joint_bridge_eligible(e1: EdgeData, e2: EdgeData) -> bool:
	if e1.hidden or e1.outline_hidden or e2.hidden or e2.outline_hidden:
		return false
	if e1.is_dashed() or e2.is_dashed() or e1.is_multi_line() or e2.is_multi_line():
		return false
	return _edge_has_real_outline(e1) and _edge_has_real_outline(e2)


## Unit tangent of `e`'s own sampled path, pointing AWAY from `vid` into the edge's body (i.e. the
## direction you'd walk leaving the shared joint) — `Vector2.ZERO` if `e` doesn't actually touch
## `vid` or is degenerate. Grid-cell (document) space throughout — a fixed sample step count
## (`FaceBoundarySampler.CURVE_STEPS`, the same constant curved face boundaries already sample with)
## instead of the live canvas's screen-adaptive one, since there's no "screen" for a bake to adapt to
## and direction alone doesn't need extra precision from oversampling.
static func standalone_tangent_away_from_vertex(doc: AssetDocument, e: EdgeData, vid: int) -> Vector2:
	if vid != e.a and vid != e.b:
		return Vector2.ZERO
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	var pts := e.sample(pa, pb, FaceBoundarySampler.CURVE_STEPS)
	if pts.size() < 2:
		return Vector2.ZERO
	var d := (pts[1] - pts[0]) if vid == e.a else (pts[pts.size() - 2] - pts[pts.size() - 1])
	return d.normalized() if d.length_squared() > 0.0000001 else Vector2.ZERO


## Sign of the turn from edge1 into edge2 at their shared joint -- positive means the RIGHT
## (-offset, per `StrokeRibbon`'s own `right = _rail(base, -half, ...)` convention) side is convex
## (needs a join fill), negative means the LEFT (+offset) side is; `is_zero_approx` means no real
## bend (straight-through, or an exact 180-degree reversal) at all. See `CanvasView`'s own (identical)
## copy of this function for the full algebraic derivation — unchanged by the lift.
static func joint_turn_sign(dir1: Vector2, dir2: Vector2) -> float:
	return -dir1.cross(dir2)


## Every genuine 2-edge interior joint within one standalone chain's `edge_ids` (as returned by
## `TopologyOps.layer_shapes`'s EDGE-kind entries) — mirrors `CanvasView._joint_cap_overrides`'s own
## eligibility walk, scoped to just this chain (a chain never crosses layers or joins another chain's
## edges by construction, so restricting the search to `edge_ids` is exactly equivalent to walking
## the whole layer). Returns `[{"vid", "e1", "e2"}, ...]` — drives both the cap-downgrade-to-BUTT
## decision and `join_bridge_polygon`.
static func chain_joints(doc: AssetDocument, edge_ids: Array[int]) -> Array[Dictionary]:
	var joints: Array[Dictionary] = []
	if edge_ids.is_empty():
		return joints
	var first := doc.edges.get_edge(edge_ids[0])
	if first == null:
		return joints
	var layer := first.layer
	var seen: Dictionary[int, bool] = {}
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		for vid in [e.a, e.b]:
			if seen.has(vid):
				continue
			seen[vid] = true
			var partner := joint_partner(doc, vid, layer, eid)
			if partner == -1:
				continue
			var pe := doc.edges.get_edge(partner)
			if pe == null or not joint_bridge_eligible(e, pe):
				continue
			joints.append({"vid": vid, "e1": eid, "e2": partner})
	return joints


## The convex-side gap-fill polygon for one joint (`StrokeRibbon.join_bridge`'s own arc points, plus
## the two rail corners) — real geometry that prevents an actual silhouette gap in the SDF at a bent
## standalone-line joint. `vid`'s position and `e1`/`e2`'s own widths are scaled by `texels_per_cell`
## before this runs (matching whatever scaled space the caller already built both edges' own ribbon
## polygons in — see `StrokeBoundarySampler`, and `StrokeRibbon._cap_steps`' own doc comment for why
## a "pixel-like" magnitude matters for its facet-count clamp); the caller scales the result back
## down to grid-cell space, same as any other stroke polygon. Empty if the joint isn't eligible or
## isn't a real bend (straight-through / exact reversal).
static func join_bridge_polygon(doc: AssetDocument, e1: EdgeData, e2: EdgeData, vid: int, texels_per_cell: float) -> PackedVector2Array:
	return _joint_side_polygon(doc, e1, e2, vid, texels_per_cell, true)


## The CONCAVE-side counterpart to `join_bridge_polygon` — same eligibility/geometry, opposite side.
## See this file's own class doc comment for why both sides are needed and why this is unrelated to
## the abandoned gradient-blend feature.
static func concave_join_bridge_polygon(doc: AssetDocument, e1: EdgeData, e2: EdgeData, vid: int, texels_per_cell: float) -> PackedVector2Array:
	return _joint_side_polygon(doc, e1, e2, vid, texels_per_cell, false)


static func _joint_side_polygon(doc: AssetDocument, e1: EdgeData, e2: EdgeData, vid: int, texels_per_cell: float, convex: bool) -> PackedVector2Array:
	if not joint_bridge_eligible(e1, e2):
		return PackedVector2Array()
	var dir1 := standalone_tangent_away_from_vertex(doc, e1, vid)
	var dir2 := standalone_tangent_away_from_vertex(doc, e2, vid)
	if dir1 == Vector2.ZERO or dir2 == Vector2.ZERO:
		return PackedVector2Array()
	var turn := joint_turn_sign(dir1, dir2)
	if is_zero_approx(turn):
		return PackedVector2Array()
	var v := Vector2(doc.vertices.get_pos(vid)) * texels_per_cell
	# Same convention as StrokeRibbon._rail's own interior-bend call: `normal_prev` from the segment
	# ARRIVING at the joint, `normal_next` from the segment LEAVING it.
	var normal_prev := Vector2(dir1.y, -dir1.x).normalized()
	var normal_next := Vector2(-dir2.y, dir2.x).normalized()
	var half1 := maxf(1.0, e1.width * texels_per_cell) * 0.5
	var half2 := maxf(1.0, e2.width * texels_per_cell) * 0.5
	var half_avg := (half1 + half2) * 0.5
	# convex side: "right" (-half) when turn>0, else "left" -- concave is the exact opposite sign.
	var convex_sign := -1.0 if turn > 0.0 else 1.0
	var sign := convex_sign if convex else -convex_sign
	var from_pt := v + normal_prev * (half1 * sign)
	var to_pt := v + normal_next * (half2 * sign)
	var mid := StrokeRibbon.join_bridge(v, normal_prev, normal_next, half_avg * sign, e1.join)
	var poly := PackedVector2Array([v, from_pt])
	poly.append_array(mid)
	poly.append(to_pt)
	return poly
