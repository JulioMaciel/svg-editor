class_name CanvasGuides
extends RefCounted
## The canvas's tool-driven guide overlays: the smart-align guides (vertex / handle), the Tile Grid lines and the select box --
## their state, setters, test seams and drawing. A friend of CanvasView: it draws through the view's `_ci` and asks it for
## the hover / overlay redraw. .claude/docs/CANVAS_PERFORMANCE.md

## Tile Grid overlay: bold guide lines at every `tile_scale` cells (default off -- a view preference, not document
## data; independent of the seamless-tiling preview).
var tile_on := false
var tile_scale := SettingsKeys.DEFAULT_TILE_GRID_SCALE
## The select box (set by the active tool).
var box_active := false

## World (fractional cell) space, not cells: the grid tools set these from whole cells, but the SVG
## select tool marquees in float space. Storing floats serves both.
var box_a := Vector2.ZERO
var box_b := Vector2.ZERO

## Alignment guide overlay: Figma-style smart snap guides drawn while EditTool drags a vertex/edge/
## face/shape selection (Vertex/Edge/Face/Shape modes only — Curve mode's bend-handle drag never sets
## this). x and y matches are independent: a drag can match only x, only y, both, or neither -- each
## axis also carries its own "outside" flag (the matched candidate belongs to a different shape than
## the one being dragged, vs. the dragged shape's own other vertices), so the vertical and horizontal
## guide lines can render in different colors when their matches come from different kinds of source.
var align_has_x := false
var align_x := 0.0
var align_x_outside := false
var align_has_y := false
var align_y := 0.0
var align_y_outside := false
var align_highlight: Array[int] = []           # matched candidates that share the dragged shape
var align_highlight_outside: Array[int] = []   # matched candidates from a different shape

## Handle alignment guide overlay: the same Figma-style smart-snap idea as above, scoped to a single
## curve bend handle or gradient axis handle drag (EditTool.Mode.CURVE / GradientHandleTool) -- see
## HandleAlign.snap. Candidates are raw world points (other handles of the same kind in the same
## shape), not vertex ids, since a curve/gradient handle position isn't a VertexStore entry -- no
## own-shape/outside color split either, candidates are already pre-scoped to "same shape."
var handle_has_x := false
var handle_x := 0.0
var handle_has_y := false
var handle_y := 0.0
var handle_highlight: Array[Vector2] = []
var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


## Figma-style smart-align guide overlay — EditTool feeds this every drag frame with the best x/y
## snap match (if any) against its candidate scope, an "outside" flag per axis (the matched
## candidate belongs to a different shape than the one being dragged, vs. the dragged shape's own
## other vertices — lets the vertical/horizontal guide render in different colors independently),
## and every candidate vertex id that lies on the matched line(s) (not just the nearest — several
## can share an x/y), split the same same-shape/outside way.
func set_alignment_guides(has_x: bool, x: float, x_outside: bool, has_y: bool, y: float, y_outside: bool,
		highlighted: Array[int], highlighted_outside: Array[int]) -> void:
	if has_x == align_has_x and is_equal_approx(x, align_x) and x_outside == align_x_outside \
			and has_y == align_has_y and is_equal_approx(y, align_y) and y_outside == align_y_outside \
			and highlighted == align_highlight and highlighted_outside == align_highlight_outside:
		return
	align_has_x = has_x
	align_x = x
	align_x_outside = x_outside
	align_has_y = has_y
	align_y = y
	align_y_outside = y_outside
	align_highlight = highlighted
	align_highlight_outside = highlighted_outside
	_canvas._queue_hover_redraw()


func clear_alignment_guides() -> void:
	if not align_has_x and not align_has_y and align_highlight.is_empty() and align_highlight_outside.is_empty():
		return
	align_has_x = false
	align_has_y = false
	align_highlight = []
	align_highlight_outside = []
	_canvas._queue_hover_redraw()


## Test seams for the alignment-guide overlay.
func has_alignment_guide_x() -> bool:
	return align_has_x


func alignment_guide_x() -> float:
	return align_x


func alignment_guide_x_outside() -> bool:
	return align_x_outside


