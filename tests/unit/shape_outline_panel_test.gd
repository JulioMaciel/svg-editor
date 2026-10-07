extends "res://tests/framework/node_test_case.gd"
## ShapeOutlinePanel (the Shape face of the Outline dock page): width/align/join/cap/color seeding and their emitted signals, the CAP row
## (.claude/docs/LINES.md -- a Line's own half of this panel), set_align_enabled/set_cap_enabled
## greying out a whole row, and the Add Outline / Remove Outline buttons (enable flags, signals).


## A real click on a toggle button updates button_pressed AND emits `pressed` -- same idiom
## curve_kind_panel_test.gd's own _click uses, since the panel only ever listens for `pressed`.
func _click(b: Button) -> void:
	b.button_pressed = true
	b.emit_signal("pressed")


func test_width_seed_and_read() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_width(2.5)
	assert_eq(p.width(), 2.5)


func test_width_spinbox_change_emits_width_previewed() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var got: Array[float] = []
	p.width_previewed.connect(func(w: float) -> void: got.append(w))
	p.width_spinbox().value = 3.0
	assert_eq(got, [3.0])


## The spin shows export pixels, the signals and the stored width are grid cells.
func test_the_width_shows_pixels_and_emits_cells() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(16.0)
	p.set_width(0.5)
	assert_eq(p.width_spinbox().value, 8.0)
	assert_eq(p.width(), 0.5)
	var previewed: Array[float] = []
	var committed: Array[float] = []
	p.width_previewed.connect(func(w: float) -> void: previewed.append(w))
	p.width_committed.connect(func(w: float) -> void: committed.append(w))
	p.width_spinbox().value = 4.0  # 4 px
	assert_eq(previewed, [0.25])
	p.width_spinbox().get_line_edit().text_submitted.emit("4")
	assert_eq(committed, [0.25])


func test_set_px_per_cell_rescales_the_spin_without_emitting() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(8.0)
	p.set_width(1.5)  # 12 px
	var got: Array[float] = []
	p.width_previewed.connect(func(w: float) -> void: got.append(w))
	p.width_committed.connect(func(w: float) -> void: got.append(w))
	p.set_px_per_cell(16.0)
	assert_eq(p.width(), 1.5)  # the same width in cells
	assert_eq(p.width_spinbox().value, 24.0)  # ... so twice the pixels
	assert_empty(got)


func test_the_width_range_follows_px_per_cell() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(8.0)
	assert_eq(p.width_spinbox().max_value, ShapeOutlinePanel.MAX_WIDTH_CELLS * 8.0)
	p.set_px_per_cell(45.0)
	assert_eq(p.width_spinbox().max_value, ShapeOutlinePanel.MAX_WIDTH_CELLS * 45.0)
	assert_eq(p.width_spinbox().step, 0.01, "fine enough that seeding a stored width never snaps it")


func test_seeding_an_odd_stored_width_does_not_snap_it() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(45.0)
	p.set_width(0.3)  # 13.5 px
	assert_true(absf(p.width() - 0.3) < 0.0002)


func test_align_seed_and_click_emits_align_picked() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_align(FaceData.OutlineAlign.OUTSIDE)
	assert_eq(p.align(), FaceData.OutlineAlign.OUTSIDE)
	var got: Array[int] = []
	p.align_picked.connect(func(a: int) -> void: got.append(a))
	_click(p.align_button(FaceData.OutlineAlign.INSIDE))
	assert_eq(got, [FaceData.OutlineAlign.INSIDE])
	assert_eq(p.align(), FaceData.OutlineAlign.INSIDE)


func test_align_minus_one_leaves_every_button_up() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_align(FaceData.OutlineAlign.CENTER)
	p.set_align(-1)
	assert_eq(p.align(), -1)


