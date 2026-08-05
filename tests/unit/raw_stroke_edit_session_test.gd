extends "res://tests/framework/test_case.gd"
## RawStrokeEditSession: live-preview raw stroke field edits (color/width/cap/join/dash/lines) on
## one or more standalone-line edges, never touching `style`. preview() mutates without history;
## commit() lands one undo step (reverting to the original); cancel() restores with no history.


func _make() -> Dictionary:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	var eid: int = doc.edges.ids()[0]
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	return {"doc": doc, "ctx": ctx, "eid": eid, "rs": RawStrokeEditSession.new(ctx)}


func _fields(c: Color, w: int) -> Dictionary:
	return {"stroke": c, "width": w, "roughness": 0.0, "bowing": 0.0, "sketch_passes": 1,
		"dash_length": 0.0, "dash_gap": 0.0, "cap": StrokeRibbon.Cap.ROUND,
		"join": StrokeRibbon.Join.ROUND, "line_count": 1, "line_gap": 0.0}


func test_begin_false_when_nothing_to_edit() -> void:
	var s := _make()
	var rs: RawStrokeEditSession = s["rs"]
	assert_false(rs.begin([] as Array[int]))
	assert_false(rs.active())


func test_seed_values_is_current_edge_fields() -> void:
	var s := _make()
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([int(s["eid"])] as Array[int])
	var seed := rs.seed_values()
	assert_eq(seed["stroke"], Color.BLACK)
	assert_eq(seed["width"], 1)


func test_preview_applies_without_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RawStrokeEditSession = s["rs"]
	var eid := int(s["eid"])
	rs.begin([eid] as Array[int])
	rs.preview(_fields(Color.GREEN, 5))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.stroke, Color.GREEN)
	assert_eq(e.width, 5)
	assert_eq(e.style, -1)  # never links a OutlineStyle
	assert_false(ctx.history.can_undo())


func test_commit_lands_single_undo_step() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RawStrokeEditSession = s["rs"]
	var eid := int(s["eid"])
	rs.begin([eid] as Array[int])
	rs.preview(_fields(Color.GREEN, 5))
	rs.commit(_fields(Color.GREEN, 5))
	assert_eq(doc.edges.get_edge(eid).stroke, Color.GREEN)
	assert_false(rs.active())
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_eq(doc.edges.get_edge(eid).stroke, Color.BLACK)  # one undo reverts the whole edit
	assert_eq(doc.edges.get_edge(eid).width, 1)


func test_cancel_restores_original_no_history() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var rs: RawStrokeEditSession = s["rs"]
	var eid := int(s["eid"])
	rs.begin([eid] as Array[int])
	rs.preview(_fields(Color.GREEN, 5))
	rs.cancel()
	assert_eq(doc.edges.get_edge(eid).stroke, Color.BLACK)
	assert_eq(doc.edges.get_edge(eid).width, 1)
	assert_false(ctx.history.can_undo())
	assert_false(rs.active())


func test_applies_to_every_target_edge_in_a_whole_line_chain() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], layer, Color.BLACK, 1)
	var chain: Array[int] = TopologyOps.layer_shapes(doc, layer)[0]["edge_ids"]
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.history = History.new()
	var rs := RawStrokeEditSession.new(ctx)
	rs.begin(chain)
	rs.preview(_fields(Color.BLUE, 3))
	for eid in chain:
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.BLUE)
		assert_eq(e.width, 3)
