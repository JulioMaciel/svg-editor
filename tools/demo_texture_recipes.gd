class_name DemoTextureRecipes
extends RefCounted
## Builds the 22 demo TextureRecipes that showcase the texture node-graph feature for the
## Witcher-like medieval-fantasy target game: a complexity ramp from a 3-node checker floor up to
## ~11-node layered graphs (mossy cobblestone, glowing arcane runes), together exercising every
## TextureNodeTypes type at least once. The first 10 are the original general-purpose set; the
## second 10 are themed directly off a top-down dark-forest battle scene (loam, bark, foliage,
## swamp water, brick walls, blood, banners, rubble, fur, torch fire); the final 2 (Marble, Cracked
## Stone) exist solely to exercise the TYPE_PERLIN/TYPE_VORONOI node types added alongside
## value_noise. Marker colors for the first 20 are spread around the hue wheel in two rings (one
## per set of 10); the final 2 use hand-picked near-white/near-black HSV extremes (`_EXTRA_MARKERS`)
## since they fall outside the two-ring scheme. Every pair clears TextureLibrary.MIN_MARKER_DISTANCE
## by a wide margin (see test_marker_colors_pairwise_spaced).


## Hand-picked markers for the recipes appended after the two 10-item hue rings (see class doc).
## Computed from Color.from_hsv(0.0, 0.20, 0.95) and Color.from_hsv(0.5, 0.30, 0.10) — written as
## literals so they stay `const`.
const _EXTRA_MARKERS: Array[Color] = [Color(0.95, 0.76, 0.76), Color(0.07, 0.10, 0.10)]


static func build() -> TextureLibrary:
	var lib := TextureLibrary.new()
	var names := [
		"Tiled Floor", "Wood Planks", "Stucco Wall", "Dry Dirt", "Deep Water",
		"Snowfield", "Grass Patch", "Cobblestone", "Mossy Cobblestone", "Arcane Rune Floor",
		"Forest Loam", "Tree Bark", "Leaf Canopy", "Swamp Water", "Castle Brick",
		"Blood Splatter", "Banner Cloth", "Gravel Rubble", "Beast Pelt", "Torch Flame",
		"Marble", "Cracked Stone",
	]
	var tilings := [
		48.0, 40.0, 64.0, 32.0, 64.0, 48.0, 24.0, 48.0, 48.0, 64.0,
		40.0, 56.0, 28.0, 56.0, 48.0, 32.0, 36.0, 44.0, 32.0, 40.0,
		40.0, 36.0,
	]
	var builders: Array[Callable] = [
		_build_tiled_floor, _build_wood_planks, _build_stucco_wall, _build_dry_dirt,
		_build_deep_water, _build_snowfield, _build_grass_patch, _build_cobblestone,
		_build_mossy_cobblestone, _build_arcane_rune_floor,
		_build_forest_loam, _build_tree_bark, _build_leaf_canopy, _build_swamp_water,
		_build_castle_brick, _build_blood_splatter, _build_banner_cloth, _build_gravel_rubble,
		_build_beast_pelt, _build_torch_flame,
		_build_marble, _build_cracked_stone,
	]
	for i in names.size():
		var marker: Color
		if i < 20:
			var ring := i / 10
			var idx := i % 10
			marker = Color.from_hsv(
				float(idx) / 10.0 + ring * 0.05,
				0.55 + ring * 0.30,
				0.5 + ring * 0.22)
		else:
			marker = _EXTRA_MARKERS[i - 20]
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


# 11. Forest Loam — dark woodland soil + scattered leaf-litter flecks (9 nodes).
static func _build_forest_loam(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise_soil := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 8.0, &"seed": 13.0}, _pos(1, 0))
	var remap_soil := g.add_node(TextureNodeTypes.TYPE_REMAP, {
		&"in_min": 0.2, &"in_max": 0.8, &"out_min": 0.0, &"out_max": 1.0,
	}, _pos(2, 0))
	var gradient_soil := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.14, 0.10, 0.06), &"color_b": Color(0.26, 0.21, 0.13),
	}, _pos(3, 0))
	var noise_leaf := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 18.0, &"seed": 31.0}, _pos(1, 1))
	var smoothstep_leaf := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.7, &"edge1": 0.85}, _pos(2, 1))
	var gradient_leaf := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.32, 0.24, 0.10),
	}, _pos(3, 1))
	var add_flecks := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(noise_soil, &"uv", uv)
	g.connect_input(remap_soil, &"value", noise_soil)
	g.connect_input(gradient_soil, &"t", remap_soil)
	g.connect_input(noise_leaf, &"uv", uv)
	g.connect_input(smoothstep_leaf, &"value", noise_leaf)
	g.connect_input(gradient_leaf, &"t", smoothstep_leaf)
	g.connect_input(add_flecks, &"a", gradient_soil)
	g.connect_input(add_flecks, &"b", gradient_leaf)
	g.connect_input(output, &"color", add_flecks)