func test_join_seed_and_click_emits_join_picked() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_join(FaceData.OutlineJoin.ROUND)
	assert_eq(p.join(), FaceData.OutlineJoin.ROUND)
	var got: Array[int] = []
	p.join_picked.connect(func(j: int) -> void: got.append(j))
	_click(p.join_button(FaceData.OutlineJoin.BEVEL))
	assert_eq(got, [FaceData.OutlineJoin.BEVEL])


## --- CAP row (Line-only, see .claude/docs/LINES.md) ----------------------------------------------

func test_cap_seed_and_click_emits_cap_picked() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_cap(LineData.LineCap.ROUND)
	assert_eq(p.cap(), LineData.LineCap.ROUND)
	var got: Array[int] = []
	p.cap_picked.connect(func(c: int) -> void: got.append(c))
	_click(p.cap_button(LineData.LineCap.SQUARE))
	assert_eq(got, [LineData.LineCap.SQUARE])
	assert_eq(p.cap(), LineData.LineCap.SQUARE)


func test_cap_minus_one_leaves_every_button_up() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_cap(LineData.LineCap.BUTT)
	p.set_cap(-1)
	assert_eq(p.cap(), -1)


func test_only_one_cap_button_is_pressed_at_a_time() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	_click(p.cap_button(LineData.LineCap.BUTT))
	_click(p.cap_button(LineData.LineCap.ROUND))
	assert_false(p.cap_button(LineData.LineCap.BUTT).button_pressed)
	assert_eq(p.cap(), LineData.LineCap.ROUND)


## set_align_enabled/set_cap_enabled grey out a whole row independently -- a face target disables
## CAP, a line target disables ALIGN, a mixed selection disables both (this file's own class doc).
func test_set_align_enabled_toggles_every_align_button() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_align_enabled(false)
	for a in [FaceData.OutlineAlign.INSIDE, FaceData.OutlineAlign.CENTER, FaceData.OutlineAlign.OUTSIDE]:
		assert_true(p.align_button(a).disabled)
	p.set_align_enabled(true)
	for a in [FaceData.OutlineAlign.INSIDE, FaceData.OutlineAlign.CENTER, FaceData.OutlineAlign.OUTSIDE]:
		assert_false(p.align_button(a).disabled)


func test_set_cap_enabled_toggles_every_cap_button() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_cap_enabled(false)
	for c in [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]:
		assert_true(p.cap_button(c).disabled)
	p.set_cap_enabled(true)
	for c in [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]:
		assert_false(p.cap_button(c).disabled)


func test_align_and_cap_enabled_are_independent() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_align_enabled(false)
	p.set_cap_enabled(true)
	assert_true(p.align_button(FaceData.OutlineAlign.CENTER).disabled)
	assert_false(p.cap_button(LineData.LineCap.BUTT).disabled)


func test_remove_enabled_flag() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_true(p.remove_button().disabled)
	p.set_remove_enabled(true)
	assert_false(p.remove_button().disabled)
	p.set_remove_enabled(false)
	assert_true(p.remove_button().disabled)


func test_remove_button_press_emits_remove_requested() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	p.set_remove_enabled(true)
	# An Array, not a plain int -- GDScript lambdas capture a local int by value, so `got += 1`
	# inside the closure would mutate an internal copy, never the outer variable (same gotcha
	# selection_model_test.gd's own emit-count tests document).
	var got: Array[bool] = []
	p.remove_requested.connect(func() -> void: got.append(true))
	p.remove_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


func test_close_button_emits_close_requested() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.close_requested.connect(func() -> void: got.append(true))
	p.close_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


func test_color_swatch_press_emits_color_swatch_pressed() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var got: Array = []
	p.color_swatch_pressed.connect(func(at: Vector2) -> void: got.append(at))
	p.swatch_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


## --- Add Outline (the live outline replacing the per-shape Outline) ---------------------------------

