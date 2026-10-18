extends "res://tests/framework/shell_test_case.gd"
## SvgFilterController: the SVG toolbar Filter page (pinned scope, criteria, Re-scope / Reset, Isolate).


## --- SVG Filter -------------------------------------------------------------------------------------
## The scope contract: empty selection scopes to every node, a non-empty one pins to exactly that
## selection. The panel's own reset criteria then re-selects the whole pinned scope -- see
## .claude/docs/SVG_ASSETS.md "Filter".

func test_opening_the_filter_with_no_selection_scopes_to_every_node() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var b := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._svg_filter.on_toggled(true, Rect2())
	assert_eq(shell._svg_filter.scope_ids.size(), 0)  # empty scope == "everything", SvgFilter.stats' convention
	assert_eq(shell._svg_filter.rows.size(), 2)
	assert_true(shell._svg_selection.has(a))
	assert_true(shell._svg_selection.has(b))
	assert_true(shell._svg_filter.panel.visible)


func test_opening_the_filter_with_a_selection_pins_to_exactly_that_selection() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)  # NOT selected -- must be excluded
	shell._svg_selection.select_only(a)
	shell._svg_filter.on_toggled(true, Rect2())
	assert_eq(shell._svg_filter.scope_ids, PackedInt32Array([a]))
	assert_eq(shell._svg_filter.rows.size(), 1)
	assert_eq(shell._svg_selection.ids(), PackedInt32Array([a]))


func test_criteria_changed_narrows_the_selection_to_matches() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._svg_filter.on_toggled(true, Rect2())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._svg_filter.apply_criteria(c)
	assert_eq(shell._svg_selection.ids(), PackedInt32Array([red]))


func test_closing_the_filter_clears_isolate_dimming() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._svg_filter.on_toggled(true, Rect2())
	shell._svg_filter._on_isolate_toggled(true)
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._svg_filter.apply_criteria(c)
	assert_true(shell._canvas.svg_paint.filter_dim.has(blue))  # blue didn't match RED -- dimmed
	shell._svg_filter.on_toggled(false, Rect2())
	assert_true(shell._canvas.svg_paint.filter_dim.is_empty())
	assert_false(shell._svg_filter.panel.visible)


func test_rescope_pins_to_the_current_matches() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._svg_filter.on_toggled(true, Rect2())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._svg_filter.apply_criteria(c)
	shell._svg_filter.rescope()
	assert_eq(shell._svg_filter.scope_ids, PackedInt32Array([red]))
	assert_eq(shell._svg_filter.rows.size(), 1)


func test_reset_restores_the_scope_captured_at_open() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._svg_filter.on_toggled(true, Rect2())  # opens with no selection -> scope == everything
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._svg_filter.apply_criteria(c)
	shell._svg_filter.rescope()
	assert_eq(shell._svg_filter.rows.size(), 1)
	shell._svg_filter.reset()
	assert_eq(shell._svg_filter.rows.size(), 2)
	assert_true(shell._svg_selection.has(red))
	assert_true(shell._svg_selection.has(blue))


func test_a_document_switch_closes_the_filter_panel() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._svg_filter.on_toggled(true, Rect2())
	assert_true(shell._svg_filter.panel.visible)
	shell._apply_document_kind()
	assert_false(shell._svg_filter.panel.visible)