# 12. Tree Bark — narrow brown striations grain-shaded by noise (6 nodes).
static func _build_tree_bark(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 16.0, &"color_a": Color(0.14, 0.09, 0.05), &"color_b": Color(0.24, 0.16, 0.09),
	}, _pos(1, 0))
	var noise_grain := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 20.0, &"seed": 19.0}, _pos(1, 1))
	var gradient_grain := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.65, 0.65, 0.65), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(2, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(noise_grain, &"uv", uv)
	g.connect_input(gradient_grain, &"t", noise_grain)
	g.connect_input(multiply, &"a", stripes)
	g.connect_input(multiply, &"b", gradient_grain)
	g.connect_input(output, &"color", multiply)


# 13. Leaf Canopy — deep-to-bright green noise base with a yellow-green sunlit patch mixed in (8 nodes).
static func _build_leaf_canopy(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise_base := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 9.0, &"seed": 4.0}, _pos(1, 0))
	var gradient_base := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.05, 0.16, 0.05), &"color_b": Color(0.12, 0.30, 0.10),
	}, _pos(2, 0))
	var noise_patch := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 6.0, &"seed": 41.0}, _pos(1, 1))
	var smoothstep_patch := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.6, &"edge1": 0.75}, _pos(2, 1))
	var color_sun := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.45, 0.55, 0.16)}, _pos(2, 2))
	var mix := g.add_node(TextureNodeTypes.TYPE_MIX, {}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(noise_base, &"uv", uv)
	g.connect_input(gradient_base, &"t", noise_base)
	g.connect_input(noise_patch, &"uv", uv)
	g.connect_input(smoothstep_patch, &"value", noise_patch)
	g.connect_input(mix, &"a", gradient_base)
	g.connect_input(mix, &"b", color_sun)
	g.connect_input(mix, &"t", smoothstep_patch)
	g.connect_input(output, &"color", mix)


# 14. Swamp Water — murky brown-green water with a faint algae-scum mask (9 nodes).
static func _build_swamp_water(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise_water := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 5.0, &"seed": 27.0}, _pos(1, 0))
	var smoothstep_water := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.4, &"edge1": 0.6}, _pos(2, 0))
	var gradient_water := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.07, 0.09, 0.05), &"color_b": Color(0.16, 0.20, 0.10),
	}, _pos(3, 0))
	var noise_scum := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 13.0, &"seed": 53.0}, _pos(1, 1))
	var smoothstep_scum := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.75, &"edge1": 0.9}, _pos(2, 1))
	var gradient_scum := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.30, 0.36, 0.12),
	}, _pos(3, 1))
	var add_scum := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(noise_water, &"uv", uv)
	g.connect_input(smoothstep_water, &"value", noise_water)
	g.connect_input(gradient_water, &"t", smoothstep_water)
	g.connect_input(noise_scum, &"uv", uv)
	g.connect_input(smoothstep_scum, &"value", noise_scum)
	g.connect_input(gradient_scum, &"t", smoothstep_scum)
	g.connect_input(add_scum, &"a", gradient_water)
	g.connect_input(add_scum, &"b", gradient_scum)
	g.connect_input(output, &"color", add_scum)


