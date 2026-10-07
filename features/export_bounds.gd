class_name ExportBounds
extends RefCounted
## Pure AssetDocument -> export region math, grid-cell space. A tile_period > 0 doc exports the
## exact [0, tile_period]^2 region — today's fixed-canvas behavior, unchanged. A freeform doc
## (tile_period == 0, the infinite-canvas default) has its region computed from the real geometry:
## every vertex EXCEPT one owned exclusively by edge(s) on a hidden layer/sub-layer, or exclusively
## by edge(s) belonging to a per-shape-hidden shape (see `_visible_edge_ids` -- 2026-08-16/17, mirrors
## what `AtlasBoundarySampler` actually draws; a vertex with no owning edge at all
## always counts regardless, since it has nothing to check), plus extra samples
## along each curved edge (to catch a bow past the straight vertex hull), padded by a flat slack
## margin PLUS the document's widest outline reach (a Border's own outward-offset vertices already
## extend the bounds on their own, no extra padding needed for it -- but a real Outline,
## .claude/docs/SHAPE_OUTLINES.md, is a property resolved past its face's own vertices at bake time, so
## an OUTSIDE/CENTER outline needs this explicit padding or it gets clipped) -- and the exact points a
## MITER corner or a Line's SQUARE cap reaches past that uniform pad (`_outline_tips`), rounded outward
## to whole cells. A Line (.claude/docs/LINES.md) has no face at all -- its chain vertices/edges are
## hulled the same way a face's boundary is, and its own outline reach feeds the same padding pass.
##
## Shared by AtlasExportCoordinator (its own two duplicate call sites) and StatusBar, so
## "what region does this doc export as" has exactly one answer.

## Flat headroom beyond the outline-half-width padding, for sketchy/dash/cap overhang.
const SLACK_CELLS := 1.0
## Deterministic minimal region for a freeform doc with zero geometry.
const EMPTY_FALLBACK_CELLS := 1
## Points sampled per curved edge, to catch bow overshoot past the straight vertex hull.
const CURVE_SAMPLE_STEPS := 16
## How far (cells) past a whole cell a region edge may sit and still round onto it: float32 noise,
## not art. A Rect2 is float32, and maga56_grid's padded extent (0.0814 .. 86.0) came back with an
## end of 86.00000x, which rounded up to an 87-cell frame. The very same extent reached through
## different vertices -- after Subtract Z, which moved no extent -- ended at exactly 86.0: a one-cell
## frame flip, so the sprite was sized and placed differently for nothing (2026-09-27).
## `PolygonSdf.seam_masks`' own 1e-4 quantum.
const ROUND_EPS := 1e-4


static func compute(doc: AssetDocument) -> Rect2i:
	if doc.tile_period > 0:
		return Rect2i(0, 0, doc.tile_period, doc.tile_period)
	# An SVG-model document has no vertices/edges to hull; its bounds come from the same flattened
	# geometry the bake itself uses (outline outlines included, since a wide outline reaches past its
	# own path). See .claude/docs/SVG_ASSETS.md. Together with AtlasBoundarySampler.build, this is
	# one of only two places the export pipeline asks the model for geometry.
	if doc.is_svg():
		var svg_bounds := SvgFlatten.bounds(doc.svg)
		if svg_bounds.size == Vector2.ZERO and svg_bounds.position == Vector2.ZERO:
			return Rect2i(0, 0, EMPTY_FALLBACK_CELLS, EMPTY_FALLBACK_CELLS)
		return _rounded_out(svg_bounds.grow(SLACK_CELLS))
	var visible_edges := _visible_edge_ids(doc)
	# A vertex owned by at least one edge, but ONLY edge(s) on a hidden layer, is excluded (the actual
	# fix); a vertex with NO owning edge at all (a bare vertex, or one only referenced by a face loop
	# that has no boundary EdgeData of its own -- both real, if unusual, constructions) has no layer to
	# check in the first place, so it's never excluded -- it always counts. This is what a "hidden
	# layer" even means here: a vertex that isn't owned by anything can't be ON a hidden layer.
	var has_any_edge: Dictionary[int, bool] = {}
	var has_visible_edge: Dictionary[int, bool] = {}
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		has_any_edge[e.a] = true
		has_any_edge[e.b] = true
		if visible_edges.has(eid):
			has_visible_edge[e.a] = true
			has_visible_edge[e.b] = true

	var has_point := false
	var bounds := Rect2()
	for vid in doc.vertices.ids():
		if has_any_edge.has(vid) and not has_visible_edge.has(vid):
			continue
		var p := Vector2(doc.vertices.get_pos(vid))
		if has_point:
			bounds = bounds.expand(p)
		else:
			bounds = Rect2(p, Vector2.ZERO)
			has_point = true
	for eid in visible_edges:
		var e := doc.edges.get_edge(eid)
		if not e.is_curved():
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		for p in e.sample(pa, pb, CURVE_SAMPLE_STEPS):
			bounds = bounds.expand(p)
	if not has_point:
		return Rect2i(0, 0, EMPTY_FALLBACK_CELLS, EMPTY_FALLBACK_CELLS)
	var framed := bounds.grow(_padding_cells(doc, visible_edges))
	# A MITER corner sharper than a right angle, or a Line's SQUARE cap, reaches past the uniform
	# outline pad -- merged in exactly, with only the flat slack around it (the pad is already in it).
	var tips := _outline_tips(doc)
	if not tips.is_empty():
		var reach := Rect2(tips[0], Vector2.ZERO)
		for p in tips:
			reach = reach.expand(p)
		framed = framed.merge(reach.grow(SLACK_CELLS))
	return _rounded_out(framed)


