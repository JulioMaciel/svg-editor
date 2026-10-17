extends "res://tests/framework/test_case.gd"
## OutlineTargets (split out of topology_ops_test.gd).


## Unlike hull_candidate_faces, a Shape Component MASTER is a legal Outline target (its outline propagates
## to instances) -- only a Component INSTANCE is refused, since its whole paint is overwritten from
## its master on every end_change() and an outline set directly on it would be silently reverted.
func test_outline_candidate_faces_refuses_only_an_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var master := TopologyOps.add_default_shape(doc, Vector2i(60, 8), 4, layer, Color.YELLOW)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)

	assert_eq(OutlineTargets.outline_candidate_faces(doc, [a]), [a])

	assert_eq(OutlineTargets.outline_candidate_faces(doc, [master]), [master])
	assert_true(OutlineTargets.outline_candidate_faces(doc, [instance_id]).is_empty())
	assert_eq(OutlineTargets.outline_candidate_faces(doc, [a, instance_id]), [a])


## A face on a Component INSTANCE layer is rewritten from its master layer every tick (ComponentOps
## mirrors the outline too), so it is refused; the MASTER layer's own faces stay strokable.
func test_outline_candidate_faces_refuses_an_instance_layer_face_but_not_a_master_layer_face() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var inst_fid: int = doc.faces.ids_in_layer(inst)[0]
	assert_eq(OutlineTargets.outline_candidate_faces(doc, [fid]), [fid])
	assert_true(OutlineTargets.outline_candidate_faces(doc, [inst_fid]).is_empty())


## "Add Outline" / "Remove Outline" act on whole SHAPES: a compound's primary plus every part, so
## CompoundOutline can group them; a generated Layer Outline shape and a Shape Component instance are
## never offered.
func test_outline_add_and_remove_targets_follow_the_compound_members() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var plain := TopologyOps.add_default_shape(doc, Vector2i(40, 8), 4, layer, Color.BLUE)
	var seeds: Array[int] = [primary, plain]
	assert_eq(OutlineTargets.outline_members(doc, primary), [primary, part])
	assert_eq(OutlineTargets.outline_add_targets(doc, seeds), seeds)
	assert_true(OutlineTargets.outline_remove_targets(doc, seeds).is_empty())
	# One outlined member is enough for the shape to count as outlined.
	doc.faces.set_outline(part, 1.0, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	assert_eq(OutlineTargets.outline_add_targets(doc, seeds), [plain] as Array[int])
	assert_eq(OutlineTargets.outline_remove_targets(doc, seeds), [primary] as Array[int])


func test_outline_targets_skip_a_layer_outline_shape_and_a_shape_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var generated := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.get_face(generated).layer_outline = true
	var master := TopologyOps.add_default_shape(doc, Vector2i(60, 8), 4, layer, Color.YELLOW)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)
	var seeds: Array[int] = [generated, master, instance_id, 9999]
	assert_eq(OutlineTargets.outline_add_targets(doc, seeds), [master] as Array[int])
	assert_true(OutlineTargets.outline_members(doc, generated).is_empty())
	assert_true(OutlineTargets.outline_members(doc, instance_id).is_empty())


## A face with no outline has no alignment of its own -- its first band takes the sticky default
## (OutlineEditSession) -- so the align row reads that default for it.
func test_common_outline_align_reads_the_sticky_default_for_an_unoutlined_face() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var bare := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var inside := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, layer, Color.BLUE)
	doc.faces.set_outline(inside, 1.0, Color.BLACK, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	var outside := FaceData.OutlineAlign.OUTSIDE
	assert_eq(OutlineTargets.common_outline_align(doc, [bare], outside), outside)
	assert_eq(OutlineTargets.common_outline_align(doc, [inside], outside), FaceData.OutlineAlign.INSIDE)  # its own, not the default
	assert_eq(OutlineTargets.common_outline_align(doc, [bare, inside], outside), -1)
	assert_eq(OutlineTargets.common_outline_align(doc, [], outside), -1)


## An unoutlined face is never "another align": picking one for it changes nothing a user could see,
## so counting it would push a dead undo step.
func test_any_face_of_other_outline_align_ignores_an_unoutlined_face() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var bare := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var outlined := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, layer, Color.BLUE)
	doc.faces.set_outline(outlined, 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_false(OutlineTargets.any_face_of_other_outline_align(doc, [bare], FaceData.OutlineAlign.OUTSIDE))
	assert_true(OutlineTargets.any_face_of_other_outline_align(doc, [bare, outlined], FaceData.OutlineAlign.OUTSIDE))
	assert_false(OutlineTargets.any_face_of_other_outline_align(doc, [bare, outlined], FaceData.OutlineAlign.CENTER))
