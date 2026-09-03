extends "res://tests/framework/node_test_case.gd"
## CurveKindPanel: three radio buttons relaying pressed() as kind_picked, set_kind seeds silently
## (including the -1 "mixed selection" state that leaves every button up), anchor_bottom_left sits
## in the parent's bottom-left corner.


## A real click on a toggle button updates button_pressed AND emits `pressed`; assigning
## button_pressed alone only emits `toggled`, which the panel deliberately doesn't listen to (see
## CurveKindPanel._make_button). This mirrors what the user's click actually does.
func _click(b: Button) -> void:
	b.button_pressed = true
	b.emit_signal("pressed")


func test_clicking_a_button_emits_kind_picked_with_that_kind() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.kind_picked.connect(func(kind: int) -> void: got.append(kind))
	_click(p.button_for(EdgeData.CurveKind.CUBIC))
	assert_eq(got, [EdgeData.CurveKind.CUBIC])
	assert_eq(p.kind(), EdgeData.CurveKind.CUBIC)


func test_only_one_button_is_pressed_at_a_time() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.button_for(EdgeData.CurveKind.QUAD).button_pressed = true
	p.button_for(EdgeData.CurveKind.STRAIGHT).button_pressed = true
	assert_false(p.button_for(EdgeData.CurveKind.QUAD).button_pressed)
	assert_eq(p.kind(), EdgeData.CurveKind.STRAIGHT)


## Re-clicking the already-active kind must still fire: re-applying it to a selection that changed
## since the last click is a reasonable thing to want, and the shell no-ops it cheaply anyway.
func test_reclicking_the_active_kind_still_emits() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_kind(EdgeData.CurveKind.QUAD)
	var got: Array[int] = []
	p.kind_picked.connect(func(kind: int) -> void: got.append(kind))
	p.button_for(EdgeData.CurveKind.QUAD).emit_signal("pressed")
	assert_eq(got, [EdgeData.CurveKind.QUAD])


func test_set_kind_seeds_without_emitting() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.kind_picked.connect(func(kind: int) -> void: got.append(kind))
	p.set_kind(EdgeData.CurveKind.CUBIC)
	assert_empty(got)
	assert_eq(p.kind(), EdgeData.CurveKind.CUBIC)


## -1 is the "these edges don't agree" answer -- there is no honest button to press for it, so all
## three go up rather than one of them lying about the selection.
func test_set_kind_minus_one_unpresses_every_button() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_kind(EdgeData.CurveKind.QUAD)
	p.set_kind(-1)
	assert_eq(p.kind(), -1)
	for kind in [EdgeData.CurveKind.STRAIGHT, EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]:
		assert_false(p.button_for(kind).button_pressed)


## Same off-tree-timing family of bug ViewOptionsPanel.anchor_top_right / DupScalePanel
## .anchor_bottom_left document -- called after the panel is mounted and settled, it must sit
## exactly `margin` px inside the parent's bottom-left corner.
func test_anchor_bottom_left_sits_margin_from_parent_edges() -> void:
	var host := Control.new()
	host.size = Vector2(400, 300)
	_mount(host)
	var p := CurveKindPanel.new()
	host.add_child(p)
	await _await_frames(2)
	p.anchor_bottom_left(10.0)
	assert_eq(p.position.x, 10.0)
	assert_eq(p.position.y + p.size.y, host.size.y - 10.0)
