class_name CanvasSvgPainter
extends RefCounted
## The SVG kind's canvas drawing and its app-only view state: the node tree, the hover / selection / Similar Colors overlays,
## the anchors + handles of the node tools, and the Isolate dimming. A friend of CanvasView: it draws through the view's `_ci`
## and reads the shared polygon cache. .claude/docs/SVG_ASSETS.md

## The SVG Filter panel's "Isolate" toggle -- ids listed here (the non-matches) are dimmed to
## SVG_FILTER_DIM in _draw_svg_tree. App-only view state, the same _face_preview_alpha precedent: no
## document field, no undo entry, excluded from export, cleared on every document switch.
const SVG_FILTER_DIM := 0.15

## SVG node ids the last art pass actually filled -- the overlay outlines only these, so a node that
## is hidden, clipped away or merely still cached from an earlier frame never gets a highlight.
var drawn: Dictionary[int, bool] = {}

## The SVG kind's selection, injected by the shell the same way `_selection` is. Null for a canvas
## that was never given one (unit tests); the draw path simply skips highlighting then.
var selection: SvgSelection = null

var filter_dim: Dictionary[int, bool] = {}

## Similar Colors panel highlight: ids from checked (or hovered) suggestion groups, outlined over
## the art -- see _draw_svg_color_highlight. App-only view state, no document field, no undo entry,
## cleared on every document switch.
var color_highlight := PackedInt32Array()

var show_anchors := false

## SVG-Nodes panel row hover -- the SVG kind's counterpart of `CanvasHighlights.preview_f`. A single id since
## an SVG node has no separate connected-component notion; a hovered group highlights its whole
## subtree instead (see _draw_svg_tree), so no wider set needs collecting here.
var hover_id := -1

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


## Dims every id in `ids` (the SVG Filter panel's non-matches) while Isolate is on -- see
## SVG_FILTER_DIM's doc comment. `ids` replaces whatever was set before.
func set_filter_dim(ids: PackedInt32Array) -> void:
	filter_dim.clear()
	for id in ids:
		filter_dim[id] = true
	_canvas.queue_redraw()


func clear_filter_dim() -> void:
	if filter_dim.is_empty():
		return
	filter_dim.clear()
	_canvas.queue_redraw()


## Arms the Similar Colors panel's outline highlight (see _draw_svg_color_highlight) -- an
## empty array clears it. Replaces whatever was set before.
func set_color_highlight(ids: PackedInt32Array) -> void:
	color_highlight = ids
	_canvas._queue_overlay_redraw()


func clear_color_highlight() -> void:
	if color_highlight.is_empty():
		return
	color_highlight = PackedInt32Array()
	_canvas._queue_overlay_redraw()


## Injects the SVG kind's node selection, so the art pass can outline what is picked. Mirrors
## set_selection; both are set once by EditorShell.
func set_selection(sel: SvgSelection) -> void:
	if selection != null and selection.changed.is_connected(_canvas._queue_overlay_redraw):
		selection.changed.disconnect(_canvas._queue_overlay_redraw)
	selection = sel
	if selection != null:
		selection.changed.connect(_canvas._queue_overlay_redraw)  # outlines only -- see _draw_svg_overlays
	_canvas.queue_redraw()


## SVG kind's twin of set_hover_preview/clear_hover_preview -- used by the SVG-Nodes panel's own
## rows. `id` is highlighted directly in `_draw_svg_tree`; a hovered group's whole subtree is
## resolved there too (SvgTree.is_ancestor_of), so this stays a single id.
func set_hover(id: int) -> void:
	if hover_id == id:
		return
	hover_id = id
	_canvas._queue_hover_redraw()


func clear_hover() -> void:
	if hover_id == -1:
		return
	hover_id = -1
	_canvas._queue_hover_redraw()


## Whether SvgNodeTool's anchor/handle overlay is drawn -- the SVG twin of set_show_vertices.
func set_show_anchors(on: bool) -> void:
	if on == show_anchors:
		return
	show_anchors = on
	_canvas._queue_overlay_redraw()


