class_name StrokeBoundarySampler
extends RefCounted
## Pure AssetDocument -> face-fill geometry, grid-cell space, for the game-atlas bake
## (`AtlasExportCoordinator`/`PolygonSdf`). Edges have no stroke of their own to bake anymore (see
## CLAUDE.md / .claude/docs/BORDER_SHAPES.md) -- every visible shape (an ordinary shape, a
## ribbon-shape line, or a Border face) is just a face's own fill, so this collapsed back to a thin
## wrapper over `FaceBoundarySampler`. Kept under its own name/signature (including the now-unused
## `texels_per_cell` param, which used to size `StrokeRibbon`'s cap-facet-count clamp) so
## `AtlasExportCoordinator`/`tools/export_game_assets.gd` needed no changes. A Border face bakes
## automatically here -- it's an ordinary `FaceData` in `doc.faces`, nothing bake-specific to do for
## it.

## `polygons`/`colors`/`paint`/`pattern_recipe_ids` — all index-parallel, same convention
## `FaceBoundarySampler` itself established. `offset` translates every output point (grid-cell
## space) by a fixed amount — applied consistently to polygon geometry AND every captured gradient
## axis, so a caller pre-translating into an export-bounds-local frame (e.g.
## `-Vector2(ExportBounds.compute(doc).position)`) never desyncs a gradient from its own shape.
static func build(doc: AssetDocument, offset: Vector2 = Vector2.ZERO, _texels_per_cell: float = 1.0) -> Dictionary:
	var polygons: Array[PackedVector2Array] = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden:
				continue
			_append_face(doc, f, offset, polygons, colors, paint, pattern_recipe_ids)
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
	# Independent of `paint`/gradient now (2026-08-18, texture became an overlay, not a third
	# alternative -- see CLAUDE.md "Hand-painted texture fill"): a face can have both set at once,
	# which PolygonSdf.bake_color's own first branch (paint valid AND pattern present) composites.
	pattern_recipe_ids.append(f.pattern_recipe)
	if f.gradient != null:
		var fg := f.gradient.clone()
		fg.p0 += offset
		fg.p1 += offset
		var grad := fg.to_gradient()
		paint.append(func(p: Vector2) -> Color: return grad.sample(fg.axis_t(p)))
		return
	if _has_vertex_color(doc, f):
		var corners := PackedVector2Array()
		var vcolors := PackedColorArray()
		for vid in f.loop:
			corners.append(doc.vertices.get_pos(int(vid)) + offset)
			vcolors.append(doc.vertices.get_color(int(vid)) if doc.vertices.has_color(int(vid)) else f.fill)
		paint.append(VertexColorField.build_sampler(corners, vcolors))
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
