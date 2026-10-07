extends "res://tests/framework/test_case.gd"
## OutlineEditSession: live-preview drag of the selection's outline WIDTH and COLOUR, the
## RecolorSession precedent extended to two independently previewable/committable axes.
## preview_*() mutates without history; commit_*() lands one undo step (reverting to the
## original); cancel() restores the original with no history.


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "fid": fid, "ss": OutlineEditSession.new(ctx)}


func test_begin_false_when_nothing_to_edit() -> void:
	var s := _make()
	var ss: OutlineEditSession = s["ss"]
	assert_false(ss.begin([] as Array[int]))
	assert_false(ss.active())


func test_seed_width_and_color_are_the_selected_faces_outline() -> void:
	var s := _make()
	var ss: OutlineEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	assert_eq(ss.seed_width(), 1.0)
	assert_eq(ss.seed_color(), Color.BLUE)


func test_preview_width_changes_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_width(3.0)
	assert_eq(doc.faces.get_face(int(s["fid"])).outline_width, 3.0)
	assert_false(ctx.history.can_undo())  # dragging the spinbox must not spam undo


func test_preview_color_changes_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_color(Color.GREEN)
	assert_eq(doc.faces.get_face(int(s["fid"])).outline_color, Color.GREEN)
	assert_false(ctx.history.can_undo())


func test_commit_width_lands_single_undo_step_reverting_to_original() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(3.0)
	ss.commit_width(3.0)
	assert_eq(doc.faces.get_face(fid).outline_width, 3.0)
	assert_false(ss.active())
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)  # one undo reverts the whole drag


func test_commit_color_lands_single_undo_step_reverting_to_original() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_color(Color.GREEN)
	ss.commit_color(Color.GREEN)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.GREEN)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.BLUE)


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(3.0)
	ss.preview_color(Color.GREEN)
	ss.cancel()
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.BLUE)
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


## Regression: a caller that re-syncs this session on every selection change must not silently
## apply the panel's current width to a shape the user merely selected/deselected without ever
## touching the SpinBox -- commit_width() with no preceding preview_width() is a no-op.
func test_commit_width_without_preview_is_a_noop() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.commit_width(5.0)  # never dragged the spinbox -- 5.0 != the shape's actual width 1.0
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


func test_commit_width_unchanged_skips_history() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.preview_width(1.0)  # same as original
	ss.commit_width(1.0)
	assert_false(ctx.history.can_undo())


## A colour commit only re-applies COLOUR -- a width preview left live but never committed is
## rewound along with everything else, not silently smuggled into the colour commit's one step.
func test_commit_color_does_not_also_commit_an_uncommitted_width_preview() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(9.0)
	ss.preview_color(Color.GREEN)
	ss.commit_color(Color.GREEN)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.GREEN)
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)  # the width preview was rewound, not committed


func test_flush_commits_a_mid_drag_width_using_its_last_previewed_value() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(4.0)
	ss.flush()
	assert_eq(doc.faces.get_face(fid).outline_width, 4.0)
	assert_true(ctx.history.can_undo())
	assert_false(ss.active())


func test_flush_commits_a_mid_drag_color_using_its_last_previewed_value() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_color(Color.GREEN)
	ss.flush()
	assert_eq(doc.faces.get_face(fid).outline_color, Color.GREEN)
	assert_true(ctx.history.can_undo())


func test_flush_is_a_noop_when_nothing_was_previewed() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([int(s["fid"])] as Array[int])
	ss.flush()
	assert_false(ctx.history.can_undo())
	assert_false(ss.active())


func test_multiple_faces_edit_and_roll_back_together() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid1 := int(s["fid"])
	var layer := doc.layers.order()[0]
	var fid2 := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 4, layer, Color.YELLOW)
	doc.faces.set_outline(fid2, 2.0, Color.RED, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_true(ss.begin([fid1, fid2] as Array[int]))
	ss.preview_width(5.0)
	assert_eq(doc.faces.get_face(fid1).outline_width, 5.0)
	assert_eq(doc.faces.get_face(fid2).outline_width, 5.0)
	ss.commit_width(5.0)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid1).outline_width, 1.0)
	assert_eq(doc.faces.get_face(fid2).outline_width, 2.0)


