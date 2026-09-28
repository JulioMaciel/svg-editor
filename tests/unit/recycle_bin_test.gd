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


# --- Folder batches: one folder delete, shown and restored as one unit --------------------------

func _batch(bin: RecycleBin, folder: String, keys: Array[String], at: int) -> Array[int]:
	var items: Array[Dictionary] = []
	for k in keys:
		items.append({"key": k, "doc": {"name": k.get_file()}})
	return bin.add_batch(folder, items, at)


func test_add_batch_tags_every_entry_with_the_folder_and_the_first_id() -> void:
	var bin := RecycleBin.new()
	var ids := _batch(bin, "props", ["props/a", "props/b"] as Array[String], 50)
	assert_size(ids, 2)
	for id in ids:
		assert_eq(bin.entry(id)["folder"], "props")
		assert_eq(bin.entry(id)["batch"], ids[0])
		assert_eq(bin.entry(id)["deleted_at"], 50)


func test_list_grouped_folds_a_batch_into_one_unit_among_lone_entries() -> void:
	var bin := RecycleBin.new()
	var lone_old := bin.add("old", {}, 10)
	var ids := _batch(bin, "props", ["props/z", "props/a"] as Array[String], 20)
	var lone_new := bin.add("new", {}, 30)
	var units := bin.list_grouped()
	assert_size(units, 3)
	assert_eq(units[0]["batch"], 0)
	assert_eq((units[0]["entries"] as Array[Dictionary])[0]["id"], lone_new)
	assert_eq(units[1]["batch"], ids[0])
	assert_eq(units[1]["folder"], "props")
	var keys: Array[String] = []
	for e: Dictionary in units[1]["entries"]:
		keys.append(String(e["key"]))
	assert_eq(keys, ["props/a", "props/z"] as Array[String], "a batch lists its entries by key")
	assert_eq((units[2]["entries"] as Array[Dictionary])[0]["id"], lone_old)


func test_a_batch_down_to_one_entry_stands_alone() -> void:
	var bin := RecycleBin.new()
	var ids := _batch(bin, "props", ["props/a", "props/b"] as Array[String], 20)
	bin.remove(ids[0])
	var units := bin.list_grouped()
	assert_size(units, 1)
	assert_eq(units[0]["batch"], 0)
	assert_eq((units[0]["entries"] as Array[Dictionary])[0]["id"], ids[1])


func test_batches_round_trip_through_json() -> void:
	var bin := RecycleBin.new()
	var ids := _batch(bin, "f", ["f/a", "f/b"] as Array[String], 5)
	bin.add("lone", {}, 6)
	var loaded := RecycleBin.new()
	loaded.from_json(JSON.parse_string(JSON.stringify(bin.to_json())))
	assert_eq(loaded.entry(ids[1])["batch"], ids[0])
	assert_eq(loaded.entry(ids[1])["folder"], "f")
	assert_size(loaded.list_grouped(), 2)
	assert_false(loaded.entry(ids[1] + 1).has("batch"), "a lone entry carries no batch")


func test_clear_empties_the_bin_without_reusing_ids() -> void:
	var bin := RecycleBin.new()
	var a := bin.add("a", {}, 1)
	bin.clear()
	assert_eq(bin.size(), 0)
	assert_gt(bin.add("b", {}, 2), a)
