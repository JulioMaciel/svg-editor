extends "res://tests/framework/node_test_case.gd"
## OutlinePanel: width/align/join/cap/color seeding and their emitted signals, the CAP row
## (.claude/docs/LINES.md -- a Line's own half of this panel), set_align_enabled/set_cap_enabled
## greying out a whole row, Remove Stroke's enable flag, and the Border block (four buttons, their
## enable/label state and signals).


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


## --- Border block (.claude/docs/BORDER_SHAPES.md) -------------------------------------------------

func test_border_buttons_start_disabled() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	assert_true(p.border_add_button().disabled)
	assert_true(p.border_remove_button().disabled)
	assert_true(p.border_reset_button().disabled)
	assert_true(p.border_hide_button().disabled)


func test_set_border_state_enables_each_button_independently() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_border_state(true, false, true, false, false)
	assert_false(p.border_add_button().disabled)
	assert_true(p.border_remove_button().disabled)
	assert_false(p.border_reset_button().disabled)
	assert_true(p.border_hide_button().disabled)


func test_border_buttons_emit_their_signals() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_border_state(true, true, true, true, false)
	var got: Array[String] = []
	p.border_add_requested.connect(func() -> void: got.append("add"))
	p.border_remove_requested.connect(func() -> void: got.append("remove"))
	p.border_reset_requested.connect(func() -> void: got.append("reset"))
	p.border_hidden_requested.connect(func(hide: bool) -> void: got.append("hide" if hide else "show"))
	p.border_add_button().emit_signal("pressed")
	p.border_remove_button().emit_signal("pressed")
	p.border_reset_button().emit_signal("pressed")
	p.border_hide_button().emit_signal("pressed")
	assert_eq(got, ["add", "remove", "reset", "hide"] as Array[String])


## Once every hideable Border is hidden the Hide button reads (and emits) the opposite.
func test_hide_button_reads_show_border_and_emits_false() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	p.set_border_state(false, true, false, true, true)
	assert_eq(p.border_hide_button().text, "Show Border")
	var got: Array[bool] = []
	p.border_hidden_requested.connect(func(hide: bool) -> void: got.append(hide))
	p.border_hide_button().emit_signal("pressed")
	assert_eq(got, [false] as Array[bool])
	p.set_border_state(false, true, false, true, false)
	assert_eq(p.border_hide_button().text, "Hide Border")


## It is a column block, not a floating overlay: no floating stylebox, and the first child is the
## separator that hides together with the panel.
func test_is_a_plain_column_block_led_by_a_separator() -> void:
	var p := OutlinePanel.new()
	_mount(p)
	assert_true(p is VBoxContainer)
	assert_true(p.get_child(0) is HSeparator)
	p.visible = false
	assert_false(p.get_child(0).is_visible_in_tree())