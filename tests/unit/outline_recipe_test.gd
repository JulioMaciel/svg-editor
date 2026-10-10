extends "res://tests/framework/test_case.gd"
## OutlineRecipe: the Layer Outline settings value -- sparse flat JSON (ring 0 keeps its original keys),
## deep copies, value equality (and the geometry-only variant), clamping. See
## .claude/docs/LAYER_OUTLINES.md.


func _busy() -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings[0].width_px = 2.5
	r.rings[0].color = Color.YELLOW
	r.rings.append(OutlineRecipe.Ring.new(1.5, Color.RED))
	r.rings.append(OutlineRecipe.Ring.new(3.0, Color.BLUE))
	r.join = FaceData.OutlineJoin.MITER
	r.gap_fill = OutlineRecipe.GapFill.UP_TO
	r.gap_fill_px = 3.5
	r.cracks = OutlineRecipe.Cracks.UP_TO
	r.cracks_px = 9.0
	r.merge_px = 4.0
	r.min_piece_px2 = 12.0
	r.smoothness = 0.75
	r.band = true
	r.include_sublayers = false
	r.include_outlines = false
	r.include_lines = false
	return r


func test_the_defaults_are_the_plain_five_pixel_round_rim() -> void:
	var r := OutlineRecipe.new()
	assert_eq(r.rings.size(), 1)
	assert_eq(r.rings[0].width_px, 5.0)
	assert_eq(r.rings[0].color, Color("0a0906"))
	assert_eq(r.join, FaceData.OutlineJoin.ROUND)
	assert_eq(r.gap_fill, OutlineRecipe.GapFill.AUTO)
	assert_eq(r.merge_px, 0.0)
	assert_eq(r.min_piece_px2, 0.0)
	assert_true(r.include_sublayers and r.include_outlines and r.include_lines)


func test_defaults_write_nothing() -> void:
	var d := {}
	OutlineRecipe.new().write_json(d)
	assert_true(d.is_empty())


func test_a_default_layer_writes_no_outline_keys() -> void:
	var d := LayerData.new(0, "Arm").to_json()
	for key: String in d:
		assert_false(key.begins_with("outline"), "unexpected key %s" % key)


func test_ring_zero_keeps_the_original_flat_keys() -> void:
	var r := OutlineRecipe.new()
	r.rings[0].width_px = 2.5
	r.rings[0].color = Color.YELLOW
	var d := {}
	r.write_json(d)
	assert_eq(d["outline_width_px"], 2.5)
	assert_eq(d["outline_color"], Color.YELLOW.to_html(true))
	assert_eq(d.size(), 2)


func test_only_extra_rings_write_outline_rings() -> void:
	var r := OutlineRecipe.new()
	var d := {}
	r.write_json(d)
	assert_false(d.has("outline_rings"))
	r.rings.append(OutlineRecipe.Ring.new(1.0, Color.RED))
	r.rings.append(OutlineRecipe.Ring.new(2.0, Color.BLUE))
	r.write_json(d)
	assert_eq((d["outline_rings"] as Array).size(), 2)


func test_every_field_round_trips() -> void:
	var r := _busy()
	var d := {}
	r.write_json(d)
	assert_true(OutlineRecipe.read_json(d).equals(r))


func test_it_survives_a_text_round_trip() -> void:
	var r := _busy()
	var d := {}
	r.write_json(d)
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(d))
	assert_true(OutlineRecipe.read_json(parsed).equals(r))


func test_layer_data_carries_the_recipe_through_json() -> void:
	var l := LayerData.new(3, "Hair")
	l.outline = _busy()
	var l2 := LayerData.from_json(l.to_json())
	assert_true(l2.outline.equals(l.outline))
	assert_false(l2.outline == l.outline)  # a copy, never shared


func test_an_old_document_without_the_keys_loads_the_defaults() -> void:
	var r := OutlineRecipe.read_json({"id": 0, "name": "Arm"})
	assert_true(r.equals(OutlineRecipe.new()))


func test_duplicate_is_deep() -> void:
	var r := _busy()
	var c := r.duplicate()
	assert_true(c.equals(r))
	c.rings[0].width_px = 9.0
	c.rings.pop_back()
	c.join = FaceData.OutlineJoin.BEVEL
	assert_eq(r.rings[0].width_px, 2.5)
	assert_eq(r.rings.size(), 3)
	assert_eq(r.join, FaceData.OutlineJoin.MITER)


func test_equals_sees_every_field() -> void:
	var mutations: Array[Callable] = [
		func(r: OutlineRecipe) -> void: r.rings[0].width_px += 1.0,
		func(r: OutlineRecipe) -> void: r.rings[0].color = Color.WHITE,
		func(r: OutlineRecipe) -> void: r.rings.append(OutlineRecipe.Ring.new()),
		func(r: OutlineRecipe) -> void: r.join = FaceData.OutlineJoin.BEVEL,
		func(r: OutlineRecipe) -> void: r.gap_fill = OutlineRecipe.GapFill.KEEP,
		func(r: OutlineRecipe) -> void: r.gap_fill_px += 1.0,
		func(r: OutlineRecipe) -> void: r.cracks = OutlineRecipe.Cracks.AUTO,
		func(r: OutlineRecipe) -> void: r.cracks_px += 1.0,
		func(r: OutlineRecipe) -> void: r.merge_px = 3.0,
		func(r: OutlineRecipe) -> void: r.min_piece_px2 = 3.0,
		func(r: OutlineRecipe) -> void: r.smoothness = 0.1,
		func(r: OutlineRecipe) -> void: r.band = true,
		func(r: OutlineRecipe) -> void: r.include_sublayers = false,
		func(r: OutlineRecipe) -> void: r.include_outlines = false,
		func(r: OutlineRecipe) -> void: r.include_lines = false,
	]
	for i in mutations.size():
		var r := OutlineRecipe.new()
		mutations[i].call(r)
		assert_false(r.equals(OutlineRecipe.new()), "mutation %d went unnoticed" % i)


