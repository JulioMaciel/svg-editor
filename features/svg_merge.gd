class_name SvgMerge
extends RefCounted
## Merges same-OR-SIMILAR-coloured SVG PATH nodes that overlap or touch into ONE node. Pure static
## logic, a sibling of SvgFlatten/SvgToGrid -- no UI, no Settings, no store. See
## .claude/docs/SVG_ASSETS.md "Merge, Weld and Simplify".
##
## Pixel-lossless ONLY at `color_tolerance == DEFAULT_COLOR_TOLERANCE` (today's original behaviour --
## the epsilon that just absorbs SVG import colour drift). Above that, the caller has asked to trade
## colour accuracy for fewer shapes: apply() always keeps the group's TOPMOST member's own fill
## (never blends), so the maximum on-screen colour shift for any OTHER member is bounded by exactly
## `color_tolerance` -- see _split_by_color_anchor, which makes that bound hold despite union-find's
## chaining.
##
## WHY THIS CAN BE LOSSLESS (at the default): SvgFlatten never rasterizes a nonzero fill -- node_geometry samples every
## subpath into a ring, classify_rings sorts them into outers + holes, and one polygon entry is
## emitted per outer ring. Two overlapping outer rings inside a single node are simply two polygon
## entries that PolygonSdf unions and the canvas draws one after another -- identical to what two
## separate same-coloured nodes already produced. So merging is just: move every subpath into one
## node, with each source's transform baked into the anchors (SvgSubpath.transformed applies the full
## transform to anchors and only basis_xform to the relative handles) -- no sampling, no Clipper, no
## flattening, and Geometry2D.merge_polygons is deliberately never used.
##
## THE TWO REAL HAZARDS, both handled explicitly rather than approximated away:
##   * Z-ORDER. Merging a low node into a high one lifts it above everything painted between them --
##     see plan()'s run-splitting and the same-colour-interloper exemption below.
##   * WINDING. classify_rings marks a ring a hole under NONZERO only when its containment depth is
##     odd AND it winds against its container. Merging changes every ring's depth, so each source
##     node's own outer/hole INTENT has to be preserved explicitly (apply()'s winding normalization),
##     then re-verified against the real classifier rather than assumed correct.

## Matches SvgFlatten.DEFAULT_UNIT / SvgToGrid.SAMPLE_UNIT -- the flatness unit used to sample a
## subpath into a ring for every geometric test below (overlap, winding, containment).
const SAMPLE_UNIT := 64.0
## Same value as ShaderCodegen.EPSILON -- the established "absorbs SVG import colour drift" tolerance
## in this codebase. Used ONLY for the opaque-alpha gate now (_alpha_ok) -- the fill-colour pairing
## key is the caller-supplied `color_tolerance` below, not this constant.
const COLOR_EPSILON := 0.02
## "Touching" gap, in grid cells, that still groups two shapes for merging.
const TOUCH_TOLERANCE_CELLS := 0.05
## Interior sample points per intersection piece `_regions_touch` tries before any Clipper
## difference -- see `_any_witness_outside`.
const WITNESS_COUNT := 8

## Default `color_tolerance` for plan() -- today's exact behaviour before the slider existed, so an
## untouched dialog changes nothing. Merge is pixel-lossless ONLY at this default; anything higher
## intentionally discards colour (bounded by exactly the slider value -- see _split_by_color_anchor).
const DEFAULT_COLOR_TOLERANCE := 0.02
const MIN_COLOR_TOLERANCE := 0.0
const MAX_COLOR_TOLERANCE := 0.35


