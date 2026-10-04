extends "res://tests/framework/node_test_case.gd"
## ChainSelectAnglePanel: collapsed by default, expands to reveal the gauge, relays the embedded
## AngleGauge's value_changed as angle_changed, set_angle seeds silently.


func test_gauge_row_hidden_until_expanded() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	assert_false(p.gauge().get_parent().visible)
	p.toggle_button().button_pressed = true
	assert_true(p.gauge().get_parent().visible)
	p.toggle_button().button_pressed = false
	assert_false(p.gauge().get_parent().visible)


func test_gauge_change_relays_angle_changed() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.angle_changed.connect(func(deg: int) -> void: got.append(deg))
	var mm := p.gauge().custom_minimum_size
	var center := Vector2(mm.x * 0.5, mm.y - 4.0)
	p.gauge().set_from_local_point(center + Vector2(60, 0))  # right end -- max
	assert_eq(got, [360])
	assert_eq(p.angle(), 360)


func test_set_angle_seeds_without_emitting() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.angle_changed.connect(func(deg: int) -> void: got.append(deg))
	p.set_angle(75)
	assert_empty(got)
	assert_eq(p.angle(), 75)


func test_set_angle_clamps_to_range() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	p.set_angle(-30)
	assert_eq(p.angle(), ChainSelectAnglePanel.MIN_DEG)
	p.set_angle(999)
	assert_eq(p.angle(), ChainSelectAnglePanel.MAX_DEG)


## Regression guard for the same off-tree-timing family of bug the floating-panel anchors (ThemeProvider.make_floating_panel_style)
## documents: called after the panel is mounted and settled, it must sit exactly `margin` px inside
## the parent's bottom-right corner, and expanding it (which grows its width) must keep the right/
## bottom edges pinned in place -- growing LEFTWARD/upward, not shifting the anchored corner.
func test_anchor_bottom_right_sits_margin_from_parent_edges_and_expands_leftward() -> void:
	var host := Control.new()
	host.size = Vector2(400, 300)
	_mount(host)
	var p := ChainSelectAnglePanel.new()
	host.add_child(p)
	await _await_frames(2)
	p.anchor_bottom_right(10.0)
	var collapsed_size := p.size
	assert_eq(p.position.x + p.size.x, host.size.x - 10.0)
	assert_eq(p.position.y + p.size.y, host.size.y - 10.0)
	p.toggle_button().button_pressed = true  # _on_toggle_toggled re-anchors synchronously, no frame wait needed
	assert_gt(p.size.x, collapsed_size.x)  # genuinely grew, not a no-op
	assert_eq(p.position.x + p.size.x, host.size.x - 10.0)  # right edge still pinned
	assert_eq(p.position.y + p.size.y, host.size.y - 10.0)  # bottom edge still pinned
	# Collapsing back must shrink the panel back down to its original size, not leave it stuck at
	# the expanded size -- the actual bug report this guards ("doesn't minimize correctly").
	p.toggle_button().button_pressed = false
	assert_eq(p.size, collapsed_size)
	assert_eq(p.position.x + p.size.x, host.size.x - 10.0)
	assert_eq(p.position.y + p.size.y, host.size.y - 10.0)


## The toggle button shows the current threshold as plain text ("45°"), not an icon, and stays in
## sync with the gauge whether the value changes via a drag (angle_changed relay) or via set_angle
## (external seeding) -- so the value is always readable even while collapsed.
func test_toggle_button_text_shows_current_angle() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	assert_eq(p.toggle_button().text, "45°")
	p.set_angle(90)
	assert_eq(p.toggle_button().text, "90°")
	var mm := p.gauge().custom_minimum_size
	var center := Vector2(mm.x * 0.5, mm.y - 4.0)
	p.gauge().set_from_local_point(center + Vector2(-60, 0))  # left end -- min
	assert_eq(p.toggle_button().text, "0°")


## --- Handle angle snap row (second gauge, shared by GradientSnapPanel/CurveKindPanel) ------------

func test_handle_row_hidden_by_default() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	assert_false(p.handle_snap_gauge().get_parent().get_parent().visible)


func test_set_handle_row_visible_shows_and_hides_the_whole_row() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	p.set_handle_row_visible(true)
	assert_true(p.handle_snap_gauge().get_parent().get_parent().visible)
	p.set_handle_row_visible(false)
	assert_false(p.handle_snap_gauge().get_parent().get_parent().visible)


func test_handle_gauge_row_hidden_until_its_own_toggle_expands_it() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	assert_false(p.handle_snap_gauge().get_parent().visible)
	p.handle_snap_toggle_button().button_pressed = true
	assert_true(p.handle_snap_gauge().get_parent().visible)
	p.handle_snap_toggle_button().button_pressed = false
	assert_false(p.handle_snap_gauge().get_parent().visible)


func test_handle_gauge_change_relays_handle_angle_snap_deg_changed() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.handle_angle_snap_deg_changed.connect(func(deg: int) -> void: got.append(deg))
	var mm := p.handle_snap_gauge().custom_minimum_size
	var center := Vector2(mm.x * 0.5, mm.y - 4.0)
	p.handle_snap_gauge().set_from_local_point(center + Vector2(60, 0))  # right end -- max
	assert_eq(got, [ChainSelectAnglePanel.HANDLE_MAX_DEG])
	assert_eq(p.handle_angle_snap_deg(), ChainSelectAnglePanel.HANDLE_MAX_DEG)


func test_set_handle_angle_snap_deg_seeds_without_emitting() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.handle_angle_snap_deg_changed.connect(func(deg: int) -> void: got.append(deg))
	p.set_handle_angle_snap_deg(30)
	assert_empty(got)
	assert_eq(p.handle_angle_snap_deg(), 30)
	assert_eq(p.handle_snap_toggle_button().text, "30°")


## The two rows are fully independent: expanding the handle row must not disturb the chain row's
## own collapsed state, and vice versa.
func test_the_two_rows_expand_independently() -> void:
	var p := ChainSelectAnglePanel.new()
	_mount(p)
	p.set_handle_row_visible(true)
	p.handle_snap_toggle_button().button_pressed = true
	assert_true(p.handle_snap_gauge().get_parent().visible)
	assert_false(p.gauge().get_parent().visible)
	p.toggle_button().button_pressed = true
	assert_true(p.gauge().get_parent().visible)
	assert_true(p.handle_snap_gauge().get_parent().visible)  # still expanded, untouched
