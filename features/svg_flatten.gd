class_name SvgFlatten
extends RefCounted
## Pure SvgTree -> the same index-parallel geometry dictionary `StrokeBoundarySampler.build` returns
## for a grid document. This is the ONE adapter that lets an SVG asset through the existing atlas
## pipeline: everything downstream of it (PolygonSdf, TerrainWrap, AtlasPacker, AtlasWriter,
## AtlasManifest, AssetClassWriter) never learns that a second asset kind exists.
##
## Two things an SVG asset has that a grid asset does not, and how each reaches the bake:
##
##   * STROKES. A grid edge paints nothing and a "border" is a separate derived face offset outward
##     by TopologyOps._inset_loop (see BORDER_SHAPES.md). Here a stroke is a real property, and it
##     becomes real geometry at bake time via Geometry2D.offset_polyline -- Clipper, so it handles
##     miter/round/bevel joins, caps, and self-intersection properly, at any float width. `paint
##     order` decides whether it is emitted before the fill (behind it, the "border" look) or after.
##
##   * HOLES. A letter counter or a donut cannot be drawn by the union-of-polygons the grid model
##     produces. `holes[i]` lists the polygons subtracted from `polygons[i]`, and PolygonSdf applies
##     them per shape rather than globally -- a hole in one shape must not punch through an
##     unrelated shape that happens to sit under it.
##
## `unit` is units-per-cell and drives curve flatness (see Bezier): texels per cell when baking,
## screen px per cell when the canvas uses this for preview.

## Flatness unit for callers that have no natural one (tests, bounds queries). High enough that a
## curve is smooth at ordinary export resolutions.
const DEFAULT_UNIT := 64.0

## `bridged_polygon`'s fallback search (`_bridge_pair`) is skipped past this many result x hole vertex
## pairs, and stops after this many candidates -- it only runs when the closest pair is unusable.
const MAX_BRIDGE_PAIRS := 4000000
const MAX_BRIDGE_TRIES := 3000
## Sort-key packing for that search: squared distance x SCALE (capped at MAX) above INDEX_BITS bits of
## flat pair index (2^24 > MAX_BRIDGE_PAIRS).
const BRIDGE_INDEX_BITS := 24
const BRIDGE_KEY_SCALE := 256.0
const BRIDGE_KEY_MAX := 274877906944.0  # 2^38


## `polygons`/`holes`/`colors`/`paint`/`pattern_recipe_ids`/`tint_target` are index-parallel, in
## paint order (later = on top), matching StrokeBoundarySampler.build's contract exactly.
## `raster_ids` additionally lists the node ids that need the raster fallback; they contribute no
## analytic geometry.
static func build(tree: SvgTree, offset: Vector2 = Vector2.ZERO,
		unit: float = DEFAULT_UNIT) -> Dictionary:
	var polygons: Array[PackedVector2Array] = []
	var holes: Array[Array] = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	var tint_target: Array[bool] = []
	var raster_ids := PackedInt32Array()

	if tree != null:
		# `unit` reaches clip sampling too, so a curved clip is flattened at the same resolution as the
		# geometry it cuts rather than at draw_list's own default.
		for entry in tree.draw_list(false, unit):
			var id := int(entry["id"])
			var n := tree.get_node(id)
			if n == null:
				continue
			if n.needs_raster:
				raster_ids.append(id)
				continue
			var one := node_geometry(n, entry["xform"], float(entry["opacity"]), offset, unit,
				entry.get("clip", [] as Array[PackedVector2Array]), bool(entry.get("clipped", false)))
			var one_polys: Array[PackedVector2Array] = one["polygons"]
			for i in one_polys.size():
				polygons.append(one_polys[i])
				holes.append((one["holes"] as Array)[i])
				colors.append((one["colors"] as Array[Color])[i])
				paint.append((one["paint"] as Array[Callable])[i])
				tint_target.append((one["tint_target"] as Array[bool])[i])
				# Always -1: an SVG node has no node-graph texture link. The key exists so the seam
				# dictionary matches StrokeBoundarySampler's shape exactly.
				pattern_recipe_ids.append(-1)
		
	return {
		"polygons": polygons,
		"holes": holes,
		"colors": colors,
		"paint": paint,
		"pattern_recipe_ids": pattern_recipe_ids,
		"tint_target": tint_target,
		# Empty = 1.0 everywhere: a node's opacity is already folded into its colours above, so the
		# grid kind's per-entry layer opacity has nothing left to add here.
		"opacity": PackedFloat32Array(),
		"raster_ids": raster_ids,
	}


