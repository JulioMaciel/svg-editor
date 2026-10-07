extends "res://tests/framework/test_case.gd"
## CompoundMerge: two pieces of one compound merge in place exactly when their union is ONE hole-free
## ring that draws as the two did -- see .claude/docs/COMPOUND_SHAPES.md "Re-merging after a cut".


func _rect(doc: AssetDocument, layer: int, corners: Array, fill: Color = Color.BLUE) -> int:
	var ids := PackedInt32Array()
	for c: Vector2 in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, fill)


## Two pieces meeting along x = 4 by POSITION, each with its own vertices: [primary, part].
func _pair(doc: AssetDocument, layer: int, part_fill: Color = Color.BLUE) -> Array[int]:
	var primary := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var part := _rect(doc, layer, [Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4)], part_fill)
	doc.faces.get_face(part).part_of = primary
	doc.faces.get_face(primary).name = "Belt"
	return [primary, part]


## A 10x10 frame around a 4x4 hole, split at x = 5 into two pieces that meet along TWO seams: [left,
## right], left the primary.
func _frame(doc: AssetDocument, layer: int) -> Array[int]:
	var left := _rect(doc, layer, [Vector2(0, 0), Vector2(5, 0), Vector2(5, 3), Vector2(3, 3),
		Vector2(3, 7), Vector2(5, 7), Vector2(5, 10), Vector2(0, 10)])
	var right := _rect(doc, layer, [Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10),
		Vector2(5, 7), Vector2(7, 7), Vector2(7, 3), Vector2(5, 3)])
	doc.faces.get_face(right).part_of = left
	return [left, right]


## Every face of `doc` as the `fresh` set -- as if the calling op had just minted them all.
func _all(doc: AssetDocument) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		out[fid] = true
	return out


func _positions(doc: AssetDocument, fid: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in doc.faces.get_face(fid).loop:
		out.append(doc.vertices.get_pos(int(v)))
	return out


func test_pieces_sharing_one_seam_merge_into_the_primary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	var gone := CompoundMerge.merge(doc, pair[0], _all(doc))
	assert_eq(gone, [pair[1]] as Array[int])
	assert_false(doc.faces.has(pair[1]))
	var f := doc.faces.get_face(pair[0])
	assert_eq(f.part_of, -1)
	assert_eq(f.name, "Belt", "the primary keeps its identity")
	assert_eq(_positions(doc, pair[0]), [Vector2(4, 4), Vector2(0, 4), Vector2(0, 0), Vector2(4, 0),
		Vector2(8, 0), Vector2(8, 4)] as Array[Vector2])
	assert_eq(doc.faces.ids().size(), 1)
	assert_eq(doc.edges.size(), 6, "both halves of the seam are gone")
	assert_eq(doc.vertices.size(), 6, "the part's run-end twins are gone")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## Two pieces the calling op did not mint are a user's own Split of a compound piece: kept. One fresh
## piece is enough to merge the pair.
func test_only_a_pair_holding_a_fresh_piece_merges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	var none: Dictionary[int, bool] = {}
	assert_empty(CompoundMerge.merge(doc, pair[0], none))
	assert_eq(doc.faces.ids().size(), 2)
	var one: Dictionary[int, bool] = {pair[1]: true}
	assert_eq(CompoundMerge.merge(doc, pair[0], one), [pair[1]] as Array[int])


func test_pieces_around_a_hole_stay_apart() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var frame := _frame(doc, layer)
	var before := doc.to_json()
	assert_empty(CompoundMerge.merge(doc, frame[0], _all(doc)))
	assert_eq(doc.to_json(), before, "two seams: the union would hold the hole")


func test_pieces_painted_differently_stay_apart() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer, Color.GREEN)
	assert_empty(CompoundMerge.merge(doc, pair[0], _all(doc)))
	assert_eq(doc.faces.ids().size(), 2)


func test_pieces_with_a_different_layer_outline_exclusion_stay_apart() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	doc.faces.get_face(pair[1]).layer_outline_excluded = true
	assert_empty(CompoundMerge.merge(doc, pair[0], _all(doc)))
	assert_eq(doc.faces.ids().size(), 2)


## `gone`'s area would move to `keep`'s z-slot, under a shape drawn between the two.
func test_a_shape_drawn_between_the_pieces_blocks_the_merge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var between := _rect(doc, layer, [Vector2(5, 1), Vector2(7, 1), Vector2(7, 3), Vector2(5, 3)], Color.RED)
	var part := _rect(doc, layer, [Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4)])
	doc.faces.get_face(part).part_of = primary
	assert_empty(CompoundMerge.merge(doc, primary, _all(doc)))
	assert_true(doc.faces.has(part))
	# ...and once it no longer overlaps, the seam goes.
	for v in doc.faces.get_face(between).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(0, 10))
	assert_eq(CompoundMerge.merge(doc, primary, _all(doc)), [part] as Array[int])


## `gone`'s sides beside the run are re-pointed, not re-minted: the same edge, the same curve.
func test_a_curved_side_beside_the_seam_keeps_its_edge_and_curve() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	var part_loop := doc.faces.get_face(pair[1]).loop
	var eid := doc.edges.find_between(int(part_loop[0]), int(part_loop[1]))  # (4,0) -> (8,0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, -1)
	e.cp2 = Vector2(-1, -1)
	var far := int(part_loop[1])
	CompoundMerge.merge(doc, pair[0], _all(doc))
	var loop := doc.faces.get_face(pair[0]).loop
	var at_4_0 := int(loop[3])
	assert_eq(doc.vertices.get_pos(at_4_0), Vector2(4, 0))
	assert_eq(doc.edges.find_between(at_4_0, far), eid)
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(e.cp1, Vector2(1, -1))
	assert_eq(e.cp2, Vector2(-1, -1))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## Merges repeat until nothing qualifies: a row of three pieces becomes one face.
func test_a_chain_of_pieces_merges_down_to_one_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	var third := _rect(doc, layer, [Vector2(8, 0), Vector2(12, 0), Vector2(12, 4), Vector2(8, 4)])
	doc.faces.get_face(third).part_of = pair[0]
	assert_eq(CompoundMerge.merge(doc, pair[0], _all(doc)).size(), 2)
	assert_eq(doc.faces.ids(), [pair[0]] as Array[int])
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A piece carrying something the merge would lose -- here a vertex colour on its seam end -- stays.
func test_a_coloured_seam_vertex_blocks_the_merge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pair := _pair(doc, layer)
	doc.vertices.set_color(int(doc.faces.get_face(pair[1]).loop[0]), Color.YELLOW)
	assert_empty(CompoundMerge.merge(doc, pair[0], _all(doc)))
