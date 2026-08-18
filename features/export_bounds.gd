class_name ExportBounds
extends RefCounted
## Pure AssetDocument -> export region math, grid-cell space. A tile_period > 0 doc exports the
## exact [0, tile_period]^2 region — today's fixed-canvas behavior, unchanged. A freeform doc
## (tile_period == 0, the infinite-canvas default) has its region computed from the real geometry:
## every vertex EXCEPT one owned exclusively by edge(s) on a hidden layer/sub-layer, or exclusively
## by edge(s) belonging to a per-shape-hidden shape (see `_visible_edge_ids` -- 2026-08-16/17, mirrors
## what `StrokeBoundarySampler`/`SvgExporter` actually draw; a vertex with no owning edge at all
## always counts regardless, since it has nothing to check), plus extra samples
## along each curved edge (to catch a bow past the straight vertex hull), padded by a flat slack
## margin (edges have no stroke width of their own anymore, see CLAUDE.md / .claude/docs/
## BORDER_SHAPES.md -- a Border's own outward-offset vertices already extend the bounds on their
## own, no extra padding needed for it), rounded outward to whole cells.
##
## Shared by SvgExporter, AtlasExportCoordinator (+ its two duplicate call sites,
## tools/export_game_assets.gd) and StatusBar, so "what region does this doc export as" has exactly
## one answer.

## Flat headroom beyond the stroke-half-width padding, for sketchy/dash/cap overhang.
const SLACK_CELLS := 1.0
## Deterministic minimal region for a freeform doc with zero geometry.
const EMPTY_FALLBACK_CELLS := 1
## Points sampled per curved edge, to catch bow overshoot past the straight vertex hull.
const CURVE_SAMPLE_STEPS := 16


static func compute(doc: AssetDocument) -> Rect2i:
	if doc.tile_period > 0:
		return Rect2i(0, 0, doc.tile_period, doc.tile_period)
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
	bounds = bounds.grow(_padding_cells(doc, visible_edges))
	var pos := Vector2i(floori(bounds.position.x), floori(bounds.position.y))
	var far := Vector2i(ceili(bounds.position.x + bounds.size.x), ceili(bounds.position.y + bounds.size.y))
	return Rect2i(pos, Vector2i(maxi(1, far.x - pos.x), maxi(1, far.y - pos.y)))


## Every edge id reachable from a currently-effectively-visible, non-hidden face
## (`LayerStore.is_visible`, cascades through sub-layers via `parent_id`; plus a per-shape
## `FaceData.hidden` skip, mirroring StrokeBoundarySampler.build's own walk exactly) -- so this
## answers the identical question "does this edge actually get drawn into the baked atlas / exported
## SVG" that the bake/SvgExporter code paths already answer, keeping the export REGION consistent
## with what export actually draws (2026-08-17: per-shape hidden now also excluded from bake/export,
## not just the canvas -- see CLAUDE.md "Per-shape hide"). Walks `doc.faces.ids_in_layer` directly
## rather than `TopologyOps.layer_shapes` -- that function deliberately excludes a Border face (it
## isn't its own top-level Layers-panel row), but a Border is still real, visible export geometry
## and must still extend the bounds like any other face (see CLAUDE.md / .claude/docs/BORDER_SHAPES.md).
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


static func _padding_cells(_doc: AssetDocument, _visible_edges: Dictionary[int, bool]) -> float:
	return SLACK_CELLS
