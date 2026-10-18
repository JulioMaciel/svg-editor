extends "res://tests/framework/test_case.gd"
## VertexEdgeOps (split out of topology_ops_test.gd).


## Same bug via the real user-facing entry point: dissolving a degree-3+ junction (Vertex-mode
## right-click / Delete key) falls back to delete_vertex -- its branch tips must not go dangling.
func test_dissolve_vertex_at_junction_prunes_orphaned_branch_tips() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var t2 := doc.vertices.add(Vector2i(-1, 0))
	var t3 := doc.vertices.add(Vector2i(0, 1))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, j, t2, 0)
	TopologyOps.connect_vertices(doc, j, t3, 0)
	VertexEdgeOps.dissolve_vertex(doc, j)  # degree 3 -> falls back to delete_vertex, not the reconnect path
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))
	assert_false(doc.vertices.has(t2))
	assert_false(doc.vertices.has(t3))


func test_insert_vertex_on_edge_splits_and_updates_loop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var e := doc.edges.get_edge(eid)
	var a := e.a
	var b := e.b
	var v := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2i(20, 20))
	assert_ne(v, -1)
	assert_eq(doc.vertices.size(), 5)
	assert_eq(doc.edges.size(), 5)        # removed 1, added 2
	assert_false(doc.edges.has(eid))      # original edge gone
	assert_ne(doc.edges.find_between(a, v), -1)
	assert_ne(doc.edges.find_between(v, b), -1)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(loop.size(), 5)
	var idx := -1
	for i in loop.size():
		if int(loop[i]) == v:
			idx = i
			break
	assert_ne(idx, -1)
	var prev := int(loop[(idx - 1 + loop.size()) % loop.size()])
	var nxt := int(loop[(idx + 1) % loop.size()])
	assert_true((prev == a and nxt == b) or (prev == b and nxt == a))


## insert_vertex_on_edge's position param widened from Vector2i to Vector2 for decimal-grid mode
## (see CLAUDE.md "Decimal (0.1) sub-grid") -- a fractional, 0.1-aligned split point must land
## exactly, not get rounded back to a whole cell.
func test_insert_vertex_on_edge_accepts_fractional_position() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var v := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2(20.3, 20.0))
	assert_ne(v, -1)
	assert_eq(doc.vertices.get_pos(v), Vector2(20.3, 20.0))


func test_insert_vertex_on_edge_at_endpoint_returns_existing_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var e := doc.edges.get_edge(eid)
	var a := e.a
	var b := e.b
	var vcount := doc.vertices.size()
	var ecount := doc.edges.size()
	var v_a := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2i(doc.vertices.get_pos(a)))
	assert_eq(v_a, a)
	assert_eq(doc.vertices.size(), vcount)
	assert_eq(doc.edges.size(), ecount)
	assert_true(doc.edges.has(eid))
	var v_b := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2i(doc.vertices.get_pos(b)))
	assert_eq(v_b, b)
	assert_eq(doc.vertices.size(), vcount)
	assert_eq(doc.edges.size(), ecount)
	assert_true(doc.edges.has(eid))


func test_dissolve_vertex_reverses_insert() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var v := VertexEdgeOps.insert_vertex_on_edge(doc, doc.edges.ids()[0], Vector2i(20, 20))
	assert_eq(doc.faces.get_face(fid).loop.size(), 5)
	VertexEdgeOps.dissolve_vertex(doc, v)
	assert_false(doc.vertices.has(v))
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)


func test_insert_vertex_on_edge_curved_splits_into_two_curved_halves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)  # bow peak near grid (5, 1.5)
	var v := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2i(5, 2))
	assert_ne(v, -1)
	var e1 := doc.edges.get_edge(doc.edges.find_between(v1, v))
	var e2 := doc.edges.get_edge(doc.edges.find_between(v, v2))
	assert_true(e1.is_curved())
	assert_true(e2.is_curved())


