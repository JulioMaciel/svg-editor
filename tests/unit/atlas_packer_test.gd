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


func test_scale_placements_multiplies_position_and_size() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 30, 20),
		AtlasPacker.Item.new("b", 30, 20),
	]
	var result := AtlasPacker.pack(items, 100, 4)
	var scaled := AtlasPacker.scale_placements(result.placements, 3)
	assert_size(scaled, result.placements.size())
	for i in scaled.size():
		var orig := result.placements[i]
		var s := scaled[i]
		assert_eq(s.key, orig.key)
		assert_eq(s.page, orig.page)
		assert_eq(s.rect, Rect2i(orig.rect.position * 3, orig.rect.size * 3))


func test_scale_placements_by_one_is_a_no_op() -> void:
	var items: Array[AtlasPacker.Item] = [AtlasPacker.Item.new("a", 30, 20)]
	var result := AtlasPacker.pack(items, 100, 4)
	var scaled := AtlasPacker.scale_placements(result.placements, 1)
	assert_eq(scaled[0].rect, result.placements[0].rect)


func test_placements_extent_is_the_max_far_corner_across_every_placement() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 30, 20),
		AtlasPacker.Item.new("b", 30, 20),
	]
	var result := AtlasPacker.pack(items, 100, 4)
	var expected := 0
	for p in result.placements:
		expected = maxi(expected, maxi(p.rect.position.x + p.rect.size.x, p.rect.position.y + p.rect.size.y))
	assert_eq(AtlasPacker.placements_extent(result.placements), expected)
	assert_lt(expected, 100)  # sparse content -- strictly less than the nominal page cap


func test_placements_extent_of_empty_list_is_zero() -> void:
	var empty: Array[AtlasPacker.Placement] = []
	assert_eq(AtlasPacker.placements_extent(empty), 0)


func _pages_by_key(result: AtlasPacker.Result) -> Dictionary:
	var out := {}
	for p in result.placements:
		out[p.key] = p.page
	return out


## A group lands on ONE page even where plain shelf order would split it: page 0 has room for just
## two 50-wide items under `big`, so packed loose, `rock` and one wolf take it and the other wolf goes
## to page 1. As a block the pair lands on one page together.
func test_a_group_lands_on_one_page() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("big", 100, 70),
		AtlasPacker.Item.new("rock", 50, 30),
		AtlasPacker.Item.new("wolf_n", 50, 30, "creature:wolf"),
		AtlasPacker.Item.new("wolf_e", 50, 30, "creature:wolf"),
	]
	var result := AtlasPacker.pack(items, 100)
	assert_empty(result.skipped)
	var pages := _pages_by_key(result)
	assert_eq(pages["wolf_n"], pages["wolf_e"])
	# No two placements on one page overlap.
	for a in result.placements:
		for b in result.placements:
			if a != b and a.page == b.page:
				assert_false(a.rect.intersects(b.rect), "%s overlaps %s" % [a.key, b.key])


## Members inside a block keep their gutters: padding separates them from each other too.
func test_group_members_keep_their_padding_gutters() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 10, 10, "g"),
		AtlasPacker.Item.new("b", 10, 10, "g"),
	]
	var result := AtlasPacker.pack(items, 100, 2)
	var rects := {}
	for p in result.placements:
		rects[p.key] = p.rect
	assert_eq(rects["a"], Rect2i(2, 2, 10, 10))
	assert_eq(rects["b"], Rect2i(16, 2, 10, 10))


## A group too big for one page still packs -- member by member -- rather than being skipped.
func test_a_group_too_big_for_a_page_falls_back_to_members() -> void:
	var items: Array[AtlasPacker.Item] = [
		AtlasPacker.Item.new("a", 90, 60, "g"),
		AtlasPacker.Item.new("b", 90, 60, "g"),
	]
	var result := AtlasPacker.pack(items, 100)
	assert_empty(result.skipped)
	assert_size(result.placements, 2)
