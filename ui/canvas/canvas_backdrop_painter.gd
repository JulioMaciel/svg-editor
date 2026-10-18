class_name CanvasBackdropPainter
extends RefCounted
## Paints the canvas's backdrop: the integer grid, the 0.1 sub-grid, the pasted reference image with its placement handles and
## the pending crop preview. Stateless; a friend of CanvasView that draws through the view's `_ci` (the pass sets it).
## .claude/docs/CANVAS_PERFORMANCE.md, REFERENCE_IMAGE.md

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


func paint_grid() -> void:
	if not _canvas._pref_grid:
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	if _canvas._doc.tile_period > 0:
		var n := _canvas._doc.tile_period
		var extent := n * unit
		for i in range(n + 1):
			var color := ThemeProvider.COLOR_GRID
			if i == 0 or i == n:
				color = ThemeProvider.COLOR_GRID_AXIS
			elif i % 8 == 0:
				color = ThemeProvider.COLOR_GRID_MAJOR
			var x := _canvas._cam.pan.x + i * unit
			var y := _canvas._cam.pan.y + i * unit
			_canvas._ci.draw_line(Vector2(x, _canvas._cam.pan.y), Vector2(x, _canvas._cam.pan.y + extent), color, 1.0)
			_canvas._ci.draw_line(Vector2(_canvas._cam.pan.x, y), Vector2(_canvas._cam.pan.x + extent, y), color, 1.0)
		return
	# Freeform (infinite) canvas: no fixed extent to bound the grid to — draw only across whatever
	# world-space rect is currently visible, full-width/height across this control.
	var rect := _canvas._visible_world_rect()
	var stride := CanvasGridSpan.step(unit)
	var x0 := floori(rect.position.x / float(stride)) * stride
	var x1 := ceili((rect.position.x + rect.size.x) / float(stride)) * stride
	var y0 := floori(rect.position.y / float(stride)) * stride
	var y1 := ceili((rect.position.y + rect.size.y) / float(stride)) * stride
	for i in range(x0, x1 + 1, stride):
		var color_v := ThemeProvider.COLOR_GRID
		if i == 0:
			color_v = ThemeProvider.COLOR_GRID_AXIS
		elif i % 8 == 0:
			color_v = ThemeProvider.COLOR_GRID_MAJOR
		var x := _canvas._cam.pan.x + i * unit
		_canvas._ci.draw_line(Vector2(x, 0.0), Vector2(x, _canvas.size.y), color_v, 1.0)
	for j in range(y0, y1 + 1, stride):
		var color_h := ThemeProvider.COLOR_GRID
		if j == 0:
			color_h = ThemeProvider.COLOR_GRID_AXIS
		elif j % 8 == 0:
			color_h = ThemeProvider.COLOR_GRID_MAJOR
		var y := _canvas._cam.pan.y + j * unit
		_canvas._ci.draw_line(Vector2(0.0, y), Vector2(_canvas.size.x, y), color_h, 1.0)


