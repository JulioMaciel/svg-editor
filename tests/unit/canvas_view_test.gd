extends "res://tests/framework/node_test_case.gd"
## CanvasView: view-state logic (zoom clamps & changes; document/selection injection is safe).
## Pixel rendering is verified by running the EXE, not headlessly (dummy renderer draws nothing).

const Fx := preload("res://tests/framework/holes_fixture.gd")


func test_zoom_in_increases_and_clamps() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.get_zoom(), 1.0)
	c.zoom_at(Vector2(100, 100), 1.5)
	assert_gt(c.get_zoom(), 1.0)
	for _i in 30:
		c.zoom_at(Vector2(100, 100), 2.0)
	assert_lt(c.get_zoom(), CanvasCamera.MAX_ZOOM + 0.01)
	assert_gt(c.get_zoom(), 8.0)  # zooms past the old 8x cap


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
	assert_eq(c.get_zoom(), 64.0)  # MAX_ZOOM
	c.set_zoom(0.0000001)
	assert_eq(c.get_zoom(), 0.001)  # MIN_ZOOM


func _side_button(index: MouseButton, pressed: bool) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = index
	mb.pressed = pressed
	mb.position = Vector2(50, 50)
	return mb


func test_side_button_4_zooms_in_five_wheel_notches() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.input.button(_side_button(MOUSE_BUTTON_XBUTTON1, true))
	assert_true(absf(c.get_zoom() - pow(1.1, 5.0)) < 0.0001)


func test_side_button_5_zooms_out_five_wheel_notches() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.input.button(_side_button(MOUSE_BUTTON_XBUTTON2, true))
	assert_true(absf(c.get_zoom() - pow(1.1, -5.0)) < 0.0001)


func test_side_button_release_does_not_zoom() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.input.button(_side_button(MOUSE_BUTTON_XBUTTON1, false))
	c.input.button(_side_button(MOUSE_BUTTON_XBUTTON2, false))
	assert_eq(c.get_zoom(), 1.0)


func test_side_buttons_zoom_even_during_a_shape_preview() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.previews.set_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)])
	var scrolled := [false]
	c.pointer_scrolled.connect(func(_d: int) -> void: scrolled[0] = true)
	c.input.button(_side_button(MOUSE_BUTTON_XBUTTON1, true))
	assert_gt(c.get_zoom(), 1.0)
	assert_false(scrolled[0])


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
	c.input.button(mb)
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
	c.input.button(mb)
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
	c.input.button(mb)
	assert_gt(c.get_zoom(), before)


func test_alt_wheel_defers_to_dup_scale_preview_fine_step() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var face: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.previews.set_dup_scale([face], [], ScaleOps.ScaleMode.UNIFORM)
	var deltas: Array[int] = []
	c.pointer_scrolled.connect(func(d: int) -> void: deltas.append(d))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.alt_pressed = true
	mb.position = Vector2(50, 50)
	c.input.button(mb)
	assert_eq(deltas, [1])


func test_wheel_emits_pointer_scrolled_when_shape_preview_active() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.previews.set_shape([Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)])
	var deltas: Array[int] = []
	c.pointer_scrolled.connect(func(d: int) -> void: deltas.append(d))
	var before := c.get_zoom()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_WHEEL_UP
	up.pressed = true
	c.input.button(up)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	down.pressed = true
	c.input.button(down)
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


## The same rule through a REAL resize (what a docked strip or panel appearing does to the host): a
## freeform doc keeps its zoom and the world point at the canvas's top-left; the lost height is cropped.
func test_a_host_height_change_keeps_a_freeform_docs_view() -> void:
	var host := Control.new()
	host.size = Vector2(800, 900)
	_mount(host)
	var c := CanvasView.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(c)
	c.set_document(AssetDocument.new())  # freeform
	c.set_base_cell_px(24.0)
	c.set_zoom(0.75)
	var origin_before := c.view_cell_to_screen(Vector2i.ZERO)
	host.size = Vector2(800, 700)
	assert_eq(c.get_zoom(), 0.75)
	assert_eq(c.view_cell_to_screen(Vector2i.ZERO), origin_before)
	host.size = Vector2(800, 900)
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
	c.input.motion(m1)
	var m2 := InputEventMouseMotion.new()
	m2.position = Vector2(103, 102)  # a few px away — same grid cell (2,2) at the default view
	c.input.motion(m2)
	assert_eq(hovers.size(), 2)      # hover re-picks on both motions
	assert_eq(cell_moves.size(), 1)  # but the cell only changed once
	assert_eq(hovers[0], hovers[1])  # ...and both motions are in the same cell


## The Layers panel mirrors the canvas hover: `hover_changed` fires once per real change only.
func test_set_hover_emits_hover_changed_on_a_change_only() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[Vector2i] = []
	c.hover_changed.connect(func(kind: int, id: int) -> void: got.append(Vector2i(kind, id)))
	c.highlights.set_hover(SelectionModel.Kind.FACE, 3)
	c.highlights.set_hover(SelectionModel.Kind.FACE, 3)
	c.highlights.clear_hover()
	assert_eq(got, [Vector2i(SelectionModel.Kind.FACE, 3), Vector2i(Picker.NONE, -1)])


func test_set_hover_preview_populates_and_clear_resets() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.highlights.set_hover_preview({"vertices": [1, 2], "edges": [5], "faces": [9]})
	assert_true(c.highlights.preview_v.has(1))
	assert_true(c.highlights.preview_v.has(2))
	assert_true(c.highlights.preview_e.has(5))
	assert_true(c.highlights.preview_f.has(9))
	c.highlights.clear_hover_preview()
	assert_true(c.highlights.preview_v.is_empty())
	assert_true(c.highlights.preview_e.is_empty())
	assert_true(c.highlights.preview_f.is_empty())


func test_set_hover_preview_replaces_previous_contents() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.highlights.set_hover_preview({"vertices": [1], "edges": [], "faces": []})
	c.highlights.set_hover_preview({"vertices": [2], "edges": [], "faces": []})
	assert_false(c.highlights.preview_v.has(1))
	assert_true(c.highlights.preview_v.has(2))


func test_set_svg_hover_and_clear_svg_hover() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.svg_paint.set_hover(3)
	assert_eq(c.svg_paint.hover_id, 3)
	c.svg_paint.clear_hover()
	assert_eq(c.svg_paint.hover_id, -1)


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
	c.scope.set_edit_focus([v])
	c.set_cursor_for_test(c.view_cell_to_screen(Vector2i(1, 0)))
	var hit := c.pick_at_cursor_mode_scoped(EditTool.Mode.VERTEX)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], v)


func test_tile_grid_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.guides.is_tile_grid())
	c.guides.set_tile_grid(true, 16)
	assert_true(c.guides.is_tile_grid())
	assert_eq(c.guides.tile_grid_scale(), 16)
	c.guides.set_tile_grid(false, 16)
	assert_false(c.guides.is_tile_grid())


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


## edges_visible() gates only the hover/selection highlights -- no tool-driven half: on regardless of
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


func test_edge_wire_visible_is_and_gated() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.edge_wire_visible())  # default: no edge-picking mode pushed yet
	c.set_show_edge_wire(true)
	assert_true(c.edge_wire_visible())
	c.set_pref_edges(false)
	assert_false(c.edge_wire_visible())
	c.set_pref_edges(true)
	c.set_show_edge_wire(false)
	assert_false(c.edge_wire_visible())