## Union of everything the tree draws, in cell space -- what ExportBounds needs for an SVG document.
## Includes stroke outlines, since a wide stroke extends past its own path. An empty Rect2 when
## nothing draws.
static func bounds(tree: SvgTree, unit: float = DEFAULT_UNIT) -> Rect2:
	var built := build(tree, Vector2.ZERO, unit)
	var polys: Array[PackedVector2Array] = built["polygons"]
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


## Everything ONE node draws, in its own paint order: `{polygons, holes, colors, paint, tint_target}`,
## index-parallel, already in world (cell) space. Public because the canvas needs exactly this per
## node to cache and draw -- sharing it is what keeps the on-screen preview and the baked atlas
## geometrically identical instead of drifting apart through two tessellators.
## `clip` is the accumulated clip-path region in world space (see SvgTree.draw_list); `clipped` says
## whether one applies at all, since an empty list means "unbounded" before any clip and "nothing
## survives" after one.
static func node_geometry(n: SvgNode, xf: Transform2D, alpha: float = 1.0,
		offset: Vector2 = Vector2.ZERO, unit: float = DEFAULT_UNIT,
		clip: Array[PackedVector2Array] = [], clipped: bool = false) -> Dictionary:
	var polygons: Array[PackedVector2Array] = []
	var holes: Array[Array] = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var tint_target: Array[bool] = []
	var out := {"polygons": polygons, "holes": holes, "colors": colors, "paint": paint,
		"tint_target": tint_target}
	if n == null or n.needs_raster:
		return out

	# World-space (cell-space) rings, one per subpath, plus whether each was authored closed.
	var rings: Array[PackedVector2Array] = []
	var closed_flags: Array[bool] = []
	for sp in n.subpaths:
		var pts := sp.transformed(xf).sample(unit)
		for i in pts.size():
			pts[i] += offset
		if pts.size() >= 2:
			rings.append(pts)
			closed_flags.append(sp.closed)
	if rings.is_empty():
		return out

	var stroke_first := n.paint_order == SvgNode.PaintOrder.STROKE_FILL
	if stroke_first:
		_append_stroke(n, xf, alpha, unit, rings, closed_flags,
			polygons, holes, colors, paint, tint_target)
	if n.has_fill():
		_append_fill(n, xf, alpha, offset, rings,
			polygons, holes, colors, paint, tint_target)
	if not stroke_first:
		_append_stroke(n, xf, alpha, unit, rings, closed_flags,
			polygons, holes, colors, paint, tint_target)
	if clipped:
		_apply_clip(clip, offset, polygons, holes, colors, paint, tint_target)
	return out


## Clips everything this node emitted to `clip` (world space, already offset-free -- the caller's
## `offset` is applied to the geometry but not to the clip, so it is applied here).
##
## Holes ride along unchanged, which is exact rather than approximate: (A ∩ C) \ H is the same set as
## (A \ H) ∩ C, so a hole outside the surviving region simply never gets consulted.
static func _apply_clip(clip: Array[PackedVector2Array], offset: Vector2,
		polygons: Array[PackedVector2Array], holes: Array[Array], colors: Array[Color],
		paint: Array[Callable], tint_target: Array[bool]) -> void:
	var shifted: Array[PackedVector2Array] = []
	for c in clip:
		var moved := PackedVector2Array()
		moved.resize(c.size())
		for i in c.size():
			moved[i] = c[i] + offset
		shifted.append(moved)

	# The clip region's own rings are classified the same way a fill's are: several sibling shapes in
	# one <clipPath> union (nesting rarely applies), but a single path with opposite-wound subpaths
	# is a genuine annulus under SVG's default nonzero clip-rule, and unioning those would fill the
	# ring's middle instead of clipping it away.
	var region := classify_rings(shifted, SvgNode.FillRule.NONZERO)
	var clip_outers: Array = region["outers"]
	var clip_holes: Array = region["holes"]

	var out_polys: Array[PackedVector2Array] = []
	var out_holes: Array[Array] = []
	var out_colors: Array[Color] = []
	var out_paint: Array[Callable] = []
	var out_tint: Array[bool] = []
	for i in polygons.size():
		# A clip that survived as nothing removes everything; one that contains the shape returns it
		# unchanged, which is what makes Figma's whole-artboard root clip free.
		var split := _clip_one(polygons[i], clip_outers, clip_holes)
		var pieces: Array = split["outers"]
		var piece_holes: Array = split["holes"]
		for j in pieces.size():
			out_polys.append(pieces[j])
			# The shape's own holes survive the clip unchanged -- (A ∩ C) \ H is the same set as
			# (A \ H) ∩ C -- and the clip may have cut holes of its own, which have to be kept too
			# rather than discarded (an annulus-shaped clip would otherwise bake solid).
			out_holes.append((holes[i] as Array) + (piece_holes[j] as Array))
			out_colors.append(colors[i])
			out_paint.append(paint[i])
			out_tint.append(tint_target[i])
	polygons.assign(out_polys)
	holes.assign(out_holes)
	colors.assign(out_colors)
	paint.assign(out_paint)
	tint_target.assign(out_tint)


