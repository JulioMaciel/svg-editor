class_name FaceOutline
extends RefCounted
## A face's own painted outline (CLOSED ring, `resolve`) or a Line's own painted outline (OPEN chain,
## `resolve_open`), both resolved to real filled geometry via Godot's Clipper bindings
## (Geometry2D.offset_polyline/offset_polygon/clip_polygons). The ONLY implementation for either --
## CanvasView._draw_faces_and_edges/_draw_line and AtlasBoundarySampler.build both call whichever
## one fits their own already-sampled points, so what the canvas draws and what the atlas bakes
## cannot drift apart. See .claude/docs/SHAPE_OUTLINES.md and .claude/docs/LINES.md.
##
## Takes POINTS, not (doc, face), for the same reason TopologyOps._inset_loop does: the canvas has
## a zoom-quantized, curve-flatness-sampled ring cached in _face_poly_cache, and the bake has
## FaceBoundarySampler.face_polygon's own CURVE_STEPS=12 one. Both are correct at their own
## resolution; forcing either to resample here would be pure waste.
##
## CENTER is offset_polyline(..., END_JOINED) -- SvgFlatten._append_stroke's closed-subpath call, with
## one difference: a ROUND join's arcs are refined (`_detail`, through RegionBool.offset_polyline), because
## Clipper's fixed arc tolerance left a thin round-cornered outline a one-segment chamfer. A MITER / BEVEL
## outline takes the plain Geometry2D call, byte for byte. INSIDE/OUTSIDE are a boolean difference against
## the face's own polygon (offset_polygon(+-width) then clip_polygons), deliberately NOT
## TopologyOps._inset_loop -- that naive miter offset has no miter limit and no bevel/round fallback,
## self-intersecting at any concave corner sharper than the offset, which is not tolerable for an
## arbitrary-width outline. The difference form also guarantees the band's shared edge is bit-for-bit the
## same ring the fill was triangulated from, so no hairline seam can open between fill and outline at any zoom.

## Below this width an outline is treated as none -- matches FaceData.has_outline()'s own gate, so a
## unoutlined document never reaches a single Geometry2D call.
const MIN_WIDTH := 0.0001
## Cells. `resolve_regions` grows every region by this before the union and shrinks the union back by it
## (a morphological closing), so pieces whose shared cut edge matches only to float noise still fuse
## into one region instead of leaving a slit the outline would trace. Far below a texel.
const FUSE_EPS := 0.001


## How much finer than Geometry2D's own flattening a ROUND join's arcs are made for an outline `width` cells wide: the
## Layer Outline's own rule at its default Smoothness (`LayerOutline.fit_tol` = 0.1 x the width clamped to
## [0.001, RingRefit.DEFAULT_TOL] -> `RegionBool.arc_detail`), so a thin round-cornered outline is a true arc, not
## the one-segment chamfer Clipper's fixed tolerance leaves at a sharp corner. A MITER/BEVEL outline never reads it.
static func _detail(width: float) -> float:
	return RegionBool.arc_detail(clampf(width * 0.1, 0.001, RingRefit.DEFAULT_TOL))


## FaceData.OutlineJoin -> Geometry2D.PolyJoinType -- the exact twin of SvgNode.geometry_join().
static func geometry_join(join: int) -> int:
	match join:
		FaceData.OutlineJoin.ROUND:
			return Geometry2D.JOIN_ROUND
		FaceData.OutlineJoin.BEVEL:
			return Geometry2D.JOIN_SQUARE
		_:
			return Geometry2D.JOIN_MITER


