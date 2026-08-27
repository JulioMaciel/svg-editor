extends "res://tests/framework/node_test_case.gd"
## GradientPanel: pure view + intent emitter over a face's FaceGradient. set_gradient() seeds the
## kind dropdown/bar/stop-row list (clamping, not resetting, the bar's selected index across a
## reseed); every control emits its own intent signal rather than mutating anything itself. Alpha
## is edited via the swatch's own ColorPickerButton popup (edit_alpha=true) — there's no separate
## opacity field. Each row's up/down buttons emit stop_move_requested(idx, delta), disabled at
## whichever end of the list has no such neighbor. Built in _init() -- same "mounted, not
## constructed-then-tested-cold" idiom as color_bar_test.gd. Embedded in PaintPanel since the
## 2026-08-10 painting-tools reorg (was a floating top-left overlay before — anchor_top_left() is
## gone; no test ever covered that anchoring, so nothing to remove here).


func _stops() -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	return out


func _row_hb(gp: GradientPanel, i: int) -> HBoxContainer:
	var row := gp._stops_list.get_child(i) as PanelContainer
	return row.get_child(0) as HBoxContainer


func test_kind_option_includes_inner_border() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.INNER_BORDER, _stops())
	assert_eq(gp._kind_option.get_selected_id(), FaceGradient.Kind.INNER_BORDER)


func test_set_gradient_seeds_dropdown_and_bar_and_rows() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.RADIAL, _stops())
	assert_eq(gp._kind_option.get_selected_id(), FaceGradient.Kind.RADIAL)
	assert_eq(gp._stops_list.get_child_count(), 2)
	assert_eq(gp._bar._stops.size(), 2)


## An edge target is linear-only with no draggable axis to reinterpret as a different kind -- the
## dropdown is hidden entirely (not merely disabled) rather than showing a locked "Linear" choice.
func test_set_kind_editable_toggles_dropdown_visibility() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	assert_true(gp._kind_option.visible)
	gp.set_kind_editable(false)
	assert_false(gp._kind_option.visible)
	gp.set_kind_editable(true)
	assert_true(gp._kind_option.visible)


## set_gradient()/refresh_bar()/the stop-row list must keep working normally even with the dropdown
## hidden (an edge target) -- kind is otherwise unused by anything but the (now-hidden) dropdown.
func test_set_gradient_still_seeds_bar_and_rows_with_kind_hidden() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_kind_editable(false)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	assert_eq(gp._stops_list.get_child_count(), 2)
	assert_eq(gp._bar._stops.size(), 2)


func test_set_gradient_clamps_selected_index_not_reset() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var stops := _stops()
	gp.set_gradient(FaceGradient.Kind.LINEAR, stops)
	gp._bar.set_selected(1)
	gp.set_gradient(FaceGradient.Kind.LINEAR, stops)  # simulates a commit-triggered reseed
	assert_eq(gp._bar.selected_idx(), 1)


## select_stop() is editor_shell's post-sort reselect (see its offset-drag commit handler) --
## it must reach the bar directly, not go through set_gradient()'s own clamp-only behavior.
func test_select_stop_sets_bar_selected_index() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	gp.select_stop(1)
	assert_eq(gp._bar.selected_idx(), 1)


func test_kind_dropdown_selection_emits_kind_changed() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var got: Array[int] = []
	gp.kind_changed.connect(func(k: int) -> void: got.append(k))
	gp._kind_option.item_selected.emit(1)  # index 1 = Radial (id == FaceGradient.Kind.RADIAL)
	assert_eq(got, [FaceGradient.Kind.RADIAL])


func test_reverse_button_emits_reverse_requested() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var got: Array[bool] = []
	gp.reverse_requested.connect(func() -> void: got.append(true))
	gp._reverse_btn.pressed.emit()
	assert_eq(got, [true])


func test_add_button_emits_stop_add_requested_with_sentinel() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var got: Array[float] = []
	gp.stop_add_requested.connect(func(t: float) -> void: got.append(t))
	gp._add_btn.pressed.emit()
	assert_eq(got, [-1.0])


## Two separate panels (not one panel reseeded twice) -- _rebuild_stops_list()'s old rows are only
## queue_free()'d, not synchronously removed, so a same-instance before/after check would still see
## the stale (disabled=true) row at index 0 until the next idle frame actually frees it.
func test_remove_button_disabled_at_two_stops_enabled_at_three() -> void:
	var gp2 := GradientPanel.new()
	_mount(gp2)
	gp2.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	assert_true((_row_hb(gp2, 0).get_child(4) as Button).disabled)

	var gp3 := GradientPanel.new()
	_mount(gp3)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp3.set_gradient(FaceGradient.Kind.LINEAR, three)
	assert_false((_row_hb(gp3, 0).get_child(4) as Button).disabled)