## `poly` intersected with each clip outer, then with each of the clip's own holes subtracted, split
## into surviving outers and the holes that subtraction cut. Clipper marks a hole by winding it
## clockwise -- the same convention `split_outers_and_holes` relies on, which is why this routes
## through it rather than filtering clockwise pieces away and silently filling the ring.
static func _clip_one(poly: PackedVector2Array, clip_outers: Array,
		clip_holes: Array) -> Dictionary:
	var outers: Array[PackedVector2Array] = []
	var hole_lists: Array = []
	for c in clip_outers.size():
		var pieces: Array[PackedVector2Array] = Geometry2D.intersect_polygons(poly, clip_outers[c])
		for hole: PackedVector2Array in (clip_holes[c] as Array):
			var cut: Array[PackedVector2Array] = []
			for piece in pieces:
				for remainder in Geometry2D.clip_polygons(piece, hole):
					cut.append(remainder)
			pieces = cut
		var split := split_outers_and_holes(pieces)
		for i in (split["outers"] as Array).size():
			outers.append((split["outers"] as Array)[i])
			hole_lists.append((split["holes"] as Array)[i])
	return {"outers": outers, "holes": hole_lists}


## The node's fill: one entry per OUTER ring, each carrying whichever rings its fill rule makes
## holes of it. An open subpath is implicitly closed for filling, per SVG.
static func _append_fill(n: SvgNode, xf: Transform2D, alpha: float, offset: Vector2,
		rings: Array[PackedVector2Array], polygons: Array[PackedVector2Array], holes: Array[Array],
		colors: Array[Color], paint: Array[Callable], tint_target: Array[bool]) -> void:
	var classified := classify_rings(rings, n.fill_rule)
	var outers: Array = classified["outers"]
	var hole_lists: Array = classified["holes"]
	var fill := n.fill
	fill.a *= alpha
	for i in outers.size():
		var poly: PackedVector2Array = outers[i]
		if poly.size() < 3:
			continue
		polygons.append(poly)
		holes.append(hole_lists[i])
		colors.append(fill)
		tint_target.append(n.tint_target and n.gradient == null)
		paint.append(_gradient_sampler(n, xf, offset, alpha, poly))


## The node's stroke, converted to real geometry. Every ring is offset by half the stroke width;
## a closed ring uses END_JOINED (Clipper then returns the outer ring plus the inner one, which is a
## hole in the resulting band), an open one uses the node's own cap.
static func _append_stroke(n: SvgNode, xf: Transform2D, alpha: float, unit: float,
		rings: Array[PackedVector2Array], closed_flags: Array[bool],
		polygons: Array[PackedVector2Array], holes: Array[Array], colors: Array[Color],
		paint: Array[Callable], tint_target: Array[bool]) -> void:
	if not n.has_stroke():
		return
	var width := n.stroke_width * transform_scale(xf)
	if width <= 0.0:
		return
	var stroke := n.stroke
	stroke.a *= alpha
	for i in rings.size():
		var ring: PackedVector2Array = rings[i]
		var end_type := Geometry2D.END_JOINED if closed_flags[i] else n.geometry_end()
		var pieces := Geometry2D.offset_polyline(ring, width * 0.5, n.geometry_join(), end_type)
		var split := split_outers_and_holes(pieces)
		var outers: Array = split["outers"]
		var hole_lists: Array = split["holes"]
		for j in outers.size():
			var poly: PackedVector2Array = outers[j]
			if poly.size() < 3:
				continue
			polygons.append(poly)
			holes.append(hole_lists[j])
			colors.append(stroke)
			tint_target.append(false)
			paint.append(Callable())


## The per-pixel colour sampler for a gradient-filled node, in the same world space as `poly` -- the
## same closure shape StrokeBoundarySampler builds for a grid face, so PolygonSdf.bake_color needs no
## branch. An invalid Callable means "use the flat colour".
##
## A RADIAL gradient under a non-uniform or skewed transform is genuinely elliptical, which
## FaceGradient cannot express; its radius is taken from the transformed axis length. Same accepted
## approximation the rest of this file makes about pen shape.
static func _gradient_sampler(n: SvgNode, xf: Transform2D, offset: Vector2, alpha: float,
		poly: PackedVector2Array) -> Callable:
	if n.gradient == null:
		return Callable()
	var fg := n.gradient.clone()
	fg.p0 = xf * fg.p0 + offset
	fg.p1 = xf * fg.p1 + offset
	if not is_equal_approx(alpha, 1.0):
		for s in fg.stops:
			s.color.a *= alpha
	var grad := fg.to_gradient()
	return func(p: Vector2) -> Color: return grad.sample(fg.axis_t(p, poly))


