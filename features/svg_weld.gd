class_name SvgWeld
extends RefCounted
## Fuses same-OR-similar-coloured overlapping/touching SVG PATH nodes into ONE node via a REAL
## boolean union (Geometry2D.merge_polygons), then refits the result to the fewest cubic-bezier
## segments via BezierFit -- the lossy, optimizing sibling of SvgMerge's lossless subpath-stack
## combine. See .claude/docs/SVG_ASSETS.md "Weld".
##
## GROUPING IS NOT REIMPLEMENTED HERE. A caller runs `SvgMerge.plan(tree, scope, color_tolerance)`
## and hands its `groups` straight to `apply()` below. That buys every one of SvgMerge's eligibility
## gates (PATH-only, visible, unlocked, has_fill, no gradient, NONZERO, no stroke, no own clip, opaque
## enough), its colour+tint_target+clip pairing, its hole-subtracted overlap-or-touch test, its
## colour-anchor split and its z-order-safety run split -- every one of which matters MORE for a real
## union than for a stack, since dissolving a shared boundary is irreversible where a stack's hidden
## seam at least leaves the original edges recoverable.
##
## WHY A REAL UNION IS SAFE GIVEN THOSE GATES: eligibility already guarantees same-or-similar colour,
## opaque, no stroke, no gradient, and z-safety guarantees any interloper between two members is
## either non-overlapping or itself same-colour-opaque-flat. Erasing the internal overlap seam between
## two such members changes nothing any interloper could observe -- it is strictly SAFER visually than
## the stack, which already draws identically but leaves the seam sitting there as dead geometry.
##
## THE UNION ITSELF works ring-by-ring rather than node-by-node, because Godot's Geometry2D wrapper
## (Clipper underneath) only takes ONE simple ring per operand -- there is no list-vs-list n-ary union.
## Per member: `SvgFlatten.classify_rings` on its own raw local rings gives outer/hole roles directly
## (no need to round-trip through occupied-region subtraction). All outer rings across the whole group
## are unioned pairwise to a fixpoint (`_union_fixpoint`) -- when two overlapping outers combine into
## ONE simple ring (the overwhelmingly common case for solid game-asset shapes) that IS the compression
## win; when they don't (an exotic concave union that would legitimately enclose a new gap) they are
## simply left as two separate overlapping outer rings, which still renders identically to today's
## stack -- a graceful degradation, never a corruption. A hole survives only in the part not covered by
## any OTHER member's own outer (`clip_polygons` per hole against every other member's outer) -- a
## hole fully painted over by a same-colour sibling correctly vanishes.
##
## VERIFY, DON'T ASSUME (the same idiom SvgMerge.apply uses): after fitting every ring, the fitted
## set is re-classified by `SvgFlatten.ring_hole_flags` and rejected (group left untouched, counted in
## `rejected`) if any ring's role no longer matches what the union assigned it. Each ring's own fit is
## additionally checked against an area-drift bound (`AREA_DRIFT_SLACK`) so a BezierFit blowup or a
## Clipper degeneracy is caught rather than silently producing a distorted outline.

## 4x SvgFlatten.DEFAULT_UNIT -- the flattening error at this resolution (~0.0008 cell) sits far below
## any refit tolerance the anchor-tolerance slider can reach, so the union operates on source geometry
## the fitter can trust.
const WELD_SAMPLE_UNIT := 256.0
## Matches SvgSimplify.DEFAULT_TOLERANCE_TEXELS -- the same "how far may the outline drift" unit the
## user already knows from Simplify's own slider.
const DEFAULT_ANCHOR_TOLERANCE_TEXELS := 0.25
const MIN_ANCHOR_TOLERANCE_TEXELS := 0.05
const MAX_ANCHOR_TOLERANCE_TEXELS := 2.0
## The area-drift verification gate allows a boundary to move by at most `tol * AREA_DRIFT_SLACK` per
## unit of its own (pre-fit) perimeter -- dimensionally "the whole boundary moved by at most the
## tolerance," loose enough that BezierFit's own normal, correct deviation never trips it.
const AREA_DRIFT_SLACK := 2.0