## The up button has no neighbor above row 0; the down button has no neighbor below the last row.
func test_move_buttons_disabled_at_list_ends() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, three)
	assert_true((_row_hb(gp, 0).get_child(2) as Button).disabled)  # row 0's up
	assert_false((_row_hb(gp, 0).get_child(3) as Button).disabled)  # row 0's down
	assert_false((_row_hb(gp, 1).get_child(2) as Button).disabled)  # middle row's up
	assert_false((_row_hb(gp, 1).get_child(3) as Button).disabled)  # middle row's down
	assert_false((_row_hb(gp, 2).get_child(2) as Button).disabled)  # last row's up
	assert_true((_row_hb(gp, 2).get_child(3) as Button).disabled)  # last row's down


func test_move_up_button_emits_stop_move_requested_with_negative_delta() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, three)
	var got: Array = []
	gp.stop_move_requested.connect(func(idx: int, delta: int) -> void: got.append([idx, delta]))
	(_row_hb(gp, 1).get_child(2) as Button).pressed.emit()
	assert_eq(got, [[1, -1]])


func test_move_down_button_emits_stop_move_requested_with_positive_delta() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, three)
	var got: Array = []
	gp.stop_move_requested.connect(func(idx: int, delta: int) -> void: got.append([idx, delta]))
	(_row_hb(gp, 1).get_child(3) as Button).pressed.emit()
	assert_eq(got, [[1, 1]])


func test_remove_button_emits_stop_remove_requested_with_row_index() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, three)
	var got: Array[int] = []
	gp.stop_remove_requested.connect(func(idx: int) -> void: got.append(idx))
	(_row_hb(gp, 1).get_child(4) as Button).pressed.emit()
	assert_eq(got, [1])


func test_hex_field_commit_emits_color_committed_preserving_alpha() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var stops: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color(1.0, 0.0, 0.0, 0.5)),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, stops)
	var hex := _row_hb(gp, 0).get_child(1) as LineEdit
	var got: Array = []
	gp.stop_color_committed.connect(func(idx: int, c: Color) -> void: got.append([idx, c]))
	hex.text = "00FF00"
	hex.text_submitted.emit("00FF00")
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], 0)
	var c: Color = got[0][1]
	assert_lt(absf(c.r), 0.001)
	assert_gt(c.g, 0.99)
	assert_lt(absf(c.a - 0.5), 0.001)  # original alpha preserved, not clobbered to opaque


func test_hex_field_invalid_input_reverts_without_emitting() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var hex := _row_hb(gp, 0).get_child(1) as LineEdit
	var original := hex.text
	var got: Array[Color] = []
	gp.stop_color_committed.connect(func(_idx: int, c: Color) -> void: got.append(c))
	hex.text = "ZZZZZZ"
	hex.text_submitted.emit("ZZZZZZ")
	assert_empty(got)
	assert_eq(hex.text, original)


func test_swatch_preview_then_popup_closed_commits() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var swatch := _row_hb(gp, 0).get_child(0) as ColorPickerButton
	var previewed: Array[Color] = []
	var committed: Array[Color] = []
	gp.stop_color_previewed.connect(func(_idx: int, c: Color) -> void: previewed.append(c))
	gp.stop_color_committed.connect(func(_idx: int, c: Color) -> void: committed.append(c))
	swatch.color = Color.GREEN
	swatch.color_changed.emit(Color.GREEN)
	assert_eq(previewed, [Color.GREEN])
	assert_empty(committed)
	swatch.popup_closed.emit()
	assert_eq(committed, [Color.GREEN])


func test_bar_drag_emits_offset_previewed_then_committed() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	gp._bar.size = Vector2(200, 40)
	var previewed: Array = []
	var committed: Array = []
	gp.stop_offset_previewed.connect(func(idx: int, t: float) -> void: previewed.append([idx, t]))
	gp.stop_offset_committed.connect(func(idx: int, t: float) -> void: committed.append([idx, t]))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(0, 16)  # stop 0's marker center (offset 0.0) -- see _GradientBar's own layout consts
	gp._bar._gui_input(press)
	assert_empty(previewed)  # press alone (no motion) doesn't preview anything
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(100, 16)  # halfway across the 200px bar
	gp._bar._gui_input(motion)
	assert_eq(previewed, [[0, 0.5]])
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(100, 16)
	gp._bar._gui_input(release)
	assert_eq(committed, [[0, 0.5]])


