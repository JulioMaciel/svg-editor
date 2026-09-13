extends "res://tests/framework/node_test_case.gd"
## ScaleWeightPopup: a single HSlider (10-100%, step 10) with no undo/commit distinction -- every
## tick both applies immediately and is the final value (see ToolBar's right-click-the-Scale-button
## feature, .claude/docs/SCALE.md). open_near() seeds/rounds the slider to the nearest 10% step and
## clamps into [10, 100]; value_changed re-emits as weight_changed(pct) as a plain integer percent
## (unlike PreviewAlphaPopup's 0-1 normalized alpha_changed -- this value feeds a Settings int key).


func test_open_near_seeds_slider_rounded_to_nearest_step() -> void:
	var p := ScaleWeightPopup.new()
	_mount(p)
	p.open_near(Rect2(0, 0, 10, 10), 44)  # rounds to the nearest 10% step (40)
	assert_eq(p._slider.value, 40.0)
	assert_eq(p._label.text, "40%")


func test_open_near_clamps_below_floor_to_min_step() -> void:
	var p := ScaleWeightPopup.new()
	_mount(p)
	p.open_near(Rect2(0, 0, 10, 10), 0)
	assert_eq(p._slider.value, 10.0)
	assert_eq(p._label.text, "10%")


func test_open_near_clamps_above_ceiling_to_max_step() -> void:
	var p := ScaleWeightPopup.new()
	_mount(p)
	p.open_near(Rect2(0, 0, 10, 10), 150)
	assert_eq(p._slider.value, 100.0)


func test_slider_value_changed_emits_weight_changed_as_int_percent() -> void:
	var p := ScaleWeightPopup.new()
	_mount(p)
	var got: Array[int] = []
	p.weight_changed.connect(func(pct: int) -> void: got.append(pct))
	p._slider.value = 40.0
	assert_eq(got, [40])
	assert_eq(p._label.text, "40%")


func test_slider_min_step_and_max_are_10_percent_stops() -> void:
	var p := ScaleWeightPopup.new()
	_mount(p)
	assert_eq(p._slider.min_value, 10.0)
	assert_eq(p._slider.max_value, 100.0)
	assert_eq(p._slider.step, 10.0)