## Groups eligible nodes into z-safe merge runs. Never mutates `tree`. `scope` empty means "every
## node in the tree is a candidate" (the same "selection, else whole document" convention the shell
## applies before calling in); a non-empty `scope` restricts CANDIDATES only -- an interloper outside
## `scope` can still block a run, since something the user didn't select can still sit visibly between
## two things they did.
##
## `color_tolerance` is the 4-D RGBA distance below which two fills are considered "the same" for
## grouping purposes (see _colors_match) -- DEFAULT_COLOR_TOLERANCE reproduces the original
## exact-colour-only behaviour.
##
## Returns {"groups": Array[PackedInt32Array], "skipped": Array[String], "max_shift": float}. Every
## "groups" entry has size >= 2, ordered ascending in paint order (the last id is the run's topmost
## member, i.e. the merge target apply() will keep). "max_shift" is the largest fill distance from
## any non-target member to its own group's target -- 0.0 when nothing merged.
static func plan(tree: SvgTree, scope: PackedInt32Array = PackedInt32Array(),
		color_tolerance: float = DEFAULT_COLOR_TOLERANCE) -> Dictionary:
	var skipped: Array[String] = []
	var groups: Array[PackedInt32Array] = []
	var max_shift := 0.0
	if tree == null or tree.is_empty():
		return {"groups": groups, "skipped": skipped, "max_shift": max_shift}

	var snap := _snapshot(tree, SAMPLE_UNIT)
	var scope_set: Dictionary[int, bool] = {}
	for s in scope:
		scope_set[s] = true
	var use_scope := not scope.is_empty()

	# Indices into `snap` that are merge candidates.
	var cand_idx: Array[int] = []
	for i in snap.size():
		var e := snap[i]
		var n: SvgNode = e["node"]
		if n == null:
			continue
		if use_scope and not scope_set.has(int(e["id"])):
			continue
		if not _eligible(n):
			continue
		if not _alpha_ok(n, float(e["opacity"])):
			continue
		cand_idx.append(i)
	if cand_idx.size() < 2:
		return {"groups": groups, "skipped": skipped, "max_shift": max_shift}

	# Union-find over positions into `cand_idx`.
	var uf := PackedInt32Array()
	uf.resize(cand_idx.size())
	for k in uf.size():
		uf[k] = k
	for a in cand_idx.size():
		for b in range(a + 1, cand_idx.size()):
			var ea := snap[cand_idx[a]]
			var eb := snap[cand_idx[b]]
			var na: SvgNode = ea["node"]
			var nb: SvgNode = eb["node"]
			if not _colors_match(na.fill, nb.fill, color_tolerance):
				continue
			if na.tint_target != nb.tint_target:
				continue
			if not _clip_key_matches(ea, eb):
				continue
			if not _regions_touch(ea, eb, TOUCH_TOLERANCE_CELLS):
				continue
			_uf_union(uf, a, b)

	var by_root: Dictionary[int, Array] = {}
	for k in cand_idx.size():
		var r := _uf_find(uf, k)
		if not by_root.has(r):
			by_root[r] = []
		(by_root[r] as Array).append(cand_idx[k])

	for root in by_root:
		var members: Array = by_root[root]
		if members.size() < 2:
			continue
		members.sort()  # ascending snap index == ascending paint order

		# Union-find groups by CHAINING (A~B, B~C -> one group even if A and C are far apart), which
		# is fine at a near-zero tolerance but not once the slider is opened up. Re-anchor each
		# chained group on its own topmost member (the node apply() will actually keep as the merge
		# target) before the z-order pass, so every subgroup that reaches _zsafe_runs is genuinely
		# within `color_tolerance` of the fill it will end up wearing.
		for anchored in _split_by_color_anchor(snap, members, color_tolerance):
			if (anchored as Array).size() < 2:
				continue
			var runs := _zsafe_runs(snap, anchored)
			for run in runs:
				if (run as Array).size() < 2:
					continue
				# The RUN's own top (not the anchored batch's) is what apply() will actually keep as
				# the merge target -- a z-order split can carve a run whose top differs from the
				# batch's colour anchor, so the bound has to be measured against the real target.
				var target_color: Color = (snap[(run as Array).back()]["node"] as SvgNode).fill
				var ids := PackedInt32Array()
				for idx in (run as Array):
					max_shift = maxf(max_shift,
						color_distance((snap[idx]["node"] as SvgNode).fill, target_color))
					ids.append(int(snap[idx]["id"]))
				groups.append(ids)
			if runs.size() > 1:
				skipped.append("group of %d similar-colour shapes split by stacking into %d run(s)" %
					[(anchored as Array).size(), runs.size()])

	return {"groups": groups, "skipped": skipped, "max_shift": max_shift}