## --- A fresh outline's alignment (.claude/docs/SHAPE_OUTLINES.md "Sticky defaults") ------------------------

func _make_unoutlined() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "fid": fid, "ss": OutlineEditSession.new(ctx)}


## The default a stock ToolContext hands a fresh outline is OUTSIDE -- the band grows out past the shape.
func test_a_fresh_outline_grows_outside_by_default() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	ss.commit_width(2.0)
	assert_eq(doc.faces.get_face(fid).outline_width, 2.0)
	assert_eq(doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.OUTSIDE)


## The sticky default is what a fresh band starts as -- live during the drag too, so the preview
## already grows the way the panel's align row said it would.
func test_a_fresh_outline_takes_the_sticky_align() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ctx.outline_default_align = FaceData.OutlineAlign.INSIDE
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	assert_eq(doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)
	ss.commit_width(2.0)
	assert_eq(doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)


## Join and colour are stamped like the alignment (the Outline merge closed the SHAPE_OUTLINES.md "Known gap"):
## a fresh band starts as the sticky rows show it, live during the drag and after the commit.
func test_a_fresh_outline_takes_the_sticky_join_and_colour() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ctx.outline_default_join = FaceData.OutlineJoin.ROUND
	ctx.outline_default_color = Color.GREEN
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	assert_eq(doc.faces.get_face(fid).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.GREEN)
	ss.commit_width(2.0)
	assert_eq(doc.faces.get_face(fid).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(doc.faces.get_face(fid).outline_color, Color.GREEN)


## A face with no outline shows the sticky width and colour a fresh one will start at, not its dormant 0 / black;
## an outlined face still shows its own.
func test_the_seeds_of_an_unoutlined_face_are_the_sticky_defaults() -> void:
	var s := _make_unoutlined()
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ctx.outline_default_width_px = 3.0 * float(ctx.doc.px_per_cell)  # three cells
	ctx.outline_default_color = Color.GREEN
	ss.begin([int(s["fid"])] as Array[int])
	assert_eq(ss.seed_width(), 3.0)
	assert_eq(ss.seed_color(), Color.GREEN)


## The shell lets a width commit move the sticky default only when a preview actually ran (a focus-out on an
## untouched spin emits the same commit signal).
func test_width_edit_pending_tracks_a_preview_until_it_commits() -> void:
	var s := _make()
	var ss: OutlineEditSession = s["ss"]
	assert_false(ss.width_edit_pending())
	ss.begin([int(s["fid"])] as Array[int])
	assert_false(ss.width_edit_pending())
	ss.preview_width(2.0)
	assert_true(ss.width_edit_pending())
	ss.commit_width(2.0)
	assert_false(ss.width_edit_pending())


## A face that already has an outline keeps its own alignment through a width edit.
func test_an_existing_outline_keeps_its_own_align() -> void:
	var s := _make()  # outlined, CENTER
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(3.0)
	ss.commit_width(3.0)
	assert_eq(doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.CENTER)


## Only the faces without an outline take the default -- a mixed selection keeps each one's own.
func test_a_mixed_selection_gives_only_the_unoutlined_face_the_sticky_align() -> void:
	var s := _make()  # fid: outlined, CENTER
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	var outlined := int(s["fid"])
	var layer := doc.layers.order()[0]
	var bare := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, layer, Color.YELLOW)
	ss.begin([outlined, bare] as Array[int])
	ss.preview_width(2.0)
	ss.commit_width(2.0)
	assert_eq(doc.faces.get_face(outlined).outline_align, FaceData.OutlineAlign.CENTER)
	assert_eq(doc.faces.get_face(bare).outline_align, FaceData.OutlineAlign.OUTSIDE)


