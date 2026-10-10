extends "res://tests/framework/shell_test_case.gd"
## SvgTreeController: the SVG Nodes dock handlers (visibility, lock, rename, delete, raise/lower, group, ungroup, ungroup all).


func test_toggling_visibility_flips_the_node_and_is_undoable() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._svg_tree.toggle_visibility(id)
	assert_false(shell._doc.svg.get_node(id).visible)
	shell._undo()
	assert_true(shell._doc.svg.get_node(id).visible)


func test_renaming_a_node_is_undoable_and_a_no_op_rename_pushes_nothing() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._svg_tree.rename(id, "b")
	assert_eq(shell._doc.svg.get_node(id).name, "b")
	shell._svg_tree.rename(id, "b")  # same name: must not push a dead undo step
	shell._undo()
	assert_eq(shell._doc.svg.get_node(id).name, "a")


func test_deleting_a_node_removes_it_and_is_undoable() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._svg_tree.delete(id)
	assert_false(shell._doc.svg.has(id))
	shell._undo()
	assert_true(shell._doc.svg.has(id))


func test_raise_and_lower_move_a_node_among_its_siblings() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))
	shell._svg_tree.raise_node(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([b, a]))
	shell._svg_tree.lower_node(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


func test_raising_the_topmost_node_is_a_no_op() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._svg_tree.raise_node(b)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


func test_grouping_wraps_the_selection_and_keeps_its_stacking() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._svg_tree.group(PackedInt32Array([a, b]))
	assert_size(shell._doc.svg.roots(), 1)
	var gid := shell._doc.svg.roots()[0]
	assert_true(shell._doc.svg.get_node(gid).is_group())
	assert_eq(shell._doc.svg.children_of(gid), PackedInt32Array([a, b]))


func test_grouping_needs_at_least_two_nodes() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._svg_tree.group(PackedInt32Array([a]))
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a]))


func test_grouping_a_selection_spanning_two_parents_is_refused() -> void:
	# There is no single correct place to put the result, and silently picking one moves artwork.
	var shell := await _svg_shell()
	var g := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inside := _add_path(shell, "inside", g)
	var outside := _add_path(shell, "outside")
	var before := shell._doc.svg.size()
	shell._svg_tree.group(PackedInt32Array([inside, outside]))
	assert_eq(shell._doc.svg.size(), before, "nothing should have been created")


func test_ungrouping_dissolves_a_group_and_keeps_its_children() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._svg_tree.group(PackedInt32Array([a, b]))
	var gid := shell._doc.svg.roots()[0]
	shell._svg_tree.ungroup(gid)
	assert_false(shell._doc.svg.has(gid))
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


## Regression: a transformed/semi-transparent group used to drop both on ungroup, silently moving
## or fading its children instead of leaving the picture unchanged.
func test_ungrouping_preserves_the_groups_transform_and_opacity() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._svg_tree.group(PackedInt32Array([a, _add_path(shell, "b")]))
	var gid := shell._doc.svg.roots()[0]
	var group := shell._doc.svg.get_node(gid)
	group.transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(5, -3))
	group.opacity = 0.4
	var child := shell._doc.svg.get_node(a)
	var expected_world := shell._doc.svg.world_transform(a)
	var expected_opacity := group.opacity * child.opacity
	shell._svg_tree.ungroup(gid)
	assert_true(shell._doc.svg.world_transform(a).is_equal_approx(expected_world))
	assert_true(is_equal_approx(child.opacity, expected_opacity))


## --- Ungroup All: flatten a group, keeping the clicked group itself ---------------------------

func test_ungroup_all_flattens_every_nested_group_into_the_clicked_one() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var a := _add_path(shell, "a", outer)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var b := _add_path(shell, "b", inner)
	var deep := shell._doc.svg.add(SvgNode.Kind.GROUP, inner)
	var c := _add_path(shell, "c", deep)
	shell._svg_tree.ungroup_all(outer)
	assert_true(shell._doc.svg.has(outer), "the clicked group itself survives")
	assert_false(shell._doc.svg.has(inner))
	assert_false(shell._doc.svg.has(deep))
	# Paint order is the depth-first walk, so the flattened children read a, b, c.
	assert_eq(shell._doc.svg.children_of(outer), PackedInt32Array([a, b, c]))


func test_ungroup_all_preserves_each_nested_paths_world_transform_and_opacity() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var p := _add_path(shell, "p", inner)
	# The clicked group's own transform must NOT be composed in -- it stays the parent.
	shell._doc.svg.get_node(outer).transform = Transform2D(0.0, Vector2(3, 1))
	shell._doc.svg.get_node(inner).transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(5, -3))
	shell._doc.svg.get_node(inner).opacity = 0.5
	var node := shell._doc.svg.get_node(p)
	var expected_world := shell._doc.svg.world_transform(p)
	var expected_opacity := 0.5 * node.opacity
	shell._svg_tree.ungroup_all(outer)
	assert_true(shell._doc.svg.world_transform(p).is_equal_approx(expected_world))
	assert_true(is_equal_approx(node.opacity, expected_opacity))


