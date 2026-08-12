extends "res://tests/framework/test_case.gd"
## RecolorSession: live-preview recolor of the selection. preview() mutates without history; commit()
## lands one undo step (reverting to the original); cancel() restores the original with no history.


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	ctx.color = Color.WHITE
	return {"doc": doc, "ctx": ctx, "fid": fid, "rs": RecolorSession.new(ctx)}


func test_begin_false_when_nothing_recolorable() -> void:
	var s := _make()
	var rs: RecolorSession = s["rs"]
	assert_false(rs.begin([] as Array[int], [] as Array[int]))
	assert_false(rs.active())


func test_seed_color_is_selected_face_fill() -> void:
	var s := _make()
	var rs: RecolorSession = s["rs"]
	rs.begin([int(s["fid"])] as Array[int], [] as Array[int])
	assert_eq(rs.seed_color(), Color.RED)


func test_preview_recolors_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	rs.begin([int(s["fid"])] as Array[int], [] as Array[int])
	rs.preview(Color.GREEN)
	assert_eq(doc.faces.get_face(int(s["fid"])).fill, Color.GREEN)
	assert_false(ctx.history.can_undo())  # dragging the picker must not spam undo


func test_commit_lands_single_undo_step() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	var fid := int(s["fid"])
	rs.begin([fid] as Array[int], [] as Array[int])
	rs.preview(Color.GREEN)
	rs.commit(Color.GREEN)
	assert_eq(doc.faces.get_face(fid).fill, Color.GREEN)
	assert_false(rs.active())
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid).fill, Color.RED)  # one undo reverts the whole recolor


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	var fid := int(s["fid"])
	rs.begin([fid] as Array[int], [] as Array[int])
	rs.preview(Color.GREEN)
	rs.cancel()
	assert_eq(doc.faces.get_face(fid).fill, Color.RED)
	assert_false(ctx.history.can_undo())
	assert_false(rs.active())


## Regression: a caller that re-syncs the session on every selection change (see
## editor_shell._resync_flat_recolor) must not silently recolor a shape the user merely
## selected/deselected without ever touching the picker -- commit() with no preceding preview()
## is a no-op, not an implicit "apply the color bar's current color."
func test_commit_without_preview_is_a_noop() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	var fid := int(s["fid"])
	rs.begin([fid] as Array[int], [] as Array[int])
	rs.commit(Color.BLUE)  # never dragged the picker -- BLUE != the shape's actual RED fill
	assert_eq(doc.faces.get_face(fid).fill, Color.RED)
	assert_false(ctx.history.can_undo())
	assert_false(rs.active())


func test_commit_unchanged_skips_history() -> void:
	var s := _make()
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	rs.begin([int(s["fid"])] as Array[int], [] as Array[int])
	rs.preview(Color.RED)   # same as original
	rs.commit(Color.RED)
	assert_false(ctx.history.can_undo())


func test_edge_stroke_recolored_and_rolled_back() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var rs: RecolorSession = s["rs"]
	var eid := doc.edges.ids()[0]
	var original := doc.edges.get_edge(eid).stroke
	rs.begin([] as Array[int], [eid] as Array[int])
	rs.preview(Color.BLUE)
	assert_eq(doc.edges.get_edge(eid).stroke, Color.BLUE)
	rs.cancel()
	assert_eq(doc.edges.get_edge(eid).stroke, original)


## Multiple faces AND edges at once ("could be multiple", the Paint Selection toggle's whole point --
## see editor_shell._arm_paint_selection/_paint_selection_session) -- every one previews/commits/
## cancels together, as a single unit, not independently.
func test_multiple_faces_and_edges_recolor_and_roll_back_together() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RecolorSession = s["rs"]
	var fid1 := int(s["fid"])
	var layer := doc.layers.order()[0]
	var fid2 := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 4, layer, Color.YELLOW, Color.BLACK, 2)
	var eids := doc.edges.ids()
	assert_true(rs.begin([fid1, fid2] as Array[int], [eids[0], eids[1]] as Array[int]))
	rs.preview(Color.PURPLE)
	assert_eq(doc.faces.get_face(fid1).fill, Color.PURPLE)
	assert_eq(doc.faces.get_face(fid2).fill, Color.PURPLE)
	assert_eq(doc.edges.get_edge(eids[0]).stroke, Color.PURPLE)
	assert_eq(doc.edges.get_edge(eids[1]).stroke, Color.PURPLE)
	rs.commit(Color.PURPLE)
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_eq(doc.faces.get_face(fid1).fill, Color.RED)
	assert_eq(doc.faces.get_face(fid2).fill, Color.YELLOW)