## Average scale factor of `xf`, used to carry a stroke width from a node's local space into world
## space. A non-uniform or skewed transform makes an SVG stroke an elliptical pen, which Clipper's
## round/miter offsetting cannot reproduce -- averaging the two axes is the standard approximation
## and keeps the width right for the uniform case, which is what an import from any real tool
## produces.
static func transform_scale(xf: Transform2D) -> float:
	var s := xf.get_scale()
	return (absf(s.x) + absf(s.y)) * 0.5


## Per-ring "is this a hole" flags, index-parallel with `rings` -- the depth/winding classification
## `classify_rings` makes before it reorders rings into outers and hole lists. Pulled out on its own
## because SvgMerge needs the same per-ring decision on a single source node's own rings (to learn
## its outer/hole INTENT before the rings move into another node's frame) without wanting the
## reordering `classify_rings` does on top of it.
##
## A ring nested an odd number deep is a hole under EVENODD; under NONZERO it is a hole only when it
## also winds against its container, which is how every real authoring tool marks one.
##
## Containment is decided by testing a ring's first point against the candidate container. That is
## exact for the nested, non-crossing rings a fill is made of, and the degenerate case it cannot
## resolve (a vertex lying exactly on another ring's boundary) does not arise in authored artwork.
static func ring_hole_flags(rings: Array[PackedVector2Array], fill_rule: int) -> Array[bool]:
	var dc := _ring_depth_and_container(rings)
	return _hole_flags_for(rings, fill_rule, dc["depth"], dc["container"])


## The actual is-hole rule, given pre-computed `depth`/`container` (so `classify_rings` doesn't pay
## for the O(n^2) containment test twice -- once for the flags, once for hole attachment).
static func _hole_flags_for(rings: Array[PackedVector2Array], fill_rule: int,
		depth: PackedInt32Array, container: PackedInt32Array) -> Array[bool]:
	var n := rings.size()
	var is_hole: Array[bool] = []
	is_hole.resize(n)
	for i in n:
		var odd := depth[i] % 2 == 1
		if fill_rule == SvgNode.FillRule.EVENODD:
			is_hole[i] = odd
		else:
			var c := container[i]
			is_hole[i] = odd and c != -1 and _is_clockwise(rings[i]) != _is_clockwise(rings[c])
	return is_hole


## A point NEAR `ring`'s own boundary but nudged just inside it -- close enough to preserve the
## vertex probe's original semantics ("is this ring AS A WHOLE nested inside another ring"; a point
## deep inside a big outer ring can legitimately also sit inside a smaller ring properly nested
## within it, e.g. an annulus's own hole, which is correct geometry, not a probe failure -- so a
## deep/centroid probe asks the WRONG question here, not just an imprecise one), while no longer
## being an exact ring VERTEX, which can coincide bit-for-bit with a sibling ring's own vertex (the
## routine case for Clipper output split at a keyhole bridge).
##
## Probes from the ring's LONGEST edge, never always its first -- a keyhole bridge leaves a chain of
## short "junction" edges near the splice point, and two sibling rings can share one of those
## OUTRIGHT (identical endpoints, opposite direction), not just a lone vertex; a small ring on the
## other side of that shared edge can then swallow a nudge meant to stay inside THIS ring, however
## small, since the two rings are immediately adjacent right there. The longest edge is a real
## polygon side, not a splice artifact, virtually every time, and gives the nudge the most room
## before it could reach anything else. Falls back through every edge, longest first, before giving
## up on the exact vertex -- a ring all of whose edges are compromised is the true degenerate case
## this heuristic already accepts it can't resolve.
static func _ring_interior_probe(ring: PackedVector2Array) -> Vector2:
	var n := ring.size()
	var order := range(n)
	order.sort_custom(func(a: int, b: int) -> bool:
		return ring[a].distance_squared_to(ring[(a + 1) % n]) > ring[b].distance_squared_to(ring[(b + 1) % n]))
	for i in order:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % n]
		var dir := p1 - p0
		if dir.length_squared() < 1e-12:
			continue
		var mid := (p0 + p1) * 0.5
		var normal := Vector2(-dir.y, dir.x).normalized()
		var edge_len := dir.length()
		# Smallest nudge that lands inside wins -- a fixed fraction of the edge's own length
		# overshoots a THIN band (two nested rings only a hair's width apart, e.g. a near-zero-width
		# Clipper slit turned real band), landing back inside the OTHER ring instead of this one.
		var scales: PackedFloat64Array = [1e-6, 1e-5, 1e-4, 1e-3, 1e-2]
		for scale in scales:
			var eps: float = edge_len * scale
			for s in [1.0, -1.0]:
				var probe: Vector2 = mid + normal * eps * s
				if Geometry2D.is_point_in_polygon(probe, ring):
					return probe
	return ring[0]  # every edge degenerate or exhausted -- fall back to the old vertex probe