## Regression: edges have no outline of their own, so Edge mode with "Show edges" on drew nothing but
## hover/selection highlights. The wireframe is recorded by the art pass: one closed ring per visible
## face, none for a hidden one.
func test_the_art_pass_records_one_wire_ring_per_visible_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(3, 3), 2, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(7, 3), 2, layer, Color.RED)
	var hidden := TopologyOps.add_default_shape(doc, Vector2i(3, 7), 2, layer, Color.RED)
	doc.faces.get_face(hidden).hidden = true
	var c: CanvasView = await _recorded_canvas(doc)
	assert_eq(c.view_wire_path_count(), 0, "not an edge-picking mode")
	c.set_show_edge_wire(true)
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 2)
	c.set_pref_edges(false)
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 0, "the View Options pref hides it")


## View Options "Seams" off (the default): a compound's shared cut line leaves both pieces' wire rings
## and draws ONCE, dimmed -- its two twins would stack their alpha. On: every face its closed ring.
func test_the_wireframe_dims_a_compound_seam_once_unless_seams_are_shown() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := _wire_rect(doc, layer, [Vector2(1, 1), Vector2(3, 1), Vector2(3, 3), Vector2(1, 3)])
	var part := _wire_rect(doc, layer, [Vector2(3, 1), Vector2(5, 1), Vector2(5, 3), Vector2(3, 3)])
	doc.faces.get_face(part).part_of = primary
	TopologyOps.add_default_shape(doc, Vector2i(7, 7), 1, layer, Color.RED)  # a plain shape: its ring as ever
	var c: CanvasView = await _recorded_canvas(doc)
	assert_false(c.is_pref_seams())
	c.set_show_edge_wire(true)
	await _await_frames(2)
	assert_eq(c.view_wire_seam_count(), 1, "one dimmed seam for the two twin sides")
	assert_eq(c.view_wire_path_count(), 4, "each piece's open run, the plain ring, the seam")
	c.set_pref_seams(true)
	await _await_frames(2)
	assert_eq(c.view_wire_seam_count(), 0)
	assert_eq(c.view_wire_path_count(), 3, "every face its own closed ring")


func _wire_rect(doc: AssetDocument, layer: int, corners: Array) -> int:
	var ids := PackedInt32Array()
	for p: Vector2 in corners:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BLUE)


## Two squares meeting at ONE shared vertex (the corner at (4,4)): `[left_face, right_face]`.
func _wire_corner_pair(doc: AssetDocument, layer: int) -> Array[int]:
	var shared := doc.vertices.add(Vector2(4, 4))
	var left := PackedInt32Array([doc.vertices.add(Vector2(0, 0)), doc.vertices.add(Vector2(4, 0)), shared,
		doc.vertices.add(Vector2(0, 4))])
	var right := PackedInt32Array([shared, doc.vertices.add(Vector2(8, 4)), doc.vertices.add(Vector2(8, 8)),
		doc.vertices.add(Vector2(4, 8))])
	var out: Array[int] = []
	for loop: PackedInt32Array in [left, right]:
		for i in loop.size():
			doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
		out.append(doc.faces.add(loop, layer, Color.BLUE))
	return out


func _loop_ids(doc: AssetDocument, fid: int) -> Array[int]:
	var out: Array[int] = []
	for v in doc.faces.get_face(fid).loop:
		out.append(int(v))
	return out


## The Layers panel's edit focus scopes the wireframe to the picked shape: no hairline for any other shape,
## not even one meeting it at a shared corner. Clearing the focus brings every ring back; asserting the same
## focus again re-records nothing.
func test_the_wireframe_follows_the_edit_focus() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _wire_corner_pair(doc, layer)
	TopologyOps.add_default_shape(doc, Vector2i(14, 3), 2, layer, Color.RED)  # a third shape, linked to nothing
	var c: CanvasView = await _recorded_canvas(doc)
	c.set_show_edge_wire(true)
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 3, "no focus: every visible face")
	c.scope.set_edit_focus(_loop_ids(doc, pair[0]))
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 1, "only the focused shape -- not the one sharing its corner")
	var serial := c._art_serial
	c.scope.set_edit_focus(_loop_ids(doc, pair[0]))
	await _await_frames(2)
	assert_eq(c._art_serial, serial, "the same focus again re-records nothing")
	c.scope.set_edit_focus(_loop_ids(doc, pair[1]))
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 1, "the other half of the pair")
	c.scope.clear_edit_focus()
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 3, "no focus again: every ring")


## A freshly minted vertex joins the focus (`add_edit_focus_vertex`); a face drawn on it is whole in the focus.
func test_the_wireframe_takes_in_a_vertex_added_to_the_focus() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _wire_corner_pair(doc, layer)
	var c: CanvasView = await _recorded_canvas(doc)
	c.set_show_edge_wire(true)
	c.scope.set_edit_focus(_loop_ids(doc, pair[0]))
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 1)
	for v in _loop_ids(doc, pair[1]):
		c.scope.add_edit_focus_vertex(v)
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 2, "the right square's vertices joined the focus")


## A Line is scoped like a face: its chain must be whole in the focus.
func test_the_wireframe_scopes_a_line_to_the_focus_too() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(1, 1))
	var b := doc.vertices.add(Vector2(4, 1))
	doc.edges.add(a, b, layer)
	doc.lines.add(PackedInt32Array([a, b]), layer)
	var p := doc.vertices.add(Vector2(1, 5))
	var q := doc.vertices.add(Vector2(4, 5))
	doc.edges.add(p, q, layer)
	doc.lines.add(PackedInt32Array([p, q]), layer)
	var c: CanvasView = await _recorded_canvas(doc)
	c.set_show_edge_wire(true)
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 2)
	c.scope.set_edit_focus([a, b] as Array[int])
	await _await_frames(2)
	assert_eq(c.view_wire_path_count(), 1, "only the focused Line's chain")


## Without the wireframe the art never reads the focus, so a pick repaints only the overlay layers -- Vertex
## mode must not pay a full re-record per row click.
func test_a_focus_change_without_the_wireframe_leaves_the_art_alone() -> void:
	var doc := AssetDocument.new()
	var pair := _wire_corner_pair(doc, doc.layers.order()[0])
	var c: CanvasView = await _recorded_canvas(doc)
	var serial := c._art_serial
	c.scope.set_edit_focus(_loop_ids(doc, pair[0]))
	await _await_frames(2)
	assert_eq(c._art_serial, serial)
	c.scope.clear_edit_focus()
	await _await_frames(2)
	assert_eq(c._art_serial, serial)


