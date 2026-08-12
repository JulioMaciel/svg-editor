extends "res://tests/framework/node_test_case.gd"
## PaintPanel: the Paint column's own button wiring (Gradient/Pattern/Paint, reusing ToolBar.Btn's
## enum values so editor_shell's existing _on_toolbar dispatch needs no changes) as momentary "Set to
## X" actions (no ButtonGroup membership, no persistent pressed state), the color/gradient slots
## editor_shell parents ColorBar/GradientPanel into, and the Flat/Gradient/Texture accordion (exactly
## one DockSection open at a time, see expand_section/_on_section_toggled). Glyph drawing is visual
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


## Flat/Gradient/Texture are one-shot "Set to X" actions now, not toggled tools -- no ButtonGroup
## membership (there's nothing exclusive/persistent about them to reflect).
func test_buttons_are_momentary_and_not_grouped() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	for btn in [ToolBar.Btn.GRADIENT, ToolBar.Btn.PATTERN, ToolBar.Btn.PAINT]:
		var b := pp._buttons[btn] as Button
		assert_false(b.toggle_mode)
		assert_null(b.button_group)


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


func test_set_texture_target_label_updates_readout() -> void:
	var pp := PaintPanel.new()
	_mount(pp)
	pp.set_texture_target_label("Linked: Wood grain")
	assert_eq(pp._texture_target_label.text, "Linked: Wood grain")
	assert_true(pp._texture_target_label.visible)
	pp.set_texture_target_label("")
	assert_false(pp._texture_target_label.visible)
