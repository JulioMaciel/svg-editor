class_name DemoTextureRecipes
extends RefCounted
## Builds the 10 demo TextureRecipes that showcase the texture node-graph feature for the
## Witcher-like medieval-fantasy target game: a complexity ramp from a 3-node checker floor up to
## ~11-node layered graphs (mossy cobblestone, glowing arcane runes), together exercising every
## TextureNodeTypes type at least once. Marker colors are spread evenly around the hue wheel so
## every pair clears TextureLibrary.MIN_MARKER_DISTANCE by a wide margin.


static func build() -> TextureLibrary:
	var lib := TextureLibrary.new()
	var names := [
		"Tiled Floor", "Wood Planks", "Stucco Wall", "Dry Dirt", "Deep Water",
		"Snowfield", "Grass Patch", "Cobblestone", "Mossy Cobblestone", "Arcane Rune Floor",
	]
	var tilings := [48.0, 40.0, 64.0, 32.0, 64.0, 48.0, 24.0, 48.0, 48.0, 64.0]
	var builders: Array[Callable] = [
		_build_tiled_floor, _build_wood_planks, _build_stucco_wall, _build_dry_dirt,
		_build_deep_water, _build_snowfield, _build_grass_patch, _build_cobblestone,
		_build_mossy_cobblestone, _build_arcane_rune_floor,
	]
	for i in names.size():
		var marker := Color.from_hsv(float(i) / names.size(), 0.55, 0.5)
		var id := lib.add(names[i], marker, tilings[i])
		builders[i].call(lib.get_recipe(id).graph)
	return lib


static func _pos(col: int, row: int) -> Vector2:
	return Vector2(col * 220.0, row * 140.0)


# 1. Tiled Floor — uv -> checker -> output (3 nodes)
static func _build_tiled_floor(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 6.0, &"color_a": Color(0.36, 0.34, 0.30), &"color_b": Color(0.52, 0.49, 0.42),
	}, _pos(1, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(2, 0))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(output, &"color", checker)


# 2. Wood Planks — uv -> stripes -> output (3 nodes)
static func _build_wood_planks(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 10.0, &"color_a": Color(0.25, 0.16, 0.09), &"color_b": Color(0.42, 0.28, 0.15),
	}, _pos(1, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(2, 0))
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(output, &"color", stripes)


# 3. Stucco Wall — uv -> value_noise -> gradient.t -> output (4 nodes)
static func _build_stucco_wall(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 5.0, &"seed": 3.0}, _pos(1, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.72, 0.68, 0.58), &"color_b": Color(0.85, 0.81, 0.70),
	}, _pos(2, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(3, 0))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(gradient, &"t", noise)
	g.connect_input(output, &"color", gradient)


# 4. Dry Dirt — uv -> value_noise -> remap -> gradient.t -> output (5 nodes)
static func _build_dry_dirt(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 6.0, &"seed": 7.0}, _pos(1, 0))
	var remap := g.add_node(TextureNodeTypes.TYPE_REMAP, {
		&"in_min": 0.3, &"in_max": 0.7, &"out_min": 0.0, &"out_max": 1.0,
	}, _pos(2, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.28, 0.20, 0.14), &"color_b": Color(0.55, 0.42, 0.27),
	}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(remap, &"value", noise)
	g.connect_input(gradient, &"t", remap)
	g.connect_input(output, &"color", gradient)


# 5. Deep Water — uv -> value_noise -> smoothstep -> gradient.t -> output (5 nodes)
static func _build_deep_water(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 4.0, &"seed": 2.0}, _pos(1, 0))
	var smoothstep := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.45, &"edge1": 0.55}, _pos(2, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.04, 0.10, 0.16), &"color_b": Color(0.10, 0.28, 0.32),
	}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(smoothstep, &"value", noise)
	g.connect_input(gradient, &"t", smoothstep)
	g.connect_input(output, &"color", gradient)


# 6. Snowfield — uv -> value_noise -> clamp -> gradient.t; multiply(gradient, color_constant) ->
#    output (7 nodes): a faint blue tint multiplied over an icy-white gradient.
static func _build_snowfield(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 14.0, &"seed": 9.0}, _pos(1, 0))
	var clamp := g.add_node(TextureNodeTypes.TYPE_CLAMP, {&"min": 0.85, &"max": 1.0}, _pos(2, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.85, 0.90, 0.93), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(3, 0))
	var tint := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.80, 0.88, 0.95)}, _pos(3, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(clamp, &"value", noise)
	g.connect_input(gradient, &"t", clamp)
	g.connect_input(multiply, &"a", gradient)
	g.connect_input(multiply, &"b", tint)
	g.connect_input(output, &"color", multiply)


# 7. Grass Patch — uv -> value_noise.t feeds mix(color_constant, color_constant) -> output (6 nodes)
static func _build_grass_patch(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 10.0, &"seed": 5.0}, _pos(1, 0))
	var color_a := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.18, 0.32, 0.12)}, _pos(0, 1))
	var color_b := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.32, 0.50, 0.20)}, _pos(0, 2))
	var mix := g.add_node(TextureNodeTypes.TYPE_MIX, {}, _pos(2, 1))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(3, 1))
	g.connect_input(noise, &"uv", uv)
	g.connect_input(mix, &"a", color_a)
	g.connect_input(mix, &"b", color_b)
	g.connect_input(mix, &"t", noise)
	g.connect_input(output, &"color", mix)


