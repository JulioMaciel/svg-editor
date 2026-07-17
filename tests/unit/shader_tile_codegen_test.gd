extends "res://tests/framework/test_case.gd"
## MosaicShaderCodegen: shared shader structure — uniforms, shape math, neighbor loop, recipe
## dispatch. Mirrors shader_codegen_test.gd's "assert_contains on generated GLSL" approach.


func test_empty_library_still_valid_shell() -> void:
	var lib := TextureLibrary.new()
	var code := MosaicShaderCodegen.mosaic_shader(lib)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "uniform sampler2D shape_tex;")
	assert_contains(code, "uniform sampler2D color_tex;")
	assert_contains(code, "void fragment() {")
	assert_contains(code, "COLOR = vec4(resolved.rgb, resolved.a * alpha);")


func test_shape_math_functions_present() -> void:
	var code := MosaicShaderCodegen.mosaic_shader(TextureLibrary.new())
	assert_contains(code, "float sdf_rect(vec2 local, vec2 half_extents) {")
	assert_contains(code, "float sdf_circle(vec2 local, float radius) {")
	assert_contains(code, "vec2 rotate(vec2 v, float turns) {")
	assert_contains(code, "float shape_sdf(float shape_id, vec2 size, float rotation, vec2 local) {")
	assert_contains(code, "float smooth_union(float a, float b, float k) {")


func test_neighbor_loop_wraps_cell_indices() -> void:
	var code := MosaicShaderCodegen.mosaic_shader(TextureLibrary.new())
	assert_contains(code, "for (int dy = -1; dy <= 1; dy++) {")
	assert_contains(code, "for (int dx = -1; dx <= 1; dx++) {")
	assert_contains(code, "((base_cell + offset) % dims + dims) % dims")
	assert_contains(code, "texelFetch(shape_tex, nc, 0)")
	assert_contains(code, "texelFetch(color_tex, nc, 0)")


func test_max_radius_cells_inlined_from_mosaic_cell() -> void:
	var code := MosaicShaderCodegen.mosaic_shader(TextureLibrary.new())
	assert_contains(code, "const float MAX_RADIUS_CELLS = %s;" % String.num(MosaicCell.MAX_RADIUS_CELLS, 6))


func test_library_recipe_gets_function_and_dispatch_branch() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	var uv := lib.get_recipe(id).graph.add_node(TextureNodeTypes.TYPE_UV)
	var output := lib.get_recipe(id).graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	lib.get_recipe(id).graph.connect_input(output, &"color", uv)
	var code := MosaicShaderCodegen.mosaic_shader(lib)
	assert_contains(code, "vec4 recipe_%d(vec2 uv) {" % id)
	assert_contains(code, "if (recipe_idx == %d) { resolved = recipe_%d(" % [id, id])


func test_color_mode_flag_threshold_present() -> void:
	var code := MosaicShaderCodegen.mosaic_shader(TextureLibrary.new())
	assert_contains(code, "if (best_color_texel.a < 0.5) {")
	assert_contains(code, "int recipe_idx = int(round(best_color_texel.r * 255.0));")