func test_line_preview_set_and_clear() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.previews.has_line())
	c.previews.set_line(PackedVector2Array([Vector2(0, 0), Vector2(1, 0)]), 1.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_true(c.previews.has_line())
	c.previews.clear_line()
	assert_false(c.previews.has_line())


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
	c.set_base_cell_px(CanvasCamera.BASE_CELL_PX * 2.0)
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
	c.scope.set_edit_focus([v1, v2])  # as if layer_a's row were selected in the Layers panel
	assert_true(c.scope.vertex_in_edit_scope(v1))
	assert_false(c.scope.vertex_in_edit_scope(v3))
	c.scope.set_edit_focus([v3, v4])  # switching the panel selection to layer_b instead
	assert_false(c.scope.vertex_in_edit_scope(v1))
	assert_true(c.scope.vertex_in_edit_scope(v3))


func test_edit_scope_empty_focus_is_unrestricted() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(v1, v2, layer_id)
	assert_true(c.scope.vertex_in_edit_scope(v1))  # nothing selected in the Layers panel -- no restriction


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
	c.scope.set_edit_focus([v1, v2])
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.VERTEX, v1)  # select one of the focused shape's own vertices, e.g. to drag it
	assert_true(c.scope.vertex_in_edit_scope(v1))
	assert_true(c.scope.vertex_in_edit_scope(v2))  # sibling handle stays visible -- union, not override
	assert_false(c.scope.vertex_in_edit_scope(v3))  # still outside the focused shape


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
	c.scope.set_edit_focus([v1, v2])
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.VERTEX, v3)  # selected via a Layers panel "Select ..." action elsewhere
	assert_true(c.scope.vertex_in_edit_scope(v1))  # focused shape still shows
	assert_true(c.scope.vertex_in_edit_scope(v3))  # union: the separately-selected vertex shows too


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
	c.scope.set_edit_focus([v1, v2])
	c.scope.clear_edit_focus()  # as if nothing is selected in the Layers panel anymore
	assert_true(c.scope.vertex_in_edit_scope(v1))
	assert_true(c.scope.vertex_in_edit_scope(v3))  # unrestricted -- both layers show


func test_is_in_edit_scope_edge_and_face_restricted_by_focus() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED)
	var eid_a: int = TopologyQueries.boundary_edge_ids(doc, fid_a)[0]
	var eid_b: int = TopologyQueries.boundary_edge_ids(doc, fid_b)[0]
	var comp_a := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts_a: Array[int] = []
	for v in comp_a["vertices"]:
		verts_a.append(int(v))
	c.scope.set_edit_focus(verts_a)  # as if layer_a's shape were the only thing selected in the panel
	assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_a))
	assert_false(c.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_b))
	assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid_a))
	assert_false(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))


func test_is_in_edit_scope_focused_shape_excludes_sibling_on_same_layer() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_id, Color.RED)
	var eid_b: int = TopologyQueries.boundary_edge_ids(doc, fid_b)[0]
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	c.scope.set_edit_focus(verts)
	assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid_a))
	assert_false(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))
	assert_false(c.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid_b))


func test_is_in_edit_scope_real_selection_shows_even_outside_focus() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED)
	var comp_a := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid_a)
	var verts_a: Array[int] = []
	for v in comp_a["vertices"]:
		verts_a.append(int(v))
	c.scope.set_edit_focus(verts_a)
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.FACE, fid_b)
	assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid_b))  # explicitly selected -- union includes it too


func test_is_in_edit_scope_selecting_one_edge_of_focused_shape_keeps_siblings_in_scope() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer_id := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var boundary: Array[int] = TopologyQueries.boundary_edge_ids(doc, fid)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	c.scope.set_edit_focus(verts)
	var sel := SelectionModel.new()
	c.set_selection(sel)
	sel.add(SelectionModel.Kind.EDGE, boundary[0])  # e.g. pressing one edge to drag it
	for eid in boundary:
		assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid))  # every boundary edge stays in scope
	assert_true(c.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid))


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
	assert_true(c.scope.vertex_on_visible_layer(v1))
	doc.edges.set_hidden(eid, true)
	assert_false(c.scope.vertex_on_visible_layer(v1))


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
	assert_true(c.scope.vertex_on_visible_layer(v1))


func test_vertex_hidden_when_sole_owner_face_hidden() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.WHITE)
	var v1 := doc.faces.get_face(fid).loop[0]
	assert_true(c.scope.vertex_on_visible_layer(v1))
	ShapeVisibility.set_shape_hidden(doc, fid, true)
	assert_false(c.scope.vertex_on_visible_layer(v1))


func test_vertex_hidden_when_owner_layer_not_visible() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var layer := doc.layers.order()[0]
	doc.edges.add(v1, v2, layer)
	assert_true(c.scope.vertex_on_visible_layer(v1))
	doc.layers.set_visible(layer, false)
	assert_false(c.scope.vertex_on_visible_layer(v1))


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
## resolution -- direct ear-clipping then fails outright and `CanvasDraw.indexed_polygon`'s
## `idx.is_empty()` guard drew NOTHING for the fill, while the boundary/outline (which never goes
## through this triangulation) kept drawing fine: a shape that "loses its color" while its outline
## still traces correctly. Hit on a real asset with one region ~60k cells² (a hood's main body).
## `SvgFlatten.planarize` already existed and was already wired into the SVG kind's own node
## rendering for the identical failure (see the SVG-side
## `test_a_self_crossing_fill_splits_into_pieces_that_all_triangulate`) but the grid kind's own
## `_face_points`/`CanvasPolyCache.faces` never got the same fallback -- this pins that it now does.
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
	var idx: PackedInt32Array = c._polys.faces[fid]["idx"]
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
## See ViewCurveSampler.steps / _face_poly_cache: a redraw runs on every motion event of every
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
	assert_true(c._polys.faces.has(fid))
	doc.faces.remove(fid)
	c._polys.prune_faces()
	assert_false(c._polys.faces.has(fid))


func test_face_polygon_cache_clears_on_document_switch() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	c.view_face_points(doc.faces.get_face(made[2]), made[2])
	assert_not_empty(c._polys.faces)
	c.set_document(AssetDocument.new())  # face ids restart at 1 -- a stale entry would draw the wrong shape
	assert_empty(c._polys.faces)


## --- outline draw cache (`CanvasPolyCache.outlines`, see .claude/docs/SHAPE_OUTLINES.md) -----------------------

func _outlined_face() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, doc.layers.order()[0], Color.RED)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	return [c, doc, fid]


func test_outlined_face_yields_at_least_one_band() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var bands := c.view_outline_points(doc.faces.get_face(fid), fid)
	assert_not_empty(bands)


func test_unoutlined_face_yields_no_bands() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	doc.faces.clear_outline(fid)
	assert_empty(c.view_outline_points(doc.faces.get_face(fid), fid))


## The design point `CanvasPolyCache.outline_signature` documents: outline_color is deliberately excluded from the
## cache key, so a colour-only edit must not perturb the cached signature (and therefore triggers
## no rebuild) -- proven directly against the real cache, not just "the drawn result looks right".
func test_outline_cache_signature_unaffected_by_color_change() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	c.view_outline_points(f, fid)
	var sig1: PackedFloat32Array = c._polys.outlines[fid]["sig"]
	doc.faces.set_outline_color(fid, Color.GREEN)
	c.view_outline_points(f, fid)
	var sig2: PackedFloat32Array = c._polys.outlines[fid]["sig"]
	assert_eq(sig1, sig2)


## A width change DOES perturb the signature (it changes the resolved band shape) -- the cache must
## rebuild, and the drawn bands must actually grow.
func test_outline_cache_rebuilds_on_width_change() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	var before := c.view_outline_points(f, fid)
	doc.faces.set_outline_width(fid, 3.0)
	var sig_before: PackedFloat32Array = c._polys.outlines[fid]["sig"]
	var after := c.view_outline_points(f, fid)
	assert_ne(c._polys.outlines[fid]["sig"], sig_before)
	assert_ne(after, before)


