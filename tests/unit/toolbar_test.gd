extends "res://tests/framework/node_test_case.gd"
## ToolBar: the docked left tool column wiring — one button per Btn, exactly one active at a time, and a
## press emits action_selected(btn). Glyph drawing is visual and verified by running the EXE.


## Square/Triangle/Circle/Capsule sit in a 2x2 grid of real toolbar buttons; Diamond/Hexagon/Octagon
## don't get a grid slot -- they live in ShapePickerPopup, opened by right-clicking Add Square only
## (see test_add_square_right_click_emits_add_shape_menu_requested below). The Reference tool has no
## toolbar button of its own anymore (2026-08-07) -- its activation button moved to ReferencePanel,
## see reference_panel_test.gd; Btn.REFERENCE stays a real id (editor_shell/_BTN_TO_TOOL, keyboard
## shortcut) with no grid slot here, same as ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON below. Paint/
## Gradient/Pattern moved out too (2026-08-10, painting-tools reorg) -- their buttons now live in
## PaintPanel, see paint_panel_test.gd; Btn.PAINT/GRADIENT/PATTERN stay real ids the same way.
func test_has_one_button_per_action() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	# 12 grid tools plus the SVG kind's own three (see ToolBar.set_kind).
	assert_eq(tb._buttons.size(), 15)
	for btn in [ToolBar.Btn.ADD_SQUARE, ToolBar.Btn.ADD_TRIANGLE, ToolBar.Btn.ADD_CIRCLE, ToolBar.Btn.ADD_CAPSULE,
			ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE,
			ToolBar.Btn.FACE, ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.LAYER, ToolBar.Btn.LINE,
			ToolBar.Btn.DUP_SCALE, ToolBar.Btn.SVG_SELECT, ToolBar.Btn.SVG_NODE, ToolBar.Btn.SVG_PEN]:
		assert_true(tb._buttons.has(btn))
	for btn in [ToolBar.Btn.ADD_DIAMOND, ToolBar.Btn.ADD_HEXAGON, ToolBar.Btn.ADD_OCTAGON, ToolBar.Btn.REFERENCE,
			ToolBar.Btn.PAINT, ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN]:
		assert_false(tb._buttons.has(btn))


func test_set_active_lights_exactly_one() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.SHAPE)
	var pressed := 0
	for k in tb._buttons:
		if (tb._buttons[k] as Button).button_pressed:
			pressed += 1
	assert_eq(pressed, 1)
	assert_true((tb._buttons[ToolBar.Btn.SHAPE] as Button).button_pressed)


## Right-clicking Add Square opens ShapePickerPopup for the remaining (Diamond/Hexagon/Octagon)
## shapes -- same idiom as ViewOptionsPanel's Tile Grid button right-click. Reversed 2026-08-07:
## used to be all 4 grid buttons; now only Square (see test_..._does_not_emit below for the rest).
func test_add_square_right_click_emits_add_shape_menu_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[Rect2] = []
	tb.add_shape_menu_requested.connect(func(r: Rect2) -> void: got.append(r))
	var btn := tb._buttons[ToolBar.Btn.ADD_SQUARE]
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	btn.gui_input.emit(ev)
	assert_eq(got.size(), 1)
	assert_eq(got[0], btn.get_global_rect())


## Triangle and Circle's right-click does nothing (2026-08-07) -- only Square opens the picker, and
## only Capsule has its own alternate right-click behavior (vertical orientation, see below).
func test_triangle_and_circle_right_click_emit_nothing() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var popup_got: Array[Rect2] = []
	tb.add_shape_menu_requested.connect(func(r: Rect2) -> void: popup_got.append(r))
	var vertical_got: Array[bool] = []
	tb.add_capsule_vertical_requested.connect(func() -> void: vertical_got.append(true))
	for grid_btn in [ToolBar.Btn.ADD_TRIANGLE, ToolBar.Btn.ADD_CIRCLE]:
		var btn := tb._buttons[grid_btn]
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = true
		btn.gui_input.emit(ev)
	assert_empty(popup_got)
	assert_empty(vertical_got)


## Right-clicking Add Capsule emits add_capsule_vertical_requested instead of opening the picker --
## the alternate (vertical) orientation, not a multi-shape popup, see AddShapeTool.capsule_vertical.
func test_capsule_right_click_emits_add_capsule_vertical_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.add_capsule_vertical_requested.connect(func() -> void: got.append(true))
	var popup_got: Array[Rect2] = []
	tb.add_shape_menu_requested.connect(func(r: Rect2) -> void: popup_got.append(r))
	var btn := tb._buttons[ToolBar.Btn.ADD_CAPSULE]
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	btn.gui_input.emit(ev)
	assert_eq(got.size(), 1)
	assert_empty(popup_got)


