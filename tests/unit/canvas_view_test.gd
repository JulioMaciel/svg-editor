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


## Ctrl+Wheel used to request a Scale step; the wheel-driven Scale was replaced by Fit Canvas
## (.claude/docs/FIT_CANVAS.md), so Ctrl+Wheel is a plain zoom again.
func test_ctrl_wheel_zooms_like_a_plain_wheel() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.ctrl_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_gt(c.get_zoom(), before)


func test_alt_wheel_up_zooms_like_plain_wheel() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_gt(c.get_zoom(), before)


func test_alt_wheel_defers_to_dup_scale_preview_fine_step() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var face: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_dup_scale_preview([face], [], TopologyOps.ScaleMode.UNIFORM)
	var deltas: Array[int] = []
	c.pointer_scrolled.connect(func(d: int) -> void: deltas.append(d))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	c._handle_button(mb)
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


func test_set_svg_hover_and_clear_svg_hover() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_svg_hover(3)
	assert_eq(c._svg_hover_id, 3)
	c.clear_svg_hover()
	assert_eq(c._svg_hover_id, -1)


## A hovered group's own id never reaches draw_list (SvgTree.draw_list omits groups), so
## _draw_svg_tree must widen the match to "id == hover or hover is an ancestor of id" -- otherwise
## hovering a group row in the SVG-Nodes panel would highlight nothing.
func test_svg_hover_of_a_group_matches_its_descendant_via_is_ancestor_of() -> void:
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	var kid := t.add(SvgNode.Kind.PATH, g)
	assert_true(t.is_ancestor_of(g, kid))
	assert_false(t.is_ancestor_of(kid, g))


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


## decimal_grid_visible() requires BOTH a capable mode (Vertex/Edge/Face/Shape, pushed by
## editor_shell) AND the persisted decimal-grid pref -- either alone is not enough.
func test_decimal_grid_visible_requires_capable_and_pref() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.decimal_grid_visible())   # not capable yet
	c.set_decimal_grid_capable(true)
	assert_true(c.decimal_grid_visible())    # capable + pref defaults on
	c.set_pref_decimal_grid(false)
	assert_false(c.decimal_grid_visible())   # capable, but pref off
	c.set_pref_decimal_grid(true)
	c.set_decimal_grid_capable(false)
	assert_false(c.decimal_grid_visible())   # pref on, but not capable (e.g. Curve mode)


## Zoomed out, the 0.1-cell lines would be under a pixel apart -- on a big converted asset that was
## ~18k dashed lines per redraw. Only DRAWING stops; `decimal_grid_visible` (which snapping keys
## off) is unchanged.
func test_decimal_grid_is_not_drawn_once_its_lines_would_be_too_dense() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_decimal_grid_capable(true)
	c.set_zoom(4.0)
	assert_true(c.decimal_grid_drawn())
	c.set_zoom(0.1)
	assert_false(c.decimal_grid_drawn())
	assert_true(c.decimal_grid_visible())


## Stray-geometry marks: set_orphans stores the scan; they only DRAW (orphans_highlighted) while the
## shell says the mode is Vertex/Edge AND something is stray; a new document forgets the old one's
## ids (they restart per document).
func test_orphans_highlight_requires_capable_mode_and_something_stray() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.orphans_highlighted())
	c.set_orphan_highlight_capable(true)
	assert_false(c.orphans_highlighted())  # capable, nothing stray
	c.set_orphans({"edges": [4], "vertices": [7, 8]})
	assert_true(c.orphans_highlighted())
	assert_eq(c.orphan_edge_ids(), [4])
	assert_eq(c.orphan_vertex_ids(), [7, 8])
	c.set_orphan_highlight_capable(false)
	assert_false(c.orphans_highlighted())  # stray, but an art mode -- not drawn
	c.set_orphan_highlight_capable(true)
	c.set_orphans({"edges": [], "vertices": []})
	assert_false(c.orphans_highlighted())  # fixed -> marks disappear


func test_set_document_forgets_the_previous_documents_orphans() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_orphans({"edges": [1], "vertices": [1]})
	c.set_document(AssetDocument.new())
	assert_empty(c.orphan_edge_ids())
	assert_empty(c.orphan_vertex_ids())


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


func test_line_preview_set_and_clear() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.has_line_preview())
	c.set_line_preview(PackedVector2Array([Vector2(0, 0), Vector2(1, 0)]), 1.0, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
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


## App-only per-row viewing aid, set via the Layers panel's right-click-the-eye popup
## (PreviewAlphaPopup) -- a plain stored multiplier CanvasView's own draw reads, no model/Settings
## involved. 1.0 (the default/no-override value) erases the dict entry rather than storing it.
func test_set_layer_preview_alpha_stores_and_erases_at_default() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.get_layer_preview_alpha(3), 1.0)
	c.set_layer_preview_alpha(3, 0.4)
	assert_eq(c.get_layer_preview_alpha(3), 0.4)
	assert_true(c._layer_preview_alpha.has(3))
	c.set_layer_preview_alpha(3, 1.0)
	assert_eq(c.get_layer_preview_alpha(3), 1.0)
	assert_false(c._layer_preview_alpha.has(3))


func test_set_face_preview_alpha_stores_and_erases_at_default() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.get_face_preview_alpha(7), 1.0)
	c.set_face_preview_alpha(7, 0.2)
	assert_eq(c.get_face_preview_alpha(7), 0.2)
	assert_true(c._face_preview_alpha.has(7))
	c.set_face_preview_alpha(7, 1.0)
	assert_false(c._face_preview_alpha.has(7))


## Regression guard for the old feature's bug: a layer's own preview alpha must not bleed into an
## unrelated face's, and vice versa -- each dict is keyed independently.
func test_layer_and_face_preview_alpha_are_independent() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_layer_preview_alpha(1, 0.6)
	c.set_face_preview_alpha(1, 0.2)  # same numeric id, different dict -- must not collide
	assert_eq(c.get_layer_preview_alpha(1), 0.6)
	assert_eq(c.get_face_preview_alpha(1), 0.2)


