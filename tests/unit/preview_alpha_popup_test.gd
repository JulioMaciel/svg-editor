extends "res://tests/framework/node_test_case.gd"
## PreviewAlphaPopup: a single HSlider (20-100%, step 20) with no undo/commit distinction -- every
## tick both applies immediately and is the final value (see LayersPanel's right-click-the-eye
## feature). edit() seeds/rounds the slider to the nearest 20% step and clamps into [20, 100];
## value_changed re-emits as alpha_changed(v / 100.0).


func test_edit_seeds_slider_rounded_to_nearest_step() -> void:
	var p := PreviewAlphaPopup.new()
	_mount(p)
	p.edit(0.55)  # 55% -> rounds to the nearest 20% step (60%)
	assert_eq(p._slider.value, 60.0)
	assert_eq(p._label.text, "60%")


func test_edit_clamps_below_floor_to_min_step() -> void:
	var p := PreviewAlphaPopup.new()
	_mount(p)
	p.edit(0.0)
	assert_eq(p._slider.value, 20.0)
	assert_eq(p._label.text, "20%")


func test_edit_clamps_above_ceiling_to_max_step() -> void:
	var p := PreviewAlphaPopup.new()
	_mount(p)
	p.edit(1.5)
	assert_eq(p._slider.value, 100.0)


func test_slider_value_changed_emits_alpha_changed_normalized() -> void:
	var p := PreviewAlphaPopup.new()
	_mount(p)
	var got: Array[float] = []
	p.alpha_changed.connect(func(v: float) -> void: got.append(v))
	p._slider.value = 40.0
	assert_eq(got, [0.4])
	assert_eq(p._label.text, "40%")


func test_slider_min_step_and_max_are_20_percent_stops() -> void:
	var p := PreviewAlphaPopup.new()
	_mount(p)
	assert_eq(p._slider.min_value, 20.0)
	assert_eq(p._slider.max_value, 100.0)
	assert_eq(p._slider.step, 20.0)
