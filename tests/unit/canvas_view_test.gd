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
	assert_gt(c.get_zoom(), 0.0009)  # MIN_ZOOM


func test_set_zoom_is_direct_and_clamped() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_zoom(0.5)
	assert_eq(c.get_zoom(), 0.5)
	c.set_zoom(100.0)
	assert_eq(c.get_zoom(), 8.0)  # MAX_ZOOM
	c.set_zoom(0.0000001)
	assert_eq(c.get_zoom(), 0.001)  # MIN_ZOOM


func test_wheel_zooms_when_no_shape_preview() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var scrolled := [false]
	c.pointer_scrolled.connect(func(_d: int) -> void: scrolled[0] = true)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_gt(c.get_zoom(), before)
	assert_false(scrolled[0])


func test_ctrl_wheel_up_requests_grid_scale_up_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.grid_scale_requested.connect(func(up: bool) -> void: got.append(up))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.ctrl_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [true])
	assert_eq(c.get_zoom(), before)


func test_ctrl_wheel_down_requests_grid_scale_down_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.grid_scale_requested.connect(func(up: bool) -> void: got.append(up))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_DOWN
	mb.pressed = true
	mb.ctrl_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [false])
	assert_eq(c.get_zoom(), before)


func test_alt_wheel_up_requests_decimal_grid_show_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.decimal_grid_requested.connect(func(show: bool) -> void: got.append(show))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [true])
	assert_eq(c.get_zoom(), before)


func test_alt_wheel_down_requests_decimal_grid_hide_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.decimal_grid_requested.connect(func(show: bool) -> void: got.append(show))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_DOWN
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [false])
	assert_eq(c.get_zoom(), before)


func test_alt_wheel_defers_to_dup_scale_preview_fine_step() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var face: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_dup_scale_preview([face], [], TopologyOps.ScaleMode.UNIFORM)
	var got: Array[bool] = []
	c.decimal_grid_requested.connect(func(show: bool) -> void: got.append(show))
	var deltas: Array[int] = []
	c.pointer_scrolled.connect(func(d: int) -> void: deltas.append(d))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	c._handle_button(mb)
	assert_empty(got)
	assert_eq(deltas, [1])


func test_wheel_emits_pointer_scrolled_when_shape_preview_active() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_shape_preview([Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)])
	var deltas: Array[int] = []
	c.pointer_scrolled.connect(func(d: int) -> void: deltas.append(d))
	var before := c.get_zoom()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_WHEEL_UP
	up.pressed = true
	c._handle_button(up)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	down.pressed = true
	c._handle_button(down)
	assert_eq(deltas, [1, -1])
	assert_eq(c.get_zoom(), before)  # zoom untouched while previewing


func test_center_pan_centers_grid_in_host_size() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(0.5)  # grid_px = 32 * 24 * 0.5 = 384
	c.center_pan(Vector2(784, 984))  # (784-384)/2=200, (984-384)/2=300
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), Vector2(200, 300))


func test_resize_self_heals_fit_without_a_signal() -> void:
	# Regression: fitting used to be driven by the HOST's `resized` signal, which could fire
	# before this control's own anchor-propagated resize had landed — a stale `size` read there
	# desynced pan from zoom badly enough to park the grid off-screen. Reacting to this control's
	# OWN NOTIFICATION_RESIZED has no such race: `size` is already current by the time it fires.
	var host := Control.new()
	host.size = Vector2(100, 100)
	_mount(host)
	var c := CanvasView.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(c)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	host.size = Vector2(784, 984)  # resizes c via its full-rect anchors -> NOTIFICATION_RESIZED
	assert_eq(c.get_zoom(), 784.0 / (32.0 * 24.0))
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), Vector2(0, 100))  # (784-784)/2=0, (984-784)/2=100


## Regression guard for the infinite-canvas split: fit_to_available used to always refit; now it
## must no-op for a freeform (tile_period<=0) doc so a window resize never yanks its pan/zoom.
func test_fit_to_available_no_ops_for_freeform_doc() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())  # tile_period defaults to 0 (freeform)
	c.set_base_cell_px(24.0)
	c.set_zoom(0.75)
	var origin_before := c.view_cell_to_screen(Vector2i.ZERO)
	c.fit_to_available(Vector2(784, 984))
	assert_eq(c.get_zoom(), 0.75)
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), origin_before)


## frame_default_view is the one-time initial-framing counterpart to fit_to_available's continuous
## resize self-heal — a freeform doc has no "whole extent" to fit, so it centers on the doc's content
## bounding box (ExportBounds.compute) instead. An empty doc falls back to ExportBounds'
## Rect2i(0,0,1,1), i.e. content-bbox center (0.5,0.5), not raw origin (0,0).
func test_frame_default_view_centers_empty_content_bbox_for_freeform_doc() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_base_cell_px(24.0)
	c.frame_default_view(Vector2(784, 984))
	assert_eq(c.get_zoom(), 784.0 / (CanvasView.DEFAULT_INFINITE_VIEW_CELLS * 24.0))
	# unit = 24 * (784/768) = 24.5; center cell (0.5,0.5) -> pan offset (12.25,12.25) off host center
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), Vector2(379.75, 479.75))


## With real geometry, the freeform framing centers on the actual content bbox AND fits zoom to its
## actual extent (not the empty-doc nominal fallback) -- an off-origin, small drawing must open
## framed tightly on itself, not on empty space around (0,0) at some unrelated fixed zoom.
func test_frame_default_view_centers_real_geometry_bbox_for_freeform_doc() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(10, 10))
	doc.vertices.add(Vector2i(14, 14))  # ExportBounds pads by 1 cell -> Rect2i(9,9,6,6), center (12,12)
	c.frame_default_view(Vector2(784, 984))
	assert_eq(c.get_zoom(), 784.0 / (6.0 * 24.0))  # fit to the content bbox's own 6-cell extent
	assert_eq(c.view_cell_to_screen(Vector2i(12, 12)), Vector2(392, 492))  # content-bbox center at host center


## A large freeform asset (bigger than the empty-doc nominal DEFAULT_INFINITE_VIEW_CELLS span) must
## zoom out further than that nominal default to actually fit -- the bug this whole feature fixes:
## every freeform doc used to open at the same fixed zoom regardless of real asset size.
func test_frame_default_view_zooms_out_for_large_freeform_content() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(0, 0))
	doc.vertices.add(Vector2i(100, 100))  # padded bbox extent (101) far exceeds the 32-cell nominal
	c.frame_default_view(Vector2(784, 984))
	assert_lt(c.get_zoom(), 784.0 / (CanvasView.DEFAULT_INFINITE_VIEW_CELLS * 24.0))


## Non-square content (e.g. a 70-wide x 87-tall asset -- the reported bug) must fit BOTH axes
## independently, not pair content's largest dimension against host's smallest one: that earlier
## formula only worked by coincidence for square content and under/over-filled one axis otherwise.
func test_frame_default_view_contains_non_square_content_both_axes() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(0, 0))
	doc.vertices.add(Vector2i(85, 68))  # padded bbox -> 87 wide x 70 tall
	c.frame_default_view(Vector2(1000, 700))
	# contain-fit: the tighter axis (height here) sets zoom; the old mismatched-axis formula gave
	# 700.0 / (87.0 * 24.0) instead, under-filling both axes.
	assert_eq(c.get_zoom(), 700.0 / (70.0 * 24.0))
	var content_w := 87.0 * c.get_zoom() * 24.0
	var content_h := 70.0 * c.get_zoom() * 24.0
	assert_true(content_w <= 1000.0 + 0.01)
	assert_true(content_h <= 700.0 + 0.01)
	assert_true(is_equal_approx(content_h, 700.0))  # exactly fills the binding (height) axis


