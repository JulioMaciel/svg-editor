extends "res://tests/framework/node_test_case.gd"
## SvgActionsPanel: two full-width buttons, each just relaying a press into its own signal -- the
## same pure-view contract every panel here follows (see SvgTreePanel's own test file). Mounted
## only while an SVG document is open (see EditorShell._apply_document_kind); this file is scoped to
## the panel's own signal-emission contract, not that visibility rule.


func _panel() -> SvgActionsPanel:
	var p := SvgActionsPanel.new()
	_mount(p)
	return p


func _buttons(p: SvgActionsPanel) -> Array[Button]:
	var out: Array[Button] = []
	for c in p.get_children():
		if c is Button:
			out.append(c)
	return out


func test_builds_exactly_two_buttons() -> void:
	var p := _panel()
	assert_size(_buttons(p), 2)


func test_paste_button_emits_paste_requested() -> void:
	var p := _panel()
	var fired := [false]
	p.paste_requested.connect(func() -> void: fired[0] = true)
	_buttons(p)[0].pressed.emit()
	assert_true(fired[0])


func test_copy_button_emits_copy_requested() -> void:
	var p := _panel()
	var fired := [false]
	p.copy_requested.connect(func() -> void: fired[0] = true)
	_buttons(p)[1].pressed.emit()
	assert_true(fired[0])


func test_pressing_paste_does_not_also_emit_copy() -> void:
	var p := _panel()
	var copy_fired := [false]
	p.copy_requested.connect(func() -> void: copy_fired[0] = true)
	_buttons(p)[0].pressed.emit()
	assert_false(copy_fired[0])
