extends "res://tests/framework/test_case.gd"
## ShaderTileCodegen: shared shader structure — uniforms, shape math, neighbor loop, recipe
## dispatch. Mirrors shader_codegen_test.gd's "assert_contains on generated GLSL" approach.


func test_empty_library_still_valid_shell() -> void:
	var lib := TextureLibrary.new()
	var code := ShaderTileCodegen.tile_shader(lib)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "uniform sampler2D shape_tex;")
	assert_contains(code, "uniform sampler2D color_tex;")
	assert_contains(code, "void fragment() {")
	assert_contains(code, "COLOR = vec4(resolved.rgb, resolved.a * alpha);")


func test_shape_math_functions_present() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "float sdf_rect(vec2 local, vec2 half_extents) {")
	assert_contains(code, "float sdf_circle(vec2 local, float radius) {")
	assert_contains(code, "vec2 rotate(vec2 v, float turns) {")
	assert_contains(code, "float shape_sdf(float shape_id, vec2 size, float rotation, vec2 local) {")
	assert_contains(code, "float smooth_union(float a, float b, float k) {")


func test_neighbor_loop_wraps_cell_indices() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "for (int dy = -1; dy <= 1; dy++) {")
	assert_contains(code, "for (int dx = -1; dx <= 1; dx++) {")
	assert_contains(code, "((base_cell + offset) % dims + dims) % dims")
	assert_contains(code, "texelFetch(shape_tex, nc, 0)")
	assert_contains(code, "texelFetch(color_tex, nc, 0)")


func test_max_radius_cells_inlined_from_shader_tile_cell() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "const float MAX_RADIUS_CELLS = %s;" % String.num(ShaderTileCell.MAX_RADIUS_CELLS, 6))


func test_library_recipe_gets_function_and_dispatch_branch() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	var uv := lib.get_recipe(id).graph.add_node(TextureNodeTypes.TYPE_UV)
	var output := lib.get_recipe(id).graph.add_node(TextureNodeTypes.TYPE_OUTPUT)
	lib.get_recipe(id).graph.connect_input(output, &"color", uv)
	var code := ShaderTileCodegen.tile_shader(lib)
	assert_contains(code, "vec4 recipe_%d(vec2 uv) {" % id)
	assert_contains(code, "if (recipe_idx == %d) { resolved = recipe_%d(" % [id, id])


func test_color_mode_flag_threshold_present() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "if (best_color_texel.a < 0.5) {")
	assert_contains(code, "int recipe_idx = int(round(best_color_texel.r * 255.0));")


## SQUARE/CIRCLE staying single-radius (only sdf_rect(r, vec2(radius_x, radius_x)) for SQUARE,
## sdf_circle(r, radius_x) for CIRCLE) is by design, not a bug — locked in as a regression test.
func test_square_and_circle_shape_branches_stay_single_radius() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "return sdf_rect(r, vec2(radius_x, radius_x));")
	assert_contains(code, "return sdf_circle(r, radius_x);")


func test_tiling_uniform_declared() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "uniform bool tiling = true;")


func test_non_tiling_neighbor_is_treated_as_empty_not_wrapped() -> void:
	var code := ShaderTileCodegen.tile_shader(TextureLibrary.new())
	assert_contains(code, "bool in_range =")
	assert_contains(code, "vec4 shape_texel = (tiling || in_range) ? texelFetch(shape_tex, nc, 0) : vec4(0.0);")
	assert_contains(code, "best_color_texel = (tiling || in_range) ? texelFetch(color_tex, nc, 0) : vec4(0.0);")
