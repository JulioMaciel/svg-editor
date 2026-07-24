extends "res://tests/framework/test_case.gd"
## LightStore: add (default naming), remove, rename, list/order, JSON round-trip.


func test_add_appends_in_order() -> void:
	var s := LightStore.new()
	var a := s.add()
	var b := s.add()
	assert_eq(s.order(), [a, b])
	assert_eq(s.count(), 2)


func test_default_name() -> void:
	var s := LightStore.new()
	var a := s.add()
	var b := s.add()
	assert_eq(s.get_light(a).name, "Directional Light 1")
	assert_eq(s.get_light(b).name, "Directional Light 2")


func test_explicit_name_overrides_default() -> void:
	var s := LightStore.new()
	var a := s.add("Torch")
	assert_eq(s.get_light(a).name, "Torch")


func test_remove() -> void:
	var s := LightStore.new()
	var a := s.add()
	var b := s.add()
	s.remove(a)
	assert_eq(s.order(), [b])
	assert_null(s.get_light(a))
	assert_false(s.has(a))


func test_rename() -> void:
	var s := LightStore.new()
	var a := s.add()
	s.rename(a, "Campfire")
	assert_eq(s.get_light(a).name, "Campfire")


func test_is_empty() -> void:
	var s := LightStore.new()
	assert_true(s.is_empty())
	s.add()
	assert_false(s.is_empty())


func test_list_returns_full_objects_in_order() -> void:
	var s := LightStore.new()
	var a := s.add("First")
	var b := s.add("Second")
	var lst := s.list()
	assert_eq(lst.size(), 2)
	assert_eq(lst[0].id, a)
	assert_eq(lst[0].name, "First")
	assert_eq(lst[1].id, b)
	assert_eq(lst[1].name, "Second")


func test_json_round_trip() -> void:
	var s := LightStore.new()
	s.add("Sky")
	var a := s.add("Lamp")
	s.get_light(a).target_layer = 2
	var d := s.to_json()
	var s2 := LightStore.new()
	s2.from_json(d)
	assert_eq(s2.count(), 2)
	assert_eq(s2.get_light(s2.order()[0]).name, "Sky")
	assert_eq(s2.get_light(s2.order()[1]).target_layer, 2)


func test_from_json_empty_dict_yields_empty_store() -> void:
	var s := LightStore.new()
	s.add()
	s.from_json({})
	assert_true(s.is_empty())
	assert_eq(s.count(), 0)


func test_clear() -> void:
	var s := LightStore.new()
	s.add()
	s.add()
	s.clear()
	assert_true(s.is_empty())
