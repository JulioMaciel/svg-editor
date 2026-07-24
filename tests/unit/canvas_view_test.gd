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


func test_set_zoom_is_direct_and_clamped() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	c.set_zoom(0.5)
	assert_eq(c.get_zoom(), 0.5)
	c.set_zoom(100.0)
	assert_eq(c.get_zoom(), 8.0)  # MAX_ZOOM
	c.set_zoom(0.001)
	assert_eq(c.get_zoom(), 0.2)  # MIN_ZOOM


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


func test_ctrl_wheel_up_requests_half_snap_enable_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.vertex_half_snap_requested.connect(func(on: bool) -> void: got.append(on))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	mb.pressed = true
	mb.ctrl_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [true])
	assert_eq(c.get_zoom(), before)


func test_ctrl_wheel_down_requests_half_snap_disable_without_zooming() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	var got: Array[bool] = []
	c.vertex_half_snap_requested.connect(func(on: bool) -> void: got.append(on))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_WHEEL_DOWN
	mb.pressed = true
	mb.ctrl_pressed = true
	mb.position = Vector2(50, 50)
	var before := c.get_zoom()
	c._handle_button(mb)
	assert_eq(got, [false])
	assert_eq(c.get_zoom(), before)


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


## With real geometry, the freeform framing centers on the actual content bbox, not the empty-doc
## fallback -- an off-origin drawing must open framed on itself, not on empty space around (0,0).
func test_frame_default_view_centers_real_geometry_bbox_for_freeform_doc() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	c.set_base_cell_px(24.0)
	doc.vertices.add(Vector2i(10, 10))
	doc.vertices.add(Vector2i(14, 14))  # ExportBounds pads by 1 cell -> Rect2i(9,9,6,6), center (12,12)
	c.frame_default_view(Vector2(784, 984))
	assert_eq(c.get_zoom(), 784.0 / (CanvasView.DEFAULT_INFINITE_VIEW_CELLS * 24.0))
	assert_eq(c.view_cell_to_screen(Vector2i(12, 12)), Vector2(392, 492))  # content-bbox center at host center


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


func test_tiling_preview_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_tiling_preview())
	assert_true(c.toggle_tiling_preview())   # returns the new state
	assert_true(c.is_tiling_preview())
	assert_false(c.toggle_tiling_preview())
	assert_false(c.is_tiling_preview())


func test_mirror_region_visibility_toggles() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_mirror_on())
	c.set_mirror_region(true, true, Rect2i(0, 0, 32, 32))
	assert_true(c.is_mirror_on())
	c.set_mirror_region(false, true, Rect2i(0, 0, 32, 32))
	assert_false(c.is_mirror_on())


func test_pick_at_cursor_skips_slave_after_set_mirror_region() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	doc.vertices.add(Vector2i(6, 0))   # slave side of midline=4 once mirror is on (region [0,8])
	c.set_cursor_for_test(c.view_cell_to_screen(Vector2i(6, 0)))
	assert_eq(c.pick_at_cursor()["kind"], SelectionModel.Kind.VERTEX)   # mirror off -> pickable
	c.set_mirror_region(true, true, Rect2i(0, 0, 8, 8))
	assert_eq(c.pick_at_cursor()["kind"], Picker.NONE)   # mirror on -> slave-side skipped


func test_pick_at_cursor_stays_pickable_outside_region_even_when_mirror_on() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	doc.vertices.add(Vector2i(20, 0))   # outside the region entirely -- neither master nor slave
	c.set_cursor_for_test(c.view_cell_to_screen(Vector2i(20, 0)))
	c.set_mirror_region(true, true, Rect2i(0, 0, 8, 8))
	assert_eq(c.pick_at_cursor()["kind"], SelectionModel.Kind.VERTEX)


func test_view_is_slave_classification() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var master := doc.vertices.add(Vector2i(2, 0))
	var slave := doc.vertices.add(Vector2i(6, 0))
	assert_false(c.view_is_slave(SelectionModel.Kind.VERTEX, slave))   # mirror off -> nothing is slave
	c.set_mirror_region(true, true, Rect2i(0, 0, 8, 8))
	assert_false(c.view_is_slave(SelectionModel.Kind.VERTEX, master))
	assert_true(c.view_is_slave(SelectionModel.Kind.VERTEX, slave))


