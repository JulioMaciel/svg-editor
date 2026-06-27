extends "res://tests/framework/node_test_case.gd"
## CanvasView: view-state logic (zoom clamps & changes; document/selection injection is safe).
## Pixel rendering is verified by running the EXE, not headlessly (dummy renderer draws nothing).


func test_zoom_in_increases_and_clamps() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.get_zoom(), 1.0)
	c.zoom_at(Vector2(100, 100), 1.5)
	assert_gt(c.get_zoom(), 1.0)
	for _i in 30:
		c.zoom_at(Vector2(100, 100), 2.0)
	assert_lt(c.get_zoom(), 8.01)  # MAX_ZOOM


func test_zoom_out_clamps_to_min() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	for _i in 30:
		c.zoom_at(Vector2(100, 100), 0.5)
	assert_gt(c.get_zoom(), 0.19)  # MIN_ZOOM


func test_hover_re_picks_on_sub_cell_motion() -> void:
	# Regression: proximity hover must re-pick on every motion, not only when the snapped cell
	# changes — the pick tolerance is finer than a cell, so within-cell movement toward an edge
	# was being missed. cursor_moved stays cell-granular (for the status bar).
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var hovers: Array[Vector2i] = []
	var cell_moves: Array[Vector2i] = []
	c.pointer_hovered.connect(func(_cell: Vector2i) -> void: hovers.append(_cell))
	c.cursor_moved.connect(func(_cell: Vector2i) -> void: cell_moves.append(_cell))
	var m1 := InputEventMouseMotion.new()
	m1.position = Vector2(100, 100)
	c._handle_motion(m1)
	var m2 := InputEventMouseMotion.new()
	m2.position = Vector2(103, 102)  # a few px away — same grid cell (2,2) at the default view
	c._handle_motion(m2)
	assert_eq(hovers.size(), 2)      # hover re-picks on both motions
	assert_eq(cell_moves.size(), 1)  # but the cell only changed once
	assert_eq(hovers[0], hovers[1])  # ...and both motions are in the same cell


func test_tiling_preview_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_tiling_preview())
	assert_true(c.toggle_tiling_preview())   # returns the new state
	assert_true(c.is_tiling_preview())
	assert_false(c.toggle_tiling_preview())
	assert_false(c.is_tiling_preview())


func test_mirror_axis_visibility_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_mirror_axis())
	c.set_mirror_axis(true, true, 16)
	assert_true(c.is_mirror_axis())
	c.set_mirror_axis(false, true, 16)
	assert_false(c.is_mirror_axis())


func test_set_document_is_safe_to_replace() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_document(AssetDocument.new())  # reconnects 'changed' without leaking the old one
	c.set_selection(SelectionModel.new())
	assert_eq(c.cursor_cell(), Vector2i.ZERO)


func test_set_base_cell_px_rescales_cell_to_screen() -> void:
	# Settings-driven zoom base (canvas_cell_px): changing it must rescale the grid<->screen mapping.
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var before := c.view_cell_to_screen(Vector2i(2, 0))
	c.set_base_cell_px(CanvasView.BASE_CELL_PX * 2.0)
	var after := c.view_cell_to_screen(Vector2i(2, 0))
	assert_gt(after.x, before.x)
