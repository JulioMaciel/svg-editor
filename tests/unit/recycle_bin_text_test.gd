extends "res://tests/framework/test_case.gd"
## RecycleBinText: the status-bar line each Recycle Bin action leaves.


func _pairs(flat: Array[String]) -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	for i in range(0, flat.size(), 2):
		out.append(PackedStringArray([flat[i], flat[i + 1]]))
	return out


func test_deleted_names_a_single_asset() -> void:
	assert_eq(RecycleBinText.deleted("props/chair", 1, 0), "Moved props/chair to the Recycle Bin")


func test_deleted_counts_a_folder_and_its_dropped_blanks() -> void:
	assert_eq(RecycleBinText.deleted("props", 3, 0), "Moved 3 assets to the Recycle Bin")
	assert_eq(RecycleBinText.deleted("props", 2, 1), "Moved 2 assets to the Recycle Bin (1 empty one deleted)")


func test_deleted_says_a_blank_is_not_kept() -> void:
	assert_eq(RecycleBinText.deleted("untitled", 0, 1), "Deleted untitled (empty, not kept)")
	assert_eq(RecycleBinText.deleted("f", 0, 2), "Deleted 2 empty assets (not kept)")


func test_restored_calls_out_a_renamed_asset() -> void:
	assert_eq(RecycleBinText.restored(_pairs(["a", "a"] as Array[String])), "Restored a")
	assert_eq(RecycleBinText.restored(_pairs(["a", "a_restored"] as Array[String])),
		"Restored a as a_restored (name was taken)")
	assert_eq(RecycleBinText.restored(_pairs(["f/a", "f/a", "f/b", "f/b_restored"] as Array[String])),
		"Restored 2 assets (1 renamed, name was taken)")


func test_purged_and_emptied() -> void:
	assert_eq(RecycleBinText.purged(PackedStringArray(["a"])), "Deleted a forever")
	assert_eq(RecycleBinText.purged(PackedStringArray(["a", "b"])), "Deleted 2 assets forever")
	assert_eq(RecycleBinText.emptied(1), "Emptied the Recycle Bin (1 asset deleted forever)")
