extends "res://tests/framework/test_case.gd"
## SvgTree: add/remove/reparent link bookkeeping, paint order (depth-first, later = on top),
## composed transforms and opacity in draw_list, the needs_raster "emit whole, do not descend" rule,
## cycle refusal in reparent, and from_json's root-down relink repairing a corrupt child graph.


func _tree() -> SvgTree:
	return SvgTree.new()


func test_add_appends_roots_in_order() -> void:
	var t := _tree()
	var a := t.add()
	var b := t.add()
	assert_eq(t.roots(), PackedInt32Array([a, b]))
	assert_eq(t.size(), 2)


func test_add_under_parent_links_both_ways() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	var p := t.add(SvgNode.Kind.PATH, g)
	assert_eq(t.children_of(g), PackedInt32Array([p]))
	assert_eq(t.get_node(p).parent_id, g)
	assert_eq(t.roots(), PackedInt32Array([g]))


func test_add_at_index_inserts_below_existing_sibling() -> void:
	var t := _tree()
	var a := t.add()
	var b := t.add(SvgNode.Kind.PATH, -1, 0)
	assert_eq(t.roots(), PackedInt32Array([b, a]))


func test_add_with_unknown_parent_falls_back_to_root() -> void:
	var t := _tree()
	var a := t.add(SvgNode.Kind.PATH, 999)
	assert_eq(t.get_node(a).parent_id, -1)
	assert_eq(t.roots(), PackedInt32Array([a]))


func test_remove_takes_the_whole_subtree_and_reports_it() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	var p1 := t.add(SvgNode.Kind.PATH, g)
	var p2 := t.add(SvgNode.Kind.PATH, g)
	var other := t.add()
	var removed := t.remove(g)
	assert_eq(removed.size(), 3)
	assert_has_all(removed, [g, p1, p2])
	assert_false(t.has(p1))
	assert_true(t.has(other))
	assert_eq(t.roots(), PackedInt32Array([other]))


func test_remove_unknown_id_is_a_no_op() -> void:
	var t := _tree()
	t.add()
	assert_empty(t.remove(999))
	assert_eq(t.size(), 1)


func test_reparent_moves_between_groups() -> void:
	var t := _tree()
	var g1 := t.add(SvgNode.Kind.GROUP)
	var g2 := t.add(SvgNode.Kind.GROUP)
	var p := t.add(SvgNode.Kind.PATH, g1)
	assert_true(t.reparent(p, g2))
	assert_empty(t.children_of(g1))
	assert_eq(t.children_of(g2), PackedInt32Array([p]))
	assert_eq(t.get_node(p).parent_id, g2)


func test_reparent_into_own_descendant_is_refused() -> void:
	var t := _tree()
	var outer := t.add(SvgNode.Kind.GROUP)
	var inner := t.add(SvgNode.Kind.GROUP, outer)
	assert_false(t.reparent(outer, inner))
	assert_eq(t.children_of(outer), PackedInt32Array([inner]))
	assert_eq(t.get_node(outer).parent_id, -1)


func test_reparent_to_self_is_refused() -> void:
	var t := _tree()
	var a := t.add()
	assert_false(t.reparent(a, a))


func test_move_to_index_reorders_siblings() -> void:
	var t := _tree()
	var a := t.add()
	var b := t.add()
	var c := t.add()
	assert_true(t.move_to_index(c, 0))
	assert_eq(t.roots(), PackedInt32Array([c, a, b]))


func test_world_transform_composes_down_the_chain() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D(0.0, Vector2(10, 0))
	var p := t.add(SvgNode.Kind.PATH, g)
	t.get_node(p).transform = Transform2D(0.0, Vector2(0, 5))
	assert_eq(t.world_transform(p) * Vector2.ZERO, Vector2(10, 5))


func test_draw_list_is_depth_first_paint_order() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	var under := t.add(SvgNode.Kind.PATH, g)
	var over := t.add(SvgNode.Kind.PATH)
	var order: Array[int] = []
	for e in t.draw_list():
		order.append(int(e["id"]))
	assert_eq(order, [under, over])