## An outline's width/align/join must never invalidate the FILL's own `CanvasPolyCache.faces` -- that cache
## traces the face's plain loop, unaffected by anything outline-related (see `CanvasPolyCache.outline_signature`'s
## own doc comment: it starts FROM `CanvasPolyCache.face_signature`, never the reverse).
func test_face_poly_cache_unaffected_by_outline_width_change() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	var before := c.view_face_points(f, fid)
	doc.faces.set_outline_width(fid, 3.0)
	var after := c.view_face_points(f, fid)
	assert_eq(after, before)


func test_outline_poly_cache_drops_entries_for_deleted_faces() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	c.view_outline_points(doc.faces.get_face(fid), fid)
	assert_true(c._polys.outlines.has(fid))
	doc.faces.remove(fid)
	c._polys.prune_outlines()
	assert_false(c._polys.outlines.has(fid))


func test_outline_poly_cache_clears_on_document_switch() -> void:
	var made: Array = _outlined_face()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	c.view_outline_points(doc.faces.get_face(fid), fid)
	assert_not_empty(c._polys.outlines)
	c.set_document(AssetDocument.new())
	assert_empty(c._polys.outlines)


## --- edge_highlight_color (the CUBIC-vs-QUAD selection color split) ------------------------------

func test_edge_highlight_color_cubic_selection_is_its_own_orange() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	assert_eq(CanvasHighlights.edge_color(e, true), ThemeProvider.COLOR_EDGE_SELECTED_CUBIC)
	assert_ne(ThemeProvider.COLOR_EDGE_SELECTED_CUBIC, ThemeProvider.COLOR_EDGE_SELECTED)


func test_edge_highlight_color_straight_and_quad_share_the_selection_amber() -> void:
	var straight := EdgeData.new()
	var quad := EdgeData.new()
	quad.curve = EdgeData.CurveKind.QUAD
	assert_eq(CanvasHighlights.edge_color(straight, true), ThemeProvider.COLOR_EDGE_SELECTED)
	assert_eq(CanvasHighlights.edge_color(quad, true), ThemeProvider.COLOR_EDGE_SELECTED)


## Hover means one thing canvas-wide, so it stays cyan regardless of curve kind.
func test_edge_highlight_color_hover_is_cyan_for_every_kind() -> void:
	for kind in [EdgeData.CurveKind.STRAIGHT, EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]:
		var e := EdgeData.new()
		e.curve = kind
		assert_eq(CanvasHighlights.edge_color(e, false), ThemeProvider.COLOR_EDGE_HOVER)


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


func test_an_outlined_node_draws_its_outline_as_extra_geometry() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var doc: AssetDocument = pair[1]
	var id := _add_square(doc, Vector2.ZERO, Vector2(4, 4))
	assert_size(c.view_svg_polygons(id), 1)
	var n := doc.svg.get_node(id)
	n.stroke_none = false
	n.stroke_width = 1.0
	assert_size(c.view_svg_polygons(id), 2, "fill plus outline")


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


## `CanvasPolyCache._build_svg_entry` picks its second recovery off this: a list of empty index arrays would read as
## "planarize worked, it just drew nothing", and the carve behind it would never run.
func test_triangulate_each_reports_nothing_taking_as_an_empty_list() -> void:
	var c := CanvasView.new()
	_mount(c)
	var good := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var bad := PackedVector2Array([Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)])
	assert_empty(CanvasPolyCache.triangulate_each([bad] as Array[PackedVector2Array]), "a bowtie alone")
	assert_size(CanvasPolyCache.triangulate_each([bad, good] as Array[PackedVector2Array]), 2, "index-parallel")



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
	var entry: Dictionary = c._polys.svgs[id]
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


## --- Similar Colors highlight (set_color_highlight) -- app-only view state: no document field,
## no undo entry. See .claude/docs/SVG_ASSETS.md "Similar Colors".

func test_set_svg_color_highlight_stores_ids_and_clear_empties_them() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.svg_paint.set_color_highlight(PackedInt32Array([a]))
	assert_eq(c.svg_paint.color_highlight, PackedInt32Array([a]))
	c.svg_paint.clear_color_highlight()
	assert_true(c.svg_paint.color_highlight.is_empty())


func test_switching_documents_clears_svg_color_highlight() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.svg_paint.set_color_highlight(PackedInt32Array([a]))
	var before: Dictionary = pair[1].to_json()
	c.set_document(AssetDocument.new())
	assert_true(c.svg_paint.color_highlight.is_empty())
	assert_eq(pair[1].to_json(), before, "highlighting a node must never touch the document")


## --- SVG Filter isolate dimming (set_filter_dim) -- app-only view state, never written to the
## document. See CanvasSvgPainter.SVG_FILTER_DIM's own doc comment and .claude/docs/SVG_ASSETS.md "Filter".

func test_set_svg_filter_dim_stores_ids_and_clear_empties_them() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.svg_paint.set_filter_dim(PackedInt32Array([a]))
	assert_true(c.svg_paint.filter_dim.has(a))
	c.svg_paint.clear_filter_dim()
	assert_true(c.svg_paint.filter_dim.is_empty())


func test_switching_documents_clears_svg_filter_dim() -> void:
	var pair := _svg_pair()
	var c: CanvasView = pair[0]
	var a := _add_square(pair[1], Vector2.ZERO, Vector2(4, 4))
	c.svg_paint.set_filter_dim(PackedInt32Array([a]))
	var before: Dictionary = pair[1].to_json()
	c.set_document(AssetDocument.new())
	assert_true(c.svg_paint.filter_dim.is_empty())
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


## --- Line outline band cache (_line_poly_cache, .claude/docs/LINES.md) -----------------------------