## Applies the groups plan() produced. Returns {"kept": PackedInt32Array, "removed": int,
## "groups": int, "pruned_groups": int}. `groups` in the report counts only runs that actually merged
## (a run whose post-merge winding check failed is left untouched and does not count).
static func apply(tree: SvgTree, groups: Array[PackedInt32Array]) -> Dictionary:
	var kept := PackedInt32Array()
	var removed := 0
	var group_count := 0
	var touched_parents: Array[int] = []
	if tree == null or groups.is_empty():
		return {"kept": kept, "removed": removed, "groups": group_count, "pruned_groups": 0}

	# Paint order among today's SURVIVING nodes never changes just because some OTHER node is removed,
	# and plan()'s groups partition candidates disjointly -- so one order snapshot up front is valid
	# for every group processed below, no re-walk needed per group.
	var order_map: Dictionary[int, int] = {}
	var idx := 0
	for entry in tree.draw_list(false, SAMPLE_UNIT):
		order_map[int(entry["id"])] = idx
		idx += 1

	for group in groups:
		if group.size() < 2:
			continue
		var ordered := _sort_by_ids(group, order_map)
		if ordered.size() < 2:
			continue
		var target_id: int = ordered[ordered.size() - 1]
		var target := tree.get_node(target_id)
		if target == null:
			continue
		var w_target := tree.world_transform(target_id)
		if absf(w_target.determinant()) < 1e-9:
			continue  # collapsed transform -- affine_inverse() would produce garbage anchors; bail
		var target_inv := w_target.affine_inverse()

		# Per-source hole INTENT, computed in each member's own LOCAL space before anything moves.
		# This is winding/scale/translation invariant -- a global reflection later applied by a
		# transform flips every ring's absolute clockwise-ness together, which leaves "does this ring
		# wind the same way as its own container" (the actual classify_rings rule) unchanged.
		var intents: Dictionary[int, Array] = {}      # id -> Array[bool] hole flags
		var ring_subpath_idx: Dictionary[int, Array] = {}  # id -> Array[int] source subpath indices
		for mid in ordered:
			var mn := tree.get_node(mid)
			var local_rings: Array[PackedVector2Array] = []
			var idxs: Array[int] = []
			for si in mn.subpaths.size():
				var pts := mn.subpaths[si].sample(SAMPLE_UNIT)
				if pts.size() >= 2:
					local_rings.append(pts)
					idxs.append(si)
			intents[mid] = SvgFlatten.ring_hole_flags(local_rings, mn.fill_rule)
			ring_subpath_idx[mid] = idxs

		# Merged subpath order: lower members first (ascending paint order), target's OWN subpaths
		# LAST. Subpath array order IS ring paint order within one node (classify_rings emits outers
		# in ring order, and the canvas/bake draw a node's rings in that order) -- get this backwards
		# and a hole in the topmost shape stops showing whatever is now painted beneath it.
		var merged: Array[SvgSubpath] = []
		var hole_intent: Array[bool] = []  # index-parallel with `merged`
		for mid in ordered:
			if mid == target_id:
				continue
			var mn := tree.get_node(mid)
			var m_local := target_inv * tree.world_transform(mid)
			var flags: Array = intents[mid]
			var idxs: Array = ring_subpath_idx[mid]
			for k in idxs.size():
				var si: int = idxs[k]
				merged.append(mn.subpaths[si].transformed(m_local))
				hole_intent.append(bool(flags[k]))
		var t_flags: Array = intents[target_id]
		var t_idxs: Array = ring_subpath_idx[target_id]
		for k in t_idxs.size():
			var si: int = t_idxs[k]
			merged.append(target.subpaths[si].clone())
			hole_intent.append(bool(t_flags[k]))

		# Normalize EVERY subpath (target's own included) to one absolute convention -- outer intent
		# -> counter-clockwise, hole intent -> clockwise (Clipper's own hole-winding convention,
		# see split_outers_and_holes) -- so rings from different sources compare consistently once
		# classify_rings runs on the union. Forcing only the incoming members and leaving the target's
		# own subpaths whatever they happened to be on import would NOT be safe: importing that target
		# never guaranteed this particular absolute convention, only that it was self-consistent.
		for i in merged.size():
			var want_hole: bool = hole_intent[i]
			var cw := Geometry2D.is_polygon_clockwise(merged[i].sample(SAMPLE_UNIT))
			if want_hole != cw:
				merged[i] = merged[i].reversed()

		# Verify, don't assume: re-run the real classifier over the merged ring set and confirm every
		# ring landed where its own source said it should. Rejects rather than mutates on mismatch --
		# cross-member nesting can occasionally reassign a ring's true container in a way the intent
		# above can't foresee.
		var check_rings: Array[PackedVector2Array] = []
		for sp in merged:
			check_rings.append(sp.sample(SAMPLE_UNIT))
		var got_hole := SvgFlatten.ring_hole_flags(check_rings, SvgNode.FillRule.NONZERO)
		var ok := true
		for i in got_hole.size():
			if got_hole[i] != hole_intent[i]:
				ok = false
				break
		if not ok:
			continue

		for mid in ordered:
			if mid == target_id:
				continue
			var mn := tree.get_node(mid)
			touched_parents.append(mn.parent_id)
			tree.remove(mid)
			removed += 1
		target.subpaths = merged
		target.fill_rule = SvgNode.FillRule.NONZERO
		target.paint_order = SvgNode.PaintOrder.FILL_STROKE
		kept.append(target_id)
		group_count += 1

	var pruned_groups := prune_emptied(tree, touched_parents)
	return {"kept": kept, "removed": removed, "groups": group_count, "pruned_groups": pruned_groups}