func has_alignment_guide_y() -> bool:
	return align_has_y


func alignment_guide_y_outside() -> bool:
	return align_y_outside


func alignment_highlight_vertices() -> Array[int]:
	return align_highlight


func alignment_highlight_outside_vertices() -> Array[int]:
	return align_highlight_outside


## Handle alignment guide overlay (see HandleAlign.snap) -- fed every drag frame by EditTool's
## Curve-mode handle drag or GradientHandleTool's axis-handle drag with the best x/y magnet match (if
## any) against other handles of the same kind in the same shape, plus every such handle lying on the
## matched line(s) for the highlight ring.
func set_handle_alignment_guides(has_x: bool, x: float, has_y: bool, y: float, highlighted: Array[Vector2]) -> void:
	if has_x == handle_has_x and is_equal_approx(x, handle_x) \
			and has_y == handle_has_y and is_equal_approx(y, handle_y) \
			and highlighted == handle_highlight:
		return
	handle_has_x = has_x
	handle_x = x
	handle_has_y = has_y
	handle_y = y
	handle_highlight = highlighted
	_canvas._queue_hover_redraw()


func clear_handle_alignment_guides() -> void:
	if not handle_has_x and not handle_has_y and handle_highlight.is_empty():
		return
	handle_has_x = false
	handle_has_y = false
	handle_highlight = []
	_canvas._queue_hover_redraw()


## Tile Grid overlay: bold guide lines at every `tile_cells`-cell interval across the whole
## canvas, so art drawn bigger than one in-game tile shows exactly where it spills past the
## boundary. View-only state, off by default, persists across docs (mirrors set_tiling_preview).
func set_tile_grid(on: bool, tile_cells: int) -> void:
	if on == tile_on and tile_cells == tile_scale:
		return
	tile_on = on
	tile_scale = tile_cells
	_canvas._queue_overlay_redraw()


func is_tile_grid() -> bool:
	return tile_on


func tile_grid_scale() -> int:
	return tile_scale


## Float-space marquee, for a tool working in fractional cells (the SVG select tool).
func set_select_box_world(a: Vector2, b: Vector2) -> void:
	box_active = true
	box_a = a
	box_b = b
	_canvas._queue_hover_redraw()


func clear_select_box() -> void:
	box_active = false
	_canvas._queue_hover_redraw()


## Figma-style dashed full-viewport guide line(s) through the matched x/y, plus a highlight ring on
## every candidate vertex lying on the matched line(s) — drawn last (on top of everything else),
## matching Figma's own always-on-top guide convention. Each axis renders in COLOR_ALIGN_GUIDE when
## its match came from the dragged shape's own geometry, or the darker COLOR_ALIGN_GUIDE_OUTSIDE
## when it came from a different shape — independently, so the vertical and horizontal line can
## show two different colors on the same drag.
func paint_alignment() -> void:
	if not align_has_x and not align_has_y:
		return
	if align_has_x:
		var col_x := ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE if align_x_outside else ThemeProvider.COLOR_ALIGN_GUIDE
		var sx := _canvas._world_screen(Vector2(align_x, 0.0)).x
		_canvas._ci.draw_dashed_line(Vector2(sx, 0.0), Vector2(sx, _canvas.size.y), col_x, 1.0, 4.0)
	if align_has_y:
		var col_y := ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE if align_y_outside else ThemeProvider.COLOR_ALIGN_GUIDE
		var sy := _canvas._world_screen(Vector2(0.0, align_y)).y
		_canvas._ci.draw_dashed_line(Vector2(0.0, sy), Vector2(_canvas.size.x, sy), col_y, 1.0, 4.0)
	for vid in align_highlight:
		_paint_ring(vid, ThemeProvider.COLOR_ALIGN_GUIDE)
	for vid in align_highlight_outside:
		_paint_ring(vid, ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE)


func _paint_ring(vid: int, col: Color) -> void:
	if not _canvas._doc.vertices.has(vid):
		return
	var p := _canvas._world_screen(_canvas._doc.vertices.get_pos(vid))
	_canvas._ci.draw_circle(p, _canvas.VERTEX_RADIUS_SELECTED + 3.0, Color(col, 0.28))
	_canvas._ci.draw_arc(p, _canvas.VERTEX_RADIUS_SELECTED + 1.0, 0.0, TAU, 28, col, 2.0)