# 8. Cobblestone — checker(grout) * gradient(noise-driven stone shading) -> output (6 nodes)
static func _build_cobblestone(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 8.0, &"color_a": Color(0.40, 0.40, 0.42), &"color_b": Color(0.55, 0.55, 0.58),
	}, _pos(1, 0))
	var noise := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 8.0, &"seed": 11.0}, _pos(1, 1))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.75, 0.75, 0.78), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(2, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(noise, &"uv", uv)
	g.connect_input(gradient, &"t", noise)
	g.connect_input(multiply, &"a", checker)
	g.connect_input(multiply, &"b", gradient)
	g.connect_input(output, &"color", multiply)


# 9. Mossy Cobblestone — cobblestone base (checker x gradient via multiply) mixed with a mossy
#    gradient through a noise-driven smoothstep mask (11 nodes; 3x value_noise).
static func _build_mossy_cobblestone(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 7.0, &"color_a": Color(0.38, 0.38, 0.40), &"color_b": Color(0.54, 0.54, 0.57),
	}, _pos(1, 0))
	var noise_stone := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 7.0, &"seed": 17.0}, _pos(1, 1))
	var gradient_stone := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.72, 0.72, 0.75), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(2, 1))
	var multiply_cobble := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(3, 0))
	var noise_moss := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 5.0, &"seed": 23.0}, _pos(1, 2))
	var smoothstep_moss := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.55, &"edge1": 0.7}, _pos(2, 2))
	var noise_moss_color := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 9.0, &"seed": 29.0}, _pos(1, 3))
	var gradient_moss := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.16, 0.30, 0.10), &"color_b": Color(0.30, 0.46, 0.16),
	}, _pos(2, 3))
	var mix_moss := g.add_node(TextureNodeTypes.TYPE_MIX, {}, _pos(4, 1))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 1))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(noise_stone, &"uv", uv)
	g.connect_input(gradient_stone, &"t", noise_stone)
	g.connect_input(multiply_cobble, &"a", checker)
	g.connect_input(multiply_cobble, &"b", gradient_stone)
	g.connect_input(noise_moss, &"uv", uv)
	g.connect_input(smoothstep_moss, &"value", noise_moss)
	g.connect_input(noise_moss_color, &"uv", uv)
	g.connect_input(gradient_moss, &"t", noise_moss_color)
	g.connect_input(mix_moss, &"a", multiply_cobble)
	g.connect_input(mix_moss, &"b", gradient_moss)
	g.connect_input(mix_moss, &"t", smoothstep_moss)
	g.connect_input(output, &"color", mix_moss)


# 10. Arcane Rune Floor — flagstone checker + noise-shaded variance (add), then a second
#     noise/smoothstep/gradient layer adds a glowing-purple rune-mask on top (11 nodes).
static func _build_arcane_rune_floor(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 5.0, &"color_a": Color(0.10, 0.10, 0.13), &"color_b": Color(0.16, 0.16, 0.20),
	}, _pos(1, 0))
	var noise_floor := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 6.0, &"seed": 5.0}, _pos(1, 1))
	var smoothstep_floor := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.4, &"edge1": 0.6}, _pos(2, 1))
	var gradient_floor := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.08, 0.07, 0.10),
	}, _pos(3, 1))
	var add_floor := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(4, 0))
	var noise_glow := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 3.0, &"seed": 42.0}, _pos(1, 2))
	var smoothstep_glow := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.62, &"edge1": 0.78}, _pos(2, 2))
	var gradient_glow := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.55, 0.30, 0.95),
	}, _pos(3, 2))
	var add_final := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(5, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(6, 0))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(noise_floor, &"uv", uv)
	g.connect_input(smoothstep_floor, &"value", noise_floor)
	g.connect_input(gradient_floor, &"t", smoothstep_floor)
	g.connect_input(add_floor, &"a", checker)
	g.connect_input(add_floor, &"b", gradient_floor)
	g.connect_input(noise_glow, &"uv", uv)
	g.connect_input(smoothstep_glow, &"value", noise_glow)
	g.connect_input(gradient_glow, &"t", smoothstep_glow)
	g.connect_input(add_final, &"a", add_floor)
	g.connect_input(add_final, &"b", gradient_glow)
	g.connect_input(output, &"color", add_final)
