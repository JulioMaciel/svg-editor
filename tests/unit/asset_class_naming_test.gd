extends "res://tests/framework/test_case.gd"
## AssetClassNaming: decodes a stored render_category into codegen's two buckets + variant, plus
## const_case identifier sanitization. Pure String -> String helpers, no fixtures needed.

func test_codegen_category_maps_stored_values_to_static_or_dynamic() -> void:
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_PROP), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_FX), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_CREATURE), AssetClassNaming.CATEGORY_DYNAMIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_TERRAIN), AssetClassNaming.CATEGORY_TERRAIN)
	assert_eq(AssetClassNaming.codegen_category(""), "")
	assert_eq(AssetClassNaming.codegen_category("bogus"), "")


func test_codegen_variant_wind_plant_gets_wind_others_get_base() -> void:
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT), "wind")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_PROP), "base")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_FX), "base")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_CREATURE), "base")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_TERRAIN), "base")
	assert_eq(AssetClassNaming.codegen_variant(""), "base")


func test_const_case_handles_separators_and_sanitizes() -> void:
	assert_eq(AssetClassNaming.const_case("rock_a"), "ROCK_A")
	assert_eq(AssetClassNaming.const_case("rock-a"), "ROCK_A")
	assert_eq(AssetClassNaming.const_case("furniture/chair"), "FURNITURE_CHAIR")
	assert_eq(AssetClassNaming.const_case("  spaced  out "), "SPACED_OUT")
	assert_eq(AssetClassNaming.const_case(""), "_ASSET")
	assert_eq(AssetClassNaming.const_case("2legit"), "_2LEGIT")
	assert_eq(AssetClassNaming.const_case("a!!b??c"), "ABC")


func test_creature_family_from_name_strips_matching_facing_suffix() -> void:
	assert_eq(AssetClassNaming.creature_family_from_name("wolf_n", "n"), "wolf")
	assert_eq(AssetClassNaming.creature_family_from_name("wolf_N", "n"), "wolf")  # case-insensitive
	assert_eq(AssetClassNaming.creature_family_from_name("timber_wolf_e", "e"), "timber_wolf")


func test_creature_family_from_name_falls_back_to_full_name_when_no_match() -> void:
	assert_eq(AssetClassNaming.creature_family_from_name("wolf", "n"), "wolf")  # no suffix at all
	assert_eq(AssetClassNaming.creature_family_from_name("wolf_e", "n"), "wolf_e")  # wrong facing
	assert_eq(AssetClassNaming.creature_family_from_name("wolf", ""), "wolf")  # no facing set
	assert_eq(AssetClassNaming.creature_family_from_name("_n", "n"), "_n")  # whole name IS the suffix -- don't strip to ""


func test_terrain_family_of_prefers_explicit_field_over_name() -> void:
	assert_eq(AssetClassNaming.terrain_family_of("grass_a", "grass"), "grass")


func test_terrain_family_of_falls_back_to_name_when_unset() -> void:
	assert_eq(AssetClassNaming.terrain_family_of("grass_a", ""), "grass_a")


## Creature and terrain families each share a page group; anything else has none.
func test_page_group_names_the_family_that_must_share_a_page() -> void:
	assert_eq(AssetClassNaming.page_group(AssetClassNaming.RENDER_CATEGORY_CREATURE, "wolf_n__v2", 2, "n", ""), "creature:wolf")
	assert_eq(AssetClassNaming.page_group(AssetClassNaming.RENDER_CATEGORY_CREATURE, "wolf_e", -1, "e", ""), "creature:wolf")
	assert_eq(AssetClassNaming.page_group(AssetClassNaming.RENDER_CATEGORY_TERRAIN, "grass_2", -1, "", "grass"), "terrain:grass")
	assert_eq(AssetClassNaming.page_group(AssetClassNaming.RENDER_CATEGORY_PROP, "rock", -1, "", ""), "")
