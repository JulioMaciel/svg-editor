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


## Splits rings into outers and their holes by nesting depth. A ring nested an odd number of deep is
## a hole under EVENODD; under NONZERO it is a hole only when it also winds against its container,
## which is how every real authoring tool marks one.
##
## Containment is decided by testing a ring's first point against the candidate container. That is
## exact for the nested, non-crossing rings a fill is made of, and the degenerate case it cannot
## resolve (a vertex lying exactly on another ring's boundary) does not arise in authored artwork.
static func classify_rings(rings: Array[PackedVector2Array], fill_rule: int) -> Dictionary:
	var n := rings.size()
	var outers: Array[PackedVector2Array] = []
	var hole_lists: Array = []
	if n == 0:
		return {"outers": outers, "holes": hole_lists}

	var depth := PackedInt32Array()
	depth.resize(n)
	var container := PackedInt32Array()
	container.resize(n)
	for i in n:
		depth[i] = 0
		container[i] = -1
		if rings[i].is_empty():
			continue
		var probe := rings[i][0]
		# The innermost container is the one with the greatest depth, but depths are not known yet --
		# resolve by counting containers now and picking the smallest-area one as the immediate
		# parent, which is enough for the winding comparison below.
		var best_area := INF
		for j in n:
			if i == j or rings[j].size() < 3:
				continue
			if Geometry2D.is_point_in_polygon(probe, rings[j]):
				depth[i] += 1
				var area := absf(_signed_area(rings[j]))
				if area < best_area:
					best_area = area
					container[i] = j

	var is_hole := []
	is_hole.resize(n)
	for i in n:
		var odd := depth[i] % 2 == 1
		if fill_rule == SvgNode.FillRule.EVENODD:
			is_hole[i] = odd
		else:
			var c := container[i]
			is_hole[i] = odd and c != -1 and _is_clockwise(rings[i]) != _is_clockwise(rings[c])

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
## Each hole is bridged at the closest vertex pair, largest hole first. That is the cheap variant of
## the standard algorithm; a pathological arrangement (a hole whose closest outer vertex is not
## actually visible from it) can produce a slightly wrong preview fill, never a crash, and never
## affects the exported asset.
static func bridged_polygon(outer: PackedVector2Array, holes: Array) -> PackedVector2Array:
	if holes.is_empty() or outer.size() < 3:
		return outer
	var ordered: Array[PackedVector2Array] = []
	for hole: PackedVector2Array in holes:
		if hole.size() >= 3:
			ordered.append(hole)
	ordered.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return absf(_signed_area(a)) > absf(_signed_area(b)))

	var result := outer.duplicate()
	for hole in ordered:
		# The bridge only closes into a valid simple polygon when the hole runs against the outer
		# ring; a hole already wound that way is left alone.
		var ring := hole.duplicate()
		if Geometry2D.is_polygon_clockwise(ring) == Geometry2D.is_polygon_clockwise(result):
			ring.reverse()
		var best := INF
		var oi := 0
		var hi := 0
		for i in result.size():
			for j in ring.size():
				var d := result[i].distance_squared_to(ring[j])
				if d < best:
					best = d
					oi = i
					hi = j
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


static func _is_clockwise(poly: PackedVector2Array) -> bool:
	return Geometry2D.is_polygon_clockwise(poly)


static func _signed_area(poly: PackedVector2Array) -> float:
	var total := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		total += a.x * b.y - b.x * a.y
	return total * 0.5