## Layer/face ids restart from 0/1 in every new AssetDocument, so a stale entry from a previous
## document must not silently re-apply to an unrelated element after a document switch.
func test_clear_preview_alpha_empties_both_maps() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_layer_preview_alpha(1, 0.4)
	c.set_face_preview_alpha(2, 0.4)
	c.clear_preview_alpha()
	assert_eq(c.get_layer_preview_alpha(1), 1.0)
	assert_eq(c.get_face_preview_alpha(2), 1.0)
	assert_true(c._layer_preview_alpha.is_empty())
	assert_true(c._face_preview_alpha.is_empty())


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
	doc.edges.add(v1, v2, layer_a)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_b)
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
	doc.edges.add(v1, v2, layer_id)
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
	doc.edges.add(v1, v2, layer_id)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_id)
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
	doc.edges.add(v1, v2, layer_id)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_id)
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
	doc.edges.add(v1, v2, layer_a)
	var v3 := doc.vertices.add(Vector2i(8, 0))
	var v4 := doc.vertices.add(Vector2i(12, 0))
	doc.edges.add(v3, v4, layer_b)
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
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED)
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
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_id, Color.RED)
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
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED)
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
func test_vertex_hidden_when_sole_owner_edge_hidden() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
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
	var hidden_eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	doc.edges.add(v1, v3, doc.layers.order()[0])
	doc.edges.set_hidden(hidden_eid, true)
	assert_true(c._vertex_on_visible_layer(v1))


func test_vertex_hidden_when_sole_owner_face_hidden() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.WHITE)
	var v1 := doc.faces.get_face(fid).loop[0]
	assert_true(c._vertex_on_visible_layer(v1))
	TopologyOps.set_shape_hidden(doc, fid, true)
	assert_false(c._vertex_on_visible_layer(v1))


func test_vertex_hidden_when_owner_layer_not_visible() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var layer := doc.layers.order()[0]
	doc.edges.add(v1, v2, layer)
	assert_true(c._vertex_on_visible_layer(v1))
	doc.layers.set_visible(layer, false)
	assert_false(c._vertex_on_visible_layer(v1))


## Bug: a Component/Shape-Component instance's cloned vertex must never draw its Vertex-mode dot --
## its geometry is self-healing every resync tick (see .claude/docs/COMPONENTS.md), so a handle a
## user could grab there would only get silently reverted next tick. The master's own vertex is
## unaffected -- only the instance's cloned copy is locked out.
func test_vertex_is_instance_locked_for_shape_instance_vertex_only() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var master_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)
	var master_v0 := int(doc.faces.get_face(master_fid).loop[0])
	assert_false(ShapeComponentOps.instance_locked_vertices(doc).has(master_v0))
	ShapeComponentOps.set_shape_component_master(doc, master_fid, true)
	var inst_fid := ShapeComponentOps.add_shape_instance(doc, master_fid)
	var inst_v0 := int(doc.faces.get_face(inst_fid).loop[0])
	assert_false(ShapeComponentOps.instance_locked_vertices(doc).has(master_v0))
	assert_true(ShapeComponentOps.instance_locked_vertices(doc).has(inst_v0))


## Same bug, layer-level instance: every vertex cloned into a Component instance's tree is locked
## too, not just the shape-level (single-face) version above.
func test_vertex_is_instance_locked_for_layer_instance_vertex() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var master := doc.layers.add("head")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_v0 := int(doc.faces.get_face(doc.faces.ids_in_layer(inst)[0]).loop[0])
	assert_true(ShapeComponentOps.instance_locked_vertices(doc).has(inst_v0))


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
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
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
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var pts := c.view_face_points(doc.faces.get_face(f))
	assert_eq(pts[0], c.view_cell_to_screen(Vector2i(2, 0)))  # starts at loop[0] = v2 regardless of edge storage order
	assert_eq(pts[pts.size() - 1], c.view_cell_to_screen(Vector2i(2, 2)))