func test_dissolve_vertex_between_curved_edges_falls_back_to_straight() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(5, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var e0 := doc.edges.add(v0, v1, layer)
	var e1 := doc.edges.add(v1, v2, layer)
	doc.edges.get_edge(e0).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(e0).cp1 = Vector2(0, 3)
	doc.edges.get_edge(e1).curve = EdgeData.CurveKind.CUBIC
	doc.edges.get_edge(e1).cp1 = Vector2(1, -1)
	VertexEdgeOps.dissolve_vertex(doc, v1)
	var merged := doc.edges.get_edge(doc.edges.find_between(v0, v2))
	assert_not_null(merged)
	assert_false(merged.is_curved())


func test_dissolve_falls_back_to_cascade_when_not_two_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c := doc.vertices.add(Vector2i(5, 5))
	var p1 := doc.vertices.add(Vector2i(0, 0))
	var p2 := doc.vertices.add(Vector2i(10, 0))
	var p3 := doc.vertices.add(Vector2i(5, 10))
	doc.edges.add(c, p1, layer)
	doc.edges.add(c, p2, layer)
	doc.edges.add(c, p3, layer)
	VertexEdgeOps.dissolve_vertex(doc, c)
	assert_false(doc.vertices.has(c))
	assert_eq(doc.edges.size(), 0)   # 3 incident edges -> cascade removed all


## Two squares sharing no topology, with one corner of each at the same spot: merging that pair
## welds them into a single vertex that both shapes' loops now reference.
func test_merge_vertices_welds_two_coincident_corners() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 4), 2, layer, Color.BLUE)
	var va := int(doc.faces.get_face(a).loop[0])
	var vb := int(doc.faces.get_face(b).loop[0])
	var before := doc.vertices.size()
	VertexEdgeOps.merge_vertices(doc, [va, vb] as Array[int])
	assert_eq(doc.vertices.size(), before - 1)
	assert_false(doc.vertices.has(vb))
	assert_true(doc.vertices.has(va))


## The regression that matters for the find_between index: every edge that had `vb` as an endpoint
## must be findable under its NEW pair afterwards, and never under the old one.
func test_merge_vertices_keeps_find_between_consistent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(9, 4), 2, layer, Color.BLUE)
	var va := int(doc.faces.get_face(a).loop[0])
	var loop_b := doc.faces.get_face(b).loop
	var vb := int(loop_b[0])
	var vb_next := int(loop_b[1])
	assert_ne(doc.edges.find_between(vb, vb_next), -1)
	VertexEdgeOps.merge_vertices(doc, [va, vb] as Array[int])
	assert_eq(doc.edges.find_between(vb, vb_next), -1)     # the dead endpoint is gone from the index
	assert_ne(doc.edges.find_between(va, vb_next), -1)     # ...and the survivor's pair resolves
	# Nothing left in the store may still claim a merged-away endpoint.
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(e.a, vb)
		assert_ne(e.b, vb)
		assert_eq(doc.edges.find_between(e.a, e.b) != -1, true)


## A merge that would collapse an edge to zero length (both endpoints merged into one) drops it
## rather than leaving a degenerate edge behind -- and the index drops it too.
func test_merge_vertices_drops_edges_that_collapse() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v1 := int(loop[1])
	var before := doc.edges.size()
	VertexEdgeOps.merge_vertices(doc, [v0, v1] as Array[int])
	assert_lt(doc.edges.size(), before)
	# every surviving edge still resolves through the index
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)


func test_split_face_cuts_a_square_into_two_triangles() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var before_vertices := doc.vertices.size()
	var nfid := VertexEdgeOps.split_face(doc, fid, a, b)
	assert_ne(nfid, -1)
	# The new half gets its OWN coincident pair of vertices, never `a`/`b` themselves -- the two
	# halves must share no vertex/edge at all (see split_face's own doc comment).
	assert_eq(doc.vertices.size(), before_vertices + 2)
	assert_ne(doc.edges.find_between(a, b), -1)  # the kept half's own original chord
	assert_eq(doc.faces.get_face(fid).loop.size(), 3)
	assert_eq(doc.faces.get_face(nfid).loop.size(), 3)
	assert_true(doc.faces.get_face(fid).has_vertex(a))
	assert_true(doc.faces.get_face(fid).has_vertex(b))
	assert_false(doc.faces.get_face(nfid).has_vertex(a))
	assert_false(doc.faces.get_face(nfid).has_vertex(b))
	# The new half's own chord is a distinct edge at the exact same 2 positions as a/b.
	var new_positions: Array[Vector2] = []
	for v in doc.faces.get_face(nfid).loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	assert_has(new_positions, doc.vertices.get_pos(a))
	assert_has(new_positions, doc.vertices.get_pos(b))


