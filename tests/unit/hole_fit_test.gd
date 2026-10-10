extends "res://tests/framework/test_case.gd"
## HoleFit -- how a polygon sits against a region with holes (the geometric core of Make Hole, both kinds).


func _square(x: float, y: float, size: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + size, y), Vector2(x + size, y + size), Vector2(x, y + size)])


## A 10x10 region with a 4x4 hole at (3,3).
func _donut() -> Dictionary:
	return RegionBool.make(_square(0, 0, 10), [_square(3, 3, 4)] as Array[PackedVector2Array])


func test_a_polygon_in_the_solid_part_is_enclosed() -> void:
	assert_eq(HoleFit.classify(_square(0.5, 0.5, 2.0), _donut()), HoleFit.Fit.ENCLOSED)


func test_enclosed_is_winding_agnostic() -> void:
	var cw := _square(0.5, 0.5, 2.0)
	cw.reverse()
	assert_eq(HoleFit.classify(cw, _donut()), HoleFit.Fit.ENCLOSED)


func test_a_polygon_flush_with_the_outer_rim_only_touches() -> void:
	assert_eq(HoleFit.classify(_square(0, 0, 2.0), _donut()), HoleFit.Fit.TOUCHES)


func test_a_polygon_flush_with_a_hole_rim_only_touches() -> void:
	assert_eq(HoleFit.classify(_square(1, 3, 2.0), _donut()), HoleFit.Fit.TOUCHES)


func test_a_polygon_half_over_a_hole_overlaps_it() -> void:
	assert_eq(HoleFit.classify(_square(1, 4, 3.0), _donut()), HoleFit.Fit.OVERLAPS_HOLE)


func test_a_polygon_inside_a_hole_is_in_the_hole() -> void:
	assert_eq(HoleFit.classify(_square(4, 4, 2.0), _donut()), HoleFit.Fit.IN_HOLE)


func test_a_polygon_past_the_outer_ring_is_outside() -> void:
	assert_eq(HoleFit.classify(_square(8, 8, 4.0), _donut()), HoleFit.Fit.OUTSIDE)
	assert_eq(HoleFit.classify(_square(20, 20, 2.0), _donut()), HoleFit.Fit.OUTSIDE)


func test_a_degenerate_polygon_is_outside() -> void:
	var line := PackedVector2Array([Vector2(1, 1), Vector2(2, 1), Vector2(3, 1)])
	assert_eq(HoleFit.classify(line, _donut()), HoleFit.Fit.OUTSIDE)


func test_overlap_area() -> void:
	assert_lt(absf(HoleFit.overlap_area(_square(0, 0, 4), _square(2, 2, 4)) - 4.0), 1e-3)
	assert_lt(HoleFit.overlap_area(_square(0, 0, 2), _square(5, 5, 2)), 1e-6)