## `depth[i]` = how many OTHER rings contain a point strictly inside ring `i`, by COUNTING, never by
## walking a container chain: two rings that merely overlap (neither nested in the other) can each
## end up containing a point of the other -- a real case, not just a theoretical one, e.g. two
## identical overlapping shapes -- and a chain walk over a mutual pair like that loops forever.
## Counting has no such failure mode; it just may over/under-count a crossing pair, which the class
## doc already accepts as the one degenerate case this heuristic can't resolve. `container[i]` is
## the smallest-area ring among those, used only to decide winding direction and hole attachment --
## a single immediate parent is enough for both, even though `depth` itself is a plain count.
##
## The probe is `_ring_interior_probe(rings[i])`, NOT `rings[i][0]` -- a boundary VERTEX is fragile
## the moment two rings share one (the routine case for Clipper output split at a keyhole bridge:
## sibling fragments come back touching at exact coincident points), since a boundary-touching probe
## reads as "inside" and can invert a large sibling region into a "hole" of a tiny one it merely
## touches. Real, not hypothetical: an annulus region (RegionBool's own keyholed subject) cut by an
## external shape can fragment into a big remainder plus slivers that share a vertex with it, and
## the old vertex probe misclassified the BIG remainder as the tiny sliver's hole -- see
## region_bool_test.gd's own regression test for the exact repro.
static func _ring_depth_and_container(rings: Array[PackedVector2Array]) -> Dictionary:
	var n := rings.size()
	var depth := PackedInt32Array()
	depth.resize(n)
	var container := PackedInt32Array()
	container.resize(n)
	var probes: Array[Vector2] = []
	for r in rings:
		probes.append(_ring_interior_probe(r) if r.size() >= 3 else Vector2.ZERO)
	for i in n:
		depth[i] = 0
		container[i] = -1
		if rings[i].is_empty():
			continue
		var probe := probes[i]
		var best_area := INF
		for j in n:
			if i == j or rings[j].size() < 3:
				continue
			if Geometry2D.is_point_in_polygon(probe, rings[j]):
				depth[i] += 1
				var area := absf(signed_area(rings[j]))
				if area < best_area:
					best_area = area
					container[i] = j
	return {"depth": depth, "container": container}


## Splits rings into outers and their holes by nesting depth -- see `ring_hole_flags` for the actual
## classification rule, applied here verbatim.
static func classify_rings(rings: Array[PackedVector2Array], fill_rule: int) -> Dictionary:
	var n := rings.size()
	var outers: Array[PackedVector2Array] = []
	var hole_lists: Array = []
	if n == 0:
		return {"outers": outers, "holes": hole_lists}

	var dc := _ring_depth_and_container(rings)
	var container: PackedInt32Array = dc["container"]
	var is_hole := _hole_flags_for(rings, fill_rule, dc["depth"], container)

	var index_of := {}
	for i in n:
		if not is_hole[i]:
			index_of[i] = outers.size()
			outers.append(rings[i])
			hole_lists.append([])
	for i in n:
		if is_hole[i]:
			var c: int = container[i]
			# A hole whose container is itself a hole (or has none) attaches to nothing; dropping it
			# is right -- an even-depth region is solid again, and its own outer ring already covers
			# this area.
			if index_of.has(c):
				(hole_lists[index_of[c]] as Array).append(rings[i])
	return {"outers": outers, "holes": hole_lists}


## Splits a Geometry2D polygon result into outer rings and the holes inside them. Godot's Clipper
## wrapper marks a hole by winding it CLOCKWISE relative to its outer ring -- the same convention
## clip_polygons uses.
static func split_outers_and_holes(pieces: Array[PackedVector2Array]) -> Dictionary:
	var outers: Array[PackedVector2Array] = []
	var hole_rings: Array[PackedVector2Array] = []
	for piece in pieces:
		if piece.size() < 3:
			continue
		if Geometry2D.is_polygon_clockwise(piece):
			hole_rings.append(piece)
		else:
			outers.append(piece)
	var hole_lists: Array = []
	for i in outers.size():
		hole_lists.append([])
	# Attach each hole to the outer ring that actually contains it; with one outer (the usual case)
	# that is unambiguous, and with several a hole belongs to exactly one of them.
	for hole in hole_rings:
		var target := -1
		for i in outers.size():
			if Geometry2D.is_point_in_polygon(hole[0], outers[i]):
				target = i
				break
		if target != -1:
			(hole_lists[target] as Array).append(hole)
	if outers.is_empty() and not hole_rings.is_empty():
		# Every piece wound clockwise: there is no enclosing ring, so they ARE the shape. Godot can
		# return this for a simple offset whose input was wound clockwise to begin with.
		for hole in hole_rings:
			outers.append(hole)
			hole_lists.append([])
	return {"outers": outers, "holes": hole_lists}


