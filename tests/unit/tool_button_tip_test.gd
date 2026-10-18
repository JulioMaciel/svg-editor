extends "res://tests/framework/node_test_case.gd"
## ToolButton / ViewOptionsPanel tooltips: the live shortcut and, while greyed out, the gate's own reason.


func _button() -> ToolButton:
	var b := ToolButton.new()
	b.setup(ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex")
	_mount(b)
	return b


func test_the_tooltip_names_the_current_shortcut_and_follows_a_rebind() -> void:
	var b := _button()
	assert_contains(b.tooltip_text, "Shortcut: 1")
	b.set_keys(PackedStringArray(["Ctrl+Q"]))
	assert_contains(b.tooltip_text, "Shortcut: Ctrl+Q")
	assert_false(b.tooltip_text.contains("Shortcut: 1"))


func test_no_binding_means_no_shortcut_line() -> void:
	var b := _button()
	b.set_keys(PackedStringArray())
	assert_eq(b.tooltip_text, "Vertex")


func test_a_blocked_reason_shows_until_cleared() -> void:
	var b := _button()
	b.set_blocked("Select a shape first")
	assert_contains(b.tooltip_text, "Unavailable now: Select a shape first")
	b.set_blocked("")
	assert_false(b.tooltip_text.contains("Unavailable"))


func test_set_tip_keeps_the_shortcut_line() -> void:
	var b := _button()
	b.set_tip("New body")
	assert_true(b.tooltip_text.begins_with("New body"))
	assert_contains(b.tooltip_text, "Shortcut: 1")


func test_view_option_tooltips_name_the_bound_key() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	p.refresh_keys(ShortcutMap.new())
	assert_contains(p.button_for(ViewOptionsPanel.Option.VERTICES).tooltip_text, "Alt+1")
	assert_contains(p.button_for(ViewOptionsPanel.Option.GRID).tooltip_text, "Alt+4")
