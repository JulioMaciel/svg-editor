extends "res://tests/framework/test_case.gd"
## TextureGraph: node add/remove, wiring, topo sort (incl. cycle detection), JSON round-trip.


func test_add_node_seeds_params_from_defaults() -> void:
	var g := TextureGraph.new()
	var id := g.add_node(TextureNodeTypes.TYPE_CHECKER)
	var n := g.get_node(id)
	assert_eq(n.params[&"scale"], 8.0)
	assert_eq(n.params[&"color_a"], Color.BLACK)


func test_add_node_overrides_given_params() -> void:
	var g := TextureGraph.new()
	var id := g.add_node(TextureNodeTypes.TYPE_CHECKER, {&"scale": 16.0})
	assert_eq(g.get_node(id).params[&"scale"], 16.0)


func test_connect_and_disconnect_input() -> void:
	var g := TextureGraph.new()
	var uv := g.add_node(TextureNodeTypes.TYPE_UV)
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER)
	g.connect_input(checker, &"uv", uv)
	assert_eq(g.get_node(checker).inputs[&"uv"], uv)
	g.disconnect_input(checker, &"uv")
	assert_false(g.get_node(checker).inputs.has(&"uv"))


func test_remove_node_clears_dangling_connections() -> void:
	var g := TextureGraph.new()
	var uv := g.add_node(TextureNodeTypes.TYPE_UV)
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER)
	g.connect_input(checker, &"uv", uv)
	g.remove_node(uv)
	assert_false(g.get_node(checker).inputs.has(&"uv"))
	assert_null(g.get_node(uv))


func test_disconnect_output_clears_downstream_inputs_only() -> void:
	var g := TextureGraph.new()
	var uv := g.add_node(TextureNodeTypes.TYPE_UV)
	var checker_a := g.add_node(TextureNodeTypes.TYPE_CHECKER)
	var checker_b := g.add_node(TextureNodeTypes.TYPE_STRIPES)
	g.connect_input(checker_a, &"uv", uv)
	g.connect_input(checker_b, &"uv", uv)
	g.disconnect_output(uv)
	assert_false(g.get_node(checker_a).inputs.has(&"uv"))
	assert_false(g.get_node(checker_b).inputs.has(&"uv"))
	assert_not_null(g.get_node(uv))  # node itself survives, unlike remove_node


func test_topo_sort_orders_dependencies_first() -> void:
	var g := TextureGraph.new()
	var uv := g.add_node(TextureNodeTypes.TYPE_UV)
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER)
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT)
	g.connect_input(checker, &"uv", uv)
	g.connect_input(output, &"color", checker)
	var order := g.topo_sort_from(output)
	assert_eq(order, [uv, checker, output])


func test_topo_sort_detects_cycle() -> void:
	var g := TextureGraph.new()
	var a := g.add_node(TextureNodeTypes.TYPE_MIX)
	var b := g.add_node(TextureNodeTypes.TYPE_MIX)
	g.connect_input(a, &"a", b)
	g.connect_input(b, &"a", a)
	assert_empty(g.topo_sort_from(a))


func test_find_by_type() -> void:
	var g := TextureGraph.new()
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT)
	assert_eq(g.find_by_type(TextureNodeTypes.TYPE_OUTPUT), output)
	assert_eq(g.find_by_type(TextureNodeTypes.TYPE_UV), -1)


func test_json_round_trip_preserves_params_inputs_position() -> void:
	var g := TextureGraph.new()
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, Vector2(10, 20))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {&"scale": 12.0, &"color_a": Color.RED})
	g.connect_input(checker, &"uv", uv)
	var d := g.to_json()
	var g2 := TextureGraph.new()
	g2.from_json(d)
	var n := g2.get_node(checker)
	assert_eq(n.params[&"scale"], 12.0)
	assert_eq(n.params[&"color_a"], Color.RED)
	assert_eq(n.inputs[&"uv"], uv)
	assert_eq(g2.get_node(uv).position, Vector2(10, 20))
