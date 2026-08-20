extends "res://tests/framework/test_case.gd"
## VertexColorField: mean-value-coordinate sampler (see CLAUDE.md "Vertex/edge color paint" and
## its own class doc comment for why this replaced a triangulate+barycentric first version --
## that one streaked on concave shapes since ear-clipping invents arbitrary internal diagonals).
## Exact-corner and exact-boundary-edge-blend are provable MVC properties, true for any simple
## polygon; the centroid test below uses an EQUILATERAL triangle specifically, since "centroid =
## equal thirds" is a barycentric-coordinate property, not a general MVC one -- MVC gives equal
## thirds at a triangle's centroid only when 3-fold rotational symmetry forces it, which an
## equilateral triangle has and an arbitrary one doesn't.


func test_exact_corner_returns_that_corners_color() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	assert_eq(sampler.call(Vector2(0, 0)), Color.RED)
	assert_eq(sampler.call(Vector2(4, 0)), Color.GREEN)
	assert_eq(sampler.call(Vector2(4, 4)), Color.BLUE)


func test_equilateral_triangle_centroid_is_equal_thirds_of_all_three_colors() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(2, 2.0 * sqrt(3.0))])
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	var centroid := (corners[0] + corners[1] + corners[2]) / 3.0
	var c: Color = sampler.call(centroid)
	assert_lt(absf(c.r - 1.0 / 3.0), 0.001)
	assert_lt(absf(c.g - 1.0 / 3.0), 0.001)
	assert_lt(absf(c.b - 1.0 / 3.0), 0.001)


## A point on a triangle's own edge is a pure 2-point linear blend of that edge's two corner colors
## -- this is the "auto-gradient between connected vertices" property along a boundary edge. A
## provable property of mean value coordinates for any simple polygon, not just triangles.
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


## Regression for the 2026-08-19 (4) fix: painting both endpoints of a CURVED edge the same color
## must color the whole curved run between them, not just the 2 corner points -- build_sampler
## alone (colors known only at loop corners) can't do this; build_boundary_sampler/
## boundary_corners_and_colors densely samples the true curve and interpolates along it instead.
func test_boundary_sampler_colors_the_whole_curved_edge_not_just_its_endpoints() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.WHITE)
	var eid := doc.edges.add(a, b, layer)
	doc.edges.get_edge(eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(eid).cp1 = Vector2(0, -1)
	doc.vertices.set_color(a, Color.RED)
	doc.vertices.set_color(b, Color.RED)
	var f := doc.faces.get_face(fid)
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var colors: PackedColorArray = bc["colors"]
	var red_count := 0
	for col in colors:
		if col == Color.RED:
			red_count += 1
	assert_gt(red_count, 2)  # more than just the 2 corner points


## A curved edge between two DIFFERENTLY colored vertices blends smoothly along its own curve
## parameter, not just its 2 endpoints -- BOUNDARY_STEPS+1 evenly-t-spaced samples per edge, so index
## BOUNDARY_STEPS/2 is exactly the curve's own midpoint (t=0.5).
func test_boundary_sampler_blends_along_a_curved_edge_with_different_endpoint_colors() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.WHITE)
	var eid := doc.edges.add(a, b, layer)
	doc.edges.get_edge(eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(eid).cp1 = Vector2(0, -1)
	doc.vertices.set_color(a, Color.RED)
	doc.vertices.set_color(b, Color.BLUE)
	var f := doc.faces.get_face(fid)
	var bc := VertexColorField.boundary_corners_and_colors(doc, f)
	var colors: PackedColorArray = bc["colors"]
	assert_eq(colors[0], Color.RED)
	assert_eq(colors[VertexColorField.BOUNDARY_STEPS], Color.BLUE)
	var mid: Color = colors[VertexColorField.BOUNDARY_STEPS / 2]
	assert_lt(absf(mid.r - 0.5), 0.01)
	assert_lt(absf(mid.b - 0.5), 0.01)


## Regression for the 2026-08-19 (3) streaking fix: a concave "notch" pentagon with a reflex vertex
## at (2,2) is exactly the shape a naive ear-clipping triangulation would bridge with one long
## internal diagonal (e.g. corner 0 -> corner 2), which used to blend very different corner colors
## in a straight line right along that diagonal -- a hard, visible seam. Mean value coordinates have
## no diagonal at all, so two points a tiny distance apart must always get a similarly tiny color
## difference, everywhere inside the shape (true smoothness, not just "continuous but kinked").
func test_smooth_across_concave_polygon_no_seam_where_a_diagonal_used_to_fall() -> void:
	var corners := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(2, 2), Vector2(0, 4)])
	var colors := PackedColorArray([Color.RED, Color.RED, Color.BLUE, Color.BLUE, Color.BLUE])
	var sampler := VertexColorField.build_sampler(corners, colors)
	var a: Color = sampler.call(Vector2(1.9, 1.5))
	var b: Color = sampler.call(Vector2(2.0, 1.5))
	assert_lt(absf(a.r - b.r), 0.05)
	assert_lt(absf(a.b - b.b), 0.05)
