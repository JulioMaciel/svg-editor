extends "res://tests/framework/node_test_case.gd"
## PaintPanel: the Paint column's own button wiring (Gradient/Pattern/Paint, reusing ToolBar.Btn's
## enum values so editor_shell's existing _on_toolbar dispatch needs no changes), the color/gradient
## slots editor_shell parents ColorBar/GradientPanel into, and the new Paint Selection toggle (NOT
## part of the shared exclusive-tool ButtonGroup -- see set_button_group). Glyph drawing is visual
## and verified by running the EXE, same convention as toolbar_test.gd.


func test_has_one_button_per_action() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	for btn in [ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN, ToolBar.Btn.PAINT]:
		assert_true(pp._buttons.has(btn))
	assert_eq(pp._buttons.size(), 3)


func test_press_emits_action_selected_with_toolbar_btn_values() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[int] = []
	pp.action_selected.connect(func(btn: int) -> void: got.append(btn))
	(pp._buttons[ToolBar.Btn.GRADIENT] as Button).pressed.emit()
	assert_eq(got, [ToolBar.Btn.GRADIENT])


func test_set_active_lights_the_right_button() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_active(ToolBar.Btn.PAINT)
	assert_true((pp._buttons[ToolBar.Btn.PAINT] as Button).button_pressed)
	assert_false((pp._buttons[ToolBar.Btn.GRADIENT] as Button).button_pressed)


## set_active no-ops for a Btn it doesn't own -- editor_shell calls both ToolBar.set_active and
## PaintPanel.set_active unconditionally on every mode switch (see _refresh_tool_ui).
func test_set_active_is_a_noop_for_unowned_btn() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_active(ToolBar.Btn.VERTEX)
	for btn in pp._buttons:
		assert_false((pp._buttons[btn] as Button).button_pressed)


func test_refresh_keycaps_sets_keys_from_shortcuts() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var sm := ShortcutMap.new()
	pp.refresh_keycaps(sm)
	assert_eq((pp._buttons[ToolBar.Btn.GRADIENT] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_GRADIENT))
	assert_eq((pp._buttons[ToolBar.Btn.PATTERN] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_PATTERN))
	assert_eq((pp._buttons[ToolBar.Btn.PAINT] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_PAINT))


## Gradient/Pattern/Paint join whatever ButtonGroup is handed in -- editor_shell passes
## ToolBar.button_group() so the whole app keeps exactly one active tool across both Controls.
func test_set_button_group_joins_all_three_buttons() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var group := ButtonGroup.new()
	pp.set_button_group(group)
	for btn in [ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN, ToolBar.Btn.PAINT]:
		assert_eq((pp._buttons[btn] as Button).button_group, group)


## The Paint Selection toggle is deliberately NOT part of the shared exclusive-tool group -- pressing
## it must never disturb whichever tool is currently active.
func test_paint_selection_toggle_not_in_shared_group() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var group := ButtonGroup.new()
	pp.set_button_group(group)
	assert_null(pp._paint_selection_btn.button_group)


func test_paint_selection_toggle_emits_paint_selection_toggled() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[bool] = []
	pp.paint_selection_toggled.connect(func(on: bool) -> void: got.append(on))
	pp._paint_selection_btn.button_pressed = true
	assert_eq(got, [true])
	pp._paint_selection_btn.button_pressed = false
	assert_eq(got, [true, false])


## set_paint_selection_armed resyncs the button's pressed state (e.g. the middle-click eyedrop path
## arming it) without re-emitting paint_selection_toggled -- same "silent resync" idiom as
## ToolBar.set_decimal_grid_state.
func test_set_paint_selection_armed_is_silent() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[bool] = []
	pp.paint_selection_toggled.connect(func(on: bool) -> void: got.append(on))
	pp.set_paint_selection_armed(true)
	assert_true(pp._paint_selection_btn.button_pressed)
	assert_eq(got, [])


## color_slot()/gradient_slot() are distinct containers editor_shell parents ColorBar/GradientPanel
## into -- a child added to one must not show up in the other.
func test_color_slot_and_gradient_slot_are_distinct_containers() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_not_null(pp.color_slot())
	assert_not_null(pp.gradient_slot())
	assert_ne(pp.color_slot(), pp.gradient_slot())
	var probe := Control.new()
	pp.color_slot().add_child(probe)
	assert_eq(pp.color_slot().get_child_count(), 1)
	assert_eq(pp.gradient_slot().get_child_count(), 0)
