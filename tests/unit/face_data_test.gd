extends "res://tests/framework/test_case.gd"
## FaceData: flat JSON round-trip, gradient omitted-when-null, gradient round-trip, a sparse
## dict (no gradient key) loads null.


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


func test_layer_border_excluded_is_sparse_and_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	assert_false(f.to_json().has("layer_border_excluded"))
	assert_false(FaceData.from_json(f.to_json()).layer_border_excluded)
	f.layer_border_excluded = true
	var d := f.to_json()
	assert_eq(d.get("layer_border_excluded"), true)
	assert_true(FaceData.from_json(d).layer_border_excluded)


func test_layer_border_ring_is_sparse_and_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.layer_border = true
	var d := f.to_json()
	assert_false(d.has("layer_border_ring"))  # ring 0 is the default: existing borders write the same bytes
	assert_eq(FaceData.from_json(d).layer_border_ring, 0)
	f.layer_border_ring = 2
	d = f.to_json()
	assert_eq(d.get("layer_border_ring"), 2)
	assert_eq(FaceData.from_json(d).layer_border_ring, 2)


func test_stroke_omitted_when_width_zero() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	var d := f.to_json()
	assert_false(d.has("stroke_width"))
	assert_false(d.has("stroke_color"))
	assert_false(d.has("stroke_align"))
	assert_false(d.has("stroke_join"))
	var f2 := FaceData.from_json(d)
	assert_eq(f2.stroke_width, 0.0)
	assert_eq(f2.stroke_align, FaceData.StrokeAlign.CENTER)
	assert_eq(f2.stroke_join, FaceData.StrokeJoin.MITER)


func test_stroke_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.stroke_width = 1.5
	f.stroke_color = Color.BLUE
	f.stroke_align = FaceData.StrokeAlign.OUTSIDE
	f.stroke_join = FaceData.StrokeJoin.ROUND
	var d := f.to_json()
	assert_eq(d.get("stroke_width"), 1.5)
	var f2 := FaceData.from_json(d)
	assert_eq(f2.stroke_width, 1.5)
	assert_eq(f2.stroke_color, Color.BLUE)
	assert_eq(f2.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(f2.stroke_join, FaceData.StrokeJoin.ROUND)


## CENTER/MITER are the defaults, so a stroke set at exactly those values must still round-trip
## its width/color -- the omit-when-default optimization only applies to align/join, never width.
func test_stroke_at_default_align_and_join_still_round_trips_width() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.stroke_width = 2.0
	var d := f.to_json()
	assert_false(d.has("stroke_align"))
	assert_false(d.has("stroke_join"))
	var f2 := FaceData.from_json(d)
	assert_eq(f2.stroke_width, 2.0)
	assert_eq(f2.stroke_align, FaceData.StrokeAlign.CENTER)
	assert_eq(f2.stroke_join, FaceData.StrokeJoin.MITER)


func test_has_stroke_false_by_default() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	assert_false(f.has_stroke())


func test_has_stroke_true_once_width_and_alpha_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.stroke_width = 1.0
	assert_true(f.has_stroke())


func test_has_stroke_false_when_color_fully_transparent() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.stroke_width = 1.0
	f.stroke_color = Color(0, 0, 0, 0)
	assert_false(f.has_stroke())


func test_dict_without_stroke_key_loads_no_stroke() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_eq(f2.stroke_width, 0.0)
	assert_false(f2.has_stroke())


func test_dict_without_pattern_recipe_key_loads_unlinked() -> void:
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


func test_dict_without_gradient_key_loads_null() -> void:
	var f2 := FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"})
	assert_null(f2.gradient)


func test_tint_kind_flat_by_default() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	assert_eq(f.tint_kind(), FaceData.PaintKind.FLAT)


func test_tint_kind_gradient_once_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	assert_eq(f.tint_kind(), FaceData.PaintKind.GRADIENT)


## Texture is a fully independent overlay now (2026-08-18) -- a face can have both a gradient tint
## AND a linked texture at once, and tint_kind() only ever reports the tint half.
func test_tint_kind_independent_of_texture() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	f.gradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	f.pattern_recipe = 3
	assert_eq(f.tint_kind(), FaceData.PaintKind.GRADIENT)
	assert_true(f.pattern_recipe != -1)


func test_layer_border_omitted_when_unset_and_round_trips_when_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	assert_false(f.to_json().has("layer_border"))
	f.layer_border = true
	var d := f.to_json()
	assert_eq(d.get("layer_border"), true)
	assert_true(FaceData.from_json(d).layer_border)


func test_dict_without_layer_border_key_loads_unset() -> void:
	assert_false(FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"}).layer_border)


func test_part_of_omitted_when_unset_and_round_trips_when_set() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	assert_false(f.to_json().has("part_of"))
	f.part_of = 7
	var d := f.to_json()
	assert_eq(d.get("part_of"), 7)
	assert_eq(FaceData.from_json(d).part_of, 7)
	assert_eq(FaceData.from_json({"loop": [1, 2, 3], "layer": 0, "fill": "ff0000ff"}).part_of, -1)


## A Border's width is 1 cell until a whole-document scale changes it. Written only when it differs,
## so every existing Border (and every asset's content hash) serializes exactly as before.
func test_border_width_is_sparse_and_round_trips() -> void:
	var f := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	f.border_of = 4
	assert_false(f.to_json().has("border_width"))
	assert_eq(FaceData.from_json(f.to_json()).border_width, 1.0)
	f.border_width = 0.25
	assert_eq(FaceData.from_json(f.to_json()).border_width, 0.25)
	var plain := FaceData.new(PackedInt32Array([1, 2, 3]), 0, Color.RED)
	plain.border_width = 0.25  # meaningless off a Border -- never written
	assert_false(plain.to_json().has("border_width"))
