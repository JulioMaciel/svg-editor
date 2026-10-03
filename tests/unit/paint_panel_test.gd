extends "res://tests/framework/node_test_case.gd"
## PaintPanel: the Paint column's own button wiring (2026-08-18 redesign -- texture moved out to
## its own TextureApplyBar, see CLAUDE.md "Hand-painted texture fill"). Flat ("Fill Shape (Flat)")
## is one plain button, reusing ToolBar.Btn's enum values on click (so editor_shell's existing
## _on_toolbar dispatch needs no changes) and showing a "(N)" suffix once more than one face is
## selected. Gradient is a permanently-expanded section whose header carries a "Use Gradient"
## checkbox instead (2026-08-26) -- checking/unchecking it emits use_gradient_toggled, letting
## editor_shell convert/revert the selection directly (see editor_shell._on_use_gradient_toggled),
## replacing the old "Fill Shape (Gradient)" button. A separate Vertex Color section below them
## ("Paint Selected Vertices"/"Clear Vertex Color") emits its own two signals instead, over a
## vertex/edge selection -- see CLAUDE.md "Vertex/edge color paint". The color/gradient slots
## editor_shell parents ColorBar/GradientPanel into. Glyph/layout drawing is visual and verified by
## running the EXE, same convention as toolbar_test.gd.


func test_press_flat_emits_action_selected_with_paint_btn() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[int] = []
	pp.action_selected.connect(func(btn: int) -> void: got.append(btn))
	pp._flat_btn.pressed.emit()
	assert_eq(got, [ToolBar.Btn.PAINT])


func test_toggle_use_gradient_emits_use_gradient_toggled() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[bool] = []
	pp.use_gradient_toggled.connect(func(on: bool) -> void: got.append(on))
	pp._use_gradient_check.toggled.emit(true)
	pp._use_gradient_check.toggled.emit(false)
	assert_eq(got, [true, false])


## Nothing selected at construction time -- neither has anything to act on yet.
func test_buttons_start_disabled() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_true(pp._flat_btn.disabled)
	assert_true(pp._use_gradient_check.disabled)


func test_set_selection_count_zero_disables_flat_button() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_selection_count(2)
	pp.set_selection_count(0)
	assert_true(pp._flat_btn.disabled)


func test_set_selection_count_one_enables_flat_button_with_no_suffix() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_selection_count(1)
	assert_false(pp._flat_btn.disabled)
	assert_eq(pp._flat_btn.text, "Fill Shape (Flat)")


## More than one face selected -- the Flat button shows a "(N)" count suffix.
func test_set_selection_count_multi_shows_suffix() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_selection_count(3)
	assert_false(pp._flat_btn.disabled)
	assert_eq(pp._flat_btn.text, "Fill Shape (Flat) (3)")


## set_use_gradient_state is the only thing that drives the checkbox's enabled/checked state --
## editor_shell calls it from _refresh_use_gradient_checkbox, not set_selection_count.
func test_set_use_gradient_state_disabled_when_not_selectable() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_use_gradient_state(true, true)
	pp.set_use_gradient_state(false, false)
	assert_true(pp._use_gradient_check.disabled)
	assert_false(pp._use_gradient_check.button_pressed)


func test_set_use_gradient_state_enabled_and_checked() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_use_gradient_state(true, true)
	assert_false(pp._use_gradient_check.disabled)
	assert_true(pp._use_gradient_check.button_pressed)


## Seeding the checked state must not itself emit use_gradient_toggled -- it's a reflection of the
## model, not a user gesture that should re-trigger the convert/revert it was just seeded from.
func test_set_use_gradient_state_does_not_emit_toggled() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[bool] = []
	pp.use_gradient_toggled.connect(func(on: bool) -> void: got.append(on))
	pp.set_use_gradient_state(true, true)
	assert_empty(got)


func test_refresh_keycaps_sets_tooltip_from_shortcuts() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var sm := ShortcutMap.new()
	pp.refresh_keycaps(sm)
	assert_contains(pp._flat_btn.tooltip_text, ", ".join(sm.display_strings(ShortcutActions.TOOL_PAINT)))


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


## Gradient is permanently expanded now -- no accordion, no collapse state to check -- so its slot
## is simply always visible in the tree.
func test_gradient_slot_always_visible() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_true(pp.gradient_slot().visible)


# --- Vertex Color section (see CLAUDE.md "Vertex/edge color paint") -----------------
func test_vertex_buttons_start_disabled() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_true(pp._vertex_paint_btn.disabled)
	assert_true(pp._vertex_clear_btn.disabled)


func test_press_paint_vertices_emits_vertex_paint_requested() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var fired: Array[bool] = []  # bare bools capture by value in a lambda -- use a reference type
	pp.vertex_paint_requested.connect(func() -> void: fired.append(true))
	pp._vertex_paint_btn.pressed.emit()
	assert_size(fired, 1)


func test_press_clear_vertex_color_emits_vertex_clear_requested() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var fired: Array[bool] = []
	pp.vertex_clear_requested.connect(func() -> void: fired.append(true))
	pp._vertex_clear_btn.pressed.emit()
	assert_size(fired, 1)


func test_set_vertex_selection_count_zero_disables_buttons() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_vertex_selection_count(2)
	pp.set_vertex_selection_count(0)
	assert_true(pp._vertex_paint_btn.disabled)
	assert_true(pp._vertex_clear_btn.disabled)


func test_set_vertex_selection_count_enables_buttons_and_shows_suffix() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_vertex_selection_count(4)
	assert_false(pp._vertex_paint_btn.disabled)
	assert_false(pp._vertex_clear_btn.disabled)
	assert_eq(pp._vertex_paint_btn.text, "Paint Selected Vertices (4)")


# --- Outline section slot (Stroke + Border, see .claude/docs/STROKES.md) ------------------------

## The Outline slot is the column's LAST block, right after the Vertex Color buttons.
func test_outline_slot_is_the_last_block_after_vertex_color() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var vb := pp._outline_slot.get_parent()
	assert_not_null(vb)
	assert_eq(vb.get_child(vb.get_child_count() - 1), pp.outline_slot())
	assert_eq(vb.get_child(vb.get_child_count() - 2), pp._vertex_clear_btn)


func test_outline_slot_takes_a_panel_and_is_a_distinct_container() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var probe := Control.new()
	pp.outline_slot().add_child(probe)
	assert_eq(pp.outline_slot().get_child_count(), 1)
	assert_eq(pp.color_slot().get_child_count(), 0)
	assert_eq(pp.gradient_slot().get_child_count(), 0)