func test_split_face_refuses_adjacent_vertices() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var before_edges := doc.edges.size()
	var before_faces := doc.faces.size()
	assert_eq(VertexEdgeOps.split_face(doc, fid, int(loop[0]), int(loop[1])), -1)  # adjacent
	assert_eq(VertexEdgeOps.split_face(doc, fid, int(loop[3]), int(loop[0])), -1)  # adjacent (wraparound)
	assert_eq(doc.edges.size(), before_edges)
	assert_eq(doc.faces.size(), before_faces)


func test_split_face_refuses_a_triangle() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_polygon_shape(doc,
			[Vector2i(0, 0), Vector2i(4, 0), Vector2i(2, 4)] as Array[Vector2i], layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(VertexEdgeOps.split_face(doc, fid, int(loop[0]), int(loop[2])), -1)


func test_split_face_refuses_when_a_vertex_is_not_on_the_face() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, layer, Color.BLUE)
	var a := int(doc.faces.get_face(fid).loop[0])
	var stray := int(doc.faces.get_face(other).loop[0])
	assert_eq(VertexEdgeOps.split_face(doc, fid, a, stray), -1)


func test_split_face_refuses_a_shape_component_master_and_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var master := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var master_loop := doc.faces.get_face(master).loop
	assert_eq(VertexEdgeOps.split_face(doc, master, int(master_loop[0]), int(master_loop[2])), -1)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)
	var instance_loop := doc.faces.get_face(instance_id).loop
	assert_eq(VertexEdgeOps.split_face(doc, instance_id, int(instance_loop[0]), int(instance_loop[2])), -1)


func test_split_face_carries_fill_gradient_pattern_and_layer_but_not_name_or_side_tags() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_name(fid, "Shield")
	doc.faces.set_side(fid, "left")
	var grad := FaceGradient.new()
	doc.faces.set_gradient(fid, grad)
	doc.faces.set_pattern(fid, 7)
	doc.faces.set_tint_target(fid, true)
	doc.faces.set_layer_outline_excluded(fid, true)
	var loop := doc.faces.get_face(fid).loop
	var nfid := VertexEdgeOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_true(nf.layer_outline_excluded)
	assert_true(nf.gradient != null)
	assert_false(is_same(nf.gradient, doc.faces.get_face(fid).gradient))  # cloned, not shared
	assert_eq(nf.pattern_recipe, 7)
	assert_eq(nf.tint_target, true)
	assert_eq(nf.layer, layer)
	assert_eq(nf.name, "")       # not carried -- would collide under the parent-name pattern
	assert_eq(nf.side, "")       # not carried
	assert_eq(doc.faces.get_face(fid).name, "Shield")  # original half keeps its own identity untouched


func test_split_face_carries_the_whole_painted_outline() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_outline(fid, 1.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	var loop := doc.faces.get_face(fid).loop
	var nfid := VertexEdgeOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.outline_width, 1.5)
	assert_eq(nf.outline_color, Color.BLUE)
	assert_eq(nf.outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(nf.outline_join, FaceData.OutlineJoin.ROUND)


func test_split_face_places_new_half_directly_behind_the_original() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var nfid := VertexEdgeOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	var order := doc.faces.ids()
	assert_eq(order[order.find(fid) - 1], nfid)


## Index integrity: every surviving edge resolves through find_between, and using_vertex reports
## both new faces for the chord's shared endpoints -- same discipline merge_vertices' own tests hold
## the store to (see test_merge_vertices_keeps_find_between_consistent above).
func test_split_face_keeps_store_indexes_consistent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := VertexEdgeOps.split_face(doc, fid, a, b)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)
	# `a`/`b` stay owned by the kept half only -- the new half never references them.
	var using_a := doc.faces.using_vertex(a)
	assert_has(using_a, fid)
	assert_false(using_a.has(nfid))
	var using_b := doc.faces.using_vertex(b)
	assert_has(using_b, fid)
	assert_false(using_b.has(nfid))