## Real bug, 2026-09-19: a dense curve sample on a heavily-refit boundary (Subtract Z's chained-
## boolean output, .claude/docs/SUBTRACT.md) can come back genuinely self-intersecting at sample
## resolution -- direct ear-clipping then fails outright and `_draw_indexed_polygon`'s
## `idx.is_empty()` guard drew NOTHING for the fill, while the boundary/outline (which never goes
## through this triangulation) kept drawing fine: a shape that "loses its color" while its outline
## still traces correctly. Hit on a real asset with one region ~60k cells² (a hood's main body).
## `SvgFlatten.planarize` already existed and was already wired into the SVG kind's own node
## rendering for the identical failure (see the SVG-side
## `test_a_self_crossing_fill_splits_into_pieces_that_all_triangulate`) but the grid kind's own
## `_face_points`/`_face_poly_cache` never got the same fallback -- this pins that it now does.
func test_a_self_crossing_grid_face_fill_falls_back_to_planarized_pieces_that_all_triangulate() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	# A bowtie loop -- its two diagonals cross, the exact shape SvgFlatten's own planarize tests use.
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 4))
	var v3 := doc.vertices.add(Vector2i(4, 0))
	var v4 := doc.vertices.add(Vector2i(0, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.RED)
	var pts := c.view_face_points(doc.faces.get_face(fid), fid)
	assert_not_empty(pts)
	var idx: PackedInt32Array = c._face_poly_cache[fid]["idx"]
	assert_not_empty(idx)  # used to be empty -- the whole fill silently drew nothing


## Real bug, 2026-09-20 (`hair/path_007`): the fallback above concatenates every planarized piece into
## ONE point array for the fill, and the selection/hover outline traced that array as a single closed
## polyline -- so a long straight line ran from each piece's last point to the next piece's first (and
## back to the first), moving with zoom as curve sample counts reshuffled Clipper's piece order. The
## outline must be one closed ring PER piece, each a genuinely simple loop, that together hold exactly
## the fill's own points.
func test_a_planarized_faces_outline_is_one_ring_per_piece_not_one_stitched_polyline() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 4))
	var v3 := doc.vertices.add(Vector2i(4, 0))
	var v4 := doc.vertices.add(Vector2i(0, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.RED)
	var pts := c.view_face_points(doc.faces.get_face(fid), fid)
	var rings := c._face_outline_rings(fid, pts)
	assert_gt(rings.size(), 1)  # a bowtie is two lobes -- two rings, never one
	var total := 0
	for ring in rings:
		total += ring.size()
		assert_true(RingRefit.is_simple_ring(ring))
	assert_eq(total, pts.size())  # nothing dropped, nothing invented: same points, just not stitched
	# The rings must follow the view, exactly like `pts` does (cached in world space, re-projected).
	c.set_zoom(2.0)
	var moved_pts := c.view_face_points(doc.faces.get_face(fid), fid)
	var moved := c._face_outline_rings(fid, moved_pts)
	assert_eq(moved.size(), rings.size())
	assert_ne(moved[0], rings[0])


func test_a_simple_faces_outline_is_just_its_own_polygon() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var pts := c.view_face_points(doc.faces.get_face(fid), fid)
	var rings := c._face_outline_rings(fid, pts)
	assert_size(rings, 1)
	assert_eq(rings[0], pts)


## --- curve tessellation + the per-face polygon cache ---------------------------------------------
## See CanvasView._curve_steps / _face_poly_cache: a redraw runs on every motion event of every
## drag, so how many points a bow samples into (and whether that work repeats at all) is the
## difference between a smooth curve-handle drag and single-digit FPS.

## `doc` with one triangle face whose v1->v2 side is a QUAD bowed by `bow`, mounted on a fresh
## CanvasView. Returns [canvas, doc, face_id].
func _bowed_face(bow: Vector2) -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.curved_faces = true
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = bow
	return [c, doc, f]


func test_curve_sampling_scales_with_bow_not_chord_length() -> void:
	var gentle: Array = _bowed_face(Vector2(0, 0.05))
	var strong: Array = _bowed_face(Vector2(0, 3.0))
	var gentle_pts: PackedVector2Array = gentle[0].view_face_points(gentle[1].faces.get_face(gentle[2]))
	var strong_pts: PackedVector2Array = strong[0].view_face_points(strong[1].faces.get_face(strong[2]))
	# Same chord, same zoom -- the old screen-length rule spent the identical (maxed-out) sample
	# budget on both; flatness-driven sampling gives the barely-bent one a handful of segments.
	assert_lt(gentle_pts.size(), strong_pts.size())


func test_curve_sampling_gets_finer_as_zoom_crosses_a_doubling() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var f: FaceData = made[1].faces.get_face(made[2])
	var near := c.view_face_points(f).size()
	c.set_zoom(8.0)
	assert_gt(c.view_face_points(f).size(), near)


func test_face_polygon_cache_reuses_points_until_the_geometry_changes() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var first := c.view_face_points(doc.faces.get_face(fid), fid)
	assert_eq(c.view_face_points(doc.faces.get_face(fid), fid), first)  # cache hit: identical polygon
	doc.edges.get_edge(doc.edges.ids()[0]).cp1 = Vector2(0, 2.0)
	assert_ne(c.view_face_points(doc.faces.get_face(fid), fid), first)  # signature moved with the bend


func test_face_polygon_cache_reprojects_on_pan_and_zoom() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var before := c.view_face_points(doc.faces.get_face(fid), fid)
	c.set_zoom(1.1)  # one wheel notch: same sample count (quantized), new screen positions
	var after := c.view_face_points(doc.faces.get_face(fid), fid)
	assert_eq(after.size(), before.size())
	assert_ne(after, before)


func test_face_polygon_cache_drops_entries_for_deleted_faces() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	c.view_face_points(doc.faces.get_face(fid), fid)
	assert_true(c._face_poly_cache.has(fid))
	doc.faces.remove(fid)
	c._prune_face_poly_cache()
	assert_false(c._face_poly_cache.has(fid))


func test_face_polygon_cache_clears_on_document_switch() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	c.view_face_points(doc.faces.get_face(made[2]), made[2])
	assert_not_empty(c._face_poly_cache)
	c.set_document(AssetDocument.new())  # face ids restart at 1 -- a stale entry would draw the wrong shape
	assert_empty(c._face_poly_cache)


## --- stroke draw cache (`_stroke_poly_cache`, see .claude/docs/STROKES.md) -----------------------

func _stroked_face() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, doc.layers.order()[0], Color.RED)
	doc.faces.set_stroke(fid, 1.0, Color.BLUE, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	return [c, doc, fid]


func test_stroked_face_yields_at_least_one_band() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var bands := c.view_stroke_points(doc.faces.get_face(fid), fid)
	assert_not_empty(bands)


func test_strokeless_face_yields_no_bands() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	doc.faces.clear_stroke(fid)
	assert_empty(c.view_stroke_points(doc.faces.get_face(fid), fid))


## The design point `_stroke_signature` documents: stroke_color is deliberately excluded from the
## cache key, so a colour-only edit must not perturb the cached signature (and therefore triggers
## no rebuild) -- proven directly against the real cache, not just "the drawn result looks right".
func test_stroke_cache_signature_unaffected_by_color_change() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	c.view_stroke_points(f, fid)
	var sig1: PackedFloat32Array = c._stroke_poly_cache[fid]["sig"]
	doc.faces.set_stroke_color(fid, Color.GREEN)
	c.view_stroke_points(f, fid)
	var sig2: PackedFloat32Array = c._stroke_poly_cache[fid]["sig"]
	assert_eq(sig1, sig2)


## A width change DOES perturb the signature (it changes the resolved band shape) -- the cache must
## rebuild, and the drawn bands must actually grow.
func test_stroke_cache_rebuilds_on_width_change() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	var before := c.view_stroke_points(f, fid)
	doc.faces.set_stroke_width(fid, 3.0)
	var sig_before: PackedFloat32Array = c._stroke_poly_cache[fid]["sig"]
	var after := c.view_stroke_points(f, fid)
	assert_ne(c._stroke_poly_cache[fid]["sig"], sig_before)
	assert_ne(after, before)


## A stroke's width/align/join must never invalidate the FILL's own `_face_poly_cache` -- that cache
## traces the face's plain loop, unaffected by anything stroke-related (see `_stroke_signature`'s
## own doc comment: it starts FROM `_face_signature`, never the reverse).
func test_face_poly_cache_unaffected_by_stroke_width_change() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	var before := c.view_face_points(f, fid)
	doc.faces.set_stroke_width(fid, 3.0)
	var after := c.view_face_points(f, fid)
	assert_eq(after, before)


func test_stroke_poly_cache_drops_entries_for_deleted_faces() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	c.view_stroke_points(doc.faces.get_face(fid), fid)
	assert_true(c._stroke_poly_cache.has(fid))
	doc.faces.remove(fid)
	c._prune_stroke_poly_cache()
	assert_false(c._stroke_poly_cache.has(fid))


func test_stroke_poly_cache_clears_on_document_switch() -> void:
	var made: Array = _stroked_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	c.view_stroke_points(doc.faces.get_face(fid), fid)
	assert_not_empty(c._stroke_poly_cache)
	c.set_document(AssetDocument.new())
	assert_empty(c._stroke_poly_cache)


## --- edge_highlight_color (the CUBIC-vs-QUAD selection color split) ------------------------------

func test_edge_highlight_color_cubic_selection_is_its_own_orange() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	assert_eq(CanvasView.edge_highlight_color(e, true), ThemeProvider.COLOR_EDGE_SELECTED_CUBIC)
	assert_ne(ThemeProvider.COLOR_EDGE_SELECTED_CUBIC, ThemeProvider.COLOR_EDGE_SELECTED)


func test_edge_highlight_color_straight_and_quad_share_the_selection_amber() -> void:
	var straight := EdgeData.new()
	var quad := EdgeData.new()
	quad.curve = EdgeData.CurveKind.QUAD
	assert_eq(CanvasView.edge_highlight_color(straight, true), ThemeProvider.COLOR_EDGE_SELECTED)
	assert_eq(CanvasView.edge_highlight_color(quad, true), ThemeProvider.COLOR_EDGE_SELECTED)


## Hover means one thing canvas-wide, so it stays cyan regardless of curve kind.
func test_edge_highlight_color_hover_is_cyan_for_every_kind() -> void:
	for kind in [EdgeData.CurveKind.STRAIGHT, EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]:
		var e := EdgeData.new()
		e.curve = kind
		assert_eq(CanvasView.edge_highlight_color(e, false), ThemeProvider.COLOR_EDGE_HOVER)


## --- SVG asset kind draw path -------------------------------------------------------------------
## Pixel output is verified by running the EXE (the headless dummy renderer draws nothing), so these
## assert on the cached geometry the draw pass submits and on when it is rebuilt -- see
## .claude/docs/SVG_ASSETS.md and CLAUDE.md "Face polygons are tessellated and triangulated once".

func _svg_pair() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.make_svg()
	c.set_document(doc)
	return [c, doc]


func _add_square(doc: AssetDocument, a: Vector2, b: Vector2) -> int:
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	doc.svg.get_node(id).subpaths = [sp]
	return id


func _first(c: CanvasView, id: int) -> PackedVector2Array:
	return c.view_svg_polygons(id)[0]


func test_an_svg_node_produces_a_drawable_polygon() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var id := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	var polys := c.view_svg_polygons(id)
	assert_size(polys, 1)
	assert_eq(_first(c, id).size(), 4)


func test_a_grid_document_yields_no_svg_polygons() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_empty(c.view_svg_polygons(1))


func test_a_hidden_node_still_has_geometry_but_the_draw_list_skips_it() -> void:
	var pair := _svg_pair()
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	doc.svg.get_node(id).visible = false
	assert_empty(doc.svg.draw_list())


func test_a_stroked_node_draws_its_outline_as_extra_geometry() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	assert_size(c.view_svg_polygons(id), 1)
	var n := doc.svg.get_node(id)
	n.stroke_none = false
	n.stroke_width = 1.0
	assert_size(c.view_svg_polygons(id), 2, "fill plus stroke")


func test_a_hole_is_bridged_into_the_drawn_polygon() -> void:
	# The canvas has no holes API, so a donut is drawn as one polygon with a zero-width channel cut
	# out to the hole -- more points than the plain outer ring, still a single fill.
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(10, 10))
	var inner := SvgSubpath.new()
	inner.closed = true
	for p in [Vector2(7, 7), Vector2(7, 3), Vector2(3, 3), Vector2(3, 7)]:
		inner.add_anchor(p)
	doc.svg.get_node(id).subpaths.append(inner)
	assert_size(c.view_svg_polygons(id), 1)
	assert_gt(_first(c, id).size(), 8)


