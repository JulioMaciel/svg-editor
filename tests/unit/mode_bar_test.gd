extends "res://tests/framework/node_test_case.gd"
## ModeBar: the strip docked on top of the canvas holding the six edit-mode buttons that used to head
## the docked ToolBar column. Glyph drawing is visual and verified by running the EXE.

const _MODES: Array[int] = [
	ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE, ToolBar.Btn.FACE,
	ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.LAYER,
]


func test_has_exactly_the_six_mode_buttons() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_eq(mb._buttons.size(), 6)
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
	# The vertex/edge/face modes bind to 1/2/3 — the tooltip surfaces them.
	assert_eq(mb.button_for(ToolBar.Btn.VERTEX).tooltip_text, "Vertex " + RichTooltip.key("(1)"))
	assert_eq(mb.button_for(ToolBar.Btn.EDGE).tooltip_text, "Edge " + RichTooltip.key("(2)"))
	assert_eq(mb.button_for(ToolBar.Btn.FACE).tooltip_text, "Face " + RichTooltip.key("(3)"))
	var curve_tip := "Curve %s\nCycle kind: %s" % [RichTooltip.key("(5)"), RichTooltip.key("Shift+0")]
	assert_eq(mb.button_for(ToolBar.Btn.CURVE).tooltip_text, curve_tip)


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
	assert_gt(row.size.x, ModeBar.BTN_WIDTH * 6.0)
	assert_lt(row.size.x, mb.size.x)
	var row_centre: float = row.global_position.x + row.size.x * 0.5
	var bar_centre: float = mb.global_position.x + mb.size.x * 0.5
	assert_lt(absf(row_centre - bar_centre), 1.0)


## A docked strip is flat: it keeps no floating-island stylebox override, so it matches the docks.
func test_the_strip_is_flat_not_a_floating_island() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_false(mb.has_theme_stylebox_override(&"panel"))


# --- Layer Border: a persistent toggle that opens the Layer Border settings page of the bottom dock ----
# Built outside _add() so it never joins the exclusive tool group. See .claude/docs/LAYER_BORDERS.md.

func test_layer_border_button_sits_after_the_modes_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var mb := ModeBar.new(tb.button_group())
	_mount(mb)
	var b := mb.layer_border_button()
	assert_not_null(b)
	assert_true(b.get_parent() == mb.button_row())
	assert_true(b.get_index() > mb.button_for(ToolBar.Btn.LAYER).get_index())
	assert_true(mb.button_row().get_child(b.get_index() - 1) is VSeparator)  # a rule: it is not a mode
	assert_true(b.toggle_mode)
	assert_true(b.button_group != tb.button_group())
	assert_false(mb._buttons.values().has(b))
	assert_eq(b.custom_minimum_size.x, ToolButton.BTN_SIZE.x)  # a two-word label needs the full width


func test_pressing_layer_border_never_unpresses_the_active_mode() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var mb := ModeBar.new(tb.button_group())
	_mount(mb)
	mb.set_layer_border_enabled(true)
	mb.set_active(ToolBar.Btn.SHAPE)
	mb.layer_border_button().button_pressed = true
	assert_true(mb.button_for(ToolBar.Btn.SHAPE).button_pressed)


func test_layer_border_starts_disabled_and_the_setter_toggles_it() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	assert_true(mb.layer_border_button().disabled)
	mb.set_layer_border_enabled(true)
	assert_false(mb.layer_border_button().disabled)
	mb.set_layer_border_enabled(false)
	assert_true(mb.layer_border_button().disabled)


func test_layer_border_toggle_emits_its_signal_with_the_global_rect() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	mb.set_layer_border_enabled(true)
	var got: Array[Rect2] = []
	mb.layer_border_toggled.connect(func(_on: bool, r: Rect2) -> void: got.append(r))
	mb.layer_border_button().button_pressed = true
	assert_eq(got.size(), 1)
	assert_eq(got[0], mb.layer_border_button().get_global_rect())


func test_set_layer_border_pressed_does_not_re_emit() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	var seen: Array[bool] = []
	mb.layer_border_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	mb.set_layer_border_pressed(true)
	assert_true(mb.layer_border_button().button_pressed)
	mb.set_layer_border_pressed(false)
	assert_false(mb.layer_border_button().button_pressed)
	assert_empty(seen)


func test_the_toolbar_column_no_longer_has_a_layer_border_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_false(tb.has_signal("layer_border_toggled"))
	assert_false("_layer_border_btn" in tb)


## The Layer Border key shows as the button's keycap badge, live from the (rebindable) shortcut map.
func test_the_layer_border_button_shows_its_keycap_and_follows_a_rebind() -> void:
	var mb := ModeBar.new()
	_mount(mb)
	var sm := ShortcutMap.new()
	mb.refresh_keycaps(sm)
	assert_eq(mb.layer_border_button()._view.keys, PackedStringArray(["0"]))
	sm.rebind(ShortcutActions.LAYER_BORDER, PackedInt32Array([KEY_H]))
	mb.refresh_keycaps(sm)
	assert_eq(mb.layer_border_button()._view.keys, PackedStringArray(["H"]))
	sm.rebind(ShortcutActions.LAYER_BORDER, PackedInt32Array())
	mb.refresh_keycaps(sm)
	assert_empty(mb.layer_border_button()._view.keys)
