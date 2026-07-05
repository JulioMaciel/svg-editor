extends "res://tests/framework/test_case.gd"
## LayerStore: ordered add, reorder (z-order), rename/visibility, remove, JSON round-trip.


func test_add_appends_in_order() -> void:
	var s := LayerStore.new()
	var a := s.add("Base")
	var b := s.add("Top")
	assert_eq(s.order(), [a, b])
	assert_eq(s.get_layer(a).name, "Base")


func test_default_name() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_layer(a).name, "Layer 1")


func test_reorder_moves_layer() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var b := s.add()
	var c := s.add()
	s.reorder(c, 0)
	assert_eq(s.order(), [c, a, b])


func test_visibility_and_rename() -> void:
	var s := LayerStore.new()
	var a := s.add("X")
	s.rename(a, "Y")
	s.set_visible(a, false)
	assert_eq(s.get_layer(a).name, "Y")
	assert_false(s.is_visible(a))


func test_remove() -> void:
	var s := LayerStore.new()
	var a := s.add()
	var b := s.add()
	s.remove(a)
	assert_eq(s.order(), [b])


func test_json_round_trip() -> void:
	var s := LayerStore.new()
	s.add("Outline")
	s.add("Fill")
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	assert_eq(s2.count(), 2)
	assert_eq(s2.get_layer(s2.order()[0]).name, "Outline")


func test_default_opacity_is_one() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_eq(s.get_opacity(a), 1.0)


func test_set_opacity_is_clamped() -> void:
	var s := LayerStore.new()
	var a := s.add()
	s.set_opacity(a, 1.5)
	assert_eq(s.get_opacity(a), 1.0)
	s.set_opacity(a, -0.5)
	assert_eq(s.get_opacity(a), 0.0)
	s.set_opacity(a, 0.4)
	assert_eq(s.get_opacity(a), 0.4)


func test_color_tag_default_none_then_set_and_clear() -> void:
	var s := LayerStore.new()
	var a := s.add()
	assert_false(s.has_color_tag(a))
	s.set_color_tag(a, Color(1.0, 0.0, 0.0, 1.0))
	assert_true(s.has_color_tag(a))
	assert_eq(s.get_color_tag(a), Color(1.0, 0.0, 0.0, 1.0))
	s.set_color_tag(a, Color(0, 0, 0, 0))
	assert_false(s.has_color_tag(a))


func test_get_opacity_and_color_tag_default_for_missing_layer() -> void:
	var s := LayerStore.new()
	assert_eq(s.get_opacity(999), 1.0)
	assert_eq(s.get_color_tag(999), Color(0, 0, 0, 0))


func test_json_round_trip_includes_opacity_and_color_tag() -> void:
	var s := LayerStore.new()
	var a := s.add("Outline")
	s.set_opacity(a, 0.5)
	s.set_color_tag(a, Color(0.0, 1.0, 0.0, 1.0))
	var d := s.to_json()
	var s2 := LayerStore.new()
	s2.from_json(d)
	var id := s2.order()[0]
	assert_eq(s2.get_opacity(id), 0.5)
	assert_eq(s2.get_color_tag(id), Color(0.0, 1.0, 0.0, 1.0))


func test_json_from_json_defaults_opacity_and_tag_when_absent() -> void:
	var s := LayerStore.new()
	s.from_json({"next_id": 1, "order": [{"id": 0, "name": "Old", "visible": true, "locked": false}]})
	assert_eq(s.get_opacity(0), 1.0)
	assert_false(s.has_color_tag(0))