func test_a_self_crossing_fill_splits_into_pieces_that_all_triangulate() -> void:
	# A bowtie subpath (see SvgFlatten's own planarize tests): its two diagonals cross, so the raw
	# ring fails ear-clipping outright and used to draw nothing at all -- the "last selected element
	# goes transparent while zooming" bug, since the exact crossing point (and whether triangulation
	# happened to fail) shifted with the curve sample count.
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)]:
		sp.add_anchor(p)
	doc.svg.get_node(id).subpaths = [sp]
	var polys := c.view_svg_polygons(id)
	assert_not_empty(polys)
	for poly: PackedVector2Array in polys:
		assert_not_empty(Geometry2D.triangulate_polygon(poly))


## Real bug, 2026-09-22 (maga5's imported black outline, 78 holes): a hole-bearing SVG fill whose ear
## clipping fails must have its holes CUT OUT by Clipper, never recovered by planarizing the bridged
## ring -- a self-union collapses every zero-width keyhole channel and so refills the very holes the
## bridge encoded. Uses the same deterministic self-crossing ring as the grid-side hole test: a 20x20
## square whose bottom side detours up through itself, its 4x16 middle strip winding twice, 380 cells²
## under nonzero. It defeats ear clipping however it is bridged, so it reaches the recovery on purpose.
func test_carved_svg_pieces_keeps_a_failing_holes_area_cut_out() -> void:
	var c := CanvasView.new()
	_mount(c)
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40)])
	var hole := PackedVector2Array([Vector2(10, 10), Vector2(30, 10), Vector2(30, 30), Vector2(20, 30),
		Vector2(20, 12), Vector2(24, 12), Vector2(24, 28), Vector2(10, 28)])
	# Guards that this really is the failing shape the recovery exists for.
	assert_empty(Geometry2D.triangulate_polygon(SvgFlatten.bridged_polygon(outer, [hole])))
	var pieces := c._carved_svg_pieces(outer, [hole])
	assert_not_empty(pieces)
	var area := 0.0
	for piece in pieces:
		assert_not_empty(Geometry2D.triangulate_polygon(piece))
		area += absf(SvgFlatten.signed_area(piece))
	assert_lt(absf(area - (1600.0 - 380.0)), 1.0)


## `_build_svg_entry` picks its second recovery off this: a list of empty index arrays would read as
## "planarize worked, it just drew nothing", and the carve behind it would never run.
func test_triangulate_each_reports_nothing_taking_as_an_empty_list() -> void:
	var c := CanvasView.new()
	_mount(c)
	var good := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var bad := PackedVector2Array([Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)])
	assert_empty(c._triangulate_each([bad] as Array[PackedVector2Array]), "a bowtie alone")
	assert_size(c._triangulate_each([bad, good] as Array[PackedVector2Array]), 2, "index-parallel")


func test_carved_svg_pieces_is_empty_without_holes() -> void:
	var c := CanvasView.new()
	_mount(c)
	assert_empty(c._carved_svg_pieces(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]), []))


## The whole-node twin of svg_flatten_test's own 36-hole bridging regression: a single PATH carrying
## an outer ring and many counter-wound ones must still reach the canvas as ONE fill of the right
## area, rather than a fallback split whose pieces have the holes filled back in.
func test_a_node_with_many_holes_draws_one_fill_of_the_right_area() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var subpaths: Array[SvgSubpath] = []
	var outer := SvgSubpath.new()
	outer.closed = true
	for p in [Vector2(0, 0), Vector2(50, 0), Vector2(50, 50), Vector2(0, 50)]:
		outer.add_anchor(p)
	subpaths.append(outer)
	for gy in 6:
		for gx in 6:
			var at := Vector2(2 + gx * 8, 2 + gy * 8)
			var inner := SvgSubpath.new()
			inner.closed = true
			for p in [at, Vector2(at.x, at.y + 5), at + Vector2(5, 5), Vector2(at.x + 5, at.y)]:
				inner.add_anchor(p)
			subpaths.append(inner)
	doc.svg.get_node(id).subpaths = subpaths
	assert_size(c.view_svg_polygons(id), 1, "one bridged fill, not a recovery split")
	var entry: Dictionary = (c._svg_art_cache() as Dictionary)[id]
	var world: PackedVector2Array = (entry["world"] as Array)[0]
	var idx: PackedInt32Array = (entry["idx"] as Array)[0]
	assert_not_empty(idx)
	var area := 0.0
	for t in range(0, idx.size(), 3):
		area += absf((world[idx[t + 1]] - world[idx[t]]).cross(world[idx[t + 2]] - world[idx[t]])) * 0.5
	assert_lt(absf(area - (2500.0 - 36.0 * 25.0)), 0.001)