## Regression: GradientEditSession.preview() hands the model a brand-new stops array on every
## live-drag tick (see editor_shell._on_gradient_panel_offset_previewed's doc comment), which used
## to leave the bar's own marker frozen at its pre-drag position/color for the whole gesture --
## refresh_bar() is editor_shell's fix, pushing that same array straight into the bar. Row list is
## deliberately untouched (no rebuild) -- confirmed by row identity surviving the call.
func test_refresh_bar_updates_bar_stops_without_rebuilding_rows() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	var row0_before := gp._stops_list.get_child(0)
	var new_stops: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.3, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.refresh_bar(new_stops)
	assert_eq(gp._bar._stops.size(), 2)
	assert_eq(gp._bar._stops[0].offset, 0.3)
	assert_eq(gp._bar._stops[0].color, Color.GREEN)
	assert_eq(gp._stops_list.get_child(0), row0_before)


func test_bar_background_click_emits_add_requested_with_click_position() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())  # markers at x=0 and x=200
	gp._bar.size = Vector2(200, 40)
	var got: Array[float] = []
	gp.stop_add_requested.connect(func(t: float) -> void: got.append(t))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 8)  # far from either marker
	gp._bar._gui_input(press)
	assert_eq(got, [0.5])


# --- Editing-enabled gate (the "Use Gradient" checkbox in PaintPanel drives this via
# editor_shell.set_editing_enabled) --------------------------------------------------------------

## The class's own default is enabled -- every test above relies on this. The app-level "disabled
## until checked" behavior is an editor_shell boot call (set_editing_enabled(false)), not a class
## default, so a bare GradientPanel (as every test above constructs) stays fully interactive.
func test_editing_enabled_by_default() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	assert_false(gp._kind_option.disabled)
	assert_false(gp._reverse_btn.disabled)
	assert_false(gp._add_btn.disabled)


func test_set_editing_enabled_false_disables_header_and_bar_controls() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_editing_enabled(false)
	assert_true(gp._kind_option.disabled)
	assert_true(gp._reverse_btn.disabled)
	assert_true(gp._add_btn.disabled)
	assert_false(gp._bar._enabled)


func test_set_editing_enabled_true_restores_header_and_bar_controls() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_editing_enabled(false)
	gp.set_editing_enabled(true)
	assert_false(gp._kind_option.disabled)
	assert_false(gp._reverse_btn.disabled)
	assert_false(gp._add_btn.disabled)
	assert_true(gp._bar._enabled)


## Disabling gates every stop row's controls regardless of the existing count/position-based rule
## (e.g. the middle row's up/down are normally both enabled) -- editing_enabled wins. Disables
## BEFORE seeding stops (not after) -- _rebuild_stops_list()'s old rows are only queue_free()'d, not
## synchronously removed (see test_remove_button_disabled_at_two_stops_enabled_at_three's own note
## above), so disabling after set_gradient() would still read back the stale pre-disable row here.
func test_set_editing_enabled_false_disables_every_row_control() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_editing_enabled(false)
	var three: Array[FaceGradient.Stop] = [
		FaceGradient.Stop.new(0.0, Color.RED),
		FaceGradient.Stop.new(0.5, Color.GREEN),
		FaceGradient.Stop.new(1.0, Color.BLUE),
	]
	gp.set_gradient(FaceGradient.Kind.LINEAR, three)
	var hb := _row_hb(gp, 1)
	assert_true((hb.get_child(0) as ColorPickerButton).disabled)
	assert_false((hb.get_child(1) as LineEdit).editable)
	assert_true((hb.get_child(2) as Button).disabled)  # up -- normally enabled on the middle row
	assert_true((hb.get_child(3) as Button).disabled)  # down -- normally enabled on the middle row
	assert_true((hb.get_child(4) as Button).disabled)  # remove -- normally enabled at 3 stops


## Re-enabling restores the existing count/position-based rule instead of just flipping every
## control back on -- the remove button must stay disabled at the 2-stop floor even once re-enabled.
func test_set_editing_enabled_true_still_respects_two_stop_remove_floor() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	gp.set_editing_enabled(false)
	gp.set_editing_enabled(true)
	assert_true((_row_hb(gp, 0).get_child(4) as Button).disabled)


## A disabled bar ignores drag/click input entirely rather than merely looking dim.
func test_disabled_bar_ignores_background_click() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	gp.set_gradient(FaceGradient.Kind.LINEAR, _stops())
	gp._bar.size = Vector2(200, 40)
	gp.set_editing_enabled(false)
	var got: Array[float] = []
	gp.stop_add_requested.connect(func(t: float) -> void: got.append(t))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 8)
	gp._bar._gui_input(press)
	assert_empty(got)


# --- Transparency checkboxes moved to the bottom of the panel (2026-08-26) -----------------------

## Were right after the header row; now the last two children so they sit below the Stops list.
func test_transparency_checkboxes_are_last_two_root_children() -> void:
	var gp := GradientPanel.new()
	_mount(gp)
	var n := gp._root.get_child_count()
	assert_eq(gp._root.get_child(n - 2), gp._transparent_check)
	assert_eq(gp._root.get_child(n - 1), gp._transparent_on_approach_check)
