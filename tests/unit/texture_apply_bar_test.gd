extends "res://tests/framework/node_test_case.gd"
## TextureApplyBar: the "Paint as Texture" trigger at the top of the Textures column (2026-08-18,
## moved out of the Paint column's old accordion -- see CLAUDE.md "Hand-painted texture fill").


func test_apply_pressed_emits_on_click() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	var fired: Array[bool] = []
	bar.apply_pressed.connect(func() -> void: fired.append(true))
	bar._apply_btn.pressed.emit()
	assert_eq(fired, [true])


func test_button_starts_disabled() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	assert_true(bar._apply_btn.disabled)


func test_set_selection_count_zero_disables_button() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	bar.set_selection_count(2)
	bar.set_selection_count(0)
	assert_true(bar._apply_btn.disabled)


func test_set_selection_count_one_enables_with_no_suffix() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	bar.set_selection_count(1)
	assert_false(bar._apply_btn.disabled)
	assert_eq(bar._apply_btn.text, "Paint as Texture")


func test_set_selection_count_multi_shows_suffix() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	bar.set_selection_count(3)
	assert_eq(bar._apply_btn.text, "Paint as Texture (3)")


func test_armed_recipe_label_defaults_to_none_selected() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	assert_eq(bar._armed_label.text, "No texture selected")


func test_set_armed_recipe_label_updates_readout() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	bar.set_armed_recipe_label("Wood grain")
	assert_eq(bar._armed_label.text, "Using: Wood grain")
	bar.set_armed_recipe_label("")
	assert_eq(bar._armed_label.text, "No texture selected")


func test_set_linked_label_updates_readout_and_visibility() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	bar.set_linked_label("Linked: Wood grain")
	assert_eq(bar._linked_label.text, "Linked: Wood grain")
	assert_true(bar._linked_label.visible)
	bar.set_linked_label("")
	assert_false(bar._linked_label.visible)


func test_refresh_keycaps_sets_tooltip_from_shortcuts() -> void:
	var bar := TextureApplyBar.new()
	_mount(bar)
	var sm := ShortcutMap.new()
	bar.refresh_keycaps(sm)
	assert_contains(bar._apply_btn.tooltip_text, ", ".join(sm.display_strings(ShortcutActions.TOOL_PATTERN)))
