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
	# 6 grid tools plus the SVG kind's own three (see ToolBar.set_kind). The six edit-mode buttons
	# (Vertex/Edge/Face/Shape/Curve/Layer) moved out to the floating ModeBar -- see mode_bar_test.gd.
	assert_eq(tb._buttons.size(), 9)
	for btn in [ToolBar.Btn.ADD_SQUARE, ToolBar.Btn.ADD_TRIANGLE, ToolBar.Btn.ADD_CIRCLE, ToolBar.Btn.ADD_CAPSULE,
			ToolBar.Btn.LINE, ToolBar.Btn.DUP_SCALE, ToolBar.Btn.SVG_SELECT, ToolBar.Btn.SVG_NODE, ToolBar.Btn.SVG_PEN]:
		assert_true(tb._buttons.has(btn))
	for btn in [ToolBar.Btn.ADD_DIAMOND, ToolBar.Btn.ADD_HEXAGON, ToolBar.Btn.ADD_OCTAGON, ToolBar.Btn.REFERENCE,
			ToolBar.Btn.PAINT, ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN,
			ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE, ToolBar.Btn.FACE, ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.LAYER]:
		assert_false(tb._buttons.has(btn))


## The view-pref toggle grid sits at the very bottom of the column (it used to float top-right over the
## canvas) and stays visible for both document kinds.
func test_view_options_grid_sits_at_the_bottom_for_both_kinds() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var vo := tb.view_options()
	assert_true(vo.is_inside_tree())
	assert_true(tb.is_ancestor_of(vo))
	var outer := vo.get_parent() as Control
	assert_eq(outer.get_child(outer.get_child_count() - 1), vo)
	for is_svg in [false, true]:
		tb.set_kind(is_svg)
		assert_true(vo.is_visible_in_tree())


func test_set_active_lights_exactly_one() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.LINE)
	var pressed := 0
	for k in tb._buttons:
		if (tb._buttons[k] as Button).button_pressed:
			pressed += 1
	assert_eq(pressed, 1)
	assert_true((tb._buttons[ToolBar.Btn.LINE] as Button).button_pressed)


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
	(tb._buttons[ToolBar.Btn.LINE] as Button).pressed.emit()
	assert_eq(got, [ToolBar.Btn.LINE])


func test_fit_button_is_independent_of_mode_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.LINE)
	tb.set_fit_enabled(true)
	tb._fit_btn.button_pressed = true
	assert_true((tb._buttons[ToolBar.Btn.LINE] as Button).button_pressed)  # untouched by the toggle


func test_fit_button_starts_disabled_and_the_setter_toggles_it() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._fit_btn.disabled)
	tb.set_fit_enabled(true)
	assert_false(tb._fit_btn.disabled)
	tb.set_fit_enabled(false)
	assert_true(tb._fit_btn.disabled)


func test_fit_toggle_emits_fit_toggled_with_its_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_fit_enabled(true)
	var got: Array[bool] = []
	var rects: Array[Rect2] = []
	tb.fit_toggled.connect(func(on: bool, r: Rect2) -> void:
		got.append(on)
		rects.append(r))
	tb._fit_btn.button_pressed = true
	tb._fit_btn.button_pressed = false
	assert_eq(got, [true, false])
	assert_eq(rects[0], tb._fit_btn.get_global_rect())


func test_set_fit_pressed_does_not_re_emit() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.fit_toggled.connect(func(on: bool, _r: Rect2) -> void: got.append(on))
	tb.set_fit_pressed(true)
	assert_true(tb._fit_btn.button_pressed)
	assert_empty(got)
	tb.set_fit_pressed(false)
	assert_false(tb._fit_btn.button_pressed)
	assert_empty(got)


## The wheel-driven Scale surface was replaced outright by Fit Canvas -- nothing of it may linger.
func test_the_wheel_driven_scale_surface_is_gone() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_false(tb.has_signal(&"scale_toggled"))
	assert_false(tb.has_signal(&"scale_step_requested"))
	assert_false(tb.has_signal(&"scale_weight_menu_requested"))
	assert_false(tb.has_method(&"set_scale_active"))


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


## Hull lives right after Split -- an overlay toggle like Grow's (outside the exclusive tool group,
## absent from _buttons).
func test_hull_button_lives_in_the_grid_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._hull_btn.get_parent(), tb._grid_group)
	assert_true(tb._hull_btn.toggle_mode)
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


func test_hull_toggle_emits_hull_toggled_with_its_state() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._hull_btn.disabled = false
	var seen: Array[bool] = []
	tb.hull_toggled.connect(func(on: bool, _rect: Rect2) -> void: seen.append(on))
	tb._hull_btn.button_pressed = true
	tb._hull_btn.button_pressed = false
	assert_eq(seen, [true, false] as Array[bool])