## The whole point of Split: the two halves must come out as fully independent shapes -- no shared
## vertex/edge means Shape-mode's click-select (TopologyQueries.connected_component, which floods
## through any shared vertex/edge) can never pull one half in while selecting the other.
func test_split_face_halves_do_not_flood_into_each_other() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := VertexEdgeOps.split_face(doc, fid, a, b)
	var comp_kept: Dictionary = TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	assert_eq(comp_kept["faces"], [fid])
	var comp_new: Dictionary = TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, nfid)
	assert_eq(comp_new["faces"], [nfid])


## Regression: the new half's loop swaps in a fresh pair of vertices for its 2 cut-line corners, but
## its OTHER 2 boundary sides (to the rest of the original loop) must still resolve to real edges --
## if those were left dangling on the OLD (now kept-half-only) vertices instead of rewired
## (_rewire_split_boundary_edge), the stale edge still bridged the two halves' vertex sets together
## in the flood graph even though neither FACE loop shared a vertex, which is exactly what caused
## Shape-mode's click-select to still pull both halves in together.
func test_split_face_new_half_boundary_edges_all_resolve() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := VertexEdgeOps.split_face(doc, fid, a, b)
	assert_eq(TopologyQueries.boundary_edge_ids(doc, nfid).size(), doc.faces.get_face(nfid).loop.size())
	assert_eq(TopologyQueries.boundary_edge_ids(doc, fid).size(), doc.faces.get_face(fid).loop.size())
	# And no edge anywhere still runs between a vertex of one half and a vertex of the other.
	var kept_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(fid).loop:
		kept_verts[int(v)] = true
	var new_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(nfid).loop:
		new_verts[int(v)] = true
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		var a_in_kept := kept_verts.has(e.a)
		var b_in_kept := kept_verts.has(e.b)
		var a_in_new := new_verts.has(e.a)
		var b_in_new := new_verts.has(e.b)
		assert_false((a_in_kept and b_in_new) or (a_in_new and b_in_kept))


## Regression for the OTHER branch of _rewire_split_boundary_edge: when a to-be-rewired boundary
## edge is also claimed by a genuinely different, unrelated face (two shapes explicitly glued
## together via a shared vertex/edge -- rare, but legal topology), that original edge must be left
## completely alone (the neighbor still needs it exactly as it was) and a fresh, separate edge
## minted for the new half instead of repointing the shared one out from under the neighbor.
func test_split_face_boundary_edge_shared_with_another_face_is_not_repointed() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v2 := int(loop[2])
	var v3 := int(loop[3])
	# A second shape explicitly glued to fid along edge (v2, v3) -- shares that edge, nothing else.
	var x := doc.vertices.add(doc.vertices.get_pos(v2) + Vector2(4, 0))
	var y := doc.vertices.add(doc.vertices.get_pos(v3) + Vector2(4, 0))
	var neighbor := doc.faces.add(PackedInt32Array([v2, x, y, v3]), layer, Color.BLUE)
	TopologyOps.connect_vertices(doc, v2, x, layer)
	TopologyOps.connect_vertices(doc, x, y, layer)
	TopologyOps.connect_vertices(doc, y, v3, layer)
	var shared_eid := doc.edges.find_between(v2, v3)  # already exists from add_default_shape
	assert_ne(shared_eid, -1)
	var nfid := VertexEdgeOps.split_face(doc, fid, v0, v2)
	assert_ne(nfid, -1)
	# The original shared edge is untouched, still connecting v2/v3, so the neighbor's own loop
	# still resolves in full.
	assert_true(doc.edges.has(shared_eid))
	var se := doc.edges.get_edge(shared_eid)
	assert_true((se.a == v2 and se.b == v3) or (se.a == v3 and se.b == v2))
	assert_eq(TopologyQueries.boundary_edge_ids(doc, neighbor).size(), 4)
	# The new half got its OWN separate edge to v3, using its own fresh copy of v2.
	var v2copy := int(doc.faces.get_face(nfid).loop[0])
	assert_ne(v2copy, v2)
	var new_eid := doc.edges.find_between(v2copy, v3)
	assert_ne(new_eid, -1)
	assert_ne(new_eid, shared_eid)


