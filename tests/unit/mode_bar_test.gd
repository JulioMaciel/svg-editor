extends "res://tests/framework/node_test_case.gd"
## ModeBar: the strip docked on top of the canvas holding the six edit-mode buttons that used to head
## the docked ToolBar column. Glyph drawing is visual and verified by running the EXE.

const _MODES: Array[int] = [
	ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE, ToolBar.Btn.FACE,
	ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.LAYER, ToolBar.Btn.OUTLINE,
]


func test_has_exactly_the_seven_mode_buttons() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_eq(mb._buttons.size(), 7)
	for btn in _MODES:
		assert_true(mb._buttons.has(btn))


func test_set_active_lights_exactly_one() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	mb.set_active(ToolBar.Btn.SHAPE)
	var pressed := 0
	for btn in _MODES:
		if mb.button_for(btn).button_pressed:
			pressed += 1
	assert_eq(pressed, 1)
	assert_true(mb.button_for(ToolBar.Btn.SHAPE).button_pressed)


func test_set_active_ignores_a_non_mode_button() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	mb.set_active(ToolBar.Btn.LINE)
	for btn in _MODES:
		assert_false(mb.button_for(btn).button_pressed)


func test_press_emits_action_selected() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	var got: Array[int] = []
	mb.action_selected.connect(func(btn: int) -> void: got.append(btn))
	mb.button_for(ToolBar.Btn.FACE).pressed.emit()
	assert_eq(got, [ToolBar.Btn.FACE])


## Handing ModeBar the ToolBar's own group is what keeps one active tool app-wide: pressing a ToolBar
## tool must unpress the active mode, and vice versa, with no cross-panel bookkeeping.
func test_joins_the_toolbars_exclusive_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var mb := ModeBar.new(tb.button_group())
	_mount(mb)
	for btn in _MODES:
		assert_eq(mb.button_for(btn).button_group, tb.button_group())
	mb.set_active(ToolBar.Btn.SHAPE)
	tb.set_active(ToolBar.Btn.LINE)
	assert_false(mb.button_for(ToolBar.Btn.SHAPE).button_pressed)
	assert_true((tb._buttons[ToolBar.Btn.LINE] as Button).button_pressed)
	mb.set_active(ToolBar.Btn.EDGE)
	assert_false((tb._buttons[ToolBar.Btn.LINE] as Button).button_pressed)
	tb.clear_active()
	assert_false(mb.button_for(ToolBar.Btn.EDGE).button_pressed)


func test_mode_buttons_advertise_number_shortcuts() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	# The tooltip's shortcut line follows the live binding (ToolButton.set_keys), not a typed-in key.
	mb.refresh_keycaps(ShortcutMap.new())
	assert_contains(mb.button_for(ToolBar.Btn.VERTEX).tooltip_text, "Shortcut: 1")
	assert_contains(mb.button_for(ToolBar.Btn.EDGE).tooltip_text, "Shortcut: 2")
	assert_contains(mb.button_for(ToolBar.Btn.FACE).tooltip_text, "Shortcut: 3")
	assert_contains(mb.button_for(ToolBar.Btn.CURVE).tooltip_text, "Cycle kind: " + RichTooltip.key("Shift+0"))
	var rebound := ShortcutMap.new()
	rebound.rebind(ShortcutActions.MODE_VERTEX, PackedInt32Array([KEY_Q | KEY_MASK_CTRL]))
	mb.refresh_keycaps(rebound)
	assert_contains(mb.button_for(ToolBar.Btn.VERTEX).tooltip_text, "Ctrl+Q")


func test_refresh_keycaps_covers_every_mode_button() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	var sm := ShortcutMap.new()
	mb.refresh_keycaps(sm)
	for btn in _MODES:
		assert_eq(mb.button_for(btn)._view.keys, sm.display_strings(ModeBar.BTN_ACTION[btn]))


func test_buttons_are_narrower_than_the_left_columns() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	for btn in _MODES:
		assert_eq(mb.button_for(btn).custom_minimum_size.x, ModeBar.BTN_WIDTH)
		assert_lt(ModeBar.BTN_WIDTH, ToolButton.BTN_SIZE.x)


## Docked in a column: the strip stretches the column's full width and keeps its own height, and the six
## tiles sit centred in it (no anchoring -- the container lays it out).
func test_tiles_are_centred_in_a_strip_that_fills_the_column_width() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1000, 600)
	_mount(col)
	var mb := ModeBar.new()
	col.add_child(mb)
	await _await_frames(2)
	assert_eq(mb.size.x, 1000.0)
	assert_lt(mb.size.y, 100.0)
	var row: HBoxContainer = mb.button_row()
	# Wide enough for six buttons plus their separations, not a stale/collapsed size.
	assert_gt(row.size.x, ModeBar.BTN_WIDTH * 7.0)
	assert_lt(row.size.x, mb.size.x)
	var row_centre: float = row.global_position.x + row.size.x * 0.5
	var bar_centre: float = mb.global_position.x + mb.size.x * 0.5
	assert_lt(absf(row_centre - bar_centre), 1.0)


## A docked strip is flat: it keeps no floating-island stylebox override, so it matches the docks.
func test_the_strip_is_flat_not_a_floating_island() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_false(mb.has_theme_stylebox_override(&"panel"))


# --- The strip is the seven modes and nothing else (Outline is the last one, key 0) ------

func test_the_strip_holds_only_the_seven_mode_buttons() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_eq(mb.button_row().get_child_count(), 7)
	for child in mb.button_row().get_children():
		assert_true(child is ToolButton)
	assert_false(mb.has_signal("layer_outline_toggled"))
	assert_false(mb.has_method("layer_outline_button"))
	assert_false(mb.has_method("set_layer_outline_pressed"))
	assert_false(mb.has_method("set_layer_outline_enabled"))


func test_the_toolbar_column_has_no_outline_button_either() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_false(tb.has_signal("layer_outline_toggled"))
	assert_false(tb.has_signal("outline_toggled"))
	assert_false("_layer_outline_btn" in tb)
	assert_false("_outline_btn" in tb)
	assert_false(tb.has_method("set_outline_pressed"))


## Outline is the last mode button, drawn with the outline glyph, labelled with key 0.
func test_the_outline_mode_button_is_last_and_carries_key_zero() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	var last: ToolButton = mb.button_row().get_child(mb.button_row().get_child_count() - 1)
	assert_true(last == mb.button_for(ToolBar.Btn.OUTLINE))
	assert_eq(ModeBar.BTN_ACTION[ToolBar.Btn.OUTLINE], ShortcutActions.MODE_OUTLINE)
	assert_contains(last.tooltip_text, "Outline")


func test_mode_tooltips_name_the_right_click() -> void:
	var bar := ModeBar.new()
	_mount(bar)
	for btn in [ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE, ToolBar.Btn.FACE, ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.LAYER]:
		assert_contains(bar.button_for(btn).tooltip_text, "Right-click")