func _outlined_line() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(10, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_outline(lid, 1.0, Color.BLUE, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	return [c, doc, lid]


func test_outlined_line_yields_at_least_one_band() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var bands := c.view_line_points(doc.lines.get_line(lid), lid)
	assert_not_empty(bands)


func test_unoutlined_line_yields_no_bands() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	doc.lines.clear_outline(lid)
	assert_empty(c.view_line_points(doc.lines.get_line(lid), lid))


func test_line_cache_signature_unaffected_by_color_change() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var l := doc.lines.get_line(lid)
	c.view_line_points(l, lid)
	var sig1: PackedFloat32Array = c._polys.lines[lid]["sig"]
	doc.lines.set_outline_color(lid, Color.GREEN)
	c.view_line_points(l, lid)
	var sig2: PackedFloat32Array = c._polys.lines[lid]["sig"]
	assert_eq(sig1, sig2)


func test_line_cache_rebuilds_on_width_change() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	var l := doc.lines.get_line(lid)
	var before := c.view_line_points(l, lid)
	doc.lines.set_outline_width(lid, 3.0)
	var sig_before: PackedFloat32Array = c._polys.lines[lid]["sig"]
	var after := c.view_line_points(l, lid)
	assert_ne(c._polys.lines[lid]["sig"], sig_before)
	assert_ne(after, before)


func test_line_poly_cache_drops_entries_for_deleted_lines() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	c.view_line_points(doc.lines.get_line(lid), lid)
	assert_true(c._polys.lines.has(lid))
	doc.lines.remove(lid)
	c._polys.prune_lines()
	assert_false(c._polys.lines.has(lid))


func test_line_poly_cache_clears_on_document_switch() -> void:
	var made: Array = _outlined_line()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var lid: int = made[2]
	c.view_line_points(doc.lines.get_line(lid), lid)
	assert_not_empty(c._polys.lines)
	c.set_document(AssetDocument.new())
	assert_empty(c._polys.lines)


func test_line_skeleton_points_trace_the_chain_not_the_band() -> void:
	var made: Array = _outlined_line()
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
	assert_false(c.ghosts.is_armed())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.ghosts.set_shape([ring], PackedColorArray([Color.RED]), PackedInt32Array([5, 6]))
	assert_true(c.ghosts.is_armed())
	assert_true(c.ghosts.hidden.has(5))
	assert_true(c.ghosts.hidden.has(6))
	assert_false(c.ghosts.hidden.has(7))


func test_clear_shape_ghost_resets_state() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.ghosts.set_shape([ring], PackedColorArray([Color.RED]), PackedInt32Array([5]))
	c.ghosts.clear()
	assert_false(c.ghosts.is_armed())
	assert_false(c.ghosts.hidden.has(5))


func test_clear_shape_ghost_is_a_no_op_when_unarmed() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.ghosts.clear()  # must not throw
	assert_false(c.ghosts.is_armed())


func test_document_switch_clears_the_shape_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.ghosts.set_shape([ring], PackedColorArray([Color.RED]), PackedInt32Array([5]))
	assert_true(c.ghosts.is_armed())
	c.set_document(AssetDocument.new())  # face ids restart at 1 -- a stale preview would be wrong
	assert_false(c.ghosts.is_armed())
	assert_false(c.ghosts.hidden.has(5))


# --- the Layer Outline preview (.claude/docs/LAYER_OUTLINES.md "The settings panel") ------------

func _outline_ghost_args() -> Dictionary:
	var outer: PackedVector2Array = [Vector2(-1, -1), Vector2(5, -1), Vector2(5, 5), Vector2(-1, 5)]
	var inner: PackedVector2Array = [Vector2(-0.5, -0.5), Vector2(4.5, -0.5), Vector2(4.5, 4.5), Vector2(-0.5, 4.5)]
	return {
		"rings": [outer, inner] as Array[PackedVector2Array],
		"colors": PackedColorArray([Color.BLUE, Color.RED]),
		"indices": [Geometry2D.triangulate_polygon(outer), Geometry2D.triangulate_polygon(inner)] as Array[PackedInt32Array],
	}


func test_a_layer_outline_ghost_draws_at_the_back_of_its_layer_and_hides_the_current_outline() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array([7, 8]))
	assert_true(c.ghosts.is_armed())
	assert_eq(c.ghosts.layer_back.get(3), PackedInt32Array([0, 1]))  # back to front, as given
	assert_false(c.ghosts.layer_back.has(4))  # only that layer
	assert_true(c.ghosts.hidden.has(7))
	assert_true(c.ghosts.hidden.has(8))
	assert_true(c.ghosts.in_place)
	assert_false(c.ghosts.exclusive)


func test_arming_the_layer_outline_ghost_again_replaces_the_layer_and_the_hidden_set() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array([7]))
	c.ghosts.set_layer_outline(5, a["rings"], a["colors"], a["indices"], PackedInt32Array([9]))
	assert_false(c.ghosts.layer_back.has(3))
	assert_true(c.ghosts.layer_back.has(5))
	assert_false(c.ghosts.hidden.has(7))
	assert_true(c.ghosts.hidden.has(9))


func test_every_other_ghost_setter_and_a_clear_end_the_layer_outline_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array())
	c.ghosts.set_shape(a["rings"], a["colors"], PackedInt32Array())
	assert_true(c.ghosts.layer_back.is_empty())
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array())
	c.ghosts.set_in_place(a["rings"], a["colors"], a["indices"], PackedInt32Array(), PackedInt32Array(),
		[] as Array[PackedVector2Array], PackedVector2Array(), PackedVector2Array())
	assert_true(c.ghosts.layer_back.is_empty())
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array())
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], Rect2i(-1, -1, 6, 6))
	assert_true(c.ghosts.layer_back.is_empty())
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array())
	c.ghosts.clear()
	assert_true(c.ghosts.layer_back.is_empty())
	assert_false(c.ghosts.is_armed())


func test_a_document_switch_clears_the_layer_outline_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array([7]))
	c.set_document(AssetDocument.new())  # layer and face ids restart: a stale preview would be wrong
	assert_false(c.ghosts.is_armed())
	assert_true(c.ghosts.layer_back.is_empty())
	assert_false(c.ghosts.hidden.has(7))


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
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], a["frame"])
	assert_true(c.ghosts.is_armed())
	assert_true(c.ghosts.exclusive)
	assert_eq(c.ghosts.target_frame, Rect2i(-1, -1, 6, 6))
	assert_size(c.ghosts.ring_tris, 1)


func test_clear_shape_ghost_also_ends_an_asset_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], a["frame"])
	c.ghosts.clear()
	assert_false(c.ghosts.is_armed())
	assert_false(c.ghosts.exclusive)
	assert_empty(c.ghosts.ring_tris)
	assert_eq(c.ghosts.target_frame, Rect2i())


## One shared channel: arming a per-shape ghost must end a whole-asset one, or the original art
## would stay hidden under a ghost that no longer describes it.
func test_arming_a_shape_ghost_ends_exclusivity() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], a["frame"])
	c.ghosts.set_shape(a["rings"], a["colors"], PackedInt32Array([1]))
	assert_true(c.ghosts.is_armed())
	assert_false(c.ghosts.exclusive)


func test_document_switch_clears_an_asset_ghost() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _asset_ghost_args()
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], a["frame"])
	c.set_document(AssetDocument.new())
	assert_false(c.ghosts.is_armed())
	assert_false(c.ghosts.exclusive)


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
	c.ghosts.set_in_place([ring], PackedColorArray([Color.RED]),
		[Geometry2D.triangulate_polygon(ring)] as Array[PackedInt32Array], PackedInt32Array([5]),
		PackedInt32Array([5]), [ring] as Array[PackedVector2Array], PackedVector2Array([Vector2(0, 0)]),
		PackedVector2Array([Vector2(1, 1)]))
	assert_true(c.ghosts.is_armed())
	assert_true(c.ghosts.in_place)
	assert_eq(c.ghosts.by_fid.get(5, -1), 0)
	assert_true(c.ghosts.hidden.has(5))
	c.ghosts.clear()
	assert_false(c.ghosts.is_armed())
	assert_false(c.ghosts.in_place)
	assert_true(c.ghosts.by_fid.is_empty())


## Subtract's own ghost stays the translucent overlay: arming it must end any in-place mode.
func test_plain_shape_ghost_ends_in_place_mode() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var ring: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	c.ghosts.set_in_place([ring], PackedColorArray([Color.RED]),
		[PackedInt32Array()] as Array[PackedInt32Array], PackedInt32Array([5]), PackedInt32Array([5]),
		[] as Array[PackedVector2Array], PackedVector2Array(), PackedVector2Array())
	c.ghosts.set_shape([ring], PackedColorArray([Color.RED]), PackedInt32Array([6]))
	assert_false(c.ghosts.in_place)
	assert_true(c.ghosts.by_fid.is_empty())