## `n` fails any of these -> not a merge candidate at all (no "skipped" line -- these are simply not
## candidates, unlike the z-order guard's runtime split, which is reported).
static func _eligible(n: SvgNode) -> bool:
	if n == null or n.kind != SvgNode.Kind.PATH or n.needs_raster:
		return false
	if not n.visible or n.locked:
		return false
	if not n.has_fill() or n.gradient != null:
		return false
	# Two overlapping EVENODD rings in one node would make the overlap a hole.
	if n.fill_rule != SvgNode.FillRule.NONZERO:
		return false
	# SvgFlatten paints all fills of a node then all strokes of that node -- merging two overlapping
	# stroked shapes would change which strokes stay covered.
	if n.has_stroke():
		return false
	# The node's OWN clip is expressed in its own local space and cannot follow geometry into
	# another node's frame. An ANCESTOR's accumulated clip is fine -- see _clip_key_matches.
	if n.has_clip():
		return false
	return true


## `fill.a * accumulated_opacity >= 1 - eps`. NOT about compositing -- a lossless combine never
## unions rings, so two overlapping translucent same-coloured shapes still draw as two separate
## polygons and composite identically before and after. It is about HOLE PARITY: when one merged ring
## nests inside another, its depth changes, and that is invisible only because the same colour is
## opaque underneath. Equal-but-translucent accumulated alpha is exactly the case that would break,
## so this gates on "opaque enough to matter," not on equality between candidates.
static func _alpha_ok(n: SvgNode, accumulated_opacity: float) -> bool:
	return n.fill.a * accumulated_opacity >= 1.0 - COLOR_EPSILON


## Public -- SvgFilter reuses this exact measure for its own colour-tolerance clustering, rather
## than a second copy (texture_library.gd's _color_distance is an unrelated private helper, left as
## is).
static func color_distance(a: Color, b: Color) -> float:
	return sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2) + pow(a.a - b.a, 2))


static func _colors_match(a: Color, b: Color, tol: float) -> bool:
	return color_distance(a, b) < tol


