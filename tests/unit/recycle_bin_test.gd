extends "res://tests/framework/test_case.gd"
## RecycleBin: deleted-asset entries, listed newest first, never reusing an id, round-tripping
## through JSON (AssetStoreIO's "recycle_bin" section).


func test_add_then_take_hands_the_entry_back_and_removes_it() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("props/chair", {"name": "chair"}, 100)
	assert_true(bin.has(id))
	var e := bin.take(id)
	assert_eq(e["key"], "props/chair")
	assert_eq(e["deleted_at"], 100)
	assert_eq((e["doc"] as Dictionary)["name"], "chair")
	assert_false(bin.has(id))
	assert_eq(bin.size(), 0)


func test_take_and_remove_of_an_unknown_id() -> void:
	var bin := RecycleBin.new()
	assert_empty(bin.take(7))
	assert_false(bin.remove(7))
	assert_empty(bin.entry(7))


func test_remove_drops_the_entry() -> void:
	var bin := RecycleBin.new()
	var id := bin.add("a", {}, 1)
	assert_true(bin.remove(id))
	assert_false(bin.has(id))


func test_list_recent_is_newest_first_and_ties_put_the_later_id_first() -> void:
	var bin := RecycleBin.new()
	var old := bin.add("old", {}, 100)
	var tie_a := bin.add("tie_a", {}, 300)
	var newest := bin.add("newest", {}, 500)
	var tie_b := bin.add("tie_b", {}, 300)
	var ids: Array[int] = []
	for e: Dictionary in bin.list_recent():
		ids.append(int(e["id"]))
	assert_eq(ids, [newest, tie_b, tie_a, old] as Array[int])
	assert_eq(bin.list_recent()[0]["key"], "newest")


func test_ids_are_never_reused() -> void:
	var bin := RecycleBin.new()
	var a := bin.add("a", {}, 1)
	bin.remove(a)
	assert_ne(bin.add("b", {}, 2), a)


func test_json_round_trip_keeps_entries_and_the_next_id() -> void:
	var bin := RecycleBin.new()
	var a := bin.add("a", {"name": "a"}, 10)
	var b := bin.add("f/b", {"name": "b"}, 20)
	bin.remove(a)
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(bin.to_json()))
	var loaded := RecycleBin.new()
	loaded.from_json(parsed)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.entry(b)["key"], "f/b")
	assert_eq(loaded.entry(b)["deleted_at"], 20)
	assert_eq((loaded.entry(b)["doc"] as Dictionary)["name"], "b")
	assert_gt(loaded.add("c", {}, 30), b)


func test_from_json_of_nothing_is_an_empty_bin() -> void:
	var bin := RecycleBin.new()
	bin.from_json({})
	assert_eq(bin.size(), 0)
	assert_eq(bin.add("a", {}, 1), 1)
