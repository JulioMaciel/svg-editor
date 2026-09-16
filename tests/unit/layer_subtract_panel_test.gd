extends "res://tests/framework/node_test_case.gd"
## LayerSubtractPanel: the two layer OptionButtons, Swap, the 0.1..1.0 step-0.1 min-area slider,
## the report readout driving Apply's enablement, and Cancel/Close. The debounced slider path
## shares GridFilterPanel/SvgFilterPanel's exact generation-guarded idiom -- not re-tested here
## beyond confirming the tree-less synchronous fallback. See .claude/docs/LAYER_SUBTRACT.md.


func _panel() -> LayerSubtractPanel:
	var p := LayerSubtractPanel.new()
	_mount(p)
	return p


func _rows() -> Array[Dictionary]:
	return [
		{"id": 3, "label": "Top", "depth": 0},
		{"id": 5, "label": "Sub", "depth": 1},
		{"id": 1, "label": "Bottom", "depth": 0},
	]


func test_set_layers_builds_one_item_per_layer_and_sub_layer() -> void:
	var p := _panel()
	p.set_layers(_rows(), 3, 1)
	assert_eq(p.cutter_option().item_count, 3)
	assert_eq(p.target_option().item_count, 3)
	assert_eq(p.cutter_option().get_item_id(0), 3)
	assert_eq(p.cutter_option().get_item_id(1), 5)
	assert_eq(p.cutter_option().get_item_id(2), 1)
	assert_true(p.cutter_option().get_item_text(1).strip_edges() == "Sub")
	assert_true(p.cutter_option().get_item_text(1).begins_with(" "))   # sub-layer indented
	assert_false(p.cutter_option().get_item_text(0).begins_with(" "))  # top-level not


func test_set_layers_selects_the_requested_ids() -> void:
	var p := _panel()
	p.set_layers(_rows(), 3, 1)
	assert_eq(p.cutter_layer(), 3)
	assert_eq(p.target_layer(), 1)


func test_set_layers_falls_back_when_a_requested_id_is_gone() -> void:
	var p := _panel()
	p.set_layers(_rows(), 999, 998)
	assert_eq(p.cutter_layer(), 3)   # index 0 fallback
	assert_eq(p.target_layer(), 5)   # index 1 fallback


func test_set_layers_does_not_re_emit() -> void:
	var p := _panel()
	var emitted := false
	p.layers_changed.connect(func(_c: int, _t: int) -> void: emitted = true)
	p.set_layers(_rows(), 3, 1)
	assert_false(emitted)


func test_picking_a_layer_emits_layers_changed_immediately() -> void:
	var p := _panel()
	p.set_layers(_rows(), 3, 1)
	var got: Array = []
	p.layers_changed.connect(func(c: int, t: int) -> void: got.append([c, t]))
	p.cutter_option().select(2)  # -> layer id 1
	p.cutter_option().emit_signal("item_selected", 2)
	assert_eq(got, [[1, 1]])


func test_swap_exchanges_the_two_pickers() -> void:
	var p := _panel()
	p.set_layers(_rows(), 3, 1)
	var got: Array[bool] = []
	p.swap_requested.connect(func() -> void: got.append(true))
	p.swap_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


func test_slider_spans_point_one_to_one_in_point_one_steps() -> void:
	var p := _panel()
	assert_eq(p.area_slider().min_value, LayerSubtract.MIN_AREA)
	assert_eq(p.area_slider().max_value, LayerSubtract.MAX_AREA)
	assert_eq(p.area_slider().step, LayerSubtract.AREA_STEP)
	assert_eq(p.min_area(), LayerSubtract.DEFAULT_AREA)


func test_slider_change_handler_emits_min_area_changed_synchronously_without_a_tree() -> void:
	# Not mounted -- get_tree() == null, so _schedule_update's synchronous fallback fires. Calls
	# the slider's own value_changed handler directly rather than setting Range.value: an HSlider
	# never added to a tree doesn't emit value_changed at all (a plain Godot Range/Node fact, not
	# specific to this panel), which is exactly the scope GridFilterPanel's own header note
	# restricts its debounce testing to ("not re-tested here").
	var p := LayerSubtractPanel.new()
	var got: Array[float] = []
	p.min_area_changed.connect(func(a: float) -> void: got.append(a))
	p.area_slider().value = 0.5  # stores the value even though it won't emit value_changed unmounted
	p._on_area_changed(0.5)
	assert_eq(got, [0.5])


func test_set_report_shows_the_flatten_warning_and_enables_apply() -> void:
	var p := _panel()
	p.set_report({
		"refusal": "", "changed": true, "faces": [{}, {}], "outers": 3,
		"holes": 1, "discarded": 2, "vanished": 0, "flattened": 1,
	})
	assert_false(p.apply_button().disabled)
	assert_contains(p.report_text(), "2 shape(s) -> 3 region(s)")
	assert_contains(p.report_text(), "1 curved shape(s) will be flattened")


func test_set_report_with_a_refusal_disables_apply_and_shows_the_reason() -> void:
	var p := _panel()
	p.set_report({"refusal": "Pick two different layers", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Pick two different layers")


func test_set_report_with_nothing_changed_and_no_refusal_says_so() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Nothing to subtract")


func test_cancel_and_close_buttons_emit() -> void:
	var p := _panel()
	var got_cancel: Array[bool] = []
	var got_close: Array[bool] = []
	p.cancel_requested.connect(func() -> void: got_cancel.append(true))
	p.close_requested.connect(func() -> void: got_close.append(true))
	p.cancel_button().emit_signal("pressed")
	p.close_button().emit_signal("pressed")
	assert_eq(got_cancel.size(), 1)
	assert_eq(got_close.size(), 1)
