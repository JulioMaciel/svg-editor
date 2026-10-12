extends "res://tests/framework/test_case.gd"
## PieceBuilder turns a piece spec into grid geometry. These pin what a hand-authored character depends
## on: layer order and one level of nesting, exact cubic handles on the snapped grid, outlines in cells,
## hole rings, the live mirrored pair, the warnings, and that a build is deterministic.

const EPS := 0.001
const BG := Color(0.0, 0.0, 1.0, 1.0)


func _spec(layers: Array) -> Dictionary:
	return {
		"frame": {"origin": [0, 0], "scale": 16},
		"palette": {"skin": "#f0c090", "outline": "#140d12"},
		"layers": layers,
	}


func _build(spec: Dictionary) -> Dictionary:
	var doc := AssetDocument.new()
	var warnings := PieceBuilder.populate(doc, spec)
	return {"doc": doc, "warnings": warnings}


func test_layers_keep_spec_order_and_one_level_of_nesting() -> void:
	var sq := {"name": "sq", "d": "M 0 0 L 16 0 L 16 16 L 0 16 Z", "fill": "@skin"}
	var r := _build(_spec([
		{"name": "outfit", "shapes": []},
		{"name": "cape", "parent": "outfit", "shapes": [sq]},
		{"name": "belt", "parent": "outfit", "shapes": [sq]},
		{"name": "head", "shapes": []},
		{"name": "face", "parent": "head", "shapes": [sq]},
	]))
	var doc: AssetDocument = r["doc"]
	assert_eq(r["warnings"].size(), 0)
	var names: Array[String] = []
	for id in doc.layers.order():
		names.append(doc.layers.get_layer(id).name)
	assert_eq(names, ["outfit", "cape", "belt", "head", "face"])
	var outfit: int = doc.layers.order()[0]
	assert_eq(doc.layers.get_layer(doc.layers.order()[1]).parent_id, outfit)


func test_fill_slot_and_shape_name_land_on_the_face() -> void:
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "sq", "d": "M 0 0 L 160 0 L 160 160 L 0 160 Z", "fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.fill, Color("#f0c090"))
	assert_eq(f.name, "sq")
	assert_eq(f.loop.size(), 4)


func test_curved_side_keeps_its_handles_exact_on_the_snapped_grid() -> void:
	# Anchor 0 leaves with handle (40, -20) px; anchor 1 arrives with handle (120, -20) px.
	# Cells: start (0,0), end (10,0), handles (2.5,-1.25) and (7.5,-1.25).
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "c", "d": "M 0 0 C 40 -20 120 -20 160 0 L 160 160 L 0 160 Z", "fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	var curved: Array[EdgeData] = []
	for eid in doc.edges.ids():
		var side := doc.edges.get_edge(eid)
		if side.curve == EdgeData.CurveKind.CUBIC:
			curved.append(side)
	assert_eq(curved.size(), 1)
	var e: EdgeData = curved[0]
	assert_true(doc.vertices.get_pos(e.a).is_equal_approx(Vector2(0, 0)))
	assert_true(doc.vertices.get_pos(e.b).is_equal_approx(Vector2(10, 0)))
	assert_true((doc.vertices.get_pos(e.a) + e.cp1).is_equal_approx(Vector2(2.5, -1.25)))
	assert_true((doc.vertices.get_pos(e.b) + e.cp2).is_equal_approx(Vector2(7.5, -1.25)))


func test_every_vertex_sits_on_the_decimal_grid() -> void:
	# 0.07 cells and 1.04 cells are off-grid until the snap moves them.
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "t", "d": "M 1.12 0 L 161.1 0.8 L 80 160.3 Z", "fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		assert_true(TopologyOps.on_decimal_grid(p.x) and TopologyOps.on_decimal_grid(p.y))


func test_two_anchor_lens_is_padded_to_three_corners_keeping_its_curves() -> void:
	# Two anchors, two curved sides: a leaf. Its first side is split, so the ring gains a midpoint corner.
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "leaf", "d": "M 0 0 C 40 -40 120 -40 160 0 C 120 40 40 40 0 0 Z", "fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	assert_eq(r["warnings"].size(), 0)
	assert_eq(doc.faces.ids().size(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.loop.size(), 3)
	var curved := 0
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).curve == EdgeData.CurveKind.CUBIC:
			curved += 1
	assert_eq(curved, 3)