## `outer` with each hole spliced in through a zero-width "bridge" channel, producing ONE simple
## polygon that Geometry2D.triangulate_polygon can handle -- it has no holes API, and the canvas has
## to fill a letter counter or a donut somehow.
##
## For DRAWING only. The bake deliberately does not use this: there, a hole is subtracted
## analytically in PolygonSdf, because a zero-width slit reads as a real boundary in a distance
## field and would show up as a seam. When filling, the same slit is invisible.
##
## Each hole is bridged at a MUTUALLY VISIBLE vertex pair found by Eberly's rule (`_bridge_ray_vertex`),
## rightmost hole first: cast a +x ray from the hole's own rightmost vertex, take the outer-ring vertex
## the first edge it meets offers, and step aside to the reflex vertex that blocks it, if any. That is
## a CONSTRUCTION of a valid channel rather than a search for one, which is why it replaced the old
## "closest vertex pair that happens to be clear" rule: on a 78-hole imported path
## (`.claude/docs/SVG_ASSETS.md`, maga5's black outline) the search failed outright past ~19 holes --
## the ring drew through the wrong copy of an already-bridged vertex, ear clipping returned empty and
## the caller's self-union fallback then REFILLED every hole -- and cost 12s at one zoom level, since
## every candidate pair was re-ranked against a ring that grows with each splice. Ordering by rightmost
## vertex is what makes the ray safe: a hole still to come lies entirely left of this one's rightmost
## point, so the channel cannot cross it, and one already merged is simply part of `result`.
##
## `_bridge_pair`'s closest-pair search survives as the fallback for the cases the ray cannot answer
## (no edge to the right at all -- a hole not actually inside `outer`, which Clipper output can hand us
## -- or a channel `_bridge_clear` still rejects, e.g. through the zero-width slit of an earlier
## bridge). Never affects the exported asset.
static func bridged_polygon(outer: PackedVector2Array, holes: Array) -> PackedVector2Array:
	if holes.is_empty() or outer.size() < 3:
		return outer
	var ordered: Array[PackedVector2Array] = []
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3:
			ordered.append(hole)
	if ordered.is_empty():
		return outer
	ordered.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return _max_x(a) > _max_x(b))

	var result := outer.duplicate()
	for h in ordered.size():
		# The bridge only closes into a valid simple polygon when the hole runs against the outer
		# ring; a hole already wound that way is left alone.
		var ring := ordered[h].duplicate()
		if Geometry2D.is_polygon_clockwise(ring) == Geometry2D.is_polygon_clockwise(result):
			ring.reverse()
		# Shoelace sign = which side of each directed edge the interior is on (positive: the left).
		var side := 1.0 if signed_area(result) > 0.0 else -1.0
		var later := ordered.slice(h + 1)
		var hi := _max_x_index(ring)
		var oi := _bridge_ray_vertex(result, ring[hi], side)
		if oi == -1 or not _bridge_clear(result, oi, ring, hi, later, side):
			var pair := _bridge_pair(result, ring, later)
			oi = pair.x
			hi = pair.y
		var spliced := PackedVector2Array()
		for k in oi + 1:
			spliced.append(result[k])
		for m in ring.size():
			spliced.append(ring[(hi + m) % ring.size()])
		spliced.append(ring[hi])          # close the hole loop
		for k in range(oi, result.size()):
			spliced.append(result[k])     # and come back out along the same channel
		result = spliced
	return result


## Largest x over `ring`, and the index of the vertex holding it -- the hole's bridge endpoint under
## Eberly's rule, and (as a value) the key `bridged_polygon` orders holes by.
static func _max_x(ring: PackedVector2Array) -> float:
	var best := -INF
	for p in ring:
		if p.x > best:
			best = p.x
	return best


static func _max_x_index(ring: PackedVector2Array) -> int:
	var best := -INF
	var at := 0
	for i in ring.size():
		if ring[i].x > best:
			best = ring[i].x
			at = i
	return at


