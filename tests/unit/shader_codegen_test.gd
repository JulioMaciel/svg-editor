extends "res://tests/framework/test_case.gd"
## ShaderCodegen: recipe function structure, missing-Output/cycle fallback, full library shader.


func _checker_recipe(id: int, marker: Color) -> TextureRecipe:
	var r := TextureRecipe.new(id, "Test", marker, 16.0)
	var uv := r.graph.add_node(TextureNodeTypes.TYPE_UV)
	var checker := r.graph.add_node(TextureNodeTypes.TYPE_CHECKER)
	var output := r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	r.graph.connect_input(checker, &"uv", uv)
	r.graph.connect_input(output, &"color", checker)
	return r


func test_recipe_function_has_signature_and_return() -> void:
	var r := _checker_recipe(5, Color.GREEN)
	var code := ShaderCodegen.recipe_function(r)
	assert_contains(code, "vec4 recipe_5(vec2 uv) {")
	assert_contains(code, "uv;")
	assert_contains(code, "return n")
	assert_contains(code, "}")


func test_recipe_function_missing_output_is_magenta_fallback() -> void:
	var r := TextureRecipe.new(1, "Broken", Color.WHITE)
	r.graph.add_node(TextureNodeTypes.TYPE_UV)
	var code := ShaderCodegen.recipe_function(r)
	assert_contains(code, "vec4(1.0, 0.0, 1.0, 1.0)")


func test_recipe_function_cycle_is_magenta_fallback() -> void:
	var r := TextureRecipe.new(1, "Cyclic", Color.WHITE)
	var output := r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	var mix := r.graph.add_node(TextureNodeTypes.TYPE_MIX)
	r.graph.connect_input(output, &"color", mix)
	r.graph.connect_input(mix, &"a", output)
	var code := ShaderCodegen.recipe_function(r)
	assert_contains(code, "vec4(1.0, 0.0, 1.0, 1.0)")


func test_library_shader_contains_fragment_and_marker_match() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	lib.get_recipe(id).graph.from_json(_checker_recipe(id, Color(0.2, 0.6, 0.2, 1.0)).graph.to_json())
	var code := ShaderCodegen.library_shader(lib)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "void fragment() {")
	assert_contains(code, "recipe_%d(" % id)
	assert_contains(code, "TEXTURE_PIXEL_SIZE")
	assert_contains(code, "uniform float pattern_scale = 1.0;")
	assert_contains(code, "pixel_uv * pattern_scale")
	assert_contains(code, "COLOR = result;")


func test_library_shader_empty_library_still_valid_shell() -> void:
	var lib := TextureLibrary.new()
	var code := ShaderCodegen.library_shader(lib)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "void fragment() {")
	assert_contains(code, "COLOR = result;")


func test_preview_shader_renders_recipe_directly_over_uv() -> void:
	var r := _checker_recipe(7, Color.GREEN)
	var code := ShaderCodegen.preview_shader(r)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "vec4 recipe_7(vec2 uv) {")
	assert_contains(code, "COLOR = recipe_7(UV);")
	assert_contains(code, "uniform vec4 paint_color = vec4(1.0, 1.0, 1.0, 1.0);")


func test_library_shader_declares_paint_color_uniform() -> void:
	var lib := TextureLibrary.new()
	var code := ShaderCodegen.library_shader(lib)
	assert_contains(code, "uniform vec4 paint_color = vec4(1.0, 1.0, 1.0, 1.0);")


func test_node_preview_shader_declares_paint_color_uniform() -> void:
	var r := _checker_recipe(3, Color.GREEN)
	var checker_id := r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	var code := ShaderCodegen.node_preview_shader(r, checker_id)
	assert_contains(code, "uniform vec4 paint_color = vec4(1.0, 1.0, 1.0, 1.0);")


func test_recipe_using_paint_color_node_compiles_reference() -> void:
	var r := TextureRecipe.new(11, "Hand-painted", Color.WHITE)
	var paint := r.graph.add_node(TextureNodeTypes.TYPE_PAINT_COLOR)
	var output := r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	r.graph.connect_input(output, &"color", paint)
	var code := ShaderCodegen.preview_shader(r)
	assert_contains(code, "vec4 n%d = paint_color;" % paint)
	assert_contains(code, "return n%d;" % output)


func test_node_preview_shader_on_intermediate_vec4_node() -> void:
	var r := _checker_recipe(3, Color.GREEN)
	var checker_id := r.graph.find_by_type(TextureNodeTypes.TYPE_CHECKER)
	var code := ShaderCodegen.node_preview_shader(r, checker_id)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "vec4 preview_%d(vec2 uv) {" % checker_id)
	assert_contains(code, "COLOR = preview_%d(UV);" % checker_id)
	assert_contains(code, "return n%d;" % checker_id)  # checker's own VEC4 output, no cast needed


func test_node_preview_shader_on_intermediate_float_node_casts_to_vec4() -> void:
	var r := TextureRecipe.new(9, "Test", Color.WHITE)
	var uv := r.graph.add_node(TextureNodeTypes.TYPE_UV)
	var noise := r.graph.add_node(TextureNodeTypes.TYPE_VALUE_NOISE)
	r.graph.connect_input(noise, &"uv", uv)
	var code := ShaderCodegen.node_preview_shader(r, noise)
	assert_contains(code, "return vec4(vec3(n%d), 1.0);" % noise)


## Every node type emits through the real graph path (unconnected inputs read their zero literal) and
## casts to vec4 -- none may fall back to magenta once it sits in a recipe.
func test_every_node_type_codegens_through_the_graph() -> void:
	for type_id in TextureNodeTypes.ids():
		if type_id == TextureNodeTypes.TYPE_OUTPUT:
			continue
		var r := TextureRecipe.new(1, "One", Color.WHITE)
		var id := r.graph.add_node(type_id)
		var code := ShaderCodegen.node_preview_shader(r, id)
		assert_false(code.contains("vec4(1.0, 0.0, 1.0, 1.0)"), "%s fell back to magenta" % type_id)
		assert_contains(code, "return ")


func test_node_preview_shader_missing_node_is_magenta_fallback() -> void:
	var r := TextureRecipe.new(1, "Test", Color.WHITE)
	var code := ShaderCodegen.node_preview_shader(r, 999)
	assert_contains(code, "vec4(1.0, 0.0, 1.0, 1.0)")


func test_node_preview_shader_cycle_is_magenta_fallback() -> void:
	var r := TextureRecipe.new(1, "Cyclic", Color.WHITE)
	var mix := r.graph.add_node(TextureNodeTypes.TYPE_MIX)
	var add := r.graph.add_node(TextureNodeTypes.TYPE_ADD)
	r.graph.connect_input(mix, &"a", add)
	r.graph.connect_input(add, &"a", mix)
	var code := ShaderCodegen.node_preview_shader(r, mix)
	assert_contains(code, "vec4(1.0, 0.0, 1.0, 1.0)")
