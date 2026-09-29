extends "res://tests/framework/node_test_case.gd"
## ShapeHoverCard: placed left of the dock at the item's height, clamped to the window.


func _parts() -> Array[Dictionary]:
	var art := FlatArt.new()
	art.push_fill(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]), Color.RED)
	var parts: Array[Dictionary] = [{"art": art, "bbox": Rect2(0, 0, 4, 4), "lum": 0.5, "area": 8.0}]
	return parts


func test_the_card_sits_left_of_the_dock_at_the_items_height() -> void:
	var card := ShapeHoverCard.new()
	_mount(card)
	card.show_card(Rect2(900, 40, 50, 50), 880.0, _parts(), "Head", PackedStringArray(["4×4 cells"]))
	assert_true(card.is_showing())
	var s := card.card_size()
	assert_eq(card.global_position.x, 880.0 - ShapeHoverCard.GAP - s.x)
	assert_eq(card.size, s)


func test_the_card_is_clamped_into_the_window() -> void:
	var card := ShapeHoverCard.new()
	_mount(card)
	card.show_card(Rect2(5, -300, 10, 10), 20.0, _parts(), "Head", PackedStringArray())
	assert_eq(card.global_position.x, 0.0)
	assert_eq(card.global_position.y, 0.0)
	card.hide_card()
	assert_false(card.is_showing())


func test_the_card_never_takes_input() -> void:
	var card := ShapeHoverCard.new()
	_mount(card)
	assert_eq(card.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_true(card.top_level)
