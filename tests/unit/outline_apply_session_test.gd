extends "res://tests/framework/test_case.gd"
## OutlineApplySession: live apply of a outline style to the selection. preview() links+resolves
## without history; commit() lands one undo step; cancel() restores the originals. Faces expand to
## their boundary edges (TopologyOps.boundary_edge_ids).


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var lib := OutlineStyleLibrary.new()
	var style_id := lib.add("Outline", Color.GREEN, 6)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "fid": fid, "lib": lib, "style_id": style_id, "bas": OutlineApplySession.new(ctx)}


func test_begin_false_when_nothing_targetable() -> void:
	var s := _make()
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	assert_false(bas.begin([] as Array[int], [] as Array[int], lib))
	assert_false(bas.active())


func test_begin_expands_face_to_boundary_edges() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	assert_true(bas.begin([int(s["fid"])] as Array[int], [] as Array[int], lib))
	assert_eq(doc.edges.size(), 4)  # the default square's 4 boundary edges all became targets


func test_preview_links_and_resolves_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(int(s["style_id"]))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.style, int(s["style_id"]))
	assert_eq(e.stroke, Color.GREEN)
	assert_eq(e.width, 6)
	assert_false(ctx.history.can_undo())


func test_commit_lands_single_undo_step() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var eid := doc.edges.ids()[0]
	var original_stroke := doc.edges.get_edge(eid).stroke
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(int(s["style_id"]))
	bas.commit(int(s["style_id"]))
	assert_eq(doc.edges.get_edge(eid).stroke, Color.GREEN)
	assert_false(bas.active())
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_eq(doc.edges.get_edge(eid).stroke, original_stroke)
	assert_eq(doc.edges.get_edge(eid).style, -1)


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var eid := doc.edges.ids()[0]
	var original_stroke := doc.edges.get_edge(eid).stroke
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(int(s["style_id"]))
	bas.cancel()
	assert_eq(doc.edges.get_edge(eid).stroke, original_stroke)
	assert_eq(doc.edges.get_edge(eid).style, -1)
	assert_false(ctx.history.can_undo())
	assert_false(bas.active())


func test_seed_style_is_first_target_edges_style() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var eid := doc.edges.ids()[0]
	doc.edges.get_edge(eid).style = 42
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	assert_eq(bas.seed_style(), 42)


func test_preview_copies_sketch_fields_onto_edge() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var sketchy_id := lib.add("Sketchy", Color.BLUE, 3, 0.4, 0.2, 2)
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(sketchy_id)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.roughness, 0.4)
	assert_eq(e.bowing, 0.2)
	assert_eq(e.sketch_passes, 2)


func test_preview_copies_outline_extras_onto_edge() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var fancy_id := lib.add("Fence", Color.BLUE, 3, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(fancy_id)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_cancel_restores_original_outline_extras() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var fancy_id := lib.add("Fence", Color.BLUE, 3, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(fancy_id)
	bas.cancel()
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 0.0)
	assert_eq(e.dash_gap, 0.0)
	assert_eq(e.cap, StrokeRibbon.Cap.ROUND)
	assert_eq(e.join, StrokeRibbon.Join.ROUND)
	assert_eq(e.line_count, 1)
	assert_eq(e.line_gap, 0.0)


func test_commit_minus_one_resets_outline_extras() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var fancy_id := lib.add("Fence", Color.BLUE, 3, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.commit(fancy_id)
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.commit(-1)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 0.0)
	assert_eq(e.cap, StrokeRibbon.Cap.ROUND)
	assert_eq(e.line_count, 1)


func test_commit_minus_one_clears_stroke_to_transparent() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var eid := doc.edges.ids()[0]
	# First link a real style so there's something to remove
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.commit(int(s["style_id"]))
	# Now unlink via -1
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.commit(-1)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.style, -1)
	assert_eq(e.stroke, Color.TRANSPARENT)
	assert_eq(e.width, 1)


func test_cancel_restores_original_sketch_fields() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var bas: OutlineApplySession = s["bas"]
	var lib: OutlineStyleLibrary = s["lib"]
	var sketchy_id := lib.add("Sketchy", Color.BLUE, 3, 0.4, 0.2, 2)
	var eid := doc.edges.ids()[0]
	bas.begin([] as Array[int], [eid] as Array[int], lib)
	bas.preview(sketchy_id)
	bas.cancel()
	var e := doc.edges.get_edge(eid)
	assert_eq(e.roughness, 0.0)
	assert_eq(e.bowing, 0.0)
	assert_eq(e.sketch_passes, 1)