## A compound group's outline goes through the same cache, keyed at the anchor: one band round the
## union (an annulus for CENTER), where each half alone would give its own.
func test_a_compound_groups_outline_is_one_band_round_the_union() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(2, 5), 2, layer, Color.RED)  # (0..4) x (3..7)
	var b := TopologyOps.add_default_shape(doc, Vector2i(6, 5), 2, layer, Color.RED)  # (4..8) x (3..7)
	for fid in [a, b]:
		doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	doc.faces.get_face(b).part_of = a
	var plan := CompoundOutline.plan(doc)
	assert_eq(int(plan["anchor_of"][a]), b)
	var group: Array = plan["members"][b]
	var together := c.view_outline_points(doc.faces.get_face(b), b, group)
	assert_eq(together.size(), 1, "one bridged band round the union")
	var alone := c.view_outline_points(doc.faces.get_face(b), b)
	assert_eq(alone.size(), 1)
	assert_ne(together, alone, "the group entry replaced the solo one in the anchor's slot")


## --- Retained layers: the art is recorded in world space and moved on pan/zoom -----------------

## Mounts a 240x240 canvas on `doc` at zoom 1 and lets the first full redraw record the art.
func _recorded_canvas(doc: AssetDocument) -> CanvasView:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(240, 240)
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	c.set_zoom(1.0)
	await _await_frames(2)
	return c


func test_a_zoom_notch_moves_the_art_layer_without_a_new_recording() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED)
	var c: CanvasView = await _recorded_canvas(doc)
	assert_false(c.view_art_needs_record())
	c.zoom_at(Vector2(120, 120), 1.1)
	assert_false(c.view_art_needs_record(), "one notch stays inside the recorded region")
	var unit := 24.0 * c.get_zoom()
	assert_eq(c._art_layer.scale, Vector2(unit, unit), "the layer transform IS the view")
	assert_eq(c._art_layer.position, c._cam.pan)


func test_panning_a_long_way_asks_for_a_new_recording() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED)
	var c: CanvasView = await _recorded_canvas(doc)
	c._cam.pan += Vector2(240.0 * 3.0, 0.0)  # three viewports: past the recorded margin
	c._queue_view_redraw()
	assert_true(c.view_art_needs_record())


## Zooming out keeps the finer curve sampling until the zoom has fallen SAMPLE_UNIT_SLACK below it,
## so a wheel sweep back and forth does not re-tessellate every face at every doubling; zooming in
## past it always resamples.
func test_the_sample_unit_is_sticky_on_the_way_out() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_base_cell_px(24.0)
	c.set_zoom(8.0)  # 192 px/cell -> 256
	assert_eq(c._quantized_unit(), 256.0)
	c.set_zoom(4.0)  # 96 -> 128: within the slack, keep 256
	assert_eq(c._quantized_unit(), 256.0)
	c.set_zoom(1.0)  # 24 -> 32: fell too far behind, resample
	assert_eq(c._quantized_unit(), 32.0)
	c.set_zoom(2.0)  # 48 -> 64: finer than 32 is needed at once
	assert_eq(c._quantized_unit(), 64.0)


## The INNER_EDGE / textured-gradient bakes key their cache on this polygon: it must not move when
## the zoom-driven sampling does, or every doubling re-bakes each such face from scratch.
func test_the_bake_polygon_ignores_the_zoom_sample_unit() -> void:
	var made: Array = _bowed_face(Vector2(0, 1.0))
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var fid: int = made[2]
	var f := doc.faces.get_face(fid)
	var drawn_near := c.view_face_points(f, fid).size()
	var bake_near := c._polys.bake_polygon(f, fid)
	c.set_zoom(8.0)
	assert_ne(c.view_face_points(f, fid).size(), drawn_near, "the drawn polygon did resample")
	assert_eq(c._polys.bake_polygon(f, fid), bake_near)


## A fully selected shape's highlight is its outline plus ONE joined edge chain, not a path per edge,
## and it is rebuilt only when the selection (or the document) moves -- a hover or a zoom reuses it.
func test_a_selected_shapes_highlight_is_joined_and_cached() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	var sel := SelectionModel.new()
	c.set_document(doc)
	c.set_selection(sel)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	sel.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array())
	c.highlights.ensure_selection()
	assert_eq(c.highlights.paths.size(), 2, "one face outline + one closed edge chain")
	var chain: PackedVector2Array = c.highlights.paths[1]
	assert_true(chain[0].is_equal_approx(chain[chain.size() - 1]), "the chain closes round the loop")
	var key := c.highlights.key
	c.highlights.set_hover(SelectionModel.Kind.FACE, fid)
	c.highlights.ensure_selection()
	assert_eq(c.highlights.key, key, "a hover rebuilt nothing")
	sel.clear()
	c.highlights.ensure_selection()
	assert_empty(c.highlights.paths)


## Two pieces of one compound meeting along a cut (each with its own vertices, as a split holed region
## is minted): [A (0..2), B (2..4)] x (0..2). Returns [canvas, doc, selection, a, b].
func _split_compound() -> Array:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	var sel := SelectionModel.new()
	c.set_document(doc)
	c.set_selection(sel)
	var layer: int = doc.layers.order()[0]
	var fids: Array[int] = []
	for x0: float in [0.0, 2.0]:
		var loop := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 2, 0), Vector2(x0 + 2, 2), Vector2(x0, 2)]:
			loop.append(doc.vertices.add(p))
		for i in 4:
			doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
		fids.append(doc.faces.add(loop, layer, Color.RED))
	doc.faces.get_face(fids[1]).part_of = fids[0]
	return [c, doc, sel, fids[0], fids[1]]


func _select_whole(sel: SelectionModel, doc: AssetDocument, fids: Array[int]) -> void:
	var verts := PackedInt32Array()
	var edges := PackedInt32Array()
	for fid in fids:
		var loop := doc.faces.get_face(fid).loop
		verts.append_array(loop)
		for i in loop.size():
			edges.append(doc.edges.find_between(loop[i], loop[(i + 1) % loop.size()]))
	sel.select_sets(verts, edges, PackedInt32Array(fids), PackedInt32Array())


## Total length of every highlight path, and whether any of them runs along x == 2 (the cut).
func _highlight_length_and_cut(c: CanvasView) -> Array:
	var total := 0.0
	var on_cut := false
	for path in c.highlights.paths:
		for i in range(1, path.size()):
			total += path[i - 1].distance_to(path[i])
			if is_equal_approx(path[i - 1].x, 2.0) and is_equal_approx(path[i].x, 2.0):
				on_cut = true
	return [total, on_cut]


## A compound selected whole outlines its silhouette: the cut its pieces share is neither in the face
## outlines nor in the edge chains (the "vertical lines" on maga5.5_grid's face, 2026-09-26).
func test_a_selected_compound_outlines_its_silhouette_not_its_cut() -> void:
	var made := _split_compound()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var sel: SelectionModel = made[2]
	_select_whole(sel, doc, [made[3], made[4]] as Array[int])
	c.highlights.ensure_selection()
	var got := _highlight_length_and_cut(c)
	assert_false(got[1], "no highlight runs along the shared cut")
	assert_lt(absf(float(got[0]) - 24.0), 0.001, "the 12-cell silhouette, once as outline, once as edges")


## One piece selected on its own still outlines its whole loop, cut side included.
func test_a_lone_compound_piece_outlines_its_cut_side() -> void:
	var made := _split_compound()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var sel: SelectionModel = made[2]
	_select_whole(sel, doc, [made[3]] as Array[int])
	c.highlights.ensure_selection()
	assert_true(_highlight_length_and_cut(c)[1])


