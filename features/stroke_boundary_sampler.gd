class_name StrokeBoundarySampler
extends RefCounted
## Pure AssetDocument -> face-fill geometry, grid-cell space, for the game-atlas bake
## (`AtlasExportCoordinator`/`PolygonSdf`). Edges have no stroke of their own to bake anymore (see
## CLAUDE.md / .claude/docs/BORDER_SHAPES.md) -- every visible shape (an ordinary shape, a
## ribbon-shape line, or a Border face) is just a face's own fill, so this collapsed back to a thin
## wrapper over `FaceBoundarySampler`. Kept under its own name/signature (including the now-unused
## `texels_per_cell` param, which used to size `StrokeRibbon`'s cap-facet-count clamp) so
## `AtlasExportCoordinator` needed no changes. A Border face bakes automatically here -- it's an
## ordinary `FaceData` in `doc.faces`, nothing bake-specific to do for it. A Hole face (`hole_of`,
## see .claude/docs/HOLES.md) is the one exception: it does NOT bake as a polygon of its own -- it's
## pulled out and returned as its parent's own `holes` entry instead, same as SvgFlatten already does
## for an SVG document's holes. A Line (`doc.lines`, .claude/docs/LINES.md) is the one geometry kind
## here with no fill entry of its own at all -- it bakes ONLY its own stroke band, appended after
## every face's entries so it paints over its layer, same as CanvasView's own draw order.

