class_name StrokeBoundarySampler
extends RefCounted
## Pure AssetDocument -> combined face-fill + stroke-ribbon geometry, grid-cell space, for the
## game-atlas bake (`AtlasExportCoordinator`/`PolygonSdf`) — the counterpart to
## `FaceBoundarySampler`, extended to also bake stroke/line geometry (previously invisible in the
## shipped atlas entirely, see `.claude/docs/PREVIEW_CRISP_EDGES.md`'s "v1 scope" gaps) and real
## gradient fills (previously flattened to one swatch color) for both faces and strokes.
##
## Walks `TopologyOps.layer_shapes` per visible layer (the SAME non-quadratic "one shape = a face +
## its boundary, or one standalone chain" enumeration the Layers panel already uses) instead of
## re-deriving standalone-ness per edge across the whole document — also skips a per-shape-hidden
## shape (`FaceData.hidden` / the chain's seed `EdgeData.hidden`, see CLAUDE.md "Per-shape hide") —
## reuses `FaceBoundarySampler
## .face_polygon` for fills, `StrokeRibbon`/`DashSplitter`/`SketchStroke` (the SAME primitives
## `CanvasView._draw_ribbon_edge` already builds on-screen ribbons from) for strokes, and
## `EdgeJointGeometry`/`EdgeGradientMath` for joint-gap-fills and per-point gradient color.
##
## A face/shape gradient's exact color at an arbitrary point is evaluated ANALYTICALLY per bake
## texel (`FaceGradient.to_gradient().sample(axis_t(p))`, `EdgeGradientMath.sample_ribbon_point`) —
## no GPU triangle interpolation is involved in a bake at all, so the whole class of "generic
## triangulator bridges distant vertices" artifact `.claude/docs/GRADIENTS.md` documents at length
## for the live canvas is structurally impossible here.


## `polygons`/`colors`/`paint`/`pattern_recipe_ids` — all index-parallel, same convention
## `FaceBoundarySampler` already established (and directly reusable in its own `PolygonSdf.bake`/
## `bake_color` calls). `offset` translates every output point (grid-cell space) by a fixed amount —
## applied consistently to polygon geometry AND every captured gradient axis/centerline, so a
## caller pre-translating into an export-bounds-local frame (e.g.
## `-Vector2(ExportBounds.compute(doc).position)`) never desyncs a gradient from its own shape.
## `texels_per_cell` is the bake's own texel density (`1.0 / GamePreviewRenderer.sdf_bake_dims(...)
## ["cell_size"]`, NOT `AssetDocument.px_per_cell` — a different, SVG-export-only scale) — used only
## internally, to build ribbon geometry in a "texel-like" magnitude before `StrokeRibbon._cap_steps`'
## own facet-count clamp reads it (a raw grid-cell width like 0.5 would otherwise always clamp to
## the minimum facet count regardless of how large the stroke actually renders in the final bake).
## Every returned point is back in plain, `texels_per_cell`-independent grid-cell space.
static func build(doc: AssetDocument, offset: Vector2 = Vector2.ZERO, texels_per_cell: float = 1.0) -> Dictionary:
	var polygons: Array[PackedVector2Array] = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for shape in TopologyOps.layer_shapes(doc, layer_id):
			var edge_ids: Array[int] = shape["edge_ids"]
			if shape["kind"] == SelectionModel.Kind.FACE:
				var f := doc.faces.get_face(int(shape["seed_id"]))
				if f == null or f.hidden:
					continue
				_append_face(doc, f, offset, polygons, colors, paint, pattern_recipe_ids)
				# A face's own boundary edges never get joint-bridge treatment (a shape's corner is
				# a deliberate `join`, not a chain joint to flush away — matches
				# `_joint_cap_overrides` leaving face boundaries alone on canvas).
				for eid in edge_ids:
					_append_edge(doc, eid, offset, texels_per_cell, -1, -1, polygons, colors, paint, pattern_recipe_ids)
			else:
				var seed_edge := doc.edges.get_edge(int(shape["seed_id"]))
				if seed_edge == null or seed_edge.hidden:
					continue
				_append_standalone_chain(doc, edge_ids, offset, texels_per_cell, polygons, colors, paint, pattern_recipe_ids)
	return {"polygons": polygons, "colors": colors, "paint": paint, "pattern_recipe_ids": pattern_recipe_ids}


