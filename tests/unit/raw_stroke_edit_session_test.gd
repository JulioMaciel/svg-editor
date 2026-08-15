extends "res://tests/framework/test_case.gd"
## RawStrokeEditSession: live-preview raw stroke field edits (color/width/cap/join/dash/lines) on
## one or more edges. preview() mutates without history; commit() lands one undo step (reverting to
## the original); cancel() restores with no history.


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


func _gradient_fields(stops: Array[FaceGradient.Stop], cap: int = StrokeRibbon.Cap.ROUND,
		tip_fade: bool = false) -> Dictionary:
	var f := _fields(Color.BLACK, 1)
	f["cap"] = cap
	f["gradient_stops"] = stops
	f["gradient_tip_fade"] = tip_fade
	return f


func test_seed_values_includes_empty_gradient_stops_when_flat() -> void:
	var s := _make()
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([int(s["eid"])] as Array[int])
	assert_empty(rs.seed_values()["gradient_stops"])


func test_seed_values_includes_existing_gradient_stops() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	var stops: Array[FaceGradient.Stop] = rs.seed_values()["gradient_stops"]
	assert_eq(stops.size(), 2)
	assert_eq(stops[0].color, Color.RED)


func test_preview_with_gradient_stops_writes_edge_gradient() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	rs.preview(_gradient_fields(stops))
	var e := doc.edges.get_edge(eid)
	assert_not_null(e.gradient)
	assert_eq(e.gradient.stops.size(), 2)
	assert_eq(e.stroke, Color.RED)  # resolved-cache resync to the first stop


func test_commit_gradient_lands_single_undo_step_reverting_to_flat() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var eid := int(s["eid"])
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	rs.preview(_gradient_fields(stops))
	rs.commit(_gradient_fields(stops))
	assert_not_null(doc.edges.get_edge(eid).gradient)
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_null(doc.edges.get_edge(eid).gradient)  # one undo reverts all the way back to flat
	assert_eq(doc.edges.get_edge(eid).stroke, Color.BLACK)


func test_committing_flat_over_an_existing_gradient_clears_it() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	rs.commit(_fields(Color.GREEN, 2))  # no gradient_stops key -> flat
	assert_null(doc.edges.get_edge(eid).gradient)
	assert_eq(doc.edges.get_edge(eid).stroke, Color.GREEN)


func test_seed_values_includes_existing_gradient_tip_fade() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	eg.tip_fade = true
	doc.edges.set_gradient(eid, eg)
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	assert_true(bool(rs.seed_values()["gradient_tip_fade"]))


## The Butt-cap-only gate lives here -- the one choke point every apply (live preview AND commit)
## goes through -- not at render time. A non-Butt cap silently drops tip_fade even though the popup
## carried it through (defends against a stale checked box surviving a cap change, see
## ColorEditPopup._refresh_tip_fade_visibility's own doc comment).
func test_preview_gradient_tip_fade_only_applies_when_cap_is_butt() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	var stops: Array[FaceGradient.Stop] = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	rs.preview(_gradient_fields(stops, StrokeRibbon.Cap.ROUND, true))
	assert_false(doc.edges.get_edge(eid).gradient.tip_fade)
	rs.preview(_gradient_fields(stops, StrokeRibbon.Cap.BUTT, true))
	assert_true(doc.edges.get_edge(eid).gradient.tip_fade)


func test_cancel_restores_original_gradient() -> void:
	var s := _make()
	var doc: AssetDocument = s["doc"]
	var eid := int(s["eid"])
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var rs: RawStrokeEditSession = s["rs"]
	rs.begin([eid] as Array[int])
	rs.preview(_fields(Color.GREEN, 2))  # flat preview, clears the gradient live
	assert_null(doc.edges.get_edge(eid).gradient)
	rs.cancel()
	var restored := doc.edges.get_edge(eid).gradient
	assert_not_null(restored)
	assert_eq(restored.stops.size(), 2)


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
