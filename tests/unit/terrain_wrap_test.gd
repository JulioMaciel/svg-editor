extends "res://tests/framework/test_case.gd"
## TerrainWrap: pure Dictionary -> Dictionary geometry duplication, no Node/Image dependency --
## see TerrainWrap's own doc comment for the wrap rationale (PolygonSdf.bake needs geometry that
## genuinely tiles the plane, not a single isolated patch).

const PERIOD := 16.0
const MARGIN := 1.5


func _built(polygons: Array[PackedVector2Array], colors: Array[Color], paint: Array[Callable],
		pattern_recipe_ids: Array[int], tint_target: Array[bool]) -> Dictionary:
	return {"polygons": polygons, "colors": colors, "paint": paint,
		"pattern_recipe_ids": pattern_recipe_ids, "tint_target": tint_target}


func test_interior_polygon_is_not_duplicated() -> void:
	var interior := PackedVector2Array([Vector2(6, 6), Vector2(10, 6), Vector2(10, 10), Vector2(6, 10)])
	var built := _built([interior], [Color.RED], [Callable()], [-1], [false])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var polygons: Array[PackedVector2Array] = out["polygons"]
	assert_eq(polygons.size(), 1)  # no duplicates -- this polygon's bbox never reaches the margin band


func test_border_touching_polygon_gets_8_duplicates() -> void:
	# Touches x=0 (the left edge), well within MARGIN of it.
	var edge_poly := PackedVector2Array([Vector2(0, 6), Vector2(4, 6), Vector2(4, 10), Vector2(0, 10)])
	var built := _built([edge_poly], [Color.RED], [Callable()], [-1], [false])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var polygons: Array[PackedVector2Array] = out["polygons"]
	assert_eq(polygons.size(), 9)  # 1 original + 8 wrapped copies


func test_duplicate_offsets_match_period() -> void:
	var edge_poly := PackedVector2Array([Vector2(0, 6), Vector2(4, 6), Vector2(4, 10), Vector2(0, 10)])
	var built := _built([edge_poly], [Color.RED], [Callable()], [-1], [false])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var polygons: Array[PackedVector2Array] = out["polygons"]
	var uv_offsets: Array[Vector2] = out["uv_offsets"]
	assert_eq(uv_offsets[0], Vector2.ZERO)  # the original entry is never offset
	# One of the 8 duplicates must be the original shifted by exactly (+period, 0) -- the right-
	# neighbor copy that makes this left-edge shape reappear across the seam.
	var found_right_neighbor := false
	for i in range(1, polygons.size()):
		if uv_offsets[i] == Vector2(PERIOD, 0):
			found_right_neighbor = true
			assert_eq(polygons[i][0], edge_poly[0] + Vector2(PERIOD, 0))
	assert_true(found_right_neighbor)


func test_flat_color_duplicate_keeps_invalid_paint() -> void:
	var edge_poly := PackedVector2Array([Vector2(0, 6), Vector2(4, 6), Vector2(4, 10), Vector2(0, 10)])
	var built := _built([edge_poly], [Color.RED], [Callable()], [-1], [false])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var paint: Array[Callable] = out["paint"]
	for c: Callable in paint:
		assert_false(c.is_valid())  # a flat fill needs no position compensation -- colors[idx] alone suffices


func test_gradient_duplicate_paint_is_compensated() -> void:
	var edge_poly := PackedVector2Array([Vector2(0, 6), Vector2(4, 6), Vector2(4, 10), Vector2(0, 10)])
	var orig_paint := func(p: Vector2) -> Color: return Color(p.x, p.y, 0.0)
	var built := _built([edge_poly], [Color.RED], [orig_paint], [-1], [false])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var paint: Array[Callable] = out["paint"]
	var uv_offsets: Array[Vector2] = out["uv_offsets"]
	assert_eq(paint[0].call(Vector2(3, 7)), Color(3, 7, 0.0))  # the original callable, untouched
	for i in range(1, paint.size()):
		var offset: Vector2 = uv_offsets[i]
		var sample_point: Vector2 = Vector2(3, 7) + offset
		# A duplicate's compensated callable, sampled at its own wrapped position, must equal the
		# ORIGINAL callable sampled at the un-wrapped point -- true infinite tiling of the gradient.
		assert_eq(paint[i].call(sample_point), orig_paint.call(Vector2(3, 7)))


func test_duplicates_carry_matching_color_pattern_and_tint_target() -> void:
	var edge_poly := PackedVector2Array([Vector2(0, 6), Vector2(4, 6), Vector2(4, 10), Vector2(0, 10)])
	var built := _built([edge_poly], [Color.BLUE], [Callable()], [7], [true])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var colors: Array[Color] = out["colors"]
	var pattern_recipe_ids: Array[int] = out["pattern_recipe_ids"]
	var tint_target: Array[bool] = out["tint_target"]
	for i in colors.size():
		assert_eq(colors[i], Color.BLUE)
		assert_eq(pattern_recipe_ids[i], 7)
		assert_eq(tint_target[i], true)


func test_empty_built_produces_no_duplicates() -> void:
	var built := _built([], [], [], [], [])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var polygons: Array[PackedVector2Array] = out["polygons"]
	assert_true(polygons.is_empty())


## A polygon's copies sit right after it, keeping its place in paint order: a wrapped LOW shape must
## stay under a HIGHER original on the opposite edge -- appended after everything, it painted over.
func test_duplicates_keep_their_originals_paint_order() -> void:
	var low := PackedVector2Array([Vector2(14, 6), Vector2(17, 6), Vector2(17, 8), Vector2(14, 8)])  # crosses the right edge
	var high := PackedVector2Array([Vector2(0, 5), Vector2(2, 5), Vector2(2, 9), Vector2(0, 9)])  # on the left edge
	var built := _built([low, high], [Color.RED, Color.BLUE], [Callable(), Callable()], [-1, -1], [false, false])
	built["opacity"] = PackedFloat32Array([1.0, 0.5])
	var out := TerrainWrap.wrap(built, PERIOD, MARGIN)
	var colors: Array[Color] = out["colors"]
	for i in 9:
		assert_eq(colors[i], Color.RED, "entries 0..8: low and its copies")
	for i in range(9, 18):
		assert_eq(colors[i], Color.BLUE, "entries 9..17: high and its copies")
	var opacity: PackedFloat32Array = out["opacity"]
	assert_eq(opacity[0], 1.0)
	assert_eq(opacity[9], 0.5)
	assert_eq(opacity[17], 0.5, "a copy carries its original's opacity")
	# Where the left-wrapped copy of `low` meets `high`, high still wins the colour.
	var p := Vector2(0.5, 7.0)
	var stack := PolygonSdf.color_stack(p, out["polygons"], [], out["holes"])
	assert_eq(stack[0], 9)
