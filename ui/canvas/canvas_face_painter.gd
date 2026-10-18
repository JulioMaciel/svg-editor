class_name CanvasFacePainter
extends RefCounted
## Paints a face's fill on the art pass: the pattern / gradient / vertex-colour / flat chain over the cached triangles. Stateless;
## a friend of CanvasView that reads its bakers and draws through its `_ci`. Fills go through CanvasDraw.face_polygon, never
## `draw_colored_polygon`. .claude/docs/CANVAS_PERFORMANCE.md

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


## If `f.pattern_recipe` is linked: the recipe's pattern, tinted OVER by whichever tint the face
## currently has (gradient wins over vertex-color wins over flat, same priority the no-texture case
## below uses) — gradient tint (`TexturedGradientBaker`) and vertex-color tint
## (`TexturedVertexColorBaker`) are both genuine per-pixel spatial composites, flat tint is the
## recipe's own shader-uniform bake, unchanged from before texture became an independent overlay
## (see CLAUDE.md "Hand-painted texture fill"). Else, if `f.fill` matches a registered
## TextureLibrary marker color, that recipe's baked procedural pattern (implicit, unlinked,
## Texturized colors' own separate feature). Else the face's own tint alone: `f.gradient`'s pattern,
## vertex-color's own fill, or flat `f.fill`. Every pattern branch falls back to the flat/gradient/
## vertex-color tint while its bake is still in flight, or if a linked recipe id no longer resolves
## (deleted from another session).
func fill(f: FaceData, pts: PackedVector2Array, fid: int, dim: float = 1.0) -> void:
	var vcolors := vertex_colors(f)
	if f.pattern_recipe != -1 and _canvas._texture_library != null and _canvas._texture_baker != null:
		var linked: TextureRecipe = _canvas._texture_library.get_recipe(f.pattern_recipe)
		if linked != null:
			if f.gradient != null:
				var poly := _canvas._polys.bake_polygon(f, fid)
				var bbox := PolyMath.bounds(poly)
				var ctex := _canvas._textured_gradient_baker.get_texture(fid, linked, f.gradient, bbox, poly, float(_canvas._doc.px_per_cell))
				if ctex != null:
					CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.bbox_uvs(pts, bbox), ctex)
					return
			elif not vcolors.is_empty():
				var vctex := _canvas._textured_vertex_color_baker.get_texture(fid, _canvas._doc, f, linked)
				if vctex != null:
					var vcbbox := _canvas._textured_vertex_color_baker.get_bbox(fid, _canvas._doc, f)
					CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.bbox_uvs(pts, vcbbox), vctex)
					return
			else:
				var ltex := _canvas._texture_baker.get_texture(linked, f.fill)
				if ltex != null:
					CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.face_uvs(pts, linked, float(_canvas._doc.px_per_cell)), ltex)
					return
		tint_fallback(f, pts, fid, dim)
		return
	if f.gradient != null and _canvas._gradient_baker != null:
		if f.gradient.kind == FaceGradient.Kind.LINEAR:
			linear_gradient_fill(pts, f.gradient, dim, holed_tris(f, fid, pts))
		elif f.gradient.kind == FaceGradient.Kind.INNER_EDGE:
			var ipoly := _canvas._polys.bake_polygon(f, fid)
			var ibbox := PolyMath.bounds(ipoly)
			var itex := _canvas._inner_edge_gradient_baker.get_texture(fid, f.gradient, ibbox, ipoly, float(_canvas._doc.px_per_cell))
			if itex != null:
				CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.bbox_uvs(pts, ibbox), itex)
		else:
			var gtex := _canvas._gradient_baker.get_texture(fid, f.gradient)
			CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.gradient_uvs(pts, f.gradient), gtex)
		return
	if not vcolors.is_empty():
		vertex_color_fill(pts, f, fid, dim)
		return
	var recipe: TextureRecipe = _canvas._texture_library.recipe_for_color(f.fill) if _canvas._texture_library != null else null
	if recipe == null or _canvas._texture_baker == null:
		CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var tex := _canvas._texture_baker.get_texture(recipe)
	if tex == null:
		CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.face_uvs(pts, recipe, float(_canvas._doc.px_per_cell)), tex)


