class_name StrokeBoundarySampler
extends RefCounted
## Pure AssetDocument -> face-fill geometry, grid-cell space, for the game-atlas bake
## (`AtlasExportCoordinator`/`PolygonSdf`). Edges have no stroke of their own to bake anymore (see
## CLAUDE.md / .claude/docs/BORDER_SHAPES.md) -- every visible shape (an ordinary shape, a
## ribbon-shape line, or a Border face) is just a face's own fill, so this collapsed back to a thin
## wrapper over `FaceBoundarySampler`. Kept under its own name/signature (including the now-unused
## `texels_per_cell` param, which used to size `StrokeRibbon`'s cap-facet-count clamp) so
## `AtlasExportCoordinator` needed no changes. A Border face bakes automatically here -- it's an
## ordinary `FaceData` in `doc.faces`, nothing bake-specific to do for it.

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
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	var tint_target: Array[bool] = []
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden:
				continue
			_append_face(doc, f, offset, polygons, colors, paint, pattern_recipe_ids, tint_target)
	# "holes" is always empty for a grid document -- a face is a single closed loop and the model has
	# no way to express a hole (a donut is authored as two faces). The key is present anyway so both
	# kinds return the identical dictionary shape and no consumer has to test for it.
	return {"polygons": polygons, "holes": [], "colors": colors, "paint": paint, "pattern_recipe_ids": pattern_recipe_ids, "tint_target": tint_target}


static func _append_face(doc: AssetDocument, f: FaceData, offset: Vector2,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int],
		tint_target: Array[bool]) -> void:
	var poly := PackedVector2Array()
	for p in FaceBoundarySampler.face_polygon(doc, f):
		poly.append(p + offset)
	if poly.size() < 3:
		return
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
		return
	if _has_vertex_color(doc, f):
		var bc := VertexColorField.boundary_corners_and_colors(doc, f)
		var corners: PackedVector2Array = bc["corners"]
		if not offset.is_zero_approx():
			for i in corners.size():
				corners[i] += offset
		paint.append(VertexColorField.build_sampler(corners, bc["colors"]))
		return
	paint.append(Callable())


## Whether any of `f`'s own corner vertices carries an explicit paint override -- see
## VertexStore.set_color / CLAUDE.md "Vertex/edge color paint". A face with none renders/bakes
## exactly as before (paint.append(Callable()) below), byte-identical to a pre-feature file.
static func _has_vertex_color(doc: AssetDocument, f: FaceData) -> bool:
	for vid in f.loop:
		if doc.vertices.has_color(int(vid)):
			return true
	return false