## `ring` resolved to a real outline band. Returns {"outers": Array[PackedVector2Array], "holes":
## Array} -- index-parallel, EXACTLY SvgFlatten.split_outers_and_holes' own contract (holes[i] is
## the Array of hole rings belonging to outers[i]). Plural on purpose: a pinched or self-crossing
## loop, or an INSIDE outline on a shape that pinches, can legitimately produce several disjoint
## bands -- returning only the first would silently lose art. An empty "outers" means "nothing to
## draw/bake", the normal answer for width <= 0 or a degenerate (<3-point) ring.
static func resolve(ring: PackedVector2Array, width: float, align: int, join: int) -> Dictionary:
	if width <= MIN_WIDTH or ring.size() < 3:
		return {"outers": [] as Array[PackedVector2Array], "holes": [] as Array}
	# Winding normalized once, here, so +-width means the same thing for every caller regardless
	# of the input ring's own winding -- TopologyOps.signed_area's own convention (screen Y-down:
	# clockwise loops are positive), this repo's grid loops are always authored in.
	var r := ring.duplicate()
	if TopologyOps.signed_area(r) < 0.0:
		r.reverse()
	var jt := geometry_join(join)
	var detail := _detail(width)
	var pieces: Array[PackedVector2Array] = []
	match align:
		FaceData.OutlineAlign.INSIDE:
			var inner: Array[PackedVector2Array] = RegionBool.offset_polygon(r, -width, jt, detail)
			pieces = difference([r], inner)
		FaceData.OutlineAlign.OUTSIDE:
			var outer: Array[PackedVector2Array] = RegionBool.offset_polygon(r, width, jt, detail)
			pieces = difference(outer, [r])
		_:  # CENTER
			pieces = RegionBool.offset_polyline(r, width * 0.5, jt, Geometry2D.END_JOINED, detail)
	return SvgFlatten.split_outers_and_holes(pieces)


## `rings` -- hole-free faces of ONE compound shape sharing one outline (`CompoundOutline`) -- outlined as the
## single shape they are. `resolve_regions` with every ring its own hole-free region; a single ring IS
## `resolve`, byte for byte.
static func resolve_many(rings: Array[PackedVector2Array], width: float, align: int, join: int) -> Dictionary:
	var regions: Array[Dictionary] = []
	for ring in rings:
		regions.append(RegionBool.make(ring))
	return resolve_regions(regions, width, align, join)


## `regions` (each `RegionBool.make(outer, holes)` -- a face's outer ring plus its hole rings, HOLES.md) of ONE
## shape outlined as the single shape their UNION is: the band rims every outer AND every hole, and a cut
## line two pieces share (an old compound split around a hole) is never outlined. Same
## return contract as `resolve`; one hole-free region IS `resolve`, byte for byte.
##
## Per union region (an outer plus its holes), with `RegionBool.grow`/`shrink` the exact Minkowski offsets:
## INSIDE = region minus shrink(w); OUTSIDE = grow(w) minus region; CENTER = grow(w/2) minus
## shrink(w/2) -- every point within w/2 of any of the region's rings, which is what `resolve`'s
## offset_polyline gives a single ring.
static func resolve_regions(regions: Array[Dictionary], width: float, align: int, join: int) -> Dictionary:
	var usable: Array[Dictionary] = []
	for region in regions:
		if (region["outer"] as PackedVector2Array).size() >= 3:
			usable.append(region)
	if usable.size() == 1 and (usable[0]["holes"] as Array).is_empty():
		return resolve(usable[0]["outer"], width, align, join)
	var empty := {"outers": [] as Array[PackedVector2Array], "holes": [] as Array}
	if width <= MIN_WIDTH or usable.is_empty():
		return empty
	var jt := geometry_join(join)
	var detail := _detail(width)
	var bands: Array[Dictionary] = []
	for region in fused_regions(usable):
		match align:
			FaceData.OutlineAlign.INSIDE:
				bands.append_array(RegionBool.difference([region], RegionBool.shrink(region, width, jt, detail)))
			FaceData.OutlineAlign.OUTSIDE:
				bands.append_array(RegionBool.difference(RegionBool.grow(region, width, jt, detail), [region]))
			_:  # CENTER
				bands.append_array(RegionBool.difference(RegionBool.grow(region, width * 0.5, jt, detail),
					RegionBool.shrink(region, width * 0.5, jt, detail)))
	var outers: Array[PackedVector2Array] = []
	var holes: Array = []
	for band in bands:
		outers.append(band["outer"])
		holes.append(band["holes"])
	return {"outers": outers, "holes": holes}


