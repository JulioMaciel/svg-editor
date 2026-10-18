extends "res://tests/framework/test_case.gd"
## LayerEditOps (split out of topology_ops_test.gd).


func test_move_shape_to_layer_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	assert_true(LayerEditOps.move_shape_to_layer(doc, fid, target))
	assert_eq(doc.faces.get_face(fid).layer, target)
	for eid in boundary:
		assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_shape_to_layer_noop_when_already_on_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	assert_false(LayerEditOps.move_shape_to_layer(doc, fid, base))


## move_layer_to_parent is a thin wrapper over LayerStore.set_parent (see its own tests in
## layer_store_test.gd for the full refusal list) -- just checks the delegation.
func test_move_layer_to_parent_reparents_a_top_level_layer() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	assert_true(LayerEditOps.move_layer_to_parent(doc, b, a))
	assert_eq(doc.layers.get_layer(b).parent_id, a)


func test_move_layer_to_parent_refuses_a_sub_layer_destination() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a)
	var b := doc.layers.add("B")
	assert_false(LayerEditOps.move_layer_to_parent(doc, b, sub))


## A "Group" is a sub-layer (see CLAUDE.md "Groups are sub-layers") -- moving one member out of it
## is just an ordinary move_shape_to_layer call, no group bookkeeping to clear anymore.
func test_move_shape_to_layer_moves_a_member_out_of_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, base, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, base, Color.BLUE)
	var sub_id := LayerEditOps.create_group(doc, base, [fid_a, fid_b], "")
	LayerEditOps.move_shape_to_layer(doc, fid_a, target)
	assert_eq(doc.faces.get_face(fid_a).layer, target)
	# the OTHER member stays on the group's own sub-layer
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


func test_set_shape_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	LayerEditOps.set_shape_name(doc, fid, "Body")
	assert_eq(doc.faces.get_face(fid).name, "Body")


func test_mapped_new_seed_finds_the_duplicate_of_a_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyQueries.shape_component(doc, fid)
	var blob := ClipboardOps.copy_component(doc, comp)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	assert_eq(LayerEditOps.mapped_new_seed(fid, comp, new_ids), int(new_ids["faces"][0]))


func test_mapped_new_seed_returns_negative_one_when_seed_not_in_comp() -> void:
	assert_eq(LayerEditOps.mapped_new_seed(999, {}, {}), -1)


func test_duplicate_layer_places_new_layer_directly_above_source() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var new_id := LayerEditOps.duplicate_layer(doc, base)
	assert_ne(new_id, -1)
	assert_eq(doc.layers.order(), [base, new_id, top])
	assert_eq(doc.layers.get_layer(new_id).name, doc.layers.get_layer(base).name + " copy")


## Duplicating a sub-layer keeps the copy a sub-layer of the SAME parent -- never promoted to
## top-level. Does not duplicate a top-level layer's own sub-layers, only its direct shapes.
func test_duplicate_layer_on_a_sub_layer_preserves_parent() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent, "Sub")
	var new_id := LayerEditOps.duplicate_layer(doc, sub)
	assert_ne(new_id, -1)
	assert_eq(doc.layers.get_layer(new_id).parent_id, parent)
	assert_true(doc.layers.is_sub_layer(new_id))


func test_duplicate_layer_clones_vertices_independently() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	var orig_loop := doc.faces.get_face(fid).loop
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	assert_eq(new_loop.size(), orig_loop.size())
	for i in orig_loop.size():
		assert_ne(int(orig_loop[i]), int(new_loop[i]))  # cloned vertices, not shared
	doc.vertices.set_pos(int(new_loop[0]), Vector2(31, 31))
	assert_ne(doc.vertices.get_pos(int(new_loop[0])), doc.vertices.get_pos(int(orig_loop[0])))


