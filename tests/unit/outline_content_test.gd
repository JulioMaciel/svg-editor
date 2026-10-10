extends "res://tests/framework/test_case.gd"
## OutlineContent: what a Layer Outline wraps -- the family, the source toggles, hidden / outline-member
## art, and the two reshapes of the art union (`close` = merge distance, `drop_small` = minimum piece
## size). See .claude/docs/LAYER_OUTLINES.md.


const Fx := preload("res://tests/framework/holes_fixture.gd")


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var corners: Array[Vector2] = [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _region(x0: float, y0: float, x1: float, y1: float) -> Dictionary:
	return RegionBool.make(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]))


func _box(regions: Array[Dictionary]) -> Rect2:
	var box := Rect2()
	for i in regions.size():
		var b := RegionBool.bbox(regions[i]["outer"])
		box = b if i == 0 else box.merge(b)
	return box


func _area(regions: Array[Dictionary]) -> float:
	var a := 0.0
	for r in regions:
		a += RegionBool.net_area(r)
	return a


func _line(doc: AssetDocument, layer: int) -> int:
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).outline_width = 1.0
	return lid


# --- family / content -------------------------------------------------------------

func test_the_family_is_the_layer_plus_its_visible_sub_layers() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	var hidden := doc.layers.add_sub_layer(parent, "hidden")
	doc.layers.get_layer(hidden).visible = false
	assert_eq(OutlineContent.family(doc, parent, OutlineRecipe.new()), [parent, kid] as Array[int])


func test_the_family_is_just_the_layer_when_sub_layers_are_off() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	doc.layers.add_sub_layer(parent, "kid")
	var r := OutlineRecipe.new()
	r.include_sublayers = false
	assert_eq(OutlineContent.family(doc, parent, r), [parent] as Array[int])


func test_a_hidden_a_degenerate_or_an_outline_face_is_not_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var shown := _rect(doc, layer, 0, 0, 2, 2)
	var hidden := _rect(doc, layer, 4, 0, 6, 2)
	doc.faces.get_face(hidden).hidden = true
	var outline := _rect(doc, layer, 8, 0, 10, 2)
	doc.faces.get_face(outline).layer_outline = true
	assert_true(OutlineContent.is_content_face(doc, doc.faces.get_face(shown)))
	assert_false(OutlineContent.is_content_face(doc, doc.faces.get_face(hidden)))
	assert_false(OutlineContent.is_content_face(doc, doc.faces.get_face(outline)))
	assert_false(OutlineContent.is_content_face(doc, null))


func test_a_part_of_an_outline_shape_is_not_content_either() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var primary := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.get_face(primary).layer_outline = true
	var part := _rect(doc, layer, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	assert_false(OutlineContent.is_content_face(doc, doc.faces.get_face(part)))


func test_has_content_honours_the_line_toggle() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_line(doc, layer)
	var r := OutlineRecipe.new()
	assert_true(OutlineContent.has_content(doc, layer, r))
	r.include_lines = false
	assert_false(OutlineContent.has_content(doc, layer, r))
	_rect(doc, layer, 0, 0, 2, 2)
	assert_true(OutlineContent.has_content(doc, layer, r))  # a face still counts


func test_has_content_honours_the_sub_layer_toggle() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, kid, 0, 0, 2, 2)
	var r := OutlineRecipe.new()
	assert_true(OutlineContent.has_content(doc, parent, r))
	r.include_sublayers = false
	assert_false(OutlineContent.has_content(doc, parent, r))


