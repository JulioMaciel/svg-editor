extends "res://tests/framework/test_case.gd"
## OutlineMint: the one loop that turns a planned outline ring into shapes (one per region, a gap of the silhouette a
## hole ring of its face, fresh vertices, deduped names). See .claude/docs/OUTLINE.md.


func _doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var ids := PackedInt32Array()
	for c: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _regions(doc: AssetDocument, layer: int) -> Array:
	return LayerOutline.plan(doc, layer, OutlineRecipe.new())["regions"]


## A closed straight subpath through `pts`.
func _subpath(pts: Array[Vector2]) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for pt in pts:
		sp.add_anchor(pt)
	return sp


func test_mint_ring_makes_one_named_shape_per_region() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var regions := _regions(doc, layer)
	assert_eq(regions.size(), 2)
	var out := OutlineMint.mint_ring(doc, layer, regions, Color.GREEN, "outline")
	assert_eq(out.size(), 2)
	var names: Array[String] = []
	for fid in out:
		names.append(doc.faces.get_face(fid).name)
		assert_eq(doc.faces.get_face(fid).fill, Color.GREEN)
		assert_false(doc.faces.get_face(fid).layer_outline, "flagging is the caller's")
		assert_eq(doc.faces.get_face(fid).part_of, -1)
	assert_eq(names, ["outline", "outline_2"] as Array[String])


## A region's holes are minted as hole rings of ONE face, on fresh vertices of their own -- no compound.
func test_a_regions_holes_become_hole_rings_of_its_face() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var outer := _subpath([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)] as Array[Vector2])
	var hole := _subpath([Vector2(4, 4), Vector2(6, 4), Vector2(6, 6), Vector2(4, 6)] as Array[Vector2])
	var region := {"outer": outer, "holes": [hole], "area": 96.0, "tol": 0.02}
	var out := OutlineMint.mint_ring(doc, layer, [region], Color.BLUE, "outline")
	assert_eq(out.size(), 1)
	var f := doc.faces.get_face(out[0])
	assert_eq(f.holes.size(), 1)
	assert_eq(f.holes[0].size(), 4)
	assert_eq(f.part_of, -1)
	var hole_poly := FaceBoundarySampler.hole_polygons(doc, f)[0]
	assert_lt(absf(absf(TopologyOps.signed_area(hole_poly)) - 4.0), 1e-6)
	for v in f.holes[0]:
		assert_false((f.loop as PackedInt32Array).has(v), "a hole shares no vertex with the outer")


func test_minted_shapes_share_no_vertex_with_the_art() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	var out := OutlineMint.mint_ring(doc, layer, _regions(doc, layer), Color.RED, "outline")
	var minted := doc.faces.get_face(out[0])
	for v in minted.loop:
		assert_false(doc.faces.get_face(art).has_vertex(int(v)))


func test_a_hidden_ring_mints_hidden() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var out := OutlineMint.mint_ring(doc, layer, _regions(doc, layer), Color.RED, "outline", true)
	assert_true(doc.faces.get_face(out[0]).hidden)
