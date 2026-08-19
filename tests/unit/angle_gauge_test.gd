extends "res://tests/framework/node_test_case.gd"
## AngleGauge: default range/value, set_value seeds silently (snapped + clamped), and
## set_from_local_point (the click/drag test seam -- real InputEvent dispatch calls the same
## private path via _gui_input, see its own doc comment) converts a local point into a snapped
## value and emits value_changed on an actual change only. Draw/hit-test geometry is keyed off
## custom_minimum_size (see AngleGauge._gauge_size's own doc comment), not the live container-
## assigned `size` -- so tests compute their expected center from custom_minimum_size too, and
## never need to fight container/anchor layout timing to set up a real `size`.


func _gauge() -> AngleGauge:
	var g := AngleGauge.new()
	_mount(g)
	return g


func _center(g: AngleGauge) -> Vector2:
	return Vector2(g.custom_minimum_size.x * 0.5, g.custom_minimum_size.y - 4.0)


func test_defaults() -> void:
	var g := _gauge()
	assert_eq(g.min_value, 0)
	assert_eq(g.max_value, 360)
	assert_eq(g.step, 15)
	assert_eq(g.value, 45)


func test_set_value_seeds_without_emitting() -> void:
	var g := _gauge()
	var got: Array[int] = []
	g.value_changed.connect(func(v: int) -> void: got.append(v))
	g.set_value(90)
	assert_empty(got)
	assert_eq(g.value, 90)


func test_set_value_snaps_to_nearest_step() -> void:
	var g := _gauge()
	g.set_value(52)  # 52/15 = 3.46 -> rounds to 3 -> 45
	assert_eq(g.value, 45)
	g.set_value(53)  # 53/15 = 3.53 -> rounds to 4 -> 60
	assert_eq(g.value, 60)


func test_set_value_clamps_to_range() -> void:
	var g := _gauge()
	g.set_value(-30)
	assert_eq(g.value, 0)
	g.set_value(999)
	assert_eq(g.value, 360)


## A point straight right of center (same y, positive x) is the gauge's right end -- max_value.
func test_click_right_of_center_sets_max() -> void:
	var g := _gauge()
	var got: Array[int] = []
	g.value_changed.connect(func(v: int) -> void: got.append(v))
	var center := _center(g)
	g.set_from_local_point(center + Vector2(60, 0))
	assert_eq(g.value, 360)
	assert_eq(got, [360])


## A point straight left of center is the gauge's left end -- min_value.
func test_click_left_of_center_sets_min() -> void:
	var g := _gauge()
	var center := _center(g)
	g.set_from_local_point(center + Vector2(-60, 0))
	assert_eq(g.value, 0)


## A point straight above center is the dial's apex -- the midpoint of the range.
func test_click_above_center_sets_midpoint() -> void:
	var g := _gauge()
	var center := _center(g)
	g.set_from_local_point(center + Vector2(0, -60))
	assert_eq(g.value, 180)


## Below center is outside the dial's valid sweep -- clamps to whichever end is nearer, split by
## the bottom-most point (straight down): down-and-right clamps to the right/max end.
func test_click_below_and_right_of_center_clamps_to_max() -> void:
	var g := _gauge()
	var center := _center(g)
	g.set_from_local_point(center + Vector2(10, 100))
	assert_eq(g.value, 360)


## ...down-and-left clamps to the left/min end.
func test_click_below_and_left_of_center_clamps_to_min() -> void:
	var g := _gauge()
	var center := _center(g)
	g.set_from_local_point(center + Vector2(-10, 100))
	assert_eq(g.value, 0)


## Clicking a point that resolves to the value already held is a true no-op -- no redundant
## value_changed emission.
func test_click_same_value_does_not_reemit() -> void:
	var g := _gauge()
	g.set_value(45)
	var got: Array[int] = []
	g.value_changed.connect(func(v: int) -> void: got.append(v))
	var center := _center(g)
	# 45/360 of the way around from the left end (t=0.125) lands back on 45.
	var theta := PI * 0.125 - PI
	g.set_from_local_point(center + Vector2(cos(theta), sin(theta)) * 60.0)
	assert_empty(got)
