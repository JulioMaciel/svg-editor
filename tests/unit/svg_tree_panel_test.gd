extends "res://tests/framework/node_test_case.gd"
## SvgTreePanel: row construction from a tree (order, nesting, collapse), and that every row action
## emits intent rather than touching the document -- the same pure-view contract every other panel
## in this codebase follows.


func _panel() -> SvgTreePanel:
	var p := SvgTreePanel.new()
	_mount(p)
	return p


func _tree_with(names: Array) -> SvgTree:
	var t := SvgTree.new()
	for n: String in names:
		var id := t.add(SvgNode.Kind.PATH)
		t.get_node(id).name = n
	return t


func _rows(p: SvgTreePanel) -> Array:
	var out: Array = []
	for c in p._rows.get_children():
		out.append(c)
	return out


func _names(p: SvgTreePanel) -> Array[String]:
	var out: Array[String] = []
	for r in _rows(p):
		out.append(r._name)
	return out


func test_one_row_per_node() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a", "b", "c"]))
	assert_size(_rows(p), 3)


func test_rows_are_listed_top_of_picture_first() -> void:
	# SvgTree paints in document order (later = on top), so the panel reads in reverse -- the way
	# every layer panel in every editor is oriented.
	var p := _panel()
	p.refresh(_tree_with(["bottom", "top"]))
	assert_eq(_names(p), ["top", "bottom"] as Array[String])


func test_children_are_listed_under_their_group_and_indented() -> void:
	var p := _panel()
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).name = "Body"
	var kid := t.add(SvgNode.Kind.PATH, g)
	t.get_node(kid).name = "Arm"
	p.refresh(t)
	assert_eq(_names(p), ["Body", "Arm"] as Array[String])
	assert_gt(_rows(p)[1]._depth, _rows(p)[0]._depth)


func test_an_unnamed_node_falls_back_to_its_kind() -> void:
	var p := _panel()
	var t := SvgTree.new()
	t.add(SvgNode.Kind.GROUP)
	t.add(SvgNode.Kind.PATH)
	p.refresh(t)
	assert_has_all(_names(p), ["Group", "Path"])


func test_an_empty_tree_shows_the_hint_and_no_rows() -> void:
	var p := _panel()
	p.refresh(SvgTree.new())
	assert_empty(_rows(p))
	assert_true(p._empty.visible)


func test_a_null_tree_is_tolerated() -> void:
	var p := _panel()
	p.refresh(null)
	assert_empty(_rows(p))


func test_collapsing_a_group_hides_its_children() -> void:
	var p := _panel()
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	t.add(SvgNode.Kind.PATH, g)
	p.refresh(t)
	assert_size(_rows(p), 2)
	p._toggle_collapsed(g)
	assert_size(_rows(p), 1)
	p._toggle_collapsed(g)
	assert_size(_rows(p), 2)


func test_the_selection_is_painted_on_the_matching_row() -> void:
	var p := _panel()
	var t := _tree_with(["a", "b"])
	p.refresh(t, PackedInt32Array([2]))
	for r in _rows(p):
		assert_eq(r._is_active, r.node_id == 2)


func test_a_plain_row_press_replaces_the_selection() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a", "b"]))
	var got: Array = []
	p.selection_changed.connect(func(ids: PackedInt32Array) -> void: got.append(ids))
	p._on_row_pressed(1, false)
	p._on_row_pressed(2, false)
	assert_eq(got[1], PackedInt32Array([2]))


func test_an_additive_row_press_toggles_within_the_selection() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a", "b"]))
	var got: Array = []
	p.selection_changed.connect(func(ids: PackedInt32Array) -> void: got.append(ids))
	p._on_row_pressed(1, false)
	p._on_row_pressed(2, true)
	assert_size(got[1], 2)
	p._on_row_pressed(2, true)
	assert_eq(got[2], PackedInt32Array([1]))


func test_the_panel_never_mutates_the_tree_itself() -> void:
	# Pure view: a delete request is an intent signal, and the tree is untouched until the shell acts.
	var p := _panel()
	var t := _tree_with(["a"])
	p.refresh(t)
	var got: Array = []
	p.delete_requested.connect(func(id: int) -> void: got.append(id))
	(_rows(p)[0] as PanelRow).delete_pressed.emit()
	assert_eq(got, [1])
	assert_eq(t.size(), 1, "the panel must not have removed anything itself")


func test_a_rename_commit_is_reported_upward() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a"]))
	var got: Array = []
	p.node_renamed.connect(func(id: int, name: String) -> void: got.append([id, name]))
	(_rows(p)[0] as PanelRow).rename_committed.emit("Renamed")
	assert_eq(got, [[1, "Renamed"]])


