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


func test_unlinked_palette_color_omitted_from_json() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	assert_false(f.to_json().has("palette_color_id"))


func test_palette_color_id_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.palette_color_id = 4
	var f2 := FaceData.from_json(f.to_json())
	assert_eq(f2.palette_color_id, 4)


func test_legacy_dict_without_palette_color_id_key_defaults_minus_one() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_eq(f2.palette_color_id, -1)
