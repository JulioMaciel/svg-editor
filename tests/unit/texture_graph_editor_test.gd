extends "res://tests/framework/node_test_case.gd"
## TextureGraphEditor: load_recipe seeds fields and edits the *live* recipe object in place (no
## clone) — every mutation (node add/connect/disconnect/delete, name/tiling/marker change) emits
## `changed`. A colliding marker color reverts the picker, warns, and leaves the recipe untouched.
## The baker passed to `load_recipe()` is always null here — live preview touches real shader
## compilation, which isn't exercised headlessly (see TextureBaker's own test for why).


func _blank_recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color8(128, 128, 128, 255), 32.0)


func test_load_recipe_seeds_name_marker_tiling_fields() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	ed.load_recipe(_blank_recipe(1), TextureLibrary.new(), null)
	assert_eq(ed._name_edit.text, "Test")
	assert_eq(ed._marker_btn.color, Color8(128, 128, 128, 255))
	assert_eq(ed._tiling_spin.value, 32.0)
	assert_true(ed._content.visible)


func test_add_node_button_adds_to_recipe_and_emits_changed() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	var got: Array = []
	ed.changed.connect(func(id: int) -> void: got.append(id))
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	assert_eq(recipe.graph.nodes.size(), 1)
	assert_eq(ed._node_uis.size(), 1)
	assert_eq(got, [1])


func test_add_node_spawns_clear_of_graph_toolbar() -> void:
	# New nodes must land below GraphEdit's built-in top-left zoom toolbar, not under it.
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	var uv_id := recipe.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	assert_gt(recipe.graph.get_node(uv_id).position.y, 50.0)


func test_connection_request_wires_named_input() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	ed._on_add_node(TextureNodeTypes.TYPE_CHECKER)
	var graph := recipe.graph
	var uv_id := graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var checker_id := graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	ed._on_connection_request("n%d" % uv_id, 0, "n%d" % checker_id, 0)  # input port 0 = checker's "uv"
	assert_eq(graph.get_node(checker_id).inputs[&"uv"], uv_id)


func test_disconnection_request_unwires_input() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	ed._on_add_node(TextureNodeTypes.TYPE_CHECKER)
	var graph := recipe.graph
	var uv_id := graph.find_by_type(TextureNodeTypes.TYPE_UV)
	var checker_id := graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	ed._on_connection_request("n%d" % uv_id, 0, "n%d" % checker_id, 0)
	ed._on_disconnection_request("n%d" % uv_id, 0, "n%d" % checker_id, 0)
	assert_false(graph.get_node(checker_id).inputs.has(&"uv"))


func test_load_rebuilds_connections_at_correct_input_ports() -> void:
	# Regression: GraphEdit connections use per-side *port* indices, not slot/row indices. Inputs sit
	# on rows below the output row, but input port i is still index i (the output occupies its own
	# slot without shifting input ports). A multi-input node (multiply: a=0, b=1) plus a single-input
	# target (output: color=0) pins down both the off-by-one and the wrong-slot symptoms.
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	var g := recipe.graph
	var ca := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT)
	var cb := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT)
	var mul := g.add_node(TextureNodeTypes.TYPE_MULTIPLY)
	var out := g.add_node(TextureNodeTypes.TYPE_OUTPUT)
	g.connect_input(mul, &"a", ca)
	g.connect_input(mul, &"b", cb)
	g.connect_input(out, &"color", mul)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	var by_target: Dictionary = {}
	for c in ed._graph_edit.get_connection_list():
		var tn := String(c["to_node"])
		if not by_target.has(tn):
			by_target[tn] = {}
		by_target[tn][int(c["to_port"])] = String(c["from_node"])
	assert_eq(by_target.get("n%d" % mul, {}).get(0, ""), "n%d" % ca, "multiply 'a' on input port 0")
	assert_eq(by_target.get("n%d" % mul, {}).get(1, ""), "n%d" % cb, "multiply 'b' on input port 1")
	assert_eq(by_target.get("n%d" % out, {}).get(0, ""), "n%d" % mul, "output 'color' on input port 0")


