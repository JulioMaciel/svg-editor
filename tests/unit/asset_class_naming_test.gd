extends "res://tests/framework/test_case.gd"
## AssetClassNaming: the folder-convention decoder AssetClassWriter's codegen reads. Pure
## String -> String/Dictionary helpers, no fixtures needed.

func test_category_for_path_recognizes_static_and_dynamic_folders() -> void:
	assert_eq(AssetClassNaming.category_for_path("props/chair"), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.category_for_path("plants/fern"), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.category_for_path("fx/spark"), AssetClassNaming.CATEGORY_STATIC)
	assert_eq(AssetClassNaming.category_for_path("creatures/wolf/n"), AssetClassNaming.CATEGORY_DYNAMIC)
	assert_eq(AssetClassNaming.category_for_path("misc/thing"), "")
	assert_eq(AssetClassNaming.category_for_path(""), "")


func test_variant_for_category_plants_get_wind_others_get_base() -> void:
	assert_eq(AssetClassNaming.variant_for_category("plants/fern"), "wind")
	assert_eq(AssetClassNaming.variant_for_category("props/rock_a"), "base")
	assert_eq(AssetClassNaming.variant_for_category("fx/spark"), "base")
	assert_eq(AssetClassNaming.variant_for_category("creatures/wolf/n"), "base")


func test_pascal_case_handles_separators_and_sanitizes() -> void:
	assert_eq(AssetClassNaming.pascal_case("rock_a"), "RockA")
	assert_eq(AssetClassNaming.pascal_case("rock-a"), "RockA")
	assert_eq(AssetClassNaming.pascal_case("furniture/chair"), "FurnitureChair")
	assert_eq(AssetClassNaming.pascal_case("  spaced  out "), "SpacedOut")
	assert_eq(AssetClassNaming.pascal_case(""), "_Asset")
	assert_eq(AssetClassNaming.pascal_case("2legit"), "_2legit")
	assert_eq(AssetClassNaming.pascal_case("a!!b??c"), "Abc")


func test_static_class_name_strips_top_folder_only() -> void:
	assert_eq(AssetClassNaming.static_class_name("props/rock_a"), "RockA")
	assert_eq(AssetClassNaming.static_class_name("plants/tall_grass"), "TallGrass")


func test_dynamic_family_and_member_key_split_creature_path() -> void:
	assert_eq(AssetClassNaming.dynamic_family("creatures/wolf/n"), "wolf")
	assert_eq(AssetClassNaming.dynamic_member_key("creatures/wolf/n"), "n")
	assert_eq(AssetClassNaming.dynamic_family("creatures/wolf"), "wolf")
	assert_eq(AssetClassNaming.dynamic_member_key("creatures/wolf"), "default")
	assert_eq(AssetClassNaming.dynamic_family("creatures"), "")
