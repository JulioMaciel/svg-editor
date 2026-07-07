extends "res://tests/framework/test_case.gd"
## TagSchema: add/remove/rename key, add/remove value, JSON round-trip.


func test_add_key_and_has_key() -> void:
	var s := TagSchema.new()
	assert_true(s.add_key("facing"))
	assert_true(s.has_key("facing"))


func test_add_key_rejects_empty_and_duplicate() -> void:
	var s := TagSchema.new()
	assert_false(s.add_key(""))
	s.add_key("facing")
	assert_false(s.add_key("facing"))


func test_remove_key_also_drops_its_values() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	s.remove_key("facing")
	assert_false(s.has_key("facing"))
	assert_empty(s.values_for("facing"))


func test_rename_key_migrates_values() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	assert_true(s.rename_key("facing", "direction"))
	assert_false(s.has_key("facing"))
	assert_true(s.has_key("direction"))
	assert_has(Array(s.values_for("direction")), "north")


func test_rename_key_rejects_empty_duplicate_or_missing() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_key("equip")
	assert_false(s.rename_key("facing", ""))
	assert_false(s.rename_key("facing", "equip"))
	assert_false(s.rename_key("missing", "new_key"))


func test_add_value_rejects_missing_key_and_duplicate() -> void:
	var s := TagSchema.new()
	assert_false(s.add_value("missing", "north"))
	s.add_key("facing")
	assert_true(s.add_value("facing", "north"))
	assert_false(s.add_value("facing", "north"))


func test_remove_value() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	s.add_value("facing", "south")
	s.remove_value("facing", "north")
	var values := Array(s.values_for("facing"))
	assert_eq(values.size(), 1)
	assert_has(values, "south")


func test_values_for_unknown_key_is_empty() -> void:
	var s := TagSchema.new()
	assert_empty(s.values_for("missing"))


func test_rename_value_updates_in_place() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	s.add_value("facing", "south")
	assert_true(s.rename_value("facing", "north", "up"))
	var values := Array(s.values_for("facing"))
	assert_eq(values, ["up", "south"])


func test_rename_value_rejects_missing_key_value_empty_or_duplicate() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	s.add_value("facing", "south")
	assert_false(s.rename_value("missing", "north", "up"))
	assert_false(s.rename_value("facing", "missing", "up"))
	assert_false(s.rename_value("facing", "north", ""))
	assert_false(s.rename_value("facing", "north", "south"))
	assert_has(Array(s.values_for("facing")), "north")


func test_json_round_trip() -> void:
	var s := TagSchema.new()
	s.add_key("facing")
	s.add_value("facing", "north")
	s.add_value("facing", "south")
	s.add_key("equip")
	s.add_value("equip", "sword")
	var d := s.to_json()
	var s2 := TagSchema.new()
	s2.from_json(d)
	assert_has(Array(s2.keys()), "facing")
	assert_has(Array(s2.keys()), "equip")
	assert_has(Array(s2.values_for("facing")), "north")
	assert_has(Array(s2.values_for("facing")), "south")
	assert_has(Array(s2.values_for("equip")), "sword")
