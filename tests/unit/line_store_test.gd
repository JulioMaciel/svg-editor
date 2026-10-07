extends "res://tests/framework/test_case.gd"
## LineStore: using_vertex (the `_by_vertex` index and set_chain's "or the index is stranded" rule),
## set_outline, JSON round-trip, z-order (bring_to_front/send_to_back). FaceStore's own test coverage
## is the template. See .claude/docs/LINES.md.


func test_using_vertex() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2, 3]), 0)
	assert_has(s.using_vertex(2), l)
	assert_empty(s.using_vertex(9))


func test_using_vertex_lists_a_line_once_even_if_the_chain_repeats_a_vertex() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2, 1, 3]), 0)
	assert_eq(s.using_vertex(1).count(l), 1)


func test_set_chain_updates_the_by_vertex_index() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2, 3]), 0)
	s.set_chain(l, PackedInt32Array([4, 5]))
	assert_empty(s.using_vertex(1))
	assert_has(s.using_vertex(4), l)
	assert_has(s.using_vertex(5), l)


func test_writing_chain_directly_would_strand_the_index_set_chain_does_not() -> void:
	# Pins the documented hazard: set_chain is the ONLY sanctioned rewrite. This test just confirms
	# the sanctioned path keeps the index correct after several rewrites in a row.
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2]), 0)
	s.set_chain(l, PackedInt32Array([2, 3]))
	s.set_chain(l, PackedInt32Array([3, 4]))
	assert_empty(s.using_vertex(1))
	assert_empty(s.using_vertex(2))
	assert_has(s.using_vertex(3), l)
	assert_has(s.using_vertex(4), l)


func test_touches_vertex() -> void:
	var s := LineStore.new()
	s.add(PackedInt32Array([1, 2]), 0)
	assert_true(s.touches_vertex(1))
	assert_false(s.touches_vertex(9))


func test_remove_clears_the_index() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2]), 0)
	s.remove(l)
	assert_empty(s.using_vertex(1))
	assert_null(s.get_line(l))
	assert_false(s.has(l))


func test_ids_in_layer() -> void:
	var s := LineStore.new()
	var a := s.add(PackedInt32Array([1, 2]), 0)
	s.add(PackedInt32Array([3, 4]), 1)
	assert_eq(s.ids_in_layer(0), [a])


func test_set_outline_sets_all_four_fields() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2]), 0)
	s.set_outline(l, 3.0, Color.RED, FaceData.OutlineJoin.ROUND, LineData.LineCap.SQUARE)
	var ld := s.get_line(l)
	assert_eq(ld.outline_width, 3.0)
	assert_eq(ld.outline_color, Color.RED)
	assert_eq(ld.outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(ld.outline_cap, LineData.LineCap.SQUARE)


func test_clear_outline_zeroes_width_but_preserves_color_join_cap() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2]), 0)
	s.set_outline(l, 3.0, Color.RED, FaceData.OutlineJoin.ROUND, LineData.LineCap.SQUARE)
	s.clear_outline(l)
	var ld := s.get_line(l)
	assert_eq(ld.outline_width, 0.0)
	assert_eq(ld.outline_color, Color.RED)
	assert_eq(ld.outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(ld.outline_cap, LineData.LineCap.SQUARE)
	assert_false(s.has_outline(l))


func test_set_hidden_and_set_name() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2]), 0)
	s.set_hidden(l, true)
	s.set_name(l, "Fence")
	var ld := s.get_line(l)
	assert_true(ld.hidden)
	assert_eq(ld.name, "Fence")


func test_json_round_trip() -> void:
	var s := LineStore.new()
	var l := s.add(PackedInt32Array([1, 2, 3]), 2)
	s.set_outline(l, 2.5, Color.BLUE, FaceData.OutlineJoin.BEVEL, LineData.LineCap.ROUND)
	s.set_hidden(l, true)
	s.set_name(l, "Wire")
	var back := LineStore.new()
	back.from_json(s.to_json())
	var ld := back.get_line(l)
	assert_eq(ld.chain, PackedInt32Array([1, 2, 3]))
	assert_eq(ld.layer, 2)
	assert_eq(ld.outline_width, 2.5)
	assert_eq(ld.outline_color, Color.BLUE)
	assert_eq(ld.outline_join, FaceData.OutlineJoin.BEVEL)
	assert_eq(ld.outline_cap, LineData.LineCap.ROUND)
	assert_true(ld.hidden)
	assert_eq(ld.name, "Wire")
	assert_has(back.using_vertex(2), l)  # from_json must rebuild the _by_vertex index too


func test_bring_to_front_and_send_to_back() -> void:
	var s := LineStore.new()
	var a := s.add(PackedInt32Array([1, 2]), 0)
	var b := s.add(PackedInt32Array([3, 4]), 0)
	s.bring_to_front(a)
	assert_eq(s.ids_in_layer(0), [b, a])
	s.send_to_back(a)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_clear_resets_everything() -> void:
	var s := LineStore.new()
	s.add(PackedInt32Array([1, 2]), 0)
	s.clear()
	assert_eq(s.count(), 0)
	assert_empty(s.ids())
	assert_empty(s.using_vertex(1))
