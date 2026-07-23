extends "res://tests/framework/test_case.gd"
## DemoTextureRecipes: 22 recipes built, markers spaced apart, every graph codegens without the
## magenta error fallback, every TextureNodeTypes type is exercised at least once, and the whole
## set round-trips through JSON losslessly.


func test_builds_twentytwo_recipes() -> void:
	var lib := DemoTextureRecipes.build()
	assert_size(lib.recipes(), 22)


func test_includes_new_art_themed_recipes() -> void:
	var lib := DemoTextureRecipes.build()
	var names: Array[String] = []
	for recipe in lib.recipes():
		names.append(recipe.name)
	var expected := [
		"Forest Loam", "Tree Bark", "Leaf Canopy", "Swamp Water", "Castle Brick",
		"Blood Splatter", "Banner Cloth", "Gravel Rubble", "Beast Pelt", "Torch Flame",
		"Marble", "Cracked Stone",
	]
	assert_has_all(names, expected)


func test_marker_colors_pairwise_spaced() -> void:
	var lib := DemoTextureRecipes.build()
	var recipes := lib.recipes()
	for i in recipes.size():
		for j in range(i + 1, recipes.size()):
			var a: Color = recipes[i].marker_color
			var b: Color = recipes[j].marker_color
			var dist := sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2) + pow(a.a - b.a, 2))
			assert_gt(dist, TextureLibrary.MIN_MARKER_DISTANCE,
				"%s vs %s too close" % [recipes[i].name, recipes[j].name])


func test_every_recipe_codegens_without_magenta_fallback() -> void:
	var lib := DemoTextureRecipes.build()
	for recipe in lib.recipes():
		var code := ShaderCodegen.recipe_function(recipe)
		assert_false(code.contains("vec4(1.0, 0.0, 1.0, 1.0)"), "%s fell back to magenta" % recipe.name)
		assert_contains(code, "return n")


func test_library_shader_builds_for_full_set() -> void:
	var lib := DemoTextureRecipes.build()
	var code := ShaderCodegen.library_shader(lib)
	assert_contains(code, "shader_type canvas_item;")
	assert_contains(code, "void fragment() {")
	assert_contains(code, "COLOR = result;")


## Every node type except paint_color -- these demo recipes are painted the marker-match way (a
## flat click sets a face's fill to the recipe's own marker_color), where paint_color always
## resolves to its white/no-op default (see CLAUDE.md "Hand-painted texture fill"); using it in a
## demo recipe here would just show a wrong/white patch where the author intended real color.
func test_every_node_type_used_at_least_once() -> void:
	var lib := DemoTextureRecipes.build()
	var used: Dictionary = {}
	for recipe in lib.recipes():
		for id in recipe.graph.nodes:
			used[recipe.graph.nodes[id].type] = true
	var expected := TextureNodeTypes.ids()
	expected.erase(TextureNodeTypes.TYPE_PAINT_COLOR)
	assert_has_all(used.keys(), expected)


func test_node_counts_form_a_complexity_ramp() -> void:
	var lib := DemoTextureRecipes.build()
	var counts: Array[int] = []
	for recipe in lib.recipes():
		counts.append(recipe.graph.nodes.size())
	assert_eq(counts[0], 3, "Tiled Floor")
	assert_eq(counts[1], 3, "Wood Planks")
	assert_gt(counts[8], counts[0], "Mossy Cobblestone should be deeper than Tiled Floor")
	assert_gt(counts[9], counts[0], "Arcane Rune Floor should be deeper than Tiled Floor")


func test_library_round_trips_through_json() -> void:
	var lib := DemoTextureRecipes.build()
	var reloaded := TextureLibrary.new()
	reloaded.from_json(lib.to_json())
	assert_size(reloaded.recipes(), 22)
	for recipe in lib.recipes():
		var copy := reloaded.get_recipe(recipe.id)
		assert_not_null(copy, recipe.name)
		assert_eq(copy.name, recipe.name)
		assert_eq(copy.marker_color.to_html(true), recipe.marker_color.to_html(true))
		assert_eq(copy.graph.nodes.size(), recipe.graph.nodes.size(), recipe.name)
		assert_false(ShaderCodegen.recipe_function(copy).contains("vec4(1.0, 0.0, 1.0, 1.0)"), recipe.name)
