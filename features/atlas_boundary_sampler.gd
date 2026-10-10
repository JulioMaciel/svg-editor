class_name AtlasBoundarySampler
extends RefCounted
## Pure AssetDocument -> face-fill geometry, grid-cell space, for the game-atlas bake
## (`AtlasExportCoordinator`/`PolygonSdf`). Edges have no outline of their own to bake anymore (see
## CLAUDE.md) -- every visible shape (an ordinary shape or a
## ribbon-shape line) is just a face's own fill, so this collapsed back to a thin
## wrapper over `FaceBoundarySampler`. Kept under its own name/signature (including the now-unused
## `texels_per_cell` param, which used to size `StrokeRibbon`'s cap-facet-count clamp) so
## `AtlasExportCoordinator` needed no changes. An outline shape (a Layer Outline) bakes automatically here -- it's an
## ordinary `FaceData` in `doc.faces`, nothing bake-specific to do for it. A face's `holes` entry is
## its hole rings (`FaceData.holes`, .claude/docs/HOLES.md), sampled like its outer; an outline or Line
## band carries one too, the same annulus shape SvgFlatten returns for an SVG node. A Line (`doc.lines`, .claude/docs/LINES.md) is the one geometry kind
## here with no fill entry of its own at all -- it bakes ONLY its own outline band, appended after
## its own layer's faces and before the next layer's, same as CanvasView's own draw order.