## A visible reference image (tracing guide, excluded from ExportBounds since it's never exported)
## can be bigger than the vector art traced from it so far -- the initial framing must still cover
## it, not just the art, or the reference visibly overflows the viewport (the reported bug: canvas
## 70x87 but reference 125.3x172.1).
func test_frame_default_view_unions_content_with_visible_reference() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(0, 0))
	doc.vertices.add(Vector2i(68, 85))  # padded content bbox -> 70x87
	doc.reference.png_b64 = "x"  # any non-empty string marks the reference "set" (is_empty() checks only this)
	doc.reference.visible = true
	doc.reference.rect = Rect2(Vector2(-20, -20), Vector2(125.3, 172.1))  # bigger than content -- must dominate the fit
	c.frame_default_view(Vector2(1500, 1050))  # generous host so the fit stays clear of the MIN_ZOOM clamp
	var union: Rect2 = Rect2(ExportBounds.compute(doc)).merge(doc.reference.rect)
	var expected_zoom: float = minf(1500.0 / (union.size.x * 24.0), 1050.0 / (union.size.y * 24.0))
	assert_eq(c.get_zoom(), expected_zoom)
	# the reference itself must actually fit inside the viewport at this zoom, not just the art
	assert_true(doc.reference.rect.size.x * c.get_zoom() * 24.0 <= 1500.0 + 0.01)
	assert_true(doc.reference.rect.size.y * c.get_zoom() * 24.0 <= 1050.0 + 0.01)


## A hidden reference (visible == false) must not affect the framing at all.
func test_frame_default_view_ignores_hidden_reference() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(0, 0))
	doc.vertices.add(Vector2i(68, 85))
	doc.reference.png_b64 = "x"
	doc.reference.visible = false
	doc.reference.rect = Rect2(Vector2(-20, -20), Vector2(125.3, 172.1))
	c.frame_default_view(Vector2(1000, 700))
	var content := Rect2(ExportBounds.compute(doc))
	var expected_zoom: float = minf(1000.0 / (content.size.x * 24.0), 700.0 / (content.size.y * 24.0))
	assert_eq(c.get_zoom(), expected_zoom)


## A bounded (tile_period>0) doc has a real "whole extent" — frame_default_view just delegates to
## fit_to_available for it, same numbers as the resize self-heal regression above.
func test_frame_default_view_fits_bounded_doc_like_fit_to_available() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.frame_default_view(Vector2(784, 984))
	assert_eq(c.get_zoom(), 784.0 / (32.0 * 24.0))
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), Vector2(0, 100))


## center_on_content is the manual "Center View" toolbar action: pan-only, current zoom untouched.
func test_center_on_content_recenters_pan_only_keeping_zoom() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(10, 10))
	doc.vertices.add(Vector2i(14, 14))  # content-bbox center (12,12), see test above
	c.set_zoom(1.0)
	c.center_on_content(Vector2(784, 984))
	assert_eq(c.get_zoom(), 1.0)  # zoom untouched
	assert_eq(c.view_cell_to_screen(Vector2i(12, 12)), Vector2(392, 492))


## For a bounded doc, ExportBounds.compute returns the exact [0,tile_period]^2 square -- so
## center_on_content must land on the exact same pixel as the existing center_pan/fit_to_available
## whole-grid centering (empirical equivalence, not just claimed).
func test_center_on_content_matches_center_pan_for_bounded_doc() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(0.5)
	c.center_on_content(Vector2(784, 984))
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), Vector2(200, 300))  # same as test_center_pan_centers_grid_in_host_size


func test_center_on_content_safe_without_document() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.center_on_content(Vector2(784, 984))  # no set_document -- must no-op, not crash
	assert_true(true)


func test_visible_world_rect_matches_pan_zoom() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	c.set_document(AssetDocument.new())
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)
	# pan defaults to (60,60); unit = 24*1 = 24 -> world origin at screen 0 is (0-60)/24 = -2.5
	var rect := c.view_visible_world_rect()
	assert_eq(rect.position, Vector2(-2.5, -2.5))
	assert_eq(rect.size, Vector2(10.0, 10.0))  # 240/24 = 10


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


func test_set_hover_preview_populates_and_clear_resets() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_hover_preview({"vertices": [1, 2], "edges": [5], "faces": [9]})
	assert_true(c._hover_preview_v.has(1))
	assert_true(c._hover_preview_v.has(2))
	assert_true(c._hover_preview_e.has(5))
	assert_true(c._hover_preview_f.has(9))
	c.clear_hover_preview()
	assert_true(c._hover_preview_v.is_empty())
	assert_true(c._hover_preview_e.is_empty())
	assert_true(c._hover_preview_f.is_empty())


func test_set_hover_preview_replaces_previous_contents() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_hover_preview({"vertices": [1], "edges": [], "faces": []})
	c.set_hover_preview({"vertices": [2], "edges": [], "faces": []})
	assert_false(c._hover_preview_v.has(1))
	assert_true(c._hover_preview_v.has(2))


func test_tiling_preview_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_tiling_preview())
	assert_true(c.toggle_tiling_preview())   # returns the new state
	assert_true(c.is_tiling_preview())
	assert_false(c.toggle_tiling_preview())
	assert_false(c.is_tiling_preview())


## pick_at_cursor_mode_scoped is a no-op (always NONE) with no active edit focus/selection -- the
## unrestricted pick_at_cursor_mode already covers that case, so EditTool._pick() only needs the
## scoped pass to actually do something once something is focused/selected.
func test_pick_at_cursor_mode_scoped_is_none_without_focus_or_selection() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	doc.vertices.add(Vector2i(1, 0))
	c.set_cursor_for_test(c.view_cell_to_screen(Vector2i(1, 0)))
	assert_eq(c.pick_at_cursor_mode(EditTool.Mode.VERTEX)["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(c.pick_at_cursor_mode_scoped(EditTool.Mode.VERTEX)["kind"], Picker.NONE)


## Once a shape is focused, the scoped pick finds its own vertex directly (mirrors the underlying
## Picker.allow-predicate behavior tested in picker_test.gd, through the CanvasView entry point).
func test_pick_at_cursor_mode_scoped_finds_focused_vertex() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v := doc.vertices.add(Vector2i(1, 0))
	c.set_edit_focus([v])
	c.set_cursor_for_test(c.view_cell_to_screen(Vector2i(1, 0)))
	var hit := c.pick_at_cursor_mode_scoped(EditTool.Mode.VERTEX)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], v)


func test_tile_grid_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_tile_grid())
	c.set_tile_grid(true, 16)
	assert_true(c.is_tile_grid())
	assert_eq(c.tile_grid_scale(), 16)
	c.set_tile_grid(false, 16)
	assert_false(c.is_tile_grid())


func test_view_option_prefs_toggle() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_true(c.is_pref_grid())
	assert_true(c.is_pref_edges())
	assert_true(c.is_pref_curve_handles())
	assert_false(c.is_pref_vertices())
	c.set_pref_grid(false)
	c.set_pref_edges(false)
	c.set_pref_curve_handles(false)
	c.set_pref_vertices(true)
	assert_false(c.is_pref_grid())
	assert_false(c.is_pref_edges())
	assert_false(c.is_pref_curve_handles())
	assert_true(c.is_pref_vertices())


func test_pref_decimal_grid_toggle() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_pref_decimal_grid())
	c.set_pref_decimal_grid(true)
	assert_true(c.is_pref_decimal_grid())
	c.set_pref_decimal_grid(false)
	assert_false(c.is_pref_decimal_grid())


func test_vertices_visible_is_and_gated() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	# Default: tool-driven show_vertices is true, but the View Options pref defaults off.
	assert_false(c.vertices_visible())
	c.set_pref_vertices(true)
	assert_true(c.vertices_visible())
	c.set_show_vertices(false)
	assert_false(c.vertices_visible())
	c.set_show_vertices(true)
	assert_true(c.vertices_visible())
	c.set_pref_vertices(false)
	assert_false(c.vertices_visible())