## 0.1-cell dotted sub-grid, drawn between the real integer grid lines (never on top of them — k
## runs 1..9, skipping the 0/10 offsets paint_grid already covers). Mirrors paint_grid's own two
## branches (bounded tile_period vs. freeform bounded by _visible_world_rect()).
func paint_decimal_grid() -> void:
	if not _canvas.decimal_grid_drawn():
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	var sub := unit * 0.1
	if _canvas._doc.tile_period > 0:
		var n := _canvas._doc.tile_period
		var extent := n * unit
		# Only the cells on screen, and each dashed line cut to the viewport: zoomed in on a big tile, the full-tile lines are
		# millions of dashes for the few that show.
		var vis := _canvas._visible_world_rect()
		var i0 := clampi(floori(vis.position.x), 0, n)
		var i1 := clampi(ceili(vis.end.x), 0, n)
		var j0 := clampi(floori(vis.position.y), 0, n)
		var j1 := clampi(ceili(vis.end.y), 0, n)
		var sx0 := maxf(_canvas._cam.pan.x, 0.0)
		var sx1 := minf(_canvas._cam.pan.x + extent, _canvas.size.x)
		var sy0 := maxf(_canvas._cam.pan.y, 0.0)
		var sy1 := minf(_canvas._cam.pan.y + extent, _canvas.size.y)
		for i in range(i0, i1):
			for k in range(1, 10):
				var x := _canvas._cam.pan.x + i * unit + k * sub
				_canvas._ci.draw_dashed_line(Vector2(x, sy0), Vector2(x, sy1), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
		for j in range(j0, j1):
			for k in range(1, 10):
				var y := _canvas._cam.pan.y + j * unit + k * sub
				_canvas._ci.draw_dashed_line(Vector2(sx0, y), Vector2(sx1, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
		return
	var rect := _canvas._visible_world_rect()
	var x0 := floori(rect.position.x)
	var x1 := ceili(rect.position.x + rect.size.x)
	var y0 := floori(rect.position.y)
	var y1 := ceili(rect.position.y + rect.size.y)
	for i in range(x0, x1):
		for k in range(1, 10):
			var x := _canvas._cam.pan.x + i * unit + k * sub
			_canvas._ci.draw_dashed_line(Vector2(x, 0.0), Vector2(x, _canvas.size.y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
	for j in range(y0, y1):
		for k in range(1, 10):
			var y := _canvas._cam.pan.y + j * unit + k * sub
			_canvas._ci.draw_dashed_line(Vector2(0.0, y), Vector2(_canvas.size.x, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)


## The pasted tracing-aid image, scaled/positioned by its fractional-cell rect. Sits above the grid,
## below all art (faces/edges/vertices) and the tiling-ghost preview.
func paint_reference_image() -> void:
	var ref := _canvas._doc.reference
	if ref.is_empty() or not ref.visible or ref.texture == null:
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	var top_left := _canvas._cam.pan + ref.rect.position * unit
	var screen_size := ref.rect.size * unit
	_canvas._ci.draw_texture_rect(ref.texture, Rect2(top_left, screen_size), false, Color(1.0, 1.0, 1.0, ref.opacity))


## The reference image's placement outline + 4 corner-scale handles — shown only while the
## Reference tool is active.
func paint_reference_handles() -> void:
	if not _canvas._reference_edit:
		return
	var ref := _canvas._doc.reference
	if ref.is_empty():
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	var top_left := _canvas._cam.pan + ref.rect.position * unit
	var screen_size := ref.rect.size * unit
	var r := Rect2(top_left, screen_size)
	_canvas._ci.draw_rect(r, ThemeProvider.COLOR_VERTEX_HOVER, false, 1.5)
	var corners: Array[Vector2] = [r.position, r.position + Vector2(r.size.x, 0.0),
		r.position + r.size, r.position + Vector2(0.0, r.size.y)]
	for corner in corners:
		_canvas._ci.draw_rect(Rect2(corner - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), ThemeProvider.COLOR_VERTEX_HOVER, true)


## ReferenceTool's pending crop selection: dims the whole placement, then redraws just the selected
## sub-region of the texture (via its UV) at full opacity inside an outlined rect, so it reads as a
## live "here's what would remain" preview.
func paint_crop_preview() -> void:
	if not _canvas.previews.crop_on:
		return
	var ref := _canvas._doc.reference
	if ref.is_empty() or ref.texture == null:
		return
	var unit := _canvas._cam.base_cell_px * _canvas._cam.zoom
	var full_r := Rect2(_canvas._cam.pan + ref.rect.position * unit, ref.rect.size * unit)
	_canvas._ci.draw_rect(full_r, Color(0.0, 0.0, 0.0, 0.55), true)
	var crop_r := Rect2(_canvas._cam.pan + _canvas.previews.crop_rect.position * unit, _canvas.previews.crop_rect.size * unit)
	if ref.rect.size.x > 0.0 and ref.rect.size.y > 0.0:
		var frac_pos := (_canvas.previews.crop_rect.position - ref.rect.position) / ref.rect.size
		var frac_size := _canvas.previews.crop_rect.size / ref.rect.size
		var tex_size := Vector2(ref.texture.get_size())
		var src := Rect2(frac_pos * tex_size, frac_size * tex_size)
		_canvas._ci.draw_texture_rect_region(ref.texture, crop_r, src, Color(1.0, 1.0, 1.0, ref.opacity))
	_canvas._ci.draw_rect(crop_r, ThemeProvider.COLOR_VERTEX_HOVER, false, 2.0)
