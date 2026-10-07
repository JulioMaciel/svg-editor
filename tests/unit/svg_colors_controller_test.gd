extends "res://tests/framework/shell_test_case.gd"
## SvgColorsController: the SVG toolbar Colors page (pinned scope, Repaint as one undo step, page exclusivity).


## --- SVG Colors ---------------------------------------------------------------------------------
## The scope contract mirrors Filter's own (see "SVG Filter" above): empty selection scopes to every
## node, a non-empty one pins to exactly that selection. See .claude/docs/SVG_ASSETS.md
## "Similar Colors".

func test_opening_colors_with_no_selection_scopes_to_every_node() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	shell._svg_colors.on_toggled(true, Rect2())
	assert_eq(shell._svg_colors.scope_ids.size(), 0)  # empty scope == "everything"
	assert_eq(shell._svg_colors.rows.size(), 2)
	assert_true(shell._svg_colors.panel.visible)


func test_opening_colors_with_a_selection_pins_to_exactly_that_selection() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))  # NOT selected
	shell._svg_selection.select_only(a)
	shell._svg_colors.on_toggled(true, Rect2())
	assert_eq(shell._svg_colors.scope_ids, PackedInt32Array([a]))
	assert_eq(shell._svg_colors.rows.size(), 1)


func test_opening_colors_closes_the_filter_panel_and_vice_versa() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._svg_filter.on_toggled(true, Rect2())
	assert_true(shell._svg_filter.panel.visible)
	shell._svg_colors.on_toggled(true, Rect2())
	assert_true(shell._svg_colors.panel.visible)
	assert_false(shell._svg_filter.panel.visible)
	shell._svg_filter.on_toggled(true, Rect2())
	assert_true(shell._svg_filter.panel.visible)
	assert_false(shell._svg_colors.panel.visible)


func test_repaint_changes_fills_pushes_one_undo_step_and_undo_restores() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var v := shell._history.version()
	var target := Color(0.10, 0.10, 0.10)
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a, b])
	assignment.color = target
	shell._svg_colors.on_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._doc.svg.get_node(a).fill, target)
	assert_eq(shell._doc.svg.get_node(b).fill, target)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_ne(shell._doc.svg.get_node(b).fill, target)


func test_repaint_with_nothing_to_change_pushes_no_undo_entry() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var v := shell._history.version()
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a])
	assignment.color = Color.RED
	shell._svg_colors.on_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._history.version(), v)


func test_a_repainted_group_disappears_from_the_panel() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	shell._svg_colors.on_toggled(true, Rect2())
	assert_eq(shell._svg_colors.panel._row_containers.size(), 1)
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a, b])
	assignment.color = Color(0.10, 0.10, 0.10)
	shell._svg_colors.on_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._svg_colors.panel._row_containers.size(), 0)


func test_a_document_switch_closes_the_colors_panel() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._svg_colors.on_toggled(true, Rect2())
	assert_true(shell._svg_colors.panel.visible)
	shell._apply_document_kind()
	assert_false(shell._svg_colors.panel.visible)




