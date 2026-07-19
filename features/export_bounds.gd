class_name ExportBounds
extends RefCounted
## Pure AssetDocument -> export region math, grid-cell space. A tile_period > 0 doc exports the
## exact [0, tile_period]^2 region — today's fixed-canvas behavior, unchanged. A freeform doc
## (tile_period == 0, the infinite-canvas default) has its region computed from the real geometry:
## every vertex, plus extra samples along each curved edge (to catch a bow past the straight vertex
## hull), padded by half the widest stroke width in the doc (so a stroke doesn't get clipped right
## at its own edge) plus a flat slack margin, rounded outward to whole cells.
##
## Shared by SvgExporter, GamePreviewRenderer (+ AtlasExportCoordinator and its two duplicate call
## sites, tools/export_game_assets.gd and ui/atlas_export_dialog.gd) and StatusBar/PreviewDefaults
## seeding, so "what region does this doc export as" has exactly one answer.

## Flat headroom beyond the stroke-half-width padding, for sketchy/dash/cap overhang.
const SLACK_CELLS := 1.0
## Deterministic minimal region for a freeform doc with zero geometry.
const EMPTY_FALLBACK_CELLS := 1
## Points sampled per curved edge, to catch bow overshoot past the straight vertex hull.
const CURVE_SAMPLE_STEPS := 16


static func compute(doc: AssetDocument) -> Rect2i:
	if doc.tile_period > 0:
		return Rect2i(0, 0, doc.tile_period, doc.tile_period)
	var has_point := false
	var bounds := Rect2()
	for vid in doc.vertices.ids():
		var p := Vector2(doc.vertices.get_pos(vid))
		if has_point:
			bounds = bounds.expand(p)
		else:
			bounds = Rect2(p, Vector2.ZERO)
			has_point = true
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if not e.is_curved():
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		for p in e.sample(pa, pb, CURVE_SAMPLE_STEPS):
			bounds = bounds.expand(p)
	if not has_point:
		return Rect2i(0, 0, EMPTY_FALLBACK_CELLS, EMPTY_FALLBACK_CELLS)
	bounds = bounds.grow(_padding_cells(doc))
	var pos := Vector2i(floori(bounds.position.x), floori(bounds.position.y))
	var far := Vector2i(ceili(bounds.position.x + bounds.size.x), ceili(bounds.position.y + bounds.size.y))
	return Rect2i(pos, Vector2i(maxi(1, far.x - pos.x), maxi(1, far.y - pos.y)))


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


static func _padding_cells(doc: AssetDocument) -> float:
	var max_width := 0
	for eid in doc.edges.ids():
		max_width = maxi(max_width, doc.edges.get_edge(eid).width)
	var px_per_cell := maxi(1, doc.px_per_cell)
	return float(max_width) / float(px_per_cell) * 0.5 + SLACK_CELLS
