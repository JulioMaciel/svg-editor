extends "res://tests/framework/test_case.gd"
## FaceStore: using_vertex, set_fill, JSON round-trip (loop preserved), gradient set/clear,
## set_fill clearing an existing gradient, z-order (bring_to_front/send_to_back/bring_forward/
## send_backward).


func test_using_vertex() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	assert_has(s.using_vertex(2), f)
	assert_empty(s.using_vertex(9))


func test_set_fill() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_fill(f, Color.BLUE)
	assert_eq(s.get_face(f).fill, Color.BLUE)


func test_set_gradient_syncs_fill_to_first_stop() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	s.set_gradient(f, g)
	assert_true(s.get_face(f).gradient != null)
	assert_eq(s.get_face(f).fill, g.stops[0].color)


func test_set_fill_clears_existing_gradient() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	s.set_fill(f, Color.BLUE)
	assert_false(s.get_face(f).gradient != null)
	assert_eq(s.get_face(f).fill, Color.BLUE)


## Texture is an independent overlay now (2026-08-18, see CLAUDE.md "Hand-painted texture fill") --
## linking one leaves an existing gradient tint untouched, unlike the old mutually-exclusive model.
func test_set_pattern_leaves_existing_gradient_untouched() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	s.set_pattern(f, 9)
	assert_true(s.get_face(f).pattern_recipe != -1)
	assert_true(s.get_face(f).gradient != null)
	assert_eq(s.get_face(f).pattern_recipe, 9)


func test_clear_pattern() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_fill(f, Color.BLUE)
	s.set_pattern(f, 9)
	s.clear_pattern(f)
	assert_false(s.get_face(f).pattern_recipe != -1)
	assert_eq(s.get_face(f).fill, Color.BLUE)  # tint untouched by link or unlink


func test_set_fill_leaves_existing_pattern_untouched() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_pattern(f, 9)
	s.set_fill(f, Color.RED)
	assert_true(s.get_face(f).pattern_recipe != -1)
	assert_eq(s.get_face(f).fill, Color.RED)


func test_set_gradient_leaves_existing_pattern_untouched() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_pattern(f, 9)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	assert_true(s.get_face(f).pattern_recipe != -1)
	assert_true(s.get_face(f).gradient != null)