## The vertex of `result` that is mutually visible from `m` (a hole's rightmost point), by Eberly's
## construction from "Triangulation by Ear Clipping": -1 when the +x ray from `m` leaves the polygon
## without meeting an edge at all, which means `m` is not inside `result` and there is nothing to
## bridge to.
##
## Cast the ray, keep the NEAREST crossing `hit`, and take that edge's own rightmost endpoint `p` --
## which is at least as far right as `hit`, so the channel never runs back past the hole. `p` is
## visible from `m` unless a REFLEX vertex of `result` lies inside triangle (`m`, `hit`, `p`); a convex
## one cannot block, since the polygon boundary is locally outside its own corner there. Among the
## blockers, the one whose direction from `m` is closest to the +x axis (ties broken by distance) is
## itself visible -- nothing can lie between it and `m` without being a closer blocker.
##
## The half-open crossing test (`(a.y > m.y) != (b.y > m.y)`) counts a vertex exactly on the ray once,
## never twice, which is what keeps a horizontal ray through a corner from picking a phantom edge.
static func _bridge_ray_vertex(result: PackedVector2Array, m: Vector2, side: float) -> int:
	var n := result.size()
	var best_x := INF
	var edge := -1
	for k in n:
		var a := result[k]
		var b := result[(k + 1) % n]
		if (a.y > m.y) == (b.y > m.y):
			continue
		var x: float = a.x + (m.y - a.y) / (b.y - a.y) * (b.x - a.x)
		if x <= m.x or x >= best_x:
			continue
		best_x = x
		edge = k
	if edge == -1:
		return -1
	var hit := Vector2(best_x, m.y)
	var nxt := (edge + 1) % n
	var p := nxt if result[nxt].x > result[edge].x else edge
	var pv := result[p]
	var pick := p
	var best_angle := INF
	var best_dist := INF
	for k in n:
		if k == p:
			continue
		var v := result[k]
		if v.x < m.x:
			continue  # the triangle lies entirely to the right of `m`
		var prev := result[(k + n - 1) % n]
		var after := result[(k + 1) % n]
		if side * (v - prev).cross(after - v) >= 0.0:
			continue  # convex corner -- never a blocker
		if not Geometry2D.point_is_inside_triangle(v, m, hit, pv):
			continue
		var d := v - m
		var angle := absf(atan2(d.y, d.x))
		var dist := d.length_squared()
		if angle < best_angle or (angle == best_angle and dist < best_dist):
			best_angle = angle
			best_dist = dist
			pick = k
	return pick


## The (index into `result`, index into `ring`) pair `bridged_polygon` splices `ring` in through.
## Candidates, best first: every pair tied for the closest distance (exact ties are the same point at
## its two occurrences in an already-bridged ring, so a valid corner is found among them); then, when
## the closest point is unusable, every other pair nearest first. The first candidate `_bridge_clear`
## accepts wins; if none does, the plain closest pair (the pre-fix answer) is returned, so a
## pathological input degrades to a slightly wrong fill rather than failing.
## `later` is the holes not yet bridged -- a channel must not cross those either.
static func _bridge_pair(result: PackedVector2Array, ring: PackedVector2Array, later: Array) -> Vector2i:
	# Shoelace sign = which side of each directed edge the interior is on (positive: the left).
	var side := 1.0 if signed_area(result) > 0.0 else -1.0
	var best := INF
	var ties: Array[Vector2i] = []
	for i in result.size():
		for j in ring.size():
			var d := result[i].distance_squared_to(ring[j])
			if d < best:
				best = d
				ties.clear()
				ties.append(Vector2i(i, j))
			elif d == best:
				ties.append(Vector2i(i, j))
	for c in ties:
		if _bridge_clear(result, c.x, ring, c.y, later, side):
			return c

	if result.size() * ring.size() > MAX_BRIDGE_PAIRS:
		return ties[0]
	# Every pair, nearest first: the distance packed into the high bits of an int so the native sort
	# orders them, the pair's flat index into the low bits.
	var m := ring.size()
	var keys: Array[int] = []
	for i in result.size():
		for j in m:
			var d := minf(result[i].distance_squared_to(ring[j]) * BRIDGE_KEY_SCALE, BRIDGE_KEY_MAX)
			keys.append((int(d) << BRIDGE_INDEX_BITS) | (i * m + j))
	keys.sort()
	for k in mini(keys.size(), MAX_BRIDGE_TRIES):
		var flat := keys[k] & ((1 << BRIDGE_INDEX_BITS) - 1)
		var oi := floori(float(flat) / m)
		if _bridge_clear(result, oi, ring, flat - oi * m, later, side):
			return Vector2i(oi, flat - oi * m)
	return ties[0]


## Whether a channel from `result[oi]` to `ring[hi]` is usable: it leaves each corner INTO the polygon
## (`_in_cone`) and crosses no edge of the ring so far, of the hole itself, or of a hole still to come.
## Edges touching either endpoint are skipped -- they meet the channel at that endpoint by definition.
static func _bridge_clear(result: PackedVector2Array, oi: int, ring: PackedVector2Array, hi: int,
		later: Array, side: float) -> bool:
	var p := result[oi]
	var q := ring[hi]
	if not _in_cone(result, oi, q - p, side) or not _in_cone(ring, hi, p - q, side):
		return false
	if _crosses_ring(p, q, result, p) or _crosses_ring(p, q, ring, q):
		return false
	for other: PackedVector2Array in later:
		if _crosses_ring(p, q, other, Vector2(INF, INF)):
			return false
	return true