## Hull's sticky right-click mode, Grow's idiom: it toggles even while the button is disabled.
func test_hull_right_click_emits_hull_mode_toggled_even_while_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._hull_btn.disabled)
	var seen: Array[int] = []
	tb.hull_mode_toggled.connect(func() -> void: seen.append(1))
	tb.hull_toggled.connect(func(_on: bool, _rect: Rect2) -> void: seen.append(2))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	tb._hull_btn.gui_input.emit(ev)
	assert_eq(seen, [1] as Array[int], "a right-click toggles the mode, never opens the panel")


## Hull's default mode is the one it always had: replace the originals.
func test_set_hull_delete_shows_the_variant_and_the_tooltip_state() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._hull_btn.is_variant())
	assert_contains(tb._hull_btn.tooltip_text, "(ON)")
	tb.set_hull_delete(false)
	assert_false(tb._hull_btn.is_variant())
	assert_contains(tb._hull_btn.tooltip_text, "(OFF)")
	assert_contains(tb._hull_btn.tooltip_text, "the originals stay")


## Grow is an overlay toggle (it opens TargetPickPanel), built outside the exclusive tool group.
func test_grow_button_starts_disabled_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._grow_btn.get_parent(), tb._grid_group)
	assert_true(tb._grow_btn.toggle_mode)
	assert_null(tb._grow_btn.button_group)
	assert_true(tb._grow_btn.disabled)
	assert_false(tb._buttons.values().has(tb._grow_btn))
	tb.set_grow_enabled(true)
	assert_false(tb._grow_btn.disabled)


func test_grow_toggle_emits_grow_toggled_with_its_state() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb._grow_btn.disabled = false
	var seen: Array[bool] = []
	tb.grow_toggled.connect(func(on: bool, _rect: Rect2) -> void: seen.append(on))
	tb._grow_btn.button_pressed = true
	tb._grow_btn.button_pressed = false
	assert_eq(seen, [true, false] as Array[bool])


## set_target_op_pressed resyncs the open look without re-emitting -- the shell calls it when IT opens or
## closes the panel (Esc, a sibling overlay, a document switch).
func test_set_target_op_pressed_is_silent_and_exclusive() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.grow_toggled.connect(func(on: bool, _rect: Rect2) -> void: seen.append(on))
	tb.hull_toggled.connect(func(on: bool, _rect: Rect2) -> void: seen.append(on))
	tb.set_target_op_pressed(TargetOps.Op.GROW)
	assert_true(tb._grow_btn.button_pressed)
	assert_false(tb._hull_btn.button_pressed)
	tb.set_target_op_pressed(TargetOps.Op.HULL)
	assert_false(tb._grow_btn.button_pressed, "one panel, one op: the other reads closed")
	assert_true(tb._hull_btn.button_pressed)
	tb.set_target_op_pressed(-1)
	assert_false(tb._grow_btn.button_pressed)
	assert_false(tb._hull_btn.button_pressed)
	assert_empty(seen)


## The sticky mode can be armed before anything is selected: the right-click works on a disabled button.
func test_grow_right_click_emits_grow_mode_toggled_even_while_disabled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._grow_btn.disabled)
	var seen: Array[int] = []
	tb.grow_mode_toggled.connect(func() -> void: seen.append(1))
	tb.grow_toggled.connect(func(_on: bool, _rect: Rect2) -> void: seen.append(2))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_RIGHT
	ev.pressed = true
	tb._grow_btn.gui_input.emit(ev)
	assert_eq(seen, [1] as Array[int], "a right-click toggles the mode, never opens the panel")


func test_set_grow_delete_shows_the_variant_and_the_tooltip_state() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_false(tb._grow_btn.is_variant())
	assert_contains(tb._grow_btn.tooltip_text, "(OFF)")
	tb.set_grow_delete(true)
	assert_true(tb._grow_btn.is_variant())
	assert_contains(tb._grow_btn.tooltip_text, "(ON)")
	tb.set_grow_delete(false)
	assert_false(tb._grow_btn.is_variant())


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
	tb.set_active(ToolBar.Btn.LINE)
	tb._center_view_btn.pressed.emit()
	assert_true((tb._buttons[ToolBar.Btn.LINE] as Button).button_pressed)


## button_group() exposes the same exclusive-tool ButtonGroup every ToolBar button already joins --
## PaintPanel's Gradient/Pattern/Paint buttons join this same resource (see paint_panel_test.gd) so
## the whole app keeps exactly one active tool across both Controls with no cross-panel bookkeeping.
func test_button_group_returns_the_shared_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb.button_group(), tb._group)
	assert_eq((tb._buttons[ToolBar.Btn.LINE] as Button).button_group, tb.button_group())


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


## --- No optimizing on the SVG kind ---------------------------------------------------------------
## An SVG asset is optimized only on its grid copy (grid Simplify / Filter / Fit -- user rule,
## 2026-09-28), so the SVG column holds its three tools plus the Filter/Colors overlays, nothing else.

