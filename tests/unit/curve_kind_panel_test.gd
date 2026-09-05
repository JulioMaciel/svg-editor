extends "res://tests/framework/node_test_case.gd"
## CurveKindPanel: two radio buttons (Center/Ends) relaying pressed() as kind_picked, set_kind seeds
## silently (including the -1 "mixed selection" and STRAIGHT states that leave both buttons up), the
## CUBIC-only Mirror Ends action, and anchor_bottom_left sitting in the parent's bottom-left corner.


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
	p.button_for(EdgeData.CurveKind.CUBIC).button_pressed = true
	assert_false(p.button_for(EdgeData.CurveKind.QUAD).button_pressed)
	assert_eq(p.kind(), EdgeData.CurveKind.CUBIC)


## Right-click on a curve already straightens it, so a Straight button would only duplicate a
## gesture the user has -- the panel offers just the two kinds with no other way in.
func test_there_is_no_straight_button() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	assert_null(p.button_for(EdgeData.CurveKind.STRAIGHT))


## A straight edge has no button of its own, so it reads the same way a mixed selection does.
func test_set_kind_straight_leaves_both_buttons_up() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_kind(EdgeData.CurveKind.QUAD)
	p.set_kind(EdgeData.CurveKind.STRAIGHT)
	assert_eq(p.kind(), -1)


func test_mirror_button_starts_disabled_and_toggles() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	assert_true(p.mirror_button().disabled)
	p.set_mirror_enabled(true)
	assert_false(p.mirror_button().disabled)
	p.set_mirror_enabled(false)
	assert_true(p.mirror_button().disabled)


func test_mirror_button_emits_mirror_ends_requested() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_mirror_enabled(true)
	# An Array, not an int counter: GDScript lambdas capture by value, so `fired += 1` on a captured
	# int would only ever bump the closure's own copy.
	var fired: Array[bool] = []
	p.mirror_ends_requested.connect(func() -> void: fired.append(true))
	p.mirror_button().emit_signal("pressed")
	assert_size(fired, 1)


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
	for kind in [EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]:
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


## --- Snap Handle Angle checkbox ------------------------------------------------------------------

func test_angle_snap_checkbox_toggle_relays_angle_snap_toggled() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.angle_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	p.angle_snap_checkbox().button_pressed = true
	assert_eq(got, [true])
	assert_true(p.angle_snap())
	p.angle_snap_checkbox().button_pressed = false
	assert_eq(got, [true, false])


func test_set_angle_snap_seeds_without_emitting() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.angle_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_angle_snap(true)
	assert_empty(got)
	assert_true(p.angle_snap())


func test_match_button_starts_disabled_and_follows_the_candidate_count() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	assert_true(p.match_button().disabled)
	p.set_match_state(0)
	assert_true(p.match_button().disabled)
	assert_eq(p.match_button().text, "Match Vertices")
	p.set_match_state(1)
	assert_false(p.match_button().disabled)
	assert_eq(p.match_button().text, "Match Vertices")  # nothing to rotate through -- no count shown


## Several coincident curves to pick between: the label says how many, so the user knows another
## click rotates onto a different one.
func test_match_button_shows_the_count_for_multiple_candidates() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_match_state(3)
	assert_false(p.match_button().disabled)
	assert_eq(p.match_button().text, "Match Vertices [3]")
	p.set_match_state(1)
	assert_eq(p.match_button().text, "Match Vertices")


func test_match_button_emits_match_vertices_requested() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_match_state(2)
	var fired: Array[bool] = []
	p.match_vertices_requested.connect(func() -> void: fired.append(true))
	p.match_button().emit_signal("pressed")
	assert_size(fired, 1)