## Edges are the asset's actual outline, not a pure editing affordance like vertex handles — unlike
## vertices_visible()'s AND-gate, edges_visible() has no tool-driven half: it's on regardless of
## mode, only the manual View Options "Edges" pref can hide it.
func test_edges_visible_follows_pref_only() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_true(c.edges_visible())   # default: pref is on
	c.set_pref_edges(false)
	assert_false(c.edges_visible())
	c.set_pref_edges(true)
	assert_true(c.edges_visible())


## An off-grid edge's real stroke must stay put outside Edge/Curve mode -- the muted read-only
## "locked" tint is only actionable from those two modes (set_show_edge_readonly_tint, driven by
## editor_shell._refresh_tool_ui), so elsewhere it would just repaint a normal-looking edge for a
## reason the user can't act on from that mode. Real bug this guards: a "head" shape's boundary
## edges with a genuine opaque black stroke rendered permanently grey/slate regardless of the
## active tool because two of its vertices happened to sit at a half-cell x (40.5), deliberately
## placed off-grid for symmetry -- see DEVLOG.
func test_off_grid_edge_readonly_tint_only_shows_in_edge_or_curve_mode() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2(0.5, 0.0))  # off-grid
	var v2 := doc.vertices.add(Vector2(4.0, 0.0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1.0)
	# Default (no tool/mode active): real black stroke, not the readonly tint.
	var style := c.view_resolved_edge_style(eid, false, false)
	assert_eq(Color(style["color"]), Color.BLACK)
	c.set_show_edge_readonly_tint(true)
	style = c.view_resolved_edge_style(eid, false, false)
	assert_eq(Color(style["color"]), ThemeProvider.COLOR_EDGE_READONLY)
	c.set_show_edge_readonly_tint(false)
	style = c.view_resolved_edge_style(eid, false, false)
	assert_eq(Color(style["color"]), Color.BLACK)


func test_line_preview_set_and_clear() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.has_line_preview())
	c.set_line_preview([Vector2i(0, 0), Vector2i(1, 0)], Vector2i(1, 1))
	assert_true(c.has_line_preview())
	c.clear_line_preview()
	assert_false(c.has_line_preview())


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


func test_screen_to_world_round_trips_cell_to_screen() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var screen := c.view_cell_to_screen(Vector2i(5, 3))
	var world := c.view_screen_to_world(screen)
	assert_eq(Vector2i(roundi(world.x), roundi(world.y)), Vector2i(5, 3))


func test_set_texture_resolver_is_safe_to_call() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var baker := TextureBaker.new()
	_mount(baker)
	c.set_texture_resolver(TextureLibrary.new(), baker)
	c.set_texture_resolver(null, null)  # safe to clear too
	assert_true(true)


func test_set_gradient_baker_is_safe_to_call() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_gradient_baker(GradientBaker.new())
	c.set_gradient_baker(null)  # safe to clear too
	assert_true(true)


func test_gradient_handles_set_and_clear() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.gradient_handle_face_id(), -1)
	c.set_gradient_handles(3)
	assert_eq(c.gradient_handle_face_id(), 3)
	c.clear_gradient_handles()
	assert_eq(c.gradient_handle_face_id(), -1)


func test_edit_scope_focus_restricts_to_focused_vertices() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_a, Color.BLACK, 1)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_b, Color.BLACK, 1)
	c.set_edit_focus([v1, v2])  # as if layer_a's row were selected in the Layers panel
	assert_true(c._vertex_in_edit_scope(v1))
	assert_false(c._vertex_in_edit_scope(v3))
	c.set_edit_focus([v3, v4])  # switching the panel selection to layer_b instead
	assert_false(c._vertex_in_edit_scope(v1))
	assert_true(c._vertex_in_edit_scope(v3))


func test_edit_scope_empty_focus_is_unrestricted() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_id, Color.BLACK, 1)
	assert_true(c._vertex_in_edit_scope(v1))  # nothing selected in the Layers panel -- no restriction


## A real selection is additive (union), never a replacement -- it must not hide the rest of a
## focused shape/layer's own handles. See DEVLOG 2026-08-02 (5): a prior version of this scoping
## made ANY non-empty selection override the focused shape entirely, so selecting even one of the
## focused shape's own vertices (e.g. to drag it) hid every other handle on that same shape.
func test_edit_scope_selection_adds_to_focused_shape_without_hiding_it() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_id, Color.BLACK, 1)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_id, Color.BLACK, 1)
	c.set_edit_focus([v1, v2])
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.VERTEX, v1)  # select one of the focused shape's own vertices, e.g. to drag it
	assert_true(c._vertex_in_edit_scope(v1))
	assert_true(c._vertex_in_edit_scope(v2))  # sibling handle stays visible -- union, not override
	assert_false(c._vertex_in_edit_scope(v3))  # still outside the focused shape


func test_edit_scope_selection_outside_focused_shape_also_shows() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_id, Color.BLACK, 1)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_id, Color.BLACK, 1)
	c.set_edit_focus([v1, v2])
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.VERTEX, v3)  # selected via a Layers panel "Select ..." action elsewhere
	assert_true(c._vertex_in_edit_scope(v1))  # focused shape still shows
	assert_true(c._vertex_in_edit_scope(v3))  # union: the separately-selected vertex shows too


func test_clear_edit_focus_restores_unrestricted_scope() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_a, Color.BLACK, 1)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_b, Color.BLACK, 1)
	c.set_edit_focus([v1, v2])
	c.clear_edit_focus()  # as if nothing is selected in the Layers panel anymore
	assert_true(c._vertex_in_edit_scope(v1))
	assert_true(c._vertex_in_edit_scope(v3))  # unrestricted -- both layers show


func test_is_in_edit_scope_edge_and_face_restricted_by_focus() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED, Color.BLACK, 2)
	var eid_a: int = TopologyOps.boundary_edge_ids(doc, fid_a)[0]
	var eid_b: int = TopologyOps.boundary_edge_ids(doc, fid_b)[0]
	var comp_a := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts_a: Array[int] = []
	for v in comp_a["vertices"]:
		verts_a.append(int(v))
	c.set_edit_focus(verts_a)  # as if layer_a's shape were the only thing selected in the panel
	assert_true(c.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_a))
	assert_false(c.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_b))
	assert_true(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid_a))
	assert_false(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))


func test_is_in_edit_scope_focused_shape_excludes_sibling_on_same_layer() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_id, Color.RED, Color.BLACK, 2)
	var eid_b: int = TopologyOps.boundary_edge_ids(doc, fid_b)[0]
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	c.set_edit_focus(verts)
	assert_true(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid_a))
	assert_false(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))
	assert_false(c.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_b))


func test_is_in_edit_scope_real_selection_shows_even_outside_focus() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED, Color.BLACK, 2)
	var comp_a := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts_a: Array[int] = []
	for v in comp_a["vertices"]:
		verts_a.append(int(v))
	c.set_edit_focus(verts_a)
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.FACE, fid_b)
	assert_true(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))  # explicitly selected -- union includes it too


func test_is_in_edit_scope_selecting_one_edge_of_focused_shape_keeps_siblings_in_scope() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED, Color.BLACK, 2)
	var boundary: Array[int] = TopologyOps.boundary_edge_ids(doc, fid)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	c.set_edit_focus(verts)
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.EDGE, boundary[0])  # e.g. pressing one edge to drag it
	for eid in boundary:
		assert_true(c.is_in_edit_scope(SelectionModel.Kind.EDGE, eid))  # every boundary edge stays in scope
	assert_true(c.is_in_edit_scope(SelectionModel.Kind.FACE, fid))


