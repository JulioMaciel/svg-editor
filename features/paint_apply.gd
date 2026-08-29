class_name PaintApply
extends RefCounted
## One-shot "set this selection's paint kind" ops -- the Paint column's "Set to Flat/Gradient/
## Texture" buttons call straight into these instead of a click-to-paint tool (see
## main/editor_shell.gd's _apply_flat_to_selection/_apply_gradient_to_selection/
## _apply_texture_to_selection). Each function covers its whole input set in exactly one undo step,
## mirroring TopologyOps' static-function-bag idiom. No live-preview/commit/cancel session shape --
## these are discrete conversions, not continuous drag gestures.


## Sets every face's fill to ctx.color -- the flat kind, generalizing what the old Paint Selection
## toggle already did for a live-recolored selection. No-op (no undo step) if empty. Edges have no
## fill/stroke of their own to paint (see CLAUDE.md / .claude/docs/BORDER_SHAPES.md).
static func apply_flat(ctx: ToolContext, face_ids: Array[int]) -> void:
	if face_ids.is_empty():
		return
	ctx.begin_change()
	for fid in face_ids:
		ctx.doc.faces.set_fill(fid, ctx.color)
	ComponentOps.record_overrides(ctx.doc, face_ids, ctx.color)
	ShapeComponentOps.record_fill_override(ctx.doc, face_ids, ctx.color)
	ctx.end_change()


## Converts every face to a gradient, current color fading to solid black -- same rule
## GradientHandleTool's old click-to-paint used: a face already carrying a gradient of the SAME
## kind keeps its axis geometry and just gets new stops; anything else gets a fresh default gradient
## fit to that face's own bounding box. No-op (no undo step) if face_ids is empty.
static func apply_gradient(ctx: ToolContext, face_ids: Array[int]) -> void:
	if face_ids.is_empty():
		return
	ctx.begin_change()
	for fid in face_ids:
		var f := ctx.doc.faces.get_face(fid)
		if f == null:
			continue
		var stops: Array[FaceGradient.Stop] = [
			FaceGradient.Stop.new(0.0, ctx.color),
			FaceGradient.Stop.new(1.0, Color.BLACK),
		]
		if f.gradient != null and f.gradient.kind == ctx.gradient_kind:
			f.gradient.stops = stops
			ctx.doc.faces.set_gradient(fid, f.gradient)
		else:
			ctx.doc.faces.set_gradient(fid, FaceGradient.make_default(ctx.gradient_kind, stops, _face_bbox(ctx.doc, fid)))
	ctx.end_change()


## Links every face to the armed hand-painted-texture recipe (ctx.pattern_recipe) -- independent of
## tint now (see FaceStore.set_pattern), so an existing flat/gradient tint is left untouched and
## paints over the newly-linked texture. No-op (no undo step) if face_ids is empty or no recipe has
## been picked yet in the Textures column -- mirrors how there's simply nothing to paint with.
## Returns true if it actually applied anything.
static func apply_texture(ctx: ToolContext, face_ids: Array[int]) -> bool:
	if face_ids.is_empty() or ctx.pattern_recipe == -1:
		return false
	ctx.begin_change()
	for fid in face_ids:
		ctx.doc.faces.set_pattern(fid, ctx.pattern_recipe)
	ctx.end_change()
	return true


## Sets every given vertex's explicit color override to ctx.color (see VertexStore.set_color) --
## a face touching one of these renders/bakes with the mesh-vertex-color interpolation instead of
## its flat fill, wherever it has at least one painted corner (see CLAUDE.md "Vertex/edge color
## paint"). No-op (no undo step) if vertex_ids is empty. An edge selection is expanded to its two
## endpoint vertex ids by the caller (main/editor_shell.gd) before this is called.
static func apply_vertex_color(ctx: ToolContext, vertex_ids: Array[int]) -> void:
	if vertex_ids.is_empty():
		return
	ctx.begin_change()
	for vid in vertex_ids:
		ctx.doc.vertices.set_color(vid, ctx.color)
	ComponentOps.record_vertex_overrides(ctx.doc, vertex_ids, ctx.color)
	ShapeComponentOps.record_vertex_overrides(ctx.doc, vertex_ids, ctx.color)
	ctx.end_change()


## Removes every given vertex's paint override, reverting any face touching it back toward its own
## flat fill wherever no other corner still carries one. No-op (no undo step) if vertex_ids is empty.
static func clear_vertex_color(ctx: ToolContext, vertex_ids: Array[int]) -> void:
	if vertex_ids.is_empty():
		return
	ctx.begin_change()
	for vid in vertex_ids:
		ctx.doc.vertices.clear_color(vid)
	ComponentOps.clear_vertex_overrides(ctx.doc, vertex_ids)
	ShapeComponentOps.clear_vertex_overrides(ctx.doc, vertex_ids)
	ctx.end_change()


## Straight vertex-loop bbox undersizes any face with bowed boundary edges (a curved side can bulge
## well beyond its own two endpoints) -- the default axis this seeds must span the shape as actually
## rendered, so it samples the curved boundary whenever doc.curved_faces is on, same "what you see is
## what gets fit" rule CanvasView._face_points itself follows. Moved verbatim from the old
## PaintTool._face_bbox.
static func _face_bbox(doc: AssetDocument, face_id: int) -> Rect2:
	var f := doc.faces.get_face(face_id)
	if f == null or f.loop.is_empty():
		return Rect2()
	var pts: PackedVector2Array
	if doc.curved_faces:
		pts = FaceBoundarySampler.face_polygon(doc, f)
	else:
		pts = PackedVector2Array()
		for vid in f.loop:
			pts.append(doc.vertices.get_pos(int(vid)))
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r
