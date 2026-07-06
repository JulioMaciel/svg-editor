extends "res://tests/framework/test_case.gd"
## GradientEditSession: live editing of a face's gradient stops/kind. preview() mutates without
## history; commit() lands one undo step (reverting to the original geometry+stops); cancel()
## restores the original with no history. Mirrors recolor_session_test.gd's shape.


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops.clear()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(1, 1)
	fg.p1 = Vector2(3, 1)
	doc.faces.set_gradient(fid, fg)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "fid": fid, "ges": GradientEditSession.new(ctx)}


func test_begin_false_when_face_has_no_gradient() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	var ges := GradientEditSession.new(ctx)
	assert_false(ges.begin(fid))
	assert_false(ges.active())


func test_seed_kind_and_stops_reflect_current_gradient() -> void:
	var s := _make()
	var ges: GradientEditSession = s["ges"]
	ges.begin(int(s["fid"]))
	assert_eq(ges.seed_kind(), FaceGradient.Kind.LINEAR)
	assert_eq(ges.seed_stops().size(), 2)
	assert_eq(ges.seed_stops()[0].color, Color.RED)


func test_preview_applies_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ges: GradientEditSession = s["ges"]
	var fid := int(s["fid"])
	ges.begin(fid)
	ges.preview(FaceGradient.Kind.LINEAR, [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)])
	assert_eq(doc.faces.get_face(fid).gradient.stops[0].color, Color.GREEN)
	assert_false(ctx.history.can_undo())


func test_preview_leaves_geometry_untouched() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ges: GradientEditSession = s["ges"]
	var fid := int(s["fid"])
	ges.begin(fid)
	ges.preview(FaceGradient.Kind.LINEAR, [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)])
	assert_eq(doc.faces.get_face(fid).gradient.p0, Vector2(1, 1))
	assert_eq(doc.faces.get_face(fid).gradient.p1, Vector2(3, 1))


func test_commit_lands_single_undo_step() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ges: GradientEditSession = s["ges"]
	var fid := int(s["fid"])
	ges.begin(fid)
	var new_stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)]
	ges.preview(FaceGradient.Kind.LINEAR, new_stops)
	ges.commit(FaceGradient.Kind.RADIAL, new_stops)
	assert_eq(doc.faces.get_face(fid).gradient.kind, FaceGradient.Kind.RADIAL)
	assert_false(ges.active())
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.restore(snap)
	assert_eq(doc.faces.get_face(fid).gradient.kind, FaceGradient.Kind.LINEAR)  # one undo reverts the whole edit
	assert_eq(doc.faces.get_face(fid).gradient.stops[0].color, Color.RED)


## Regression: committing a stop-color edit should also refresh the "paint next" gradient template
## (ToolContext.gradient), so the toolbar preview reflects it -- not just the coded default.
func test_commit_syncs_gradient_template() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ges: GradientEditSession = s["ges"]
	var fid := int(s["fid"])
	ges.begin(fid)
	var new_stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)]
	ges.preview(FaceGradient.Kind.RADIAL, new_stops)
	var got_signal := [false]
	ctx.gradient_template_changed.connect(func() -> void: got_signal[0] = true)
	ges.commit(FaceGradient.Kind.RADIAL, new_stops)
	assert_true(got_signal[0])
	assert_eq(ctx.gradient.kind, FaceGradient.Kind.RADIAL)
	assert_eq(ctx.gradient.stops[0].color, Color.GREEN)


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ges: GradientEditSession = s["ges"]
	var fid := int(s["fid"])
	ges.begin(fid)
	ges.preview(FaceGradient.Kind.RADIAL, [FaceGradient.Stop.new(0.0, Color.GREEN), FaceGradient.Stop.new(1.0, Color.YELLOW)])
	ges.cancel()
	assert_eq(doc.faces.get_face(fid).gradient.kind, FaceGradient.Kind.LINEAR)
	assert_eq(doc.faces.get_face(fid).gradient.stops[0].color, Color.RED)
	assert_false(ctx.history.can_undo())
	assert_false(ges.active())