## `polygons`/`colors`/`paint`/`pattern_recipe_ids`/`tint_target` — all index-parallel, same
## convention `FaceBoundarySampler` itself established. `offset` translates every output point
## (grid-cell space) by a fixed amount — applied consistently to polygon geometry AND every
## captured gradient axis, so a caller pre-translating into an export-bounds-local frame (e.g.
## `-Vector2(ExportBounds.compute(doc).position)`) never desyncs a gradient from its own shape.
static func build(doc: AssetDocument, offset: Vector2 = Vector2.ZERO, _texels_per_cell: float = 1.0) -> Dictionary:
	# An SVG-model document (see .claude/docs/SVG_ASSETS.md) has no faces at all -- its geometry
	# lives in doc.svg. SvgFlatten returns this exact dictionary shape, which is the whole reason
	# AtlasExportCoordinator and everything downstream of it needs no per-kind branch: this function
	# and ExportBounds.compute are the only two places the pipeline ever asks the model for geometry.
	# `_texels_per_cell` is finally load-bearing again here -- it drives curve flatness, so a curve
	# is sampled to the resolution it is actually being baked at.
	if doc.is_svg():
		return SvgFlatten.build(doc.svg, offset, maxf(_texels_per_cell, 1.0))
	var polygons: Array[PackedVector2Array] = []
	var holes: Array = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	var tint_target: Array[bool] = []
	var any_holes := false
	# A cutting Hole face (TopologyOps.cutting_holes_by_parent -- hole_of-linked AND still fully
	# transparent) bakes as a real cutout on its PARENT's own `holes` entry below, never as a polygon
	# of its own -- skipped here unconditionally. Before this, a Hole baked as ordinary solid SDF
	# coverage (only the color pass read its alpha at all, via PolygonSdf.nearest_polygon_index's
	# topmost-containing-wins rule) so the exported silhouette was never actually cut. See
	# .claude/docs/HOLES.md.
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var skip_ids: Dictionary = {}
	for parent_fid in cutting:
		for hid in (cutting[parent_fid] as Array):
			skip_ids[int(hid)] = true
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden:
				continue
			if skip_ids.has(fid):
				# A cutting Hole bakes no fill polygon of its own (see above), but it can still carry
				# its own stroke around its rim -- bakes like any other face's stroke.
				if f.has_stroke() and _append_stroke(doc, f, offset, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
					any_holes = true
				continue
			if not _append_face(doc, f, offset, polygons, colors, paint, pattern_recipe_ids, tint_target):
				continue
			var hole_polys := _hole_polygons(doc, cutting.get(fid, []), offset)
			if not hole_polys.is_empty():
				any_holes = true
			holes.append(hole_polys)
			if f.has_stroke() and _append_stroke(doc, f, offset, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
				any_holes = true
	# Lines are a separate store (.claude/docs/LINES.md) with no fill polygon of their own -- each
	# visible, unhidden, stroked Line appends its own band, AFTER every face's own entries above, so
	# PolygonSdf.nearest_polygon_index's topmost-containing-wins rule paints a Line over its layer's
	# own faces -- the bake half of the same ruling CanvasView's draw order follows.
	for lid in doc.lines.ids():
		var l := doc.lines.get_line(lid)
		if l == null or l.hidden or not l.has_stroke():
			continue
		if not doc.layers.is_visible(l.layer):
			continue
		if _append_line(doc, l, offset, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
			any_holes = true
	# `holes` collapses back to a flat [] when nothing in the document actually has one, so a
	# hole-free grid document's returned dictionary stays byte-identical to before this feature --
	# same reason the key exists at all: both kinds return the identical dictionary shape so no
	# consumer has to test for which model produced it.
	return {"polygons": polygons, "holes": (holes if any_holes else []), "colors": colors, "paint": paint, "pattern_recipe_ids": pattern_recipe_ids, "tint_target": tint_target}


## Every cutting Hole's own boundary, `hole_ids` from `cutting_holes_by_parent`, translated by the
## same `offset` as the outer polygon it cuts -- the grid-doc counterpart of what SvgFlatten builds
## per node. A degenerate ring (<3 points) is dropped, same guard `_append_face` applies to the outer.
static func _hole_polygons(doc: AssetDocument, hole_ids: Array, offset: Vector2) -> Array:
	var out: Array = []
	for hid in hole_ids:
		var hf := doc.faces.get_face(int(hid))
		if hf == null:
			continue
		var poly := PackedVector2Array()
		for p in FaceBoundarySampler.face_polygon(doc, hf):
			poly.append(p + offset)
		if poly.size() < 3:
			continue
		out.append(poly)
	return out


## Returns true when `f` was actually appended (false, and nothing appended, only on a degenerate
## <3-point polygon) -- callers use this to keep a second index-parallel array (this file's own
## `holes`) in sync without re-deriving which faces got skipped.
static func _append_face(doc: AssetDocument, f: FaceData, offset: Vector2,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int],
		tint_target: Array[bool]) -> bool:
	var poly := PackedVector2Array()
	for p in FaceBoundarySampler.face_polygon(doc, f):
		poly.append(p + offset)
	if poly.size() < 3:
		return false
	polygons.append(poly)
	colors.append(f.fill)  # resolved-cache fallback -- unused whenever `paint`'s own entry is valid
	# Independent of `paint`/gradient now (2026-08-18, texture became an overlay, not a third
	# alternative -- see CLAUDE.md "Hand-painted texture fill"): a face can have both set at once,
	# which PolygonSdf.bake_color's own first branch (paint valid AND pattern present) composites.
	pattern_recipe_ids.append(f.pattern_recipe)
	# A color-variant tint (AtlasExportCoordinator) only ever overrides `colors[idx]` -- the flat-
	# fill fallback -- so it's only honored when nothing else (gradient, per-vertex color override,
	# hand-painted pattern) already bypasses that fallback in PolygonSdf.bake_color. Silently
	# downgrades otherwise, matching this file's/this codebase's established graceful-degrade
	# convention (see .claude/docs/CREATURE_COLOR_VARIANTS.md).
	tint_target.append(f.tint_target and f.gradient == null and f.pattern_recipe == -1 and not _has_vertex_color(doc, f))
	if f.gradient != null:
		var fg := f.gradient.clone()
		fg.p0 += offset
		fg.p1 += offset
		var grad := fg.to_gradient()
		paint.append(func(p: Vector2) -> Color: return grad.sample(fg.axis_t(p, poly)))
		return true
	if _has_vertex_color(doc, f):
		var bc := VertexColorField.boundary_corners_and_colors(doc, f)
		var corners: PackedVector2Array = bc["corners"]
		if not offset.is_zero_approx():
			for i in corners.size():
				corners[i] += offset
		paint.append(VertexColorField.build_sampler(corners, bc["colors"]))
		return true
	paint.append(Callable())
	return true


## Whether any of `f`'s own corner vertices carries an explicit paint override -- see
## VertexStore.set_color / CLAUDE.md "Vertex/edge color paint". A face with none renders/bakes
## exactly as before (paint.append(Callable()) below), byte-identical to a pre-feature file.
static func _has_vertex_color(doc: AssetDocument, f: FaceData) -> bool:
	for vid in f.loop:
		if doc.vertices.has_color(int(vid)):
			return true
	return false


## `f`'s own painted stroke, appended right after its own fill entry (or, for a cutting Hole that
## bakes no fill polygon of its own, as its only entry) -- so PolygonSdf.nearest_polygon_index's
## topmost-containing-wins rule paints it OVER the fill, the same fill-then-stroke order
## SvgFlatten.node_geometry already relies on for the SVG kind. Geometry comes from
## FaceStroke.resolve, the SAME function CanvasView draws through, so bake and preview can never
## disagree about a band. Returns true when any band carried a hole ring -- the caller's OWN
## `any_holes` flag must be set from this too, or `build`'s return line collapses every band's
## hole away and every stroked shape bakes as a solid disc of stroke colour (see .claude/docs/
## STROKES.md). A CENTER/INSIDE band's hole is a real annulus cutout; an OUTSIDE band's hole is
## the face's own boundary, sorted in by FaceStroke.resolve/split_outers_and_holes automatically --
## both need PolygonSdf's `holes` argument the same way.
static func _append_stroke(doc: AssetDocument, f: FaceData, offset: Vector2,
		polygons: Array[PackedVector2Array], holes: Array, colors: Array[Color], paint: Array[Callable],
		pattern_recipe_ids: Array[int], tint_target: Array[bool]) -> bool:
	var ring := PackedVector2Array()
	for p in FaceBoundarySampler.face_polygon(doc, f):
		ring.append(p + offset)
	var res := FaceStroke.resolve(ring, f.stroke_width, f.stroke_align, f.stroke_join)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var had_holes := false
	for i in outers.size():
		var poly: PackedVector2Array = outers[i]
		if poly.size() < 3:
			continue
		polygons.append(poly)
		holes.append(hole_lists[i])
		colors.append(f.stroke_color)
		paint.append(Callable())  # flat only -- no gradient/vertex-colour stroke in v1
		pattern_recipe_ids.append(-1)  # a stroke is never textured
		tint_target.append(false)  # exactly SvgFlatten._append_stroke's own stroke entries
		if not (hole_lists[i] as Array).is_empty():
			had_holes = true
	return had_holes


## `l`'s own painted stroke -- `_append_stroke`'s open-chain twin. A Line has no fill entry of its
## own to append after, so this is its ONLY bake entry. Geometry comes from FaceStroke.resolve_open,
## the SAME function CanvasView draws a Line through, so bake and preview can never disagree about a
## band. Returns true when any band carried a hole ring (a self-crossing chain can legitimately
## produce one) -- the caller's own `any_holes` flag must be set from this too, or `build`'s return
## line collapses every band's hole away, same trap `_append_stroke` documents.
static func _append_line(doc: AssetDocument, l: LineData, offset: Vector2,
		polygons: Array[PackedVector2Array], holes: Array, colors: Array[Color], paint: Array[Callable],
		pattern_recipe_ids: Array[int], tint_target: Array[bool]) -> bool:
	var pts := PackedVector2Array()
	for p in FaceBoundarySampler.line_polyline(doc, l):
		pts.append(p + offset)
	var res := FaceStroke.resolve_open(pts, l.stroke_width, l.stroke_join, l.stroke_cap)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var had_holes := false
	for i in outers.size():
		var poly: PackedVector2Array = outers[i]
		if poly.size() < 3:
			continue
		polygons.append(poly)
		holes.append(hole_lists[i])
		colors.append(l.stroke_color)
		paint.append(Callable())  # flat only -- no gradient/vertex-colour stroke in v1
		pattern_recipe_ids.append(-1)  # a Line is never textured
		tint_target.append(false)
		if not (hole_lists[i] as Array).is_empty():
			had_holes = true
	return had_holes
