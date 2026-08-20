extends "res://tests/framework/test_case.gd"
## AssetClassNaming: decodes a stored render_category into codegen's two buckets + variant, plus
## pascal_case identifier sanitization. Pure String -> String helpers, no fixtures needed.

func test_codegen_category_maps_stored_values_to_static_or_dynamic() -> void:
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_PROP), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_FX), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.codegen_category(AssetClassNaming.RENDER_CATEGORY_CREATURE), AssetClassNaming.CATEGORY_DYNAMIC)
	assert_eq(AssetClassNaming.codegen_category(""), "")
	assert_eq(AssetClassNaming.codegen_category("bogus"), "")


func test_codegen_variant_wind_plant_gets_wind_others_get_base() -> void:
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_WIND_PLANT), "wind")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_PROP), "base")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_FX), "base")
	assert_eq(AssetClassNaming.codegen_variant(AssetClassNaming.RENDER_CATEGORY_CREATURE), "base")
	assert_eq(AssetClassNaming.codegen_variant(""), "base")


func test_pascal_case_handles_separators_and_sanitizes() -> void:
	assert_eq(AssetClassNaming.pascal_case("rock_a"), "RockA")
	assert_eq(AssetClassNaming.pascal_case("rock-a"), "RockA")
	assert_eq(AssetClassNaming.pascal_case("furniture/chair"), "FurnitureChair")
	assert_eq(AssetClassNaming.pascal_case("  spaced  out "), "SpacedOut")
	assert_eq(AssetClassNaming.pascal_case(""), "_Asset")
	assert_eq(AssetClassNaming.pascal_case("2legit"), "_2legit")
	assert_eq(AssetClassNaming.pascal_case("a!!b??c"), "Abc")