## Applies `groups` (from `SvgMerge.plan`) as real unions rather than subpath stacks. Returns
## {"kept": PackedInt32Array, "removed": int, "groups": int, "pruned_groups": int, "rejected": int,
## "anchors": int, "anchors_after": int}. `rejected` counts groups the verify step refused (left
## completely untouched, no partial mutation); `anchors`/`anchors_after` total only the groups that
## actually welded, so a caller can report the real optimization win.
static func apply(tree: SvgTree, groups: Array[PackedInt32Array], px_per_cell: int,
		anchor_tolerance_texels: float) -> Dictionary:
	var kept := PackedInt32Array()
	var removed := 0
	var group_count := 0
	var rejected := 0
	var anchors_before := 0
	var anchors_after := 0
	var touched_parents: Array[int] = []
	if tree == null or groups.is_empty():
		return {"kept": kept, "removed": removed, "groups": group_count, "pruned_groups": 0,
			"rejected": rejected, "anchors": anchors_before, "anchors_after": anchors_after}

	for group in groups:
		if group.size() < 2:
			continue
		var ordered := SvgMerge.sort_by_paint_order(tree, group)
		if ordered.size() < 2:
			continue
		var target_id: int = ordered[ordered.size() - 1]
		var target := tree.get_node(target_id)
		if target == null:
			continue
		var w_target := tree.world_transform(target_id)
		if absf(w_target.determinant()) < 1e-9:
			rejected += 1
			continue  # collapsed transform -- affine_inverse() would produce garbage anchors; bail
		var target_inv := w_target.affine_inverse()

		var group_anchors_before := 0
		for mid in ordered:
			var mn := tree.get_node(mid)
			for sp in mn.subpaths:
				group_anchors_before += sp.size()

		var unioned := _union_group(tree, ordered, target_inv)
		if unioned.is_empty():
			rejected += 1
			continue
		var outers: Array[PackedVector2Array] = unioned["outers"]
		var hole_lists: Array = unioned["holes"]

		var local_tol := SvgSimplify.local_tolerance(tree, target_id, px_per_cell,
			anchor_tolerance_texels)

		var welded: Array[SvgSubpath] = []
		var hole_intent: Array[bool] = []
		var ok := true
		for i in outers.size():
			if not _fit_and_check(outers[i], local_tol, false, welded, hole_intent):
				ok = false
				break
			for h in (hole_lists[i] as Array):
				if not _fit_and_check(h, local_tol, true, welded, hole_intent):
					ok = false
					break
			if not ok:
				break
		if not ok:
			rejected += 1
			continue

		# Verify, don't assume: re-classify the FITTED ring set and confirm every ring still plays
		# the role the union assigned it -- catches a BezierFit distortion that reshuffled containment.
		var check_rings: Array[PackedVector2Array] = []
		for sp in welded:
			check_rings.append(sp.sample(WELD_SAMPLE_UNIT))
		var got_hole := SvgFlatten.ring_hole_flags(check_rings, SvgNode.FillRule.NONZERO)
		var role_ok := got_hole.size() == hole_intent.size()
		if role_ok:
			for i in got_hole.size():
				if got_hole[i] != hole_intent[i]:
					role_ok = false
					break
		if not role_ok:
			rejected += 1
			continue

		for mid in ordered:
			if mid == target_id:
				continue
			var mn := tree.get_node(mid)
			touched_parents.append(mn.parent_id)
			tree.remove(mid)
			removed += 1
		target.subpaths = welded
		target.fill_rule = SvgNode.FillRule.NONZERO
		target.paint_order = SvgNode.PaintOrder.FILL_STROKE
		kept.append(target_id)
		group_count += 1
		anchors_before += group_anchors_before
		for sp in welded:
			anchors_after += sp.size()

	var pruned_groups := SvgMerge.prune_emptied(tree, touched_parents)
	return {"kept": kept, "removed": removed, "groups": group_count, "pruned_groups": pruned_groups,
		"rejected": rejected, "anchors": anchors_before, "anchors_after": anchors_after}


## The real boolean union for one z-safe, same-colour group, entirely in the TARGET's own local
## space. Returns {} when nothing survived to weld; otherwise {"outers": Array[PackedVector2Array],
## "holes": Array} in exactly SvgFlatten.classify_rings' own shape.
static func _union_group(tree: SvgTree, ordered: PackedInt32Array,
		target_inv: Transform2D) -> Dictionary:
	var member_outers: Array[PackedVector2Array] = []
	var member_holes: Array[PackedVector2Array] = []
	var member_hole_owner: Array[int] = []
	for mid in ordered:
		var mn := tree.get_node(mid)
		var m_local := target_inv * tree.world_transform(mid)
		var local_rings: Array[PackedVector2Array] = []
		for sp in mn.subpaths:
			var pts := sp.transformed(m_local).sample(WELD_SAMPLE_UNIT)
			if pts.size() >= 3:
				local_rings.append(pts)
		if local_rings.is_empty():
			continue
		var classified := SvgFlatten.classify_rings(local_rings, mn.fill_rule)
		var outers: Array[PackedVector2Array] = classified["outers"]
		var hole_lists: Array = classified["holes"]
		for i in outers.size():
			var owner := member_outers.size()
			member_outers.append(outers[i])
			for h in (hole_lists[i] as Array):
				member_holes.append(h)
				member_hole_owner.append(owner)

	if member_outers.is_empty():
		return {}

	var outer_soup := _union_fixpoint(member_outers)

	# A hole survives only in the part not covered by any OTHER member's own outer -- its own parent
	# outer is excluded, since the hole sits entirely inside it by construction and would otherwise
	# always subtract to nothing.
	var surviving_holes: Array[PackedVector2Array] = []
	for hi in member_holes.size():
		var remaining: Array[PackedVector2Array] = [member_holes[hi]]
		var owner: int = member_hole_owner[hi]
		for oi in member_outers.size():
			if oi == owner:
				continue
			if remaining.is_empty():
				break
			var next: Array[PackedVector2Array] = []
			for piece in remaining:
				for rem in Geometry2D.clip_polygons(piece, member_outers[oi]):
					next.append(rem)
			remaining = next
		surviving_holes.append_array(remaining)

	var final_rings := outer_soup
	if not surviving_holes.is_empty():
		var holes_soup := _union_fixpoint(surviving_holes)
		for h in holes_soup:
			var next: Array[PackedVector2Array] = []
			for piece in final_rings:
				if piece.size() < 3:
					continue
				for rem in Geometry2D.clip_polygons(piece, h):
					next.append(rem)
			final_rings = next
		if final_rings.is_empty():
			return {}

	var result := SvgFlatten.classify_rings(final_rings, SvgNode.FillRule.NONZERO)
	if (result["outers"] as Array).is_empty():
		return {}
	return result