func test_duplicate_layer_clones_curve_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, 2)
	e.cp2 = Vector2(3, 4)
	e.extra_cp1 = [Vector2(5, 6)]
	e.extra_cp2 = [Vector2(7, 8)]
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var ne := doc.edges.get_edge(new_eid)
	assert_eq(ne.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(ne.cp1, Vector2(1, 2))
	assert_eq(ne.cp2, Vector2(3, 4))
	assert_eq(ne.extra_cp1, [Vector2(5, 6)])
	assert_eq(ne.extra_cp2, [Vector2(7, 8)])


## Regression: duplicate_layer used to drop each cloned edge/face's own custom Layers-panel
## shape-row name (falling back to the auto "Shape N" label on the copy).
func test_duplicate_layer_copies_shape_names() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	doc.edges.get_edge(eid).name = "Custom Edge"
	var fid := doc.faces.add(PackedInt32Array([
		doc.vertices.add(Vector2i(0, 4)),
		doc.vertices.add(Vector2i(4, 4)),
		doc.vertices.add(Vector2i(2, 8)),
	]), layer, Color.RED)
	doc.faces.get_face(fid).name = "Custom Shape"
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	assert_eq(doc.edges.get_edge(new_eid).name, "Custom Edge")
	assert_eq(doc.faces.get_face(new_fid).name, "Custom Shape")


## Regression: a layer named with a lone directional cue gets the opposite term (not "<name> copy")
## and its whole duplicated geometry flipped horizontally in place. See CLAUDE.md "Directional
## duplicate naming". Uses the same known-good hexagon + expected-flip numbers as
## test_flip_shape_horizontal_reflects_positions_in_place.
func test_duplicate_layer_directional_name_flips_geometry_and_renames() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("eye L")
	var v_top := doc.vertices.add(Vector2i(5, 0))
	var v_ur := doc.vertices.add(Vector2i(10, 3))
	var v_lr := doc.vertices.add(Vector2i(10, 7))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	g.p0 = Vector2(2, 5)
	g.p1 = Vector2(8, 5)
	doc.faces.set_gradient(fid, g)

	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "eye R")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	assert_eq(new_loop.size(), loop.size())
	# same axis2 = 10 as the vertex/gradient assertions below -- the gradient axis must land exactly
	# where the mirrored shape now sits, not where the original's axis was
	var new_gradient := doc.faces.get_face(new_fid).gradient
	assert_not_null(new_gradient)
	assert_eq(new_gradient.p0, Vector2(8, 5))
	assert_eq(new_gradient.p1, Vector2(2, 5))
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox x range is 0..10 -> axis2 = 10, so each original (x, y) mirrors to (10 - x, y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, op.y)))


func test_duplicate_layer_explicit_side_tag_flips_geometry_keeps_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("eye")
	doc.layers.set_side(layer, "left")
	var v_left := doc.vertices.add(Vector2i(0, 0))
	var v_right := doc.vertices.add(Vector2i(10, 0))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_left, v_right, v_bottom])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "eye")  # name untouched -- icon carries the distinction
	assert_eq(doc.layers.get_side(new_id), "right")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox x range 0..10 -> axis2 = 10, so each original (x, y) mirrors to (10 - x, y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, op.y)))


## An explicit tag takes priority over old name text -- the copy's tag/geometry swap fires even
## though the name itself has no directional word to match.
func test_duplicate_layer_explicit_side_tag_ignores_untagged_side_in_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Wing")
	doc.layers.set_side(layer, "right")
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "Wing")
	assert_eq(doc.layers.get_side(new_id), "left")


func test_duplicate_layer_untagged_falls_back_to_plain_copy_suffix() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Wing")
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "Wing copy")
	assert_eq(doc.layers.get_side(new_id), "")


## Top/Bottom mirrors Left/Right's behavior exactly, on the vertical axis: opposite tag + a
## vertical (not horizontal) flip.
func test_duplicate_layer_side_v_tag_flips_geometry_vertically() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("roof")
	doc.layers.set_side_v(layer, "top")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "roof")
	assert_eq(doc.layers.get_side_v(new_id), "bottom")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox y range 0..10 -> axis2 = 10, so each original (x, y) mirrors to (x, 10 - y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(op.x, 10 - op.y)))


## Inner/Outer swaps the tag on duplicate but never flips -- no mirror axis makes sense for it.
func test_duplicate_layer_side_r_tag_swaps_without_flipping() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("wall")
	doc.layers.set_side_r(layer, "inner")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side_r(new_id), "outer")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# not flipped -- original positions carry straight over, just at new vertex ids
	for v in loop:
		assert_true(new_positions.has(doc.vertices.get_pos(int(v))))