## A clipped or hidden inner group cannot be dissolved without changing the picture (the clip lives
## in that group's own space; dissolving a hidden one would make its children appear), so it moves
## up whole instead.
func test_ungroup_all_moves_a_clipped_or_hidden_inner_group_up_whole() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var wrapper := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var hidden := shell._doc.svg.add(SvgNode.Kind.GROUP, wrapper)
	shell._doc.svg.get_node(hidden).visible = false
	var hidden_kid := _add_path(shell, "hidden_kid", hidden)
	var clipped := shell._doc.svg.add(SvgNode.Kind.GROUP, wrapper)
	var sp := SvgSubpath.new()
	sp.closed = true
	for at in [Vector2.ZERO, Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		sp.add_anchor(at)
	var clip: Array[SvgSubpath] = [sp]
	shell._doc.svg.get_node(clipped).clip_subpaths = clip
	var clipped_kid := _add_path(shell, "clipped_kid", clipped)
	shell._svg_tree.ungroup_all(outer)
	assert_false(shell._doc.svg.has(wrapper), "the plain wrapper still dissolves")
	assert_eq(shell._doc.svg.children_of(outer), PackedInt32Array([hidden, clipped]))
	assert_eq(shell._doc.svg.children_of(hidden), PackedInt32Array([hidden_kid]))
	assert_eq(shell._doc.svg.children_of(clipped), PackedInt32Array([clipped_kid]))


func test_ungroup_all_on_a_group_with_no_nested_group_pushes_no_undo_step() -> void:
	var shell := await _svg_shell()
	var g := shell._doc.svg.add(SvgNode.Kind.GROUP)
	_add_path(shell, "a", g)
	shell._history.clear()
	shell._svg_tree.ungroup_all(g)
	assert_false(shell._history.can_undo())


func test_ungroup_all_is_a_single_undo_step() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var a := _add_path(shell, "a", inner)
	shell._history.clear()
	shell._svg_tree.ungroup_all(outer)
	shell._undo()
	assert_true(shell._doc.svg.has(inner))
	assert_eq(shell._doc.svg.get_node(a).parent_id, inner)


func test_ungroup_all_on_a_path_does_nothing() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._svg_tree.ungroup_all(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a]))


func test_grouping_is_a_single_undo_step() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._svg_tree.group(PackedInt32Array([a, b]))
	shell._undo()
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))
	assert_eq(shell._doc.svg.get_node(a).parent_id, -1)


func test_the_node_selection_drops_ids_the_tree_no_longer_has() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._svg_selection.select_only(id)
	shell._svg_tree.delete(id)
	assert_false(shell._svg_selection.has(id))


# --- Make Hole / Release Holes (.claude/docs/HOLES.md "SVG counterpart") -----------------------------------------

func test_make_hole_is_one_undo_step_and_selects_the_encloser() -> void:
	var shell := await _svg_shell()
	var big := _add_square(shell, Vector2(0, 0), Vector2(20, 20), Color.RED)
	var small := _add_square(shell, Vector2(5, 5), Vector2(10, 10), Color.BLUE)
	var v0 := shell._history.version()
	shell._svg_tree.make_hole(PackedInt32Array([small]))
	assert_eq(shell._history.version(), v0 + 1)
	assert_false(shell._doc.svg.has(small))
	assert_eq(SvgHoles.count(shell._doc.svg.get_node(big)), 1)
	assert_eq(shell._svg_selection.ids(), PackedInt32Array([big]))
	shell._undo()
	assert_true(shell._doc.svg.has(small))
	assert_eq(shell._doc.svg.get_node(big).subpaths.size(), 1)


func test_a_refused_make_hole_pushes_no_undo_step_and_reaches_the_status_line() -> void:
	var shell := await _svg_shell()
	var lone := _add_square(shell, Vector2(0, 0), Vector2(10, 10), Color.RED)
	var v0 := shell._history.version()
	shell._svg_tree.make_hole(PackedInt32Array([lone]))
	assert_eq(shell._history.version(), v0)
	assert_contains(shell._status._action_result.text, "Make Hole:")
	assert_contains(shell._status._action_result.text, "no shape beneath")


func test_release_holes_makes_a_node_per_hole_in_one_undo_step() -> void:
	var shell := await _svg_shell()
	var big := _add_square(shell, Vector2(0, 0), Vector2(30, 30), Color.RED)
	var a := _add_square(shell, Vector2(3, 3), Vector2(8, 8), Color.BLUE)
	var b := _add_square(shell, Vector2(15, 15), Vector2(22, 22), Color.BLUE)
	shell._svg_tree.make_hole(PackedInt32Array([a, b]))
	var v0 := shell._history.version()
	shell._svg_tree.release_holes(PackedInt32Array([big]))
	assert_eq(shell._history.version(), v0 + 1)
	assert_eq(SvgHoles.count(shell._doc.svg.get_node(big)), 0)
	assert_eq(shell._doc.svg.roots().size(), 3)
	assert_eq(shell._svg_selection.ids().size(), 2)
	shell._undo()
	assert_eq(SvgHoles.count(shell._doc.svg.get_node(big)), 2)


func test_release_holes_on_a_path_without_holes_is_refused_without_an_undo_step() -> void:
	var shell := await _svg_shell()
	var plain := _add_square(shell, Vector2(0, 0), Vector2(10, 10), Color.RED)
	var v0 := shell._history.version()
	shell._svg_tree.release_holes(PackedInt32Array([plain]))
	assert_eq(shell._history.version(), v0)
	assert_contains(shell._status._action_result.text, "Release Hole:")
