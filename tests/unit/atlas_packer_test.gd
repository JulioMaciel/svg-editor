extends "res://tests/framework/test_case.gd"
## AtlasPacker: pure shelf/row bin packing.


func test_single_item_fits_page_zero() -> void:
	var items: Array[AtlasPacker.Item] = [AtlasPacker.Item.new("a", 32, 32)]
	var result := AtlasPacker.pack(items, 128)
	assert_size(result.placements, 1)
	assert_empty(result.skipped)
	assert_eq(result.placements[0].page, 0)
	assert_eq(result.placements[0].rect, Rect2i(0, 0, 32, 32))


func test_shelf_wraps_within_page_on_width_overflow() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 80, 40),
		AtlasPacker.Item.new("b", 80, 40),
	]
	var result := AtlasPacker.pack(items, 100)
	assert_size(result.placements, 2)
	assert_empty(result.skipped)
	var by_key: Dictionary[String, AtlasPacker.Placement] = {}
	for p in result.placements:
		by_key[p.key] = p
	assert_eq(by_key["a"].page, 0)
	assert_eq(by_key["a"].rect, Rect2i(0, 0, 80, 40))
	assert_eq(by_key["b"].page, 0)
	assert_eq(by_key["b"].rect, Rect2i(0, 40, 80, 40))


func test_opens_new_page_on_height_overflow() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 80, 40),
		AtlasPacker.Item.new("b", 80, 40),
		AtlasPacker.Item.new("c", 80, 40),
	]
	var result := AtlasPacker.pack(items, 100)
	assert_size(result.placements, 3)
	assert_empty(result.skipped)
	var by_key: Dictionary[String, AtlasPacker.Placement] = {}
	for p in result.placements:
		by_key[p.key] = p
	assert_eq(by_key["a"].page, 0)
	assert_eq(by_key["b"].page, 0)
	assert_eq(by_key["c"].page, 1)
	assert_eq(by_key["c"].rect, Rect2i(0, 0, 80, 40))


func test_oversized_item_is_skipped_not_clipped() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("huge", 200, 40),
		AtlasPacker.Item.new("fine", 40, 40),
	]
	var result := AtlasPacker.pack(items, 100)
	assert_size(result.placements, 1)
	assert_eq(result.placements[0].key, "fine")
	assert_size(result.skipped, 1)
	assert_eq(result.skipped[0], "huge")


func test_padding_reserves_gutter_around_each_item() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 30, 30),
		AtlasPacker.Item.new("b", 30, 30),
	]
	var result := AtlasPacker.pack(items, 100, 4)
	var by_key: Dictionary[String, AtlasPacker.Placement] = {}
	for p in result.placements:
		by_key[p.key] = p
	assert_eq(by_key["a"].rect, Rect2i(4, 4, 30, 30))
	# "b" must start at least a full reserved footprint (30 + 2*4) away from "a"'s origin.
	assert_eq(by_key["b"].rect.position.x, 4 + 30 + 4 * 2)


func test_item_exceeding_page_size_even_with_padding_is_skipped() -> void:
	var items: Array[AtlasPacker.Item] = [AtlasPacker.Item.new("a", 98, 98)]
	var result := AtlasPacker.pack(items, 100, 4)
	assert_size(result.placements, 0)
	assert_size(result.skipped, 1)