func test_draw_list_omits_groups_but_composes_their_transform() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D(0.0, Vector2(3, 4))
	t.get_node(g).opacity = 0.5
	var p := t.add(SvgNode.Kind.PATH, g)
	t.get_node(p).opacity = 0.5
	var list := t.draw_list()
	assert_size(list, 1)
	assert_eq(int(list[0]["id"]), p)
	var xf: Transform2D = list[0]["xform"]
	assert_eq(xf * Vector2.ZERO, Vector2(3, 4))
	assert_eq(float(list[0]["opacity"]), 0.25)


func test_draw_list_skips_hidden_subtrees() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).visible = false
	t.add(SvgNode.Kind.PATH, g)
	var shown := t.add(SvgNode.Kind.PATH)
	var list := t.draw_list()
	assert_size(list, 1)
	assert_eq(int(list[0]["id"]), shown)


func test_draw_list_include_hidden_returns_everything() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).visible = false
	t.add(SvgNode.Kind.PATH, g)
	assert_size(t.draw_list(true), 1)


func test_needs_raster_group_is_emitted_whole_and_not_descended() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).needs_raster = true
	t.add(SvgNode.Kind.PATH, g)
	var list := t.draw_list()
	assert_size(list, 1)
	assert_eq(int(list[0]["id"]), g)


## counts() backs the status bar (see StatusBar.set_model_counts) -- unlike draw_list(), it must
## count a GROUP node, a HIDDEN subtree, and every anchor of a multi-subpath PATH.
func test_counts_covers_groups_hidden_nodes_and_multi_subpath_anchors() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	var p := t.add(SvgNode.Kind.PATH, g)
	var sp1 := SvgSubpath.new()
	sp1.anchors = PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2(1, 1)])
	sp1.in_handles.resize(3)
	sp1.out_handles.resize(3)
	var sp2 := SvgSubpath.new()
	sp2.anchors = PackedVector2Array([Vector2(5, 5), Vector2(6, 5)])
	sp2.in_handles.resize(2)
	sp2.out_handles.resize(2)
	t.get_node(p).subpaths = [sp1, sp2]
	var hidden := t.add(SvgNode.Kind.PATH)
	t.get_node(hidden).visible = false
	t.get_node(hidden).subpaths = [sp2]

	var c := t.counts()
	assert_eq(c["nodes"], 3)
	assert_eq(c["groups"], 1)
	assert_eq(c["paths"], 2)
	assert_eq(c["subpaths"], 3)  # sp1 + sp2 on `p`, plus sp2 on the hidden node
	assert_eq(c["anchors"], 7)  # 3 + 2 on `p`, plus 2 on the hidden node


func test_json_round_trip_preserves_structure_and_paint() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).name = "Body"
	var p := t.add(SvgNode.Kind.PATH, g)
	var node := t.get_node(p)
	node.fill = Color("336699")
	node.stroke_none = false
	node.stroke = Color("112233")
	node.stroke_width = 0.4
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(2, 0))
	sp.add_anchor(Vector2(2, 2))
	node.subpaths = [sp]

	var back := SvgTree.new()
	back.from_json(t.to_json())
	assert_eq(back.roots(), PackedInt32Array([g]))
	assert_eq(back.children_of(g), PackedInt32Array([p]))
	assert_eq(back.get_node(g).name, "Body")
	var bn := back.get_node(p)
	assert_eq(bn.fill, Color("336699"))
	assert_false(bn.stroke_none)
	assert_eq(bn.stroke_width, 0.4)
	assert_size(bn.subpaths, 1)
	assert_eq(bn.subpaths[0].anchors.size(), 3)


func test_from_json_relinks_a_cyclic_child_graph_without_hanging() -> void:
	# A corrupt/hand-edited file listing a cycle must come back acyclic -- world_transform walks
	# parent links upward with no depth guard, so a surviving cycle would hang the app.
	var back := SvgTree.new()
	back.from_json({
		"next_id": 3,
		"roots": [],
		"items": {
			"1": {"kind": SvgNode.Kind.GROUP, "children": [2]},
			"2": {"kind": SvgNode.Kind.GROUP, "children": [1]},
		},
	})
	assert_eq(back.size(), 2)
	# Whichever it rooted, the other is its child and the back-link is gone.
	var root := back.roots()[0]
	assert_eq(back.roots().size(), 1)
	assert_eq(back.get_node(root).parent_id, -1)
	var child := back.children_of(root)[0]
	assert_empty(back.children_of(child))
	back.world_transform(child)  # must terminate