func test_hovering_a_whole_compound_finds_its_cut_edges() -> void:
	var made := _split_compound()
	var c: CanvasView = made[0]
	var doc: AssetDocument = made[1]
	var hovered: Dictionary[int, bool] = {made[3]: true, made[4]: true}
	var seams := c.highlights.hover_seam_edges(hovered)
	assert_eq(seams.size(), 2)
	for eid: int in seams:
		var e := doc.edges.get_edge(eid)
		assert_eq(doc.vertices.get_pos(e.a).x, 2.0)
		assert_eq(doc.vertices.get_pos(e.b).x, 2.0)


## The overlay trusts a cached face polygon only while no document change has happened since it was
## last validated -- a mutation must never leave an outline tracing the old shape.
func test_a_document_change_distrusts_every_cached_polygon() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED)
	var f := doc.faces.get_face(fid)
	var before: PackedVector2Array = c._polys.face_entry(f, fid, c._art_serial)["world"]
	doc.vertices.set_pos(int(f.loop[0]), Vector2(-5, -5))
	doc.emit_changed()
	var after: PackedVector2Array = c._polys.face_entry_trusted(f, fid, c._art_serial)["world"]
	assert_ne(after, before)


# --- Face pick mode (TargetPick, .claude/docs/TARGET_PICK.md) ----------------------------------------

## A mounted canvas over a doc with one 4x4 shape centred on cell (4, 4), pick mode ARMED, plus a sink
## recording every pointer signal and every pick signal in order.
func _pick_canvas() -> Dictionary:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED)
	var seen: Array[String] = []
	c.face_picked.connect(func(id: int) -> void: seen.append("picked f%d" % id))
	c.face_pick_cancelled.connect(func() -> void: seen.append("cancelled"))
	c.pointer_pressed.connect(func(_cell: Vector2i, _add: bool) -> void: seen.append("pressed"))
	c.pointer_double_clicked.connect(func(_cell: Vector2i) -> void: seen.append("double"))
	c.pointer_released.connect(func(_cell: Vector2i) -> void: seen.append("released"))
	c.pointer_hovered.connect(func(_cell: Vector2i) -> void: seen.append("hovered"))
	c.secondary_pressed.connect(func(_cell: Vector2i) -> void: seen.append("secondary"))
	c.set_face_pick_mode(true)
	return {"canvas": c, "doc": doc, "fid": fid, "seen": seen}


func _mouse(c: CanvasView, cell: Vector2i, button: int, pressed: bool, double: bool = false) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = pressed
	mb.double_click = double
	mb.position = c.view_cell_to_screen(cell)
	c.input.button(mb)


func _motion(c: CanvasView, cell: Vector2i) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = c.view_cell_to_screen(cell)
	c.input.motion(mm)


func test_pick_press_emits_face_picked_and_no_pointer_signals() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	assert_eq(s["seen"], ["picked f%d" % int(s["fid"])] as Array[String])


func test_pick_miss_stays_armed_and_emits_nothing() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	_mouse(c, Vector2i(60, 60), MOUSE_BUTTON_LEFT, true)
	assert_empty(s["seen"])
	assert_true(c.is_face_pick_mode())


## The pick ends the mode inside the press handler (the shell disarms on `face_picked`), so the release
## arrives with the mode off and must still never reach a tool.
func test_pick_swallows_the_release_even_after_the_mode_ended() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	c.face_picked.connect(func(_id: int) -> void: c.set_face_pick_mode(false))
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, false)
	assert_eq(s["seen"], ["picked f%d" % int(s["fid"])] as Array[String], "no pointer_released")
	assert_false(c.is_face_pick_mode())
	# Once swallowed, ordinary clicks reach the tools again.
	_mouse(c, Vector2i(60, 60), MOUSE_BUTTON_LEFT, true)
	_mouse(c, Vector2i(60, 60), MOUSE_BUTTON_LEFT, false)
	assert_eq((s["seen"] as Array[String]).slice(1), ["pressed", "released"] as Array[String])


## The second press of a fast double-click lands just after the pick ended the mode: it must not reach
## EditTool.on_double_pressed (an Edge-mode chain select).
func test_pick_swallows_the_double_click_that_follows_a_pick() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	c.face_picked.connect(func(_id: int) -> void: c.set_face_pick_mode(false))
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, false)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, false)
	assert_eq((s["seen"] as Array[String]).size(), 1, "only the pick itself was heard")


func test_pick_right_press_cancels_instead_of_opening_the_arrange_menu() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_RIGHT, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_RIGHT, false)
	assert_eq(s["seen"], ["cancelled"] as Array[String])


func test_pick_motion_hovers_the_shape_under_the_cursor_and_hears_no_tool_hover() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var hovers: Array[Vector2i] = []
	c.hover_changed.connect(func(kind: int, id: int) -> void: hovers.append(Vector2i(kind, id)))
	_motion(c, Vector2i(4, 4))
	_motion(c, Vector2i(60, 60))
	assert_eq(hovers, [Vector2i(SelectionModel.Kind.FACE, int(s["fid"])), Vector2i(Picker.NONE, -1)] as Array[Vector2i])
	assert_empty(s["seen"], "no pointer_hovered while armed")


func test_pick_still_updates_the_cursor_cell_for_the_status_bar() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var cells: Array[Vector2i] = []
	c.cursor_moved.connect(func(cell: Vector2i) -> void: cells.append(cell))
	_motion(c, Vector2i(7, 3))
	assert_eq(cells, [Vector2i(7, 3)] as Array[Vector2i])


func test_pick_lets_the_wheel_and_the_middle_button_through() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var before := c.get_zoom()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(50, 50)
	c.input.button(wheel)
	assert_gt(c.get_zoom(), before, "zoom still works while armed")
	var clicks: Array[bool] = []
	c.middle_clicked.connect(func(_at: Vector2, _alt: bool) -> void: clicks.append(true))
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_MIDDLE, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_MIDDLE, false)
	assert_eq(clicks.size(), 1)
	assert_empty(s["seen"])


func test_pick_cannot_land_on_a_hidden_or_locked_shape() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var doc: AssetDocument = s["doc"]
	var layer: int = doc.layers.order()[0]
	doc.layers.set_locked(layer, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	assert_empty(s["seen"], "a locked layer is not pickable")
	doc.layers.set_locked(layer, false)
	doc.faces.get_face(int(s["fid"])).hidden = true
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	assert_empty(s["seen"], "neither is a hidden shape")


func test_leaving_pick_mode_restores_the_cursor_and_clears_the_hover() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_CROSS)
	_motion(c, Vector2i(4, 4))
	var hovers: Array[Vector2i] = []
	c.hover_changed.connect(func(kind: int, id: int) -> void: hovers.append(Vector2i(kind, id)))
	c.set_face_pick_mode(false)
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_ARROW)
	assert_eq(hovers, [Vector2i(Picker.NONE, -1)] as Array[Vector2i])


func test_unarmed_presses_reach_the_tools_as_before() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	c.set_face_pick_mode(false)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, false)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_RIGHT, true)
	assert_eq(s["seen"], ["pressed", "released", "secondary"] as Array[String])


func test_target_faces_are_set_cleared_and_dropped_with_the_document() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var fid: int = s["fid"]
	c.highlights.set_target_faces([fid] as Array[int])
	assert_eq(c.highlights.target_faces(), [fid] as Array[int])
	c.highlights.clear_target_faces()
	assert_empty(c.highlights.target_faces())
	c.highlights.set_target_faces([fid] as Array[int])
	c.set_document(AssetDocument.new())
	assert_empty(c.highlights.target_faces(), "face ids restart per document")
	assert_false(c.is_face_pick_mode(), "so does an armed pick")


