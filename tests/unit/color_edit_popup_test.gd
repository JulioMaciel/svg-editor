extends "res://tests/framework/node_test_case.gd"
## ColorEditPopup: resolves each session to exactly one outcome — Esc -> edit_cancelled, Enter ->
## color_committed, clicking outside (plain hide) -> color_committed; and relays picker changes as
## color_previewed. edit_border() sessions resolve to border_committed/border_cancelled instead,
## with a width field alongside the color. (Actual popup rendering/input routing is exercised by
## running the EXE.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func test_esc_cancels() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_enter_commits_current_color() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_committed.connect(func(c: Color) -> void: got.append(c))
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [Color.RED] as Array[Color])


func test_click_outside_commits() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p.hide()  # plain hide (clicked outside the popup) -> commit, not cancel
	assert_true(committed[0])
	assert_false(cancelled[0])


func test_picker_change_relays_as_preview() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_previewed.connect(func(c: Color) -> void: got.append(c))
	p._on_picker_changed(Color.BLUE)
	assert_eq(got, [Color.BLUE] as Array[Color])


func test_edit_border_seeds_name_color_width_and_sketch_fields() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_border("Outline", Color.RED, 4, 0.3, 0.1, 2)
	assert_eq(p._name.text, "Outline")
	assert_eq(p.current(), Color.RED)
	assert_eq(int(p._width.value), 4)
	assert_eq(p._roughness.value, 0.3)
	assert_eq(p._bowing.value, 0.1)
	assert_eq(int(p._passes.value), 2)


func test_edit_border_enter_commits_as_border_committed_not_color_committed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var border_got: Array = []
	var color_committed := [false]
	p.border_committed.connect(func(n: String, c: Color, w: int, r: float, b: float, passes: int) -> void:
		border_got.append([n, c, w, r, b, passes]))
	p.color_committed.connect(func(_c: Color) -> void: color_committed[0] = true)
	p.edit_border("Outline", Color.RED, 4, 0.0, 0.0, 1)
	p._name.text = "Thick Outline"
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(border_got, [["Thick Outline", Color.RED, 4, 0.0, 0.0, 1]])
	assert_false(color_committed[0])


func test_edit_border_esc_cancels_as_border_cancelled() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var border_cancelled := [false]
	var edit_cancelled := [false]
	p.border_cancelled.connect(func() -> void: border_cancelled[0] = true)
	p.edit_cancelled.connect(func() -> void: edit_cancelled[0] = true)
	p.edit_border("Outline", Color.RED, 4, 0.0, 0.0, 1)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(border_cancelled[0])
	assert_false(edit_cancelled[0])


func test_width_spinbox_change_relays_as_width_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[int] = []
	p.width_previewed.connect(func(w: int) -> void: got.append(w))
	p.edit_border("Outline", Color.RED, 4, 0.0, 0.0, 1)
	p._on_width_changed(9.0)
	assert_eq(got, [9])


func test_roughness_slider_change_relays_as_sketch_previewed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array = []
	p.sketch_previewed.connect(func(r: float, b: float, passes: int) -> void: got.append([r, b, passes]))
	p.edit_border("Outline", Color.RED, 4, 0.0, 0.0, 1)
	p._roughness.value = 0.5
	assert_eq(got, [[0.5, 0.0, 1]])


func _two_stops() -> Array[FaceGradient.Stop]:
	return [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]


func test_edit_gradient_seeds_kind_and_stop_rows() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_gradient(FaceGradient.Kind.RADIAL, _two_stops())
	assert_eq(p._kind_option.selected, FaceGradient.Kind.RADIAL)
	assert_eq(p._gradient_scratch.stops.size(), 2)
	assert_eq(p.current(), Color.RED)  # picker seeded from the first stop


func test_add_stop_appends_and_previews() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	var got: Array = []
	p.gradient_stop_previewed.connect(func(kind: int, stops: Array[FaceGradient.Stop]) -> void: got.append([kind, stops.size()]))
	p._on_add_stop_pressed()
	assert_eq(p._gradient_scratch.stops.size(), 3)
	assert_eq(got, [[FaceGradient.Kind.LINEAR, 3]])


func test_remove_stop_previews_fewer_stops() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	var got: Array = []
	p.gradient_stop_previewed.connect(func(_kind: int, stops: Array[FaceGradient.Stop]) -> void: got.append(stops.size()))
	p._on_stop_removed(0)
	assert_eq(got, [2])  # a 2-stop gradient never drops below 2


func test_picker_change_in_gradient_mode_updates_active_stop_and_previews() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	var got: Array = []
	p.gradient_stop_previewed.connect(func(_kind: int, stops: Array[FaceGradient.Stop]) -> void: got.append(stops))
	p._on_picker_changed(Color.GREEN)
	assert_eq(p._gradient_scratch.stops[0].color, Color.GREEN)
	assert_eq(got.size(), 1)
	var stops: Array[FaceGradient.Stop] = got[0]
	assert_eq(stops[0].color, Color.GREEN)


func test_edit_gradient_enter_commits_as_gradient_committed() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array = []
	var color_committed := [false]
	p.gradient_committed.connect(func(kind: int, stops: Array[FaceGradient.Stop]) -> void: got.append([kind, stops.size()]))
	p.color_committed.connect(func(_c: Color) -> void: color_committed[0] = true)
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [[FaceGradient.Kind.LINEAR, 2]])
	assert_false(color_committed[0])


func test_edit_gradient_esc_cancels_as_gradient_cancelled() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var cancelled := [false]
	var edit_cancelled := [false]
	p.gradient_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit_cancelled.connect(func() -> void: edit_cancelled[0] = true)
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(edit_cancelled[0])


func test_plain_edit_after_gradient_session_emits_color_committed_not_gradient() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var gradient_got := [false]
	var color_got: Array[Color] = []
	p.gradient_committed.connect(func(_k: int, _s: Array[FaceGradient.Stop]) -> void: gradient_got[0] = true)
	p.color_committed.connect(func(c: Color) -> void: color_got.append(c))
	p.edit_gradient(FaceGradient.Kind.LINEAR, _two_stops())
	p.edit(Color.BLUE)  # back to plain fill-recolor mode after a previous edit_gradient() call
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(color_got, [Color.BLUE] as Array[Color])
	assert_false(gradient_got[0])


func test_plain_edit_after_border_session_emits_color_committed_not_border() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var border_got := [false]
	var color_got: Array[Color] = []
	p.border_committed.connect(func(_n: String, _c: Color, _w: int, _r: float, _b: float, _passes: int) -> void: border_got[0] = true)
	p.color_committed.connect(func(c: Color) -> void: color_got.append(c))
	p.edit(Color.BLUE)  # back to plain fill-recolor mode after a previous edit_border() call
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(color_got, [Color.BLUE] as Array[Color])
	assert_false(border_got[0])