func test_set_outline_leaves_fill_gradient_and_pattern_untouched() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_fill(f, Color.RED)
	s.set_pattern(f, 9)
	s.set_outline(f, 1.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	assert_eq(s.get_face(f).fill, Color.RED)
	assert_true(s.get_face(f).pattern_recipe != -1)
	assert_true(s.has_outline(f))
	assert_eq(s.get_face(f).outline_width, 1.5)
	assert_eq(s.get_face(f).outline_color, Color.BLUE)
	assert_eq(s.get_face(f).outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(s.get_face(f).outline_join, FaceData.OutlineJoin.ROUND)


func test_set_fill_and_set_gradient_leave_existing_outline_untouched() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_outline(f, 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	s.set_fill(f, Color.RED)
	assert_true(s.has_outline(f))
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	assert_true(s.has_outline(f))


func test_clear_outline_zeroes_width_but_preserves_color_align_join() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_outline(f, 1.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	s.clear_outline(f)
	assert_false(s.has_outline(f))
	assert_eq(s.get_face(f).outline_width, 0.0)
	assert_eq(s.get_face(f).outline_color, Color.BLUE)
	assert_eq(s.get_face(f).outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(s.get_face(f).outline_join, FaceData.OutlineJoin.ROUND)


func test_set_outline_width_color_align_join_individually() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_outline_width(f, 2.0)
	s.set_outline_color(f, Color.GREEN)
	s.set_outline_align(f, FaceData.OutlineAlign.INSIDE)
	s.set_outline_join(f, FaceData.OutlineJoin.BEVEL)
	var face := s.get_face(f)
	assert_eq(face.outline_width, 2.0)
	assert_eq(face.outline_color, Color.GREEN)
	assert_eq(face.outline_align, FaceData.OutlineAlign.INSIDE)
	assert_eq(face.outline_join, FaceData.OutlineJoin.BEVEL)


func test_set_layer_reassigns() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_layer(f, 5)
	assert_eq(s.ids_in_layer(0), [])
	assert_eq(s.ids_in_layer(5), [f])


func test_set_layer_outline_excluded() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([0, 1, 2]), 0, Color.RED)
	assert_false(s.get_face(f).layer_outline_excluded)
	s.set_layer_outline_excluded(f, true)
	assert_true(s.get_face(f).layer_outline_excluded)
	s.set_layer_outline_excluded(f, false)
	assert_false(s.get_face(f).layer_outline_excluded)
	s.set_layer_outline_excluded(999, true)  # no such face: nothing happens


func test_set_tint_target() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_false(s.get_face(f).tint_target)
	s.set_tint_target(f, true)
	assert_true(s.get_face(f).tint_target)
	s.set_tint_target(f, false)
	assert_false(s.get_face(f).tint_target)


func test_set_and_get_side() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(s.get_side(f), "")
	s.set_side(f, "left")
	assert_eq(s.get_side(f), "left")


func test_set_and_get_side_v_and_side_r() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(s.get_side_v(f), "")
	assert_eq(s.get_side_r(f), "")
	s.set_side_v(f, "top")
	s.set_side_r(f, "outer")
	assert_eq(s.get_side_v(f), "top")
	assert_eq(s.get_side_r(f), "outer")


func test_set_and_get_use_parent_name() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_false(s.get_use_parent_name(f))
	s.set_use_parent_name(f, true)
	assert_true(s.get_use_parent_name(f))


func test_get_side_default_for_missing_face() -> void:
	var s := FaceStore.new()
	assert_eq(s.get_side(999), "")
	assert_eq(s.get_side_v(999), "")
	assert_eq(s.get_side_r(999), "")
	assert_false(s.get_use_parent_name(999))


func test_json_round_trip() -> void:
	var s := FaceStore.new()
	s.add(PackedInt32Array([1, 2, 3, 4]), 2, Color(0.5, 0.5, 0.5, 1.0))
	var d := s.to_json()
	var s2 := FaceStore.new()
	s2.from_json(d)
	var id := s2.ids()[0]
	var f := s2.get_face(id)
	assert_eq(f.loop, PackedInt32Array([1, 2, 3, 4]))
	assert_eq(f.layer, 2)


func test_bring_to_front_and_send_to_back() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var c := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(s.ids_in_layer(0), [a, b, c])
	s.bring_to_front(a)
	assert_eq(s.ids_in_layer(0), [b, c, a])
	s.send_to_back(c)
	assert_eq(s.ids_in_layer(0), [c, b, a])


func test_bring_forward_and_send_backward_step_one() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var c := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.bring_forward(a)
	assert_eq(s.ids_in_layer(0), [b, a, c])
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b, c])


func test_bring_forward_noop_when_already_frontmost() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.bring_forward(b)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_send_backward_noop_when_already_backmost() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b])


## place_behind is an EXACT slot, not send_backward's single step: `c` lands directly behind `a`
## even with `b` sitting between them (the Outline-behind-its-parent case a one-step send_backward
## got wrong whenever the layer held a face added after the parent).
func test_place_behind_lands_directly_behind_target_across_a_gap() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var c := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.place_behind(c, a)
	assert_eq(s.ids_in_layer(0), [c, a, b])


func test_place_behind_noop_when_already_directly_behind_or_self() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.place_behind(a, b)
	assert_eq(s.ids_in_layer(0), [a, b])
	s.place_behind(a, a)
	assert_eq(s.ids_in_layer(0), [a, b])
	s.place_behind(a, 999)
	assert_eq(s.ids_in_layer(0), [a, b])