## A default-styled edge (ROUND/ROUND, `EdgeData`'s own default) now DOES need the ribbon path --
## Godot's draw_line/draw_polyline have no cap control at all, so drawing a default-round-capped
## edge via the fast path would silently render it butt-capped, leaving gaps at shared vertices
## between edges meeting at a sharp/reflex angle. See DEVLOG 2026-08-09.
func test_edge_needs_ribbon_true_for_default_round_cap_edge() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	assert_true(c.view_edge_needs_ribbon(eid))


## Only a genuinely butt-capped + miter-joined edge matches what draw_line/draw_polyline already
## render natively (flat-ended abutting quads) -- the one case that can skip the ribbon path.
func test_edge_needs_ribbon_false_for_butt_cap_miter_join_edge() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	assert_false(c.view_edge_needs_ribbon(eid))


## Regression test for the "shape edges not visible in Edge mode" bug (2026-08-09): a fresh
## shape's boundary edges have no real outline (Color.TRANSPARENT stroke, 0 width -- see
## TopologyOps.add_polygon_shape's default) by design, so they render nothing at rest. But
## selecting one in Edge mode used to render nothing too, since the old gate suppressed hover/
## select recolor outright for any edge without a "real" outline -- the only fallback (the
## face-selection overlay) never fires for an individual EDGE-kind selection. Selecting must show
## a real, visible color even though the shape has no outline yet.
func test_selecting_no_outline_edge_shows_visible_color() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.TRANSPARENT, 0.0)
	var style := c.view_resolved_edge_style(eid, true, false)
	var color: Color = style["color"]
	assert_eq(color, ThemeProvider.COLOR_EDGE_SELECTED)
	assert_gt(float(style["width"]), 0.0)
	assert_false(c.view_edge_uses_halo(eid, true, false))  # nothing real to preserve underneath


## Bug fix regression: a selected/hovered edge WITH a real stroke color (e.g. a Line-tool line's
## default solid black) used to fully recolor to the highlight color, hiding the real color of the
## whole line -- the only way to confirm what was selected was to deselect it again. It must now
## draw as a halo (highlight color) with the real color/width still visible on top.
func test_selecting_real_stroke_edge_draws_halo_not_flat_recolor() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 0.1)
	assert_true(c.view_edge_uses_halo(eid, true, false))
	assert_true(c.view_edge_uses_halo(eid, false, true))
	assert_false(c.view_edge_uses_halo(eid, false, false))  # at rest: no highlight pass at all


## Bug fix regression: the halo's extra width used to be a flat "+1px" over the real stroke width,
## so a thick line zoomed in close got a razor-thin ring (imperceptible next to a 30px-wide stroke).
## The margin must grow proportionally with the real stroke's own on-screen width, not stay fixed.
func test_hover_halo_margin_scales_with_stroke_width_not_fixed() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	# Thin line: cheap zoom-independent floor still applies.
	var thin_eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 0.05)
	var thin_margin := float(c.view_resolved_edge_style(thin_eid, false, true)["width"]) - c.view_edge_real_width(thin_eid)
	# Thick line (as if zoomed in close, or just a chunky stroke): margin must scale up with it,
	# not stay pinned at the same tiny floor.
	var thick_eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 3.0)
	var thick_margin := float(c.view_resolved_edge_style(thick_eid, false, true)["width"]) - c.view_edge_real_width(thick_eid)
	assert_gt(thick_margin, thin_margin * 2.0)


## Bug fix regression: hovering/selecting a gradient-stroked edge used to flatten it to a single
## solid color for the whole real-stroke pass -- the gradient must keep painting underneath the
## halo, same as the real color does.
func test_hovering_gradient_edge_keeps_gradient_not_flat_color() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.GREEN, 0.5)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.RED)]
	doc.edges.set_gradient(eid, eg)
	assert_not_null(c.view_edge_effective_gradient(eid, false, true))
	assert_not_null(c.view_edge_effective_gradient(eid, true, false))
	assert_not_null(c.view_edge_effective_gradient(eid, false, false))


## Bug fix regression: EdgeStore.set_gradient resyncs `e.stroke` to the gradient's own first stop
## color (a resolved-cache, see its own comment) -- so a gradient whose first stop is transparent
## (e.g. transparent-in/opaque-middle/transparent-out) left `e.stroke.a == 0.0`, and the old
## `has_real_outline` check read `e.stroke` alone, misjudging the whole edge as outline-less the
## instant it was selected/hovered -- it fell back to that transparent flat `e.stroke` instead of
## drawing the gradient at all, rendering fully invisible even though the gradient itself has real
## opaque color in the middle. `has_real_outline` must count a gradient edge as real regardless of
## its first stop's own alpha.
func test_selecting_gradient_edge_with_transparent_first_stop_still_shows_gradient() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 0.5)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color(0.0, 0.0, 0.0, 0.0)), FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(eid, eg)
	assert_lt(doc.edges.get_edge(eid).stroke.a, 0.001)  # resynced to the transparent first stop
	assert_not_null(c.view_edge_effective_gradient(eid, true, false))
	assert_not_null(c.view_edge_effective_gradient(eid, false, true))
	assert_not_null(c.view_edge_effective_gradient(eid, false, false))
	assert_true(c.view_edge_uses_halo(eid, true, false))


## --- Edge stroke gradient rendering --------------------------------------------------------


## Bug fix regression (2026-08-14): coloring used to project onto one FIXED axis computed once at
## the edge's own midpoint -- fine for a roughly-straight edge, but on a strongly bowed one, points
## far from the midpoint (even ones sitting exactly ON the centerline) picked up whatever t that
## single infinite-line projection happened to give them, smearing the gradient length-wise along
## the whole bend instead of banding across the stroke's own width everywhere. Coloring is now purely
## LOCAL: nearest-point-on-centerline + perpendicular offset there, so any point on the centerline
## itself always reads as the middle stop, no matter how far along a bend it sits.
func test_cross_track_t_follows_a_bent_centerline_not_a_single_axis() -> void:
	var c := CanvasView.new()
	_mount(c)
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	assert_lt(absf(c.view_edge_gradient_cross_track_t(Vector2(5, 0), centerline, 4.0) - 0.5), 0.001)
	assert_lt(absf(c.view_edge_gradient_cross_track_t(Vector2(10, 9), centerline, 4.0) - 0.5), 0.001)


func test_cross_track_t_offset_perpendicular_to_local_segment() -> void:
	var c := CanvasView.new()
	_mount(c)
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	assert_gt(c.view_edge_gradient_cross_track_t(Vector2(5, 2), centerline, 4.0), 0.9)
	assert_lt(c.view_edge_gradient_cross_track_t(Vector2(5, -2), centerline, 4.0), 0.1)


func test_view_edge_gradient_colors_clamps_beyond_half_width() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var pts := PackedVector2Array([Vector2(5, -20), Vector2(5, 20)])  # far beyond half-width on either side
	var colors := c.view_edge_gradient_colors(pts, eg, centerline, 4.0)
	assert_eq(colors[0], Color.RED)
	assert_eq(colors[1], Color.BLUE)


func test_view_edge_gradient_colors_degenerate_centerline_falls_back_to_midpoint() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var colors := c.view_edge_gradient_colors(PackedVector2Array([Vector2(5, 5)]), eg, PackedVector2Array([Vector2(5, 5)]), 4.0)
	var col := colors[0]
	assert_lt(absf(col.r - 0.5), 0.01)
	assert_lt(absf(col.g - 0.0), 0.01)
	assert_lt(absf(col.b - 0.5), 0.01)


## --- EdgeGradient.tip_fade (Butt-cap-only radial corner fade) ----------------------------------