## Center maps to itself on both axes it applies to, and never flips.
func test_duplicate_layer_center_tag_maps_to_itself_without_flipping() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("belt")
	doc.layers.set_side(layer, "center")
	doc.layers.set_side_v(layer, "center")
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side(new_id), "center")
	assert_eq(doc.layers.get_side_v(new_id), "center")


## A layer tagged on both the horizontal AND vertical axis at once (e.g. "top-left") flips on
## BOTH axes independently, producing a diagonally-mirrored copy (e.g. "bottom-right").
func test_duplicate_layer_combined_h_and_v_tags_flip_both_axes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("corner")
	doc.layers.set_side(layer, "left")
	doc.layers.set_side_v(layer, "top")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side(new_id), "right")
	assert_eq(doc.layers.get_side_v(new_id), "bottom")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox 0..10 on both axes -> each original (x, y) mirrors to (10 - x, 10 - y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, 10 - op.y)))


func test_duplicate_layer_deep_copies_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_gradient := doc.faces.get_face(new_fid).gradient
	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.BLUE
	assert_ne(doc.faces.get_face(fid).gradient.stops[0].color, Color.BLUE)


func test_duplicate_layer_carries_the_whole_painted_outline() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_outline(fid, 1.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.BEVEL)
	var new_id := LayerEditOps.duplicate_layer(doc, layer)
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var nf := doc.faces.get_face(new_fid)
	assert_eq(nf.outline_width, 1.5)
	assert_eq(nf.outline_color, Color.BLUE)
	assert_eq(nf.outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(nf.outline_join, FaceData.OutlineJoin.BEVEL)


func test_duplicate_layer_missing_returns_negative_one() -> void:
	var doc := AssetDocument.new()
	assert_eq(LayerEditOps.duplicate_layer(doc, 999), -1)


func test_merge_layer_down_reassigns_and_removes_source() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, top)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), top, Color.GREEN)
	assert_true(LayerEditOps.merge_layer_down(doc, top))
	assert_false(doc.layers.has(top))
	assert_eq(doc.edges.get_edge(eid).layer, base)
	assert_eq(doc.faces.get_face(fid).layer, base)


func test_merge_layer_down_noop_on_bottom_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	assert_false(LayerEditOps.merge_layer_down(doc, base))
	assert_true(doc.layers.has(base))


func test_move_selection_to_layer_reassigns_edges_and_faces_and_skips_vertices() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, base)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), base, Color.GREEN)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)
	sel.add(SelectionModel.Kind.FACE, fid)
	sel.add(SelectionModel.Kind.VERTEX, v1)
	LayerEditOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.edges.get_edge(eid).layer, target)
	assert_eq(doc.faces.get_face(fid).layer, target)


## Real bug: Face mode selects faces only, so moving that selection to another layer stranded each
## face's own boundary edges on the source layer. Hiding the destination then left an invisible
## shape that was still clickable through those left-behind edges.
func test_move_selection_to_layer_carries_a_selected_faces_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)  # faces only, exactly as Face mode leaves it
	LayerEditOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(fid).layer, target)
	for eid2 in boundary:
		assert_eq(doc.edges.get_edge(eid2).layer, target)


func test_create_group_creates_sublayer_and_reassigns_every_member() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := LayerEditOps.create_group(doc, layer, [fid_a, fid_b], "My Group")
	assert_ne(sub_id, -1)
	assert_true(doc.layers.is_sub_layer(sub_id))
	assert_eq(doc.layers.get_layer(sub_id).parent_id, layer)
	assert_eq(doc.layers.get_layer(sub_id).name, "My Group")
	assert_eq(doc.faces.get_face(fid_a).layer, sub_id)
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)
	for eid in TopologyQueries.boundary_edge_ids(doc, fid_a):
		assert_eq(doc.edges.get_edge(eid).layer, sub_id)


func test_create_group_refuses_fewer_than_two_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_eq(LayerEditOps.create_group(doc, layer, [fid], "Solo"), -1)


func test_create_group_refuses_member_on_different_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, other, Color.BLUE)
	assert_eq(LayerEditOps.create_group(doc, layer, [fid_a, fid_b], "Bad"), -1)