# --- a selection's silhouette preview: directly behind its anchor face -------------------------------------

func test_a_selection_ghost_is_armed_behind_its_anchor_and_hides_nothing() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_outline_selection(7, 3, a["rings"], a["colors"], a["indices"])
	assert_true(c.ghosts.is_armed())
	assert_eq(c.ghosts.behind_fid, 7)
	assert_eq(c.ghosts.behind_rings, PackedInt32Array([0, 1]), "back to front, as given")
	assert_true(c.ghosts.layer_back.is_empty(), "behind a face, not at the back of the layer")
	assert_true(c.ghosts.hidden.is_empty())
	assert_true(c.ghosts.in_place)


func test_a_selection_ghost_without_an_anchor_is_the_back_of_the_layer() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_outline_selection(-1, 3, a["rings"], a["colors"], a["indices"])
	assert_eq(c.ghosts.behind_fid, -1)
	assert_eq(c.ghosts.layer_back.get(3), PackedInt32Array([0, 1]))


func test_every_other_ghost_setter_and_a_clear_end_the_behind_slot_too() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var a := _outline_ghost_args()
	c.ghosts.set_outline_selection(7, 3, a["rings"], a["colors"], a["indices"])
	c.ghosts.set_layer_outline(3, a["rings"], a["colors"], a["indices"], PackedInt32Array())
	assert_eq(c.ghosts.behind_fid, -1, "a layer outline ghost replaces it")
	c.ghosts.set_outline_selection(7, 3, a["rings"], a["colors"], a["indices"])
	c.ghosts.set_shape(a["rings"], a["colors"], PackedInt32Array())
	assert_eq(c.ghosts.behind_fid, -1)
	c.ghosts.set_outline_selection(7, 3, a["rings"], a["colors"], a["indices"])
	c.ghosts.set_asset(a["rings"], a["colors"], a["indices"], Rect2i(-1, -1, 6, 6))
	assert_eq(c.ghosts.behind_fid, -1)
	c.ghosts.set_outline_selection(7, 3, a["rings"], a["colors"], a["indices"])
	c.ghosts.clear()
	assert_eq(c.ghosts.behind_fid, -1)
	assert_true(c.ghosts.behind_rings.is_empty())


## A holed grid face fills as ONE bridged triangulation with the hole cut out, and its outline rings are the
## outer plus the hole (never the bridge slit) -- HOLES.md "Draw".
func test_a_holed_face_entry_is_triangulated_net_of_its_hole_with_both_rings() -> void:
	var doc := AssetDocument.new()
	var d := Fx.donut(doc, doc.layers.order()[0], Vector2i(0, 0), 10, 3)
	var c := CanvasView.new()
	_mount(c)
	c.set_document(doc)
	var f := doc.faces.get_face(int(d["face"]))
	var entry := c._polys.face_entry(f, int(d["face"]), c._art_serial)
	var world: PackedVector2Array = entry["world"]
	var idx: PackedInt32Array = entry["idx"]
	var area := 0.0
	for k in range(0, idx.size(), 3):
		area += absf((world[idx[k + 1]] - world[idx[k]]).cross(world[idx[k + 2]] - world[idx[k]])) * 0.5
	assert_lt(absf(area - 84.0), 1e-3)
	assert_size(CanvasPolyCache.entry_outline_rings(entry), 2)


# --- Focus Bench channels (FOCUS_BENCH.md) -------------------------------------------------------------------

func test_focus_dim_is_set_and_cleared_with_the_document() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_eq(c.focus_dim_alpha(), 1.0)
	c.set_focus_dim(PackedInt32Array([1]), 0.4)
	assert_true(is_equal_approx(c.focus_dim_alpha(), 0.4))
	c.clear_focus_dim()
	assert_eq(c.focus_dim_alpha(), 1.0)
	c.set_focus_dim(PackedInt32Array([1]), 0.4)
	c.set_document(AssetDocument.new())
	assert_eq(c.focus_dim_alpha(), 1.0, "a new document never inherits a dim")


func test_warn_faces_are_set_cleared_and_dropped_with_the_document() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.highlights.set_warn_faces([3, 4] as Array[int])
	assert_eq(c.highlights.warn_faces(), [3, 4] as Array[int])
	c.highlights.clear_warn_faces()
	assert_empty(c.highlights.warn_faces())
	c.highlights.set_warn_faces([3] as Array[int])
	c.set_document(AssetDocument.new())
	assert_empty(c.highlights.warn_faces())


func test_view_center_round_trips_through_set_view_center() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(400, 300)
	c.set_document(AssetDocument.new())
	c.set_view_center(Vector2(10, -4), 2.0)
	assert_true(c.view_center_cell().is_equal_approx(Vector2(10, -4)))
	assert_eq(c.get_zoom(), 2.0)


func test_frame_rect_centres_the_rect_and_fits_it() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.size = Vector2(400, 300)
	c.set_document(AssetDocument.new())
	c.frame_rect(c.size, Rect2(10, 10, 4, 4), 0.0)
	assert_true(c.view_center_cell().is_equal_approx(Vector2(12, 12)))
	var wide := c.get_zoom()
	c.frame_rect(c.size, Rect2(10, 10, 8, 8), 0.0)
	assert_lt(c.get_zoom(), wide, "a bigger rect zooms out")


# --- Space-drag pan, trackpad gestures, cursor shapes ---------------------------------------------------------------

func _space(c: CanvasView, down: bool) -> void:
	c.input.space_down = func() -> bool: return down


func test_space_left_drag_pans_and_never_reaches_the_tools() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	c.set_face_pick_mode(false)
	_space(c, true)
	var before: Vector2 = c._cam.pan
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	assert_true(c.input.panning)
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_DRAG)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(60, 60)
	mm.relative = Vector2(10, 5)
	c.input.motion(mm)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, false)
	_space(c, false)
	assert_false(c.input.panning)
	assert_eq(c._cam.pan, before + Vector2(10, 5))
	assert_empty(s["seen"], "no pointer_pressed / released")
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_ARROW)


func test_left_press_without_space_is_a_normal_press() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	c.set_face_pick_mode(false)
	_space(c, false)
	_mouse(c, Vector2i(4, 4), MOUSE_BUTTON_LEFT, true)
	assert_false(c.input.panning)
	assert_eq(s["seen"], ["pressed"] as Array[String])


func test_pan_gesture_moves_the_view_and_magnify_zooms() -> void:
	var s := _pick_canvas()
	var c: CanvasView = s["canvas"]
	var before: Vector2 = c._cam.pan
	var pg := InputEventPanGesture.new()
	pg.delta = Vector2(1, 2)
	c.input.pan_gesture(pg)
	assert_eq(c._cam.pan, before - Vector2(1, 2) * CanvasInput.PAN_GESTURE_GAIN)
	var z := c.get_zoom()
	var mg := InputEventMagnifyGesture.new()
	mg.position = Vector2(50, 50)
	mg.factor = 1.5
	c.input.magnify(mg)
	assert_gt(c.get_zoom(), z)


func test_tool_cursor_is_overridden_by_pick_mode() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_tool_cursor(Control.CURSOR_CROSS)
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_CROSS)
	c.set_tool_cursor(Control.CURSOR_ARROW)
	c.set_face_pick_mode(true)
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_CROSS)
	c.set_face_pick_mode(false)
	assert_eq(c.mouse_default_cursor_shape, Control.CURSOR_ARROW)