## Splits one union-find group (ascending snap-index order, i.e. ascending paint order) into
## subgroups anchored on their own topmost member -- see plan()'s call site for why: chaining can
## otherwise put two fills further apart than `tol` from EACH OTHER into the same group, even though
## every adjacent pair individually passed the pairing test. Greedy top-down: the group's topmost
## still-unassigned member becomes an anchor, every earlier member within `tol` of THAT anchor's
## fill (not of any other member) joins it, and the rest repeats over what's left. Every returned
## subgroup ends with its own anchor (ascending order preserved), matching _zsafe_runs' and apply()'s
## own "last id is the target" convention.
static func _split_by_color_anchor(snap: Array[Dictionary], members: Array, tol: float) -> Array[Array]:
	var out: Array[Array] = []
	var remaining: Array = members.duplicate()
	while not remaining.is_empty():
		var anchor_idx: int = remaining.back()
		var anchor_color: Color = (snap[anchor_idx]["node"] as SvgNode).fill
		var picked: Array = []
		var leftover: Array = []
		for idx in remaining:
			if _colors_match((snap[idx]["node"] as SvgNode).fill, anchor_color, tol):
				picked.append(idx)
			else:
				leftover.append(idx)
		out.append(picked)  # `picked` is already ascending (built from ascending `remaining`)
		remaining = leftover
	return out


## A grouping KEY, not a blanket disqualifier -- Figma wraps its whole export in one root
## `<g clip-path>` clipped to the artboard, so disqualifying on `clipped == true` would make this
## button a permanent no-op on the single most common input. Every node under ONE clipping ancestor
## shares the identical accumulated clip array (SvgTree._intersect_clips returns `own` unchanged
## while no ancestor clipped yet, and the same intersected array otherwise), so `==` correctly groups
## them; nodes under DIFFERENT clipping ancestors compare unequal and stay apart.
static func _clip_key_matches(a: Dictionary, b: Dictionary) -> bool:
	if bool(a["clipped"]) != bool(b["clipped"]):
		return false
	return (a["clip"] as Array) == (b["clip"] as Array)


