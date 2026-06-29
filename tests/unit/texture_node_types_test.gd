extends "res://tests/framework/test_case.gd"
## TextureNodeTypes: registry lookup, defaults, GLSL generators produce a statement per type.


func test_get_def_known_type() -> void:
	var def := TextureNodeTypes.get_def(TextureNodeTypes.TYPE_CHECKER)
	assert_not_null(def)
	assert_eq(def.id, TextureNodeTypes.TYPE_CHECKER)
	assert_eq(def.inputs.size(), 1)
	assert_eq(def.params.size(), 3)


func test_get_def_unknown_type_returns_null() -> void:
	assert_null(TextureNodeTypes.get_def(&"nonexistent"))


func test_ids_includes_output_and_uv() -> void:
	var ids := TextureNodeTypes.ids()
	assert_has(ids, TextureNodeTypes.TYPE_OUTPUT)
	assert_has(ids, TextureNodeTypes.TYPE_UV)


func test_uv_glsl_assigns_uv_param() -> void:
	var def := TextureNodeTypes.get_def(TextureNodeTypes.TYPE_UV)
	var code: String = def.glsl.call({}, {}, "n1")
	assert_eq(code, "vec2 n1 = uv;")


func test_color_constant_glsl_emits_vec4_literal() -> void:
	var def := TextureNodeTypes.get_def(TextureNodeTypes.TYPE_COLOR_CONSTANT)
	var code: String = def.glsl.call({}, {&"color": Color(1.0, 0.0, 0.0, 1.0)}, "n2")
	assert_eq(code, "vec4 n2 = vec4(1.0, 0.0, 0.0, 1.0);")


func test_every_node_type_glsl_runs_without_error() -> void:
	for type_id in TextureNodeTypes.ids():
		var def := TextureNodeTypes.get_def(type_id)
		var ins: Dictionary = {}
		for port_def in def.inputs:
			ins[port_def.name] = "zero"
		var params: Dictionary = {}
		for pd in def.params:
			params[pd.name] = pd.default
		var code: String = def.glsl.call(ins, params, "out_var")
		assert_not_empty(code, "node type %s produced no GLSL" % type_id)


func test_perlin_glsl_is_tiling_safe_and_assigns_output() -> void:
	var def := TextureNodeTypes.get_def(TextureNodeTypes.TYPE_PERLIN)
	var code: String = def.glsl.call({&"uv": "uv"}, {&"scale": 8.0, &"seed": 0.0}, "n1")
	assert_contains(code, "mod(")
	assert_contains(code, "float n1 =")


func test_voronoi_glsl_is_tiling_safe_and_assigns_output() -> void:
	var def := TextureNodeTypes.get_def(TextureNodeTypes.TYPE_VORONOI)
	var code: String = def.glsl.call({&"uv": "uv"}, {&"scale": 8.0, &"seed": 0.0}, "n1")
	assert_contains(code, "mod(")
	assert_contains(code, "float n1 =")