## The one-level-of-nesting cap sub-layers already enforce (LayerStore.add_sub_layer) carries
## straight through to "Group" -- you can't group shapes that already live on a sub-layer, since
## that would need a second nesting level.
func test_create_group_refuses_when_source_layer_is_already_a_sub_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := LayerEditOps.create_group(doc, layer, [fid_a, fid_b], "")
	var fid_c := TopologyOps.add_default_shape(doc, Vector2i(0, 20), 4, sub_id, Color.GREEN)
	var fid_d := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, sub_id, Color.YELLOW)
	assert_eq(LayerEditOps.create_group(doc, sub_id, [fid_c, fid_d], "Nested"), -1)


func test_create_group_refuses_nonexistent_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	assert_eq(LayerEditOps.create_group(doc, layer, [fid, 9999], "Bad"), -1)


func test_layer_shapes_excludes_members_moved_to_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)  # stays ungrouped
	var sub_id := LayerEditOps.create_group(doc, layer, [fid_a, fid_b], "")

	var shapes := TopologyQueries.layer_shapes(doc, layer)
	assert_size(shapes, 1)  # only the ungrouped third shape is left on the original layer
	var sub_shapes := TopologyQueries.layer_shapes(doc, sub_id)
	assert_size(sub_shapes, 2)  # both grouped shapes now live on the sub-layer instead


## Reassigning a shape's layer onto an existing "Group" sub-layer's own id (e.g. dragging a shape
## row onto the sub-layer's row in the Layers panel) is just an ordinary move_shape_to_layer call --
## the generic drag-a-shape-onto-a-layer path, no separate add_to_group entry point needed anymore.
func test_move_shape_to_layer_joins_an_existing_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var fid_c := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)
	var sub_id := LayerEditOps.create_group(doc, layer, [fid_a, fid_c], "")
	assert_ne(sub_id, -1)
	assert_true(LayerEditOps.move_shape_to_layer(doc, fid_b, sub_id))
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


## Duplicating a "Group" sub-layer is just duplicate_layer -- it inherits that instead of a bespoke
## scheme; the copy lands directly above the source in z-order with no offset, same as duplicating
## any layer. See CLAUDE.md "Groups are sub-layers".
func test_duplicate_layer_copies_a_group_sublayers_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := LayerEditOps.create_group(doc, layer, [fid_a, fid_b], "Pair")
	var faces_before := doc.faces.size()
	var new_sub_id := LayerEditOps.duplicate_layer(doc, sub_id)
	assert_ne(new_sub_id, -1)
	assert_true(doc.layers.is_sub_layer(new_sub_id))
	assert_eq(doc.layers.get_layer(new_sub_id).parent_id, layer)
	assert_eq(doc.faces.size(), faces_before + 2)


## --- Component/Instance (.claude/docs/COMPONENTS.md) interaction with duplicate/copy -------------
## Neither duplicate_layer nor ClipboardOps.copy_layer/paste_layer were changed for Component/
## Instance -- verifying (not assuming) that a duplicate/paste of a master or instance layer comes
## out plain and unlinked, per ComponentOps.gd's own design note.


func test_duplicate_layer_of_a_component_master_is_plain_and_unlinked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var new_id := LayerEditOps.duplicate_layer(doc, master)
	assert_ne(new_id, -1)
	assert_false(ComponentOps.is_component(doc, new_id))
	assert_false(ComponentOps.is_instance(doc, new_id))


func test_duplicate_layer_of_an_instance_is_plain_and_unlinked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var new_id := LayerEditOps.duplicate_layer(doc, inst)
	assert_ne(new_id, -1)
	assert_false(ComponentOps.is_instance(doc, new_id))
	# the original instance itself is of course untouched
	assert_true(ComponentOps.is_instance(doc, inst))


func test_move_line_to_layer_cascades_to_chain_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	var ok := LayerEditOps.move_line_to_layer(doc, lid, target)
	assert_true(ok)
	assert_eq(doc.lines.get_line(lid).layer, target)
	assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_line_to_layer_noop_when_already_on_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	assert_false(LayerEditOps.move_line_to_layer(doc, lid, layer))


## --- Close Path / Open Path (.claude/docs/LINES.md) --------------------------------------------