## The art pass for an SVG-model document, the counterpart of `_draw_faces_and_edges`. Walks the
## tree in paint order (SvgTree.draw_list, the same order the atlas bake uses, so what you see is
## what exports) and fills each node's cached, pre-triangulated polygons, in WORLD space.
##
## Geometry comes from SvgFlatten.node_geometry -- the SAME function the bake calls -- so preview
## and export can never disagree about a curve, an outline outline or a hole. Nothing is drawn per
## edge: an SVG node has no separate edge entities, its outline IS its outline. Hover and selection
## are the overlay's (`_draw_svg_overlays`), which reads `_svg_drawn` to outline only what this
## pass actually filled.
func paint_tree() -> void:
	drawn.clear()
	var tree := _canvas._doc.svg  # the caller only reaches here for an SVG document
	for entry in tree.draw_list():
		var id := int(entry["id"])
		var node := tree.get_node(id)
		if node == null:
			continue
		var dim: float = _canvas._face_preview_alpha.get(id, 1.0)
		if filter_dim.has(id):
			dim *= SVG_FILTER_DIM
		var cached := _canvas._polys.svg_entry(node, entry["xform"], id,
			entry.get("clip", [] as Array[PackedVector2Array]), bool(entry.get("clipped", false)))
		drawn[id] = true
		var world: Array = cached["world"]
		var colors: Array[Color] = cached["colors"]
		var opacity := float(entry["opacity"]) * dim
		for i in world.size():
			var pts: PackedVector2Array = world[i]
			if pts.size() < 3:
				continue
			var c: Color = colors[i]
			paint_polygon(cached, i, pts, Color(c.r, c.g, c.b, c.a * opacity), node)
	_canvas._polys.prune_svgs(tree)


## The SVG kind's hover/selection overlay, over all art: the hovered node's (or a hovered group's
## every drawn descendant's) tint + outline, and every selected node's outline -- every piece the
## node draws, so a selected outline-only path shows too. Reads the art pass's cached world polygons
## through a view transform.
func paint_overlays() -> void:
	var tree := _canvas._doc.svg  # the caller only reaches here for an SVG document
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	if unit <= 0.0:
		return
	CanvasDraw.begin_world(_canvas._ci, _canvas._cam)
	if hover_id != -1:
		for id: int in drawn:
			if id != hover_id and not tree.is_ancestor_of(hover_id, id):
				continue
			var cached: Dictionary = _canvas._polys.svgs.get(id, {})
			if cached.is_empty():
				continue
			var idx: Array = cached["idx"]
			var world: Array = cached["world"]
			for i in world.size():
				var pts: PackedVector2Array = world[i]
				if pts.size() < 3:
					continue
				CanvasDraw.indexed_polygon(_canvas._ci, idx[i], pts, ThemeProvider.COLOR_FACE_HOVER)
				CanvasDraw.world_outline(_canvas._ci, [pts], ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0 / unit)
	if selection != null:
		for id in selection.ids():
			var cached: Dictionary = _canvas._polys.svgs.get(int(id), {}) if drawn.has(int(id)) else {}
			if not cached.is_empty():
				CanvasDraw.world_outline(_canvas._ci, cached["world"], ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 1.5 / unit)
	CanvasDraw.end_world(_canvas._ci)