func test_dist_to_nearest_corner_picks_the_closer_end_for_a_point_on_the_line() -> void:
	var c := CanvasView.new()
	_mount(c)
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	assert_eq(c.view_edge_gradient_dist_to_nearest_corner(Vector2(2, 0), centerline), 2.0)
	assert_eq(c.view_edge_gradient_dist_to_nearest_corner(Vector2(8, 0), centerline), 2.0)
	assert_eq(c.view_edge_gradient_dist_to_nearest_corner(Vector2(5, 0), centerline), 5.0)


## The key difference from an arc-length metric: a point sitting OFF the centerline (e.g. a rail
## point, offset sideways by the stroke's own half-width) is genuinely CLOSER (straight-line) to the
## corner vertex than its arc-length-projected position would suggest -- this is what makes the
## fade's iso-contours circular instead of flat horizontal bands (see _edge_gradient_colors' own doc
## comment for the visual bug this fixes).
func test_dist_to_nearest_corner_is_euclidean_not_arc_length_for_an_off_axis_point() -> void:
	var c := CanvasView.new()
	_mount(c)
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	# 3-4-5 triangle: straight-line distance to (0,0) is 5, but an arc-length metric would have
	# projected this point onto the line at x=3 (a shorter, and different, arc-length-only distance).
	assert_eq(c.view_edge_gradient_dist_to_nearest_corner(Vector2(3, 4), centerline), 5.0)


func test_tip_fade_off_leaves_a_straight_edge_uniform_along_its_length() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	# Same cross-track offset (y=2, half-width 2 -> t=1.0) at both a corner and the middle -- with
	# tip_fade off, both must land on the exact same color (no length-wise variation at all).
	var colors := c.view_edge_gradient_colors(
		PackedVector2Array([Vector2(0, 2), Vector2(5, 2), Vector2(10, 2)]), eg, centerline, 4.0)
	assert_eq(colors[0], colors[1])
	assert_eq(colors[1], colors[2])


## Regression coverage for the requested feature: a Butt cap's bare sharp corners show no length-
## wise variation at all (see the test above) -- `tip_fade` blends them toward the gradient's own
## first stop, fading back to the normal cross-track band within `TIP_FADE_WIDTH_RATIO * width_px`
## of each end, so a corner point differs from the same cross-track offset at the middle.
func test_tip_fade_on_blends_corner_toward_first_stop_but_leaves_middle_untouched() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])  # long enough the middle sits well outside the fade region
	# Both points sit exactly ON the centerline (cross_t = 0.5, the gradient's own middle sample) --
	# isolates the length-wise fade from any cross-track difference.
	var colors := c.view_edge_gradient_colors(
		PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]), eg, centerline, 4.0)  # corner vs. middle
	assert_eq(colors[0], Color.WHITE)  # right at the corner: fully faded to the first stop
	assert_eq(colors[1], eg.to_gradient().sample(0.5))  # untouched, well outside the fade region


## Regression coverage for the "witch hat" bug: with an arc-length metric, a rail point sitting at
## the SAME arc-length as the corner (0) used to fade exactly as much as the corner itself, giving
## the fade flat horizontal iso-lines across the whole width at each length step -- a radial glow
## should NOT fully fade a point that's actually far from the vertex in straight-line terms, even at
## arc-length 0. Half-width (2.0) here exactly equals fade_len (width_px(4.0) * 0.5), so this rail
## point sits precisely on the glow's own edge -- fully unfaded, unlike the dead-center point above.
func test_tip_fade_does_not_fade_a_rail_point_far_from_the_vertex_even_at_the_same_arc_length() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	eg.tip_fade = true
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])
	var color := c.view_edge_gradient_colors(PackedVector2Array([Vector2(0, 2)]), eg, centerline, 4.0)[0]
	var unfaded_t := c.view_edge_gradient_cross_track_t(Vector2(0, 2), centerline, 4.0)
	assert_eq(color, eg.to_gradient().sample(unfaded_t))


## Regression: a short, wide edge (length only ~4x its own width) turned solid white the instant
## tip_fade was enabled -- StrokeRibbon.build_strip on a straight 2-point centerline produces a
## ribbon with only its two endpoint rows, both of which _edge_gradient_colors correctly colors
## fully toward the tip color (both really are exactly at distance 0 from an end); the GPU then
## linearly interpolates vertex color between those two all-tip-colored rows across the WHOLE
## stroke, not just its ends. `_subdivide_for_tip_fade` inserts a genuine "still normal" vertex at
## the fade boundary so the interpolation stays confined to the fade region itself.
func test_tip_fade_steps_scales_with_fade_length_clamped_to_range() -> void:
	var c := CanvasView.new()
	_mount(c)
	assert_eq(c.view_tip_fade_steps(3.0), 2)  # ceili(3/3)=1, clamped up to the MIN
	assert_eq(c.view_tip_fade_steps(6.0), 2)
	assert_eq(c.view_tip_fade_steps(9.0), 3)
	assert_eq(c.view_tip_fade_steps(1000.0), 24)  # clamped to the MAX


## A single boundary vertex per end (the first version of this fix) stopped the whole stroke from
## turning solid the tip color, but a straight 2-point base still only got ONE quad spanning the
## entire fade region -- the GPU's linear interpolation across that one quad reads as a sharp
## diagonal facet/wedge, not a smooth fade (reported: Butt cap + Fade Corners showed hard diagonal
## lines). `_tip_fade_steps` scales the subdivision count with the fade region's own length so
## multiple quads approximate a smooth blend instead.
func test_subdivide_for_tip_fade_inserts_multiple_points_scaled_to_fade_length() -> void:
	var c := CanvasView.new()
	_mount(c)
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 100)])
	var out := c.view_subdivide_for_tip_fade(pts, 10.0)  # _tip_fade_steps(10.0) == 4
	assert_eq(out.size(), 10)  # 2 original endpoints + 4 new points per end
	assert_eq(out[0], Vector2(0, 0))
	assert_eq(out[out.size() - 1], Vector2(0, 100))
	assert_eq(out[1], Vector2(0, 2.5))  # 10 * 1/4, first step nearest the start
	assert_eq(out[4], Vector2(0, 10))  # the fade boundary itself, nearest the start
	assert_eq(out[5], Vector2(0, 90))  # the fade boundary itself, nearest the end (mirrors out[4])
	assert_eq(out[out.size() - 2], Vector2(0, 97.5))  # first step nearest the end (mirrors out[1])
	for i in out.size() - 1:
		assert_gt(out[i + 1].y, out[i].y)  # strictly increasing arc-length order, no duplicates


func test_subdivide_for_tip_fade_noop_when_distance_is_zero() -> void:
	var c := CanvasView.new()
	_mount(c)
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 100)])
	assert_eq(c.view_subdivide_for_tip_fade(pts, 0.0), pts)


## Fade distance right at an existing endpoint -- no new vertex needed, would be a degenerate
## zero-length quad.
func test_subdivide_for_tip_fade_skips_insert_when_already_at_a_vertex() -> void:
	var c := CanvasView.new()
	_mount(c)
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 100)])
	var out := c.view_subdivide_for_tip_fade(pts, 0.005)  # within the 0.01px tolerance of vertex 0
	assert_eq(out.size(), 2)


## A very short edge where the two fade regions overlap -- every insertion still lands at its own
## correct arc-length position, in strictly sorted order, regardless of which end it was computed
## from or which order the two independent per-step inserts ran in.
func test_subdivide_for_tip_fade_handles_overlapping_fade_regions_on_a_short_edge() -> void:
	var c := CanvasView.new()
	_mount(c)
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 10)])
	var out := c.view_subdivide_for_tip_fade(pts, 8.0)  # 2*8=16 > total length 10 -- regions overlap
	assert_eq(out[0], Vector2(0, 0))
	assert_eq(out[out.size() - 1], Vector2(0, 10))
	assert_gt(out.size(), 2)  # real subdivision happened
	for i in out.size() - 1:
		assert_gt(out[i + 1].y, out[i].y)  # still strictly sorted despite the overlap