func test_duplicate_layer_dedupes_repeated_plain_copy_name() -> void:
	var doc := AssetDocument.new()
	var src := doc.layers.add("Body")
	var d1 := LayerEditOps.duplicate_layer(doc, src)
	var d2 := LayerEditOps.duplicate_layer(doc, src)
	assert_eq(doc.layers.get_layer(d1).name, "Body copy")
	assert_eq(doc.layers.get_layer(d2).name, "Body copy_2")


## A move can land a shape next to a same-named sibling neither shape's own rename ever saw --
## covered for every place a shape's `.layer` field changes (see .claude/docs/NAME_UNIQUENESS.md's
## "ShapeNaming.dedupe_shape_name_after_layer_change" section).


func test_move_shape_to_layer_dedupes_against_a_sibling_already_on_the_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, target, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, base, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	LayerEditOps.move_shape_to_layer(doc, moving, target)
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_move_selection_to_layer_dedupes_against_a_sibling_already_on_the_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, target, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, base, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, moving)
	LayerEditOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_merge_layer_down_dedupes_moved_shapes_against_the_target_layer() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, bottom, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, top, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	assert_true(LayerEditOps.merge_layer_down(doc, top))
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_move_layer_to_parent_dedupes_against_the_new_parents_children() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "Container")
	var resident_sub := doc.layers.add_sub_layer(a, "ear")
	var b := doc.layers.add("ear")
	assert_true(LayerEditOps.move_layer_to_parent(doc, b, a))
	assert_eq(doc.layers.get_layer(b).name, "ear_2")
	assert_eq(doc.layers.get_layer(resident_sub).name, "ear")  # untouched -- only the moved layer is ever renamed


## "To root" (-1) un-nests a sub-layer, and its name is deduped against the TOP-LEVEL layers it now
## sits among -- a sub-layer "ear" under "head" may share its name with a top-level "ear".
func test_move_layer_to_parent_to_root_dedupes_against_the_top_level_layers() -> void:
	var doc := AssetDocument.new()
	var head := doc.layers.order()[0]
	doc.layers.rename(head, "head")
	var sub := doc.layers.add_sub_layer(head, "ear")
	var resident := doc.layers.add("ear")
	assert_true(LayerEditOps.move_layer_to_parent(doc, sub, -1))
	assert_eq(doc.layers.get_layer(sub).parent_id, -1)
	assert_eq(doc.layers.get_layer(sub).name, "ear_2")
	assert_eq(doc.layers.get_layer(resident).name, "ear")  # only the moved layer is ever renamed
	assert_false(LayerEditOps.move_layer_to_parent(doc, resident, -1))  # already top level -- refused



# --- Compound shapes (.claude/docs/COMPOUND_SHAPES.md) ---------------------------------


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_moving_the_primary_moves_every_part() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("T")
	assert_true(LayerEditOps.move_shape_to_layer(doc, s["primary"], target))
	assert_eq(doc.faces.get_face(s["part"]).layer, target)


func test_move_selection_carries_the_whole_compound() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("T")
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, s["part"])
	LayerEditOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(s["primary"]).layer, target)
	assert_eq(doc.faces.get_face(s["part"]).layer, target)


func test_duplicate_layer_remaps_part_of_onto_the_copy() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var copy := LayerEditOps.duplicate_layer(doc, s["base"])
	var copies := doc.faces.ids_in_layer(copy)
	var parts := CompoundOps.parts_by_primary(doc)
	var copy_primary := -1
	for fid in copies:
		if parts.has(fid):
			copy_primary = fid
	assert_ne(copy_primary, -1)
	assert_true(copies.has(int((parts[copy_primary] as Array)[0])))


func _layer_with_outline() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, base, Color.RED)
	doc.layers.get_layer(base).outline.rings[0].width_cells = 3.0
	doc.layers.get_layer(base).outline.rings[0].color = Color.YELLOW
	var primary := LayerOutline.apply(doc, base, LayerOutline.plan(doc, base))
	return {"doc": doc, "base": base, "primary": primary}


func test_duplicate_layer_carries_the_outline_flag_parts_and_recipe() -> void:
	var s := _layer_with_outline()
	var doc: AssetDocument = s["doc"]
	var copy := LayerEditOps.duplicate_layer(doc, s["base"])
	assert_eq(LayerOutline.outline_faces(doc, copy).size(), 2)
	assert_eq(doc.layers.get_layer(copy).outline.rings[0].width_cells, 3.0)
	assert_eq(doc.layers.get_layer(copy).outline.rings[0].color, Color.YELLOW)
	assert_false(doc.layers.get_layer(copy).outline == doc.layers.get_layer(s["base"]).outline)  # a copy, never shared


