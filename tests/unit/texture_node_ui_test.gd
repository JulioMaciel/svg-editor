extends "res://tests/framework/node_test_case.gd"
## TextureNodeUI: row layout is [output, input.., param..]; the output row's right port and each
## input row's left port are enabled (param rows carry no port); editing a param widget emits
## param_changed with the node id, param name, and new value.


func test_row_count_and_slots_for_checker() -> void:
	var graph := TextureGraph.new()
	var id := graph.add_node(TextureNodeTypes.TYPE_CHECKER)
	var ui := TextureNodeUI.new(graph.get_node(id))
	_mount(ui)
	# 1 output row + 1 input ("uv") + 3 params (scale, color_a, color_b) = 5
	assert_eq(ui.get_child_count(), 5)
	assert_true(ui.is_slot_enabled_right(0))
	assert_false(ui.is_slot_enabled_left(0))
	assert_true(ui.is_slot_enabled_left(1))
	assert_false(ui.is_slot_enabled_right(1))
	assert_false(ui.is_slot_enabled_left(2))   # param rows carry no port
	assert_false(ui.is_slot_enabled_right(2))


func test_node_with_no_inputs_or_params_has_just_the_output_row() -> void:
	var graph := TextureGraph.new()
	var id := graph.add_node(TextureNodeTypes.TYPE_UV)
	var ui := TextureNodeUI.new(graph.get_node(id))
	_mount(ui)
	assert_eq(ui.get_child_count(), 1)
	assert_true(ui.is_slot_enabled_right(0))


func test_param_widget_change_emits_param_changed() -> void:
	var graph := TextureGraph.new()
	var id := graph.add_node(TextureNodeTypes.TYPE_CHECKER)
	var ui := TextureNodeUI.new(graph.get_node(id))
	_mount(ui)
	var got: Array = []
	ui.param_changed.connect(func(nid: int, pname: StringName, v: Variant) -> void: got.append([nid, pname, v]))
	var scale_row: HBoxContainer = ui.get_child(2)  # row 0 = output, row 1 = "uv" input, row 2 = scale param
	var spin: SpinBox = scale_row.get_child(1)
	spin.value = 12.0
	assert_eq(got, [[id, &"scale", 12.0]])