## Regression: a round cap's fan used to color each point via `_edge_gradient_colors`' whole-
## centerline nearest-point SEARCH -- correct for BODY points, but a cap point sits entirely OUTSIDE
## the centerline's own span (always exactly `width_px/2` from the endpoint), so on a tightly-bowed
## curve where an earlier segment of the SAME edge's own bend swings closer to a cap point than the
## endpoint itself, the search silently flipped which segment "wins" partway across the fan -- a
## hard-edged wedge cut into what should be a smoothly curved cap (reported bug, screenshot). Fixed
## by anchoring every cap point to its own LOCAL frame (`anchor`+`tangent`, no search at all) via
## `_cap_gradient_colors` -- these three tests cover that function directly.
func test_cap_gradient_colors_matches_body_cross_track_at_rail_junction() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var centerline := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var rail_point := Vector2(10, 2)  # end rail point, half-width 2 (width_px 4)
	var body_color := c.view_edge_gradient_colors(PackedVector2Array([rail_point]), eg, centerline, 4.0)[0]
	var cap_color := c.view_cap_gradient_colors(PackedVector2Array([rail_point]), eg, Vector2(10, 0), Vector2(1, 0), 4.0)[0]
	assert_eq(cap_color, body_color)


func test_cap_gradient_colors_tip_point_reads_as_middle_stop() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var tip := Vector2(12, 0)  # anchor (10,0) + tangent(1,0) * half(2)
	var col := c.view_cap_gradient_colors(PackedVector2Array([tip]), eg, Vector2(10, 0), Vector2(1, 0), 4.0)[0]
	assert_lt(absf(col.r - 0.5), 0.01)
	assert_lt(absf(col.b - 0.5), 0.01)


## No flip anywhere across the fan's own 180-degree sweep -- each successive angle's color moves the
## same direction as the last (the actual symptom of the old bug was a sharp reversal partway across).
func test_cap_gradient_colors_are_monotonic_across_the_arc() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.BLACK), FaceGradient.Stop.new(1.0, Color.WHITE)]
	var anchor := Vector2(10, 10)
	var half := 4.0
	var pts := PackedVector2Array()
	for s in range(0, 17):
		var theta := deg_to_rad(-90.0 + 180.0 * float(s) / 16.0)
		pts.append(anchor + Vector2(cos(theta), sin(theta)) * half)
	var colors := c.view_cap_gradient_colors(pts, eg, anchor, Vector2(1, 0), half * 2.0)
	for i in colors.size() - 1:
		assert_true(colors[i + 1].r >= colors[i].r - 0.0001)


## Regression: `_draw_gradient_ribbon` passed `strip["start_tangent"]` (StrokeRibbon's own "away
## from the line" cap-extension direction, i.e. backward) straight into `_cap_gradient_colors`,
## which needs the FORWARD travel direction to agree with `_cross_track_t`'s own normal convention
## -- the START cap's fan came out left-right mirrored relative to the body at that end. Only the
## end cap (whose tangent already points forward) was ever covered by
## `test_cap_gradient_colors_matches_body_cross_track_at_rail_junction` above; this test exercises
## the real caller (`view_gradient_ribbon_batch`, the actual `_draw_gradient_ribbon` assembly) on a
## BENT base so the start and end tangents genuinely differ -- a sign error here would have shown up
## as a color mismatch right at the start rail junction.
func test_gradient_ribbon_start_cap_matches_body_at_rail_junction() -> void:
	var c := CanvasView.new()
	_mount(c)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var base := PackedVector2Array([Vector2(0, 10), Vector2(10, 10), Vector2(10, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.MITER)
	var batch := c.view_gradient_ribbon_batch(strip, eg, base, 4.0)
	var verts: PackedVector2Array = batch["verts"]
	var colors: PackedColorArray = batch["colors"]
	for rail_point in [(strip["left"] as PackedVector2Array)[0], (strip["right"] as PackedVector2Array)[0]]:
		var expected := c.view_edge_gradient_colors(PackedVector2Array([rail_point]), eg, base, 4.0)[0]
		var found := false
		for i in verts.size():
			if verts[i].distance_to(rail_point) < 0.001:
				assert_eq(colors[i], expected)
				found = true
				break
		assert_true(found)


## Companion to the above: hovering (not selected) a no-outline edge must be visible too --
## Edge/Curve mode's hover preview is how a user confirms a click will land on that edge at all.
func test_hovering_no_outline_edge_shows_visible_color() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.TRANSPARENT, 0.0)
	var style := c.view_resolved_edge_style(eid, false, true)
	var color: Color = style["color"]
	assert_eq(color, ThemeProvider.COLOR_EDGE_HOVER)


## A no-outline edge at rest (neither selected nor hovered) must still stay outline-less --
## the fix above only widens selection/hover, not the base render (see DEVLOG 2026-08-06 (4),
## the original "fabricated a huge opaque stroke" bug this must not reintroduce).
func test_no_outline_edge_stays_transparent_when_unselected_and_unhovered() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.TRANSPARENT, 0.0)
	var style := c.view_resolved_edge_style(eid, false, false)
	var color: Color = style["color"]
	assert_eq(color.a, 0.0)


## A leftover large raw width on a no-outline edge (legacy data, see DEVLOG 2026-08-06 (4)) must
## not fabricate an oversized selection stroke -- selection/hover ignore the edge's own width in
## that case, using the same small baseline a fresh zero-width edge gets.
func test_selecting_no_outline_edge_with_stale_large_width_stays_thin() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color(1, 1, 1, 0.0), 1.0)
	var style := c.view_resolved_edge_style(eid, true, false)
	assert_eq(float(style["width"]), 3.0)  # same baseline a fresh zero-width edge would get, not a huge stroke


func test_vertex_hidden_when_sole_owner_edge_hidden() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	assert_true(c._vertex_on_visible_layer(v1))
	doc.edges.set_hidden(eid, true)
	assert_false(c._vertex_on_visible_layer(v1))


func test_vertex_stays_visible_if_other_owner_unhidden() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var hidden_eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	doc.edges.add(v1, v3, doc.layers.order()[0], Color.BLACK, 1)
	doc.edges.set_hidden(hidden_eid, true)
	assert_true(c._vertex_on_visible_layer(v1))


func test_edge_needs_ribbon_true_when_dashed() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1, 4.0, 2.0)
	assert_true(c.view_edge_needs_ribbon(eid))


func test_edge_needs_ribbon_true_when_multi_line() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 2, 3.0)
	assert_true(c.view_edge_needs_ribbon(eid))


## A plain (non-dashed, non-multi-line) edge whose cap isn't BUTT (the one cap draw_line/
## draw_polyline's native flat-quad rendering actually matches) still needs the ribbon path --
## otherwise draw_line/draw_polyline would silently ignore the cap style (they have no cap/join
## control at all), even though SvgExporter always respects it on export. Regression test for the
## "cap/join edits don't show on canvas" bug.
func test_edge_needs_ribbon_true_when_cap_non_default() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.ROUND, 1, 0.0)
	assert_true(c.view_edge_needs_ribbon(eid))


## Cap pinned to BUTT here so this isolates join alone (a non-BUTT cap already forces the ribbon
## path regardless of join, per the test above).
func test_edge_needs_ribbon_true_when_join_non_default() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL, 1, 0.0)
	assert_true(c.view_edge_needs_ribbon(eid))


