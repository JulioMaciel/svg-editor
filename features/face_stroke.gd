class_name FaceStroke
extends RefCounted
## A face's own painted stroke (CLOSED ring, `resolve`) or a Line's own painted stroke (OPEN chain,
## `resolve_open`), both resolved to real filled geometry via Godot's Clipper bindings
## (Geometry2D.offset_polyline/offset_polygon/clip_polygons). The ONLY implementation for either --
## CanvasView._draw_faces_and_edges/_draw_line and StrokeBoundarySampler.build both call whichever
## one fits their own already-sampled points, so what the canvas draws and what the atlas bakes
## cannot drift apart. See .claude/docs/STROKES.md and .claude/docs/LINES.md.
##
## Takes POINTS, not (doc, face), for the same reason TopologyOps._inset_loop does: the canvas has
## a zoom-quantized, curve-flatness-sampled ring cached in _face_poly_cache, and the bake has
## FaceBoundarySampler.face_polygon's own CURVE_STEPS=12 one. Both are correct at their own
## resolution; forcing either to resample here would be pure waste.
##
## CENTER is Geometry2D.offset_polyline(..., END_JOINED) -- SvgFlatten._append_stroke's closed-
## subpath call verbatim. INSIDE/OUTSIDE are a boolean difference against the face's own polygon
## (offset_polygon(+-width) then clip_polygons), deliberately NOT TopologyOps._inset_loop -- that
## naive miter offset has no miter limit and no bevel/round fallback, self-intersecting at any
## concave corner sharper than the offset. That weakness is tolerable for Border's fixed 1.0 cell
## offset; it is not tolerable for an arbitrary-width stroke. The difference form also guarantees
## the band's shared edge is bit-for-bit the same ring the fill was triangulated from, so no
## hairline seam can open between fill and stroke at any zoom.

## Below this width a stroke is treated as none -- matches FaceData.has_stroke()'s own gate, so a
## strokeless document never reaches a single Geometry2D call.
const MIN_WIDTH := 0.0001
## Cells. `resolve_many` grows every ring by this before the union and shrinks the union back by it
## (a morphological closing), so pieces whose shared cut edge matches only to float noise still fuse
## into one region instead of leaving a slit the stroke would trace. Far below a texel.
const FUSE_EPS := 0.001


## FaceData.StrokeJoin -> Geometry2D.PolyJoinType -- the exact twin of SvgNode.geometry_join().
static func geometry_join(join: int) -> int:
	match join:
		FaceData.StrokeJoin.ROUND:
			return Geometry2D.JOIN_ROUND
		FaceData.StrokeJoin.BEVEL:
			return Geometry2D.JOIN_SQUARE
		_:
			return Geometry2D.JOIN_MITER


## `ring` resolved to a real stroke band. Returns {"outers": Array[PackedVector2Array], "holes":
## Array} -- index-parallel, EXACTLY SvgFlatten.split_outers_and_holes' own contract (holes[i] is
## the Array of hole rings belonging to outers[i]). Plural on purpose: a pinched or self-crossing
## loop, or an INSIDE stroke on a shape that pinches, can legitimately produce several disjoint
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
	var pieces: Array[PackedVector2Array] = []
	match align:
		FaceData.StrokeAlign.INSIDE:
			var inner: Array[PackedVector2Array] = Geometry2D.offset_polygon(r, -width, jt)
			pieces = difference([r], inner)
		FaceData.StrokeAlign.OUTSIDE:
			var outer: Array[PackedVector2Array] = Geometry2D.offset_polygon(r, width, jt)
			pieces = difference(outer, [r])
		_:  # CENTER
			pieces = Geometry2D.offset_polyline(r, width * 0.5, jt, Geometry2D.END_JOINED)
	return SvgFlatten.split_outers_and_holes(pieces)


## `rings` -- the faces of ONE compound shape sharing one stroke (`CompoundStroke`) -- stroked as the
## single shape they are: their UNION's boundary gets the band, so a cut line two pieces share (a
## shape split around a hole, `RegionBool.split_holes`) is never stroked. Same return contract as
## `resolve`; a single ring IS `resolve`, byte for byte.
##
## Per union region (an outer plus its holes), with `grow`/`_shrink` the exact Minkowski offsets:
## INSIDE = region minus shrink(w); OUTSIDE = grow(w) minus region; CENTER = grow(w/2) minus
## shrink(w/2) -- every point within w/2 of any of the region's rings, which is what `resolve`'s
## offset_polyline gives a single ring.
static func resolve_many(rings: Array[PackedVector2Array], width: float, align: int, join: int) -> Dictionary:
	var usable: Array[PackedVector2Array] = []
	for ring in rings:
		if ring.size() >= 3:
			usable.append(ring)
	if usable.size() == 1:
		return resolve(usable[0], width, align, join)
	var empty := {"outers": [] as Array[PackedVector2Array], "holes": [] as Array}
	if width <= MIN_WIDTH or usable.is_empty():
		return empty
	var jt := geometry_join(join)
	var bands: Array[Dictionary] = []
	for region in fused(usable):
		match align:
			FaceData.StrokeAlign.INSIDE:
				bands.append_array(RegionBool.difference([region], _shrink(region, width, jt)))
			FaceData.StrokeAlign.OUTSIDE:
				bands.append_array(RegionBool.difference(RegionBool.grow(region, width, jt), [region]))
			_:  # CENTER
				bands.append_array(RegionBool.difference(RegionBool.grow(region, width * 0.5, jt),
					_shrink(region, width * 0.5, jt)))
	var outers: Array[PackedVector2Array] = []
	var holes: Array = []
	for band in bands:
		outers.append(band["outer"])
		holes.append(band["holes"])
	return {"outers": outers, "holes": holes}


