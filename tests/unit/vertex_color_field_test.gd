extends "res://tests/framework/test_case.gd"
## VertexColorField: triangulate-once + barycentric-blend sampler, see CLAUDE.md "Vertex/edge color
## paint". Single-triangle cases are exact and triangulation-order-independent; the square/centroid
## cases below don't depend on which diagonal Geometry2D.triangulate_polygon picks either, since
## every assertion either targets an exact corner (always weight 1 for that corner, whichever
## triangle contains it) or a point known to be inside one specific, unambiguous triangle.


func test_exact_corner_returns_that_corners_color() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	assert_eq(sampler.call(Vector2(0, 0)), Color.RED)
	assert_eq(sampler.call(Vector2(4, 0)), Color.GREEN)
	assert_eq(sampler.call(Vector2(4, 4)), Color.BLUE)


func test_triangle_centroid_is_equal_thirds_of_all_three_colors() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	var centroid := (corners[0] + corners[1] + corners[2]) / 3.0
	var c: Color = sampler.call(centroid)
	assert_lt(absf(c.r - 1.0 / 3.0), 0.001)
	assert_lt(absf(c.g - 1.0 / 3.0), 0.001)
	assert_lt(absf(c.b - 1.0 / 3.0), 0.001)


## A point on a triangle's own edge is a pure 2-point linear blend of that edge's two corner colors
## -- this is the "auto-gradient between connected vertices" property along a boundary edge.
func test_edge_midpoint_is_a_50_50_blend_of_its_two_endpoints() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	var mid := (corners[0] + corners[1]) / 2.0
	var c: Color = sampler.call(mid)
	assert_lt(absf(c.r - 0.5), 0.001)
	assert_lt(absf(c.g - 0.5), 0.001)
	assert_lt(absf(c.b - 0.0), 0.001)


func test_same_color_everywhere_is_unchanged_regardless_of_point() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var colors := PackedColorArray([Color.CYAN, Color.CYAN, Color.CYAN, Color.CYAN])
	var sampler := VertexColorField.build_sampler(corners, colors)
	assert_eq(sampler.call(Vector2(2, 2)), Color.CYAN)
	assert_eq(sampler.call(Vector2(0.5, 0.5)), Color.CYAN)