## Regression test: EdgeGradient's axis is perpendicular to the stroke (bands ACROSS its width), and
## only ribbon geometry has width to band across -- draw_line/draw_polyline_colors only ever vary
## color along a polyline's LENGTH. A gradient edge with otherwise-plain cap/join/dash (the one combo
## that used to skip the ribbon path entirely) rendered as one flat fill instead of a band. See
## DEVLOG "gradient edge falls back to a flat middle-stop fill on Butt+Miter, no-dash, single-line".
func test_edge_needs_ribbon_true_when_gradient_even_with_default_flat_style() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER, 1, 0.0)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(eid, eg)
	assert_true(c.view_edge_needs_ribbon(eid))


## --- _joint_cap_overrides -- flush an interior chain joint's cap instead of drawing a free-end cap
## fan there (2026-08-15), so `_draw_standalone_line_joints`'s real join-bridge geometry (below) has
## a clean gap to fill instead of double-drawing. Two independent EdgeData records meeting at a
## shared vertex still never fuse into one ribbon, but each should stop drawing its OWN cap fan at a
## joint that isn't a real free end -- a plain cap fan can't do this job on its own (overlapping fans
## are an invisible no-op for a flat color, but a gradient's per-vertex-colored fan reads as a solid
## "ball"; BUTT alone just leaves a wedge-shaped gap on any bent joint instead). Both bugs, and this
## fix, are documented in DEVLOG 2026-08-15. Regression test for the original "Merge Lines" bug:
## welding two lines left a visible bump at the new shared vertex.

## A lone edge's own ends are real free ends -- no neighbor to flush against, cap stays as authored.
func test_joint_cap_overrides_lone_edge_keeps_its_own_cap() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)  # default ROUND/ROUND
	var caps := c.view_joint_cap_overrides(eid)
	assert_eq(caps[0], StrokeRibbon.Cap.ROUND)
	assert_eq(caps[1], StrokeRibbon.Cap.ROUND)


## Two PLAIN (flat-color) standalone lines sharing a vertex: the shared end on EACH edge flushes to
## BUTT (the join-bridge fill below covers the resulting gap), but each edge's OTHER, still-free end
## keeps its own authored cap.
func test_joint_cap_overrides_flushes_shared_end_of_two_flat_standalone_edges() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var caps1 := c.view_joint_cap_overrides(e1)
	assert_eq(caps1[0], StrokeRibbon.Cap.ROUND)  # v1: still a free end
	assert_eq(caps1[1], StrokeRibbon.Cap.BUTT)  # v2: shared joint, bridged
	var caps2 := c.view_joint_cap_overrides(e2)
	assert_eq(caps2[0], StrokeRibbon.Cap.BUTT)  # v2: shared joint, bridged
	assert_eq(caps2[1], StrokeRibbon.Cap.ROUND)  # v3: still a free end


## Same for GRADIENT edges -- eligibility doesn't special-case gradient vs. flat, both get bridged.
func test_joint_cap_overrides_flushes_shared_end_of_two_gradient_standalone_edges() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(e1, eg)
	doc.edges.set_gradient(e2, eg)
	var caps1 := c.view_joint_cap_overrides(e1)
	assert_eq(caps1[0], StrokeRibbon.Cap.ROUND)  # v1: still a free end
	assert_eq(caps1[1], StrokeRibbon.Cap.BUTT)  # v2: shared joint
	var caps2 := c.view_joint_cap_overrides(e2)
	assert_eq(caps2[0], StrokeRibbon.Cap.BUTT)  # v2: shared joint
	assert_eq(caps2[1], StrokeRibbon.Cap.ROUND)  # v3: still a free end


## A DASHED edge at a joint isn't bridge-eligible (a solid fill would wrongly cover a dash gap meant
## to land right at the joint) -- both ends keep their own authored cap, nothing gets flushed.
func test_joint_cap_overrides_skips_dashed_partner() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.get_edge(e2).dash_length = 1.0
	doc.edges.get_edge(e2).dash_gap = 0.5
	var caps1 := c.view_joint_cap_overrides(e1)
	assert_eq(caps1[1], StrokeRibbon.Cap.ROUND)  # v2: partner dashed, not bridged


## A branch point (3 standalone edges sharing one vertex) has no single continuation direction to
## flush against -- left alone (still each edge's own authored cap), rather than leaving gaps.
func test_joint_cap_overrides_leaves_branch_point_alone() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var hub := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(4, 0))
	var v2 := doc.vertices.add(Vector2i(-4, 0))
	var v3 := doc.vertices.add(Vector2i(0, 4))
	var e1 := doc.edges.add(hub, v1, layer, Color.BLACK, 1)
	doc.edges.add(hub, v2, layer, Color.BLACK, 1)
	doc.edges.add(hub, v3, layer, Color.BLACK, 1)
	var caps := c.view_joint_cap_overrides(e1)
	assert_eq(caps[0], StrokeRibbon.Cap.ROUND)  # hub: 3-way branch, left alone


## A face's boundary edge is never standalone -- its corners are real joins (see the `join` field),
## not a "Merge Lines"-style chain joint, so this must never touch them.
func test_joint_cap_overrides_leaves_face_boundary_alone() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var caps := c.view_joint_cap_overrides(boundary[0])
	assert_eq(caps[0], StrokeRibbon.Cap.ROUND)
	assert_eq(caps[1], StrokeRibbon.Cap.ROUND)


## --- _draw_joint_bridge / view_joint_bridge_batch -- real join geometry bridging two independent
## standalone edges at a shared vertex (2026-08-15), replacing the cap-fan approximation entirely:
## neither an overlapping round-cap fan (fine for flat color, a "ball" for gradient) nor a bare BUTT
## flush (a wedge gap on any bent joint) can fill this correctly on their own. Honors `e1.join`
## (Miter/Round/Bevel) for real, finally making the Join setting mean something for standalone lines
## too, not just face boundaries. See DEVLOG 2026-08-15.

## A 90-degree bend between two flat-color edges produces a fillable bridge polygon, uniformly the
## edges' own flat color, regardless of which join style is requested.
func test_joint_bridge_batch_fills_bent_flat_joint_for_every_join_style() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	for join in [StrokeRibbon.Join.MITER, StrokeRibbon.Join.ROUND, StrokeRibbon.Join.BEVEL]:
		var v1 := doc.vertices.add(Vector2i(-4, 0))
		var v2 := doc.vertices.add(Vector2i(0, 0))
		var v3 := doc.vertices.add(Vector2i(0, -4))
		var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
		var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
		doc.edges.get_edge(e1).join = join
		doc.edges.get_edge(e2).join = join
		var batch := c.view_joint_bridge_batch(e1, e2, v2)
		var indices: PackedInt32Array = batch["indices"]
		assert_true(indices.size() >= 3)
		var colors: PackedColorArray = batch["colors"]
		assert_true(colors.size() > 0)
		for col in colors:
			assert_eq(col, Color.BLACK)


## A gradient's cross-track extremes (t=0/t=1) show up at the bridge's own rail-corner boundary
## points, same as they would on either edge's own body rail at that exact spot. The apex of each
## fan sits AT the shared vertex, i.e. ON the centerline (t=0.5) -- NOT at either rail's extreme.
## Regression test for a real bug: on a rim-dark/core-bright "glow" gradient (dark at both t=0 and
## t=1, bright at t=0.5 -- exactly the reported asset's stops), coloring the apex with the boundary's
## extreme color painted a dark wedge right over the bridge's own brightest point, at the very joint
## the whole feature exists to fix (reported with a screenshot: the gap was closed, but a dark notch
## remained sitting on top of what should have been the brightest spot).
func test_joint_bridge_batch_gradient_apex_uses_centerline_not_rail_extreme() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.get_edge(e1).join = StrokeRibbon.Join.BEVEL
	doc.edges.get_edge(e2).join = StrokeRibbon.Join.BEVEL
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.BLACK), FaceGradient.Stop.new(0.5, Color.WHITE),
		FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(e1, eg)
	doc.edges.set_gradient(e2, eg)
	var batch := c.view_joint_bridge_batch(e1, e2, v2)
	var colors: PackedColorArray = batch["colors"]
	# Gap fan (see `_joint_turn_sign`): [center, from_pt, bevel_pt, bevel_pt, to_pt], 5 verts; plus
	# the concave-side patch (below) appends its own [center, from_pt, trim_point, to_pt], 4 more.
	assert_size(colors, 9)
	assert_eq(colors[0], Color.WHITE)  # gap fan's apex: on the centerline (t=0.5)
	assert_eq(colors[1], Color.BLACK)  # gap fan's first rail-corner boundary point
	assert_eq(colors[4], Color.BLACK)  # gap fan's last rail-corner boundary point