## What a HOLED face paints -- its fill plus its band -- as regions: `region` itself for INSIDE (the band lies over the
## fill), the exact grow by the width for OUTSIDE (fill + band), by half of it for CENTER. The band rims every hole too
## (`resolve_regions`), so an outline's reach past a hole's rim is part of it, which `resolve` of the outer ring alone
## never was. `OutlineContent` wraps this, so a Layer Outline follows what the canvas and the bake paint.
static func covered(region: Dictionary, width: float, align: int, join: int) -> Array[Dictionary]:
	if width <= MIN_WIDTH or align == FaceData.OutlineAlign.INSIDE:
		return [region] as Array[Dictionary]
	var reach := width if align == FaceData.OutlineAlign.OUTSIDE else width * 0.5
	return RegionBool.grow(region, reach, geometry_join(join), _detail(width))


## `rings` as the regions their union covers -- each grown by FUSE_EPS, unioned, then shrunk back, so
## two pieces meeting along a cut that matches only to float noise still come back as ONE region.
static func fused(rings: Array[PackedVector2Array]) -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	for ring in rings:
		regions.append(RegionBool.make(ring))
	return fused_regions(regions)


## `fused` for regions that may carry holes (a hole-free one takes exactly `fused`'s ring path).
static func fused_regions(regions: Array[Dictionary]) -> Array[Dictionary]:
	var grown: Array[Dictionary] = []
	for region in regions:
		if (region["holes"] as Array).is_empty():
			for piece in Geometry2D.offset_polygon(RegionBool.positive(region["outer"]), FUSE_EPS, Geometry2D.JOIN_MITER):
				if piece.size() >= 3:
					grown.append(RegionBool.make(piece))
		else:
			grown.append_array(RegionBool.grow(region, FUSE_EPS, Geometry2D.JOIN_MITER))
	var out: Array[Dictionary] = []
	for region in RegionBool.union(grown):
		out.append_array(RegionBool.shrink(region, FUSE_EPS, Geometry2D.JOIN_MITER))
	return out


## How far a JOIN_MITER corner can reach along its bisector, as a multiple of the offset: Godot's
## Clipper binding has no miter-limit knob and uses Clipper's default of 2. A corner within it mitres
## to offset / sin(half its angle) -- the worst, 2x, at 60 degrees; a sharper one is squared off at
## the plain offset (measured 2026-09-26).
const MITER_LIMIT := 2.0


## How far past the face's own boundary this outline reaches, in grid cells -- INSIDE 0.0, CENTER
## width*0.5, OUTSIDE width. Analytic, so it costs no Clipper call; drives
## ExportBounds._padding_cells. A MITER corner sharper than a right angle reaches further along an
## axis than this; `corner_tips` gives those points exactly.
static func outward_reach(width: float, align: int) -> float:
	if width <= MIN_WIDTH:
		return 0.0
	match align:
		FaceData.OutlineAlign.INSIDE:
			return 0.0
		FaceData.OutlineAlign.OUTSIDE:
			return width
		_:
			return width * 0.5


## Every point an outline band of offset `delta` around `pts` reaches past a uniform `delta` pad -- no
## Clipper call. A MITER join's spike on the outer side of each turn (its true mitre length, capped
## at MITER_LIMIT * delta -- conservative past the limit, where Clipper squares it off: its squared
## corners stay inside that bound), and, for an OPEN chain with a SQUARE cap, the cap's two corners
## (delta along the tangent AND the normal). Everything else a band covers lies within `delta`
## of `pts`. ExportBounds merges these into the frame: a sharp corner of a wide outline used to be left
## to its one-cell slack and was clipped at the frame edge. A spike on the INSIDE of a closed ring's
## turn is returned too -- it lies within the shape, so it only ever widens the frame if it pokes
## through a very thin one.
static func corner_tips(pts: PackedVector2Array, delta: float, closed: bool, join: int,
		cap: int = LineData.LineCap.BUTT) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	if delta <= MIN_WIDTH or n < 2:
		return out
	if join == FaceData.OutlineJoin.MITER:
		for i in (range(n) if closed else range(1, n - 1)):
			var prev := pts[(i - 1 + n) % n]
			var here := pts[i]
			var next := pts[(i + 1) % n]
			var d0 := (here - prev).normalized()
			var d1 := (next - here).normalized()
			if d0.is_zero_approx() or d1.is_zero_approx():
				continue
			var turn := d0.cross(d1)
			if absf(turn) < 1e-6 and d0.dot(d1) > 0.0:
				continue  # straight on: no corner
			# The normals on the OUTER side of the turn -- where the offset edges separate and the
			# miter fills the gap.
			var n0 := Vector2(d0.y, -d0.x) if turn >= 0.0 else Vector2(-d0.y, d0.x)
			var n1 := Vector2(d1.y, -d1.x) if turn >= 0.0 else Vector2(-d1.y, d1.x)
			var bis := n0 + n1
			var reach := MITER_LIMIT * delta
			if bis.length_squared() > 1e-12:
				reach = minf(reach, delta * bis.length() / maxf(1.0 + n0.dot(n1), 1e-6))
				out.append(here + bis.normalized() * reach)
			else:
				out.append(here + d0 * reach)  # a full reversal: the spike runs straight on
	if not closed and cap == LineData.LineCap.SQUARE:
		for cap_end in [[pts[0], (pts[0] - pts[1]).normalized()], [pts[n - 1], (pts[n - 1] - pts[n - 2]).normalized()]]:
			var p: Vector2 = cap_end[0]
			var t: Vector2 = cap_end[1]
			var nn := Vector2(-t.y, t.x)
			out.append(p + (t + nn) * delta)
			out.append(p + (t - nn) * delta)
	return out


