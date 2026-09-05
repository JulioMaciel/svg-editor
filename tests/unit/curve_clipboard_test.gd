extends "res://tests/framework/test_case.gd"
## CurveClipboard: the Curve panel's Copy/Paste pair -- lifting one edge's bow into the session
## buffer in that edge's own local frame, then rebuilding it in each target's frame so the same bow
## lands proportional on a longer/shorter/rotated edge instead of raw-offset-identical.


func _doc() -> AssetDocument:
	return AssetDocument.new()


func _edge(doc: AssetDocument, a: Vector2, b: Vector2) -> int:
	var layer: int = doc.layers.order()[0]
	return doc.edges.add(doc.vertices.add(a), doc.vertices.add(b), layer)


func test_buffer_starts_empty() -> void:
	var c := CurveClipboard.new()
	assert_false(c.has_curve())
	assert_eq(c.kind(), -1)
	assert_eq(c.paste_into(_doc(), [] as Array[int]), 0)


func test_copy_then_paste_onto_an_identical_edge_reproduces_it_exactly() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(0, 5), Vector2(10, 5))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(1, -3)
	var c := CurveClipboard.new()
	assert_true(c.copy_from(doc, src))
	assert_true(c.has_curve())
	assert_eq(c.kind(), EdgeData.CurveKind.QUAD)
	assert_eq(c.paste_into(doc, [dst] as Array[int]), 1)
	var d := doc.edges.get_edge(dst)
	assert_eq(d.curve, EdgeData.CurveKind.QUAD)
	assert_true(d.cp1.is_equal_approx(Vector2(1, -3)))
	assert_true(d.border_authored)


## The whole point of the local frame: a bow pasted onto a twice-as-long edge stays proportional
## rather than keeping the source's absolute offsets (which would leave it half as deep).
func test_paste_scales_with_the_target_chord_length() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(0, 5), Vector2(20, 5))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, -4)
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	c.paste_into(doc, [dst] as Array[int])
	assert_true(doc.edges.get_edge(dst).cp1.is_equal_approx(Vector2(0, -8)))


## ...and rotates: pasting onto a vertical edge puts the bow perpendicular to THAT chord.
func test_paste_rotates_into_the_target_frame() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(20, 0), Vector2(20, 10))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, 3)  # +y is the source's own "left of the chord" side
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	c.paste_into(doc, [dst] as Array[int])
	# the target's chord points +y, so its perpendicular is -x
	assert_true(doc.edges.get_edge(dst).cp1.is_equal_approx(Vector2(-3, 0)))


## A target stored back-to-front has a flipped frame, so the bow comes out mirrored -- which is
## exactly what pasting onto the opposite half of a symmetric shape should do.
func test_paste_onto_a_reversed_edge_mirrors_the_bow() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(10, 5), Vector2(0, 5))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(2, -3)
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	c.paste_into(doc, [dst] as Array[int])
	assert_true(doc.edges.get_edge(dst).cp1.is_equal_approx(Vector2(-2, 3)))


func test_paste_carries_cubic_slots_and_extra_handles() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(0, 5), Vector2(10, 5))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.CUBIC
	s.cp1 = Vector2(3, -2)
	s.cp2 = Vector2(-3, -4)
	s.extra_cp1 = [Vector2(1, -1)] as Array[Vector2]
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	c.paste_into(doc, [dst] as Array[int])
	var d := doc.edges.get_edge(dst)
	assert_eq(d.curve, EdgeData.CurveKind.CUBIC)
	assert_true(d.cp1.is_equal_approx(Vector2(3, -2)))
	assert_true(d.cp2.is_equal_approx(Vector2(-3, -4)))
	assert_size(d.extra_cp1, 1)
	assert_true(d.extra_cp1[0].is_equal_approx(Vector2(1, -1)))


func test_paste_stamps_every_selected_edge_and_counts_them() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var d1 := _edge(doc, Vector2(0, 5), Vector2(10, 5))
	var d2 := _edge(doc, Vector2(0, 9), Vector2(10, 9))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, -2)
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	assert_eq(c.paste_into(doc, [d1, d2] as Array[int]), 2)
	# re-pasting the same curve changes nothing, so it costs no undo step
	assert_eq(c.paste_into(doc, [d1, d2] as Array[int]), 0)
	assert_false(c.would_change(doc, [d1, d2] as Array[int]))


func test_would_change_gates_the_undo_step() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(0, 5), Vector2(10, 5))
	var c := CurveClipboard.new()
	assert_false(c.would_change(doc, [dst] as Array[int]))  # empty buffer
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, -2)
	c.copy_from(doc, src)
	assert_true(c.would_change(doc, [dst] as Array[int]))
	c.paste_into(doc, [dst] as Array[int])
	assert_false(c.would_change(doc, [dst] as Array[int]))


## A straight source is a legitimate thing to copy -- the buffer holds whatever the edge was, so
## pasting it straightens the targets.
func test_copying_a_straight_edge_pastes_straight() -> void:
	var doc := _doc()
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var dst := _edge(doc, Vector2(0, 5), Vector2(10, 5))
	var d := doc.edges.get_edge(dst)
	d.curve = EdgeData.CurveKind.QUAD
	d.cp1 = Vector2(0, -3)
	var c := CurveClipboard.new()
	c.copy_from(doc, src)
	assert_eq(c.kind(), EdgeData.CurveKind.STRAIGHT)
	assert_eq(c.paste_into(doc, [dst] as Array[int]), 1)
	assert_eq(d.curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(d.cp1, Vector2.ZERO)


## A zero-length chord has no frame to express offsets in -- copy refuses (buffer untouched) and
## paste skips such a target rather than dividing by zero.
func test_degenerate_chords_are_refused() -> void:
	var doc := _doc()
	var deg := _edge(doc, Vector2(4, 4), Vector2(4, 4))
	var c := CurveClipboard.new()
	assert_false(c.copy_from(doc, deg))
	assert_false(c.has_curve())
	assert_false(c.copy_from(doc, 999))
	var src := _edge(doc, Vector2(0, 0), Vector2(10, 0))
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, -2)
	c.copy_from(doc, src)
	assert_eq(c.paste_into(doc, [deg, 999] as Array[int]), 0)