## set_active on a shape with its own grid button lights that exact button, not Square.
func test_set_active_on_grid_shape_lights_its_own_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.ADD_CAPSULE)
	assert_true((tb._buttons[ToolBar.Btn.ADD_CAPSULE] as Button).button_pressed)
	assert_false((tb._buttons[ToolBar.Btn.ADD_SQUARE] as Button).button_pressed)


## set_active on a shape that only lives in the popup now (Diamond/Hexagon/Octagon) falls back to
## lighting Add Square -- none of the 4 grid buttons represent it directly.
func test_set_active_on_popup_only_shape_lights_add_square() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.ADD_DIAMOND)
	assert_true((tb._buttons[ToolBar.Btn.ADD_SQUARE] as Button).button_pressed)


func test_press_emits_action_selected() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[int] = []
	tb.action_selected.connect(func(btn: int) -> void: got.append(btn))
	(tb._buttons[ToolBar.Btn.FACE] as Button).pressed.emit()
	assert_eq(got, [ToolBar.Btn.FACE])


func test_scale_button_is_independent_of_mode_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.VERTEX)
	tb._scale_btn.button_pressed = true
	assert_true((tb._buttons[ToolBar.Btn.VERTEX] as Button).button_pressed)  # untouched by the toggle


func test_scale_toggle_emits_scale_toggled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.scale_toggled.connect(func(on: bool) -> void: got.append(on))
	tb._scale_btn.button_pressed = true
	tb._scale_btn.button_pressed = false
	assert_eq(got, [true, false])


## A wheel notch over the button only scales while it's armed (button_pressed) -- the whole point
## of the toggle (see .claude/docs/SCALE.md). Right-click and mode-button presses stay
## unaffected either way, verified by the two adjacent tests.
func test_scale_wheel_emits_scale_step_requested_only_while_armed() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.scale_step_requested.connect(func(up: bool) -> void: got.append(up))
	var up_ev := InputEventMouseButton.new()
	up_ev.button_index = MOUSE_BUTTON_WHEEL_UP
	up_ev.pressed = true
	tb._scale_btn.gui_input.emit(up_ev)
	assert_empty(got)  # not armed yet
	tb._scale_btn.button_pressed = true
	tb._scale_btn.gui_input.emit(up_ev)
	var down_ev := InputEventMouseButton.new()
	down_ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
	down_ev.pressed = true
	tb._scale_btn.gui_input.emit(down_ev)
	assert_eq(got, [true, false])


func test_scale_right_click_emits_scale_weight_menu_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[Rect2] = []
	tb.scale_weight_menu_requested.connect(func(r: Rect2) -> void: got.append(r))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	tb._scale_btn.gui_input.emit(ev)
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._scale_btn.get_global_rect())


func test_set_scale_active_forces_pressed_state_without_emitting() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.scale_toggled.connect(func(on: bool) -> void: got.append(on))
	tb.set_scale_active(true)
	assert_true(tb._scale_btn.button_pressed)
	assert_empty(got)
	tb.set_scale_active(false)
	assert_false(tb._scale_btn.button_pressed)
	assert_empty(got)


## Scale Up/Down (formerly Grid Scale Up/Down) now feed one button's keycap badges -- both actions'
## display strings show together, same idiom as any other multi-key `keys` array.
func test_refresh_keycaps_covers_scale_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	tb.refresh_keycaps(sm)
	var want := sm.display_strings(ShortcutActions.SCALE_UP)
	want.append_array(sm.display_strings(ShortcutActions.SCALE_DOWN))
	assert_eq(tb._scale_btn._view.keys, want)


## set_mirror_shape_enabled now toggles the single trigger button's disabled state directly (no
## more 4-entry dict to iterate).
func test_set_mirror_shape_enabled_toggles_trigger_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_mirror_shape_enabled(false)
	assert_true(tb._mirror_shape_trigger_btn.disabled)
	tb.set_mirror_shape_enabled(true)
	assert_false(tb._mirror_shape_trigger_btn.disabled)


