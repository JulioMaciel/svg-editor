extends "res://tests/framework/node_test_case.gd"
## SettingsDialog: open() seeds every control without emitting; each control change emits exactly
## the matching typed signal; the bottom button opens the (unchanged) ShortcutsDialog.


func test_open_seeds_controls_without_emitting() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var emitted := false
	d.tile_period_changed.connect(func(_v: int) -> void: emitted = true)
	d.px_per_cell_changed.connect(func(_v: int) -> void: emitted = true)
	d.canvas_px_changed.connect(func(_v: int) -> void: emitted = true)
	d.page_size_changed.connect(func(_v: int) -> void: emitted = true)
	d.target_dir_changed.connect(func(_v: String) -> void: emitted = true)
	d.debug_log_changed.connect(func(_v: bool) -> void: emitted = true)
	d.curve_snap_changed.connect(func(_v: bool) -> void: emitted = true)
	d.curved_faces_changed.connect(func(_v: bool) -> void: emitted = true)
	d.open(48, 20, 32, 4096, "C:/some/dir", true, true, true)
	assert_false(emitted)
	assert_eq(int(d._tile_period.value), 48)
	assert_eq(int(d._px_per_cell.value), 20)
	assert_eq(int(d._canvas_px.value), 32)
	assert_eq(int(d._page_size.value), 4096)
	assert_eq(d._target_dir.text, "C:/some/dir")
	assert_true(d._debug_log.button_pressed)
	assert_true(d._curve_snap.button_pressed)
	assert_true(d._curved_faces.button_pressed)


func test_tile_period_change_emits_int() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[int] = []
	d.tile_period_changed.connect(func(v: int) -> void: got.append(v))
	d._on_tile_period(64.0)
	assert_eq(got, [64] as Array[int])


func test_px_per_cell_change_emits_int() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[int] = []
	d.px_per_cell_changed.connect(func(v: int) -> void: got.append(v))
	d._on_px_per_cell(12.0)
	assert_eq(got, [12] as Array[int])


func test_canvas_px_change_emits_int() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[int] = []
	d.canvas_px_changed.connect(func(v: int) -> void: got.append(v))
	d._on_canvas_px(40.0)
	assert_eq(got, [40] as Array[int])


func test_page_size_change_emits_int() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[int] = []
	d.page_size_changed.connect(func(v: int) -> void: got.append(v))
	d._on_page_size(2048.0)
	assert_eq(got, [2048] as Array[int])


func test_debug_log_change_emits_bool() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[bool] = []
	d.debug_log_changed.connect(func(v: bool) -> void: got.append(v))
	d._on_debug_log(false)
	assert_eq(got, [false] as Array[bool])


func test_curve_snap_change_emits_bool() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[bool] = []
	d.curve_snap_changed.connect(func(v: bool) -> void: got.append(v))
	d._on_curve_snap(true)
	assert_eq(got, [true] as Array[bool])


func test_curved_faces_change_emits_bool() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[bool] = []
	d.curved_faces_changed.connect(func(v: bool) -> void: got.append(v))
	d._on_curved_faces(true)
	assert_eq(got, [true] as Array[bool])


func test_target_dir_submit_emits_string() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[String] = []
	d.target_dir_changed.connect(func(v: String) -> void: got.append(v))
	d._on_target_dir_submitted("C:/other/dir")
	assert_eq(got, ["C:/other/dir"] as Array[String])


func test_dir_selected_updates_field_and_emits() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[String] = []
	d.target_dir_changed.connect(func(v: String) -> void: got.append(v))
	d._on_dir_selected("C:/picked/dir")
	assert_eq(d._target_dir.text, "C:/picked/dir")
	assert_eq(got, ["C:/picked/dir"] as Array[String])


func test_shortcuts_button_requests_shortcuts() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var requested := [false]
	d.shortcuts_requested.connect(func() -> void: requested[0] = true)
	d._on_shortcuts_pressed()
	assert_true(requested[0])