func test_the_cache_is_reused_when_nothing_changed() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var id := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	var first := _first(c, id)
	assert_eq(_first(c, id), first)
	assert_eq(c.view_svg_cache_size(), 1)


func test_moving_an_anchor_rebuilds_that_node() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	var before := _first(c, id)[0]
	doc.svg.get_node(id).subpaths[0].anchors[0] = Vector2(-2, -2)
	assert_ne(_first(c, id)[0], before)


func test_editing_one_node_does_not_grow_the_cache_for_others() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var a := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	var b := _add_square(doc, Vector2(8, 0), Vector2(12, 4))
	c.view_svg_polygons(a)
	c.view_svg_polygons(b)
	assert_eq(c.view_svg_cache_size(), 2)
	doc.svg.get_node(a).subpaths[0].anchors[0] = Vector2(-2, -2)
	c.view_svg_polygons(a)
	assert_eq(c.view_svg_cache_size(), 2)


func test_a_group_transform_moves_the_drawn_geometry() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var g := doc.svg.add(SvgNode.Kind.GROUP)
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	doc.svg.reparent(id, g)
	var before := _first(c, id)[0]
	doc.svg.get_node(g).transform = Transform2D(0.0, Vector2(100, 0))
	assert_ne(_first(c, id)[0], before)


func test_panning_reprojects_without_growing_the_cache() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var id := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	var before := _first(c, id)[0]
	c.center_on_content(Vector2(1200, 800))
	assert_ne(_first(c, id)[0], before)
	assert_eq(c.view_svg_cache_size(), 1)


func test_switching_documents_clears_the_svg_cache() -> void:
	# Node ids restart per document, so a stale entry would draw the wrong shape.
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var id := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.view_svg_polygons(id)
	assert_gt(c.view_svg_cache_size(), 0)
	c.set_document(AssetDocument.new())
	assert_eq(c.view_svg_cache_size(), 0)


## --- Merge/Simplify preview state (set_svg_preview_tree / set_svg_merge_preview) -----------------
## See .claude/docs/SVG_ASSETS.md "Preview state": a Simplify preview redirects the art pass to a
## throwaway clone WITHOUT touching the document, and never re-tessellates on a hold-to-compare flip
## because the clone gets its own cache.

func test_set_svg_preview_tree_makes_view_svg_polygons_return_the_previews_geometry() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	var real_first := _first(c, id)[0]
	var clone := SvgTree.new()
	clone.from_json(doc.svg.to_json())
	clone.get_node(id).subpaths[0].anchors[0] = Vector2(-50, -50)  # move it -- distinguishable geometry
	c.set_svg_preview_tree(clone)
	assert_ne(_first(c, id)[0], real_first)
	assert_eq(doc.svg.get_node(id).subpaths[0].anchors[0], Vector2.ZERO, "the real document must stay untouched")


func test_bypass_shows_the_real_document_while_a_preview_is_armed() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	var real_first := _first(c, id)[0]
	var clone := SvgTree.new()
	clone.from_json(doc.svg.to_json())
	clone.get_node(id).subpaths[0].anchors[0] = Vector2(-50, -50)
	c.set_svg_preview_tree(clone)
	assert_ne(_first(c, id)[0], real_first)
	c.set_svg_preview_bypass(true)
	assert_eq(_first(c, id)[0], real_first)
	c.set_svg_preview_bypass(false)
	assert_ne(_first(c, id)[0], real_first)


func test_clear_svg_preview_tree_restores_the_real_document() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	var real_first := _first(c, id)[0]
	var clone := SvgTree.new()
	clone.from_json(doc.svg.to_json())
	clone.get_node(id).subpaths[0].anchors[0] = Vector2(-50, -50)
	c.set_svg_preview_tree(clone)
	c.clear_svg_preview_tree()
	assert_eq(_first(c, id)[0], real_first)


## The preview clone shares node ids with the real tree (SvgTree.from_json is id-stable) -- the two
## caches must stay independent, or a hold-to-compare flip would re-tessellate every changed node.
func test_the_preview_and_real_caches_stay_independent_across_a_bypass_flip() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	c.view_svg_polygons(id)  # populate the real cache
	assert_eq(c.view_svg_cache_size(), 1)
	var clone := SvgTree.new()
	clone.from_json(doc.svg.to_json())
	clone.get_node(id).subpaths[0].anchors[0] = Vector2(-50, -50)
	c.set_svg_preview_tree(clone)
	c.view_svg_polygons(id)
	# The real cache (view_svg_cache_size) is untouched by populating the preview's own cache.
	assert_eq(c.view_svg_cache_size(), 1)


func test_set_svg_merge_preview_stores_groups_and_clear_empties_them() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	var groups: Array[PackedInt32Array] = [PackedInt32Array([a])]
	c.set_svg_merge_preview(groups)
	assert_eq(c._svg_merge_groups, groups)
	c.clear_svg_merge_preview()
	assert_true(c._svg_merge_groups.is_empty())


## --- Similar Colors highlight (set_svg_color_highlight) -- app-only view state, same contract as
## set_svg_merge_preview. See .claude/docs/SVG_ASSETS.md "Similar Colors".

func test_set_svg_color_highlight_stores_ids_and_clear_empties_them() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.set_svg_color_highlight(PackedInt32Array([a]))
	assert_eq(c._svg_color_highlight, PackedInt32Array([a]))
	c.clear_svg_color_highlight()
	assert_true(c._svg_color_highlight.is_empty())


func test_switching_documents_clears_svg_color_highlight() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.set_svg_color_highlight(PackedInt32Array([a]))
	var before: Dictionary = pair[1].to_json()
	c.set_document(AssetDocument.new())
	assert_true(c._svg_color_highlight.is_empty())
	assert_eq(pair[1].to_json(), before, "highlighting a node must never touch the document")


## --- SVG Filter isolate dimming (set_svg_filter_dim) -- app-only view state, never written to the
## document. See CanvasView.SVG_FILTER_DIM's own doc comment and .claude/docs/SVG_ASSETS.md "Filter".