## Pressing the Mirror Shape trigger emits mirror_shape_menu_requested with the button's own
## global rect, so the shell can position DirectionPickerPopup next to it.
func test_mirror_shape_trigger_press_emits_menu_requested_with_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[Rect2] = []
	tb.mirror_shape_menu_requested.connect(func(r: Rect2) -> void: got.append(r))
	tb._mirror_shape_trigger_btn.pressed.emit()
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._mirror_shape_trigger_btn.get_global_rect())


## Split lives in the grid column as a momentary action, same idiom as Merge/Make Shape -- outside
## the exclusive tool-mode group and absent from _buttons (test_has_one_button_per_action's own
## count is a mode-toggle button's own signature; a momentary action never bumps it).
func test_split_button_lives_in_the_grid_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._split_btn.get_parent(), tb._grid_group)
	assert_false(tb._split_btn.toggle_mode)
	assert_ne(tb._split_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._split_btn))


func test_split_starts_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._split_btn.disabled)


func test_set_split_enabled_toggles_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_split_enabled(true)
	assert_false(tb._split_btn.disabled)
	tb.set_split_enabled(false)
	assert_true(tb._split_btn.disabled)


func test_split_press_emits_split_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._split_btn.disabled = false
	var seen: Array[int] = []
	tb.split_requested.connect(func() -> void: seen.append(1))
	tb._split_btn.pressed.emit()
	assert_eq(seen.size(), 1)


## Hull lives right after Split -- same momentary-action idiom (outside the exclusive tool group,
## absent from _buttons).
func test_hull_button_lives_in_the_grid_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._hull_btn.get_parent(), tb._grid_group)
	assert_false(tb._hull_btn.toggle_mode)
	assert_ne(tb._hull_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._hull_btn))


func test_hull_starts_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._hull_btn.disabled)


func test_set_hull_enabled_toggles_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_hull_enabled(true)
	assert_false(tb._hull_btn.disabled)
	tb.set_hull_enabled(false)
	assert_true(tb._hull_btn.disabled)


func test_hull_press_emits_hull_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._hull_btn.disabled = false
	var seen: Array[int] = []
	tb.hull_requested.connect(func() -> void: seen.append(1))
	tb._hull_btn.pressed.emit()
	assert_eq(seen.size(), 1)


## set_flip_shape_enabled mirrors set_mirror_shape_enabled's single-button idiom exactly.
func test_set_flip_shape_enabled_toggles_trigger_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_flip_shape_enabled(false)
	assert_true(tb._flip_shape_trigger_btn.disabled)
	tb.set_flip_shape_enabled(true)
	assert_false(tb._flip_shape_trigger_btn.disabled)


## Pressing the Flip Shape trigger emits flip_shape_menu_requested with the button's own global
## rect, so the shell can position DirectionPickerPopup next to it.
func test_flip_shape_trigger_press_emits_menu_requested_with_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[Rect2] = []
	tb.flip_shape_menu_requested.connect(func(r: Rect2) -> void: got.append(r))
	tb._flip_shape_trigger_btn.pressed.emit()
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._flip_shape_trigger_btn.get_global_rect())


## No family ships a default binding for its directional actions, so refresh_keycaps() leaves every
## trigger's dir_mod badge empty out of the box.
func test_refresh_keycaps_leaves_trigger_badges_empty_by_default() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	tb.refresh_keycaps(sm)
	assert_eq(tb._mirror_shape_trigger_btn._view.dir_mod, "")
	assert_eq(tb._flip_shape_trigger_btn._view.dir_mod, "")


## Flip Shape is a 2-way (not 4-way) family -- EITHER arrow of the matching axis counts, unlike
## Mirror Shape's one-specific-arrow-per-action mapping. Binding Horizontal to Ctrl+Left and
## Vertical to Ctrl+Up (mixed sides, same shared Ctrl modifier) still resolves to a combined badge.
func test_refresh_keycaps_sets_flip_trigger_badge_for_either_arrow_per_axis() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FLIP_SHAPE_HORIZONTAL, PackedInt32Array([KEY_LEFT | KEY_MASK_CTRL]))
	sm.rebind(ShortcutActions.FLIP_SHAPE_VERTICAL, PackedInt32Array([KEY_UP | KEY_MASK_CTRL]))
	tb.refresh_keycaps(sm)
	assert_eq(tb._flip_shape_trigger_btn._view.dir_mod, "Ctrl")