## Fallback while a linked-texture bake is still in flight (or its recipe id no longer resolves):
## draw the face's own tint alone, same "what it'll look like once flat, minus the texture" idiom
## the old single-branch code always fell back to. Also the editor-preview landing spot for the
## vertex-color + linked-texture combo (see CanvasFacePainter.fill above).
func tint_fallback(f: FaceData, pts: PackedVector2Array, fid: int, dim: float) -> void:
	if f.gradient != null and _canvas._gradient_baker != null:
		if f.gradient.kind == FaceGradient.Kind.LINEAR:
			linear_gradient_fill(pts, f.gradient, dim, holed_tris(f, fid, pts))
		elif f.gradient.kind == FaceGradient.Kind.INNER_EDGE:
			var ipoly := _canvas._polys.bake_polygon(f, fid)
			var ibbox := PolyMath.bounds(ipoly)
			var itex := _canvas._inner_edge_gradient_baker.get_texture(fid, f.gradient, ibbox, ipoly, float(_canvas._doc.px_per_cell))
			if itex != null:
				CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.bbox_uvs(pts, ibbox), itex)
		else:
			var gtex := _canvas._gradient_baker.get_texture(fid, f.gradient)
			CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.gradient_uvs(pts, f.gradient), gtex)
		return
	var vcolors := vertex_colors(f)
	if not vcolors.is_empty():
		vertex_color_fill(pts, f, fid, dim)
		return
	CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))


## Whether `f` has any explicit per-vertex paint override -- see VertexStore.set_color. Empty
## (inactive) means "render exactly as before this feature," the non-breaking guarantee this
## feature relies on. Non-empty returns one color per f.loop entry, in order, falling back to the
## face's own flat fill for any corner without its own override.
func vertex_colors(f: FaceData) -> PackedColorArray:
	var any := false
	var out := PackedColorArray()
	for vid in f.loop:
		var iv := int(vid)
		if _canvas._doc.vertices.has_color(iv):
			any = true
			out.append(_canvas._doc.vertices.get_color(iv))
		else:
			out.append(f.fill)
	return out if any else PackedColorArray()


## Mesh-vertex-color style fill: draws the baked `VertexColorBaker` raster for this face. That baker
## works in a translation-invariant LOCAL frame (2026-08-19 (7)) -- moving the whole shape (the
## common Shape/Face-mode drag) is a cache HIT, no rebake, only `get_bbox` reads the shape's current
## world position (cheap, every call) to place the already-baked texture correctly. See
## VertexColorBaker's own header comment for the full history: this replaced two earlier, narrower
## fixes ((5) cheap redraw-frequency key, (6) internally-computed zoom-stable bbox) that each solved
## one reported symptom without fixing the actual world-space-baking design flaw underneath.
func vertex_color_fill(pts: PackedVector2Array, f: FaceData, fid: int, dim: float) -> void:
	var tex := _canvas._vertex_color_baker.get_texture(fid, _canvas._doc, f)
	if tex == null:
		CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var bbox := _canvas._vertex_color_baker.get_bbox(fid, _canvas._doc, f)
	CanvasDraw.face_polygon(_canvas._ci, _canvas._polys, fid, pts, Color(1.0, 1.0, 1.0, dim), FaceFillMesh.bbox_uvs(pts, bbox), tex)


## LINEAR gradient fill, geometrically clipped at the axis's t=0/t=1 lines (FaceGradient
## .clip_linear_regions) instead of one textured draw over the whole polygon -- see that method's
## own doc comment for why a per-vertex-clamped UV straddling those lines produces a visible,
## zoom-dependent faceted seam. `before`/`after` (if non-degenerate) are flat stops[0]/stops[-1];
## `band` gets a real per-vertex `Gradient.sample(t)` color, safe now since every point in it
## already lies in [0,1]. All three regions are triangulated and submitted as ONE
## `canvas_item_add_triangle_array` call rather than up to 3 separate `draw_colored_polygon` calls
## -- adjacent same-colored polygons drawn as separate primitives can still show a faint seam along
## their shared edge (each primitive's own edge antialiasing is resolved independently), which is
## exactly the thin line the clip boundaries left behind when this was 3 draws. One draw call means
## the shared edge is an internal mesh edge, not a seam between primitives. `pts` is WORLD space
## (the art pass).
func linear_gradient_fill(pts: PackedVector2Array, fg: FaceGradient, dim: float,
		tris: PackedInt32Array = PackedInt32Array()) -> void:
	var gradient := fg.to_gradient()
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	if tris.is_empty():
		FaceFillMesh.append_linear_regions(verts, colors, indices, fg.clip_linear_regions(pts), fg, gradient, dim)
	else:
		# A holed face (its `pts` are bridged, HOLES.md): clip each cached triangle, so the hole stays cut out.
		for k in range(0, tris.size() - 2, 3):
			var tri := PackedVector2Array([pts[tris[k]], pts[tris[k + 1]], pts[tris[k + 2]]])
			FaceFillMesh.append_linear_regions(verts, colors, indices, fg.clip_linear_regions(tri), fg, gradient, dim)
	if indices.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_canvas._ci.get_canvas_item(), indices, verts, colors)


## The cached triangles a holed face's linear gradient is clipped through; empty (clip the ring itself) otherwise.
func holed_tris(f: FaceData, fid: int, pts: PackedVector2Array) -> PackedInt32Array:
	return _canvas._polys.face_indices(fid, pts) if f.has_holes() else PackedInt32Array()
