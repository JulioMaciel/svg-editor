extends "res://tests/framework/test_case.gd"
## EditMarquee's pure helpers and EdgeChainSelect, split out of EditTool.


func test_in_rect_is_corner_order_independent() -> void:
	assert_true(EditMarquee.in_rect(Vector2(1, 1), Vector2(2, 2), Vector2(0, 0)))
	assert_false(EditMarquee.in_rect(Vector2(3, 1), Vector2(0, 0), Vector2(2, 2)))


func test_loop_in_rect_needs_every_vertex_inside() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(1, 1))
	var b := TopologyOps.vertex_at_or_create(doc, Vector2i(5, 5))
	assert_true(EditMarquee.loop_in_rect(doc, PackedInt32Array([a]), Vector2(0, 0), Vector2(2, 2)))
	assert_false(EditMarquee.loop_in_rect(doc, PackedInt32Array([a, b]), Vector2(0, 0), Vector2(2, 2)))
	assert_false(EditMarquee.loop_in_rect(doc, PackedInt32Array(), Vector2(0, 0), Vector2(2, 2)))


func test_chain_follows_a_straight_run_and_stops_at_a_sharp_corner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := TopologyOps.vertex_at_or_create(doc, Vector2i(0, 0))
	var v1 := TopologyOps.vertex_at_or_create(doc, Vector2i(10, 0))
	var v2 := TopologyOps.vertex_at_or_create(doc, Vector2i(20, 0))
	var v3 := TopologyOps.vertex_at_or_create(doc, Vector2i(20, 10))
	var e01 := TopologyOps.connect_vertices(doc, v0, v1, layer)
	var e12 := TopologyOps.connect_vertices(doc, v1, v2, layer)
	var e23 := TopologyOps.connect_vertices(doc, v2, v3, layer)
	var scope: Dictionary[int, bool] = {e01: true, e12: true, e23: true}
	var chain := EdgeChainSelect.chain(doc, e01, scope, 30.0)
	assert_true(chain.has(e01) and chain.has(e12))
	assert_false(chain.has(e23))
	assert_true(EdgeChainSelect.corner_angle_deg(doc, e12, e23, v2) > 80.0)
