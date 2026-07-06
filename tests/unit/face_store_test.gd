extends "res://tests/framework/test_case.gd"
## FaceStore: using_vertex, set_fill, JSON round-trip (loop preserved), gradient set/clear,
## set_fill clearing an existing gradient.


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
	assert_true(s.has_gradient(f))
	assert_eq(s.get_face(f).fill, g.stops[0].color)


func test_clear_gradient() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	s.clear_gradient(f)
	assert_false(s.has_gradient(f))
	assert_null(s.get_face(f).gradient)


func test_set_fill_clears_existing_gradient() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	s.set_fill(f, Color.BLUE)
	assert_false(s.has_gradient(f))
	assert_eq(s.get_face(f).fill, Color.BLUE)


func test_set_fill_clears_palette_link() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.link_palette_color(f, 7, Color.RED)
	s.set_fill(f, Color.BLUE)
	assert_eq(s.get_face(f).palette_color_id, -1)
	assert_eq(s.get_face(f).fill, Color.BLUE)


func test_link_palette_color_resolves_fill_and_clears_gradient() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	s.link_palette_color(f, 3, Color.GREEN)
	assert_eq(s.get_face(f).palette_color_id, 3)
	assert_eq(s.get_face(f).fill, Color.GREEN)
	assert_false(s.has_gradient(f))


func test_unlink_palette_color_keeps_last_resolved_fill() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.link_palette_color(f, 3, Color.GREEN)
	s.unlink_palette_color(f)
	assert_eq(s.get_face(f).palette_color_id, -1)
	assert_eq(s.get_face(f).fill, Color.GREEN)


func test_set_layer_reassigns() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_layer(f, 5)
	assert_eq(s.ids_in_layer(0), [])
	assert_eq(s.ids_in_layer(5), [f])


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
