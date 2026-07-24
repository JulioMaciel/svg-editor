extends "res://tests/framework/test_case.gd"
## LightField: pure per-texel light/shadow bake math, no Node/GPU needed.

var MAIN := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
var WALL := PackedVector2Array([Vector2(5, 0), Vector2(6, 0), Vector2(6, 10), Vector2(5, 10)])


func test_no_lights_yields_neutral_white() -> void:
	var lights: Array[LightData] = []
	var img := LightField.bake_multiplier([MAIN], [0], lights, 4, 4, 1.0)
	assert_eq(img.get_pixel(2, 2), Color.WHITE)


func test_disabled_light_has_no_effect() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.enabled = false
	l.position = Vector2(5, 5)
	l.outer_radius = 100.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN], [0], lights, 10, 10, 1.0)
	assert_eq(img.get_pixel(5, 5), Color.WHITE)


func test_neutral_white_when_document_has_no_faces() -> void:
	# nearest_polygon_index (reused from PolygonSdf) always falls back to the nearest boundary when
	# `polygons` is non-empty -- same "no dark fringe past the silhouette" behavior bake_color relies
	# on -- so owner_idx == -1 is only actually reachable with zero faces, not merely "outside one".
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(2, 2)
	l.outer_radius = 100.0
	l.intensity = 2.0
	var lights: Array[LightData] = [l]
	var empty_polygons: Array[PackedVector2Array] = []
	var empty_layers: Array[int] = []
	var img := LightField.bake_multiplier(empty_polygons, empty_layers, lights, 4, 4, 1.0)
	assert_eq(img.get_pixel(2, 2), Color.WHITE)


func test_point_light_falloff_is_monotonic_and_neutral_past_outer_radius() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(5.5, 5.5)
	l.inner_radius = 1.0
	l.outer_radius = 4.0
	l.intensity = 2.0
	l.shadow_weight = 0.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN], [0], lights, 10, 10, 1.0)
	var center: float = img.get_pixel(5, 5).r   # distance 0 -- inside inner_radius
	var mid: float = img.get_pixel(5, 3).r      # distance 2 -- mid-falloff
	var edge: float = img.get_pixel(5, 1).r     # distance 4 -- exactly outer_radius
	assert_gt(center, mid)
	assert_gt(mid, edge)
	assert_eq(edge, 1.0)


func test_target_layer_filters_contribution() -> void:
	var square_a := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var square_b := PackedVector2Array([Vector2(10, 0), Vector2(14, 0), Vector2(14, 4), Vector2(10, 4)])
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(2, 2)  # inside square_a
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 0.0
	l.target_layer = 7
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([square_a, square_b], [7, 9], lights, 20, 4, 1.0)
	assert_gt(img.get_pixel(2, 2).r, 1.0)   # inside square_a, layer 7 -- lit
	assert_eq(img.get_pixel(12, 2).r, 1.0)  # inside square_b, layer 9 -- untouched despite being in range


func test_occlusion_blocks_light_behind_wall_when_shadow_weight_is_one() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(1.5, 5.5)  # left of the wall (x in [5,6])
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 1.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN, WALL], [0, 0], lights, 10, 10, 1.0)
	assert_gt(img.get_pixel(2, 5).r, 1.0)  # same side as the light -- unobstructed
	assert_eq(img.get_pixel(9, 5).r, 1.0)  # wall directly between it and the light -- fully shadowed


func test_shadow_weight_zero_ignores_occlusion_entirely() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(1.5, 5.5)
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 0.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN, WALL], [0, 0], lights, 10, 10, 1.0)
	assert_gt(img.get_pixel(9, 5).r, 1.0)  # behind the wall, but occlusion is never tested


func test_shadow_weight_partial_blends_between_blocked_and_lit() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(1.5, 5.5)
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 0.5
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN, WALL], [0, 0], lights, 10, 10, 1.0)
	var near: float = img.get_pixel(2, 5).r
	var far: float = img.get_pixel(9, 5).r
	assert_gt(far, 1.0)     # not fully neutral -- shadow_weight < 1 lets some light through
	assert_gt(near, far)    # still dimmer than the fully-unobstructed side


func test_sun_light_is_uniform_across_the_face() -> void:
	var l := LightData.new(0, "Sun", LightData.Kind.SUN)
	l.intensity = 2.0
	l.shadow_weight = 0.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([MAIN], [0], lights, 10, 10, 1.0)
	assert_eq(img.get_pixel(1, 1).r, img.get_pixel(8, 8).r)
	assert_gt(img.get_pixel(1, 1).r, 1.0)


func test_sun_light_occlusion_casts_shadow() -> void:
	var main := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 10), Vector2(0, 10)])
	var wall := PackedVector2Array([Vector2(9, 0), Vector2(10, 0), Vector2(10, 10), Vector2(9, 10)])
	var l := LightData.new(0, "Sun", LightData.Kind.SUN)
	l.direction = 0.0  # travels toward +X -- occlusion ray looks backward toward -X
	l.intensity = 2.0
	l.shadow_weight = 1.0
	var lights: Array[LightData] = [l]
	var img := LightField.bake_multiplier([main, wall], [0, 0], lights, 20, 10, 1.0)
	assert_eq(img.get_pixel(15, 5).r, 1.0)  # backward ray toward -X crosses the wall -- shadowed
	assert_gt(img.get_pixel(2, 5).r, 1.0)   # backward ray never reaches the wall -- unobstructed


func test_apply_to_color_image_multiplies_in_place() -> void:
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(2, 2)
	l.outer_radius = 100.0
	l.intensity = 2.0
	l.shadow_weight = 0.0
	var lights: Array[LightData] = [l]
	var color_img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	color_img.fill(Color(0.5, 0.5, 0.5, 1.0))
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var result := LightField.apply_to_color_image([square], [0], lights, color_img, 1.0)
	var c := result.get_pixel(2, 2)
	assert_gt(c.r, 0.5)
	assert_eq(c.a, 1.0)


func test_apply_to_color_image_no_lights_leaves_color_unchanged() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var color_img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	color_img.fill(Color(0.3, 0.4, 0.6, 1.0))
	var before := color_img.get_pixel(0, 0)  # RGBA8's own 8-bit quantization, not necessarily 0.3 exactly
	var lights: Array[LightData] = []
	var result := LightField.apply_to_color_image([square], [0], lights, color_img, 1.0)
	assert_eq(result.get_pixel(0, 0), before)