## A mismatched modifier across the 2 actions (Ctrl vs Shift) must not produce a badge.
func test_refresh_keycaps_flip_trigger_badge_empty_on_mismatched_modifier() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	sm.rebind(ShortcutActions.FLIP_SHAPE_HORIZONTAL, PackedInt32Array([KEY_RIGHT | KEY_MASK_CTRL]))
	sm.rebind(ShortcutActions.FLIP_SHAPE_VERTICAL, PackedInt32Array([KEY_DOWN | KEY_MASK_SHIFT]))
	tb.refresh_keycaps(sm)
	assert_eq(tb._flip_shape_trigger_btn._view.dir_mod, "")


## The Copy Curve trigger button (and its 4-direction popup) is gone -- CurveKindPanel's own
## Copy/Paste pair replaced it, and the MIRROR_CURVE_* actions are keyboard-only now.
func test_there_is_no_copy_curve_trigger_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_false(tb.has_signal("mirror_curve_menu_requested"))
	assert_false(tb.has_method("set_mirror_curve_enabled"))


func test_mode_buttons_advertise_number_shortcuts() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	# The vertex/edge/face modes bind to 1/2/3 — the tooltip surfaces them. Paint/Gradient's own
	# tooltips are covered by paint_panel_test.gd now (2026-08-10, painting-tools reorg).
	assert_eq((tb._buttons[ToolBar.Btn.VERTEX] as Button).tooltip_text, "Vertex " + RichTooltip.key("(1)"))
	assert_eq((tb._buttons[ToolBar.Btn.EDGE] as Button).tooltip_text, "Edge " + RichTooltip.key("(2)"))
	assert_eq((tb._buttons[ToolBar.Btn.FACE] as Button).tooltip_text, "Face " + RichTooltip.key("(3)"))
	var curve_tip := "Curve %s\nCycle kind: %s\n%s neighbor edge to match its curve angle" % [
		RichTooltip.key("(5)"), RichTooltip.key("0"), RichTooltip.key("Alt+click")]
	assert_eq((tb._buttons[ToolBar.Btn.CURVE] as Button).tooltip_text, curve_tip)


func test_center_view_press_emits_center_view_pressed() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.center_view_pressed.connect(func() -> void: got.append(true))
	tb._center_view_btn.pressed.emit()
	assert_eq(got.size(), 1)


## Center View is a momentary action, not a mode -- it must sit outside the exclusive ButtonGroup so
## pressing it never disturbs whichever edit-mode/tool button is currently active.
func test_center_view_is_not_part_of_the_exclusive_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.SHAPE)
	tb._center_view_btn.pressed.emit()
	assert_true((tb._buttons[ToolBar.Btn.SHAPE] as Button).button_pressed)


## button_group() exposes the same exclusive-tool ButtonGroup every ToolBar button already joins --
## PaintPanel's Gradient/Pattern/Paint buttons join this same resource (see paint_panel_test.gd) so
## the whole app keeps exactly one active tool across both Controls with no cross-panel bookkeeping.
func test_button_group_returns_the_shared_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb.button_group(), tb._group)
	assert_eq((tb._buttons[ToolBar.Btn.SHAPE] as Button).button_group, tb.button_group())


## --- Kind-scoped tool columns --------------------------------------------------------------------
## The grid tools and the SVG kind's own tool live in two sibling groups, exactly one shown at a
## time. Grouped rather than toggled per button so the hand-placed HSeparators are never orphaned.

func test_the_grid_column_is_shown_by_default() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._grid_group.visible)
	assert_false(tb._svg_group.visible)


func test_set_kind_swaps_the_two_columns() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_kind(true)
	assert_false(tb._grid_group.visible)
	assert_true(tb._svg_group.visible)
	tb.set_kind(false)
	assert_true(tb._grid_group.visible)
	assert_false(tb._svg_group.visible)


func test_the_svg_select_button_lives_in_the_svg_column() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._buttons[ToolBar.Btn.SVG_SELECT].get_parent(), tb._svg_group)


func test_both_columns_share_the_one_exclusivity_group() -> void:
	# One active tool across the whole app, whichever kind is open.
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq((tb._buttons[ToolBar.Btn.SVG_SELECT] as Button).button_group, tb.button_group())


## --- SVG cleanup actions (Merge / Simplify) -------------------------------------------------------
## Momentary actions, built like Make Shape/Merge Vertices rather than through _add() -- so they
## are NOT in _buttons and NOT in the exclusive tool ButtonGroup, and pressing one must not steal
## the active-tool highlight from whichever grid/SVG tool is currently on.