func test_outline_px_becomes_cell_width_with_round_join() -> void:
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "sq", "d": "M 0 0 L 160 0 L 160 160 L 0 160 Z", "fill": "@skin", "outline": {"px": 8}},
	]}]))
	var doc: AssetDocument = r["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_true(absf(f.outline_width - 0.5) < EPS)
	assert_eq(f.outline_align, FaceData.OutlineAlign.CENTER)
	assert_eq(f.outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(f.outline_color, Color("#140d12"))


func test_second_subpath_is_a_hole_ring_of_the_same_face() -> void:
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "ring", "d": "M 0 0 L 160 0 L 160 160 L 0 160 Z M 40 40 L 40 120 L 120 120 L 120 40 Z",
			"fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	assert_eq(doc.faces.ids().size(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0].size(), 4)


func test_pair_builds_a_live_mirror_about_the_axis() -> void:
	# Left half: a block from x = -6 to -2 cells, y 0 to 4 cells.
	var r := _build(_spec([{"name": "ear", "pair": true, "shapes": [
		{"name": "ear", "d": "M -96 0 L -32 0 L -32 64 L -96 64 Z", "fill": "@skin"},
	]}]))
	var doc: AssetDocument = r["doc"]
	assert_eq(r["warnings"].size(), 0)
	var master: int = doc.layers.order()[0]
	assert_true(doc.layers.get_layer(master).component_master)
	var inst := -1
	for id in doc.layers.order():
		if doc.layers.get_layer(id).instance_of == master:
			inst = id
	assert_ne(inst, -1)
	var mirror := doc.layers.get_layer(inst)
	assert_true(mirror.instance_flip_h)
	assert_eq(mirror.side, "right")
	assert_eq(mirror.name, "ear")
	var lo := INF
	var hi := -INF
	for fid in doc.faces.ids_in_layer(inst):
		for vid in doc.faces.get_face(fid).loop:
			lo = minf(lo, doc.vertices.get_pos(vid).x)
			hi = maxf(hi, doc.vertices.get_pos(vid).x)
	# The reflection of x in [-6, -2] about x = 0 is x in [2, 6].
	assert_true(absf(lo - 2.0) < EPS)
	assert_true(absf(hi - 6.0) < EPS)


func test_bad_input_is_reported_and_only_the_bad_piece_is_lost() -> void:
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "two", "d": "M 0 0 L 16 16 Z", "fill": "@skin"},
		{"name": "ghost", "d": "M 0 0 L 160 0 L 160 160 Z", "fill": "@nope"},
	]}]))
	var doc: AssetDocument = r["doc"]
	assert_eq(doc.faces.ids().size(), 1)
	assert_eq(r["warnings"].size(), 2)


func test_building_twice_gives_the_same_document() -> void:
	var spec := _spec([{"name": "a", "shapes": [
		{"name": "c", "d": "M 0 0 C 40 -20 120 -20 160 0 L 160 160 L 0 160 Z", "fill": "@skin",
			"outline": {"px": 6}},
	]}, {"name": "m", "pair": true, "shapes": [
		{"name": "m", "d": "M -96 0 L -32 0 L -32 64 L -96 64 Z", "fill": "@skin"},
	]}])
	var first: AssetDocument = _build(spec)["doc"]
	var second: AssetDocument = _build(spec)["doc"]
	assert_eq(first.to_json(), second.to_json())


func test_the_built_shape_shows_in_the_preview_render() -> void:
	var r := _build(_spec([{"name": "a", "shapes": [
		{"name": "sq", "d": "M -80 -80 L 80 -80 L 80 80 L -80 80 Z", "fill": "@skin"},
	]}]))
	var img := AssetPreviewRenderer.render(r["doc"], 8, BG, 128)
	var cx := int(img.get_width() * 0.5)
	var cy := int(img.get_height() * 0.5)
	assert_true(img.get_pixel(cx, cy) != BG)