func test_geometry_equals_ignores_only_the_ring_colours() -> void:
	var a := _busy()
	var b := a.duplicate()
	b.rings[0].color = Color.WHITE
	b.rings[2].color = Color.GREEN
	assert_true(a.geometry_equals(b))
	assert_false(a.equals(b))
	b.rings[1].width_px += 0.5
	assert_false(a.geometry_equals(b))
	var c := a.duplicate()
	c.merge_px = 1.0
	assert_false(a.geometry_equals(c))
	assert_false(a.geometry_equals(null))


func test_normalized_clamps_every_value() -> void:
	var r := OutlineRecipe.new()
	r.rings[0].width_px = 99.0
	r.rings.append(OutlineRecipe.Ring.new(0.0, Color.RED))
	r.join = 42
	r.gap_fill = -3
	r.gap_fill_px = 500.0
	r.cracks = 9
	r.cracks_px = 500.0
	r.merge_px = -1.0
	r.min_piece_px2 = 1.0e9
	r.smoothness = 3.0
	var n := r.normalized()
	assert_eq(n.rings[0].width_px, OutlineRecipe.MAX_WIDTH_PX)
	assert_eq(n.rings[1].width_px, OutlineRecipe.MIN_WIDTH_PX)
	assert_eq(n.rings[1].color, Color.RED)
	assert_eq(n.join, OutlineRecipe.DEFAULT_JOIN)
	assert_eq(n.gap_fill, OutlineRecipe.GapFill.AUTO)
	assert_eq(n.gap_fill_px, OutlineRecipe.MAX_GAP_FILL_PX)
	assert_eq(n.cracks, OutlineRecipe.Cracks.OFF)
	assert_eq(n.cracks_px, OutlineRecipe.MAX_CRACKS_PX)
	assert_eq(n.merge_px, 0.0)
	assert_eq(n.min_piece_px2, OutlineRecipe.MAX_MIN_PIECE_PX2)
	assert_eq(n.smoothness, 1.0)
	assert_eq(r.rings[0].width_px, 99.0)  # the original is untouched


func test_normalized_keeps_between_one_and_max_rings() -> void:
	var r := OutlineRecipe.new()
	for i in 9:
		r.rings.append(OutlineRecipe.Ring.new())
	assert_eq(r.normalized().rings.size(), OutlineRecipe.MAX_RINGS)
	r.rings.clear()
	assert_eq(r.normalized().rings.size(), 1)


func test_a_legal_recipe_normalizes_to_itself() -> void:
	var r := _busy()
	assert_true(r.normalized().equals(r))


func test_summary_names_the_widths_and_a_non_default_corner() -> void:
	var r := OutlineRecipe.new()
	assert_eq(r.summary(), "5 px")
	r.rings[0].width_px = 2.5
	assert_eq(r.summary(), "2.5 px")
	r.rings.append(OutlineRecipe.Ring.new(1.0, Color.RED))
	assert_eq(r.summary(), "2.5 + 1 px")
	r.join = FaceData.OutlineJoin.MITER
	assert_eq(r.summary(), "2.5 + 1 px, miter")
	r.join = FaceData.OutlineJoin.BEVEL
	assert_eq(r.summary(), "2.5 + 1 px, bevel")
	r.join = FaceData.OutlineJoin.ROUND
	assert_eq(r.summary(), "2.5 + 1 px")
	r.cracks = OutlineRecipe.Cracks.AUTO
	assert_eq(r.summary(), "2.5 + 1 px, cracks sealed")


func test_cracks_are_off_by_default_and_write_only_when_set() -> void:
	var r := OutlineRecipe.new()
	assert_eq(r.cracks, OutlineRecipe.Cracks.OFF)
	assert_eq(r.cracks_px, OutlineRecipe.DEFAULT_CRACKS_PX)
	var d := {}
	r.write_json(d)
	assert_false(d.has("outline_cracks"))
	assert_false(d.has("outline_cracks_px"))
	r.cracks = OutlineRecipe.Cracks.AUTO
	r.write_json(d)
	assert_eq(d["outline_cracks"], OutlineRecipe.Cracks.AUTO)
	assert_false(d.has("outline_cracks_px"))
	assert_eq(OutlineRecipe.read_json(d).cracks, OutlineRecipe.Cracks.AUTO)


func test_band_is_off_by_default_and_writes_only_when_set() -> void:
	var r := OutlineRecipe.new()
	assert_false(r.band)
	var d := {}
	r.write_json(d)
	assert_false(d.has("outline_band"))
	r.band = true
	r.write_json(d)
	assert_true(bool(d["outline_band"]))
	assert_true(OutlineRecipe.read_json(d).band)
	assert_true(r.duplicate().band)
	assert_true(r.normalized().band)
	assert_true(r.summary().ends_with(", band"))
	assert_false(r.geometry_equals(OutlineRecipe.new()))