## Whether segment `a`-`b` meets any edge of `ring` other than one with `skip` as an endpoint.
static func _crosses_ring(a: Vector2, b: Vector2, ring: PackedVector2Array, skip: Vector2) -> bool:
	var n := ring.size()
	var prev := ring[n - 1]
	for k in n:
		var cur := ring[k]
		if prev != skip and cur != skip and Geometry2D.segment_intersects_segment(a, b, prev, cur) != null:
			return true
		prev = cur
	return false


## Whether direction `d` from `ring[i]` points into the polygon's interior at that corner. `side`
## (+1 / -1) says which side of a directed edge the interior is on. A convex corner's interior is the
## intersection of its two edges' interior half-planes, a reflex corner's their union; a direction
## running exactly along an edge is refused (the channel would overlap it).
static func _in_cone(ring: PackedVector2Array, i: int, d: Vector2, side: float) -> bool:
	var n := ring.size()
	var a := ring[i]
	var into := a - ring[(i + n - 1) % n]
	var out := ring[(i + 1) % n] - a
	var left_of_in := side * into.cross(d) > 0.0
	var left_of_out := side * out.cross(d) > 0.0
	if side * into.cross(out) >= 0.0:
		return left_of_in and left_of_out
	return left_of_in or left_of_out


## Canvas-only recovery for a ring that crosses ITSELF -- a hand-authored nonzero-fill path drawn as
## one self-overlapping contour (a figure-eight, a looped flourish), which real imported SVG art
## does contain. `Geometry2D.triangulate_polygon` is ear-clipping: it requires a SIMPLE polygon and
## silently returns an empty array on a self-intersecting one, so the caller drew nothing for that
## ring at all -- and because the sampled crossing point's exact position shifts with curve sample
## count (`unit`), the ring flickered in and out as the user zoomed rather than failing consistently.
## Self-unioning the ring with itself resolves it into 1+ SIMPLE pieces under the same nonzero
## winding SVG's own fill rule already implies for a self-crossing contour, deterministically
## regardless of sample count. Callers use this ONLY once the direct triangulation has already
## failed -- an already-simple ring never pays for it and its output stays byte-identical.
##
## Clipper's union is not STRICTLY simple, though: an overshoot loop comes back pinched off at a
## repeated vertex inside one output ring, and ear clipping rejects that ring just as it rejected the
## original -- real case, 2026-09-19: a ~60k-cell² region's self-union came back as ONE ring with four
## pinched micro-loops, every piece failed, and the fallback drew nothing either. So the union's rings
## go through `RegionBool.classify` (split at repeated vertices, then outers/holes by winding)
## and each region comes back as ONE keyholed ring (`RegionBool.keyhole`) -- a hole is bridged in
## rather than emitted as a separate ring that every caller would otherwise FILL. Every returned
## piece is therefore fillable on its own; a sub-loop too degenerate to triangulate is simply the
## caller's to drop.
static func planarize(ring: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for region in planarize_regions(ring):
		out.append(RegionBool.keyhole(region))
	return out


## `planarize`'s unbridged form: the same 1+ regions (`RegionBool.make` -- an outer ring plus the holes
## inside it) BEFORE each is keyholed into one fillable ring. A caller that only FILLS wants
## `planarize`; one that also OUTLINES needs this, because the keyhole's zero-width channel is a real
## seam to a `draw_polyline` (and, worse, concatenating several pieces into one polyline draws a long
## bogus line from each piece's last point to the next one's first -- the canvas's selection/hover
## outline on a self-crossing grid face, see CanvasView._face_outline_rings).
static func planarize_regions(ring: PackedVector2Array) -> Array[Dictionary]:
	var merged: Array[PackedVector2Array] = Geometry2D.merge_polygons(ring, ring)
	if merged.is_empty():
		return [RegionBool.make(ring)]
	var regions := RegionBool.classify(merged)
	if regions.is_empty():
		for m in merged:
			regions.append(RegionBool.make(m))
	return regions


static func _is_clockwise(poly: PackedVector2Array) -> bool:
	return Geometry2D.is_polygon_clockwise(poly)


## Shoelace formula -- public so SvgFilter can measure a node's occupied area without a third copy
## of this same maths (svg_simplify.gd keeps its own private version, used only internally there;
## topology_ops.gd's own copy, TopologyOps.signed_area, was promoted public too for GridFilter's
## identical reason).
static func signed_area(poly: PackedVector2Array) -> float:
	var total := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		total += a.x * b.y - b.x * a.y
	return total * 0.5