## Simplify has no enable/disable state (the dialog itself reports "nothing to simplify"), so
## ToolBar keeps no named field for it -- found instead as the merge button's row-sibling, the
## exact layout _build_svg_group wires them up in.
func _svg_simplify_btn(tb: ToolBar) -> Button:
	var row := tb._svg_merge_btn.get_parent()
	return row.get_child(1) as Button


func test_svg_merge_button_lives_in_the_svg_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._svg_merge_btn.get_parent().get_parent(), tb._svg_group)
	assert_false(tb._svg_merge_btn.toggle_mode)
	assert_ne(tb._svg_merge_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._svg_merge_btn))


func test_svg_merge_press_emits_svg_merge_requested_with_its_own_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._svg_merge_btn.disabled = false
	var seen: Array[Rect2] = []
	tb.svg_merge_requested.connect(func(r: Rect2) -> void: seen.append(r))
	tb._svg_merge_btn.pressed.emit()
	assert_eq(seen.size(), 1)


func test_svg_merge_starts_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._svg_merge_btn.disabled)


func test_set_svg_merge_enabled_toggles_the_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_svg_merge_enabled(true)
	assert_false(tb._svg_merge_btn.disabled)
	tb.set_svg_merge_enabled(false)
	assert_true(tb._svg_merge_btn.disabled)


func test_svg_weld_button_lives_in_the_svg_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._svg_weld_btn.get_parent(), tb._svg_group)
	assert_false(tb._svg_weld_btn.toggle_mode)
	assert_ne(tb._svg_weld_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._svg_weld_btn))


func test_svg_weld_press_emits_svg_weld_requested_with_its_own_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._svg_weld_btn.disabled = false
	var seen: Array[Rect2] = []
	tb.svg_weld_requested.connect(func(r: Rect2) -> void: seen.append(r))
	tb._svg_weld_btn.pressed.emit()
	assert_eq(seen.size(), 1)


func test_svg_weld_starts_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._svg_weld_btn.disabled)


func test_set_svg_weld_enabled_toggles_the_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_svg_weld_enabled(true)
	assert_false(tb._svg_weld_btn.disabled)
	tb.set_svg_weld_enabled(false)
	assert_true(tb._svg_weld_btn.disabled)


func test_svg_simplify_press_emits_svg_simplify_requested_with_its_own_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[Rect2] = []
	tb.svg_simplify_requested.connect(func(r: Rect2) -> void: seen.append(r))
	_svg_simplify_btn(tb).pressed.emit()
	assert_eq(seen.size(), 1)


func test_svg_simplify_is_not_in_the_exclusive_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var b := _svg_simplify_btn(tb)
	assert_false(b.toggle_mode)
	assert_ne(b.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(b))


## Filter and Colors are both PERSISTENT overlay toggles (toggle_mode true), unlike Merge/Simplify's
## momentary actions right above them -- the contrast is the point, see ToolBar._build_svg_group's
## own comment. They share one half-width row (like the Merge/Simplify cleanup row), so each lives
## one level deeper than _svg_group directly.
func test_svg_filter_and_colors_buttons_live_in_the_svg_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	for btn in [tb._svg_filter_btn, tb._svg_colors_btn]:
		assert_true(tb._svg_group.is_ancestor_of(btn))
		assert_true(btn.toggle_mode)
		assert_ne(btn.button_group, tb.button_group())
		assert_false(tb._buttons.values().has(btn))
	assert_eq(tb._svg_filter_btn.get_parent(), tb._svg_colors_btn.get_parent())  # the shared overlay_row


func test_svg_filter_toggle_emits_svg_filter_toggled_with_its_own_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[Array] = []
	tb.svg_filter_toggled.connect(func(on: bool, r: Rect2) -> void: seen.append([on, r]))
	tb._svg_filter_btn.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0][0], true)
	tb._svg_filter_btn.button_pressed = false
	assert_eq(seen.size(), 2)
	assert_eq(seen[1][0], false)


func test_set_svg_filter_pressed_resyncs_without_emitting() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.svg_filter_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_svg_filter_pressed(true)
	assert_true(tb._svg_filter_btn.button_pressed)
	assert_true(seen.is_empty())


func test_svg_colors_toggle_emits_svg_colors_toggled_with_its_own_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[Array] = []
	tb.svg_colors_toggled.connect(func(on: bool, r: Rect2) -> void: seen.append([on, r]))
	tb._svg_colors_btn.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0][0], true)
	tb._svg_colors_btn.button_pressed = false
	assert_eq(seen.size(), 2)
	assert_eq(seen[1][0], false)


