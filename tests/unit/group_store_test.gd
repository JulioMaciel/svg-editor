extends "res://tests/framework/test_case.gd"
## GroupStore: add/default-name, get/has, rename, remove, ids, JSON round-trip.


func test_add_returns_group_with_layer_id() -> void:
	var s := GroupStore.new()
	var a := s.add("Fence", 3)
	assert_eq(s.get_group(a).name, "Fence")
	assert_eq(s.get_group(a).layer_id, 3)


func test_default_name() -> void:
	var s := GroupStore.new()
	var a := s.add("", 0)
	assert_eq(s.get_group(a).name, "Group 1")


func test_has_and_remove() -> void:
	var s := GroupStore.new()
	var a := s.add("A", 0)
	assert_true(s.has(a))
	s.remove(a)
	assert_false(s.has(a))
	assert_null(s.get_group(a))


func test_rename() -> void:
	var s := GroupStore.new()
	var a := s.add("A", 0)
	s.rename(a, "B")
	assert_eq(s.get_group(a).name, "B")


func test_ids_lists_every_group() -> void:
	var s := GroupStore.new()
	var a := s.add("A", 0)
	var b := s.add("B", 0)
	var ids := s.ids()
	assert_size(ids, 2)
	assert_true(ids.has(a))
	assert_true(ids.has(b))


func test_json_round_trip() -> void:
	var s := GroupStore.new()
	s.add("Fence", 2)
	var d := s.to_json()
	var s2 := GroupStore.new()
	s2.from_json(d)
	assert_eq(s2.ids().size(), 1)
	var id: int = s2.ids()[0]
	assert_eq(s2.get_group(id).name, "Fence")
	assert_eq(s2.get_group(id).layer_id, 2)


func test_set_locked_and_is_locked() -> void:
	var s := GroupStore.new()
	var a := s.add("A", 0)
	assert_false(s.is_locked(a))
	s.set_locked(a, true)
	assert_true(s.is_locked(a))
	assert_true(s.get_group(a).locked)
	s.set_locked(a, false)
	assert_false(s.is_locked(a))


func test_is_locked_false_for_unknown_id() -> void:
	var s := GroupStore.new()
	assert_false(s.is_locked(999))


func test_locked_round_trips_through_json() -> void:
	var s := GroupStore.new()
	var a := s.add("Fence", 0)
	s.set_locked(a, true)
	var d := s.to_json()
	var s2 := GroupStore.new()
	s2.from_json(d)
	assert_true(s2.is_locked(a))


func test_legacy_json_without_locked_key_defaults_unlocked() -> void:
	var s := GroupStore.new()
	s.from_json({"next_id": 1, "items": {"0": {"id": 0, "name": "Old", "layer_id": 0}}})
	assert_false(s.is_locked(0))


func test_clear_resets_next_id() -> void:
	var s := GroupStore.new()
	s.add("A", 0)
	s.clear()
	assert_eq(s.ids(), [] as Array[int])
	var a := s.add("B", 0)
	assert_eq(a, 0)
