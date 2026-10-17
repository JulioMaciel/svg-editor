extends "res://tests/framework/test_case.gd"
## ShapeNaming (split out of topology_ops_test.gd).


func test_opposite_directional_name_swaps_left_and_right_words() -> void:
	assert_eq(ShapeNaming.opposite_directional_name("left"), "right")
	assert_eq(ShapeNaming.opposite_directional_name("Left"), "Right")
	assert_eq(ShapeNaming.opposite_directional_name("LEFT"), "RIGHT")
	assert_eq(ShapeNaming.opposite_directional_name("right arm"), "left arm")
	assert_eq(ShapeNaming.opposite_directional_name("Arm Right"), "Arm Left")


func test_opposite_directional_name_swaps_isolated_l_and_r_letters() -> void:
	assert_eq(ShapeNaming.opposite_directional_name("eye L"), "eye R")
	assert_eq(ShapeNaming.opposite_directional_name("eye R"), "eye L")
	assert_eq(ShapeNaming.opposite_directional_name("eye l"), "eye r")
	assert_eq(ShapeNaming.opposite_directional_name("eye_L"), "eye_R")
	assert_eq(ShapeNaming.opposite_directional_name("L_eye"), "R_eye")
	assert_eq(ShapeNaming.opposite_directional_name("R"), "L")


func test_opposite_directional_name_ignores_run_together_letters() -> void:
	assert_eq(ShapeNaming.opposite_directional_name("leftover"), "")
	assert_eq(ShapeNaming.opposite_directional_name("Real"), "")
	assert_eq(ShapeNaming.opposite_directional_name("Really"), "")
	assert_eq(ShapeNaming.opposite_directional_name("eyeL"), "")
	assert_eq(ShapeNaming.opposite_directional_name("torso"), "")


func test_opposite_side_h_swaps_left_and_right_and_passes_through_empty_and_center() -> void:
	assert_eq(ShapeNaming.opposite_side_h("left"), "right")
	assert_eq(ShapeNaming.opposite_side_h("right"), "left")
	assert_eq(ShapeNaming.opposite_side_h(""), "")
	assert_eq(ShapeNaming.opposite_side_h("center"), "center")


func test_opposite_side_v_swaps_top_and_bottom_and_passes_through_empty_and_center() -> void:
	assert_eq(ShapeNaming.opposite_side_v("top"), "bottom")
	assert_eq(ShapeNaming.opposite_side_v("bottom"), "top")
	assert_eq(ShapeNaming.opposite_side_v(""), "")
	assert_eq(ShapeNaming.opposite_side_v("center"), "center")


func test_opposite_side_r_swaps_inner_and_outer_and_passes_through_empty() -> void:
	assert_eq(ShapeNaming.opposite_side_r("inner"), "outer")
	assert_eq(ShapeNaming.opposite_side_r("outer"), "inner")
	assert_eq(ShapeNaming.opposite_side_r(""), "")


## --- shape_uses_parent_name / parent_name_conflict / layer_force_children_names_conflicts ------


func test_shape_uses_parent_name_false_when_untagged_even_with_flag_on() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_use_parent_name(fid, true)
	assert_false(ShapeNaming.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_shape_uses_parent_name_true_when_tagged_and_own_flag_set() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.faces.set_use_parent_name(fid, true)
	assert_true(ShapeNaming.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_shape_uses_parent_name_true_when_tagged_and_layer_force_only() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.layers.set_force_children_names(layer, true)
	assert_true(ShapeNaming.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_parent_name_conflict_finds_matching_sibling_using_the_pattern() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	assert_eq(ShapeNaming.parent_name_conflict(doc, layer, b, "left", "", ""), a)


func test_parent_name_conflict_ignores_non_matching_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	assert_eq(ShapeNaming.parent_name_conflict(doc, layer, b, "right", "", ""), -1)


func test_parent_name_conflict_untagged_candidate_never_conflicts() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_use_parent_name(a, true)
	assert_eq(ShapeNaming.parent_name_conflict(doc, layer, b, "", "", ""), -1)


func test_parent_name_conflict_ignores_sibling_not_using_the_pattern() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")  # tagged but use_parent_name never set, and layer isn't forcing
	assert_eq(ShapeNaming.parent_name_conflict(doc, layer, b, "left", "", ""), -1)


func test_layer_force_children_names_conflicts_false_for_untagged_children() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_false(ShapeNaming.layer_force_children_names_conflicts(doc, layer))


func test_layer_force_children_names_conflicts_true_for_identical_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_side(b, "left")
	assert_true(ShapeNaming.layer_force_children_names_conflicts(doc, layer))


func test_layer_force_children_names_conflicts_false_for_different_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_side(b, "right")
	assert_false(ShapeNaming.layer_force_children_names_conflicts(doc, layer))


func test_unique_child_name_returns_base_when_free() -> void:
	assert_eq(ShapeNaming.unique_child_name(PackedStringArray(), "Wing"), "Wing")


func test_unique_child_name_suffixes_on_collision() -> void:
	var taken := PackedStringArray(["Wing"])
	assert_eq(ShapeNaming.unique_child_name(taken, "Wing"), "Wing_2")


func test_unique_child_name_fills_gap_rather_than_always_incrementing_past_highest() -> void:
	var taken := PackedStringArray(["Wing", "Wing_2", "Wing_4"])
	assert_eq(ShapeNaming.unique_child_name(taken, "Wing"), "Wing_3")


func test_dedupe_layer_sibling_name_suffixes_matching_untagged_sibling() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "ear")
	var b := doc.layers.add("ear")
	var fixed := ShapeNaming.dedupe_layer_sibling_name(doc, -1, b, doc.layers.get_layer(b).name)
	assert_eq(fixed, "ear_2")


func test_dedupe_layer_sibling_name_ignores_differently_tagged_sibling() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "eye")
	doc.layers.set_side(a, "left")
	var b := doc.layers.add("eye")
	doc.layers.set_side(b, "right")
	var fixed := ShapeNaming.dedupe_layer_sibling_name(doc, -1, b, doc.layers.get_layer(b).name, "right")
	assert_eq(fixed, "eye")  # distinguished by badge, not text -- the intentional directional pair


func test_dedupe_layer_sibling_name_scopes_sub_layers_to_their_own_parent() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	doc.layers.rename(top, "head")  # top-level layer named "head" too -- different scope entirely
	var sub := doc.layers.add_sub_layer(top, "head")
	var fixed := ShapeNaming.dedupe_layer_sibling_name(doc, top, sub, doc.layers.get_layer(sub).name)
	assert_eq(fixed, "head")  # a sub-layer's siblings are the parent's OTHER children, not the parent itself


func test_dedupe_shape_sibling_name_suffixes_matching_sibling_in_same_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(5, 0), 2, layer, Color.RED)
	doc.faces.get_face(a).name = "Wing"
	var fixed := ShapeNaming.dedupe_shape_sibling_name(doc, layer, b, "Wing")
	assert_eq(fixed, "Wing_2")


func test_dedupe_shape_sibling_name_skips_parent_name_pattern_sibling() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(5, 0), 2, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	doc.faces.get_face(a).name = "Wing"
	var fixed := ShapeNaming.dedupe_shape_sibling_name(doc, layer, b, "Wing")
	assert_eq(fixed, "Wing")