func test_visibility_and_lock_glyphs_report_upward() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a"]))
	var vis: Array = []
	var lock: Array = []
	p.visibility_toggled.connect(func(id: int) -> void: vis.append(id))
	p.lock_toggled.connect(func(id: int) -> void: lock.append(id))
	var row: PanelRow = _rows(p)[0]
	row.eye_pressed.emit()
	row.lock_pressed.emit()
	assert_eq(vis, [1])
	assert_eq(lock, [1])


func test_row_hover_emits_node_hover_requested() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a"]))
	var got: Array = []
	p.node_hover_requested.connect(func(id: int) -> void: got.append(id))
	(_rows(p)[0] as PanelRow).mouse_entered.emit()
	assert_eq(got, [1])


func test_row_unhover_emits_node_hover_cleared() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a"]))
	var got: Array = []
	p.node_hover_cleared.connect(func() -> void: got.append(true))
	(_rows(p)[0] as PanelRow).mouse_exited.emit()
	assert_eq(got, [true])


func test_a_group_row_context_menu_offers_both_ungroup_actions() -> void:
	var p := _panel()
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	t.add(SvgNode.Kind.PATH, g)
	p.refresh(t)
	p._open_menu(g)
	assert_eq(p._menu.get_item_text(p._menu.get_item_index(4)), "Ungroup")
	assert_eq(p._menu.get_item_text(p._menu.get_item_index(6)), "Ungroup All")
	assert_false(p._menu.is_item_disabled(p._menu.get_item_index(6)))


func test_a_path_row_context_menu_disables_both_ungroup_actions() -> void:
	var p := _panel()
	p.refresh(_tree_with(["a"]))
	p._open_menu(1)
	assert_true(p._menu.is_item_disabled(p._menu.get_item_index(4)))
	assert_true(p._menu.is_item_disabled(p._menu.get_item_index(6)))


func test_picking_ungroup_all_reports_upward_without_touching_the_tree() -> void:
	var p := _panel()
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	t.add(SvgNode.Kind.PATH, g)
	p.refresh(t)
	var got: Array = []
	p.ungroup_all_requested.connect(func(id: int) -> void: got.append(id))
	p._open_menu(g)
	p._on_menu_id(6)
	assert_eq(got, [g])
	assert_eq(t.size(), 2, "the panel must not have flattened anything itself")


func test_a_hidden_or_locked_row_draws_dimmed() -> void:
	var p := _panel()
	var t := _tree_with(["shown", "hidden"])
	t.get_node(2).visible = false
	p.refresh(t)
	var bright := Color.WHITE
	for r in _rows(p):
		if r.node_id == 2:
			assert_lt(r._name_color(bright).a, bright.a)
		else:
			assert_eq(r._name_color(bright).a, bright.a)


# --- Holes (.claude/docs/HOLES.md) -----------------------------------------------------------------------------

func _square_sub(a: Vector2, b: Vector2, reverse: bool = false) -> SvgSubpath:
	var pts: Array[Vector2] = [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
	if reverse:
		pts.reverse()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in pts:
		sp.add_anchor(p)
	return sp


func _holed_tree() -> SvgTree:
	var t := SvgTree.new()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.name = "ring"
	n.subpaths = [_square_sub(Vector2(0, 0), Vector2(20, 20)), _square_sub(Vector2(5, 5), Vector2(10, 10), true)]
	return t


func test_a_node_with_holes_wears_the_badge() -> void:
	var p := _panel()
	p.refresh(_holed_tree())
	assert_eq(_rows(p)[0]._holes, 1)
	var plain := _panel()
	plain.refresh(_tree_with(["a"]))
	assert_eq(_rows(plain)[0]._holes, 0)


func test_the_menu_offers_release_holes_only_on_a_holed_node_and_emits_intent() -> void:
	var p := _panel()
	var t := _holed_tree()
	p.refresh(t)
	var id := t.roots()[0]
	var released: Array = []
	p.release_holes_requested.connect(func(ids: PackedInt32Array) -> void: released.append(ids))
	p._open_menu(id)
	assert_ne(p._menu.get_item_index(8), -1)
	p._on_menu_id(8)
	assert_eq(released, [PackedInt32Array([id])])
	var q := _panel()
	var plain := _tree_with(["a"])
	q.refresh(plain)
	q._open_menu(plain.roots()[0])
	assert_eq(q._menu.get_item_index(8), -1)
	assert_true(q._menu.is_item_disabled(q._menu.get_item_index(7)))  # nothing beneath it