func test_expand_button_starts_disabled_and_follows_set_expand_state() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_true(p.expand_button().disabled)
	var got: Array[bool] = []
	p.expand_requested.connect(func() -> void: got.append(true))
	p.set_expand_state(true, "go")
	assert_false(p.expand_button().disabled)
	assert_eq(p.expand_button().tooltip_text, "go")
	p.expand_button().emit_signal("pressed")
	assert_eq(got, [true])
	p.set_expand_state(false, "because")
	assert_true(p.expand_button().disabled)
	assert_eq(p.expand_button().tooltip_text, "because")


func test_add_enabled_flag_and_press_emits_add_requested() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_true(p.add_button().disabled)
	p.set_add_enabled(true)
	assert_false(p.add_button().disabled)
	var got: Array[bool] = []
	p.add_requested.connect(func() -> void: got.append(true))
	p.add_button().emit_signal("pressed")
	assert_eq(got.size(), 1)
	p.set_add_enabled(false)
	assert_true(p.add_button().disabled)


func test_add_and_remove_buttons_read_outline() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_eq(p.add_button().text, "Add Outline")
	assert_eq(p.remove_button().text, "Remove Outline")


## --- A dock page (the Outline lives in the ContextDock, never in the Paint column) ------------------

func test_it_is_a_context_page_titled_outline_with_a_scope_switch_in_the_title_bar() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Outline")
	assert_eq(p.scope_switch().get_parent(), p.title_label().get_parent())
	assert_eq(p.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)


## The page keeps the SAME fixed height as the Layer face, so flipping scope (or the Edit mode, which flips it) never
## resizes the canvas above the dock.
func test_the_body_height_matches_the_layer_face() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var lb := LayerOutlinePanel.new()
	_mount(lb)
	assert_eq(p.body_height(), ContextPage.TALL_BODY_H)
	assert_eq(p.body_height(), lb.body_height())


func test_pressing_a_scope_button_emits_scope_picked() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.scope_picked.connect(func(s: int) -> void: got.append(s))
	_click(p.scope_button(OutlineScopeSwitch.Scope.LAYER))
	assert_eq(got, [OutlineScopeSwitch.Scope.LAYER])


func test_the_scope_switch_follows_set_scope_silently() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	var got: Array[int] = []
	p.scope_picked.connect(func(s: int) -> void: got.append(s))
	p.scope_switch().set_scope(OutlineScopeSwitch.Scope.LAYER)
	assert_empty(got)
	assert_true(p.scope_button(OutlineScopeSwitch.Scope.LAYER).button_pressed)
	assert_false(p.scope_button(OutlineScopeSwitch.Scope.SHAPE).button_pressed)


## The readout replaces the tooltip-only reasons: the shell writes why Expand is off there.
func test_the_readout_carries_the_report() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	assert_eq(p.report_text(), "")
	p.set_report("Nothing to expand", true)
	assert_eq(p.report_text(), "Nothing to expand")
	p.set_report("")
	assert_eq(p.report_text(), "")


func test_the_actions_are_buttons_of_the_actions_column() -> void:
	var p := ShapeOutlinePanel.new()
	_mount(p)
	for b: Button in [p.add_button(), p.remove_button(), p.expand_button()]:
		assert_true(p.actions_box().is_ancestor_of(b))


## The page must fit the canvas column it sits in (the narrow one of the screenshot that broke the Layer face): nothing
## in the Controls zone scrolls sideways or down.
func test_the_controls_fit_a_narrow_dock_without_scrolling() -> void:
	var host := VBoxContainer.new()
	host.size = Vector2(905.0, 500.0)
	_mount(host)
	var p := ShapeOutlinePanel.new()
	host.add_child(p)
	p.set_report("Expand to Shapes needs an Outside outline on every selected shape. ".repeat(6), true)
	await _await_frames(3)
	var scroll: ScrollContainer = p.controls_scroll()
	var over: Vector2 = (scroll.get_child(0) as Control).get_combined_minimum_size() - scroll.size
	assert_lt(over.x, 1.0)
	assert_lt(over.y, 1.0)
	assert_false(scroll.get_h_scroll_bar().visible)