## `_layer_with_outline`'s layer, regenerated with a second ring (2px, blue) around the first.
func _with_second_ring(s: Dictionary) -> void:
	var doc: AssetDocument = s["doc"]
	var draft := doc.layers.get_layer(s["base"]).outline.duplicate()
	draft.rings.append(OutlineRecipe.Ring.new(2.0, Color.BLUE))
	LayerOutline.apply(doc, s["base"], LayerOutline.plan(doc, s["base"], draft))


func test_duplicate_layer_carries_every_ring_of_the_outline() -> void:
	var s := _layer_with_outline()
	var doc: AssetDocument = s["doc"]
	_with_second_ring(s)
	var copy := LayerEditOps.duplicate_layer(doc, s["base"])
	assert_eq(doc.layers.get_layer(copy).outline.rings.size(), 2)
	assert_eq(LayerOutline.primaries_of(doc, copy, 0).size(), 2)  # the two pieces of art, per ring
	assert_eq(LayerOutline.primaries_of(doc, copy, 1).size(), 2)


## Two separate pieces of art -> two outline shapes. Moving one to another layer turns it into a plain
## shape there; the other stays the base layer's outline.
func test_moving_an_outline_shape_to_another_layer_makes_it_a_plain_shape() -> void:
	var s := _layer_with_outline()
	var doc: AssetDocument = s["doc"]
	assert_eq(LayerOutline.primaries_of(doc, s["base"]).size(), 2)
	var target := doc.layers.add("Target")
	assert_true(LayerEditOps.move_shape_to_layer(doc, s["primary"], target))
	assert_false(doc.faces.get_face(s["primary"]).layer_outline)
	assert_eq(LayerOutline.primary_of(doc, target), -1)
	assert_eq(LayerOutline.primaries_of(doc, s["base"]).size(), 1)


func test_move_selection_clears_the_outline_flag_only_on_a_real_layer_change() -> void:
	var s := _layer_with_outline()
	var doc: AssetDocument = s["doc"]
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, s["primary"])
	LayerEditOps.move_selection_to_layer(doc, sel, s["base"])  # already there -- still its outline
	assert_true(doc.faces.get_face(s["primary"]).layer_outline)
	var target := doc.layers.add("Target")
	LayerEditOps.move_selection_to_layer(doc, sel, target)
	assert_false(doc.faces.get_face(s["primary"]).layer_outline)


func test_merge_layer_down_clears_the_outline_flag() -> void:
	var doc := AssetDocument.new()
	var below := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, top, Color.RED)
	var primary := LayerOutline.apply(doc, top, LayerOutline.plan(doc, top))
	assert_true(LayerEditOps.merge_layer_down(doc, top))
	assert_false(doc.faces.get_face(primary).layer_outline)
	assert_eq(LayerOutline.primary_of(doc, below), -1)


func test_moving_a_ring_shape_to_another_layer_forgets_its_ring() -> void:
	var s := _layer_with_outline()
	var doc: AssetDocument = s["doc"]
	_with_second_ring(s)
	var outer := LayerOutline.primaries_of(doc, s["base"], 1)[0]
	var target := doc.layers.add("Target")
	assert_true(LayerEditOps.move_shape_to_layer(doc, outer, target))
	assert_false(doc.faces.get_face(outer).layer_outline)
	assert_eq(doc.faces.get_face(outer).layer_outline_ring, 0)


func test_duplicate_layer_carries_the_exclusion_of_a_shape() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var kept := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var skipped := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, base, Color.RED)
	doc.faces.set_layer_outline_excluded(skipped, true)
	var copy := LayerEditOps.duplicate_layer(doc, base)
	var excluded := 0
	for fid in doc.faces.ids_in_layer(copy):
		if doc.faces.get_face(fid).layer_outline_excluded:
			excluded += 1
	assert_eq(excluded, 1)
	assert_false(doc.faces.get_face(kept).layer_outline_excluded)
