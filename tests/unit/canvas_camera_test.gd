extends "res://tests/framework/test_case.gd"
## CanvasCamera: the pan / zoom transform and its framing math.


func test_world_screen_round_trip() -> void:
	var cam := CanvasCamera.new()
	cam.zoom = 2.0
	var w := Vector2(3.5, -1.25)
	assert_eq(cam.screen_to_world(cam.world_screen(w)), w)


func test_zoom_at_keeps_world_point_under_cursor() -> void:
	var cam := CanvasCamera.new()
	var screen := Vector2(200.0, 150.0)
	var before := cam.screen_to_world(screen)
	cam.zoom_at(screen, 1.5)
	assert_true(cam.screen_to_world(screen).is_equal_approx(before))
	assert_eq(cam.zoom, 1.5)


func test_zoom_is_clamped() -> void:
	var cam := CanvasCamera.new()
	cam.set_zoom(1.0e9)
	assert_eq(cam.zoom, CanvasCamera.MAX_ZOOM)
	cam.set_zoom(0.0)
	assert_eq(cam.zoom, CanvasCamera.MIN_ZOOM)


func test_set_view_center_puts_the_cell_mid_control() -> void:
	var cam := CanvasCamera.new()
	cam.set_view_center(Vector2(10.0, 4.0), 2.0, Vector2(400.0, 300.0))
	assert_true(cam.view_center_cell(Vector2(400.0, 300.0)).is_equal_approx(Vector2(10.0, 4.0)))


func test_frame_rect_fits_and_centres() -> void:
	var cam := CanvasCamera.new()
	var host := Vector2(480.0, 240.0)
	assert_true(cam.frame_rect(host, Rect2(0.0, 0.0, 10.0, 10.0), 1.0))
	assert_true(cam.view_center_cell(host).is_equal_approx(Vector2(5.0, 5.0)))
	# 12 cells (10 + margin) on the tight 240 px axis.
	assert_true(is_equal_approx(cam.unit() * 12.0, 240.0))


func test_frame_rect_refuses_a_degenerate_host() -> void:
	var cam := CanvasCamera.new()
	var pan_before := cam.pan
	assert_false(cam.frame_rect(Vector2.ZERO, Rect2(0.0, 0.0, 4.0, 4.0), 1.0))
	assert_eq(cam.pan, pan_before)


func test_px_to_world_is_zero_when_unit_collapses() -> void:
	var cam := CanvasCamera.new()
	cam.base_cell_px = 0.0
	assert_eq(cam.px_to_world(9.0), 0.0)
	assert_eq(cam.screen_to_world(Vector2(5.0, 5.0)), Vector2.ZERO)
