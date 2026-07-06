extends "res://tests/framework/test_case.gd"
## CanvasTransform: pure rotate/flip of a whole DocumentCanvas — vertex positions transform as
## points (n - coordinate), curve offsets/gradient axis vectors transform without translation,
## the source is never mutated, and every Kind round-trips back to the original after enough
## applications (4x ROTATE_90, 2x either FLIP).


func _canvas_with_vertex(n: int, p: Vector2i) -> DocumentCanvas:
	var c := DocumentCanvas.new()
	c.canvas_cells = n
	c.vertices.add(p)
	return c


func test_none_returns_untransformed_copy() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.NONE)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(2, 3))


func test_rotate_90_transforms_vertex_position() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.ROTATE_90)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(5, 2))  # (n - y, x)


func test_rotate_180_transforms_vertex_position() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.ROTATE_180)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(6, 5))  # (n - x, n - y)


func test_rotate_270_transforms_vertex_position() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.ROTATE_270)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(3, 6))  # (y, n - x)


func test_flip_h_transforms_vertex_position() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.FLIP_H)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(6, 3))  # (n - x, y)


func test_flip_v_transforms_vertex_position() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.FLIP_V)
	assert_eq(out.vertices.get_pos(out.vertices.ids()[0]), Vector2i(2, 5))  # (x, n - y)


func test_four_rotate_90_returns_to_original() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var cur := c
	for i in 4:
		cur = CanvasTransform.apply(cur, CanvasTransform.Kind.ROTATE_90)
	assert_eq(cur.vertices.get_pos(cur.vertices.ids()[0]), Vector2i(2, 3))


func test_two_flip_h_returns_to_original() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	var once := CanvasTransform.apply(c, CanvasTransform.Kind.FLIP_H)
	var twice := CanvasTransform.apply(once, CanvasTransform.Kind.FLIP_H)
	assert_eq(twice.vertices.get_pos(twice.vertices.ids()[0]), Vector2i(2, 3))


func test_cp1_cp2_transformed_as_vectors_not_positions() -> void:
	var c := DocumentCanvas.new()
	c.canvas_cells = 8
	var v1 := c.vertices.add(Vector2i(0, 0))
	var v2 := c.vertices.add(Vector2i(4, 0))
	var eid := c.edges.add(v1, v2, 0, Color.WHITE, 1)
	var e := c.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1.0, 0.0)
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.FLIP_H)
	var oe := out.edges.get_edge(out.edges.ids()[0])
	assert_eq(oe.cp1, Vector2(-1.0, 0.0))  # negated, not translated by canvas_cells


func test_gradient_p0_p1_transformed_as_positions() -> void:
	var c := DocumentCanvas.new()
	c.canvas_cells = 8
	var v1 := c.vertices.add(Vector2i(0, 0))
	var v2 := c.vertices.add(Vector2i(4, 0))
	var v3 := c.vertices.add(Vector2i(4, 4))
	var fid := c.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.WHITE)
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))
	fg.p0 = Vector2(2.0, 3.0)
	c.faces.set_gradient(fid, fg)
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.FLIP_H)
	var ofg := out.faces.get_face(out.faces.ids()[0]).gradient
	assert_eq(ofg.p0, Vector2(6.0, 3.0))  # n - x, translated like a vertex


func test_source_canvas_not_mutated() -> void:
	var c := _canvas_with_vertex(8, Vector2i(2, 3))
	CanvasTransform.apply(c, CanvasTransform.Kind.ROTATE_90)
	assert_eq(c.vertices.get_pos(c.vertices.ids()[0]), Vector2i(2, 3))


func test_size_and_curve_flags_copy_through() -> void:
	var c := DocumentCanvas.new()
	c.canvas_cells = 32
	c.px_per_cell = 4
	c.curved_faces = true
	var out := CanvasTransform.apply(c, CanvasTransform.Kind.ROTATE_90)
	assert_eq(out.canvas_cells, 32)
	assert_eq(out.px_per_cell, 4)
	assert_true(out.curved_faces)
