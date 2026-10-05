extends "res://tests/framework/node_test_case.gd"
## SettingsDialog: open() seeds every control without emitting; each control change emits exactly
## the matching typed signal; the embedded ShortcutsSection is reachable via setup_shortcuts()/
## refresh_shortcuts() and its 3 signals are re-emitted under the shortcut_* names.


func test_open_seeds_controls_without_emitting() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var emitted := false
	d.tile_period_changed.connect(func(_v: int) -> void: emitted = true)
	d.px_per_cell_changed.connect(func(_v: int) -> void: emitted = true)
	d.canvas_px_changed.connect(func(_v: int) -> void: emitted = true)
	d.page_size_changed.connect(func(_v: int) -> void: emitted = true)
	d.target_dir_changed.connect(func(_v: String) -> void: emitted = true)
	d.res_path_prefix_changed.connect(func(_v: String) -> void: emitted = true)
	d.debug_log_changed.connect(func(_v: bool) -> void: emitted = true)
	d.curved_faces_changed.connect(func(_v: bool) -> void: emitted = true)
	d.open(48, 20, 32, 4096, "C:/some/dir", "res://assets/atlas/", true, true)
	assert_false(emitted)
	assert_eq(int(d._tile_period.value), 48)
	assert_eq(int(d._px_per_cell.value), 20)
	assert_eq(int(d._canvas_px.value), 32)
	assert_eq(int(d._page_size.value), 4096)
	assert_eq(d._target_dir.text, "C:/some/dir")
	assert_eq(d._res_prefix.text, "res://assets/atlas/")
	assert_true(d._debug_log.button_pressed)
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


func test_res_prefix_submit_emits_string() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[String] = []
	d.res_path_prefix_changed.connect(func(v: String) -> void: got.append(v))
	d._on_res_prefix_submitted("res://other/atlas/")
	assert_eq(got, ["res://other/atlas/"] as Array[String])


func test_dir_selected_updates_field_and_emits() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var got: Array[String] = []
	d.target_dir_changed.connect(func(v: String) -> void: got.append(v))
	d._on_dir_selected("C:/picked/dir")
	assert_eq(d._target_dir.text, "C:/picked/dir")
	assert_eq(got, ["C:/picked/dir"] as Array[String])


## Regression: the embedded section's status text (the only feedback a capture-arming click
## gives) must land on a Label pinned outside the dialog's ScrollContainer, not scrolled away with
## the ~60-row shortcut list -- see ShortcutsSection's docstring for the bug this fixes.
func test_shortcuts_status_reaches_always_visible_label() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	d.setup_shortcuts(ShortcutMap.new())
	d._shortcuts_section.status_changed.emit("Press a key for “Vertex mode” …")
	assert_eq(d._shortcuts_status.text, "Press a key for “Vertex mode” …")


func test_setup_shortcuts_forwards_to_embedded_section() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var sm := ShortcutMap.new()
	d.setup_shortcuts(sm)
	assert_eq(d._shortcuts_section._sm, sm)


func test_open_refreshes_embedded_shortcuts_section() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	d.setup_shortcuts(ShortcutMap.new())
	d.open(48, 20, 32, 4096, "C:/some/dir", "res://assets/atlas/", true, true)
	assert_true(d._shortcuts_section._rows.get_child_count() > 0)


func test_shortcut_rebind_reset_signals_are_reemitted() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	d.setup_shortcuts(ShortcutMap.new())
	var rebinds: Array = []
	var resets: Array[StringName] = []
	var reset_alls := [false]
	d.shortcut_rebind_requested.connect(func(a: StringName, c: PackedInt32Array) -> void: rebinds.append([a, c]))
	d.shortcut_reset_requested.connect(func(a: StringName) -> void: resets.append(a))
	d.shortcut_reset_all_requested.connect(func() -> void: reset_alls[0] = true)
	d._shortcuts_section.rebind_requested.emit(ShortcutActions.MODE_VERTEX, PackedInt32Array([KEY_Q]))
	d._shortcuts_section.reset_requested.emit(ShortcutActions.MODE_VERTEX)
	d._shortcuts_section.reset_all_requested.emit()
	assert_eq(rebinds.size(), 1)
	assert_eq(resets, [ShortcutActions.MODE_VERTEX] as Array[StringName])
	assert_true(reset_alls[0])


## The dialog is ~60 rows tall (the Keyboard Shortcuts section), so Close at the bottom is a long scroll away:
## an X in the title bar closes it from anywhere.
func test_the_title_bar_has_an_x_that_closes_the_dialog() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var x := d.close_x_button()
	assert_not_null(x)
	assert_eq(x.text, "X")
	assert_eq(x.tooltip_text, "Close")
	assert_true(x.flat)
	d.open(48, 20, 32, 4096, "C:/some/dir", "res://assets/atlas/", false, false)
	assert_true(d.visible)
	x.pressed.emit()
	assert_false(d.visible)


func test_the_x_sits_in_the_title_row_above_the_scrolling_sections() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	var row := d.close_x_button().get_parent()
	assert_true(row is HBoxContainer)
	assert_true((row.get_child(0) as Label).text == "Settings")
	assert_eq(row.get_index(), 0)  # first child of the dialog's column: above the status line and the scroll