func test_set_svg_colors_pressed_resyncs_without_emitting() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.svg_colors_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_svg_colors_pressed(true)
	assert_true(tb._svg_colors_btn.button_pressed)
	assert_true(seen.is_empty())


# --- Subtract / Subtract Z: one half-width row, one enablement gate, one open panel ---------------
# Both are PERSISTENT overlay toggles (unlike Split/Hull's momentary actions) built outside _add(),
# so neither joins the exclusive tool group. See .claude/docs/SUBTRACT.md.

func test_both_subtract_buttons_share_one_row_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._subtract_btn.get_parent(), tb._subtract_z_btn.get_parent())
	assert_eq(tb._subtract_btn.get_parent().get_parent(), tb._grid_group)
	for btn in [tb._subtract_btn, tb._subtract_z_btn]:
		assert_true(btn.toggle_mode)  # persistent overlay toggles, not momentary actions
		assert_ne(btn.button_group, tb.button_group())
		assert_false(tb._buttons.values().has(btn))


func test_set_subtract_enabled_toggles_both_buttons() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._subtract_btn.disabled)
	assert_true(tb._subtract_z_btn.disabled)
	tb.set_subtract_enabled(true)
	assert_false(tb._subtract_btn.disabled)
	assert_false(tb._subtract_z_btn.disabled)
	tb.set_subtract_enabled(false)
	assert_true(tb._subtract_btn.disabled)
	assert_true(tb._subtract_z_btn.disabled)


## One panel, one mode: pressing either button silently unpresses the other.
func test_set_subtract_pressed_presses_only_the_button_for_that_mode() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.subtract_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.subtract_z_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_subtract_pressed(true, false)
	assert_true(tb._subtract_btn.button_pressed)
	assert_false(tb._subtract_z_btn.button_pressed)
	tb.set_subtract_pressed(true, true)
	assert_false(tb._subtract_btn.button_pressed)
	assert_true(tb._subtract_z_btn.button_pressed)
	tb.set_subtract_pressed(false)
	assert_false(tb._subtract_btn.button_pressed)
	assert_false(tb._subtract_z_btn.button_pressed)
	assert_empty(seen)  # resync never re-emits, same contract as set_stroke_pressed


func test_subtract_z_toggle_emits_its_own_signal_with_the_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_subtract_enabled(true)
	var got: Array[Rect2] = []
	tb.subtract_z_toggled.connect(func(_on: bool, r: Rect2) -> void: got.append(r))
	var plain: Array[bool] = []
	tb.subtract_toggled.connect(func(on: bool, _r: Rect2) -> void: plain.append(on))
	tb._subtract_z_btn.button_pressed = true
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._subtract_z_btn.get_global_rect())
	assert_empty(plain)


# --- Simplify: the fourth persistent top-left overlay toggle --------------------------------------
# Built outside _add() like Filter/Stroke/Subtract, so it never joins the exclusive tool group --
# joining would unpress the active edit mode on click. See .claude/docs/SIMPLIFY.md.

func test_simplify_button_lives_in_the_grid_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_not_null(tb._simplify_btn)
	assert_eq(tb._simplify_btn.get_parent(), tb._grid_group)
	assert_true(tb._simplify_btn.toggle_mode)  # a persistent overlay toggle, not a momentary action
	assert_ne(tb._simplify_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._simplify_btn))


func test_simplify_starts_disabled_and_the_setter_toggles_it() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._simplify_btn.disabled)
	tb.set_simplify_enabled(true)
	assert_false(tb._simplify_btn.disabled)
	tb.set_simplify_enabled(false)
	assert_true(tb._simplify_btn.disabled)


func test_simplify_toggle_emits_its_own_signal_with_the_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_simplify_enabled(true)
	var got: Array[Rect2] = []
	tb.simplify_toggled.connect(func(_on: bool, r: Rect2) -> void: got.append(r))
	tb._simplify_btn.button_pressed = true
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._simplify_btn.get_global_rect())


## Resync never re-emits -- set_grid_filter_pressed/set_stroke_pressed/set_subtract_pressed's
## shared contract.
func test_set_simplify_pressed_does_not_re_emit() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.simplify_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_simplify_pressed(true)
	assert_true(tb._simplify_btn.button_pressed)
	tb.set_simplify_pressed(false)
	assert_false(tb._simplify_btn.button_pressed)
	assert_empty(seen)