## One entry per node actually drawn (SvgTree.draw_list's own order == paint order), each carrying
## its already-clipped, hole-subtracted occupied region -- the geometry every test below needs, built
## once rather than once per pair.
static func _snapshot(tree: SvgTree, unit: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var order := 0
	for entry in tree.draw_list(false, unit):
		var id := int(entry["id"])
		var n := tree.get_node(id)
		var clip: Array[PackedVector2Array] = entry.get("clip", [] as Array[PackedVector2Array])
		var clipped := bool(entry.get("clipped", false))
		var region: Array[Dictionary] = []
		var bbox := Rect2()
		var is_raster := n != null and n.needs_raster
		if n != null and not is_raster:
			var g := SvgFlatten.node_geometry(n, entry["xform"], float(entry["opacity"]),
				Vector2.ZERO, unit, clip, clipped)
			region = occupied_regions(g["polygons"], g["holes"])
			bbox = _bbox_of(region)
		out.append({
			"id": id, "order": order, "node": n, "needs_raster": is_raster,
			"opacity": float(entry["opacity"]), "clip": clip, "clipped": clipped,
			"region": region, "bbox": bbox,
		})
		order += 1
	return out


## What the node ACTUALLY paints: one RegionBool region per drawn polygon, its own holes kept AS
## holes -- used for every overlap/interloper test, so a shape never appears to "touch" through a
## hole (its own or the other shape's).
##
## It used to subtract each hole ring by ring with `Geometry2D.clip_polygons` and flatten the output
## into one piece list. Clipper hands a hole back as a separate ring, so every hole came back as a
## SOLID piece and a holed shape tested as its bare silhouette. The effect was over-reported overlap:
## a shape sitting in another's window was grouped with it, and a different-colour holed interloper
## blocked a merge it could not actually affect. The same bug in SvgSimplify's hidden pass deleted
## real art (2026-09-23).
static func occupied_regions(polys: Array[PackedVector2Array], holes: Array[Array]) -> Array[Dictionary]:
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


## True when two snapshot entries' occupied regions overlap, or come within `tol` of each other
## (`tol == 0.0` for a strict overlap test). Pre-filtered on grown bounding boxes before any Clipper
## call. Holes are holes on both sides.
##
## Deliberately built from native single-ring ops, never a keyhole of the whole region: this runs for
## every candidate pair on every Merge/Weld enablement refresh, and bridging a traced line-art node's
## dozens of holes made one plan of maga5 take 8.5 s. The two OUTERS are intersected natively; only
## the holes whose bbox reaches that intersection are then subtracted -- after an interior-witness
## check (`_any_witness_outside`) that settles the common case, a shape showing through a window, with
## no Clipper difference at all.
static func _regions_touch(a: Dictionary, b: Dictionary, tol: float) -> bool:
	if (a["region"] as Array).is_empty() or (b["region"] as Array).is_empty():
		return false
	if not (a["bbox"] as Rect2).grow(tol + 0.001).intersects(b["bbox"] as Rect2):
		return false
	var gb := _grown(b, 0.0)
	for ra in _grown(a, tol):
		for rb in gb:
			if _pair_overlaps(ra, rb):
				return true
	return false


## One grown region pair: does (A's outers minus A's holes) meet (B's outers minus B's holes)?
static func _pair_overlaps(ra: Dictionary, rb: Dictionary) -> bool:
	var a_outers: Array[PackedVector2Array] = ra["outers"]
	var b_outers: Array[PackedVector2Array] = rb["outers"]
	var a_boxes: Array[Rect2] = ra["outer_boxes"]
	var b_boxes: Array[Rect2] = rb["outer_boxes"]
	for i in a_outers.size():
		for j in b_outers.size():
			if not a_boxes[i].intersects(b_boxes[j], true):
				continue
			var pieces := RegionBool.classify(Geometry2D.intersect_polygons(a_outers[i], b_outers[j]))
			if pieces.is_empty():
				continue
			var box := RegionBool.bbox(pieces[0]["outer"])
			for p in pieces:
				box = box.merge(RegionBool.bbox(p["outer"]))
			var cuts: Array[Dictionary] = []
			for side: Dictionary in [ra, rb]:
				var holes: Array[Dictionary] = side["holes"]
				var hole_boxes: Array[Rect2] = side["hole_boxes"]
				for k in holes.size():
					if hole_boxes[k].intersects(box, true):
						cuts.append(holes[k])
			if cuts.is_empty() or _any_witness_outside(pieces, cuts):
				return true
			for r in RegionBool.difference(pieces, cuts):
				if RegionBool.net_area(r) > RegionBool.AREA_EPS:
					return true
	return false


## True when an interior point of `pieces` (a centroid of one of each piece's largest triangles,
## outside the piece's own holes) lies in none of the `cuts` regions -- proof the pieces are not cut
## away entirely. False proves nothing; the caller falls back to the exact difference.
static func _any_witness_outside(pieces: Array[Dictionary], cuts: Array[Dictionary]) -> bool:
	for p in pieces:
		var outer: PackedVector2Array = p["outer"]
		var tri := Geometry2D.triangulate_polygon(outer)
		if tri.is_empty():
			continue
		var order: Array[Vector2] = []  # (twice the area, first index), largest first
		for t in range(0, tri.size(), 3):
			var e1 := outer[tri[t + 1]] - outer[tri[t]]
			var e2 := outer[tri[t + 2]] - outer[tri[t]]
			order.append(Vector2(absf(e1.cross(e2)), float(t)))
		order.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x > y.x)
		for k in mini(order.size(), WITNESS_COUNT):
			var t := int(order[k].y)
			var c := (outer[tri[t]] + outer[tri[t + 1]] + outer[tri[t + 2]]) / 3.0
			var blocked := false
			for h: PackedVector2Array in (p["holes"] as Array):
				if Geometry2D.is_point_in_polygon(c, h):
					blocked = true
					break
			if blocked:
				continue
			for cut in cuts:
				if _point_in_region(c, cut):
					blocked = true
					break
			if not blocked:
				return true
	return false


static func _point_in_region(p: Vector2, r: Dictionary) -> bool:
	if not Geometry2D.is_point_in_polygon(p, r["outer"]):
		return false
	for h: PackedVector2Array in (r["holes"] as Array):
		if Geometry2D.is_point_in_polygon(p, h):
			return false
	return true