# 15. Castle Brick — stone courses (stripes) x mortar joints (checker) x noise shading (8 nodes).
static func _build_castle_brick(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 10.0, &"color_a": Color(0.30, 0.20, 0.16), &"color_b": Color(0.46, 0.32, 0.26),
	}, _pos(1, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 14.0, &"color_a": Color(0.7, 0.7, 0.7), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(1, 1))
	var multiply_joints := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(2, 0))
	var noise_shade := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 7.0, &"seed": 37.0}, _pos(1, 2))
	var gradient_shade := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.78, 0.78, 0.78), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(2, 2))
	var multiply_shade := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(checker, &"uv", uv)
	g.connect_input(multiply_joints, &"a", stripes)
	g.connect_input(multiply_joints, &"b", checker)
	g.connect_input(noise_shade, &"uv", uv)
	g.connect_input(gradient_shade, &"t", noise_shade)
	g.connect_input(multiply_shade, &"a", multiply_joints)
	g.connect_input(multiply_shade, &"b", gradient_shade)
	g.connect_input(output, &"color", multiply_shade)


# 16. Blood Splatter — dirt-ground base with a noise-masked dark-crimson splatter layered on top (8 nodes).
static func _build_blood_splatter(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise_ground := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 6.0, &"seed": 21.0}, _pos(1, 0))
	var gradient_ground := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.20, 0.15, 0.10), &"color_b": Color(0.32, 0.24, 0.16),
	}, _pos(2, 0))
	var noise_blood := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 12.0, &"seed": 47.0}, _pos(1, 1))
	var smoothstep_blood := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.68, &"edge1": 0.82}, _pos(2, 1))
	var gradient_blood := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.40, 0.02, 0.03),
	}, _pos(3, 1))
	var mix := g.add_node(TextureNodeTypes.TYPE_MIX, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(noise_ground, &"uv", uv)
	g.connect_input(gradient_ground, &"t", noise_ground)
	g.connect_input(noise_blood, &"uv", uv)
	g.connect_input(smoothstep_blood, &"value", noise_blood)
	g.connect_input(gradient_blood, &"t", smoothstep_blood)
	g.connect_input(mix, &"a", gradient_ground)
	g.connect_input(mix, &"b", gradient_blood)
	g.connect_input(mix, &"t", smoothstep_blood)
	g.connect_input(output, &"color", mix)


# 17. Banner Cloth — fine weave (checker) x vertical threads (stripes) over a green field (5 nodes).
static func _build_banner_cloth(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var checker := g.add_node(TextureNodeTypes.TYPE_CHECKER, {
		&"scale": 24.0, &"color_a": Color(0.10, 0.28, 0.12), &"color_b": Color(0.14, 0.34, 0.15),
	}, _pos(1, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 20.0, &"color_a": Color(0.85, 0.75, 0.0), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(1, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(2, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(3, 0))
	g.connect_input(checker, &"uv", uv)
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(multiply, &"a", checker)
	g.connect_input(multiply, &"b", stripes)
	g.connect_input(output, &"color", multiply)


# 18. Gravel Rubble — high-frequency noise shading with a second noise layer adding grit (8 nodes).
static func _build_gravel_rubble(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var noise_base := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 16.0, &"seed": 33.0}, _pos(1, 0))
	var smoothstep_base := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.3, &"edge1": 0.7}, _pos(2, 0))
	var gradient_base := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.25, 0.24, 0.23), &"color_b": Color(0.55, 0.53, 0.50),
	}, _pos(3, 0))
	var noise_grit := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 30.0, &"seed": 59.0}, _pos(1, 1))
	var gradient_grit := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.0, 0.0, 0.0), &"color_b": Color(0.18, 0.17, 0.16),
	}, _pos(2, 1))
	var add_grit := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(noise_base, &"uv", uv)
	g.connect_input(smoothstep_base, &"value", noise_base)
	g.connect_input(gradient_base, &"t", smoothstep_base)
	g.connect_input(noise_grit, &"uv", uv)
	g.connect_input(gradient_grit, &"t", noise_grit)
	g.connect_input(add_grit, &"a", gradient_base)
	g.connect_input(add_grit, &"b", gradient_grit)
	g.connect_input(output, &"color", add_grit)


