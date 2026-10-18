extends "res://tests/framework/test_case.gd"
## TopologyDelete (split out of topology_ops_test.gd).


func test_delete_vertex_cascades() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.connect_vertices(doc, v2, v3, 0)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyDelete.delete_vertex(doc, v2)
	assert_false(doc.vertices.has(v2))
	assert_eq(doc.edges.size(), 0)   # both edges used v2
	assert_eq(doc.faces.size(), 0)   # face used v2


## Regression: delete_vertex used to remove every connected edge/face outright without checking
## whether that stranded some OTHER vertex with zero remaining owners -- a junction vertex's branch
## tips went dangling instead of being pruned like delete_edge already prunes its own two endpoints.
func test_delete_vertex_prunes_orphaned_neighbors() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var t2 := doc.vertices.add(Vector2i(-1, 0))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, j, t2, 0)
	TopologyDelete.delete_vertex(doc, j)
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))  # left with zero owners -- must not linger as an orphan
	assert_false(doc.vertices.has(t2))


func test_delete_vertex_keeps_neighbor_still_used_elsewhere() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var other := doc.vertices.add(Vector2i(2, 0))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, t1, other, 0)
	TopologyDelete.delete_vertex(doc, j)
	assert_false(doc.vertices.has(j))
	assert_true(doc.vertices.has(t1))  # still used by the t1-other edge
	assert_true(doc.vertices.has(other))


func test_delete_edge_prunes_orphaned_endpoints() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyDelete.delete_edge(doc, eid)
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))


func test_delete_edge_keeps_endpoint_still_in_use() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.connect_vertices(doc, v2, v3, 0)
	TopologyDelete.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1) == false)   # v1 only used by the deleted edge
	assert_true(doc.vertices.has(v2))            # still used by v2-v3
	assert_true(doc.vertices.has(v3))


func test_delete_edge_keeps_endpoint_still_in_face() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyDelete.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func test_delete_edge_or_straighten_keeps_straight_edge() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyDelete.delete_edge_or_straighten(doc, eid)
	assert_true(doc.edges.has(eid))
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func test_delete_edge_or_straighten_reverts_curved_edge_to_straight() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, 0.5)
	TopologyDelete.delete_edge_or_straighten(doc, eid)
	assert_true(doc.edges.has(eid))
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2.ZERO)  # handle offset cleared, unlike right-click straighten


func test_delete_layer_removes_its_entities() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, extra)
	doc.edges.add(v1, v2, base)
	TopologyDelete.delete_layer(doc, extra)
	assert_false(doc.layers.has(extra))
	assert_eq(doc.edges.ids_in_layer(extra).size(), 0)
	assert_eq(doc.edges.ids_in_layer(base).size(), 1)


## Deleting a top-level layer cascades into its own sub-layers (and THEIR entities) too -- one level
## only, see LayerData.parent_id.
func test_delete_layer_cascades_into_sub_layers() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, sub)
	doc.edges.add(v1, v2, base)
	TopologyDelete.delete_layer(doc, parent)
	assert_false(doc.layers.has(parent))
	assert_false(doc.layers.has(sub))
	assert_eq(doc.edges.ids_in_layer(sub).size(), 0)
	assert_eq(doc.edges.ids_in_layer(base).size(), 1)


## Deleting a sub-layer directly removes only itself -- its parent and any siblings are untouched.
func test_delete_layer_on_a_sub_layer_only_removes_itself() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent)
	TopologyDelete.delete_layer(doc, sub)
	assert_true(doc.layers.has(parent))
	assert_false(doc.layers.has(sub))


## Regression: delete_layer must prune vertices left with no remaining edge/face after the whole
## layer's own edges/faces are gone -- unlike delete_edge/delete_face, the removed entities here
## don't go through those per-item ops (which already prune their own endpoints), so delete_layer
## has to do it itself. A vertex shared with a face/edge on ANOTHER still-existing layer must
## survive untouched.
func test_delete_layer_prunes_orphaned_vertices() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(1, 0))
	var v2 := doc.vertices.add(Vector2i(1, 1))
	doc.edges.add(v0, v1, extra)
	doc.edges.add(v1, v2, extra)
	# v1 also belongs to a shape kept on `base` -- must survive the delete.
	var shared := doc.vertices.add(Vector2i(5, 0))
	doc.edges.add(v0, shared, base)
	TopologyDelete.delete_layer(doc, extra)
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))
	assert_true(doc.vertices.has(v0))
	assert_true(doc.vertices.has(shared))


func test_delete_line_removes_the_line_and_its_exclusive_chain_vertices() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	TopologyDelete.delete_line(doc, lid)
	assert_null(doc.lines.get_line(lid))
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))


func test_delete_line_keeps_a_chain_vertex_still_used_by_a_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var shared_vid := int(doc.faces.get_face(fid).loop[0])
	var v2 := doc.vertices.add(Vector2(40, 40))
	doc.edges.add(shared_vid, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([shared_vid, v2]), layer)
	TopologyDelete.delete_line(doc, lid)
	assert_null(doc.lines.get_line(lid))
	assert_true(doc.vertices.has(shared_vid))  # still owned by the face
	assert_false(doc.vertices.has(v2))  # exclusively the line's own


func test_delete_line_on_unknown_id_is_a_noop() -> void:
	var doc := AssetDocument.new()
	var before := doc.vertices.size()
	TopologyDelete.delete_line(doc, 999)  # must not crash
	assert_eq(doc.vertices.size(), before)


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_delete_shape_on_the_primary_deletes_every_part() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	TopologyDelete.delete_shape(doc, s["primary"])
	assert_null(doc.faces.get_face(s["part"]))
	assert_not_null(doc.faces.get_face(s["other"]))