static func _append_face(doc: AssetDocument, f: FaceData, offset: Vector2,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int]) -> void:
	var poly := PackedVector2Array()
	for p in FaceBoundarySampler.face_polygon(doc, f):
		poly.append(p + offset)
	if poly.size() < 3:
		return
	polygons.append(poly)
	colors.append(f.fill)  # resolved-cache fallback -- unused whenever `paint`'s own entry is valid
	pattern_recipe_ids.append(f.pattern_recipe if f.gradient == null else -1)
	if f.gradient == null:
		paint.append(Callable())
		return
	var fg := f.gradient.clone()
	fg.p0 += offset
	fg.p1 += offset
	var grad := fg.to_gradient()
	paint.append(func(p: Vector2) -> Color: return grad.sample(fg.axis_t(p)))


## A standalone chain's own edges (cap-flushed to BUTT at any joint that will actually get a real
## bridge fill -- mirrors `CanvasView._joint_cap_overrides`, just building the per-edge override map
## up front from `EdgeJointGeometry.chain_joints` instead of a live per-vertex query), followed by
## the joints' own bridge-fill polygons.
static func _append_standalone_chain(doc: AssetDocument, edge_ids: Array[int], offset: Vector2, texels_per_cell: float,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int]) -> void:
	var joints := EdgeJointGeometry.chain_joints(doc, edge_ids)
	var flush_start: Dictionary[int, bool] = {}
	var flush_end: Dictionary[int, bool] = {}
	for j in joints:
		var vid: int = j["vid"]
		for jeid in [int(j["e1"]), int(j["e2"])]:
			var je := doc.edges.get_edge(jeid)
			if je == null:
				continue
			if je.a == vid:
				flush_start[jeid] = true
			elif je.b == vid:
				flush_end[jeid] = true
	for eid in edge_ids:
		var start_override := StrokeRibbon.Cap.BUTT if flush_start.has(eid) else -1
		var end_override := StrokeRibbon.Cap.BUTT if flush_end.has(eid) else -1
		_append_edge(doc, eid, offset, texels_per_cell, start_override, end_override, polygons, colors, paint, pattern_recipe_ids)
	for j in joints:
		_append_bridge(doc, j, offset, texels_per_cell, polygons, colors, paint, pattern_recipe_ids)


## `e`'s own ribbon polygon(s): one per sketch pass x per parallel line x per dash "on" run, mirroring
## `CanvasView._draw_ribbon_edge`'s identical loop shape verbatim (same primitives, same order) so a
## dashed/multi-line/sketchy edge bakes exactly the geometry it already renders on-screen.
## `start_override`/`end_override` (-1 = "use e.cap", matching `StrokeRibbon.build_strip`'s own
## sentinel) apply only to the TRUE first/last dash sub-segment — an interior dash gap's own ends
## stay `e.cap`, they're real free ends, same rule the canvas already follows.
static func _append_edge(doc: AssetDocument, eid: int, offset: Vector2, texels_per_cell: float,
		start_override: int, end_override: int,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int]) -> void:
	var e := doc.edges.get_edge(eid)
	if e == null or e.width <= 0.0:
		return
	var pa := Vector2(doc.vertices.get_pos(e.a)) + offset
	var pb := Vector2(doc.vertices.get_pos(e.b)) + offset
	var base := e.sample(pa, pb, FaceBoundarySampler.CURVE_STEPS)
	var line_count := maxi(1, e.line_count)
	for pass_pts in SketchStroke.passes(base, e.roughness, e.bowing, e.sketch_passes, eid):
		for k in line_count:
			var line_offset := (float(k) - float(line_count - 1) * 0.5) * e.line_gap
			var offset_pts := StrokeRibbon.offset(pass_pts, line_offset)
			var dash_segs := DashSplitter.split(offset_pts, e.dash_length, e.dash_gap)
			for si in dash_segs.size():
				var seg: PackedVector2Array = dash_segs[si]
				if seg.size() < 2:
					continue
				var seg_start_cap: int = start_override if (si == 0 and start_override >= 0) else e.cap
				var seg_end_cap: int = end_override if (si == dash_segs.size() - 1 and end_override >= 0) else e.cap
				if _append_ribbon_polygon(e, seg, texels_per_cell, seg_start_cap, seg_end_cap, polygons, colors, paint):
					pattern_recipe_ids.append(-1)  # strokes never carry a hand-painted-texture link