## The whole fresh outline -- width and alignment -- is one undo step, and undo leaves no outline.
func test_committing_a_fresh_outline_is_one_undo_step_back_to_no_outline() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	ss.commit_width(2.0)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_false(doc.faces.get_face(fid).has_outline())
	assert_false(ctx.history.can_undo())


## Dragged up and back to 0 the face never really gained an outline: no undo step.
func test_dragging_a_fresh_outline_back_to_zero_pushes_no_undo_step() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	ss.preview_width(0.0)
	ss.commit_width(0.0)
	assert_eq(doc.faces.get_face(fid).outline_width, 0.0)
	assert_false(ctx.history.can_undo())


## Cancelling a live drag of a fresh outline puts the face back exactly as it was.
func test_cancel_of_a_fresh_outline_restores_the_face() -> void:
	var s := _make_unoutlined()
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	var fid := int(s["fid"])
	var original_align := doc.faces.get_face(fid).outline_align
	ss.begin([fid] as Array[int])
	ss.preview_width(2.0)
	ss.cancel()
	assert_eq(doc.faces.get_face(fid).outline_width, 0.0)
	assert_eq(doc.faces.get_face(fid).outline_align, original_align)


## --- Line support (.claude/docs/LINES.md) ---------------------------------------------------------

func _make_line() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_outline(lid, 2.0, Color.GREEN, FaceData.OutlineJoin.ROUND, LineData.LineCap.ROUND)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "lid": lid, "ss": OutlineEditSession.new(ctx)}


func test_begin_with_only_lines_is_active() -> void:
	var s := _make_line()
	var ss: OutlineEditSession = s["ss"]
	assert_true(ss.begin([] as Array[int], [int(s["lid"])] as Array[int]))
	assert_true(ss.active())


func test_seed_width_and_color_fall_back_to_the_selected_lines_own() -> void:
	var s := _make_line()
	var ss: OutlineEditSession = s["ss"]
	ss.begin([] as Array[int], [int(s["lid"])] as Array[int])
	assert_eq(ss.seed_width(), 2.0)
	assert_eq(ss.seed_color(), Color.GREEN)


func test_preview_width_applies_to_lines_without_history() -> void:
	var s := _make_line()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([] as Array[int], [int(s["lid"])] as Array[int])
	ss.preview_width(5.0)
	assert_eq(doc.lines.get_line(s["lid"]).outline_width, 5.0)
	assert_false(ctx.history.can_undo())


func test_commit_width_lands_one_undo_step_for_a_line() -> void:
	var s := _make_line()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([] as Array[int], [int(s["lid"])] as Array[int])
	ss.preview_width(5.0)
	ss.commit_width(5.0)
	assert_eq(doc.lines.get_line(s["lid"]).outline_width, 5.0)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.lines.get_line(s["lid"]).outline_width, 2.0)


func test_cancel_restores_the_lines_original_outline() -> void:
	var s := _make_line()
	var doc: AssetDocument = s["doc"]
	var ss: OutlineEditSession = s["ss"]
	ss.begin([] as Array[int], [int(s["lid"])] as Array[int])
	ss.preview_color(Color.YELLOW)
	ss.cancel()
	assert_eq(doc.lines.get_line(s["lid"]).outline_color, Color.GREEN)


## A face and a line dragged together commit as ONE undo step, both landing at the new width.
func test_mixed_face_and_line_commit_together_as_one_step() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var v1 := doc.vertices.add(Vector2(20, 20))
	var v2 := doc.vertices.add(Vector2(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_outline(lid, 1.0, Color.BLUE, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	var ss := OutlineEditSession.new(ctx)
	ss.begin([fid] as Array[int], [lid] as Array[int])
	ss.preview_width(4.0)
	ss.commit_width(4.0)
	assert_eq(doc.faces.get_face(fid).outline_width, 4.0)
	assert_eq(doc.lines.get_line(lid).outline_width, 4.0)
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)
	assert_eq(doc.lines.get_line(lid).outline_width, 1.0)  # one undo reverts the whole mixed batch