## Only the CONVEX side of a bend gets the GAP fan -- the concave side's two ribbons already overlap
## naturally, so filling it with the SAME gap-fan shape too (a real bug, reported with a screenshot:
## a spurious hard-edged triangle sitting on top of already-correct geometry) is actively wrong, not
## just redundant. Which side is convex flips with the turn direction (`_joint_turn_sign`); verified
## here geometrically (flat color, no gradient, so no concave patch is added at all -- isolates this
## purely to the gap fan's own placement) by checking the wrong side's rail-corner point never
## appears among the produced verts, for a turn each way.
func test_joint_bridge_batch_fills_only_the_convex_side_for_either_turn_direction() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	# Left turn (edge1 arrives from the west, edge2 departs north): _joint_turn_sign < 0 -> the LEFT
	# (+half) side is convex/gap; the RIGHT (-half) side's corner, (60,48) at this pan/zoom/width,
	# must never appear.
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var left_turn_verts: PackedVector2Array = c.view_joint_bridge_batch(e1, e2, v2)["verts"]
	assert_true(left_turn_verts.size() > 0)
	for pt in left_turn_verts:
		assert_false(pt.is_equal_approx(Vector2(60, 48)))

	# Mirrored bend (edge1 arrives from the north, edge2 departs west): the opposite turn ->
	# the RIGHT (-half) side is convex/gap instead; the LEFT side's corner, (48,60), must never appear.
	var w1 := doc.vertices.add(Vector2i(0, -4))
	var w2 := doc.vertices.add(Vector2i(0, 0))
	var w3 := doc.vertices.add(Vector2i(-4, 0))
	var f1 := doc.edges.add(w1, w2, layer, Color.BLACK, 1)
	var f2 := doc.edges.add(w2, w3, layer, Color.BLACK, 1)
	var right_turn_verts: PackedVector2Array = c.view_joint_bridge_batch(f1, f2, w2)["verts"]
	assert_true(right_turn_verts.size() > 0)
	for pt in right_turn_verts:
		assert_false(pt.is_equal_approx(Vector2(48, 60)))


## The concave side is repainted with the LOWER-id edge's own pattern only ("prioritize one of them,
## any of them" -- reported: a gradient's mismatched cross-track overlap at a concave joint read as a
## stray seam/triangle, invisible for flat color but not for a gradient). Uses two edges with
## DIFFERENT, non-overlapping-colored gradients so the winner's colors are unambiguous.
func test_joint_bridge_batch_gradient_concave_patch_uses_only_the_lower_id_edges_pattern() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)  # lower id -> the "winner"
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.get_edge(e1).join = StrokeRibbon.Join.BEVEL
	doc.edges.get_edge(e2).join = StrokeRibbon.Join.BEVEL
	var eg1 := EdgeGradient.new()
	eg1.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var eg2 := EdgeGradient.new()
	eg2.stops = [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)]
	doc.edges.set_gradient(e1, eg1)
	doc.edges.set_gradient(e2, eg2)
	var batch := c.view_joint_bridge_batch(e1, e2, v2)
	var colors: PackedColorArray = batch["colors"]
	# Gap fan (indices 0..4, BEVEL) blends e1's/e2's own colors as usual; the concave patch
	# (indices 5..8) is entirely e1's own pattern -- e2's colors never appear there.
	assert_size(colors, 9)
	for i in range(5, 9):
		assert_ne(colors[i], Color.GREEN)
		assert_ne(colors[i], Color.YELLOW)


## Regression test for a real bug: a first version of the concave patch used a vector-parallelogram
## shortcut (`r1 + r2 - vid`) that only happened to match the true angle-bisector intersection at a
## 90-degree bend. At a SHALLOW bend the two rail normals nearly coincide, so that shortcut shot the
## patch's far corner out to roughly `vid + 2*half` -- twice the stroke's own half-width past the
## joint -- reading as a bright spike (reported with a screenshot on a real shallow-angle asset).
## The correct trim point must stay close to the rail corners themselves, not balloon outward.
func test_joint_bridge_batch_concave_patch_stays_close_at_a_shallow_bend() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	# A shallow bend: edge2 continues almost, but not quite, straight on from edge1.
	var v1 := doc.vertices.add(Vector2i(-8, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(8, -1))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.BLACK), FaceGradient.Stop.new(0.5, Color.WHITE),
		FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(e1, eg)
	doc.edges.set_gradient(e2, eg)
	var verts: PackedVector2Array = c.view_joint_bridge_batch(e1, e2, v2)["verts"]
	assert_true(verts.size() > 0)
	var v2_screen := Vector2(60, 60)  # pan (60,60) + world (0,0) * 24px/cell * zoom 1.0
	var half := 12.0  # width 1 * 24px/cell * zoom 1.0 / 2
	for pt in verts:
		# A sane trim point stays within a couple of half-widths of the joint -- the old shortcut
		# put one roughly 2x half away in the shared-normal direction; give real headroom (3x) above
		# that so a correct, slightly-larger-than-half result doesn't false-fail, while still
		# catching the old bug's ~2x-and-growing blowup on shallower bends still.
		assert_lt(pt.distance_to(v2_screen), half * 3.0)


## A dashed partner isn't bridge-eligible (see `_joint_cap_overrides`'s own test) -- the batch is
## empty, nothing drawn, so the dashed edge's own real gap lands right at the joint as authored.
func test_joint_bridge_batch_empty_for_ineligible_dashed_partner() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.get_edge(e2).dash_length = 1.0
	doc.edges.get_edge(e2).dash_gap = 0.5
	var batch := c.view_joint_bridge_batch(e1, e2, v2)
	var indices: PackedInt32Array = batch["indices"]
	assert_true(indices.is_empty())


func test_curved_faces_off_uses_straight_corners() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	var pts := c.view_face_points(doc.faces.get_face(f))
	assert_eq(pts.size(), 3)


func test_curved_faces_on_samples_bowed_boundary() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.curved_faces = true
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var pts := c.view_face_points(doc.faces.get_face(f))
	assert_gt(pts.size(), 3)  # the curved side is sampled into several points, not one corner-to-corner edge
	assert_eq(pts[0], c.view_cell_to_screen(Vector2i(0, 0)))       # still starts at loop[0]
	assert_eq(pts[pts.size() - 1], c.view_cell_to_screen(Vector2i(2, 2)))  # ends at the last loop vertex, no closing dup


func test_curved_faces_on_reverses_sample_when_edge_runs_opposite_to_loop() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.curved_faces = true
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	# loop visits v2 -> v1 first, opposite of how the edge below is stored (v1 -> v2)
	var f := doc.faces.add(PackedInt32Array([v2, v1, v3]), doc.layers.order()[0], Color.RED)
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var pts := c.view_face_points(doc.faces.get_face(f))
	assert_eq(pts[0], c.view_cell_to_screen(Vector2i(2, 0)))  # starts at loop[0] = v2 regardless of edge storage order
	assert_eq(pts[pts.size() - 1], c.view_cell_to_screen(Vector2i(2, 2)))
