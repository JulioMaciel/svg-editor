extends "res://tests/framework/node_test_case.gd"
## ContextDock -- the ONE bottom dock every contextual panel lives in: an operation page over an options
## strip, hidden whenever nothing in it is visible, following each adopted panel's OWN `visible`. Pure layout;
## the shell keeps exclusivity and teardown. See .claude/docs/CONTEXT_DOCK.md.


func _dock(width: float = 1000.0) -> Array:
	var col := VBoxContainer.new()
	col.size = Vector2(width, 600)
	col.add_theme_constant_override(&"separation", 0)  # the canvas column's own spacing
	_mount(col)
	var spacer := Control.new()  # the canvas stand-in: the dock sits below it in the column
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var dock := ContextDock.new()
	col.add_child(dock)
	return [col, dock]


func _page(title: String = "Demo") -> ContextPage:
	var p := ContextPage.new()
	p.set_title(title)
	p.visible = false
	return p


func _strip(title: String = "Strip") -> ContextStrip:
	var s := ContextStrip.new(title)
	s.add_child(Button.new())
	s.visible = false
	return s


# --- following the panels' own visibility ------------------------------------------------------------

func test_the_dock_is_hidden_while_nothing_in_it_is_visible() -> void:
	var dock: ContextDock = _dock()[1]
	assert_false(dock.visible)
	dock.add_page(_page())
	dock.add_strip(_strip())
	assert_false(dock.visible)
	assert_false(dock.page_open())
	assert_false(dock.strips_open())


func test_a_page_showing_and_hiding_shows_and_hides_the_dock() -> void:
	var dock: ContextDock = _dock()[1]
	var page := _page()
	dock.add_page(page)
	page.visible = true
	assert_true(dock.visible)
	assert_true(dock.page_open())
	page.visible = false
	assert_false(dock.visible)


func test_a_strip_alone_shows_the_dock_without_the_page_lane_or_the_rule() -> void:
	var dock: ContextDock = _dock()[1]
	dock.add_page(_page())
	var strip := _strip()
	dock.add_strip(strip)
	strip.visible = true
	assert_true(dock.visible)
	assert_true(dock.strips_open())
	assert_false(dock.page_slot().visible)
	assert_false(dock._rule.visible)


## The dock decides from each child's OWN flag: hiding something ABOVE the dock (a Draw -> Textures workspace
## switch hides the whole draw view) must not make it forget that a page is still open.
func test_an_ancestor_hiding_does_not_close_the_pages() -> void:
	var made := _dock()
	var col: VBoxContainer = made[0]
	var dock: ContextDock = made[1]
	var page := _page()
	dock.add_page(page)
	page.visible = true
	col.visible = false
	assert_true(page.visible)
	assert_true(dock.visible)  # its own flag, untouched by the ancestor
	col.visible = true
	assert_true(dock.page_open())


# --- adoption ----------------------------------------------------------------------------------------

func test_adopting_reparents_into_the_right_lane() -> void:
	var dock: ContextDock = _dock()[1]
	var page := _page()
	var strip := _strip()
	dock.add_page(page)
	dock.add_strip(strip)
	assert_true(page.get_parent() == dock.page_slot())
	assert_true(strip.get_parent() == dock.strip_slot())


# --- stacking ----------------------------------------------------------------------------------------

## Both lanes can be open (a Layer Outline page, then Curve mode): the page sits OVER the strip row, with a
## rule between, and the whole dock hugs the bottom of its column.
func test_the_page_stacks_over_the_strip_row_with_a_rule_between() -> void:
	var made := _dock()
	var col: VBoxContainer = made[0]
	var dock: ContextDock = made[1]
	var page := _page()
	var strip := _strip()
	dock.add_page(page)
	dock.add_strip(strip)
	page.visible = true
	strip.visible = true
	await _await_frames(3)
	assert_true(dock._rule.visible)
	assert_lt(page.get_global_rect().position.y, strip.get_global_rect().position.y)
	assert_true(page.get_global_rect().end.y <= strip.get_global_rect().position.y + 0.5)
	assert_true(dock.get_global_rect().end.y <= col.get_global_rect().end.y + 0.5)
	assert_gt(dock.size.y, page.size.y + strip.size.y - 1.0)


## Several strips live at once (Curve Kind next to the angle pickers) and sit side by side, in adoption order.
func test_strips_sit_side_by_side_in_adoption_order() -> void:
	var dock: ContextDock = _dock()[1]
	var first := _strip("One")
	var second := _strip("Two")
	dock.add_strip(first)
	dock.add_strip(second)
	first.visible = true
	second.visible = true
	await _await_frames(3)
	assert_lt(first.get_global_rect().position.x, second.get_global_rect().position.x)
	assert_eq(first.get_global_rect().position.y, second.get_global_rect().position.y)
	second.visible = false
	assert_true(dock.visible)  # the first strip still holds the dock open
	first.visible = false
	assert_false(dock.visible)


## An idle dock costs no canvas height: its column gives the whole height back to the canvas stand-in.
func test_an_idle_dock_costs_no_height_and_an_open_one_takes_exactly_its_own() -> void:
	var made := _dock()
	var col: VBoxContainer = made[0]
	var dock: ContextDock = made[1]
	var page := _page()
	dock.add_page(page)
	await _await_frames(2)
	var canvas: Control = col.get_child(0)
	var idle_h := canvas.size.y
	assert_eq(idle_h, col.size.y)
	page.visible = true
	await _await_frames(3)
	assert_eq(canvas.size.y, col.size.y - dock.size.y)
	assert_lt(canvas.size.y, idle_h)
	page.visible = false
	await _await_frames(3)
	assert_eq(canvas.size.y, idle_h)


## A page's height never changes with its content, so the canvas above the dock never resizes under a drag.
func test_the_canvas_height_is_steady_while_a_page_content_changes() -> void:
	var made := _dock()
	var col: VBoxContainer = made[0]
	var dock: ContextDock = made[1]
	var page := _page()
	page.add_section("S", Button.new(), 100.0)
	var report := page._readout_label()
	dock.add_page(page)
	page.visible = true
	await _await_frames(3)
	var canvas: Control = col.get_child(0)
	var h := canvas.size.y
	report.text = "word ".repeat(300)
	await _await_frames(3)
	assert_eq(canvas.size.y, h)