func test_set_svg_filter_dim_stores_ids_and_clear_empties_them() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.set_svg_filter_dim(PackedInt32Array([a]))
	assert_true(c._svg_filter_dim.has(a))
	c.clear_svg_filter_dim()
	assert_true(c._svg_filter_dim.is_empty())


func test_switching_documents_clears_svg_filter_dim() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.set_svg_filter_dim(PackedInt32Array([a]))
	var before: Dictionary = pair[1].to_json()
	c.set_document(AssetDocument.new())
	assert_true(c._svg_filter_dim.is_empty())
	assert_eq(pair[1].to_json(), before, "dimming a node must never touch the document")


## --- Regressions ---------------------------------------------------------------------------------

func _clip_to_left_half(doc: AssetDocument, id: int) -> void:
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(0, 0), Vector2(5, 0), Vector2(5, 10), Vector2(0, 10)]:
		clip.add_anchor(p)
	doc.svg.get_node(id).clip_subpaths = [clip]


func test_the_canvas_applies_clip_paths_like_the_bake_does() -> void:
	# Regression: the art pass called node_geometry without the clip arguments, so a clipped node
	# drew in full on canvas while the atlas baked it cut -- the exact disagreement _draw_svg_tree
	# claims cannot happen.
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(10, 10))
	_clip_to_left_half(doc, id)
	var pts := _first(c, id)
	var world := PackedVector2Array()
	for p in pts:
		world.append(c.view_screen_to_world(p))
	var r := Rect2(world[0], Vector2.ZERO)
	for p in world:
		r = r.expand(p)
	assert_lt(absf(r.size.x - 5.0), 0.01, "the drawn polygon must be clipped to the left half")


func test_a_node_clipped_away_entirely_draws_nothing() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(10, 10))
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(100, 100), Vector2(110, 100), Vector2(110, 110), Vector2(100, 110)]:
		clip.add_anchor(p)
	doc.svg.get_node(id).clip_subpaths = [clip]
	assert_empty(c.view_svg_polygons(id))


## --- hole_of bridged fill (_holes_by_parent / _draw_bridged_face_fill / _face_hole_cache) --------
## See CanvasView._holes_by_parent's own doc comment and SVG_ASSETS.md's "Converting an SVG asset to
## the grid model": a hole_of-linked face with a fully transparent fill gets bridged into its
## parent's own fill draw (a real cutout), instead of drawn as a separate flatly-stacked face (an
## invisible no-op under plain alpha-over compositing).

func _face_with_hole(hole_alpha: float = 0.0) -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var parent := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.BLACK)
	var hole := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 1, layer, Color(0, 0, 0, hole_alpha))
	doc.faces.get_face(hole).hole_of = parent
	return [c, doc, parent, hole]


func test_holes_by_parent_finds_a_transparent_linked_hole() -> void:
	var made := _face_with_hole()
	var c: CanvasView = made[0]
	var parent: int = made[2]
	var hole: int = made[3]
	var by_parent := c._holes_by_parent()
	assert_true(by_parent.has(parent))
	assert_true((by_parent[parent] as Array).has(hole))


func test_holes_by_parent_ignores_a_recolored_hole() -> void:
	# alpha > 0 -- the user picked a real color, this is no longer meant to be a cutout.
	var made := _face_with_hole(0.6)
	var c: CanvasView = made[0]
	var parent: int = made[2]
	assert_false(c._holes_by_parent().has(parent))


## The bridged fill had no self-crossing recovery of its own: a hole-bearing face whose OUTER ring
## crosses itself failed ear clipping and drew nothing, while `_face_points` (hole-less faces) already
## fell back to `_planarized_polygon`.
func test_draw_bridged_face_fill_recovers_a_self_crossing_outer_ring() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	# A bowtie (two lobes meeting at (20, 20)) with a small hole inside its right lobe.
	var b1 := doc.vertices.add(Vector2i(0, 0))
	var b2 := doc.vertices.add(Vector2i(40, 40))
	var b3 := doc.vertices.add(Vector2i(40, 0))
	var b4 := doc.vertices.add(Vector2i(0, 40))
	var parent := doc.faces.add(PackedInt32Array([b1, b2, b3, b4]), layer, Color.BLACK)
	var h1 := doc.vertices.add(Vector2i(34, 18))
	var h2 := doc.vertices.add(Vector2i(37, 20))
	var h3 := doc.vertices.add(Vector2i(34, 22))
	var hole := doc.faces.add(PackedInt32Array([h1, h2, h3]), layer, Color(0, 0, 0, 0))
	doc.faces.get_face(hole).hole_of = parent
	var raw := SvgFlatten.bridged_polygon(c._face_world_points(doc.faces.get_face(parent)),
			[c._face_world_points(doc.faces.get_face(hole))])
	assert_empty(Geometry2D.triangulate_polygon(raw))  # guards that this really is the failing shape
	c._draw_bridged_face_fill(doc.faces.get_face(parent), parent, [hole], 1.0)
	assert_not_empty((c._face_hole_cache[parent] as Dictionary)["idx"])


## Real bug, 2026-09-20 (`maga_cc/hood`'s Layer Border): a HOLE ring that crosses itself (a refit
## cubic looping at a sub-0.1-cell feature) fails the whole bridged ear clipping, and planarizing the
## keyholed ring came back empty -- the border drew transparent at most zoom levels. The hole is cut
## out by Clipper instead, so the fill survives with the hole the right size. The hood's own hole
## defeats ear clipping only by float-rounding luck, so this uses an integer-coordinate ring that does
## it deterministically: a 20x20 square whose bottom side detours up through itself, its 4x16 middle
## strip winding twice -- 380 cells² under the nonzero fill the canvas already implies.
func test_draw_bridged_face_fill_recovers_a_self_crossing_hole_ring() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var o1 := doc.vertices.add(Vector2i(0, 0))
	var o2 := doc.vertices.add(Vector2i(40, 0))
	var o3 := doc.vertices.add(Vector2i(40, 40))
	var o4 := doc.vertices.add(Vector2i(0, 40))
	var parent := doc.faces.add(PackedInt32Array([o1, o2, o3, o4]), layer, Color.BLACK)
	var ring: Array[Vector2i] = [Vector2i(10, 10), Vector2i(30, 10), Vector2i(30, 30), Vector2i(20, 30),
		Vector2i(20, 12), Vector2i(24, 12), Vector2i(24, 28), Vector2i(10, 28)]
	var loop := PackedInt32Array()
	for p in ring:
		loop.append(doc.vertices.add(p))
	var hole := doc.faces.add(loop, layer, Color(0, 0, 0, 0))
	doc.faces.get_face(hole).hole_of = parent
	var raw := SvgFlatten.bridged_polygon(c._face_world_points(doc.faces.get_face(parent)),
			[c._face_world_points(doc.faces.get_face(hole))])
	assert_empty(Geometry2D.triangulate_polygon(raw))  # guards that this really is the failing shape
	c._draw_bridged_face_fill(doc.faces.get_face(parent), parent, [hole], 1.0)
	var entry: Dictionary = c._face_hole_cache[parent]
	var world: PackedVector2Array = entry["world"]
	var idx: PackedInt32Array = entry["idx"]
	assert_not_empty(idx)
	var area := 0.0
	for t in range(0, idx.size(), 3):
		area += absf((world[idx[t + 1]] - world[idx[t]]).cross(world[idx[t + 2]] - world[idx[t]])) * 0.5
	assert_lt(absf(area - (1600.0 - 380.0)), 1.0)