## `rings` as the regions their union covers -- each grown by FUSE_EPS, unioned, then shrunk back, so
## two pieces meeting along a cut that matches only to float noise still come back as ONE region.
static func fused(rings: Array[PackedVector2Array]) -> Array[Dictionary]:
	var grown: Array[Dictionary] = []
	for ring in rings:
		for piece in Geometry2D.offset_polygon(RegionBool.positive(ring), FUSE_EPS, Geometry2D.JOIN_MITER):
			if piece.size() >= 3:
				grown.append(RegionBool.make(piece))
	var out: Array[Dictionary] = []
	for region in RegionBool.union(grown):
		out.append_array(_shrink(region, FUSE_EPS, Geometry2D.JOIN_MITER))
	return out


## `region` shrunk by `d` (> 0): its outer offset inward, minus each hole offset OUTWARD. Unlike
## `RegionBool.grow` this needs a real boolean -- grown holes can overlap each other or the shrunk
## outer's rim, which a plain ring list would count twice.
static func _shrink(region: Dictionary, d: float, jt: int) -> Array[Dictionary]:
	var outs: Array[Dictionary] = []
	for piece in Geometry2D.offset_polygon(RegionBool.positive(region["outer"]), -d, jt):
		if piece.size() >= 3:
			outs.append(RegionBool.make(piece))
	if outs.is_empty():
		return outs
	var cuts: Array[Dictionary] = []
	for h: PackedVector2Array in (region["holes"] as Array):
		if h.size() < 3:
			continue
		for piece in Geometry2D.offset_polygon(RegionBool.positive(h), d, jt):
			if piece.size() >= 3:
				cuts.append(RegionBool.make(piece))
	if cuts.is_empty():
		return outs
	return RegionBool.difference(outs, cuts)


## How far past the face's own boundary this stroke reaches, in grid cells -- INSIDE 0.0, CENTER
## width*0.5, OUTSIDE width. Analytic, so it costs no Clipper call; drives
## ExportBounds._padding_cells. A JOIN_MITER spike at a very sharp corner can exceed this (Godot
## exposes no miter-limit knob) -- covered by ExportBounds.SLACK_CELLS' existing flat headroom,
## the same gap the SVG kind already lives with.
static func outward_reach(width: float, align: int) -> float:
	if width <= MIN_WIDTH:
		return 0.0
	match align:
		FaceData.StrokeAlign.INSIDE:
			return 0.0
		FaceData.StrokeAlign.OUTSIDE:
			return width
		_:
			return width * 0.5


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


## `pts` (an OPEN chain, first point != last) resolved to a real stroke band. Same return contract
## as `resolve` -- {"outers": Array[PackedVector2Array], "holes": Array}, index-parallel via
## SvgFlatten.split_outers_and_holes. `SvgFlatten._append_stroke`'s open-subpath call verbatim: one
## offset_polyline call, half-width delta, the chain's own join and cap.
##
## Three deliberate differences from `resolve`: no winding normalization (a polyline's band is
## direction-independent -- signed_area on an open chain is meaningless), `pts.size() >= 2` not
## `>= 3` (a two-point line is the common case, same guard SvgFlatten.node_geometry:112 uses for an
## open subpath), and no `align` parameter at all -- an open path has no interior, so INSIDE/OUTSIDE
## are undefined; a Line's stroke is always centred, exactly like every SVG stroke is.
static func resolve_open(pts: PackedVector2Array, width: float, join: int, cap: int) -> Dictionary:
	if width <= MIN_WIDTH or pts.size() < 2:
		return {"outers": [] as Array[PackedVector2Array], "holes": [] as Array}
	var pieces: Array[PackedVector2Array] = Geometry2D.offset_polyline(pts, width * 0.5, geometry_join(join), geometry_end(cap))
	return SvgFlatten.split_outers_and_holes(pieces)


## How far past the chain's own points this stroke reaches, in grid cells -- always width*0.5,
## regardless of cap: a ROUND cap is a half-disc of that same radius centred on the endpoint, and a
## SQUARE cap extends exactly that far along the tangent, so no cap ever reaches further than the
## band's own half-width. Drives ExportBounds._max_stroke_reach's line pass.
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