## Same dashed-guide-line + highlight-ring drawing as _draw_alignment_guides, for a curve/gradient
## handle drag's own alignment magnet (see HandleAlign.snap) -- always COLOR_ALIGN_GUIDE, no
## own-shape/outside split, since candidates are already pre-scoped to "same kind, same shape."
func paint_handle_alignment() -> void:
	if not handle_has_x and not handle_has_y:
		return
	if handle_has_x:
		var sx := _canvas._world_screen(Vector2(handle_x, 0.0)).x
		_canvas._ci.draw_dashed_line(Vector2(sx, 0.0), Vector2(sx, _canvas.size.y), ThemeProvider.COLOR_ALIGN_GUIDE, 1.0, 4.0)
	if handle_has_y:
		var sy := _canvas._world_screen(Vector2(0.0, handle_y)).y
		_canvas._ci.draw_dashed_line(Vector2(0.0, sy), Vector2(_canvas.size.x, sy), ThemeProvider.COLOR_ALIGN_GUIDE, 1.0, 4.0)
	for p in handle_highlight:
		var sp := _canvas._world_screen(p)
		_canvas._ci.draw_circle(sp, _canvas.VERTEX_RADIUS_SELECTED + 3.0, Color(ThemeProvider.COLOR_ALIGN_GUIDE, 0.28))
		_canvas._ci.draw_arc(sp, _canvas.VERTEX_RADIUS_SELECTED + 1.0, 0.0, TAU, 28, ThemeProvider.COLOR_ALIGN_GUIDE, 2.0)


## Bold subdivision lines at every _tile_grid_scale cells (skips 0/n -- those already coincide
## with the existing axis outline lines), so every in-game tile boundary is visible on the canvas.
func paint_tile_grid() -> void:
	if not tile_on or tile_scale <= 0:
		return
	if _canvas._doc.tile_period > 0:
		var n := _canvas._doc.tile_period
		var i := tile_scale
		while i < n:
			var top := _canvas._cell_screen(Vector2i(i, 0))
			var bottom := _canvas._cell_screen(Vector2i(i, n))
			_canvas._ci.draw_line(top, bottom, ThemeProvider.COLOR_TILE_GRID, 2.0)
			var left := _canvas._cell_screen(Vector2i(0, i))
			var right := _canvas._cell_screen(Vector2i(n, i))
			_canvas._ci.draw_line(left, right, ThemeProvider.COLOR_TILE_GRID, 2.0)
			i += tile_scale
		return
	# Freeform: no fixed extent — subdivision lines span whatever's currently visible instead.
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	var rect := _canvas._visible_world_rect()
	var stride := CanvasGridSpan.step(unit, tile_scale)
	var x0 := floori(rect.position.x / float(stride)) * stride
	var x1 := ceili((rect.position.x + rect.size.x) / float(stride)) * stride
	var y0 := floori(rect.position.y / float(stride)) * stride
	var y1 := ceili((rect.position.y + rect.size.y) / float(stride)) * stride
	var vi := x0
	while vi <= x1:
		var x := _canvas._cam.pan.x + vi * unit
		_canvas._ci.draw_line(Vector2(x, 0.0), Vector2(x, _canvas.size.y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		vi += stride
	var hj := y0
	while hj <= y1:
		var y := _canvas._cam.pan.y + hj * unit
		_canvas._ci.draw_line(Vector2(0.0, y), Vector2(_canvas.size.x, y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		hj += stride


func paint_select_box() -> void:
	if not box_active:
		return
	var pa := _canvas._world_screen(box_a)
	var pb := _canvas._world_screen(box_b)
	var r := Rect2(pa, pb - pa).abs()
	_canvas._ci.draw_rect(r, ThemeProvider.COLOR_SELECT_BOX, true)
	_canvas._ci.draw_rect(r, ThemeProvider.COLOR_SELECT_BOX_BORDER, false, 1.0)