# 19. Beast Pelt — soft elongated fur lines (stripes) shaded by a brown noise gradient (7 nodes).
static func _build_beast_pelt(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var stripes := g.add_node(TextureNodeTypes.TYPE_STRIPES, {
		&"scale": 22.0, &"color_a": Color(0.22, 0.16, 0.11), &"color_b": Color(0.34, 0.25, 0.17),
	}, _pos(1, 0))
	var noise_shade := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 9.0, &"seed": 61.0}, _pos(1, 1))
	var smoothstep_shade := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.35, &"edge1": 0.65}, _pos(2, 1))
	var gradient_shade := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.7, 0.65, 0.6), &"color_b": Color(1.0, 1.0, 1.0),
	}, _pos(3, 1))
	var multiply := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(4, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(5, 0))
	g.connect_input(stripes, &"uv", uv)
	g.connect_input(noise_shade, &"uv", uv)
	g.connect_input(smoothstep_shade, &"value", noise_shade)
	g.connect_input(gradient_shade, &"t", smoothstep_shade)
	g.connect_input(multiply, &"a", stripes)
	g.connect_input(multiply, &"b", gradient_shade)
	g.connect_input(output, &"color", multiply)


# 20. Torch Flame — deep-red-to-yellow noise-driven flame gradient added over a dark base, with a
#     warm glow tint (9 nodes).
static func _build_torch_flame(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var color_base := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.05, 0.02, 0.0)}, _pos(1, 0))
	var noise_flame := g.add_node(TextureNodeTypes.TYPE_VALUE_NOISE, {&"scale": 7.0, &"seed": 67.0}, _pos(1, 1))
	var smoothstep_flame := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.4, &"edge1": 0.75}, _pos(2, 1))
	var gradient_flame := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.55, 0.05, 0.0), &"color_b": Color(1.0, 0.85, 0.15),
	}, _pos(3, 1))
	var add_flame := g.add_node(TextureNodeTypes.TYPE_ADD, {}, _pos(4, 0))
	var color_glow := g.add_node(TextureNodeTypes.TYPE_COLOR_CONSTANT, {&"color": Color(0.25, 0.10, 0.0)}, _pos(1, 2))
	var multiply_glow := g.add_node(TextureNodeTypes.TYPE_MULTIPLY, {}, _pos(5, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(6, 0))
	g.connect_input(noise_flame, &"uv", uv)
	g.connect_input(smoothstep_flame, &"value", noise_flame)
	g.connect_input(gradient_flame, &"t", smoothstep_flame)
	g.connect_input(add_flame, &"a", color_base)
	g.connect_input(add_flame, &"b", gradient_flame)
	g.connect_input(multiply_glow, &"a", add_flame)
	g.connect_input(multiply_glow, &"b", color_glow)
	g.connect_input(output, &"color", multiply_glow)


# 21. Marble — perlin-shaded white/grey stone with a smoothstep-sharpened vein contrast (5 nodes).
static func _build_marble(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var perlin := g.add_node(TextureNodeTypes.TYPE_PERLIN, {&"scale": 5.0, &"seed": 71.0}, _pos(1, 0))
	var smoothstep := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.4, &"edge1": 0.6}, _pos(2, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.55, 0.55, 0.58), &"color_b": Color(0.92, 0.92, 0.90),
	}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(perlin, &"uv", uv)
	g.connect_input(smoothstep, &"value", perlin)
	g.connect_input(gradient, &"t", smoothstep)
	g.connect_input(output, &"color", gradient)


# 22. Cracked Stone — voronoi cell-boundary distance sharpened into dark crack lines over light
#     stone (5 nodes).
static func _build_cracked_stone(g: TextureGraph) -> void:
	var uv := g.add_node(TextureNodeTypes.TYPE_UV, {}, _pos(0, 0))
	var voronoi := g.add_node(TextureNodeTypes.TYPE_VORONOI, {&"scale": 6.0, &"seed": 83.0}, _pos(1, 0))
	var smoothstep := g.add_node(TextureNodeTypes.TYPE_SMOOTHSTEP, {&"edge0": 0.25, &"edge1": 0.4}, _pos(2, 0))
	var gradient := g.add_node(TextureNodeTypes.TYPE_GRADIENT, {
		&"color_a": Color(0.45, 0.43, 0.40), &"color_b": Color(0.05, 0.05, 0.05),
	}, _pos(3, 0))
	var output := g.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, _pos(4, 0))
	g.connect_input(voronoi, &"uv", uv)
	g.connect_input(smoothstep, &"value", voronoi)
	g.connect_input(gradient, &"t", smoothstep)
	g.connect_input(output, &"color", gradient)
