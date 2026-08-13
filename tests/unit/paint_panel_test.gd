extends "res://tests/framework/node_test_case.gd"
## PaintPanel: the Paint column's own button wiring (Gradient/Pattern/Paint, reusing ToolBar.Btn's
## enum values so editor_shell's existing _on_toolbar dispatch needs no changes) as toggle buttons
## embedded in each accordion section's own header row, sharing one ButtonGroup so exactly one is
## ever pressed; the color/gradient slots editor_shell parents ColorBar/GradientPanel into; and the
## Flat/Gradient/Texture accordion (exactly one DockSection open at a time, see
## expand_section/_on_section_toggled) kept in lockstep with the button group. Glyph drawing is
## visual and verified by running the EXE, same convention as toolbar_test.gd.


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


## Flat/Gradient/Texture are toggle buttons sharing one ButtonGroup -- pressing one applies that
## paint kind AND (via the shared group) unpresses the other two, matching the one-section-open
## accordion invariant.
func test_buttons_are_toggles_sharing_one_group() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var group: ButtonGroup = (pp._buttons[ToolBar.Btn.PAINT] as Button).button_group
	assert_not_null(group)
	for btn in [ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN, ToolBar.Btn.PAINT]:
		var b := pp._buttons[btn] as Button
		assert_true(b.toggle_mode)
		assert_eq(b.button_group, group)


## Labels are all "Set" now -- the section header's own title text ("Flat"/"Gradient"/"Texture")
## already says which kind, so the button itself doesn't repeat it.
func test_buttons_are_labeled_set() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	for btn in [ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN, ToolBar.Btn.PAINT]:
		assert_eq((pp._buttons[btn] as ToolButton)._view.label, "Set")


func test_refresh_keycaps_sets_keys_from_shortcuts() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var sm := ShortcutMap.new()
	pp.refresh_keycaps(sm)
	assert_eq((pp._buttons[ToolBar.Btn.GRADIENT] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_GRADIENT))
	assert_eq((pp._buttons[ToolBar.Btn.PATTERN] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_PATTERN))
	assert_eq((pp._buttons[ToolBar.Btn.PAINT] as ToolButton)._view.keys, sm.display_strings(ShortcutActions.TOOL_PAINT))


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


## Flat is the default-open section (no selection/target has driven the accordion yet).
func test_flat_section_is_default_open() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_true((pp._sections[FaceData.PaintKind.FLAT] as DockSection).is_expanded())


func test_expand_section_shows_only_that_sections_content() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.expand_section(FaceData.PaintKind.GRADIENT)
	assert_true((pp._sections[FaceData.PaintKind.GRADIENT] as DockSection).is_expanded())
	assert_false((pp._sections[FaceData.PaintKind.FLAT] as DockSection).is_expanded())
	assert_false((pp._sections[FaceData.PaintKind.PATTERN] as DockSection).is_expanded())


func test_expand_section_emits_section_changed() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[int] = []
	pp.section_changed.connect(func(k: int) -> void: got.append(k))
	pp.expand_section(FaceData.PaintKind.PATTERN)
	assert_eq(got, [FaceData.PaintKind.PATTERN])


## Manually opening a section (header click) collapses the other two -- exactly one open at a time.
func test_header_click_expands_and_collapses_others() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	(pp._sections[FaceData.PaintKind.GRADIENT] as DockSection)._header.pressed.emit()
	assert_true((pp._sections[FaceData.PaintKind.GRADIENT] as DockSection).is_expanded())
	assert_false((pp._sections[FaceData.PaintKind.FLAT] as DockSection).is_expanded())
	assert_false((pp._sections[FaceData.PaintKind.PATTERN] as DockSection).is_expanded())


## A header-title click is a passive peek -- it must NOT touch the Set buttons' pressed state (only
## expand_section, driven by an actual paint-kind change, does that). Otherwise casually opening a
## section to look around would misleadingly claim its button was pressed.
func test_header_click_does_not_change_button_pressed_state() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	(pp._sections[FaceData.PaintKind.GRADIENT] as DockSection)._header.pressed.emit()
	assert_true((pp._buttons[ToolBar.Btn.PAINT] as Button).button_pressed)  # still Flat -- unchanged
	assert_false((pp._buttons[ToolBar.Btn.GRADIENT] as Button).button_pressed)


## expand_section presses the matching button (and, via the shared ButtonGroup, unpresses the other
## two) -- selection-driven sync and header clicks both end up showing consistent button state.
func test_expand_section_presses_matching_button_and_unpresses_others() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.expand_section(FaceData.PaintKind.GRADIENT)
	assert_true((pp._buttons[ToolBar.Btn.GRADIENT] as Button).button_pressed)
	assert_false((pp._buttons[ToolBar.Btn.PAINT] as Button).button_pressed)
	assert_false((pp._buttons[ToolBar.Btn.PATTERN] as Button).button_pressed)


## Flat's Set button starts pressed at construction, in sync with Flat being the default-open
## section (see _enforce_single_open).
func test_flat_button_starts_pressed() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	assert_true((pp._buttons[ToolBar.Btn.PAINT] as Button).button_pressed)


## expand_section presses a button via a plain property assignment, not a simulated click -- it must
## never re-emit action_selected (a caller like editor_shell._sync_paint_target_from_selection calls
## this on every selection change; if it re-emitted, selecting a gradient face would re-trigger
## "Set to Gradient" on every click, reintroducing the same class of bug recolor_session_test.gd's
## test_commit_without_preview_is_a_noop guards against on the Flat side).
func test_expand_section_does_not_emit_action_selected() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	var got: Array[int] = []
	pp.action_selected.connect(func(btn: int) -> void: got.append(btn))
	pp.expand_section(FaceData.PaintKind.GRADIENT)
	assert_empty(got)


func test_set_texture_target_label_updates_readout() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_texture_target_label("Linked: Wood grain")
	assert_eq(pp._texture_target_label.text, "Linked: Wood grain")
	assert_true(pp._texture_target_label.visible)
	pp.set_texture_target_label("")
	assert_false(pp._texture_target_label.visible)