## `polygons`/`colors`/`paint`/`pattern_recipe_ids`/`tint_target`/`opacity` — all index-parallel,
## same convention `FaceBoundarySampler` itself established. `offset` translates every output point
## (grid-cell space) by a fixed amount — applied consistently to polygon geometry AND every
## captured gradient axis, so a caller pre-translating into an export-bounds-local frame (e.g.
## `-Vector2(ExportBounds.compute(doc).position)`) never desyncs a gradient from its own shape.
##
## `texels_per_cell` is the density the result will be baked at. It drives curve flatness (within
## `Bezier.FLATNESS_PX` texels of the true curve, the canvas's own rule) for both kinds; 0 keeps
## `FaceBoundarySampler.CURVE_STEPS` for a grid document, the frozen count a caller with no bake
## density in mind gets. Two faces sharing an edge still sample it identically, since the step count
## comes from the edge alone -- which is what `PolygonSdf.seam_masks` needs of a seam.
##
## `opacity` is each entry's layer opacity (`LayerData.opacity`, the face's OWN layer, exactly what
## `CanvasView._layer_draw_opacity` multiplies a face by), applied by `PolygonSdf.bake_color` on top
## of whatever colour the entry resolves to -- flat, gradient, vertex colour or pattern alike. An SVG
## document folds its opacity into its colours instead (`SvgFlatten`), so its `opacity` is empty,
## which every consumer reads as 1.
static func build(doc: AssetDocument, offset: Vector2 = Vector2.ZERO, texels_per_cell: float = 0.0) -> Dictionary:
	# An SVG-model document (see .claude/docs/SVG_ASSETS.md) has no faces at all -- its geometry
	# lives in doc.svg. SvgFlatten returns this exact dictionary shape, which is the whole reason
	# AtlasExportCoordinator and everything downstream of it needs no per-kind branch: this function
	# and ExportBounds.compute are the only two places the pipeline ever asks the model for geometry.
	if doc.is_svg():
		return SvgFlatten.build(doc.svg, offset, maxf(texels_per_cell, 1.0))
	var flatness := Bezier.FLATNESS_PX / texels_per_cell if texels_per_cell > 0.0 else 0.0
	var polygons: Array[PackedVector2Array] = []
	var holes: Array = []
	var colors: Array[Color] = []
	var paint: Array[Callable] = []
	var pattern_recipe_ids: Array[int] = []
	var tint_target: Array[bool] = []
	var opacity := PackedFloat32Array()
	var any_holes := false
	# A compound's pieces sharing one outline are outlined as ONE shape (CompoundOutline) -- an outline per
	# piece would trace the cut lines a split-around-a-hole shape has between its pieces.
	var outline_plan := CompoundOutline.plan(doc)
	var anchor_of: Dictionary = outline_plan["anchor_of"]
	var members: Dictionary = outline_plan["members"]
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		var layer_opacity := doc.layers.get_opacity(layer_id)
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f == null or f.hidden:
				continue
			if not _see_through(doc, f):
				if not _append_face(doc, f, offset, flatness, polygons, colors, paint, pattern_recipe_ids, tint_target):
					continue
				holes.append(_hole_polygons(doc, f, offset, flatness))
				any_holes = any_holes or f.has_holes()
				opacity.append(layer_opacity)
			if not f.has_outline():
				continue
			var anchor: int = anchor_of.get(fid, -1)
			if anchor != -1 and anchor != fid:
				continue  # folded into its compound's one outline, baked after the group's frontmost member
			var group: Array = members.get(fid, [fid])
			if _append_outline(doc, f, group, offset, flatness, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
				any_holes = true
			_pad_opacity(opacity, polygons.size(), layer_opacity)
		# Lines are a separate store (.claude/docs/LINES.md) with no fill polygon of their own -- each
		# visible, unhidden, outlined Line of THIS layer appends its own band after every face of the
		# layer and before the next layer's, so the topmost-containing-wins colour rule paints it over
		# its own layer and under the layers above: CanvasView's own per-layer draw order. (Walking
		# `doc.lines.ids()` after every layer baked a bottom layer's Line over the top layer's faces.)
		for lid in doc.lines.ids_in_layer(layer_id):
			var l := doc.lines.get_line(lid)
			if l == null or l.hidden or not l.has_outline():
				continue
			if _append_line(doc, l, offset, flatness, polygons, holes, colors, paint, pattern_recipe_ids, tint_target):
				any_holes = true
			_pad_opacity(opacity, polygons.size(), layer_opacity)
	# `holes` collapses back to a flat [] when nothing in the document actually has one, so a
	# hole-free grid document's returned dictionary stays byte-identical to before this feature --
	# same reason the key exists at all: both kinds return the identical dictionary shape so no
	# consumer has to test for which model produced it.
	return {"polygons": polygons, "holes": (holes if any_holes else []), "colors": colors, "paint": paint,
		"pattern_recipe_ids": pattern_recipe_ids, "tint_target": tint_target, "opacity": opacity}


## True when `f`'s fill paints nothing at all -- a flat fill of alpha 0 with no gradient, pattern,
## vertex colour or tint to bring colour back: an outline-only ring (Close Path's result, an SVG
## outline-only closed subpath converted by SvgToGrid). Such a face bakes ONLY its outline band. Its
## fill polygon used to go into `polygons` too: invisible in colour, but the SDF is the union of every
## polygon, so the ring's whole disc read as inside the silhouette -- the ring's own inner edge and the
## edges of anything drawn inside it lost their crisp SDF edge.
static func _see_through(doc: AssetDocument, f: FaceData) -> bool:
	return f.fill.a <= 0.0 and f.gradient == null and f.pattern_recipe == -1 and not f.tint_target \
		and not _has_vertex_color(doc, f)


## Grows `opacity` to `size` entries of `value` -- one per band an outline or Line just appended.
static func _pad_opacity(opacity: PackedFloat32Array, size: int, value: float) -> void:
	while opacity.size() < size:
		opacity.append(value)


## `f`'s hole rings sampled and offset like its outer polygon -- the entry `holes[i]` takes (empty for a
## hole-free face).
static func _hole_polygons(doc: AssetDocument, f: FaceData, offset: Vector2, flatness: float) -> Array:
	var out: Array = []
	for ring in FaceBoundarySampler.hole_polygons(doc, f, flatness):
		var shifted := PackedVector2Array()
		for p in ring:
			shifted.append(p + offset)
		out.append(shifted)
	return out


## Returns true when `f` was actually appended (false, and nothing appended, only on a degenerate
## <3-point polygon) -- callers use this to keep a second index-parallel array (this file's own
## `holes`) in sync without re-deriving which faces got skipped.
static func _append_face(doc: AssetDocument, f: FaceData, offset: Vector2, flatness: float,
		polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable], pattern_recipe_ids: Array[int],
		tint_target: Array[bool]) -> bool:
	var poly := PackedVector2Array()
	for p in FaceBoundarySampler.face_polygon(doc, f, flatness):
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