## Same polyline through space, listed either way round -- which endpoint an edge calls `a` may
## legitimately flip, but the curve it draws must not move.
func _same_polyline(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	var forward := true
	var backward := true
	var n := a.size()
	for i in n:
		if a[i].distance_to(b[i]) > 0.001:
			forward = false
		if a[i].distance_to(b[n - 1 - i]) > 0.001:
			backward = false
	return forward or backward


## Regression: _rewire_split_boundary_edge's repoint branch must preserve the edge's own a/b
## ORIENTATION. A CUBIC edge anchors cp1 to endpoint `a` and cp2 to endpoint `b` (see EdgeData's
## class doc), so forcing `a` = the new vertex when the stored edge ran the other way round
## (`a` = the untouched neighbor) silently re-anchors both handles to the opposite ends and the bow
## comes out garbled. The sibling branch of that same function already handles this, via
## CurveEdgeOps.copy_edge_curve's own `flip`.
func test_split_face_repointed_boundary_edge_keeps_its_curve_geometry() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v2 := int(loop[2])
	var v3 := int(loop[3])
	# The (v2, v3) side, stored BACKWARDS relative to the (old_v = v2, keep_v = v3) order the rewire
	# walks it in, and bowed with deliberately asymmetric handles so a swap is detectable.
	var eid := doc.edges.find_between(v2, v3)
	assert_ne(eid, -1)
	doc.edges.set_endpoints(eid, v3, v2)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, 1)
	e.cp2 = Vector2(0, 6)
	var before := e.sample(doc.vertices.get_pos(v3), doc.vertices.get_pos(v2), 8)

	var nfid := VertexEdgeOps.split_face(doc, fid, v0, v2)
	assert_ne(nfid, -1)
	var v2copy := int(doc.faces.get_face(nfid).loop[0])  # the new half's stand-in for v2
	assert_eq(doc.vertices.get_pos(v2copy), doc.vertices.get_pos(v2))
	var new_eid := doc.edges.find_between(v2copy, v3)
	assert_ne(new_eid, -1)
	var ne := doc.edges.get_edge(new_eid)
	var after := ne.sample(doc.vertices.get_pos(ne.a), doc.vertices.get_pos(ne.b), 8)
	assert_true(_same_polyline(before, after), "the rewired boundary edge's curve changed shape")


func test_split_candidate_face_picks_the_topmost_of_two_stacked_valid_faces() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var bottom := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var bottom_loop := doc.faces.get_face(bottom).loop
	var a := int(bottom_loop[0])
	var b := int(bottom_loop[2])
	# A second face sharing `a`/`b` themselves (not just their positions), with 2 fresh corners of
	# its own -- doc.faces.add's own loop array, so it lands after `bottom` in paint order (ids()).
	var c := doc.vertices.add(doc.vertices.get_pos(bottom_loop[1]) + Vector2(1, -1))
	var d := doc.vertices.add(doc.vertices.get_pos(bottom_loop[3]) + Vector2(-1, 1))
	var top := doc.faces.add(PackedInt32Array([a, c, b, d]), layer, Color.BLUE)
	assert_eq(VertexEdgeOps.split_candidate_face(doc, a, b), top)  # last in paint order wins


func test_split_candidate_face_returns_minus_one_when_no_legal_cut_exists() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(VertexEdgeOps.split_candidate_face(doc, int(loop[0]), int(loop[1])), -1)  # adjacent
	assert_eq(VertexEdgeOps.split_candidate_face(doc, -1, int(loop[0])), -1)
	assert_eq(VertexEdgeOps.split_candidate_face(doc, int(loop[0]), int(loop[0])), -1)


