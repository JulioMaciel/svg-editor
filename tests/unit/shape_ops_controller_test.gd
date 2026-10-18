extends "res://tests/framework/shell_test_case.gd"
## ShapeOpsController: Mirror Shape (hover ghost, one undo step, refusal), Flip Shape, Split -- gates, results, undo.


## Flip Shape and Mirror Shape both cover Layer mode: flip_shape reflects whatever it's handed, and
## ShapeMirror pairs a layer's separate shapes across the axis instead of splicing one bbox half onto
## every one of them.
func test_flip_and_mirror_are_enabled_in_layer_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._router.on_toolbar(ToolBar.Btn.LAYER)
	assert_true(shell._op_scope.face_shape_layer_mode())
	assert_true(shell._op_scope.face_shape_layer_mode())


## A shape whose right side is wrong: apexes on x = 5, left corners at x = 0, right ones at x = 9.
func _lopsided_hexagon(doc: AssetDocument) -> int:
	var layer: int = doc.layers.order()[0]
	var pts: Array[Vector2] = [Vector2(5, 0), Vector2(9, 3), Vector2(9, 7), Vector2(5, 10), Vector2(0, 7), Vector2(0, 3)]
	var loop := PackedInt32Array()
	for p in pts:
		loop.append(doc.vertices.add(p))
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	return doc.faces.add(loop, layer, Color.RED)


## Hovering a direction in the Mirror Shape popup arms the in-place ghost with the axis dashed
## through it; leaving the button clears it and leaves the document untouched.
func test_mirror_hover_previews_and_leaving_clears() -> void:
	var shell := await _mount_shell()
	var fid := _lopsided_hexagon(shell._doc)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var before := JSON.stringify(shell._doc.snapshot())
	shell._shape_ops.on_mirror_hovered(TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_true(shell._canvas.ghosts.is_armed())
	var axis := shell._canvas.ghosts.axis()
	assert_eq(axis[0].x, 5.0)
	assert_eq(axis[1].x, 5.0)
	assert_true(shell._canvas.selection_outline_hidden())
	shell._shape_ops.on_mirror_hovered(-1)
	assert_false(shell._canvas.ghosts.is_armed())
	assert_false(shell._canvas.selection_outline_hidden())
	assert_eq(JSON.stringify(shell._doc.snapshot()), before)


## Committing is exactly one undo step, and undoing it restores the wrong side.
func test_mirror_commit_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _lopsided_hexagon(shell._doc)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v0 := shell._history.version()
	shell._shape_ops.mirror(TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(shell._history.version(), v0 + 1)
	var pts: Array[Vector2] = []
	for v in shell._doc.faces.get_face(fid).loop:
		pts.append(shell._doc.vertices.get_pos(int(v)))
	assert_true(pts.has(Vector2(10, 3)))
	assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).has(fid))
	shell._undo()
	pts.clear()
	for v in shell._doc.faces.get_face(fid).loop:
		pts.append(shell._doc.vertices.get_pos(int(v)))
	assert_true(pts.has(Vector2(9, 3)))


## A selection with nothing to mirror pushes no undo step (the refusal is checked first).
func test_mirror_refusal_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := _lopsided_hexagon(shell._doc)
	shell._doc.layers.set_locked(layer, true)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v0 := shell._history.version()
	shell._shape_ops.mirror(TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(shell._history.version(), v0)


func test_flip_in_layer_mode_flips_every_shape_on_the_layer() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)   # x 4..12
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(24, 8), 4, layer_id, Color.BLUE)  # x 20..28
	var comp := TopologyQueries.layer_component(shell._doc, layer_id)
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	shell._router.on_toolbar(ToolBar.Btn.LAYER)
	shell._shape_ops.flip(TransformOps.FlipDir.HORIZONTAL)
	# Both shapes reflect about the LAYER's combined bbox (x 4..28, axis2 = 32), so they swap sides.
	assert_eq(_face_bbox_x(shell._doc, a), Vector2(20, 28))
	assert_eq(_face_bbox_x(shell._doc, b), Vector2(4, 12))


func _face_bbox_x(doc: AssetDocument, fid: int) -> Vector2:
	var lo := INF
	var hi := -INF
	for v in doc.faces.get_face(fid).loop:
		var x := doc.vertices.get_pos(int(v)).x
		lo = minf(lo, x)
		hi = maxf(hi, x)
	return Vector2(lo, hi)


# --- Split: cuts a shape into two along a straight chord between 2 selected vertices ------------

func test_split_mode_active_only_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	assert_false(shell._op_scope.vertex_mode())
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._op_scope.vertex_mode())


func test_split_enabled_for_two_non_adjacent_vertices_but_not_an_adjacent_pair() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	assert_eq(shell._shape_ops.split_target(), fid)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[1]))
	assert_eq(shell._shape_ops.split_target(), -1)


func test_on_split_requested_cuts_the_shape_and_undo_restores_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	var faces_before := shell._doc.faces.size()
	shell._shape_ops.split()
	assert_eq(shell._doc.faces.size(), faces_before + 1)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(fid))


## Both resulting halves come up selected (as FACEs) -- the split shouldn't leave the user looking
## at an empty selection, and since the halves now share no vertex, selecting one can never drag the
## other in along with it (see split_face's own independence guarantee).
func test_on_split_requested_selects_both_resulting_shapes() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	shell._shape_ops.split()
	var faces_after: Array[int] = shell._doc.faces.ids()
	assert_eq(faces_after.size(), 2)
	for f in faces_after:
		assert_true(shell._selection.has(SelectionModel.Kind.FACE, f))


func test_on_split_requested_does_nothing_outside_vertex_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	var faces_before := shell._doc.faces.size()
	shell._shape_ops.split()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_false(shell._history.can_undo())


## Select by Color: the gate follows mode + a solid selected shape, the press ADDS the other shapes of that color
## to the selection (nothing replaced), and it is a selection change -- never an undo step.
func test_select_by_color_adds_matching_shapes_without_an_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var red_a := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var blue := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 8), 4, layer_id, Color.BLUE)
	var red_b := TopologyOps.add_default_shape(shell._doc, Vector2i(32, 8), 4, layer_id, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.select_only(SelectionModel.Kind.FACE, red_a)
	assert_false(shell._toolbar._select_by_color_btn.disabled)
	shell._shape_ops.select_by_color()
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, red_a))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, red_b))
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, blue))
	for v in shell._doc.faces.get_face(red_b).loop:
		assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, int(v)))
	assert_false(shell._history.can_undo())


func test_select_by_color_is_gated_off_for_gradient_vertex_mode_and_empty_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var twin := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 8), 4, layer_id, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.clear()
	shell._shape_ops.refresh_enabled()
	assert_true(shell._toolbar._select_by_color_btn.disabled)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	assert_false(shell._toolbar._select_by_color_btn.disabled)
	shell._doc.faces.get_face(fid).gradient = FaceGradient.new()
	shell._shape_ops.refresh_enabled()
	assert_true(shell._toolbar._select_by_color_btn.disabled)
	shell._doc.faces.get_face(fid).gradient = null
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._shape_ops.refresh_enabled()
	assert_true(shell._toolbar._select_by_color_btn.disabled)
	shell._shape_ops.select_by_color()
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, twin))