func test_regions_add_an_outline_band_only_while_outlines_are_included() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_outline(art, 0.5, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	var r := OutlineRecipe.new()
	var with_outline := _box(RegionBool.union(OutlineContent.collect(doc, layer, r, 0.01)))
	assert_lt(with_outline.position.x, -0.45)
	r.include_outlines = false
	var without := _box(RegionBool.union(OutlineContent.collect(doc, layer, r, 0.01)))
	assert_lt(absf(without.position.x), 0.001)
	assert_lt(absf(without.end.x - 2.0), 0.001)


func _net(regions: Array[Dictionary]) -> float:
	var a := 0.0
	for r in regions:
		a += RegionBool.net_area(r)
	return a


func test_a_holed_face_outline_is_wrapped_at_its_hole_rim_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 8, 3)  # 8x8 with a 2x2 hole
	doc.faces.set_outline(d["face"], 0.5, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	var r := OutlineRecipe.new()
	var art := RegionBool.union(OutlineContent.collect(doc, layer, r, 0.01))
	assert_eq(art.size(), 1)
	assert_eq((art[0]["holes"] as Array).size(), 1)
	assert_lt(absf(_net(art) - 80.0), 0.01)  # 9x9 outside, the hole shrunk to 1x1
	r.include_outlines = false
	assert_lt(absf(_net(RegionBool.union(OutlineContent.collect(doc, layer, r, 0.01))) - 60.0), 0.01)


func test_a_holed_face_with_an_inside_outline_wraps_only_its_fill() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 8, 3)
	doc.faces.set_outline(d["face"], 0.5, Color.BLACK, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	var art := RegionBool.union(OutlineContent.collect(doc, layer, OutlineRecipe.new(), 0.01))
	assert_lt(absf(_net(art) - 60.0), 0.01)


func test_regions_include_a_line_only_while_lines_are_included() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_line(doc, layer)
	var r := OutlineRecipe.new()
	assert_eq(OutlineContent.collect(doc, layer, r, 0.01).size(), 1)
	r.include_lines = false
	assert_true(OutlineContent.collect(doc, layer, r, 0.01).is_empty())


func test_regions_skip_sub_layers_when_they_are_off() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, parent, 0, 0, 2, 2)
	_rect(doc, kid, 10, 0, 12, 2)
	var r := OutlineRecipe.new()
	assert_eq(OutlineContent.collect(doc, parent, r, 0.01).size(), 2)
	r.include_sublayers = false
	assert_eq(OutlineContent.collect(doc, parent, r, 0.01).size(), 1)


# --- exclusion --------------------------------------------------------------------