## A padded world-space region snapped outward to whole cells, never smaller than 1x1 -- shared by
## the grid and SVG branches so both kinds round their export region the same way. An edge within
## ROUND_EPS past a whole cell rounds onto it.
static func _rounded_out(bounds: Rect2) -> Rect2i:
	var pos := Vector2i(floori(bounds.position.x + ROUND_EPS), floori(bounds.position.y + ROUND_EPS))
	var far := Vector2i(ceili(bounds.end.x - ROUND_EPS), ceili(bounds.end.y - ROUND_EPS))
	return Rect2i(pos, Vector2i(maxi(1, far.x - pos.x), maxi(1, far.y - pos.y)))


## Every edge id reachable from a currently-effectively-visible, non-hidden face OR Line
## (`LayerStore.is_visible`, cascades through sub-layers via `parent_id`; plus a per-shape
## `FaceData.hidden`/`LineData.hidden` skip, mirroring AtlasBoundarySampler.build's own walk
## exactly) -- so this answers the identical question "does this edge actually get drawn into the
## baked atlas" that the bake code path already answers, keeping the
## export REGION consistent with what export actually draws (2026-08-17: per-shape hidden now also
## excluded from bake/export, not just the canvas -- see CLAUDE.md "Per-shape hide"). Walks
## `doc.faces.ids_in_layer` directly rather than `TopologyOps.layer_shapes` -- that function
## deliberately excludes a compound's parts (they are not their own top-level Layers-panel row), but a part is
## still real, visible export geometry and must still extend the bounds like any other face. A Line's chain edges bound no face at all, so without
## the second loop below they would never enter this set regardless of the Line's own visibility --
## the exact "an edge bounding no face has no visibility of its own to fall back on but its owner's"
## trap the `edge_visible` standing decision records, one store over. See .claude/docs/LINES.md.
static func _visible_edge_ids(doc: AssetDocument) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden:
				continue
			for eid in TopologyOps.boundary_edge_ids(doc, fid):
				out[eid] = true
		for lid in doc.lines.ids_in_layer(layer_id):
			var l := doc.lines.get_line(lid)
			if l == null or l.hidden:
				continue
			for eid in TopologyOps.line_edge_ids(doc, lid):
				out[eid] = true
	return out


## Shifts `polygons` (e.g. FaceBoundarySampler.polygons(doc)) by `offset` — lets PolygonSdf.bake/
## bake_color (which always sample from world (0,0)) be fed geometry pre-translated to a computed
## bounds' origin, instead of threading a new offset parameter through them.
static func translate(polygons: Array[PackedVector2Array], offset: Vector2) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for poly in polygons:
		var shifted := PackedVector2Array()
		shifted.resize(poly.size())
		for i in poly.size():
			shifted[i] = poly[i] + offset
		out.append(shifted)
	return out


## Every point a visible outline reaches past its uniform pad (`FaceOutline.corner_tips`): the MITER
## spikes of each outlined face and Line, and a Line's SQUARE cap corners. Only outlines that can have
## any are sampled.
static func _outline_tips(doc: AssetDocument) -> PackedVector2Array:
	var out := PackedVector2Array()
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden or not f.has_outline() or f.outline_join != FaceData.OutlineJoin.MITER \
					or f.outline_align == FaceData.OutlineAlign.INSIDE:
				continue
			var delta := f.outline_width if f.outline_align == FaceData.OutlineAlign.OUTSIDE else f.outline_width * 0.5
			out.append_array(FaceOutline.corner_tips(FaceBoundarySampler.face_polygon(doc, f), delta, true, f.outline_join))
		for lid in doc.lines.ids_in_layer(layer_id):
			var l := doc.lines.get_line(lid)
			if l == null or l.hidden or not l.has_outline():
				continue
			if l.outline_join != FaceData.OutlineJoin.MITER and l.outline_cap != LineData.LineCap.SQUARE:
				continue
			out.append_array(FaceOutline.corner_tips(FaceBoundarySampler.line_polyline(doc, l),
				l.outline_width * 0.5, false, l.outline_join, l.outline_cap))
	return out


static func _padding_cells(doc: AssetDocument, _visible_edges: Dictionary[int, bool]) -> float:
	return SLACK_CELLS + _max_outline_reach(doc)


## The widest FaceOutline.outward_reach across every visible, non-hidden face -- one linear pass,
## no Clipper call (outward_reach is analytic). A whole-document max over-pads a doc with one
## wide-outlined face in a far corner; harmless, the same trade SLACK_CELLS already makes.
static func _max_outline_reach(doc: AssetDocument) -> float:
	var reach := 0.0
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden or not f.has_outline():
				continue
			reach = maxf(reach, FaceOutline.outward_reach(f.outline_width, f.outline_align))
	# A Line (.claude/docs/LINES.md) has no `layer` cascade to hide it behind -- ids_in_layer already
	# gives its own visible-layer + non-hidden gate, mirroring the face loop above exactly.
	for line_layer_id in doc.layers.order():
		if not doc.layers.is_visible(line_layer_id):
			continue
		for lid in doc.lines.ids_in_layer(line_layer_id):
			var l := doc.lines.get_line(lid)
			if l == null or l.hidden or not l.has_outline():
				continue
			reach = maxf(reach, FaceOutline.outward_reach_open(l.outline_width))
	return reach