func test_switching_recipes_rewires_connections() -> void:
	# Regression: graph node ids restart per recipe, so the new recipe's "n1".. collide with the old
	# recipe's "n1".. unless the old node UIs are removed synchronously. A deferred free left the old
	# nodes in the tree during the rebuild, renaming the new ones so connections wired to the dying
	# old node and vanished — every recipe switch after the first was silently unwired.
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var lib := TextureLibrary.new()
	var a_id := lib.add("A", Color8(10, 20, 30, 255))
	var b_id := lib.add("B", Color8(200, 40, 60, 255))
	# A: uv -> checker -> output (2 connections); B: color -> output (1 connection)
	var ga := lib.get_recipe(a_id).graph
	var a_uv := ga.add_node(TextureNodeTypes.TYPE_UV)
	var a_ck := ga.add_node(TextureNodeTypes.TYPE_CHECKER)
	var a_out := ga.add_node(TextureNodeTypes.TYPE_OUTPUT)
	ga.connect_input(a_ck, &"uv", a_uv)
	ga.connect_input(a_out, &"color", a_ck)
	var gb := lib.get_recipe(b_id).graph
	var b_col := gb.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT)
	var b_out := gb.add_node(TextureNodeTypes.TYPE_OUTPUT)
	gb.connect_input(b_out, &"color", b_col)
	ed.load_recipe(lib.get_recipe(a_id), lib, null)
	assert_eq(ed._graph_edit.get_connection_list().size(), 2, "A wired on first load")
	ed.load_recipe(lib.get_recipe(b_id), lib, null)  # switch with A's nodes still present
	assert_eq(ed._graph_edit.get_connection_list().size(), 1, "B wired after switching from A")
	ed.load_recipe(lib.get_recipe(a_id), lib, null)  # switch back
	assert_eq(ed._graph_edit.get_connection_list().size(), 2, "A re-wired after switching back")


func test_delete_nodes_request_removes_from_graph() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	var uv_id := recipe.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	ed._on_delete_nodes_request(["n%d" % uv_id])
	assert_eq(recipe.graph.nodes.size(), 0)
	assert_eq(ed._node_uis.size(), 0)


func test_name_change_updates_recipe_and_emits_changed() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	var got: Array = []
	ed.changed.connect(func(id: int) -> void: got.append(id))
	ed._on_name_changed("Lava")
	assert_eq(recipe.name, "Lava")
	assert_eq(got, [1])


func test_tiling_change_updates_recipe() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_tiling_changed(48.0)
	assert_eq(recipe.tiling, 48.0)


func test_marker_change_updates_recipe_when_available() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_marker_color_changed(Color.RED)
	assert_eq(recipe.marker_color, Color.RED)
	assert_eq(ed._warning.text, "")


func test_marker_change_blocked_when_colliding_reverts_and_warns() -> void:
	# The recipe being edited must actually be a library member (as it always is in production —
	# TextureGraphEditor edits the live entry) so `is_marker_available`'s ignore-self check excludes
	# only itself, not the colliding "Existing" entry.
	var lib := TextureLibrary.new()
	lib.add("Existing", Color.RED)
	var recipe_id := lib.add("Test", Color8(128, 128, 128, 255))
	var recipe := lib.get_recipe(recipe_id)
	var ed := TextureGraphEditor.new()
	_mount(ed)
	ed.load_recipe(recipe, lib, null)
	var got: Array = []
	ed.changed.connect(func(id: int) -> void: got.append(id))
	ed._on_marker_color_changed(Color.RED)
	assert_eq(recipe.marker_color, Color8(128, 128, 128, 255))
	assert_eq(ed._marker_btn.color, Color8(128, 128, 128, 255))
	assert_ne(ed._warning.text, "")
	assert_empty(got)


func test_end_node_move_writes_position_back_and_emits_layout_changed() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	var recipe := _blank_recipe(1)
	ed.load_recipe(recipe, TextureLibrary.new(), null)
	ed._on_add_node(TextureNodeTypes.TYPE_UV)
	var uv_id := recipe.graph.find_by_type(TextureNodeTypes.TYPE_UV)
	ed._node_uis[uv_id].position_offset = Vector2(300, 400)
	var got: Array = []
	ed.layout_changed.connect(func(id: int) -> void: got.append(id))
	ed._on_end_node_move()
	assert_eq(recipe.graph.get_node(uv_id).position, Vector2(300, 400))
	assert_eq(got, [1])


func test_clear_returns_to_empty_state() -> void:
	var ed := TextureGraphEditor.new()
	_mount(ed)
	ed.load_recipe(_blank_recipe(1), TextureLibrary.new(), null)
	ed.clear()
	assert_false(ed._content.visible)
	assert_true(ed._empty_label.visible)
