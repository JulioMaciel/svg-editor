extends "res://tests/framework/test_case.gd"
## PolygonSdf: pure distance math, no Node/GPU needed — fully headless-testable, unlike the shader
## pass it feeds (see game_preview_renderer_test.gd's own header comment).

var SQUARE := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])


func test_polygon_signed_distance_negative_at_center() -> void:
	# Center of a 4x4 square is 2 units from every edge; inside -> negative.
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 2), SQUARE), -2.0)


func test_polygon_signed_distance_positive_outside() -> void:
	# 1 unit directly above the top edge (y=0); outside -> positive.
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, -1), SQUARE), 1.0)


func test_polygon_signed_distance_zero_on_boundary() -> void:
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 0), SQUARE), 0.0)


func test_polygon_signed_distance_degenerate_polygon_never_wins() -> void:
	assert_eq(PolygonSdf.polygon_signed_distance(Vector2(2, 2), PackedVector2Array([Vector2(0, 0)])), INF)


func test_union_signed_distance_picks_nearest_polygon() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	var d := PolygonSdf.union_signed_distance(Vector2(2, 2), [SQUARE, far_square])
	assert_eq(d, -2.0)  # the near square's own signed distance wins the min()


func test_union_signed_distance_of_empty_list_is_infinite() -> void:
	assert_eq(PolygonSdf.union_signed_distance(Vector2(2, 2), []), INF)


func test_bake_produces_requested_dimensions() -> void:
	var img := PolygonSdf.bake([SQUARE], 8, 6, 1.0)
	assert_eq(img.get_width(), 8)
	assert_eq(img.get_height(), 6)


func test_bake_center_pixel_encodes_well_below_half() -> void:
	# Cell (2,2)'s center (2.5,2.5) is deep inside SQUARE (signed distance -1.5) -> encoded < 0.5.
	var img := PolygonSdf.bake([SQUARE], 4, 4, 1.0)
	var enc: float = img.get_pixel(2, 2).r
	assert_lt(enc, 0.5)


func test_bake_far_outside_pixel_clamps_to_one() -> void:
	var wide := PolygonSdf.bake([SQUARE], 20, 20, 1.0)
	var far_enc: float = wide.get_pixel(19, 19).r
	assert_eq(far_enc, 1.0)


func test_nearest_polygon_index_of_empty_list_is_negative_one() -> void:
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, 2), []), -1)


func test_nearest_polygon_index_picks_closest_regardless_of_inside_outside() -> void:
	var far_square := PackedVector2Array([Vector2(100, 100), Vector2(104, 100), Vector2(104, 104), Vector2(100, 104)])
	# Point well outside SQUARE but far closer to it than to far_square.
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(2, -3), [SQUARE, far_square]), 0)
	assert_eq(PolygonSdf.nearest_polygon_index(Vector2(102, 102), [SQUARE, far_square]), 1)


func test_bake_color_produces_requested_dimensions() -> void:
	var img := PolygonSdf.bake_color([SQUARE], [Color.RED], 8, 6)
	assert_eq(img.get_width(), 8)
	assert_eq(img.get_height(), 6)


func test_bake_color_empty_polygons_is_fully_transparent() -> void:
	var img := PolygonSdf.bake_color([], [], 4, 4)
	assert_eq(img.get_pixel(0, 0), Color(0, 0, 0, 0))


func test_bake_color_picks_nearest_faces_own_color_not_a_blend() -> void:
	var far_square := PackedVector2Array([Vector2(16, 0), Vector2(20, 0), Vector2(20, 4), Vector2(16, 4)])
	var img := PolygonSdf.bake_color([SQUARE, far_square], [Color.RED, Color.BLUE], 20, 4)
	# Deep inside SQUARE -> RED, no blend toward BLUE or toward transparent.
	assert_eq(img.get_pixel(2, 2), Color(1, 0, 0, 1))
	# Deep inside far_square -> BLUE.
	assert_eq(img.get_pixel(18, 2), Color(0, 0, 1, 1))
	# Just outside SQUARE (closer to it than to far_square) still reads SQUARE's own RED, not
	# transparent/black — this is the whole point: color never degrades near a boundary.
	assert_eq(img.get_pixel(5, 2), Color(1, 0, 0, 1))