func test_view_sketchy_source_uses_master_when_mirror_on() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	c.set_document(doc)
	var v0 := doc.vertices.add(Vector2i(4, 4))
	var v1 := doc.vertices.add(Vector2i(8, 4))
	var master_eid := doc.edges.add(v0, v1, doc.layers.order()[0], Color.BLACK, 1)
	var mv0 := doc.vertices.add(Vector2i(28, 4))
	var mv1 := doc.vertices.add(Vector2i(24, 4))
	var slave_eid := doc.edges.add(mv0, mv1, doc.layers.order()[0], Color.BLACK, 1)
	doc.edges.get_edge(slave_eid).mirror_of = master_eid
	assert_eq(c.view_sketchy_source(slave_eid), slave_eid)   # mirror off -> renders independently
	c.set_mirror_region(true, true, Rect2i(0, 0, 32, 32))
	assert_eq(c.view_sketchy_source(slave_eid), master_eid)  # mirror on -> substitutes the master
	assert_eq(c.view_sketchy_source(master_eid), master_eid) # a non-slave edge is always itself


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


func test_light_edit_and_selection_setters() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_false(c.is_light_edit())
	c.set_light_edit(true)
	assert_true(c.is_light_edit())
	assert_eq(c.light_selected_id(), -1)
	c.set_light_selection(5)
	assert_eq(c.light_selected_id(), 5)
	c.set_light_selection(-1)
	assert_eq(c.light_selected_id(), -1)


func test_pref_lights_defaults_true_and_is_settable() -> void:
	var c := CanvasView.new()
	_mount(c)
	c.set_document(AssetDocument.new())
	assert_true(c.is_pref_lights())
	c.set_pref_lights(false)
	assert_false(c.is_pref_lights())


func test_pick_light_anchor_and_at_cursor_are_safe_to_call() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var id := doc.lights.add(LightData.Kind.POINT)
	doc.lights.get_light(id).position = Vector2(4, 4)
	c.set_cursor_for_test(Vector2(60.0, 60.0) + Vector2(4, 4) * CanvasView.BASE_CELL_PX)
	assert_eq(c.pick_light_anchor_at_cursor(), id)
	assert_eq(c.pick_light_at_cursor(), {"light_id": id})
	assert_eq(c.pick_light_handle_at_cursor(id), Picker.LightHandle.MOVE)
	assert_eq(c.pick_light_handle_at_cursor(999), Picker.LightHandle.NONE)  # nonexistent light id


func test_light_overlay_uses_multiply_blend_material() -> void:
	var c := CanvasView.new()
	_mount(c)
	var mat := c._light_overlay.material as CanvasItemMaterial
	assert_not_null(mat)
	assert_eq(mat.blend_mode, CanvasItemMaterial.BLEND_MODE_MUL)


func test_rebake_light_overlay_computes_bake_bounds_and_texture() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	doc.tile_period = 4
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	doc.lights.add(LightData.Kind.POINT)
	c.set_document(doc)  # synchronous initial bake -- must not wait on the debounce timer
	assert_not_null(c._light_overlay_tex)
	var expected := 4 * GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE
	assert_eq(c._light_overlay_tex.get_width(), expected)
	assert_eq(c._light_overlay_tex.get_height(), expected)
	assert_eq(c._light_overlay_bounds_offset, Vector2(0, 0))
	assert_eq(c._light_overlay_bounds_size, Vector2(4, 4))  # matches tile_period exactly


func test_doc_changed_starts_debounced_rebake_not_immediate() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var tex_before := c._light_overlay_tex
	doc.lights.add(LightData.Kind.POINT)
	doc.emit_changed()
	# Rebake is debounced -- the cached texture reference must not change synchronously.
	assert_eq(c._light_overlay_tex, tex_before)
	assert_false(c._light_overlay_timer.is_stopped())


func test_rebake_with_null_document_clears_texture_safely() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	assert_not_null(c._light_overlay_tex)
	c.set_document(null)
	assert_null(c._light_overlay_tex)


func test_pick_gradient_stop_and_axis_at_cursor_are_safe_to_call() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	assert_eq(c.pick_gradient_stop_at_cursor(f)["stop_idx"], -1)
	assert_false(c.pick_gradient_axis_at_cursor(f)["hit"])


func test_edge_needs_ribbon_false_for_plain_edge() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1)
	assert_false(c.view_edge_needs_ribbon(eid))


func test_edge_needs_ribbon_true_when_dashed() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, -1, 0.0, 0.0, 1, 4.0, 2.0)
	assert_true(c.view_edge_needs_ribbon(eid))


func test_edge_needs_ribbon_true_when_multi_line() -> void:
	var c := CanvasView.new()
	_mount(c)
	var doc := AssetDocument.new()
	c.set_document(doc)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0], Color.BLACK, 1, -1, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 2, 3.0)
	assert_true(c.view_edge_needs_ribbon(eid))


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