## One ribbon polygon for centerline `seg` (already offset-translated, plain grid-cell space) at
## `e`'s own width/cap/join. Builds the actual `StrokeRibbon` geometry in a `texels_per_cell`-scaled
## magnitude (see `build`'s own doc comment for why), then scales the result back down. Returns
## `false` (appends nothing) for degenerate input, same as `StrokeRibbon.build_strip` itself.
static func _append_ribbon_polygon(e: EdgeData, seg: PackedVector2Array, texels_per_cell: float,
		start_cap: int, end_cap: int,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable]) -> bool:
	var seg_scaled := PackedVector2Array()
	for p in seg:
		seg_scaled.append(p * texels_per_cell)
	# Same "at least 1 texel wide" floor CanvasView applies in screen-px terms (_resolve_edge_draw_
	# style) -- keeps a very thin stroke from vanishing at the bake's own resolution. Applied to both
	# the ribbon geometry AND the gradient's own width_px below, so the color band always matches
	# whatever width actually got rendered, not the pre-floor raw e.width.
	var width_scaled := maxf(1.0, e.width * texels_per_cell)
	var strip := StrokeRibbon.build_strip(seg_scaled, width_scaled, e.cap, e.join, start_cap, end_cap)
	var right: PackedVector2Array = strip["right"]
	if right.is_empty():
		return false
	var left: PackedVector2Array = strip["left"]
	var poly_scaled := PackedVector2Array()
	poly_scaled.append_array(right)
	poly_scaled.append_array(strip["end_cap"])
	for i in range(left.size() - 1, -1, -1):
		poly_scaled.append(left[i])
	poly_scaled.append_array(strip["start_cap"])
	var poly := PackedVector2Array()
	for p in poly_scaled:
		poly.append(p / texels_per_cell)
	polygons.append(poly)
	if e.gradient == null:
		colors.append(e.stroke)
		paint.append(Callable())
		return true
	colors.append(e.stroke)  # resolved-cache fallback -- unused whenever `paint`'s own entry is valid
	var eg := e.gradient
	var centerline := seg
	var width_px := width_scaled / texels_per_cell
	var st: Vector2 = strip["start_tangent"]
	var et: Vector2 = strip["end_tangent"]
	var sc := start_cap
	var ec := end_cap
	paint.append(func(p: Vector2) -> Color: return EdgeGradientMath.sample_ribbon_point(p, eg, centerline, width_px, st, et, sc, ec))
	return true


## Both sides' gap-fill polygons for one chain joint -- see `EdgeJointGeometry`'s own class doc
## comment for why BOTH the convex and concave side need this (not just convex) and why it's
## unrelated to the abandoned gradient-blend feature. Paint is a single flat color blending each
## edge's own resolved stroke color -- a deliberately simpler treatment than a real per-point
## gradient across this small patch (see `.claude/docs/GRADIENTS.md`'s "Edge stroke gradients"
## concave-overlap history: four real attempts at a genuinely smooth blend here were each reverted
## after failing on a real asset; this only needs to close the silhouette gap, not solve that
## abandoned problem).
static func _append_bridge(doc: AssetDocument, joint: Dictionary, offset: Vector2, texels_per_cell: float,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int]) -> void:
	var e1 := doc.edges.get_edge(int(joint["e1"]))
	var e2 := doc.edges.get_edge(int(joint["e2"]))
	if e1 == null or e2 == null:
		return
	var vid := int(joint["vid"])
	var blended := e1.stroke.lerp(e2.stroke, 0.5)
	_append_bridge_side(EdgeJointGeometry.join_bridge_polygon(doc, e1, e2, vid, texels_per_cell),
		offset, texels_per_cell, blended, polygons, colors, paint, pattern_recipe_ids)
	_append_bridge_side(EdgeJointGeometry.concave_join_bridge_polygon(doc, e1, e2, vid, texels_per_cell),
		offset, texels_per_cell, blended, polygons, colors, paint, pattern_recipe_ids)


static func _append_bridge_side(poly_scaled: PackedVector2Array, offset: Vector2, texels_per_cell: float, blended: Color,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int]) -> void:
	if poly_scaled.size() < 3:
		return
	var poly := PackedVector2Array()
	for p in poly_scaled:
		poly.append(p / texels_per_cell + offset)
	polygons.append(poly)
	colors.append(blended)
	paint.append(Callable())
	pattern_recipe_ids.append(-1)
