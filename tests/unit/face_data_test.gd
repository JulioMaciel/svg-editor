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


func test_legacy_dict_without_pattern_recipe_key_loads_unlinked() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_eq(f2.pattern_recipe, -1)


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


func test_paint_kind_flat_by_default() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(f.paint_kind(), FaceData.PaintKind.FLAT)


func test_paint_kind_gradient_once_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	assert_eq(f.paint_kind(), FaceData.PaintKind.GRADIENT)


func test_paint_kind_pattern_once_linked() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.pattern_recipe = 3
	assert_eq(f.paint_kind(), FaceData.PaintKind.PATTERN)


## Defensive coverage: FaceStore's setters never actually let both be set at once, but paint_kind()
## itself must still resolve unambiguously (gradient wins) if it ever happened.
func test_paint_kind_prefers_gradient_over_pattern_if_both_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	f.pattern_recipe = 3
	assert_eq(f.paint_kind(), FaceData.PaintKind.GRADIENT)