func test_an_excluded_shape_is_not_content_and_its_parts_follow_the_primary() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var primary := _rect(doc, layer, 0, 0, 2, 2)
	var part := _rect(doc, layer, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	var other := _rect(doc, layer, 10, 0, 12, 2)
	doc.faces.set_layer_outline_excluded(primary, true)
	assert_true(OutlineContent.is_excluded(doc, doc.faces.get_face(primary)))
	assert_true(OutlineContent.is_excluded(doc, doc.faces.get_face(part)))  # read through the primary
	assert_false(OutlineContent.is_excluded(doc, doc.faces.get_face(other)))
	assert_false(OutlineContent.is_excluded(doc, null))
	assert_false(OutlineContent.is_content_face(doc, doc.faces.get_face(part)))
	assert_eq(OutlineContent.collect(doc, layer, OutlineRecipe.new(), 0.01).size(), 1)  # just `other`


func test_excluded_shapes_lists_flagged_primaries_of_the_family_only() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	var primary := _rect(doc, parent, 0, 0, 2, 2)
	var part := _rect(doc, parent, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	var kid_shape := _rect(doc, kid, 10, 0, 12, 2)
	var plain := _rect(doc, parent, 20, 0, 22, 2)
	doc.faces.set_layer_outline_excluded(primary, true)
	doc.faces.set_layer_outline_excluded(part, true)  # a part never counts on its own: its primary speaks for it
	doc.faces.set_layer_outline_excluded(kid_shape, true)
	var r := OutlineRecipe.new()
	var found: Array[int] = OutlineContent.excluded_shapes(doc, parent, r)
	assert_eq(found.size(), 2)
	assert_true(found.has(primary))
	assert_true(found.has(kid_shape))
	assert_false(found.has(plain))
	r.include_sublayers = false
	assert_eq(OutlineContent.excluded_shapes(doc, parent, r), [primary] as Array[int])


func test_stats_counts_regions_and_sampled_points_without_the_excluded_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var r := OutlineRecipe.new()
	assert_eq(OutlineContent.stats(doc, layer, r, 0.01), Vector2i.ZERO)
	_rect(doc, layer, 0, 0, 2, 2)
	var skipped := _rect(doc, layer, 10, 0, 12, 2)
	assert_eq(OutlineContent.stats(doc, layer, r, 0.01), Vector2i(2, 8))  # two squares, four corners each
	doc.faces.set_layer_outline_excluded(skipped, true)
	assert_eq(OutlineContent.stats(doc, layer, r, 0.01), Vector2i(1, 4))


func test_only_excluded_tells_excluded_art_from_an_empty_layer() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var r := OutlineRecipe.new()
	assert_false(OutlineContent.only_excluded(doc, layer, r))  # nothing at all
	var art := _rect(doc, layer, 0, 0, 2, 2)
	assert_false(OutlineContent.only_excluded(doc, layer, r))  # art the outline would wrap
	doc.faces.set_layer_outline_excluded(art, true)
	assert_true(OutlineContent.only_excluded(doc, layer, r))
	assert_false(OutlineContent.has_content(doc, layer, r))


# --- close (merge distance) -------------------------------------------------------

func test_a_zero_radius_close_is_the_identity() -> void:
	var regions: Array[Dictionary] = [_region(0, 0, 2, 2), _region(2.5, 0, 4.5, 2)]
	assert_eq(OutlineContent.close(regions, 0.0).size(), 2)
	assert_eq(OutlineContent.close(regions, 0.0), regions)


func test_close_fuses_pieces_closer_than_twice_the_radius_and_fills_the_bridge() -> void:
	var regions: Array[Dictionary] = [_region(0, 0, 2, 2), _region(2.5, 0, 4.5, 2)]  # a 0.5 gap
	var fused := OutlineContent.close(regions, 0.3)
	assert_eq(fused.size(), 1)
	assert_true(Geometry2D.is_point_in_polygon(Vector2(2.25, 1.0), fused[0]["outer"]), "the gap is filled solid")
	assert_eq(OutlineContent.close(regions, 0.2).size(), 2)  # 0.4 < 0.5: still apart


func test_close_fills_a_notch_narrower_than_twice_the_radius() -> void:
	var regions: Array[Dictionary] = [_region(0, 0, 2.1, 1), _region(2.2, 0, 4, 1), _region(0, 1, 4, 2)]
	var union := RegionBool.union(regions)
	var closed := OutlineContent.close(union, 0.1)
	assert_eq(closed.size(), 1)
	assert_gt(_area(closed) - _area(union), 0.07)  # the 0.1 x 1 notch is now solid
	assert_lt(_area(closed) - _area(union), 0.13)


func test_close_leaves_a_lone_rectangle_as_it_was() -> void:
	var regions: Array[Dictionary] = [_region(0, 0, 4, 2)]
	var closed := OutlineContent.close(regions, 0.4)
	assert_eq(closed.size(), 1)
	assert_lt(absf(_area(closed) - 8.0), 0.2)  # Clipper's own 0.01 integer grid, not the close
	var box := _box(closed)
	assert_lt(absf(box.position.x), 0.02)
	assert_lt(absf(box.end.x - 4.0), 0.02)


func test_close_keeps_an_enclosed_gap_wider_than_twice_the_radius() -> void:
	var regions: Array[Dictionary] = [_region(0, 0, 6, 2), _region(0, 4, 6, 6), _region(0, 2, 2, 4), _region(4, 2, 6, 4)]
	var closed := OutlineContent.close(RegionBool.union(regions), 0.3)
	assert_eq(closed.size(), 1)
	assert_eq((closed[0]["holes"] as Array).size(), 1)
	assert_lt(absf(RegionBool.net_area(closed[0]) - 32.0), 0.3)  # 36 - the 2x2 gap, give or take Clipper's grid


func test_close_fills_an_enclosed_gap_narrower_than_twice_the_radius() -> void:
	# Four bars framing a 0.4 x 0.4 gap.
	var frame: Array[Dictionary] = [_region(0, 0, 3, 1.3), _region(0, 1.7, 3, 3), _region(0, 1.3, 1.3, 1.7), _region(1.7, 1.3, 3, 1.7)]
	var union := RegionBool.union(frame)
	assert_eq(union.size(), 1)
	assert_eq((union[0]["holes"] as Array).size(), 1)
	var filled := OutlineContent.close(union, 0.25)  # 0.4 < 2 x 0.25: the gap fills
	assert_eq(filled.size(), 1)
	assert_eq((filled[0]["holes"] as Array).size(), 0)
	var kept := OutlineContent.close(union, 0.15)  # 0.4 > 2 x 0.15: it stays
	assert_eq(kept.size(), 1)
	assert_eq((kept[0]["holes"] as Array).size(), 1)


# --- drop_small (minimum piece size) ----------------------------------------------

func test_drop_small_filters_by_net_area() -> void:
	var big := _region(0, 0, 2, 2)
	var speck := _region(5, 5, 5.5, 5.5)
	var regions: Array[Dictionary] = [big, speck]
	assert_eq(OutlineContent.drop_small(regions, 1.0), [big] as Array[Dictionary])
	assert_eq(OutlineContent.drop_small(regions, 0.0), regions)
	assert_true(OutlineContent.drop_small(regions, 100.0).is_empty())


func test_drop_small_counts_the_net_area_of_a_holed_region() -> void:
	var holes: Array[PackedVector2Array] = [PackedVector2Array([Vector2(1, 1), Vector2(3, 1), Vector2(3, 3), Vector2(1, 3)])]
	var ring := RegionBool.make(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]), holes)
	var regions: Array[Dictionary] = [ring]  # 16 - 4 = 12
	assert_eq(OutlineContent.drop_small(regions, 11.0).size(), 1)
	assert_eq(OutlineContent.drop_small(regions, 13.0).size(), 0)