# --- hull_faces / hull_candidate_faces ---------------------------------------


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_split_keeps_both_halves_in_the_compound() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var loop := doc.faces.get_face(s["primary"]).loop
	var nfid := VertexEdgeOps.split_face(doc, s["primary"], int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	assert_eq(doc.faces.get_face(nfid).part_of, s["primary"])


## A 4x4 square whose top side (v0 -> v1) is a CUBIC, plus a second face welded onto that side.
func _split_fixture(doc: AssetDocument) -> Dictionary:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	var e := doc.edges.get_edge(doc.edges.find_between(ids[0], ids[1]))
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, -1.5)
	e.cp2 = Vector2(-1, -1.5)
	var f := doc.faces.add(ids, layer, Color.RED)
	# The neighbour walks the shared side the other way round.
	var top := doc.vertices.add(Vector2(2, -4))
	doc.edges.add(ids[1], top, layer)
	doc.edges.add(top, ids[0], layer)
	var g := doc.faces.add(PackedInt32Array([ids[1], ids[0], top]), layer, Color.BLUE)
	return {"f": f, "g": g, "ids": ids}


func _dense(doc: AssetDocument, fid: int) -> PackedVector2Array:
	return FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid), 0.001)


## Splitting a curved side into exact sub-curves changes no geometry: both faces that walk it get the
## new vertices (either way round) and still trace the very same outline.
func test_split_edge_exact_changes_no_geometry_and_threads_every_loop() -> void:
	var doc := AssetDocument.new()
	var fx := _split_fixture(doc)
	var ids: PackedInt32Array = fx["ids"]
	var e := doc.edges.get_edge(doc.edges.find_between(ids[0], ids[1]))
	var c := e.abs_controls(doc.vertices.get_pos(e.a), doc.vertices.get_pos(e.b))
	var p0 := doc.vertices.get_pos(e.a)
	var p1 := doc.vertices.get_pos(e.b)
	var area_f := PolyMath.signed_area(_dense(doc, fx["f"]))
	var area_g := PolyMath.signed_area(_dense(doc, fx["g"]))
	var ts := [0.0, 0.3, 0.7, 1.0]
	var curves: Array[PackedVector2Array] = []
	var points := PackedVector2Array()
	for i in 3:
		curves.append(Bezier.cubic_segment(p0, c[0], c[1], p1, ts[i], ts[i + 1]))
	points.append(curves[0][3])
	points.append(curves[1][3])
	var mids := VertexEdgeOps.split_edge_exact(doc, e.a, e.b, points, curves)
	assert_eq(mids.size(), 2)
	assert_eq(doc.faces.get_face(fx["f"]).loop.size(), 6)
	assert_eq(doc.faces.get_face(fx["g"]).loop.size(), 5)
	assert_eq(doc.edges.find_between(ids[0], ids[1]), -1)
	assert_lt(absf(PolyMath.signed_area(_dense(doc, fx["f"])) - area_f), 2e-3)
	assert_lt(absf(PolyMath.signed_area(_dense(doc, fx["g"])) - area_g), 2e-3)
	for i in 3:
		var chain := [ids[0], mids[0], mids[1], ids[1]]
		var piece := doc.edges.get_edge(doc.edges.find_between(chain[i], chain[i + 1]))
		assert_eq(piece.curve, EdgeData.CurveKind.CUBIC)
		var got := piece.abs_controls(doc.vertices.get_pos(piece.a), doc.vertices.get_pos(piece.b))
		assert_true(got[0].is_equal_approx(curves[i][1]) and got[1].is_equal_approx(curves[i][2]))


## A straight side splits into straight pieces, and a Line walking it gains the vertices too.
func test_split_edge_exact_splits_a_straight_side_and_a_line_chain() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([b, a]), layer)
	var p := Vector2(4, 0)
	var curves: Array[PackedVector2Array] = [PackedVector2Array([Vector2(0, 0), Vector2(0, 0), p, p]),
		PackedVector2Array([p, p, Vector2(10, 0), Vector2(10, 0)])]
	var mids := VertexEdgeOps.split_edge_exact(doc, a, b, PackedVector2Array([p]), curves)
	assert_eq(mids.size(), 1)
	assert_eq(doc.vertices.get_pos(mids[0]), p)
	assert_eq(doc.lines.get_line(lid).chain, PackedInt32Array([b, mids[0], a]))
	assert_false(doc.edges.get_edge(doc.edges.find_between(a, mids[0])).is_curved())