func test_from_json_reroots_a_node_nobody_lists() -> void:
	var back := SvgTree.new()
	back.from_json({
		"next_id": 3,
		"roots": [1],
		"items": {
			"1": {"kind": SvgNode.Kind.GROUP},
			"2": {"kind": SvgNode.Kind.PATH},
		},
	})
	assert_eq(back.size(), 2)
	assert_has(back.roots(), 2)
	assert_eq(back.get_node(2).parent_id, -1)


func test_from_json_drops_a_child_id_that_does_not_exist() -> void:
	var back := SvgTree.new()
	back.from_json({
		"next_id": 2,
		"roots": [1],
		"items": {"1": {"kind": SvgNode.Kind.GROUP, "children": [99]}},
	})
	assert_empty(back.children_of(1))


func test_next_id_never_reissues_a_restored_id() -> void:
	var back := SvgTree.new()
	back.from_json({"next_id": 1, "roots": [7], "items": {"7": {"kind": SvgNode.Kind.PATH}}})
	assert_ne(back.add(), 7)


## --- graft (backs "paste SVG" into an already-open SVG asset) ------------------------------------

func _leaf(t: SvgTree, name: String, parent: int = -1) -> int:
	var id := t.add(SvgNode.Kind.PATH, parent)
	t.get_node(id).name = name
	return id


func test_graft_copies_a_whole_tree_in_and_returns_its_new_roots() -> void:
	var dst := _tree()
	var existing := _leaf(dst, "existing")
	var src := _tree()
	_leaf(src, "a")
	_leaf(src, "b")
	var new_roots := dst.graft(src)
	assert_size(new_roots, 2)
	assert_eq(dst.size(), 3)
	assert_eq(dst.roots(), PackedInt32Array([existing, new_roots[0], new_roots[1]]))
	assert_eq(dst.get_node(new_roots[0]).name, "a")


func test_graft_mints_fresh_ids_that_never_collide() -> void:
	var dst := _tree()
	_leaf(dst, "existing")   # takes id 1
	var src := _tree()
	_leaf(src, "incoming")   # also id 1 in its own tree
	var new_roots := dst.graft(src)
	assert_ne(new_roots[0], 1)
	assert_eq(dst.get_node(1).name, "existing")
	assert_eq(dst.get_node(new_roots[0]).name, "incoming")


func test_graft_preserves_nesting_and_order() -> void:
	var src := _tree()
	var g := src.add(SvgNode.Kind.GROUP)
	var first := _leaf(src, "first", g)
	var second := _leaf(src, "second", g)
	assert_eq(src.children_of(g), PackedInt32Array([first, second]))

	var dst := _tree()
	var root := dst.graft(src)[0]
	var kids := dst.children_of(root)
	assert_size(kids, 2)
	assert_eq(dst.get_node(kids[0]).name, "first")
	assert_eq(dst.get_node(kids[1]).name, "second")
	assert_eq(dst.get_node(kids[0]).parent_id, root)


func test_graft_under_a_parent_lands_inside_it() -> void:
	var dst := _tree()
	var g := dst.add(SvgNode.Kind.GROUP)
	var src := _tree()
	_leaf(src, "incoming")
	var made := dst.graft(src, g)
	assert_eq(dst.children_of(g), made)
	assert_eq(dst.roots(), PackedInt32Array([g]))


func test_graft_deep_copies_so_the_source_stays_independent() -> void:
	var src := _tree()
	var id := _leaf(src, "incoming")
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(1, 1))
	sp.add_anchor(Vector2(2, 2))
	src.get_node(id).subpaths = [sp]
	var dst := _tree()
	var made := dst.graft(src)[0]
	dst.get_node(made).subpaths[0].anchors[0] = Vector2(9, 9)
	dst.get_node(made).name = "renamed"
	assert_eq(src.get_node(id).subpaths[0].anchors[0], Vector2(1, 1))
	assert_eq(src.get_node(id).name, "incoming")


func test_graft_of_a_null_tree_is_a_no_op() -> void:
	var dst := _tree()
	_leaf(dst, "existing")
	assert_empty(dst.graft(null))
	assert_eq(dst.size(), 1)