## `entry`'s regions grown by `tol` as {"outers": rings, "holes": REGIONS, "outer_boxes",
## "hole_boxes"} -- the outer offset OUT and every hole inset IN, the exact Minkowski growth (a point
## is within `tol` of the region iff it is within `tol` of the outer and not deeper than `tol` inside
## a hole), kept apart rather than differenced into one region: the overlap test only needs them that
## way, and differencing dozens of holes one keyhole at a time is exactly the cost this avoids.
## `tol == 0` is the region as drawn. Built on first use and cached on the entry per `tol`.
##
## Every offset result goes through RegionBool.classify, never taken ring by ring. An offset can hand
## back a hole ring of its own: growing a C-shaped outer until its gap closes encloses a NEW hole,
## and insetting a C-shaped hole until its gap closes leaves an ISLAND of filled art inside what is
## left of the hole. The first becomes a hole region here; the second stays inside its inset-hole
## region as that region's own hole, so it is never cut away. Taking every ring as a hole made
## maga3's outline "not touch" an eye highlight sitting on exactly such an island (2026-09-23).
static func _grown(entry: Dictionary, tol: float) -> Array[Dictionary]:
	if not entry.has("grown"):
		entry["grown"] = {}
	var cache: Dictionary = entry["grown"]
	if cache.has(tol):
		return cache[tol]
	var out: Array[Dictionary] = []
	for r: Dictionary in (entry["region"] as Array[Dictionary]):
		var outers: Array[PackedVector2Array] = []
		var holes: Array[Dictionary] = []
		if tol > 0.0:
			var grown_outer := RegionBool.classify(
				Geometry2D.offset_polygon(RegionBool.positive(r["outer"]), tol, Geometry2D.JOIN_MITER))
			for g in grown_outer:
				outers.append(g["outer"])
				for gap: PackedVector2Array in (g["holes"] as Array):
					holes.append(RegionBool.make(gap))
			for h: PackedVector2Array in (r["holes"] as Array):
				holes.append_array(RegionBool.classify(
					Geometry2D.offset_polygon(RegionBool.positive(h), -tol, Geometry2D.JOIN_MITER)))
		else:
			outers.append(r["outer"])
			for h: PackedVector2Array in (r["holes"] as Array):
				holes.append(RegionBool.make(h))
		var outer_boxes: Array[Rect2] = []
		for o in outers:
			outer_boxes.append(RegionBool.bbox(o))
		var hole_boxes: Array[Rect2] = []
		for h in holes:
			hole_boxes.append(RegionBool.bbox(h["outer"]))
		out.append({"outers": outers, "holes": holes, "outer_boxes": outer_boxes, "hole_boxes": hole_boxes})
	cache[tol] = out
	return out


## Runs of `members` (ascending snap-index list) that are safe to merge as one node without changing
## the picture -- see the class doc comment's Z-ORDER hazard. Processed top-down: a run starts at its
## topmost still-unassigned member and extends downward while every interloper strictly between it
## and the run's top is either non-overlapping or harmless (same-colour, opaque, flat).
static func _zsafe_runs(snap: Array[Dictionary], members: Array) -> Array[Array]:
	var runs: Array[Array] = []
	var member_set: Dictionary[int, bool] = {}
	for m in members:
		member_set[int(m)] = true
	var i: int = members.size() - 1
	while i >= 0:
		var top: int = members[i]
		var run: Array = [top]
		var k := i - 1
		while k >= 0 and not _run_blocked(snap, top, members[k], member_set):
			run.push_front(members[k])
			k -= 1
		runs.append(run)
		i = k
	return runs


## True when some non-member node strictly between snap-index `m` and snap-index `top` cannot be
## proven harmless AND overlaps `m`'s occupied region -- i.e. lifting `m` up to merge with `top` would
## visibly change what that interloper covers or is covered by.
static func _run_blocked(snap: Array[Dictionary], top: int, m: int,
		member_set: Dictionary[int, bool]) -> bool:
	var ref_color: Color = (snap[top]["node"] as SvgNode).fill
	var m_entry := snap[m]
	for x in range(m + 1, top):
		if member_set.has(x):
			continue  # a fellow group member, not an interloper
		var xe := snap[x]
		if bool(xe["needs_raster"]):
			return true  # no geometry to test -- cannot prove safe, must assume harmful
		if _harmless_interloper(xe, ref_color):
			continue
		if _regions_touch(xe, m_entry, 0.0):
			return true
	return false


