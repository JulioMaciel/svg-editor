extends "res://tests/framework/shell_test_case.gd"
## ComponentsController (.claude/docs/COMPONENTS.md): the Layers panel's Component / Instance menu items -- one undo step
## each, and Make / Remove Component pushes none when the op refuses.


func _master_layer(shell: Node) -> int:
	var layer_id: int = shell._doc.layers.add("eye")
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	return layer_id


func test_make_component_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id := _master_layer(shell)
	var before: int = shell._history.version()
	shell._components.on_master(layer_id, true)
	assert_true(ComponentOps.is_component(shell._doc, layer_id))
	assert_eq(shell._history.version(), before + 1)
	shell._undo()
	assert_false(ComponentOps.is_component(shell._doc, layer_id))


func test_remove_component_refused_while_instances_exist_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id := _master_layer(shell)
	shell._components.on_master(layer_id, true)
	shell._components.on_add_instance(layer_id)
	var before: int = shell._history.version()
	shell._components.on_master(layer_id, false)
	assert_true(ComponentOps.is_component(shell._doc, layer_id))
	assert_eq(shell._history.version(), before)


func test_add_instance_makes_the_new_instance_the_active_layer() -> void:
	var shell := await _mount_shell()
	var layer_id := _master_layer(shell)
	shell._components.on_master(layer_id, true)
	shell._components.on_add_instance(layer_id)
	var instances := ComponentOps.find_instances(shell._doc, layer_id)
	assert_eq(instances.size(), 1)
	assert_eq(shell._active_layer, instances[0])


func test_swap_and_detach_an_instance() -> void:
	var shell := await _mount_shell()
	var layer_id := _master_layer(shell)
	shell._components.on_master(layer_id, true)
	shell._components.on_add_instance(layer_id)
	var inst: int = ComponentOps.find_instances(shell._doc, layer_id)[0]
	shell._components.on_swap(inst)
	assert_true(shell._doc.layers.get_layer(inst).instance_flip_h)
	shell._components.on_detach(inst)
	assert_false(ComponentOps.is_instance(shell._doc, inst))


func test_swap_ignores_a_layer_that_is_not_an_instance() -> void:
	var shell := await _mount_shell()
	var layer_id := _master_layer(shell)
	var before: int = shell._history.version()
	shell._components.on_swap(layer_id)
	assert_eq(shell._history.version(), before)
