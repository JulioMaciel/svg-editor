extends "res://tests/framework/test_case.gd"
## FaceData: flat JSON round-trip, gradient omitted-when-null, gradient round-trip, legacy
## (no gradient key) loads null.


func test_flat_fill_round_trip_omits_gradient_key() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("gradient"))
	var f2 := FaceData.from_json(d)
	assert_null(f2.gradient)
	assert_eq(f2.fill, Color.RED)


func test_pattern_recipe_omitted_when_unlinked() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("pattern_recipe"))
	var f2 := FaceData.from_json(d)
	assert_eq(f2.pattern_recipe, -1)


func test_pattern_recipe_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.pattern_recipe = 7
	var d := f.to_json()
	assert_eq(d.get("pattern_recipe"), 7)
	var f2 := FaceData.from_json(d)
	assert_eq(f2.pattern_recipe, 7)


func test_tint_target_omitted_when_false() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("tint_target"))
	var f2 := FaceData.from_json(d)
	assert_false(f2.tint_target)


func test_tint_target_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.tint_target = true
	var d := f.to_json()
	assert_eq(d.get("tint_target"), true)
	var f2 := FaceData.from_json(d)
	assert_true(f2.tint_target)


func test_legacy_dict_without_pattern_recipe_key_loads_unlinked() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_eq(f2.pattern_recipe, -1)


func test_side_omitted_when_empty() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("side"))
	assert_false(d.has("side_v"))
	assert_false(d.has("side_r"))
	var f2 := FaceData.from_json(d)
	assert_eq(f2.side, "")
	assert_eq(f2.side_v, "")
	assert_eq(f2.side_r, "")


func test_side_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.side = "left"
	var d := f.to_json()
	assert_eq(d.get("side"), "left")
	var f2 := FaceData.from_json(d)
	assert_eq(f2.side, "left")


func test_side_v_and_side_r_round_trip() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.side_v = "top"
	f.side_r = "inner"
	var d := f.to_json()
	assert_eq(d.get("side_v"), "top")
	assert_eq(d.get("side_r"), "inner")
	var f2 := FaceData.from_json(d)
	assert_eq(f2.side_v, "top")
	assert_eq(f2.side_r, "inner")


func test_use_parent_name_omitted_when_false_and_round_trips_when_true() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("use_parent_name"))
	f.use_parent_name = true
	d = f.to_json()
	assert_eq(d.get("use_parent_name"), true)
	var f2 := FaceData.from_json(d)
	assert_true(f2.use_parent_name)


func test_gradient_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	var d := f.to_json()
	assert_true(d.has("gradient"))
	var f2 := FaceData.from_json(d)
	assert_not_null(f2.gradient)
	assert_eq(f2.gradient.kind, FaceGradient.Kind.LINEAR)
	assert_eq(f2.gradient.p0, f.gradient.p0)


func test_legacy_dict_without_gradient_key_loads_null() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_null(f2.gradient)


func test_tint_kind_flat_by_default() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(f.tint_kind(), FaceData.PaintKind.FLAT)


func test_tint_kind_gradient_once_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	assert_eq(f.tint_kind(), FaceData.PaintKind.GRADIENT)


func test_has_texture_false_by_default() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_false(f.has_texture())


func test_has_texture_true_once_linked() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.pattern_recipe = 3
	assert_true(f.has_texture())


## Texture is a fully independent overlay now (2026-08-18) -- a face can have both a gradient tint
## AND a linked texture at once, and tint_kind() only ever reports the tint half.
func test_tint_kind_independent_of_texture() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	f.pattern_recipe = 3
	assert_eq(f.tint_kind(), FaceData.PaintKind.GRADIENT)
	assert_true(f.has_texture())


func test_hole_of_omitted_when_unset_and_round_trips_when_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("hole_of"))
	f.hole_of = 5
	d = f.to_json()
	assert_eq(d.get("hole_of"), 5)
	var f2 := FaceData.from_json(d)
	assert_eq(f2.hole_of, 5)


func test_legacy_dict_without_hole_of_key_loads_unset() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_eq(f2.hole_of, -1)