## An interloper is harmless -- safe to have between two members being merged, regardless of overlap
## -- when it is itself opaque, flat-filled and the SAME colour: lifting a same-colour opaque shape
## above or below another same-colour opaque shape cannot change a single painted pixel. Anything
## gradient-filled, stroked, translucent or a different colour is always potentially harmful.
##
## Deliberately checked against the tight, drift-only COLOR_EPSILON, NEVER the caller's merge
## `color_tolerance` -- the slider says "these candidates may fuse into one node," not "any two
## similarly-tinted shapes anywhere in the document are visually interchangeable." Reusing the wide
## slider tolerance here would risk a visible seam at shapes the user never selected for merging.
static func _harmless_interloper(entry: Dictionary, ref_color: Color) -> bool:
	var n: SvgNode = entry["node"]
	if n == null or n.gradient != null or not n.has_fill() or n.has_stroke():
		return false
	if not _alpha_ok(n, float(entry["opacity"])):
		return false
	return _colors_match(n.fill, ref_color, COLOR_EPSILON)


static func _uf_find(parent: PackedInt32Array, x: int) -> int:
	while parent[x] != x:
		x = parent[x]
	return x


static func _uf_union(parent: PackedInt32Array, a: int, b: int) -> void:
	var ra := _uf_find(parent, a)
	var rb := _uf_find(parent, b)
	if ra != rb:
		parent[rb] = ra


static func _sort_by_ids(ids: PackedInt32Array, order_map: Dictionary[int, int]) -> PackedInt32Array:
	var pairs: Array = []
	for id in ids:
		if order_map.has(id):
			pairs.append([order_map[id], id])
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var out := PackedInt32Array()
	for pair in pairs:
		out.append(pair[1])
	return out


## `ids` in ascending paint order, building its own draw_list order map -- the one-call convenience
## form for a caller (SvgWeld) that only sorts once and has no reason to hoist a shared map the way
## apply()'s per-group loop does via the private `_sort_by_ids`.
static func sort_by_paint_order(tree: SvgTree, ids: PackedInt32Array) -> PackedInt32Array:
	var order_map: Dictionary[int, int] = {}
	var idx := 0
	for entry in tree.draw_list(false, SAMPLE_UNIT):
		order_map[int(entry["id"])] = idx
		idx += 1
	return _sort_by_ids(ids, order_map)


## Removes any group this run emptied, bottom-up, so a chain of now-empty ancestor groups collapses
## fully. Deliberately no "never prune the last remaining root" guard: unlike AssetDocument's grid
## layers (which must always number at least one) or SvgToGrid's freshly-minted layer list, SvgTree
## has no such invariant -- pruning it down to nothing is valid and already supported by
## SvgTreePanel's own "Nothing here yet" empty state. Public -- SvgWeld reuses this verbatim.
static func prune_emptied(tree: SvgTree, touched_parents: Array[int]) -> int:
	var pruned := 0
	var seen: Dictionary[int, bool] = {}
	var starts: Array[int] = []
	for p in touched_parents:
		if p != -1 and not seen.has(p):
			seen[p] = true
			starts.append(p)
	# Deepest first, so a parent chain of now-empty groups collapses in one pass rather than needing
	# a second call to catch the newly-emptied grandparent.
	starts.sort_custom(func(a: int, b: int) -> bool: return _depth(tree, a) > _depth(tree, b))
	for gid in starts:
		var cur := gid
		while cur != -1:
			var g := tree.get_node(cur)
			if g == null or not g.is_group() or g.needs_raster or not g.children.is_empty():
				break
			var next := g.parent_id
			tree.remove(cur)
			pruned += 1
			cur = next
	return pruned


static func _depth(tree: SvgTree, id: int) -> int:
	var d := 0
	var n := tree.get_node(id)
	while n != null and n.parent_id != -1:
		d += 1
		n = tree.get_node(n.parent_id)
	return d
