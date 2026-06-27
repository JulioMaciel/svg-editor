extends "res://tests/framework/test_case.gd"
## TextureRecipe: plain fields + JSON round-trip (including its nested graph).


func test_json_round_trip() -> void:
	var r := TextureRecipe.new(3, "Grass", Color(0.2, 0.6, 0.2, 1.0), 24.0)
	r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	var d := r.to_json()
	var r2 := TextureRecipe.from_json(d)
	assert_eq(r2.id, 3)
	assert_eq(r2.name, "Grass")
	assert_eq(r2.marker_color, Color(0.2, 0.6, 0.2, 1.0))
	assert_eq(r2.tiling, 24.0)
	assert_eq(r2.graph.nodes.size(), 1)


func test_from_json_defaults_on_missing_fields() -> void:
	var r := TextureRecipe.from_json({})
	assert_eq(r.id, 0)
	assert_eq(r.name, "")
	assert_eq(r.tiling, 32.0)