func test_draw_bridged_face_fill_populates_its_own_cache() -> void:
	var made := _face_with_hole()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var parent: int = made[2]
	var hole: int = made[3]
	c._draw_bridged_face_fill(doc.faces.get_face(parent), parent, [hole], 1.0)
	assert_true(c._face_hole_cache.has(parent))
	var entry: Dictionary = c._face_hole_cache[parent]
	assert_not_empty(entry["idx"])
	# The bridged polygon includes the hole's own points (a keyhole splice into the outer ring), so
	# it carries more vertices than the plain 4-corner outer shape alone.
	assert_gt((entry["world"] as PackedVector2Array).size(), 4)


func test_face_hole_cache_drops_entries_for_deleted_faces() -> void:
	var made := _face_with_hole()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var parent: int = made[2]
	var hole: int = made[3]
	c._draw_bridged_face_fill(doc.faces.get_face(parent), parent, [hole], 1.0)
	assert_true(c._face_hole_cache.has(parent))
	doc.faces.remove(parent)
	doc.faces.remove(hole)
	c._prune_face_hole_cache()
	assert_false(c._face_hole_cache.has(parent))


func test_face_hole_cache_clears_on_document_switch() -> void:
	var made := _face_with_hole()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var parent: int = made[2]
	var hole: int = made[3]
	c._draw_bridged_face_fill(doc.faces.get_face(parent), parent, [hole], 1.0)
	assert_not_empty(c._face_hole_cache)
	c.set_document(AssetDocument.new())
	assert_empty(c._face_hole_cache)


# --- viewport cull (see CanvasView._cull_rect) ---

func test_face_in_view_is_drawn() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)  # visible world rect is (-2.5,-2.5) 10x10 -- the shape sits inside it
	assert_true(c.view_face_is_drawn(fid))


func test_face_just_outside_the_viewport_is_still_drawn() -> void:
	# The cull rect is padded by a FULL viewport on every side precisely so a curved edge's bulge can
	# never be culled away -- a face sitting just off-screen must survive the test.
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(12, 12), 2, layer, Color.RED)  # corners 10..14
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)  # visible: (-2.5,-2.5) 10x10, so the shape is off-screen; padded: (-12.5,-12.5) 30x30
	assert_true(c.view_face_is_drawn(fid))


func test_face_far_outside_the_viewport_is_culled() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var near := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var far := TopologyOps.add_default_shape(doc, Vector2i(4000, 4000), 2, layer, Color.BLUE)
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)
	assert_true(c.view_face_is_drawn(near))
	assert_false(c.view_face_is_drawn(far))


func test_zooming_out_brings_a_culled_face_back() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(200, 200), 2, layer, Color.RED)
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)
	assert_false(c.view_face_is_drawn(fid))
	c.set_zoom(0.05)  # 240 px / (24 * 0.05) = 200 cells across -- the shape is back in range
	assert_true(c.view_face_is_drawn(fid))


## --- Line stroke band cache (_line_poly_cache, .claude/docs/LINES.md) -----------------------------

func _stroked_line() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(10, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	return [c, doc, lid]


func test_stroked_line_yields_at_least_one_band() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var bands := c.view_line_points(doc.lines.get_line(lid), lid)
	assert_not_empty(bands)


func test_strokeless_line_yields_no_bands() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	doc.lines.clear_stroke(lid)
	assert_empty(c.view_line_points(doc.lines.get_line(lid), lid))


func test_line_cache_signature_unaffected_by_color_change() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var l := doc.lines.get_line(lid)
	c.view_line_points(l, lid)
	var sig1: PackedFloat32Array = c._line_poly_cache[lid]["sig"]
	doc.lines.set_stroke_color(lid, Color.GREEN)
	c.view_line_points(l, lid)
	var sig2: PackedFloat32Array = c._line_poly_cache[lid]["sig"]
	assert_eq(sig1, sig2)


func test_line_cache_rebuilds_on_width_change() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var l := doc.lines.get_line(lid)
	var before := c.view_line_points(l, lid)
	doc.lines.set_stroke_width(lid, 3.0)
	var sig_before: PackedFloat32Array = c._line_poly_cache[lid]["sig"]
	var after := c.view_line_points(l, lid)
	assert_ne(c._line_poly_cache[lid]["sig"], sig_before)
	assert_ne(after, before)


func test_line_poly_cache_drops_entries_for_deleted_lines() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	c.view_line_points(doc.lines.get_line(lid), lid)
	assert_true(c._line_poly_cache.has(lid))
	doc.lines.remove(lid)
	c._prune_line_poly_cache()
	assert_false(c._line_poly_cache.has(lid))


func test_line_poly_cache_clears_on_document_switch() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	c.view_line_points(doc.lines.get_line(lid), lid)
	assert_not_empty(c._line_poly_cache)
	c.set_document(AssetDocument.new())
	assert_empty(c._line_poly_cache)


func test_line_skeleton_points_trace_the_chain_not_the_band() -> void:
	var made: Array = _stroked_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var l := doc.lines.get_line(lid)
	var skel := c.view_line_skeleton_points(l)
	assert_eq(skel.size(), 2)
	assert_eq(skel[0], c.view_cell_to_screen(Vector2i(0, 0)))
	assert_eq(skel[1], c.view_cell_to_screen(Vector2i(10, 0)))


## --- ShapeSubtract preview (see .claude/docs/SUBTRACT.md) --------------------------------

func test_shape_ghost_arms_and_records_hidden_fids() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.has_shape_ghost())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_shape_ghost([ring], PackedColorArray([Color.RED]), PackedInt32Array([5, 6]))
	assert_true(c.has_shape_ghost())
	assert_true(c._ghost_hidden.has(5))
	assert_true(c._ghost_hidden.has(6))
	assert_false(c._ghost_hidden.has(7))


func test_clear_shape_ghost_resets_state() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_shape_ghost([ring], PackedColorArray([Color.RED]), PackedInt32Array([5]))
	c.clear_shape_ghost()
	assert_false(c.has_shape_ghost())
	assert_false(c._ghost_hidden.has(5))