## Anchors and bezier handles for the SVG nodes being edited -- the SVG twin of `_draw_vertices` plus
## `_draw_curve_handles`, drawn only while the node tool is active (set_show_svg_anchors).
##
## Handles appear for SELECTED anchors only, matching SvgNodeTool's own pick order: a path of any
## complexity is unreadable with every handle drawn, and it makes "the visible handle wins" an
## honest rule rather than a hidden one.
func paint_anchors() -> void:
	if not show_anchors or selection == null or _canvas._doc.svg == null:
		return
	var ids := selection.ids()
	if ids.is_empty() and selection.anchor_node != -1:
		ids = PackedInt32Array([selection.anchor_node])
	for id in ids:
		var node := _canvas._doc.svg.get_node(id)
		if node == null:
			continue
		var xf := _canvas._doc.svg.world_transform(id)
		for s in node.subpaths.size():
			var sp := node.subpaths[s]
			for a in sp.size():
				var at := _canvas._world_screen(xf * sp.anchors[a])
				var picked := selection.has_anchor(id, SvgSelection.anchor_key(s, a))
				if picked:
					for out_side in [false, true]:
						var off: Vector2 = sp.out_handles[a] if out_side else sp.in_handles[a]
						if off == Vector2.ZERO:
							continue
						var hp := _canvas._world_screen(xf * (sp.anchors[a] + off))
						_canvas._ci.draw_line(at, hp, ThemeProvider.COLOR_CURVE_HANDLE_LINE, 1.0)
						_canvas._ci.draw_circle(hp, 4.0, ThemeProvider.COLOR_CURVE_HANDLE)
				var r := _canvas.VERTEX_RADIUS_SELECTED if picked else _canvas.VERTEX_RADIUS
				var col := ThemeProvider.COLOR_VERTEX_SELECTED if picked else ThemeProvider.COLOR_VERTEX
				_canvas._ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, true)


## A translucent fill plus a solid outline over every id the Similar Colors panel currently wants
## shown -- the checked groups' own union while nothing is hovered, or a hovered row/chip's ids while
## the pointer is over it (see SvgColorsPanel's own class doc and CanvasView.set_svg_color_highlight).
## Drawn as its own overlay pass so the real art pass stays untouched, reusing that pass's cached
## triangulation (`_polys.svgs`, already populated for this frame by the time `_draw()` reaches
## here) instead of re-tessellating. See .claude/docs/SVG_ASSETS.md "Similar Colors".
func paint_color_highlight() -> void:
	if color_highlight.is_empty() or _canvas._doc == null or not _canvas._doc.is_svg():
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	if unit <= 0.0:
		return
	var col := ThemeProvider.COLOR_SVG_HIGHLIGHT
	var fill := Color(col.r, col.g, col.b, 0.16)
	CanvasDraw.begin_world(_canvas._ci, _canvas._cam)
	for id in color_highlight:
		var cached: Dictionary = _canvas._polys.svgs.get(int(id), {}) if drawn.has(int(id)) else {}
		if cached.is_empty():
			continue  # not drawn this frame -- hidden or clipped away
		var world: Array = cached["world"]
		var idx: Array = cached["idx"]
		for i in world.size():
			var pts: PackedVector2Array = world[i]
			if pts.size() < 2:
				continue
			if pts.size() >= 3:
				CanvasDraw.indexed_polygon(_canvas._ci, idx[i], pts, fill)
			CanvasDraw.world_outline(_canvas._ci, [pts], col, 2.0 / unit)
	CanvasDraw.end_world(_canvas._ci)


## One of a node's polygons. A gradient-filled one reuses the exact same two paths a grid face uses
## (`_face_paint.linear_gradient_fill` for LINEAR, a baked GradientBaker texture for RADIAL), so gradients
## look identical across both asset kinds; everything else is a flat cached fill.
func paint_polygon(cached: Dictionary, i: int, pts: PackedVector2Array, color: Color,
		node: SvgNode) -> void:
	var gradients: Array = cached["gradients"]
	var fg: FaceGradient = gradients[i] if i < gradients.size() else null
	if fg != null and fg.stops.size() >= 2:
		if fg.kind == FaceGradient.Kind.LINEAR:
			_canvas._face_paint.linear_gradient_fill(pts, fg, color.a)
			return
		if _canvas._gradient_baker != null:
			# Keyed by node id; a document is only ever one kind, so this never collides with the
			# face ids the grid path keys the same baker by.
			var gtex := _canvas._gradient_baker.get_texture(node.id, fg)
			if gtex != null:
				CanvasDraw.indexed_polygon(_canvas._ci, (cached["idx"] as Array)[i], pts,
					Color(1.0, 1.0, 1.0, color.a), FaceFillMesh.gradient_uvs(pts, fg), gtex)
				return
	CanvasDraw.indexed_polygon(_canvas._ci, (cached["idx"] as Array)[i], pts, color)