## `f`'s own painted outline, appended right after its own fill entry
## -- so PolygonSdf.nearest_polygon_index's
## topmost-containing-wins rule paints it OVER the fill, the same fill-then-outline order
## SvgFlatten.node_geometry already relies on for the SVG kind. Geometry comes from
## FaceOutline.resolve, the SAME function CanvasView draws through, so bake and preview can never
## disagree about a band. Returns true when any band carried a hole ring -- the caller's OWN
## `any_holes` flag must be set from this too, or `build`'s return line collapses every band's
## hole away and every outlined shape bakes as a solid disc of outline colour (see .claude/docs/
## SHAPE_OUTLINES.md). A CENTER/INSIDE band's hole is a real annulus cutout; an OUTSIDE band's hole is
## the face's own boundary, sorted in by FaceOutline.resolve/split_outers_and_holes automatically --
## both need PolygonSdf's `holes` argument the same way.
##
## `group` is the face ids outlined together (`CompoundOutline`): just `f` itself normally, or every
## member of `f`'s compound sharing its outline when `f` is that group's anchor -- then the band is the
## members' UNION's (`FaceOutline.resolve_regions`, the canvas's own call; a holed face's band rims its holes too), so no cut line is outlined.
static func _append_outline(doc: AssetDocument, f: FaceData, group: Array, offset: Vector2, flatness: float,
		polygons: Array[PackedVector2Array], holes: Array, colors: Array[Color], paint: Array[Callable],
		pattern_recipe_ids: Array[int], tint_target: Array[bool]) -> bool:
	var regions: Array[Dictionary] = []
	for gid in group:
		var gf := doc.faces.get_face(int(gid))
		if gf == null:
			continue
		var ring := PackedVector2Array()
		for p in FaceBoundarySampler.face_polygon(doc, gf, flatness):
			ring.append(p + offset)
		var hole_rings: Array[PackedVector2Array] = []
		for hole: PackedVector2Array in _hole_polygons(doc, gf, offset, flatness):
			hole_rings.append(hole)
		regions.append(RegionBool.make(ring, hole_rings))
	var res := FaceOutline.resolve_regions(regions, f.outline_width, f.outline_align, f.outline_join)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var had_holes := false
	for i in outers.size():
		var poly: PackedVector2Array = outers[i]
		if poly.size() < 3:
			continue
		polygons.append(poly)
		holes.append(hole_lists[i])
		colors.append(f.outline_color)
		paint.append(Callable())  # flat only -- no gradient/vertex-colour outline in v1
		pattern_recipe_ids.append(-1)  # an outline is never textured
		tint_target.append(false)  # exactly SvgFlatten._append_stroke's own outline entries
		if not (hole_lists[i] as Array).is_empty():
			had_holes = true
	return had_holes


## `l`'s own painted outline -- `_append_outline`'s open-chain twin. A Line has no fill entry of its
## own to append after, so this is its ONLY bake entry. Geometry comes from FaceOutline.resolve_open,
## the SAME function CanvasView draws a Line through, so bake and preview can never disagree about a
## band. Returns true when any band carried a hole ring (a self-crossing chain can legitimately
## produce one) -- the caller's own `any_holes` flag must be set from this too, or `build`'s return
## line collapses every band's hole away, same trap `_append_outline` documents.
static func _append_line(doc: AssetDocument, l: LineData, offset: Vector2, flatness: float,
		polygons: Array[PackedVector2Array], holes: Array, colors: Array[Color], paint: Array[Callable],
		pattern_recipe_ids: Array[int], tint_target: Array[bool]) -> bool:
	var pts := PackedVector2Array()
	for p in FaceBoundarySampler.line_polyline(doc, l, flatness):
		pts.append(p + offset)
	var res := FaceOutline.resolve_open(pts, l.outline_width, l.outline_join, l.outline_cap)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var had_holes := false
	for i in outers.size():
		var poly: PackedVector2Array = outers[i]
		if poly.size() < 3:
			continue
		polygons.append(poly)
		holes.append(hole_lists[i])
		colors.append(l.outline_color)
		paint.append(Callable())  # flat only -- no gradient/vertex-colour outline in v1
		pattern_recipe_ids.append(-1)  # a Line is never textured
		tint_target.append(false)
		if not (hole_lists[i] as Array).is_empty():
			had_holes = true
	return had_holes