## Pairwise-unions `rings` to a fixpoint via `Geometry2D.merge_polygons`, accepting a merge only when
## it reduces two operands to exactly ONE simple ring -- the overwhelmingly common case for two
## overlapping solid shapes. A merge that would instead need a multi-ring result (two rings whose
## union legitimately encloses a new gap) is left unmerged rather than guessed at: two overlapping
## same-winding outer rings render identically to their true union under this codebase's own NONZERO
## classification (the same fact that makes SvgMerge's stack pixel-lossless to begin with), so leaving
## them unmerged never corrupts the picture -- it just forgoes the anchor-count win for that pair.
static func _union_fixpoint(rings: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var acc: Array[PackedVector2Array] = rings.duplicate()
	var i := 0
	while i < acc.size():
		var merged := false
		var j := i + 1
		while j < acc.size():
			if _ring_bbox(acc[i]).intersects(_ring_bbox(acc[j])):
				var r := Geometry2D.merge_polygons(acc[i], acc[j])
				if r.size() == 1:
					acc[i] = r[0]
					acc.remove_at(j)
					merged = true
					continue  # acc[i] grew -- recheck it against the rest from here
			j += 1
		if not merged:
			i += 1
	return acc


static func _ring_bbox(ring: PackedVector2Array) -> Rect2:
	var r := Rect2()
	var has := false
	for p in ring:
		if has:
			r = r.expand(p)
		else:
			r = Rect2(p, Vector2.ZERO)
			has = true
	return r


static func _perimeter(ring: PackedVector2Array) -> float:
	var n := ring.size()
	if n < 2:
		return 0.0
	var total := 0.0
	for i in n:
		total += ring[i].distance_to(ring[(i + 1) % n])
	return total


## Fits one union ring (already in target-local space) to a bezier subpath, forces the winding
## convention `want_hole` demands (the same absolute outer->CCW / hole->CW convention SvgMerge.apply
## establishes -- classify_rings does not normalize winding on its own, and the stored subpaths get
## RE-classified by this same rule on every future draw), and verifies the fit stayed within
## AREA_DRIFT_SLACK of the source ring. Appends into `welded`/`hole_intent` on success; a sliver too
## small to matter (`ring.size() < 3`, a common boolean-op byproduct) is silently dropped, not a
## rejection. Returns false only when the fit itself drifted too far -- the caller rejects the WHOLE
## group rather than committing a distorted ring.
static func _fit_and_check(ring: PackedVector2Array, tol: float, want_hole: bool,
		welded: Array[SvgSubpath], hole_intent: Array[bool]) -> bool:
	if ring.size() < 3:
		return true
	var sp := _fit_ring(ring, tol)
	if sp.anchors.size() < 3:
		return true
	var sampled := sp.sample(WELD_SAMPLE_UNIT)
	var area_before := absf(SvgFlatten.signed_area(ring))
	var area_after := absf(SvgFlatten.signed_area(sampled))
	var perim_before := _perimeter(ring)
	if absf(area_after - area_before) > perim_before * tol * AREA_DRIFT_SLACK + 1e-6:
		return false
	if want_hole != Geometry2D.is_polygon_clockwise(sampled):
		sp = sp.reversed()
	welded.append(sp)
	hole_intent.append(want_hole)
	return true


## Builds a closed straight-line SvgSubpath from `ring`, strips Clipper's exact-duplicate/zero-length
## points first (a fixed fraction of `tol`, deliberately far tighter than `tol` itself -- stripping
## real curvature samples here would starve BezierFit of the evidence it needs to recover a curve),
## then refits it to the fewest cubic segments within `tol`. This is where the anchor count actually
## collapses and curves come back.
static func _fit_ring(ring: PackedVector2Array, tol: float) -> SvgSubpath:
	var cleaned := _drop_near_duplicates(ring, tol * 0.05)
	var raw := SvgSubpath.new()
	raw.closed = true
	for p in cleaned:
		raw.add_anchor(p)
	if raw.anchors.size() < 3:
		return raw
	return BezierFit.fit_subpath(raw, tol)


static func _drop_near_duplicates(ring: PackedVector2Array, tol: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in ring:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > tol:
			out.append(p)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= tol:
		out.remove_at(out.size() - 1)
	return out
