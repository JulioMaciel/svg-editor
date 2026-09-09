extends "res://tests/framework/test_case.gd"
## EdgeStore: find_between (either direction, O(1) via the endpoint-pair index), using_vertex,
## JSON round-trip, z-order
## (bring_to_front/send_to_back/bring_forward/send_backward).


func test_find_between_either_direction() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	assert_eq(s.find_between(1, 2), e)
	assert_eq(s.find_between(2, 1), e)
	assert_eq(s.find_between(1, 3), -1)


func test_using_vertex() -> void:
	var s := EdgeStore.new()
	var e1 := s.add(1, 2, 0)
	var e2 := s.add(2, 3, 0)
	s.add(4, 5, 0)
	var using := s.using_vertex(2)
	assert_size(using, 2)
	assert_has(using, e1)
	assert_has(using, e2)


func test_ids_in_layer() -> void:
	var s := EdgeStore.new()
	s.add(1, 2, 0)
	var e := s.add(2, 3, 7)
	assert_eq(s.ids_in_layer(7), [e])


func test_set_hidden() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	assert_false(s.get_edge(e).hidden)
	s.set_hidden(e, true)
	assert_true(s.get_edge(e).hidden)
	s.set_hidden(e, false)
	assert_false(s.get_edge(e).hidden)


func test_set_name() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	s.set_name(e, "Border")
	assert_eq(s.get_edge(e).name, "Border")


func test_set_layer_reassigns() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	s.set_layer(e, 5)
	assert_eq(s.ids_in_layer(0), [])
	assert_eq(s.ids_in_layer(5), [e])


func test_json_round_trip_preserves_endpoints() -> void:
	var s := EdgeStore.new()
	s.add(7, 9, 1)
	var d := s.to_json()
	var s2 := EdgeStore.new()
	s2.from_json(d)
	assert_eq(s2.size(), 1)
	var id := s2.ids()[0]
	var e := s2.get_edge(id)
	assert_eq(e.a, 7)
	assert_eq(e.b, 9)
	assert_eq(e.layer, 1)


func test_bring_to_front_and_send_to_back() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	var c := s.add(3, 4, 0)
	assert_eq(s.ids_in_layer(0), [a, b, c])
	s.bring_to_front(a)
	assert_eq(s.ids_in_layer(0), [b, c, a])
	s.send_to_back(c)
	assert_eq(s.ids_in_layer(0), [c, b, a])


func test_bring_forward_and_send_backward_step_one() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	var c := s.add(3, 4, 0)
	s.bring_forward(a)
	assert_eq(s.ids_in_layer(0), [b, a, c])
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b, c])


func test_bring_forward_noop_when_already_frontmost() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	s.bring_forward(b)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_send_backward_noop_when_already_backmost() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_json_round_trip_preserves_order() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	s.bring_to_front(a)
	var d := s.to_json()
	var s2 := EdgeStore.new()
	s2.from_json(d)
	assert_eq(s2.ids_in_layer(0), [b, a])


# --- find_between's endpoint-pair index -------------------------------------
# find_between is O(1) via EdgeStore._by_pair (the canvas draw path calls it once per face loop side
# per frame, which used to make a redraw O(faces x loop x edges)). The whole risk of that index is
# it going stale, so every mutator that can move an edge between pairs is pinned here.

func test_find_between_after_remove() -> void:
	var s := EdgeStore.new()
	var id := s.add(1, 2, 0)
	s.remove(id)
	assert_eq(s.find_between(1, 2), -1)


## Coincident-but-unlinked duplicate edges between the same two vertices are a real, expected state
## (see .claude/docs/CURVES.md's Match Vertices). find_between returns the first-added, and removing
## it must fall through to the next -- not report the pair as gone.
func test_find_between_with_duplicate_edges_falls_through_on_remove() -> void:
	var s := EdgeStore.new()
	var first := s.add(1, 2, 0)
	var second := s.add(1, 2, 0)
	assert_ne(first, second)
	assert_eq(s.find_between(1, 2), first)
	s.remove(first)
	assert_eq(s.find_between(1, 2), second)
	s.remove(second)
	assert_eq(s.find_between(1, 2), -1)


func test_set_endpoints_moves_the_edge_between_pairs() -> void:
	var s := EdgeStore.new()
	var id := s.add(1, 2, 0)
	s.set_endpoints(id, 1, 9)
	assert_eq(s.find_between(1, 2), -1)
	assert_eq(s.find_between(1, 9), id)
	assert_eq(s.find_between(9, 1), id)


func test_add_with_id_redefining_an_id_drops_its_old_pair() -> void:
	var s := EdgeStore.new()
	var id := s.add(1, 2, 0)
	s.add_with_id(id, EdgeData.new(4, 5, 0))
	assert_eq(s.find_between(1, 2), -1)
	assert_eq(s.find_between(4, 5), id)
	assert_eq(s.size(), 1)


func test_clear_empties_the_index() -> void:
	var s := EdgeStore.new()
	s.add(1, 2, 0)
	s.clear()
	assert_eq(s.find_between(1, 2), -1)


func test_from_json_rebuilds_the_index() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	var round_trip := EdgeStore.new()
	round_trip.from_json(s.to_json())
	assert_eq(round_trip.find_between(2, 1), a)
	assert_eq(round_trip.find_between(3, 2), b)
	assert_eq(round_trip.find_between(1, 3), -1)


## The index must survive a whole-document snapshot restore, which is what every undo/redo does.
func test_index_survives_a_document_snapshot_restore() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v0, v1, doc.layers.order()[0])
	var snap := doc.snapshot()
	doc.edges.remove(eid)
	assert_eq(doc.edges.find_between(v0, v1), -1)
	doc.restore(snap)
	assert_eq(doc.edges.find_between(v0, v1), eid)


# --- _by_vertex index (using_vertex/touches_vertex are O(1) lookups now, not full scans) ---

func test_using_vertex_after_remove() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	s.remove(e)
	assert_empty(s.using_vertex(1))
	assert_false(s.touches_vertex(2))


func test_set_endpoints_repoints_the_vertex_index() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	s.set_endpoints(e, 1, 3)
	assert_has(s.using_vertex(1), e)
	assert_has(s.using_vertex(3), e)
	assert_empty(s.using_vertex(2))


func test_touches_vertex_matches_using_vertex() -> void:
	var s := EdgeStore.new()
	s.add(1, 2, 0)
	assert_true(s.touches_vertex(1))
	assert_false(s.touches_vertex(9))


func test_two_edges_on_a_shared_vertex_both_listed() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0)
	var b := s.add(2, 3, 0)
	assert_eq(s.using_vertex(2).size(), 2)
	s.remove(a)
	assert_eq(s.using_vertex(2), [b] as Array[int])


func test_vertex_index_survives_json_round_trip() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0)
	var t := EdgeStore.new()
	t.from_json(s.to_json())
	assert_has(t.using_vertex(2), e)
	assert_false(t.touches_vertex(9))


func test_clear_empties_the_vertex_index() -> void:
	var s := EdgeStore.new()
	s.add(1, 2, 0)
	s.clear()
	assert_false(s.touches_vertex(1))