func test_clear_shape_ghost_is_a_no_op_when_unarmed() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.clear_shape_ghost()  # must not throw
	assert_false(c.has_shape_ghost())


func test_document_switch_clears_the_shape_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_shape_ghost([ring], PackedColorArray([Color.RED]), PackedInt32Array([5]))
	assert_true(c.has_shape_ghost())
	c.set_document(AssetDocument.new())  # face ids restart at 1 -- a stale preview would be wrong
	assert_false(c.has_shape_ghost())
	assert_false(c._ghost_hidden.has(5))


# --- the whole-asset ghost (Fit Canvas, .claude/docs/FIT_CANVAS.md) --------------------------

func _asset_ghost_args() -> Dictionary:
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]
	return {
		"rings": [ring] as Array[PackedVector2Array],
		"colors": PackedColorArray([Color.RED]),
		"indices": [Geometry2D.triangulate_polygon(ring)] as Array[PackedInt32Array],
		"frame": Rect2i(-1, -1, 6, 6),
	}


func test_asset_ghost_arms_exclusively_and_records_its_frame() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.set_asset_ghost(a["rings"], a["colors"], a["indices"], a["frame"])
	assert_true(c.has_shape_ghost())
	assert_true(c._ghost_exclusive)
	assert_eq(c._ghost_frame, Rect2i(-1, -1, 6, 6))
	assert_size(c._ghost_indices, 1)


func test_clear_shape_ghost_also_ends_an_asset_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.set_asset_ghost(a["rings"], a["colors"], a["indices"], a["frame"])
	c.clear_shape_ghost()
	assert_false(c.has_shape_ghost())
	assert_false(c._ghost_exclusive)
	assert_empty(c._ghost_indices)
	assert_eq(c._ghost_frame, Rect2i())


## One shared channel: arming a per-shape ghost must end a whole-asset one, or the original art
## would stay hidden under a ghost that no longer describes it.
func test_arming_a_shape_ghost_ends_exclusivity() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.set_asset_ghost(a["rings"], a["colors"], a["indices"], a["frame"])
	c.set_shape_ghost(a["rings"], a["colors"], PackedInt32Array([1]))
	assert_true(c.has_shape_ghost())
	assert_false(c._ghost_exclusive)


func test_document_switch_clears_an_asset_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.set_asset_ghost(a["rings"], a["colors"], a["indices"], a["frame"])
	c.set_document(AssetDocument.new())
	assert_false(c.has_shape_ghost())
	assert_false(c._ghost_exclusive)


# --- Simplify preview: in-place ghost + hidden selection affordances ---------------------------

func test_selection_outline_hidden_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.selection_outline_hidden())
	c.set_selection_outline_hidden(true)
	assert_true(c.selection_outline_hidden())
	c.set_selection_outline_hidden(false)
	assert_false(c.selection_outline_hidden())


## Pinned (selected) curve handles are a selection affordance: hidden while the outline is, and
## dropped from the hit-test scope too so nothing invisible stays grabbable. The hovered one stays.
func test_hidden_selection_outline_drops_pinned_curve_handles_but_keeps_the_hovered_one() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_curve_handles(3)
	c.set_curve_handle_pins([1, 2] as Array[int])
	assert_eq(c.curve_handle_scope_ids(), [3, 1, 2] as Array[int])
	c.set_selection_outline_hidden(true)
	assert_eq(c.curve_handle_scope_ids(), [3] as Array[int])


func test_in_place_shape_ghost_arms_maps_rings_by_fid_and_clears() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_shape_ghost_in_place([ring], PackedColorArray([Color.RED]),
		[Geometry2D.triangulate_polygon(ring)] as Array[PackedInt32Array], PackedInt32Array([5]),
		PackedInt32Array([5]), [ring] as Array[PackedVector2Array], PackedVector2Array([Vector2(0, 0)]),
		PackedVector2Array([Vector2(1, 1)]))
	assert_true(c.has_shape_ghost())
	assert_true(c._ghost_in_place)
	assert_eq(c._ghost_by_fid.get(5, -1), 0)
	assert_true(c._ghost_hidden.has(5))
	c.clear_shape_ghost()
	assert_false(c.has_shape_ghost())
	assert_false(c._ghost_in_place)
	assert_true(c._ghost_by_fid.is_empty())


## Subtract's own ghost stays the translucent overlay: arming it must end any in-place mode.
func test_plain_shape_ghost_ends_in_place_mode() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.set_shape_ghost_in_place([ring], PackedColorArray([Color.RED]),
		[PackedInt32Array()] as Array[PackedInt32Array], PackedInt32Array([5]), PackedInt32Array([5]),
		[] as Array[PackedVector2Array], PackedVector2Array(), PackedVector2Array())
	c.set_shape_ghost([ring], PackedColorArray([Color.RED]), PackedInt32Array([6]))
	assert_false(c._ghost_in_place)
	assert_true(c._ghost_by_fid.is_empty())


## Ear clipping is not a simplicity test: a hole with a small self-crossing loop can triangulate fine
## on its own and still break the bridged polygon. `_bridge_planarized_rings` self-unions every ring
## and bridges again directly -- the cheap recovery that replaced a ~2.8s chained Clipper carve on a
## real 78-hole outline (2026-09-23). The filled area is the outer minus the hole's union.
func test_bridge_planarized_rings_recovers_a_hole_with_a_small_self_crossing() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var outer: PackedVector2Array = [Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)]
	# A 20x20 square hole whose top edge folds back over itself between x=45 and x=47.
	var hole: PackedVector2Array = [Vector2(40, 40), Vector2(40, 60), Vector2(45, 60), Vector2(47, 62),
		Vector2(47, 58), Vector2(49, 60), Vector2(60, 60), Vector2(60, 40)]
	var res := c._bridge_planarized_rings(outer, [hole])
	assert_false(res.is_empty())
	var world: PackedVector2Array = res["world"]
	var idx: PackedInt32Array = res["idx"]
	var area := 0.0
	for i in range(0, idx.size(), 3):
		area += absf((world[idx[i + 1]] - world[idx[i]]).cross(world[idx[i + 2]] - world[idx[i]])) * 0.5
	assert_lt(area, 10000.0 - 390.0)  # the hole really is cut out ...
	assert_gt(area, 10000.0 - 420.0)  # ... and only the hole


func test_bridge_planarized_rings_gives_up_on_a_hole_outside_every_piece() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var outer: PackedVector2Array = [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]
	var hole: PackedVector2Array = [Vector2(20, 20), Vector2(20, 25), Vector2(25, 25), Vector2(25, 20)]
	assert_true(c._bridge_planarized_rings(outer, [hole]).is_empty())