## A same-layer swap must not disturb another layer's relative order (other-layer ids interleave
## in the global _order array between the swapped pair).
func test_reorder_does_not_disturb_other_layers() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var x := s.add(PackedInt32Array([1, 2, 3]), 1, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var y := s.add(PackedInt32Array([1, 2, 3]), 1, Color.WHITE)
	s.bring_forward(a)
	assert_eq(s.ids_in_layer(0), [b, a])
	assert_eq(s.ids_in_layer(1), [x, y])


func test_json_round_trip_preserves_order() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.bring_to_front(a)
	var d := s.to_json()
	var s2 := FaceStore.new()
	s2.from_json(d)
	assert_eq(s2.ids_in_layer(0), [b, a])


# --- _by_vertex index (using_vertex/touches_vertex are O(1) lookups now, not full scans) ---

func test_using_vertex_after_remove() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	s.remove(f)
	assert_empty(s.using_vertex(2))
	assert_false(s.touches_vertex(2))


func test_set_loop_repoints_the_index() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	s.set_loop(f, PackedInt32Array([4, 5, 6]))
	assert_empty(s.using_vertex(2))
	assert_has(s.using_vertex(5), f)
	assert_eq(s.get_face(f).loop, PackedInt32Array([4, 5, 6]))


func test_using_vertex_lists_a_face_once_per_repeated_vertex() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 1, 3]), 0, Color.GREEN)
	assert_eq(s.using_vertex(1).size(), 1)
	s.remove(f)
	assert_empty(s.using_vertex(1))


func test_two_faces_sharing_a_vertex_both_listed() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	var b := s.add(PackedInt32Array([2, 4, 5]), 0, Color.RED)
	assert_has(s.using_vertex(2), a)
	assert_has(s.using_vertex(2), b)
	s.remove(a)
	assert_eq(s.using_vertex(2), [b] as Array[int])


func test_index_survives_json_round_trip() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	var t := FaceStore.new()
	t.from_json(s.to_json())
	assert_has(t.using_vertex(2), f)
	assert_true(t.touches_vertex(3))
	assert_false(t.touches_vertex(9))


func test_clear_empties_the_index() -> void:
	var s := FaceStore.new()
	s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	s.clear()
	assert_false(s.touches_vertex(1))


# --- hole rings (HOLES.md) --------------------------------------------------------------

func test_set_holes_indexes_hole_vertices() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3, 4]), 0, Color.WHITE)
	var holes: Array[PackedInt32Array] = [PackedInt32Array([5, 6, 7])]
	s.set_holes(f, holes)
	assert_has(s.using_vertex(6), f)
	assert_true(s.touches_vertex(7))
	var none: Array[PackedInt32Array] = []
	s.set_holes(f, none)
	assert_false(s.touches_vertex(6))
	assert_has(s.using_vertex(1), f)


func test_set_ring_rewrites_one_ring_and_keeps_the_index() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3, 4]), 0, Color.WHITE)
	var holes: Array[PackedInt32Array] = [PackedInt32Array([5, 6, 7])]
	s.set_holes(f, holes)
	s.set_ring(f, 1, PackedInt32Array([5, 6, 7, 8]))
	assert_eq(s.get_face(f).holes[0], PackedInt32Array([5, 6, 7, 8]))
	assert_has(s.using_vertex(8), f)
	s.set_ring(f, 0, PackedInt32Array([1, 2, 3]))  # k == 0 is the outer loop
	assert_false(s.touches_vertex(4))
	assert_has(s.using_vertex(8), f)


func test_a_face_lists_once_when_a_vertex_repeats_across_rings() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3, 4]), 0, Color.WHITE)
	var holes: Array[PackedInt32Array] = [PackedInt32Array([1, 6, 7])]
	s.set_holes(f, holes)
	assert_size(s.using_vertex(1), 1)
	s.remove(f)
	assert_false(s.touches_vertex(1))
	assert_false(s.touches_vertex(6))


func test_from_json_reindexes_hole_vertices() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3, 4]), 0, Color.WHITE)
	var holes: Array[PackedInt32Array] = [PackedInt32Array([5, 6, 7])]
	s.set_holes(f, holes)
	var t := FaceStore.new()
	t.from_json(s.to_json())
	assert_has(t.using_vertex(6), f)


func test_place_above_puts_a_face_directly_above_its_target() -> void:
	var s := FaceStore.new()
	var a := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var b := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	var c := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.place_above(c, a)
	assert_eq(s.ids_in_layer(0), [a, c, b])