# --- scope ------------------------------------------------------------------------

func test_scope_counts_shapes_and_lines_per_layer_that_holds_art() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	var empty_kid := doc.layers.add_sub_layer(parent, "empty")
	_rect(doc, parent, 0, 0, 2, 2)
	_rect(doc, kid, 10, 0, 12, 2)
	_rect(doc, kid, 20, 0, 22, 2)
	_line(doc, kid)
	var s := OutlineContent.scope(doc, parent, OutlineRecipe.new())
	assert_eq(s["shapes"], 3)
	assert_eq(s["lines"], 1)
	var names: Array[String] = s["layers"]
	assert_eq(names, [doc.layers.get_layer(parent).name, "kid"] as Array[String])  # the empty sub-layer is not listed
	assert_false(names.has(doc.layers.get_layer(empty_kid).name))


func test_scope_counts_a_compound_once_and_skips_hidden_excluded_and_outline_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var primary := _rect(doc, layer, 0, 0, 2, 2)
	var part := _rect(doc, layer, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	var hidden := _rect(doc, layer, 10, 0, 12, 2)
	doc.faces.get_face(hidden).hidden = true
	var excluded := _rect(doc, layer, 20, 0, 22, 2)
	doc.faces.set_layer_outline_excluded(excluded, true)
	var rim := _rect(doc, layer, 30, 0, 32, 2)
	doc.faces.get_face(rim).layer_outline = true
	_rect(doc, layer, 40, 0, 42, 2)
	var s := OutlineContent.scope(doc, layer, OutlineRecipe.new())
	assert_eq(s["shapes"], 2)  # the compound (once) and the plain one


func test_scope_follows_the_source_toggles() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, kid, 0, 0, 2, 2)
	_line(doc, parent)
	var r := OutlineRecipe.new()
	r.include_sublayers = false
	r.include_lines = false
	var s := OutlineContent.scope(doc, parent, r)
	assert_eq(s["shapes"], 0)
	assert_eq(s["lines"], 0)
	assert_empty(s["layers"])
	r.include_lines = true
	assert_eq(OutlineContent.scope(doc, parent, r)["lines"], 1)
	r.include_sublayers = true
	assert_eq(OutlineContent.scope(doc, parent, r)["shapes"], 1)
