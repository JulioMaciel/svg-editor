extends "res://tests/framework/node_test_case.gd"
## CurveKindPanel: two radio buttons (Center/Ends) relaying pressed() as kind_picked, set_kind seeds
## silently (including the -1 "mixed selection" and STRAIGHT states that leave both buttons up), the
## CUBIC-only Mirror Ends action, Match Vertices' candidate badge, the Copy/Paste curve pair, both
## handle-snap checkboxes, the icon-only (no text) button shape every one of them shares, and the
## strip shape (one flow row, wrapping rather than widening).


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


## A strip, not a floating card: one flow row led by its name that wraps in a narrow parent instead of
## growing wider than it (a container dock's minimum widths count -- the right columns must not be pushed).
func test_is_an_options_strip_that_wraps_in_a_narrow_parent() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1400, 300)
	_mount(col)
	var p := CurveKindPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextStrip)
	assert_eq(p.title_label().text, "Curve")
	var wide_h := p.size.y
	col.size = Vector2(380, 300)
	await _await_frames(3)
	assert_lt(p.size.x, 381.0)
	assert_gt(p.size.y, wide_h)  # wrapped onto more rows rather than overflowing sideways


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
	assert_eq(p.match_badge(), "")
	p.set_match_state(1)
	assert_false(p.match_button().disabled)
	assert_eq(p.match_badge(), "")  # nothing to rotate through -- no count drawn


## Several coincident curves to pick between: the badge says how many, so the user knows another
## click rotates onto a different one.
func test_match_button_shows_the_count_for_multiple_candidates() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_match_state(3)
	assert_false(p.match_button().disabled)
	assert_eq(p.match_badge(), "[3]")
	p.set_match_state(1)
	assert_eq(p.match_badge(), "")


func test_match_button_emits_match_vertices_requested() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_match_state(2)
	var fired: Array[bool] = []
	p.match_vertices_requested.connect(func() -> void: fired.append(true))
	p.match_button().emit_signal("pressed")
	assert_size(fired, 1)


## --- icon-only buttons ---------------------------------------------------------------------------

## Every button in the panel is icon-only (an _Icon overlay child does the drawing) -- the naming
## moved into the rich hover tooltip, so no button carries text any more.
func test_every_button_is_icon_only_with_a_tooltip() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	for b: Button in [p.button_for(EdgeData.CurveKind.QUAD), p.button_for(EdgeData.CurveKind.CUBIC),
			p.mirror_button(), p.match_button(), p.copy_button(), p.paste_button()]:
		assert_eq(b.text, "")
		assert_not_empty(b.tooltip_text)
		assert_eq(b.get_child_count(), 1)  # just the drawing overlay


## The buttons are compact fixed-size icons (they no longer stretch to fill a card's width), the two kind
## buttons side by side in one group.
func test_kind_buttons_are_fixed_size_and_share_a_group_box() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var quad := p.button_for(EdgeData.CurveKind.QUAD)
	var cubic := p.button_for(EdgeData.CurveKind.CUBIC)
	assert_true(quad.get_parent() == cubic.get_parent())
	for b: Button in [quad, cubic]:
		assert_ne(b.size_flags_horizontal, Control.SIZE_EXPAND_FILL)
		assert_gt(b.custom_minimum_size.x, 0.0)


## --- Copy / Paste curve --------------------------------------------------------------------------

func test_clipboard_buttons_start_disabled_and_follow_set_clipboard_state() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	assert_true(p.copy_button().disabled)
	assert_true(p.paste_button().disabled)
	p.set_clipboard_state(true, false)
	assert_false(p.copy_button().disabled)
	assert_true(p.paste_button().disabled)
	p.set_clipboard_state(false, true)
	assert_true(p.copy_button().disabled)
	assert_false(p.paste_button().disabled)


func test_clipboard_buttons_relay_their_signals() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	p.set_clipboard_state(true, true)
	var fired: Array[String] = []
	p.copy_curve_requested.connect(func() -> void: fired.append("copy"))
	p.paste_curve_requested.connect(func() -> void: fired.append("paste"))
	p.copy_button().emit_signal("pressed")
	p.paste_button().emit_signal("pressed")
	assert_eq(fired, ["copy", "paste"])


## --- Snap Handle Grid checkbox -------------------------------------------------------------------

## On by default: rounding a bend handle to the nearest 0.1 cell is what curve handles always did
## unconditionally, so the checkbox ships reflecting that.
func test_handle_grid_checkbox_defaults_on_and_relays_toggles() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	assert_true(p.handle_grid())
	var got: Array[bool] = []
	p.handle_grid_toggled.connect(func(on: bool) -> void: got.append(on))
	p.handle_grid_checkbox().button_pressed = false
	assert_eq(got, [false])
	assert_false(p.handle_grid())


func test_set_handle_grid_seeds_without_emitting() -> void:
	var p := CurveKindPanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.handle_grid_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_handle_grid(false)
	assert_empty(got)
	assert_false(p.handle_grid())
