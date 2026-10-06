extends "res://tests/framework/node_test_case.gd"
## OutlinePanel: width/align/join/cap/color seeding and their emitted signals, the CAP row
## (.claude/docs/LINES.md -- a Line's own half of this panel), set_align_enabled/set_cap_enabled
## greying out a whole row, and the Add Outline / Remove Outline buttons (enable flags, signals).


## A real click on a toggle button updates button_pressed AND emits `pressed` -- same idiom
## curve_kind_panel_test.gd's own _click uses, since the panel only ever listens for `pressed`.
func _click(b: Button) -> void:
	b.button_pressed = true
	b.emit_signal("pressed")


func test_width_seed_and_read() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_width(2.5)
	assert_eq(p.width(), 2.5)


func test_width_spinbox_change_emits_width_previewed() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	var got: Array[float] = []
	p.width_previewed.connect(func(w: float) -> void: got.append(w))
	p.width_spinbox().value = 3.0
	assert_eq(got, [3.0])


## The spin shows export pixels, the signals and the stored width are grid cells.
func test_the_width_shows_pixels_and_emits_cells() -> void:
	var p := OutlinePanel.new()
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
	var p := OutlinePanel.new()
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
	var p := OutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(8.0)
	assert_eq(p.width_spinbox().max_value, OutlinePanel.MAX_WIDTH_CELLS * 8.0)
	p.set_px_per_cell(45.0)
	assert_eq(p.width_spinbox().max_value, OutlinePanel.MAX_WIDTH_CELLS * 45.0)
	assert_eq(p.width_spinbox().step, 0.01, "fine enough that seeding a stored width never snaps it")


func test_seeding_an_odd_stored_width_does_not_snap_it() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_px_per_cell(45.0)
	p.set_width(0.3)  # 13.5 px
	assert_true(absf(p.width() - 0.3) < 0.0002)


func test_align_seed_and_click_emits_align_picked() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_align(FaceData.StrokeAlign.OUTSIDE)
	assert_eq(p.align(), FaceData.StrokeAlign.OUTSIDE)
	var got: Array[int] = []
	p.align_picked.connect(func(a: int) -> void: got.append(a))
	_click(p.align_button(FaceData.StrokeAlign.INSIDE))
	assert_eq(got, [FaceData.StrokeAlign.INSIDE])
	assert_eq(p.align(), FaceData.StrokeAlign.INSIDE)


func test_align_minus_one_leaves_every_button_up() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_align(FaceData.StrokeAlign.CENTER)
	p.set_align(-1)
	assert_eq(p.align(), -1)


func test_join_seed_and_click_emits_join_picked() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_join(FaceData.StrokeJoin.ROUND)
	assert_eq(p.join(), FaceData.StrokeJoin.ROUND)
	var got: Array[int] = []
	p.join_picked.connect(func(j: int) -> void: got.append(j))
	_click(p.join_button(FaceData.StrokeJoin.BEVEL))
	assert_eq(got, [FaceData.StrokeJoin.BEVEL])


## --- CAP row (Line-only, see .claude/docs/LINES.md) ----------------------------------------------

func test_cap_seed_and_click_emits_cap_picked() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_cap(LineData.LineCap.ROUND)
	assert_eq(p.cap(), LineData.LineCap.ROUND)
	var got: Array[int] = []
	p.cap_picked.connect(func(c: int) -> void: got.append(c))
	_click(p.cap_button(LineData.LineCap.SQUARE))
	assert_eq(got, [LineData.LineCap.SQUARE])
	assert_eq(p.cap(), LineData.LineCap.SQUARE)


func test_cap_minus_one_leaves_every_button_up() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_cap(LineData.LineCap.BUTT)
	p.set_cap(-1)
	assert_eq(p.cap(), -1)


func test_only_one_cap_button_is_pressed_at_a_time() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	_click(p.cap_button(LineData.LineCap.BUTT))
	_click(p.cap_button(LineData.LineCap.ROUND))
	assert_false(p.cap_button(LineData.LineCap.BUTT).button_pressed)
	assert_eq(p.cap(), LineData.LineCap.ROUND)


## set_align_enabled/set_cap_enabled grey out a whole row independently -- a face target disables
## CAP, a line target disables ALIGN, a mixed selection disables both (this file's own class doc).
func test_set_align_enabled_toggles_every_align_button() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_align_enabled(false)
	for a in [FaceData.StrokeAlign.INSIDE, FaceData.StrokeAlign.CENTER, FaceData.StrokeAlign.OUTSIDE]:
		assert_true(p.align_button(a).disabled)
	p.set_align_enabled(true)
	for a in [FaceData.StrokeAlign.INSIDE, FaceData.StrokeAlign.CENTER, FaceData.StrokeAlign.OUTSIDE]:
		assert_false(p.align_button(a).disabled)


func test_set_cap_enabled_toggles_every_cap_button() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_cap_enabled(false)
	for c in [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]:
		assert_true(p.cap_button(c).disabled)
	p.set_cap_enabled(true)
	for c in [LineData.LineCap.BUTT, LineData.LineCap.ROUND, LineData.LineCap.SQUARE]:
		assert_false(p.cap_button(c).disabled)


func test_align_and_cap_enabled_are_independent() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_align_enabled(false)
	p.set_cap_enabled(true)
	assert_true(p.align_button(FaceData.StrokeAlign.CENTER).disabled)
	assert_false(p.cap_button(LineData.LineCap.BUTT).disabled)


func test_remove_enabled_flag() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	assert_true(p.remove_button().disabled)
	p.set_remove_enabled(true)
	assert_false(p.remove_button().disabled)
	p.set_remove_enabled(false)
	assert_true(p.remove_button().disabled)


func test_remove_button_press_emits_remove_requested() -> void:
	var p := OutlinePanel.new()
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
	var p := OutlinePanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.close_requested.connect(func() -> void: got.append(true))
	p.close_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


func test_color_swatch_press_emits_color_swatch_pressed() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	var got: Array = []
	p.color_swatch_pressed.connect(func(at: Vector2) -> void: got.append(at))
	p.swatch_button().emit_signal("pressed")
	assert_eq(got.size(), 1)


## It is a column block, not a floating overlay: no floating stylebox, and the first child is the
## separator that hides together with the panel.
func test_is_a_plain_column_block_led_by_a_separator() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	assert_true(p is VBoxContainer)
	assert_true(p.get_child(0) is HSeparator)
	p.visible = false
	assert_false(p.get_child(0).is_visible_in_tree())


## --- Add Outline (the live stroke replacing the per-shape Border) ---------------------------------

func test_expand_button_starts_disabled_and_follows_set_expand_state() -> void:
	var p := OutlinePanel.new()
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
	var p := OutlinePanel.new()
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
	var p := OutlinePanel.new()
	_mount(p)
	assert_eq(p.add_button().text, "Add Outline")
	assert_eq(p.remove_button().text, "Remove Outline")
