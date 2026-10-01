extends "res://tests/framework/test_case.gd"
## SvgAssetKey: the pure string rules of the hidden "_svg" key suffix -- an SVG asset is stored under
## "<name>_svg" but named "<name>", and its Copy-as-Grid twin is the plain "<name>".


func test_stored_appends_the_suffix() -> void:
	assert_eq(SvgAssetKey.stored("maga5.5"), "maga5.5_svg")


func test_shown_strips_exactly_one_suffix() -> void:
	assert_eq(SvgAssetKey.shown("maga5.5_svg"), "maga5.5")
	assert_eq(SvgAssetKey.shown("foo_svg_svg"), "foo_svg")


func test_shown_leaves_a_name_without_the_suffix_alone() -> void:
	assert_eq(SvgAssetKey.shown("maga5.5"), "maga5.5")
	assert_eq(SvgAssetKey.shown(""), "")


func test_shown_never_reduces_a_name_to_nothing() -> void:
	assert_eq(SvgAssetKey.shown("_svg"), "_svg")


func test_stored_and_shown_round_trip() -> void:
	for n: String in ["maga5.5", "foo_svg", "a", "x-2"]:
		assert_eq(SvgAssetKey.shown(SvgAssetKey.stored(n)), n)


func test_doc_name_hides_the_suffix_for_svg_only() -> void:
	assert_eq(SvgAssetKey.doc_name("art/face_svg", true), "face")
	assert_eq(SvgAssetKey.doc_name("art/face_svg", false), "face_svg")
	assert_eq(SvgAssetKey.doc_name("face", false), "face")


func test_grid_twin_is_the_shown_name_in_the_same_folder() -> void:
	assert_eq(SvgAssetKey.grid_twin("maga5.5_svg"), "maga5.5")
	assert_eq(SvgAssetKey.grid_twin("art/hero/face_svg"), "art/hero/face")


func test_grid_twin_of_a_key_without_the_suffix_is_the_key_itself() -> void:
	assert_eq(SvgAssetKey.grid_twin("vector"), "vector")
	assert_eq(SvgAssetKey.grid_twin("art/vector"), "art/vector")


func test_ensure_appends_only_when_missing() -> void:
	assert_eq(SvgAssetKey.ensure("drafts/viking/a"), "drafts/viking/a_svg")
	assert_eq(SvgAssetKey.ensure("drafts/viking/a_svg"), "drafts/viking/a_svg")


func test_ensure_looks_at_the_file_part_only() -> void:
	assert_eq(SvgAssetKey.ensure("x_svg/a"), "x_svg/a_svg")