## LineData.LineCap -> Geometry2D's end type, the exact twin of SvgNode.geometry_end(). Only an
## OPEN path has caps; a closed ring uses END_JOINED instead (see `resolve`'s CENTER branch).
static func geometry_end(cap: int) -> int:
	match cap:
		LineData.LineCap.ROUND:
			return Geometry2D.END_ROUND
		LineData.LineCap.SQUARE:
			return Geometry2D.END_SQUARE
		_:
			return Geometry2D.END_BUTT


## `pts` (an OPEN chain, first point != last) resolved to a real outline band. Same return contract
## as `resolve` -- {"outers": Array[PackedVector2Array], "holes": Array}, index-parallel via
## SvgFlatten.split_outers_and_holes. `SvgFlatten._append_stroke`'s open-subpath call verbatim: one
## offset_polyline call, half-width delta, the chain's own join and cap.
##
## Three deliberate differences from `resolve`: no winding normalization (a polyline's band is
## direction-independent -- signed_area on an open chain is meaningless), `pts.size() >= 2` not
## `>= 3` (a two-point line is the common case, same guard SvgFlatten.node_geometry:112 uses for an
## open subpath), and no `align` parameter at all -- an open path has no interior, so INSIDE/OUTSIDE
## are undefined; a Line's outline is always centred, exactly like every SVG outline is.
static func resolve_open(pts: PackedVector2Array, width: float, join: int, cap: int) -> Dictionary:
	if width <= MIN_WIDTH or pts.size() < 2:
		return {"outers": [] as Array[PackedVector2Array], "holes": [] as Array}
	var pieces: Array[PackedVector2Array] = RegionBool.offset_polyline(pts, width * 0.5, geometry_join(join), geometry_end(cap), _detail(width))
	return SvgFlatten.split_outers_and_holes(pieces)


## How far past the chain's own points this outline reaches, in grid cells -- width*0.5 for a ROUND/
## BUTT cap and a ROUND/BEVEL join. A SQUARE cap's corners and a MITER join's spikes reach further;
## `corner_tips` gives those points exactly. Drives ExportBounds._max_outline_reach's line pass.
static func outward_reach_open(width: float) -> float:
	if width <= MIN_WIDTH:
		return 0.0
	return width * 0.5

## `base` with every piece of `cut` subtracted, piece by piece -- the iterative
## Geometry2D.clip_polygons idiom, generalized to a `base` that can itself already be
## several pieces (an offset_polygon call can return more than one). Public -- ShapeSubtract needs
## this same accumulator (features/shape_subtract.gd), not a second copy.
## several pieces (an offset_polygon call can return more than one).
static func difference(base: Array[PackedVector2Array], cut: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = base.duplicate()
	for c in cut:
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			for remainder in Geometry2D.clip_polygons(piece, c):
				next.append(remainder)
		pieces = next
	return pieces
