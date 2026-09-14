extends "res://tests/framework/test_case.gd"
## StrokeEditSession: live-preview drag of the selection's stroke WIDTH and COLOUR, the
## RecolorSession precedent extended to two independently previewable/committable axes.
## preview_*() mutates without history; commit_*() lands one undo step (reverting to the
## original); cancel() restores the original with no history.


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_stroke(fid, 1.0, Color.BLUE, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "fid": fid, "ss": StrokeEditSession.new(ctx)}


func test_begin_false_when_nothing_to_edit() -> void:
	var s := _make()
	var ss: StrokeEditSession = s["ss"]
	assert_false(ss.begin([] as Array[int]))
	assert_false(ss.active())


func test_seed_width_and_color_are_the_selected_faces_stroke() -> void:
	var s := _make()
	var ss: StrokeEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	assert_eq(ss.seed_width(), 1.0)
	assert_eq(ss.seed_color(), Color.BLUE)


func test_preview_width_changes_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_width(3.0)
	assert_eq(doc.faces.get_face(int(s["fid"])).stroke_width, 3.0)
	assert_false(ctx.history.can_undo())  # dragging the spinbox must not spam undo


func test_preview_color_changes_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_color(Color.GREEN)
	assert_eq(doc.faces.get_face(int(s["fid"])).stroke_color, Color.GREEN)
	assert_false(ctx.history.can_undo())


func test_commit_width_lands_single_undo_step_reverting_to_original() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(3.0)
	ss.commit_width(3.0)
	assert_eq(doc.faces.get_face(fid).stroke_width, 3.0)
	assert_false(ss.active())
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).stroke_width, 1.0)  # one undo reverts the whole drag


func test_commit_color_lands_single_undo_step_reverting_to_original() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_color(Color.GREEN)
	ss.commit_color(Color.GREEN)
	assert_eq(doc.faces.get_face(fid).stroke_color, Color.GREEN)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).stroke_color, Color.BLUE)


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(3.0)
	ss.preview_color(Color.GREEN)
	ss.cancel()
	assert_eq(doc.faces.get_face(fid).stroke_width, 1.0)
	assert_eq(doc.faces.get_face(fid).stroke_color, Color.BLUE)
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


## Regression: a caller that re-syncs this session on every selection change must not silently
## apply the panel's current width to a shape the user merely selected/deselected without ever
## touching the SpinBox -- commit_width() with no preceding preview_width() is a no-op.
func test_commit_width_without_preview_is_a_noop() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.commit_width(5.0)  # never dragged the spinbox -- 5.0 != the shape's actual width 1.0
	assert_eq(doc.faces.get_face(fid).stroke_width, 1.0)
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


func test_commit_width_unchanged_skips_history() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_width(1.0)  # same as original
	ss.commit_width(1.0)
	assert_false(ctx.history.can_undo())


## A colour commit only re-applies COLOUR -- a width preview left live but never committed is
## rewound along with everything else, not silently smuggled into the colour commit's one step.
func test_commit_color_does_not_also_commit_an_uncommitted_width_preview() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(9.0)
	ss.preview_color(Color.GREEN)
	ss.commit_color(Color.GREEN)
	assert_eq(doc.faces.get_face(fid).stroke_color, Color.GREEN)
	assert_eq(doc.faces.get_face(fid).stroke_width, 1.0)  # the width preview was rewound, not committed


func test_flush_commits_a_mid_drag_width_using_its_last_previewed_value() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(4.0)
	ss.flush()
	assert_eq(doc.faces.get_face(fid).stroke_width, 4.0)
	assert_true(ctx.history.can_undo())
	assert_false(ss.active())


func test_flush_commits_a_mid_drag_color_using_its_last_previewed_value() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_color(Color.GREEN)
	ss.flush()
	assert_eq(doc.faces.get_face(fid).stroke_color, Color.GREEN)
	assert_true(ctx.history.can_undo())


func test_flush_is_a_noop_when_nothing_was_previewed() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.flush()
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


func test_multiple_faces_edit_and_roll_back_together() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: StrokeEditSession = s["ss"]
	var fid1 := int(s["fid"])
	var layer := doc.layers.order()[0]
	var fid2 := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 4, layer, Color.YELLOW)
	doc.faces.set_stroke(fid2, 2.0, Color.RED, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	assert_true(ss.begin([fid1, fid2] as Array[int]))
	ss.preview_width(5.0)
	assert_eq(doc.faces.get_face(fid1).stroke_width, 5.0)
	assert_eq(doc.faces.get_face(fid2).stroke_width, 5.0)
	ss.commit_width(5.0)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid1).stroke_width, 1.0)
	assert_eq(doc.faces.get_face(fid2).stroke_width, 2.0)