## Every Button in `n`'s subtree, not descending into a Button's own internals.
func _buttons_under(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	for c in n.get_children():
		if c is Button:
			out.append(c as Button)
		else:
			out.append_array(_buttons_under(c))
	return out


func test_the_svg_column_holds_only_its_tools_and_the_filter_and_colors_overlays() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var expected: Array[Button] = [tb._buttons[ToolBar.Btn.SVG_SELECT], tb._buttons[ToolBar.Btn.SVG_NODE],
		tb._buttons[ToolBar.Btn.SVG_PEN], tb._svg_filter_btn, tb._svg_colors_btn]
	var found := _buttons_under(tb._svg_group)
	assert_eq(found.size(), expected.size())
	for b in expected:
		assert_true(found.has(b))
	for sig: String in ["svg_merge_requested", "svg_weld_requested", "svg_simplify_requested"]:
		assert_false(tb.has_signal(sig), "no SVG-side optimizer: %s" % sig)


## Filter and Colors are both PERSISTENT overlay toggles (toggle_mode true), built outside _add() so
## they never join the exclusive tool group. They share one half-width row, so each lives one level
## deeper than _svg_group directly.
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


## Subtract Z has its own gate (the whole-asset fallback): it can be live while plain Subtract is not.
func test_set_subtract_enabled_gates_subtract_z_separately() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_subtract_enabled(false, true)
	assert_true(tb._subtract_btn.disabled)
	assert_false(tb._subtract_z_btn.disabled)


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
	assert_empty(seen)  # resync never re-emits, same contract as set_outline_pressed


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


# --- Simplify: the third persistent top-left overlay toggle --------------------------------------
# Built outside _add() like Filter/Subtract, so it never joins the exclusive tool group --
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


## Resync never re-emits -- set_grid_filter_pressed/set_outline_pressed/set_subtract_pressed's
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


# --- Outline: a persistent toggle that expands the Paint column's Outline section -----------------
# Built outside _add() like Filter/Subtract, so it never joins the exclusive tool group (pressing it
# must not unpress the active edit mode). Not a top-left overlay. See .claude/docs/STROKES.md.

func test_outline_button_lives_in_the_grid_column_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_not_null(tb._outline_btn)
	assert_eq(tb._outline_btn.get_parent(), tb._grid_group)
	assert_true(tb._outline_btn.toggle_mode)
	assert_ne(tb._outline_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._outline_btn))


func test_outline_starts_disabled_and_the_setter_toggles_it() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._outline_btn.disabled)
	tb.set_outline_enabled(true)
	assert_false(tb._outline_btn.disabled)
	tb.set_outline_enabled(false)
	assert_true(tb._outline_btn.disabled)


func test_outline_toggle_emits_its_signal_with_the_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_outline_enabled(true)
	var got: Array[Rect2] = []
	tb.outline_toggled.connect(func(_on: bool, r: Rect2) -> void: got.append(r))
	tb._outline_btn.button_pressed = true
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._outline_btn.get_global_rect())


func test_set_outline_pressed_does_not_re_emit() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.outline_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_outline_pressed(true)
	assert_true(tb._outline_btn.button_pressed)
	tb.set_outline_pressed(false)
	assert_empty(seen)

# --- Layer Border: a persistent toggle that opens the Layer Border settings panel ------------------
# Built outside _add() like Outline/Simplify, so it never joins the exclusive tool group. See
# .claude/docs/LAYER_BORDERS.md.

func test_layer_border_button_sits_under_outline_outside_the_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_not_null(tb._layer_border_btn)
	assert_eq(tb._layer_border_btn.get_parent(), tb._grid_group)
	assert_eq(tb._layer_border_btn.get_index(), tb._outline_btn.get_index() + 1)
	assert_true(tb._layer_border_btn.toggle_mode)
	assert_ne(tb._layer_border_btn.button_group, tb.button_group())
	assert_false(tb._buttons.values().has(tb._layer_border_btn))


func test_layer_border_starts_disabled_and_the_setter_toggles_it() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_true(tb._layer_border_btn.disabled)
	tb.set_layer_border_enabled(true)
	assert_false(tb._layer_border_btn.disabled)
	tb.set_layer_border_enabled(false)
	assert_true(tb._layer_border_btn.disabled)


func test_layer_border_toggle_emits_its_signal_with_the_global_rect() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_layer_border_enabled(true)
	var got: Array[Rect2] = []
	tb.layer_border_toggled.connect(func(_on: bool, r: Rect2) -> void: got.append(r))
	tb._layer_border_btn.button_pressed = true
	assert_eq(got.size(), 1)
	assert_eq(got[0], tb._layer_border_btn.get_global_rect())


func test_set_layer_border_pressed_does_not_re_emit() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var seen: Array[bool] = []
	tb.layer_border_toggled.connect(func(on: bool, _r: Rect2) -> void: seen.append(on))
	tb.set_layer_border_pressed(true)
	assert_true(tb._layer_border_btn.button_pressed)
	tb.set_layer_border_pressed(false)
	assert_false(tb._layer_border_btn.button_pressed)
	assert_empty(seen)


func test_the_svg_column_has_no_layer_border_button() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_kind(true)
	assert_false(tb._grid_group.visible)  # the Layer Border button lives in the hidden grid column
	assert_true(tb._grid_group.is_ancestor_of(tb._layer_border_btn))
