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
