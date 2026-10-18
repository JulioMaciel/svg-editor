extends "res://tests/framework/test_case.gd"
## TransformOps (split out of topology_ops_test.gd).


## gradient_faces_fully_in backs both EditTool's drag and editor_shell._nudge's WASD move -- a face
## only qualifies (and gets its gradient axis translated along with the shape) when EVERY loop vertex
## is in the moved set; a partial reshape (one vertex missing) must not qualify.
func test_gradient_faces_fully_in_requires_every_loop_vertex_and_a_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 8), 4, layer, Color.BLUE)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var loop := doc.faces.get_face(fid).loop

	var full_vset: Dictionary = {}
	for v in loop:
		full_vset[int(v)] = true
	assert_eq(TransformOps.gradient_faces_fully_in(doc, full_vset), [fid])  # plain_fid has no gradient

	var partial_vset: Dictionary = full_vset.duplicate()
	partial_vset.erase(int(loop[0]))
	assert_empty(TransformOps.gradient_faces_fully_in(doc, partial_vset))
