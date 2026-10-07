extends "res://tests/framework/node_test_case.gd"
## TileFlow: the Layers grid view's square-tile layout -- Auto (fit as many target-size tiles as the
## width allows, then stretch to fill) vs a fixed column count (side = width / N).


func test_auto_fits_as_many_target_tiles_as_the_width_allows_then_stretches() -> void:
	# 250 px, target 56, gap 4: floor(254 / 60) = 4 columns, (250 - 12) / 4 = 59 px each.
	assert_eq(TileFlow.layout(250.0, 56, 0, 4.0), Vector2i(4, 59))
	# Wider column -> more tiles, still no ragged gap.
	assert_eq(TileFlow.layout(400.0, 56, 0, 4.0), Vector2i(6, 63))


func test_a_fixed_column_count_sizes_tiles_from_the_width() -> void:
	assert_eq(TileFlow.layout(250.0, 56, 2, 4.0), Vector2i(2, 123))
	assert_eq(TileFlow.layout(400.0, 999, 2, 4.0), Vector2i(2, 198))  # target unused


func test_a_narrow_width_keeps_one_column_and_the_min_side() -> void:
	assert_eq(TileFlow.layout(30.0, 56, 0, 4.0).x, 1)
	assert_eq(TileFlow.layout(20.0, 56, 8, 4.0).y, int(TileFlow.MIN_SIDE))


func test_no_width_yet_is_one_target_tile() -> void:
	assert_eq(TileFlow.layout(0.0, 56, 0), Vector2i(1, 56))


func test_height_counts_rows_and_gaps() -> void:
	assert_eq(TileFlow.height_for(0, Vector2i(4, 50)), 0.0)
	assert_eq(TileFlow.height_for(4, Vector2i(4, 50)), 50.0)
	assert_eq(TileFlow.height_for(5, Vector2i(4, 50), 4.0), 104.0)


func test_sort_places_children_row_major_and_sets_its_height() -> void:
	var flow := TileFlow.new()
	flow.configure(56, 2)
	for i in 3:
		flow.add_child(Control.new())
	_mount(flow)
	flow.size = Vector2(124.0, 0.0)
	flow.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var a: Control = flow.get_child(0)
	var b: Control = flow.get_child(1)
	var c: Control = flow.get_child(2)
	assert_eq(a.position, Vector2(0, 0))
	assert_eq(b.position, Vector2(64, 0))
	assert_eq(c.position, Vector2(0, 64))
	assert_eq(a.size, Vector2(60, 60))
	assert_eq(flow.custom_minimum_size.y, 124.0)


func test_margin_left_shifts_the_grid() -> void:
	var flow := TileFlow.new()
	flow.configure(56, 1)
	flow.set_margin_left(12.0)
	flow.add_child(Control.new())
	_mount(flow)
	flow.size = Vector2(112.0, 0.0)
	flow.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var a: Control = flow.get_child(0)
	assert_eq(a.position.x, 12.0)
	assert_eq(a.size.x, 100.0)


## The Layers panel's depth band behind a layer's tiles: transparent until a panel sets one, and it adds no
## padding (the tiles' layout is untouched).
func test_band_round_trips_and_leaves_the_layout_alone() -> void:
	var flow := TileFlow.new()
	flow.configure(56, 1)
	flow.add_child(Control.new())
	_mount(flow)
	assert_eq(flow.band().a, 0.0)
	var c := ThemeProvider.depth_band(1)
	flow.set_band(c)
	assert_eq(flow.band(), c)
	flow.size = Vector2(60.0, 0.0)
	flow.notification(Container.NOTIFICATION_SORT_CHILDREN)
	assert_eq(flow.custom_minimum_size.y, 60.0)
